// Ephemeral prod stack parameters for weekend validation (AB#910).
// Uses the validation template (infra/envs/validation/main.bicep). deployedAtUtc defaults to utcNow.
using '../validation/main.bicep'

param location = 'centralindia'
param environment = 'prod'
param ttlHours = 4
param aksName = 'aks-guardianmesh-prod'
param aksDnsPrefix = 'guardianmesh-prod'
param nodeVmSize = 'Standard_B2s'
param nodeCount = 1
