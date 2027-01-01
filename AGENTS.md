# AGENTS.md — GuardianMesh Platform

Shared instructions for all AI coding agents, including Grok Build (`grok` TUI, `grok -p` headless runs, and cloud agents) and GitHub Copilot.

## Mission & Architecture
- **Monorepo:** Bicep (AVM + Deployment Stacks), AI-generated Next.js frontend (Static Web Apps Free), Sustainability Service (Python/FastAPI), SafeRoute Service (Go, wired with Sustainability circuit breaker + Redis/in-memory cache + `/api/v1/circuit`), Read-Only Resource Finder MCP Server (Python / `mcp` SDK, Streamable HTTP at `/mcp`), Foundry multi-agent orchestrator, evals, `docker-compose.yml`, and CI/CD workflows.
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
- Shared project standards live here (`AGENTS.md`). The canonical Grok Build workflow uses `.grok/rules/` and `.grok/agents/` (see <https://docs.grok.com/build/>); the earlier `.cursor/rules/` role files remain for compatibility.
- **Grok Build rules:** [`.grok/rules/00-core-guardrails.md`](.grok/rules/00-core-guardrails.md) holds the always-on guardrails (one PR per story, human approval and merge only, ₹8,000 budget and ephemeral TTL tags, passwordless OIDC, pinned AVM and 40-character Action SHAs, zero secret printing).
- **Grok Build agents:** [`.grok/agents/planner.md`](.grok/agents/planner.md) (read-only planning, `plan.md` handoff contract), [`.grok/agents/builder.md`](.grok/agents/builder.md) (one branch, tests, one PR, max 3 retry iterations), and [`.grok/agents/reviewer.md`](.grok/agents/reviewer.md) (independent checklist, structured findings, never merges).
- **CI failure triage:** [`scripts/grok-failure-summary.sh`](scripts/grok-failure-summary.sh) summarises a failed run with `grok -p` in a read-only sandbox (model from `GROK_MODEL`, default `grok-4.7`) and writes a deterministic offline summary when the `grok` CLI or `XAI_API_KEY` is not available. Offline tests: `python -m pytest tests/test_grok_failure_summary.py`.
- Keep `main` always deployable; the daily workflow verifies `main` end to end.

## Ideas and suggestions
- Add language-specific nested `AGENTS.md` files under `services/sustainability/` and `services/saferoute/` when service scaffolding begins in Week 4.
