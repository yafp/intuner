try {
    $tokens = $null; $parseErrors = $null
    $restoreAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot '..\Restore-IntunerTerminalGui.ps1'), [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) { throw ('Restore script syntax error: {0}' -f $parseErrors[0].Message) }
    $servicePointManagerTypeName = [System.Net.ServicePointManager].FullName
    $protocolPropertyNames = @([System.Net.ServicePointManager].GetProperties() |
        Where-Object { $_.CanWrite -and $_.PropertyType.IsEnum } |
        Select-Object -ExpandProperty Name)
    $protocolOverride = $restoreAst.Find({
        param($node)
        $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
            $node.Left -is [System.Management.Automation.Language.MemberExpressionAst] -and
            $node.Left.Expression -is [System.Management.Automation.Language.TypeExpressionAst] -and
            $node.Left.Expression.TypeName.FullName -eq $servicePointManagerTypeName -and
            $node.Left.Member.Value -in $protocolPropertyNames
    }, $true)
    if ($null -ne $protocolOverride) { throw 'Terminal.Gui restoration must use the host TLS policy without changing or pinning protocols.' }
}
catch { $failures.Add(('Terminal.Gui restoration core regression: {0}' -f $_.Exception.Message)) }

try {
    Add-Type -AssemblyName Microsoft.CodeAnalysis.CSharp -ErrorAction Stop
    $bridgeFiles = @(Get-ChildItem -LiteralPath (Join-Path $irSourcePath 'TerminalGui') -Filter '*.cs' -File)
    if ($bridgeFiles.Count -lt 2) { throw 'The bridge must remain split into focused source files.' }
    foreach ($bridgeFile in $bridgeFiles) {
        $text = [IO.File]::ReadAllText($bridgeFile.FullName)
        if ([regex]::Split($text, '\r?\n').Count -gt 501) { throw "$($bridgeFile.Name) exceeds 500 lines." }
        $tree = [Microsoft.CodeAnalysis.CSharp.CSharpSyntaxTree]::ParseText($text)
        foreach ($node in $tree.GetRoot().DescendantNodes()) {
            if ($node -isnot [Microsoft.CodeAnalysis.CSharp.Syntax.BaseMethodDeclarationSyntax] -and
                $node -isnot [Microsoft.CodeAnalysis.CSharp.Syntax.LocalFunctionStatementSyntax]) { continue }
            $span = $node.GetLocation().GetLineSpan()
            $length = $span.EndLinePosition.Line - $span.StartLinePosition.Line + 1
            if ($length -gt 100) { throw ('{0}:{1} exceeds 100 lines.' -f $bridgeFile.Name, ($span.StartLinePosition.Line + 1)) }
        }
    }
}
catch { $failures.Add(('Terminal.Gui source size core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        if (-not ('IntunerRestartProbe' -as [type])) {
            Add-Type 'public sealed class IntunerRestartProbe { public static bool Fail; public IntunerRestartProbe() { if (Fail) throw new System.InvalidOperationException("test"); } }'
        }
        $definition = $functions | Where-Object Name -eq 'Invoke-IntunerTerminalGuiConsoleAction' | Select-Object -First 1
        Set-Item Function:\Invoke-IntunerTerminalGuiConsoleAction $definition.Body.GetScriptBlock()
        $oldActive = $script:irTerminalGuiActive; $oldSession = $script:irTerminalGuiSession; $oldType = $script:irTerminalGuiSessionType
        $session = [pscustomobject]@{ Disposed = $false }
        $session | Add-Member ScriptMethod Dispose { $this.Disposed = $true }
        try {
            $script:irTerminalGuiActive = $true; $script:irTerminalGuiSession = $session
            $script:irTerminalGuiSessionType = [IntunerRestartProbe]
            $result = Invoke-IntunerTerminalGuiConsoleAction -Action {
                if ($script:irTerminalGuiActive -or $null -ne $script:irTerminalGuiSession) { throw 'GUI still active' }
                'done'
            }
            if ($result -ne 'done' -or -not $session.Disposed -or -not $script:irTerminalGuiActive -or
                $script:irTerminalGuiSession -isnot [IntunerRestartProbe]) {
                throw 'Successful handover must restore the GUI and preserve the action result.'
            }
            $script:irTerminalGuiSession = $session
            $actionFailed = $false
            try { Invoke-IntunerTerminalGuiConsoleAction -Action { throw 'Console action failed.' } }
            catch { $actionFailed = $_.Exception.Message -eq 'Console action failed.' }
            if (-not $actionFailed -or -not $script:irTerminalGuiActive -or
                $script:irTerminalGuiSession -isnot [IntunerRestartProbe]) {
                throw 'A console action failure must be preserved while the GUI is restarted.'
            }
            $script:irTerminalGuiSession = $session
            [IntunerRestartProbe]::Fail = $true
            $message = ''; $fatal = $false
            try { Invoke-IntunerTerminalGuiConsoleAction -Action { if ($script:irTerminalGuiActive) { throw 'GUI still active' } } }
            catch { $message = $_.Exception.Message; $fatal = $_.Exception.GetBaseException().Data.Contains('IntunerTerminalGuiFailure') }
            if (-not $session.Disposed -or $script:irTerminalGuiActive -or $null -ne $script:irTerminalGuiSession -or
                -not $fatal -or $message -notmatch 'Terminal.Gui could not restart') {
                throw 'Failed restart must report one error and leave the GUI inactive with no session.'
            }
        }
        finally {
            [IntunerRestartProbe]::Fail = $false
            $script:irTerminalGuiActive = $oldActive; $script:irTerminalGuiSession = $oldSession; $script:irTerminalGuiSessionType = $oldType
        }
    }
}
catch { $failures.Add(('Terminal.Gui console handover core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        $root = Join-Path ([IO.Path]::GetTempPath()) ('intuner-restore-test-' + [guid]::NewGuid().ToString('N'))
        $testSource = Join-Path $root 'src'
        $testScripts = Join-Path $root 'tests'
        $payload = Join-Path $root 'payload'
        $archiveFixture = Join-Path $root 'fixture.nupkg'
        $manifest = Join-Path $testSource 'TerminalGui.Dependencies.psd1'
        $probe = @{ Downloads = 0 }
        try {
            [void][IO.Directory]::CreateDirectory($testSource)
            [void][IO.Directory]::CreateDirectory($testScripts)
            [void][IO.Directory]::CreateDirectory($payload)
            $fixtureAssembly = Join-Path $payload 'lib\net10.0\Fixture.dll'
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $fixtureAssembly))
            [IO.File]::WriteAllText($fixtureAssembly, 'fixture assembly')
            $assemblyHash = (Get-FileHash -LiteralPath $fixtureAssembly -Algorithm SHA256).Hash
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [IO.Compression.ZipFile]::CreateFromDirectory($payload, $archiveFixture)
            $hash = (Get-FileHash -LiteralPath $archiveFixture -Algorithm SHA256).Hash
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\Restore-IntunerTerminalGui.ps1') -Destination $testScripts
            $restore = Join-Path $testScripts 'Restore-IntunerTerminalGui.ps1'
            function Invoke-WebRequest {
                param($Uri, $OutFile, [switch]$UseBasicParsing, $ErrorAction)
                $probe.Downloads++
                Copy-Item -LiteralPath $archiveFixture -Destination $OutFile
            }
            $assemblyPath = 'lib\net10.0\Fixture.dll'
            $package = "@{ Id = 'Fixture'; Version = '1.0.0'; Sha256 = '$hash'; Assembly = '$assemblyPath'; AssemblySha256 = '$assemblyHash' }"
            $tampered = "@{ Id = 'Tampered'; Version = '1.0.0'; Sha256 = '$('0' * 64)'; Assembly = '$assemblyPath'; AssemblySha256 = '$assemblyHash' }"
            [IO.File]::WriteAllText($manifest, "@{ Packages = @($package, $tampered) }")
            $failure = ''
            try { & $restore | Out-Null } catch { $failure = $_.Exception.Message }
            $destination = Join-Path $testSource 'lib\TerminalGui'
            if ($failure -notmatch 'Package hash mismatch' -or
                -not (Test-Path -LiteralPath (Join-Path $destination 'fixture.1.0.0\.restored')) -or
                (Test-Path -LiteralPath (Join-Path $destination 'tampered.1.0.0')) -or
                @(Get-ChildItem -LiteralPath $destination -Filter 'tampered.1.0.0*').Count) {
                throw 'Restore must extract verified archives and reject and clean up mismatched downloads.'
            }
            [IO.File]::WriteAllText($manifest, "@{ Packages = @(@{ Id = 'Missing'; Version = '1.0.0'; Sha256 = 'invalid'; Assembly = '$assemblyPath'; AssemblySha256 = '$assemblyHash' }) }")
            $failure = ''; $downloads = $probe.Downloads
            try { & $restore | Out-Null } catch { $failure = $_.Exception.Message }
            if ($failure -notmatch 'Invalid package metadata' -or $probe.Downloads -ne $downloads) {
                throw 'Restore must reject missing hashes before downloading.'
            }
        }
        finally { if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force } }
    }
}
catch { $failures.Add(('Terminal.Gui package integrity core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('ConvertTo-IntunerTerminalGuiTable', 'Read-IntunerInput', 'Invoke-WithSpinner', 'Start-Intuner', 'Show-IntunerSettings', 'Get-IntunerThemePreference', 'Save-IntunerThemePreference')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
        }
        $rows = @(
            [pscustomobject]@{ Number = 1; Name = "PC`nOne"; Hidden = 'kept' }
            [pscustomobject]@{ Number = 2; Name = $null; Hidden = 'also kept' }
        )
        $table = ConvertTo-IntunerTerminalGuiTable -Rows $rows -Property @('Number', 'Name')
        if ($table.Rows.Count -ne 2 -or $table.Columns.Count -ne 2 -or $table.Rows[0].Name -ne 'PC One' -or
            $table.Rows[1].Name -ne '' -or $rows[0].Name -ne "PC`nOne" -or $rows[0].Hidden -ne 'kept') {
            throw 'Native tables must retain every supplied row/column without modifying source objects.'
        }
        $empty = ConvertTo-IntunerTerminalGuiTable -Rows @() -Property Name
        if ($empty.Rows.Count -ne 0 -or $empty.Columns.Count -ne 1) { throw 'Empty native tables must retain their columns.' }
        $events = [System.Collections.Generic.List[string]]::new()
        $script:irTerminalGuiSession = [pscustomobject]@{}
        $script:irTerminalGuiSession | Add-Member ScriptMethod Read { param($screen) $events.Add('Read:' + $screen); return 'C' }
        $script:irTerminalGuiSession | Add-Member ScriptMethod Busy { param($screen) $events.Add('Busy:' + $screen) }
        $script:irTerminalGuiSession | Add-Member ScriptMethod EndBusy { $events.Add('EndBusy') }
        function Write-IntunerPrompt { param($Prompt) }
        function Get-IntunerTerminalGuiScreen { param($Prompt, [switch]$SingleKey, $IdleTimeoutSeconds) return "$Prompt/$SingleKey" }
        $script:irTerminalGuiActive = $true
        try {
            if ((Read-IntunerInput -Prompt 'Native prompt' -SingleKey) -ne 'C') { throw 'Native action results must reach the existing workflow.' }
            $result = @(Invoke-WithSpinner -Action { 'one'; 'two' })
            if (($result -join ',') -ne 'one,two') { throw 'The native spinner must preserve action output.' }
            $failed = $false
            try { Invoke-WithSpinner -Action { throw 'Expected native load failure' } }
            catch { $failed = $_.Exception.Message -eq 'Expected native load failure' }
            if (-not $failed -or ($events -join '|') -ne 'Read:Native prompt/True|Busy:/False|EndBusy|Busy:/False|EndBusy') {
                throw 'Native activity must stop on success/failure, preserve errors, and bypass console rendering.'
            }
            $script:reportSelections = @{}
            if ((Read-IntunerInput -Prompt 'Enter search term: ' -CacheKey 'search.term') -ne 'C' -or
                $script:reportSelections['search.term'] -ne 'C' -or
                (Read-IntunerInput -Prompt 'Enter search term: ' -CacheKey 'search.term') -ne 'C' -or
                @($events | Where-Object { $_ -eq 'Read:Enter search term: /False' }).Count -ne 1) {
                throw 'Native text input must preserve cached report selections on reload.'
            }
            $script:reportSelections = $null
        }
        finally { $script:irTerminalGuiActive = $false; $script:irTerminalGuiSession = $null }

        function Show-IntunerHeader { param($View) $events.Add($View) }
        function Write-Host { param($Object, $ForegroundColor) $events.Add([string]$Object) }
        $menu = [System.Collections.Generic.List[string]]::new()
        $answers = [System.Collections.Generic.Queue[string]]::new()
        foreach ($answer in @('1', '2', 'T', '3', '4', '5', '6', 'A', 'H', 'S', '2', '3', '4', '5', '1', 'ESC', 'E')) { $answers.Enqueue($answer) }
        $script:irTheme = 'Transylvania'
        $script:irThemeOptions = @('Dracula', 'Gray-ish', 'Monokai', 'Old-School', 'Redmondish', 'Transylvania')
        $script:irThemePreferenceWarning = ''
        $originalThemePreferencePath = $script:irThemePreferencePath
        $themePreferenceRoot = Join-Path ([IO.Path]::GetTempPath()) ('intuner-theme-test-' + [guid]::NewGuid().ToString('N'))
        $script:irThemePreferencePath = Join-Path $themePreferenceRoot 'settings.json'
        $themeSelections = [collections.generic.list[string]]::new()
        $themePrompts = [collections.generic.list[string]]::new()
        $startupIdleTimeouts = [collections.generic.list[int]]::new()
        function Start-IntunerTerminalGui {
            $script:irTerminalGuiActive = $true
            $script:irTerminalGuiSession = [pscustomobject]@{}
            $script:irTerminalGuiSession | Add-Member ScriptMethod Dispose { $events.Add('Disposed') }
        }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Connect-IntunerGraph { return $true }
        function Set-IntunerTenantHeader { }
        function Write-IntunerMenuOption { param($Key, $Text, $Alert) $menu.Add("$Key|$Text") }
        function Write-IntunerMenuSpacer { $menu.Add('Spacer') }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey, $IdleTimeoutSeconds) if ($Prompt -like 'Select a theme*') { $themePrompts.Add($Prompt) }; if ($Prompt -eq 'Select an option: ') { $startupIdleTimeouts.Add([int]$IdleTimeoutSeconds) }; return $answers.Dequeue() }
        function Show-DeviceLookupMenu { $events.Add('Native lookup opened') }
        function Show-UserLookupMenu { $events.Add('User lookup opened') }
        function Show-ReportCategoriesMenu { $events.Add('Reports opened') }
        function Show-IntunerAuditMenu { $events.Add('Audit opened') }
        function Show-IntunerHygieneMenu { $events.Add('Hygiene opened') }
        function Show-AboutIntuner { $events.Add('About opened') }
        function Show-IntunerGlobalSearch { $events.Add('Search opened') }
        function Show-IntunerCatalogSettingsLookup { $events.Add('Catalog lookup opened') }
        function Show-IntuneServiceHealthReport { $events.Add('Health opened') }
        function Write-IntunerTable {
            param($Rows, $Property, $TabTitle)
            if ($TabTitle -eq 'Preferences') {
                if (($Rows.Preference -join '|') -ne 'Show operation timings|Show data freshness and progress') { throw 'Settings must expose timing and data-status preferences.' }
                return
            }
            if ($TabTitle -eq 'Notifications') {
                if (@($Rows | Where-Object Preference -eq 'App notifications').Count -ne 1 -or
                    @($Rows | Where-Object { $_.Preference -eq 'Update check' -and $_.Value -eq 'Unavailable' }).Count -ne 1) {
                    throw 'Settings must expose app-wide notifications and the unavailable update-check option.'
                }
                return
            }
            if ($TabTitle -ne 'Themes' -or ($Rows.Theme -join ',') -ne 'Dracula,Gray-ish,Monokai,Old-School,Redmondish,Transylvania') { throw 'Settings must show themes alphabetically.' }
            $themeSelections.Add(($Rows | Where-Object Active -eq 'Yes').Theme)
        }
        function Invoke-IntunerReport { param($Action) & $Action }
        function Exit-Intuner { }
        try {
            Start-Intuner
        }
        finally {
            if (Test-Path -LiteralPath $themePreferenceRoot) { Remove-Item -LiteralPath $themePreferenceRoot -Recurse -Force }
            $script:irThemePreferencePath = $originalThemePreferencePath
            $script:irThemePreferenceWarning = ''
        }
        if (($menu | Select-Object -First 4) -join '|' -ne '1|Search|2|Reports|3|Settings Catalog|4|Audit Log' -or @($menu | Where-Object { $_ -like 'T|*' }).Count -ne 0 -or
            $menu[-7] -ne 'Spacer' -or $menu[-6] -ne 'A|About' -or $menu[-5] -ne 'S|Settings' -or $menu[-4] -ne 'H|Intune Service Health' -or
            $menu[-3] -ne 'N|Intune News' -or
            $menu[-2] -ne 'Spacer' -or $menu[-1] -ne 'E|Exit' -or
            $script:irTerminalGuiActive -or $null -ne $script:irTerminalGuiSession -or $events[-1] -ne 'Disposed') {
            throw 'The main menu must show the requested groups and exit row, then release its native session.'
        }
        if (@($events | Where-Object { $_ -eq 'Native lookup opened' }).Count -ne 0 -or 'Invalid menu selection.' -notin $events) { throw 'Device Lookup must no longer be a standalone Main Menu option.' }
        if (($themeSelections -join ',') -ne 'Transylvania,Gray-ish,Monokai,Old-School,Redmondish,Dracula' -or $themePrompts.Count -ne 6 -or @($themePrompts | Where-Object { $_ -ne 'Select a theme or preference: ' }).Count) { throw 'Theme selection must apply, mark each chosen theme, and avoid a redundant return hint.' }
        & {
            function Save-IntunerThemePreference { param($Theme) }
            $script:irShowDataStatus = $false
            $answers.Enqueue('12'); $answers.Enqueue('ESC')
            Show-IntunerSettings
            if (-not $script:irShowDataStatus) { throw 'Selecting the data-status preference must enable it.' }
            $answers.Enqueue('12'); $answers.Enqueue('ESC')
            Show-IntunerSettings
            if ($script:irShowDataStatus) { throw 'Selecting the data-status preference again must disable it.' }
        }
        foreach ($event in @('Catalog lookup opened', 'Reports opened', 'Audit opened', 'About opened', 'Search opened', 'Health opened')) {
            if (@($events | Where-Object { $_ -eq $event }).Count -ne 1) { throw ('Native main menu did not invoke {0} exactly once.' -f $event) }
        }
        function Connect-IntunerGraph { throw 'Expected startup failure' }
        function Show-IntunerUnexpectedError { param($ErrorRecord, $Operation) $events.Add("Recovered:$Operation") }
        $answers.Enqueue('1'); $answers.Enqueue('E')
        Start-Intuner
        if ('Recovered:MainMenu' -notin $events -or $script:irTerminalGuiActive -or $null -ne $script:irTerminalGuiSession -or $events[-1] -ne 'Disposed') {
            throw 'Unexpected action failures must return to the menu and release the session on exit.'
        }
        $menu.Clear(); $events.Clear()
        function Connect-IntunerGraph { throw 'Non-Graph views must not connect to Graph.' }
        $answers.Enqueue('A'); $answers.Enqueue('E')
        Start-Intuner
        if (@($events | Where-Object { $_ -eq 'About opened' }).Count -ne 1 -or $script:irTerminalGuiActive -or $null -ne $script:irTerminalGuiSession) {
            throw 'About must remain available without initializing a Graph connection.'
        }
        $menu.Clear(); $events.Clear(); $startupIdleTimeouts.Clear(); $script:delayedConnectCalls = 0
        function Connect-IntunerGraph { $script:delayedConnectCalls++; $script:irGraphConnectionAttempted = $true; return $true }
        function Set-IntunerTenantHeader { $events.Add('Tenant header refreshed') }
        $answers.Enqueue('IDLE'); $answers.Enqueue('E')
        Start-Intuner
        if ($script:delayedConnectCalls -ne 1 -or @($menu | Where-Object { $_ -eq '1|Search' }).Count -ne 2 -or
            $startupIdleTimeouts.Count -ne 2 -or $startupIdleTimeouts[0] -lt 1 -or $startupIdleTimeouts[0] -gt 3 -or
            $startupIdleTimeouts[1] -ne 30 -or @($events | Where-Object { $_ -eq 'Tenant header refreshed' }).Count -ne 1) {
            throw 'Graph must connect after the initial three-second Main Menu idle period, then refresh the tenant header.'
        }
        $menu.Clear(); $events.Clear(); $script:cancelConnectCalls = 0
        function Connect-IntunerGraph { $script:cancelConnectCalls++; return $false }
        function Set-IntunerTenantHeader { }
        $answers.Enqueue('1'); $answers.Enqueue('E')
        Start-Intuner
        if ($script:cancelConnectCalls -ne 1 -or @($menu | Where-Object { $_ -eq '1|Search' }).Count -ne 2 -or
            'Search opened' -in $events -or $script:irTerminalGuiActive -or $null -ne $script:irTerminalGuiSession) {
            throw 'Declining first-use Graph sign-in must return to the Main Menu without opening the feature or closing INTUNER.'
        }
        $menu.Clear(); $events.Clear()
        function Connect-IntunerGraph { return $true }
        function Show-ReportCategoriesMenu {
            if ($script:irMenuSelections['reports.categories'] -eq '2') {
                if ($script:irMenuSelections['reports.2'] -ne '3') { throw 'Report navigation route was not passed to its existing menu.' }
                $events.Add('Routed to hardware models')
                return
            }
            try { throw [Intuner.NavigationException]::new('2/2/3') }
            finally { $events.Add('Lookup cleanup') }
        }
        $answers.Enqueue('2'); $answers.Enqueue('E')
        Start-Intuner
        if ('Lookup cleanup' -notin $events -or 'Routed to hardware models' -notin $events -or $events[-1] -ne 'Disposed') {
            throw 'Menu navigation must unwind the current workflow and route through normal report navigation.'
        }
        $menu.Clear(); $events.Clear()
        function Show-ReportCategoriesMenu {
            if ($script:irMenuSelections['reports.categories'] -eq '5') {
                $events.Add('Routed to hygiene')
                return
            }
            try { throw [Intuner.NavigationException]::new('2/5') }
            finally { $events.Add('Lookup cleanup') }
        }
        $answers.Enqueue('2'); $answers.Enqueue('E')
        Start-Intuner
        if ('Lookup cleanup' -notin $events -or 'Routed to hygiene' -notin $events -or $events[-1] -ne 'Disposed') {
            throw 'Hygiene navigation must unwind the workflow and route through report categories.'
        }
        $menu.Clear(); $events.Clear()
        function Show-ReportCategoriesMenu {
            if ($script:irMenuSelections['reports.categories'] -eq '5') {
                if ($script:irMenuSelections['reports.5'] -ne '10') { throw 'Hygiene check navigation must select the category and check.' }
                $events.Add('Routed to hygiene check')
                return
            }
            throw [Intuner.NavigationException]::new('2/5/10')
        }
        $answers.Enqueue('2'); $answers.Enqueue('E')
        Start-Intuner
        if ('Routed to hygiene check' -notin $events -or $events[-1] -ne 'Disposed') {
            throw 'Hygiene check navigation must unwind to the existing scanner workflow.'
        }
        $menu.Clear(); $events.Clear()
        function Show-ReportCategoriesMenu {
            try { throw [Intuner.NavigationException]::new('MAIN') }
            finally { $events.Add('Lookup cleanup') }
        }
        $answers.Enqueue('2'); $answers.Enqueue('E')
        Start-Intuner
        if ('Lookup cleanup' -notin $events -or @($events | Where-Object { $_ -eq 'Main Menu' }).Count -ne 2 -or
            'Invalid menu selection.' -in $events -or $events[-1] -ne 'Disposed') {
            throw 'Main Menu navigation must unwind the current workflow and redisplay the Main Menu.'
        }
        $definition = $functions | Where-Object Name -eq 'Read-IntunerInput' | Select-Object -First 1
        Set-Item -LiteralPath 'Function:\Read-IntunerInput' -Value $definition.Body.GetScriptBlock()
        $script:irTerminalGuiActive = $true
        $script:reportSelections = $null
        $script:irUiView = 'Devices'
        $script:irMenuSelections = @{}
        $script:irTerminalGuiSession = [pscustomobject]@{}
        $script:irTerminalGuiSession | Add-Member ScriptMethod Read { param($screen) return ([string][char]1 + 'NAV:2/2/3') }
        $interrupted = $false
        $route = ''
        try {
            try { [void](Read-IntunerInput -Prompt 'Search: '); throw 'Navigation did not interrupt input.' }
            finally { $interrupted = $true }
        }
        catch [Intuner.NavigationException] { $route = $_.Exception.Route }
        if (-not $interrupted -or $route -ne '2/2/3') { throw 'Navigation must carry its route and run cleanup without requiring a caller loop.' }
        $definition = $functions | Where-Object Name -eq 'Invoke-IntunerReport' | Select-Object -First 1
        Set-Item -LiteralPath 'Function:\Invoke-IntunerReport' -Value $definition.Body.GetScriptBlock()
        $script:reportSelections = @{ Original = 'retained' }
        $route = ''
        try { Invoke-IntunerReport -Action { throw [Intuner.NavigationException]::new('MAIN') } }
        catch [Intuner.NavigationException] { $route = $_.Exception.Route }
        if ($route -ne 'MAIN' -or $script:reportSelections.Original -ne 'retained') {
            throw 'Report boundaries must propagate navigation and restore previous selections.'
        }
        $script:reportSelections = $null
        $script:irMenuSelections = @{ 'reports.categories' = '2'; 'reports.2' = '3' }
        $script:irUiView = 'Reports -> Report Categories'
        if ((Read-IntunerInput -Prompt 'Select a category: ' -SingleKey -ViewId 'reports.categories') -ne '2') { throw 'Report category route must select the existing menu choice.' }
        $script:irUiView = 'Reports -> Devices'
        if ((Read-IntunerInput -Prompt 'Select an option: ' -SingleKey -ViewId 'reports.2') -ne '3' -or $script:irMenuSelections.Count -ne 0) { throw 'Report route must select the existing report once.' }
        foreach ($name in @('Show-ReportCategoriesMenu', 'Show-DeviceReportsMenu')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
        }
        function Show-IntunerHeader { param($View) $script:irUiView = $View }
        function Invoke-IntunerReport { param($Action) & $Action }
        function Show-HardwareModelsReport { $events.Add('Hardware report invoked') }
        $script:irTerminalGuiSession = [pscustomobject]@{}
        $script:irTerminalGuiSession | Add-Member ScriptMethod Read { param($screen) return 'ESC' }
        $script:irMenuSelections = @{ 'reports.categories' = '2'; 'reports.2' = '3' }
        Show-ReportCategoriesMenu
        if ('Hardware report invoked' -notin $events -or $script:irMenuSelections.Count -ne 0) {
            throw 'A report menu route must invoke the existing report workflow and preserve normal return navigation.'
        }
        $events.Clear()
        $script:irMenuSelections = @{ 'reports.categories' = '5' }
        Show-ReportCategoriesMenu
        if ('Hygiene opened' -notin $events -or $script:irMenuSelections.Count -ne 0) {
            throw 'The Hygiene Scanner category must open its existing menu.'
        }
        $definition = $functions | Where-Object Name -eq 'Show-IntunerHygieneMenu' | Select-Object -First 1
        Set-Item -LiteralPath 'Function:\Show-IntunerHygieneMenu' -Value $definition.Body.GetScriptBlock()
        function Get-IntunerHygieneChecks { 1..16 | ForEach-Object { @{ Id = $_; Section = 'Checks'; Name = "Check $_" } } }
        function Write-IntunerBold { param($Text, $ForegroundColor) }
        function Show-IntunerHygieneScan { param($Checks) $events.Add("Hygiene check $($Checks[0].Id)") }
        foreach ($id in @(1, 10, 16)) {
            $events.Clear()
            $script:irMenuSelections = @{ 'reports.categories' = '5'; 'reports.5' = [string]$id }
            Show-ReportCategoriesMenu
            if ("Hygiene check $id" -notin $events -or $script:irMenuSelections.Count -ne 0) {
                throw "Hygiene submenu route must invoke check $id through the existing scanner."
            }
        }
        $script:irTerminalGuiActive = $false
        $script:irTerminalGuiSession = $null
        $script:irMenuSelections = $null
    }
}
catch { $failures.Add(('Terminal.Gui adapter core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Connect-IntunerGraph', 'Connect-IntunerGraphSession', 'Update-IntunerGraphScopes')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
        }
        $state = @{ Context = $null; Suspensions = 0; Fail = $false; Loaded = $false; Messages = [System.Collections.Generic.List[string]]::new() }
        function Get-Module { param($Name) if ($Name -eq 'Microsoft.Graph.Authentication' -and $state.Loaded) { return [pscustomobject]@{ Name = $Name } } }
        function Import-Module { param($Name, $ErrorAction) $state.Loaded = $true }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-MgContext { param($ErrorAction) return $state.Context }
        function Connect-MgGraph {
            param($Scopes, $ContextScope, $ErrorAction)
            if ($state.Fail) { throw 'Mock authentication failure' }
            $state.Context = [pscustomobject]@{ AuthType = 'Delegated'; Scopes = @('User.Read.All') }
        }
        function Invoke-IntunerTerminalGuiConsoleAction { param($Action) $state.Suspensions++; & $Action }
        function Show-IntunerHeader { param($View) }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) return 'Y' }
        function Write-Host { param($Object, $ForegroundColor) $state.Messages.Add([string]$Object) }
        $previousActive = $script:irTerminalGuiActive
        try {
            $script:irTerminalGuiActive = $true
            if (-not (Connect-IntunerGraph) -or $state.Suspensions -ne 1) { throw 'Startup authentication must release native terminal ownership.' }
            if (-not (Update-IntunerGraphScopes -Scopes @('User.Read.All')) -or $state.Suspensions -ne 2) { throw 'Scope reconnect must release native terminal ownership.' }
            $state.Fail = $true
            if ((Update-IntunerGraphScopes -Scopes @('User.Read.All')) -or $state.Suspensions -ne 3 -or
                ($state.Messages -join ' ') -notmatch 'Mock authentication failure') { throw 'Authentication failure must remain visible after terminal handoff.' }
            function Invoke-IntunerTerminalGuiConsoleAction {
                param($Action)
                $error = [InvalidOperationException]::new('Terminal.Gui could not restart.')
                $error.Data['IntunerTerminalGuiFailure'] = $true
                throw $error
            }
            $state.Fail = $false; $state.Messages.Clear(); $fatal = $false
            try { [void](Update-IntunerGraphScopes -Scopes @('User.Read.All')) }
            catch { $fatal = $_.Exception.GetBaseException().Data.Contains('IntunerTerminalGuiFailure') }
            if (-not $fatal -or ($state.Messages -join ' ') -match 'Could not reconnect') {
                throw 'A GUI restart failure must escape Graph error handling without a duplicate reconnect error.'
            }
        }
        finally { $script:irTerminalGuiActive = $previousActive }
    }
}
catch { $failures.Add(('Terminal.Gui authentication handoff regression: {0}' -f $_.Exception.Message)) }

if ($TerminalGuiSmokeTest) {
    $irNativeModule = $null
    try {
        $irNativeModule = Import-Module -Name (Join-Path $irSourcePath 'Intuner.psd1') -Force -PassThru -ErrorAction Stop
        & $irNativeModule {
            Initialize-IntunerTerminalGui
            $originalBridge = $script:irTerminalGuiSessionType
            Initialize-IntunerTerminalGui
            if (-not [object]::ReferenceEquals($originalBridge, $script:irTerminalGuiSessionType)) {
                throw 'Repeated initialization must reuse the isolated bridge for identical source and pinned dependencies.'
            }
            $grid = $script:irTerminalGuiGridType::new()
            $grid.Data = [System.Data.DataTable]::new()
            $loadContext = [Runtime.Loader.AssemblyLoadContext]::GetLoadContext($script:irTerminalGuiSessionType.Assembly)
            if ([object]::ReferenceEquals($loadContext, [Runtime.Loader.AssemblyLoadContext]::Default) -or
                $null -eq $script:irTerminalGuiScreenType -or $null -eq $grid.Data) {
                throw 'Production Terminal.Gui bridge failed its isolated-load smoke check.'
            }
            $sourceDirectory = Join-Path $script:irTerminalGuiSourcePath 'TerminalGui'
            $sourceCopy = Join-Path ([IO.Path]::GetTempPath()) ('intuner-bridge-sources-' + [guid]::NewGuid().ToString('N'))
            try {
                [void][IO.Directory]::CreateDirectory($sourceCopy)
                Get-ChildItem -LiteralPath $sourceDirectory -Filter '*.cs' -File | Copy-Item -Destination $sourceCopy
                $configuration = Import-PowerShellDataFile -LiteralPath (Join-Path $script:irTerminalGuiSourcePath 'TerminalGui.Dependencies.psd1')
                $runtime = 'win-' + [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture.ToString().ToLowerInvariant()
                $onig = @($configuration.Packages | Where-Object Id -eq 'Onigwrap')[0]
                $nativePath = Join-Path (Join-Path (Join-Path $script:irTerminalGuiSourcePath 'lib\TerminalGui') ('onigwrap.' + $onig.Version)) $configuration.Native[$runtime]
                $copiedBridge = Join-Path $sourceCopy 'IntunerTerminalGui.cs'
                $first = Get-IntunerTerminalGuiBridge26 -BridgePath $copiedBridge -Packages $configuration.Packages -NativePath $nativePath -NativeSha256 $configuration.NativeSha256[$runtime]
                Add-Content -LiteralPath (Join-Path $sourceCopy 'Session.Layout.cs') -Value ''
                $changed = Get-IntunerTerminalGuiBridge26 -BridgePath $copiedBridge -Packages $configuration.Packages -NativePath $nativePath -NativeSha256 $configuration.NativeSha256[$runtime]
                if ($first.Identity -ne $script:irTerminalGuiBridgeIdentity -or $changed.Identity -eq $first.Identity) {
                    throw 'Every bridge source file must contribute to the cached assembly identity.'
                }
            }
            finally { if (Test-Path -LiteralPath $sourceCopy) { Remove-Item -LiteralPath $sourceCopy -Recurse -Force } }
        }
        $testRoot = Join-Path $PSScriptRoot 'terminal-gui-v2'
        $tests = @('Compile-Bridge26.ps1', 'Test-Init26.ps1', 'Test-Interop26.ps1', 'Test-Session26.ps1',
            'Test-Details26.ps1', 'Test-Keyboard26.ps1', 'Test-Lifecycle26.ps1', 'Test-Palette26.ps1', 'Test-Native26.ps1')
        $pwsh = (Get-Process -Id $PID -ErrorAction Stop).Path
        foreach ($name in $tests) {
            $testPath = Join-Path $testRoot $name
            if (-not (Test-Path -LiteralPath $testPath -PathType Leaf)) { throw "Terminal.Gui smoke test is missing: $testPath" }
            $output = @(& $pwsh -NoLogo -NoProfile -NonInteractive -File $testPath 2>&1)
            if ($LASTEXITCODE -ne 0) { throw ("{0} failed:`n{1}" -f $name, ($output -join [Environment]::NewLine)) }
            $output | ForEach-Object { Write-Output ([string]$_) }
        }
        Write-Output 'Terminal.Gui 2.6.0 production loading and focused UI smoke checks passed.'
    }
    catch { $failures.Add(('Terminal.Gui native smoke regression: {0}' -f $_.Exception.GetBaseException().ToString())) }
    finally { if ($null -ne $irNativeModule) { Remove-Module -ModuleInfo $irNativeModule -Force } }
}