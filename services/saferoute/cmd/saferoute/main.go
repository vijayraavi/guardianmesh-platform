// SafeRoute service (AB#925, AB#936, AB#962): safer, cleaner-air routing between
// neighborhoods, enriching routes with live Sustainability air-quality guidance
// protected by a circuit breaker and tiered cache (Redis when REDIS_URL is set,
// with automatic in-memory fallback). Standard library only.
package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/vijayraavi/guardianmesh-platform/services/saferoute/internal/cache"
	"github.com/vijayraavi/guardianmesh-platform/services/saferoute/internal/circuitbreaker"
	"github.com/vijayraavi/guardianmesh-platform/services/saferoute/internal/routes"
	"github.com/vijayraavi/guardianmesh-platform/services/saferoute/internal/sustainability"
)

const (
	serviceName    = "saferoute"
	serviceVersion = "0.2.0"
)

// Config holds runtime configuration for SafeRoute and its Sustainability circuit breaker.
type Config struct {
	Port                    string
	SustainabilityURL       string
	SustainabilityTimeout   time.Duration
	CBFailureThreshold      int
	CBSuccessThreshold      int
	CBHalfOpenMaxCalls      int
	CBOpenTimeout           time.Duration
	CBCacheTTL              time.Duration
	RedisURL                string
	Now                     func() time.Time
	Logger                  *slog.Logger
}

// DefaultConfig returns sensible local/production defaults.
func DefaultConfig() Config {
	return Config{
		Port:                  "8080",
		SustainabilityTimeout: 800 * time.Millisecond,
		CBFailureThreshold:    3,
		CBSuccessThreshold:    2,
		CBHalfOpenMaxCalls:    2,
		CBOpenTimeout:         15 * time.Second,
		CBCacheTTL:            5 * time.Minute,
	}
}

// LoadConfigFromEnv reads SafeRoute configuration from environment variables.
func LoadConfigFromEnv() Config {
	cfg := DefaultConfig()
	if v := strings.TrimSpace(os.Getenv("PORT")); v != "" {
		cfg.Port = v
	}
	cfg.SustainabilityURL = strings.TrimSpace(os.Getenv("SUSTAINABILITY_URL"))
	if ms := parsePositiveInt(os.Getenv("SUSTAINABILITY_TIMEOUT_MS")); ms > 0 {
		cfg.SustainabilityTimeout = time.Duration(ms) * time.Millisecond
	}
	if n := parsePositiveInt(os.Getenv("CB_FAILURE_THRESHOLD")); n > 0 {
		cfg.CBFailureThreshold = n
	}
	if n := parsePositiveInt(os.Getenv("CB_SUCCESS_THRESHOLD")); n > 0 {
		cfg.CBSuccessThreshold = n
	}
	if n := parsePositiveInt(os.Getenv("CB_HALF_OPEN_MAX_CALLS")); n > 0 {
		cfg.CBHalfOpenMaxCalls = n
	} else {
		cfg.CBHalfOpenMaxCalls = cfg.CBSuccessThreshold
	}
	if d := parseDuration(os.Getenv("CB_OPEN_TIMEOUT")); d > 0 {
		cfg.CBOpenTimeout = d
	}
	if d := parseDuration(os.Getenv("CB_CACHE_TTL")); d > 0 {
		cfg.CBCacheTTL = d
	}
	cfg.RedisURL = strings.TrimSpace(os.Getenv("REDIS_URL"))
	return cfg
}

func parsePositiveInt(raw string) int {
	n, err := strconv.Atoi(strings.TrimSpace(raw))
	if err != nil || n <= 0 {
		return 0
	}
	return n
}

func parseDuration(raw string) time.Duration {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return 0
	}
	if d, err := time.ParseDuration(raw); err == nil && d > 0 {
		return d
	}
	if secs, err := strconv.Atoi(raw); err == nil && secs > 0 {
		return time.Duration(secs) * time.Second
	}
	return 0
}

func newTraceID() string {
	var b [8]byte
	if _, err := rand.Read(b[:]); err != nil {
		return strconv.FormatInt(time.Now().UnixNano(), 16)
	}
	return hex.EncodeToString(b[:])
}

func writeJSON(w http.ResponseWriter, status int, body any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(body)
}

// NewMux builds the HTTP routes using environment configuration. Exported for tests.
func NewMux() *http.ServeMux {
	return NewMuxWithConfig(LoadConfigFromEnv())
}

// NewMuxWithConfig builds the SafeRoute HTTP mux with explicit configuration and clock/logger injection.
func NewMuxWithConfig(cfg Config) *http.ServeMux {
	logger := cfg.Logger
	if logger == nil {
		logger = slog.New(slog.NewJSONHandler(os.Stderr, &slog.HandlerOptions{Level: slog.LevelInfo}))
	}
	now := cfg.Now
	if now == nil {
		now = time.Now
	}

	openTimeout := cfg.CBOpenTimeout
	if openTimeout <= 0 {
		openTimeout = 15 * time.Second
	}
	failureThreshold := cfg.CBFailureThreshold
	if failureThreshold <= 0 {
		failureThreshold = 3
	}
	successThreshold := cfg.CBSuccessThreshold
	if successThreshold <= 0 {
		successThreshold = 2
	}
	halfOpenMax := cfg.CBHalfOpenMaxCalls
	if halfOpenMax <= 0 {
		halfOpenMax = successThreshold
	}

	breaker := circuitbreaker.New(circuitbreaker.Settings{
		FailureThreshold: failureThreshold,
		SuccessThreshold: successThreshold,
		HalfOpenMaxCalls: halfOpenMax,
		OpenTimeout:      openTimeout,
		Now:              now,
		OnTransition: func(ctx context.Context, tr circuitbreaker.Transition) {
			logger.Warn("circuit breaker state transition",
				"event", "circuit_breaker_transition",
				"service", serviceName,
				"dependency", "sustainability",
				"from", strings.ToUpper(tr.From.String()),
				"to", strings.ToUpper(tr.To.String()),
				"traceId", sustainability.TraceIDFromContext(ctx),
				"failureThreshold", failureThreshold,
				"openTimeoutMs", openTimeout.Milliseconds(),
				"transitionAt", tr.At.UTC().Format(time.RFC3339Nano),
			)
		},
	})

	memCache := circuitbreaker.NewMemoryCache(now)
	var activeCache circuitbreaker.Cache = memCache
	cacheBackend := "memory"
	if cfg.RedisURL != "" {
		rc, err := cache.NewRESPClient(cfg.RedisURL, 500*time.Millisecond)
		if err != nil {
			logger.Warn("invalid REDIS_URL; using in-memory cache only",
				"event", "cache_config_fallback",
				"service", serviceName,
				"error", err.Error(),
			)
		} else {
			activeCache = circuitbreaker.NewTieredCache(
				circuitbreaker.NewRedisCache(rc, "saferoute:aq:"),
				memCache,
			)
			cacheBackend = "redis+memory"
		}
	}

	sustClient := sustainability.NewClient(
		cfg.SustainabilityURL,
		cfg.SustainabilityTimeout,
		breaker,
		activeCache,
		cfg.CBCacheTTL,
	)

	mux := http.NewServeMux()

	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok", "service": serviceName})
	})

	mux.HandleFunc("GET /readyz", func(w http.ResponseWriter, _ *http.Request) {
		if routes.Count() == 0 {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "not ready"})
			return
		}
		snap := breaker.Snapshot()
		// SafeRoute remains ready when Sustainability is down — serving routes with
		// cached/unavailable air-quality fallback is the whole point of the breaker.
		degraded := snap.State != circuitbreaker.StateClosed.String()
		writeJSON(w, http.StatusOK, map[string]any{
			"status":   "ready",
			"service":  serviceName,
			"dataset":  routes.Dataset,
			"routes":   routes.Count(),
			"degraded": degraded,
			"circuit":  snap,
		})
	})

	mux.HandleFunc("GET /api/v1/circuit", func(w http.ResponseWriter, _ *http.Request) {
		snap := breaker.Snapshot()
		writeJSON(w, http.StatusOK, map[string]any{
			"service":                  serviceName,
			"dependency":               "sustainability",
			"sustainabilityConfigured": sustClient.Configured(),
			"cacheBackend":             cacheBackend,
			"degraded":                 snap.State != circuitbreaker.StateClosed.String(),
			"circuit":                  snap,
		})
	})

	mux.HandleFunc("GET /api/v1/routes", func(w http.ResponseWriter, r *http.Request) {
		from, to := r.URL.Query().Get("from"), r.URL.Query().Get("to")
		if from == "" || to == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "query parameters 'from' and 'to' are required"})
			return
		}
		route, err := routes.Find(from, to)
		if errors.Is(err, routes.ErrNotFound) {
			writeJSON(w, http.StatusNotFound, map[string]string{"error": "no curated route for this pair"})
			return
		}

		traceID := strings.TrimSpace(r.Header.Get("X-Trace-Id"))
		if traceID == "" {
			traceID = newTraceID()
		}
		traceparent := strings.TrimSpace(r.Header.Get("traceparent"))
		w.Header().Set("X-Trace-Id", traceID)

		ctx := sustainability.WithTraceHeaders(r.Context(), traceID, traceparent)
		aq := sustClient.GetAirQuality(ctx, route.From)

		writeJSON(w, http.StatusOK, map[string]any{
			"route":      route,
			"airQuality": aq,
			"degraded":   aq.Degraded,
			"traceId":    traceID,
			"source":     map[string]string{"dataset": routes.Dataset, "note": "Illustrative sample values. Not live routing data."},
		})
	})

	return mux
}

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stderr, &slog.HandlerOptions{Level: slog.LevelInfo}))
	cfg := LoadConfigFromEnv()
	cfg.Logger = logger

	srv := &http.Server{
		Addr:              ":" + cfg.Port,
		Handler:           NewMuxWithConfig(cfg),
		ReadHeaderTimeout: 5 * time.Second,
	}

	go func() {
		logger.Info("service starting",
			"event", "service_start",
			"service", serviceName,
			"version", serviceVersion,
			"port", cfg.Port,
			"sustainabilityConfigured", cfg.SustainabilityURL != "",
			"sustainabilityTimeoutMs", cfg.SustainabilityTimeout.Milliseconds(),
			"cbFailureThreshold", cfg.CBFailureThreshold,
			"cbSuccessThreshold", cfg.CBSuccessThreshold,
			"cbOpenTimeoutMs", cfg.CBOpenTimeout.Milliseconds(),
			"redisConfigured", cfg.RedisURL != "",
		)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			logger.Error("server error", "error", err.Error())
			os.Exit(1)
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	_ = srv.Shutdown(ctx)
}
