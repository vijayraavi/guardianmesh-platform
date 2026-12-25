#!/usr/bin/env bash
# AB#909 - Assert-clean check after ephemeral teardown. Read-only.
#
# Verifies that no deployment stacks or resources remain in the ephemeral resource groups:
#   rg-guardianmesh-dev rg-guardianmesh-stg rg-guardianmesh-uat rg-guardianmesh-prod
# Passes (exit 0) when all of them are empty or do not exist.
# Fails (exit 1) and lists the leftovers otherwise.
# rg-guardianmesh-core is never inspected or changed; naming it explicitly is refused.
#
# Optional: RESOURCE_GROUPS="rg-guardianmesh-dev rg-guardianmesh-stg" checks a subset.
# Usage: scripts/assert-clean.sh
set -euo pipefail

ALLOWED_RGS=(rg-guardianmesh-dev rg-guardianmesh-stg rg-guardianmesh-uat rg-guardianmesh-prod)
BLOCKED_RG="rg-guardianmesh-core"
SUMMARY_FILE="${GITHUB_STEP_SUMMARY:-}"

read -r -a RGS <<< "${RESOURCE_GROUPS:-${ALLOWED_RGS[*]}}"

summary() {
  if [[ -n "$SUMMARY_FILE" ]]; then printf '%s\n' "$*" >> "$SUMMARY_FILE"; fi
}

is_allowed() {
  local rg="$1" a
  for a in "${ALLOWED_RGS[@]}"; do [[ "$rg" == "$a" ]] && return 0; done
  return 1
}

if (( ${#RGS[@]} == 0 )); then
  echo "No resource groups to check." >&2
  exit 1
fi

for rg in "${RGS[@]}"; do
  if [[ "$rg" == "$BLOCKED_RG" ]]; then
    echo "::error::Refusing to inspect protected resource group '$rg'." >&2
    exit 2
  fi
  if ! is_allowed "$rg"; then
    echo "::error::Refusing resource group '$rg': not in the ephemeral allowlist (${ALLOWED_RGS[*]})." >&2
    exit 2
  fi
done

LEFTOVERS=0
ERRORS=0
echo "Assert-clean started at $(date -u +%Y-%m-%dT%H:%M:%SZ) (read-only)"
echo "Protected and never inspected: $BLOCKED_RG"
summary "### Assert-clean after ephemeral teardown"
summary ""
summary "| Resource group | Stacks | Resources | Result |"
summary "| --- | --- | --- | --- |"

for rg in "${RGS[@]}"; do
  if ! exists="$(az group exists --name "$rg" -o tsv 2>/dev/null)"; then
    echo "[$rg] ERROR: could not check whether the resource group exists"
    summary "| $rg | ? | ? | error |"
    ERRORS=$((ERRORS + 1))
    continue
  fi
  if [[ "$exists" != "true" ]]; then
    echo "[$rg] clean (resource group does not exist)"
    summary "| $rg | 0 | 0 | clean (missing) |"
    continue
  fi

  if ! stacks="$(az stack group list --resource-group "$rg" --query "[].name" -o tsv 2>/dev/null | tr -d '\r')" ||
     ! resources="$(az resource list --resource-group "$rg" --query "[].join('|', [name, type])" -o tsv 2>/dev/null | tr -d '\r')"; then
    echo "[$rg] ERROR: could not list stacks or resources"
    summary "| $rg | ? | ? | error |"
    ERRORS=$((ERRORS + 1))
    continue
  fi

  nstacks=0; nres=0
  [[ -n "$stacks" ]] && nstacks="$(grep -c . <<< "$stacks")"
  [[ -n "$resources" ]] && nres="$(grep -c . <<< "$resources")"

  if (( nstacks == 0 && nres == 0 )); then
    echo "[$rg] clean"
    summary "| $rg | 0 | 0 | clean |"
    continue
  fi

  LEFTOVERS=$((LEFTOVERS + nstacks + nres))
  echo "[$rg] NOT CLEAN: stacks=$nstacks resources=$nres"
  while IFS= read -r s; do [[ -n "$s" ]] && echo "[$rg]   leftover stack: $s"; done <<< "$stacks"
  while IFS='|' read -r name type; do [[ -n "$name" ]] && echo "[$rg]   leftover resource: $name ($type)"; done <<< "$resources"
  summary "| $rg | $nstacks | $nres | **not clean** |"
done

summary ""
summary "Leftovers: $LEFTOVERS. Errors: $ERRORS. Protected and never inspected: \`$BLOCKED_RG\`."
echo "Assert-clean finished: leftovers=$LEFTOVERS errors=$ERRORS"

if (( ERRORS > 0 )); then
  echo "::error::Assert-clean could not check every resource group." >&2
  exit 1
fi
if (( LEFTOVERS > 0 )); then
  echo "::error::Assert-clean failed: $LEFTOVERS leftover stack(s)/resource(s) in ephemeral resource groups." >&2
  exit 1
fi
echo "Assert-clean passed: ephemeral resource groups are empty."
