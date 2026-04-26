# Common helpers (deterministic, side-effect-light).

function Initialize-Dump {
    param([Parameter(Mandatory)][string]$OutputDir)
    if (-not (Test-Path $OutputDir)) {
        New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
    }
    $script:DumpRoot = (Resolve-Path $OutputDir).Path
    $script:LogFile = Join-Path $script:DumpRoot '_run.log'
    $script:ErrorFile = Join-Path $script:DumpRoot '_errors.log'
    $script:OkFile = Join-Path $script:DumpRoot '_ok.log'
    foreach ($f in @($script:LogFile, $script:ErrorFile, $script:OkFile)) {
        if (-not (Test-Path $f)) { New-Item -ItemType File -Path $f -Force | Out-Null }
    }
}

function Write-Phase {
    param([string]$Text)
    $line = "==== $Text ===="
    Write-Host ""
    Write-Host $line -ForegroundColor Cyan
    Add-Content -Path $script:LogFile -Value "[$(Get-Date -Format o)] $Text"
}

function Write-LogLine {
    param([string]$Text)
    Add-Content -Path $script:LogFile -Value "[$(Get-Date -Format o)] $Text"
}

function Write-ErrLine {
    param([string]$Text)
    Add-Content -Path $script:ErrorFile -Value "[$(Get-Date -Format o)] $Text"
}

function Test-Tool {
    param([string]$Name, [string]$VersionArg = '--version')
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Required tool not found in PATH: $Name"
    }
}

function ConvertTo-DeterministicJson {
    <#
    Serializes objects with sorted keys for stable diffs.
    #>
    param([Parameter(ValueFromPipeline, Mandatory)]$Object)
    process {
        $sorted = _SortKeys $Object
        return ($sorted | ConvertTo-Json -Depth 64 -Compress:$false)
    }
}

function _SortKeys {
    param($Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Collections.IDictionary]) {
        $ordered = [ordered]@{}
        foreach ($k in ($Value.Keys | Sort-Object)) {
            $ordered[$k] = _SortKeys $Value[$k]
        }
        return $ordered
    }
    if ($Value -is [pscustomobject]) {
        $ordered = [ordered]@{}
        $names = @($Value.PSObject.Properties | ForEach-Object { $_.Name } | Sort-Object)
        foreach ($p in $names) {
            $ordered[$p] = _SortKeys $Value.$p
        }
        return $ordered
    }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        return @($Value | ForEach-Object { _SortKeys $_ })
    }
    return $Value
}

function Save-Json {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)]$Object
    )
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $json = ConvertTo-DeterministicJson -Object $Object
    [System.IO.File]::WriteAllText($Path, $json, [System.Text.UTF8Encoding]::new($false))
}

function Save-Text {
    param([Parameter(Mandatory)][string]$Path, [string]$Text = '')
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [System.IO.File]::WriteAllText($Path, $Text, [System.Text.UTF8Encoding]::new($false))
}

function Get-SafeName {
    param([string]$Value)
    if (-not $Value) { return '_' }
    $clean = ($Value -replace '[^A-Za-z0-9._-]', '_')
    if ($clean.Length -gt 180) { $clean = $clean.Substring(0, 180) }
    return $clean
}

function Invoke-Az {
    <#
    Thin wrapper around az CLI returning parsed JSON. Logs failures to _errors.log
    and returns $null on failure (never throws), so the dump is resilient.
    #>
    param(
        [Parameter(Mandatory)][string[]]$AzArgs,
        [switch]$AllowEmpty
    )
    $cmdline = "az $($AzArgs -join ' ')"
    Write-LogLine "RUN  $cmdline"
    try {
        $stderrFile = [System.IO.Path]::GetTempFileName()
        $stdout = & az @AzArgs 2> $stderrFile
        $exit = $LASTEXITCODE
        $stderr = Get-Content $stderrFile -Raw -ErrorAction SilentlyContinue
        Remove-Item $stderrFile -ErrorAction SilentlyContinue
        if ($exit -ne 0) {
            Write-ErrLine "FAIL exit=$exit  $cmdline`n$stderr"
            return $null
        }
        if (-not $stdout) {
            if ($AllowEmpty) { return @() }
            return $null
        }
        $joined = if ($stdout -is [array]) { $stdout -join "`n" } else { [string]$stdout }
        if (-not $joined.Trim()) { return @() }
        try { return ($joined | ConvertFrom-Json -Depth 64) }
        catch { return $joined }
    }
    catch {
        Write-ErrLine "EXC  $cmdline  =>  $($_.Exception.Message)"
        return $null
    }
}

function Invoke-AzToFile {
    <#
    Run az and persist JSON output to file deterministically.
    #>
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string[]]$AzArgs
    )
    $obj = Invoke-Az -AzArgs $AzArgs
    if ($null -eq $obj) {
        Save-Text -Path $Path -Text '[]'
        return @()
    }
    Save-Json -Path $Path -Object $obj
    return $obj
}

function Resolve-AzContext {
    param([string]$SubscriptionId)
    if ($SubscriptionId) {
        Invoke-Az -AzArgs @('account', 'set', '--subscription', $SubscriptionId) | Out-Null
    }
    $acc = Invoke-Az -AzArgs @('account', 'show', '-o', 'json')
    if (-not $acc) { throw "Cannot read az account. Run 'az login'." }
    return [pscustomobject]@{
        SubscriptionId   = $acc.id
        SubscriptionName = $acc.name
        TenantId         = $acc.tenantId
        User             = $acc.user.name
    }
}

function Invoke-Parallel {
    <#
    Runs a script block over $InputObject with throttling. Each iteration receives $_.
    The script block must be self-contained (will be re-imported with $using:).
    #>
    param(
        [Parameter(Mandatory)][object[]]$InputObject,
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [int]$MaxParallel = 8
    )
    if ($InputObject.Count -eq 0) { return }
    $InputObject | ForEach-Object -Parallel $ScriptBlock -ThrottleLimit $MaxParallel
}
