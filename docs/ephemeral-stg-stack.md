# Ephemeral stg Stack: dev Bicep Reused (AB#907)

The staging environment reuses the ephemeral dev template `infra/envs/dev/main.bicep` with its own parameter file `infra/envs/stg/stg.bicepparam`. There is no second copy of the Bicep, so dev and stg always have the same cluster settings: AKS **Free** tier, one `Standard_B2s` system node, system-assigned identity, Entra ID with Azure RBAC, and the 4-hour TTL tags. The stack is `stack-guardianmesh-stg` in `rg-guardianmesh-stg` with `--action-on-unmanage deleteAll`.

> **No deployment yet.** Validated with `az bicep build`, `az bicep lint`, `az bicep build-params`, stack what-if and stack validate only. Nothing is created until Vijay approves.

## Layout

```
infra/envs/dev/main.bicep        # shared template; environment allowed values: dev, stg, uat, prod (AB#917)
infra/envs/dev/dev.bicepparam    # dev parameters
infra/envs/stg/stg.bicepparam    # stg parameters (using '../dev/main.bicep')
scripts/dev-stack.sh             # ENV=dev (default) or ENV=stg
```

## stg parameter differences

| Parameter | dev | stg |
| --- | --- | --- |
| `environment` | `dev` | `stg` (also sets the `environment` tag) |
| `aksName` | `aks-guardianmesh-dev` | `aks-guardianmesh-stg` |
| `aksDnsPrefix` | `guardianmesh-dev` | `guardianmesh-stg` |
| `ttlHours` | 4 | 4 |
| `nodeVmSize`, `nodeCount` | `Standard_B2s`, 1 | `Standard_B2s`, 1 |

## Run

### ClickOps
1. Azure portal → **Resource groups** → **rg-guardianmesh-stg** → confirm it is empty before any deployment.
2. After a future approved deployment: **rg-guardianmesh-stg** → **Deployment stacks** → **stack-guardianmesh-stg** shows the managed AKS cluster and its tags.

### Bash
```bash
az bicep build --file infra/envs/dev/main.bicep --stdout > /dev/null
az bicep lint --file infra/envs/dev/main.bicep
az bicep build-params --file infra/envs/stg/stg.bicepparam --stdout > /dev/null

# Read-only stack what-if and validation for stg
ENV=stg bash scripts/dev-stack.sh what-if
ENV=stg bash scripts/dev-stack.sh validate

# Deploy and teardown stay gated (only after Vijay approves)
ENV=stg CONFIRM_DEPLOY=yes bash scripts/dev-stack.sh deploy
ENV=stg CONFIRM_TEARDOWN=yes bash scripts/dev-stack.sh teardown
```

### PowerShell
```powershell
az bicep build --file infra/envs/dev/main.bicep --stdout | Out-Null
az bicep build-params --file infra/envs/stg/stg.bicepparam --stdout | Out-Null

# The helper is a Bash script; run it from Git Bash or WSL on Windows.
$env:ENV = 'stg'
bash scripts/dev-stack.sh what-if
bash scripts/dev-stack.sh validate
```

## Validation result (read-only)

- Stack what-if for `rg-guardianmesh-stg`: one change, create `aks-guardianmesh-stg` (SKU tier `Free`), tagged `environment=stg`, `lifecycle=ephemeral`, `ttlHours=4`.
- Stack validate for `stack-guardianmesh-stg`: `error: null`, `actionOnUnmanage: Delete`.
- The default `ENV=dev` what-if still shows only `aks-guardianmesh-dev` in `rg-guardianmesh-dev`.
- `rg-guardianmesh-stg` and `rg-guardianmesh-dev` are still empty. Stored what-if results were deleted after review.

## Important notes to remember

- `ENV` accepts only `dev` or `stg`. Any other value stops the script before it calls Azure.
- uat and prod are weekend validation environments with their own parameter files (AB#910); do not point this script at them.
- The TTL reaper (AB#903) already allows `rg-guardianmesh-stg`, so an expired stg stack is cleaned up like dev.
- what-if output contains the subscription ID. Redact it before pasting it anywhere public.
- Deploy and teardown need `CONFIRM_DEPLOY=yes` or `CONFIRM_TEARDOWN=yes`, and only after Vijay approves.

## Ideas and suggestions

- Add stg to the Bicep PR validation what-if (AB#900) so pull requests show the stg preview automatically.
- Use the stg cluster for promotion smoke tests in the daily loop workflow (AB#908).
- Consider a smaller TTL for stg if promotion tests finish quickly, to save node hours.
