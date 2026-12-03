#requires -Version 5.1

# - INTUNER 0.4.20261203-195256: Graph-based Intune reporting and device assistance.
# - Menu-driven search, device/user lookup, reports, audits, hygiene, and service health.
# - Requires PowerShell 5.1+ and Microsoft.Graph.Authentication.
# - Graph operations require an active connection and their feature-specific scopes.
# - Loads the application module and starts the interactive menu.

[CmdletBinding()]
param()

Import-Module -Name (Join-Path $PSScriptRoot 'Intuner.psd1') -Force -ErrorAction Stop
Start-Intuner