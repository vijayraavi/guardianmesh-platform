// Persistent Core parameters (AB#899). Used by scripts/core-stack.sh and the docs.
using './main.bicep'

param location = 'centralindia'

param tags = {
  project: 'GuardianMesh'
  environment: 'core'
  managedBy: 'bicep'
  lifecycle: 'persistent'
  owner: 'vijayraavi'
  costCenter: 'learning'
}

param acrName = 'acrguardianmesh'
param keyVaultName = 'kv-guardianmesh-core'
param logAnalyticsName = 'log-guardianmesh-core'
param logRetentionInDays = 30
