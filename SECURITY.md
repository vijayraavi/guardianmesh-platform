# Security Policy — GuardianMesh Platform

## Security Baseline
- **Secretless Identity:** GitHub Actions and Azure Pipelines authenticate to Azure via OpenID Connect (OIDC) / Workload Identity Federation bound to User-Assigned Managed Identities. Service principal client secrets are prohibited.
- **Data Plane Auth:** Entra-only authentication for PostgreSQL, Azure Managed Redis, Key Vault, Storage, and Microsoft Foundry wherever supported.
- **Scanning:** CodeQL, Dependabot, secret scanning with push protection, and Microsoft Defender for Cloud DevOps Security.
- **AI Safety:** Microsoft Foundry guardrails on input, tool calls, and output; daily eval + guardrail smoke gate; AI Red Teaming Agent scans before production validation.
- **Secrets in CI:** Only non-Azure automation keys such as `CURSOR_API_KEY` live in GitHub Actions secrets—never committed to git, never echoed in logs.

## Reporting a Vulnerability
Please open a private security advisory in GitHub Security for `vijayraavi/guardianmesh-platform` rather than filing a public issue.

## Important notes to remember
- Blur subscription IDs, emails, phone numbers, and personal names in any screenshot committed to this public repository.
- Never disable Key Vault RBAC or commit `.env` files.

## Ideas and suggestions
- Enable GitHub secret scanning push protection and Dependabot alerts as soon as the first application code lands in Week 3.
