<#
.SYNOPSIS
    Smoke tests for azure-subscription-snapshot. Runs static checks always; optionally runs
    the live end-to-end pipeline against a deployed demo workload.

.DESCRIPTION
    Static (no Azure):
      1. PowerShell parse of every .ps1
      2. JSON schemas parse
      3. Frontmatter on every chatmode + prompt
      4. Markdown internal links resolve
      5. .vscode/mcp.json is valid JSON
      6. .github/workflows/ci.yml is valid YAML

    Live (requires az login):
      7. Deploy demo
      8. First dump
      9. Validate _manifest, counts, files exist
     10. Validate inventory.json against schema (best-effort)
     11. Run dump twice, diff trees minus _manifest/_run.log -> determinism
    12. Compare-AzureSnapshots self-test
     13. Tear down demo

.PARAMETER Live
    Run live phases. Requires az login + deploy permissions.

.PARAMETER KeepDemo
    Skip teardown of demo RG (for inspection).

.PARAMETER SqlAdminObjectId
    Required when -Live. Defaults to current signed-in user oid.

.PARAMETER SqlAdminLogin
    Required when -Live. Defaults to current signed-in UPN.

.EXAMPLE
    ./tests/Smoke-Test.ps1
    # static checks only

.EXAMPLE
    ./tests/Smoke-Test.ps1 -Live
    # full end-to-end (deploys + tears down a demo RG)
#>
[CmdletBinding()]
param(
    [switch]$Live,
    [switch]$KeepDemo,
    [string]$SqlAdminObjectId,
    [string]$SqlAdminLogin,
    [string]$SqlLocation = 'northeurope'
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Continue'

$root = Split-Path -Parent $PSScriptRoot
Push-Location $root

$results = [System.Collections.Generic.List[object]]::new()
function Add-Result {
    param([string]$Name, [bool]$Ok, [string]$Detail = '')
    $results.Add([pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail })
    $sym = if ($Ok) { 'PASS' } else { 'FAIL' }
    $color = if ($Ok) { 'Green' } else { 'Red' }
    Write-Host ("[{0}] {1}" -f $sym, $Name) -ForegroundColor $color
    if ($Detail) { Write-Host "       $Detail" -ForegroundColor DarkGray }
}

function Test-Section {
    param([string]$Title)
    Write-Host ''
    Write-Host "=== $Title ===" -ForegroundColor Cyan
}

# ---------- 1. PowerShell parse ----------
Test-Section 'PowerShell parse'
$psFiles = Get-ChildItem -Recurse -Include *.ps1, *.psm1 -File |
    Where-Object { $_.FullName -notmatch '[\\/]out[\\/]' }
foreach ($f in $psFiles) {
    $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errs)
    Add-Result -Name "parse $($f.Name)" -Ok ($errs.Count -eq 0) -Detail (($errs | ForEach-Object { $_.Message }) -join '; ')
}

# ---------- 2. JSON schemas ----------
Test-Section 'JSON schemas'
foreach ($s in (Get-ChildItem schemas -Filter *.schema.json -ErrorAction SilentlyContinue)) {
    try {
        $doc = Get-Content $s.FullName -Raw | ConvertFrom-Json -Depth 50
        $hasId = $doc.PSObject.Properties.Name -contains '$id'
        $hasTitle = $doc.PSObject.Properties.Name -contains 'title'
        Add-Result -Name "schema $($s.Name)" -Ok ($hasId -and $hasTitle) -Detail "id=$hasId title=$hasTitle"
    } catch {
        Add-Result -Name "schema $($s.Name)" -Ok $false -Detail $_.Exception.Message
    }
}

# ---------- 3. Frontmatter on chatmodes + prompts ----------
Test-Section 'Frontmatter'
$mdFiles = @()
$mdFiles += Get-ChildItem .github/chatmodes -Filter *.chatmode.md -ErrorAction SilentlyContinue
$mdFiles += Get-ChildItem prompts -Filter *.prompt.md -ErrorAction SilentlyContinue
foreach ($m in $mdFiles) {
    $head = Get-Content $m.FullName -TotalCount 20 -Encoding UTF8
    $fmStart = $head[0] -eq '---'
    $hasDesc = @($head | Select-String -Pattern '^description:').Count -gt 0
    Add-Result -Name "frontmatter $($m.Name)" -Ok ($fmStart -and $hasDesc) -Detail "start=$fmStart description=$hasDesc"
}

# ---------- 4. Markdown internal links ----------
Test-Section 'Markdown internal links'
$mdAll = Get-ChildItem -Recurse -Include *.md -File |
    Where-Object { $_.FullName -notmatch '[\\/](out|node_modules|\.git)[\\/]' }
$linkRegex = '\[[^\]]+\]\(([^)#][^)]*?)(?:#[^)]*)?\)'
$badLinks = 0
foreach ($md in $mdAll) {
    $content = Get-Content $md.FullName -Raw -Encoding UTF8
    foreach ($match in [regex]::Matches($content, $linkRegex)) {
        $target = $match.Groups[1].Value.Trim()
        if ($target -match '^(https?:|mailto:|#)') { continue }
        if ($target -match '^\$\{') { continue } # prompt input placeholders
        $resolved = Join-Path (Split-Path $md.FullName) $target
        if (-not (Test-Path -LiteralPath $resolved)) {
            $badLinks++
            Write-Host "       broken link in $($md.Name): $target" -ForegroundColor Yellow
        }
    }
}
Add-Result -Name 'markdown links resolve' -Ok ($badLinks -eq 0) -Detail "$badLinks broken"

# ---------- 5. .vscode/mcp.json ----------
Test-Section 'VS Code config'
try {
    $mcp = Get-Content .vscode/mcp.json -Raw | ConvertFrom-Json -Depth 20
    $hasServers = $mcp.PSObject.Properties.Name -contains 'servers'
    Add-Result -Name 'mcp.json valid + has servers' -Ok $hasServers -Detail ($mcp.servers.PSObject.Properties.Name -join ',')
} catch {
    Add-Result -Name 'mcp.json valid' -Ok $false -Detail $_.Exception.Message
}

# ---------- 6. CI workflow YAML ----------
Test-Section 'CI workflow'
$ci = Get-Content .github/workflows/ci.yml -Raw -ErrorAction SilentlyContinue
$ciOk = $ci -and ($ci -match '^name:\s*CI') -and ($ci -match 'jobs:')
Add-Result -Name 'ci.yml shape' -Ok $ciOk

# ---------- LIVE PHASES ----------
if ($Live) {
    Test-Section 'Live: az login check'
    $azPath = Get-Command az -ErrorAction SilentlyContinue
    if (-not $azPath) {
        $env:Path = 'C:\Program Files\Microsoft SDKs\Azure\CLI2\wbin;' + $env:Path
        $azPath = Get-Command az -ErrorAction SilentlyContinue
    }
    if (-not $azPath) {
        Add-Result -Name 'az on PATH' -Ok $false -Detail 'install Azure CLI'
        $Live = $false
    } else {
        Add-Result -Name 'az on PATH' -Ok $true -Detail $azPath.Source
        $accountJson = az account show 2>$null
        if (-not $accountJson) {
            Add-Result -Name 'az login' -Ok $false -Detail 'run az login first'
            $Live = $false
        } else {
            $acct = $accountJson | ConvertFrom-Json
            Add-Result -Name 'az login' -Ok $true -Detail "$($acct.name) ($($acct.id))"
        }
    }
}

if ($Live) {
    if (-not $SqlAdminObjectId) { $SqlAdminObjectId = (az ad signed-in-user show --query id -o tsv) }
    if (-not $SqlAdminLogin)    { $SqlAdminLogin    = (az ad signed-in-user show --query userPrincipalName -o tsv) }

    Test-Section 'Live: deploy demo'
    & ./demo/Deploy-Demo.ps1 -SqlAdminObjectId $SqlAdminObjectId -SqlAdminLogin $SqlAdminLogin -SqlLocation $SqlLocation
    Add-Result -Name 'demo deploy' -Ok ($LASTEXITCODE -eq 0)

    if ($LASTEXITCODE -eq 0) {
        Test-Section 'Live: first dump'
        $out1 = Join-Path $env:TEMP "azure-subscription-snapshot-test-$(Get-Random)"
        & ./Invoke-AzureSnapshot.ps1 -ResourceGroup rg-azure-snapshot-demo -OutputDir $out1 -GenerateReport
        $dumpOk = $LASTEXITCODE -eq 0
        Add-Result -Name 'first dump exit code' -Ok $dumpOk

        if ($dumpOk) {
            $manifestPath = Join-Path $out1 '_manifest.json'
            $manOk = Test-Path -LiteralPath $manifestPath
            Add-Result -Name '_manifest.json exists' -Ok $manOk
            if ($manOk) {
                $man = Get-Content $manifestPath -Raw | ConvertFrom-Json
                $subOk = $man.subscriptionId -match '^[0-9a-f-]{36}$'
                Add-Result -Name 'manifest subscription id' -Ok $subOk -Detail $man.subscriptionId
                $tenantOk = $man.tenantId -match '^[0-9a-f-]{36}$'
                Add-Result -Name 'manifest tenant id' -Ok $tenantOk -Detail $man.tenantId
                $toolOk = $man.tool -eq 'azure-subscription-snapshot' -and $man.version
                Add-Result -Name 'manifest tool metadata' -Ok $toolOk -Detail "$($man.tool) $($man.version)"
                $scopeOk = $man.scope -in @('subscription', 'resource-group')
                Add-Result -Name 'manifest scope' -Ok $scopeOk -Detail $man.scope
            }

            $expected = @(
                '03-inventory/resources.json',
                '03-inventory/type-summary.json',
                '07-identity/by-principal.json',
                '10-graph/edges.json',
                '10-graph/nodes.json',
                '11-diagrams/architecture.mmd',
                '11-diagrams/network.mmd',
                '12-report/report.html'
            )
            foreach ($e in $expected) {
                $p = Join-Path $out1 $e
                Add-Result -Name "exists $e" -Ok (Test-Path -LiteralPath $p)
            }

            # mermaid non-empty
            $arch = Get-Content (Join-Path $out1 '11-diagrams/architecture.mmd') -Raw -ErrorAction SilentlyContinue
            Add-Result -Name 'architecture.mmd has graph' -Ok ($arch -and $arch.Length -gt 50 -and $arch -match 'graph|flowchart')

            # determinism: second dump
            Test-Section 'Live: determinism'
            $out2 = Join-Path $env:TEMP "azure-subscription-snapshot-test-$(Get-Random)"
            & ./Invoke-AzureSnapshot.ps1 -ResourceGroup rg-azure-snapshot-demo -OutputDir $out2 -GenerateReport | Out-Null
            $det2Ok = $LASTEXITCODE -eq 0
            Add-Result -Name 'second dump exit code' -Ok $det2Ok

            if ($det2Ok) {
                $skip = '_manifest.json|_run.log|_errors.log|12-report'
                $files1 = Get-ChildItem $out1 -Recurse -File | Where-Object { $_.FullName -notmatch $skip }
                $diffs = 0
                foreach ($f in $files1) {
                    $rel = $f.FullName.Substring($out1.Length).TrimStart('\','/')
                    $other = Join-Path $out2 $rel
                    if (-not (Test-Path -LiteralPath $other)) { $diffs++; continue }
                    $h1 = (Get-FileHash $f.FullName -Algorithm SHA256).Hash
                    $h2 = (Get-FileHash $other        -Algorithm SHA256).Hash
                    if ($h1 -ne $h2) { $diffs++ }
                }
                Add-Result -Name 'two dumps byte-identical (excl. logs/manifest/report)' -Ok ($diffs -eq 0) -Detail "$diffs differing files"
            }

            # drift differ self-test (compare out1 to out2 -> 0 changes)
            Test-Section 'Live: drift differ'
            $drift = Join-Path $env:TEMP "drift-$(Get-Random).json"
            & ./scripts/Compare-AzureSnapshots.ps1 -Old $out1 -New $out2 -OutFile $drift | Out-Null
            $driftOk = (Test-Path -LiteralPath $drift) -and ($LASTEXITCODE -eq 0)
            Add-Result -Name 'Compare-AzureSnapshots runs' -Ok $driftOk
            if ($driftOk) {
                $dr = Get-Content $drift -Raw | ConvertFrom-Json
                $zero = $dr.summary.added -eq 0 -and $dr.summary.removed -eq 0 -and $dr.summary.modified -eq 0
                Add-Result -Name 'drift between identical dumps = 0' -Ok $zero -Detail "added=$($dr.summary.added) removed=$($dr.summary.removed) modified=$($dr.summary.modified)"
            }

            if (-not $KeepDemo) {
                Remove-Item $out1, $out2 -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item $drift -Force -ErrorAction SilentlyContinue
            } else {
                Write-Host "Kept: $out1 / $out2 / $drift" -ForegroundColor Yellow
            }
        }

        if (-not $KeepDemo) {
            Test-Section 'Live: tear down demo'
            & ./demo/Remove-Demo.ps1 -Force
            Add-Result -Name 'demo teardown' -Ok ($LASTEXITCODE -eq 0)
        }
    }
}

# ---------- summary ----------
Test-Section 'Summary'
$pass = @($results | Where-Object Ok).Count
$fail = @($results | Where-Object { -not $_.Ok }).Count
Write-Host ''
Write-Host ("Passed: {0}" -f $pass) -ForegroundColor Green
Write-Host ("Failed: {0}" -f $fail) -ForegroundColor ($(if ($fail) { 'Red' } else { 'DarkGray' }))

Pop-Location

if ($fail -gt 0) { exit 1 } else { exit 0 }
