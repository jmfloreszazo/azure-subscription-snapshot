# Playbook — questions that work out of the box

Real prompts you can paste into VS Code Chat once `out/` exists. Each one
lists which chat mode or prompt to pick.

## 1. "I just inherited this subscription. Where do I start?"

- Mode: **Inheritance Auditor**
- The agent reads `_manifest.json`, `type-summary.json`, identity,
  networking and policy folders, then produces a 7-section onboarding
  report.

## 2. "What are my top 10 security risks today?"

- Mode: **Security Reviewer**
- Produces a Markdown table sorted by severity with a citation per row.
- Asks `azure_mcp.extension_azqr` only if you say "deep scan".

## 3. "Where is the money going?"

- Mode: **Cost Hunter**
- Asks `azure_mcp.pricing` for any line where it puts a $ figure.
- "Quick wins ≤ 1 hour" section gives copy-paste `az` commands.

## 4. "Did anything change since last week?"

```pwsh
./scripts/Compare-AzureSnapshots.ps1 -Old .\out-2026-04-18 -New .\out -OutFile .\drift.json
```

- Mode: **Drift Detective**
- Reads `drift.json` and groups changes by risk: `breaking`, `risky`, `safe`.

## 5. "What breaks if I delete this resource?"

- Prompt: `prompts/blast-radius.prompt.md`
- Walks `out/10-graph/edges.json` two hops in both directions and renders
  Mermaid centered on the target.

## 6. "Find me orphans I can clean up safely."

- Prompt: `prompts/find-orphans.prompt.md`
- Joins inventory ⨉ edges ⨉ activity log. Only flags items that meet **all**
  criteria.

## 7. "Give me starter Bicep for resource group X."

- Prompt: `prompts/reconstruct-iac.prompt.md`
- **Bicep only** — emits `modules/<type>.bicep`, a top-level `main.bicep`
  at resourceGroup scope, and a `main.bicepparam`.
- Prefers `out/09-deployments/<rg>/arm-export.json`; falls back to
  `out/04-resources/details/*.json` filtered by RG.
- Picks latest stable `apiVersion` per type (queries `azure_mcp.bicepschema`
  when unsure).
- Strips secrets, replaces with `@secure()` parameters, prefers managed
  identity over connection strings.

## 8. "Who has Owner across the whole subscription?"

Direct file read — no agent needed:

```pwsh
Get-Content .\out\07-identity\by-principal.json -Raw |
  ConvertFrom-Json |
  Where-Object { $_.assignments.roleName -contains 'Owner' } |
  Select-Object principalName, principalType, principalId
```

## 9. "Render the network."

```pwsh
code .\out\11-diagrams\network.mmd
```

VS Code's Mermaid preview shows VNets, subnets, peerings, NSGs and Private
Endpoints with stable colors and ordering.

## 10. "Is anything publicly exposed?"

- Mode: **Security Reviewer** with question:
  > Cross-reference public IPs from `out/06-network/publicIps.json` with
  > NSG rules and resources whose `publicNetworkAccess` is `Enabled`.
  > Flag anything reachable from `0.0.0.0/0`.

## Tips

- Keep one baseline dump under `out-baseline/` so you can always diff.
- Re-run `Invoke-AzureSnapshot.ps1` with the same flags to keep snapshots
  comparable; the schema is stable across versions.
- The dump never includes secrets unless you pass `-IncludeSensitive`.
