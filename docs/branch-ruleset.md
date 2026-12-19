# Branch Ruleset on `main` (AB#897)

The repository ruleset **`main-protection`** protects the default branch of `vijayraavi/guardianmesh-platform`. Its definition is versioned in [`.github/rulesets/main.json`](../.github/rulesets/main.json), and the baseline check it requires is provided by [`.github/workflows/pr-checks.yml`](../.github/workflows/pr-checks.yml).

## Rules

| Rule | Setting | Effect |
| --- | --- | --- |
| Target | Default branch (`~DEFAULT_BRANCH`, i.e. `main`) | Only `main` is protected |
| Enforcement | `active` | Rules are enforced, not just evaluated |
| Require a pull request | Yes, **0 required approvals** | Direct pushes are blocked; Vijay reviews and merges manually (solo-review policy) |
| Require status checks | `PR checks` must pass | PRs cannot merge while the baseline check is failing or missing |
| Require branch to be up to date | No | Parallel story PRs do not need rebasing after every merge |
| Block force pushes | Yes (`non_fast_forward`) | History of `main` cannot be rewritten |
| Block deletion | Yes | `main` cannot be deleted |
| Bypass actors | None | The rules apply to everyone, including admins |

## `PR checks` workflow

Runs on every pull request targeting `main` and on pushes to `main` (read-only, `contents: read`, no Azure login, ₹0):

1. `actionlint` on `.github/workflows/*`
2. `shellcheck` on tracked `*.sh` files
3. PSScriptAnalyzer (errors and warnings) on tracked `*.ps1`/`*.psm1` files, if any
4. `az bicep build` and `az bicep lint` on tracked `*.bicep` files, if any

## Apply or update the ruleset

### ClickOps
1. GitHub → **vijayraavi/guardianmesh-platform** → **Settings** → **Rules** → **Rulesets**.
2. **New ruleset** → **New branch ruleset**, name `main-protection`, enforcement **Active**.
3. **Target branches** → **Add target** → **Include default branch**.
4. Enable **Restrict deletions**, **Block force pushes**, **Require a pull request before merging** (required approvals `0`), and **Require status checks to pass** → add check **PR checks**.
5. Leave **Bypass list** empty and click **Create**.

### Bash (GitHub CLI)
```bash
# Create or update from the versioned definition (idempotent)
bash scripts/apply-main-ruleset.sh

# Inspect
gh api repos/vijayraavi/guardianmesh-platform/rulesets --jq '.[] | {id, name, enforcement}'
gh api repos/vijayraavi/guardianmesh-platform/rules/branches/main --jq '.[].type'
```

### PowerShell (GitHub CLI)
```powershell
$repo = 'vijayraavi/guardianmesh-platform'
$file = '.github/rulesets/main.json'
$id = gh api "repos/$repo/rulesets" --jq '.[] | select(.name == "main-protection") | .id'
if ($id) { gh api --method PUT "repos/$repo/rulesets/$id" --input $file }
else     { gh api --method POST "repos/$repo/rulesets" --input $file }

gh api "repos/$repo/rules/branches/main" --jq '.[].type'
```

## Verify enforcement

```bash
# Expected to be rejected with "Changes must be made through a pull request" / ruleset violation
git commit --allow-empty -m "ruleset test" && git push origin HEAD:main
```

## Roll back

```bash
id=$(gh api repos/vijayraavi/guardianmesh-platform/rulesets --jq '.[] | select(.name == "main-protection") | .id')
gh api --method PUT "repos/vijayraavi/guardianmesh-platform/rulesets/$id" -f enforcement=disabled   # disable
gh api --method DELETE "repos/vijayraavi/guardianmesh-platform/rulesets/$id"                        # or delete
```

## Important notes to remember

- The required check **PR checks** only exists once `pr-checks.yml` is on `main`. Enable the ruleset **after** this PR is merged; otherwise open PRs would wait forever for a check that never reports.
- A pull request must contain (or inherit from `main`) the `pr-checks.yml` workflow for the check to run.
- With no bypass actors, even the repository owner must use a pull request to change `main`.
- Ruleset changes made in ClickOps are not written back to `.github/rulesets/main.json`; update the file in a PR to keep them in sync.

## Ideas and suggestions

- Add the Bicep what-if check from AB#900 to the required checks once it exists.
- Add `dependency-review` or CodeQL as additional required checks when code scanning is enabled.
- Consider requiring conversation resolution before merge once external contributors appear.
