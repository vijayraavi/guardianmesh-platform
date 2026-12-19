#!/usr/bin/env bash
# AB#899 - Persistent Core deployment stack helper.
# Default action is the read-only stack what-if. Creating or updating the stack
# requires the explicit "deploy" action AND CONFIRM_DEPLOY=yes (Vijay's approval).
#
# Usage: scripts/core-stack.sh [what-if|validate|deploy|show]
set -euo pipefail

ACTION="${1:-what-if}"
RESOURCE_GROUP="${RESOURCE_GROUP:-rg-guardianmesh-core}"
STACK_NAME="${STACK_NAME:-stack-guardianmesh-core}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEMPLATE="${ROOT}/infra/core/main.bicep"
PARAMS="${ROOT}/infra/core/core.bicepparam"

# Persistent core: keep managing resources (detachAll) and block deletion (denyDelete),
# while still allowing template updates.
AOU="detachAll"
DENY="denyDelete"

TAGS=(project=GuardianMesh environment=core managedBy=bicep lifecycle=persistent)

for f in "$TEMPLATE" "$PARAMS"; do
  [[ -f "$f" ]] || { echo "Missing $f. infra/core/main.bicep comes from AB#898." >&2; exit 1; }
done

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
      --query '{error: error, actionOnUnmanage: properties.actionOnUnmanage, denySettingsMode: properties.denySettings.mode, validatedResources: properties.validatedResources[].id}' -o json
    ;;
  deploy)
    if [[ "${CONFIRM_DEPLOY:-}" != "yes" ]]; then
      echo "Refusing to deploy: set CONFIRM_DEPLOY=yes only after Vijay approves the core deployment." >&2
      exit 2
    fi
    az stack group create \
      --name "$STACK_NAME" \
      --resource-group "$RESOURCE_GROUP" \
      --template-file "$TEMPLATE" \
      --parameters "$PARAMS" \
      --action-on-unmanage "$AOU" \
      --deny-settings-mode "$DENY" \
      --tags "${TAGS[@]}" \
      --yes
    ;;
  show)
    az stack group show --name "$STACK_NAME" --resource-group "$RESOURCE_GROUP" \
      --query '{name: name, state: provisioningState, deny: denySettings.mode, resources: length(resources)}' -o json
    ;;
  *)
    echo "Unknown action '$ACTION'. Use what-if, validate, deploy or show." >&2
    exit 1
    ;;
esac
