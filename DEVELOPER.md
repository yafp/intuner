# INTUNER - DEVELOPER.md

## ABOUT
This file gathers documentation for developers.
Parts of the content will be AI generated.

## VERSIONING
Milestone releases use versions such as `0.5.0` and `0.6.0`. Between milestones, a development build uses the previous milestone's major/minor prefix and local build timestamp, for example `0.4.20261202-125411`.

The PowerShell manifest requires a numeric version, so store that example as `0.4.20261202.125411` in `ModuleVersion`. The application displays the last component as a six-digit time after a hyphen, including leading zeroes. A milestone has no fourth component. Set the timestamp when producing the build and update the launcher header and README to match.


## REQUIREMENTS AND STARTUP
- Windows PowerShell 5.1 or PowerShell 7.6 are the current compatibility targets.
- The `Microsoft.Graph.Authentication` module, an Intune tenant, and permission to access the selected feature's data.
- An interactive terminal supporting ANSI output. The responsive UI requires at least 56 columns and 12 rows.

On 2026-12-04, offline core checks passed on Windows PowerShell 5.1.26100.9711 and PowerShell 7.6.10. `Microsoft.Graph.Authentication` 2.25.0 and 2.41.2, respectively, were imported and their required commands resolved. This does not verify Graph authentication, permissions, API behavior, or other runtime/module versions against a live tenant. The manifest's 5.1 minimum is not a guarantee that every newer version has been tested.

Run from the project directory:

```powershell
Import-Module Microsoft.Graph.Authentication
.\src\intuner.ps1
```

You can connect with `Connect-MgGraph` before launching. If no session exists, INTUNER offers a sign-in prompt. Startup refreshes delegated connections using already-consented `.default` permissions; existing app-only sessions are retained. Individual features verify their required session scopes before accessing Graph.

About Intuner shows permissions present in the current session, not tenant-wide consent status. Use **M** there to request missing permissions in a separate PowerShell window; after approval, use **R** to reconnect.

After code updates, exit and relaunch [intuner.ps1](src/intuner.ps1) to load the new implementation. Reloading a report refreshes data, not application code.




## DEVELOPMENT CHECKS
Run the core offline checks from the project directory:

```powershell
.\tests\intunerDevChecks.ps1
```

The optional extended suite uses `.\tests\intunerDevChecks.ps1 -FullTestSuite`. 
Follow the contributor confirmation rules before running it.
 Offline checks do not verify live tenant access, Microsoft Graph service availability, or end-to-end interactive behavior.

The **Offline PowerShell checks** GitHub Actions workflow is manually dispatched. Choose `core` or `full`; it runs the Windows runner's preinstalled Windows PowerShell 5.1 and PowerShell 7.6 and prints their exact versions. It fails explicitly if the runner does not provide those versions rather than testing a different version silently. These checks use mocks and do not install or exercise Microsoft Graph Authentication.

To compare Global Search's default Graph page size with `$top=100`, connect to Graph with all Global Search read scopes, then explicitly run:

```powershell
.\tests\intunerDevChecks.ps1 -SearchPageBenchmark
```

The benchmark runs the offline checks first, then reads each search collection twice. It reports request, page, retry, throttle, item and elapsed-time counts without displaying records. It can take time and cause throttling; one sequential sample is not a conclusive performance measurement. Production page sizes remain unchanged.

Device Lookup reuses its managed-device inventory for the menu and searches. Complete membership and per-device app-state results are cached for two minutes; complete assignment snapshots are cached for five minutes and app snapshots are separated by platform. `!refresh` at the device prompt clears these snapshots. Cache identity changes invalidate them as well.

To compare Device Lookup page sizes, connect with the lookup, policy, app, script and assignment read permissions and explicitly run:

```powershell
.\tests\intunerDevChecks.ps1 -DeviceLookupPageBenchmark -BenchmarkDeviceId '<managed-device-id>'
```

Optional `-BenchmarkAppId`, `-BenchmarkEntraDeviceId` and `-BenchmarkUserId` add app assignment/status and device/user membership endpoints. The benchmark reads each selected collection twice, reports only aggregate counts and errors, and can cause throttling. It does not change production page sizes. The app-status endpoint's device filter is not assumed to be supported; statuses are streamed and matched locally.

User Lookup can reuse a complete managed-device inventory and caches complete user details for two minutes within the current user view. Reports can reuse a compatible, fresh device inventory; **R** reloads report data from Graph instead. These caches are bound to the Graph identity.

To compare page sizes for user inventory and seven days of Intune audit events, connect with `User.Read.All` and `DeviceManagementApps.Read.All`, then explicitly run:

```powershell
.\tests\intunerDevChecks.ps1 -LookupAuditPageBenchmark
```

The benchmark runs the offline checks first and reports aggregate counts, timings and errors only. It reads both collections twice, may cause throttling, and does not change production page sizes.

## RELEASE TERMINAL SMOKE TEST

Before a release, record the application, Windows, terminal, PowerShell and Graph Authentication versions and test results. Use an authorized test tenant and accounts with only the permissions needed; do not capture tenant data in screenshots or logs. Repeat for each targeted PowerShell host. This checklist is manual and is not covered by the offline suite.

- Start with and without a Graph connection; verify sign-in requires consent, and missing scopes block the selected operation with a clear message.
- Check the main menu and a report at full (110+ columns), compact (78-109), and minimal (56-77) widths. Confirm borders, breadcrumbs, actions and readable content; sidebar shortcuts still work when hidden.
- Shrink below 56 columns or 12 rows, then restore the window. Verify the size warning and automatic recovery without losing the view.
- On a multi-page result, use PgUp/PgDn and resize while on a later page. Confirm the logical position and loaded data remain intact. Resize while entering a search and confirm input is retained.
- Run a read-only search and report, including reload and CSV export where offered. Confirm return navigation restores the report and export contains the expected rows, not just the visible page.
- If safe to simulate, verify a denied or failed Graph request produces an error or incomplete-coverage warning rather than a clean result. Do not trigger device sync as part of this read-only smoke test.
- Exit and verify the disconnect prompt and terminal restoration.

## MODULE OWNERSHIP

The root [Intuner.psm1](src/Intuner.psm1) loads feature files into one module scope; most `Modules\*.psm1` files are therefore not isolated modules. Shared script variables and function names form an internal contract across these files.

- `Intuner.UI` owns the frame, layout, rendering and output buffering; `Intuner.Core` owns shared input, session, Graph collection and general helpers.
- `Intuner.Search` owns search, batch collection and assignment lookup; report, lookup, audit and hygiene files own their respective workflows and use the shared helpers.
- `Intuner.AppUpdateData` is separately imported and owns mapping validation and version comparison; `Intuner.AppUpdates` owns its report.

Keep Graph access and permission checks with their existing owners, and preserve view state when changing UI code. Extract small private helpers only when they have a clear responsibility; do not split the shared scope into separate modules without tracing its dependencies and testing affected workflows.