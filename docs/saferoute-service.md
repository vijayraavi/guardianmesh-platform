# SafeRoute Service Skeleton (AB#925)

`services/saferoute/` is the first skeleton of the **SafeRoute** service: a small Go HTTP API that suggests safer, cleaner-air routes between neighborhoods from a curated in-repo sample. It uses only the Go standard library. The circuit breaker to the Sustainability service, the Azure Managed Redis fallback and end-to-end OpenTelemetry tracing come in later stories.

> **Nothing is deployed.** The service is validated with `go vet`, `go test` and a local container build only. No image is pushed and no Azure resource is created.

## Layout

```
services/saferoute/
├── cmd/saferoute/main.go        # HTTP server, graceful shutdown on SIGTERM
├── cmd/saferoute/main_test.go   # offline handler tests (httptest)
├── internal/routes/routes.go    # curated sample routes and lookup
├── go.mod                       # module definition (no third-party dependencies)
├── Dockerfile                   # multi-stage; distroless static, nonroot user
└── .dockerignore
```

## Endpoints

| Method and path | Purpose |
| --- | --- |
| `GET /healthz` | Liveness probe. Returns `{"status":"ok","service":"saferoute"}`. |
| `GET /readyz` | Readiness probe. Reports the curated dataset name and route count. |
| `GET /api/v1/routes?from=<id>&to=<id>` | Curated route between two neighborhoods, in either direction. `400` if a parameter is missing, `404` if no curated route exists. |

Other methods on these paths return `405`, because each route is registered for `GET` only.

## Run the tests and the service locally

### ClickOps
1. Open the repository in VS Code (or Grok Build) with the **Go** extension.
2. Open `services/saferoute/cmd/saferoute/main_test.go` and select **run test** above each test.
3. Use the **Testing** view to run the whole package.

### Bash
```bash
cd services/saferoute
go vet ./...
go test ./...

# Run locally
go run ./cmd/saferoute &
curl -s localhost:8080/healthz
curl -s 'localhost:8080/api/v1/routes?from=riverside&to=green-park'
```

### PowerShell
```powershell
Set-Location services/saferoute
go vet ./...
go test ./...

$svc = Start-Process go -ArgumentList 'run', './cmd/saferoute' -PassThru
Invoke-RestMethod http://localhost:8080/readyz
Invoke-RestMethod 'http://localhost:8080/api/v1/routes?from=green-park&to=riverside'
Stop-Process -Id $svc.Id
```

## Container image (build only)

### Bash
```bash
cd services/saferoute
docker build -t guardianmesh/saferoute:dev .
docker run --rm -d --name saferoute -p 8080:8080 guardianmesh/saferoute:dev
curl -s localhost:8080/readyz
docker inspect -f '{{.Config.User}}' saferoute    # expect nonroot:nonroot
docker rm -f saferoute
```

### PowerShell
```powershell
Set-Location services/saferoute
docker build -t guardianmesh/saferoute:dev .
docker run --rm -d --name saferoute -p 8080:8080 guardianmesh/saferoute:dev
Invoke-RestMethod http://localhost:8080/healthz
docker inspect -f '{{.Config.User}}' saferoute
docker rm -f saferoute
```

## Important notes to remember

- The sample routes are illustrative values for development and tests, not live routing or air-quality data.
- The final image is `gcr.io/distroless/static-debian12:nonroot`: no shell, no package manager, and it runs as the `nonroot` user.
- The service listens on `PORT` (default `8080`) and shuts down gracefully on `SIGTERM`, which suits Kubernetes rolling updates.
- A pull request workflow that runs these tests and builds the image is tracked separately (AB#928).

## Ideas and suggestions

- Call the Sustainability service for live neighborhood air quality through a circuit breaker, with Azure Managed Redis as the fallback.
- Add OpenTelemetry tracing across the portal, SafeRoute and Sustainability.
- Store curated routes in the `saferoute` schema of PostgreSQL Flexible Server once the data tier (AB#927) is approved.
