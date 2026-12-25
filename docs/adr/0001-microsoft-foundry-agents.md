# ADR-0001: Use Microsoft Foundry for the GuardianMesh agents

- **Status:** Accepted
- **Date:** 2026-12-25
- **Deciders:** Vijay Raavi (approver)

## Context

GuardianMesh needs grounded agents that answer citizen questions about sustainability guidance and safer routes. The agents must run without stored API keys, keep idle cost near zero, and be testable offline in pull requests.

## Decision

Build the agents on Microsoft Foundry. The orchestrator in `services/foundry-orchestrator` routes questions to grounded Sustainability and SafeRoute agents, plans Microsoft Entra ID authentication (passwordless), and keeps Foundry access behind configuration that is off by default. An offline evaluation harness scores grounded answers without a Foundry project.

## Consequences

- Positive: one managed platform for agents, model routing, evaluations and tracing; Entra ID authentication avoids keys.
- Positive: offline tests and evaluations run in CI at no cost.
- Trade-off: live agent runs need an approved Foundry deployment and count against the monthly budget.

## Related

- [`docs/foundry-agent-orchestrator.md`](../foundry-agent-orchestrator.md)
- [ADR-0003](0003-passwordless-oidc.md)
