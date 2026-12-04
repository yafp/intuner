#requires -Version 5.1

# - INTUNER 0.4.20261204-153152: Graph-based Intune reporting and device assistance.
# - Menu-driven search, device/user lookup, reports, audits, hygiene, and service health.
# - Requires PowerShell 5.1+ and Microsoft.Graph.Authentication.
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
    Microsoft.Graph.Authentication. Graph queries require appropriate permissions.
.LINK
    https://github.com/yafp/intuner
#>
[CmdletBinding()]
param()

Import-Module -Name (Join-Path $PSScriptRoot 'Intuner.psd1') -Force -ErrorAction Stop
Start-Intuner