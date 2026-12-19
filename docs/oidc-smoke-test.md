# OIDC Smoke Test Workflow (AB#896)

`.github/workflows/oidc-smoke-test.yml` proves that GitHub Actions can sign in to Azure **without a client secret**, using OpenID Connect (OIDC) and the user-assigned managed identity `id-guardianmesh-cicd` created in Week 1. After login it runs `scripts/oidc-smoke-test.sh`, which reads the five GuardianMesh resource groups (`rg-guardianmesh-core`, `-dev`, `-stg`, `-uat`, `-prod`) by name and prints only their name, location and provisioning state. The workflow is read-only and creates no Azure resources (₹0).

## Triggers and federated credentials

| Trigger | Token subject presented to Entra ID | Federated credential |
| --- | --- | --- |
| `pull_request` (only when the workflow or script changes) | `repo:vijayraavi/guardianmesh-platform:pull_request` | `gh-pull-request` |
| `workflow_dispatch` on `main` | `repo:vijayraavi/guardianmesh-platform:ref:refs/heads/main` | `gh-main` |
| `workflow_dispatch` on any other branch | `repo:vijayraavi/guardianmesh-platform:ref:refs/heads/<branch>` | none, so login is expected to fail |

### Immutable subject claims

This repository uses GitHub's **immutable OIDC subject claims**, which embed the numeric owner and repository IDs: `repo:<owner>@<owner-id>/<repo>@<repo-id>:...`. The Week 1 federated credentials were created with the classic format (`repo:<owner>/<repo>:...`), so the first pull-request run failed with `AADSTS700213: No matching federated identity record found`. Six additional federated credentials (`gh-main-immutable`, `gh-pull-request-immutable`, `gh-env-{dev,stg,uat,prod}-immutable`) with the immutable subjects were added to `id-guardianmesh-cicd`; the original six were left unchanged. The numeric IDs are deliberately not written in this repository.

The workflow declares `permissions: id-token: write` (needed to request the OIDC token) and `contents: read`. The three IDs are read only from GitHub Actions secrets `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID`, which GitHub masks in logs.

## How to run

### ClickOps
1. GitHub → **vijayraavi/guardianmesh-platform** → **Actions** → **OIDC smoke test**.
2. Click **Run workflow**, choose branch **main**, then **Run workflow**.
3. Open the run and check the **Azure login with OIDC** and **List only the five rg-guardianmesh-*** steps.
4. For pull requests: open or update a PR that changes the workflow or script; the **pull_request** run appears in the PR **Checks** tab.

### Bash (GitHub CLI)
```bash
gh workflow run oidc-smoke-test.yml --repo vijayraavi/guardianmesh-platform --ref main
gh run list --repo vijayraavi/guardianmesh-platform --workflow oidc-smoke-test.yml --limit 5
gh run view --repo vijayraavi/guardianmesh-platform --log <run-id>

# Inspect the subject prefix GitHub puts in OIDC tokens for this repository
gh api repos/vijayraavi/guardianmesh-platform/actions/oidc/customization/sub

# Run the read-only listing locally with an existing Azure CLI sign-in
az login
bash scripts/oidc-smoke-test.sh
```

### PowerShell (GitHub CLI + Az)
```powershell
gh workflow run oidc-smoke-test.yml --repo vijayraavi/guardianmesh-platform --ref main
gh run list --repo vijayraavi/guardianmesh-platform --workflow oidc-smoke-test.yml --limit 5

# Equivalent local read-only listing
Connect-AzAccount
'rg-guardianmesh-core','rg-guardianmesh-dev','rg-guardianmesh-stg','rg-guardianmesh-uat','rg-guardianmesh-prod' |
  ForEach-Object { Get-AzResourceGroup -Name $_ | Select-Object ResourceGroupName, Location, ProvisioningState }
```

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `AADSTS700213: No matching federated identity record found` | Subject format mismatch (classic vs immutable subject claim) or a manual run on a non-`main` branch | The run's subject has no federated credential (for example a manual run on a feature branch) | Run manually on `main`, or rely on the `pull_request` run |
| `No subscriptions found` / permission error after login | Wrong client, tenant or subscription secret, or RBAC removed | Re-check the three Actions secrets and the Contributor assignments on the five resource groups |
| `NOT FOUND / NO ACCESS` for a resource group | The identity lost Contributor on that group | Re-assign Contributor on that resource group only |

## Important notes to remember

- Never add a client secret; OIDC with federated credentials is the only supported login path.
- Never print `az account show` output in this workflow: it contains the subscription and tenant IDs, and those are not masked unless they were passed as secrets.
- The CI identity has no subscription-scope role, so `az group list` is deliberately not used; each resource group is read by name.
- A manual `workflow_dispatch` run only succeeds on `main`, because only `main` and `pull_request` subjects (plus the four environments) have federated credentials.

## Ideas and suggestions

- Reuse this login pattern in the PR Bicep what-if workflow (AB#900) and the TTL reaper (AB#903).
- Add a weekly scheduled run so a broken federated credential is noticed before the daily loop fails.
- Once GitHub environments exist, add an environment-scoped job to exercise the `environment:*` federated credentials.
