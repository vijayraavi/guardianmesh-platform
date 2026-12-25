#!/usr/bin/env bash
# AB#902 - Ephemeral dev/stg deployment stack helper (AB#907 adds stg).
# ENV=dev (default) targets stack-guardianmesh-dev in rg-guardianmesh-dev.
# ENV=stg targets stack-guardianmesh-stg in rg-guardianmesh-stg with infra/envs/stg/stg.bicepparam.
# Default action is the read-only stack what-if. Deploy and teardown change Azure and
# require CONFIRM_DEPLOY=yes / CONFIRM_TEARDOWN=yes (only after Vijay approves).
#
# Usage: scripts/dev-stack.sh [what-if|validate|deploy|show|teardown]
set -euo pipefail

ACTION="${1:-what-if}"
ENV="${ENV:-dev}"
case "$ENV" in
  dev|stg) ;;
  *) echo "ENV must be dev or stg (got '$ENV')." >&2; exit 1 ;;
esac
RESOURCE_GROUP="${RESOURCE_GROUP:-rg-guardianmesh-${ENV}}"
STACK_NAME="${STACK_NAME:-stack-guardianmesh-${ENV}}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEMPLATE="${ROOT}/infra/envs/dev/main.bicep"
PARAMS="${ROOT}/infra/envs/${ENV}/${ENV}.bicepparam"

# Ephemeral: deleting the stack deletes every resource it manages.
AOU="deleteAll"
DENY="none"

TAGS=(project=GuardianMesh "environment=${ENV}" managedBy=bicep lifecycle=ephemeral ttlHours=4)

for f in "$TEMPLATE" "$PARAMS"; do
  [[ -f "$f" ]] || { echo "Missing $f" >&2; exit 1; }
done

# Stamp the stack itself with the same TTL tags as its resources, so the reaper (AB#903)
# can find expired stacks by tag.
expiry_utc() {
  date -u -d "+${TTL_HOURS:-4} hours" +%Y-%m-%dT%H:%M:%SZ
}

case "$ACTION" in
  what-if)
    SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
    az stack-whatif group create \
      --name "wi-${STACK_NAME}-$(date -u +%Y%m%d%H%M%S)" \
      --resource-group "$RESOURCE_GROUP" \
      --stack-id "/subscriptions/${SUBSCRIPTION_ID}/resourceGroups/${RESOURCE_GROUP}/providers/Microsoft.Resources/deploymentStacks/${STACK_NAME}" \
      --template-file "$TEMPLATE" \
      --parameters "$PARAMS" \
      --action-on-unmanage "$AOU" \
      --deny-settings-mode "$DENY" \
      --retention-interval P1D
    ;;
  validate)
    az stack group validate \
      --name "$STACK_NAME" \
      --resource-group "$RESOURCE_GROUP" \
      --template-file "$TEMPLATE" \
      --parameters "$PARAMS" \
      --action-on-unmanage "$AOU" \
      --deny-settings-mode "$DENY" \
      --query '{error: error, actionOnUnmanage: properties.actionOnUnmanage.resources, validatedResources: properties.validatedResources[].id}' -o json
    ;;
  deploy)
    if [[ "${CONFIRM_DEPLOY:-}" != "yes" ]]; then
      echo "Refusing to deploy: set CONFIRM_DEPLOY=yes only after Vijay approves the dev stack deployment." >&2
      exit 2
    fi
    az stack group create \
      --name "$STACK_NAME" \
      --resource-group "$RESOURCE_GROUP" \
      --template-file "$TEMPLATE" \
      --parameters "$PARAMS" \
      --action-on-unmanage "$AOU" \
      --deny-settings-mode "$DENY" \
      --tags "${TAGS[@]}" "expiresAtUtc=$(expiry_utc)" \
      --yes
    ;;
  show)
    az stack group show --name "$STACK_NAME" --resource-group "$RESOURCE_GROUP" \
      --query '{name: name, state: provisioningState, tags: tags, resources: length(resources)}' -o json
    ;;
  teardown)
    if [[ "${CONFIRM_TEARDOWN:-}" != "yes" ]]; then
      echo "Refusing to tear down: set CONFIRM_TEARDOWN=yes to delete the dev stack and all resources it manages." >&2
      exit 2
    fi
    az stack group delete \
      --name "$STACK_NAME" \
      --resource-group "$RESOURCE_GROUP" \
      --action-on-unmanage "$AOU" \
      --yes
    ;;
  *)
    echo "Unknown action '$ACTION'. Use what-if, validate, deploy, show or teardown." >&2
    exit 1
    ;;
esac
