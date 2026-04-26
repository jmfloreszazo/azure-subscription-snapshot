---
mode: agent
description: Generate or refresh Mermaid diagrams from the dump.
tools: ["codebase", "search"]
---

Read the latest Mermaid sources at `out/11-diagrams/*.mmd` and render them
inline for the user. If the user asks for a focused view, build a smaller
Mermaid diagram by **filtering** `out/10-graph/nodes.json` and
`out/10-graph/edges.json` — do NOT invent edges.

Available diagrams:

- `architecture.mmd` — all resources grouped by RG with reference edges
- `network.mmd` — VNets / subnets / NSGs / peerings / private endpoints
- `identity.mmd` — principals and the scopes they have role assignments on
- `types.mmd` — pie chart of resources by type

Rules:

- If a diagram is too big for inline rendering, paginate by RG.
- Always cite which `.mmd` source you used.
- If the dump is older than 24h (check `out/_manifest.json.generatedAtUtc`),
  warn the user and suggest re-running `./Invoke-AzureSnapshot.ps1`.

User request: ${input:request:Which diagram do you want?}
