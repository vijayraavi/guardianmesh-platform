# Contributing to GuardianMesh Platform

## Branching & Pull Request Flow
1. Start from an Azure Boards story in the **Ready for agent** column (linked with `AB#<id>`).
2. Branch from `main`: `feat/AB<id>-short-slug`, `fix/AB<id>-short-slug`, or `chore/<slug>`.
3. Keep each PR focused on one reviewable change (target 15–20 minute review).
4. Complete every section of `.github/pull_request_template.md`: **What, Why, How, Validation, Screenshots, Rollback**.
5. Solo-review policy: branch rulesets use **0 required approvals + required CI checks**, and `@vijayraavi` reviews and merges manually.

## Verification Checklist
- Bicep changes: pass `bicep build`, `bicep lint`, `az stack ... what-if`, and PSRule checks.
- Code & docs: no secrets, no legacy Azure services, current 2026 SDKs/APIs, and ClickOps + Bash + PowerShell steps where applicable.

## Important notes to remember
- Never push directly to `main` or merge a PR on Vijay's behalf.
- Any change that introduces a billable Azure resource must state its estimated monthly cost in the PR description.

## Ideas and suggestions
- Add `pre-commit` hooks (`gitleaks`, `ruff`, `bicep lint`) in Week 2 to catch issues before push.
