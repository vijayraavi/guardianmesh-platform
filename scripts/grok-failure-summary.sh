#!/usr/bin/env bash
# Grok Build (grok -p) summary of a failed GitHub Actions run (AB#959).
# Reads the failed-job logs of one workflow run, redacts likely secrets and IDs,
# and asks the Grok Build CLI in headless mode (grok -p, read-only sandbox,
# model from GROK_MODEL, default grok-4.7) for a short failure summary.
# When the grok CLI or its credentials are not available, or the model call
# fails, the script writes a deterministic offline summary built from the
# redacted error lines instead, so CI triage never fails for lack of a model.
# Read-only: it never re-runs, fixes, comments on or changes anything.
# Reference: https://docs.grok.com/build/
#
# Usage:
#   scripts/grok-failure-summary.sh <run-id>
#   scripts/grok-failure-summary.sh --log-file <path> [--name <label>]
#
# Environment:
#   REPO             owner/repo (default: $GITHUB_REPOSITORY or vijayraavi/guardianmesh-platform)
#   GROK_MODEL       model id (default: grok-4.7)
#   GROK_CLI         Grok Build CLI command (default: grok)
#   GROK_SANDBOX     sandbox profile passed as --sandbox (default: read-only)
#   XAI_API_KEY      API key for headless runs; never printed. A local 'grok login'
#                    session also works when GROK_AUTH_CACHED=true.
#   GROK_AUTH_CACHED true = allow calling grok without XAI_API_KEY (cached login)
#   GROK_OFFLINE     true = never call the model; write the offline summary
#   MAX_LOG_LINES    lines of log kept for the prompt (default: 400)
#   GH_BIN           gh command (default: gh)
#
# Exit codes: 0 summary written or run was not a failure; 1 could not read logs; 2 usage error.
set -euo pipefail

usage() {
  echo "Usage: $0 <run-id> | $0 --log-file <path> [--name <label>]" >&2
  exit 2
}

run_id=""
log_file=""
label=""
while (( $# > 0 )); do
  case "$1" in
    --log-file)
      [[ $# -ge 2 ]] || usage
      log_file="$2"; shift 2 ;;
    --name)
      [[ $# -ge 2 ]] || usage
      label="$2"; shift 2 ;;
    -h|--help)
      usage ;;
    *)
      if [[ -z "$run_id" && "$1" =~ ^[0-9]+$ ]]; then run_id="$1"; shift; else usage; fi ;;
  esac
done
if [[ -n "$run_id" && -n "$log_file" ]] || [[ -z "$run_id" && -z "$log_file" ]]; then
  usage
fi

repo="${REPO:-${GITHUB_REPOSITORY:-vijayraavi/guardianmesh-platform}}"
model="${GROK_MODEL:-grok-4.7}"
cli="${GROK_CLI:-grok}"
sandbox="${GROK_SANDBOX:-read-only}"
max_lines="${MAX_LOG_LINES:-400}"
gh_bin="${GH_BIN:-gh}"
offline="${GROK_OFFLINE:-false}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

redact() {
  sed -E \
    -e 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<redacted-guid>/g' \
    -e 's/(gh[pousr]_|github_pat_)[A-Za-z0-9_]{10,}/<redacted-token>/g' \
    -e 's/xai-[A-Za-z0-9_-]{10,}/<redacted-token>/g' \
    -e 's/(key|token|secret|password|pwd)(["'\'' ]*[:=]["'\'' ]*)[^ "'\''&;]+/\1\2<redacted>/gI' \
    -e 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<redacted-email>/g' \
    -e 's#Bearer [A-Za-z0-9._~+/=-]{8,}#Bearer <redacted>#g'
}

if [[ -n "$log_file" ]]; then
  if [[ ! -r "$log_file" ]]; then
    echo "Could not read log file." >&2
    exit 1
  fi
  subject="${label:-$(basename "$log_file")}"
  {
    echo "source: local log file"
    echo "label: $subject"
  } > "$work/meta.txt"
  redact < "$log_file" | tail -n "$max_lines" > "$work/logs.txt"
else
  subject="run $run_id in $repo"
  "$gh_bin" run view "$run_id" --repo "$repo" --json name,conclusion,headBranch,event \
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
fi

{
  echo "You are helping a DevOps engineer understand a failed CI run in GuardianMesh."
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

# Write the summary to stdout and, when set, append it to the job summary.
emit() {
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then tee -a "$GITHUB_STEP_SUMMARY"; else cat; fi
}

# Deterministic offline summary: counts and the first error-like lines, already redacted.
offline_summary() {
  local reason="$1"
  local total errors
  total="$(wc -l < "$work/logs.txt" | tr -d ' ')"
  grep -nEi 'error|fail|fatal|panic|traceback|exception|denied|timed out|exit code [1-9]' "$work/logs.txt" \
    | head -n 15 > "$work/errors.txt" || true
  errors="$(wc -l < "$work/errors.txt" | tr -d ' ')"
  {
    echo "## Grok Build failure summary (offline fallback, AB#959)"
    echo
    echo "Subject: $subject. The model was not used: $reason."
    echo
    echo "- Log lines analysed (redacted): $total"
    echo "- Error-like lines found: $errors (showing up to 15)"
    echo
    echo "### Evidence"
    echo
    echo '```'
    if [[ "$errors" -gt 0 ]]; then
      cat "$work/errors.txt"
    else
      echo "(no error-like lines matched; inspect the full failed-step log)"
    fi
    echo '```'
    echo
    echo "### Suggested next checks"
    echo
    echo "1. Re-run the failing command locally and read the first error line above."
    echo "2. To get a model summary, install the Grok Build CLI (grok), set XAI_API_KEY, and run this script again."
    echo
    echo "Read-only: nothing was re-run or changed."
  } | emit
}

reason=""
if [[ "$offline" == "true" ]]; then
  reason="GROK_OFFLINE=true"
elif ! command -v "$cli" > /dev/null 2>&1; then
  reason="Grok Build CLI '$cli' is not installed"
elif [[ -z "${XAI_API_KEY:-}" && "${GROK_AUTH_CACHED:-false}" != "true" ]]; then
  reason="XAI_API_KEY is not set"
fi

if [[ -n "$reason" ]]; then
  offline_summary "$reason"
  echo "Offline summary written for $subject ($reason)."
  exit 0
fi

# Headless print mode in a read-only sandbox. Output is the answer only.
if ! "$cli" --no-auto-update -p "$(cat "$work/prompt.txt")" --model "$model" \
    --sandbox "$sandbox" --output-format plain > "$work/answer.txt" 2> "$work/cli.err"; then
  redact < "$work/cli.err" > "$work/cli.redacted" || true
  offline_summary "the Grok Build CLI call failed"
  echo "Grok Build CLI failed; offline summary written for $subject." >&2
  exit 0
fi

{
  echo "## Grok Build failure summary (AB#959)"
  echo
  echo "Subject: $subject, summarised with \`$model\` via \`grok -p\` (sandbox: \`$sandbox\`). Read-only: nothing was re-run or changed."
  echo
  redact < "$work/answer.txt"
} | emit
echo "Summary written for $subject."
