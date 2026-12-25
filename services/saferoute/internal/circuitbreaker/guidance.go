package circuitbreaker

import (
	"context"
	"time"
)

// Source names where a guidance response came from.
const (
	SourceSustainability = "sustainability"
	SourceCache          = "cache"
	SourceDegraded       = "degraded"
)

// Guidance is the response SafeRoute returns for a Sustainability lookup.
type Guidance struct {
	Key      string `json:"key"`
	Body     string `json:"body"`
	Source   string `json:"source"`
	Degraded bool   `json:"degraded"`
	State    string `json:"circuitState"`
}

// GuidanceClient calls Sustainability through the breaker and falls back to
// cached guidance, then to a static degraded response.
type GuidanceClient struct {
	Breaker *Breaker
	Cache   Cache
	TTL     time.Duration
	// StaticFallback is returned when Sustainability fails and the cache has no entry.
	StaticFallback string
}

// Fetch calls sustainability for key. It never returns an error to the caller:
// failures produce cached guidance when available, otherwise the static fallback,
// both marked degraded.
func (g *GuidanceClient) Fetch(ctx context.Context, key string, sustainability func(context.Context) (string, error)) Guidance {
	var body string
	err := g.Breaker.Do(func() error {
		v, e := sustainability(ctx)
		body = v
		return e
	})
	if err == nil {
		if g.Cache != nil {
			_ = g.Cache.Set(ctx, key, body, g.TTL)
		}
		return Guidance{Key: key, Body: body, Source: SourceSustainability, State: g.Breaker.State().String()}
	}
	if g.Cache != nil {
		if cached, cerr := g.Cache.Get(ctx, key); cerr == nil {
			return Guidance{Key: key, Body: cached, Source: SourceCache, Degraded: true, State: g.Breaker.State().String()}
		}
	}
	return Guidance{Key: key, Body: g.StaticFallback, Source: SourceDegraded, Degraded: true, State: g.Breaker.State().String()}
}
