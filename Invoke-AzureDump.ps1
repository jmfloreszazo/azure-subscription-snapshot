#requires -Version 7.0
<#
.SYNOPSIS
  Compatibility wrapper for Invoke-AzureSnapshot.ps1.

.DESCRIPTION
  The project was renamed to Azure Subscription Snapshot. Use
  Invoke-AzureSnapshot.ps1 for new automation. This wrapper forwards all
  parameters to the new entrypoint.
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

$argsToForward = @{
    OutputDir = $OutputDir
    MaxParallel = $MaxParallel
}
if ($SubscriptionId) { $argsToForward.SubscriptionId = $SubscriptionId }
if ($ResourceGroup) { $argsToForward.ResourceGroup = $ResourceGroup }
if ($IncludeSensitive) { $argsToForward.IncludeSensitive = $true }
if ($GenerateReport) { $argsToForward.GenerateReport = $true }
if ($SkipServiceSpecific) { $argsToForward.SkipServiceSpecific = $true }

Write-Warning 'Invoke-AzureDump.ps1 is deprecated. Use Invoke-AzureSnapshot.ps1 instead.'
& (Join-Path $PSScriptRoot 'Invoke-AzureSnapshot.ps1') @argsToForward