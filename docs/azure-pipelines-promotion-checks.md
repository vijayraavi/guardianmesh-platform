# Azure Pipelines Promotion: Offline YAML Validation and prod Approval Checklist (AB#919)

`azure-pipelines-promote.yml` promotes GuardianMesh to `uat` and then `prod` with Azure Pipelines (AB#901). This story adds an **offline** check for that file, so mistakes are caught on every pull request without contacting Azure DevOps or queueing a run, and a checklist for the manual approval on `prod`.

Running the pipeline is still blocked until `DevOps-400` billing is linked to `STAR` and the workload identity federation service connection exists. Nothing in this story queues a pipeline.

```mermaid
flowchart LR
  PR["Pull request"]:::src --> OFF["Offline check<br/>scripts/check-promotion-yaml.py"]:::check
  OFF -- passes --> M["Manual run<br/>trigger: none, pr: none"]:::manual
  OFF -- fails --> FIX["Fix the YAML"]:::stop
  M --> U["Promote_UAT<br/>deployment job, environment uat"]:::stage
  U --> C{"uat succeeded?"}:::gate
  C -- yes --> P["Promote_Prod<br/>deployment job, environment prod"]:::stage
  C -- no --> S["Stop"]:::stop
  P --> A{"Approval check on<br/>Azure DevOps environment prod"}:::gate
  A -- approved --> D["prod stage runs"]:::done
  A -- rejected --> S

  classDef src fill:#475569,color:#fff,stroke:#1e293b
  classDef check fill:#0ea5e9,color:#fff,stroke:#075985
  classDef manual fill:#7c3aed,color:#fff,stroke:#4c1d95
  classDef stage fill:#0078d4,color:#fff,stroke:#004578
  classDef gate fill:#ef4444,color:#fff,stroke:#991b1b
  classDef stop fill:#94a3b8,color:#111,stroke:#475569
  classDef done fill:#22c55e,color:#111,stroke:#166534
```

## What the offline check verifies

| Check | Passes when |
| --- | --- |
| YAML syntax | The file parses and the top level is a mapping. |
| Manual only | `trigger: none` and `pr: none`. |
| Stage order | `Promote_UAT` and `Promote_Prod` exist, with `uat` first. |
| prod after uat | `Promote_Prod` has `dependsOn: Promote_UAT` and `condition: succeeded()`. |
| Environments | The deployment jobs use `environment: uat` and `environment: prod`. |
| Service connection | `azureServiceConnection` is `$(AZURE_SERVICE_CONNECTION)` and Azure tasks use `$(azureServiceConnection)`. |
| No secrets | No client secret, password, personal access token, storage key or private key appears outside comments. |

Exit codes: `0` passed, `1` one or more problems, `2` file missing or not valid YAML.

The approval itself is **not** in the YAML. Azure DevOps stores approvals as **Approvals and checks** on the environment, so the YAML check can only confirm that the `prod` job targets the `prod` environment. Use the checklist below for the approval.

## prod approval checklist

- [ ] Azure DevOps environment `prod` exists in `GuardianMesh`.
- [ ] **Approvals and checks** on `prod` includes **Approvals**, with the repository owner as approver.
- [ ] The approval timeout and instructions are set, and approvers cannot approve their own runs if that option is offered.
- [ ] The `prod` environment is restricted to the promotion pipeline (pipeline permissions).
- [ ] The service connection uses workload identity federation, with no client secret.
- [ ] `Promote_UAT` succeeded in the same run before `prod` asks for approval.
- [ ] The approver records the run, time and decision as promotion evidence.

## Run

### ClickOps
1. GitHub → **vijayraavi/guardianmesh-platform** → **Actions** → **Promotion YAML check** → open the run for your pull request.
2. Azure DevOps → **Pipelines** → **Environments** → **prod** → **⋯** → **Approvals and checks** → **Approvals** → add the approver → **Create**.
3. Azure DevOps → **Pipelines** → open the promotion pipeline → **⋯** → **Validate** to compile the YAML without running it (available once the pipeline exists).

### Bash
```bash
python3 scripts/check-promotion-yaml.py azure-pipelines-promote.yml
bash scripts/test-promotion-yaml.sh
```

### PowerShell
```powershell
python3 scripts/check-promotion-yaml.py azure-pipelines-promote.yml
# The test script is Bash; run it from Git Bash or WSL on Windows.
bash scripts/test-promotion-yaml.sh
```

## Important notes to remember

- The offline check never contacts Azure DevOps and never queues a pipeline.
- Approvals live on the Azure DevOps environment, not in the YAML. Check them with the checklist.
- Keep the promotion manual: `trigger: none` and `pr: none`.
- Never commit the service connection name or any secret; use workload identity federation only.
- `prod` runs only after `uat` succeeds in the same run.

## Ideas and suggestions

- Add the Azure DevOps preview API as an optional online check once billing is linked and the pipeline exists.
- Export the environment checks with the REST API and compare them with the checklist automatically.
- Promote a downloaded artifact from `stg`/`uat` instead of rebuilding.
