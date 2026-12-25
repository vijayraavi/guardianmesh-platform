# FinOps and Ephemeral TTL Cost-Governance Audit (AB#942)

An offline audit that checks the repository still follows the GuardianMesh cost rules: ephemeral resources expire through TTL tags, optional billable modules stay off by default, and the monthly budget guardrail stays within ₹8,000. It supports the teardown and cost work in Chapter 15 (*Resilience, Backup & DR Design*) and the cost report in Chapter 16 (*Capstone: Ticket to Production and Back*).

> **Read-only, ₹0.** The audit reads files in the repository only. It never signs in to Azure, never reads Cost Management data and creates no resources.

## Files

| File | Purpose |
| --- | --- |
| `scripts/finops-audit.sh` | Runs the governance checks and exits non-zero when any check fails. |
| `tests/test_finops_audit.sh` | Copies `infra/` to a temporary directory, breaks one rule at a time, and checks the audit catches it. |
| `docs/finops-cost-governance.md` | This document. |

## Rules checked

| # | Rule | Where |
| --- | --- | --- |
| 1 | Monthly budget guardrail is a whole number from ₹1 to ₹8,000 (GST inclusive). Default ₹8,000. | `MONTHLY_BUDGET_INR` |
| 2 | Every ephemeral parameter file sets `ttlHours` between 1 and 4 (policy default; `MAX_TTL_HOURS` can relax it). | `infra/envs/*/*.bicepparam` |
| 3 | No parameter file turns on `deployDataTier` or `deployObservability`. | `infra/envs/*/*.bicepparam` |
| 4 | The shared ephemeral template writes `lifecycle: 'ephemeral'`, `ttlHours` and `expiresAtUtc` tags, defaults `ttlHours` to 4 with a maximum of 24, and keeps `deployDataTier` off. | `infra/envs/dev/main.bicep` |
| 5 | Every optional module flag (`param deploy<Name> bool`) defaults to `false`. | `infra/**/*.bicep` |
| 6 | The persistent core is tagged `lifecycle: 'persistent'` and carries no TTL tags, so the reaper never deletes it. | `infra/core/main.bicep` |
| 7 | No legacy billable services (classic Azure Cache for Redis, classic Azure CDN) are declared. | `infra/**/*.bicep` |

The TTL reaper (AB#903) reads the same tags: it deletes ephemeral stacks whose `expiresAtUtc` is in the past and never deletes resources tagged `lifecycle=persistent`.

## Run

### Bash

```bash
bash scripts/finops-audit.sh
bash tests/test_finops_audit.sh
MONTHLY_BUDGET_INR=6000 bash scripts/finops-audit.sh
```

### PowerShell

```powershell
bash scripts/finops-audit.sh
bash tests/test_finops_audit.sh
$env:MONTHLY_BUDGET_INR = "6000"; bash scripts/finops-audit.sh
```

### ClickOps

1. Open the pull request on GitHub and confirm **PR checks**, including the shellcheck step, is green.
2. In the Azure portal, open **Cost Management + Billing**, then **Cost analysis**, and group by the `lifecycle` or `environment` tag to compare ephemeral and persistent spend.
3. Under **Budgets**, confirm the subscription budget and its alert thresholds. Changing a budget is a manual step for Vijay.

Current result on `main`: 16 checks, 0 failures. Tests: 16 passed, 0 failed.

## Important notes to remember

- Subscription `STAR` has a shared ₹8,000/month GST-inclusive limit. The audit checks the guardrail value, not actual spend.
- Ephemeral environments (`dev`, `stg`, `uat`, `prod`) use a 4-hour TTL. The persistent core holds only low-cost shared resources.
- Optional modules such as the data tier (PostgreSQL Flexible Server B1ms and Azure Managed Redis B0) and observability stay off unless an approved deployment turns them on.

## Ideas and suggestions

- Run the audit as a step in **PR checks** so a cost-rule regression fails the pull request.
- Add a scheduled check that compares actual Cost Management spend with the guardrail after approved deployments.
- Add an Appendix E listing of teardown, reaper and cost-audit scripts for the book.
