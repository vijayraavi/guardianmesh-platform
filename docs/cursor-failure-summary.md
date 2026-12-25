# Cursor CLI Summary of Failed Workflow Runs (AB#921)

When a GitHub Actions run fails, the **Cursor failure summary** workflow reads the failed-step logs and asks the Cursor CLI, running headless with the **Grok 4.7** model, for a short explanation: what failed, the most likely cause, evidence and suggested next checks. The summary is written to the workflow's job summary. It is read-only: it never re-runs, fixes, comments on or changes anything.

The workflow is **manual only** (`workflow_dispatch`) and defaults to a **dry run**, which collects and redacts the logs and prepares the prompt but does not call the model. Calling the model uses Cursor Pro usage through the repository secret `CURSOR_API_KEY`.

```mermaid
flowchart LR
  U["Manual run<br/>run id + dry run"]:::src --> T["Offline tests<br/>fake gh + fake CLI"]:::check
  T --> L["Read failed logs<br/>gh run view --log-failed"]:::read
  L --> R["Redact GUIDs, tokens,<br/>secrets, emails"]:::read
  R --> D{"Dry run?"}:::gate
  D -- yes --> P["Job summary:<br/>prompt prepared"]:::done
  D -- no --> C["Cursor CLI -p<br/>model grok-4.7"]:::model
  C --> S["Job summary:<br/>failure summary"]:::done

  classDef src fill:#475569,color:#fff,stroke:#1e293b
  classDef check fill:#0ea5e9,color:#fff,stroke:#075985
  classDef read fill:#0078d4,color:#fff,stroke:#004578
  classDef gate fill:#ef4444,color:#fff,stroke:#991b1b
  classDef model fill:#7c3aed,color:#fff,stroke:#4c1d95
  classDef done fill:#22c55e,color:#111,stroke:#166534
```

## Files

| File | Purpose |
| --- | --- |
| `.github/workflows/cursor-failure-summary.yml` | Manual workflow. Permissions: `contents: read`, `actions: read`. `actions/checkout` pinned to a commit SHA. |
| `scripts/cursor-failure-summary.sh` | Collects logs, redacts, builds the prompt, calls the CLI, writes the summary. |
| `scripts/test-cursor-failure-summary.sh` | 14 offline tests with a fake `gh` and a fake CLI. |

## Behaviour

| Situation | Result |
| --- | --- |
| Run id is not numeric | Exit 2 with usage. |
| Run did not fail | Reports the conclusion and exits 0 without calling the model. |
| `dry_run` is true (default) | Prompt prepared, model not called. |
| `CURSOR_API_KEY` missing on a real run | Exit 1. The key is never printed. |
| Cursor CLI missing | Exit 1. The script looks for `cursor-agent`, `agent` or `grok`. |

Before logs are sent to the model, the script replaces subscription and tenant GUIDs, GitHub tokens, `key=`/`token=`/`secret=`/`password=` values, bearer tokens and email addresses with redaction markers.

## Run

### ClickOps
1. GitHub → **vijayraavi/guardianmesh-platform** → **Actions** → open the failed run and copy the run id from the URL (`/actions/runs/<run-id>`).
2. **Actions** → **Cursor failure summary** → **Run workflow**.
3. Enter the run id. Leave **dry run** checked to test without using model usage, or uncheck it to get the summary.
4. Open the finished run and read the **Summary** section.

### Bash
```bash
# Offline tests (no GitHub or Cursor calls)
bash scripts/test-cursor-failure-summary.sh

# Dry run locally (needs gh auth with read access to Actions)
DRY_RUN=true bash scripts/cursor-failure-summary.sh <run-id>

# Real summary locally: CURSOR_API_KEY must be exported in your shell, never echoed
bash scripts/cursor-failure-summary.sh <run-id>

# Start the workflow from the command line (dry run)
gh workflow run cursor-failure-summary.yml -f run_id=<run-id> -f dry_run=true
```

### PowerShell
```powershell
# The scripts are Bash; run them from Git Bash or WSL on Windows.
bash scripts/test-cursor-failure-summary.sh
$env:DRY_RUN = 'true'
bash scripts/cursor-failure-summary.sh <run-id>

gh workflow run cursor-failure-summary.yml -f run_id=<run-id> -f dry_run=true
```

## Important notes to remember

- The workflow is manual and defaults to a dry run, so merging it does not use any Cursor usage.
- `CURSOR_API_KEY` is read from the repository secret and is never printed or written to the summary.
- Logs are redacted before they are sent to the model, but review summaries before sharing them.
- The summary is advice only. It does not re-run jobs or change code.
- The model is `grok-4.7`, set with `CURSOR_MODEL`.

## Ideas and suggestions

- Trigger the summary automatically with `workflow_run` for selected workflows once the manual flow is trusted.
- Post the summary as a pull request comment when the failed run belongs to a pull request.
- Keep a short history of summaries as evidence for the chapter on agents that pick up tickets.
