// Log Analytics workspace via Azure Verified Modules (AB#898). Pay-as-you-go, 30-day retention.
@description('Log Analytics workspace name.')
param name string

@description('Azure region.')
param location string

@description('Resource tags.')
param tags object

@description('Retention in days.')
param retentionInDays int = 30

module workspace 'br/public:avm/res/operational-insights/workspace:0.16.2' = {
  name: 'avm-log-analytics'
  params: {
    name: name
    location: location
    tags: tags
    skuName: 'PerGB2018'
    dataRetention: retentionInDays
  }
}

@description('Resource ID of the Log Analytics workspace.')
output resourceId string = workspace.outputs.resourceId
