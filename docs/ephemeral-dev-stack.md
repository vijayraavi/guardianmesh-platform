# Ephemeral dev Stack: AKS Free (AB#902)

`infra/envs/dev/` defines the daily **ephemeral dev stack**: one AKS **Free** tier cluster with a single `Standard_B2s` system node, deployed to `rg-guardianmesh-dev` as the deployment stack `stack-guardianmesh-dev` with `--action-on-unmanage deleteAll`. Every resource carries CAF tags plus the TTL tags that the hourly reaper (AB#903) reads.

> **No deployment yet.** Validated with `az bicep build`, `az bicep lint`, `az bicep build-params`, `az deployment group what-if` and stack what-if/validate only. Nothing is created until Vijay approves.

## Layout

```
infra/envs/dev/
├── main.bicep          # entry point: TTL calculation, tags, outputs
├── dev.bicepparam      # parameters for dev
└── modules/
    └── aks.bicep       # AVM avm/res/container-service/managed-cluster:0.15.0
scripts/dev-stack.sh    # what-if | validate | deploy | show | teardown
```

## Cluster settings

| Setting | Value | Why |
| --- | --- | --- |
| SKU tier | `Free` | No cluster management fee |
| Node pool | 1 × `Standard_B2s` (x64), Azure Linux, System mode | Smallest practical x64 size; centralindia quota check showed 0/20 vCPUs used |
| Identity | System-assigned managed identity | No service principal secret. Without it, stack validation fails with "Required parameter servicePrincipalProfile is missing" |
| Auth | Entra ID integration with Azure RBAC, local accounts disabled | No static kubeconfig credentials |
| Workload identity | OIDC issuer + workload identity enabled | Pods can use federated identities later |
| API server public access | Enabled | Smoke tests from GitHub runners need to reach the API |

## Tags

| Tag | Value |
| --- | --- |
| `project` | `GuardianMesh` |
| `environment` | `dev` |
| `managedBy` | `bicep` |
| `lifecycle` | `ephemeral` |
| `ttlHours` | `4` |
| `expiresAtUtc` | deployment time (UTC) + `ttlHours`, format `yyyy-MM-ddTHH:mm:ssZ` |
| `owner`, `costCenter` | `vijayraavi`, `learning` |

`expiresAtUtc` is computed with `utcNow()` as the default of `deployedAtUtc`, so it is fixed at deployment time. The deployment stack itself is stamped with the same `lifecycle`, `ttlHours` and `expiresAtUtc` tags by `scripts/dev-stack.sh deploy`.

## Validate (no resources created)

### ClickOps
1. Open the repository in VS Code with the **Bicep** extension to see build and lint diagnostics.
2. Azure Portal → **Resource groups** → `rg-guardianmesh-dev` → **Deployment stacks** shows stacks after an approved deployment. There is no portal what-if for a local file.

### Bash
```bash
az bicep build --file infra/envs/dev/main.bicep --stdout > /dev/null
az bicep lint  --file infra/envs/dev/main.bicep
az bicep lint  --file infra/envs/dev/modules/aks.bicep
az bicep build-params --file infra/envs/dev/dev.bicepparam --stdout > /dev/null

# Read-only previews
az deployment group what-if --resource-group rg-guardianmesh-dev \
  --template-file infra/envs/dev/main.bicep --parameters infra/envs/dev/dev.bicepparam
bash scripts/dev-stack.sh what-if
bash scripts/dev-stack.sh validate
```

### PowerShell
```powershell
az bicep build --file infra/envs/dev/main.bicep --stdout > $null
az bicep lint  --file infra/envs/dev/main.bicep
az bicep build-params --file infra/envs/dev/dev.bicepparam --stdout > $null

New-AzResourceGroupDeployment -ResourceGroupName 'rg-guardianmesh-dev' `
  -TemplateFile 'infra/envs/dev/main.bicep' -TemplateParameterFile 'infra/envs/dev/dev.bicepparam' -WhatIf
```

## Deploy (only after Vijay approves)

### Bash
```bash
CONFIRM_DEPLOY=yes bash scripts/dev-stack.sh deploy
bash scripts/dev-stack.sh show
```

### PowerShell
```powershell
$expires = (Get-Date).ToUniversalTime().AddHours(4).ToString('yyyy-MM-ddTHH:mm:ssZ')
az stack group create --name stack-guardianmesh-dev --resource-group rg-guardianmesh-dev `
  --template-file infra/envs/dev/main.bicep --parameters infra/envs/dev/dev.bicepparam `
  --action-on-unmanage deleteAll --deny-settings-mode none `
  --tags project=GuardianMesh environment=dev managedBy=bicep lifecycle=ephemeral ttlHours=4 "expiresAtUtc=$expires" --yes
```

## Teardown

Deleting the stack with `deleteAll` deletes the AKS cluster and everything the stack manages, including the managed node resource group created by AKS.

### ClickOps
Azure Portal → **Resource groups** → `rg-guardianmesh-dev` → **Deployment stacks** → `stack-guardianmesh-dev` → **Delete** → choose **Delete resources** for managed resources → **Delete**.

### Bash
```bash
CONFIRM_TEARDOWN=yes bash scripts/dev-stack.sh teardown

# Equivalent direct command
az stack group delete --name stack-guardianmesh-dev --resource-group rg-guardianmesh-dev \
  --action-on-unmanage deleteAll --yes

# Verify nothing is left
az resource list --resource-group rg-guardianmesh-dev --output table
```

### PowerShell
```powershell
Remove-AzResourceGroupDeploymentStack -Name 'stack-guardianmesh-dev' -ResourceGroupName 'rg-guardianmesh-dev' `
  -ActionOnUnmanage DeleteAll -Force

Get-AzResource -ResourceGroupName 'rg-guardianmesh-dev'
```

## Important notes to remember

- Do not deploy until Vijay approves. One `Standard_B2s` node costs about ₹4.16/hour, so a forgotten cluster is the main budget risk; the 4-hour TTL reaper (AB#903) is the safety net.
- AKS creates a separate node resource group. It is managed by AKS and removed when the cluster is deleted.
- `utcNow()` is only allowed as a parameter default, which is why `deployedAtUtc` is a parameter.
- what-if and validate output include the subscription ID. Redact it before sharing.
- The resource group `rg-guardianmesh-dev` itself is tagged `lifecycle=ephemeral-4h`; resources inside use `lifecycle=ephemeral` plus `ttlHours=4`. The reaper accepts both values.

## Ideas and suggestions

- Add PostgreSQL Flexible Server (B1ms) and Azure Managed Redis (B0) to the dev stack in later stories, keeping the same TTL tags.
- Reuse this pattern for `stg`, `uat` and `prod` with their own `.bicepparam` files.
- Send AKS logs to the core Log Analytics workspace once the core exists.
