package main

import (
	"bytes"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func get(t *testing.T, path string) (*httptest.ResponseRecorder, map[string]any) {
	t.Helper()
	req := httptest.NewRequest(http.MethodGet, path, nil)
	rec := httptest.NewRecorder()
	NewMux().ServeHTTP(rec, req)
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("invalid JSON from %s: %v", path, err)
	}
	return rec, body
}

func getMux(t *testing.T, mux http.Handler, path string, headers map[string]string) (*httptest.ResponseRecorder, map[string]any) {
	t.Helper()
	req := httptest.NewRequest(http.MethodGet, path, nil)
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("invalid JSON from %s: %v", path, err)
	}
	return rec, body
}

func TestHealthz(t *testing.T) {
	rec, body := get(t, "/healthz")
	if rec.Code != http.StatusOK || body["status"] != "ok" || body["service"] != "saferoute" {
		t.Fatalf("unexpected healthz: %d %v", rec.Code, body)
	}
}

func TestReadyz(t *testing.T) {
	rec, body := get(t, "/readyz")
	if rec.Code != http.StatusOK || body["status"] != "ready" {
		t.Fatalf("unexpected readyz: %d %v", rec.Code, body)
	}
}

func TestRouteFound(t *testing.T) {
	rec, body := get(t, "/api/v1/routes?from=riverside&to=green-park")
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d", rec.Code)
	}
	route := body["route"].(map[string]any)
	if route["mode"] != "walk" || route["from"] != "riverside" {
		t.Fatalf("unexpected route %v", route)
	}
}

func TestRouteReverseDirection(t *testing.T) {
	rec, body := get(t, "/api/v1/routes?from=green-park&to=riverside")
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d", rec.Code)
	}
	route := body["route"].(map[string]any)
	if route["from"] != "green-park" || route["to"] != "riverside" {
		t.Fatalf("direction not reversed: %v", route)
	}
	via := route["via"].([]any)
	if via[0] != "park gate" {
		t.Fatalf("via not reversed: %v", via)
	}
}

func TestRouteMissingParams(t *testing.T) {
	rec, _ := get(t, "/api/v1/routes?from=riverside")
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("status %d, want 400", rec.Code)
	}
}

func TestRouteUnknownPair(t *testing.T) {
	rec, _ := get(t, "/api/v1/routes?from=riverside&to=atlantis")
	if rec.Code != http.StatusNotFound {
		t.Fatalf("status %d, want 404", rec.Code)
	}
}

func TestMethodNotAllowed(t *testing.T) {
	req := httptest.NewRequest(http.MethodPost, "/healthz", nil)
	rec := httptest.NewRecorder()
	NewMux().ServeHTTP(rec, req)
	if rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("status %d, want 405", rec.Code)
	}
}

type fakeClock struct {
	mu sync.Mutex
	t  time.Time
}

func (c *fakeClock) Now() time.Time {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.t
}

func (c *fakeClock) Advance(d time.Duration) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.t = c.t.Add(d)
}

func TestCircuitBreakerFullLifecycleDrill(t *testing.T) {
	var upstreamStatus atomic.Int32
	upstreamStatus.Store(http.StatusOK)
	var upstreamCalls atomic.Int32
	var lastTraceID atomic.Value
	var lastTraceparent atomic.Value

	sust := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		upstreamCalls.Add(1)
		lastTraceID.Store(r.Header.Get("X-Trace-Id"))
		lastTraceparent.Store(r.Header.Get("traceparent"))
		if upstreamStatus.Load() != http.StatusOK {
			w.WriteHeader(int(upstreamStatus.Load()))
			_, _ = w.Write([]byte(`{"detail":"upstream down"}`))
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{"neighborhood":{"id":"riverside","name":"Riverside"},"airQuality":{"index":62,"band":"Satisfactory"},"heatRisk":"moderate"}`))
	}))
	defer sust.Close()

	clk := &fakeClock{t: time.Date(2027, 1, 1, 12, 0, 0, 0, time.UTC)}
	var logBuf bytes.Buffer
	logger := slog.New(slog.NewJSONHandler(&logBuf, &slog.HandlerOptions{Level: slog.LevelInfo}))

	mux := NewMuxWithConfig(Config{
		SustainabilityURL:     sust.URL,
		SustainabilityTimeout: 500 * time.Millisecond,
		CBFailureThreshold:    3,
		CBSuccessThreshold:    2,
		CBHalfOpenMaxCalls:    2,
		CBOpenTimeout:         10 * time.Second,
		CBCacheTTL:            5 * time.Minute,
		Now:                   clk.Now,
		Logger:                logger,
	})

	// 1. Healthy call: source == "live", degraded == false, trace headers propagated.
	tp := "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
	rec, body := getMux(t, mux, "/api/v1/routes?from=riverside&to=green-park", map[string]string{
		"X-Trace-Id":  "trace-healthy-1",
		"traceparent": tp,
	})
	if rec.Code != http.StatusOK {
		t.Fatalf("healthy status = %d", rec.Code)
	}
	aq := body["airQuality"].(map[string]any)
	if aq["source"] != "live" || aq["degraded"] != false || aq["circuitState"] != "closed" || aq["band"] != "Satisfactory" {
		t.Fatalf("unexpected healthy airQuality: %+v", aq)
	}
	if body["degraded"] != false || body["traceId"] != "trace-healthy-1" {
		t.Fatalf("unexpected top-level healthy fields: degraded=%v traceId=%v", body["degraded"], body["traceId"])
	}
	if lastTraceID.Load() != "trace-healthy-1" || lastTraceparent.Load() != tp {
		t.Fatalf("trace headers not propagated: X-Trace-Id=%v traceparent=%v", lastTraceID.Load(), lastTraceparent.Load())
	}

	// 2. Repeated 503s trip breaker CLOSED -> OPEN while serving cached air quality.
	upstreamStatus.Store(http.StatusServiceUnavailable)
	for i := 1; i <= 3; i++ {
		rec, body = getMux(t, mux, "/api/v1/routes?from=riverside&to=green-park", map[string]string{
			"X-Trace-Id": "trace-fail-" + string(rune('0'+i)),
		})
		if rec.Code != http.StatusOK {
			t.Fatalf("fail #%d status = %d", i, rec.Code)
		}
		aq = body["airQuality"].(map[string]any)
		if aq["source"] != "cache" || aq["degraded"] != true || body["degraded"] != true {
			t.Fatalf("fail #%d expected cached degraded response, got %+v", i, aq)
		}
	}
	if aq["circuitState"] != "open" {
		t.Fatalf("expected circuitState=open after 3 failures, got %v", aq["circuitState"])
	}

	// /readyz stays HTTP 200 ready, but reports degraded=true.
	rRec, rBody := getMux(t, mux, "/readyz", nil)
	if rRec.Code != http.StatusOK || rBody["status"] != "ready" || rBody["degraded"] != true {
		t.Fatalf("unexpected /readyz while open: %d %+v", rRec.Code, rBody)
	}
	// /api/v1/circuit reports state=open.
	cRec, cBody := getMux(t, mux, "/api/v1/circuit", nil)
	circuitSnap := cBody["circuit"].(map[string]any)
	if cRec.Code != http.StatusOK || circuitSnap["state"] != "open" {
		t.Fatalf("unexpected /api/v1/circuit while open: %d %+v", cRec.Code, cBody)
	}

	// 3. While OPEN, subsequent requests serve cache with ZERO upstream calls.
	callsBeforeOpen := upstreamCalls.Load()
	for i := 0; i < 3; i++ {
		_, body = getMux(t, mux, "/api/v1/routes?from=riverside&to=green-park", map[string]string{"X-Trace-Id": "trace-open"})
		aq = body["airQuality"].(map[string]any)
		if aq["source"] != "cache" || aq["circuitState"] != "open" {
			t.Fatalf("open request #%d got %+v", i, aq)
		}
	}
	if upstreamCalls.Load() != callsBeforeOpen {
		t.Fatalf("upstream called while breaker was OPEN: before=%d after=%d", callsBeforeOpen, upstreamCalls.Load())
	}

	// 4. Cold-cache route while OPEN returns route with source="unavailable", degraded=true.
	_, body = getMux(t, mux, "/api/v1/routes?from=market-square&to=green-park", nil)
	aq = body["airQuality"].(map[string]any)
	if aq["source"] != "unavailable" || aq["degraded"] != true || body["degraded"] != true {
		t.Fatalf("cold-cache degraded got %+v", aq)
	}

	// 5. Advance past OpenTimeout: half-open probe fails -> reopens immediately (OPEN -> HALF_OPEN -> OPEN).
	clk.Advance(11 * time.Second)
	_, body = getMux(t, mux, "/api/v1/routes?from=riverside&to=green-park", map[string]string{"X-Trace-Id": "trace-probe-fail"})
	aq = body["airQuality"].(map[string]any)
	if aq["source"] != "cache" || aq["circuitState"] != "open" {
		t.Fatalf("failed half-open probe should reopen breaker, got %+v", aq)
	}

	// 6. Upstream recovers; advance past OpenTimeout; 2 successful probes close the breaker (HALF_OPEN -> CLOSED).
	upstreamStatus.Store(http.StatusOK)
	clk.Advance(11 * time.Second)
	_, body1 := getMux(t, mux, "/api/v1/routes?from=riverside&to=green-park", map[string]string{"X-Trace-Id": "trace-recover-1"})
	aq1 := body1["airQuality"].(map[string]any)
	if aq1["source"] != "live" || aq1["degraded"] != false || aq1["circuitState"] != "half-open" {
		t.Fatalf("first recovery probe expected live+half-open, got %+v", aq1)
	}
	_, body2 := getMux(t, mux, "/api/v1/routes?from=riverside&to=green-park", map[string]string{"X-Trace-Id": "trace-recover-2"})
	aq2 := body2["airQuality"].(map[string]any)
	if aq2["source"] != "live" || aq2["degraded"] != false || aq2["circuitState"] != "closed" {
		t.Fatalf("second recovery probe expected live+closed, got %+v", aq2)
	}

	// Verify structured JSON transition logs recorded CLOSED->OPEN, OPEN->HALF-OPEN, HALF-OPEN->OPEN, HALF-OPEN->CLOSED.
	logs := logBuf.String()
	for _, want := range []string{
		`"event":"circuit_breaker_transition"`,
		`"from":"CLOSED","to":"OPEN"`,
		`"from":"OPEN","to":"HALF-OPEN"`,
		`"from":"HALF-OPEN","to":"OPEN"`,
		`"from":"HALF-OPEN","to":"CLOSED"`,
		`"traceId":"trace-fail-3"`,
		`"traceId":"trace-recover-2"`,
	} {
		if !strings.Contains(logs, want) {
			t.Fatalf("missing structured transition log %s in:\n%s", want, logs)
		}
	}
}

func TestCircuitBreakerTimeoutTripsBreaker(t *testing.T) {
	slow := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		select {
		case <-time.After(300 * time.Millisecond):
		case <-r.Context().Done():
		}
	}))
	defer slow.Close()

	mux := NewMuxWithConfig(Config{
		SustainabilityURL:     slow.URL,
		SustainabilityTimeout: 40 * time.Millisecond,
		CBFailureThreshold:    2,
		CBSuccessThreshold:    1,
		CBOpenTimeout:         5 * time.Second,
	})

	_, b1 := getMux(t, mux, "/api/v1/routes?from=riverside&to=green-park", nil)
	_, b2 := getMux(t, mux, "/api/v1/routes?from=riverside&to=green-park", nil)
	aq1 := b1["airQuality"].(map[string]any)
	aq2 := b2["airQuality"].(map[string]any)
	if aq1["source"] != "unavailable" || aq2["source"] != "unavailable" || aq2["circuitState"] != "open" {
		t.Fatalf("timeouts should trip breaker to open with unavailable fallback: b1=%+v b2=%+v", aq1, aq2)
	}
}
