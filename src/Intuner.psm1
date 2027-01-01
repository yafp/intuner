#requires -Version 7.6

function Format-IntunerVersion {
    <#
    .SYNOPSIS
        Formats milestone and development module versions for display.
    .DESCRIPTION
        Converts a numeric date and time revision into a validated development-build timestamp.
    .PARAMETER moduleVersion
        Three-component milestone or four-component development module version.
    .EXAMPLE
        Format-IntunerVersion -ModuleVersion ([version]'0.5.0')
    .EXAMPLE
        Format-IntunerVersion -ModuleVersion ([version]'0.4.20261202.1')
    .NOTES
        Development timestamps use local build time and preserve leading zeroes.
    .LINK
        https://learn.microsoft.com/dotnet/api/system.version
    #>
    param([Parameter(Mandatory)][version]$moduleVersion)

    if ($moduleVersion.Revision -lt 0) { return $moduleVersion.ToString() }
    $timestamp = '{0:D8}-{1:D6}' -f $moduleVersion.Build, $moduleVersion.Revision
    $parsed = [datetime]::MinValue
    if (-not [datetime]::TryParseExact($timestamp, 'yyyyMMdd-HHmmss', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsed)) {
        throw ('Invalid development-build timestamp in module version: {0}' -f $moduleVersion)
    }
    return '{0}.{1}.{2}' -f $moduleVersion.Major, $moduleVersion.Minor, $timestamp
}

function Get-IntunerThemePreference {
    <#
    .SYNOPSIS
        Loads the saved theme preference.
    .DESCRIPTION
        Returns a supported saved theme, migrates replaced theme names, and otherwise uses the default theme with a visible warning.
    .EXAMPLE
        Get-IntunerThemePreference
    .EXAMPLE
        $theme = Get-IntunerThemePreference

        Loads a valid saved theme or returns the default.
    .NOTES
        Internal helper for application settings.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    if ([string]::IsNullOrWhiteSpace($script:irThemePreferencePath)) {
        $script:irThemePreferenceWarning = 'User settings path is unavailable; using the default theme.'
        return 'Dracula'
    }
    if ($null -eq $script:irSavedSettings) { return 'Dracula' }

    try {
        $settings = $script:irSavedSettings
        $savedTheme = [string]$settings.Theme
        if ($savedTheme -eq 'Transylvania (Default)') { return 'Transylvania' }
        if ($savedTheme -eq 'Catppuccin') { return 'Redmondish' }
        if ($savedTheme -eq 'Solarized Light') { return 'Dracula' }
        if ($savedTheme -in $script:irThemeOptions) { return $savedTheme }
        $script:irThemePreferenceWarning = 'Saved theme is unavailable; using the default theme.'
    }
    catch {
        $script:irThemePreferenceWarning = 'Saved theme could not be loaded; using the default theme. {0}' -f $_.Exception.Message
    }
    return 'Dracula'
}

function Get-IntunerTimingPreference {
    <#
    .SYNOPSIS
        Loads the saved operation-timing preference.
    .DESCRIPTION
        Returns false for older settings without the preference and reports malformed settings.
    .EXAMPLE
        Get-IntunerTimingPreference
    .EXAMPLE
        $showTimings = Get-IntunerTimingPreference

        Loads the current user's saved timing preference.
    .NOTES
        Internal helper for application settings.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/convertfrom-json
    #>
    if ($null -eq $script:irSavedSettings) { return $false }
    try {
        $settings = $script:irSavedSettings
        if ($null -eq $settings.ShowTimings) { return $false }
        if ($settings.ShowTimings -isnot [bool]) { throw 'ShowTimings must be a Boolean.' }
        return $settings.ShowTimings
    }
    catch {
        $script:irThemePreferenceWarning = 'Saved preferences could not be loaded: {0}' -f $_.Exception.Message
        return $false
    }
}

function Get-IntunerNotificationPreferences {
    <#
    .SYNOPSIS
        Loads the current user's desktop-notification preferences.
    .DESCRIPTION
        Reads the app-wide notification setting and the CSV-export and service-health section settings. Update notifications remain disabled until supported.
    .EXAMPLE
        Get-IntunerNotificationPreferences
    .EXAMPLE
        $preferences = Get-IntunerNotificationPreferences
    .NOTES
        Missing fields use safe defaults for settings files created by older Intuner versions.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/convertfrom-json
    #>
    $preferences = @{ Enabled = $false; CsvExport = $true; ServiceHealth = $true }
    if ($null -eq $script:irSavedSettings) { return $preferences }
    try {
        $settings = $script:irSavedSettings
        if ($null -eq $settings.Notifications) { return $preferences }
        foreach ($name in @('Enabled', 'CsvExport', 'ServiceHealth')) {
            $value = $settings.Notifications.$name
            if ($null -ne $value) {
                if ($value -isnot [bool]) { throw ('Notifications.{0} must be a Boolean.' -f $name) }
                $preferences[$name] = $value
            }
        }
    }
    catch {
        $script:irThemePreferenceWarning = 'Saved notification preferences could not be loaded: {0}' -f $_.Exception.Message
    }
    return $preferences
}

function Get-IntunerDataStatusPreference {
    <#
    .SYNOPSIS
        Loads the data freshness and progress preference.
    .DESCRIPTION
        Defaults to off for older settings and reports malformed values.
    .EXAMPLE
        Get-IntunerDataStatusPreference
    .EXAMPLE
        $enabled = Get-IntunerDataStatusPreference
    .NOTES
        The preference applies to the current user.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/convertfrom-json
    #>
    if ($null -eq $script:irSavedSettings) { return $false }
    try {
        $settings = $script:irSavedSettings
        if ($null -eq $settings.ShowDataStatus) { return $false }
        if ($settings.ShowDataStatus -isnot [bool]) { throw 'ShowDataStatus must be a Boolean.' }
        return $settings.ShowDataStatus
    }
    catch {
        $script:irThemePreferenceWarning = 'Saved preferences could not be loaded: {0}' -f $_.Exception.Message
        return $false
    }
}

function Get-IntunerServiceHealthStates {
    <#
    .SYNOPSIS
        Loads previously observed service-health states keyed by a tenant hash.
    .DESCRIPTION
        Restores only healthy/issues state markers and never stores a plaintext tenant identifier.
    .EXAMPLE
        Get-IntunerServiceHealthStates
    .EXAMPLE
        $states = Get-IntunerServiceHealthStates
    .NOTES
        Internal notification-state helper.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/convertfrom-json
    #>
    $states = @{}
    if ($null -eq $script:irSavedSettings) { return $states }
    try {
        $settings = $script:irSavedSettings
        if ($null -eq $settings.ServiceHealthStates) { return $states }
        foreach ($property in $settings.ServiceHealthStates.PSObject.Properties) {
            if ($property.Name -match '^[A-Fa-f0-9]{64}$' -and [string]$property.Value -in @('Healthy', 'Issues')) {
                $states[$property.Name] = [string]$property.Value
            }
        }
    }
    catch {
        $script:irThemePreferenceWarning = 'Saved service-health notification state could not be loaded: {0}' -f $_.Exception.Message
    }
    return $states
}

function Save-IntunerThemePreference {
    <#
    .SYNOPSIS
        Saves the current user's application preferences.
    .DESCRIPTION
        Atomically writes the validated theme, timing, data status, notification, and service-health state preferences to the current user's INTUNER settings file.
    .PARAMETER Theme
        Theme name to persist.
    .EXAMPLE
        Save-IntunerThemePreference -Theme 'Old-School'
    .EXAMPLE
        Save-IntunerThemePreference -Theme 'Dracula'

        Persists the selected theme for the current user.
    .NOTES
        Internal helper for application settings.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string]$Theme)

    if ($Theme -notin $script:irThemeOptions) { throw ('Unsupported theme: {0}' -f $Theme) }
    if ([string]::IsNullOrWhiteSpace($script:irThemePreferencePath)) { throw 'User settings path is unavailable.' }

    $directory = Split-Path -Parent $script:irThemePreferencePath
    [void][System.IO.Directory]::CreateDirectory($directory)
    $tempPath = '{0}.{1}.tmp' -f $script:irThemePreferencePath, [guid]::NewGuid().ToString('N')
    $backupPath = $tempPath + '.bak'
    try {
        $json = ConvertTo-Json -InputObject @{
            Theme = $Theme
            ShowTimings = [bool]$script:irShowTimings
            ShowDataStatus = [bool]$script:irShowDataStatus
            Notifications = @{
                Enabled = [bool]$script:irNotificationsEnabled
                CsvExport = [bool]$script:irCsvExportNotificationsEnabled
                ServiceHealth = [bool]$script:irServiceHealthNotificationsEnabled
            }
            ServiceHealthStates = $script:irServiceHealthStates
        } -Depth 5 -Compress
        [System.IO.File]::WriteAllText($tempPath, $json, [System.Text.UTF8Encoding]::new($false))
        if ([System.IO.File]::Exists($script:irThemePreferencePath)) {
            [System.IO.File]::Replace($tempPath, $script:irThemePreferencePath, $backupPath)
        }
        else {
            [System.IO.File]::Move($tempPath, $script:irThemePreferencePath)
        }
    }
    finally {
        if ([System.IO.File]::Exists($tempPath)) { [System.IO.File]::Delete($tempPath) }
        if ([System.IO.File]::Exists($backupPath)) { [System.IO.File]::Delete($backupPath) }
    }
}

# INTUNER application entry point. Feature sources share this module's state.
$irConfiguration = Import-PowerShellDataFile -Path (Join-Path $PSScriptRoot 'Intuner.psd1')
$script:intunerName = [string]$irConfiguration.PrivateData.Intuner.Name
$script:intunerDescription = [string]$irConfiguration.PrivateData.Intuner.Description
$script:intunerVersion = Format-IntunerVersion -ModuleVersion $irConfiguration.ModuleVersion
$script:irAppUpdateMappingPath = Join-Path $PSScriptRoot 'AppUpdateMappings.psd1'
$script:irTerminalGuiSourcePath = $PSScriptRoot
$script:irThemeOptions = @('Dracula', 'Gray-ish', 'Monokai', 'Old-School', 'Redmondish', 'Transylvania')
$irAppDataPath = [Environment]::GetFolderPath('ApplicationData')
$script:irThemePreferencePath = if ([string]::IsNullOrWhiteSpace($irAppDataPath)) { '' } else { Join-Path $irAppDataPath 'INTUNER\settings.json' }
$script:irThemePreferenceWarning = ''
$script:irSavedSettings = $null
if ($script:irThemePreferencePath -and [System.IO.File]::Exists($script:irThemePreferencePath)) {
    try {
        $script:irSavedSettings = Get-Content -LiteralPath $script:irThemePreferencePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $script:irSavedSettings) { throw 'Settings must contain a JSON object.' }
    }
    catch { $script:irThemePreferenceWarning = 'Saved preferences could not be loaded: {0}' -f $_.Exception.Message }
}
$script:irTheme = Get-IntunerThemePreference
$script:irShowTimings = Get-IntunerTimingPreference
$script:irShowDataStatus = Get-IntunerDataStatusPreference
$irNotificationPreferences = Get-IntunerNotificationPreferences
$script:irNotificationsEnabled = [bool]$irNotificationPreferences.Enabled
$script:irCsvExportNotificationsEnabled = [bool]$irNotificationPreferences.CsvExport
$script:irServiceHealthNotificationsEnabled = [bool]$irNotificationPreferences.ServiceHealth
$script:irServiceHealthStates = Get-IntunerServiceHealthStates
Import-Module -Name (Join-Path $PSScriptRoot 'Modules\Intuner.AppUpdateData.psm1') -Scope Local -ErrorAction Stop

$script:irFeatureGroups = @{
    Core = @('Modules\Intuner.UI.psm1', 'Modules\Intuner.Graph.psm1', 'Modules\Intuner.Core.psm1', 'Modules\Intuner.Notifications.psm1', 'Modules\Intuner.TerminalGui.psm1')
    Reports = @('Modules\Intuner.ReportPresentation.psm1', 'Modules\Intuner.Reports.psm1')
    ReportViews = @('Modules\Intuner.ReportPresentation.psm1', 'Modules\Intuner.Reports.psm1', 'Modules\Intuner.Search.psm1', 'Modules\Intuner.DeviceLookup.psm1', 'Modules\Intuner.DeviceReports.psm1', 'Modules\Intuner.WorkloadReports.psm1')
    Shared = @('Modules\Intuner.ReportPresentation.psm1', 'Modules\Intuner.Reports.psm1', 'Modules\Intuner.Search.psm1', 'Modules\Intuner.DeviceLookup.psm1')
    UserLookup = @('Modules\Intuner.ReportPresentation.psm1', 'Modules\Intuner.Reports.psm1', 'Modules\Intuner.Search.psm1', 'Modules\Intuner.DeviceLookup.psm1', 'Modules\Intuner.UserLookup.psm1')
    Audit = @('Modules\Intuner.ReportPresentation.psm1', 'Modules\Intuner.Audit.psm1')
    Hygiene = @('Modules\Intuner.ReportPresentation.psm1', 'Modules\Intuner.Reports.psm1', 'Modules\Intuner.Search.psm1', 'Modules\Intuner.DeviceLookup.psm1', 'Modules\Intuner.Hygiene.psm1')
    AppUpdates = @('Modules\Intuner.ReportPresentation.psm1', 'Modules\Intuner.Reports.psm1', 'Modules\Intuner.Search.psm1', 'Modules\Intuner.DeviceLookup.psm1', 'Modules\Intuner.AppUpdates.psm1')
    ServiceHealth = @('Modules\Intuner.ReportPresentation.psm1', 'Modules\Intuner.Reports.psm1', 'Modules\Intuner.Search.psm1', 'Modules\Intuner.Notifications.psm1', 'Modules\Intuner.ServiceHealth.psm1')
}
$script:irLoadedFeatureFiles = @{}

function Import-IntunerFeatureModules {
    <#
    .SYNOPSIS
        Loads a feature group when the user opens it.
    .DESCRIPTION
        Dot-sources the requested feature files once and registers their functions in the root module scope.
    .PARAMETER Group
        Feature group to load.
    .EXAMPLE
        Import-IntunerFeatureModules -Group Shared
    .EXAMPLE
        Import-IntunerFeatureModules -Group @('Shared', 'UserLookup')
    .NOTES
        Shared search, reporting, and device-lookup helpers have cross-feature dependencies and load together.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_functions
    #>
    param([Parameter(Mandatory)][string[]]$Group)

    foreach ($featureGroup in $Group) {
        if (-not $script:irFeatureGroups.ContainsKey($featureGroup)) {
            throw ('Unknown INTUNER feature group: {0}' -f $featureGroup)
        }
        foreach ($featureFile in $script:irFeatureGroups[$featureGroup]) {
            if ($script:irLoadedFeatureFiles.ContainsKey($featureFile)) { continue }
            $featurePath = Join-Path $PSScriptRoot $featureFile
            $featureSource = [System.IO.File]::ReadAllText($featurePath)
            $featureSource = $featureSource -replace '(?m)^#requires[^\r\n]*(?:\r?\n|$)', ''
            $tokens = $null
            $parseErrors = $null
            $featureAst = [System.Management.Automation.Language.Parser]::ParseInput($featureSource, [ref]$tokens, [ref]$parseErrors)
            if ($parseErrors.Count) {
                throw ('Feature module {0} has a syntax error at line {1}: {2}' -f $featureFile, $parseErrors[0].Extent.StartLineNumber, $parseErrors[0].Message)
            }
            . ([scriptblock]::Create($featureSource))
            foreach ($definition in $featureAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
                $localFunction = Get-Item -LiteralPath ('Function:\' + $definition.Name) -ErrorAction Stop
                Set-Item -LiteralPath ('Function:\script:' + $definition.Name) -Value $localFunction.ScriptBlock
            }
            $script:irLoadedFeatureFiles[$featureFile] = $true
        }
    }
}

Import-IntunerFeatureModules -Group Core

function Show-IntunerNewsMenu {
    <#
    .SYNOPSIS
        Opens Microsoft Intune production and development news.
    .DESCRIPTION
        Offers browser links to Microsoft's Intune news pages without requiring Graph authentication.
    .EXAMPLE
        Show-IntunerNewsMenu
    .EXAMPLE
        Get-Help Show-IntunerNewsMenu -Full
    .NOTES
        Requires PowerShell 7.6 or newer and a configured browser.
    .LINK
        https://learn.microsoft.com/en-us/intune/whats-new/
    #>
    while ($true) {
        Show-IntunerHeader -View 'Intune News'
        Write-IntunerMenuOption -Key 'P' -Text "Microsoft - What's new in Production"
        Write-IntunerMenuOption -Key 'D' -Text "Microsoft - What's new in Development"
        $choice = Read-IntunerInput -Prompt 'Select an option: ' -SingleKey
        switch ($choice) {
            'P' {
                try { Start-Process -FilePath 'https://learn.microsoft.com/en-us/intune/whats-new/' -ErrorAction Stop }
                catch {
                    Write-Host ('Could not open the default browser: {0}' -f $_.Exception.Message) -ForegroundColor Red
                    [void](Read-IntunerInput -Prompt 'Press ENTER to return: ' -SingleKey)
                }
            }
            'D' {
                try { Start-Process -FilePath 'https://learn.microsoft.com/en-us/intune/whats-new/in-development' -ErrorAction Stop }
                catch {
                    Write-Host ('Could not open the default browser: {0}' -f $_.Exception.Message) -ForegroundColor Red
                    [void](Read-IntunerInput -Prompt 'Press ENTER to return: ' -SingleKey)
                }
            }
            { $_ -in @('', 'ESC') } { return }
            default { Write-Host 'Invalid menu selection.' -ForegroundColor Yellow }
        }
    }
}

function Start-Intuner {
    <#
    .SYNOPSIS
        Starts the interactive Intuner application.
    .DESCRIPTION
        Opens Intuner's Terminal.Gui menu for Microsoft Intune searches, device and
        user lookup, reports, audit history, configuration hygiene, Intune news,
        and a Themes settings view.

        The Main Menu opens before Microsoft Graph is loaded or connected. After
        three seconds of inactivity, or immediately on a Graph-backed action,
        Graph Authentication loads and asks before signing in when needed.
        Delegated sessions use the application's already-consented permissions;
        existing app-only sessions are retained. Individual features check their
        required permissions without silently requesting additional consent.

        Press E in the main menu to exit. Intuner offers to disconnect Microsoft Graph
        when exiting. The menu bar provides an additional way to reach these workflows.
    .EXAMPLE
        Import-Module .\src\Intuner.psd1
        Start-Intuner

        Imports the module from the repository root and starts the interactive menu.
    .EXAMPLE
        Get-Help Start-Intuner -Full

        Displays the full help for the exported command.
    .NOTES
        Requires PowerShell 7.6 or newer, Microsoft.Graph.Authentication for Graph
        features, and the explicitly restored Terminal.Gui dependencies.
        Graph queries require an active connection and appropriate permissions.
    .LINK
        https://github.com/yafp/intuner
    #>
    Start-IntunerTerminalGui
    try {
    $script:irGraphConnectionAttempted = $false
    $irHealthSchedule = @{ NextCheck = [DateTime]::UtcNow.AddSeconds(30); TenantId = '' }
    $script:irCurrentServiceHealthState = 'Unknown'
    $script:irServiceHealthTenantId = ''
    $script:irServiceHealthNotificationReady = $false
    $script:irServiceHealthIssueFingerprint = ''
    $irHealthConnectionInitialized = $false
    $irStartupGraphPromptPending = $true
    $irStartupGraphPromptAt = [DateTime]::UtcNow.AddSeconds(3)
    $irHealthError = ''
    $ensureGraphConnection = {
        if (-not (Connect-IntunerGraph)) { return $false }
        if (-not $irHealthConnectionInitialized) {
            $irHealthSchedule.NextCheck = [DateTime]::UtcNow.AddSeconds(30)
            $irHealthConnectionInitialized = $true
        }
        Set-IntunerTenantHeader
        if ($script:irTenantHeaderId -ne $irHealthSchedule.TenantId) {
            $irHealthSchedule.TenantId = $script:irTenantHeaderId
            $irHealthSchedule.NextCheck = [DateTime]::UtcNow.AddSeconds(30)
        }
        return $true
    }
    $script:irMenuNavigation = ''
    while ($true) {
        $irRoute = $script:irMenuNavigation
        $script:irMenuNavigation = ''
        $script:irMenuSelections = @{}
        $irNextMenuChoice = ''
        if ($irRoute) {
            $irRouteParts = $irRoute.Split('/')
            $irNextMenuChoice = if ($irRouteParts[0] -eq 'MAIN') { '' } else { $irRouteParts[0] }
            if ($irRouteParts.Count -gt 1) {
                $irCategories = @{ '1' = 'Applications'; '2' = 'Devices'; '3' = 'Policies'; '4' = 'Scripts'; '5' = 'Hygiene Scanner' }
                if ($irNextMenuChoice -eq '2' -and $irCategories.ContainsKey($irRouteParts[1]) -and $irRouteParts.Count -le 3) {
                    $script:irMenuSelections['Reports -> Report Categories'] = $irRouteParts[1]
                    if ($irRouteParts.Count -eq 3) {
                        $script:irMenuSelections[('Reports -> {0}' -f $irCategories[$irRouteParts[1]])] = $irRouteParts[2]
                    }
                }
                elseif ($irNextMenuChoice -eq '1' -and $irRouteParts.Count -eq 2 -and $irRouteParts[1] -in @('D', 'U')) {
                    $irNextMenuChoice = if ($irRouteParts[1] -eq 'D') { 'SEARCH_DEVICE' } else { 'SEARCH_USER' }
                }
                else {
                    throw ('Invalid menu navigation route: {0}' -f $irRoute)
                }
            }
        }
    :intunerWorkflow while ($true) {
        if ($irNextMenuChoice) {
            $choice = $irNextMenuChoice
            $irNextMenuChoice = ''
        }
        else {
        $script:irMenuSelections.Clear()
        if ($script:irGraphConnectionAttempted) { $irStartupGraphPromptPending = $false }
        Show-IntunerHeader -View 'Main Menu'
        if ($script:irTenantHeaderWarning) { Write-Host $script:irTenantHeaderWarning -ForegroundColor Yellow }
        if ($script:irThemePreferenceWarning) { Write-Host $script:irThemePreferenceWarning -ForegroundColor Yellow }
        Write-IntunerMenuOption -Key '1' -Text 'Search'
        Write-IntunerMenuOption -Key '2' -Text 'Reports'
        Write-IntunerMenuOption -Key '3' -Text 'Settings Catalog'
        Write-IntunerMenuOption -Key '4' -Text 'Audit Log'
        Write-IntunerMenuSpacer
        Write-IntunerMenuOption -Key 'A' -Text 'About'
        Write-IntunerMenuOption -Key 'S' -Text 'Settings'
        Write-IntunerMenuOption -Key 'H' -Text 'Intune Service Health'
        if ($irHealthError) { Write-Host $irHealthError -ForegroundColor Yellow }
        Write-IntunerMenuOption -Key 'N' -Text 'Intune News'
        Write-IntunerMenuSpacer
        Write-IntunerMenuOption -Key 'E' -Text 'Exit'
        $idleTimeoutSeconds = if ($irStartupGraphPromptPending) {
            [Math]::Max(1, [Math]::Ceiling(($irStartupGraphPromptAt - [DateTime]::UtcNow).TotalSeconds))
        }
        else { [Math]::Max(1, [Math]::Ceiling(($irHealthSchedule.NextCheck - [DateTime]::UtcNow).TotalSeconds)) }
        $choice = Read-IntunerInput -Prompt 'Select an option: ' -SingleKey -IdleTimeoutSeconds $idleTimeoutSeconds
        }

        try {
        switch ($choice) {
            'IDLE' {
                if ($irStartupGraphPromptPending) {
                    $irStartupGraphPromptPending = $false
                    if (Connect-IntunerGraph) {
                        $irHealthConnectionInitialized = $true
                        Set-IntunerTenantHeader
                        $irHealthSchedule.TenantId = $script:irTenantHeaderId
                    }
                    continue
                }
                $irHealthSchedule.NextCheck = [DateTime]::UtcNow.AddMinutes(5)
                if (-not (Get-Module -Name 'Microsoft.Graph.Authentication') -or $null -eq (Get-MgContext -ErrorAction SilentlyContinue)) {
                    $script:irCurrentServiceHealthState = 'Unknown'
                    continue
                }
                $irHealthConnectionInitialized = $true
                [void](Invoke-WithSpinner -Action { Import-IntunerFeatureModules -Group ServiceHealth })
                if (-not (Test-GraphAccess -RequiredScopes $script:serviceHealthScopes -NoWaitOnMissingScopes)) {
                    $script:irCurrentServiceHealthState = 'Unknown'
                    $irHealthError = 'Intune health check unavailable: verify Graph connection and ServiceHealth.Read.All scope.'
                    continue
                }
                try {
                    $irHealthData = Invoke-WithSpinner -Action { Get-IntunerServiceHealthData }
                    $irHealthError = if ($irHealthData.OverviewError -or $irHealthData.IssueError) { 'Intune health check failed; open Intune Service Health for details.' } elseif ($irHealthData.UsedFallback) { 'Intune health filter unsupported; all service issues were retrieved.' } else { '' }
                    if ($irHealthData.State -in @('Healthy', 'Issues')) {
                        try { [void](Update-IntunerServiceHealthNotificationState -State $irHealthData.State -IssueFingerprint $irHealthData.Fingerprint) }
                        catch { $irHealthError = 'Service-health notification state could not be updated: {0}' -f $_.Exception.Message }
                    }
                    else { $script:irCurrentServiceHealthState = 'Unknown' }
                }
                catch { $script:irCurrentServiceHealthState = 'Unknown'; $irHealthError = 'Intune health check failed; open Intune Service Health for details.' }
            }
            '1' {
                if (-not (& $ensureGraphConnection)) { continue }
                [void](Invoke-WithSpinner -Action { Import-IntunerFeatureModules -Group Shared })
                Invoke-IntunerReport -Action { Show-IntunerGlobalSearch }
            }
            'SEARCH_DEVICE' {
                if (-not (& $ensureGraphConnection)) { continue }
                [void](Invoke-WithSpinner -Action { Import-IntunerFeatureModules -Group Shared })
                Show-DeviceLookupMenu
            }
            'SEARCH_USER' {
                if (-not (& $ensureGraphConnection)) { continue }
                [void](Invoke-WithSpinner -Action { Import-IntunerFeatureModules -Group UserLookup })
                Show-UserLookupMenu
            }
            '3' {
                if (-not (& $ensureGraphConnection)) { continue }
                [void](Invoke-WithSpinner -Action { Import-IntunerFeatureModules -Group Shared })
                Invoke-IntunerReport -Action { Show-IntunerCatalogSettingsLookup }
            }
            '2' {
                if (-not (& $ensureGraphConnection)) { continue }
                [void](Invoke-WithSpinner -Action { Import-IntunerFeatureModules -Group ReportViews })
                Show-ReportCategoriesMenu
            }
            '4' {
                if (-not (& $ensureGraphConnection)) { continue }
                [void](Invoke-WithSpinner -Action { Import-IntunerFeatureModules -Group Audit })
                Show-IntunerAuditMenu
            }
            'A' {
                [void](Invoke-WithSpinner -Action { Import-IntunerFeatureModules -Group Reports })
                Show-AboutIntuner
            }
            'N' { Show-IntunerNewsMenu }
            'H' {
                if (-not (& $ensureGraphConnection)) { continue }
                [void](Invoke-WithSpinner -Action { Import-IntunerFeatureModules -Group ServiceHealth })
                Invoke-IntunerReport -Action { Show-IntuneServiceHealthReport }
            }
            'S' {
                [void](Invoke-WithSpinner -Action { Import-IntunerFeatureModules -Group Reports })
                Show-IntunerSettings
            }
            'E' {
                Exit-Intuner
                return
            }
            default { Write-Host 'Invalid menu selection.' -ForegroundColor Yellow }
        }
        }
        catch [System.OperationCanceledException] { $script:irMenuNavigation = '' }
        catch {
            if ($_.Exception.GetBaseException().Data.Contains('IntunerTerminalGuiFailure')) { throw }
            Show-IntunerUnexpectedError -ErrorRecord $_ -Operation MainMenu
        }
    }
    if (-not $script:irMenuNavigation) { break }
    }
    }
    finally {
        $script:irMenuNavigation = ''
        $script:irMenuSelections = $null
        try {
            if (Get-Command Close-IntunerDesktopNotifications -ErrorAction SilentlyContinue) { Close-IntunerDesktopNotifications }
        }
        finally {
            $script:irTerminalGuiActive = $false
            $script:irUiActive = $false
            if ($null -ne $script:irTerminalGuiSession) {
                try { $script:irTerminalGuiSession.Dispose() }
                finally { $script:irTerminalGuiSession = $null }
            }
        }
    }
}

function Show-IntunerSettings {
    <#
    .SYNOPSIS
        Selects the active terminal theme and user preferences.
    .DESCRIPTION
        Displays themes, operation timing, data status, and desktop-notification preferences. Selections apply immediately and are saved for the next launch.
    .EXAMPLE
        Show-IntunerSettings
    .EXAMPLE
        Get-Help Show-IntunerSettings -Full
    .NOTES
        Gray-ish, Old-School, Dracula, Monokai, and Redmondish map to the terminal's 16-color ANSI palette.
    .LINK
        https://gui-cs.github.io/Terminal.GuiV1Docs/
    #>
    $themes = $script:irThemeOptions
    while ($true) {
        Show-IntunerHeader -View 'Settings'
        if ($script:irThemePreferenceWarning) { Write-Host $script:irThemePreferenceWarning -ForegroundColor Yellow }
        $rows = @(for ($index = 0; $index -lt $themes.Count; $index++) {
            [pscustomobject]@{ Number = $index + 1; Theme = $themes[$index]; Active = if ($themes[$index] -eq $script:irTheme) { 'Yes' } else { '' } }
        })
        Write-IntunerTable -Rows $rows -Property @('Number', 'Theme', 'Active') -TabTitle 'Themes'
        $preferenceRows = @(
            [pscustomobject]@{ Number = $themes.Count + 1; Preference = 'Show operation timings'; Value = if ($script:irShowTimings) { 'On' } else { 'Off' } }
            [pscustomobject]@{ Number = $themes.Count + 6; Preference = 'Show data freshness and progress'; Value = if ($script:irShowDataStatus) { 'On' } else { 'Off' } }
        )
        Write-IntunerTable -Rows $preferenceRows -Property @('Number', 'Preference', 'Value') -TabTitle 'Preferences'
        $notificationRows = @(
            [pscustomobject]@{ Number = $themes.Count + 2; Preference = 'App notifications'; Value = if ($script:irNotificationsEnabled) { 'On' } else { 'Off' } }
            [pscustomobject]@{ Number = $themes.Count + 3; Preference = 'CSV export'; Value = if ($script:irCsvExportNotificationsEnabled) { 'On' } else { 'Off' } }
            [pscustomobject]@{ Number = $themes.Count + 4; Preference = 'Intune Service Health'; Value = if ($script:irServiceHealthNotificationsEnabled) { 'On' } else { 'Off' } }
            [pscustomobject]@{ Number = $themes.Count + 5; Preference = 'Update check'; Value = 'Unavailable' }
        )
        Write-IntunerTable -Rows $notificationRows -Property @('Number', 'Preference', 'Value') -TabTitle 'Notifications'
        $choice = Read-IntunerInput -Prompt 'Select a theme or preference: ' -SingleKey
        if ($choice -in @('', 'ESC')) { return }
        $selected = 0
        if ([int]::TryParse($choice, [ref]$selected) -and $selected -ge 1 -and $selected -le ($themes.Count + 6)) {
            if ($selected -le $themes.Count) { $script:irTheme = $themes[$selected - 1] }
            elseif ($selected -eq ($themes.Count + 1)) { $script:irShowTimings = -not $script:irShowTimings }
            elseif ($selected -eq ($themes.Count + 6)) { $script:irShowDataStatus = -not $script:irShowDataStatus }
            elseif ($selected -eq ($themes.Count + 2)) { $script:irNotificationsEnabled = -not $script:irNotificationsEnabled }
            elseif ($selected -eq ($themes.Count + 3) -or $selected -eq ($themes.Count + 4)) {
                if (-not $script:irNotificationsEnabled) {
                    Write-Host 'Enable App notifications before changing section preferences.' -ForegroundColor Yellow
                    continue
                }
                if ($selected -eq ($themes.Count + 3)) { $script:irCsvExportNotificationsEnabled = -not $script:irCsvExportNotificationsEnabled }
                else { $script:irServiceHealthNotificationsEnabled = -not $script:irServiceHealthNotificationsEnabled }
            }
            else {
                Write-Host 'Update check notifications are not available yet.' -ForegroundColor Yellow
                continue
            }
            try {
                Save-IntunerThemePreference -Theme $script:irTheme
                $script:irThemePreferenceWarning = ''
            }
            catch {
                $script:irThemePreferenceWarning = 'Settings apply for this session, but could not be saved: {0}' -f $_.Exception.Message
            }
        }
    }
}

Export-ModuleMember -Function 'Start-Intuner'
