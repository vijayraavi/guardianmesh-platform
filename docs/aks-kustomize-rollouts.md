# AKS Rollouts with Kustomize: Base, Overlays, Canary and Blue-Green (AB#932)

Kustomize manifests for running the Sustainability (Python/FastAPI) and SafeRoute (Go) services on the ephemeral AKS Free cluster, with canary and blue-green rollout variants that implement the design in [`docs/deployment-strategies.md`](deployment-strategies.md) and the checklist in [`infra/k8s/rollout-checklist.md`](../infra/k8s/rollout-checklist.md).

> **Offline only.** These manifests are rendered and validated locally. Nothing in this change is applied to a cluster, and no billable Azure resource is created (₹0).

## Layout

| Path | Purpose |
| --- | --- |
| `infra/k8s/base/` | Namespace `guardianmesh`, Deployment and ClusterIP Service for `sustainability` (port 8000, uid `10001`) and `saferoute` (port 8080, uid `65532`, distroless `nonroot`). |
| `infra/k8s/overlays/dev/` | Base in namespace `guardianmesh-dev`, label `guardianmesh.io/environment: dev`. |
| `infra/k8s/overlays/stg/` | Base in namespace `guardianmesh-stg`, label `guardianmesh.io/environment: stg`. |
| `infra/k8s/overlays/canary/` | `dev` plus `<service>-canary` Deployment and Service and Ingress NGINX canary Ingresses at weight 10%. |
| `infra/k8s/overlays/blue-green/` | `dev` with the live Deployments and Services labelled `guardianmesh.io/color: blue`, plus `<service>-green` Deployments and `<service>-preview` Services for the candidate. |
| `scripts/validate-k8s.sh` | Renders all five targets and checks the rollout guardrails. Runs kubeconform schema validation when kubeconform is installed. |
| `scripts/test-validate-k8s.sh` | Breaks one guardrail at a time in a temporary copy and checks the validator rejects it. |

## Guardrails built into every Deployment

- Readiness probe on `/readyz` and liveness probe on `/healthz`, matching the service health endpoints.
- `RollingUpdate` with `maxUnavailable: 0` and `maxSurge: 1`.
- Pod runs as non-root with a fixed uid, `RuntimeDefault` seccomp, and no mounted service account token.
- Container: `allowPrivilegeEscalation: false`, read-only root filesystem, all capabilities dropped, writable `/tmp` from an `emptyDir`.
- CPU and memory requests (`25m`, `64Mi`) and limits (`250m`, `256Mi`), sized for one `Standard_B2s` node.
- Images use explicit version tags, never `latest`. Before a real rollout, replace the tag with the commit SHA or digest built by Service CI.
- Stable pods and Services carry `guardianmesh.io/track: stable`, and canary pods carry `guardianmesh.io/track: canary`, so the stable Service never sends traffic to canary pods by accident.

## Rollout and rollback

**Canary**

1. Render and review: `kubectl kustomize infra/k8s/overlays/canary`.
2. The canary Ingress starts at `canary-weight: "10"`. Raise it to 50, then 100 after each observation window.
3. Rollback: set `canary-weight` to `"0"` and remove the canary Deployment. Stable pods were never replaced.

**Blue-green**

1. Render and review: `kubectl kustomize infra/k8s/overlays/blue-green`.
2. Smoke test the candidate through `<service>-preview`, which selects `color: green`.
3. Switch the live Service selector from `blue` to `green`.
4. Rollback: switch the live Service selector back to `blue`. Scale blue down only after the cool-down period.

## Validate

### ClickOps

1. Open the pull request on GitHub and confirm **PR checks** (actionlint and shellcheck) is green.
2. Open the **Files changed** tab and review the rendered intent: probes, security context, resource limits and image tags.

### Bash

```bash
kubectl kustomize infra/k8s/base
kubectl kustomize infra/k8s/overlays/dev
kubectl kustomize infra/k8s/overlays/stg
bash scripts/validate-k8s.sh
bash scripts/test-validate-k8s.sh
```

### PowerShell

```powershell
kubectl kustomize infra/k8s/overlays/canary
kubectl kustomize infra/k8s/overlays/blue-green
bash scripts/validate-k8s.sh
bash scripts/test-validate-k8s.sh
```

## Results recorded for this change

- `kubectl kustomize` renders the base, `dev`, `stg`, canary and blue-green targets.
- kubeconform `-strict`: 37 resources, 37 valid, 0 invalid.
- `scripts/validate-k8s.sh`: 14 rendered Deployments in 5 targets, 0 problems.
- `scripts/test-validate-k8s.sh`: 8 passed, 0 failed.
- `shellcheck` on both scripts: clean.

## Important notes to remember

- Nothing was applied to AKS. A rehearsal on the ephemeral cluster needs owner approval and stays inside the 4-hour TTL.
- The canary overlay needs an Ingress NGINX controller in the cluster. Gateway API `HTTPRoute` weights are the controller-neutral alternative described in the design doc.
- The canary and blue-green overlays build on `dev`. Copy the pattern for `stg` when a staging rehearsal is approved.
- Image tags here are placeholders for local rendering. Use immutable tags from the registry for any real deployment, pulled with workload identity rather than a registry password.

## Ideas and suggestions

- Add a `stg` canary overlay and a GitHub Actions job that runs `scripts/validate-k8s.sh` on changes under `infra/k8s/**`.
- Drive canary promotion from error-rate and latency signals once OpenTelemetry traces are collected.
- Add Kubernetes NetworkPolicies that allow only the ingress controller to reach the services.
