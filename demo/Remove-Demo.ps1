#requires -Version 7.0
<#
.SYNOPSIS
  Tear down the azure-subscription-snapshot demo workload.

.DESCRIPTION
  Removes the CanNotDelete lock, deletes the resource group, and purges
  the Key Vault (purge protection is enabled in the demo).

.PARAMETER ResourceGroupName
  Resource group name. Default: rg-azure-snapshot-demo.

.PARAMETER Location
  Region used to purge the Key Vault. Default: westeurope.

.PARAMETER Force
  Skip confirmation.
#>
[CmdletBinding()]
param(
    [string]$ResourceGroupName = 'rg-azure-snapshot-demo',
    [string]$Location = 'westeurope',
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0

if (-not $Force) {
    $ans = Read-Host "Delete RG '$ResourceGroupName' and purge its Key Vault? (yes/no)"
    if ($ans -ne 'yes') { Write-Host 'Aborted.'; return }
}

# Remove lock
Write-Host "Removing demo lock..." -ForegroundColor Cyan
$locks = az lock list --resource-group $ResourceGroupName -o json | ConvertFrom-Json
foreach ($l in $locks) {
    az lock delete --ids $l.id | Out-Null
    Write-Host "  removed lock $($l.name)"
}

# Capture KV names before deleting RG
$kvs = az keyvault list -g $ResourceGroupName --query "[].name" -o tsv 2>$null

Write-Host "Deleting resource group..." -ForegroundColor Cyan
az group delete -n $ResourceGroupName --yes --no-wait
Write-Host "  delete initiated (running in background)"

# Wait then purge KVs
if ($kvs) {
    Write-Host "Waiting briefly before KV purge..."
    Start-Sleep -Seconds 30
    foreach ($kv in $kvs) {
        Write-Host "Purging Key Vault $kv ..." -ForegroundColor Cyan
        az keyvault purge -n $kv --location $Location 2>$null
    }
}

Write-Host "Done." -ForegroundColor Green
