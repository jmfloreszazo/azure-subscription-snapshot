# Demo workload — `azure-subscription-snapshot`

A representative multi-service Azure deployment so you can run
`Invoke-AzureSnapshot.ps1` against something rich and see every diagram light up.

## What it deploys

| Module | Resources |
| --- | --- |
| `network` | VNet (10.40.0.0/16), 3 subnets (`app`, `data`, `pe`), NSG, private DNS |
| `observability` | Log Analytics workspace + Application Insights |
| `identity` | User-assigned managed identity |
| `keyvault` | Key Vault (RBAC, purge-protection), 1 secret, diag -> LAW, RBAC to UAMI |
| `storage` | StorageV2 + blob container + **Private Endpoint** + DNS zone group |
| `web` | App Service Plan B1 + Linux Web App with VNet integration + UAMI |
| `sql` | SQL Server (AAD-only) + serverless DB (auto-pause) + firewall rule |
| `containers` | ACR Basic + Container Apps Environment + hello-world Container App |
| `messaging` | Service Bus namespace (Basic) + queue |
| Subscription | RG `CanNotDelete` lock + audit policy assignment |

## Prerequisites

- Azure CLI signed in (`az login`)
- Owner or Contributor + User Access Administrator on the target subscription
  (because we create role assignments)
- Bicep available (`az bicep version`; CLI installs on first use)

## Cost (rough, pay-as-you-go EU)

- App Service Plan B1: ~13 €/mo
- Container Apps env: idle ~0 € (consumption, scale-to-zero)
- SQL serverless GP_S 1 vCore + 60s auto-pause: a few cents/day if idle
- LAW + AppInsights: depends on ingest, demo ≈ free tier
- Storage / KV / SB Basic / NSG / VNet: cents

> **Tear down when done.** See `Remove-Demo.ps1`.

## Deploy

```pwsh
# Get your AAD object id and UPN (used as SQL AAD admin)
$me  = az ad signed-in-user show --query id -o tsv
$upn = az ad signed-in-user show --query userPrincipalName -o tsv

./demo/Deploy-Demo.ps1 `
    -SqlAdminObjectId $me `
    -SqlAdminLogin    $upn

# Optional preview
./demo/Deploy-Demo.ps1 -SqlAdminObjectId $me -SqlAdminLogin $upn -WhatIf
```

## Run the dump against the demo

```pwsh
../Invoke-AzureSnapshot.ps1 `
    -ResourceGroup rg-azure-snapshot-demo `
    -OutputDir     ../out `
    -GenerateReport
```

Open `../out/12-report/report.html` to see the architecture, network and
identity diagrams.

## Tear down

```pwsh
./demo/Remove-Demo.ps1 -Force
```

The script removes the lock first, deletes the resource group, then **purges**
the Key Vault (purge protection is enabled, so a soft-delete alone leaves
it lingering in the tenant for 7 days).
