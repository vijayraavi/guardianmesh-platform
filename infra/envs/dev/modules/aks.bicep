// AKS Free tier with one small system node pool via Azure Verified Modules (AB#902).
@description('AKS cluster name.')
param name string

@description('DNS prefix.')
param dnsPrefix string

@description('Azure region.')
param location string

@description('System node pool VM size.')
param nodeVmSize string

@description('System node pool node count.')
param nodeCount int

@description('Optional Kubernetes version. Empty uses the AKS default.')
param kubernetesVersion string = ''

@description('Resource tags.')
param tags object

module cluster 'br/public:avm/res/container-service/managed-cluster:0.15.0' = {
  name: 'avm-aks'
  params: {
    name: name
    location: location
    tags: tags
    dnsPrefix: dnsPrefix
    skuTier: 'Free'
    managedIdentities: {
      systemAssigned: true
    }
    enableRBAC: true
    aadProfile: {
      managed: true
      enableAzureRBAC: true
    }
    disableLocalAccounts: true
    publicNetworkAccess: 'Enabled'
    enableOidcIssuerProfile: true
    securityProfile: {
      workloadIdentity: {
        enabled: true
      }
    }
    kubernetesVersion: !empty(kubernetesVersion) ? kubernetesVersion : null
    primaryAgentPoolProfiles: [
      {
        name: 'system'
        count: nodeCount
        vmSize: nodeVmSize
        osType: 'Linux'
        osSKU: 'AzureLinux'
        mode: 'System'
        type: 'VirtualMachineScaleSets'
      }
    ]
  }
}

@description('Resource ID of the AKS cluster.')
output resourceId string = cluster.outputs.resourceId

@description('Name of the AKS cluster.')
output name string = cluster.outputs.name
