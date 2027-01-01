# GuardianMesh SafeRoute Service (Go)

SafeRoute is GuardianMesh's Go HTTP service for cleaner-air walking and cycling routes between neighborhoods. It enriches every route response with live air-quality and heat-risk guidance from the **Sustainability** service, protected by a **circuit breaker** and **tiered cache** (Redis when `REDIS_URL` is set, with automatic in-memory fallback).

It uses the **Go standard library only** (zero third-party runtime dependencies) and builds into a static distroless non-root container image.

---

## What a Circuit Breaker Is & Why SafeRoute Uses One

In a microservice mesh, a slow or failing downstream dependency can cascade upward and exhaust goroutines, sockets, and request budgets in the caller. A **circuit breaker** sits between SafeRoute and Sustainability to stop that cascade:

1. **`CLOSED` (normal operation):** Requests flow through to Sustainability with a strict timeout (`SUSTAINABILITY_TIMEOUT_MS`, default `800ms`). Every successful response is cached by neighborhood.
2. **`OPEN` (fail fast):** After `CB_FAILURE_THRESHOLD` consecutive failures (HTTP 5xx, network errors, or timeouts), the breaker opens. SafeRoute **stops calling Sustainability** for `CB_OPEN_TIMEOUT` and immediately serves cached guidance (`airQuality.source: "cache"`, `degraded: true`) — or `airQuality.source: "unavailable"` on a cold cache — while still returning HTTP `200` with the curated route.
3. **`HALF-OPEN` (controlled recovery probe):** Once `CB_OPEN_TIMEOUT` elapses, SafeRoute allows up to `CB_HALF_OPEN_MAX_CALLS` trial requests through to Sustainability.
   - If `CB_SUCCESS_THRESHOLD` consecutive probes succeed, the breaker transitions back to **`CLOSED`** (`airQuality.source: "live"`, `degraded: false`).
   - If **any** probe fails, the breaker immediately reopens (**`HALF-OPEN -> OPEN`**) for another `CB_OPEN_TIMEOUT` window.

Every state transition is emitted as a structured JSON log line (`event: "circuit_breaker_transition"`) with the request's `X-Trace-Id`.

---

## Endpoints

| Endpoint | Purpose | Behavior When Sustainability Is Down |
|---|---|---|
| `GET /healthz` | Liveness probe | HTTP `200` `{"status":"ok","service":"saferoute"}` |
| `GET /readyz` | Readiness probe | Stays HTTP `200` `"status":"ready"` with `"degraded":true` and `circuit` stats |
| `GET /api/v1/circuit` | Circuit breaker observability | Returns current `state`, `failureCount`, `lastTransitionAt`, `lastTransition`, `cacheBackend` |
| `GET /api/v1/routes?from=<a>&to=<b>` | Route + air-quality enrichment | Returns HTTP `200` with `airQuality.source` = `"live"` \| `"cache"` \| `"unavailable"` and `degraded` flag |

---

## Configuration

| Environment Variable | Default | Description |
|---|---|---|
| `PORT` | `8080` | HTTP listen port |
| `SUSTAINABILITY_URL` | *(empty)* | Base URL of Sustainability (e.g. `http://127.0.0.1:8001`). When empty, routes still return with `airQuality.source: "unavailable"`. |
| `SUSTAINABILITY_TIMEOUT_MS` | `800` | Per-request HTTP timeout in milliseconds when calling Sustainability |
| `CB_FAILURE_THRESHOLD` | `3` | Consecutive failures in `closed` state before tripping to `open` |
| `CB_SUCCESS_THRESHOLD` | `2` | Consecutive successes in `half-open` state required to close the breaker |
| `CB_HALF_OPEN_MAX_CALLS` | `CB_SUCCESS_THRESHOLD` | Maximum trial calls allowed while `half-open` |
| `CB_OPEN_TIMEOUT` | `15s` | Wait duration before `open` transitions to `half-open` (Go duration like `15s` or integer seconds) |
| `CB_CACHE_TTL` | `5m` | Cache TTL for Sustainability air-quality payloads |
| `REDIS_URL` | *(empty)* | Optional Redis URL (`redis://host:6379/0` or `rediss://...`). Enables tiered `redis+memory` caching; falls back transparently to in-memory if Redis is unreachable. |

---

## Run Locally & Run the Fault Drill

### Unit & Race-Detector Integration Tests

```bash
cd services/saferoute
go vet ./...
go test -race -v ./...
```

### Fault Drill — Bash (Linux / macOS / WSL)

```bash
bash scripts/circuit-breaker-drill.sh
```

### Fault Drill — PowerShell (Windows / PowerShell 7+)

```powershell
pwsh scripts/circuit-breaker-drill.ps1
```

Both scripts start Sustainability and SafeRoute locally on ephemeral ports, verify a live call (`source=live`), stop Sustainability to trip `CLOSED -> OPEN`, confirm cached (`source=cache`) and cold-cache (`source=unavailable`) degraded responses while `/readyz` remains HTTP `200`, restart Sustainability, and print the `HALF-OPEN -> CLOSED` recovery and structured JSON transition logs.

---

## Real-World Use Cases

1. **Graceful Degradation During Downstream Outages:** A commuter looking for a walking route still receives the safest path even if the air-quality sensor service is restarting or overloaded.
2. **Preventing Goroutine Exhaustion Under Tail Latency:** Enforcing an `800ms` timeout + open circuit stops slow Sustainability responses from piling up inside SafeRoute and cascading upstream to the MCP server and Foundry Orchestrator.
3. **Zero-Downtime Maintenance Windows:** Operators can roll or patch Sustainability without triggering cascading `503` alerts on SafeRoute's Kubernetes readiness probes.

---

## Production Best Practices

- **Keep `/readyz` green during downstream outages:** Only fail `/readyz` when SafeRoute's own core dataset or process is unhealthy; surface downstream trouble via `"degraded": true` and `/api/v1/circuit`.
- **Pair short timeouts with circuit breakers:** A circuit breaker without a tight client timeout (`SUSTAINABILITY_TIMEOUT_MS`) still lets slow upstream calls tie up resources before tripping.
- **Propagate trace headers end-to-end:** SafeRoute forwards `X-Trace-Id` and W3C `traceparent` to Sustainability and logs `traceId` on every transition so operators can correlate the exact request that tripped or recovered the breaker.
- **Use tiered caching in production:** Point `REDIS_URL` at Azure Managed Redis (with TLS `rediss://`) so all SafeRoute replicas share warm air-quality data, while keeping the in-memory secondary cache for resilience against Redis hiccups.

---

## Important Notes to Remember

- **Backward compatibility:** The `route` object keeps its exact 7 fields (`from`, `to`, `mode`, `distanceKm`, `durationMinutes`, `airQualityNote`, `via`). Circuit-breaker enrichment lives at top-level `airQuality`, `degraded`, and `traceId`.
- **One upstream call per route request:** SafeRoute fetches air quality for the route's origin neighborhood (`route.from`) so failure counting is 1:1 with incoming requests and predictable during drills.
- **Standard library only:** The RESP2 Redis client in `internal/cache/redis.go` uses only Go's standard library (`net`, `crypto/tls`, `bufio`), keeping zero external supply-chain dependencies in the distroless image.

---

## Ideas and Suggestions

- **Export OpenTelemetry metrics & spans (Step 2d / `AB#963`):** Emit a `saferoute.circuit_breaker.state` gauge and HTTP spans with `traceparent` to Azure Monitor / Application Insights.
- **Alert on sustained `OPEN` state:** Pair the `circuit_breaker_transition` JSON log with a KQL alert rule when `to == "OPEN"` persists for more than 2 minutes.
- **Adaptive jitter on `CB_OPEN_TIMEOUT`:** In high-replica AKS deployments, adding +/-10% jitter to `CB_OPEN_TIMEOUT` avoids synchronized half-open thundering herds across pods.
