# INTUNER - DEVELOPER.md

## ABOUT
This file gathers documentation for developers.
Parts of the content will be AI generated.

## VERSIONING
Milestone releases use versions such as `0.5.0` and `0.6.0`. Between milestones, a development build uses the previous milestone's major/minor prefix and local build timestamp, for example `0.4.20261202-125411`.

The PowerShell manifest requires a numeric version, so store that example as `0.4.20261202.125411` in `ModuleVersion`. The application displays the last component as a six-digit time after a hyphen, including leading zeroes. A milestone has no fourth component. Set the timestamp when producing the build and update the launcher header and README to match.


## REQUIREMENTS AND STARTUP
- PowerShell 7.4 or newer is required; PowerShell 7.6 or newer is recommended because 7.4 has reached end of support. Windows PowerShell 5.x is unsupported.
- The `Microsoft.Graph.Authentication` module, an Intune tenant, and permission to access the selected feature's data.
- An interactive terminal supporting ANSI output. The responsive UI requires at least 56 columns and 12 rows.

Offline checks do not verify Graph authentication, permissions, API behavior, or live tenant access.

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
Both modes parse the source modules, launcher, source manifests, and test scripts; failures return a nonzero exit code.
Offline checks do not verify live tenant access, Microsoft Graph service availability, or end-to-end interactive behavior.

The **Offline PowerShell checks** GitHub Actions workflow is manually dispatched. Choose `core` or `full`; it runs PowerShell 7.6 and prints its exact version. It fails explicitly if the runner does not provide that version. It installs Microsoft Graph Authentication, restores the pinned UI packages, and runs native UI smoke checks; it does not connect to a tenant.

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

## TERMINAL.GUI

All interactive views use Terminal.Gui 2.6.0. Main Menu **1** opens Search;
selecting only **Devices** opens Device Lookup. Terminal.Gui 2.6.0 requires
PowerShell 7.6 or newer (.NET 10). Restore the pinned NuGet packages from the
repository root:

```powershell
.\tests\Restore-IntunerTerminalGui.ps1
.\src\intuner.ps1
```

Restore requires HTTPS access to NuGet. The pinned managed and architecture-
specific native packages and their license files remain under the git-ignored
`src\lib\TerminalGui` directory. Startup never downloads packages and validates
the restored asset hashes. Terminal.Gui and its dependencies load in an
isolated assembly load context so they do not replace PowerShell's host
assemblies. The C# UI bridge compiles once per source/dependency identity in
the process; changing bridge source or package pins loads a separate identity.

### Native controls

- The native window contains breadcrumbs, content tabs, an actions sidebar, and
  an input/status area. Terminal.Gui owns layout, focus, scrolling and resizing.
- Tables consume the existing structured rows, not rendered terminal strings.
  All configured columns remain accessible using horizontal navigation.
- Use Tab/Shift+Tab to change focus and the tab headers to switch between tables
  and **Default View**. Use arrows/PgUp/PgDn to navigate native tables or
  scroll diagnostics; this replaces record pagination.
- For multiple device or user matches, focus the table and press Enter on the desired
  row, or type its number in the input field where offered.
- Editable input fields have a magenta border; single-key and busy views do not.
- View-specific actions use displayed numeric shortcuts and existing handlers,
  including **1 Sync**. Only an explicit sync action can
  send a sync request; Graph acceptance is not device completion.
- Enter confirms text or starts another device lookup from a device view. Escape
  returns. Enter `!refresh` at the hostname prompt to clear the shared lookup and
  assignment caches.
- At supported widths the sidebar remains visible. Below 56 columns or 12 rows,
  a resize warning is shown. Resizing does not reload
  Graph data or discard input/table selection.
- Text diagnostics and warnings are available together in Default View;
  tables are separate tabs. A persistent notice line flags warning/error text.
  Table status cells are colorized; native tables do not highlight partial
  search matches.

The native status area reports the last timed data operation and native control
construction time, not end-to-end search latency or completed terminal paint.
Manually check long/wide results, device actions, missing permissions,
partial coverage, resizing, repeat searches, and return navigation.
Live Graph and real-terminal behavior require an authorized interactive session.

Core developer checks include adapter routing, menu placement, table projection,
and activity cleanup without requiring Terminal.Gui.
After restoring packages, explicitly run the additional native-control smoke test:

```powershell
.\tests\intunerDevChecks.ps1 -TerminalGuiSmokeTest
```

This uses Terminal.Gui's fake terminal driver to exercise actual native controls,
keyboard editing, row selection, numeric actions, resizing, activity and shutdown.
It does not connect to Graph, send sync requests, or validate real-terminal paint.

## RELEASE TERMINAL SMOKE TEST

Before a release, record the application, Windows, terminal, PowerShell and Graph Authentication versions and test results. Use an authorized test tenant and accounts with only the permissions needed; do not capture tenant data in screenshots or logs. Repeat for each targeted PowerShell host. This checklist is manual and is not covered by the offline suite.

- Start with and without a Graph connection; verify sign-in requires consent, and missing scopes block the selected operation with a clear message.
- Check the main menu and a report at wide and narrow supported widths. Confirm borders, breadcrumbs, actions and readable content.
- Shrink below 56 columns or 12 rows, then restore the window. Verify the size warning and automatic recovery without losing the view.
- On a long result, use PgUp/PgDn and resize after navigating. Confirm the selected row and loaded data remain intact. Resize while entering a search and confirm input is retained.
- Run a read-only search and report, including reload and CSV export where offered. Confirm return navigation restores the report and export contains the expected rows, not just the visible page.
- If safe to simulate, verify a denied or failed Graph request produces an error or incomplete-coverage warning rather than a clean result. Do not trigger device sync as part of this read-only smoke test.
- Exit and verify the disconnect prompt and terminal restoration.

## MODULE OWNERSHIP

The root [Intuner.psm1](src/Intuner.psm1) loads feature files into one module scope; most `Modules\*.psm1` files are therefore not isolated modules. Shared script variables and function names form an internal contract across these files.

- `Intuner.UI` owns shared output buffering; `Intuner.TerminalGui` and its C# bridge own native layout and rendering. `Intuner.Core` owns shared input, Graph collection and general helpers.
- `Intuner.Search` owns search, batch collection and assignment lookup; report, lookup, audit and hygiene files own their respective workflows and use the shared helpers.
- `Intuner.AppUpdateData` is separately imported and owns mapping validation and version comparison; `Intuner.AppUpdates` owns its report.

Keep Graph access and permission checks with their existing owners, and preserve view state when changing UI code. Extract small private helpers only when they have a clear responsibility; do not split the shared scope into separate modules without tracing its dependencies and testing affected workflows.