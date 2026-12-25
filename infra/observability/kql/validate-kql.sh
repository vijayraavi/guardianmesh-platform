#!/usr/bin/env bash
# Offline validator for the GuardianMesh KQL query pack (AB#940).
# Checks every *.kql file in the given directory (default: this script's directory):
#   1. header comments "// name:", "// category:", "// description:" and "// tables:" are present;
#   2. category is one of traces, agents, aks, resiliency;
#   3. every table listed in "// tables:" is referenced in the query body;
#   4. parentheses, square brackets and double quotes are balanced (strings and // comments ignored);
#   5. the query ends with a pipe or statement and contains no management commands (".drop", ".set" and similar);
#   6. no secrets, keys, subscription IDs or GUIDs appear in the file;
#   7. no legacy product names (classic Azure Cache for Redis, classic CDN).
# Read-only and offline: it never connects to Azure Monitor or Log Analytics.
# Usage: bash infra/observability/kql/validate-kql.sh [directory]
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dir="${1:-$here}"
if [[ ! -d "$dir" ]]; then
  echo "KQL directory not found: $dir" >&2
  exit 2
fi

shopt -s nullglob
files=("$dir"/*.kql)
if (( ${#files[@]} == 0 )); then
  echo "No .kql files found in $dir." >&2
  exit 1
fi

problems=0
report() {
  echo "PROBLEM: $1: $2"
  problems=$((problems + 1))
}

balance_check() {
  # Prints "ok" or the reason the delimiters are unbalanced.
  awk '
    {
      line = $0
      sub(/\/\/.*/, "", line)
      for (i = 1; i <= length(line); i++) {
        c = substr(line, i, 1)
        if (inq) { if (c == "\\") { i++; continue } if (c == "\"") inq = 0; continue }
        if (c == "\"") { inq = 1; continue }
        if (c == "(") p++
        else if (c == ")") { p--; if (p < 0) { print "unmatched )"; exit } }
        else if (c == "[") b++
        else if (c == "]") { b--; if (b < 0) { print "unmatched ]"; exit } }
      }
      if (inq) { print "unterminated string"; exit }
    }
    END { if (p > 0) print "unclosed ("; else if (b > 0) print "unclosed ["; else if (p == 0 && b == 0) print "ok" }
  ' "$1"
}

for f in "${files[@]}"; do
  name="$(basename "$f")"
  for h in name category description tables; do
    grep -qE "^// ${h}: .+" "$f" || report "$name" "missing header '// ${h}:'"
  done

  category="$(sed -nE 's#^// category:[[:space:]]*(.+)#\1#p' "$f" | head -n1 | tr -d '\r' | sed 's/[[:space:]]*$//')"
  case "$category" in
    traces|agents|aks|resiliency) ;;
    *) report "$name" "unknown category '${category}'" ;;
  esac

  body="$(grep -vE '^[[:space:]]*//' "$f" || true)"
  if [[ -z "${body//[[:space:]]/}" ]]; then
    report "$name" "query body is empty"
  fi

  tables="$(sed -nE 's#^// tables:[[:space:]]*(.+)#\1#p' "$f" | head -n1 | tr -d '\r')"
  IFS=',' read -r -a table_list <<< "$tables"
  for t in "${table_list[@]}"; do
    t="$(echo "$t" | xargs)"
    [[ -z "$t" ]] && continue
    if ! grep -qE "(^|[^A-Za-z0-9_])${t}([^A-Za-z0-9_]|$)" <<< "$body"; then
      report "$name" "declared table '${t}' is not referenced in the query"
    fi
  done

  bal="$(balance_check "$f")"
  [[ "$bal" == "ok" ]] || report "$name" "delimiters: $bal"

  last="$(grep -vE '^[[:space:]]*(//.*)?$' "$f" | tail -n1 | sed 's/[[:space:]]*$//')"
  if [[ -z "$last" ]]; then
    report "$name" "no final query line"
  fi

  if grep -qE '^[[:space:]]*\.(drop|set|create|alter|delete|purge)\b' <<< "$body"; then
    report "$name" "management command found; queries must be read-only"
  fi

  if grep -qiE '(password|secret|accountkey|instrumentationkey|sharedaccesskey)[[:space:]]*[=:]' "$f"; then
    report "$name" "possible secret assignment"
  fi
  if grep -qE '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}' "$f"; then
    report "$name" "GUID found; do not commit IDs"
  fi
  if grep -qiE 'azure cache for redis|classic cdn' "$f"; then
    report "$name" "legacy product name"
  fi
done

if (( problems > 0 )); then
  echo "KQL validation failed: ${#files[@]} files, $problems problems."
  exit 1
fi
echo "KQL validation passed: ${#files[@]} files, 0 problems."
