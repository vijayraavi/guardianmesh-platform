# Base Image Hardening and Trivy CVE Remediation (AB#948)

The DevSecOps scan added in AB#938 builds the Sustainability and SafeRoute images and runs a Trivy image scan. That scan is report-only for now, because the images carried fixable HIGH findings: 5 in Sustainability and 27 in SafeRoute. The Microsoft Foundry orchestrator image, which uses the same Python base, carried the same 5 findings. This change removes all of them, so the image scan can become blocking in a later change.

Nothing is pushed to a registry and nothing is deployed. Cost impact: ₹0.

## What changed

| Image | Before | Change | After (fixable HIGH/CRITICAL) |
|---|---|---|---|
| Sustainability | 5 HIGH | Base pinned by digest; pip removed from the runtime image | 0 |
| Microsoft Foundry orchestrator | 5 HIGH | Same as Sustainability | 0 |
| SafeRoute | 27 HIGH | Builder moved from Go 1.24.13 to Go 1.27.5; builder and distroless runtime pinned by digest | 0 |

### Python images (Sustainability and Microsoft Foundry orchestrator)

The 5 findings were not in the application dependencies. They came from libraries vendored inside `pip` (`msgpack` 1.1.2, `setuptools` 70.3.0 and `urllib3` 2.7.0), both in the base image's system `pip` and in the `pip` copied inside `/opt/venv`. The application runs from `/opt/venv` and never calls `pip` at runtime, so the final stage now deletes:

- `/opt/venv` `pip` package, its dist-info and the `pip` launchers
- the system `pip` package, its dist-info and the `pip` launchers
- the `ensurepip` bundled wheel

Both stages use `python:3.13-slim` pinned to `sha256:8ecf205d1da0963036b80808e1d91b2a92c6eb305ecf9e663b5b4934e33d0f1f`, so a rebuild uses the same base until the pin is updated on purpose. The runtime user stays `10001:10001`.

Side effect: you can no longer run `pip install` inside a running container. Install packages at build time instead.

### SafeRoute (Go)

The 27 findings were Go standard library vulnerabilities compiled into the binary by the `golang:1.24-alpine` builder (Go 1.24.13). The builder is now `golang:1.27.5-alpine` pinned to `sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa`. `go.mod` still declares language version `1.24`, which the newer toolchain builds without changes. The runtime stays `gcr.io/distroless/static-debian12:nonroot`, now pinned to `sha256:afa5c872c891853ca7fcf1f12c3edb23f7eeef36189728842dd51042ff57f7ab`, and still runs as `nonroot:nonroot`.

The distroless runtime still lists 4 Debian LTS advisories rated UNKNOWN (ca-certificates and tzdata updates). They are not HIGH or CRITICAL, so they do not affect the HIGH/CRITICAL gate.

## Validate

### ClickOps

1. Open the pull request on GitHub and select **Checks**.
2. Open **DevSecOps scan** and confirm **Trivy config and filesystem scan**, **Non-root Dockerfile policy** and both **Build service images and CycloneDX SBOMs** jobs are green.
3. Open **Service CI** and confirm the Sustainability and SafeRoute jobs are green, including the non-root checks.
4. Download the `sbom-sustainability` and `sbom-saferoute` artifacts if you want to review the package list.

### Bash

```bash
for s in sustainability saferoute foundry-orchestrator; do
  docker build -t "guardianmesh/${s}:hardened" "services/$s"
  docker image inspect -f '{{.Config.User}}' "guardianmesh/${s}:hardened"
  trivy image --severity HIGH,CRITICAL --ignore-unfixed "guardianmesh/${s}:hardened"
done

(cd services/sustainability && python -m pytest -q)
(cd services/foundry-orchestrator && python -m pytest -q && python -m evals.run_evals)
(cd services/saferoute && go vet ./... && go test ./...)
```

### PowerShell

```powershell
foreach ($s in 'sustainability', 'saferoute', 'foundry-orchestrator') {
    docker build -t "guardianmesh/${s}:hardened" "services/$s"
    docker image inspect -f '{{.Config.User}}' "guardianmesh/${s}:hardened"
    trivy image --severity HIGH,CRITICAL --ignore-unfixed "guardianmesh/${s}:hardened"
}

Push-Location services/sustainability; python -m pytest -q; Pop-Location
Push-Location services/foundry-orchestrator; python -m pytest -q; python -m evals.run_evals; Pop-Location
Push-Location services/saferoute; go vet ./...; go test ./...; Pop-Location
```

## Results recorded for this change

Local run on 25 December 2026 with Trivy 0.77.0, building all three images with `--no-cache`:

| Check | Result |
|---|---|
| Sustainability image, fixable HIGH/CRITICAL | 0 (was 5) |
| Microsoft Foundry orchestrator image, fixable HIGH/CRITICAL | 0 (was 5) |
| SafeRoute image, fixable HIGH/CRITICAL | 0 (was 27) |
| Image users | `10001:10001`, `nonroot:nonroot`, `10001:10001` |
| `/readyz` for all three services | ready |
| Container health checks (both Python services) | healthy |
| Sustainability pytest | 9 passed |
| Microsoft Foundry orchestrator pytest | 10 passed |
| Offline evaluation harness | passed (groundedness 1.00, fact accuracy 1.00) |
| SafeRoute `go vet` and `go test ./...` | clean |
| Trivy config scan of the service Dockerfiles | 0 HIGH/CRITICAL |

## Important notes to remember

- The DevSecOps image scan is still report-only (`exit-code: '0'`). Making it blocking is a separate workflow change, kept apart so this pull request stays file-disjoint from the other open pull requests.
- Digest pins freeze the base image. Refresh them on a schedule, and re-scan after each refresh, because new CVEs are published against unchanged images.
- Removing `pip` from the runtime image is safe only while the app is installed into `/opt/venv` at build time. If a future change installs packages when the container starts, revisit this step.
- Go 1.24 no longer receives standard library fixes in the scan data used here; the fixed versions listed were on the 1.25, 1.26 and 1.27 branches. Keep the builder on a supported Go release.
- The Service CI Go tests still use the version in `go.mod` (`go 1.24`). Only the container build uses Go 1.27.5.

## Ideas and suggestions

- Turn the image scan into a blocking gate once this change is merged, and add the Microsoft Foundry orchestrator image to the SBOM matrix.
- Add a scheduled workflow that rebuilds the images weekly and reports new fixable HIGH findings.
- Use Dependabot or Renovate to propose digest updates for the pinned base images.
- Consider `gcr.io/distroless/static-debian13:nonroot` for SafeRoute at the next refresh, after scanning it together with the rebuilt binary.
