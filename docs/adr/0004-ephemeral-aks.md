# ADR-0004: Run workloads on ephemeral AKS Free stacks with TTL teardown

- **Status:** Accepted
- **Date:** 2026-12-25
- **Deciders:** Vijay Raavi (approver)

## Context

The project must stay within the ₹8,000/month GST-inclusive budget while still exercising real Kubernetes deployments, rollouts and teardown.

## Decision

Deploy AKS Free clusters with one `Standard_B2s` node as deployment stacks in `rg-guardianmesh-{dev,stg,uat,prod}`, tagged `lifecycle=ephemeral`, `ttlHours` and `expiresAtUtc`. Tear down with `--action-on-unmanage deleteAll`, and let the hourly TTL reaper remove anything left after 4 hours. The persistent core keeps only shared low-cost resources.

## Consequences

- Positive: no cluster management fee, and compute exists only during validation windows.
- Positive: tags make cost and cleanup auditable.
- Trade-off: clusters are recreated for each run, so state must live outside the cluster.

## Related

- [`docs/ephemeral-dev-stack.md`](../ephemeral-dev-stack.md)
- [`docs/ttl-reaper.md`](../ttl-reaper.md)
- [`docs/aks-kustomize-rollouts.md`](../aks-kustomize-rollouts.md)
