// modules/sql.bicep
// SQL Server (AAD-only optional) + small serverless SQL database + firewall rule.

param location string
param token string
param tags object

@description('Object id of the AAD user/group that becomes SQL admin.')
param sqlAdminObjectId string

@description('Display name for the AAD admin.')
param sqlAdminLogin string

resource sql 'Microsoft.Sql/servers@2024-05-01-preview' = {
  name: 'sql-${take(uniqueString(token, location), 8)}-${token}'
  location: location
  tags: tags
  properties: {
    minimalTlsVersion: '1.2'
    publicNetworkAccess: 'Enabled'
    administrators: {
      administratorType: 'ActiveDirectory'
      principalType: 'User'
      login: sqlAdminLogin
      sid: sqlAdminObjectId
      tenantId: subscription().tenantId
      azureADOnlyAuthentication: true
    }
  }
}

resource db 'Microsoft.Sql/servers/databases@2024-05-01-preview' = {
  parent: sql
  name: 'sqldb-${token}'
  location: location
  tags: tags
  sku: { name: 'GP_S_Gen5_1', tier: 'GeneralPurpose', family: 'Gen5', capacity: 1 }
  properties: {
    minCapacity: json('0.5')
    autoPauseDelay: 60
    zoneRedundant: false
  }
}

resource fw 'Microsoft.Sql/servers/firewallRules@2024-05-01-preview' = {
  parent: sql
  name: 'AllowAzureServices'
  properties: {
    startIpAddress: '0.0.0.0'
    endIpAddress: '0.0.0.0'
  }
}

output sqlServerId string = sql.id
output sqlDbId string = db.id
