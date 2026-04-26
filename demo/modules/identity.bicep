// modules/identity.bicep
// User-assigned managed identity used by web/function/container apps.

param location string
param token string
param tags object

resource uami 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-07-31-preview' = {
  name: 'id-${token}'
  location: location
  tags: tags
}

output uamiId string = uami.id
output uamiPrincipalId string = uami.properties.principalId
output uamiClientId string = uami.properties.clientId
