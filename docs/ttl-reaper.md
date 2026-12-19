# 4-Hour TTL Reaper (AB#903)

`.github/workflows/ttl-reaper.yml` runs `scripts/ttl-reaper.sh` every hour. It finds deployment stacks and resources whose TTL has expired in the ephemeral resource groups and, **in dry-run mode by default**, only lists them. Nothing is deleted unless a manual run explicitly turns dry run off and confirms.

## Rules

| Rule | Behaviour |
| --- | --- |
| Allowlist | Only `rg-guardianmesh-dev`, `rg-guardianmesh-stg`, `rg-guardianmesh-uat`, `rg-guardianmesh-prod` are scanned |
| Hard block | `rg-guardianmesh-core` is never inspected for deletion; any resource group outside the allowlist is refused before every delete |
| Lifecycle | Only `lifecycle=ephemeral` or `lifecycle=ephemeral-4h` can be candidates. `lifecycle=persistent` and untagged items are kept |
| Expiry | `expiresAtUtc` in the past → expired. If `expiresAtUtc` is missing, older than `ttlHours` (default 4) by creation time → expired. Unparseable dates are kept |
| Order | Expired stacks are deleted first with `deleteAll`; remaining expired resources are then checked |
| Dry run | Default `DRY_RUN=true`. Scheduled and pull request runs are always dry runs |
| Delete | Only a manual run with `dry_run=false` **and** `confirm=delete-expired` (`REAPER_CONFIRM`) deletes |

The tag convention matches AB#902: `lifecycle=ephemeral`, `ttlHours=4`, `expiresAtUtc` in `yyyy-MM-ddTHH:mm:ssZ`.

## Run

### ClickOps
1. GitHub → **vijayraavi/guardianmesh-platform** → **Actions** → **TTL reaper** → **Run workflow**.
2. Leave **Dry run** checked and click **Run workflow**. Open the run to see the candidate list and the job summary.
3. To delete (only after reviewing a dry run and with Vijay's approval): uncheck **Dry run** and type `delete-expired` in **confirm**.

### Bash
```bash
# Local dry run with an existing Azure CLI sign-in
az login
DRY_RUN=true bash scripts/ttl-reaper.sh

# Offline tests of the expiry logic
bash scripts/test-ttl-reaper.sh

# Manual dry run in GitHub Actions
gh workflow run ttl-reaper.yml --repo vijayraavi/guardianmesh-platform --ref main -f dry_run=true
```

### PowerShell
```powershell
# Local dry run (Git Bash or WSL runs the Bash script)
$env:DRY_RUN = 'true'
bash scripts/ttl-reaper.sh

# Inspect TTL tags in an ephemeral resource group
Get-AzResource -ResourceGroupName 'rg-guardianmesh-dev' |
  Select-Object Name, ResourceType, @{n='lifecycle';e={$_.Tags['lifecycle']}}, @{n='expiresAtUtc';e={$_.Tags['expiresAtUtc']}}

gh workflow run ttl-reaper.yml --repo vijayraavi/guardianmesh-platform --ref main -f dry_run=true
```

## Important notes to remember

- Keep the reaper in dry-run mode until Vijay approves deletion. Deleting stacks removes every resource they manage.
- The reaper never touches `rg-guardianmesh-core`. Do not add it to the allowlist.
- Untagged resources are kept on purpose. Tag every ephemeral resource so expired ones can be found.
- AKS creates a node resource group outside the allowlist. Delete the cluster through its stack (`deleteAll`) so AKS removes that node resource group too.
- The workflow uses passwordless OIDC (`azure/login@v2`, `id-token: write`) and the `main` federated credential.

## Ideas and suggestions

- After a review period in dry-run mode, allow scheduled runs to delete by setting the schedule path to delete mode behind a repository variable.
- Post the reaper summary to an issue or the build log as cost evidence.
- Add an alert if the same expired candidate appears in several consecutive runs.
