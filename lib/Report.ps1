# HTML report generator (self-contained, embeds Mermaid via CDN).

function Build-HtmlReport {
    param(
        [string]$OutputDir,
        $Manifest,
        $Graph,
        [object[]]$Inventory
    )
    $dir = Join-Path $OutputDir '12-report'

    $arch     = Get-Content (Join-Path $OutputDir '11-diagrams/architecture.mmd') -Raw -ErrorAction SilentlyContinue
    $network  = Get-Content (Join-Path $OutputDir '11-diagrams/network.mmd')      -Raw -ErrorAction SilentlyContinue
    $identity = Get-Content (Join-Path $OutputDir '11-diagrams/identity.mmd')     -Raw -ErrorAction SilentlyContinue
    $types    = Get-Content (Join-Path $OutputDir '11-diagrams/types.mmd')        -Raw -ErrorAction SilentlyContinue

    $typeSummary = $Inventory | Group-Object type | Sort-Object Count -Descending |
        ForEach-Object { [pscustomobject]@{ type=$_.Name; count=$_.Count } }
    $rgSummary = $Inventory | Group-Object resourceGroup | Sort-Object Name |
        ForEach-Object { [pscustomobject]@{ rg=$_.Name; count=$_.Count } }
    $locSummary = $Inventory | Group-Object location | Sort-Object Count -Descending |
        ForEach-Object { [pscustomobject]@{ location=$_.Name; count=$_.Count } }

    $errFile = Join-Path $OutputDir '_errors.log'
    $errorCount = 0
    if (Test-Path $errFile) {
        $errorCount = (Get-Content $errFile | Measure-Object -Line).Lines
    }

    $rowsType = ($typeSummary | ForEach-Object { "<tr><td>$($_.type)</td><td>$($_.count)</td></tr>" }) -join "`n"
    $rowsRg   = ($rgSummary   | ForEach-Object { "<tr><td>$($_.rg)</td><td>$($_.count)</td></tr>" })   -join "`n"
    $rowsLoc  = ($locSummary  | ForEach-Object { "<tr><td>$($_.location)</td><td>$($_.count)</td></tr>" }) -join "`n"

    $html = @"
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Azure Subscription Snapshot - $($Manifest.subscriptionName)</title>
<style>
 :root { --fg:#222; --muted:#666; --bg:#fff; --acc:#06c; --warn:#a40; }
 body { font-family: -apple-system, Segoe UI, Roboto, sans-serif; color:var(--fg); background:var(--bg); margin:0; padding:0 2rem 4rem; }
 header { padding:2rem 0 1rem; border-bottom:1px solid #ddd; margin-bottom:2rem; }
 h1 { margin:0 0 .25rem; }
 .meta { color:var(--muted); font-size:.9rem; }
 .grid { display:grid; grid-template-columns: repeat(auto-fit, minmax(280px,1fr)); gap:1rem; margin:1rem 0 2rem; }
 .card { border:1px solid #ddd; border-radius:8px; padding:1rem; background:#fafafa; }
 .card h3 { margin-top:0; font-size:1rem; color:var(--muted); }
 .card .num { font-size:2rem; font-weight:600; color:var(--acc); }
 section { margin:2rem 0; }
 section h2 { border-bottom:2px solid var(--acc); padding-bottom:.25rem; }
 table { border-collapse:collapse; width:100%; font-size:.9rem; }
 th, td { text-align:left; padding:.4rem .6rem; border-bottom:1px solid #eee; }
 th { background:#f3f3f3; }
 details { margin: .5rem 0; }
 summary { cursor:pointer; font-weight:600; }
 .mermaid { background:#fff; border:1px solid #ddd; border-radius:8px; padding:1rem; overflow:auto; }
 code { background:#f3f3f3; padding:.1rem .35rem; border-radius:4px; }
 .warn { color:var(--warn); }
</style>
<script type="module">
  import mermaid from "https://cdn.jsdelivr.net/npm/mermaid@10/dist/mermaid.esm.min.mjs";
  mermaid.initialize({ startOnLoad: true, securityLevel: "loose", maxTextSize: 200000 });
</script>
</head>
<body>
<header>
  <h1>Azure Subscription Dump</h1>
  <div class="meta">
    <strong>$($Manifest.subscriptionName)</strong>
    &middot; <code>$($Manifest.subscriptionId)</code>
    &middot; tenant <code>$($Manifest.tenantId)</code>
    &middot; generated <code>$($Manifest.generatedAtUtc)</code>
  </div>
</header>

<div class="grid">
  <div class="card"><h3>Resources</h3><div class="num">$($Inventory.Count)</div></div>
  <div class="card"><h3>Resource groups</h3><div class="num">$(@($rgSummary).Count)</div></div>
  <div class="card"><h3>Locations</h3><div class="num">$(@($locSummary).Count)</div></div>
  <div class="card"><h3>Resource types</h3><div class="num">$(@($typeSummary).Count)</div></div>
  <div class="card"><h3>Graph nodes</h3><div class="num">$($Graph.Nodes.Count)</div></div>
  <div class="card"><h3>Graph edges</h3><div class="num">$($Graph.Edges.Count)</div></div>
  <div class="card"><h3>Errors logged</h3><div class="num $(if ($errorCount -gt 0){'warn'})">$errorCount</div></div>
</div>

<section>
  <h2>Resource type distribution</h2>
  <pre class="mermaid">
$types
  </pre>
</section>

<section>
  <h2>Architecture (resources & references)</h2>
  <details><summary>Show diagram (may be large)</summary>
  <pre class="mermaid">
$arch
  </pre>
  </details>
</section>

<section>
  <h2>Network topology</h2>
  <pre class="mermaid">
$network
  </pre>
</section>

<section>
  <h2>Identity / RBAC</h2>
  <details><summary>Show diagram</summary>
  <pre class="mermaid">
$identity
  </pre>
  </details>
</section>

<section>
  <h2>By type</h2>
  <table><thead><tr><th>Type</th><th>Count</th></tr></thead><tbody>
  $rowsType
  </tbody></table>
</section>

<section>
  <h2>By resource group</h2>
  <table><thead><tr><th>Resource group</th><th>Count</th></tr></thead><tbody>
  $rowsRg
  </tbody></table>
</section>

<section>
  <h2>By location</h2>
  <table><thead><tr><th>Location</th><th>Count</th></tr></thead><tbody>
  $rowsLoc
  </tbody></table>
</section>

<section>
  <h2>Notes</h2>
  <ul>
    <li>This report is a snapshot. Re-run <code>Invoke-AzureSnapshot.ps1</code> for fresh data.</li>
    <li>If <em>Errors logged</em> &gt; 0, inspect <code>_errors.log</code>; usually permission scopes.</li>
    <li>For interactive analysis with the Azure MCP server, see <code>prompts/azure-snapshot-analyze.prompt.md</code>.</li>
  </ul>
</section>

</body>
</html>
"@
    Save-Text -Path (Join-Path $dir 'report.html') -Text $html
}
