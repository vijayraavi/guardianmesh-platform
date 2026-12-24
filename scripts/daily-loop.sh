#!/usr/bin/env bash
# AB#908 - Daily ephemeral loop for the dev stack: deploy, smoke, evidence, teardown.
#
# Phases (one per call):
#   plan      read-only stack what-if for stack-guardianmesh-dev (default phase)
#   deploy    create/update the dev stack            (needs ALLOW_DEPLOY=yes and CONFIRM_LOOP=run-daily-loop)
#   smoke     read-only check that the AKS cluster is Succeeded/Running
#   evidence  write a redacted Markdown summary of the stack, cluster and resources
#   teardown  delete the dev stack with deleteAll    (needs ALLOW_DEPLOY=yes and CONFIRM_LOOP=run-daily-loop)
#
# Safety:
#   - DRY_RUN defaults to true. In dry-run, deploy and teardown only print what they would do.
#   - Real deploy/teardown also need ALLOW_DEPLOY=yes, which stays unset until Vijay approves
#     billable resources.
#   - Only rg-guardianmesh-dev is used. rg-guardianmesh-core is refused.
#
# Usage: scripts/daily-loop.sh [plan|deploy|smoke|evidence|teardown]
set -euo pipefail

PHASE="${1:-plan}"
DRY_RUN="${DRY_RUN:-true}"
ALLOW_DEPLOY="${ALLOW_DEPLOY:-no}"
CONFIRM_LOOP="${CONFIRM_LOOP:-}"
RESOURCE_GROUP="${RESOURCE_GROUP:-rg-guardianmesh-dev}"
STACK_NAME="${STACK_NAME:-stack-guardianmesh-dev}"
AKS_NAME="${AKS_NAME:-aks-guardianmesh-dev}"
EVIDENCE_DIR="${EVIDENCE_DIR:-${RUNNER_TEMP:-/tmp}/guardianmesh-daily-loop-evidence}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEMPLATE="${ROOT}/infra/envs/dev/main.bicep"
PARAMS="${ROOT}/infra/envs/dev/dev.bicepparam"
SUMMARY_FILE="${GITHUB_STEP_SUMMARY:-}"

ALLOWED_RG="rg-guardianmesh-dev"
AOU="deleteAll"
DENY="none"

redact() {
  sed -E 's/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}/<redacted>/g'
}

summary() {
  if [[ -n "$SUMMARY_FILE" ]]; then printf '%s\n' "$*" | redact >> "$SUMMARY_FILE"; fi
}

if [[ "$RESOURCE_GROUP" != "$ALLOWED_RG" ]]; then
  echo "::error::Refusing resource group '$RESOURCE_GROUP': the daily loop only uses $ALLOWED_RG." >&2
  exit 1
fi
if [[ "$DRY_RUN" != "true" && "$DRY_RUN" != "false" ]]; then
  echo "DRY_RUN must be 'true' or 'false' (got '$DRY_RUN')." >&2
  exit 1
fi

changes_azure() {
  # True only when every gate is open.
  [[ "$DRY_RUN" == "false" && "$ALLOW_DEPLOY" == "yes" && "$CONFIRM_LOOP" == "run-daily-loop" ]]
}

require_gates_for_change() {
  local action="$1"
  if [[ "$DRY_RUN" == "true" ]]; then
    echo "DRY RUN: would ${action} ${STACK_NAME} in ${RESOURCE_GROUP}. Nothing changed."
    return 1
  fi
  if ! changes_azure; then
    echo "::error::Refusing to ${action}: DRY_RUN=false needs ALLOW_DEPLOY=yes (after Vijay approves billable resources) and CONFIRM_LOOP=run-daily-loop. Nothing changed." >&2
    exit 2
  fi
  return 0
}

expiry_utc() {
  date -u -d "+${TTL_HOURS:-4} hours" +%Y-%m-%dT%H:%M:%SZ
}

case "$PHASE" in
  plan)
    for f in "$TEMPLATE" "$PARAMS"; do [[ -f "$f" ]] || { echo "Missing $f" >&2; exit 1; }; done
    echo "Daily loop plan: read-only stack what-if for ${STACK_NAME} in ${RESOURCE_GROUP}"
    SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
    WI_NAME="wi-${STACK_NAME}-$(date -u +%Y%m%d%H%M%S)"
    az stack-whatif group create \
      --name "$WI_NAME" \
      --resource-group "$RESOURCE_GROUP" \
      --stack-id "/subscriptions/${SUBSCRIPTION_ID}/resourceGroups/${RESOURCE_GROUP}/providers/Microsoft.Resources/deploymentStacks/${STACK_NAME}" \
      --template-file "$TEMPLATE" \
      --parameters "$PARAMS" \
      --action-on-unmanage "$AOU" \
      --deny-settings-mode "$DENY" \
      --retention-interval P1D | redact
    # Stored what-if results are temporary; remove ours after printing.
    az stack-whatif group delete --name "$WI_NAME" --resource-group "$RESOURCE_GROUP" --yes > /dev/null 2>&1 || true
    summary "### Daily loop - DRY RUN plan"
    summary "Read-only stack what-if for \`${STACK_NAME}\` in \`${RESOURCE_GROUP}\`. Nothing was deployed."
    ;;
  deploy)
    if require_gates_for_change "deploy"; then
      az stack group create \
        --name "$STACK_NAME" \
        --resource-group "$RESOURCE_GROUP" \
        --template-file "$TEMPLATE" \
        --parameters "$PARAMS" \
        --action-on-unmanage "$AOU" \
        --deny-settings-mode "$DENY" \
        --tags project=GuardianMesh environment=dev managedBy=bicep lifecycle=ephemeral ttlHours=4 "expiresAtUtc=$(expiry_utc)" \
        --yes | redact
    fi
    ;;
  smoke)
    if [[ "$DRY_RUN" == "true" ]]; then
      echo "DRY RUN: smoke check skipped (nothing deployed)."
      summary "Smoke check: skipped (dry run)."
      exit 0
    fi
    state="$(az aks show --resource-group "$RESOURCE_GROUP" --name "$AKS_NAME" --query "join('|', [provisioningState, powerState.code || ''])" -o tsv | tr -d '\r')"
    echo "Smoke check ${AKS_NAME}: ${state}"
    summary "Smoke check \`${AKS_NAME}\`: \`${state}\`"
    [[ "$state" == Succeeded* ]] || { echo "::error::Smoke check failed for ${AKS_NAME}" >&2; exit 1; }
    ;;
  evidence)
    mkdir -p "$EVIDENCE_DIR"
    out="${EVIDENCE_DIR}/daily-loop-$(date -u +%Y%m%dT%H%M%SZ).md"
    {
      echo "# Daily loop evidence"
      echo
      echo "- Collected (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
      echo "- Mode: $([[ "$DRY_RUN" == "true" ]] && echo 'DRY RUN' || echo 'RUN')"
      echo "- Resource group: ${RESOURCE_GROUP}"
      echo
      echo "## Deployment stacks"
      echo '```'
      az stack group list --resource-group "$RESOURCE_GROUP" --query "[].{name: name, state: provisioningState, resources: length(resources)}" -o table 2>&1 || true
      echo '```'
      echo
      echo "## Resources"
      echo '```'
      az resource list --resource-group "$RESOURCE_GROUP" --query "[].{name: name, type: type, lifecycle: tags.lifecycle, expiresAtUtc: tags.expiresAtUtc}" -o table 2>&1 || true
      echo '```'
    } | redact > "$out"
    echo "Evidence written to ${out}"
    cat "$out"
    summary "Evidence written to \`${out}\`."
    ;;
  teardown)
    if require_gates_for_change "tear down"; then
      if az stack group show --name "$STACK_NAME" --resource-group "$RESOURCE_GROUP" > /dev/null 2>&1; then
        az stack group delete --name "$STACK_NAME" --resource-group "$RESOURCE_GROUP" --action-on-unmanage "$AOU" --yes
        echo "Deleted ${STACK_NAME} with ${AOU}."
      else
        echo "${STACK_NAME} not found in ${RESOURCE_GROUP}; nothing to tear down."
      fi
    fi
    ;;
  *)
    echo "Unknown phase '$PHASE'. Use plan, deploy, smoke, evidence or teardown." >&2
    exit 1
    ;;
esac
