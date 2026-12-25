// Ephemeral stg stack parameters (AB#907). Reuses the shared ephemeral template (infra/envs/dev/main.bicep), also used by uat and prod (AB#917).
// deployedAtUtc uses its default (utcNow at deployment).
using '../dev/main.bicep'

param location = 'centralindia'
param environment = 'stg'
param ttlHours = 4
param aksName = 'aks-guardianmesh-stg'
param aksDnsPrefix = 'guardianmesh-stg'
param nodeVmSize = 'Standard_B2s'
param nodeCount = 1
