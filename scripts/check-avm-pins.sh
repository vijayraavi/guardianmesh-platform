#!/usr/bin/env bash
# AB#906 - Check that every Azure Verified Module reference under infra/ uses an exact
# version that is listed in infra/avm-versions.txt. Read-only; no Azure login needed.
#
# Usage: scripts/check-avm-pins.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
PINS="infra/avm-versions.txt"

[[ -f "$PINS" ]] || { echo "Missing $PINS" >&2; exit 1; }

failed=0
count=0
while IFS= read -r ref; do
  [[ -z "$ref" ]] && continue
  count=$((count + 1))
  module="${ref%:*}"
  version="${ref##*:}"
  if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "NOT PINNED: $ref (version must be an exact x.y.z)"
    failed=1
    continue
  fi
  pinned="$(awk -v m="$module" '$1 == m { print $2 }' "$PINS")"
  if [[ -z "$pinned" ]]; then
    echo "NOT LISTED: $module is not in $PINS"
    failed=1
  elif [[ "$pinned" != "$version" ]]; then
    echo "MISMATCH: $module uses $version but $PINS pins $pinned"
    failed=1
  else
    echo "OK: $module $version"
  fi
done < <(grep -rhoE "br/public:avm/res/[A-Za-z0-9./-]+:[^'\"]+" infra --include='*.bicep' | sed 's#^br/public:##' | sort -u)

if (( count == 0 )); then
  echo "No AVM module references found under infra/."
fi

# Every pin in the list should still be used, so stale pins are noticed.
while read -r module version _; do
  [[ -z "$module" || "$module" == \#* ]] && continue
  if ! grep -rqF "br/public:${module}:${version}" infra --include='*.bicep'; then
    echo "UNUSED PIN: $module $version is listed in $PINS but not referenced"
    failed=1
  fi
done < "$PINS"

if (( failed )); then
  echo "AVM pin check: FAILED"
  exit 1
fi
echo "AVM pin check: all $count module reference(s) match $PINS"
