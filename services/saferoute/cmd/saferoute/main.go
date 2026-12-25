// SafeRoute service skeleton (AB#925): safer, cleaner-air routing between neighborhoods.
// Standard library only. The circuit breaker to Sustainability, the Azure Managed Redis
// fallback and OpenTelemetry tracing come in later stories.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/vijayraavi/guardianmesh-platform/services/saferoute/internal/routes"
)

const (
	serviceName    = "saferoute"
	serviceVersion = "0.1.0"
)

func writeJSON(w http.ResponseWriter, status int, body any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(body)
}

// NewHandler builds the HTTP routes. Exported through NewMux for tests.
func NewMux() *http.ServeMux {
	mux := http.NewServeMux()

	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok", "service": serviceName})
	})

	mux.HandleFunc("GET /readyz", func(w http.ResponseWriter, _ *http.Request) {
		if routes.Count() == 0 {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "not ready"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{
			"status": "ready", "service": serviceName, "dataset": routes.Dataset, "routes": routes.Count(),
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
		writeJSON(w, http.StatusOK, map[string]any{
			"route":  route,
			"source": map[string]string{"dataset": routes.Dataset, "note": "Illustrative sample values. Not live routing data."},
		})
	})

	return mux
}

func main() {
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}
	srv := &http.Server{
		Addr:              ":" + port,
		Handler:           NewMux(),
		ReadHeaderTimeout: 5 * time.Second,
	}

	go func() {
		log.Printf("%s %s listening on :%s", serviceName, serviceVersion, port)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatal(err)
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	_ = srv.Shutdown(ctx)
}
