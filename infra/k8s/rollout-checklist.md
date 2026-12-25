# AKS Rollout Checklist (AB#930)

Operational checklist for rehearsing RollingUpdate, canary and blue-green releases of the GuardianMesh services on the ephemeral AKS Free cluster. Companion to [`docs/deployment-strategies.md`](../../docs/deployment-strategies.md).

> **Design only.** No cluster exists for this checklist yet, and nothing is deployed by this change.

## Before the release

- [ ] The image was built and checked by Service CI (tests pass, image runs as non-root).
- [ ] The image tag is immutable (commit SHA or digest), never `latest`.
- [ ] Deployment manifests set readiness (`/readyz`) and liveness (`/healthz`) probes.
- [ ] CPU and memory requests and limits are set, sized for one `Standard_B2s` node.
- [ ] Pod security: `runAsNonRoot: true`, `allowPrivilegeEscalation: false`, read-only root filesystem where the image allows it.
- [ ] Database migrations, if any, are backward compatible with the current version.
- [ ] The ephemeral cluster is inside its TTL window, and `deployDataTier` stays `false` unless approved.
- [ ] The previous version is recorded (`kubectl rollout history` or the previous image tag).

## RollingUpdate

- [ ] `maxUnavailable: 0` and a small `maxSurge`.
- [ ] `kubectl rollout status deployment/<name> --timeout=300s` succeeds.
- [ ] Smoke test passes.
- [ ] On failure: `kubectl rollout undo deployment/<name>`, then confirm the previous version is healthy.

## Canary

- [ ] Canary Deployment `<name>-canary` uses the new image and the same probes.
- [ ] Traffic split starts at 10% (NGINX canary Ingress `canary-weight: "10"`, or Gateway API `HTTPRoute` backend weights `90`/`10`).
- [ ] Observation window passes: readiness, 5xx rate below threshold, p95 latency acceptable.
- [ ] Increase to 50%, repeat checks, then 100%.
- [ ] On failure: set canary weight to 0, delete the canary Deployment, confirm stable version serves all traffic.

## Blue-green

- [ ] `green` Deployment is running with the new image and passes probes.
- [ ] Smoke tests pass against `green` through the preview Service.
- [ ] Switch the main Service selector from `blue` to `green`.
- [ ] Watch the new color for the cool-down period.
- [ ] On failure: switch the selector back to `blue` and confirm recovery.
- [ ] After success and cool-down: scale `blue` to zero.

## After the release

- [ ] Record the result, strategy, image tags and any rollback in the build log.
- [ ] Check Cost Management for the rehearsal cost.
- [ ] Let the TTL reaper or the stack teardown remove the ephemeral cluster, then run the assert-clean check.

## Bash

```bash
kubectl get deploy,rs,pods -l app=sustainability
kubectl rollout status deployment/sustainability --timeout=300s
kubectl rollout undo deployment/sustainability
```

## PowerShell

```powershell
kubectl get deploy,rs,pods -l app=sustainability
kubectl rollout status deployment/sustainability --timeout=300s
kubectl rollout undo deployment/sustainability
```

## Important notes to remember

- Stop and roll back at the first failed check. Do not continue a canary that is already failing.
- Keep the idle blue-green color only for the cool-down period, to save node capacity.
- Never use `latest` tags; rollback needs an exact previous version.

## Ideas and suggestions

- Turn this checklist into a script that exits non-zero on the first failed check.
- Add a post-release smoke test from outside the cluster once ingress exists.
