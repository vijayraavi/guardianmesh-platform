# AIOps KQL Query Pack and Incident Triage Runbooks (AB#940)

Curated Kusto Query Language (KQL) queries for operating GuardianMesh, with incident triage runbooks. This is the query pack for Chapter 13 (*Observability with Distributed Traces & KQL*) and builds on the optional observability module from AB#935 (`infra/modules/observability`, `docs/observability-aiops.md`).

> **Offline only, ₹0.** The queries are stored as files and checked by a local validator. Nothing queries Azure Monitor or Log Analytics, and no workspace is created. Run the queries only after the observability module has been enabled in an approved deployment.

## Query pack

All queries live in `infra/observability/kql`. Each file starts with header comments (`name`, `category`, `description`, `tables`) that the validator checks.

| File | Category | Question it answers | Tables |
| --- | --- | --- | --- |
| `distributed-traces.kql` | traces | Which requests across Sustainability, SafeRoute and the Microsoft Foundry orchestrator were slowest in the last hour? | `requests` |
| `trace-dependency-failures.kql` | traces | Which dependency calls (HTTP, PostgreSQL, Azure Managed Redis, Microsoft Foundry) failed, and how slow were they? | `dependencies` |
| `agent-latency-token-budget.kql` | agents | What are agent p50/p95 latency and token usage, and how many calls exceeded the 4,000-token budget? | `dependencies` |
| `aks-pod-restarts.kql` | aks | Which GuardianMesh pods restarted, how often, and why did the container last stop? | `KubePodInventory` |
| `circuit-breaker-trips.kql` | resiliency | How often did the SafeRoute circuit breaker open and recover, and how many responses came from the cache or the static fallback? | `customEvents`, `traces` |

The agent query reads OpenTelemetry generative AI attributes (`gen_ai.agent.name`, `gen_ai.request.model`, `gen_ai.usage.input_tokens`, `gen_ai.usage.output_tokens`) from `customDimensions`. The circuit-breaker query reads `circuit.to_state` and `guidance.source`, which match the state names and fallback sources in the SafeRoute circuit breaker package (AB#936).

## Offline validation

`validate-kql.sh` checks headers, allowed categories, declared tables, balanced parentheses, brackets and strings, read-only queries (no management commands), and the absence of secrets, GUIDs and legacy product names. `test-validate-kql.sh` proves the validator rejects each kind of problem.

### Bash

```bash
bash infra/observability/kql/validate-kql.sh
bash infra/observability/kql/test-validate-kql.sh
shellcheck infra/observability/kql/*.sh
```

### PowerShell

```powershell
bash infra/observability/kql/validate-kql.sh
bash infra/observability/kql/test-validate-kql.sh
```

### ClickOps

1. Open the pull request on GitHub and confirm **PR checks**, including the shellcheck step, is green.
2. After an approved deployment with observability enabled, open the Log Analytics workspace in the Azure portal, select **Logs**, paste a query from the pack and select **Run**.
3. Pin a useful result to an Azure Monitor dashboard with **Pin to dashboard**.

## Incident triage runbooks

### Runbook 1: Slow or failing citizen requests

1. Run `distributed-traces.kql` and note the `operation_Id` of the slowest or failed requests.
2. Open the end-to-end transaction for that `operation_Id` in Application Insights.
3. Run `trace-dependency-failures.kql` to see whether PostgreSQL, Azure Managed Redis or Microsoft Foundry is the failing dependency.
4. Run `aks-pod-restarts.kql`. Restarts with `OOMKilled` point to memory limits; probe failures point to startup or readiness problems.
5. Compare with the latest rollout. If a canary or green version is worse, roll back using [`deployment-strategies.md`](deployment-strategies.md).

### Runbook 2: Agent latency or token budget exceeded

1. Run `agent-latency-token-budget.kql`.
2. If `overBudget` is above zero, check whether prompts or retrieved context grew, and whether the Model Router sent calls to a larger model.
3. If `p95Ms` rose without a token increase, check `trace-dependency-failures.kql` for slow Microsoft Foundry calls.
4. Record the agent, model, token counts and action in the build log.

### Runbook 3: Circuit breaker trips

1. Run `circuit-breaker-trips.kql` and find the windows where `trips` increased.
2. Check `cachedFallbacks` and `degradedFallbacks`. Cached fallbacks mean citizens still received earlier guidance; degraded fallbacks mean only the static message was available.
3. Run `trace-dependency-failures.kql` filtered to `saferoute` to find why Sustainability calls failed.
4. Confirm the breaker returned to `closed` (`recoveries`). If it keeps reopening, keep the fallback in place and investigate Sustainability before the next release.

### Runbook 4: AKS pod restarts

1. Run `aks-pod-restarts.kql`.
2. For each pod, read `lastStatus`: `CrashLoopBackOff` means the container exits on start; `OOMKilled` means it exceeded its memory limit.
3. Check the container logs for the pod in `ContainerLogV2` around the restart time.
4. If the restarts began with a new image tag, roll back to the previous tag.

## Important notes to remember

- Queries are read-only. The validator rejects management commands such as `.drop` and `.set`.
- Keep IDs, keys and connection strings out of query files; the validator fails on GUIDs and secret-like assignments.
- Table and column names follow Application Insights workspace-based schema (`requests`, `dependencies`) and Container Insights (`KubePodInventory`).
- The observability module stays off by default (`deployObservability=false`), so this pack adds no cost.

## Ideas and suggestions

- Add a saved-search or workbook definition that groups these queries by runbook.
- Add a query for canary versus stable error rates once canary traffic is enabled.
- Feed the triage runbooks to an operations agent, such as Azure SRE Agent, as investigation steps.
