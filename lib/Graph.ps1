# Relationship graph + Mermaid diagram generation.

function Build-RelationshipGraph {
    param(
        [string]$OutputDir,
        [object[]]$Inventory
    )
    $dir = Join-Path $OutputDir '10-graph'

    $nodes = @{}
    $edges = New-Object System.Collections.Generic.List[object]

    function _AddNode {
        param($Id, $Label, $Type, $Group)
        if (-not $Id) { return }
        if (-not $nodes.ContainsKey($Id)) {
            $nodes[$Id] = [pscustomobject]@{
                id    = $Id
                label = $Label
                type  = $Type
                group = $Group
            }
        }
    }

    function _AddEdge {
        param($From, $To, $Kind)
        if (-not $From -or -not $To) { return }
        $script:edges.Add([pscustomobject]@{
                from = $From; to = $To; kind = $Kind
            }) | Out-Null
    }

    $script:edges = $edges

    # Seed nodes from inventory
    foreach ($r in $Inventory) {
        _AddNode -Id $r.id -Label $r.name -Type $r.type -Group $r.resourceGroup
    }

    # Walk per-resource detail JSON to find references (id properties)
    $detailsDir = Join-Path $OutputDir '04-resources/details'
    if (Test-Path $detailsDir) {
        $files = Get-ChildItem -Path $detailsDir -Filter *.json -File | Sort-Object Name
        foreach ($f in $files) {
            try { $obj = Get-Content $f.FullName -Raw | ConvertFrom-Json -Depth 64 } catch { continue }
            if (-not $obj) { continue }
            $sourceId = $obj.id
            if (-not $sourceId) { continue }
            $refs = _FindIdReferences -Object $obj -Self $sourceId
            foreach ($ref in $refs) {
                _AddEdge -From $sourceId -To $ref.target -Kind $ref.kind
            }
        }
    }

    $nodeArr = $nodes.Values | Sort-Object id
    $edgeArr = $edges | Sort-Object from, to, kind -Unique

    Save-Json -Path (Join-Path $dir 'nodes.json') -Object $nodeArr
    Save-Json -Path (Join-Path $dir 'edges.json') -Object $edgeArr

    return [pscustomobject]@{ Nodes = $nodeArr; Edges = $edgeArr }
}

function _FindIdReferences {
    param($Object, [string]$Self, [int]$Depth = 0, [string]$Path = '')
    $out = New-Object System.Collections.Generic.List[object]
    if ($Depth -gt 15 -or $null -eq $Object) { return $out }

    if ($Object -is [string]) {
        if ($Object -match '^/subscriptions/[^/]+/(resourceGroups|providers)/.+' -and $Object -ne $Self) {
            $kind = ($Path -replace '.*\.', '') -replace '\[\d+\]', ''
            if (-not $kind) { $kind = 'ref' }
            $out.Add([pscustomobject]@{ target = $Object; kind = $kind }) | Out-Null
        }
        return $out
    }

    if ($Object -is [System.Collections.IEnumerable] -and $Object -isnot [string]) {
        $i = 0
        foreach ($item in $Object) {
            $sub = _FindIdReferences -Object $item -Self $Self -Depth ($Depth + 1) -Path "$Path[$i]"
            foreach ($s in $sub) { $out.Add($s) | Out-Null }
            $i++
        }
        return $out
    }

    if ($Object.PSObject -and $Object.PSObject.Properties) {
        foreach ($p in $Object.PSObject.Properties) {
            $sub = _FindIdReferences -Object $p.Value -Self $Self -Depth ($Depth + 1) -Path "$Path.$($p.Name)"
            foreach ($s in $sub) { $out.Add($s) | Out-Null }
        }
    }
    return $out
}

function Build-MermaidDiagrams {
    param(
        [string]$OutputDir,
        $Graph,
        [object[]]$Inventory
    )
    $dir = Join-Path $OutputDir '11-diagrams'

    Save-Text -Path (Join-Path $dir 'architecture.mmd') -Text (_BuildArchitectureMermaid -Graph $Graph)
    Save-Text -Path (Join-Path $dir 'network.mmd')      -Text (_BuildNetworkMermaid -Inventory $Inventory)
    Save-Text -Path (Join-Path $dir 'identity.mmd')     -Text (_BuildIdentityMermaid -OutputDir $OutputDir)
    Save-Text -Path (Join-Path $dir 'types.mmd')        -Text (_BuildTypeSummaryMermaid -Inventory $Inventory)
}

function _SanitizeId {
    param([string]$Id)
    if (-not $Id) { return 'n_unknown' }
    $h = [System.Security.Cryptography.MD5]::Create().ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Id))
    return 'n_' + ( -join ($h[0..5] | ForEach-Object { $_.ToString('x2') }))
}

function _ShortType {
    param([string]$Type)
    if (-not $Type) { return 'res' }
    $parts = $Type.Split('/')
    return $parts[-1]
}

function _BuildArchitectureMermaid {
    param($Graph)
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine('flowchart LR')
    [void]$sb.AppendLine('  classDef rg fill:#eef,stroke:#557,stroke-width:1px;')
    [void]$sb.AppendLine('  classDef res fill:#fff,stroke:#888;')

    $byGroup = $Graph.Nodes | Group-Object -Property group | Sort-Object Name
    foreach ($g in $byGroup) {
        $sgId = _SanitizeId "rg::$($g.Name)"
        [void]$sb.AppendLine("  subgraph $sgId[`"RG: $($g.Name)`"]")
        foreach ($n in ($g.Group | Sort-Object id)) {
            $nid = _SanitizeId $n.id
            $stype = _ShortType $n.type
            $label = "$($n.label)\n[$stype]" -replace '"', "'"
            [void]$sb.AppendLine("    $nid[`"$label`"]:::res")
        }
        [void]$sb.AppendLine('  end')
        [void]$sb.AppendLine("  class $sgId rg")
    }

    # Filter edges: only between nodes we know
    $known = @{}
    foreach ($n in $Graph.Nodes) { $known[$n.id] = $true }
    $rendered = @{}
    foreach ($e in $Graph.Edges) {
        if (-not $known.ContainsKey($e.from)) { continue }
        if (-not $known.ContainsKey($e.to)) { continue }
        if ($e.from -eq $e.to) { continue }
        $key = "$($e.from)::$($e.to)"
        if ($rendered.ContainsKey($key)) { continue }
        $rendered[$key] = $true
        $a = _SanitizeId $e.from
        $b = _SanitizeId $e.to
        [void]$sb.AppendLine("  $a --> $b")
    }
    return $sb.ToString()
}

function _BuildNetworkMermaid {
    param([object[]]$Inventory)
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine('flowchart TB')
    [void]$sb.AppendLine('  classDef vnet fill:#dfe,stroke:#393;')
    [void]$sb.AppendLine('  classDef subnet fill:#fff,stroke:#666;')
    [void]$sb.AppendLine('  classDef nsg fill:#fed,stroke:#a63;')
    [void]$sb.AppendLine('  classDef pe fill:#eef,stroke:#447;')

    $vnets = $Inventory | Where-Object { $_.type -ieq 'microsoft.network/virtualnetworks' } | Sort-Object id
    foreach ($v in $vnets) {
        $vid = _SanitizeId $v.id
        [void]$sb.AppendLine("  subgraph $vid[`"VNet: $($v.name)`"]")
        $subnets = @()
        if ($v.properties -and (Get-Member -InputObject $v.properties -Name subnets -ErrorAction SilentlyContinue)) { $subnets = $v.properties.subnets }
        foreach ($s in $subnets) {
            $sid = _SanitizeId "$($v.id)/subnets/$($s.name)"
            $cidr = if (Get-Member -InputObject $s.properties -Name addressPrefix -ErrorAction SilentlyContinue) { $s.properties.addressPrefix } else { '' }
            [void]$sb.AppendLine("    $sid[`"$($s.name)\n$cidr`"]:::subnet")
            $nsgRef = $null
            if (Get-Member -InputObject $s.properties -Name networkSecurityGroup -ErrorAction SilentlyContinue) { $nsgRef = $s.properties.networkSecurityGroup }
            if ($nsgRef -and (Get-Member -InputObject $nsgRef -Name id -ErrorAction SilentlyContinue) -and $nsgRef.id) {
                $nsgId = _SanitizeId $nsgRef.id
                [void]$sb.AppendLine("    $nsgId{`"NSG`"}:::nsg")
                [void]$sb.AppendLine("    $sid --- $nsgId")
            }
        }
        [void]$sb.AppendLine('  end')
        [void]$sb.AppendLine("  class $vid vnet")
    }

    $peerings = $Inventory | Where-Object { $_.type -ieq 'microsoft.network/virtualnetworks' }
    foreach ($v in $peerings) {
        if (-not (Get-Member -InputObject $v.properties -Name virtualNetworkPeerings -ErrorAction SilentlyContinue)) { continue }
        if (-not $v.properties.virtualNetworkPeerings) { continue }
        foreach ($p in $v.properties.virtualNetworkPeerings) {
            if (-not (Get-Member -InputObject $p.properties -Name remoteVirtualNetwork -ErrorAction SilentlyContinue)) { continue }
            if (-not $p.properties.remoteVirtualNetwork -or -not $p.properties.remoteVirtualNetwork.id) { continue }
            $a = _SanitizeId $v.id
            $b = _SanitizeId $p.properties.remoteVirtualNetwork.id
            [void]$sb.AppendLine("  $a -. peering .-> $b")
        }
    }

    $pes = $Inventory | Where-Object { $_.type -ieq 'microsoft.network/privateendpoints' } | Sort-Object id
    foreach ($pe in $pes) {
        $peId = _SanitizeId $pe.id
        [void]$sb.AppendLine("  $peId([`"PE: $($pe.name)`"]):::pe")
        $peSubnet = $null
        if (Get-Member -InputObject $pe.properties -Name subnet -ErrorAction SilentlyContinue) { $peSubnet = $pe.properties.subnet }
        if ($peSubnet -and (Get-Member -InputObject $peSubnet -Name id -ErrorAction SilentlyContinue) -and $peSubnet.id) {
            $sid = _SanitizeId $peSubnet.id
            [void]$sb.AppendLine("  $sid --> $peId")
        }
        $plsConns = $null
        if (Get-Member -InputObject $pe.properties -Name privateLinkServiceConnections -ErrorAction SilentlyContinue) { $plsConns = $pe.properties.privateLinkServiceConnections }
        if ($plsConns) {
            foreach ($c in $plsConns) {
                if ((Get-Member -InputObject $c.properties -Name privateLinkServiceId -ErrorAction SilentlyContinue) -and $c.properties.privateLinkServiceId) {
                    $b = _SanitizeId $c.properties.privateLinkServiceId
                    [void]$sb.AppendLine("  $peId --> $b")
                }
            }
        }
    }
    return $sb.ToString()
}

function _BuildIdentityMermaid {
    param([string]$OutputDir)
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine('flowchart LR')
    [void]$sb.AppendLine('  classDef user fill:#def,stroke:#369;')
    [void]$sb.AppendLine('  classDef sp fill:#fed,stroke:#a63;')
    [void]$sb.AppendLine('  classDef mi fill:#dfe,stroke:#393;')
    [void]$sb.AppendLine('  classDef scope fill:#fff,stroke:#888;')

    $byPath = Join-Path $OutputDir '07-identity/by-principal.json'
    if (-not (Test-Path $byPath)) { return $sb.ToString() }
    $data = Get-Content $byPath -Raw | ConvertFrom-Json -Depth 64
    if (-not $data) { return $sb.ToString() }

    foreach ($p in ($data | Sort-Object principalName)) {
        $prnId = _SanitizeId "principal::$($p.principalId)"
        $cls = switch ($p.principalType) { 'User' { 'user' } 'ServicePrincipal' { 'sp' } 'ManagedIdentity' { 'mi' } default { 'sp' } }
        $label = "$($p.principalName)\n[$($p.principalType)]" -replace '"', "'"
        [void]$sb.AppendLine("  $prnId([`"$label`"]):::$cls")

        $scopes = $p.assignments | Group-Object scope
        foreach ($s in $scopes) {
            $sid = _SanitizeId "scope::$($s.Name)"
            $shortScope = ($s.Name -split '/') | Select-Object -Last 2
            $lab = ($shortScope -join '/') -replace '"', "'"
            [void]$sb.AppendLine("  $sid[`"$lab`"]:::scope")
            $roles = ($s.Group.roleDefinitionName | Sort-Object -Unique) -join ', '
            [void]$sb.AppendLine("  $prnId -- `"$roles`" --> $sid")
        }
    }
    return $sb.ToString()
}

function _BuildTypeSummaryMermaid {
    param([object[]]$Inventory)
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine('pie showData')
    [void]$sb.AppendLine('  title Resources by type')
    $g = $Inventory | Group-Object type | Sort-Object Count -Descending | Select-Object -First 15
    foreach ($x in $g) {
        $name = ($x.Name -replace '"', "'")
        [void]$sb.AppendLine("  `"$name`" : $($x.Count)")
    }
    return $sb.ToString()
}
