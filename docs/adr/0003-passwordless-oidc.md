# ADR-0003: Use passwordless OIDC with user-assigned managed identities

- **Status:** Accepted
- **Date:** 2026-12-25
- **Deciders:** Vijay Raavi (approver)

## Context

CI/CD workflows need to sign in to Azure. Stored client secrets expire, can leak through logs, and must be rotated.

## Decision

Use OpenID Connect federation from GitHub Actions to the user-assigned managed identity `id-guardianmesh-cicd`. Workflows request an ID token with `permissions: id-token: write` and read the client, tenant and subscription IDs only from masked GitHub secrets. Federated credentials use GitHub's immutable subject claims. Service principal client secrets are not used.

## Consequences

- Positive: no long-lived Azure credential is stored in GitHub.
- Positive: access is scoped per branch, pull request and environment subject.
- Trade-off: subject claims must match exactly, including the immutable ID format.

## Related

- [`docs/oidc-smoke-test.md`](../oidc-smoke-test.md)
