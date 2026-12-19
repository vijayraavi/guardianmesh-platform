// Persistent Core baseline (AB#898) - deployed at resource group scope into rg-guardianmesh-core.
// Code + build/lint/what-if only. Do not deploy until Vijay approves.
targetScope = 'resourceGroup'

@description('Azure region for all core resources.')
param location string = resourceGroup().location

@description('CAF tags applied to every core resource.')
param tags object = {
  project: 'GuardianMesh'
  environment: 'core'
  managedBy: 'bicep'
  lifecycle: 'persistent'
  owner: 'vijayraavi'
  costCenter: 'learning'
}

@description('Globally unique Azure Container Registry name (alphanumeric, 5-50 chars).')
param acrName string = 'acrguardianmesh'

@description('Globally unique Key Vault name (3-24 chars).')
param keyVaultName string = 'kv-guardianmesh-core'

@description('Log Analytics workspace name.')
param logAnalyticsName string = 'log-guardianmesh-core'

@description('Log Analytics retention in days (minimum billable-free tier is 30/31 days).')
@minValue(30)
@maxValue(730)
param logRetentionInDays int = 30

module containerRegistry 'modules/container-registry.bicep' = {
  name: 'core-container-registry'
  params: {
    name: acrName
    location: location
    tags: tags
  }
}

module logAnalytics 'modules/log-analytics.bicep' = {
  name: 'core-log-analytics'
  params: {
    name: logAnalyticsName
    location: location
    tags: tags
    retentionInDays: logRetentionInDays
  }
}

module keyVault 'modules/key-vault.bicep' = {
  name: 'core-key-vault'
  params: {
    name: keyVaultName
    location: location
    tags: tags
  }
}

@description('Resource ID of the container registry.')
output containerRegistryId string = containerRegistry.outputs.resourceId

@description('Login server of the container registry.')
output containerRegistryLoginServer string = containerRegistry.outputs.loginServer

@description('Resource ID of the Key Vault.')
output keyVaultId string = keyVault.outputs.resourceId

@description('Resource ID of the Log Analytics workspace.')
output logAnalyticsWorkspaceId string = logAnalytics.outputs.resourceId
