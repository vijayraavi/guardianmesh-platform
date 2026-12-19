// Ephemeral dev stack parameters (AB#902). deployedAtUtc uses its default (utcNow at deployment).
using './main.bicep'

param location = 'centralindia'
param environment = 'dev'
param ttlHours = 4
param aksName = 'aks-guardianmesh-dev'
param aksDnsPrefix = 'guardianmesh-dev'
param nodeVmSize = 'Standard_B2s'
param nodeCount = 1
