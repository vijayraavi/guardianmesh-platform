# Supply-Chain Gate: Pinned GitHub Actions and Workflow Permissions (AB#914)

A tag such as `@v4` can be moved to different code at any time. Pinning each action to the full 40-character commit SHA of the release you reviewed means a workflow always runs exactly that code. This story adds `scripts/check-action-pins.sh`, pins every action used in `.github/workflows`, and runs the check as its own **Supply-chain gate** workflow. The required `PR checks` job is not changed.

## What the gate checks

| Check | Passes when | Fails when |
| --- | --- | --- |
| Action pins | `uses: owner/repo@<40 hex chars>` | `uses: owner/repo@v4`, a branch name, or a short SHA |
| Local actions | `uses: ./.github/actions/...` | never (local actions come from the same commit) |
| Docker actions | `uses: docker://image@sha256:...` | `uses: docker://image:tag` |
| Permissions | the workflow has a top-level `permissions:` block | no top-level `permissions:` |

Exit codes: `0` passed, `1` one or more problems, `2` workflow directory not found.

## Pinned versions

| Action | Version comment | Commit SHA |
| --- | --- | --- |
| `actions/checkout` | `v4` | `11d5960a326750d5838078e36cf38b85af677262` |
| `azure/login` | `v2` | `514eba5804f0f7e4d1ff10eb33856fe14bc5f3f2` |
| `actions/upload-artifact` | `v4` | `ea165f8d65b6e75b540449e92b4886f43607fa02` |
| `actions/github-script` | `v7` | `f28e40c7f34bde8b3046d885e986cb6290c5673b` |

Each SHA was resolved from the tag with the GitHub API on December 25, 2026. The version stays in a trailing comment so reviewers can still see which release is pinned.

## Run

### ClickOps
1. GitHub → **vijayraavi/guardianmesh-platform** → **Actions** → **Supply-chain gate**.
2. Open the latest run for your pull request and expand **Check pinned actions and workflow permissions**.
3. To see the pinned commit of a tag: open the action's repository → **Releases** or **Tags** → open the tag → copy the commit SHA.

### Bash
```bash
bash scripts/test-action-pins.sh     # offline tests with temporary fixtures
bash scripts/check-action-pins.sh    # check .github/workflows

# Resolve the commit SHA behind a tag (annotated tags are dereferenced)
repo=actions/checkout; tag=v4
obj=$(gh api "repos/$repo/git/ref/tags/$tag" --jq '.object.type + " " + .object.sha')
sha=${obj#* }
if [[ $obj == tag* ]]; then sha=$(gh api "repos/$repo/git/tags/$sha" --jq .object.sha); fi
echo "$repo@$sha # $tag"
```

### PowerShell
```powershell
# The scripts are Bash; run them from Git Bash or WSL on Windows.
bash scripts/test-action-pins.sh
bash scripts/check-action-pins.sh

$repo = 'azure/login'; $tag = 'v2'
$obj = gh api "repos/$repo/git/ref/tags/$tag" | ConvertFrom-Json
$sha = $obj.object.sha
if ($obj.object.type -eq 'tag') { $sha = (gh api "repos/$repo/git/tags/$sha" | ConvertFrom-Json).object.sha }
"$repo@$sha # $tag"
```

## Important notes to remember

- Pin to the commit SHA, not the tag, and keep the version in a comment.
- A SHA pin freezes the action, including security fixes. Review pin updates deliberately, for example with Dependabot for GitHub Actions.
- Declare top-level `permissions:` in every workflow and grant only what the jobs need (`contents: read` by default, `id-token: write` only for OIDC login).
- The gate is read-only: it never changes files and never signs in to Azure.

## Ideas and suggestions

- Make **Supply-chain gate** a required status check in the `main` ruleset once Vijay activates it.
- Enable Dependabot updates for `github-actions` so pinned SHAs get reviewed update pull requests.
- Add a workflow linter such as `zizmor` for injection and permission findings.
