# ADR-0006: Use Grok Build agents for story-driven delivery with human approval

- **Status:** Accepted
- **Date:** 2026-12-25
- **Deciders:** Vijay Raavi (approver)

## Context

GuardianMesh is built as an agentic DevOps project: Azure Boards stories are implemented by coding agents and reviewed by a human. Agent output must stay reviewable, traceable and safe.

## Decision

Use Grok Build agents to implement one Azure Boards story per pull request, linked with `AB#<id>`, following `AGENTS.md` and the pull request template. Agents open pull requests and wait for CI; Vijay Raavi is the only approver and merger. Agents never merge, never push to `main`, and never create billable Azure resources without approval.

## Consequences

- Positive: small, traceable pull requests with a clear audit trail from story to merge.
- Positive: human approval remains the release gate.
- Trade-off: throughput depends on review time.

## Related

- [`AGENTS.md`](../../AGENTS.md)
- [`docs/cursor-agent-crew.md`](../cursor-agent-crew.md)
