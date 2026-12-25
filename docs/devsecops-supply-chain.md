# DevSecOps Supply-Chain and Container Scanning (AB#938)

Pull request workflow [`.github/workflows/devsecops-scan.yml`](../.github/workflows/devsecops-scan.yml) that adds configuration scanning, dependency and secret scanning, software bills of materials (SBOM) and a non-root container policy. It extends the supply-chain gate in [`docs/supply-chain-gate.md`](supply-chain-gate.md) and the Service CI checks in [`docs/service-ci.md`](service-ci.md), and is groundwork for Chapter 12 (*AI Red Teaming & Platform Security*).

> **Build and scan only.** No image is pushed, there is no registry login and no Azure login. Added Azure cost: ₹0.

## Jobs

| Job | What it checks | Fails the pull request when |
| --- | --- | --- |
| **Trivy config and filesystem scan** | Trivy configuration scan of infrastructure and workflow files for HIGH and CRITICAL misconfigurations; Trivy filesystem scan for HIGH and CRITICAL dependency vulnerabilities with a fix available, and for committed secrets. | A HIGH or CRITICAL misconfiguration, fixable vulnerability or secret is found. |
| **Non-root Dockerfile policy** | Every tracked `Dockerfile` has a final `USER` instruction that is not `root` or `0`. | A Dockerfile has no `USER` or ends as root. |
| **Build service images and CycloneDX SBOMs** | Builds the Sustainability, SafeRoute and Microsoft Foundry orchestrator images, writes a CycloneDX SBOM for each with Trivy, scans each image for HIGH and CRITICAL vulnerabilities that have a fix available, and uploads the SBOM as a workflow artifact. | The build or SBOM generation fails, or the image scan finds a fixable HIGH or CRITICAL vulnerability. Since AB#954 the image scan is blocking (`exit-code: '1'`, `ignore-unfixed: true`, `severity: HIGH,CRITICAL`). |

## Guardrails

- Top-level `permissions: contents: read`.
- Every action is pinned to a full 40-character commit SHA: `actions/checkout` v4, `aquasecurity/trivy-action` v0.36.0 (`ed142fd0673e97e23eac54620cfb913e5ce36c25`), `actions/upload-artifact` v4.
- Path filters limit runs to service, infrastructure and workflow changes. Concurrency cancels superseded runs.
- No secrets are needed. Trivy downloads its vulnerability database from its public registry.

## Validate

### ClickOps

1. Open the pull request on GitHub and open the **Checks** tab.
2. Confirm **PR checks**, **Supply-chain gate**, **Trivy config and filesystem scan**, **Non-root Dockerfile policy** and all three **Build service images and CycloneDX SBOMs** jobs are green.
3. Open the SBOM job summary and download the `sbom-sustainability`, `sbom-saferoute` and `sbom-foundry-orchestrator` artifacts.

### Bash

```bash
actionlint .github/workflows/devsecops-scan.yml
bash scripts/check-action-pins.sh

trivy config --severity HIGH,CRITICAL --exit-code 1 .
trivy fs --scanners vuln,secret --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 .

docker build -t guardianmesh/sustainability:scan services/sustainability
trivy image --format cyclonedx --output sbom-sustainability.cdx.json guardianmesh/sustainability:scan
docker build -t guardianmesh/saferoute:scan services/saferoute
trivy image --format cyclonedx --output sbom-saferoute.cdx.json guardianmesh/saferoute:scan
docker build -t guardianmesh/foundry-orchestrator:scan services/foundry-orchestrator
trivy image --format cyclonedx --output sbom-foundry-orchestrator.cdx.json guardianmesh/foundry-orchestrator:scan

# Blocking image gate: exits 1 on a fixable HIGH or CRITICAL vulnerability.
for s in sustainability saferoute foundry-orchestrator; do
  trivy image --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 "guardianmesh/${s}:scan"
done
```

### PowerShell

```powershell
actionlint .github/workflows/devsecops-scan.yml
bash scripts/check-action-pins.sh

trivy config --severity HIGH,CRITICAL --exit-code 1 .
trivy fs --scanners vuln,secret --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 .

docker build -t guardianmesh/sustainability:scan services/sustainability
trivy image --format cyclonedx --output sbom-sustainability.cdx.json guardianmesh/sustainability:scan

# Blocking image gate: exits 1 on a fixable HIGH or CRITICAL vulnerability.
foreach ($s in 'sustainability', 'saferoute', 'foundry-orchestrator') {
    docker build -t "guardianmesh/${s}:scan" "services/$s"
    trivy image --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 "guardianmesh/${s}:scan"
}
```

## Results recorded for this change

- `actionlint`: clean. `scripts/check-action-pins.sh`: 11 workflow files, 28 `uses:` references, 0 problems.
- Trivy 0.77.0 configuration scan: both service Dockerfiles clean, 0 misconfigurations.
- Trivy filesystem scan (vulnerabilities and secrets): `apps/portal/package-lock.json`, `services/saferoute/go.mod` and `services/sustainability/requirements.txt` clean.
- Non-root Dockerfile policy: `services/saferoute/Dockerfile` ends with `USER nonroot:nonroot`, `services/sustainability/Dockerfile` ends with `USER 10001:10001`. A temporary copy with `USER root` was rejected.
- CycloneDX SBOMs generated: Sustainability 139 components, SafeRoute 9 components (CycloneDX 1.7).
- Image vulnerability scan (HIGH and CRITICAL, fixable only): Sustainability 5 HIGH, SafeRoute 27 HIGH, mostly base-image packages. Reported, not blocking.

## Blocking image gate (AB#954)

Week 15 turns the container image vulnerability scan into a blocking gate and adds the Microsoft Foundry orchestrator image to the same matrix, so all three service images are built, scanned and given a CycloneDX SBOM.

| Setting | Before | After |
| --- | --- | --- |
| Image scan `exit-code` | `'0'` (report only) | `'1'` (blocking) |
| `severity` | `HIGH,CRITICAL` | `HIGH,CRITICAL` |
| `ignore-unfixed` | `true` | `true` |
| Images scanned | Sustainability, SafeRoute | Sustainability, SafeRoute, Microsoft Foundry orchestrator |

## Important notes to remember

- The image vulnerability scan is blocking (`exit-code: '1'`) since AB#954. Base-image hardening (AB#948, platform PR #38) removed every fixable HIGH and CRITICAL finding from the Sustainability, SafeRoute and Microsoft Foundry orchestrator images, so a new fixable HIGH or CRITICAL finding now fails the pull request. Unfixed vulnerabilities are ignored (`ignore-unfixed: true`) until a fix is published.
- SBOM artifacts are kept by GitHub Actions for the repository's artifact retention period.
- The workflow is not a required status check until the `main` ruleset is updated by Vijay.

## Ideas and suggestions

- Review unfixed HIGH and CRITICAL findings on a schedule, and refresh base images when fixes are published.
- Sign images and attach SBOM attestations with GitHub artifact attestations once images are pushed to Azure Container Registry through OIDC.
- Add CodeQL and dependency review, and scan Microsoft Foundry agent prompts and outputs with AI red teaming in Chapter 12.
