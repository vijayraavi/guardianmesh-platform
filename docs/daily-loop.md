# Daily Loop Workflow: Deploy, Smoke, Evidence, Teardown (AB#908)

`.github/workflows/daily-loop.yml` is a manual (`workflow_dispatch`) workflow for the daily ephemeral loop in dev. It runs `scripts/daily-loop.sh` in phases: **plan** (read-only stack what-if), **deploy**, **smoke**, **evidence** and **teardown**. The default run is a **dry run**: it runs the offline tests, the plan and evidence collection, and deploys nothing. Real deployment stays disabled until Vijay approves billable resources.

## Phases and gates

| Phase | Workflow condition | What it does |
| --- | --- | --- |
| Offline tests | always | `scripts/test-daily-loop.sh` with a fake `az`; no Azure calls. |
| Plan | always | Read-only stack what-if for `stack-guardianmesh-dev` in `rg-guardianmesh-dev`; the stored what-if result is deleted afterwards. |
| Deploy | only when dry run is off | Creates the dev stack. Refused unless `DRY_RUN=false`, `ALLOW_DEPLOY=yes` and `CONFIRM_LOOP=run-daily-loop`. |
| Smoke | only when dry run is off | Checks that `aks-guardianmesh-dev` reports `provisioningState=Succeeded`. |
| Evidence | `always()` | Writes a redacted Markdown file under `${RUNNER_TEMP:-/tmp}/guardianmesh-daily-loop-evidence/` (outside the repository) and uploads it as the `daily-loop-evidence` artifact. |
| Teardown | `always()` and only when dry run is off | Deletes `stack-guardianmesh-dev` with `--action-on-unmanage deleteAll`, so it also runs if deploy or smoke failed. Same gates as deploy. |

Three gates protect every change:

1. **Dry run** is on by default. Pull request runs are always dry runs.
2. **`ALLOW_DEPLOY`** is a repository variable. It is not set, so it defaults to `no`. Vijay sets it to `yes` only after approving billable resources.
3. **Confirmation**: the manual run must type `run-daily-loop`.

The script only works on `rg-guardianmesh-dev`. Any other resource group, including `rg-guardianmesh-core`, is refused. Login uses OIDC (`azure/login@v2`, `id-token: write`) with the `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID` secrets. No stored Azure credentials.

## Run

### ClickOps
1. GitHub → **vijayraavi/guardianmesh-platform** → **Actions** → **Daily loop** → **Run workflow**.
2. Leave **Dry run** checked and select **Run workflow**. The run shows the what-if plan and uploads `daily-loop-evidence`.
3. A real loop (only after Vijay approves): set the repository variable `ALLOW_DEPLOY=yes` under **Settings → Secrets and variables → Actions → Variables**, uncheck **Dry run**, and type `run-daily-loop`.

### Bash
```bash
az login
bash scripts/test-daily-loop.sh          # offline tests
bash scripts/daily-loop.sh plan         # read-only what-if (default phase)
bash scripts/daily-loop.sh evidence     # redacted evidence file

# Real loop, only after Vijay approves billable resources
export DRY_RUN=false ALLOW_DEPLOY=yes CONFIRM_LOOP=run-daily-loop
bash scripts/daily-loop.sh deploy
bash scripts/daily-loop.sh smoke
bash scripts/daily-loop.sh evidence
bash scripts/daily-loop.sh teardown
```

### PowerShell
```powershell
# The scripts are Bash; run them from Git Bash or WSL on Windows.
az login
bash scripts/test-daily-loop.sh
bash scripts/daily-loop.sh plan
bash scripts/daily-loop.sh evidence

$env:DRY_RUN = 'false'; $env:ALLOW_DEPLOY = 'yes'; $env:CONFIRM_LOOP = 'run-daily-loop'
bash scripts/daily-loop.sh deploy
bash scripts/daily-loop.sh teardown
```

## Important notes to remember

- The default is always a dry run. Nothing is deployed by merging this PR.
- Teardown is `always()` in the workflow, and the script itself refuses teardown unless all three gates are open, so a dry run never deletes anything.
- The TTL reaper (AB#903) is the safety net if a teardown fails.
- what-if and evidence output can contain subscription IDs; the script redacts GUIDs.
- Evidence is written outside the repository (`${RUNNER_TEMP:-/tmp}/guardianmesh-daily-loop-evidence/`), so no `.gitignore` change is needed.
- The `main` ruleset and GitHub environments (AB#911) are separate; this workflow does not use environments yet.

## Ideas and suggestions

- Add the assert-clean check (AB#909) after teardown once that story is merged.
- Extend the loop to stg after the stg parameter file (AB#907) is merged.
- Use the GitHub `dev` environment with required reviewers (AB#911) as an extra approval gate for real runs.
- Add `kubectl get nodes` to the smoke check once a cluster is deployed for the first time.
