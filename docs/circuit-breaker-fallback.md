# SafeRoute to Sustainability Circuit Breaker with Redis Fallback (AB#936)

The circuit breaker package for the SafeRoute service. It protects calls from SafeRoute to the Sustainability service and returns cached or static guidance when Sustainability is unhealthy. It is the platform artifact behind Chapter 11 (*Guardrails, Evaluations & the Circuit Breaker*).

> **Library only, ₹0.** The package lives in `services/saferoute/internal/circuitbreaker` and is not yet wired into the SafeRoute HTTP handlers. No Azure Managed Redis instance is created, and tests use an in-process stand-in.

## Package layout

| File | Contents |
| --- | --- |
| `breaker.go` | `Breaker` with `closed`, `open` and `half-open` states, `Do`, `State` and a transition log. |
| `cache.go` | `Cache` interface, `MemoryCache` with expiry, `RedisCache` over a minimal `RedisClient`, and `TieredCache` (Redis primary, in-memory secondary). |
| `guidance.go` | `GuidanceClient.Fetch`, which returns live, cached or static degraded guidance and never fails the caller. |
| `circuitbreaker_test.go` | Offline unit tests with a fake clock and a fake Redis client. |

The package uses the Go standard library only, so `go.mod` is unchanged and the distroless image build stays the same.

## State machine

```mermaid
stateDiagram-v2
    [*] --> Closed
    Closed --> Open: consecutive failures reach FailureThreshold
    Open --> HalfOpen: OpenTimeout elapsed
    HalfOpen --> Closed: SuccessThreshold trial successes
    HalfOpen --> Open: any trial failure
```

| Setting | Default | Meaning |
| --- | --- | --- |
| `FailureThreshold` | 3 | Consecutive failures in `closed` that open the breaker. A success resets the count. |
| `SuccessThreshold` | 2 | Consecutive trial successes in `half-open` that close the breaker. |
| `HalfOpenMaxCalls` | `SuccessThreshold` | Trial calls allowed while `half-open`; extra calls fail fast with `ErrOpen`. |
| `OpenTimeout` | 30s | Time the breaker stays `open` before allowing trials. |
| `Now` | `time.Now` | Clock, replaced by a fake clock in tests. |

Results that finish after a state change are ignored, so a slow call started in `closed` cannot close a breaker that has since opened.

## Fallback order

1. **Live.** The breaker allows the call and Sustainability answers. The response is written to the cache and returned with `source: sustainability`.
2. **Cached.** The call fails or the breaker is open, and the cache has an entry. It is returned with `source: cache` and `degraded: true`.
3. **Static.** Nothing is cached. A general guidance message is returned with `source: degraded` and `degraded: true`.

`TieredCache` reads Azure Managed Redis first and the in-memory cache when Redis errors. Successful Redis reads are copied into memory, so a Redis outage still serves the last known guidance. `RedisCache` stores keys with a prefix such as `gm:guidance:`. The real Redis client will authenticate with Microsoft Entra ID (passwordless); no access keys are used or stored.

Example response while the breaker is open:

```json
{
  "key": "riverside",
  "body": "Riverside path is clear.",
  "source": "cache",
  "degraded": true,
  "circuitState": "open"
}
```

## Validate

### Bash

```bash
cd services/saferoute
go vet ./...
go test -race -count=1 ./...
go test -cover ./internal/circuitbreaker/
```

### PowerShell

```powershell
Set-Location services/saferoute
go vet ./...
go test -race -count=1 ./...
go test -cover ./internal/circuitbreaker/
```

### ClickOps

1. Open the pull request on GitHub and confirm **Service CI** (SafeRoute vet, tests and distroless image) and **PR checks** are green.
2. Open the **Checks** tab and read the SafeRoute test log to confirm the circuit breaker package passed.

## Important notes to remember

- The breaker fails fast while open, so SafeRoute does not wait on an unhealthy Sustainability service.
- Degraded responses are always marked `degraded: true`, so the citizen portal can show that guidance may be stale.
- Azure Managed Redis is optional and off by default (`deployDataTier=false`); the in-memory cache keeps the fallback working without it.

## Ideas and suggestions

- Wire `GuidanceClient` into a SafeRoute endpoint and expose the breaker state on `/readyz` details.
- Emit an OpenTelemetry event on every state transition so circuit-breaker trips can be queried with KQL.
- Add a metric for fallback source (`sustainability`, `cache`, `degraded`) to measure how often citizens receive cached guidance.
