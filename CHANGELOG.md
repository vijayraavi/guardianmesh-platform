# Changelog

All notable changes to **GuardianMesh Platform** are documented in this file.

## [Unreleased]

Changes merged after v1.0.0 are listed here.

### Added
- **SafeRoute live circuit breaker & Sustainability client (`AB#962`):** Wired `internal/circuitbreaker` and a new `internal/sustainability` HTTP client (with `X-Trace-Id` & `traceparent` propagation, `SUSTAINABILITY_TIMEOUT_MS`, optional stdlib RESP2 Redis + in-memory tiered cache, structured JSON transition logs, `GET /api/v1/circuit`, and `/readyz` degraded reporting) into `services/saferoute/cmd/saferoute/main.go`, added `scripts/circuit-breaker-drill.sh` and `.ps1`, `services/saferoute/README.md`, and enabled `go test -race ./...` in CI.
- **Read-only Resource Finder MCP server (`AB#961`):** Added `services/mcp-resource-finder/` built on the official `mcp==2.4.1` SDK (`MCPServer`, Streamable HTTP at `/mcp`, `/healthz`, `/readyz`, strict allow-list + injection validation, digest-pinned non-root Dockerfile), wired `MCPResourceFinderClient` into `services/foundry-orchestrator/` with automatic fallback, added root `docker-compose.yml`, and added CI + Trivy/SBOM matrix coverage.

## [1.0.0] - 2026-12-26

First release of the GuardianMesh platform, built across the 12 build iterations with Grok Build agents and reviewed and merged by Vijay Raavi. Everything in this release is validated offline or with read-only checks; no Azure resources are deployed by the release itself.

### Added

- **Repository and governance:** repository hygiene files (`AGENTS.md`, `llms.txt`, `CONTRIBUTING.md`, `SECURITY.md`, `CODEOWNERS`, pull request template), the `main` branch ruleset, and GitHub environments `dev`, `stg`, `uat` and `prod` with a `prod` approval gate.
- **Passwordless identity:** OpenID Connect (OIDC) workload identity federation with a user-assigned managed identity, and an OIDC smoke-test workflow. No service principal secrets.
- **Ephemeral infrastructure:** persistent core Bicep deployment stack, ephemeral `dev` and `stg` AKS Free stacks as Bicep deployment stacks with `deleteAll`, `uat`/`prod` parameter files for weekend validation, a 4-hour TTL reaper, the daily loop workflow (deploy, smoke, evidence, teardown), the assert-clean check, and an optional PostgreSQL Flexible Server B1ms and Azure Managed Redis B0 data tier that is off by default.
- **Kubernetes rollouts:** Kustomize base for Sustainability and SafeRoute, `dev` and `stg` overlays, and canary and blue-green rollout overlays with rollback guidance.
- **Services:**
  - Sustainability (Python / FastAPI) service skeleton with offline tests and a non-root container.
  - SafeRoute (Go) service skeleton with offline tests and a distroless non-root container.
  - Microsoft Foundry multi-agent orchestrator skeleton (`azure-ai-projects`) with an offline evaluation harness, passwordless Microsoft Entra ID authentication off by default, and a non-root container.
  - Citizen Portal (Next.js static export) skeleton for Azure Static Web Apps Free.
- **Observability:** optional Bicep module for OpenTelemetry, Azure Monitor, Container Insights and Application Insights, off by default (`deployObservability=false`).
- **CI/CD:** offline service CI for build, test and container checks; Bicep PR validation; PSRule for Azure; shared Bicep lint rules and pinned Azure Verified Modules versions; the supply-chain gate that requires 40-character commit SHA pins and least-privilege workflow permissions; the Azure Pipelines `uat`/`prod` promotion skeleton with offline YAML validation; and a Cursor CLI summary of failed workflow runs.
- **DevSecOps:** Trivy configuration and filesystem scans, CycloneDX SBOMs for the service images, a non-root Dockerfile policy, and base-image hardening that removed every fixable HIGH and CRITICAL container finding. The container image vulnerability scan is the blocking gate prepared for v1.0.0 (AB#954).
- **Verification and release:** capstone offline contract and smoke verification suite (`scripts/capstone-smoke.sh`, `tests/test_capstone_contracts.py`), the v1.0.0 release and rollback runbook (`docs/release-v1-runbook.md`), and the offline pre-release gate (`scripts/pre-release-check.sh`).
- **Documentation:** architecture diagrams in `docs/architecture/` and a guide for each area under `docs/`, indexed from `README.md`.

### Security

- All service images run as non-root users (`10001:10001` or `nonroot:nonroot`) and base images are pinned by digest.
- Every GitHub Action is pinned to a full 40-character commit SHA.

## [0.1.0] - 2026-12-19
### Added
- Initial repository README and GuardianMesh architecture diagram (`docs/architecture/`, PR #1).

## Important notes to remember
- Follow Keep a Changelog format and tag releases with SemVer (`vX.Y.Z`). Tagging and publishing v1.0.0 is done only by Vijay Raavi, following `docs/release-v1-runbook.md`.

## Ideas and suggestions
- Automate release note drafts from merged PR titles and `AB#` links at the end of each book part.
