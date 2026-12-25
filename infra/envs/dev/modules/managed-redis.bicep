// Azure Managed Redis, Balanced B0 (AB#927).
// Azure Verified Module avm/res/cache/redis-enterprise:0.6.0.
// Not classic Azure Cache for Redis, which is banned by the project standards.
// Deployed only when the shared ephemeral template sets deployDataTier = true (default false).

@description('Azure Managed Redis cluster name.')
param name string

@description('Azure region.')
param location string

@description('Resource tags.')
param tags object

module redis 'br/public:avm/res/cache/redis-enterprise:0.6.0' = {
  name: 'avm-managed-redis'
  params: {
    name: name
    location: location
    tags: tags
    skuName: 'Balanced_B0'
    minimumTlsVersion: '1.2'
    // No replica for the short-lived learning cache; keeps the B0 cost at its base rate.
    highAvailability: 'Disabled'
    enableTelemetry: false
    database: {
      name: 'default'
      clientProtocol: 'Encrypted'
      clusteringPolicy: 'NoCluster'
      evictionPolicy: 'VolatileLRU'
      // Passwordless: access keys disabled; clients use Microsoft Entra access policy assignments.
      accessKeysAuthentication: 'Disabled'
    }
  }
}

@description('Resource ID of the Azure Managed Redis cluster.')
output resourceId string = redis.outputs.resourceId

@description('Name of the Azure Managed Redis cluster.')
output name string = redis.outputs.name
