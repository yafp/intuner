# INTUNER - DEVELOPER.md

## ABOUT
This file gathers documentation for developers.
Parts of the content will be AI generated.

## VERSIONING
Milestone releases use versions such as `0.5.0` and `0.6.0`. Between milestones, a development build uses the previous milestone's major/minor prefix and local build timestamp, for example `0.4.20261202-125411`.

The PowerShell manifest requires a numeric version, so store that example as `0.4.20261202.125411` in `ModuleVersion`. The application displays the last component as a six-digit time after a hyphen, including leading zeroes. A milestone has no fourth component. Set the timestamp when producing the build and update the launcher header and README to match.


## REQUIREMENTS AND STARTUP
- Windows with PowerShell 5.1 or newer.
- The `Microsoft.Graph.Authentication` module, an Intune tenant, and permission to access the selected feature's data.
- An interactive terminal supporting ANSI output. The responsive UI requires at least 56 columns and 12 rows.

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