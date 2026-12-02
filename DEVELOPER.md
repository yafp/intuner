# INTUNER - DEVELOPER.md

## ABOUT
This file gathers documentation for developers.
Parts of the content will be AI generated.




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