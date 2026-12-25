# GuardianMesh v1.0.0 Release and Rollback Runbook (AB#950)

This runbook describes how to prepare, verify, publish and, if needed, roll back the GuardianMesh platform v1.0.0 release. It is written for a human release owner. Agents prepare pull requests; only Vijay Raavi approves, merges, tags and publishes.

Every step here is read-only or local until the release owner decides to tag. Nothing in this runbook deploys Azure resources, and the cost impact is ₹0. Any deployment to an ephemeral environment stays behind the existing manual, approval-gated workflows and the ₹8,000/month budget guardrail.

## Release contents

v1.0.0 collects the work delivered across the 12 build iterations: repository hygiene and branch rulesets, passwordless OIDC federation, persistent core and ephemeral Bicep stacks with the TTL reaper, the Sustainability, SafeRoute and Citizen Portal services, Kustomize rollouts, the Microsoft Foundry orchestrator skeleton, optional observability, the DevSecOps scan, and the documentation set. Check the open pull requests before tagging, and decide which of them belong in v1.0.0.

## Before you start

- All pull requests chosen for v1.0.0 are merged into `main`.
- `main` is green on every GitHub Actions check.
- The offline pre-release gate passes:

```bash
bash scripts/pre-release-check.sh
bash tests/test_pre_release_check.sh
```

- `CHANGELOG.md` has a `[1.0.0]` section. Until it does, the gate prints a warning; run with `STRICT_CHANGELOG=1` to make that a failure.

## Release procedure

### ClickOps

1. In GitHub, open **vijayraavi/guardianmesh-platform**, select **Actions**, and confirm the latest run on `main` is green for every workflow.
2. Select **Pull requests** and confirm no pull request meant for v1.0.0 is still open.
3. Select **Releases** on the right side of the repository page, then **Draft a new release**.
4. Choose **Choose a tag**, type `v1.0.0`, and select **Create new tag: v1.0.0 on publish**. Keep **Target** set to `main` and confirm the commit is the one you verified.
5. Set the release title to `GuardianMesh Platform v1.0.0` and select **Generate release notes**, then edit the notes so they list the merged pull requests and their `AB#` work items.
6. Leave **Set as a pre-release** unchecked, then select **Publish release**.
7. In Azure DevOps, open **Boards**, **Work items**, and move the release work item to **Closed** after the release is published.

### Bash

```bash
git switch main
git pull --ff-only origin main
git log -1 --oneline

bash scripts/pre-release-check.sh
STRICT_CHANGELOG=1 bash scripts/pre-release-check.sh   # after CHANGELOG.md lists 1.0.0

# Release owner only, after review:
git tag -s v1.0.0 -m "GuardianMesh Platform v1.0.0"   # or: git tag -a v1.0.0 -m "..."
git push origin v1.0.0
gh release create v1.0.0 --title "GuardianMesh Platform v1.0.0" --generate-notes --verify-tag
```

### PowerShell

```powershell
git switch main
git pull --ff-only origin main
git log -1 --oneline

bash scripts/pre-release-check.sh
$env:STRICT_CHANGELOG = "1"; bash scripts/pre-release-check.sh; Remove-Item Env:STRICT_CHANGELOG

# Release owner only, after review:
git tag -a v1.0.0 -m "GuardianMesh Platform v1.0.0"
git push origin v1.0.0
gh release create v1.0.0 --title "GuardianMesh Platform v1.0.0" --generate-notes --verify-tag
```

## Verify the release

### ClickOps

1. Open **Releases** and confirm `v1.0.0` is listed and points at the expected commit.
2. Open **Actions** and confirm the workflows triggered by the tag or by `main` are green.

### Bash

```bash
git fetch --tags origin
git rev-parse "v1.0.0^{commit}"
git rev-parse origin/main
gh release view v1.0.0
```

### PowerShell

```powershell
git fetch --tags origin
git rev-parse "v1.0.0^{commit}"
git rev-parse origin/main
gh release view v1.0.0
```

The two commit IDs should match if nothing was merged after tagging.

## Rollback procedure

Prefer a fix-forward or a revert pull request over rewriting history. Never force-push `main`.

### Roll back a bad change on main

#### ClickOps

1. Open the merged pull request that introduced the problem.
2. Select **Revert** at the bottom of the pull request, which opens a new revert pull request.
3. Wait for the checks to go green, review, and merge the revert pull request.

#### Bash

```bash
git switch main
git pull --ff-only origin main
git log --oneline -10
git revert -m 1 <merge-commit-sha>     # for a merge commit
# or: git revert <commit-sha>          # for a squash or single commit
git switch -c revert/v1.0.0-bad-change
git push -u origin revert/v1.0.0-bad-change
gh pr create --base main --title "revert: bad change after v1.0.0" --body "Reverts <sha>. AB#950"
```

#### PowerShell

```powershell
git switch main
git pull --ff-only origin main
git log --oneline -10
git revert -m 1 <merge-commit-sha>
git switch -c revert/v1.0.0-bad-change
git push -u origin revert/v1.0.0-bad-change
gh pr create --base main --title "revert: bad change after v1.0.0" --body "Reverts <sha>. AB#950"
```

### Withdraw a release that should not have been published

1. Mark the GitHub release as a draft or delete the release (ClickOps: **Releases**, select `v1.0.0`, **Edit**, **Save draft**, or **Delete**; CLI: `gh release delete v1.0.0`).
2. Delete the tag only if no one has built from it: `git push origin :refs/tags/v1.0.0` and `git tag -d v1.0.0`.
3. Fix the problem through a revert or fix pull request, then publish `v1.0.1`. Do not reuse `v1.0.0` for a different commit.

### Roll back a deployed ephemeral environment

Ephemeral environments expire through their TTL tags and the TTL reaper. If a deployment must be removed sooner, follow `docs/ttl-reaper.md` and `docs/assert-clean.md`, and confirm the ephemeral resource groups are empty afterwards.

## Results recorded for this change

Local run on 25 December 2026:

| Check | Result |
|---|---|
| `bash scripts/pre-release-check.sh` | 14 passed, 0 failed, 1 warning (CHANGELOG.md has no `1.0.0` section yet); READY for v1.0.0 |
| `bash tests/test_pre_release_check.sh` | 14 passed, 0 failed |
| `shellcheck` on both scripts | clean |

No tag or release was created.

## Important notes to remember

- Only the release owner tags and publishes. Agents never create tags, releases or deployments.
- The pre-release gate is offline and read-only. It checks repository state; it does not replace the GitHub Actions checks on `main`.
- The CHANGELOG warning is expected until a `[1.0.0]` section is added. `CHANGELOG.md` is shared, so update it in a separate small pull request right before tagging.
- Roll back with revert pull requests. Do not force-push `main` and do not move a published tag to another commit.
- Keep releases secretless: no personal access tokens in workflows, only passwordless OIDC federation where Azure access is needed.

## Ideas and suggestions

- Add a release workflow that runs `scripts/pre-release-check.sh` with `STRICT_CHANGELOG=1` when a `v*` tag is pushed.
- Generate release notes from merged pull request titles and `AB#` links automatically.
- Sign release tags and attach the CycloneDX SBOMs from the DevSecOps scan to the GitHub release.
- Record the released commit SHA and SBOM digests in the Azure DevOps wiki build log.
