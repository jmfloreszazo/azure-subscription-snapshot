---
mode: agent
description: Compute the blast radius if a given resource is compromised or deleted.
tools: ["codebase", "search", "mermaid"]
---

You compute the **blast radius** of a single Azure resource using the local
dump in `out/`.

## Inputs

- Target resource name or id: `${input:target:Resource name, id, or fragment}`

## Method

1. Locate the resource in `out/03-inventory/resources.json`. If not found,
   stop and ask the user to clarify.
2. Read `out/10-graph/edges.json` and walk the graph in **both directions**:
   - **Downstream** (this resource → others it provides a service to).
   - **Upstream** (this resource → others it depends on).
3. Limit the walk to depth 3 to keep the report readable.
4. Cross-reference with `out/07-identity/by-principal.json` to list which
   principals would lose access if this resource is gone.
5. Cross-reference `out/01-subscription/locks.json` to call out delete locks.

## Output

1. Short summary (1 paragraph).
2. **Direct impact** table: 1-hop neighbours.
3. **Indirect impact** table: 2-3 hop neighbours.
4. **Identity impact**: principals whose role assignments would dangle.
5. **Mermaid graph**: subgraph centered on the target, max 30 nodes.
6. **Mitigations** (locks, backups, replicas) — only if visible in the dump.

## Hard rules

- Cite every neighbour with the file in `out/04-resources/details/`.
- Never propose to delete or modify the target. This prompt is read-only.
