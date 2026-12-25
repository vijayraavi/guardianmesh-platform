# Assert-Clean Check After Ephemeral Teardown (AB#909)

`scripts/assert-clean.sh` verifies that no deployment stacks or resources remain in the ephemeral resource groups `rg-guardianmesh-dev`, `rg-guardianmesh-stg`, `rg-guardianmesh-uat` and `rg-guardianmesh-prod` after teardown. It passes when they are empty (or do not exist), and fails and lists the leftovers otherwise. It is read-only and never inspects or changes `rg-guardianmesh-core`. `.github/workflows/assert-clean.yml` runs the offline tests and the check with OIDC login, manually or on pull requests that change these files.

## Behaviour

| Situation | Result |
| --- | --- |
| All four ephemeral resource groups empty | Exit 0, `Assert-clean passed`. |
| A resource group does not exist | Counted as clean. |
| Any stack or resource left | Exit 1, each leftover listed as `leftover stack:` or `leftover resource:`. |
| Listing fails (no access, Azure error) | Exit 1, reported as an error, never as clean. |
| `RESOURCE_GROUPS` names `rg-guardianmesh-core` | Exit 2, refused before any Azure call to it. |
| `RESOURCE_GROUPS` names anything outside the allowlist | Exit 2, refused. |

`RESOURCE_GROUPS` can narrow the check to a subset, for example `RESOURCE_GROUPS=rg-guardianmesh-dev`.

## Run

### ClickOps
1. Azure portal → **Resource groups** → open **rg-guardianmesh-dev** (then stg, uat, prod) → **Overview** shows whether any resources remain.
2. GitHub → **vijayraavi/guardianmesh-platform** → **Actions** → **Assert clean** → **Run workflow** → read the log and the job summary table.

### Bash
```bash
bash scripts/test-assert-clean.sh   # offline tests
az login
bash scripts/assert-clean.sh
RESOURCE_GROUPS=rg-guardianmesh-dev bash scripts/assert-clean.sh
```

### PowerShell
```powershell
# The scripts are Bash; run them from Git Bash or WSL on Windows.
bash scripts/test-assert-clean.sh
az login
bash scripts/assert-clean.sh

# Equivalent read-only check with Azure PowerShell
foreach ($rg in 'rg-guardianmesh-dev','rg-guardianmesh-stg','rg-guardianmesh-uat','rg-guardianmesh-prod') {
  $left = @(Get-AzResource -ResourceGroupName $rg -ErrorAction SilentlyContinue)
  "{0}: {1} resource(s)" -f $rg, $left.Count
}
```

## Important notes to remember

- The check never deletes anything. Cleaning up leftovers is the job of the teardown step or the TTL reaper (AB#903).
- `rg-guardianmesh-core` is never inspected, even if someone adds it to `RESOURCE_GROUPS`.
- A listing error fails the check, so a permissions problem cannot look like a clean environment.
- Managed disks or public IPs left behind by AKS are caught because every resource in the group is listed.

## Ideas and suggestions

- Call this check at the end of the daily loop (AB#908) after teardown.
- Run it on a schedule after the hourly reaper and alert if leftovers remain.
- Write the result table to the book evidence trail as an artifact.
