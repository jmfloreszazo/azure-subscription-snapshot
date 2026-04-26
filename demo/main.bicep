// main.bicep — demo workload for the azure-dump tool.
// Scope: subscription. Creates RG + every module, plus a CanNotDelete lock and
// a built-in policy assignment.

targetScope = 'subscription'

@description('Azure region.')
param location string = 'westeurope'

@description('Region for SQL server (capacity sometimes blocked in westeurope).')
param sqlLocation string = location

@description('Resource group name.')
param resourceGroupName string = 'rg-azuredump-demo'

@description('Short lowercase token used as suffix; defaults to a hash of RG.')
param token string = toLower(uniqueString(subscription().id, resourceGroupName))

@description('Object id (Entra ID) that becomes SQL AAD admin. Required for SQL.')
param sqlAdminObjectId string

@description('UPN / display name for SQL AAD admin.')
param sqlAdminLogin string

@description('Tags applied to everything.')
param tags object = {
  workload: 'azure-dump-demo'
  env: 'demo'
  owner: sqlAdminLogin
}

resource rg 'Microsoft.Resources/resourceGroups@2024-07-01' = {
  name: resourceGroupName
  location: location
  tags: tags
}

module net 'modules/network.bicep' = {
  scope: rg
  name: 'net'
  params: { location: location, token: token, tags: tags }
}

module obs 'modules/observability.bicep' = {
  scope: rg
  name: 'obs'
  params: { location: location, token: token, tags: tags }
}

module ident 'modules/identity.bicep' = {
  scope: rg
  name: 'ident'
  params: { location: location, token: token, tags: tags }
}

module kv 'modules/keyvault.bicep' = {
  scope: rg
  name: 'kv'
  params: {
    location: location
    token: token
    tags: tags
    uamiPrincipalId: ident.outputs.uamiPrincipalId
    logAnalyticsWorkspaceId: obs.outputs.lawId
  }
}

module storage 'modules/storage.bicep' = {
  scope: rg
  name: 'storage'
  params: {
    location: location
    token: token
    tags: tags
    uamiPrincipalId: ident.outputs.uamiPrincipalId
    subnetPeId: net.outputs.subnetPeId
    pdnsBlobId: net.outputs.pdnsBlobId
  }
}

module web 'modules/web.bicep' = {
  scope: rg
  name: 'web'
  params: {
    location: location
    token: token
    tags: tags
    uamiId: ident.outputs.uamiId
    subnetAppId: net.outputs.subnetAppId
    appiConnectionString: obs.outputs.appiConnectionString
  }
}

module sql 'modules/sql.bicep' = {
  scope: rg
  name: 'sql'
  params: {
    location: sqlLocation
    token: token
    tags: tags
    sqlAdminObjectId: sqlAdminObjectId
    sqlAdminLogin: sqlAdminLogin
  }
}

// Read LAW shared key inline for Container Apps env.
resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' existing = {
  scope: rg
  name: 'log-${token}'
}

module containers 'modules/containers.bicep' = {
  scope: rg
  name: 'containers'
  params: {
    location: location
    token: token
    tags: tags
    uamiId: ident.outputs.uamiId
    uamiPrincipalId: ident.outputs.uamiPrincipalId
    logAnalyticsCustomerId: law.properties.customerId
    logAnalyticsSharedKey: law.listKeys().primarySharedKey
  }
}

module messaging 'modules/messaging.bicep' = {
  scope: rg
  name: 'messaging'
  params: { location: location, token: token, tags: tags }
}

// CanNotDelete lock on the resource group.
module lockMod 'modules/rg-lock.bicep' = {
  scope: rg
  name: 'rg-lock'
  params: {}
}

// Audit policy: Storage accounts should restrict network access.
module policyMod 'modules/policy.bicep' = {
  scope: rg
  name: 'policy-audit-storage'
  params: { token: token }
}

output resourceGroupName string = rg.name
output webAppName string = web.outputs.siteName
output keyVaultName string = kv.outputs.kvName
output storageName string = storage.outputs.storageName
