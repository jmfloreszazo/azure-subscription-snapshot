# Copilot instructions — azure-subscription-snapshot workspace

This workspace contains a deterministic Azure subscription dumper
(`Invoke-AzureSnapshot.ps1`) plus the generated artifacts in `out/`.

## How to help the user

When the user asks anything about their Azure environment:

1. **Prefer the local dump first.** Read JSON under `out/` (especially
   `out/03-inventory/resources.json`, `out/04-resources/`, `out/06-network/`,
   `out/07-identity/by-principal.json`, `out/10-graph/edges.json`).
   These are the source of truth produced by `Invoke-AzureSnapshot.ps1`.

2. **Use the Azure MCP server to verify or extend** when the dump is incomplete
   or stale. Available capabilities include subscription listing, resource
   group lookup, RBAC role lookup, Azure CLI generation, best practices,
   pricing, and Resource Graph queries. Cite which MCP tool you used.

3. **Never invent resource IDs, role names, or principal IDs.** If something
   is not in the dump and you cannot confirm it through MCP, say so.

4. **Diagrams.** When the user asks for a diagram, prefer reading
   `out/11-diagrams/*.mmd` and rendering Mermaid. Only regenerate if data
   in `out/` looks stale (check `out/_manifest.json.generatedAtUtc`).

5. **Sensitive values.** Files matching `*SENSITIVE*.json` may contain
   secrets if the user ran with `-IncludeSensitive`. Do not echo their
   contents back unless explicitly asked.

## Refresh the dump

```pwsh
./Invoke-AzureSnapshot.ps1 -OutputDir .\out -GenerateReport
```

## Common questions and where to look

| Question                                       | File(s)                                                     |
|------------------------------------------------|-------------------------------------------------------------|
| What resources do I have?                      | `out/03-inventory/resources.json`, `type-summary.json`      |
| Who has Owner / Contributor?                   | `out/07-identity/by-principal.json`                         |
| What policies are assigned?                    | `out/01-subscription/policy-assignments.json`               |
| What's locked?                                 | `out/01-subscription/locks.json`                            |
| Network topology / peerings                    | `out/06-network/`, `out/11-diagrams/network.mmd`            |
| Diagnostic settings on resource X              | `out/04-resources/diagnostics/<safe-name>.json`             |
| Recent changes                                 | `out/08-activity-log/last-90d.json`                         |
| ARM export of an RG                            | `out/09-deployments/<rg>/arm-export.json`                   |
| Resource relationships                         | `out/10-graph/edges.json`, `out/10-graph/nodes.json`        |
