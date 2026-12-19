#!/usr/bin/env bash
# AB#896 - OIDC smoke test: read-only check that the signed-in identity can see
# exactly the five GuardianMesh resource groups. Prints names, locations and states only.
set -euo pipefail

EXPECTED=(rg-guardianmesh-core rg-guardianmesh-dev rg-guardianmesh-stg rg-guardianmesh-uat rg-guardianmesh-prod)

# The CI identity has Contributor on the five resource groups only (no subscription-scope role),
# so each group is read by name instead of listing the whole subscription.
missing=0
printf '%-22s %-14s %s\n' 'RESOURCE GROUP' 'LOCATION' 'STATE'
for rg in "${EXPECTED[@]}"; do
  if row=$(az group show --name "$rg" --query "join(' ', [name, location, properties.provisioningState])" -o tsv 2>/dev/null); then
    read -r name location state <<<"$row"
    printf '%-22s %-14s %s\n' "$name" "$location" "$state"
  else
    printf '%-22s %-14s %s\n' "$rg" '-' 'NOT FOUND / NO ACCESS'
    missing=$((missing + 1))
  fi
done

if (( missing > 0 )); then
  echo "::error::${missing} GuardianMesh resource group(s) could not be read."
  exit 1
fi
echo "All ${#EXPECTED[@]} GuardianMesh resource groups are visible. No resources were changed."
