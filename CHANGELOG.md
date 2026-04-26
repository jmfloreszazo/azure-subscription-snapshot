# Changelog

All notable changes to this project will be documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] - 2026-04-25

### Added

- 13-phase deterministic Azure subscription dumper (`Invoke-AzureSnapshot.ps1`).
- Sorted-key JSON serializer (`ConvertTo-DeterministicJson`) for stable diffs.
- Relationship graph (`out/10-graph/{nodes,edges}.json`) inferred from ARM
  resource references.
- Mermaid generators: architecture, network, identity, type-summary.
- Self-contained HTML report with embedded diagrams.
- Per-service extractors: AKS, ACR, Key Vault, App Service, Storage, SQL,
  Cosmos, PostgreSQL, APIM, Container Apps, Service Bus, Event Hubs.
- ARM export per resource group + deployment history.
- `.vscode/mcp.json` registering the official Azure MCP Server.
- `.github/copilot-instructions.md` and `prompts/` for Copilot Chat.
- `demo/` Bicep workload (subscription-scope) to validate the dumper end-to-end.

[Unreleased]: https://github.com/jmflores/azure-subscription-snapshot/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/jmflores/azure-subscription-snapshot/releases/tag/v1.0.0
