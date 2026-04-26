// modules/messaging.bicep
// Service Bus namespace (Basic) + queue.

param location string
param token string
param tags object

resource sb 'Microsoft.ServiceBus/namespaces@2024-01-01' = {
  name: 'sb-${token}'
  location: location
  tags: tags
  sku: { name: 'Basic', tier: 'Basic' }
}

resource q 'Microsoft.ServiceBus/namespaces/queues@2024-01-01' = {
  parent: sb
  name: 'jobs'
  properties: {
    maxDeliveryCount: 5
    lockDuration: 'PT30S'
    defaultMessageTimeToLive: 'P14D'
  }
}

output sbId string = sb.id
output queueId string = q.id
