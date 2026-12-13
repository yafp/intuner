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
[![CodeQL](https://github.com/yafp/intuner/actions/workflows/github-code-scanning/codeql/badge.svg)](https://github.com/yafp/intuner/actions/workflows/github-code-scanning/codeql)
[![DevSkim](https://github.com/yafp/intuner/actions/workflows/devskim.yml/badge.svg)](https://github.com/yafp/intuner/actions/workflows/devskim.yml)
[![GitHub contributors](https://img.shields.io/github/contributors/yafp/badges.svg)](https://GitHub.com/yafp/badges/graphs/contributors/)

</div>

![Intuner UI Screenshot](https://raw.githubusercontent.com/yafp/intuner/refs/heads/main/.github/screenshots/Intuner_00_MainMenu.png)
<details>
<summary>Show all screenshots</summary>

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

## VERSION
0.4.20261213-162048

## WHY INTUNER
- **Work faster:** Access Intune information directly from your terminal without navigating multiple portals.
- **Find what matters:** Quickly search, explore, and inspect devices, applications, policies, and configurations.
- **Built for IT professionals:** Streamline everyday troubleshooting and administration with a keyboard-driven interface.

## FEATURES
The following describes the Intuner functionality on a high-level. Only major functions are listed:
- **Global Search**
  - Global Search covers apps, policies, enrollment, Autopilot, scripts, remediations, and Windows updates. Selecting only Devices opens Device Lookup. Supports required words, quoted phrases, and * wildcards.
- **Device Lookup**
  - Device Lookup provides device details, policies, assignments, and manual sync. Requires device-read, additional configuration-read for policies, and Directory.Read.All application permission for app-only assignment queries.
- **User Lookup**
  - Provides user details and optional related data. User and Device Lookup support `*` wildcards; User Lookup's Reload action (`Ctrl+R`) clears its cached inventory for the next search.
- **Settings Catalog Lookup**
  - Searches Microsoft's Settings Catalog definitions independently of tenant policy inventory.
- **Reports**
  - Offers a large number of pre-compiled reports
    - **Applications**: Deployment Health, App overview and assignment audit, and Windows app updates. Select platforms for the overview; press **A** to load assignment audit details with the additional required permissions.
    - **Devices**: Device Compliance, OS Versions, Hardware Models, Device Sync Age, Enrollment-Age, Duplicated devices, Battery Capacity, No primary user, and Primary user mismatch.
    - **Policies**: Compliance policies.
    - **Scripts**: Windows remediation overview, remediation failures, and platform-script overview.
- **Audit & Change History**
  - Audit & Change History uses Intune audit events, not Entra directory audit logs. Activity by date supports a configurable lookback and either all activity or likely changes, alongside failed operations, administrator/policy/app changes, deleted objects, filtered remote device actions, and audit search. Coverage depends on retention and RBAC.
- **Hygiene Scanner**
  - Hygiene Scanner offers 16 review-only checks for unused objects and suspicious configuration. Findings never automatically change or delete objects. Partial coverage is not treated as a clean result.
- **Microsoft - What's new in Production**
  - Links to Microsoft's Intune blog
- **Microsoft - What's new in Development**
  - Opens Microsoft's Intune features in development page in the default browser.
- **Intune Service Health**
  - Gives insights about the current health state of the Intune service by Microsoft. Optional desktop notifications can report health-state transitions.
- **Settings**
  - The selected terminal theme, optional operation timings, and desktop-notification preferences are saved for the current user and restored on the next launch. Notifications include CSV exports and Intune service-health changes.


## REQUIREMENTS
- Windows
- Powershell 5 or 7

### POWERSHELL MODULES
You need at least the following PowerShell module installed
- `Microsoft.Graph.Authentication`

INTUNER loads this module after the Main Menu has been idle for three seconds, or
when you select a Graph-backed feature. The Main Menu, Settings, and About view
are available before connecting; About actions that request or reconnect Graph
permissions prompt for a connection when needed.

In case you are missing it - please execute:

`Install-Module -Name Microsoft.Graph.Authentication -Scope CurrentUser -Repository PSGallery`

### TERMINAL.GUI DEPENDENCIES
The interactive UI also requires these pinned local NuGet packages:

- `Terminal.Gui` 1.19.0
- `NStack.Core` 1.1.1
- `System.ValueTuple` 4.5.0
- `System.Management` 9.0.4
- `System.CodeDom` 9.0.4

From the repository root, restore them with:

`.\tests\Restore-IntunerTerminalGui.ps1`

PowerShell 7 uses the pinned .NET 8 `System.Management` and `System.CodeDom` assemblies. Windows PowerShell 5.1 uses its .NET Framework runtime assets. Startup checks the Graph module, restored packages, and required runtime assemblies; it does not download dependencies automatically.



### MICROSOFT GRAPH PERMISSIONS
Permissions are checked per feature, so you don’t need every scope below for every task; use **About Intuner** to
- see which are available
- and request missing ones when needed (admin consent may be required).

#### GRAPH SCOPES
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

## QUICKSTART
Currently Intuner does not yet support an install routine. Therefore you have to
- Download / unpack the current source
- Execute `.\src\intuner.ps1`


## NAVIGATION
- Menu shortcuts and contextual single-key actions execute without ENTER.
- **ENTER** confirms text input; 
- **ESC** cancels or returns.
- **R** reloads supported report views, retaining their selections during the current visit.
- **S** starts another search where offered.
- **Arrows/PgUp/PgDn** navigate native tables and text. Resizing preserves the logical position where possible.
- **C** exports CSV where offered.
- **E** exits from the Main Menu and offers to disconnect Microsoft Graph.

Contextual actions appear in the sidebar when space permits. The same shortcuts remain usable when the sidebar is hidden.
