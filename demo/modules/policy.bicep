// modules/policy.bicep — Audit policy assignment at RG scope.

param token string

var auditStoragePolicyId = tenantResourceId(
  'Microsoft.Authorization/policyDefinitions',
  '34c877ad-507e-4c82-993e-3452a6e0ad3c'
)

resource policy 'Microsoft.Authorization/policyAssignments@2024-04-01' = {
  name: 'audit-storage-${token}'
  properties: {
    displayName: 'Audit: Storage accounts should restrict network access'
    policyDefinitionId: auditStoragePolicyId
    enforcementMode: 'Default'
  }
}
