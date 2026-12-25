# GuardianMesh Core Guardrails (Grok Build)

These rules apply to every Grok Build session in this repository, whether you start the interactive TUI with `grok`, run a headless prompt with `grok -p`, or dispatch a cloud task. They complement the vendor-neutral contract in [`AGENTS.md`](../../AGENTS.md). Role-specific duties live in [`.grok/agents/`](../agents/). Reference: <https://docs.grok.com/build/>.

## Non-negotiable rules

1. **One story, one pull request.** Implement exactly one Azure Boards story per branch and per pull request. Link it with `AB#<id>` and keep the diff small enough for a 15-20 minute review. Fill every section of `.github/pull_request_template.md`: What, Why, How, Validation, Screenshots, Rollback, and Agent Disclosure.
2. **Humans approve and merge.** Vijay (`@vijayraavi`) is the only approver and merger. Never merge a pull request, never approve on his behalf, never push directly to `main`, and never post publicly.
3. **Budget and ephemeral lifetime.** The shared subscription has a **Rs 8,000/month GST-inclusive** limit. Never create billable Azure resources outside an approved pull request or workflow. Every ephemeral resource carries the tags `project=GuardianMesh`, `environment`, `managedBy=bicep`, and `lifecycle=ephemeral-4h`, and ephemeral parameter files keep `ttlHours` between 1 and 4.
4. **Passwordless identity only.** Use GitHub OIDC / workload identity federation and User-Assigned Managed Identities. Never introduce service principal client secrets, and never use legacy services (classic Azure Cache for Redis, classic Azure CDN).
5. **Pinned supply chain.** Reference Azure Verified Modules (AVM) with pinned versions and GitHub Actions with full 40-character commit SHAs. Keep workflow `permissions` least-privilege.
6. **Zero secret printing.** Never print, log, echo, or commit secrets, tokens, API keys, subscription IDs, tenant IDs, or personal data. Redact sensitive fields in screenshots and logs before sharing them.
7. **Read-only validation by default.** Prefer `az bicep build`, `az bicep lint`, `what-if`, `kubeconform`, unit tests, and dry runs. Run triage sessions in a read-only sandbox, for example `grok -p "<prompt>" --sandbox read-only`.

## Before you finish

- Run the relevant local checks: `shellcheck`, `actionlint`, `az bicep build`/`lint`, `scripts/check-avm-pins.sh`, `scripts/check-action-pins.sh`, `pytest`, `go test ./...`, and `bash scripts/pre-release-check.sh`.
- Report exactly what you ran and what passed. Never claim a check passed that you did not run.
