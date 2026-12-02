# INTUNER

## ABOUT
Intuner is a modular PowerShell terminal application that provides 
a consolidated administrative and reporting interface for Microsoft Intune through Microsoft Graph, 
with a strong focus on EUC/Service Desk usability, least-privilege Graph permissions, 
and a consistent responsive console UI.

## VERSION
0.4.20261202-125411


## FUNCTIONS
The following describes the Intuner functionality on a high-level. Only major functions are listed:

- Global Search
  - Global Search covers devices, scripts, remediations, compliance/configuration policies, available catalog settings, apps, app configuration/protection policies, enrollment configurations, Autopilot profiles, and Windows update policies. Queries support required words, quoted phrases, and `*` wildcards; catalog settings are definitions, not configured policy instances. Complete inventories may be reused for two minutes within the same identifiable Graph session; **R** refreshes them. Incomplete or oversized inventories are not cached.
- Device Lookup
  - Device Lookup provides managed-device details, optional policy/assignment data, and an explicit device-sync action. Basic lookup requires device-read permission; policy actions additionally require configuration-read permission. App-only and managed-identity assignment lookup also require the application permission `Directory.Read.All`; supplied tokens without an identifiable user are treated conservatively as app-only. Compliance rows are grouped by name, with different reported states retained; distinct policies with the same name are therefore combined. Policy results are reused for two minutes while viewing a device. Configuration states may not cover every policy type, and throttled requests can still fail after retries. App assignments show platform-matching targets for the device or its associated users; unknown platforms and unresolved targets can make the list incomplete. Target matches are not proof of applicability; installation states use the Graph beta device-status endpoint and may be unavailable or not reported. User Lookup provides user details and optional related data. Sync requires privileged operations permission; reports do not silently perform device actions.
- User Lookup
  - Provides access to details about single users.
- Reports
  - Offers a large number of pre-compiled reports
    - 1. **Application Reports**: Deployment Health, App overview and assignment audit, and Windows app updates. Select platforms for the overview; press **A** to load assignment audit details with the additional required permissions.
    - 2. **Device Reports**: Device Compliance, OS Versions, Hardware Models, Device Sync Age, Enrollment-Age, Duplicated Devices, Windows Battery, and Windows Primary User.
    - 3. **Policy Reports**: Compliance policies.
    - 4. **Script Reports**: Windows remediation overview, remediation failures, and platform-script overview.
- Audit & Change History
  - Audit & Change History uses Intune audit events, not Entra directory audit logs. Views include recent activity, configurable lookback, failed operations, administrator/policy/app changes, deleted objects, filtered remote device actions, and audit search. Coverage depends on retention and RBAC.
- Hygiene Scanner
  - Hygiene Scanner offers sixteen review-only checks for unused objects and suspicious configuration. Findings never automatically change or delete objects. Partial coverage is not treated as a clean result.
- Whats new in Microsoft Intune Prod
  - Links to Microsoft's Intune blog)
- Whats new in Microsoft Intune Development
  - Opens Microsoft's Intune features in development page in the default browser.
- Intune Service Health
  - Gives insights about the current health state of the Intune service by Microsoft


## NAVIGATION
- Menu shortcuts and contextual single-key actions execute without ENTER.
- **ENTER** confirms text input; 
- **ESC** cancels or returns.
- **R** reloads supported report views, retaining their selections during the current visit.
- **N** starts another search where offered.
- **PgUp/PgDn** navigate paginated content. Resizing preserves the logical position where possible.
- **C** exports CSV where offered.
- **E** exits from the Main Menu and offers to disconnect Microsoft Graph.

Contextual actions appear in the sidebar when space permits. The same shortcuts remain usable when the sidebar is hidden.


## GRAPH SCOPES
- `Device.Read.All`
- `DeviceManagementApps.Read.All`
- `DeviceManagementConfiguration.Read.All`
- `DeviceManagementManagedDevices.PrivilegedOperations.All`
- `DeviceManagementManagedDevices.Read.All`
- `DeviceManagementRBAC.Read.All`
- `DeviceManagementScripts.Read.All`
- `DeviceManagementServiceConfig.Read.All`
- `Directory.Read.All`
- `Group.Read.All`
- `Organization.Read.All`
- `ServiceHealth.Read.All`
- `User.Read.All`








########################################################################################################
# UNSORTED

## WINDOWS APP UPDATES
Open **Reports > Application Reports > App updates - Windows only**. Configure explicit mappings in [AppUpdateMappings.psd1](src/AppUpdateMappings.psd1); an entry can map an Intune Win32 app ID, a discovered app name and publisher, or both to a winget package ID. Names and publishers must match the discovered inventory exactly (case-insensitive). For example:

```powershell
@{
    Mappings = @(
        @{
            WingetId = 'Example.Product'
            IntuneAppId = '00000000-0000-0000-0000-000000000000'
            DetectedName = 'Example Product'
            DetectedPublisher = 'Example Publisher'
        }
    )
}
```

The report lists Intune Win32 packages and Windows discovered apps, including device names for mapped discoveries. Unmapped items and nonnumeric versions are `Unknown`; version comparisons do not infer approval or compatibility. Device inventory can be delayed or incomplete, particularly for personal devices. Win32 package `displayVersion` uses Graph beta; the MSI product version is used when it is absent.

With at least one mapping, the report downloads the complete signed public winget index and compares it locally; Intune inventory and mapping identifiers are not sent to winget. Windows, network access and the built-in Windows SQLite library are required. No apps or devices are changed.


## REPORT CSV EXPORT
On a report screen with structured rows, press **C** to export its tables and count summaries as UTF-8 CSV files. Files are saved directly in your configured **Downloads** folder (including redirected Downloads folders); multiple tables are written as separate files, and existing files are not overwritten.
The export result screen shows the saved paths or an error. Press **ENTER** or **ESC** to return to the same report page.

Exports use the already-loaded structured rows, including all pages and configured table columns, not just the visible terminal page. They do not issue new Graph requests. Report-list subviews export their own records. Plain-text output and warnings are not exported; CSV availability does not imply every metric on a screen is included.

Filenames include the report breadcrumb and timestamp; multiple tables receive numbered files, with count summaries stored separately. Treat downloaded reports as tenant data and handle them according to your organization's data policies.
