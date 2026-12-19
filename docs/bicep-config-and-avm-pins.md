# Shared Bicep Lint Rules and Pinned AVM Versions (AB#906)

`bicepconfig.json` at the repository root gives every Bicep file the same linter rules. `infra/avm-versions.txt` lists the exact Azure Verified Module (AVM) versions GuardianMesh uses, and `scripts/check-avm-pins.sh` fails when a module reference does not match that list. The **PR checks** workflow runs both checks and fails on any Bicep lint warning. Everything is local and read-only (₹0).

## What is configured

| Item | Purpose |
| --- | --- |
| `bicepconfig.json` | Enables the core linter. Secret-related rules (`secure-parameter-default`, `secure-secrets-in-params`, `outputs-should-not-contain-secrets`, `secure-params-in-nested-deploy`, and others) are errors. Unused parameters, unused variables and unstable identifiers are warnings. `explicit-values-for-loc-params`, `no-loc-expr-outside-params` and `what-if-short-circuiting` are off because they do not fit these templates. `use-recent-module-versions` is off because GitHub runners reported "Available module versions have not yet been downloaded" even after `az bicep restore`; `scripts/check-avm-pins.sh` checks module versions instead. |
| `infra/avm-versions.txt` | One line per AVM module: `<module path> <exact version>`. Current pins: container-registry/registry 0.13.3, key-vault/vault 0.15.0, operational-insights/workspace 0.16.2, container-service/managed-cluster 0.15.0. |
| `scripts/check-avm-pins.sh` | Reports `NOT PINNED` (version is not exact `x.y.z`), `NOT LISTED`, `MISMATCH` and `UNUSED PIN`. Exits 1 on any of them. |
| `.github/workflows/pr-checks.yml` | The Bicep step now fails on lint warnings as well as errors, and a new step runs the AVM pin check. |

Bicep finds `bicepconfig.json` by walking up from each file, so no extra flag is needed.

## Run locally

### ClickOps
1. GitHub → **vijayraavi/guardianmesh-platform** → **Pull requests** → open a pull request.
2. Open the **Checks** tab → **PR checks** → review **Build and lint Bicep files** and **Check pinned AVM versions (AB#906)**.
3. In VS Code, the Bicep extension reads `bicepconfig.json` automatically and shows the same warnings in the editor.

### Bash
```bash
for f in $(git ls-files '*.bicep'); do az bicep lint --file "$f"; done
bash scripts/check-avm-pins.sh
```

### PowerShell
```powershell
git ls-files '*.bicep' | ForEach-Object { az bicep lint --file $_ }
bash scripts/check-avm-pins.sh   # Git Bash or WSL on Windows
```

## Upgrading an AVM module

1. Change the version in the `module` reference under `infra/`.
2. Change the same version in `infra/avm-versions.txt`.
3. Run `az bicep build`, `az bicep lint`, `bash scripts/check-avm-pins.sh` and a read-only what-if before opening the pull request.

## Important notes to remember

- `az bicep lint` exits with 0 even when it prints warnings. The PR checks step therefore greps the output for `Warning` and fails.
- Upgrade AVM versions deliberately, one module per pull request, so what-if shows exactly what changed.
- Keep `infra/avm-versions.txt` in sync with the module references; a stale pin fails the check as `UNUSED PIN`.
- No Azure login or secrets are needed for these checks.

## Ideas and suggestions

- Add a Renovate or Dependabot rule that opens AVM upgrade pull requests, which the pin check will then require to update the list.
- Add the PSRule for Azure policy check (AB#905) next to the lint output in the same PR checks job.
- Move shared tags and naming into a small local Bicep module once stg, uat and prod parameter files exist.
