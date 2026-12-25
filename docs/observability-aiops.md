# Observability and AIOps: Optional OpenTelemetry, Azure Monitor and Application Insights (AB#935)

Optional Bicep module for the observability foundation used by Chapter 13 (*Observability with Distributed Traces & KQL*) and by AIOps investigations later in the book.

> **Off by default, ₹0.** `deployObservability` defaults to `false`. The module is not wired into the ephemeral stack or any workflow, and nothing in this change is deployed.

## Resources

`infra/modules/observability/observability.bicep` creates these only when `deployObservability` is `true`:

| Resource | Purpose | Cost control |
| --- | --- | --- |
| Log Analytics workspace | Store for traces, container logs and Kubernetes events. | Pay-as-you-go, 30-day retention, daily ingestion cap of 1 GB. |
| Application Insights (workspace-based) | Receives OpenTelemetry traces, metrics and logs from the services and Microsoft Foundry agents. | `DisableLocalAuth: true`: no instrumentation keys; telemetry is sent with Microsoft Entra ID. |
| Data collection endpoint | Endpoint used by the Azure Monitor agent. | Created only with the module. |
| Container Insights data collection rule | Collects `ContainerLogV2`, Kubernetes events and pod inventory from AKS. | Collects only the listed streams. |

`infra/modules/observability/main.bicep` is a validation entry point so PSRule for Azure, which compiles every `infra/**/main.bicep`, checks the module.

OpenTelemetry flow (planned):

1. Sustainability, SafeRoute and the Foundry orchestrator emit traces with the Azure Monitor OpenTelemetry distro.
2. The exporter authenticates with workload identity on AKS (passwordless OIDC), never with an instrumentation key.
3. Application Insights stores the telemetry in the Log Analytics workspace.
4. KQL queries and Azure Monitor dashboards show request paths, failures and latency, including canary comparisons.

## AIOps runbook: investigate a failing service

1. **Confirm the symptom.** Check `/readyz` and `/healthz` and the deployment rollout status.
2. **Find the failing requests.** Query failed requests and exceptions in Application Insights for the last 30 minutes.
3. **Follow the trace.** Open the end-to-end transaction for a failed operation ID and find the slowest or failing dependency.
4. **Check the platform.** Look at `ContainerLogV2` for restarts, OOMKilled events and probe failures.
5. **Correlate with the release.** Compare the error rate before and after the latest image tag; if a canary or green version is worse, roll back using [`docs/deployment-strategies.md`](deployment-strategies.md).
6. **Record the fix.** Add the cause, fix and prevention to the build log.

Example KQL (for use after the module is enabled):

```kusto
requests
| where timestamp > ago(30m)
| summarize total = count(), failed = countif(success == false) by cloud_RoleName, bin(timestamp, 5m)
| extend failureRate = round(100.0 * failed / total, 2)
| order by timestamp desc
```

```kusto
ContainerLogV2
| where TimeGenerated > ago(30m)
| where LogLevel in ("ERROR", "CRITICAL")
| project TimeGenerated, PodName, ContainerName, LogMessage
| take 50
```

## Validate

### ClickOps

1. Open the pull request on GitHub and confirm **PR checks**, including the Bicep build and lint step and **PSRule for Azure**, is green.
2. In the Azure portal, after an approved deployment only, open **Application Insights** and confirm **Local authentication** is disabled under **Properties**.

### Bash

```bash
bicep build infra/modules/observability/observability.bicep --stdout > /dev/null
bicep lint infra/modules/observability/observability.bicep
bicep build infra/modules/observability/main.bicep --stdout > /dev/null
bicep lint infra/modules/observability/main.bicep
pwsh -File scripts/psrule-check.ps1

# Read-only preview, only when a deployment is approved:
# az deployment group what-if -g rg-guardianmesh-dev -f infra/modules/observability/main.bicep -p deployObservability=true
```

### PowerShell

```powershell
bicep build infra/modules/observability/main.bicep --stdout > $null
bicep lint infra/modules/observability/main.bicep
./scripts/psrule-check.ps1

# Read-only preview, only when a deployment is approved:
# New-AzResourceGroupDeployment -ResourceGroupName rg-guardianmesh-dev -TemplateFile infra/modules/observability/main.bicep -deployObservability $true -WhatIf
```

## Results recorded for this change

- `bicep build` and `bicep lint`: clean for both files, no warnings.
- PSRule for Azure: `infra/modules/observability/main.bicep` with defaults passed (16 passed, 0 failed). The exported default resources are only the module deployment objects; no workspace, Application Insights, endpoint or rule.
- PSRule for Azure with `deployObservability = true` (temporary parameter file, deleted afterwards): 30 passed, 0 failed.
- No `what-if` against Azure and no deployment. Added Azure cost: ₹0.

## Important notes to remember

- Keep `deployObservability` at `false` until the owner approves the ingestion cost.
- Application Insights local authentication is disabled. Use Microsoft Entra ID with workload identity for telemetry.
- The daily ingestion cap limits surprise costs but drops data after the cap is reached.
- The module is standalone. Connecting it to the ephemeral AKS stack is a later, separate change.

## Ideas and suggestions

- Add an Application Insights availability test for the citizen portal once it is hosted.
- Add alert rules for failure rate and p95 latency that feed canary rollback decisions.
- Add Azure Monitor dashboards with Grafana for the end-to-end trace view in Chapter 13.
