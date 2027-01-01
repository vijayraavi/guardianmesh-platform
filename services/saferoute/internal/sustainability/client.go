// Package sustainability is SafeRoute's HTTP client for the Sustainability service,
// wrapped with circuit-breaker protection, caching, and trace-context propagation (AB#962).
package sustainability

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/vijayraavi/guardianmesh-platform/services/saferoute/internal/circuitbreaker"
)

// Air-quality enrichment sources returned on SafeRoute responses.
const (
	SourceLive        = "live"
	SourceCache       = "cache"
	SourceUnavailable = "unavailable"
)

type traceContextKey struct{}
type traceparentContextKey struct{}

// WithTraceHeaders attaches X-Trace-Id and optional W3C traceparent to ctx.
func WithTraceHeaders(ctx context.Context, traceID, traceparent string) context.Context {
	if traceID != "" {
		ctx = context.WithValue(ctx, traceContextKey{}, traceID)
	}
	if traceparent != "" {
		ctx = context.WithValue(ctx, traceparentContextKey{}, traceparent)
	}
	return ctx
}

// TraceIDFromContext extracts X-Trace-Id from ctx, or returns "".
func TraceIDFromContext(ctx context.Context) string {
	if ctx == nil {
		return ""
	}
	if v, ok := ctx.Value(traceContextKey{}).(string); ok {
		return v
	}
	return ""
}

// TraceparentFromContext extracts W3C traceparent from ctx, or returns "".
func TraceparentFromContext(ctx context.Context) string {
	if ctx == nil {
		return ""
	}
	if v, ok := ctx.Value(traceparentContextKey{}).(string); ok {
		return v
	}
	return ""
}

// AirQuality is the enriched air-quality and heat block attached to SafeRoute responses.
type AirQuality struct {
	Neighborhood string `json:"neighborhood"`
	Index        int    `json:"index,omitempty"`
	Band         string `json:"band,omitempty"`
	HeatRisk     string `json:"heatRisk,omitempty"`
	Source       string `json:"source"`
	Degraded     bool   `json:"degraded"`
	CircuitState string `json:"circuitState"`
	Note         string `json:"note,omitempty"`
}

// cachedPayload is what gets persisted in Redis or in-memory cache.
type cachedPayload struct {
	Neighborhood string `json:"neighborhood"`
	Index        int    `json:"index"`
	Band         string `json:"band"`
	HeatRisk     string `json:"heatRisk,omitempty"`
}

// upstreamResponse matches GET /api/v1/guidance/{neighborhood} on Sustainability.
type upstreamResponse struct {
	Neighborhood struct {
		ID   string `json:"id"`
		Name string `json:"name"`
	} `json:"neighborhood"`
	AirQuality *struct {
		Index int    `json:"index"`
		Band  string `json:"band"`
	} `json:"airQuality"`
	HeatRisk string `json:"heatRisk"`
}

// Client fetches neighborhood air-quality guidance from Sustainability through a circuit breaker.
type Client struct {
	baseURL    string
	httpClient *http.Client
	breaker    *circuitbreaker.Breaker
	cache      circuitbreaker.Cache
	cacheTTL   time.Duration
}

// NewClient constructs a Sustainability HTTP client protected by breaker and cache.
func NewClient(baseURL string, timeout time.Duration, breaker *circuitbreaker.Breaker, cache circuitbreaker.Cache, cacheTTL time.Duration) *Client {
	if timeout <= 0 {
		timeout = 800 * time.Millisecond
	}
	if cacheTTL <= 0 {
		cacheTTL = 5 * time.Minute
	}
	return &Client{
		baseURL:    strings.TrimRight(strings.TrimSpace(baseURL), "/"),
		httpClient: &http.Client{Timeout: timeout},
		breaker:    breaker,
		cache:      cache,
		cacheTTL:   cacheTTL,
	}
}

// Configured reports whether SUSTAINABILITY_URL is set.
func (c *Client) Configured() bool {
	return c.baseURL != ""
}

// GetAirQuality fetches live air-quality guidance for a neighborhood through the circuit breaker.
// On upstream failure or open circuit, it serves cached guidance (source="cache", degraded=true)
// or falls back to source="unavailable", degraded=true without failing the caller's route request.
func (c *Client) GetAirQuality(ctx context.Context, neighborhood string) AirQuality {
	key := strings.ToLower(strings.TrimSpace(neighborhood))
	if !c.Configured() {
		return AirQuality{
			Neighborhood: key,
			Source:       SourceUnavailable,
			Degraded:     true,
			CircuitState: c.breaker.State().String(),
			Note:         "SUSTAINABILITY_URL is not configured; returning route without live air-quality enrichment.",
		}
	}

	var fetched cachedPayload
	err := c.breaker.DoContext(ctx, func(callCtx context.Context) error {
		p, e := c.fetchUpstream(callCtx, key)
		if e != nil {
			return e
		}
		fetched = p
		return nil
	})

	if err == nil {
		if c.cache != nil {
			if raw, merr := json.Marshal(fetched); merr == nil {
				_ = c.cache.Set(ctx, key, string(raw), c.cacheTTL)
			}
		}
		return AirQuality{
			Neighborhood: fetched.Neighborhood,
			Index:        fetched.Index,
			Band:         fetched.Band,
			HeatRisk:     fetched.HeatRisk,
			Source:       SourceLive,
			Degraded:     false,
			CircuitState: c.breaker.State().String(),
		}
	}

	state := c.breaker.State().String()
	if c.cache != nil {
		if raw, cerr := c.cache.Get(ctx, key); cerr == nil {
			var cached cachedPayload
			if uerr := json.Unmarshal([]byte(raw), &cached); uerr == nil {
				return AirQuality{
					Neighborhood: cached.Neighborhood,
					Index:        cached.Index,
					Band:         cached.Band,
					HeatRisk:     cached.HeatRisk,
					Source:       SourceCache,
					Degraded:     true,
					CircuitState: state,
					Note:         "Sustainability unavailable; serving cached air-quality guidance.",
				}
			}
		}
	}

	return AirQuality{
		Neighborhood: key,
		Source:       SourceUnavailable,
		Degraded:     true,
		CircuitState: state,
		Note:         "Sustainability unavailable and no cached air-quality guidance exists; route still returned.",
	}
}

func (c *Client) fetchUpstream(ctx context.Context, neighborhood string) (cachedPayload, error) {
	endpoint := fmt.Sprintf("%s/api/v1/guidance/%s", c.baseURL, url.PathEscape(neighborhood))
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return cachedPayload{}, err
	}
	req.Header.Set("Accept", "application/json")
	if tid := TraceIDFromContext(ctx); tid != "" {
		req.Header.Set("X-Trace-Id", tid)
	}
	if tp := TraceparentFromContext(ctx); tp != "" {
		req.Header.Set("traceparent", tp)
	}

	resp, err := c.httpClient.Do(req)
	if err != nil {
		return cachedPayload{}, err
	}
	defer resp.Body.Close()

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 1024))
		return cachedPayload{}, fmt.Errorf("sustainability returned HTTP %d", resp.StatusCode)
	}

	var parsed upstreamResponse
	if err := json.NewDecoder(io.LimitReader(resp.Body, 64*1024)).Decode(&parsed); err != nil {
		return cachedPayload{}, fmt.Errorf("decode sustainability response: %w", err)
	}
	if parsed.AirQuality == nil {
		return cachedPayload{}, fmt.Errorf("sustainability response missing airQuality block")
	}
	nb := parsed.Neighborhood.ID
	if nb == "" {
		nb = neighborhood
	}
	return cachedPayload{
		Neighborhood: nb,
		Index:        parsed.AirQuality.Index,
		Band:         parsed.AirQuality.Band,
		HeatRisk:     parsed.HeatRisk,
	}, nil
}
