# GitHub Environments dev/stg/uat/prod with prod Approval Gate (AB#911)

GitHub environments `dev`, `stg`, `uat` and `prod` let workflows use `environment:` so that jobs get environment protection and an OIDC subject of the form `...:environment:<name>`. The managed identity `id-guardianmesh-cicd` already has federated credentials for all four environments, in both the classic and the immutable subject format. This PR adds `scripts/github-environments.sh` and these instructions. **No repository setting was changed by this PR.**

> **Status (Dec 25, 2026):** all four environments are still missing. Creating them and adding Vijay as required reviewer on `prod` is left for Vijay, because it changes repository settings. The script's `apply` action needs `CONFIRM_APPLY=yes`.

## How environments relate to pull requests

Environment protection rules apply only to workflow **jobs that declare `environment:`**. They do not apply to pull request merges. No workflow on `main` uses `environment:` yet, so creating the environments cannot block the open pull requests. Branch protection and rulesets are separate and are not touched here.

## Script

| Action | Changes settings? | What it does |
| --- | --- | --- |
| `status` (default) | No | Lists whether each environment exists and the required reviewers on `prod`. |
| `plan` | No | Prints what `apply` would create or set. |
| `apply` | Yes, only with `CONFIRM_APPLY=yes` | Creates missing environments. With `PROD_REVIEWER=yes`, adds the reviewer (`REVIEWER`, default `vijayraavi`) on `prod`. With `DEPLOY_BRANCH=main`, limits deployments to `main`. Never deletes anything. |

## Set up

### ClickOps
1. GitHub → **vijayraavi/guardianmesh-platform** → **Settings** → **Environments** → **New environment**.
2. Create `dev`, then repeat for `stg`, `uat` and `prod`.
3. Open **prod** → under **Deployment protection rules** tick **Required reviewers** → add `vijayraavi` → **Save protection rules**.
4. Optional: under **Deployment branches and tags** choose **Selected branches and tags** and add `main`.
5. Check: the Environments page lists all four, and `prod` shows the required reviewer.

### Bash
```bash
bash scripts/github-environments.sh status
bash scripts/github-environments.sh plan
PROD_REVIEWER=yes bash scripts/github-environments.sh plan

# Only after Vijay approves
CONFIRM_APPLY=yes PROD_REVIEWER=yes bash scripts/github-environments.sh apply

# Equivalent direct commands
for e in dev stg uat prod; do gh api --method PUT "repos/vijayraavi/guardianmesh-platform/environments/$e"; done
REVIEWER_ID=$(gh api users/vijayraavi --jq .id)
gh api --method PUT repos/vijayraavi/guardianmesh-platform/environments/prod \
  --input - <<< "{\"reviewers\":[{\"type\":\"User\",\"id\":$REVIEWER_ID}]}"
```

### PowerShell
```powershell
# status and plan (the helper is Bash; run it from Git Bash or WSL on Windows)
bash scripts/github-environments.sh status

# Create the four environments directly
foreach ($e in 'dev', 'stg', 'uat', 'prod') {
  gh api --method PUT "repos/vijayraavi/guardianmesh-platform/environments/$e"
}

# Add the prod reviewer (only after Vijay approves)
$reviewerId = gh api users/vijayraavi --jq .id
$body = @{ reviewers = @(@{ type = 'User'; id = [int]$reviewerId }) } | ConvertTo-Json -Depth 3 -Compress
$body | gh api --method PUT repos/vijayraavi/guardianmesh-platform/environments/prod --input -

# Verify
gh api repos/vijayraavi/guardianmesh-platform/environments --jq '.environments[].name'
```

## Using an environment in a workflow

```yaml
jobs:
  promote-prod:
    runs-on: ubuntu-latest
    environment: prod   # waits for the required reviewer before the job starts
    permissions:
      id-token: write
      contents: read
```

A job with `environment: prod` presents the subject `...:environment:prod`, which matches the existing `gh-env-prod` and `gh-env-prod-immutable` federated credentials.

## Important notes to remember

- Environment names must match the federated credential subjects exactly: `dev`, `stg`, `uat`, `prod`.
- Required reviewers on an environment pause deployment jobs; they do not block pull request merges.
- Keep `apply` behind `CONFIRM_APPLY=yes`. Agents do not change repository settings without Vijay.
- Reviewer user IDs are looked up at run time and are not stored in the repository.
- On public repositories, required reviewers for environments are available without GitHub Enterprise.

## Ideas and suggestions

- After the environments exist, add `environment:` to the daily loop (AB#908) and promotion workflows so `prod` waits for Vijay.
- Add a wait timer on `uat` if weekend validation should pause before promotion.
- Record `scripts/github-environments.sh status` output in the book evidence trail after Vijay applies the setup.
