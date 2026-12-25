#!/usr/bin/env bash
# Cursor CLI summary of a failed GitHub Actions run (AB#921).
# Reads the failed-job logs of one workflow run, redacts likely secrets and IDs,
# and asks the Cursor CLI (headless, model grok-4.7) for a short failure summary.
# The summary is written to the job summary (GITHUB_STEP_SUMMARY) or stdout.
# Read-only: it never re-runs, fixes, comments on or changes anything.
#
# Usage: scripts/cursor-failure-summary.sh <run-id>
# Environment:
#   REPO             owner/repo (default: $GITHUB_REPOSITORY or vijayraavi/guardianmesh-platform)
#   CURSOR_API_KEY   Cursor API key (required unless DRY_RUN=true); never printed
#   CURSOR_MODEL     model id (default: grok-4.7)
#   CURSOR_CLI       CLI command (default: cursor-agent, agent or grok, whichever is installed)
#   DRY_RUN          true = collect and redact logs, write the prompt, do not call the model (default: false)
#   MAX_LOG_LINES    lines of log kept for the prompt (default: 400)
#   GH_BIN           gh command (default: gh)
set -euo pipefail

run_id="${1:-}"
if [[ ! "$run_id" =~ ^[0-9]+$ ]]; then
  echo "Usage: $0 <run-id>  (numeric GitHub Actions run id)" >&2
  exit 2
fi

repo="${REPO:-${GITHUB_REPOSITORY:-vijayraavi/guardianmesh-platform}}"
model="${CURSOR_MODEL:-grok-4.7}"
dry_run="${DRY_RUN:-false}"
max_lines="${MAX_LOG_LINES:-400}"
gh_bin="${GH_BIN:-gh}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

redact() {
  sed -E \
    -e 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<redacted-guid>/g' \
    -e 's/(gh[pousr]_|github_pat_)[A-Za-z0-9_]{10,}/<redacted-token>/g' \
    -e 's/(key|token|secret|password|pwd)(["'\'' ]*[:=]["'\'' ]*)[^ "'\''&;]+/\1\2<redacted>/gI' \
    -e 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<redacted-email>/g' \
    -e 's#Bearer [A-Za-z0-9._~+/=-]{8,}#Bearer <redacted>#g'
}

# Run metadata (read-only).
"$gh_bin" run view "$run_id" --repo "$repo" --json name,conclusion,headBranch,event,url \
  --jq '"workflow: \(.name)\nconclusion: \(.conclusion)\nbranch: \(.headBranch)\nevent: \(.event)"' \
  > "$work/meta.txt" 2> "$work/meta.err" || {
  echo "Could not read run $run_id in $repo." >&2
  redact < "$work/meta.err" >&2
  exit 1
}

conclusion="$(sed -n 's/^conclusion: //p' "$work/meta.txt")"
if [[ "$conclusion" != "failure" && "$conclusion" != "timed_out" && "$conclusion" != "startup_failure" ]]; then
  echo "Run $run_id concluded '$conclusion', not a failure. Nothing to summarise."
  exit 0
fi

"$gh_bin" run view "$run_id" --repo "$repo" --log-failed > "$work/logs.raw" 2> "$work/logs.err" || {
  echo "Could not download failed logs for run $run_id." >&2
  redact < "$work/logs.err" >&2
  exit 1
}

redact < "$work/logs.raw" | tail -n "$max_lines" > "$work/logs.txt"

{
  echo "You are helping a DevOps engineer understand a failed GitHub Actions run."
  echo "Do not modify files or run commands. Reply in Markdown with these sections:"
  echo "1. What failed (one or two sentences)"
  echo "2. Most likely cause"
  echo "3. Evidence (short log excerpts)"
  echo "4. Suggested next checks"
  echo "Keep it under 250 words. Do not include secrets, IDs or email addresses."
  echo
  echo "Run metadata:"
  cat "$work/meta.txt"
  echo
  echo "Failed-step logs (redacted, last $max_lines lines):"
  echo '```'
  cat "$work/logs.txt"
  echo '```'
} > "$work/prompt.txt"

summary_out="${GITHUB_STEP_SUMMARY:-/dev/stdout}"

if [[ "$dry_run" == "true" ]]; then
  {
    echo "## Cursor failure summary (dry run, AB#921)"
    echo
    echo "Run $run_id in $repo. Model that would be used: \`$model\`. The model was not called."
    echo
    echo "Prompt prepared: $(wc -l < "$work/prompt.txt") lines, logs kept: $(wc -l < "$work/logs.txt") lines (redacted)."
  } >> "$summary_out"
  echo "Dry run: prompt prepared for run $run_id; model not called."
  exit 0
fi

if [[ -z "${CURSOR_API_KEY:-}" ]]; then
  echo "CURSOR_API_KEY is not set. Add it as a repository secret, or use DRY_RUN=true." >&2
  exit 1
fi

cli="${CURSOR_CLI:-}"
if [[ -z "$cli" ]]; then
  for c in cursor-agent agent grok; do
    if command -v "$c" > /dev/null 2>&1; then cli="$c"; break; fi
  done
fi
if [[ -z "$cli" ]] || ! command -v "$cli" > /dev/null 2>&1; then
  echo "Cursor CLI not found (looked for cursor-agent, agent, grok)." >&2
  exit 1
fi

# Headless print mode. The prompt goes on stdin-free argv; output is the answer only.
if ! "$cli" -p "$(cat "$work/prompt.txt")" --model "$model" --output-format text > "$work/answer.txt" 2> "$work/cli.err"; then
  echo "Cursor CLI failed." >&2
  redact < "$work/cli.err" >&2
  exit 1
fi

{
  echo "## Cursor failure summary (AB#921)"
  echo
  echo "Run $run_id in $repo, summarised with \`$model\`. Read-only: nothing was re-run or changed."
  echo
  redact < "$work/answer.txt"
} >> "$summary_out"
echo "Summary written for run $run_id."
