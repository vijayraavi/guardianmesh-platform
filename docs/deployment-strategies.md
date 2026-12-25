# Deployment Strategies: Rolling, Canary and Blue-Green with Rollback (AB#930)

This design doc is the Chapter 9 groundwork. It compares three ways to release the GuardianMesh services (Sustainability, SafeRoute and later the citizen-facing APIs) on AKS, defines how each one rolls back automatically when health checks fail, and compares running the same promotion in **GitHub Actions** and **Azure Pipelines**.

> **Design only.** No cluster, ingress controller or workload is deployed by this change. Nothing here creates billable Azure resources. The operational checklist is in [`infra/k8s/rollout-checklist.md`](../infra/k8s/rollout-checklist.md).

## Starting point

| Fact | Source |
| --- | --- |
| Ephemeral AKS **Free** tier, one `Standard_B2s` node, 4-hour TTL, deleted by the hourly reaper | `infra/envs/dev/main.bicep`, `docs/ephemeral-dev-stack.md` |
| Sustainability image runs as uid `10001`; SafeRoute image is distroless `nonroot` | Platform PRs #24 and #25 |
| Service CI builds and smoke-tests both images without pushing | AB#928 |
| Data tier (PostgreSQL B1ms, Azure Managed Redis B0) is off by default (`deployDataTier=false`) | Platform PR #26 |
| `uat`/`prod` promotion skeleton in Azure Pipelines, manual, `prod` approval | `azure-pipelines-promote.yml` |

Because the cluster is small and short-lived, every strategy below must fit on **one node** and must not need paid add-ons.

## The three strategies

### 1. RollingUpdate (Kubernetes default)

The Deployment replaces old pods with new pods gradually.

```yaml
spec:
  replicas: 2
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
  minReadySeconds: 10
  progressDeadlineSeconds: 300
```

- **Rollback:** `kubectl rollout undo deployment/<name>` returns to the previous ReplicaSet. If new pods never become ready, `progressDeadlineSeconds` marks the rollout failed.
- **Good for:** `dev` and `stg`, where a short overlap of versions is acceptable.
- **Limit:** both versions serve traffic during the rollout, and Kubernetes only checks readiness probes, not error rates.

### 2. Canary (small share of traffic first)

A second Deployment (`<name>-canary`) runs the new version next to the stable one. An ingress splits traffic by weight.

| Option | How the split works | Fit for GuardianMesh |
| --- | --- | --- |
| **Ingress NGINX canary annotations** | A second Ingress with `nginx.ingress.kubernetes.io/canary: "true"` and `canary-weight: "10"` sends about 10% of requests to the canary Service. | Simple and well known. Needs the NGINX ingress controller installed in the cluster. |
| **Gateway API `HTTPRoute` weights** | One `HTTPRoute` lists two `backendRefs` with `weight: 90` and `weight: 10`. | Standard Kubernetes API, not tied to one controller. Needs a Gateway API implementation. |

Canary steps:

1. Deploy the canary with the new image and the same probes.
2. Send 10% of traffic to it.
3. Watch the canary for a fixed window (for example 5 minutes): readiness, HTTP 5xx rate, and p95 latency.
4. If healthy, raise to 50%, then 100%, and make the canary the stable version.
5. If unhealthy, set the canary weight to 0 and delete the canary Deployment.

- **Rollback:** set weight to 0. Stable pods were never replaced, so rollback is immediate.
- **Good for:** `uat` and `prod`, where real traffic should meet a new version gradually.

### 3. Blue-green (switch all traffic at once)

Two full Deployments exist: `blue` (current) and `green` (new). The Service selector points to one color.

```yaml
spec:
  selector:
    app: sustainability
    color: blue   # switch to green after checks pass
```

- **Release:** deploy `green`, run smoke tests against `green` directly (through a preview Service), then switch the main Service selector to `green`.
- **Rollback:** switch the selector back to `blue`. Keep `blue` running for a cool-down period before scaling it to zero.
- **Good for:** releases that must switch instantly and roll back instantly.
- **Limit:** needs roughly double the pods during the release. On one `Standard_B2s` node, keep replica counts small (1 per color) and set modest CPU/memory requests.

## Comparison

| | RollingUpdate | Canary | Blue-green |
| --- | --- | --- | --- |
| Extra capacity during release | Small (`maxSurge: 1`) | One or more canary pods | About double |
| Traffic exposure to new version | Gradual, uncontrolled share | Controlled weight (10% → 50% → 100%) | None until the switch, then all |
| Rollback speed | Seconds to minutes (roll back pods) | Immediate (weight 0) | Immediate (switch selector) |
| Needs ingress or Gateway support | No | Yes | No (Service selector) |
| Best environment | `dev`, `stg` | `uat`, `prod` | `uat`, `prod` for instant rollback |

## Automated health-check rollback

Every strategy uses the same checks, run by the pipeline after each step:

1. **Readiness:** `kubectl rollout status` succeeds within the timeout, and all new pods pass the readiness probe (`/readyz`).
2. **Smoke test:** `GET /healthz` and one real endpoint (for example `/api/v1/guidance/riverside` or `/api/v1/routes?from=riverside&to=green-park`) return HTTP 200 with the expected `source.dataset`.
3. **Error budget for the window:** the share of HTTP 5xx responses on the new version stays below the threshold (for example 2%).
4. **Decision:** if any check fails, run the strategy's rollback and fail the pipeline job. If all pass, continue to the next step or finish.

Database changes must be backward compatible (expand/contract), so the old version keeps working after a rollback.

## Budget and cost discipline (₹8,000/month GST-inclusive on `STAR`)

- Rehearse rollouts only on the ephemeral AKS Free cluster inside its 4-hour TTL. The reaper removes forgotten clusters.
- Do not add paid ingress, service mesh or observability add-ons for the rehearsal. Prefer options that run inside the cluster.
- Blue-green doubles pods only during the release window; scale the idle color to zero afterwards.
- Keep `deployDataTier=false` unless a rollout test specifically needs the data tier and Vijay approves the cost.
- Record the cost of each rehearsal from Cost Management tags (`project=GuardianMesh`, `environment`).

## Same goal, two platforms

| Concern | GitHub Actions | Azure Pipelines |
| --- | --- | --- |
| Trigger | `workflow_dispatch` or a tag; PRs run checks only | Manual run (`trigger: none`), stages `Promote_UAT` → `Promote_Prod` |
| Azure sign-in | OIDC with `azure/login` and `id-guardianmesh-cicd` federated credentials | Service connection with workload identity federation to the same identity |
| Approval before `prod` | GitHub environment `prod` with required reviewer | Azure DevOps environment `prod` with an Approvals check |
| Rollout steps | Shell steps: apply manifests, set canary weight or switch selector, run checks | Same shell steps in `AzureCLI@2` or Kubernetes tasks |
| Rollback | Same commands, run when a check fails (`if: failure()`) | Same commands in a stage conditioned on failure |
| Status today | Daily loop and PR checks run here | Skeleton only; billing link and service connection are pending |

The rollout logic should live in shared scripts so both platforms call the same commands and behave the same way.

## Review the design

### ClickOps
1. Open `docs/deployment-strategies.md` and `infra/k8s/rollout-checklist.md` on GitHub.
2. In an approved future cluster, **Kubernetes resources → Workloads** in the Azure Portal shows Deployments, replica counts and rollout status.

### Bash
```bash
# Read-only checks of the design inputs
grep -n "deployDataTier" infra/envs/dev/main.bicep
grep -n "USER" services/sustainability/Dockerfile services/saferoute/Dockerfile

# Future rehearsal on the ephemeral cluster (after approval)
kubectl rollout status deployment/sustainability --timeout=300s
kubectl rollout undo deployment/sustainability
kubectl rollout history deployment/sustainability
```

### PowerShell
```powershell
Select-String -Path infra/envs/dev/main.bicep -Pattern 'deployDataTier'
Select-String -Path services/sustainability/Dockerfile, services/saferoute/Dockerfile -Pattern 'USER'

# Future rehearsal on the ephemeral cluster (after approval)
kubectl rollout status deployment/sustainability --timeout=300s
kubectl rollout undo deployment/sustainability
kubectl rollout history deployment/sustainability
```

## Important notes to remember

- This is a design. No manifests are applied and no cluster is created by this change.
- Rollbacks are only safe when database migrations are backward compatible.
- Readiness probes prove a pod started, not that users get correct answers. Keep the smoke test and error-rate check.
- Vijay approves any change that creates billable resources or changes environment protection.

## Ideas and suggestions

- Add base Kubernetes manifests (Deployment, Service, probes, resource requests) for both services, then overlays per environment.
- Put the rollout and rollback steps in one script with a `--strategy` flag, called by both GitHub Actions and Azure Pipelines.
- Use OpenTelemetry traces (Chapter 13) as the error-rate and latency source for canary decisions.
