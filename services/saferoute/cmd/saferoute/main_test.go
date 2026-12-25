package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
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
