// Ephemeral prod stack parameters for weekend validation (AB#910).
// Uses the shared ephemeral template (infra/envs/dev/main.bicep) since AB#917. deployedAtUtc defaults to utcNow.
using '../dev/main.bicep'

param location = 'centralindia'
param environment = 'prod'
param ttlHours = 4
param aksName = 'aks-guardianmesh-prod'
param aksDnsPrefix = 'guardianmesh-prod'
param nodeVmSize = 'Standard_B2s'
param nodeCount = 1
