# Cursor Planner, Builder and Reviewer Agent Workflow (AB#915)

GuardianMesh uses a small agent crew. Three roles work on delivery, and Vijay approves and merges everything:

- **Planner** turns approved goals into small Azure Boards stories.
- **Builder** implements one story on its own branch and opens one pull request.
- **Reviewer** does a first review pass and writes a short summary for Vijay.

The role rules live in `.cursor/rules/planner.mdc`, `.cursor/rules/builder.mdc` and `.cursor/rules/reviewer.mdc`. They are opt-in rules (`alwaysApply: false`), so the shared `.cursor/rules/guardianmesh.mdc` stays the default for every change.

```mermaid
flowchart LR
  PLAN["v2 plan and<br/>Vijay's goals"]:::src --> P["Planner<br/>Azure Boards stories"]:::plan
  P --> B["Boards: New<br/>Iteration N"]:::board
  B --> BU["Builder<br/>branch + one PR"]:::build
  BU --> CI["CI checks<br/>PR checks, Bicep, PSRule"]:::ci
  CI --> R["Reviewer<br/>summary for Vijay"]:::review
  R --> V{"Vijay reviews<br/>and merges"}:::human
  V -- "merged" --> M["main"]:::done
  V -- "changes" --> BU

  classDef src fill:#475569,color:#fff,stroke:#1e293b
  classDef plan fill:#7c3aed,color:#fff,stroke:#4c1d95
  classDef board fill:#0078d4,color:#fff,stroke:#004578
  classDef build fill:#f59e0b,color:#111,stroke:#92400e
  classDef ci fill:#0ea5e9,color:#fff,stroke:#075985
  classDef review fill:#14b8a6,color:#fff,stroke:#115e59
  classDef human fill:#ef4444,color:#fff,stroke:#991b1b
  classDef done fill:#22c55e,color:#111,stroke:#166534
```

## Roles

| Role | Starts from | Produces | Never does |
| --- | --- | --- | --- |
| Planner | Approved plan and Vijay's goals | Small stories in **New**, parented to a Feature, in the current iteration | Approve its own scope, create billable resources |
| Builder | One story and latest `origin/main` | One branch, one PR with all template sections and `AB#<id>` | Merge, push to `main`, deploy billable resources, print secrets |
| Reviewer | PR diff, story acceptance criteria, CI results | Review summary and findings | Approve for Vijay, merge, widen the scope |
| Vijay | Review summary and PR | Merge decision, settings changes, billable approvals | — |

## Cursor Pro and GitHub Copilot

GuardianMesh uses **Cursor Pro**. In GitHub Actions the Cursor key is the repository secret `CURSOR_API_KEY`. Readers who use GitHub Copilot can follow the same flow: the role rules are plain Markdown, and `AGENTS.md` is read by both tools. Copilot differences: Copilot coding agent pull requests are opened as drafts and need a workflow approval, and Copilot uses `.github/copilot-instructions.md` in addition to `AGENTS.md`.

## Use the roles

### ClickOps
1. Azure DevOps → **DevOps-400** → **GuardianMesh** → **Boards** → **Stories**: read the story, its parent Feature and acceptance criteria.
2. Cursor → **Settings** → **Rules**: confirm the project rules under `.cursor/rules/` are listed. Attach `planner`, `builder` or `reviewer` to the chat with **@Rules** when you want that role.
3. GitHub → **Pull requests**: open the Builder's PR, read the Reviewer summary, and let Vijay merge.

### Bash
```bash
# List the role rules
ls .cursor/rules/

# Start a Builder session for one story with the Cursor CLI (uses your Cursor login or CURSOR_API_KEY)
cursor-agent "Act as the Builder (.cursor/rules/builder.mdc). Implement AB#<id> on a new branch from origin/main and prepare the PR body."

# Start a Reviewer pass on an open PR
cursor-agent "Act as the Reviewer (.cursor/rules/reviewer.mdc). Summarise PR #<n> against AB#<id> for Vijay. Do not merge."
```

### PowerShell
```powershell
Get-ChildItem .cursor/rules/

cursor-agent "Act as the Planner (.cursor/rules/planner.mdc). Propose small Week 4 stories from the approved plan. Create nothing until Vijay agrees."
cursor-agent "Act as the Reviewer (.cursor/rules/reviewer.mdc). Summarise PR #<n> for Vijay. Do not merge."
```

## Important notes to remember

- Vijay is the only approver and merger. No agent role approves or merges.
- One story, one branch, one pull request.
- Role rules are opt-in; the shared rules in `.cursor/rules/guardianmesh.mdc` and `AGENTS.md` always apply.
- Never put secrets, subscription IDs, tenant IDs or personal details in prompts, stories or pull requests.
- Agents validate with build, lint, what-if and dry runs only; billable deployments need Vijay's approval.

## Ideas and suggestions

- Add a Planner prompt that checks for stories touching the same shared files before a batch starts.
- Save the Reviewer summary as a pull request comment template so every PR gets the same headings.
- Add the Azure DevOps MCP server to Cursor so the Planner and Builder can read stories directly (Chapter 7).
