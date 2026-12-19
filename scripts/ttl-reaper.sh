#!/usr/bin/env bash
# AB#903 - 4-hour TTL reaper for GuardianMesh ephemeral environments.
#
# Finds deployment stacks and resources whose TTL has expired (expiresAtUtc tag in the past,
# or missing expiresAtUtc but older than ttlHours) in ONLY these resource groups:
#   rg-guardianmesh-dev rg-guardianmesh-stg rg-guardianmesh-uat rg-guardianmesh-prod
#
# Safety:
#   - DRY_RUN defaults to true: candidates are listed, nothing is deleted.
#   - Deleting requires DRY_RUN=false AND REAPER_CONFIRM=delete-expired.
#   - rg-guardianmesh-core is hard-blocked. Any resource group outside the allowlist is refused.
#   - Resources tagged lifecycle=persistent are never deleted.
#   - Stacks are deleted first (deleteAll); resources still present afterwards are re-checked.
#
# Usage: DRY_RUN=true scripts/ttl-reaper.sh
set -euo pipefail

DRY_RUN="${DRY_RUN:-true}"
REAPER_CONFIRM="${REAPER_CONFIRM:-}"
DEFAULT_TTL_HOURS="${DEFAULT_TTL_HOURS:-4}"
SUMMARY_FILE="${GITHUB_STEP_SUMMARY:-}"

ALLOWED_RGS=(rg-guardianmesh-dev rg-guardianmesh-stg rg-guardianmesh-uat rg-guardianmesh-prod)
BLOCKED_RGS=(rg-guardianmesh-core)

NOW_EPOCH="$(date -u +%s)"
CANDIDATES=0
DELETED=0
ERRORS=0

log() { printf '%s\n' "$*"; }
summary() {
  if [[ -n "$SUMMARY_FILE" ]]; then printf '%s\n' "$*" >> "$SUMMARY_FILE"; fi
}

is_blocked() {
  local rg="$1" b
  for b in "${BLOCKED_RGS[@]}"; do [[ "$rg" == "$b" ]] && return 0; done
  return 1
}

assert_allowed_rg() {
  local rg="$1" a
  if is_blocked "$rg"; then
    echo "::error::Refusing to touch protected resource group '$rg'." >&2
    return 1
  fi
  for a in "${ALLOWED_RGS[@]}"; do [[ "$rg" == "$a" ]] && return 0; done
  echo "::error::Refusing resource group '$rg': not in the ephemeral allowlist." >&2
  return 1
}

# Prints "expired <reason>" or "keep <reason>".
# $1 lifecycle, $2 expiresAtUtc, $3 ttlHours, $4 created epoch (may be empty)
ttl_state() {
  local lifecycle="$1" expires="$2" ttl="$3" created="$4" exp_epoch
  if [[ "$lifecycle" == "persistent" ]]; then echo "keep lifecycle=persistent"; return; fi
  if [[ "$lifecycle" != "ephemeral" && "$lifecycle" != "ephemeral-4h" ]]; then
    echo "keep lifecycle='${lifecycle:-none}'"; return
  fi
  if [[ -n "$expires" ]]; then
    if ! exp_epoch="$(date -u -d "$expires" +%s 2>/dev/null)"; then
      echo "keep unparseable expiresAtUtc='${expires}'"; return
    fi
    if (( exp_epoch <= NOW_EPOCH )); then echo "expired expiresAtUtc=${expires}"; else echo "keep expiresAtUtc=${expires}"; fi
    return
  fi
  [[ "$ttl" =~ ^[0-9]+$ ]] || ttl="$DEFAULT_TTL_HOURS"
  if [[ -z "$created" ]]; then echo "keep no expiresAtUtc and no creation time"; return; fi
  if (( created + ttl * 3600 <= NOW_EPOCH )); then echo "expired older than ${ttl}h (no expiresAtUtc)"; else echo "keep younger than ${ttl}h"; fi
}

iso_to_epoch() {
  if [[ -n "$1" && "$1" != "null" ]]; then date -u -d "$1" +%s 2>/dev/null || true; fi
}

delete_allowed() {
  [[ "$DRY_RUN" == "false" && "$REAPER_CONFIRM" == "delete-expired" ]]
}

if [[ "$DRY_RUN" != "true" && "$DRY_RUN" != "false" ]]; then
  echo "DRY_RUN must be 'true' or 'false' (got '$DRY_RUN')." >&2; exit 1
fi
if [[ "$DRY_RUN" == "false" ]] && ! delete_allowed; then
  echo "::error::DRY_RUN=false requires REAPER_CONFIRM=delete-expired. Nothing was deleted." >&2
  exit 2
fi

MODE_LABEL="DRY RUN (no deletions)"
delete_allowed && MODE_LABEL="DELETE MODE"
log "TTL reaper started at $(date -u +%Y-%m-%dT%H:%M:%SZ) - mode: $MODE_LABEL"
log "Allowlist: ${ALLOWED_RGS[*]} | Hard block: ${BLOCKED_RGS[*]}"
summary "### TTL reaper - $MODE_LABEL"
summary ""

for rg in "${BLOCKED_RGS[@]}"; do
  log "SKIP protected resource group: $rg (hard block, never inspected for deletion)"
done

for rg in "${ALLOWED_RGS[@]}"; do
  assert_allowed_rg "$rg"
  if ! az group show --name "$rg" --query name -o tsv > /dev/null 2>&1; then
    log "[$rg] not found or no access - skipped"
    continue
  fi
  log "[$rg] scanning deployment stacks"
  while IFS='|' read -r name lifecycle expires ttl created; do
    [[ -z "$name" ]] && continue
    state="$(ttl_state "$lifecycle" "$expires" "$ttl" "$(iso_to_epoch "$created")")"
    if [[ "$state" == expired* ]]; then
      CANDIDATES=$((CANDIDATES + 1))
      if delete_allowed; then
        assert_allowed_rg "$rg"
        log "[$rg] DELETE stack $name (${state#expired })"
        if az stack group delete --name "$name" --resource-group "$rg" --action-on-unmanage deleteAll --yes; then
          DELETED=$((DELETED + 1))
        else
          ERRORS=$((ERRORS + 1)); echo "::error::Failed to delete stack $name in $rg" >&2
        fi
      else
        log "[$rg] WOULD DELETE stack $name (${state#expired })"
      fi
    else
      log "[$rg] keep stack $name (${state#keep })"
    fi
  done < <(az stack group list --resource-group "$rg" \
      --query "[].join('|', [name, tags.lifecycle || '', tags.expiresAtUtc || '', tags.ttlHours || '', systemData.createdAt || ''])" -o tsv | tr -d '\r')

  log "[$rg] scanning resources"
  while IFS='|' read -r id _type lifecycle expires ttl created; do
    [[ -z "$id" ]] && continue
    state="$(ttl_state "$lifecycle" "$expires" "$ttl" "$(iso_to_epoch "$created")")"
    short="${id##*/providers/}"
    if [[ "$state" == expired* ]]; then
      CANDIDATES=$((CANDIDATES + 1))
      if delete_allowed; then
        assert_allowed_rg "$rg"
        log "[$rg] DELETE resource $short (${state#expired })"
        if az resource delete --ids "$id"; then
          DELETED=$((DELETED + 1))
        else
          ERRORS=$((ERRORS + 1)); echo "::error::Failed to delete $short in $rg" >&2
        fi
      else
        log "[$rg] WOULD DELETE resource $short (${state#expired })"
      fi
    else
      log "[$rg] keep resource $short (${state#keep })"
    fi
  done < <(az resource list --resource-group "$rg" \
      --query "[?type != 'Microsoft.Resources/deploymentStacks'].join('|', [id, type, tags.lifecycle || '', tags.expiresAtUtc || '', tags.ttlHours || '', createdTime || ''])" -o tsv | tr -d '\r')
done

log "TTL reaper finished: candidates=$CANDIDATES deleted=$DELETED errors=$ERRORS mode: $MODE_LABEL"
summary "| Candidates | Deleted | Errors |"
summary "| --- | --- | --- |"
summary "| $CANDIDATES | $DELETED | $ERRORS |"
summary ""
summary "Protected and never touched: \`rg-guardianmesh-core\`. Only allowlisted ephemeral resource groups are scanned."
(( ERRORS == 0 ))
