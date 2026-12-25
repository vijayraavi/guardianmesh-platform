// Optional observability module (AB#935): workspace-based Application Insights,
// a data collection endpoint and a Container Insights data collection rule that
// sends OpenTelemetry and container logs to Log Analytics.
// Nothing is created unless deployObservability is true. Local authentication
// (instrumentation keys) is disabled, so telemetry uses Microsoft Entra ID.

@description('Create the observability resources. Default false keeps the cost at zero.')
param deployObservability bool = false

@description('Azure region.')
param location string = resourceGroup().location

@description('Application Insights resource name.')
param appInsightsName string = 'appi-guardianmesh-obs'

@description('Log Analytics workspace name used by Application Insights and Container Insights.')
param workspaceName string = 'log-guardianmesh-obs'

@description('Data collection endpoint name.')
param dataCollectionEndpointName string = 'dce-guardianmesh-obs'

@description('Container Insights data collection rule name.')
param containerInsightsRuleName string = 'dcr-guardianmesh-container-insights'

@description('Log Analytics retention in days.')
@minValue(30)
@maxValue(730)
param retentionInDays int = 30

@description('Daily ingestion cap in GB for the workspace.')
param dailyQuotaGb int = 1

@description('Resource tags (CAF tags plus TTL tags for ephemeral resources).')
param tags object = {
  project: 'GuardianMesh'
  managedBy: 'bicep'
  lifecycle: 'ephemeral'
}

resource workspace 'Microsoft.OperationalInsights/workspaces@2025-07-01' = if (deployObservability) {
  name: workspaceName
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: retentionInDays
    workspaceCapping: {
      dailyQuotaGb: dailyQuotaGb
    }
    features: {
      enableLogAccessUsingOnlyResourcePermissions: true
    }
  }
}

resource appInsights 'Microsoft.Insights/components@2020-02-02' = if (deployObservability) {
  name: appInsightsName
  location: location
  tags: tags
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: workspace.id
    DisableLocalAuth: true
    IngestionMode: 'LogAnalytics'
    RetentionInDays: retentionInDays
  }
}

resource dce 'Microsoft.Insights/dataCollectionEndpoints@2024-03-11' = if (deployObservability) {
  name: dataCollectionEndpointName
  location: location
  tags: tags
  properties: {
    networkAcls: {
      publicNetworkAccess: 'Enabled'
    }
  }
}

resource containerInsights 'Microsoft.Insights/dataCollectionRules@2024-03-11' = if (deployObservability) {
  name: containerInsightsRuleName
  location: location
  tags: tags
  kind: 'Linux'
  properties: {
    dataCollectionEndpointId: dce.id
    dataSources: {
      extensions: [
        {
          name: 'ContainerInsightsExtension'
          extensionName: 'ContainerInsights'
          streams: [
            'Microsoft-ContainerLogV2'
            'Microsoft-KubeEvents'
            'Microsoft-KubePodInventory'
          ]
          extensionSettings: {
            dataCollectionSettings: {
              interval: '1m'
              namespaceFilteringMode: 'Off'
              enableContainerLogV2: true
            }
          }
        }
      ]
    }
    destinations: {
      logAnalytics: [
        {
          name: 'guardianmesh-law'
          workspaceResourceId: workspace.id
        }
      ]
    }
    dataFlows: [
      {
        streams: [
          'Microsoft-ContainerLogV2'
          'Microsoft-KubeEvents'
          'Microsoft-KubePodInventory'
        ]
        destinations: [
          'guardianmesh-law'
        ]
      }
    ]
  }
}

@description('True when the observability resources are part of this deployment.')
output deployed bool = deployObservability

@description('Application Insights resource ID, or empty when not deployed.')
output appInsightsId string = deployObservability ? appInsights.id : ''

@description('Log Analytics workspace resource ID, or empty when not deployed.')
output workspaceId string = deployObservability ? workspace.id : ''

@description('Container Insights data collection rule ID, or empty when not deployed.')
output containerInsightsRuleId string = deployObservability ? containerInsights.id : ''
