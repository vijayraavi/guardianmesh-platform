# Architecture Decision Records

Short records of the key GuardianMesh architecture decisions (AB#944). Each record states the context, the decision and its consequences. Use the latest December 2026 product names: Grok Build, Microsoft Foundry and Azure Managed Redis.

| ADR | Title | Status | Date |
| --- | --- | --- | --- |
| [0001](0001-microsoft-foundry-agents.md) | Use Microsoft Foundry for the GuardianMesh agents | Accepted | 2026-12-25 |
| [0002](0002-azure-managed-redis.md) | Use Azure Managed Redis for caching and fallback | Accepted | 2026-12-25 |
| [0003](0003-passwordless-oidc.md) | Use passwordless OIDC with user-assigned managed identities | Accepted | 2026-12-25 |
| [0004](0004-ephemeral-aks.md) | Run workloads on ephemeral AKS Free stacks with TTL teardown | Accepted | 2026-12-25 |
| [0005](0005-sha-pinned-ci.md) | Pin GitHub Actions to full commit SHAs | Accepted | 2026-12-25 |
| [0006](0006-grok-build-agentic-delivery.md) | Use Grok Build agents for story-driven delivery with human approval | Accepted | 2026-12-25 |

## Adding an ADR

1. Copy the structure of an existing record: title, status, date, deciders, context, decision, consequences, related.
2. Number it with the next free four-digit number.
3. Add a row to the table above.
4. If a decision changes, add a new ADR and mark the old one `Superseded by ADR-XXXX`.

See also the [production readiness checklist](../production-readiness-checklist.md).

## Important notes to remember

- ADRs record decisions that were made and why; implementation details stay in the linked docs.
- Only Vijay Raavi accepts or supersedes an ADR.

## Ideas and suggestions

- Add ADRs for deployment strategies (canary and blue-green) and for the observability design.
- Link each ADR from the related book chapter.
