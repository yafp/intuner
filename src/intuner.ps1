#requires -Version 5.1

# - INTUNER 0.4.20261207-134454: Graph-based Intune reporting and device assistance.
# - Menu-driven search, device/user lookup, reports, audits, hygiene, and service health.
# - Requires PowerShell 5.1+, Microsoft.Graph.Authentication, and restored Terminal.Gui dependencies.
# - Graph operations require an active connection and their feature-specific scopes.
# - Loads the application module and starts the interactive menu.

<#
.SYNOPSIS
    Starts the interactive Intuner application.
.DESCRIPTION
    Imports the Intuner module and starts its menu for Microsoft Intune searches,
    lookups, reports, audit history, and configuration hygiene.
    Intuner asks before signing in if no Microsoft Graph connection exists.
.EXAMPLE
    .\src\intuner.ps1

    Starts Intuner from the repository root.
.EXAMPLE
    Get-Help .\src\intuner.ps1 -Full

    Displays help for the launcher without starting the application.
.NOTES
    Requires an interactive terminal, PowerShell 5.1 or newer, and
    Microsoft.Graph.Authentication, and restored Terminal.Gui dependencies.
    Graph queries require appropriate permissions.
.LINK
    https://github.com/yafp/intuner
#>
[CmdletBinding()]
param()

function Test-IntunerGraphAuthenticationDependency {
	<#
	.SYNOPSIS
	    Checks whether the Microsoft Graph Authentication module is installed.
	.DESCRIPTION
	    Verifies that Microsoft.Graph.Authentication is available to this PowerShell
	    installation and prints an installation command when it is missing.
	.EXAMPLE
	    Test-IntunerGraphAuthenticationDependency

	    Checks for the required Microsoft Graph PowerShell module.
	.EXAMPLE
	    Get-Help Test-IntunerGraphAuthenticationDependency -Full

	    Displays help for the dependency check.
	.NOTES
	    Does not install modules automatically.
	.LINK
	    https://learn.microsoft.com/powershell/module/powershellget/install-module
	#>
	$irGraphAuthenticationModule = Get-Module -ListAvailable -Name 'Microsoft.Graph.Authentication' | Select-Object -First 1
	if ($null -ne $irGraphAuthenticationModule) {
		return $true
	}

	Write-Host 'Required PowerShell module Microsoft.Graph.Authentication is not installed.' -ForegroundColor Red
	Write-Host 'Install it for your user, then start INTUNER again:' -ForegroundColor Yellow
	Write-Host 'Install-Module -Name Microsoft.Graph.Authentication -Scope CurrentUser -Repository PSGallery' -ForegroundColor Cyan
	return $false
}

if (-not (Test-IntunerGraphAuthenticationDependency)) {
	return
}

Import-Module -Name (Join-Path $PSScriptRoot 'Intuner.psd1') -Force -ErrorAction Stop
Start-Intuner