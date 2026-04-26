// modules/rg-lock.bicep — CanNotDelete lock at resource-group scope.

resource lock 'Microsoft.Authorization/locks@2020-05-01' = {
  name: 'demo-cannotdelete'
  properties: {
    level: 'CanNotDelete'
    notes: 'Demo lock created by azure-dump demo deployment.'
  }
}
