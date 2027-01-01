# GuardianMesh Platform

Public monorepo for **GuardianMesh**, the Agentic DevOps multi-agent Kubernetes platform built alongside the book *Agentic DevOps in Practice: Building, Shipping and Operating AI Agents on Azure and GitHub*. This README describes the **v1.0.0** platform (December 2026).

## Architecture at a Glance

- **Public Frontend:** AI-generated Next.js citizen portal, exported as a static site for Azure Static Web Apps Free (`guardianmesh.azdon.in`, `uat.guardianmesh.azdon.in`).
- **Sustainability Service (Python / FastAPI):** Grounded neighborhood air-quality, heat, and green-action guidance backed by PostgreSQL (`sustainability` schema) and Azure Managed Redis.
- **SafeRoute Service (Go):** Safer, cleaner-air routing and community resources via MCP, calling Sustainability through a circuit breaker with Redis fallback and end-to-end OpenTelemetry tracing.
- **Resource Finder MCP Server (Python / `mcp` SDK):** Read-only Model Context Protocol server (`services/mcp-resource-finder/`) exposing `get_neighborhood_guidance`, `find_cooling_centers`, and `list_safer_routes` over Streamable HTTP (`/mcp`) with strict allow-list validation.
- **Microsoft Foundry Orchestrator (Python):** Multi-agent Supervisor -> Parallel Specialists -> Synthesizer/Verifier orchestrator wired to Microsoft Foundry / Model Router and the Resource Finder MCP server, with deterministic offline fallback and `docker-compose.yml` local stack.
- **Daily Ephemeral Infra:** Persistent Core (`rg-guardianmesh-core`) + daily Bicep Deployment Stacks (`deleteAll`) for `dev`/`stg` and weekend validation for `uat`/`prod`, keeping spend well inside a ₹8,000/month GST-inclusive limit.
- **Dual CI/CD:** GitHub Actions (OIDC) for main CI/CD and the daily loop; Azure Boards (`Ready for agent` + `AB#`) for planning; Azure Pipelines for `uat`/`prod` promotion and DB migrations.

See [`docs/architecture/`](docs/architecture/README.md) for architecture diagrams and [`AGENTS.md`](AGENTS.md) for AI agent rules.

## v1.0.0 Platform Inventory

### Services and apps

| Component | Location | Guide |
| --- | --- | --- |
| Sustainability service (Python / FastAPI) | [`services/sustainability`](services/sustainability) | [Sustainability service](docs/sustainability-service.md) |
| SafeRoute service (Go + circuit breaker) | [`services/saferoute`](services/saferoute) ([README](services/saferoute/README.md)) | [SafeRoute service](docs/saferoute-service.md) |
| Microsoft Foundry orchestrator (Python) | [`services/foundry-orchestrator`](services/foundry-orchestrator) | [Foundry agent orchestrator](docs/foundry-agent-orchestrator.md) |
| Citizen Portal (Next.js static export) | [`apps/portal`](apps/portal) | [Citizen portal](docs/citizen-portal.md) |

### Infrastructure

| Area | Location | Guide |
| --- | --- | --- |
| Persistent core Bicep stack | [`infra/core`](infra/core) | [Core baseline](docs/persistent-core-baseline.md), [core deployment stack](docs/persistent-core-stack.md) |
| Ephemeral `dev` and `stg` AKS stacks | [`infra/envs`](infra/envs) | [dev stack](docs/ephemeral-dev-stack.md), [stg stack](docs/ephemeral-stg-stack.md), [uat/prod weekend validation](docs/weekend-validation-uat-prod.md) |
| Optional data tier (PostgreSQL B1ms, Azure Managed Redis B0) | [`infra/envs`](infra/envs) | [Ephemeral data tier](docs/ephemeral-data-tier.md) |
| Optional observability (OpenTelemetry, Azure Monitor, Application Insights) | [`infra/modules/observability`](infra/modules/observability) | [Observability and AIOps](docs/observability-aiops.md) |
| Kustomize base, overlays, canary and blue-green rollouts | [`infra/k8s`](infra/k8s) | [AKS rollouts with Kustomize](docs/aks-kustomize-rollouts.md), [deployment strategies](docs/deployment-strategies.md) |
| TTL reaper and daily loop | [`scripts`](scripts) | [TTL reaper](docs/ttl-reaper.md), [daily loop](docs/daily-loop.md), [assert-clean](docs/assert-clean.md) |

### CI/CD, security and release

| Area | Location | Guide |
| --- | --- | --- |
| GitHub Actions workflows (SHA-pinned) | [`.github/workflows`](.github/workflows) | [Supply-chain gate](docs/supply-chain-gate.md), [service CI](docs/service-ci.md), [Bicep PR validation](docs/bicep-pr-validation.md) |
| DevSecOps scans, CycloneDX SBOMs and non-root policy | [`.github/workflows/devsecops-scan.yml`](.github/workflows/devsecops-scan.yml) | [DevSecOps supply chain](docs/devsecops-supply-chain.md), [base image hardening](docs/base-image-hardening.md) |
| Passwordless OIDC and environments | [`.github/workflows/oidc-smoke-test.yml`](.github/workflows/oidc-smoke-test.yml) | [OIDC smoke test](docs/oidc-smoke-test.md), [GitHub environments](docs/github-environments.md), [branch ruleset](docs/branch-ruleset.md) |
| Azure Pipelines `uat`/`prod` promotion | [`azure-pipelines-promote.yml`](azure-pipelines-promote.yml) | [Promotion skeleton](docs/azure-pipelines-promotion.md), [promotion checks](docs/azure-pipelines-promotion-checks.md) |
| Policy and agent workflows | [`scripts`](scripts) | [PSRule for Azure](docs/psrule-for-azure.md), [Bicep config and AVM pins](docs/bicep-config-and-avm-pins.md), [Cursor agent crew](docs/cursor-agent-crew.md), [Cursor failure summary](docs/cursor-failure-summary.md) |
| Grok Build rules, agents and failure triage | [`.grok/rules`](.grok/rules/00-core-guardrails.md), [`.grok/agents`](.grok/agents), [`scripts/grok-failure-summary.sh`](scripts/grok-failure-summary.sh) | Canonical Grok Build workflow ([docs.grok.com/build](https://docs.grok.com/build/)); see [Grok Build workflow](#grok-build-workflow) |
| Capstone verification | [`scripts/capstone-smoke.sh`](scripts/capstone-smoke.sh) | [Capstone verification](docs/capstone-verification.md) |
| v1.0.0 release and rollback | [`scripts/pre-release-check.sh`](scripts/pre-release-check.sh) | [Release and rollback runbook](docs/release-v1-runbook.md), [changelog](CHANGELOG.md) |

## Grok Build Workflow

Grok Build is the canonical agent workflow for this repository (<https://docs.grok.com/build/>).

- [`.grok/rules/00-core-guardrails.md`](.grok/rules/00-core-guardrails.md): always-on engineering guardrails loaded by `grok` for every session.
- [`.grok/agents/planner.md`](.grok/agents/planner.md), [`.grok/agents/builder.md`](.grok/agents/builder.md), [`.grok/agents/reviewer.md`](.grok/agents/reviewer.md): Planner, Builder, and Reviewer roles with inputs, handoff contracts, and stop conditions.
- [`scripts/grok-failure-summary.sh`](scripts/grok-failure-summary.sh): read-only CI failure triage with `grok -p` (read-only `--sandbox`, model from `GROK_MODEL`, default `grok-4.7`) and a deterministic offline fallback when the `grok` CLI or `XAI_API_KEY` is unavailable.

```bash
# Start an interactive, repo-aware Grok Build session
grok

# Inspect which rules and agents Grok Build loads for this repository
grok inspect

# Summarise a failed workflow run (offline fallback when grok or XAI_API_KEY is missing)
bash scripts/grok-failure-summary.sh <run-id>

# Summarise a saved failed-step log
bash scripts/grok-failure-summary.sh --log-file failed-step.log
```

```powershell
# Same triage from PowerShell
bash scripts/grok-failure-summary.sh <run-id>
python -m pytest -q tests/test_grok_failure_summary.py
```

## Workflow

All changes arrive through small, reviewable pull requests reviewed and merged by `@vijayraavi`. See [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`SECURITY.md`](SECURITY.md).

Before tagging a release, run the offline pre-release gate:

```bash
bash scripts/pre-release-check.sh
```

## Important notes to remember

- This repository is **public** so GitHub environment required reviewers work without GitHub Enterprise; **never commit secrets or PII**.
- All Azure authentication uses **OIDC / Workload Identity Federation**—never service principal secrets.
- Tagging and publishing v1.0.0 is done only by Vijay Raavi, following the [release runbook](docs/release-v1-runbook.md).

## Ideas and suggestions

- Add a `.devcontainer/` configuration so both local engineers and Grok Build cloud agents share identical Azure CLI, Bicep, Python, and Go toolchains.
