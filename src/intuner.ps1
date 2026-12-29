# - INTUNER 0.4.20261226-232239: Graph-based Intune reporting and device assistance.
# - Menu-driven search, device/user lookup, reports, audits, hygiene, and service health.
# - Requires PowerShell 7.6+ and restored Terminal.Gui dependencies; Graph Authentication loads for Graph features.
# - Graph operations require an active connection and their feature-specific scopes.
# - Loads the application module and starts the interactive menu.

<#
.SYNOPSIS
    Starts the interactive Intuner application.
.DESCRIPTION
    Imports the Intuner module and starts its menu for Microsoft Intune searches,
    lookups, reports, audit history, and configuration hygiene.
    The Main Menu opens before loading or connecting Microsoft Graph. After a
    three-second idle delay, or when a Graph-backed feature is selected, Intuner
    loads Graph Authentication and asks before signing in when needed.
.EXAMPLE
    .\src\intuner.ps1

    Starts Intuner from the repository root.
.EXAMPLE
    Get-Help .\src\intuner.ps1 -Full

    Displays help for the launcher without starting the application.
.NOTES
    Requires an interactive terminal, PowerShell 7.6 or newer, and
    restored Terminal.Gui dependencies. Microsoft.Graph.Authentication is required
    for Graph-backed features.
    Graph queries require appropriate permissions.
.LINK
    https://github.com/yafp/intuner
#>
[CmdletBinding()]
param()

if ($PSVersionTable.PSEdition -ne 'Core' -or $PSVersionTable.PSVersion -lt [version]'7.6') {
    throw 'INTUNER requires PowerShell 7.6 or newer. Windows PowerShell 5.x is not supported. Install PowerShell 7.6 or newer and run this script with pwsh.'
}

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

    Write-Host 'Microsoft.Graph.Authentication is not installed; Graph-backed features are unavailable.' -ForegroundColor Red
    Write-Host 'Install it for your user, then start INTUNER again:' -ForegroundColor Yellow
    Write-Host 'Install-Module -Name Microsoft.Graph.Authentication -Scope CurrentUser -Repository PSGallery' -ForegroundColor Cyan
    return $false
}

if (-not (Test-IntunerGraphAuthenticationDependency)) {
    return
}

$startup = $null
$cancellation = $null
$pending = $null
try {
    if ([Environment]::UserInteractive -and -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected) {
        $cancellation = [System.Threading.CancellationTokenSource]::new()
        $startup = [PowerShell]::Create()
        $animation = {
            param([System.Threading.CancellationToken]$token)
            $ErrorActionPreference = 'Stop'
            $frames = '|/-\'
            $frame = 0
            while (-not $token.IsCancellationRequested) {
                $width = if ([Console]::IsOutputRedirected) { 80 } else { [Math]::Max(1, [Console]::WindowWidth - 1) }
                $message = 'Starting INTUNER {0}' -f $frames[$frame % $frames.Length]
                if ($message.Length -gt $width) { $message = $message.Substring(0, $width) }
                [Console]::Write("`r" + $message.PadRight($width))
                $frame++
                [void]$token.WaitHandle.WaitOne(120)
            }
        }
        [void]$startup.AddScript($animation.ToString()).AddArgument($cancellation.Token)
        $pending = $startup.BeginInvoke()
    }
    $module = Import-Module -Name (Join-Path $PSScriptRoot 'Intuner.psd1') -Force -PassThru -ErrorAction Stop
    & $module { Initialize-IntunerTerminalGui }
}
finally {
    if ($null -ne $cancellation) {
        $cancellation.Cancel()
        try {
            if ($null -ne $pending) { [void]$startup.EndInvoke($pending) }
        }
        finally {
            if ($null -ne $startup) { $startup.Dispose() }
            $cancellation.Dispose()
            $width = [Math]::Max(1, [Console]::WindowWidth - 1)
            [Console]::Write("`r" + (' ' * $width) + "`r")
        }
    }
}
Start-Intuner