// PostgreSQL Flexible Server, Burstable B1ms, Microsoft Entra authentication only (AB#927).
// Azure Verified Module avm/res/db-for-postgre-sql/flexible-server:0.16.2.
// Deployed only when the shared ephemeral template sets deployDataTier = true (default false).

@description('PostgreSQL Flexible Server name.')
param name string

@description('Azure region.')
param location string

@description('Resource tags.')
param tags object

@description('Optional. Object ID of the Microsoft Entra administrator (user, group or service principal). Empty creates no administrator.')
param entraAdminObjectId string = ''

@description('Optional. Principal name of the Microsoft Entra administrator.')
param entraAdminPrincipalName string = ''

@description('Type of the Microsoft Entra administrator.')
@allowed(['Group', 'ServicePrincipal', 'User'])
param entraAdminPrincipalType string = 'Group'

@description('Databases to create. Separate schemas per service are planned inside these databases.')
param databaseNames array = [
  'sustainability'
  'saferoute'
]

module server 'br/public:avm/res/db-for-postgre-sql/flexible-server:0.16.2' = {
  name: 'avm-postgresql'
  params: {
    name: name
    location: location
    tags: tags
    skuName: 'Standard_B1ms'
    tier: 'Burstable'
    version: '17'
    storageSizeGB: 32
    availabilityZone: -1
    // Cost guardrails for a short-lived learning stack.
    highAvailability: 'Disabled'
    geoRedundantBackup: 'Disabled'
    backupRetentionDays: 7
    enableAdvancedThreatProtection: false
    // Passwordless: Microsoft Entra authentication only, no administrator password.
    authConfig: {
      activeDirectoryAuth: 'Enabled'
      passwordAuth: 'Disabled'
    }
    // Private by default. Network access for AKS is designed in a later story.
    publicNetworkAccess: 'Disabled'
    databases: [for db in databaseNames: { name: db }]
    administrators: empty(entraAdminObjectId) ? [] : [
      {
        objectId: entraAdminObjectId
        principalName: entraAdminPrincipalName
        principalType: entraAdminPrincipalType
      }
    ]
  }
}

@description('Resource ID of the PostgreSQL Flexible Server.')
output resourceId string = server.outputs.resourceId

@description('Name of the PostgreSQL Flexible Server.')
output name string = server.outputs.name
