# Bicep PR Validation Workflow (AB#900)

`.github/workflows/bicep-pr-validation.yml` runs on pull requests that touch `infra/**` (or the workflow and its helper script). It builds and lints every Bicep file, signs in to Azure with passwordless OIDC, runs a read-only `what-if` for the Persistent Core and any ephemeral environment templates, and posts a summary comment on the pull request. It never creates or changes Azure resources (₹0).

## What runs

| Step | Behaviour |
| --- | --- |
| Build and lint | `az bicep build` and `az bicep lint` for every `infra/**/*.bicep`, and `az bicep build-params` for every `*.bicepparam`. Any build error, lint error **or lint warning** fails the check. |
| OIDC login | `azure/login@v2` with `id-token: write` and the secrets `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`. No stored Azure credentials. |
| what-if | `az deployment group what-if` for `infra/core/main.bicep` against `rg-guardianmesh-core` (with `core.bicepparam` if present) and for `infra/envs/<env>/main.bicep` against `rg-guardianmesh-<env>`. A what-if failure fails the check. |
| Skipped what-if | If OIDC login is not available (for example a pull request from a fork), what-if is skipped with a notice; build and lint still apply. |
| PR comment | One comment marked `<!-- bicep-pr-validation -->` is created or updated on each run, and the same summary is written to the job summary. Subscription and tenant IDs are redacted. |

Permissions: `id-token: write`, `contents: read`, `pull-requests: write` (only to write the summary comment).

## Run locally

### ClickOps
1. GitHub → **vijayraavi/guardianmesh-platform** → **Pull requests** → open a PR that changes `infra/**`.
2. The **Bicep build, lint and what-if** check appears in the **Checks** tab, and the summary comment appears in the conversation.

### Bash
```bash
bash scripts/bicep-validate.sh lint
az login
bash scripts/bicep-validate.sh what-if
```

### PowerShell
```powershell
# The helper is a Bash script; run it from Git Bash or WSL on Windows.
bash scripts/bicep-validate.sh lint

Connect-AzAccount
New-AzResourceGroupDeployment -ResourceGroupName 'rg-guardianmesh-core' `
  -TemplateFile 'infra/core/main.bicep' -WhatIf
```

## Important notes to remember

- The workflow only reports on templates that exist in the pull request. Until AB#898 is merged, `infra/core` is not on `main`, so the what-if step reports that no entry templates were found.
- what-if is a preview, not a deployment. Never replace it with `az deployment group create` in this workflow.
- what-if output contains subscription and tenant IDs; the helper redacts GUIDs before writing the summary.
- OIDC login from pull requests relies on the `pull_request` federated credential, including the immutable-subject credential added during AB#896.

## Ideas and suggestions

- Add the Persistent Core **stack** what-if (`az stack-whatif group create`, AB#899) as an extra step once the core stack exists.
- Make this check a required status check in the `main` ruleset (AB#897) after it is merged.
- Upload the summaries as workflow artifacts for the book's evidence trail.
