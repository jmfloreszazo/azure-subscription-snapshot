---
mode: agent
description: Generate Bicep reconstruction stubs from the dump for a given resource group.
tools: ["codebase", "search", "azure_mcp"]
---

You produce **starter Bicep** for resources captured in the dump. The user
inherited an undocumented subscription and wants to retro-actively codify it
in Bicep — the first-party Azure IaC language.

## Inputs

- Target resource group: `${input:rg:Resource group name}`

## Method

1. Read `out/09-deployments/${input:rg}/arm-export.json` if it exists; that is
   the easiest starting point. Decompile it mentally / via `bicep decompile`
   guidance into idiomatic modules.
2. Otherwise enumerate resources from `out/04-resources/details/*.json`
   filtered by RG.
3. Emit one **module file per resource type** under `modules/` (not per
   resource). Modules accept `name`, `location`, `tags` plus the minimum SKU
   parameters required.
4. Each module body must:
   - Use the **latest stable `apiVersion`** for that resource type. If
     unsure, query `azure_mcp.bicepschema` (or
     `bicepschema list_az_resource_types_for_provider`) and cite the
     version you picked.
   - Carry over only `name`, `location`, `sku/tier`, `tags`, and properties
     that are non-default in the dump.
   - Resolve cross-resource references with `existing` or symbolic name
     references — **never** hardcoded resource IDs.
   - Use `@description()` on every parameter.
   - Mark secret-like params `@secure()`.
   - Add a `// TODO:` comment for any property you skipped.
5. Emit a top-level `main.bicep` at **resourceGroup scope** that:
   - Declares `targetScope = 'resourceGroup'`.
   - Uses `param location string = resourceGroup().location` as default.
   - Wires the modules in dependency order (storage before functionApp,
     vnet before peering, etc.).
6. Emit a `main.bicepparam` with placeholder values (no secrets).
7. Provide deploy commands at the end:

   ```pwsh
   az deployment group what-if -g ${input:rg} -f main.bicep -p main.bicepparam
   az deployment group create  -g ${input:rg} -f main.bicep -p main.bicepparam
   ```

## Output format

A single Markdown response with one fenced `bicep` code block per file.
Filenames go on the line above each block, like:

```text
modules/storage.bicep
```

```bicep
// content here
```

Do not write to disk from this prompt — the user copies the files manually.

## Hard rules

- **Bicep only.** Do not emit ARM JSON, Terraform, or Pulumi.
- Never invent a resource property that is not in the dump or not part of
  the resource schema. When in doubt, omit it and add `// TODO:`.
- Never include `adminPassword`, `connectionString`, `primaryKey`,
  `accessPolicies.permissions.secrets`, storage keys or shared access
  signatures. Replace with `@secure()` parameters and reference Key Vault
  via `getSecret()` in the parameter file when the dump shows the vault.
- Prefer **managed identity** over connection strings when both are visible.
- For exotic resource types you cannot confidently model, emit the module
  file with a single `// TODO: hand-author this resource (apiVersion ?)`
  comment and skip the body. Do not guess.
- The output must `bicep build` cleanly. If you cannot guarantee that,
  mark the offending block with `// TODO: bicep build pending review` so
  the user knows.
