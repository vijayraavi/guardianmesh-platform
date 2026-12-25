# ADR-0002: Use Azure Managed Redis for caching and fallback

- **Status:** Accepted
- **Date:** 2026-12-25
- **Deciders:** Vijay Raavi (approver)

## Context

SafeRoute caches Sustainability guidance so it can respond when Sustainability is unhealthy. The cache must be current, support Microsoft Entra ID authentication, and stay optional so the daily ephemeral run does not pay for it.

## Decision

Use Azure Managed Redis (Balanced B0) as the optional data-tier cache, deployed only when `deployDataTier` is `true` (default `false`). The SafeRoute circuit breaker reads Redis first and falls back to an in-memory cache. Classic Azure Cache for Redis is not used.

## Consequences

- Positive: current Redis service with Entra ID authentication and no access keys.
- Positive: off by default, so the daily loop cost does not change.
- Trade-off: when the data tier is off, only the in-memory fallback is available.

## Related

- [`docs/ephemeral-data-tier.md`](../ephemeral-data-tier.md)
