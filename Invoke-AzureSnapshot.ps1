#requires -Version 7.0
<#
.SYNOPSIS
  Complete deterministic dump of an Azure subscription.

.DESCRIPTION
  Exhaustive inventory: resources, configuration, RBAC, identities, policies,
  locks, deployments, networking, diagnostics, per-service. Builds a relationship
  graph, Mermaid diagrams, and a self-contained HTML report.

.PARAMETER OutputDir
  Output directory. Created if missing. Existing content is preserved.

.PARAMETER SubscriptionId
  GUID or name. If omitted, uses the current az context.

.PARAMETER ResourceGroup
  Limit the dump to a single resource group. If omitted, the whole subscription.

.PARAMETER IncludeSensitive
  Include app settings, connection strings, and extended secret metadata.
  Key Vault secret values are never exported.

.PARAMETER GenerateReport
  Generate Mermaid diagrams and the HTML report.

.PARAMETER SkipServiceSpecific
  Skip the per-service extraction phase (faster).

.PARAMETER MaxParallel
  Concurrent calls to Azure. Default 8.

.EXAMPLE
  ./Invoke-AzureSnapshot.ps1 -OutputDir .\out -GenerateReport
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$OutputDir,

    [string]$SubscriptionId,
    [string]$ResourceGroup,
    [switch]$IncludeSensitive,
    [switch]$GenerateReport,
    [switch]$SkipServiceSpecific,
    [int]$MaxParallel = 8
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0

# ---- bootstrap ----
$script:Root = $PSScriptRoot
. (Join-Path $Root 'lib/Common.ps1')
. (Join-Path $Root 'lib/Collectors.ps1')
. (Join-Path $Root 'lib/Graph.ps1')
. (Join-Path $Root 'lib/Report.ps1')

Initialize-Dump -OutputDir $OutputDir
Write-Phase "0  Pre-flight checks"

Test-Tool -Name 'az' -VersionArg '--version'
$ctx = Resolve-AzContext -SubscriptionId $SubscriptionId
$script:Ctx = $ctx
Write-Host "  Subscription : $($ctx.SubscriptionId)  ($($ctx.SubscriptionName))"
Write-Host "  Tenant       : $($ctx.TenantId)"
Write-Host "  ResourceGroup: $(if ($ResourceGroup) { $ResourceGroup } else { '<all>' })"
Write-Host "  Output       : $OutputDir"

$manifest = [ordered]@{
    generatedAtUtc   = (Get-Date).ToUniversalTime().ToString('o')
    tool             = 'azure-subscription-snapshot'
    version          = '1.0.0'
    subscriptionId   = $ctx.SubscriptionId
    subscriptionName = $ctx.SubscriptionName
    tenantId         = $ctx.TenantId
    resourceGroup    = $ResourceGroup
    includeSensitive = [bool]$IncludeSensitive
    scope            = if ($ResourceGroup) { 'resource-group' } else { 'subscription' }
    maxParallel      = $MaxParallel
}
Save-Json -Path (Join-Path $OutputDir '_manifest.json') -Object $manifest

# ---- phases ----
Write-Phase "1  Subscription context"
Invoke-Phase-Context -OutputDir $OutputDir -Ctx $ctx

Write-Phase "2  Subscription-level RBAC, policies, locks"
Invoke-Phase-Subscription -OutputDir $OutputDir -Ctx $ctx

Write-Phase "3  Resource Groups"
Invoke-Phase-ResourceGroups -OutputDir $OutputDir -Ctx $ctx -ResourceGroup $ResourceGroup

Write-Phase "4  Inventory (Azure Resource Graph)"
$inventory = Invoke-Phase-Inventory -OutputDir $OutputDir -Ctx $ctx -ResourceGroup $ResourceGroup
Write-Host "  Discovered: $($inventory.Count) resources"

Write-Phase "5  Per-resource detail (parallel: $MaxParallel)"
Invoke-Phase-ResourceDetails -OutputDir $OutputDir -Ctx $ctx -Inventory $inventory -MaxParallel $MaxParallel

if (-not $SkipServiceSpecific) {
    Write-Phase "6  Service-specific extraction"
    Invoke-Phase-ServiceSpecific -OutputDir $OutputDir -Ctx $ctx -Inventory $inventory -IncludeSensitive:$IncludeSensitive
}
else {
    Write-Host "  (skipped)"
}

Write-Phase "7  Networking topology"
Invoke-Phase-Network -OutputDir $OutputDir -Ctx $ctx -Inventory $inventory

Write-Phase "8  Identities / role assignments by principal"
Invoke-Phase-Identity -OutputDir $OutputDir -Ctx $ctx

Write-Phase "9  Activity log (last 90 days)"
Invoke-Phase-ActivityLog -OutputDir $OutputDir -Ctx $ctx

Write-Phase "10 Deployments / ARM export"
Invoke-Phase-Deployments -OutputDir $OutputDir -Ctx $ctx -ResourceGroup $ResourceGroup

Write-Phase "11 Relationship graph"
$graph = Build-RelationshipGraph -OutputDir $OutputDir -Inventory $inventory
Write-Host "  Nodes: $($graph.Nodes.Count)  Edges: $($graph.Edges.Count)"

if ($GenerateReport) {
    Write-Phase "12 Mermaid diagrams"
    Build-MermaidDiagrams -OutputDir $OutputDir -Graph $graph -Inventory $inventory

    Write-Phase "13 HTML report"
    Build-HtmlReport -OutputDir $OutputDir -Manifest $manifest -Graph $graph -Inventory $inventory
}

Write-Phase "Done"
Write-Host ""
Write-Host "Output: $OutputDir" -ForegroundColor Green
if ($GenerateReport) {
    Write-Host "Report: $(Join-Path $OutputDir '12-report/report.html')" -ForegroundColor Green
}
$failed = Join-Path $OutputDir '_errors.log'
if ((Test-Path $failed) -and (Get-Item $failed).Length -gt 0) {
    Write-Host "Errors: $failed (review it)" -ForegroundColor Yellow
}
