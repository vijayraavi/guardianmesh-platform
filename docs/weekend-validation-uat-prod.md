# uat/prod Parameter Files for Weekend Validation (AB#910)

`infra/envs/uat/uat.bicepparam` and `infra/envs/prod/prod.bicepparam` describe the ephemeral uat and prod stacks used only in weekend validation windows. Since AB#917 they use the shared ephemeral template `infra/envs/dev/main.bicep`, the same template as dev and stg: AKS **Free** tier, one `Standard_B2s` system node, system-assigned identity, Entra ID with Azure RBAC, and the 4-hour TTL tags. The template allows `environment` values `dev`, `stg`, `uat` and `prod`, and every environment sets its own names in its parameter file.

> **No deployment yet.** Validated with `az bicep build`, `az bicep lint`, `az bicep build-params`, stack what-if and stack validate only. Nothing is created until Vijay approves.

## One shared template (AB#917)

`uat` and `prod` first used a separate copy, `infra/envs/validation/main.bicep`, so that pull request would not conflict with the stg change (AB#907). After both were merged, AB#917 removed that copy and pointed `uat.bicepparam` and `prod.bicepparam` at `infra/envs/dev/main.bicep`, whose `environment` parameter now allows `dev`, `stg`, `uat` and `prod`. The compiled resources are the same; only the nested module deployment name differs (`dev-aks` instead of `validation-aks`), which does not change any Azure resource.

## Layout

```
infra/envs/dev/main.bicep          # shared template for dev, stg, uat and prod
infra/envs/uat/uat.bicepparam      # uat parameters
infra/envs/prod/prod.bicepparam    # prod parameters
infra/envs/dev/modules/aks.bicep   # shared AKS module (AVM managed-cluster 0.15.0)
```

| Parameter | uat | prod |
| --- | --- | --- |
| `environment` | `uat` | `prod` |
| `aksName` | `aks-guardianmesh-uat` | `aks-guardianmesh-prod` |
| `aksDnsPrefix` | `guardianmesh-uat` | `guardianmesh-prod` |
| `ttlHours` | 4 | 4 |
| `nodeVmSize`, `nodeCount` | `Standard_B2s`, 1 | `Standard_B2s`, 1 |

## Run

### ClickOps
1. Azure portal → **Resource groups** → **rg-guardianmesh-uat** or **rg-guardianmesh-prod** → confirm the group is empty before any weekend validation deployment.
2. After a future approved deployment: open the resource group → **Deployments** or **Deployment stacks** to see the AKS cluster and its tags.

### Bash
```bash
az bicep build --file infra/envs/dev/main.bicep --stdout > /dev/null
az bicep lint --file infra/envs/dev/main.bicep
for e in uat prod; do az bicep build-params --file "infra/envs/$e/$e.bicepparam" --stdout > /dev/null; done

# Read-only stack what-if (example for uat; use prod the same way)
az login
SUB=$(az account show --query id -o tsv)
az stack-whatif group create --name "wi-uat-$(date -u +%Y%m%d%H%M%S)" \
  --resource-group rg-guardianmesh-uat \
  --stack-id "/subscriptions/$SUB/resourceGroups/rg-guardianmesh-uat/providers/Microsoft.Resources/deploymentStacks/stack-guardianmesh-uat" \
  --template-file infra/envs/dev/main.bicep \
  --parameters infra/envs/uat/uat.bicepparam \
  --action-on-unmanage deleteAll --deny-settings-mode none --retention-interval P1D
```

### PowerShell
```powershell
az bicep build --file infra/envs/dev/main.bicep --stdout | Out-Null
foreach ($e in 'uat', 'prod') { az bicep build-params --file "infra/envs/$e/$e.bicepparam" --stdout | Out-Null }

az stack group validate --name stack-guardianmesh-prod --resource-group rg-guardianmesh-prod `
  --template-file infra/envs/dev/main.bicep --parameters infra/envs/prod/prod.bicepparam `
  --action-on-unmanage deleteAll --deny-settings-mode none
```

## Validation result (read-only)

- `build-params` passes for `uat.bicepparam` and `prod.bicepparam`.
- Stack what-if on `rg-guardianmesh-uat`: one change, create `aks-guardianmesh-uat` (Free tier), tags `environment=uat`, `lifecycle=ephemeral`, `ttlHours=4`.
- Stack what-if on `rg-guardianmesh-prod`: one change, create `aks-guardianmesh-prod` (Free tier), tags `environment=prod`, `lifecycle=ephemeral`, `ttlHours=4`.
- Stack validate for both: `error: null`, `actionOnUnmanage: Delete`.
- Both resource groups are still empty. Stored what-if results were deleted after review.

## Important notes to remember

- uat and prod here are ephemeral weekend validation stacks, not always-on environments. The TTL reaper (AB#903) already allows both resource groups.
- Do not deploy to uat or prod outside an approved weekend validation window.
- Keep environment differences in the `.bicepparam` files, not in copies of the template.
- what-if output contains the subscription ID. Redact it before sharing.

## Ideas and suggestions

- Add a check that fails if a new environment adds its own copy of the template.
- Add uat and prod to the Bicep PR validation what-if (AB#900).
- Add a weekend-only schedule guard so validation deployments cannot start on weekdays.
