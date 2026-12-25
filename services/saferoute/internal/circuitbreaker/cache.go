package circuitbreaker

import (
	"context"
	"errors"
	"sync"
	"time"
)

// ErrCacheMiss is returned by a Cache when the key is absent or expired.
var ErrCacheMiss = errors.New("cache miss")

// Cache stores Sustainability responses for fallback. Implementations must be safe for concurrent use.
type Cache interface {
	Get(ctx context.Context, key string) (string, error)
	Set(ctx context.Context, key, value string, ttl time.Duration) error
}

// MemoryCache is an in-process cache with per-entry expiry. It is the fallback
// when Azure Managed Redis is not configured or not reachable.
type MemoryCache struct {
	mu      sync.Mutex
	entries map[string]memoryEntry
	now     func() time.Time
}

type memoryEntry struct {
	value     string
	expiresAt time.Time
}

// NewMemoryCache creates an empty in-memory cache. A nil clock uses time.Now.
func NewMemoryCache(now func() time.Time) *MemoryCache {
	if now == nil {
		now = time.Now
	}
	return &MemoryCache{entries: map[string]memoryEntry{}, now: now}
}

// Get returns the cached value or ErrCacheMiss.
func (m *MemoryCache) Get(_ context.Context, key string) (string, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	e, ok := m.entries[key]
	if !ok {
		return "", ErrCacheMiss
	}
	if !e.expiresAt.IsZero() && !m.now().Before(e.expiresAt) {
		delete(m.entries, key)
		return "", ErrCacheMiss
	}
	return e.value, nil
}

// Set stores a value. A ttl of zero or less means no expiry.
func (m *MemoryCache) Set(_ context.Context, key, value string, ttl time.Duration) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	e := memoryEntry{value: value}
	if ttl > 0 {
		e.expiresAt = m.now().Add(ttl)
	}
	m.entries[key] = e
	return nil
}

// RedisClient is the minimal command surface a Redis client must provide.
// The Azure Managed Redis client (Microsoft Entra ID authentication, no access
// keys) is adapted to this interface when the data tier is enabled.
type RedisClient interface {
	// Get returns the value, or an error. Return ErrCacheMiss when the key does not exist.
	Get(ctx context.Context, key string) (string, error)
	// Set stores the value with the given TTL.
	Set(ctx context.Context, key, value string, ttl time.Duration) error
}

// RedisCache adapts a RedisClient to Cache.
type RedisCache struct {
	client RedisClient
	prefix string
}

// NewRedisCache wraps a Redis client. Keys are stored with the given prefix.
func NewRedisCache(client RedisClient, prefix string) *RedisCache {
	return &RedisCache{client: client, prefix: prefix}
}

// Get reads the prefixed key.
func (r *RedisCache) Get(ctx context.Context, key string) (string, error) {
	return r.client.Get(ctx, r.prefix+key)
}

// Set writes the prefixed key.
func (r *RedisCache) Set(ctx context.Context, key, value string, ttl time.Duration) error {
	return r.client.Set(ctx, r.prefix+key, value, ttl)
}

// TieredCache writes to and reads from a primary cache (Azure Managed Redis),
// and falls back to a secondary cache (in-memory) when the primary errors.
// Successful primary reads are copied into the secondary so a later Redis
// outage still has a local copy.
type TieredCache struct {
	Primary   Cache
	Secondary Cache
}

// NewTieredCache pairs a primary and a secondary cache.
func NewTieredCache(primary, secondary Cache) *TieredCache {
	return &TieredCache{Primary: primary, Secondary: secondary}
}

// Get reads the primary, then the secondary. ErrCacheMiss from the primary is
// not an error; other primary errors fall through to the secondary.
func (t *TieredCache) Get(ctx context.Context, key string) (string, error) {
	if t.Primary != nil {
		v, err := t.Primary.Get(ctx, key)
		if err == nil {
			if t.Secondary != nil {
				_ = t.Secondary.Set(ctx, key, v, 0)
			}
			return v, nil
		}
	}
	if t.Secondary != nil {
		return t.Secondary.Get(ctx, key)
	}
	return "", ErrCacheMiss
}

// Set writes to both caches. It fails only when every configured cache fails.
func (t *TieredCache) Set(ctx context.Context, key, value string, ttl time.Duration) error {
	var errs []error
	wrote := false
	for _, c := range []Cache{t.Primary, t.Secondary} {
		if c == nil {
			continue
		}
		if err := c.Set(ctx, key, value, ttl); err != nil {
			errs = append(errs, err)
			continue
		}
		wrote = true
	}
	if !wrote && len(errs) > 0 {
		return errors.Join(errs...)
	}
	return nil
}
