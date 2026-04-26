# Phase collectors. Each Invoke-Phase-* writes to a fixed subdirectory of $OutputDir.

function Invoke-Phase-Context {
    param([string]$OutputDir, $Ctx)
    $dir = Join-Path $OutputDir '00-context'
    Invoke-AzToFile -Path (Join-Path $dir 'account-show.json')   -AzArgs @('account', 'show', '-o', 'json') | Out-Null
    Invoke-AzToFile -Path (Join-Path $dir 'account-list.json')   -AzArgs @('account', 'list', '-o', 'json') | Out-Null
    Invoke-AzToFile -Path (Join-Path $dir 'providers.json')      -AzArgs @('provider', 'list', '-o', 'json') | Out-Null
    $ver = Invoke-Az -AzArgs @('version', '-o', 'json')
    if ($ver) { Save-Json -Path (Join-Path $dir 'az-version.json') -Object $ver }
}

function Invoke-Phase-Subscription {
    param([string]$OutputDir, $Ctx)
    $dir = Join-Path $OutputDir '01-subscription'
    $scope = "/subscriptions/$($Ctx.SubscriptionId)"

    Invoke-AzToFile -Path (Join-Path $dir 'role-assignments.json') -AzArgs @(
        'role', 'assignment', 'list', '--scope', $scope, '--include-inherited', '-o', 'json'
    ) | Out-Null

    Invoke-AzToFile -Path (Join-Path $dir 'role-definitions.json') -AzArgs @(
        'role', 'definition', 'list', '-o', 'json'
    ) | Out-Null

    Invoke-AzToFile -Path (Join-Path $dir 'policy-assignments.json') -AzArgs @(
        'policy', 'assignment', 'list', '--scope', $scope, '-o', 'json'
    ) | Out-Null

    Invoke-AzToFile -Path (Join-Path $dir 'policy-states.json') -AzArgs @(
        'policy', 'state', 'list', '--top', '500', '-o', 'json'
    ) | Out-Null

    Invoke-AzToFile -Path (Join-Path $dir 'locks.json') -AzArgs @(
        'lock', 'list', '-o', 'json'
    ) | Out-Null

    Invoke-AzToFile -Path (Join-Path $dir 'budgets.json') -AzArgs @(
        'consumption', 'budget', 'list', '-o', 'json'
    ) | Out-Null
}

function Invoke-Phase-ResourceGroups {
    param([string]$OutputDir, $Ctx, [string]$ResourceGroup)
    $dir = Join-Path $OutputDir '02-resource-groups'
    if ($ResourceGroup) {
        $rgs = @(Invoke-Az -AzArgs @('group', 'show', '-n', $ResourceGroup, '-o', 'json'))
    }
    else {
        $rgs = Invoke-Az -AzArgs @('group', 'list', '-o', 'json')
    }
    if (-not $rgs) { $rgs = @() }
    Save-Json -Path (Join-Path $dir 'all.json') -Object $rgs
    foreach ($rg in $rgs) {
        $rgDir = Join-Path $dir (Get-SafeName $rg.name)
        Save-Json -Path (Join-Path $rgDir 'show.json') -Object $rg
        $scope = "/subscriptions/$($Ctx.SubscriptionId)/resourceGroups/$($rg.name)"
        Invoke-AzToFile -Path (Join-Path $rgDir 'role-assignments.json') -AzArgs @(
            'role', 'assignment', 'list', '--scope', $scope, '--include-inherited', '-o', 'json'
        ) | Out-Null
        Invoke-AzToFile -Path (Join-Path $rgDir 'policy-assignments.json') -AzArgs @(
            'policy', 'assignment', 'list', '--scope', $scope, '-o', 'json'
        ) | Out-Null
        Invoke-AzToFile -Path (Join-Path $rgDir 'locks.json') -AzArgs @(
            'lock', 'list', '--resource-group', $rg.name, '-o', 'json'
        ) | Out-Null
    }
}

function Invoke-Phase-Inventory {
    param([string]$OutputDir, $Ctx, [string]$ResourceGroup)
    $dir = Join-Path $OutputDir '03-inventory'

    $filter = "where subscriptionId =~ '$($Ctx.SubscriptionId)'"
    if ($ResourceGroup) {
        $filter += " | where resourceGroup =~ '$ResourceGroup'"
    }

    $kql = @"
Resources
| $filter
| project id, name, type, kind, location, resourceGroup, subscriptionId, tags, sku, plan, zones, identity, properties, managedBy
| order by type asc, name asc
"@

    $all = New-Object System.Collections.Generic.List[object]
    $skipToken = $null
    do {
        $azArgs = @('graph', 'query', '-q', $kql, '--first', '1000', '-o', 'json')
        if ($skipToken) { $azArgs += @('--skip-token', $skipToken) }
        $page = Invoke-Az -AzArgs $azArgs
        if (-not $page) { break }
        if ($page.data) { $page.data | ForEach-Object { $all.Add($_) } }
        $skipToken = $page.skip_token
    } while ($skipToken)

    Save-Json -Path (Join-Path $dir 'resources.json') -Object $all.ToArray()

    # Type summary
    $summary = $all | Group-Object -Property type | Sort-Object Count -Descending |
    ForEach-Object { [pscustomobject]@{ type = $_.Name; count = $_.Count } }
    Save-Json -Path (Join-Path $dir 'type-summary.json') -Object $summary

    # ResourceContainers (subs, mgs, rgs)
    Invoke-AzToFile -Path (Join-Path $dir 'resource-containers.json') -AzArgs @(
        'graph', 'query', '-q', "ResourceContainers | where subscriptionId =~ '$($Ctx.SubscriptionId)' | project id, name, type, location, properties, tags",
        '--first', '1000', '-o', 'json'
    ) | Out-Null

    return $all.ToArray()
}

function Invoke-Phase-ResourceDetails {
    param(
        [string]$OutputDir, $Ctx,
        [object[]]$Inventory,
        [int]$MaxParallel
    )
    if (-not $Inventory -or $Inventory.Count -eq 0) { return }
    $detailsDir = Join-Path $OutputDir '04-resources/details'
    $diagDir = Join-Path $OutputDir '04-resources/diagnostics'
    $rbacDir = Join-Path $OutputDir '04-resources/rbac'
    foreach ($d in @($detailsDir, $diagDir, $rbacDir)) {
        New-Item -ItemType Directory -Path $d -Force | Out-Null
    }

    # Per-resource pulls (parallel). $using: only supports simple var names, so pass $libRoot.
    $libRoot = $script:Root
    $items = $Inventory | Sort-Object id | ForEach-Object {
        [pscustomobject]@{ id = $_.id; name = $_.name; type = $_.type; rg = $_.resourceGroup }
    }

    $items | ForEach-Object -ThrottleLimit $MaxParallel -Parallel {
        $r = $_
        $outDir = $using:OutputDir
        $libRoot = $using:libRoot
        . (Join-Path $libRoot 'lib/Common.ps1')
        $script:DumpRoot = $outDir
        $script:LogFile = Join-Path $outDir '_run.log'
        $script:ErrorFile = Join-Path $outDir '_errors.log'
        $script:OkFile = Join-Path $outDir '_ok.log'

        $safe = (Get-SafeName "$($r.rg)__$($r.type)__$($r.name)")
        $detailsDir = Join-Path $outDir '04-resources/details'
        $diagDir = Join-Path $outDir '04-resources/diagnostics'
        $rbacDir = Join-Path $outDir '04-resources/rbac'

        Invoke-AzToFile -Path (Join-Path $detailsDir "$safe.json") -AzArgs @(
            'resource', 'show', '--ids', $r.id, '-o', 'json'
        ) | Out-Null
        Invoke-AzToFile -Path (Join-Path $diagDir "$safe.json") -AzArgs @(
            'monitor', 'diagnostic-settings', 'list', '--resource', $r.id, '-o', 'json'
        ) | Out-Null
        Invoke-AzToFile -Path (Join-Path $rbacDir "$safe.json") -AzArgs @(
            'role', 'assignment', 'list', '--scope', $r.id, '--include-inherited', '-o', 'json'
        ) | Out-Null
    }
}

function Invoke-Phase-ServiceSpecific {
    param(
        [string]$OutputDir, $Ctx,
        [object[]]$Inventory,
        [switch]$IncludeSensitive
    )
    if (-not $Inventory) { return }
    $base = Join-Path $OutputDir '05-services'

    foreach ($r in ($Inventory | Sort-Object id)) {
        $type = $r.type.ToLowerInvariant()
        $rg = $r.resourceGroup
        $name = $r.name
        $safe = Get-SafeName "$rg`__$name"

        switch -Regex ($type) {
            '^microsoft\.containerservice/managedclusters$' {
                $d = Join-Path $base "aks/$safe"
                Invoke-AzToFile -Path (Join-Path $d 'show.json')      -AzArgs @('aks', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'nodepools.json') -AzArgs @('aks', 'nodepool', 'list', '-g', $rg, '--cluster-name', $name, '-o', 'json') | Out-Null
                break
            }
            '^microsoft\.containerregistry/registries$' {
                $d = Join-Path $base "acr/$safe"
                Invoke-AzToFile -Path (Join-Path $d 'show.json')         -AzArgs @('acr', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'replications.json') -AzArgs @('acr', 'replication', 'list', '-g', $rg, '-r', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'webhooks.json')     -AzArgs @('acr', 'webhook', 'list', '-g', $rg, '-r', $name, '-o', 'json') | Out-Null
                break
            }
            '^microsoft\.keyvault/vaults$' {
                $d = Join-Path $base "keyvault/$safe"
                Invoke-AzToFile -Path (Join-Path $d 'show.json')                  -AzArgs @('keyvault', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'keys-metadata.json')         -AzArgs @('keyvault', 'key', 'list', '--vault-name', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'secrets-metadata.json')      -AzArgs @('keyvault', 'secret', 'list', '--vault-name', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'certificates-metadata.json') -AzArgs @('keyvault', 'certificate', 'list', '--vault-name', $name, '-o', 'json') | Out-Null
                break
            }
            '^microsoft\.web/sites$' {
                $d = Join-Path $base "web-sites/$safe"
                Invoke-AzToFile -Path (Join-Path $d 'show.json')   -AzArgs @('webapp', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'config.json') -AzArgs @('webapp', 'config', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'auth.json')   -AzArgs @('webapp', 'auth', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'identity.json') -AzArgs @('webapp', 'identity', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'slots.json')  -AzArgs @('webapp', 'deployment', 'slot', 'list', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'hostnames.json') -AzArgs @('webapp', 'config', 'hostname', 'list', '-g', $rg, '--webapp-name', $name, '-o', 'json') | Out-Null
                if ($IncludeSensitive) {
                    Invoke-AzToFile -Path (Join-Path $d 'appsettings.SENSITIVE.json')      -AzArgs @('webapp', 'config', 'appsettings', 'list', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                    Invoke-AzToFile -Path (Join-Path $d 'connectionstrings.SENSITIVE.json') -AzArgs @('webapp', 'config', 'connection-string', 'list', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                }
                break
            }
            '^microsoft\.web/serverfarms$' {
                Invoke-AzToFile -Path (Join-Path $base "app-service-plans/$safe/show.json") `
                    -AzArgs @('appservice', 'plan', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                break
            }
            '^microsoft\.storage/storageaccounts$' {
                $d = Join-Path $base "storage/$safe"
                Invoke-AzToFile -Path (Join-Path $d 'show.json')              -AzArgs @('storage', 'account', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'network-rules.json')     -AzArgs @('storage', 'account', 'network-rule', 'list', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'blob-properties.json')   -AzArgs @('storage', 'account', 'blob-service-properties', 'show', '--account-name', $name, '-g', $rg, '-o', 'json') | Out-Null
                if ($IncludeSensitive) {
                    Invoke-AzToFile -Path (Join-Path $d 'keys.SENSITIVE.json') -AzArgs @('storage', 'account', 'keys', 'list', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                }
                break
            }
            '^microsoft\.sql/servers$' {
                $d = Join-Path $base "sql-servers/$safe"
                Invoke-AzToFile -Path (Join-Path $d 'show.json')           -AzArgs @('sql', 'server', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'databases.json')      -AzArgs @('sql', 'db', 'list', '-g', $rg, '-s', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'firewall-rules.json') -AzArgs @('sql', 'server', 'firewall-rule', 'list', '-g', $rg, '-s', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'vnet-rules.json')     -AzArgs @('sql', 'server', 'vnet-rule', 'list', '-g', $rg, '-s', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'ad-admin.json')       -AzArgs @('sql', 'server', 'ad-admin', 'list', '-g', $rg, '-s', $name, '-o', 'json') | Out-Null
                break
            }
            '^microsoft\.documentdb/databaseaccounts$' {
                $d = Join-Path $base "cosmos/$safe"
                Invoke-AzToFile -Path (Join-Path $d 'show.json') -AzArgs @('cosmosdb', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                break
            }
            '^microsoft\.dbforpostgresql/(servers|flexibleservers)$' {
                $svc = if ($type -match 'flexibleservers') { 'flexible-server' } else { 'server' }
                $d = Join-Path $base "postgres/$safe"
                Invoke-AzToFile -Path (Join-Path $d 'show.json') -AzArgs @('postgres', $svc, 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                break
            }
            '^microsoft\.apimanagement/service$' {
                $d = Join-Path $base "apim/$safe"
                Invoke-AzToFile -Path (Join-Path $d 'show.json')     -AzArgs @('apim', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'apis.json')     -AzArgs @('apim', 'api', 'list', '-g', $rg, '--service-name', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'products.json') -AzArgs @('apim', 'product', 'list', '-g', $rg, '--service-name', $name, '-o', 'json') | Out-Null
                break
            }
            '^microsoft\.app/containerapps$' {
                $d = Join-Path $base "container-apps/$safe"
                Invoke-AzToFile -Path (Join-Path $d 'show.json')      -AzArgs @('containerapp', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'revisions.json') -AzArgs @('containerapp', 'revision', 'list', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                break
            }
            '^microsoft\.app/managedenvironments$' {
                Invoke-AzToFile -Path (Join-Path $base "container-app-envs/$safe/show.json") `
                    -AzArgs @('containerapp', 'env', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                break
            }
            '^microsoft\.servicebus/namespaces$' {
                $d = Join-Path $base "servicebus/$safe"
                Invoke-AzToFile -Path (Join-Path $d 'show.json')   -AzArgs @('servicebus', 'namespace', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'queues.json') -AzArgs @('servicebus', 'queue', 'list', '-g', $rg, '--namespace-name', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'topics.json') -AzArgs @('servicebus', 'topic', 'list', '-g', $rg, '--namespace-name', $name, '-o', 'json') | Out-Null
                break
            }
            '^microsoft\.eventhub/namespaces$' {
                $d = Join-Path $base "eventhub/$safe"
                Invoke-AzToFile -Path (Join-Path $d 'show.json')   -AzArgs @('eventhubs', 'namespace', 'show', '-g', $rg, '-n', $name, '-o', 'json') | Out-Null
                Invoke-AzToFile -Path (Join-Path $d 'eventhubs.json') -AzArgs @('eventhubs', 'eventhub', 'list', '-g', $rg, '--namespace-name', $name, '-o', 'json') | Out-Null
                break
            }
        }
    }
}

function Invoke-Phase-Network {
    param([string]$OutputDir, $Ctx, [object[]]$Inventory)
    $base = Join-Path $OutputDir '06-network'

    $netTypes = @{
        'microsoft.network/virtualnetworks'       = @{ dir = 'vnet'; cmd = 'network vnet show'; extras = @(@{name = 'subnets'; cmd = 'network vnet subnet list --vnet-name' }) }
        'microsoft.network/networksecuritygroups' = @{ dir = 'nsg'; cmd = 'network nsg show'; extras = @(@{name = 'rules'; cmd = 'network nsg rule list --nsg-name' }) }
        'microsoft.network/routetables'           = @{ dir = 'route-tables'; cmd = 'network route-table show'; extras = @(@{name = 'routes'; cmd = 'network route-table route list --route-table-name' }) }
        'microsoft.network/publicipaddresses'     = @{ dir = 'public-ip'; cmd = 'network public-ip show' }
        'microsoft.network/loadbalancers'         = @{ dir = 'lb'; cmd = 'network lb show' }
        'microsoft.network/applicationgateways'   = @{ dir = 'appgw'; cmd = 'network application-gateway show' }
        'microsoft.network/privateendpoints'      = @{ dir = 'private-endpoints'; cmd = 'network private-endpoint show' }
        'microsoft.network/privatednszones'       = @{ dir = 'private-dns'; cmd = 'network private-dns zone show' }
        'microsoft.network/firewalls'             = @{ dir = 'firewall'; cmd = 'network firewall show' }
        'microsoft.network/networkinterfaces'     = @{ dir = 'nic'; cmd = 'network nic show' }
    }

    foreach ($r in ($Inventory | Sort-Object id)) {
        $t = $r.type.ToLowerInvariant()
        if (-not $netTypes.ContainsKey($t)) { continue }
        $cfg = $netTypes[$t]
        $safe = Get-SafeName "$($r.resourceGroup)__$($r.name)"
        $d = Join-Path $base "$($cfg.dir)/$safe"

        Invoke-AzToFile -Path (Join-Path $d 'show.json') -AzArgs (
            ($cfg.cmd -split ' ') + @('-g', $r.resourceGroup, '-n', $r.name, '-o', 'json')
        ) | Out-Null

        if ($cfg.ContainsKey('extras')) {
            foreach ($x in $cfg.extras) {
                $extraArgs = ($x.cmd -split ' ') + @($r.name, '-g', $r.resourceGroup, '-o', 'json')
                Invoke-AzToFile -Path (Join-Path $d "$($x.name).json") -AzArgs $extraArgs | Out-Null
            }
        }
    }

    # VNet peerings via graph
    $kqlPeer = "Resources | where type =~ 'microsoft.network/virtualnetworks' | project id, name, rg=resourceGroup, peerings=properties.virtualNetworkPeerings"
    Invoke-AzToFile -Path (Join-Path $base 'peerings.json') -AzArgs @(
        'graph', 'query', '-q', $kqlPeer, '--first', '1000', '-o', 'json'
    ) | Out-Null
}

function Invoke-Phase-Identity {
    param([string]$OutputDir, $Ctx)
    $dir = Join-Path $OutputDir '07-identity'

    # User-assigned managed identities
    Invoke-AzToFile -Path (Join-Path $dir 'user-assigned-identities.json') -AzArgs @(
        'identity', 'list', '-o', 'json'
    ) | Out-Null

    # All role assignments grouped by principal
    $all = Invoke-Az -AzArgs @(
        'role', 'assignment', 'list', '--all', '--include-inherited', '-o', 'json'
    )
    if ($all) {
        Save-Json -Path (Join-Path $dir 'all-role-assignments.json') -Object $all
        $byPrincipal = $all | Group-Object -Property principalId |
        ForEach-Object {
            [pscustomobject]@{
                principalId   = $_.Name
                principalType = ($_.Group | Select-Object -First 1).principalType
                principalName = ($_.Group | Select-Object -First 1).principalName
                assignments   = $_.Group | Sort-Object scope
            }
        } | Sort-Object principalName
        Save-Json -Path (Join-Path $dir 'by-principal.json') -Object $byPrincipal
    }
}

function Invoke-Phase-ActivityLog {
    param([string]$OutputDir, $Ctx)
    $dir = Join-Path $OutputDir '08-activity-log'
    $start = (Get-Date).ToUniversalTime().AddDays(-90).ToString('yyyy-MM-ddTHH:mm:ssZ')
    Invoke-AzToFile -Path (Join-Path $dir 'last-90d.json') -AzArgs @(
        'monitor', 'activity-log', 'list', '--start-time', $start, '--max-events', '5000', '-o', 'json'
    ) | Out-Null
}

function Invoke-Phase-Deployments {
    param([string]$OutputDir, $Ctx, [string]$ResourceGroup)
    $dir = Join-Path $OutputDir '09-deployments'

    # Subscription-level
    Invoke-AzToFile -Path (Join-Path $dir 'subscription-deployments.json') -AzArgs @(
        'deployment', 'sub', 'list', '-o', 'json'
    ) | Out-Null

    # Per-RG
    $rgList = if ($ResourceGroup) { @([pscustomobject]@{ name = $ResourceGroup }) } else {
        Invoke-Az -AzArgs @('group', 'list', '-o', 'json')
    }
    foreach ($rg in ($rgList | Sort-Object name)) {
        $d = Join-Path $dir (Get-SafeName $rg.name)
        Invoke-AzToFile -Path (Join-Path $d 'deployments.json') -AzArgs @(
            'deployment', 'group', 'list', '-g', $rg.name, '-o', 'json'
        ) | Out-Null
        Invoke-AzToFile -Path (Join-Path $d 'arm-export.json') -AzArgs @(
            'group', 'export', '--name', $rg.name, '-o', 'json'
        ) | Out-Null
    }
}
