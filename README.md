<div align="center">

<img src=".github/logo/intuner_logo.png" width="256" alt="Intuner logo"/>

# INTUNER

Intuner is a modular PowerShell terminal application that provides 
a consolidated administrative and reporting interface for Microsoft Intune through Microsoft Graph, 
with a strong focus on EUC/Service Desk usability, least-privilege Graph permissions, 
and a consistent responsive console UI.

![Platform](https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D4)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207.6-5391FE)
![License](https://img.shields.io/badge/license-MIT-green)


![Intuner UI Screenshot](https://raw.githubusercontent.com/yafp/intuner/refs/heads/main/.github/screenshots/Intuner_00_MainMenu.png)
<details>
<summary>More screenshots</summary>

<b>Global Search:</b>
![Intuner UI Screenshot](https://raw.githubusercontent.com/yafp/intuner/refs/heads/main/.github/screenshots/Intuner_01_GlobalSearch.png)

<b>Device Lookup:</b>
![Intuner UI Screenshot](https://raw.githubusercontent.com/yafp/intuner/refs/heads/main/.github/screenshots/Intuner_02_DeviceLookup.png)

<b>User Lookup:</b>
![Intuner UI Screenshot](https://raw.githubusercontent.com/yafp/intuner/refs/heads/main/.github/screenshots/Intuner_03_UserLookup.png)

<b>Report Categories:</b>
![Intuner UI Screenshot](https://raw.githubusercontent.com/yafp/intuner/refs/heads/main/.github/screenshots/Intuner_04_Reports.png)

<b>Audit:</b>
![Intuner UI Screenshot](https://raw.githubusercontent.com/yafp/intuner/refs/heads/main/.github/screenshots/Intuner_05_Audit.png)

<b>Hygiene:</b>
![Intuner UI Screenshot](https://raw.githubusercontent.com/yafp/intuner/refs/heads/main/.github/screenshots/Intuner_06_Hygiene.png)

</details>

</div>

## VERSION
0.4.20261205-205517

## GETTING STARTED
### DEPENDENCIES
#### POWERSHELL MODULES
You need at least the following PowerShell module installed
- `Microsoft.Graph.Authentication`

In case you are missing it - execute:
`Install-Module -Name Microsoft.Graph.Authentication -Scope CurrentUser -Repository PSGallery`

  
#### MICROSOFT GRAPH PERMISSIONS
Permissions are checked per feature, so you don’t need every scope below for every task; use **About Intuner** to 
- see which are available
- and request missing ones when needed (admin consent may be required).

Overall the following scopes are used:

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



The **About Intuner** view shows an overview about all scopes and their availability for the account.

### LAUNCHING IT
Currently Intuner does not yet support an install routine. Therefore you have to
- Download / unpack the current source
- Execute `.\src\intuner.ps1`


## USAGE
### FUNCTIONS
The following describes the Intuner functionality on a high-level. Only major functions are listed:

- **Global Search**
  - Global Search covers devices, scripts, remediations, compliance/configuration policies, available catalog settings, apps, app configuration/protection policies, enrollment configurations, Autopilot profiles, and Windows update policies. Queries support required words, quoted phrases, and `*` wildcards; catalog settings are definitions, not configured policy instances. Complete inventories may be reused for two minutes within the same identifiable Graph session; **R** refreshes them. Incomplete or oversized inventories are not cached.
- **Device Lookup**
  - Device Lookup provides managed-device details, optional policy/assignment data, and an explicit device-sync action. Basic lookup requires device-read permission; policy actions additionally require configuration-read permission. App-only and managed-identity assignment lookup also require the application permission `Directory.Read.All`; supplied tokens without an identifiable user are treated conservatively as app-only. Compliance rows are grouped by name, with different reported states retained; distinct policies with the same name are therefore combined. Policy results are reused for two minutes while viewing a device. Configuration states may not cover every policy type, and throttled requests can still fail after retries. App assignments show platform-matching targets for the device or its associated users; unknown platforms and unresolved targets can make the list incomplete. Target matches are not proof of applicability; installation states use the Graph beta device-status endpoint and may be unavailable or not reported. User Lookup provides user details and optional related data. Sync requires privileged operations permission; reports do not silently perform device actions.
- **User Lookup**
  - Provides access to details about single users.
- **Reports**
  - Offers a large number of pre-compiled reports
    - 1. **Application Reports**: Deployment Health, App overview and assignment audit, and Windows app updates. Select platforms for the overview; press **A** to load assignment audit details with the additional required permissions.
    - 2. **Device Reports**: Device Compliance, OS Versions, Hardware Models, Device Sync Age, Enrollment-Age, Duplicated Devices, Windows Battery, and Windows Primary User.
    - 3. **Policy Reports**: Compliance policies.
    - 4. **Script Reports**: Windows remediation overview, remediation failures, and platform-script overview.
- **Audit & Change History**
  - Audit & Change History uses Intune audit events, not Entra directory audit logs. Views include recent activity, configurable lookback, failed operations, administrator/policy/app changes, deleted objects, filtered remote device actions, and audit search. Coverage depends on retention and RBAC.
- **Hygiene Scanner**
  - Hygiene Scanner offers 15 review-only checks for unused objects and suspicious configuration. Findings never automatically change or delete objects. Partial coverage is not treated as a clean result.
- **Whats new in Microsoft Intune Prod**
  - Links to Microsoft's Intune blog
- **Whats new in Microsoft Intune Development**
  - Opens Microsoft's Intune features in development page in the default browser.
- **Intune Service Health**
  - Gives insights about the current health state of the Intune service by Microsoft

### NAVIGATION
- Menu shortcuts and contextual single-key actions execute without ENTER.
- **ENTER** confirms text input; 
- **ESC** cancels or returns.
- **R** reloads supported report views, retaining their selections during the current visit.
- **N** starts another search where offered.
- **PgUp/PgDn** navigate paginated content. Resizing preserves the logical position where possible.
- **C** exports CSV where offered.
- **E** exits from the Main Menu and offers to disconnect Microsoft Graph.

Contextual actions appear in the sidebar when space permits. The same shortcuts remain usable when the sidebar is hidden.

## COMPATIBILITY
- Windows PowerShell 5.1 and PowerShell 7.6 are the current compatibility targets. Offline core checks were run on 5.1.26100.9711 and 7.6.10.
- Microsoft.Graph.Authentication 2.25.0 on 5.1 and 2.41.2 on 7.6.10 were verified to import and expose the required commands. Live Graph behavior and other versions were not verified in these checks.
