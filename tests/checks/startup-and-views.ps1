try {
    $manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $irSourcePath 'Intuner.psd1')
    if ([version]$manifest.PowerShellVersion -ne [version]'7.6') {
        throw 'The module manifest must require PowerShell 7.6.'
    }
    $tokens = $null
    $parseErrors = $null
    $launcherAst = [System.Management.Automation.Language.Parser]::ParseFile($appPath, [ref]$tokens, [ref]$parseErrors)
    $versionGuard = @($launcherAst.EndBlock.Statements | Where-Object {
        $_ -is [System.Management.Automation.Language.IfStatementAst] -and
        $_.Extent.Text.Contains('$PSVersionTable.PSVersion')
    })
    if ($versionGuard.Count -ne 1) { throw 'The launcher must contain one explicit PowerShell version guard.' }
    $guard = [scriptblock]::Create($versionGuard[0].Extent.Text.Replace('$PSVersionTable', '$irRuntime'))
    foreach ($version in @('7.4', '7.5', '7.6', '7.7')) {
        $irRuntime = @{ PSEdition = 'Core'; PSVersion = [version]$version }
        $rejected = $false
        try { & $guard }
        catch {
            $rejected = $true
            if ($_.Exception.Message -notmatch 'requires PowerShell 7\.6 or newer') { throw }
        }
        if ($rejected -ne ([version]$version -lt [version]'7.6')) {
            throw "Unexpected launcher version decision for PowerShell $version."
        }
    }
    $legacyShell = Get-Command powershell.exe -ErrorAction SilentlyContinue
    if ($null -ne $legacyShell) {
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $legacyShell.Source
        $startInfo.Arguments = '-NoProfile -NonInteractive -File "{0}"' -f $appPath
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $process = [System.Diagnostics.Process]::Start($startInfo)
        try {
            $output = $process.StandardOutput.ReadToEnd() + $process.StandardError.ReadToEnd()
            $process.WaitForExit()
            if ($process.ExitCode -eq 0 -or $output -notmatch 'requires PowerShell 7\.6 or newer' -or
                $output -notmatch 'Windows PowerShell 5\.x is not supported') {
                throw 'Windows PowerShell must exit with a clear unsupported-version error before loading dependencies.'
            }
        }
        finally { $process.Dispose() }
    }
    else { Write-Warning 'Windows PowerShell is unavailable; the legacy startup rejection was not exercised.' }
}
catch { $failures.Add(('PowerShell runtime requirement regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Get-IntunerThemePreference', 'Get-IntunerTimingPreference', 'Get-IntunerDataStatusPreference', 'Get-IntunerNotificationPreferences', 'Get-IntunerServiceHealthStates')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
        }
        $oldSettings = $script:irSavedSettings
        $oldPath = $script:irThemePreferencePath
        $oldOptions = $script:irThemeOptions
        $oldWarning = $script:irThemePreferenceWarning
        try {
            $script:irThemePreferencePath = 'unused'
            $script:irThemeOptions = @('Dracula', 'Transylvania')
            $script:irSavedSettings = [pscustomobject]@{
                Theme = 'Transylvania (Default)'; ShowTimings = $true; ShowDataStatus = $true
                Notifications = [pscustomobject]@{ Enabled = $true; CsvExport = $false }
                ServiceHealthStates = [pscustomobject]@{ ('a' * 64) = 'Healthy' }
            }
            $notifications = Get-IntunerNotificationPreferences
            $states = Get-IntunerServiceHealthStates
            if ((Get-IntunerThemePreference) -ne 'Transylvania' -or -not (Get-IntunerTimingPreference) -or
                -not (Get-IntunerDataStatusPreference) -or -not $notifications.Enabled -or $notifications.CsvExport -or
                -not $notifications.ServiceHealth -or $states[('a' * 64)] -ne 'Healthy') {
                throw 'Preference getters must use the shared settings object and preserve defaults and migrations.'
            }
            $script:irSavedSettings.ShowTimings = 'invalid'
            if ((Get-IntunerTimingPreference) -or $script:irThemePreferenceWarning -notmatch 'Boolean') { throw 'Malformed preferences must produce a warning and a safe default.' }
            $script:irSavedSettings = $null
            if ((Get-IntunerThemePreference) -ne 'Dracula' -or (Get-IntunerTimingPreference)) { throw 'Missing settings must use defaults.' }
        }
        finally {
            $script:irSavedSettings = $oldSettings
            $script:irThemePreferencePath = $oldPath
            $script:irThemeOptions = $oldOptions
            $script:irThemePreferenceWarning = $oldWarning
        }
    }
}
catch { $failures.Add(('Shared settings regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Show-IntunerUnexpectedError', 'Invoke-IntunerReport')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
        }
        $probe = @{ Output = [collections.generic.list[string]]::new(); Prompts = 0 }
        function Show-IntunerHeader { param($View) }
        function Write-Host { param($Object, $ForegroundColor) $probe.Output.Add([string]$Object) }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $probe.Prompts++; return '' }
        $oldPath = $script:irThemePreferencePath
        $oldSelections = $script:reportSelections
        $oldReload = $script:reloadReport
        $directory = Join-Path ([System.IO.Path]::GetTempPath()) ('intuner-error-test-' + [guid]::NewGuid().ToString('N'))
        $logPath = Join-Path $directory 'errors.log'
        $script:irThemePreferencePath = Join-Path $directory 'settings.json'
        $script:reportSelections = @{ Original = $true }
        $script:reloadReport = $false
        try {
            Invoke-IntunerReport -Action { throw 'secret-token-and-personal-data' }
            $log = [System.IO.File]::ReadAllText($logPath)
            if ($log -notmatch 'operation=Report category=' -or $log -match 'secret-token|personal-data' -or
                ($probe.Output -join ' ') -match 'secret-token|personal-data' -or $probe.Prompts -ne 1 -or -not $script:reportSelections.Original) {
                throw 'Unexpected report failures must log only safe diagnostics, wait, and restore report state.'
            }
            Invoke-IntunerReport -Action { throw [System.OperationCanceledException]::new('cancel') }
            if ($probe.Prompts -ne 1 -or ([System.IO.File]::ReadAllText($logPath)) -ne $log) { throw 'Cancellation must return without an error diagnostic.' }
            $script:irThemePreferencePath = ''
            Invoke-IntunerReport -Action { throw 'another secret' }
            if (($probe.Output -join ' ') -notmatch 'diagnostic could not be saved' -or $probe.Prompts -ne 2) { throw 'Logging failures must be visible while preserving recovery.' }
        }
        finally {
            $script:irThemePreferencePath = $oldPath
            $script:reportSelections = $oldSelections
            $script:reloadReport = $oldReload
            if ([System.IO.File]::Exists($logPath)) { [System.IO.File]::Delete($logPath) }
            if ([System.IO.Directory]::Exists($directory)) { [System.IO.Directory]::Delete($directory) }
        }
    }
}
catch { $failures.Add(('Unexpected error recovery regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Get-IntunerAuditViews', 'Show-IntunerAuditMenu')) {
            $irDefinition = $functions | Where-Object { $_.Name -eq $irName }
            Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
        }
        $irAuditState = @{ Keys = [collections.generic.list[string]]::new(); Modes = [collections.generic.list[int]]::new(); Answers = [collections.generic.queue[string]]::new() }
        $irAuditState.Answers.Enqueue('1'); $irAuditState.Answers.Enqueue('8'); $irAuditState.Answers.Enqueue('ESC')
        function Show-IntunerHeader { param($View) }
        function Write-Host { param($Object, $ForegroundColor) }
        function Write-IntunerMenuOption { param($Key, $Text) $irAuditState.Keys.Add($Key) }
        function Read-IntunerInput {
            param($Prompt, [switch]$SingleKey)
            if ($Prompt -ne 'Select an audit query: ') { throw 'Audit prompt must not repeat navigation instructions.' }
            return $irAuditState.Answers.Dequeue()
        }
        function Invoke-IntunerReport { param($Action) & $Action }
        function Show-IntunerAuditHistory { param($Mode) $irAuditState.Modes.Add($Mode) }
        Show-IntunerAuditMenu
        if (($irAuditState.Keys | Select-Object -First 8) -join ',' -ne '1,2,3,4,5,6,7,8' -or ($irAuditState.Modes -join ',') -ne '8,7') { throw 'Audit search must use key 1 and remote actions key 8.' }
        foreach ($irEntryFunction in @('Show-DeviceLookupMenu', 'Show-UserLookupMenu', 'Show-IntunerGlobalSearch', 'Show-IntunerHygieneMenu')) {
            if ($functionBodies[$irEntryFunction] -match 'hostname \(blank or ESC|email \(ENTER or ESC|multiple; ENTER or ESC') { throw 'Entry prompts must not repeat return navigation from the footer.' }
        }
    }
}
catch { $failures.Add(('Audit menu and entry prompts core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Connect-IntunerGraph', 'Connect-IntunerGraphSession')) {
            $irDefinition = $functions | Where-Object { $_.Name -eq $name }
            Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
        }
        $irTest = @{ Context = $null; Answer = ''; Mode = 'Success'; Parameters = $null; Prompts = 0; GraphLoaded = $false; Imports = 0; Spinners = 0 }
        $irPreviousConnectionInitialized = $script:irGraphConnectionInitialized
        $script:irGraphConnectionInitialized = $false
        function Get-Module { param($Name) if ($Name -eq 'Microsoft.Graph.Authentication' -and $irTest.GraphLoaded) { return [pscustomobject]@{ Name = $Name } } }
        function Import-Module { param($Name, $ErrorAction) if ($Name -ne 'Microsoft.Graph.Authentication') { throw 'Unexpected module import.' }; $irTest.GraphLoaded = $true; $irTest.Imports++ }
        function Invoke-WithSpinner { param($Action) $irTest.Spinners++; & $Action }
        function Get-MgContext { param($ErrorAction) return $irTest.Context }
        function Get-MgEnvironment { param($Name, $ErrorAction) return @{ GraphEndpoint = $(if ($Name -eq 'USGov') { 'https://graph.microsoft.us' } else { 'https://graph.microsoft.com' }) } }
        function Connect-MgGraph {
            param($Scopes, $ContextScope, $ErrorAction, $LoginHint, $ClientId, $TenantId, $Environment)
            $irTest.Parameters = $PSBoundParameters
            if ($irTest.Mode -eq 'Failure') { throw 'Mock sign-in failure' }
            if ($irTest.Mode -ne 'NoContext') { $irTest.Context = [pscustomobject]@{ AuthType = 'Delegated'; Scopes = @('User.Read.All', 'Device.Read.All'); Account = $LoginHint; ClientId = $ClientId; TenantId = $TenantId; Environment = $Environment } }
        }
        function Show-IntunerHeader { param($View) }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irTest.Prompts++; return $irTest.Answer }
        function Write-Host { param($Object, $ForegroundColor, [switch]$NoNewline) }
        if (-not (Connect-IntunerGraph) -or $irTest.Parameters.Scopes[0] -ne 'https://graph.microsoft.com/.default' -or $irTest.Parameters.ContextScope -ne 'Process' -or $irTest.Prompts -ne 1 -or $irTest.Imports -ne 1 -or $irTest.Spinners -ne 1) { throw 'First Graph use must lazy-load authentication, then request consented defaults with Process context.' }
        $script:irGraphConnectionInitialized = $false
        $irTest.Context = [pscustomobject]@{ AuthType = 'Delegated'; Scopes = @('User.Read.All'); Account = 'user@contoso.com'; ClientId = 'client'; TenantId = 'tenant'; Environment = 'USGov' }
        $irTest.Prompts = 0
        if (-not (Connect-IntunerGraph)) { throw 'Existing delegated session refresh failed.' }
        if ($irTest.Parameters.Scopes[0] -ne 'https://graph.microsoft.us/.default' -or $irTest.Parameters.LoginHint -ne 'user@contoso.com' -or $irTest.Parameters.ClientId -ne 'client' -or $irTest.Parameters.TenantId -ne 'tenant' -or $irTest.Parameters.Environment -ne 'USGov' -or $irTest.Prompts -ne 0) { throw 'Existing account, tenant, client or cloud was lost.' }
        $irTest.Parameters = $null
        if (-not (Connect-IntunerGraph) -or $null -ne $irTest.Parameters) { throw 'An initialized Graph session must not reconnect for each feature.' }
        $script:irGraphConnectionInitialized = $false
        $irTest.Mode = 'Failure'
        if (Connect-IntunerGraph) { throw 'Failed sign-in must not report success.' }
        $script:irGraphConnectionInitialized = $false
        $irTest.Context = $null; $irTest.Answer = ''; $irTest.Mode = 'NoContext'
        if (Connect-IntunerGraph) { throw 'Sign-in without a context must not report success.' }
        $script:irGraphConnectionInitialized = $false
        $irTest.Context = $null; $irTest.Answer = 'N'; $irTest.Parameters = $null
        if ((Connect-IntunerGraph) -or $null -ne $irTest.Parameters) { throw 'Declined connection must not authenticate.' }
        $script:irGraphConnectionInitialized = $false
        $irTest.Context = [pscustomobject]@{ AuthType = 'AppOnly' }; $irTest.Parameters = $null
        if (-not (Connect-IntunerGraph) -or $null -ne $irTest.Parameters) { throw 'App-only session must be unchanged.' }
        $script:irGraphConnectionInitialized = $irPreviousConnectionInitialized
        $irAboutText = $functionBodies['Show-AboutIntuner']
        if ($irAboutText -match 'Other scopes enabled|\$irAdditionalScopes' -or
            $irAboutText -notmatch 'Write-IntunerTable\s+-Rows\s+\$irScopeRows\s+-Property\s+@\(''Scope'', ''Status'', ''URL''\)\s+-TabTitle ''Graph Scopes''\s+-LinkColumn ''URL''\s+-LinkUrls' -or
            $irAboutText -notmatch 'In session' -or $irAboutText -notmatch 'Missing session' -or
            $irAboutText -notmatch 'Sort-Object -Unique') { throw 'ABOUT must show only sorted Intuner-required scopes and their session status.' }
        foreach ($irScopeGroup in [regex]::Matches($source, '(?m)^\$script:(?<name>\w+Scopes)\s*=')) {
            if (-not $irAboutText.Contains('$script:' + $irScopeGroup.Groups['name'].Value)) { throw 'ABOUT omitted an Intuner scope group.' }
        }
    }
}
catch { $failures.Add(('Startup consent core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        $irDefinition = $functions | Where-Object { $_.Name -eq 'Set-IntunerTenantHeader' }
        Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
        $script:tenantNameScopes = @('Organization.Read.All')
        $script:irTenantNameAlternatives = @('Directory.Read.All', 'Organization.ReadWrite.All', 'Directory.ReadWrite.All')
        $irTest = @{ Context = [pscustomobject]@{ TenantId = 'tenant-id'; AuthType = 'Delegated'; Scopes = @('User.Read'); Environment = 'Global' }; Requests = 0; Mode = 'Success'; Required = @() }
        function Get-Module { param($Name) if ($Name -eq 'Microsoft.Graph.Authentication') { return [pscustomobject]@{ Name = $Name } } }
        function Get-MgContext { param($ErrorAction) return $irTest.Context }
        function Get-IntunerGraphAccess { param($RequiredScopes) $irTest.Required = @($RequiredScopes); return @{ Status = 'Ready' } }
        function Get-MgEnvironment { param($Name, $ErrorAction) return @{ GraphEndpoint = 'https://graph.microsoft.com' } }
        function Get-GraphCollection {
            param($Uri)
            $irTest.Requests++
            if ($irTest.Mode -eq 'Failure') { throw 'Mock Graph failure' }
            return @{ id = 'tenant-id'; displayName = 'Example Tenant' }
        }
        function Get-GraphErrorDetail { param($ErrorRecord) return $ErrorRecord.Exception.Message }
        Set-IntunerTenantHeader
        if ($script:irTenantDisplayName -ne 'Example Tenant' -or $irTest.Required[0] -ne 'User.Read' -or $irTest.Requests -ne 1) { throw 'Delegated User.Read must load the tenant display name.' }
        $irTest.Context.Scopes = @('Organization.Read.All')
        Set-IntunerTenantHeader
        if ($script:irTenantDisplayName -ne 'Example Tenant' -or $irTest.Required[0] -ne 'Organization.Read.All') { throw 'Organization.Read.All must continue to load the tenant display name.' }
        $irTest.Context.AuthType = 'AppOnly'; $irTest.Context.Scopes = @('User.Read'); $irTest.Requests = 0
        Set-IntunerTenantHeader
        if ($irTest.Requests -ne 0 -or $script:irTenantDisplayName -ne 'tenant-id' -or $script:irTenantHeaderWarning -notmatch 'Organization.Read.All') { throw 'App-only User.Read must not be used; show an actionable fallback warning.' }
        $irTest.Context.AuthType = 'Delegated'; $irTest.Context.Scopes = @('User.Read.All')
        Set-IntunerTenantHeader
        if ($irTest.Requests -ne 0 -or $script:irTenantDisplayName -ne 'tenant-id' -or $script:irTenantHeaderWarning -notmatch 'User.Read') { throw 'Missing organization access must not query Graph and must explain the fallback.' }
        $irTest.Context.Scopes = @('User.Read'); $irTest.Mode = 'Failure'
        Set-IntunerTenantHeader
        if ($script:irTenantDisplayName -ne 'tenant-id' -or $script:irTenantHeaderWarning -notmatch 'Mock Graph failure') { throw 'Graph errors must preserve the tenant ID and report the failure.' }
        $irTest.Context = $null
        Set-IntunerTenantHeader
        if ($script:irTenantDisplayName -or $script:irTenantHeaderWarning) { throw 'A missing Graph context must clear the tenant label and warning.' }
    }
}
catch { $failures.Add(('Tenant header permission regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        $irParsedFunction = ($functions | Where-Object Name -eq 'Show-AboutIntuner' | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        $irPreviousTenantScopes = $script:tenantNameScopes
        $irPreviousTenantAlternatives = $script:irTenantNameAlternatives
        $irPreviousDeviceScopes = $script:deviceLookupScopes
        $script:tenantNameScopes = @('Organization.Read.All')
        $script:irTenantNameAlternatives = @('Directory.Read.All', 'Organization.ReadWrite.All', 'Directory.ReadWrite.All')
        $script:deviceLookupScopes = @('DeviceManagementManagedDevices.Read.All')
        $script:intunerName = 'INTUNER'
        $script:intunerDescription = 'Graph-based Intune reporter and helper'
        $script:intunerDescriptionLong = ''
        $script:intunerVersion = '0.4.20261206-224610'
        $irTest = @{ Context = $null; Lines = [collections.generic.list[string]]::new(); Tables = [collections.generic.list[object]]::new(); Answers = [collections.generic.queue[string]]::new(); Requested = @(); Reconnect = @() }
        function Get-Module { param($Name) if ($Name -eq 'Microsoft.Graph.Authentication') { return [pscustomobject]@{ Name = $Name } } }
        function Get-MgContext { param($ErrorAction) return $irTest.Context }
        function Connect-IntunerGraph { return $true }
        function Test-IntunerApplicationAuth { param($Context) return $null -eq $Context -or $Context.AuthType -ne 'Delegated' }
        function Show-IntunerHeader { param($View) }
        function Write-Host { param($Object, $ForegroundColor, [switch]$NoNewline) $irTest.Lines.Add([string]$Object) }
        function Write-IntunerTable { param($Rows, $Property, $TabTitle, $LinkColumn, $LinkUrls) $irTest.Tables.Add(@{ Rows = @($Rows); Property = @($Property); Title = $TabTitle; LinkColumn = $LinkColumn; LinkUrls = @($LinkUrls) }) }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) return $irTest.Answers.Dequeue() }
        function Start-IntunerGraphScopeRequest { param($Scopes, $LoginHint, $ClientId, $TenantId, $Environment) $irTest.Requested = @($Scopes) }
        function Update-IntunerGraphScopes { param($Scopes) $irTest.Reconnect = @($Scopes); return $false }
        try {
            foreach ($irCase in @(
                @{ AuthType = 'Delegated'; Scopes = @('User.Read'); Visible = $false },
                @{ AuthType = 'Delegated'; Scopes = @('User.Read.All'); Visible = $true },
                @{ AuthType = 'Delegated'; Scopes = @('User.Read', 'Organization.Read.All'); Visible = $true },
                @{ AuthType = 'AppOnly'; Scopes = @('User.Read'); Visible = $true },
                @{ AuthType = 'AppOnly'; Scopes = @('Directory.Read.All'); Visible = $false },
                @{ AuthType = 'Delegated'; Scopes = @('Organization.ReadWrite.All'); Visible = $false },
                @{ AuthType = 'AppOnly'; Scopes = @('Directory.ReadWrite.All'); Visible = $false }
            )) {
                $irTest.Context = [pscustomobject]$irCase
                $irTest.Lines.Clear(); $irTest.Tables.Clear(); $irTest.Answers.Enqueue('ESC')
                Show-AboutIntuner
                if ($irTest.Tables.Count -ne 2 -or $irTest.Tables[0].Title -ne 'Overview' -or $irTest.Tables[0].LinkUrls[0] -ne 'https://github.com/yafp/intuner' -or
                    $irTest.Tables[1].Title -ne 'Graph Scopes' -or ($irTest.Tables[1].Property -join ',') -ne 'Scope,Status,URL' -or
                    $irTest.Tables[1].LinkColumn -ne 'URL' -or $irTest.Tables[1].LinkUrls.Count -ne $irTest.Tables[1].Rows.Count) {
                    throw 'About must render clickable scope reference URLs through the shared structured-table view.'
                }
                if (($irTest.Lines -join ' ') -notmatch 'NAME\s+INTUNER' -or ($irTest.Lines -join ' ') -notmatch 'Description\s+Graph-based Intune reporter and helper') {
                    throw 'About must show the application name, description, and GitHub URL above its scopes.'
                }
                $irOrgRows = @($irTest.Tables[1].Rows | Where-Object Scope -eq 'Organization.Read.All')
                if (($irOrgRows.Count -gt 0) -ne $irCase.Visible) { throw ('Wrong organization scope visibility for {0}: {1}' -f $irCase.AuthType, ($irCase.Scopes -join ',')) }
                $irSessionRows = @($irTest.Tables[1].Rows | Where-Object Status -eq 'In session')
                if (@($irSessionRows | Where-Object Scope -eq 'User.Read.All').Count -ne [int]($irCase.Scopes -contains 'User.Read.All')) { throw 'About scope rows must preserve the active context status.' }
            }
            $irTest.Context = [pscustomobject]@{ AuthType = 'Delegated'; Scopes = @('User.Read'); Account = 'user'; ClientId = 'client'; TenantId = 'tenant'; Environment = 'Global' }
            $irTest.Answers.Enqueue('M'); $irTest.Answers.Enqueue('R'); $irTest.Answers.Enqueue(''); $irTest.Answers.Enqueue('ESC')
            Show-AboutIntuner
            if ('Organization.Read.All' -in $irTest.Requested -or 'Organization.Read.All' -in $irTest.Reconnect -or 'DeviceManagementManagedDevices.Read.All' -notin $irTest.Requested) { throw 'About must exclude an unnecessary organization scope from requests and reconnects while retaining other missing scopes.' }
            $irTest.Context.Scopes = @('User.Read.All'); $irTest.Requested = @()
            $irTest.Answers.Enqueue('M'); $irTest.Answers.Enqueue('ESC')
            Show-AboutIntuner
            if ('Organization.Read.All' -notin $irTest.Requested) { throw 'About must retain the organization scope request when no suitable alternative is present.' }
            $irTest.Context.Scopes = @('User.Read', 'DeviceManagementManagedDevices.ReadWrite.All'); $irTest.Requested = @(); $irTest.Tables.Clear()
            $irTest.Answers.Enqueue('M'); $irTest.Answers.Enqueue('ESC')
            Show-AboutIntuner
            $deviceScope = @($irTest.Tables[1].Rows | Where-Object Scope -eq 'DeviceManagementManagedDevices.Read.All')
            if ($deviceScope.Count -ne 1 -or $deviceScope[0].Status -ne 'Satisfied by higher permission' -or 'DeviceManagementManagedDevices.Read.All' -in $irTest.Requested) {
                throw 'About must identify higher permissions and avoid requesting already-satisfied read scopes.'
            }
        }
        finally { $script:tenantNameScopes = $irPreviousTenantScopes; $script:irTenantNameAlternatives = $irPreviousTenantAlternatives; $script:deviceLookupScopes = $irPreviousDeviceScopes }
    }
}
catch { $failures.Add(('About tenant scope alternatives core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Get-IntunerAppUpdateMappings', 'Compare-IntunerAppVersion')) {
            $irDefinition = $functions | Where-Object { $_.Name -eq $irName }
            Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
        }
        if ((Compare-IntunerAppVersion -Installed '1.2' -Latest '1.10') -ne 'Outdated' -or
            (Compare-IntunerAppVersion -Installed '1.2.0' -Latest '1.2') -ne 'Current' -or
            (Compare-IntunerAppVersion -Installed '999999999999999999999' -Latest '2') -ne 'Newer' -or
            (Compare-IntunerAppVersion -Installed '1.2-beta' -Latest '1.2') -ne 'Unknown') { throw 'Numeric version comparison or unknown handling is incorrect.' }
        $irMappingData = @{ Mappings = @(@{ WingetId = 'Example.App'; IntuneAppId = '11111111-1111-1111-1111-111111111111'; DetectedName = 'Example'; DetectedPublisher = 'Example Corp' }) }
        function Import-PowerShellDataFile { param($Path, $ErrorAction) return $irMappingData }
        $irMappings = @(Get-IntunerAppUpdateMappings -Path 'mock')
        if ($irMappings.Count -ne 1 -or $irMappings[0].WingetId -ne 'Example.App') { throw 'Valid explicit mapping was not returned.' }
        $irMappingData.Mappings += @{ WingetId = 'Other.App'; DetectedName = 'example'; DetectedPublisher = 'EXAMPLE CORP' }
        $irRejected = $false
        try { Get-IntunerAppUpdateMappings -Path 'mock' | Out-Null } catch { $irRejected = $true }
        if (-not $irRejected) { throw 'Duplicate discovered app mappings must be rejected.' }
        $irMappingData.Mappings = @(@{ WingetId = 'Example.App'; DetectedName = 'Example' })
        $irRejected = $false
        try { Get-IntunerAppUpdateMappings -Path 'mock' | Out-Null } catch { $irRejected = $true }
        if (-not $irRejected) { throw 'A discovered app mapping without publisher must be rejected.' }
    }
}
catch { $failures.Add(('Windows app update mapping/version regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Show-IntunerAppUpdateReport', 'Get-IntunerAppUpdateCollection', 'Test-IntunerGraphFields', 'Compare-IntunerAppVersion')) {
            $irDefinition = $functions | Where-Object { $_.Name -eq $irName }
            Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
        }
        $irTest = @{ Rows = @(); Warnings = @(); Requests = @(); Failure = $false; InventoryMode = ''; InventoryUrls = [collections.generic.list[string]]::new() }
        function Show-IntunerHeader { param($View) }
        function Test-GraphAccess { param($RequiredScopes) return $true }
        function Get-IntunerAppUpdateMappings { param($Path) return [pscustomobject]@{ WingetId = 'Example.App'; IntuneAppId = '11111111-1111-1111-1111-111111111111'; DetectedName = 'Example'; DetectedPublisher = 'Example Corp' } }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-GraphCollection {
            param($Uri)
            $irTest.InventoryUrls.Add($Uri)
            if ($irTest.InventoryMode -eq 'Denied') { throw 'HTTP 403: Denied' }
            if ($irTest.InventoryMode -eq 'Fallback' -and $Uri -match '\?|\&') { throw 'HTTP 400: Unsupported query' }
            if ($irTest.InventoryMode -eq 'VersionOmitted' -and $Uri -match 'mobileApps\?') { return @{ id = '11111111-1111-1111-1111-111111111111'; '@odata.type' = '#microsoft.graph.win32LobApp'; displayName = 'Example' } }
            if ($Uri -match 'mobileApps') { return @(@{ id = '11111111-1111-1111-1111-111111111111'; '@odata.type' = '#microsoft.graph.win32LobApp'; displayName = 'Example'; displayVersion = '1.0' }, @{ id = '22222222-2222-2222-2222-222222222222'; '@odata.type' = '#microsoft.graph.win32LobApp'; displayName = 'Other'; displayVersion = '1.0' }) }
            return @(@{ id = 'detected'; platform = 'windows'; displayName = 'Example'; publisher = 'Example Corp'; version = '2.0'; deviceCount = 1 }, @{ id = 'unmapped'; platform = 'windows'; displayName = 'Other'; publisher = 'Other Corp'; version = '1.0'; deviceCount = 3 })
        }
        function Get-IntunerWingetVersions { return @{ 'Example.App' = '2.0' } }
        function Get-IntunerBatchCollections {
            param($Collections, $ApiVersion)
            $irTest.Requests = @($Collections)
            $irErrors = if ($irTest.Failure) { @('HTTP 403') } else { @() }
            return [pscustomobject]@{ Request = $Collections[0]; Errors = $irErrors; Items = @(@{ deviceName = 'PC-1'; operatingSystem = 'Windows' }, @{ deviceName = 'Mac-1'; operatingSystem = 'macOS' }) }
        }
        function Write-Host { param($Object, $ForegroundColor) }
        function Write-IntunerTable { param($Rows, $Property) $irTest.Rows = @($Rows) }
        function Write-IntunerReportWarnings { param($Warnings) $irTest.Warnings = @($Warnings) }
        function Wait-IntunerReport { param($ReturnMenu) }
        function Get-GraphErrorDetail { param($ErrorRecord) return $ErrorRecord.Exception.Message }
        Show-IntunerAppUpdateReport
        if ($irTest.Requests.Count -ne 1 -or $irTest.Requests[0].Id -ne 'detected') { throw 'Only explicitly mapped discovered apps should query device relationships.' }
        if ($irTest.InventoryUrls.Count -ne 2 -or @($irTest.InventoryUrls | Where-Object { $_ -notmatch '\$select=' -or $_ -notmatch '\$filter=' }).Count) { throw 'Both app inventories must request only required fields and try server-side filters.' }
        if (@($irTest.Rows | Where-Object { $_.Kind -eq 'Package' -and $_.Application -eq 'Example' -and $_.Status -eq 'Outdated' }).Count -ne 1 -or
            @($irTest.Rows | Where-Object { $_.Kind -eq 'Device' -and $_.Device -eq 'PC-1' -and $_.Status -eq 'Current' }).Count -ne 1 -or
            @($irTest.Rows | Where-Object { $_.Device -eq 'Mac-1' }).Count -ne 0 -or
            @($irTest.Rows | Where-Object { $_.Application -eq 'Other' -and $_.Status -eq 'Unknown' }).Count -ne 2) { throw 'Package, device, platform, or unmapped results are incorrect.' }
        $irTest.Failure = $true
        Show-IntunerAppUpdateReport
        if (@($irTest.Rows | Where-Object { $_.Device -eq 'Unavailable' -and $_.Status -eq 'Unknown' }).Count -ne 1 -or ($irTest.Warnings -join ' ') -notmatch 'HTTP 403') { throw 'Incomplete device inventory must remain unknown and show its error.' }
        $irTest.Failure = $false; $irTest.InventoryMode = 'Fallback'; $irTest.InventoryUrls.Clear()
        Show-IntunerAppUpdateReport
        if ($irTest.InventoryUrls.Count -ne 6 -or ($irTest.Warnings -join ' ') -notmatch 'less selective' -or
            @($irTest.Rows | Where-Object { $_.Kind -eq 'Package' -and $_.Application -eq 'Example' }).Count -ne 1) { throw 'Unsupported app queries must retry safely and warn without losing results.' }
        $irTest.InventoryMode = 'VersionOmitted'; $irTest.InventoryUrls.Clear()
        Show-IntunerAppUpdateReport
        if ($irTest.InventoryUrls.Count -ne 3 -or ($irTest.Warnings -join ' ') -notmatch 'less selective' -or
            @($irTest.Rows | Where-Object { $_.Kind -eq 'Package' -and $_.Application -eq 'Example' -and $_.Version -eq '1.0' }).Count -ne 1) { throw 'Selected app inventories that omit version fields must reload the full app inventory.' }
        $irTest.InventoryMode = 'Denied'; $irTest.InventoryUrls.Clear()
        $rejected = $false
        try { [void](Get-IntunerAppUpdateCollection -Uris @('first', 'second')) } catch { $rejected = $true }
        if (-not $rejected -or $irTest.InventoryUrls.Count -ne 1) { throw 'Authorization failures must not retry a less selective query.' }
    }
}
catch { $failures.Add(('Windows app update report regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Get-GraphErrorDetail', 'Get-IntunerServiceHealthColor', 'Get-IntunerServiceHealthFingerprint', 'Get-IntunerServiceHealthData', 'ConvertTo-IntunerServiceHealthIssueRows', 'Show-IntunerDesktopNotification', 'Update-IntunerServiceHealthNotificationState', 'Show-IntuneServiceHealthReport')) {
            $irDefinition = $functions | Where-Object { $_.Name -eq $irName }
            Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
        }
        $irRecord = [System.Management.Automation.ErrorRecord]::new([Exception]::new('Useful error message'), 'MockError', [System.Management.Automation.ErrorCategory]::InvalidOperation, $null)
        $irRecord.ErrorDetails = [System.Management.Automation.ErrorDetails]::new('x-instance: francecentral/_readvm_13')
        if ((Get-GraphErrorDetail -ErrorRecord $irRecord) -ne 'Useful error message') { throw 'Backend header hid the useful exception message.' }
        $irRecord.ErrorDetails = [System.Management.Automation.ErrorDetails]::new("x-instance: francecentral/_readvm_13`n{`"error`":{`"code`":`"MockError`",`"message`":`"Detailed Graph message`"}}")
        if ((Get-GraphErrorDetail -ErrorRecord $irRecord) -ne 'MockError: Detailed Graph message') { throw 'Structured Graph error parsing regressed.' }
        $irNestedMessage = @{ Message = 'An error has occurred - Operation ID (for customer support): abc - Activity ID: def - Url: https://internal.example' } | ConvertTo-Json -Compress
        $irRecord.ErrorDetails = [System.Management.Automation.ErrorDetails]::new((@{ error = @{ code = 'ResourceNotFound'; message = $irNestedMessage } } | ConvertTo-Json -Compress))
        if ((Get-GraphErrorDetail -ErrorRecord $irRecord) -ne 'ResourceNotFound: Intune service reported an internal error.') { throw 'Nested service errors must not expose internal URLs or activity IDs.' }
        $irRecord.ErrorDetails = [System.Management.Automation.ErrorDetails]::new((@{ error = @{ code = 'MockError'; message = '{"malformed"' } } | ConvertTo-Json -Compress))
        if ((Get-GraphErrorDetail -ErrorRecord $irRecord) -ne 'MockError: {"malformed"') { throw 'Malformed nested error JSON must fall back to the original useful message.' }
        $irThrottle = [System.Management.Automation.ErrorRecord]::new([Exception]::new(('Too many retries performed. (HTTP request failed with status code: TooManyRequests.{"error":{"code":"TooManyRequests","message":"internal backend payload"}}) ' * 4)), 'Throttle', [System.Management.Automation.ErrorCategory]::LimitsExceeded, $null)
        $irThrottleDetail = Get-GraphErrorDetail -ErrorRecord $irThrottle
        if ($irThrottleDetail -notmatch 'throttling.*HTTP 429' -or $irThrottleDetail.Length -gt 160 -or $irThrottleDetail -match 'backend payload|Too many retries performed') { throw 'SDK retry exhaustion must produce one concise throttling warning.' }
        foreach ($irStatus in @('serviceOperational', 'serviceRestored', 'resolved', 'resolvedExternal', 'falsePositive', 'postIncidentReviewPublished')) {
            if ((Get-IntunerServiceHealthColor -Status $irStatus) -ne 'Green') { throw "Wrong healthy color: $irStatus" }
        }
        foreach ($irStatus in @('reported', 'confirmed', 'investigating', 'serviceDegradation', 'serviceInterruption', 'restoringService', 'verifyingService', 'extendedRecovery', 'investigationSuspended', 'mitigated', 'mitigatedExternal')) {
            if ((Get-IntunerServiceHealthColor -Status $irStatus) -ne 'Red') { throw "Wrong active issue color: $irStatus" }
        }
        foreach ($irStatus in @('unknownFutureValue', 'newStatus', '')) {
            if ((Get-IntunerServiceHealthColor -Status $irStatus) -ne 'Yellow') { throw "Wrong unknown color: $irStatus" }
        }
        $irBuiltRows = @(ConvertTo-IntunerServiceHealthIssueRows -Service @{ id = 'Intune'; service = 'Microsoft Intune' } -Issues @(
            @{ id = 'IT bad'; service = 'Intune'; lastModifiedDateTime = 'invalid' }
            @{ id = 'IT2'; service = 'Microsoft Intune'; lastModifiedDateTime = '2026-11-02T00:00:00Z' }
            @{ id = 'EX1'; service = 'Exchange'; lastModifiedDateTime = '2026-12-01T00:00:00Z' }
        ))
        if ($irBuiltRows.Count -ne 2 -or $irBuiltRows[0].ID -ne 'IT2' -or
            $irBuiltRows[1].Updated -ne 'Unavailable' -or $irBuiltRows[1].Url -notmatch 'IT%20bad$') {
            throw 'Service-health row building must filter, sort, preserve unavailable dates, and escape issue links.'
        }
        $script:irServiceHealthStates = @{}
        $script:irServiceHealthTenantId = ''
        $script:irCurrentServiceHealthState = 'Unknown'
        $script:irServiceHealthNotificationReady = $false
        $script:irTheme = 'Dracula'
        $script:irNotificationsEnabled = $false
        $script:irCsvExportNotificationsEnabled = $true
        $script:irServiceHealthNotificationsEnabled = $true
        if (Show-IntunerDesktopNotification -Section CsvExport -Message 'report.csv') { throw 'App-wide disabled notifications must not be shown.' }
        $script:irNotificationsEnabled = $true
        $script:irCsvExportNotificationsEnabled = $false
        $script:irServiceHealthNotificationsEnabled = $false
        if ((Show-IntunerDesktopNotification -Section CsvExport -Message 'report.csv') -or
            (Show-IntunerDesktopNotification -Section ServiceHealth -Message 'service issue')) { throw 'Disabled notification sections must not be shown.' }
        $script:irCsvExportNotificationsEnabled = $true
        $script:irServiceHealthNotificationsEnabled = $true
        $irNotificationState = @{ Events = [collections.generic.list[string]]::new(); FailSave = $false }
        function Get-MgContext { return @{ TenantId = 'tenant-private-id' } }
        function Save-IntunerThemePreference { param($Theme) if ($irNotificationState.FailSave) { throw 'Mock settings write failure' } }
        function Show-IntunerDesktopNotification { param($Section, $Message) $irNotificationState.Events.Add(('{0}:{1}' -f $Section, $Message)); return $true }
        $irHealthState = Update-IntunerServiceHealthNotificationState -State Healthy
        if ($irHealthState.Changed -or $irNotificationState.Events.Count -ne 0 -or @($script:irServiceHealthStates.Keys | Where-Object { $_ -match 'tenant-private-id' }).Count) { throw 'The first health result must establish a hashed, silent tenant baseline.' }
        $irHealthState = Update-IntunerServiceHealthNotificationState -State Healthy
        if ($irHealthState.Changed -or $irNotificationState.Events.Count -ne 0) { throw 'An unchanged health result must not notify.' }
        $irHealthState = Update-IntunerServiceHealthNotificationState -State Issues
        if (-not $irHealthState.Changed -or -not $irHealthState.NotificationShown -or $irNotificationState.Events.Count -ne 1 -or $irNotificationState.Events[0] -notmatch 'ServiceHealth:.*issues') { throw 'A transition to issues must notify once.' }
        $irHealthState = Update-IntunerServiceHealthNotificationState -State Healthy
        if (-not $irHealthState.Changed -or $irNotificationState.Events.Count -ne 2) { throw 'A transition back to healthy must notify.' }
        $irNotificationState.FailSave = $true
        $irSaveFailed = $false
        try { Update-IntunerServiceHealthNotificationState -State Issues | Out-Null } catch { $irSaveFailed = $true }
        if (-not $irSaveFailed -or $irNotificationState.Events.Count -ne 2 -or @($script:irServiceHealthStates.Values | Where-Object { $_ -ne 'Healthy' }).Count) { throw 'A failed settings write must roll back health state and suppress its notification.' }
        $irNotificationState.FailSave = $false
        $script:irServiceHealthStates = @{}
        $script:irServiceHealthTenantId = ''
        $script:irCurrentServiceHealthState = 'Unknown'
        $script:irServiceHealthNotificationReady = $false
        $irNotificationState.Events.Clear()
        $irFingerprint = Get-IntunerServiceHealthFingerprint -Services @(@{ id = 'Intune'; status = 'serviceDegradation' }) -Issues @(@{ id = 'IT1'; status = 'investigating'; lastModifiedDateTime = 'first' })
        $irHealthState = Update-IntunerServiceHealthNotificationState -State Issues -IssueFingerprint $irFingerprint
        if (-not $irHealthState.NotificationShown -or $irNotificationState.Events.Count -ne 1 -or $script:irCurrentServiceHealthState -ne 'Issues') { throw 'A first detected issue must notify and update the current tenant indicator.' }
        [void](Update-IntunerServiceHealthNotificationState -State Issues -IssueFingerprint $irFingerprint)
        if ($irNotificationState.Events.Count -ne 1) { throw 'An unchanged issue must not repeatedly notify.' }
        $irChangedFingerprint = Get-IntunerServiceHealthFingerprint -Services @(@{ id = 'Intune'; status = 'serviceDegradation' }) -Issues @(@{ id = 'IT1'; status = 'restoringService'; lastModifiedDateTime = 'second' })
        $irHealthState = Update-IntunerServiceHealthNotificationState -State Issues -IssueFingerprint $irChangedFingerprint
        if (-not $irHealthState.Changed -or $irNotificationState.Events.Count -ne 2 -or $irNotificationState.Events[1] -notmatch 'changed') { throw 'Changes to an active issue must notify once.' }
        $irState = @{ Mode = 'DetailFailure'; Output = [collections.generic.list[string]]::new(); Rows = @(); Property = @(); LinkColumn = ''; LinkUrls = @(); Pending = ''; Colors = [collections.generic.list[object]]::new() }
        function Show-IntunerHeader { param($View) $script:irUiNotice = '' }
        function Test-GraphAccess { param($RequiredScopes) return $true }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Write-Host {
            param($Object, $ForegroundColor, [switch]$NoNewline)
            $irState.Colors.Add(@{ Text = [string]$Object; Color = [string]$ForegroundColor })
            $irState.Pending += [string]$Object
            if (-not $NoNewline) { $irState.Output.Add($irState.Pending); $irState.Pending = '' }
        }
        function Write-IntunerBold { param($Text, $ForegroundColor) $irState.Output.Add([string]$Text) }
        function Write-IntunerTable { param($Rows, $Property, $LinkColumn, $LinkUrls, $TabTitle) $irState.Rows = @($Rows); $irState.Property = @($Property); $irState.LinkColumn = $LinkColumn; $irState.LinkUrls = @($LinkUrls); $irState.TabTitle = $TabTitle }
        function Wait-IntunerReport { param($ReturnMenu) }
        function Get-GraphCollection {
            param($Uri)
            if ($Uri -like '*/healthOverviews') {
                if ($irState.Mode -eq 'OverviewFailure') { throw 'Mock overview failure' }
                return @(@{ service = 'Microsoft Intune'; id = 'Intune'; status = 'serviceOperational' }, @{ service = 'Exchange'; id = 'Exchange'; status = 'serviceOperational' })
            }
            if ($Uri -notlike '*/serviceAnnouncement/issues') { throw 'Unexpected tenant issue endpoint.' }
            if ($irState.Mode -eq 'DetailFailure') { throw $irRecord }
            if ($irState.Mode -eq 'Found') { return @{ id = 'IT123'; service = 'Microsoft Intune'; title = 'Mock Intune issue'; status = 'investigating'; isResolved = $false } }
            if ($irState.Mode -eq 'History') {
                foreach ($irNumber in (1..16)) {
                    $irModified = '2026-11-{0:D2}T00:00:00Z' -f $irNumber
                    if ($irNumber -eq 6) { $irModified = '2026-11-07T01:00:00+02:00' }
                    $irTitle = if ($irNumber -eq 16) { 'Case 16 with an extended title ' + ('x' * 80) } else { "Case $irNumber" }
                    [pscustomobject]@{ id = "IT$irNumber"; service = 'Microsoft Intune'; title = $irTitle; status = 'serviceRestored'; isResolved = $true; lastModifiedDateTime = $irModified }
                }
                [pscustomobject]@{ id = 'EX9'; service = 'Exchange'; title = 'Unrelated'; lastModifiedDateTime = '2026-12-01T00:00:00Z' }
                return
            }
            return @()
        }
        $irState.BatchCalls = [collections.generic.list[object]]::new()
        function Get-IntunerBatchCollections {
            param($Collections, $ApiVersion)
            $irState.BatchCalls.Add(@($Collections))
            foreach ($request in $Collections) {
                $errors = [collections.generic.list[string]]::new()
                $items = [collections.generic.list[object]]::new()
                try {
                    if ($irState.Mode -eq 'UnsupportedFilter' -and $request.Url -match '\?\$filter=') { throw 'HTTP 400: Unsupported filter' }
                    foreach ($item in @(Get-GraphCollection -Uri ($request.Url -replace '\?.*$', ''))) { $items.Add($item) }
                }
                catch { $errors.Add($_.Exception.Message) }
                [pscustomobject]@{ Request = $request; Items = $items; Errors = $errors }
            }
        }
        foreach ($irMode in @('DetailFailure', 'Empty', 'Found', 'OverviewFailure', 'History')) {
            $irState.Mode = $irMode; $irState.Output.Clear(); $irState.Rows = @(); $irState.Property = @(); $irState.LinkColumn = ''; $irState.LinkUrls = @(); $irState.Colors.Clear()
            Show-IntuneServiceHealthReport
            $irOutput = $irState.Output -join ' '
            if ($irOutput -match 'Exchange') { throw 'Non-Intune service health was displayed.' }
            if ($irMode -eq 'DetailFailure' -and ($irOutput -notmatch 'Issue check incomplete' -or $irOutput -match 'No Intune issues|Issues returned: 0|x-instance:')) { throw 'Failed issue check was reported as no issues or contained header noise.' }
            if ($irMode -eq 'Empty' -and ($irState.Rows.Count -ne 0 -or $irState.TabTitle -ne 'Recent issues' -or $irOutput -match 'incomplete')) { throw 'Successful empty issue check must retain an empty issues tab.' }
            if ($irMode -eq 'Found' -and ($irState.Rows.Count -ne 1 -or ($irState.Property -join ',') -ne 'ID,Status,Updated,Resolved,Title' -or
                $irState.Rows[0].ID -ne 'IT123' -or $irState.Rows[0].Status -ne 'investigating' -or $irState.Rows[0].Title -ne 'Mock Intune issue' -or
                $irState.LinkColumn -ne 'ID' -or $irState.LinkUrls.Count -ne 1 -or $irState.LinkUrls[0] -notmatch '/IT123$' -or $irOutput -match 'No Intune issues')) {
                throw 'Populated Intune health cases must use the shared clickable structured-table view.'
            }
            $irState.Mode = 'UnsupportedFilter'; $irState.BatchCalls.Clear()
            $health = Get-IntunerServiceHealthData
            if ($health.State -ne 'Healthy' -or $irState.BatchCalls.Count -ne 2 -or
                $irState.BatchCalls[0].Count -ne 2 -or $irState.BatchCalls[0][1].Url -notmatch '\?\$filter=' -or
                $irState.BatchCalls[1][0].Url -ne '/admin/serviceAnnouncement/issues') { throw 'Health queries must batch both sources and retry an unsupported filter without it.' }
            $irState.Mode = 'DetailFailure'; $irState.BatchCalls.Clear()
            $health = Get-IntunerServiceHealthData
            if ($health.State -ne 'Unknown' -or -not $health.IssueError -or $irState.BatchCalls.Count -ne 1) { throw 'Incomplete issue results must remain unknown without a filter fallback for unrelated failures.' }
            if ($irMode -eq 'OverviewFailure' -and ($irOutput -notmatch 'service health request failed' -or $irOutput -match 'reports Intune as operational')) { throw 'Failed overview was reported as operational.' }
            if ($irMode -eq 'History') {
                $irIds = @($irState.Rows | ForEach-Object { $_.ID })
                if ($irState.Rows.Count -ne 16 -or $irState.TabTitle -ne 'Recent issues' -or
                    ($irIds[0..6] -join ',') -ne 'IT16,IT15,IT14,IT13,IT12,IT11,IT10' -or
                    @($irState.Rows | Where-Object Resolved -eq $true).Count -ne 16 -or
                    $irState.Rows[0].Title.Length -le 55 -or $irState.LinkUrls.Count -ne 16) {
                    throw 'The health count and native rows must include every Intune issue, preserve full titles, and sort newest first.'
                }
                $irHeaderIndex = $irState.Output.IndexOf('Intune cases (including resolved)')
                $irOperationalIndex = $irState.Output.IndexOf('Status: serviceOperational')
                if ($irHeaderIndex -lt 0 -or $irOperationalIndex -lt 0 -or $irOperationalIndex -ge $irHeaderIndex) {
                    throw 'Current service state must precede the cases table and remain available above the native table.'
                }
            }
        }
    }
}
catch { $failures.Add(('Service health core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Get-IntunerLayout', 'Get-GraphErrorDetail', 'Write-IntunerDeviceDetails', 'Get-IntunerDeviceComplianceDiagnostics', 'Format-IntunerDeviceAge', 'Show-IntunerDeviceHealthCheck', 'Show-IntunerComplianceTroubleshooter', 'Invoke-DeviceLookup', 'Test-IntunerApplicationAuth', 'Get-IntunerAssignmentRequiredScopes', 'Show-IntunerGlobalSearch', 'Read-IntunerMenuSelection', 'Write-IntunerTable', 'Write-IntunerCatalogSearchResults', 'ConvertFrom-IntunerSearchQuery', 'Wait-IntunerReport', 'Show-ReportCategoriesMenu', 'Show-RemediationsOverviewReport')) {
            $irDefinition = $functions | Where-Object { $_.Name -eq $irName }
            Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
        }
        $irState = @{ Answers = [collections.generic.queue[string]]::new(); Events = [collections.generic.list[string]]::new(); Colors = [collections.generic.list[object]]::new(); Prompts = [collections.generic.list[string]]::new(); Choices = @(); Rows = @(); Routes = [collections.generic.list[string]]::new(); Keys = [collections.generic.list[string]]::new(); Labels = [collections.generic.list[string]]::new(); SearchTerm = '' }
        $script:irGraphCacheIdentity = 'mock-session'
        $script:deviceLookupScopes = @('DeviceManagementManagedDevices.Read.All')
        $script:policyReportScopes = @('DeviceManagementConfiguration.Read.All')
        $script:scriptReportScopes = @('DeviceManagementScripts.Read.All')
        function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) return $Uri }
        function Show-IntunerHeader { param($View) }
        function Test-GraphAccess {
            param($RequiredScopes, [switch]$NoWaitOnMissingScopes)
            $irState.CheckedScopes = @($RequiredScopes)
            if ($irState.DenyPolicy -and 'DeviceManagementConfiguration.Read.All' -in $RequiredScopes) { return $false }
            return $true
        }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irState.Prompts.Add([string]$Prompt); return $irState.Answers.Dequeue() }
        function Write-Host { param($Object, $ForegroundColor, $BackgroundColor, [switch]$NoNewline) $irState.Colors.Add(@{ Text = [string]$Object; Color = [string]$ForegroundColor; Background = [string]$BackgroundColor }) }
        function Write-IntunerBold { param($Text, $ForegroundColor, [switch]$NoNewline) $irState.Colors.Add(@{ Text = [string]$Text; Color = [string]$ForegroundColor }) }
        function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) return $Uri }
        Write-IntunerTable -Rows @([pscustomobject]@{ Name = 'Config [x] [X]'; Id = 'one' }) -Property @('Name', 'Id') -SearchTerm '[x]'
        if (@($irState.Colors | Where-Object { $_.Color -eq 'Green' -and $_.Text -imatch '^\[x\]$' }).Count -ne 2) { throw 'Literal repeated result highlighting failed.' }
        function Write-IntunerTable { param($Rows, $Property, $SearchTerm, [switch]$ColorAppState, [switch]$ColorResult) $irState.Rows = $Rows; $irState.TableProperty = @($Property); $irState.ColorResult = $ColorResult; $irState.SearchTerm = $SearchTerm; if ('Number' -in $Property) { $irState.Choices = $Rows } }
        function Find-IntunerLookupMatches { param($Collection, $SearchTerm, $Select) return @([pscustomobject]@{ id = 'b'; deviceName = 'ASC-DE32'; serialNumber = 'B'; complianceState = 'noncompliant'; azureADDeviceId = '11111111-1111-1111-1111-111111111111' }, [pscustomobject]@{ id = 'a'; deviceName = 'ASC-DE31'; serialNumber = 'A'; complianceState = 'compliant'; azureADDeviceId = '22222222-2222-2222-2222-222222222222' }) }
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $ErrorAction)
            $irState.Events.Add($Uri)
            if ($Uri -match '/devices\(deviceId=') { return [pscustomobject]@{ trustType = 'AzureAd'; accountEnabled = $true } }
            return [pscustomobject]@{ deviceHealthAttestationState = [pscustomobject]@{ bitLockerStatus = 'On' }; partnerReportedThreatState = 'secured'; deviceActionResults = @() }
        }
        function Get-GraphCollection {
            param($Uri, [switch]$RetryThrottle)
            if ($Uri -match '/deviceCompliancePolicyStates(?:\?.*)?$') { $irState.Events.Add('compliance') }
            if ($Uri -match '/deviceCompliancePolicies(?:\?.*)?$') {
                return @([pscustomobject]@{
                    id = 'policy-a'; displayName = 'Compliance A'; minimumOsVersion = '10.0.26200'; validityPeriodInDays = 30
                    scheduledActionsForRule = @([pscustomobject]@{ scheduledActionConfigurations = @([pscustomobject]@{ actionType = 'block'; gracePeriodHours = 24 }) })
                })
            }
            if ($irState.Throttle -and $Uri -match '/device(?:CompliancePolicy|Configuration)States$') { throw ('TooManyRequests: internal payload ' * 100) }
            if ($Uri -match '/deviceCompliancePolicyStates(?:\?.*)?$') {
                return @(
                    [pscustomobject]@{ id = 'policy-a'; displayName = 'Compliance A'; state = 'compliant'; lastReportedDateTime = '2026-12-05T10:00:00Z'; settingStates = @([pscustomobject]@{ settingName = 'BitLocker'; state = 'compliant'; currentValue = 'On' }) }
                    [pscustomobject]@{ id = 'policy-a'; displayName = 'Compliance A'; state = 'compliant'; lastReportedDateTime = '2026-12-05T10:00:00Z'; settingStates = @([pscustomobject]@{ settingName = 'BitLocker'; state = 'compliant'; currentValue = 'On' }) }
                    [pscustomobject]@{ id = 'policy-a'; displayName = 'Compliance A'; state = 'error'; lastReportedDateTime = '2026-12-05T10:00:00Z'; settingStates = @(
                        [pscustomobject]@{ settingName = 'Minimum OS version'; state = 'nonCompliant'; currentValue = '10.0.26100' }
                        [pscustomobject]@{ settingName = 'Firewall'; state = 'conflict'; sources = @([pscustomobject]@{ displayName = 'Firewall Policy A' }, [pscustomobject]@{ displayName = 'Firewall Policy B' }) }
                    ) }
                )
            }
            if ($Uri -match '/deviceConfigurationStates$') { $irState.Events.Add('configuration'); return @([pscustomobject]@{ displayName = 'Configuration A'; state = 'succeeded' }) }
            return @()
        }
        function Write-IntunerDeviceProperty { param($Property, $Value) $irState.Events.Add($Property); $irState.Colors.Add(@{ Text = ('{0}: {1}' -f $Property, $Value); Color = 'White' }) }
        function Format-DeviceCapacity { param($Bytes) return 'Unavailable' }
        function Get-OsVersionLabel { param($OperatingSystem, $Version) return 'Unknown' }
        function Get-GraphErrorDetail { param($ErrorRecord) if ($ErrorRecord.Exception.Message -match 'TooManyRequests') { return 'HTTP 429' }; return $ErrorRecord.Exception.Message }
        function Get-IntunerDeviceAssignments { param($Device, $Category) $irState.Events.Add(('assignments:{0}' -f $Category)); return [pscustomobject]@{ Rows = @([pscustomobject]@{ Category = $Category; Name = "$Category A"; Context = 'Device'; Intent = 'required'; Target = 'device'; Evaluation = 'Matched' }); Warnings = @() } }
        function Add-IntunerDeviceAppStates { param($Device, $AssignmentData) }
        function Write-IntunerReportWarnings { param($Warnings) }
        $irState.Answers.Enqueue('0'); $irState.Answers.Enqueue('2'); $irState.Answers.Enqueue('ESC')
        $irResult = Invoke-DeviceLookup -DeviceName 'SC-DE3'
        if (@($irState.Colors | Where-Object { $_.Text -ceq ' noncompliant ' -and $_.Color -eq 'White' -and $_.Background -eq 'Red' }).Count -ne 1) { throw 'Noncompliant device detail must use a padded white-on-red badge.' }
        if ($irState.Choices.Count -ne 2 -or $irState.Choices[0].Name -ne 'ASC-DE31') { throw 'Sorted device choices missing.' }
        if (($irState.TableProperty -join ',') -ne 'Number,Name,OS,Vendor,Serial,Last Sync' -or $irState.Choices[0].'Last Sync' -ne 'Unavailable' -or $irState.Prompts[0] -ne 'Select a device number: ') { throw 'Device chooser columns, unavailable timestamp or concise prompt regressed.' }
        if ($irState.SearchTerm -ne 'SC-DE3') { throw 'Device choices must pass the literal search term to shared highlighting.' }
        if (@($irState.Events | Where-Object { $_ -match '/managedDevices/b\?' }).Count -ne 1 -or @($irState.Events | Where-Object { $_ -match '/managedDevices/a\?' }).Count -ne 0) { throw 'Device selection loaded the wrong device.' }
        if ($irState.Events[-1] -ne 'Serial number' -or @($irState.Events | Where-Object { $_ -in @('compliance', 'configuration', 'analytics') }).Count -gt 0 -or $irState.Prompts[-1] -ne 'Press ENTER for another device: ') { throw 'Initial device view must stop at serial and defer related data until an action.' }
        $irState.Events.Clear(); $irState.Answers.Enqueue('ESC')
        if ((Invoke-DeviceLookup -DeviceName 'SC-DE3') -ne 'ESC' -or $irState.Events.Count -ne 0) { throw 'Cancelled device chooser fetched details.' }
        $irState.Throttle = $true; $irState.Colors.Clear(); $irState.Events.Clear()
        $irState.Answers.Enqueue('1'); $irState.Answers.Enqueue('C'); $irState.Answers.Enqueue('ESC')
        [void](Invoke-DeviceLookup -DeviceName 'SC-DE3')
        if (@($irState.Colors | Where-Object { $_.Text -ceq ' compliant ' -and $_.Color -eq 'White' -and $_.Background -eq 'Green' }).Count -ne 2) { throw 'Compliant device detail must use a padded white-on-green badge before and after the action view redraw.' }
        $irDeviceOutput = ($irState.Colors | ForEach-Object { $_.Text }) -join ' '
        if ($irDeviceOutput -notmatch 'Compliance policies unavailable: HTTP 429' -or $irDeviceOutput -match 'internal payload' -or 'compliance' -notin $irState.Events -or 'analytics' -in $irState.Events) { throw ('Compliance state data must load only on demand and show concise failures. Events=[{0}], output=[{1}]' -f ($irState.Events -join ','), $irDeviceOutput) }
        $irState.Throttle = $false
        $irState.Events.Clear()
        $irState.Answers.Enqueue('1'); $irState.Answers.Enqueue('C'); $irState.Answers.Enqueue('C'); $irState.Answers.Enqueue('ESC')
        [void](Invoke-DeviceLookup -DeviceName 'SC-DE3')
        if (@($irState.Rows).Count -ne 1 -or @($irState.Rows)[0].State -ne 'compliant, error' -or @($irState.Events | Where-Object { $_ -eq 'compliance' }).Count -ne 1) { throw 'Duplicate policy states must collapse, conflicting states remain, and repeated actions reuse the loaded snapshot.' }
        $irState.Events.Clear()
        $irState.Answers.Enqueue('1'); $irState.Answers.Enqueue('P'); $irState.Answers.Enqueue('A'); $irState.Answers.Enqueue('T'); $irState.Answers.Enqueue('ESC')
        [void](Invoke-DeviceLookup -DeviceName 'SC-DE3')
        if (@($irState.Events | Where-Object { $_ -in @('configuration', 'assignments:Apps', 'assignments:Scripts') }).Count -ne 3) { throw 'Configuration, Apps, and Scripts actions must load their own related data on demand.' }
        $irState.DenyPolicy = $true; $irState.Events.Clear()
        $irState.Answers.Enqueue('1'); $irState.Answers.Enqueue('C'); $irState.Answers.Enqueue('P'); $irState.Answers.Enqueue('ESC')
        [void](Invoke-DeviceLookup -DeviceName 'SC-DE3')
        if (@($irState.Events | Where-Object { $_ -match '/managedDevices/a\?' }).Count -ne 1 -or 'compliance' -in $irState.Events -or 'configuration' -in $irState.Events -or 'DeviceManagementConfiguration.Read.All' -notin $irState.CheckedScopes) { throw 'Basic device details must load with device-read permission while both policy actions require configuration-read permission.' }
        $irState.DenyPolicy = $false
        $irState.Events.Clear(); $irState.Prompts.Clear()
        function Invoke-ManagedDeviceSync { param($DeviceId) $irState.Events.Add(('sync:{0}' -f $DeviceId)) }
        $irState.Answers.Enqueue('1'); $irState.Answers.Enqueue('S'); $irState.Answers.Enqueue('ESC')
        if ((Invoke-DeviceLookup -DeviceName 'SC-DE3') -ne 'ESC' -or 'sync:a' -notin $irState.Events -or @($irState.Events | Where-Object { $_ -match '/managedDevices/a\?' }).Count -ne 1 -or @($irState.Prompts | Where-Object { $_ -eq 'Select a device number: ' }).Count -ne 1 -or @($irState.Prompts | Where-Object { $_ -eq 'Press ENTER for another device: ' }).Count -ne 2) { throw 'Sync must target the selected device and stay on its detail view without repeating the search.' }
        $script:irUiActive = $true; $script:irUiActions = [collections.generic.list[object]]::new()
        $irState.ActionSnapshots = [collections.generic.list[string]]::new()
        function Show-IntunerHeader { param($View) $script:irUiActions.Clear() }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) if ($Prompt -like 'Press ENTER for another device*') { $irState.ActionSnapshots.Add(($script:irUiActions.Key -join ',')) }; return $irState.Answers.Dequeue() }
        $irState.Answers.Enqueue('1'); $irState.Answers.Enqueue('C'); $irState.Answers.Enqueue('ESC')
        [void](Invoke-DeviceLookup -DeviceName 'SC-DE3')
        if ($irState.ActionSnapshots.Count -ne 2 -or @($irState.ActionSnapshots | Where-Object { $_ -ne 'S,C,P,A,T,L,H,X' }).Count) { throw 'Device sidebar actions must survive detail-view redraws.' }
        function Get-IntunerDeviceTimeline { param($Device) $irState.Events.Add(('timeline:{0}' -f $Device.id)); return [pscustomobject]@{ Rows = @([pscustomobject]@{ Date = '2026-12-04'; Result = 'success'; Event = 'Sync'; Source = 'Device' }); Warnings = @() } }
        $irState.Events.Clear(); $irState.Answers.Enqueue('1'); $irState.Answers.Enqueue('L'); $irState.Answers.Enqueue('ESC')
        [void](Invoke-DeviceLookup -DeviceName 'SC-DE3')
        if ('timeline:a' -notin $irState.Events -or -not $irState.ColorResult -or ($irState.TableProperty -join ',') -ne 'Date,Result,Event,Source') { throw 'Timeline must load on demand for the selected device and render colored results.' }
        $irState.Events.Clear(); $irState.Colors.Clear()
        $irState.Answers.Enqueue('1'); $irState.Answers.Enqueue('H'); $irState.Answers.Enqueue('ESC')
        [void](Invoke-DeviceLookup -DeviceName 'SC-DE3')
        $irHealthOutput = ($irState.Colors | ForEach-Object { $_.Text }) -join ' '
        if ($irHealthOutput -notmatch 'DEVICE HEALTH CHECK' -or $irHealthOutput -notmatch 'Entra join type: AzureAd' -or $irHealthOutput -notmatch 'BitLocker: Enabled' -or $irHealthOutput -notmatch 'Firewall: conflict' -or $irHealthOutput -notmatch 'Minimum OS policy: nonCompliant' -or $irHealthOutput -notmatch 'OVERALL HEALTH: WARNING' -or 'compliance' -notin $irState.Events) {
            $failures.Add(('Device health check regression: expected managed-device, Entra and compliance-setting evidence. Output: [{0}]' -f $irHealthOutput))
        }
        $irState.Events.Clear(); $irState.Colors.Clear()
        $irState.Answers.Enqueue('1'); $irState.Answers.Enqueue('X'); $irState.Answers.Enqueue('ESC')
        [void](Invoke-DeviceLookup -DeviceName 'SC-DE3')
        $irComplianceOutput = ($irState.Colors | ForEach-Object { $_.Text }) -join ' '
        if ($irComplianceOutput -notmatch 'Minimum OS version' -or $irComplianceOutput -notmatch 'Required: 10\.0\.26200' -or $irComplianceOutput -notmatch 'Actual:\s+10\.0\.26100' -or $irComplianceOutput -notmatch 'Conflicting sources: Firewall Policy A, Firewall Policy B' -or $irComplianceOutput -notmatch 'block \(grace period 24 hours\)' -or 'compliance' -notin $irState.Events) { throw 'Compliance troubleshooter must show failing values, conflicts and configured grace actions.' }
        $script:irUiActive = $false
        function Show-IntunerHeader { param($View) }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irState.Prompts.Add([string]$Prompt); return $irState.Answers.Dequeue() }
        function Write-IntunerMenuOption { param($Key, $Text) $irState.Keys.Add($Key); $irState.Labels.Add($Text) }
        function Write-IntunerPrompt { param($Prompt) }
        function Invoke-IntunerReport { param($Action) & $Action }
        function Show-AppReportsMenu { $irState.Routes.Add('Apps') }
        function Show-DeviceReportsMenu { $irState.Routes.Add('Devices') }
        function Show-PolicyReportsMenu { $irState.Routes.Add('Policies') }
        function Show-ScriptReportsMenu { $irState.Routes.Add('Scripts') }
        foreach ($irAnswer in @('1', '2', '3', '4', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
        Show-ReportCategoriesMenu
        if (($irState.Routes -join ',') -ne 'Apps,Devices,Policies,Scripts' -or (($irState.Keys | Select-Object -First 4) -join ',') -ne '1,2,3,4' -or ($irState.Labels | Select-Object -First 4) -join ',' -ne 'Applications,Devices,Policies,Scripts') { throw 'Report category order, label, numbering or routing failed.' }
        function Get-IntunerSearchCategories { return @(@{ Name = 'Scripts'; Scopes = @('read') }, @{ Name = 'Policies'; Scopes = @('read') }) }
        function Get-IntunerSearchResults {
            param($Categories, $SearchTerm)
            $irState.SelectedCategories = @($Categories | ForEach-Object Name)
            $irState.RequestedSearchTerm = $SearchTerm
            $irMatches = [collections.generic.list[object]]::new()
            $irMatches.Add([pscustomobject]@{ Rank = 42; Name = 'Config needle'; Type = 'Policy'; Id = '1' })
            return @([pscustomobject]@{ Category = 'Scripts'; Errors = @(); Matches = [collections.generic.list[object]]::new() }, [pscustomobject]@{ Category = 'Policies'; Errors = @(); Matches = $irMatches })
        }
        $irState.Colors.Clear(); $irState.Answers.Enqueue('ALL'); $irState.Answers.Enqueue('needle'); $irState.Answers.Enqueue('ESC')
        Show-IntunerGlobalSearch
        if (($irState.SelectedCategories -join ',') -ne 'Scripts,Policies' -or 'Search with words or double-quoted phrases (* = all records): ' -notin $irState.Prompts) { throw 'Global Search must retain category order and show the wildcard search prompt.' }
        if (@($irState.Colors | Where-Object { $_.Text -ceq 'Results for: needle' }).Count -ne 1) { throw 'Global Search must show the submitted search phrase above results.' }
        if (@($irState.Colors | Where-Object { $_.Text -eq '0' -and $_.Color -eq 'Yellow' }).Count -ne 1 -or @($irState.Colors | Where-Object { $_.Text -eq '1' -and $_.Color -eq 'Green' }).Count -ne 1 -or $irState.SearchTerm -ne 'needle' -or $irState.TableProperty[0] -ne 'Rank' -or $irState.Rows[0].Rank -ne 42 -or @($irState.Prompts | Where-Object { $_ -match 'Search with words' -and $_ -match '\bENTER\b' }).Count -gt 0 -or $functionBodies['Show-IntunerGlobalSearch'] -notmatch "-CacheKey 'search.term'") { throw 'Global-search count colors, result highlighting, ranked result column, or search cache key regressed.' }
        $irState.Colors.Clear(); $irState.Answers.Enqueue('1'); $irState.Answers.Enqueue('  "one two" *  '); $irState.Answers.Enqueue('ESC')
        Show-IntunerGlobalSearch
        if (($irState.SelectedCategories -join ',') -ne 'Scripts') { throw 'Search shortcuts must select the category shown at that position.' }
        if ($irState.RequestedSearchTerm -cne '"one two" *' -or @($irState.Colors | Where-Object { $_.Text -ceq 'Results for: "one two" *' }).Count -ne 1) { throw 'Results must preserve the submitted quoted phrase and wildcard after trimming surrounding whitespace.' }
        foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerSearchCategories', 'Get-IntunerCatalogSettingsCategory', 'Show-IntunerCatalogSettingsLookup', 'Show-IntunerGlobalSearch', 'ConvertFrom-IntunerSearchQuery', 'Get-IntunerSearchRank', 'Format-IntunerCatalogDescription', 'Get-IntunerSearchResults', 'Get-IntunerBatchCollections')) {
            $irDefinition = $functions | Where-Object { $_.Name -eq $irName } | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
        }
        $script:policyReportScopes = @('read')
        $script:irGraphCacheIdentity = $null
        $script:irSearchInventoryCache = @{}
        $irSearchTerms = @(@{ id = '1'; deviceName = 'Alpha Beta Setting' }, @{ id = '2'; deviceName = 'Beta Alpha Setting' }, @{ id = '3'; deviceName = 'Alpha Only' })
        $irSearchSettings = @(@{ id = '1'; categoryId = 'network'; displayName = 'Require Wi-Fi encryption'; name = 'device_wifi_encryption'; description = 'Set wireless security'; helpText = ''; keywords = @('wireless', 'protection') }, @{ id = '2'; categoryId = 'network'; displayName = 'Encryption choice'; name = 'encryption'; description = 'For Wi-Fi devices'; helpText = ''; keywords = @() }, @{ id = '3'; categoryId = 'network'; displayName = 'Wi-Fi protection'; name = 'wireless'; description = 'Encryption control'; helpText = ''; keywords = @() }, @{ id = '4'; categoryId = 'network'; displayName = 'Wi-Fi network'; name = 'wireless'; description = 'Network options'; helpText = ''; keywords = @() })
        $irSearchRequests = [collections.generic.list[string]]::new()
        function Get-GraphCollection { param($Uri) if ($Uri -match 'configurationCategories') { return @(@{ id = 'network'; displayName = 'Network' }) }; return @() }
        function Invoke-GraphBatch {
            param($Requests, $ApiVersion)
            foreach ($irRequest in $Requests) {
                $irSearchRequests.Add([string]$irRequest.url)
                if ($irState.SearchFailure -and $irRequest.url -match 'managedDevices') {
                    @{ id = [string]$irRequest.id; status = 503; headers = @{}; body = @{ error = @{ message = 'unavailable' } } }
                    continue
                }
                if ($irState.SearchThrottle -and $irRequest.url -match 'managedDevices' -and @($irSearchRequests | Where-Object { $_ -eq $irRequest.url }).Count -eq 1) {
                    @{ id = [string]$irRequest.id; status = 429; headers = @{ 'Retry-After' = '2' }; body = @{ error = @{ message = 'throttled' } } }
                    continue
                }
                $irItems = if ($irRequest.url -match 'configurationSettings') { $irSearchSettings } else { $irSearchTerms }
                @{ id = [string]$irRequest.id; status = 200; body = @{ value = $irItems } }
            }
        }
        $irState.SearchClock = 0.0
        function Get-IntunerBatchClock { $irState.SearchClock }
        function Start-Sleep { param($Seconds) $irState.SearchDelay = $Seconds; $irState.SearchClock += $Seconds }
        $irTermCategory = @(@{ Name = 'Terms'; Endpoints = @(@{ Path = 'deviceManagement/managedDevices'; Property = 'deviceName' }) })
        $irMultiWord = @(Get-IntunerSearchResults -Categories $irTermCategory -SearchTerm 'alpha beta')
        $irPhrase = @(Get-IntunerSearchResults -Categories $irTermCategory -SearchTerm '"alpha beta"')
        if ($irMultiWord[0].Matches.Count -ne 2 -or $irMultiWord[0].Matches[0].Rank -le $irMultiWord[0].Matches[1].Rank -or $irPhrase[0].Matches.Count -ne 1 -or $irPhrase[0].Matches[0].Id -ne '1') { throw 'Global-search multi-word matching, phrase matching, or relevance ranking failed.' }
        $irWildcard = @(Get-IntunerSearchResults -Categories $irTermCategory -SearchTerm 'ph*bet')
        $irAll = @(Get-IntunerSearchResults -Categories $irTermCategory -SearchTerm '*')
        if ($irWildcard[0].Matches.Count -ne 1 -or $irWildcard[0].Matches[0].Id -ne '1' -or $irAll[0].Matches.Count -ne 3 -or (Get-IntunerSearchRank -Name '' -SearchableText '' -QueryTerms @(ConvertFrom-IntunerSearchQuery '*')) -le 0) { throw 'Wildcard search must match substrings and include every record for *.' }
        $irSearchRequests.Clear(); $irState.SearchThrottle = $true
        $irRetriedSearch = @(Get-IntunerSearchResults -Categories $irTermCategory -SearchTerm '*')
        if ($irRetriedSearch[0].Errors.Count -or $irRetriedSearch[0].Matches.Count -ne 3 -or $irSearchRequests.Count -ne 2 -or $irState.SearchDelay -ne 2) { throw 'Global Search must use bounded batch retries and honor Retry-After.' }
        $irState.SearchThrottle = $false
        $irSearchRequests.Clear(); $irState.SearchFailure = $true
        $irMixedCategories = @($irTermCategory) + @(@{ Name = 'Settings'; Endpoints = @(@{ Path = 'deviceManagement/configurationSettings'; Property = 'displayName' }) })
        $irMixedResults = @(Get-IntunerSearchResults -Categories $irMixedCategories -SearchTerm '*')
        if ($irMixedResults[0].Errors.Count -ne 1 -or $irMixedResults[1].Errors.Count -ne 0 -or $irMixedResults[1].Matches.Count -ne 4 -or @($irSearchRequests | Where-Object { $_ -match 'managedDevices' }).Count -ne 3 -or @($irSearchRequests | Where-Object { $_ -match 'configurationSettings' }).Count -ne 1) { throw 'Global Search must surface exhausted retries without repeating successful categories.' }
        $irState.SearchFailure = $false
        $irStrictRank = Get-IntunerSearchRank -Name 'Wi-Fi protection' -SearchableText 'Wi-Fi protection settings' -QueryTerms @(ConvertFrom-IntunerSearchQuery 'Wi-Fi missing')
        $irPartialRank = Get-IntunerSearchRank -Name 'Wi-Fi protection' -SearchableText 'Wi-Fi protection settings' -QueryTerms @(ConvertFrom-IntunerSearchQuery 'Wi-Fi missing') -AllowPartialMatches
        $irOneTermRank = Get-IntunerSearchRank -Name 'Wi-Fi protection' -SearchableText 'Wi-Fi protection settings' -QueryTerms @(ConvertFrom-IntunerSearchQuery 'Wi-Fi') -AllowPartialMatches
        $irTwoTermRank = Get-IntunerSearchRank -Name 'Wi-Fi protection' -SearchableText 'Wi-Fi protection settings' -QueryTerms @(ConvertFrom-IntunerSearchQuery 'Wi-Fi protection') -AllowPartialMatches
        if ($irStrictRank -ne 0 -or $irPartialRank -le 0 -or $irTwoTermRank -le $irOneTermRank) { throw 'Catalog partial matches must be allowed and gain rank for each additional matching term.' }
        $irCleanDescription = Format-IntunerCatalogDescription -Description "  - option one`r`n  * option two`r`n`r`n  First sentence.  Second  sentence. Third sentence."
        if ($irCleanDescription -ne 'First sentence. Second sentence.' -or $irCleanDescription -match '\s{2,}') { throw 'Catalog descriptions must remove leading lists and blank lines, collapse whitespace, and retain only two sentences.' }
        $irLongDescription = Format-IntunerCatalogDescription -Description ('Long setting description ' + ('word ' * 100))
        if ($irLongDescription.Length -gt 240 -or -not $irLongDescription.EndsWith('...')) { throw 'Catalog descriptions must be capped to a compact wrapped summary.' }
        $irCatalog = @(Get-IntunerCatalogSettingsCategory)
        if (@(Get-IntunerSearchCategories | Where-Object Name -eq 'Available Catalog Settings').Count) { throw 'Settings Catalog definitions must not appear in Global Search categories.' }
        $irCatalogMatches = @(Get-IntunerSearchResults -Categories $irCatalog -SearchTerm 'Wi-Fi encryption')
        if ($irCatalog.Count -ne 1 -or $irCatalog[0].Endpoints[0].Path -ne 'deviceManagement/configurationSettings' -or $irCatalogMatches[0].Matches.Count -ne 4 -or $irCatalogMatches[0].Matches[0].Rank -le $irCatalogMatches[0].Matches[1].Rank -or $irCatalogMatches[0].Matches[0].Description -ne 'Set wireless security' -or $irCatalogMatches[0].Matches[0].Category -ne 'Network') { throw 'Available catalog settings category, partial metadata search, category lookup, or ranking failed.' }
        $irCategoryMatches = @(Get-IntunerSearchResults -Categories $irCatalog -SearchTerm 'Network')
        if ($irCategoryMatches[0].Matches.Count -ne 4 -or @($irCategoryMatches[0].Matches | Where-Object Category -ne 'Network').Count) { throw 'Settings Catalog search must match category names as well as setting metadata.' }
        $irCatalogPhrase = @(Get-IntunerSearchResults -Categories $irCatalog -SearchTerm '"Wi-Fi encryption"')
        if ($irCatalogPhrase[0].Matches.Count -ne 1 -or $irSearchRequests[$irSearchRequests.Count - 1] -notmatch 'deviceManagement/configurationSettings\?\$select=id,name,displayName,description,helpText,keywords,categoryId') { throw 'Available catalog settings phrase or category-aware metadata request failed.' }
        $irCatalogRow = [pscustomobject]@{ Rank = 125; Name = 'Defender Wi-Fi protection'; Category = 'Network'; Type = 'configurationSettings'; Description = 'Enable Wi-Fi protection for Defender'; Id = ('setting-' + ('x' * 90)) }
        $irState.Colors.Clear()
        Write-IntunerCatalogSearchResults -Rows @($irCatalogRow) -QueryTerms @(ConvertFrom-IntunerSearchQuery 'Wi-Fi Defender')
        $irCatalogOutput = @($irState.Colors | ForEach-Object { $_.Text })
        $irCatalogCombined = $irCatalogOutput -join ''
        $irHighlightedCatalogTerms = @($irState.Colors | Where-Object { $_.Color -eq 'Green' } | ForEach-Object { $_.Text }) -join ''
        if ($irCatalogCombined -notmatch '125\s+Defender Wi-Fi protection' -or $irCatalogOutput[0] -notmatch '^Rank\s+Name' -or $irCatalogOutput[0] -notmatch 'Category' -or $irCatalogCombined -notmatch 'Network' -or $irCatalogCombined -notmatch 'ID: setting-' -or
            $irHighlightedCatalogTerms -notmatch 'Wi-Fi' -or $irHighlightedCatalogTerms -notmatch 'Defender' -or $irCatalogOutput[-1] -ne '') {
            throw 'Catalog results must show rank, name, category and ID, highlight terms, and retain blank separators.'
        }
        $irState.Colors.Clear()
        $irAlternateCatalogRow = [pscustomobject]@{ Rank = 100; Name = 'Another setting'; Type = 'anotherCatalog'; Category = 'Network'; Description = 'Defender setting'; Id = 'setting-2' }
        Write-IntunerCatalogSearchResults -Rows @($irCatalogRow, $irAlternateCatalogRow) -QueryTerms @(ConvertFrom-IntunerSearchQuery 'Defender')
        if (@($irState.Colors | Where-Object { $_.Text -match '^Rank\s+Name\s+Category' }).Count -ne 1 -or @($irState.Colors | Where-Object { $_.Text -match '\b(Type|Description)\b' }).Count) { throw 'Catalog result tables must show category but hide Type and Description.' }
        function Get-IntunerCatalogSettingsCategory { return @{ Name = 'Available Catalog Settings'; Scopes = @('read') } }
        function Get-IntunerSearchResults {
            param($Categories, $SearchTerm)
            $irState.SelectedCategories = @($Categories | ForEach-Object Name)
            $irMatches = [collections.generic.list[object]]::new()
            $irMatches.Add($irCatalogRow)
            return @([pscustomobject]@{ Category = 'Available Catalog Settings'; Errors = @(); Matches = $irMatches })
        }
        $irState.TableProperty = @(); $irState.Colors.Clear()
        $irState.Answers.Enqueue('Defender'); $irState.Answers.Enqueue('ESC')
        Show-IntunerCatalogSettingsLookup
        $irGlobalCatalogOutput = @($irState.Colors | ForEach-Object { $_.Text }) -join ''
        if ($irState.TableProperty.Count -gt 0 -or $irGlobalCatalogOutput -notmatch 'Network.*ID: setting-' -or $irState.SelectedCategories -join ',' -ne 'Available Catalog Settings') { throw 'The standalone Settings Catalog must use its category-aware result renderer.' }
        function New-ManagedDeviceCollectionUri { param($Platforms, $Select) return 'managedDevices' }
        function Get-IntunerReportDevices { param($Platforms, $Select) Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $Platforms -Select $Select) }
        function Get-IntunerAssignedObjects {
            param($CollectionUri)
            return @([pscustomobject]@{ Item = @{ displayName = 'Unlinked package'; id = 'u' }; Assignments = @() }, [pscustomobject]@{ Item = @{ displayName = 'Linked package'; id = 'l' }; Assignments = @(@{ id = 'assignment' }) })
        }
        function Write-IntunerReportCount { param($Label, $Count, $Total, $Color, [switch]$Bold) }
        function Write-IntunerCountHeader { param($ItemName, [switch]$ShortPercent) }
        function Show-IntunerReportList { param($View, $Rows, $Property) $irState.Rows = @($Rows) }
        $irState.Answers.Enqueue('L'); $irState.Answers.Enqueue('ESC')
        Show-RemediationsOverviewReport
        if ($irState.Rows.Count -ne 1 -or $irState.Rows[0].Id -ne 'u') { throw 'L must list only unlinked remediations.' }
        $irState.Answers.Enqueue('L'); $irState.Answers.Enqueue('R')
        Wait-IntunerReport -ReturnMenu 'Script Reports' -UnlinkedRows @()
        if ($irState.Rows.Count -ne 0 -or -not $script:reloadReport) { throw 'Empty unlinked list or reload failed.' }
        foreach ($irSearchKey in @('S', 'N')) {
            $script:reportSelections = @{ search = 'old term' }
            $script:reloadReport = $false
            $irState.Answers.Enqueue($irSearchKey)
            Wait-IntunerReport -ReturnMenu 'Main Menu' -AllowNextSearch
            if (-not $script:reloadReport -or $script:reportSelections.Count -ne 0 -or $irState.Prompts[-1] -notmatch 'Press S for a new search') { throw 'S and the legacy N shortcut must start a fresh search.' }
        }
        if ($functionBodies['Show-AboutIntuner'] -notmatch 'IsNullOrWhiteSpace\(\$script:intunerDescriptionLong\).*\$script:intunerDescription') { throw 'ABOUT must fall back to the configured description.' }
                $irReadme = Get-Content -LiteralPath (Join-Path $irProjectPath 'README.md') -Raw
                $irManifest = Import-PowerShellDataFile -Path (Join-Path $irSourcePath 'Intuner.psd1')
                $irManifestVersion = [version]$irManifest.ModuleVersion
                $irExpectedVersion = if ($irManifestVersion.Revision -ge 0) {
                    '{0}.{1}.{2:D8}-{3:D6}' -f $irManifestVersion.Major, $irManifestVersion.Minor, $irManifestVersion.Build, $irManifestVersion.Revision
                }
                else { $irManifestVersion.ToString() }
                $irVersionPattern = '(?m)^## VERSION\r?\n{0}\r?$' -f [regex]::Escape($irExpectedVersion)
                if ($irReadme -notmatch $irVersionPattern) { throw 'README version must match the displayed application version.' }
    }
}
catch { $failures.Add(('Interactive view core regression: {0}' -f $_.Exception.Message)) }

try {
    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        & {
            foreach ($name in @('Show-IntunerDesktopNotification', 'Close-IntunerDesktopNotifications')) {
                $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
                Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
            }
            Add-Type -AssemblyName System.Drawing -ErrorAction Stop
            if ($null -eq ('Intuner.Notifications.TrayNotification' -as [type])) {
                Add-Type -Path (Join-Path $irSourcePath 'Notifications\IntunerTrayNotification.cs') -ErrorAction Stop
            }
            $iconPath = Join-Path $irSourcePath 'Assets\intuner.ico'
            foreach ($size in @(16, 32, 48)) {
                $icon = [System.Drawing.Icon]::new($iconPath, $size, $size)
                try {
                    if ($icon.Width -ne $size -or $icon.Height -ne $size) { throw "The bundled notification icon must contain a ${size}px image." }
                }
                finally { $icon.Dispose() }
            }
            $invalidIconRejected = $false
            try { [void][Intuner.Notifications.TrayNotification]::new([IntPtr]::Zero, 'INTUNER') }
            catch { $invalidIconRejected = $_.Exception.GetBaseException() -is [ArgumentException] }
            if (-not $invalidIconRejected) { throw 'A notification must reject an invalid application icon.' }

            $names = @('irNotificationIcon', 'irNotificationAppIcon', 'irNotificationsEnabled', 'irCsvExportNotificationsEnabled', 'irServiceHealthNotificationsEnabled', 'intunerName')
            $saved = @{}
            foreach ($name in $names) { $saved[$name] = Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction SilentlyContinue }
            $fake = [pscustomobject]@{ Messages = [collections.generic.list[string]]::new(); Disposed = $false }
            $fake | Add-Member ScriptMethod Show { param($title, $message) if ($message -eq 'fail') { throw 'Expected notification failure' }; $this.Messages.Add("$title|$message") }
            $fake | Add-Member ScriptMethod Dispose { $this.Disposed = $true }
            try {
                $script:irNotificationIcon = $fake
                $script:irNotificationAppIcon = [System.Drawing.Icon]::new($iconPath)
                $script:irNotificationsEnabled = $true
                $script:irCsvExportNotificationsEnabled = $true
                $script:irServiceHealthNotificationsEnabled = $false
                $script:intunerName = 'INTUNER'
                if (-not (Show-IntunerDesktopNotification -Section CsvExport -Message 'report.csv') -or
                    (Show-IntunerDesktopNotification -Section ServiceHealth -Message 'issue') -or
                    ($fake.Messages -join ',') -ne 'INTUNER - CSV export|report.csv') {
                    throw 'Notification sections must use the existing icon and respect their preferences.'
                }
                $failed = $false
                try { [void](Show-IntunerDesktopNotification -Section CsvExport -Message 'fail') }
                catch { $failed = $_.Exception.GetBaseException().Message -eq 'Expected notification failure' }
                if (-not $failed) { throw 'Notification delivery errors must propagate.' }
                Close-IntunerDesktopNotifications
                if (-not $fake.Disposed -or $null -ne $script:irNotificationIcon -or $null -ne $script:irNotificationAppIcon) {
                    throw 'Notification cleanup must dispose both the tray and its icon.'
                }
            }
            finally {
                if ($null -ne $script:irNotificationAppIcon) { $script:irNotificationAppIcon.Dispose() }
                foreach ($name in $names) { Set-Variable -Name $name -Scope Script -Value $saved[$name] }
            }
        }
    }
}
catch { $failures.Add(('Desktop notification icon regression: {0}' -f $_.Exception.GetBaseException().Message)) }
