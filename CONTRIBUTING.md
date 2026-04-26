# Contributing to azure-subscription-snapshot

Thanks for considering a contribution! This project stays small on purpose.

## Ground rules

- **No new runtime dependencies.** PowerShell 7 + Azure CLI is the contract.
- **Determinism.** Output must remain byte-stable for an unchanged subscription
  (modulo timestamps in `_manifest.json` / `_run.log`). Use sorted keys, stable
  sort orders, and avoid random IDs.
- **Read-only.** The dumper must never write to Azure. Anything that could
  mutate state belongs outside this repo.
- **Resilience over completeness.** Failures (RBAC, throttling, missing API)
  are logged to `_errors.log` and the dump continues.

## Development setup

```pwsh
git clone https://github.com/<you>/azure-subscription-snapshot
cd azure-subscription-snapshot
az login
./Invoke-AzureSnapshot.ps1 -OutputDir .\out -GenerateReport
```

For an end-to-end test, deploy the demo workload:

```pwsh
$me  = az ad signed-in-user show --query id -o tsv
$upn = az ad signed-in-user show --query userPrincipalName -o tsv
./demo/Deploy-Demo.ps1 -SqlAdminObjectId $me -SqlAdminLogin $upn
./Invoke-AzureSnapshot.ps1 -ResourceGroup rg-azure-snapshot-demo -OutputDir .\out -GenerateReport
./demo/Remove-Demo.ps1 -Force
```

## Pull request checklist

- [ ] Parses cleanly with `Set-StrictMode -Version 3.0`.
- [ ] PSScriptAnalyzer passes (`Invoke-ScriptAnalyzer -Path . -Recurse`).
- [ ] Bicep compiles (`az bicep build -f demo/main.bicep`).
- [ ] If you added a phase or per-service module, document it in `README.md`.
- [ ] If you changed JSON shapes, mention it in `CHANGELOG.md`.
- [ ] Output remains deterministic — re-run the dump twice and `git diff` the
      results; only `_manifest.json` and `_run.log` should differ.

## Adding a per-service extractor

1. Add a `case` to the `switch` in `lib/Collectors.ps1`
   (`Invoke-Phase-ServiceSpecific`).
2. Write the data under `out/05-services/<service>/<safe-name>.json`.
3. Use `Save-Json` (sorted keys) and `Get-SafeName` for filenames.
4. Wrap every `az` call with `Invoke-Az` so failures land in `_errors.log`.

## Reporting bugs

Open an issue with:

- The phase that failed (`==== N  …`).
- A redacted excerpt of `_errors.log`.
- `pwsh --version` and `az version` output.
