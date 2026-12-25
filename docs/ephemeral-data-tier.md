# Ephemeral Data Tier: PostgreSQL Flexible B1ms and Azure Managed Redis B0 (AB#927)

The shared ephemeral template `infra/envs/dev/main.bicep` (used by `dev`, `stg`, `uat` and `prod`) can optionally include the **data tier** for the Sustainability and SafeRoute services:

- **PostgreSQL Flexible Server**, Burstable `Standard_B1ms`, PostgreSQL 17, 32 GB storage, with the `sustainability` and `saferoute` databases.
- **Azure Managed Redis**, `Balanced_B0`. Classic Azure Cache for Redis is not used.

Both are behind the new parameter `deployDataTier`, which defaults to **`false`**. With the default, the compiled template and a read-only what-if show only the AKS cluster, so the daily loop cost does not change.

> **Nothing is deployed.** Validated with `bicep build`, `bicep lint`, `bicep build-params`, the AVM pin check, PSRule for Azure and read-only what-if only.

## Layout

```
infra/envs/dev/
├── main.bicep                  # adds deployDataTier (default false) and the two conditional modules
└── modules/
    ├── postgresql.bicep        # AVM avm/res/db-for-postgre-sql/flexible-server:0.16.2
    └── managed-redis.bicep     # AVM avm/res/cache/redis-enterprise:0.6.0
infra/avm-versions.txt          # pins the two new AVM versions
```

## New parameters

| Parameter | Default | Purpose |
| --- | --- | --- |
| `deployDataTier` | `false` | Include PostgreSQL and Azure Managed Redis. |
| `postgresName` | `psql-guardianmesh-<environment>` | Server name when the data tier is enabled. |
| `redisName` | `amr-guardianmesh-<environment>` | Cache name when the data tier is enabled. |
| `postgresEntraAdminObjectId` | `''` | Microsoft Entra administrator object ID, supplied at deployment time only. |
| `postgresEntraAdminPrincipalName` | `''` | Microsoft Entra administrator principal name, supplied at deployment time only. |
| `postgresEntraAdminPrincipalType` | `Group` | `Group`, `ServicePrincipal` or `User`. |

New outputs: `dataTierEnabled`, `postgresqlName` and `managedRedisName` (empty strings when the data tier is off).

## Security and cost settings

| Resource | Setting | Why |
| --- | --- | --- |
| PostgreSQL | `activeDirectoryAuth: Enabled`, `passwordAuth: Disabled` | Passwordless. No administrator password exists. |
| PostgreSQL | Microsoft Entra administrator from parameters | No object IDs are committed to the public repo. |
| PostgreSQL | `publicNetworkAccess: Disabled` | Private by default; AKS network access is designed in a later story. |
| PostgreSQL | High availability `Disabled`, geo-redundant backup `Disabled`, advanced threat protection off | Short-lived learning stack; these options add cost. |
| Managed Redis | `accessKeysAuthentication: Disabled` | Passwordless. Clients use Microsoft Entra access policy assignments. |
| Managed Redis | TLS 1.2 minimum, encrypted client protocol, `highAvailability: Disabled` | Encrypted in transit; no replica cost for a 4-hour cache. |
| Both | Same CAF and TTL tags as the AKS cluster | The hourly reaper and `deleteAll` stack teardown cover them. |

## Validate (no resources created)

### ClickOps
1. Open `infra/envs/dev/main.bicep` in VS Code (or Grok Build) with the **Bicep** extension to see build and lint diagnostics.
2. Azure Portal → **Resource groups** → `rg-guardianmesh-dev` → **Deployments** shows past what-if runs under the deployment history. Nothing is deployed by a what-if.

### Bash
```bash
az bicep build --file infra/envs/dev/main.bicep --stdout > /dev/null
az bicep lint  --file infra/envs/dev/main.bicep
az bicep lint  --file infra/envs/dev/modules/postgresql.bicep
az bicep lint  --file infra/envs/dev/modules/managed-redis.bicep
bash scripts/check-avm-pins.sh
pwsh -File scripts/psrule-check.ps1

# Read-only previews
az deployment group what-if -g rg-guardianmesh-dev \
  --template-file infra/envs/dev/main.bicep --parameters infra/envs/dev/dev.bicepparam
az deployment group what-if -g rg-guardianmesh-dev \
  --template-file infra/envs/dev/main.bicep --parameters infra/envs/dev/dev.bicepparam \
  --parameters deployDataTier=true
```

### PowerShell
```powershell
az bicep build --file infra/envs/dev/main.bicep --stdout > $null
az bicep lint  --file infra/envs/dev/main.bicep
bash scripts/check-avm-pins.sh
./scripts/psrule-check.ps1

# Read-only preview with the data tier switched on
New-AzResourceGroupDeployment -ResourceGroupName 'rg-guardianmesh-dev' `
  -TemplateFile 'infra/envs/dev/main.bicep' `
  -TemplateParameterFile 'infra/envs/dev/dev.bicepparam' `
  -deployDataTier $true -WhatIf
```

## Results recorded for this change

- Default parameters: what-if shows **1 create**, `aks-guardianmesh-dev`.
- `deployDataTier=true`: what-if shows the AKS cluster plus `psql-guardianmesh-dev` (with the `sustainability` and `saferoute` databases) and `amr-guardianmesh-dev` (with its `default` database).
- PSRule for Azure with default parameters: 0 failures.
- PSRule with `deployDataTier=true` in a local copy reports two cost-related findings, `Azure.PostgreSQL.GeoRedundantBackup` and `Azure.PostgreSQL.ZoneRedundantHA` (Burstable tier), and `Azure.PostgreSQL.AAD` unless an Entra administrator is supplied. They do not affect CI while the default stays `false`.
- All ephemeral resource groups were still empty afterwards.

## Important notes to remember

- Keep `deployDataTier` at `false` in every committed `.bicepparam` file until Vijay approves the data tier cost.
- Before turning the data tier on in CI, decide how to handle the two PostgreSQL cost findings: document them as exceptions in `ps-rule.yaml`, or accept the extra cost.
- Pass the PostgreSQL Entra administrator only at deployment time. Never commit object IDs or principal names.
- what-if output includes subscription and tenant IDs. Redact them before sharing.

## Ideas and suggestions

- Add private endpoints or VNet integration so AKS pods reach PostgreSQL and Managed Redis without public access.
- Add Microsoft Entra access policy assignments for the workload identities of the Sustainability and SafeRoute services.
- Record a cost estimate for B1ms and B0 in the daily loop evidence before enabling the data tier.
