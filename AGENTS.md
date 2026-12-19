# AGENTS.md — GuardianMesh Platform

Shared instructions for all AI coding agents (Cursor cloud agents, Cursor editor agent, Cursor CLI, or GitHub Copilot).

## Mission & Architecture
- **Monorepo:** Bicep (AVM + Deployment Stacks), AI-generated Next.js frontend (Static Web Apps Free), Sustainability Service (Python/FastAPI), SafeRoute Service (Go or .NET), Foundry agents, evals, and CI/CD workflows.
- **Persistent Core (`rg-guardianmesh-core`):** Azure DNS (`azdon.in`), ACR Basic, Key Vault, Log Analytics/App Insights, Microsoft Foundry (zero idle cost).
- **Ephemeral Stacks (`rg-guardianmesh-{dev,stg,uat,prod}`):** AKS Free, PostgreSQL Flexible B1ms (separate `sustainability` & `saferoute` schemas), Azure Managed Redis B0. Daily deploy → smoke → evidence → teardown (`deleteAll`) with a 4-hour TTL reaper.

## Non-Negotiable Rules
1. **No legacy services:** Never use classic Azure Cache for Redis, classic Azure CDN, or service principal client secrets. Always use Azure Managed Redis, Azure Front Door Standard (validation windows only), and OIDC / User-Assigned Managed Identities.
2. **Budget guardrail:** Subscription `STAR` has a shared **₹8,000/month GST-inclusive** limit. Never create billable resources outside an approved PR/workflow; every ephemeral resource must carry `project=GuardianMesh`, `environment`, `managedBy=bicep`, and `lifecycle=ephemeral-4h`.
3. **Human approval:** Vijay (`@vijayraavi`) is the sole approver. Never merge PRs, push directly to `main`, or post publicly.
4. **Small reviewable PRs:** One Azure Boards story per PR, linked with `AB#<id>`, sized for a 15–20 minute review. Fill every section of `.github/pull_request_template.md`.
5. **Documentation style:** Include ClickOps, Bash (Azure CLI), and PowerShell (`Az`) steps where relevant, and end every doc with `## Important notes to remember` and `## Ideas and suggestions`.
6. **Security:** Never hardcode secrets, tokens, subscription IDs, or personal PII. Blur sensitive fields in screenshots.

## Important notes to remember
- Shared project standards live here (`AGENTS.md`); Cursor-specific glob rules live in `.cursor/rules/`.
- Keep `main` always deployable; the daily workflow verifies `main` end to end.

## Ideas and suggestions
- Add language-specific nested `AGENTS.md` files under `services/sustainability/` and `services/saferoute/` when service scaffolding begins in Week 4.
