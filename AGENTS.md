# AGENTS.md

This file describes the **agent surface** of `azure-subscription-snapshot` for any LLM-powered
coding tool (GitHub Copilot, Cursor, Claude Desktop, Continue.dev, etc.).
It is intentionally a single, scrollable document so an agent can ingest it
in one read.

## What this repo gives an AI agent

1. A deterministic JSON snapshot of an Azure subscription under `out/`.
2. JSON Schemas under `schemas/` so an agent can validate any file before
   reasoning over it.
3. Specialized **chat modes** under `.github/chatmodes/` (VS Code) for common
   inheritance / security / cost / drift workflows.
4. **Slash-style prompts** under `prompts/` that work in VS Code Chat and any
   tool that supports markdown-with-frontmatter prompts.
5. A **drift differ** under `scripts/Compare-AzureSnapshots.ps1` that produces a
   JSON report two snapshots agree on, regardless of run order.
6. A pre-wired Azure MCP server in `.vscode/mcp.json`.

## How an agent should read the workspace

Order, fastest path to grounded answers:

| Step | File                                       | Why                                                |
| ---- | ------------------------------------------ | -------------------------------------------------- |
| 1    | `out/_manifest.json`                       | Subscription, scope, age of the dump.              |
| 2    | `out/03-inventory/type-summary.json`       | Footprint at a glance.                             |
| 3    | `out/03-inventory/resources.json`          | Full inventory.                                    |
| 4    | `out/10-graph/edges.json`                  | Relationships, blast radius, orphan detection.     |
| 5    | `out/07-identity/by-principal.json`        | RBAC by principal.                                 |
| 6    | `out/04-resources/details/<safe>.json`     | Per-resource truth (SKU, properties).              |
| 7    | `out/06-network/`                          | VNets, NSGs, peerings, Private Endpoints.          |
| 8    | `out/01-subscription/`                     | Policy, locks, diagnostics.                        |
| 9    | `out/08-activity-log/last-90d.json`        | Who changed what, when.                            |
| 10   | `out/11-diagrams/*.mmd`                    | Pre-rendered Mermaid for visuals.                  |

## Hard rules for agents

- **Do not invent IDs, principal oids, role names, or policy IDs.** If a fact
  is not in the dump, say so.
- **Cite files** with the relative path under `out/` for every claim.
- **Never echo `*.SENSITIVE.json` content** unless the user explicitly asks.
- **Never call mutating Azure APIs from a chat mode**. Suggest the `az` or
  Bicep command and let the human run it.
- **Validate before reasoning**: when an agent has access to a JSON Schema
  validator, validate the file against `schemas/*.schema.json`.

## Available chat modes

| Mode                                                      | Use when                                                |
| --------------------------------------------------------- | ------------------------------------------------------- |
| `.github/chatmodes/inheritance-auditor.chatmode.md`       | You inherited the subscription. Need a tour.            |
| `.github/chatmodes/security-reviewer.chatmode.md`         | You want a prioritized findings list.                   |
| `.github/chatmodes/cost-hunter.chatmode.md`               | You want savings without deploying anything.            |
| `.github/chatmodes/drift-detective.chatmode.md`           | You diff two snapshots over time.                       |

## Available prompts

| Prompt | Use case |
| --- | --- |
| `prompts/azure-snapshot-analyze.prompt.md` | Generic Q&A grounded in the dump. |
| `prompts/find-orphans.prompt.md` | Detect abandoned / unused resources. |
| `prompts/blast-radius.prompt.md` | Compute impact of one resource going down. |
| `prompts/reconstruct-iac.prompt.md` | Generate Bicep stubs from a captured RG. |

## Refresh contract

If the dump is older than the user expects, prompt them to refresh:

```pwsh
./Invoke-AzureSnapshot.ps1 -OutputDir .\out -GenerateReport
```

For drift over time:

```pwsh
./scripts/Compare-AzureSnapshots.ps1 -Old .\out-baseline -New .\out -OutFile .\drift.json
```

## When to call the Azure MCP server

Only when the dump is **insufficient or stale**:

- `azure_mcp.subscription_list` — confirm context.
- `azure_mcp.extension_azqr` — best-practice / compliance findings.
- `azure_mcp.get_azure_bestpractices` — to back recommendations.
- `azure_mcp.pricing` — when a savings table needs a price.

The agent must always declare which MCP tool was used, so the user can
verify.
