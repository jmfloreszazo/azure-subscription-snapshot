<#
.SYNOPSIS
    Deterministic differ between two azure-subscription-snapshot snapshots.

.DESCRIPTION
    Reads two output folders produced by Invoke-AzureSnapshot.ps1 and emits a
    JSON drift report. The differ ignores volatile fields (etag, lastModified,
    provisioningState transitions) and produces a stable, line-orderable
    output suitable for `git diff` review or LLM consumption.

.PARAMETER Old
    Path to the baseline dump folder. Required.

.PARAMETER New
    Path to the current dump folder. Required.

.PARAMETER OutFile
    Where to write the drift JSON. Defaults to .\drift.json.

.EXAMPLE
    ./scripts/Compare-AzureSnapshots.ps1 -Old .\out-baseline -New .\out -OutFile .\drift.json

.NOTES
    Read-only. Never calls Azure. Pure JSON walking.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Old,
    [Parameter(Mandatory)][string]$New,
    [string]$OutFile = (Join-Path (Get-Location) 'drift.json')
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$volatileKeys = @(
    'etag', 'lastModifiedTime', 'lastModifiedBy', 'provisioningState',
    'createdTime', 'creationTime', 'lastModified', 'changedTime',
    'kubernetesVersion'  # AKS auto-bumps
)

function Read-Json {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    return Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json -Depth 100
}

function Get-InventoryMap {
    param([string]$Root)
    $invPath = Join-Path $Root '03-inventory/resources.json'
    $inv = Read-Json -Path $invPath
    if (-not $inv) { return @{} }
    $map = @{}
    foreach ($r in $inv) {
        if ($r.PSObject.Properties.Name -contains 'id' -and $r.id) {
            $map[$r.id.ToLowerInvariant()] = $r
        }
    }
    return $map
}

function Compare-Object-Tree {
    param($A, $B, [string]$Path = '$')
    $diffs = @()

    $aType = if ($null -eq $A) { 'null' } else { $A.GetType().Name }
    $bType = if ($null -eq $B) { 'null' } else { $B.GetType().Name }

    if ($aType -ne $bType) {
        $diffs += [pscustomobject]@{ path = $Path; kind = 'typeChange'; old = $A; new = $B }
        return $diffs
    }

    if ($A -is [System.Management.Automation.PSCustomObject]) {
        $aProps = $A.PSObject.Properties | ForEach-Object { $_.Name }
        $bProps = $B.PSObject.Properties | ForEach-Object { $_.Name }
        $allProps = ($aProps + $bProps) | Sort-Object -Unique
        foreach ($p in $allProps) {
            if ($volatileKeys -contains $p) { continue }
            $hasA = $aProps -contains $p
            $hasB = $bProps -contains $p
            $sub = "$Path.$p"
            if ($hasA -and -not $hasB) {
                $diffs += [pscustomobject]@{ path = $sub; kind = 'removed'; old = $A.$p; new = $null }
            } elseif (-not $hasA -and $hasB) {
                $diffs += [pscustomobject]@{ path = $sub; kind = 'added'; old = $null; new = $B.$p }
            } else {
                $diffs += Compare-Object-Tree -A $A.$p -B $B.$p -Path $sub
            }
        }
        return $diffs
    }

    if ($A -is [System.Collections.IList]) {
        if ($A.Count -ne $B.Count) {
            $diffs += [pscustomobject]@{ path = $Path; kind = 'arrayLength'; old = $A.Count; new = $B.Count }
        }
        $min = [Math]::Min($A.Count, $B.Count)
        for ($i = 0; $i -lt $min; $i++) {
            $diffs += Compare-Object-Tree -A $A[$i] -B $B[$i] -Path "$Path[$i]"
        }
        return $diffs
    }

    if ($A -ne $B) {
        $diffs += [pscustomobject]@{ path = $Path; kind = 'valueChange'; old = $A; new = $B }
    }
    return $diffs
}

function Get-RiskTag {
    param($Diff)
    $p = $Diff.path
    $newV = $Diff.new
    if ($p -match 'publicNetworkAccess$' -and $newV -eq 'Enabled') { return 'breaking' }
    if ($p -match 'allowSharedKeyAccess$' -and $newV -eq $true) { return 'breaking' }
    if ($p -match 'roleDefinitionId$' -and $newV -match 'Owner|Contributor') { return 'breaking' }
    if ($p -match 'sourceAddressPrefix$' -and $newV -eq '*') { return 'breaking' }
    if ($p -match 'minimumTlsVersion$') { return 'risky' }
    if ($p -match 'sku\.name$') { return 'risky' }
    if ($p -match 'retentionInDays$' -or $p -match 'softDeleteRetentionInDays$') { return 'risky' }
    if ($p -match 'tags\.') { return 'safe' }
    return 'review'
}

# ----- main -----

if (-not (Test-Path -LiteralPath $Old -PathType Container)) { throw "Old folder not found: $Old" }
if (-not (Test-Path -LiteralPath $New -PathType Container)) { throw "New folder not found: $New" }

$oldMan = Read-Json (Join-Path $Old '_manifest.json')
$newMan = Read-Json (Join-Path $New '_manifest.json')

if (-not $oldMan -or -not $newMan) { throw 'Both snapshots must contain _manifest.json' }
if ($oldMan.subscriptionId -ne $newMan.subscriptionId) {
    throw "Snapshots target different subscriptions: $($oldMan.subscriptionId) vs $($newMan.subscriptionId)"
}

$oldInv = Get-InventoryMap -Root $Old
$newInv = Get-InventoryMap -Root $New

$added   = @($newInv.Keys | Where-Object { -not $oldInv.ContainsKey($_) } | Sort-Object)
$removed = @($oldInv.Keys | Where-Object { -not $newInv.ContainsKey($_) } | Sort-Object)
$common  = @($oldInv.Keys | Where-Object {  $newInv.ContainsKey($_) } | Sort-Object)

$detailDir = '04-resources/details'
$modified = @()
foreach ($id in $common) {
    # safe filename mirrors lib\Common.ps1 _SafeFileName
    $safe = ($id -replace '[\\/:*?"<>|]', '_') -replace '/', '_'
    $oldFile = Join-Path $Old "$detailDir/$safe.json"
    $newFile = Join-Path $New "$detailDir/$safe.json"
    if (-not (Test-Path -LiteralPath $oldFile) -or -not (Test-Path -LiteralPath $newFile)) { continue }
    $oldDoc = Read-Json $oldFile
    $newDoc = Read-Json $newFile
    $diffs = @(Compare-Object-Tree -A $oldDoc -B $newDoc)
    if ($diffs.Count -gt 0) {
        $tagged = $diffs | ForEach-Object {
            $r = Get-RiskTag -Diff $_
            [pscustomobject]@{ path = $_.path; kind = $_.kind; risk = $r; old = $_.old; new = $_.new }
        }
        $modified += [pscustomobject]@{
            id      = $id
            type    = $newInv[$id].type
            name    = $newInv[$id].name
            changes = $tagged
        }
    }
}

$report = [ordered]@{
    schemaVersion = '1.0'
    subscriptionId = $newMan.subscriptionId
    baselineUtc    = $oldMan.generatedAtUtc
    currentUtc     = $newMan.generatedAtUtc
    summary = [ordered]@{
        added    = $added.Count
        removed  = $removed.Count
        modified = $modified.Count
    }
    added    = $added    | ForEach-Object { $newInv[$_] | Select-Object id, name, type, location }
    removed  = $removed  | ForEach-Object { $oldInv[$_] | Select-Object id, name, type, location }
    modified = $modified
}

$json = $report | ConvertTo-Json -Depth 100
[System.IO.File]::WriteAllText($OutFile, $json, [System.Text.UTF8Encoding]::new($false))
Write-Host "Drift report: $OutFile"
Write-Host ("Added: {0}  Removed: {1}  Modified: {2}" -f $added.Count, $removed.Count, $modified.Count)
