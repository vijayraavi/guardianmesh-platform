# Service CI: Offline Build, Test and Container Checks (AB#928)

`.github/workflows/services-ci.yml` runs the offline checks for the two Chapter 8 services on every pull request that touches `services/**` or the workflow itself, and on pushes to `main` with the same paths.

> **Build only.** No image is pushed, there is no registry login and no Azure login. Cost impact: ₹0.

## Jobs

| Job | Steps |
| --- | --- |
| `Sustainability tests and non-root image` | Python 3.13 → install `requirements-dev.txt` → `pytest -q` → `docker build` → check the image user is not root → start the container → wait for `/readyz` → check the running uid is not 0. |
| `SafeRoute vet, tests and distroless image` | Go from `services/saferoute/go.mod` → `go vet ./...` → `go test ./...` → `docker build` → check the image user is not root → start the container → wait for `/readyz`. The distroless image has no shell or `id`, so the non-root check reads the image's configured user. |

## Guardrails

- **Least privilege:** top-level `permissions: contents: read`.
- **Pinned actions:** `actions/checkout`, `actions/setup-python` and `actions/setup-go` are pinned to full 40-character commit SHAs, checked by `scripts/check-action-pins.sh`.
- **Path filters:** unrelated pull requests do not spend runner minutes on service checks.
- **Concurrency:** a newer run on the same pull request cancels the older one.

## Run the same checks locally

### ClickOps
1. Open a pull request that changes `services/` on GitHub.
2. Open the **Checks** tab and select **Service CI** to see both jobs and their logs.

### Bash
```bash
actionlint
bash scripts/check-action-pins.sh

# Sustainability
cd services/sustainability
python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt
.venv/bin/python -m pytest -q
docker build -t guardianmesh/sustainability:ci .
docker image inspect -f '{{.Config.User}}' guardianmesh/sustainability:ci   # expect 10001:10001

# SafeRoute
cd ../saferoute
go vet ./... && go test ./...
docker build -t guardianmesh/saferoute:ci .
docker image inspect -f '{{.Config.User}}' guardianmesh/saferoute:ci        # expect nonroot:nonroot
```

### PowerShell
```powershell
actionlint
bash scripts/check-action-pins.sh

Set-Location services/sustainability
python -m venv .venv
./.venv/bin/python -m pip install -r requirements-dev.txt
./.venv/bin/python -m pytest -q
docker build -t guardianmesh/sustainability:ci .
docker image inspect -f '{{.Config.User}}' guardianmesh/sustainability:ci

Set-Location ../saferoute
go vet ./...
go test ./...
docker build -t guardianmesh/saferoute:ci .
docker image inspect -f '{{.Config.User}}' guardianmesh/saferoute:ci
```

## Results recorded for this change

- `actionlint`: clean. `scripts/check-action-pins.sh`: 10 workflow files, 20 `uses:` references, 0 problems.
- Every `run:` step of both jobs was executed locally: Sustainability 9 tests passed, image user `10001:10001`, running uid `10001`, `/readyz` ready. SafeRoute `go vet` and `go test` passed, image user `nonroot:nonroot`, `/readyz` ready.

## Important notes to remember

- The workflow builds images only. Pushing to Azure Container Registry comes later and will use OIDC, never a registry password.
- If a service starts running as root, the job fails with `must not run as root`.
- The workflow is not a required status check until the `main` ruleset is updated by Vijay.

## Ideas and suggestions

- Add an image vulnerability scan (for example Trivy) after the build, still without pushing.
- Add the citizen portal (`apps/portal/**`) lint, test and static build as a third job or a separate workflow.
- Generate a software bill of materials (SBOM) for each image as a build artifact.
