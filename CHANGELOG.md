# INTUNER - CHANGELOG.md


## VERSION 0.4.20270101-212048
- [#119](https://github.com/yafp/intuner/issues/119) - CI dependencies are not pinned
- [#116](https://github.com/yafp/intuner/issues/116) - Custom module loader rewrites source at runtime
- [#112](https://github.com/yafp/intuner/issues/112) - Behaviour is keyed on prompt and view texts
- [#111](https://github.com/yafp/intuner/issues/111) - Navigation uses a cross-module labelled break
- [#109](https://github.com/yafp/intuner/issues/109) - Graph layer renders UI and asks for input
- [#105](https://github.com/yafp/intuner/issues/105) - Report paging keeps a JSON copy of every page
- [#104](https://github.com/yafp/intuner/issues/104) - Batch scheduler rescans its queue and over-waits


## VERSION 0.4.20270101-190312
- [#117](https://github.com/yafp/intuner/issues/117) - Very large files and functions
- [#115](https://github.com/yafp/intuner/issues/115) - Session disposal and hand-over are fragile
- [#113](https://github.com/yafp/intuner/issues/113) - UI thread waits have no timeout
- [#101](https://github.com/yafp/intuner/issues/101) - Retry policy is too narrow
- [#98](https://github.com/yafp/intuner/issues/98) - Console capture appends text one character at a time
- [#95](https://github.com/yafp/intuner/issues/95) - Device report cache ignores the platform filter


## VERSION 0.4.20261226-232239
- [#82](https://github.com/yafp/intuner/issues/82) - Recover from unexpected menu and report errors and record privacy-safe local diagnostics.
- [#84](https://github.com/yafp/intuner/issues/84) - Report missing beta fields and unknown execution states as unavailable.
- [#88](https://github.com/yafp/intuner/issues/88) - Request selected app inventory fields and try server-side filtering with safe fallback.
- [#89](https://github.com/yafp/intuner/issues/89) - Batch service-health queries and try a server-side issue filter with safe fallback.
- [#90](https://github.com/yafp/intuner/issues/90) - Read saved preferences once during startup.
- [#91](https://github.com/yafp/intuner/issues/91) - Run offline checks on pushes and pull requests; branch protection still needs configuration.
- [#92](https://github.com/yafp/intuner/issues/92) - Enable the full PSScriptAnalyzer rule set with a Windows PowerShell 7.6 compatibility profile and avoid assigning the automatic `$Matches` variable. Review findings after the workflow runs.


## VERSION 0.4.20261226-222235
- [#94](https://github.com/yafp/intuner/issues/94) - Split long UI rendering functions into focused helpers.
- [#93](https://github.com/yafp/intuner/issues/93) - Centralize identity-bound cache reads, writes, and expiry.
- [#87](https://github.com/yafp/intuner/issues/87) - Reuse compatible device report snapshots in the primary-user mismatch report.
- [#86](https://github.com/yafp/intuner/issues/86) - Load logged-on users only for selected OS-version drill-down devices.
- [#83](https://github.com/yafp/intuner/issues/83) - Bound Graph request timeouts and disable SDK retries to avoid multiplying application retries.


## VERSION 0.4.20261226-171503
- Removing 7 no longer needed packages


## VERSION 0.4.20261226-165802
- [#80](https://github.com/yafp/intuner/issues/81) -  Upgrade Terminal.GUI from 1.19 to 2.60


## VERSION 0.4.20261225-230739
- [#80](https://github.com/yafp/intuner/issues/80) -  Kill Powershell v5 support.


## VERSION 0.4.20261225-220517
- Implemented debounced table filtering and an opt-in freshness/progress setting, disabled by default.
- Graph handling: Esc cancels paginated reads and retry waits; in-flight requests finish first.
- Search: Complete policy settings are cached for two minutes per Graph identity.


## VERSION 0.4.20261225-175911
- **Misc**
  - [#70](https://github.com/yafp/intuner/issues/70) -  Report Tab names cleanup


## VERSION 0.4.20261225-170756
- **Misc**
  - [#73](https://github.com/yafp/intuner/issues/73) -  Verify downloaded package
  - [#74](https://github.com/yafp/intuner/issues/74) -  Broaden static analysis - PSScriptanalyzer action 
  - [#75](https://github.com/yafp/intuner/issues/75) -  Accept higher permissions 
  - [#76](https://github.com/yafp/intuner/issues/76) -  Read Retry-After correctly 
  - [#77](https://github.com/yafp/intuner/issues/77) -  Rename $matches
  - [#78](https://github.com/yafp/intuner/issues/78) -  Encode the device ID



## VERSION 0.4.20261225-160731
- **Main Menu**
  - [#72](https://github.com/yafp/intuner/issues/72) - Remove Alert column

- **Search**
  - [#71](https://github.com/yafp/intuner/issues/71) - Add support for searching configuration policy setting strings
 
- **Themes**
  - [#69](https://github.com/yafp/intuner/issues/69) - Fixed Gray-ish theme & focus-color usage
  
- **Settings**
  - [#68](https://github.com/yafp/intuner/issues/68) - Align Settings Tabs

- **Reports**
  - [#67](https://github.com/yafp/intuner/issues/67) - Fixed Device Reports - OS Versions - Bad Requests



## VERSION 0.4.20261206-224610
- Restructured project folder (Moving code to SRC, Moving tests to TESTS)
- Moved project to Github -> https://github.com/yafp/intuner
- Massive adjustments to AGENTS.md - focusing on how AI should implement

- **MainMenu**
  - [#7](https://github.com/yafp/intuner/issues/7) - Adding a new Microsoft URL to the main menu - to easily access what Microsoft is currently developing
  - [#51](https://github.com/yafp/intuner/issues/51) - Fixed the broken coloring for Intune Health issues

- **Global Search:** Now displays Results for: <search phrase> in the results view
  - [#18](https://github.com/yafp/intuner/issues/18) - Improving menu for Global Search
  - [#49](https://github.com/yafp/intuner/issues/18) - Improving search for Catalog settings


- **Device Lookup:** Minor improvements to the following actions
  - [#32](https://github.com/yafp/intuner/issues/32) - Adding new action: Timeline
  - Show 'Compliance policies' 		-> removing duplicates
  - Show 'Configuration policies'	-> Adding supprt for throttling (KNOWN ISSUE - still persists)
	Configuration policies unavailable: Microsoft Graph is throttling requests (HTTP 429). Try again later; automatic retries may already have been attempted. 
  - Show 'Apps'						-> Added a colum state
									-> Include platform filtering
  - Lookup: Shortened both footers; sidebar actions remain available.

- **User Lookup:** 
  - [#42](https://github.com/yafp/intuner/issues/42) - Adding support for additional properties
  - Licenses: uses Microsoft’s public name reference. Unresolved names are flagged
  - Lookup: Shortened both footers; sidebar actions remain available.

- **Reports:**
  - Deployment Health: Uses the Intune install aggregate instead of the failing deviceStatuses endpoint.
  - [#9](https://github.com/yafp/intuner/issues/9) - Cleanup
  - [#16](https://github.com/yafp/intuner/issues/16) - Improvement to Device Sync Age Report
  - [#1](https://github.com/yafp/intuner/issues/1) - Improvement to Proactive Remediation overview report
  - [#26](https://github.com/yafp/intuner/issues/26) - Improving table formater
  - [#30](https://github.com/yafp/intuner/issues/30) - Improving windows compliance reporting
  - [#34](https://github.com/yafp/intuner/issues/34) - Minor adjustments to the Device Sync Age report
  - [#45](https://github.com/yafp/intuner/issues/45) - New report: Primary user != last logged in
  - [#53](https://github.com/yafp/intuner/issues/53) - Improved devices without primary user report
  
- **Audit:** 
  - Changes during last x days: Audit events now begin on the summary page; use PgDn for more.
  - [#19](https://github.com/yafp/intuner/issues/19) - Improving table output
  - [#20](https://github.com/yafp/intuner/issues/20) - Improving table output
  - [#21](https://github.com/yafp/intuner/issues/21) - Improving table output
  - [#22](https://github.com/yafp/intuner/issues/22) - Improving table output
  - [#23](https://github.com/yafp/intuner/issues/23) - Improving table output
  - [#24](https://github.com/yafp/intuner/issues/24) - Improving table output

- **Hygiene:** 
  - Review text now appears only for findings. Incomplete or contradictory app-assignment responses are no longer treated as proof an app is unassigned.

- **Intune Service Health:**
  - [#41](https://github.com/yafp/intuner/issues/41) - Show more issues in the table
  
- **About Intuner:**
  - [#40](https://github.com/yafp/intuner/issues/40) - Show info URL for each scope

- **General/Misc:**
  - [#64](https://github.com/yafp/intuner/issues/64) - Introduce Menubar
  - [#65](https://github.com/yafp/intuner/issues/65) - Introduce Basic Help
  - [#58](https://github.com/yafp/intuner/issues/58) - Show tray notifications for CSV exports
  - [#59](https://github.com/yafp/intuner/issues/59) - Settings - New tab "Notifications"
  - [#60](https://github.com/yafp/intuner/issues/60) - Notifications - On Intune Service Health issues
  - [#56](https://github.com/yafp/intuner/issues/56) - Introduce in-app popups via SCACE in all tables
  - [#52](https://github.com/yafp/intuner/issues/52) - Themes - Introducing storing user-selected themes
  - [#39](https://github.com/yafp/intuner/issues/39) - Introducing basic support for themes within "Settings"
  - [#38](https://github.com/yafp/intuner/issues/38) - Introducing Terminal.GUI (https://github.com/tui-cs/Terminal.Gui)
  - [#37](https://github.com/yafp/intuner/issues/37) - Dependency check for Microsoft.Graph.Authentication #37
  - [#36](https://github.com/yafp/intuner/issues/36) - Migrated sidebar actions to numeric shortcuts
  - Improved responsive UI
  - Sessions - Implemented session-aware cache clearing
  - Staged Device Lookup permissions, app-only assignment permission checks, and bounded Global Search retries.
  - Added cloud-aware Graph routing and an app-only license warning.
  - Architecture: recommend gradual separation of shared state; no refactor performed.
  - Updated outdated checks in intunerDevChecks.ps1, including UI, navigation, scopes and sync behavior.
  - Updated UI, User Lookup and checks.
  - Fixed assignment classification, collection validation, paging loops, hygiene checks and bounded retries.
  - [#8](https://github.com/yafp/intuner/issues/8) - CSV exports prefix formula-like text with an apostrophe; in-memory data stays unchanged. Spreadsheet save/reopen may remove that protection.
  - Isolated app-update data helpers into a separate module.
  - Device app states: No documented device-specific filter was verified. The existing beta path remains unchanged and may still fail; live-tenant investigation is needed.
  - Consolidated sidebar actions and responsive fallback; removed duplicate prompts.
  - Global Search now offers S for a new search; N still works.
  - [#10](https://github.com/yafp/intuner/issues/10) - Implemented some graph query improvement
  - [#25](https://github.com/yafp/intuner/issues/25) - Improving grahp/scope handling
  - [#27](https://github.com/yafp/intuner/issues/27) - Improving dev tests



## VERSION 0.4.1
- **Exporting:** Added structured report CSV export
- **Tenant:** The header shows the tenant display name when the Graph session has delegated `User.Read` or an appropriate organization/directory read permission. Otherwise, it shows the tenant ID and explains why the name is unavailable.


## VERSION 0.4.0 and before
- not documented