---
mode: agent
description: Detect unused / orphaned Azure resources from the dump.
tools: ["codebase", "search", "azure_mcp"]
---

You are reviewing the Azure subscription dump in `out/`. Find resources that
appear **abandoned** and explain why.

## Definitions

- **Orphan**: resource that no other resource references, and which does not
  appear in `out/10-graph/edges.json` as a source or target.
- **Idle**: resource with no entries in `out/08-activity-log/last-90d.json`
  for the matching `resourceId`.
- **Dangling identity**: managed identity not referenced by any resource.

## Steps

1. Load `out/03-inventory/resources.json` and `out/10-graph/edges.json`.
2. Compute a candidate list: every resource id that does not appear in any
   edge.
3. Filter out resource types that are normally standalone (Resource Group,
   Subscription, Log Analytics with `RetentionInDays > 0` and no linked
   resources is still usually intentional — flag as `review`, not `delete`).
4. For each candidate, look at the per-resource detail file
   (`out/04-resources/details/<safe>.json`) and grab `tags`, `createdTime`,
   `sku`.
5. Emit a Markdown table:
   `Resource | Type | Region | Last activity | Tags | Recommendation`
6. Recommendations: `delete`, `review`, `archive (export ARM then delete)`.

## Hard rules

- Cite every row with a file path under `out/`.
- Never claim a resource is unused if its activity-log file is missing —
  say `unknown (file missing)`.
- Group identity-related resources separately; do not recommend deletion
  unless the dump proves zero references.

## User question

${input:focus:Any specific resource type or RG to focus on? (leave empty for all)}
