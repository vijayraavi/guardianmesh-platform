# Production Readiness Checklist

Sign-off checklist for promoting a GuardianMesh release (AB#944). Vijay Raavi is the only approver. Items marked **offline** can be verified from pull request checks without deploying anything.

## Security and identity

- [ ] Workflows sign in to Azure with OIDC and managed identity; no client secrets are stored ([ADR-0003](adr/0003-passwordless-oidc.md)).
- [ ] No secrets, tokens, subscription IDs or personal data are committed; secret scanning is clean.
- [ ] Container images run as a non-root user (**offline**, Service CI and DevSecOps scan).
- [ ] GitHub Actions are pinned to full 40-character commit SHAs and workflows declare top-level permissions (**offline**, Supply-chain gate).
- [ ] Trivy configuration and filesystem scans and CycloneDX SBOMs are produced; image CVE findings are reviewed before image scans become blocking.

## Reliability and resiliency

- [ ] Deployments define readiness (`/readyz`) and liveness (`/healthz`) probes, resource requests and limits (**offline**, Kustomize validation).
- [ ] Rollout strategy (rolling, canary or blue-green) and rollback steps are documented.
- [ ] SafeRoute degrades gracefully when Sustainability is unhealthy, using cached or static guidance (**offline**, circuit breaker tests).
- [ ] Backup and restore steps are verified, and the disaster recovery runbook is current.

## Observability

- [ ] Services and Microsoft Foundry agents emit OpenTelemetry traces.
- [ ] KQL queries for traces, agent latency and token budgets, pod restarts and circuit-breaker trips are available.
- [ ] Incident triage runbooks name the queries and the rollback path.

## Cost governance

- [ ] Ephemeral resources carry `lifecycle=ephemeral`, `ttlHours` and `expiresAtUtc` tags.
- [ ] Optional billable modules (data tier, observability) stay off unless explicitly approved.
- [ ] Expected spend stays within the ₹8,000/month GST-inclusive limit.
- [ ] Teardown with `deleteAll` and the TTL reaper leave the ephemeral resource groups empty.

## Release and change management

- [ ] The pull request links its Azure Boards story with `AB#<id>` and fills every template section.
- [ ] Required checks are green on the pull request.
- [ ] Promotion to `uat` and `prod` uses the approval gate.
- [ ] The release notes and build log record what changed and the validation results.

## Sign-off

| Role | Name | Date | Decision |
| --- | --- | --- | --- |
| Approver | Vijay Raavi | | Approve / Reject |

## Important notes to remember

- A release is ready only when every applicable item is checked or has a recorded exception approved by Vijay.
- Offline checks prove repository state; runtime items are confirmed only during an approved deployment window.

## Ideas and suggestions

- Turn the offline items into automated checks so the checklist is partly filled by CI.
- Attach the checklist to the `prod` environment approval in Azure Pipelines.
