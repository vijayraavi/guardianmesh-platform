# PSRule for Azure Policy Checks (AB#905)

PSRule for Azure checks the compiled Bicep templates in `infra/` against Microsoft's Azure best-practice rules before anything is deployed. The check runs locally with `scripts/psrule-check.ps1` and on every pull request as a step of the **PR checks** workflow. It is read-only: it never signs in to Azure and never creates resources (₹0).

## What runs

| Step | Behaviour |
| --- | --- |
| Compile | `az bicep build` for every `infra/**/main.bicep`, and `az bicep build-params` for each `*.bicepparam` next to it. |
| Expand | `Export-AzRuleTemplateData` expands the compiled ARM template, with the parameter values, into individual resources. |
| Analyse | `Invoke-PSRule -Module PSRule.Rules.Azure` with the options in `ps-rule.yaml`. |
| Result | Any failed rule that is not a documented exception fails the check (exit code 1). A Markdown table is written to `out/psrule/psrule-summary.md` (git-ignored). |

Versions used: PSRule 2.9.0, PSRule.Rules.Azure 1.47.0 (pinned in the workflow), Bicep CLI 0.50.24.

## Run locally

### ClickOps
1. GitHub → **vijayraavi/guardianmesh-platform** → **Pull requests** → open a pull request.
2. Open the **Checks** tab and select **PR checks**. The step **PSRule for Azure policy check (AB#905)** shows the summary table.

### Bash
```bash
# Install the modules once (PowerShell is required for PSRule)
pwsh -NoProfile -Command 'Install-Module PSRule.Rules.Azure -Scope CurrentUser -Force'

# Run the check
pwsh -NoProfile -File scripts/psrule-check.ps1
echo "exit code: $?"
```

### PowerShell
```powershell
Install-Module PSRule.Rules.Azure -Scope CurrentUser -Force
./scripts/psrule-check.ps1
$LASTEXITCODE
```

## Suppressions

The baseline run found 21 failing rule results: 8 on the Persistent Core and 13 on the ephemeral dev AKS cluster. Each one is an accepted exception for a low-cost learning environment. Rules under `rule.exclude` are skipped for every target; `Azure.Deployment.SecureParameter` is suppressed only on the listed AVM wrapper deployments, so the same rule still applies to GuardianMesh deployments.

| Rule | Resource | Reason |
| --- | --- | --- |
| `Azure.ACR.MinSku` | ACR | Basic SKU is enough for learning; Premium adds cost. |
| `Azure.ACR.GeoReplica` | ACR | Single region (`centralindia`) by design. |
| `Azure.ACR.ExportPolicy` | ACR | Export policy is a Premium-only setting. |
| `Azure.Log.Replication` | Log Analytics | Cross-region replication is a paid resiliency feature. |
| `Azure.KeyVault.Firewall` | Key Vault | Reached from GitHub-hosted runners; RBAC and purge protection are used instead. |
| `Azure.KeyVault.Logs` | Key Vault | The core Key Vault holds no secrets yet; revisit before storing any. |
| `Azure.AKS.UptimeSLA` | AKS dev | AKS Free tier; the Standard tier SLA is paid. |
| `Azure.AKS.MinNodeCount` | AKS dev | One small system node (`Standard_B2s`) to stay within budget. |
| `Azure.AKS.ContainerInsights`, `Azure.AKS.DefenderProfile`, `Azure.AKS.AuditLogs`, `Azure.AKS.PlatformLogs` | AKS dev | Paid monitoring add-ons; clusters live 4 hours or less. |
| `Azure.AKS.AutoScaling`, `Azure.AKS.NodeMinPods`, `Azure.AKS.MaintenanceWindow`, `Azure.AKS.NodeAutoUpgrade`, `Azure.AKS.NetworkPolicy`, `Azure.AKS.AuthorizedIPs`, `Azure.AKS.SecretStore` | AKS dev | Ephemeral clusters use AKS defaults; hardening is a later improvement. |
| `Azure.Deployment.SecureParameter` | `avm-container-registry`, `avm-key-vault`, `avm-log-analytics`, `avm-aks` | Findings come from nested Azure Verified Module deployments (`tokens`, `keys` parameters), not from GuardianMesh inputs. |

## Important notes to remember

- PSRule reads options from `ps-rule.yaml` in the repository root. Keep that file name.
- An empty suppression list (`[]`) does **not** suppress a rule for all targets, and suppression target names do not support wildcards. That is why global exceptions use `rule.exclude`.
- `Invoke-PSRule -InputPath` on a folder did not expand the exported resources in this setup; the script passes each exported JSON file.
- A new failing rule fails **PR checks**. Fix the template, or add a documented exception here and in `ps-rule.yaml` in the same pull request.
- The check needs no Azure login and no secrets.

## Ideas and suggestions

- Enable network policy, node OS auto-upgrade and the Key Vault secrets provider on ephemeral AKS clusters, then remove those exceptions.
- Add Key Vault diagnostic settings to the Persistent Core Log Analytics workspace and remove `Azure.KeyVault.Logs`.
- Publish `out/psrule/psrule-summary.md` as a workflow artifact for the book evidence trail.
- Run PSRule SARIF output into GitHub code scanning once code scanning is enabled for the repository.
