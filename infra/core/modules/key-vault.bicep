// Key Vault via Azure Verified Modules (AB#898). Azure RBAC authorization (no access policies).
@description('Key Vault name.')
param name string

@description('Azure region.')
param location string

@description('Resource tags.')
param tags object

module vault 'br/public:avm/res/key-vault/vault:0.15.0' = {
  name: 'avm-key-vault'
  params: {
    name: name
    location: location
    tags: tags
    enableRbacAuthorization: true
    enablePurgeProtection: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 7
    enableVaultForDeployment: false
    enableVaultForDiskEncryption: false
    enableVaultForTemplateDeployment: false
    publicNetworkAccess: 'Enabled'
    sku: 'standard'
  }
}

@description('Resource ID of the Key Vault.')
output resourceId string = vault.outputs.resourceId

@description('URI of the Key Vault.')
output uri string = vault.outputs.uri
