// Ephemeral dev/stg/uat/prod stack (AB#902, AB#907, AB#917) - resource group scope, target rg-guardianmesh-<environment>.
// Deployed as a deployment stack with --action-on-unmanage deleteAll (see scripts/dev-stack.sh).
// Code + build/lint/what-if only. Do not deploy until Vijay approves.
targetScope = 'resourceGroup'

@description('Azure region for the ephemeral stack.')
param location string = resourceGroup().location

@description('Environment name. stg, uat and prod reuse this template with their own .bicepparam files (AB#907, AB#910, AB#917).')
@allowed(['dev', 'stg', 'uat', 'prod'])
param environment string = 'dev'

@description('Time-to-live in hours. The hourly reaper (AB#903) deletes the stack after this time.')
@minValue(1)
@maxValue(24)
param ttlHours int = 4

@description('Deployment timestamp (UTC). Defaults to the deployment time; override only for testing.')
param deployedAtUtc string = utcNow('yyyy-MM-ddTHH:mm:ssZ')

@description('AKS cluster name.')
param aksName string = 'aks-guardianmesh-dev'

@description('DNS prefix for the AKS cluster.')
param aksDnsPrefix string = 'guardianmesh-dev'

@description('System node pool VM size (x64, verified available in centralindia).')
param nodeVmSize string = 'Standard_B2s'

@description('Number of nodes in the system pool.')
@minValue(1)
@maxValue(3)
param nodeCount int = 1

@description('Optional Kubernetes version. Empty uses the AKS default.')
param kubernetesVersion string = ''

@description('Expiry timestamp (UTC) = deployedAtUtc + ttlHours. Written to the expiresAtUtc tag.')
output expiresAtUtc string = dateTimeAdd(deployedAtUtc, 'PT${ttlHours}H')

var expiresAtUtc = dateTimeAdd(deployedAtUtc, 'PT${ttlHours}H')

@description('CAF tags for ephemeral dev, stg, uat and prod resources, including the TTL tags read by the reaper.')
var tags = union({
  project: 'GuardianMesh'
  environment: environment
  managedBy: 'bicep'
  lifecycle: 'ephemeral'
  owner: 'vijayraavi'
  costCenter: 'learning'
}, {
  ttlHours: string(ttlHours)
  expiresAtUtc: expiresAtUtc
})

module aks 'modules/aks.bicep' = {
  name: 'dev-aks'
  params: {
    name: aksName
    dnsPrefix: aksDnsPrefix
    location: location
    nodeVmSize: nodeVmSize
    nodeCount: nodeCount
    kubernetesVersion: kubernetesVersion
    tags: tags
  }
}

@description('Resource ID of the AKS cluster.')
output aksId string = aks.outputs.resourceId

@description('Name of the AKS cluster.')
output aksClusterName string = aks.outputs.name

@description('Tags applied to the ephemeral stack resources.')
output appliedTags object = tags
