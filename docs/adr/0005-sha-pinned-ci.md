# ADR-0005: Pin GitHub Actions to full commit SHAs

- **Status:** Accepted
- **Date:** 2026-12-25
- **Deciders:** Vijay Raavi (approver)

## Context

A version tag such as `@v4` can be moved to different code. A compromised or changed action could run with the workflow's permissions.

## Decision

Pin every action and reusable workflow to the full 40-character commit SHA of the reviewed release, keep the version in a trailing comment, and require a top-level `permissions:` block. `scripts/check-action-pins.sh` enforces both rules in the **Supply-chain gate** check.

## Consequences

- Positive: workflows always run the reviewed action code.
- Positive: least-privilege permissions are declared explicitly.
- Trade-off: SHA pins must be updated deliberately, ideally through dependency update pull requests.

## Related

- [`docs/supply-chain-gate.md`](../supply-chain-gate.md)
- [`docs/devsecops-supply-chain.md`](../devsecops-supply-chain.md)
