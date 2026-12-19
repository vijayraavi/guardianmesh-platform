# Persistent Core Baseline Bicep (AB#898)

`infra/core/` defines the baseline of the **Persistent Core** resource group `rg-guardianmesh-core`: Azure Container Registry (Basic), Key Vault (Azure RBAC authorization) and a Log Analytics workspace. All modules wrap **Azure Verified Modules (AVM)** and apply the same CAF tags as the resource group.

> **No deployment yet.** This story is validated with `az bicep build`, `az bicep lint` and `az deployment group what-if` only. Nothing is created until Vijay approves. The deployment stack wrapper and `core.bicepparam` are AB#899.

## Layout

```
infra/core/
├── main.bicep                      # resource-group scope entry point, parameters, outputs
└── modules/
    ├── container-registry.bicep    # AVM avm/res/container-registry/registry:0.13.3 (Basic, admin user off)
    ├── key-vault.bicep             # AVM avm/res/key-vault/vault:0.15.0 (RBAC mode, purge protection, soft delete 7 days)
    └── log-analytics.bicep         # AVM avm/res/operational-insights/workspace:0.16.2 (PerGB2018, 30-day retention)
```

| Resource | Name | SKU / key settings | Cost note |
| --- | --- | --- | --- |
| Container Registry | `acrguardianmesh` | Basic, admin user disabled (pulls use managed identity) | Small fixed daily fee |
| Key Vault | `kv-guardianmesh-core` | Standard, `enableRbacAuthorization: true`, purge protection on | Per 10k operations; ~₹0 at this scale |
| Log Analytics | `log-guardianmesh-core` | PerGB2018, 30-day retention | Pay per GB ingested; first GB/day is free on some plans |

Tags on every resource: `project=GuardianMesh`, `environment=core`, `managedBy=bicep`, `lifecycle=persistent`, `owner=vijayraavi`, `costCenter=learning`.

## Validate (no resources created)

### ClickOps
1. Open the repository in VS Code with the **Bicep** extension; problems appear in the **Problems** panel.
2. what-if has no portal equivalent for a local file. In the portal, **Deploy a custom template** → **Edit parameters**/**Review + create** is a real deployment, so do **not** use it for this story.

### Bash (Azure CLI)
```bash
az bicep build --file infra/core/main.bicep --stdout > /dev/null
az bicep lint  --file infra/core/main.bicep
for f in infra/core/modules/*.bicep; do az bicep lint --file "$f"; done

# Read-only preview against the core resource group
az deployment group what-if \
  --resource-group rg-guardianmesh-core \
  --template-file infra/core/main.bicep
```

### PowerShell (Az)
```powershell
az bicep build --file infra/core/main.bicep --stdout > $null
az bicep lint  --file infra/core/main.bicep

New-AzResourceGroupDeployment -ResourceGroupName 'rg-guardianmesh-core' `
  -TemplateFile 'infra/core/main.bicep' -WhatIf
```

## Expected what-if result

`3 to create` (`acrguardianmesh`, `kv-guardianmesh-core`, `log-guardianmesh-core`) and `1 to ignore` (the existing user-assigned managed identity `id-guardianmesh-cicd`).

## Important notes to remember

- Do not deploy until Vijay approves; the subscription `STAR` has a shared ₹8,000/month GST-inclusive limit.
- Key Vault **purge protection cannot be turned off** once enabled, and a deleted vault's name stays reserved during soft-delete retention. This is intentional for a persistent core.
- ACR and Key Vault names are globally unique; both were checked as available on Dec 19, 2026.
- what-if output contains the subscription and tenant IDs. Redact them before pasting into a PR or the public repository.
- The core is persistent, so resources use `lifecycle=persistent`, not the `ephemeral-4h` lifecycle used by the daily stacks.

## Ideas and suggestions

- AB#899: wrap this template in a deployment stack with `denyDelete` and add `core.bicepparam`.
- Send Key Vault diagnostic logs to `log-guardianmesh-core` once the vault exists.
- Add a daily ingestion cap (`dailyQuotaGb`) on Log Analytics if ingestion grows.
- Add Application Insights (workspace-based) and Microsoft Foundry to the core in later stories.
