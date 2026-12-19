#!/usr/bin/env bash
# AB#900 - Bicep PR validation helper.
#   scripts/bicep-validate.sh lint     build + lint every infra/**/*.bicep and build every *.bicepparam
#   scripts/bicep-validate.sh what-if  read-only what-if for infra/core and infra/envs/<env>
# Writes Markdown summaries to bicep-lint-summary.md and bicep-whatif-summary.md.
# Never creates or changes Azure resources.
set -euo pipefail

MODE="${1:-lint}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
BT=$'\x60'

redact() {
  sed -E 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<redacted>/g'
}

lint() {
  local failed=0 out="bicep-lint-summary.md"
  : > "$out"
  mapfile -t files < <(git ls-files 'infra/*.bicep' 'infra/**/*.bicep' | sort -u)
  mapfile -t pfiles < <(git ls-files 'infra/*.bicepparam' 'infra/**/*.bicepparam' | sort -u)
  if (( ${#files[@]} == 0 && ${#pfiles[@]} == 0 )); then
    echo "No Bicep files found under infra/." | tee -a "$out"
    return 0
  fi
  az bicep install > /dev/null 2>&1 || true
  local f p status log lintlog
  for f in "${files[@]}"; do
    status="passed"
    if ! log=$(az bicep build --file "$f" --stdout 2>&1 >/dev/null); then status="BUILD FAILED"; failed=1; fi
    az bicep restore --file "$f" > /dev/null 2>&1 || true  # AB#906: module metadata for use-recent-module-versions
    if ! lintlog=$(az bicep lint --file "$f" 2>&1); then status="LINT FAILED"; failed=1
    elif grep -qiE '(^|[[:space:]])Warning[[:space:]]*:' <<< "$lintlog"; then status="LINT WARNING"; failed=1
    fi
    printf -- '- %s%s%s: %s\n' "$BT" "$f" "$BT" "$status" >> "$out"
    if [[ "$status" != "passed" ]]; then printf '%s\n%s\n' "$log" "$lintlog" | redact | sed 's/^/    /' >> "$out"; fi
  done
  for p in "${pfiles[@]}"; do
    status="passed"
    if ! log=$(az bicep build-params --file "$p" --stdout 2>&1 >/dev/null); then status="BUILD FAILED"; failed=1; fi
    printf -- '- %s%s%s: %s\n' "$BT" "$p" "$BT" "$status" >> "$out"
    if [[ "$status" != "passed" ]]; then printf '%s\n' "$log" | redact | sed 's/^/    /' >> "$out"; fi
  done
  cat "$out"
  return $failed
}

whatif_one() {
  local label="$1" rg="$2" template="$3" paramfile="$4" out="$5" log
  local args=(--resource-group "$rg" --template-file "$template")
  [[ -n "$paramfile" ]] && args+=(--parameters "$paramfile")
  if log=$(az deployment group what-if "${args[@]}" 2>&1); then
    {
      printf '**%s** -> %s%s%s: success\n' "$label" "$BT" "$rg" "$BT" >> "$out"
      echo ''
      echo '```'
      printf '%s\n' "$log" | redact | grep -E '^[[:space:]]*[+~*=x!-] |^Resource changes|^Scope:' | grep -vE '^[[:space:]]+[+~*=x-] [a-zA-Z.]+.*:' || true
      echo '```'
      echo ''
    } >> "$out"
    return 0
  fi
  {
    printf '**%s** -> %s%s%s: FAILED\n' "$label" "$BT" "$rg" "$BT" >> "$out"
    echo ''
    echo '```'
    printf '%s\n' "$log" | redact | tail -n 30
    echo '```'
    echo ''
  } >> "$out"
  return 1
}

whatif() {
  local failed=0 out="bicep-whatif-summary.md" ran=0 env p
  : > "$out"
  if [[ -f infra/core/main.bicep ]]; then
    ran=1
    p=""
    [[ -f infra/core/core.bicepparam ]] && p="infra/core/core.bicepparam"
    whatif_one "Persistent Core" "rg-guardianmesh-core" "infra/core/main.bicep" "$p" "$out" || failed=1
  fi
  for env in dev stg uat prod; do
    if [[ -f "infra/envs/$env/main.bicep" ]]; then
      ran=1
      p=""
      [[ -f "infra/envs/$env/$env.bicepparam" ]] && p="infra/envs/$env/$env.bicepparam"
      whatif_one "Ephemeral $env" "rg-guardianmesh-$env" "infra/envs/$env/main.bicep" "$p" "$out" || failed=1
    fi
  done
  if (( ran == 0 )); then
    echo "No entry templates found (infra/core/main.bicep or infra/envs/<env>/main.bicep)." >> "$out"
  fi
  cat "$out"
  return $failed
}

case "$MODE" in
  lint) lint ;;
  what-if) whatif ;;
  *) echo "Usage: $0 [lint|what-if]" >&2; exit 1 ;;
esac
