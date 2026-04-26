#requires -Version 7.0
<#
.SYNOPSIS
  Compatibility wrapper for Compare-AzureSnapshots.ps1.

.DESCRIPTION
  The project was renamed to Azure Subscription Snapshot. Use
  Compare-AzureSnapshots.ps1 for new automation. This wrapper forwards all
  parameters to the new differ.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Old,
    [Parameter(Mandatory)][string]$New,
    [string]$OutFile = (Join-Path (Get-Location) 'drift.json')
)

Write-Warning 'Compare-AzureDumps.ps1 is deprecated. Use Compare-AzureSnapshots.ps1 instead.'
& (Join-Path $PSScriptRoot 'Compare-AzureSnapshots.ps1') -Old $Old -New $New -OutFile $OutFile