package circuitbreaker

import (
	"context"
	"errors"
	"sync"
	"testing"
	"time"
)

type fakeClock struct {
	mu sync.Mutex
	t  time.Time
}

func newClock() *fakeClock { return &fakeClock{t: time.Date(2026, 12, 25, 12, 0, 0, 0, time.UTC)} }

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

var errDownstream = errors.New("sustainability unavailable")

func fail() error { return errDownstream }
func ok() error   { return nil }

func newTestBreaker(c *fakeClock) *Breaker {
	return New(Settings{FailureThreshold: 3, SuccessThreshold: 2, OpenTimeout: 10 * time.Second, Now: c.Now})
}

func TestClosedToOpenToHalfOpenToClosed(t *testing.T) {
	c := newClock()
	b := newTestBreaker(c)

	if b.State() != StateClosed {
		t.Fatalf("initial state = %v, want closed", b.State())
	}
	// Two failures then a success: still closed, failure count resets.
	_ = b.Do(fail)
	_ = b.Do(fail)
	_ = b.Do(ok)
	_ = b.Do(fail)
	_ = b.Do(fail)
	if b.State() != StateClosed {
		t.Fatalf("after non-consecutive failures state = %v, want closed", b.State())
	}
	// Third consecutive failure opens the breaker.
	if err := b.Do(fail); !errors.Is(err, errDownstream) {
		t.Fatalf("Do error = %v, want downstream error", err)
	}
	if b.State() != StateOpen {
		t.Fatalf("state = %v, want open", b.State())
	}

	// Open: calls fail fast and fn is not executed.
	called := false
	err := b.Do(func() error { called = true; return nil })
	if !errors.Is(err, ErrOpen) || called {
		t.Fatalf("open breaker: err=%v called=%v, want ErrOpen and fn not called", err, called)
	}

	// Before the timeout the breaker stays open.
	c.Advance(9 * time.Second)
	if b.State() != StateOpen {
		t.Fatalf("state before timeout = %v, want open", b.State())
	}
	// After the timeout it becomes half-open.
	c.Advance(1 * time.Second)
	if b.State() != StateHalfOpen {
		t.Fatalf("state after timeout = %v, want half-open", b.State())
	}

	// Two trial successes close it.
	_ = b.Do(ok)
	if b.State() != StateHalfOpen {
		t.Fatalf("state after one half-open success = %v, want half-open", b.State())
	}
	_ = b.Do(ok)
	if b.State() != StateClosed {
		t.Fatalf("state after two half-open successes = %v, want closed", b.State())
	}

	want := [][2]State{{StateClosed, StateOpen}, {StateOpen, StateHalfOpen}, {StateHalfOpen, StateClosed}}
	got := b.Transitions()
	if len(got) != len(want) {
		t.Fatalf("transitions = %v, want %d", got, len(want))
	}
	for i, w := range want {
		if got[i].From != w[0] || got[i].To != w[1] {
			t.Errorf("transition %d = %v -> %v, want %v -> %v", i, got[i].From, got[i].To, w[0], w[1])
		}
	}
}

func TestHalfOpenFailureReopens(t *testing.T) {
	c := newClock()
	b := newTestBreaker(c)
	for i := 0; i < 3; i++ {
		_ = b.Do(fail)
	}
	c.Advance(10 * time.Second)
	if b.State() != StateHalfOpen {
		t.Fatalf("state = %v, want half-open", b.State())
	}
	_ = b.Do(ok)
	_ = b.Do(fail)
	if b.State() != StateOpen {
		t.Fatalf("state after half-open failure = %v, want open", b.State())
	}
	// The open timeout restarts from the reopening.
	c.Advance(5 * time.Second)
	if b.State() != StateOpen {
		t.Fatalf("state = %v, want still open", b.State())
	}
	c.Advance(5 * time.Second)
	if b.State() != StateHalfOpen {
		t.Fatalf("state = %v, want half-open again", b.State())
	}
}

func TestHalfOpenLimitsTrialCalls(t *testing.T) {
	c := newClock()
	b := New(Settings{FailureThreshold: 1, SuccessThreshold: 3, HalfOpenMaxCalls: 1, OpenTimeout: time.Second, Now: c.Now})
	_ = b.Do(fail)
	c.Advance(time.Second)

	release := make(chan struct{})
	started := make(chan struct{})
	done := make(chan struct{})
	go func() {
		defer close(done)
		_ = b.Do(func() error { close(started); <-release; return nil })
	}()
	<-started
	if err := b.Do(ok); !errors.Is(err, ErrOpen) {
		t.Fatalf("second concurrent half-open call err = %v, want ErrOpen", err)
	}
	close(release)
	<-done
}

func TestDefaultsAndStateNames(t *testing.T) {
	b := New(Settings{})
	if b.failureThreshold != 3 || b.successThreshold != 2 || b.halfOpenMaxCalls != 2 || b.openTimeout != 30*time.Second {
		t.Fatalf("defaults not applied: %+v", b)
	}
	for s, want := range map[State]string{StateClosed: "closed", StateOpen: "open", StateHalfOpen: "half-open", State(9): "unknown"} {
		if s.String() != want {
			t.Errorf("State(%d).String() = %q, want %q", s, s.String(), want)
		}
	}
}

func TestConcurrentUse(t *testing.T) {
	b := New(Settings{FailureThreshold: 5, OpenTimeout: time.Millisecond})
	var wg sync.WaitGroup
	for i := 0; i < 50; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			for j := 0; j < 100; j++ {
				if (i+j)%3 == 0 {
					_ = b.Do(fail)
				} else {
					_ = b.Do(ok)
				}
				_ = b.State()
			}
		}(i)
	}
	wg.Wait()
}

func TestMemoryCacheExpiry(t *testing.T) {
	c := newClock()
	m := NewMemoryCache(c.Now)
	ctx := context.Background()
	if _, err := m.Get(ctx, "missing"); !errors.Is(err, ErrCacheMiss) {
		t.Fatalf("missing key err = %v, want ErrCacheMiss", err)
	}
	_ = m.Set(ctx, "k", "v", time.Minute)
	if v, err := m.Get(ctx, "k"); err != nil || v != "v" {
		t.Fatalf("Get = %q, %v", v, err)
	}
	c.Advance(time.Minute)
	if _, err := m.Get(ctx, "k"); !errors.Is(err, ErrCacheMiss) {
		t.Fatalf("expired key err = %v, want ErrCacheMiss", err)
	}
	_ = m.Set(ctx, "forever", "v", 0)
	c.Advance(24 * time.Hour)
	if v, err := m.Get(ctx, "forever"); err != nil || v != "v" {
		t.Fatalf("no-expiry key = %q, %v", v, err)
	}
	if NewMemoryCache(nil).now == nil {
		t.Fatal("nil clock should default to time.Now")
	}
}

// fakeRedis is an offline stand-in for Azure Managed Redis.
type fakeRedis struct {
	mu    sync.Mutex
	data  map[string]string
	down  bool
	keys  []string
	calls int
}

func (f *fakeRedis) Get(_ context.Context, key string) (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.calls++
	if f.down {
		return "", errors.New("redis unavailable")
	}
	v, ok := f.data[key]
	if !ok {
		return "", ErrCacheMiss
	}
	return v, nil
}

func (f *fakeRedis) Set(_ context.Context, key, value string, _ time.Duration) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.down {
		return errors.New("redis unavailable")
	}
	if f.data == nil {
		f.data = map[string]string{}
	}
	f.data[key] = value
	f.keys = append(f.keys, key)
	return nil
}

func TestRedisCachePrefixesKeys(t *testing.T) {
	r := &fakeRedis{}
	c := NewRedisCache(r, "gm:guidance:")
	ctx := context.Background()
	if err := c.Set(ctx, "riverside", "cached", time.Minute); err != nil {
		t.Fatal(err)
	}
	if len(r.keys) != 1 || r.keys[0] != "gm:guidance:riverside" {
		t.Fatalf("stored keys = %v", r.keys)
	}
	if v, err := c.Get(ctx, "riverside"); err != nil || v != "cached" {
		t.Fatalf("Get = %q, %v", v, err)
	}
}

func TestTieredCacheFallsBackToMemoryWhenRedisDown(t *testing.T) {
	ctx := context.Background()
	r := &fakeRedis{}
	mem := NewMemoryCache(nil)
	tiered := NewTieredCache(NewRedisCache(r, "gm:"), mem)

	_ = tiered.Set(ctx, "a", "from-both", time.Minute)
	r.down = true
	if v, err := tiered.Get(ctx, "a"); err != nil || v != "from-both" {
		t.Fatalf("fallback Get = %q, %v", v, err)
	}
	// Writes while Redis is down still land in memory.
	if err := tiered.Set(ctx, "b", "memory-only", time.Minute); err != nil {
		t.Fatalf("Set with Redis down = %v", err)
	}
	if v, err := tiered.Get(ctx, "b"); err != nil || v != "memory-only" {
		t.Fatalf("Get b = %q, %v", v, err)
	}
	if _, err := tiered.Get(ctx, "none"); !errors.Is(err, ErrCacheMiss) {
		t.Fatalf("missing err = %v", err)
	}
}

func TestTieredCacheCopiesPrimaryHitsAndReportsTotalFailure(t *testing.T) {
	ctx := context.Background()
	r := &fakeRedis{data: map[string]string{"gm:x": "redis-value"}}
	mem := NewMemoryCache(nil)
	tiered := NewTieredCache(NewRedisCache(r, "gm:"), mem)
	if v, _ := tiered.Get(ctx, "x"); v != "redis-value" {
		t.Fatalf("Get x = %q", v)
	}
	if v, err := mem.Get(ctx, "x"); err != nil || v != "redis-value" {
		t.Fatalf("primary hit not copied to memory: %q %v", v, err)
	}

	r.down = true
	both := NewTieredCache(NewRedisCache(r, "gm:"), failingCache{})
	if err := both.Set(ctx, "y", "v", 0); err == nil {
		t.Fatal("Set should fail when every cache fails")
	}
	only := NewTieredCache(nil, nil)
	if _, err := only.Get(ctx, "y"); !errors.Is(err, ErrCacheMiss) {
		t.Fatalf("empty tiered Get err = %v", err)
	}
	if err := only.Set(ctx, "y", "v", 0); err != nil {
		t.Fatalf("empty tiered Set err = %v", err)
	}
}

type failingCache struct{}

func (failingCache) Get(context.Context, string) (string, error) { return "", errors.New("down") }
func (failingCache) Set(context.Context, string, string, time.Duration) error {
	return errors.New("down")
}

func TestGuidanceFallsBackGracefully(t *testing.T) {
	ctx := context.Background()
	c := newClock()
	b := newTestBreaker(c)
	r := &fakeRedis{}
	client := &GuidanceClient{
		Breaker:        b,
		Cache:          NewTieredCache(NewRedisCache(r, "gm:guidance:"), NewMemoryCache(c.Now)),
		TTL:            time.Hour,
		StaticFallback: "General guidance: prefer low-traffic routes and check local air quality updates.",
	}

	live := client.Fetch(ctx, "riverside", func(context.Context) (string, error) { return "Riverside path is clear.", nil })
	if live.Source != SourceSustainability || live.Degraded || live.Body != "Riverside path is clear." || live.State != "closed" {
		t.Fatalf("live = %+v", live)
	}

	down := func(context.Context) (string, error) { return "", errDownstream }
	// Failures before the breaker opens still return cached guidance.
	g := client.Fetch(ctx, "riverside", down)
	if g.Source != SourceCache || !g.Degraded || g.Body != "Riverside path is clear." {
		t.Fatalf("cached fallback = %+v", g)
	}
	client.Fetch(ctx, "riverside", down)
	g = client.Fetch(ctx, "riverside", down)
	if b.State() != StateOpen || g.State != "open" || g.Source != SourceCache {
		t.Fatalf("after opening: state=%v guidance=%+v", b.State(), g)
	}

	// Open breaker: Sustainability is not called, cached value is served.
	called := false
	g = client.Fetch(ctx, "riverside", func(context.Context) (string, error) { called = true; return "x", nil })
	if called || g.Source != SourceCache {
		t.Fatalf("open breaker called downstream=%v guidance=%+v", called, g)
	}

	// Unknown key with nothing cached: static degraded response.
	g = client.Fetch(ctx, "unknown", down)
	if g.Source != SourceDegraded || !g.Degraded || g.Body != client.StaticFallback {
		t.Fatalf("static fallback = %+v", g)
	}

	// Redis outage: in-memory copy still serves the cached guidance.
	r.down = true
	g = client.Fetch(ctx, "riverside", down)
	if g.Source != SourceCache || g.Body != "Riverside path is clear." {
		t.Fatalf("memory fallback during Redis outage = %+v", g)
	}

	// Recovery: half-open trials succeed and the breaker closes.
	c.Advance(10 * time.Second)
	up := func(context.Context) (string, error) { return "Riverside path reopened.", nil }
	client.Fetch(ctx, "riverside", up)
	g = client.Fetch(ctx, "riverside", up)
	if g.Source != SourceSustainability || g.Degraded || b.State() != StateClosed || g.State != "closed" {
		t.Fatalf("recovery: state=%v guidance=%+v", b.State(), g)
	}
}

func TestGuidanceWithoutCache(t *testing.T) {
	b := New(Settings{FailureThreshold: 1})
	client := &GuidanceClient{Breaker: b, StaticFallback: "static"}
	g := client.Fetch(context.Background(), "k", func(context.Context) (string, error) { return "", errDownstream })
	if g.Source != SourceDegraded || g.Body != "static" || g.State != "open" {
		t.Fatalf("guidance = %+v", g)
	}
}
