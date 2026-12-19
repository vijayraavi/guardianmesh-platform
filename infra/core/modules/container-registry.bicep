// ACR Basic via Azure Verified Modules (AB#898). Admin user disabled: pulls use managed identity.
@description('Container registry name.')
param name string

@description('Azure region.')
param location string

@description('Resource tags.')
param tags object

module registry 'br/public:avm/res/container-registry/registry:0.13.3' = {
  name: 'avm-container-registry'
  params: {
    name: name
    location: location
    tags: tags
    acrSku: 'Basic'
    acrAdminUserEnabled: false
    publicNetworkAccess: 'Enabled'
  }
}

@description('Resource ID of the container registry.')
output resourceId string = registry.outputs.resourceId

@description('Login server of the container registry.')
output loginServer string = registry.outputs.loginServer
