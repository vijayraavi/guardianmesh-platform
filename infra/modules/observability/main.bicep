// Validation entry point for the optional observability module (AB#935).
// PSRule for Azure compiles every infra/**/main.bicep. deployObservability
// defaults to false, so the default deployment creates no resources.
targetScope = 'resourceGroup'

@description('Create the observability resources. Default false keeps the cost at zero.')
param deployObservability bool = false

@description('Azure region.')
param location string = resourceGroup().location

@description('Environment name used in resource names.')
@allowed(['dev', 'stg', 'uat', 'prod'])
param environment string = 'dev'

@description('Resource tags.')
param tags object = {
  project: 'GuardianMesh'
  environment: environment
  managedBy: 'bicep'
  lifecycle: 'ephemeral'
  owner: 'vijayraavi'
  costCenter: 'learning'
}

module observability 'observability.bicep' = {
  name: 'observability'
  params: {
    deployObservability: deployObservability
    location: location
    appInsightsName: 'appi-guardianmesh-${environment}'
    workspaceName: 'log-guardianmesh-obs-${environment}'
    dataCollectionEndpointName: 'dce-guardianmesh-${environment}'
    containerInsightsRuleName: 'dcr-guardianmesh-ci-${environment}'
    tags: tags
  }
}

output deployed bool = observability.outputs.deployed
output appInsightsId string = observability.outputs.appInsightsId
