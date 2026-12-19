# GuardianMesh Platform

Public monorepo for **GuardianMesh**, the Agentic DevOps multi-agent Kubernetes platform built alongside the book *Agentic DevOps in Practice: Building, Shipping and Operating AI Agents on Azure and GitHub*.

## Architecture at a Glance

- **Public Frontend:** AI-generated React / Next.js citizen portal on Azure Static Web Apps Free (`guardianmesh.azdon.in`, `uat.guardianmesh.azdon.in`).
- **Sustainability Service (Python / FastAPI):** Grounded neighborhood air-quality, heat, and green-action guidance backed by PostgreSQL (`sustainability` schema) and Azure Managed Redis.
- **SafeRoute Service (Go or .NET):** Safer, cleaner-air routing and community resources via MCP, calling Sustainability through a circuit breaker with Redis fallback and end-to-end OpenTelemetry tracing.
- **Daily Ephemeral Infra:** Persistent Core (`rg-guardianmesh-core`) + daily Bicep Deployment Stacks (`deleteAll`) for `dev`/`stg` and weekend validation for `uat`/`prod`, keeping spend well inside a ₹8,000/month GST-inclusive limit.
- **Dual CI/CD:** GitHub Actions (OIDC) for main CI/CD and the daily loop; Azure Boards (`Ready for agent` + `AB#`) for planning; Azure Pipelines for `uat`/`prod` promotion and DB migrations.

See [`docs/architecture/`](docs/architecture/README.md) for architecture diagrams and [`AGENTS.md`](AGENTS.md) for AI agent rules.

## Workflow

All changes arrive through small, reviewable pull requests reviewed and merged by `@vijayraavi`. See [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`SECURITY.md`](SECURITY.md).

## Important notes to remember

- This repository is **public** so GitHub environment required reviewers work without GitHub Enterprise; **never commit secrets or PII**.
- All Azure authentication uses **OIDC / Workload Identity Federation**—never service principal secrets.

## Ideas and suggestions

- Add a `.devcontainer/` configuration in Week 2 so both local engineers and Cursor cloud agents share identical Azure CLI, Bicep, Python, and Go/.NET toolchains.
