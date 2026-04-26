---
mode: agent
description: Run a security & best-practices review on the dumped subscription.
tools: ["codebase", "search", "azure_mcp"]
---

Perform a **security and governance review** of the subscription using the
local dump under `out/` plus the Azure MCP server.

Checklist (mark each item with: OK / RISK / UNKNOWN + evidence file):

1. **Identity**
   - Users with Owner / User Access Administrator at subscription scope
     (`out/01-subscription/role-assignments.json`).
   - Service principals with privileged roles (`out/07-identity/by-principal.json`).
   - Managed identities and where they are used.

2. **Network exposure**
   - Public IPs (`out/06-network/public-ip/`).
   - Storage accounts with `allowBlobPublicAccess=true` or open network rules
     (`out/05-services/storage/*/network-rules.json`).
   - SQL servers / Cosmos / Postgres with public endpoints
     (`out/05-services/sql-servers/*/firewall-rules.json` etc).
   - NSGs with `*` source rules (`out/06-network/nsg/*/rules.json`).

3. **Data protection**
   - Key Vaults with soft-delete / purge-protection disabled
     (`out/05-services/keyvault/*/show.json`).
   - Diagnostic settings missing on critical resources
     (`out/04-resources/diagnostics/`).

4. **Governance**
   - Policy assignments and non-compliant states
     (`out/01-subscription/policy-assignments.json`,
     `out/01-subscription/policy-states.json`).
   - Resource locks (`out/01-subscription/locks.json`).

5. **Operational**
   - Resources without tags.
   - Orphan resources (NICs without VMs, disks unattached).
   - Recent destructive activity in `out/08-activity-log/last-90d.json`.

For each finding cite the source file. When useful, call the Azure MCP server's
`bestpractices` or `azqr` capability to enrich the recommendation.

End with a prioritized table: `Severity | Finding | Evidence | Action`.
