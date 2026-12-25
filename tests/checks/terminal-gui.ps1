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
			[IO.File]::WriteAllText((Join-Path $payload 'fixture.txt'), 'fixture')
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
			[IO.File]::WriteAllText($manifest, "@{ Packages = @(@{ Id = 'Fixture'; Version = '1.0'; Sha256 = '$hash' }, @{ Id = 'Tampered'; Version = '1.0'; Sha256 = '$('0' * 64)' }) }")
			$failure = ''
			try { & $restore | Out-Null } catch { $failure = $_.Exception.Message }
			$destination = Join-Path $testSource 'lib\TerminalGui'
			if ($failure -notmatch 'SHA-256 mismatch' -or
				-not (Test-Path -LiteralPath (Join-Path $destination 'fixture.1.0\.restored')) -or
				(Test-Path -LiteralPath (Join-Path $destination 'tampered.1.0')) -or
				@(Get-ChildItem -LiteralPath $destination -Filter 'tampered.1.0*').Count) {
				throw 'Restore must extract verified archives and reject and clean up mismatched downloads.'
			}
			[IO.File]::WriteAllText($manifest, "@{ Packages = @(@{ Id = 'Missing'; Version = '1.0' }) }")
			$failure = ''; $downloads = $probe.Downloads
			try { & $restore | Out-Null } catch { $failure = $_.Exception.Message }
			if ($failure -notmatch 'Missing or invalid SHA-256' -or $probe.Downloads -ne $downloads) {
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
			if ((Read-IntunerInput -Prompt 'Enter search term: ') -ne 'C' -or
				$script:reportSelections['Enter search term: '] -ne 'C' -or
				(Read-IntunerInput -Prompt 'Enter search term: ') -ne 'C' -or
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
		function Import-IntunerFeatureModules { param($Group) }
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
		$answers.Enqueue('1')
		$failed = $false
		try { Start-Intuner } catch { $failed = $_.Exception.Message -eq 'Expected startup failure' }
		if (-not $failed -or $script:irTerminalGuiActive -or $null -ne $script:irTerminalGuiSession -or $events[-1] -ne 'Disposed') {
			throw 'Native startup failures must propagate and release the session.'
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
			if ($script:irMenuSelections['Reports -> Report Categories'] -eq '2') {
				if ($script:irMenuSelections['Reports -> Devices'] -ne '3') { throw 'Report navigation route was not passed to its existing menu.' }
				$events.Add('Routed to hardware models')
				return
			}
			try { $script:irMenuNavigation = '2/2/3'; break intunerWorkflow }
			finally { $events.Add('Lookup cleanup') }
		}
		$answers.Enqueue('2'); $answers.Enqueue('E')
		Start-Intuner
		if ('Lookup cleanup' -notin $events -or 'Routed to hardware models' -notin $events -or $events[-1] -ne 'Disposed') {
			throw 'Menu navigation must unwind the current workflow and route through normal report navigation.'
		}
		$menu.Clear(); $events.Clear()
		function Show-ReportCategoriesMenu {
			if ($script:irMenuSelections['Reports -> Report Categories'] -eq '5') {
				$events.Add('Routed to hygiene')
				return
			}
			try { $script:irMenuNavigation = '2/5'; break intunerWorkflow }
			finally { $events.Add('Lookup cleanup') }
		}
		$answers.Enqueue('2'); $answers.Enqueue('E')
		Start-Intuner
		if ('Lookup cleanup' -notin $events -or 'Routed to hygiene' -notin $events -or $events[-1] -ne 'Disposed') {
			throw 'Hygiene navigation must unwind the workflow and route through report categories.'
		}
		$menu.Clear(); $events.Clear()
		function Show-ReportCategoriesMenu {
			if ($script:irMenuSelections['Reports -> Report Categories'] -eq '5') {
				if ($script:irMenuSelections['Reports -> Hygiene Scanner'] -ne '10') { throw 'Hygiene check navigation must select the category and check.' }
				$events.Add('Routed to hygiene check')
				return
			}
			$script:irMenuNavigation = '2/5/10'
			break intunerWorkflow
		}
		$answers.Enqueue('2'); $answers.Enqueue('E')
		Start-Intuner
		if ('Routed to hygiene check' -notin $events -or $events[-1] -ne 'Disposed') {
			throw 'Hygiene check navigation must unwind to the existing scanner workflow.'
		}
		$menu.Clear(); $events.Clear()
		function Show-ReportCategoriesMenu {
			try { $script:irMenuNavigation = 'MAIN'; break intunerWorkflow }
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
		:captureNavigation while ($true) {
			:intunerWorkflow while ($true) {
				try { [void](Read-IntunerInput -Prompt 'Search: '); throw 'Navigation did not interrupt input.' }
				catch { throw 'Navigation must not be handled as a workflow error.' }
				finally { $interrupted = $true }
			}
			break captureNavigation
		}
		if (-not $interrupted -or $script:irMenuNavigation -ne '2/2/3') { throw 'Navigation must run workflow cleanup without being caught as an error.' }
		$script:irMenuSelections = @{ 'Reports -> Report Categories' = '2'; 'Reports -> Devices' = '3' }
		$script:irUiView = 'Reports -> Report Categories'
		if ((Read-IntunerInput -Prompt 'Select a category: ' -SingleKey) -ne '2') { throw 'Report category route must select the existing menu choice.' }
		$script:irUiView = 'Reports -> Devices'
		if ((Read-IntunerInput -Prompt 'Select an option: ' -SingleKey) -ne '3' -or $script:irMenuSelections.Count -ne 0) { throw 'Report route must select the existing report once.' }
		foreach ($name in @('Show-ReportCategoriesMenu', 'Show-DeviceReportsMenu')) {
			$definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
			Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
		}
		function Show-IntunerHeader { param($View) $script:irUiView = $View }
		function Invoke-IntunerReport { param($Action) & $Action }
		function Show-HardwareModelsReport { $events.Add('Hardware report invoked') }
		$script:irTerminalGuiSession = [pscustomobject]@{}
		$script:irTerminalGuiSession | Add-Member ScriptMethod Read { param($screen) return 'ESC' }
		$script:irMenuSelections = @{ 'Reports -> Report Categories' = '2'; 'Reports -> Devices' = '3' }
		Show-ReportCategoriesMenu
		if ('Hardware report invoked' -notin $events -or $script:irMenuSelections.Count -ne 0) {
			throw 'A report menu route must invoke the existing report workflow and preserve normal return navigation.'
		}
		$events.Clear()
		function Import-IntunerFeatureModules { param($Group) $events.Add("Imported $Group") }
		$script:irMenuSelections = @{ 'Reports -> Report Categories' = '5' }
		Show-ReportCategoriesMenu
		if ('Imported Hygiene' -notin $events -or 'Hygiene opened' -notin $events -or $script:irMenuSelections.Count -ne 0) {
			throw 'The Hygiene Scanner category must load its feature and open its existing menu.'
		}
		$definition = $functions | Where-Object Name -eq 'Show-IntunerHygieneMenu' | Select-Object -First 1
		Set-Item -LiteralPath 'Function:\Show-IntunerHygieneMenu' -Value $definition.Body.GetScriptBlock()
		function Get-IntunerHygieneChecks { 1..16 | ForEach-Object { @{ Id = $_; Section = 'Checks'; Name = "Check $_" } } }
		function Write-IntunerBold { param($Text, $ForegroundColor) }
		function Show-IntunerHygieneScan { param($Checks) $events.Add("Hygiene check $($Checks[0].Id)") }
		foreach ($id in @(1, 10, 16)) {
			$events.Clear()
			$script:irMenuSelections = @{ 'Reports -> Report Categories' = '5'; 'Reports -> Hygiene Scanner' = [string]$id }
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
		foreach ($name in @('Connect-IntunerGraph', 'Update-IntunerGraphScopes')) {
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
			$script:irTheme = 'Dracula'
			$originalThemePreferencePath = $script:irThemePreferencePath
			$originalThemePreferenceWarning = $script:irThemePreferenceWarning
			$themePreferenceRoot = Join-Path ([IO.Path]::GetTempPath()) ('intuner-theme-test-' + [guid]::NewGuid().ToString('N'))
			try {
				$script:irThemePreferencePath = Join-Path $themePreferenceRoot 'settings.json'
				$script:irThemePreferenceWarning = ''
				$script:irShowTimings = $false
				if ((Get-IntunerThemePreference) -ne 'Dracula' -or $script:irThemePreferenceWarning) {
					throw 'A user without a saved theme must receive Dracula as the default.'
				}
				Save-IntunerThemePreference -Theme 'Old-School'
				if ((Get-IntunerThemePreference) -ne 'Old-School') { throw 'A selected theme must persist and restore.' }
				if (Get-IntunerTimingPreference) { throw 'Operation timings must be off by default.' }
				if (Get-IntunerDataStatusPreference) { throw 'Data freshness and progress must be off by default.' }
				$script:irShowTimings = $true
				$script:irShowDataStatus = $true
				Save-IntunerThemePreference -Theme 'Old-School'
				if (-not (Get-IntunerTimingPreference)) { throw 'The operation-timing preference must persist and restore.' }
				if (-not (Get-IntunerDataStatusPreference)) { throw 'The data-status preference must persist and restore.' }
				Save-IntunerThemePreference -Theme 'Dracula'
				if ((Get-IntunerThemePreference) -ne 'Dracula') { throw 'Changing the saved theme must replace the prior preference.' }
				if (-not (Get-IntunerTimingPreference)) { throw 'Changing themes must retain the timing preference.' }
				if (-not (Get-IntunerDataStatusPreference)) { throw 'Changing themes must retain the data-status preference.' }
				$script:irShowTimings = $false
				$script:irShowDataStatus = $false
				foreach ($theme in @('Monokai', 'Redmondish')) {
					Save-IntunerThemePreference -Theme $theme
					if ((Get-IntunerThemePreference) -ne $theme) { throw ('The {0} theme must persist and restore.' -f $theme) }
				}
				[IO.File]::WriteAllText($script:irThemePreferencePath, '{"Theme":"Catppuccin"}')
				if ((Get-IntunerThemePreference) -ne 'Redmondish' -or $script:irThemePreferenceWarning) {
					throw 'The replaced Catppuccin preference must migrate to Redmondish without a warning.'
				}
				[IO.File]::WriteAllText($script:irThemePreferencePath, '{"Theme":"Transylvania (Default)"}')
				if ((Get-IntunerThemePreference) -ne 'Transylvania' -or $script:irThemePreferenceWarning) {
					throw 'A saved Transylvania selection must survive its display-name update.'
				}
				[IO.File]::WriteAllText($script:irThemePreferencePath, '{"Theme":"Solarized Light"}')
				if ((Get-IntunerThemePreference) -ne 'Dracula' -or $script:irThemePreferenceWarning) {
					throw 'The replaced Solarized Light preference must migrate to Dracula without a warning.'
				}
				[IO.File]::WriteAllText($script:irThemePreferencePath, '{"Theme":"Missing theme"}')
				if ((Get-IntunerThemePreference) -ne 'Dracula' -or -not $script:irThemePreferenceWarning) {
					throw 'An unavailable saved theme must use the default and report a warning.'
				}
				$script:irThemePreferenceWarning = ''
				[IO.File]::WriteAllText($script:irThemePreferencePath, '{"ShowDataStatus":"yes"}')
				if ((Get-IntunerDataStatusPreference) -or $script:irThemePreferenceWarning -notmatch 'ShowDataStatus') {
					throw 'An invalid data-status preference must remain disabled and report a warning.'
				}
				[IO.File]::WriteAllText($script:irThemePreferencePath, '{invalid')
				if ((Get-IntunerThemePreference) -ne 'Dracula' -or -not $script:irThemePreferenceWarning) {
					throw 'Malformed saved settings must use the default and report a warning.'
				}
			}
			finally {
				if (Test-Path -LiteralPath $themePreferenceRoot) { Remove-Item -LiteralPath $themePreferenceRoot -Recurse -Force }
				$script:irThemePreferencePath = $originalThemePreferencePath
				$script:irThemePreferenceWarning = $originalThemePreferenceWarning
			}
			if ((Get-Command Show-DeviceLookupMenu -ErrorAction SilentlyContinue) -or
				(Get-Command Show-ReportCategoriesMenu -ErrorAction SilentlyContinue)) {
				throw 'Feature modules must remain unloaded when the root module is imported.'
			}
			Import-IntunerFeatureModules -Group ServiceHealth
			if (-not (Get-Command Get-IntunerServiceHealthColor -ErrorAction SilentlyContinue) -or
				(Get-Command Get-IntunerGlobalSearch -ErrorAction SilentlyContinue)) {
				throw 'The service-health group must load without activating unrelated feature modules.'
			}
			Import-IntunerFeatureModules -Group Shared
			if (-not (Get-Command Show-DeviceLookupMenu -ErrorAction SilentlyContinue) -or
				-not (Get-Command Show-ReportCategoriesMenu -ErrorAction SilentlyContinue) -or
				-not $script:irDeviceLookupSelect -or
				(Get-Command Show-UserLookupMenu -ErrorAction SilentlyContinue) -or
				(Get-Command Show-IntunerAuditMenu -ErrorAction SilentlyContinue)) {
				throw 'The shared feature group must load its dependencies without loading unrelated features.'
			}
			Import-IntunerFeatureModules -Group @('UserLookup', 'Audit', 'Hygiene', 'AppUpdates')
			Initialize-IntunerTerminalGui
			$originalBridge = $script:irTerminalGuiSessionType
			$originalSourcePath = $script:irTerminalGuiSourcePath
			$tempBridgeRoot = Join-Path ([IO.Path]::GetTempPath()) ('intuner-bridge-test-' + [guid]::NewGuid().ToString('N'))
			try {
				[void](New-Item -ItemType Directory -Path (Join-Path $tempBridgeRoot 'TerminalGui') -Force)
				[void](New-Item -ItemType Directory -Path (Join-Path $tempBridgeRoot 'lib') -Force)
				Copy-Item -LiteralPath (Join-Path $originalSourcePath 'TerminalGui\IntunerTerminalGui.cs') -Destination (Join-Path $tempBridgeRoot 'TerminalGui')
				Copy-Item -LiteralPath (Join-Path $originalSourcePath 'TerminalGui.Dependencies.psd1') -Destination $tempBridgeRoot
				Copy-Item -LiteralPath (Join-Path $originalSourcePath 'lib\TerminalGui') -Destination (Join-Path $tempBridgeRoot 'lib') -Recurse
				$script:irTerminalGuiSourcePath = $tempBridgeRoot
				Initialize-IntunerTerminalGui
				if ($script:irTerminalGuiSessionType -ne $originalBridge) { throw 'Identical bridge source must reuse its loaded version.' }
				Add-Content -LiteralPath (Join-Path $tempBridgeRoot 'TerminalGui\IntunerTerminalGui.cs') -Value "`n// Reload test"
				Initialize-IntunerTerminalGui
				if ($script:irTerminalGuiSessionType -eq $originalBridge) { throw 'A changed bridge must load a distinct version in the same process.' }
				$updatedBridge = $script:irTerminalGuiSessionType
				Show-IntunerHeader -View 'Bridge reload test'
				Write-Host 'Updated bridge'
				$updatedScreen = Get-IntunerTerminalGuiScreen
				if ($updatedScreen.GetType().Assembly -ne $updatedBridge.Assembly -or $updatedScreen.Text -ne 'Updated bridge') {
					throw 'The reloaded bridge must create compatible screen models.'
				}
				Initialize-IntunerTerminalGui
				if ($script:irTerminalGuiSessionType -ne $updatedBridge) { throw 'An unchanged bridge must reuse its loaded version.' }
			}
			finally {
				$script:irTerminalGuiSourcePath = $originalSourcePath
				if (Test-Path -LiteralPath $tempBridgeRoot) { Remove-Item -LiteralPath $tempBridgeRoot -Recurse -Force }
			}
			Initialize-IntunerTerminalGui
			if ($script:irTerminalGuiSessionType -ne $originalBridge) { throw 'Returning to an already loaded bridge version must reuse it.' }
			$script:irTheme = 'Transylvania'
			$script:irTenantDisplayName = 'Example Tenant'
			Show-IntunerHeader -View 'Devices -> Native test'
			$rows = @(1..200 | ForEach-Object {
				$state = if ($_ -eq 1) { 'failed' } elseif ($_ -eq 2) { 'compliant' } elseif ($_ -eq 3) { 'pending' } else { 'compliant' }
				[pscustomobject]@{ Number = $_; Name = "Test device $_"; State = $state }
			})
			Write-Host 'Coverage warning remains visible.' -ForegroundColor Yellow
			Write-IntunerBold -Text 'DEVICE DETAILS' -ForegroundColor Cyan
			Write-IntunerTable -Rows $rows -Property @('Number', 'Name', 'State')
			$screen = Get-IntunerTerminalGuiScreen -Prompt 'Select a device number: '
			if ($screen.Grids.Count -ne 1 -or $screen.Grids[0].Data.Rows.Count -ne 200 -or
				-not $screen.Grids[0].ActivateNumber -or -not $screen.SeparateLiveFilter -or $screen.Text -notmatch 'Coverage warning' -or $screen.Notice -ne '1 warning/error line(s) - review Results' -or
				'DEVICE DETAILS' -notin $screen.Headings) {
				throw 'Native projection must keep full structured tables, warnings, and selection semantics.'
			}
			$script:irUiActions.Add([pscustomobject]@{ Key = 'S'; Text = 'Sync' })
			$script:irUiActions.Add([pscustomobject]@{ Key = 'C'; Text = 'Compliance policies' })
			$actions = Get-IntunerTerminalGuiScreen -Prompt 'Action: ' -SingleKey
			if ($actions.Shortcuts.Count -ne 2 -or $actions.Shortcuts[0].Key -ne '1' -or $actions.Shortcuts[0].Action -ne 'S' -or
				$actions.Shortcuts[1].Key -ne '2' -or $actions.Shortcuts[1].Action -ne 'C') {
				throw 'Native numeric shortcuts must preserve the existing action handler.'
			}
			Show-IntunerHeader -View 'Users -> Native test'
			Write-IntunerSearchMatch -Rows @([pscustomobject]@{ Number = 1; Name = 'User'; UPN = 'user@example.invalid'; State = 'enabled' }) -SearchTerm 'user'
			$userScreen = Get-IntunerTerminalGuiScreen -Prompt 'Select a user number: ' -SingleKey
			if ($userScreen.Grids.Count -ne 1 -or -not $userScreen.Grids[0].ActivateNumber -or
				$userScreen.Grids[0].Data.Rows[0].UPN -ne 'user@example.invalid' -or
				($userScreen.Grids[0].SearchTerms -join ',') -ne 'user' -or -not $userScreen.Grids[0].SearchWildcard -or
				($userScreen.Grids[0].SearchColumns -join ',') -ne 'Name,UPN') {
				throw 'Native user selection must retain numbered structured search results.'
			}
			Show-IntunerHeader -View 'Global Search'
			Write-IntunerTable -Rows @([pscustomobject]@{ Name = 'Wi-Fi security' }) -Property @('Name') -SearchTerm 'wi*fi security' -SearchTerms @('wi*fi', 'security') -SearchWildcard
			$searchScreen = Get-IntunerTerminalGuiScreen -Prompt 'Press ENTER to return: ' -SingleKey
			if (($searchScreen.Grids[0].SearchTerms -join ',') -ne 'wi*fi,security' -or -not $searchScreen.Grids[0].SearchWildcard) {
				throw 'Native global search must retain each wildcard search term for highlighting.'
			}
			Show-IntunerHeader -View 'Reports -> Native test'
			Write-IntunerBold -Text 'First counts' -ForegroundColor Cyan
			Write-IntunerCountHeader -ItemName 'items'
			Write-IntunerReportCount -Label 'First' -Count 1 -Total 2
			Write-Host
			Write-IntunerBold -Text 'Second counts' -ForegroundColor Cyan
			Write-IntunerCountHeader -ItemName 'items'
			Write-IntunerReportCount -Label 'Second' -Count 2 -Total 2
			Write-IntunerCatalogSearchResults -Rows @([pscustomobject]@{ Rank = 1; Name = 'Setting'; Category = 'Network'; Type = 'Policy'; Description = 'Details'; Id = 'setting-id' }) -QueryTerms @([pscustomobject]@{ Text = 'Setting' })
			$reportScreen = Get-IntunerTerminalGuiScreen -Prompt 'Press ENTER to return: ' -SingleKey
			if ($reportScreen.Grids.Count -ne 3 -or $reportScreen.Grids[0].Data.Rows[0].Result -ne 'First' -or
				$reportScreen.Grids[1].Data.Rows[0].Result -ne 'Second' -or $reportScreen.Grids[2].Data.Rows[0].Id -ne 'setting-id' -or
				($reportScreen.Grids[2].Data.Columns.ColumnName -join ',') -ne 'Rank,Name,Category,Id' -or
				($reportScreen.Grids[2].SearchTerms -join ',') -ne 'Setting' -or -not $reportScreen.Grids[2].SearchWildcard -or
				($reportScreen.Grids[2].DetailData.Columns.ColumnName -join ',') -ne 'Rank,Name,Category,Type,Description,Id' -or
				$reportScreen.Grids[2].Data.Rows[0].Category -ne 'Network' -or $reportScreen.Grids[2].DetailData.Rows[0].Description -ne 'Details' -or
				$reportScreen.Grids[2].DetailLinkUrls.Count -ne 1 -or
				$reportScreen.Grids[2].DetailLinkUrls[0] -ne 'https://learn.microsoft.com/graph/api/resources/intune-deviceconfig-devicemanagementconfigurationsettingdefinition?view=graph-rest-beta') {
				throw 'Native reports must retain distinct count groups and catalog setting details.'
			}
			Show-IntunerHeader -View 'Settings Catalog -> Available Catalog Settings -> network'
			Write-IntunerBold -Text 'Available Catalog Settings: 2 detected' -ForegroundColor Cyan
			Write-IntunerCatalogSearchResults -Rows @(
				[pscustomobject]@{ Rank = 1; Name = 'Setting one'; Category = 'Network'; Type = 'Policy'; Description = 'Details'; Id = 'setting-one' }
				[pscustomobject]@{ Rank = 2; Name = 'Setting two'; Category = 'Network'; Type = 'Policy'; Description = 'Details'; Id = 'setting-two' }
			) -QueryTerms @([pscustomobject]@{ Text = 'network' })
			$catalogScreen = Get-IntunerTerminalGuiScreen -SingleKey
			if ($catalogScreen.Grids.Count -ne 1 -or $catalogScreen.Grids[0].Title -ne 'Available Catalog Settings (2)') {
				throw 'Settings Catalog results tabs must use the category name and result count.'
			}
			Show-IntunerHeader -View 'Reports -> Applications -> App overview and assignment audit -> Windows, iOS'
			Write-IntunerCountHeader -ItemName 'Windows'
			Write-IntunerReportCount -Label '[1] Apps overall' -Count 3 -Total 3
			Write-Host
			Write-IntunerCountHeader -ItemName 'iOS'
			Write-IntunerReportCount -Label '[1] Apps overall' -Count 2 -Total 2
			$appOverviewScreen = Get-IntunerTerminalGuiScreen -SingleKey
			if (($appOverviewScreen.Grids.Title -join '|') -ne 'Windows (3)|iOS (2)') {
				throw 'App overview count tabs must identify their platform and app count.'
			}
			Show-IntunerHeader -View 'Reports -> Scripts -> Remediations -> Windows'
			Write-IntunerCountHeader -ItemName 'remediations'
			Write-IntunerReportCount -Label 'Remediations overall' -Count 10 -Total 10
			Write-IntunerReportCount -Label 'Linked remediations' -Count 6 -Total 10
			Write-IntunerReportCount -Label 'Unlinked remediations' -Count 3 -Total 10
			Write-IntunerReportCount -Label 'Remediation assignments unavailable' -Count 1 -Total 10
			$remediationScreen = Get-IntunerTerminalGuiScreen -SingleKey
			if ($remediationScreen.Grids.Count -ne 1 -or $remediationScreen.Grids[0].Title -ne 'Remediations (4)') {
				throw 'Remediation count tabs must omit the redundant Counts label and retain the row count.'
			}
			Show-IntunerHeader -View 'Reports -> Devices -> Example report -> Windows'
			Write-IntunerReportCount -Label 'Matching' -Count 1 -Total 1
			Write-IntunerTable -Rows @([pscustomobject]@{ Name = 'Device' }) -Property @('Name')
			Write-Host 'Report warning' -ForegroundColor Yellow
			$namedReport = Get-IntunerTerminalGuiScreen -SingleKey
			if (($namedReport.Grids.Title -join '|') -ne 'Example report - Counts (1)|Example report - Results (1)' -or
				$namedReport.Grids.Title.Count -ne (@($namedReport.Grids.Title | Select-Object -Unique)).Count -or
				$namedReport.Notice -notmatch 'review Example report' -or -not $namedReport.TextBelowTables) {
				throw 'Report table and count tabs must identify the report and remain unique.'
			}
			$hygieneChecks = @(Get-IntunerHygieneChecks)
			Show-IntunerHeader -View 'Reports -> Hygiene Scanner -> All'
			foreach ($check in $hygieneChecks) {
				Write-IntunerBold -Text ('#{0} - {1}' -f $check.Section, $check.Name) -ForegroundColor Cyan
				Write-IntunerTable -Rows @([pscustomobject]@{ Object = 'First' }, [pscustomobject]@{ Object = 'Second' }) -Property @('Object') -TabTitle $check.TabTitle
			}
			$hygieneScreen = Get-IntunerTerminalGuiScreen -SingleKey
			$expectedHygieneTitles = @($hygieneChecks | ForEach-Object { '{0} (2)' -f $_.TabTitle })
			if (($hygieneScreen.Grids.Title -join '|') -ne ($expectedHygieneTitles -join '|') -or
				@($hygieneScreen.Grids.Title | Select-Object -Unique).Count -ne 16) {
				throw 'Hygiene result tabs must show their concise unique names and displayed row counts.'
			}
			Show-IntunerHeader -View 'Reports -> Devices -> OS Versions -> Windows'
			Write-IntunerTable -Rows @([pscustomobject]@{ Version = 'Windows 10'; Devices = 2 }) -Property @('Version', 'Devices') -TabTitle 'Windows (1)' -ActivateEnter
			$versionScreen = Get-IntunerTerminalGuiScreen -SingleKey
			if ($versionScreen.Grids.Count -ne 1 -or -not $versionScreen.Grids[0].ActivateEnter) {
				throw 'OS version tables must activate the selected row with ENTER.'
			}
			$fixedCountScreens = [collections.generic.list[object]]::new()
			foreach ($reportName in @('Device Compliance', 'Device Sync Age')) {
				Show-IntunerHeader -View ('Reports -> Devices -> {0} -> Windows, iOS' -f $reportName)
				Write-IntunerCountHeader -ItemName 'Windows devices'
				Write-IntunerReportCount -Label 'Overall devices' -Count 35 -Total 35 -ActivateEnter:($reportName -eq 'Device Sync Age')
				Write-IntunerReportCount -Label 'Other' -Count 4 -Total 35 -ActivateEnter:($reportName -eq 'Device Sync Age')
				Write-Host
				Write-IntunerCountHeader -ItemName 'iOS devices'
				Write-IntunerReportCount -Label 'Overall devices' -Count 0 -Total 0 -ActivateEnter:($reportName -eq 'Device Sync Age')
				$platformScreen = Get-IntunerTerminalGuiScreen -SingleKey
				if (($platformScreen.Grids.Title -join '|') -ne 'Windows (35)|iOS (0)' -or
					@($platformScreen.Grids | Where-Object { -not $_.PreserveTabTitleOnFilter }).Count -ne 0 -or
					($reportName -eq 'Device Sync Age' -and -not $platformScreen.Grids[0].ActivateEnter)) {
					throw "$reportName must use platform device totals as tab titles and preserve sync-age row activation."
				}
				$fixedCountScreens.Add($platformScreen)
				Show-IntunerHeader -View ('Reports -> Devices -> {0} -> Windows' -f $reportName)
				Write-IntunerCountHeader -ItemName 'Windows devices'
				Write-IntunerReportCount -Label 'Overall devices' -Count 35 -Total 35
				$singlePlatformScreen = Get-IntunerTerminalGuiScreen -SingleKey
				if ($singlePlatformScreen.Grids.Count -ne 1 -or $singlePlatformScreen.Grids[0].Title -ne 'Windows (35)') {
					throw "$reportName must use the platform total for a single selected platform."
				}
			}
			Show-IntunerHeader -View 'Reports -> Devices -> Battery -> Windows'
			Write-IntunerCountHeader -ItemName 'Windows devices'
			Write-IntunerReportCount -Label 'Overall devices' -Count 35 -Total 35
			Write-IntunerReportCount -Label 'Above threshold' -Count 4 -Total 35
			$batteryScreen = Get-IntunerTerminalGuiScreen -SingleKey
			if ($batteryScreen.Grids.Count -ne 1 -or $batteryScreen.Grids[0].Title -ne 'Battery Capacity') { throw 'Battery report must use the requested title without a row count.' }
			Show-IntunerHeader -View 'Reports -> Policies -> Compliance Policies -> Windows, iOS'
			Write-IntunerTable -Rows @([pscustomobject]@{ Policy = 'Overall managed devices' }, [pscustomobject]@{ Policy = 'One' }, [pscustomobject]@{ Policy = 'Two' }) -Property @('Policy') -TabTitle 'Windows (2)'
			Write-IntunerTable -Rows @([pscustomobject]@{ Policy = 'Overall managed devices' }) -Property @('Policy') -TabTitle 'iOS (0)'
			$policyScreen = Get-IntunerTerminalGuiScreen -SingleKey
			if (($policyScreen.Grids.Title -join '|') -ne 'Windows (2)|iOS (0)' -or @($policyScreen.Grids | Where-Object { -not $_.PreserveTabTitleOnFilter }).Count -ne 0) {
				throw 'Compliance policy tabs must preserve their policy totals rather than count baseline rows.'
			}
			$fixedCountScreens.Add($policyScreen)
			Show-IntunerHeader -View 'Reports -> Devices -> Enrollment-Age -> Windows, iOS'
			Write-IntunerCountHeader -ItemName 'Windows devices'
			Write-IntunerReportCount -Label 'Overall devices' -Count 1825 -Total 1825
			Write-IntunerReportCount -Label 'Under 1 year' -Count 400 -Total 1825
			Write-Host
			Write-IntunerCountHeader -ItemName 'iOS devices'
			Write-IntunerReportCount -Label 'Overall devices' -Count 897 -Total 897
			Write-IntunerReportCount -Label 'Under 1 year' -Count 200 -Total 897
			$enrollmentScreen = Get-IntunerTerminalGuiScreen -SingleKey
			if (($enrollmentScreen.Grids.Title -join ',') -ne 'Windows (1825),iOS (897)' -or
				$enrollmentScreen.Grids[0].Data.Rows[0].Result -ne 'Overall devices' -or
				$enrollmentScreen.Grids[1].Data.Rows[0].Count -ne '897') {
				throw 'Enrollment-Age count tabs must identify each platform and its overall device total.'
			}
			Show-IntunerHeader -View 'Reports -> Devices -> Devices without primary user -> Windows'
			Write-IntunerTable -Rows @() -Property @('Hostname', 'Last sync') -TabTitle 'Devices'
			$emptyReport = Get-IntunerTerminalGuiScreen -SingleKey
			if ($emptyReport.Grids.Count -ne 1 -or $emptyReport.Grids[0].Title -ne 'Devices (0)' -or $emptyReport.Grids[0].Data.Rows.Count -ne 0) {
				throw 'An empty named report must retain its tab and columns.'
			}
			foreach ($reportName in @('No primary user -> Windows', 'Primary user mismatch')) {
				Show-IntunerHeader -View ('Reports -> Devices -> {0}' -f $reportName)
				Write-IntunerTable -Rows @([pscustomobject]@{ Hostname = 'One' }, [pscustomobject]@{ Hostname = 'Two' }) -Property @('Hostname') -TabTitle 'Devices'
				$deviceScreen = Get-IntunerTerminalGuiScreen -SingleKey
				if ($deviceScreen.Grids.Count -ne 1 -or $deviceScreen.Grids[0].Title -ne 'Devices (2)') {
					throw "$reportName must display the device count in its tab title."
				}
			}
			Show-IntunerHeader -View 'Reports -> Devices -> Devices without primary user -> Windows'
			Write-IntunerTable -Rows @([pscustomobject]@{ Hostname = 'Latest'; COMPLIANCE = 'noncompliant' }) -Property @('Hostname', 'COMPLIANCE') -ColorCompliance
			$filterScreen = Get-IntunerTerminalGuiScreen -Prompt 'Filter loaded devices: ' -LiveFilter -InitialInputText 'Latest'
			if (-not $filterScreen.LiveFilter -or $filterScreen.InitialInputText -ne 'Latest' -or
				$filterScreen.Grids.Count -ne 1 -or $filterScreen.Grids[0].Data.Rows.Count -ne 1) {
				throw 'Live-filter input must be projected with its initial text and complete table.'
			}
			foreach ($name in @('Remediations Overview', 'Remediations - Failures', 'Platform Scripts Overview', 'Compliance Policies')) {
				Show-IntunerHeader -View ('Reports -> Scripts -> {0} -> Windows' -f $name)
				Write-IntunerTable -Rows @([pscustomobject]@{ Name = 'Record' }) -Property @('Name') -TabTitle $name
				Write-Host 'Report details' -ForegroundColor Yellow
				$projected = Get-IntunerTerminalGuiScreen -SingleKey
				if ($projected.Grids.Count -ne 1 -or $projected.Grids[0].Title -ne "$name (1)" -or -not $projected.TextBelowTables) {
					throw ("$name must have one count-labeled table with inline details.")
				}
			}
			Show-IntunerHeader -View 'Settings'
			$script:irTheme = 'Dracula'
			Write-IntunerTable -Rows @(
				[pscustomobject]@{ Number = 1; Theme = 'Dracula'; Active = 'Yes' }
				[pscustomobject]@{ Number = 2; Theme = 'Gray-ish'; Active = '' }
				[pscustomobject]@{ Number = 3; Theme = 'Monokai'; Active = '' }
				[pscustomobject]@{ Number = 4; Theme = 'Old-School'; Active = '' }
				[pscustomobject]@{ Number = 5; Theme = 'Redmondish'; Active = '' }
				[pscustomobject]@{ Number = 6; Theme = 'Transylvania'; Active = '' }
			) -Property @('Number', 'Theme', 'Active') -TabTitle 'Themes'
			Write-IntunerTable -Rows @([pscustomobject]@{ Number = 7; Preference = 'Show operation timings'; Value = 'Off' }) -Property @('Number', 'Preference', 'Value') -TabTitle 'Preferences'
			Write-IntunerTable -Rows @(
				[pscustomobject]@{ Number = 8; Preference = 'App notifications'; Value = 'On' }
				[pscustomobject]@{ Number = 9; Preference = 'CSV export'; Value = 'Off' }
				[pscustomobject]@{ Number = 10; Preference = 'Intune Service Health'; Value = 'On' }
				[pscustomobject]@{ Number = 11; Preference = 'Update check'; Value = 'Unavailable' }
			) -Property @('Number', 'Preference', 'Value') -TabTitle 'Notifications'
			$settingsScreen = Get-IntunerTerminalGuiScreen -SingleKey
				if ($settingsScreen.Theme -ne 'Dracula' -or $settingsScreen.Grids.Count -ne 3 -or $settingsScreen.Grids[0].Title -ne 'Themes' -or
					$settingsScreen.Grids[0].Data.Rows[5].Theme -ne 'Transylvania' -or $settingsScreen.Grids[0].Data.Rows[0].Active -ne 'Yes') {
					throw 'Settings must present Dracula as the active default theme and retain the Transylvania option.'
			}
			$script:irTheme = 'Default'
			Show-IntunerHeader -View 'Reports -> Native test'
			$script:irShowDataStatus = $true
			$oldest = [datetime]::UtcNow.AddMinutes(-2)
			Register-IntunerCachedData -LoadedAtUtc ([datetime]::UtcNow.AddMinutes(-1))
			Register-IntunerCachedData -LoadedAtUtc $oldest
			$statusScreen = Get-IntunerTerminalGuiScreen -SingleKey
			if (-not $statusScreen.ShowDataStatus -or $statusScreen.Timing -notmatch [regex]::Escape($oldest.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss'))) {
				throw 'Data status must show the oldest cache load time for the current view.'
			}
			$script:irShowDataStatus = $false
			if ((Get-IntunerTerminalGuiScreen -SingleKey).Timing -match 'cached data') { throw 'Disabled data status must not display cache freshness.' }
			$script:irShowDataStatus = $true
			Show-IntunerHeader -View 'Reports -> Another view'
			if ((Get-IntunerTerminalGuiScreen -SingleKey).Timing -match 'cached data') { throw 'Cache freshness must not leak into a different view.' }
			$script:irShowDataStatus = $false
			Show-IntunerHeader -View 'Reports -> Native test'
			Write-IntunerReportCount -Label 'First' -Count 1 -Total 1
			Write-IntunerPrompt -Prompt 'Press L to list unlinked, R to reload, or ENTER to return: '
			$reportActions = Get-IntunerTerminalGuiScreen -Prompt 'Report actions' -SingleKey
			if (@($reportActions.Shortcuts | Where-Object { $_.Key -eq '1' -and $_.Action -eq 'L' }).Count -ne 1 -or
				@($reportActions.Shortcuts | Where-Object { $_.Key -eq 'R' -and $_.Action -eq 'R' }).Count -ne 1 -or
				$reportActions.Prompt) {
				throw 'Prompt actions must be projected with the existing numeric and shared shortcuts.'
			}
			Show-IntunerHeader -View 'Reports -> Devices -> Example'
			Write-IntunerPrompt -Prompt 'Press 1 to filter devices, R to reload, or ENTER to return: '
			$filterActions = Get-IntunerTerminalGuiScreen -Prompt 'Filter action' -SingleKey
			if (@($filterActions.Shortcuts | Where-Object { $_.Key -eq '1' -and $_.Action -eq '1' }).Count -ne 1) {
				throw 'Numeric report filter actions must appear as native shortcuts.'
			}
			Show-IntunerHeader -View 'Intune Service Health'
			$script:irUiNotice = 'Intune status: serviceOperational'
			Write-Host ' compliant ' -ForegroundColor White -BackgroundColor Green
			Write-Host ' noncompliant ' -ForegroundColor White -BackgroundColor Red
			Write-IntunerBold -Text 'Intune cases (including resolved)' -ForegroundColor Cyan
			$longCaseTitle = 'Active case ' + ('x' * 70)
			Write-IntunerTable -Rows @(
				[pscustomobject]@{ ID = 'IT1'; Status = 'investigating'; Updated = '2026-12-01'; Resolved = $false; Title = $longCaseTitle }
				[pscustomobject]@{ ID = 'IT2'; Status = 'serviceRestored'; Updated = '2026-11-30'; Resolved = $true; Title = 'Resolved case' }
				[pscustomobject]@{ ID = 'IT3'; Status = 'unknownFutureValue'; Updated = '2026-11-29'; Resolved = $false; Title = 'Future status' }
				[pscustomobject]@{ ID = 'IT4'; Status = 'newStatus'; Updated = '2026-11-28'; Resolved = $false; Title = 'Unrecognized status' }
			) -Property @('ID', 'Status', 'Updated', 'Resolved', 'Title') -LinkColumn 'ID' -LinkUrls @(
				'https://example.com/IT1'
				'https://example.com/IT2'
				'https://example.com/IT3'
				'https://example.com/IT4'
			)
			$healthScreen = Get-IntunerTerminalGuiScreen -Prompt 'Press ENTER to return to Main Menu: ' -SingleKey
			if ($healthScreen.Grids.Count -ne 1 -or $healthScreen.Grids[0].Data.Rows.Count -ne 4 -or
				$healthScreen.Grids[0].Title -ne 'Recent issues (4)' -or -not $healthScreen.LiveFilter -or
				$healthScreen.Grids[0].Data.Rows[0].Title -ne $longCaseTitle -or
				$healthScreen.Grids[0].LinkColumn -ne 'ID' -or $healthScreen.Grids[0].LinkUrls.Count -ne 4 -or
				$healthScreen.Notice -ne 'Intune status: serviceOperational') {
				throw 'Latest Intune cases must be projected as a native structured table.'
			}
			Write-Host 'Issue check incomplete' -ForegroundColor Yellow
			$healthWarning = Get-IntunerTerminalGuiScreen -Prompt 'Press ENTER to return to Main Menu: ' -SingleKey
			if ($healthWarning.Notice -notmatch 'review Overall Status') {
				throw 'Health warnings must point to the Overall Status tab.'
			}
			Show-IntunerHeader -View 'About'
			Write-Host 'INTUNER metadata'
			Write-IntunerTable -Rows @(
				[pscustomobject]@{ Scope = 'User.Read.All'; Status = 'In session'; URL = 'https://example.com/first' }
				[pscustomobject]@{ Scope = 'Device.Read.All'; Status = 'In session'; URL = 'https://example.com/second' }
			) -Property @('Scope', 'Status', 'URL') -LinkColumn 'URL' -LinkUrls @('https://example.com/first', 'https://example.com/second')
			$script:irUiNotice = 'Select a URL cell and press ENTER, or left-click it to open the link.'
			$aboutScreen = Get-IntunerTerminalGuiScreen -Prompt 'Press ENTER to return: ' -SingleKey
			if ($aboutScreen.Grids.Count -ne 1 -or $aboutScreen.Grids[0].Title -ne 'Overview' -or $aboutScreen.Grids[0].LinkColumn -ne 'URL' -or
				$aboutScreen.Grids[0].LinkUrls[0] -ne 'https://example.com/first' -or
				$aboutScreen.Notice -notmatch 'press ENTER, or left-click') {
				throw 'About scope references must be projected as clickable Microsoft documentation links.'
			}
			Write-Host 'Scope warning' -ForegroundColor Yellow
			$aboutWarning = Get-IntunerTerminalGuiScreen -Prompt 'Press ENTER to return: ' -SingleKey
			if ($aboutWarning.Notice -notmatch 'review Overview') {
				throw 'About warnings must point to the Overview tab.'
			}
			$aboutScreen.Grids[0].LinkUrls = @('https://example.com/first')
			Show-IntunerHeader -View 'Users -> Native tabs'
			Write-IntunerTable -Rows @([pscustomobject]@{ Property = 'Name'; Value = 'Person' }) -Property @('Property', 'Value') -TabTitle 'Profile'
			Write-IntunerTable -Rows @([pscustomobject]@{ Name = 'HOST-01' }) -Property @('Name') -TabTitle 'Devices'
			Write-IntunerTable -Rows @([pscustomobject]@{ License = 'Microsoft 365' }) -Property @('License') -TabTitle 'Licenses'
			$script:irUiSelectedTab = 'Licenses'
			$userCleanScreen = Get-IntunerTerminalGuiScreen -Prompt 'Press ENTER for another user: ' -SingleKey
			Write-Host 'Example warning' -ForegroundColor Yellow
			$script:irUiActions.Add([pscustomobject]@{ Key = 'D'; Text = 'Devices' })
			$script:irUiActions.Add([pscustomobject]@{ Key = 'L'; Text = 'Licenses' })
			$script:irUiSelectedTab = 'Licenses'
			$userActionsScreen = Get-IntunerTerminalGuiScreen -Prompt 'Press ENTER for another user: ' -SingleKey
			if (($userActionsScreen.Grids.Title -join ',') -ne 'Profile,Devices (1),Licenses (1)' -or -not $userActionsScreen.LiveFilter -or
				$userActionsScreen.SelectedTab -ne 'Licenses' -or $script:irUiSelectedTab -or
				$userActionsScreen.Notice -notmatch 'review Diagnostics') {
				throw 'User actions must keep one stable tab per action and focus the latest action tab.'
			}
			$script:irTerminalGuiActive = $true
			Show-IntunerHeader -View 'Main Menu'
			Write-IntunerMenuOption -Key '1' -Text 'Search'
			Write-IntunerMenuSpacer
			Write-IntunerMenuOption -Key '2' -Text 'Reports'
			Write-IntunerMenuOption -Key '3' -Text 'Settings Catalog'
			Write-IntunerMenuOption -Key '4' -Text 'Audit Log'
			$mainMenuScreen = Get-IntunerTerminalGuiScreen -Prompt 'Select an option: ' -SingleKey
			$script:irTerminalGuiActive = $false
			if ($mainMenuScreen.Grids.Count -ne 1 -or -not $mainMenuScreen.Grids[0].ActivateMenu -or
				($mainMenuScreen.Grids[0].MenuKeys -join ',') -ne '1,,2,3,4' -or
				$mainMenuScreen.Grids[0].Data.Rows.Count -ne 5 -or
				$mainMenuScreen.Grids[0].Data.Rows[1].Key -ne '') {
				throw 'Main Menu options must be projected as an interactive native table.'
			}
			$searchHelp = $mainMenuScreen.Grids[0].MenuHelp[0]
			$userHelp = Get-IntunerMenuHelp -View 'Search' -Option @{ Key = '9'; Text = 'Users' }
			$settingsHelp = Get-IntunerMenuHelp -View 'Main Menu' -Option @{ Key = 'S'; Text = 'Settings' }
			$hygieneHelp = Get-IntunerMenuHelp -View 'Reports -> Hygiene Scanner' -Option @{ Key = '5'; Text = 'Empty groups targeted' }
			$platformHelp = Get-IntunerMenuHelp -View 'Reports -> Policy Reports -> Compliance policies -> Platform selection' -Option @{ Key = '1'; Text = 'Windows' }
			if ($searchHelp -notmatch 'live tenant' -or $searchHelp -notmatch 'selected workflow' -or
				$userHelp -notmatch 'User.Read.All' -or
				$settingsHelp -notmatch 'No authentication' -or $settingsHelp -match 'Graph scopes:' -or
				$hygieneHelp -notmatch 'Group.Read.All' -or $platformHelp -notmatch 'DeviceManagementConfiguration.Read.All' -or
				$platformHelp -notmatch 'DeviceManagementManagedDevices.Read.All' -or $mainMenuScreen.Grids[0].MenuHelp[1]) {
				throw 'Menu help must provide local, option-specific requirements and omit scopes for local actions and spacers.'
			}
			$script:irTerminalGuiActive = $true
			Show-IntunerHeader -View 'Main Menu'
			$script:irTenantDisplayName = 'Contoso'
			$script:irTenantHeaderId = 'tenant-a'
			$script:irServiceHealthTenantId = 'tenant-a'
			$script:irCurrentServiceHealthState = 'Issues'
			Write-IntunerMenuOption -Key 'E' -Text 'Exit'
			Write-IntunerMenuOption -Key 'H' -Text 'Intune Service Health' -Alert '(current issues reported)'
			$healthAlertMenuScreen = Get-IntunerTerminalGuiScreen -Prompt 'Select an option: ' -SingleKey
			$script:irTerminalGuiActive = $false
			if (-not $healthAlertMenuScreen.TenantHasHealthIssues -or
				$healthAlertMenuScreen.Grids[0].Data.Columns.ColumnName -contains 'Alert' -or
				$healthAlertMenuScreen.Grids[0].Data.Rows[1].Option -ne 'Intune Service Health') {
				throw 'The Main Menu must project health in the tenant header, not an alert column.'
			}
			$script:irServiceHealthTenantId = 'tenant-b'
			if ((Get-IntunerTerminalGuiScreen -Prompt 'Select an option: ' -SingleKey).TenantHasHealthIssues) { throw 'Another tenant must not inherit the health indicator.' }
			$script:irCurrentServiceHealthState = 'Healthy'
			$script:irServiceHealthTenantId = 'tenant-a'
			if ((Get-IntunerTerminalGuiScreen -Prompt 'Select an option: ' -SingleKey).TenantHasHealthIssues) { throw 'A healthy tenant must use its normal header color.' }
			$script:irTerminalGuiActive = $true
			$originalMenuSelection = (Get-Item -LiteralPath Function:\Read-IntunerMenuSelection).ScriptBlock
			try {
				Set-Item -LiteralPath Function:\Read-IntunerMenuSelection -Value { param($Prompt, $ChoiceCount) 'ESC' }
				Show-IntunerGlobalSearch
				$searchMenuScreen = Get-IntunerTerminalGuiScreen -SingleKey
			}
			finally {
				Set-Item -LiteralPath Function:\Read-IntunerMenuSelection -Value $originalMenuSelection
				$script:irTerminalGuiActive = $false
			}
			if ($searchMenuScreen.Grids.Count -ne 1) { throw 'Search must project a single compact menu grid.' }
			$searchMenuGrid = $searchMenuScreen.Grids[0]
			if ($searchMenuGrid.Data.Rows.Count -ne 12 -or
				$searchMenuGrid.MenuKeys[8] -ne '9' -or $searchMenuGrid.MenuKeys[9] -ne '' -or
				$searchMenuGrid.MenuKeys[10] -ne '0' -or $searchMenuGrid.MenuKeys[11] -ne 'M' -or
				$searchMenuGrid.Data.Rows.Option -contains 'Device Lookup') {
				throw 'Search must project the compact Users-first menu without a redundant Device Lookup option.'
			}
			$script:irTerminalGuiActive = $true
			$navigationScreens = @(
				$searchMenuScreen
				foreach ($view in @('Global Search', 'Reports -> Report Categories', 'Reports -> Applications', 'Reports -> Devices',
					'Reports -> Policies', 'Reports -> Scripts', 'Reports -> Devices -> OS Versions -> Platform selection',
					'Reports -> Devices -> Device Sync Age -> Windows -> View selection', 'Audit Log', 'Intune News', 'Reports -> Hygiene Scanner')) {
					Show-IntunerHeader -View $view
					if ($view -eq 'Reports -> Hygiene Scanner') {
						Write-IntunerBold -Text '# Unused objects' -ForegroundColor Cyan
					}
					$firstKey = if ($view -eq 'Audit Log') { '0' } elseif ($view -eq 'Intune News') { 'P' } else { '1' }
					Write-IntunerMenuOption -Key $firstKey -Text 'First option'
					if ($view -eq 'Reports -> Hygiene Scanner') {
						Write-Host
						Write-IntunerBold -Text '# Suspicious configuration' -ForegroundColor Cyan
					}
					$secondKey = if ($view -eq 'Reports -> Hygiene Scanner') { 'A' } elseif ($view -eq 'Intune News') { 'D' } else { '2' }
					$secondLabel = if ($view -eq 'Reports -> Hygiene Scanner') { 'Second option ' + ('x' * 70) } else { 'Second option' }
					Write-IntunerMenuOption -Key $secondKey -Text $secondLabel
					Write-Host
					$menuScreen = Get-IntunerTerminalGuiScreen -Prompt 'Select an option: ' -SingleKey
					$actionKeys = @($menuScreen.Grids[0].MenuKeys | Where-Object { $_ })
					if ($menuScreen.Grids.Count -ne 1 -or -not $menuScreen.Grids[0].ActivateMenu -or
						-not $menuScreen.Grids[0].SkipMenuLabels -or ($actionKeys[0..1] -join ',') -ne "$firstKey,$secondKey" -or
						-not [string]::IsNullOrWhiteSpace($menuScreen.Text)) {
						throw ('Menu selection must project structured choices: {0}.' -f $view)
					}
					if ($view -eq 'Reports -> Hygiene Scanner' -and
						(@($menuScreen.Grids[0].MenuTextColors | Where-Object { $_ -eq 'Cyan' }).Count -ne 2 -or
						'M' -in $actionKeys)) { throw 'Hygiene sections must remain available without a multiple-query action.' }
					$menuScreen
				}
			)
			$script:irTerminalGuiActive = $false
			$references = @([Terminal.Gui.Application].Assembly.Location, [NStack.ustring].Assembly.Location)
			if ($PSVersionTable.PSVersion.Major -le 5) {
				$references += @('System.dll', 'System.Core.dll', 'System.Data.dll', 'System.Xml.dll', ([Reflection.Assembly]::Load('netstandard, Version=2.0.0.0, Culture=neutral, PublicKeyToken=cc7b13ffcd2ddd51')).Location)
			}
			else { $references += @(Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' -File | Select-Object -ExpandProperty FullName) }
			$testCode = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $script:irTerminalGuiSourcePath) 'tests\checks\TerminalGuiSmoke.cs'))
			$parameters = @{}
			if ($PSVersionTable.PSVersion.Major -gt 5) { $parameters.CompilerOptions = @('/nowarn:1701') }
			$references = @($references | Where-Object { $_ })
			Add-Type -TypeDefinition $testCode -ReferencedAssemblies $references @parameters -ErrorAction Stop
			Import-IntunerFeatureModules -Group @('ReportViews', 'Hygiene')
			$menuLabels = {
				param($name)
				$ast = (Get-Command $name -CommandType Function).ScriptBlock.Ast
				foreach ($command in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Write-IntunerMenuOption' }, $true)) {
					for ($index = 0; $index -lt $command.CommandElements.Count - 1; $index++) {
						if ($command.CommandElements[$index] -is [System.Management.Automation.Language.CommandParameterAst] -and $command.CommandElements[$index].ParameterName -eq 'Text') {
							$label = $command.CommandElements[$index + 1]
							if ($label -isnot [System.Management.Automation.Language.StringConstantExpressionAst]) { throw "Menu label in $name must be statically defined for navigation parity." }
							$label.Value
						}
					}
				}
			}
			$reportMenuNames = @(foreach ($name in @('Show-AppReportsMenu', 'Show-DeviceReportsMenu', 'Show-PolicyReportsMenu', 'Show-ScriptReportsMenu')) { @(& $menuLabels $name) -join "`n" })
			$hygieneChecks = @(Get-IntunerHygieneChecks)
			$reportMenuNames += @('Unused objects', 'Suspicious configurations' | ForEach-Object {
				$section = $_
				@($hygieneChecks | Where-Object { $_.Section -eq $section } | ForEach-Object { $_.Name }) -join "`n"
			})
			[Intuner.TerminalGui.Tests.NativeSmoke]::Run($script:irTerminalGuiSessionType, $screen, $actions, $mainMenuScreen, $healthAlertMenuScreen, $healthScreen, $userActionsScreen, $userCleanScreen, $aboutScreen, $navigationScreens, $settingsScreen, $namedReport, $reportScreen, $reportMenuNames, $fixedCountScreens.ToArray())
			$script:irUiActive = $false
		}
		Write-Output 'Terminal.Gui native smoke checks passed: controls, editing, row selection, record details and browsing, themes, shortcuts, resize, activity, errors and teardown.'
	}
	catch { $failures.Add(('Terminal.Gui native smoke regression: {0}' -f $_.Exception.GetBaseException().ToString())) }
	finally { if ($null -ne $irNativeModule) { Remove-Module -ModuleInfo $irNativeModule -Force } }
}
