# Persistent Core Deployment Stack & Parameters (AB#899)

The Persistent Core (`rg-guardianmesh-core`: ACR Basic, Key Vault, Log Analytics from AB#898) is managed as one **deployment stack**, `stack-guardianmesh-core`. This story adds:

| File | Purpose |
| --- | --- |
| `infra/core/core.bicepparam` | Parameter file for `infra/core/main.bicep` (region `centralindia`, CAF tags, resource names) |
| `scripts/core-stack.sh` | Bash helper: `what-if` (default), `validate`, `deploy` (guarded), `show` |

> **Depends on AB#898** (PR #5), which adds `infra/core/main.bicep` and the modules. Until #898 merges, this PR targets the `feat/AB898-core-baseline-bicep` branch so it only shows the AB#899 changes. Nothing is deployed by this PR.

## Stack settings

| Setting | Value | Why |
| --- | --- | --- |
| Scope | Resource group `rg-guardianmesh-core` | Core is one resource group |
| `--action-on-unmanage` | `detachAll` | The core is persistent. If a resource is removed from the template, it stops being managed by the stack but is **not deleted**. |
| `--deny-settings-mode` | `denyDelete` | Protects core resources from accidental deletion while still allowing Bicep updates. `denyWriteAndDelete` was not chosen because it would also block legitimate updates (for example adding diagnostic settings later). |
| Stack tags | `project=GuardianMesh`, `environment=core`, `managedBy=bicep`, `lifecycle=persistent` | CAF tagging |

## Preview and validate (no changes)

### ClickOps
1. Azure Portal → **Resource groups** → `rg-guardianmesh-core` → **Deployment stacks**. Existing stacks and their deny settings are listed here. There is no portal button for stack what-if, so use the CLI for previews.
2. Deployment history of the nested module deployments appears under **Deployments**.

### Bash (Azure CLI)
```bash
az bicep build-params --file infra/core/core.bicepparam --outfile /tmp/core.parameters.json
az bicep lint --file infra/core/core.bicepparam

# Read-only stack what-if (default action)
bash scripts/core-stack.sh what-if

# Server-side validation of the stack definition
bash scripts/core-stack.sh validate
```

### PowerShell (Azure CLI / Az)
```powershell
az bicep lint --file infra/core/core.bicepparam

$rg    = 'rg-guardianmesh-core'
$stack = 'stack-guardianmesh-core'
$stackId = "/subscriptions/$((Get-AzContext).Subscription.Id)/resourceGroups/$rg/providers/Microsoft.Resources/deploymentStacks/$stack"

az stack-whatif group create --name "wi-$stack-preview" --resource-group $rg --stack-id $stackId `
  --template-file infra/core/main.bicep --parameters infra/core/core.bicepparam `
  --action-on-unmanage detachAll --deny-settings-mode denyDelete --retention-interval P1D

az stack group validate --name $stack --resource-group $rg `
  --template-file infra/core/main.bicep --parameters infra/core/core.bicepparam `
  --action-on-unmanage detachAll --deny-settings-mode denyDelete
```

## Create or update the stack (only after Vijay approves)

### Bash
```bash
CONFIRM_DEPLOY=yes bash scripts/core-stack.sh deploy
bash scripts/core-stack.sh show
```

### PowerShell
```powershell
az stack group create --name 'stack-guardianmesh-core' --resource-group 'rg-guardianmesh-core' `
  --template-file infra/core/main.bicep --parameters infra/core/core.bicepparam `
  --action-on-unmanage detachAll --deny-settings-mode denyDelete `
  --tags project=GuardianMesh environment=core managedBy=bicep lifecycle=persistent --yes
```

## Remove the stack later (only if intentionally retiring the core)

```bash
# Deletes the stack object and detaches resources; resources stay in Azure.
az stack group delete --name stack-guardianmesh-core --resource-group rg-guardianmesh-core \
  --action-on-unmanage detachAll --deny-settings-mode none
```

```powershell
Remove-AzResourceGroupDeploymentStack -Name 'stack-guardianmesh-core' -ResourceGroupName 'rg-guardianmesh-core' `
  -ActionOnUnmanage DetachAll -DenySettingsMode None
```

## Important notes to remember

- Do not run `deploy` until Vijay approves; the script refuses unless `CONFIRM_DEPLOY=yes` is set. The subscription `STAR` has a shared ₹8,000/month GST-inclusive limit.
- Stack what-if stores a temporary result (`Microsoft.Resources/deploymentStacksWhatIfResults`) in the resource group. It is deleted automatically after the retention interval (`P1D` here) and can be removed with `az stack-whatif group delete`.
- `denyDelete` blocks deleting managed resources, including through the portal, until the deny setting is changed on the stack.
- What-if and validate output include subscription and tenant IDs. Redact them before sharing.
- `az stack group what-if` does not exist; use `az stack-whatif group create` (Azure CLI with deployment stack what-if support).

## Ideas and suggestions

- Add the core stack what-if to the PR validation workflow (AB#900) once #898 and #899 are merged.
- Move from `denyDelete` to `denyWriteAndDelete` after the core design stabilizes, if stricter drift protection is wanted.
- Export stack outputs (registry login server, Key Vault URI, workspace ID) for the ephemeral environment stacks.
