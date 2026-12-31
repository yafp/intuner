# REQUIREMENTS
## POWERSHELL MODULES
You need at least the following PowerShell module installed
- `Microsoft.Graph.Authentication`

In case you are missing it - please execute:

`Install-Module -Name Microsoft.Graph.Authentication -Scope CurrentUser -Repository PSGallery`

## TERMINAL.GUI DEPENDENCIES
The interactive UI also requires these pinned local NuGet packages:

- `Terminal.Gui` 2.6.0 and its pinned .NET 10 managed and native dependencies

From the repository root, restore them with:

`.\tests\Restore-IntunerTerminalGui.ps1`

Terminal.Gui 2.6.0 runs in an isolated assembly load context so its .NET 10 dependencies do not replace PowerShell's host assemblies. Startup verifies the pinned package and architecture-specific native asset hashes; it does not download dependencies automatically.



## MICROSOFT GRAPH PERMISSIONS
Permissions are checked per feature, so you don’t need every scope below for every task; use **About** to
- see which are available
- and request missing ones when needed (admin consent may be required).

### GRAPH SCOPES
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