#requires -Version 7.0
<#
.SYNOPSIS
  Deploy the azure-subscription-snapshot demo workload (subscription-scope Bicep).

.PARAMETER Location
  Azure region. Default: westeurope.

.PARAMETER ResourceGroupName
  Resource group name. Default: rg-azure-snapshot-demo.

.PARAMETER SqlAdminObjectId
  Object id (Entra ID) for the SQL AAD admin. Required.

.PARAMETER SqlAdminLogin
  UPN or group display name for the SQL AAD admin. Required.

.PARAMETER WhatIf
  Run az deployment sub what-if instead of create.

.EXAMPLE
  $me = az ad signed-in-user show --query id -o tsv
  $upn = az ad signed-in-user show --query userPrincipalName -o tsv
  ./demo/Deploy-Demo.ps1 -SqlAdminObjectId $me -SqlAdminLogin $upn
#>
[CmdletBinding()]
param(
    [string]$Location = 'westeurope',
    [string]$SqlLocation,
    [string]$ResourceGroupName = 'rg-azure-snapshot-demo',
    [Parameter(Mandatory)][string]$SqlAdminObjectId,
    [Parameter(Mandatory)][string]$SqlAdminLogin,
    [switch]$WhatIf
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0

if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw 'az CLI not found' }

$here = $PSScriptRoot
$bicepFile = Join-Path $here 'main.bicep'
$deployName = "azuresnapshot-demo-$(Get-Date -Format 'yyyyMMdd-HHmmss')"

$cmd = @(
    'deployment', 'sub'
    ($WhatIf ? 'what-if' : 'create')
    '-l', $Location
    '-n', $deployName
    '-f', $bicepFile
    '--parameters'
    "location=$Location"
    "resourceGroupName=$ResourceGroupName"
    "sqlAdminObjectId=$SqlAdminObjectId"
    "sqlAdminLogin=$SqlAdminLogin"
)
if ($SqlLocation) { $cmd += "sqlLocation=$SqlLocation" }

Write-Host "Running: az $($cmd -join ' ')" -ForegroundColor Cyan
& az @cmd
if ($LASTEXITCODE -ne 0) { throw "Deployment failed (exit $LASTEXITCODE)" }

if (-not $WhatIf) {
    Write-Host ""
    Write-Host "Demo deployed to RG '$ResourceGroupName' in '$Location'." -ForegroundColor Green
    Write-Host "Now run:" -ForegroundColor Green
    Write-Host "  ../Invoke-AzureSnapshot.ps1 -ResourceGroup $ResourceGroupName -OutputDir ../out -GenerateReport"
}
