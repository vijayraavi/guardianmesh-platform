# Azure Pipelines uat/prod Promotion Skeleton (AB#901)

`azure-pipelines-promote.yml` is the starting point for promoting GuardianMesh to `uat` and `prod` with **Azure Pipelines**, alongside GitHub Actions for the daily loop. It is a skeleton: the stages sign in to Azure and read the target resource group, but deploy nothing yet.

## Design

| Item | Value |
| --- | --- |
| Triggers | `trigger: none`, `pr: none` (manual runs only) |
| Stages | `Promote_UAT` → `Promote_Prod` (`prod` runs only after `uat` succeeds) |
| Environments | `uat` and `prod` (deployment jobs). Manual approval is configured as an **Approvals and checks** rule on the `prod` environment. |
| Authentication | `AzureCLI@2` with an Azure Resource Manager service connection that uses **workload identity federation** (no client secret) |
| Service connection name | Pipeline variable `AZURE_SERVICE_CONNECTION`, set in Azure DevOps, never committed |
| Parameter | `sourceEnvironment`: `stg` (default) or `uat` |

## Dependencies (pending)

- `DevOps-400` billing linked to `STAR`, so Microsoft-hosted jobs can run.
- A workload identity federation service connection, with its issuer and subject added as a federated credential on `id-guardianmesh-cicd`.
- Azure DevOps environments `uat` and `prod`, with an approval check on `prod`.

## Validate the YAML without running it

The Preview REST API compiles the YAML exactly as a run would and returns the final YAML. Nothing is queued.

### ClickOps
1. Azure DevOps → **Pipelines** → open the promotion pipeline → **⋯** → **Validate** (runs the same compile-time validation).
2. **Pipelines** → **Environments** → `prod` → **⋯** → **Approvals and checks** → **Approvals** → add Vijay as approver.

### Bash
```bash
# Requires an existing pipeline definition id (create it in ClickOps once billing is linked).
jq -n --rawfile y azure-pipelines-promote.yml '{previewRun: true, yamlOverride: $y}' > /tmp/preview.json
curl -s -u ":$AZURE_DEVOPS_PAT" -H 'Content-Type: application/json' \
  -X POST --data @/tmp/preview.json \
  'https://dev.azure.com/DevOps-400/GuardianMesh/_apis/pipelines/<pipelineId>/preview?api-version=7.1' \
  | jq -r .finalYaml
```

### PowerShell
```powershell
$yaml = Get-Content -Raw 'azure-pipelines-promote.yml'
$body = @{ previewRun = $true; yamlOverride = $yaml } | ConvertTo-Json
$pair = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$env:AZURE_DEVOPS_PAT"))
Invoke-RestMethod -Method Post -ContentType 'application/json' -Body $body `
  -Headers @{ Authorization = "Basic $pair" } `
  -Uri 'https://dev.azure.com/DevOps-400/GuardianMesh/_apis/pipelines/<pipelineId>/preview?api-version=7.1' |
  Select-Object -ExpandProperty finalYaml
```

## Important notes to remember

- Never commit the service connection name if it contains identifiers you consider sensitive, and never add a client secret; use workload identity federation only.
- The skeleton deploys nothing. Add real deployment steps only in approved follow-up stories.
- Preview validates syntax, tasks and parameters at compile time. It does not check that the service connection, environments or approvals exist.
- `prod` should not be promoted without the manual approval check on the `prod` environment.

## Ideas and suggestions

- Download the build artifact promoted from `stg`/`uat` instead of rebuilding, so `uat` and `prod` run exactly the same bits.
- Add database migration steps for `uat`/`prod` as a separate stage with its own approval.
- Record promotion evidence (approver, time, artifact version) for the book chapter on dual CI/CD.
