# Security policy

`azure-subscription-snapshot` is **read-only** by design. It calls the Azure CLI with the
permissions of the signed-in principal and writes everything it reads to the
local filesystem.

## What is and isn't collected

| Always collected | Behind `-IncludeSensitive` | Never collected |
| --- | --- | --- |
| Resource configuration | App Service settings & connection strings | Key Vault secret/key/cert values |
| RBAC role assignments | Storage account keys (metadata only) | Managed HSM key material |
| Policy assignments & states | Service Bus / Event Hubs auth rules | Plain-text passwords |
| Diagnostic settings | | Anything you don't have RBAC on |
| Network topology | | |
| Activity log (90d) | | |

If your workflow exports `-IncludeSensitive`, treat the `out/` directory as
**confidential** and add it to `.gitignore` (already done by default).

## Reporting a vulnerability

Please **do not open a public GitHub issue** for security-sensitive reports.
Email the maintainer with details and a proof-of-concept. We'll acknowledge
within 7 days and aim to ship a fix or mitigation within 30.

## Threat model summary

- **Trust boundary**: the local machine running the dump.
- **Inputs**: only your `az` token. No remote inputs are ever fetched.
- **Outputs**: local files. No telemetry. No outbound calls beyond the Azure
  control plane.
- **Secrets at rest**: Key Vault values are never read; everything else is
  whatever Azure ARM exposes for a `Reader`.
