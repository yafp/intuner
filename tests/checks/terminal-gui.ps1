try {
	& {
		foreach ($name in @('ConvertTo-IntunerTerminalGuiTable', 'Read-IntunerInput', 'Invoke-WithSpinner', 'Start-Intuner')) {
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
		foreach ($answer in @('1', '2', 'T', '3', '4', '5', '6', 'A', 'S', 'E')) { $answers.Enqueue($answer) }
		function Start-IntunerTerminalGui {
			$script:irTerminalGuiActive = $true
			$script:irTerminalGuiSession = [pscustomobject]@{}
			$script:irTerminalGuiSession | Add-Member ScriptMethod Dispose { $events.Add('Disposed') }
		}
		function Connect-IntunerGraph { return $true }
		function Set-IntunerTenantHeader { }
		function Write-IntunerMenuOption { param($Key, $Text, $Alert) $menu.Add("$Key|$Text") }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey, $IdleTimeoutSeconds) return $answers.Dequeue() }
		function Show-DeviceLookupMenu { $events.Add('Native lookup opened') }
		function Show-UserLookupMenu { $events.Add('User lookup opened') }
		function Show-ReportCategoriesMenu { $events.Add('Reports opened') }
		function Show-IntunerAuditMenu { $events.Add('Audit opened') }
		function Show-IntunerHygieneMenu { $events.Add('Hygiene opened') }
		function Show-AboutIntuner { $events.Add('About opened') }
		function Show-IntunerGlobalSearch { $events.Add('Search opened') }
		function Show-IntuneServiceHealthReport { $events.Add('Health opened') }
		function Invoke-IntunerReport { param($Action) & $Action }
		function Exit-Intuner { }
		Start-Intuner
		if ($menu[1] -ne '2|Device Lookup' -or $menu[2] -ne '3|User Lookup' -or @($menu | Where-Object { $_ -like 'T|*' }).Count -ne 0 -or
			$script:irTerminalGuiActive -or $null -ne $script:irTerminalGuiSession -or $events[-1] -ne 'Disposed') {
			throw 'The main menu must show only the standard lookup entry and release its native session on exit.'
		}
		if (@($events | Where-Object { $_ -eq 'Native lookup opened' }).Count -ne 1 -or 'Invalid menu selection.' -notin $events) { throw 'Only the standard device lookup shortcut must open the shared native workflow.' }
		foreach ($event in @('User lookup opened', 'Reports opened', 'Audit opened', 'Hygiene opened', 'About opened', 'Search opened', 'Health opened')) {
			if (@($events | Where-Object { $_ -eq $event }).Count -ne 1) { throw ('Native main menu did not invoke {0} exactly once.' -f $event) }
		}
		function Connect-IntunerGraph { throw 'Expected startup failure' }
		$failed = $false
		try { Start-Intuner } catch { $failed = $_.Exception.Message -eq 'Expected startup failure' }
		if (-not $failed -or $script:irTerminalGuiActive -or $null -ne $script:irTerminalGuiSession -or $events[-1] -ne 'Disposed') {
			throw 'Native startup failures must propagate and release the session.'
		}
	}
}
catch { $failures.Add(('Terminal.Gui adapter core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($name in @('Connect-IntunerGraph', 'Update-IntunerGraphScopes')) {
			$definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
			Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
		}
		$state = @{ Context = $null; Suspensions = 0; Fail = $false; Messages = [System.Collections.Generic.List[string]]::new() }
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
			Initialize-IntunerTerminalGui
			$bridgeHash = [Intuner.TerminalGui.Session]::SourceHash
			try {
				[Intuner.TerminalGui.Session]::SourceHash = 'outdated'
				$restartRequired = $false
				try { Initialize-IntunerTerminalGui }
				catch { $restartRequired = $_.Exception.Message -like '*Close this PowerShell process*' }
				if (-not $restartRequired) { throw 'A stale native bridge must require a fresh PowerShell process.' }
			}
			finally { [Intuner.TerminalGui.Session]::SourceHash = $bridgeHash }
			Initialize-IntunerTerminalGui
			Show-IntunerHeader -View 'Device Lookup -> Native test'
			$rows = @(1..200 | ForEach-Object {
				$state = if ($_ -eq 1) { 'failed' } elseif ($_ -eq 2) { 'compliant' } elseif ($_ -eq 3) { 'pending' } else { 'compliant' }
				[pscustomobject]@{ Number = $_; Name = "Test device $_"; State = $state }
			})
			Write-Host 'Coverage warning remains visible.' -ForegroundColor Yellow
			Write-IntunerBold -Text 'DEVICE DETAILS' -ForegroundColor Cyan
			Write-IntunerTable -Rows $rows -Property @('Number', 'Name', 'State')
			$screen = Get-IntunerTerminalGuiScreen -Prompt 'Select a device number: '
			if ($screen.Grids.Count -ne 1 -or $screen.Grids[0].Data.Rows.Count -ne 200 -or
				-not $screen.Grids[0].ActivateNumber -or $screen.Text -notmatch 'Coverage warning' -or $screen.Notice -ne '1 warning/error line(s) - review Default View' -or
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
			Show-IntunerHeader -View 'User Lookup -> Native test'
			Write-IntunerSearchMatch -Rows @([pscustomobject]@{ Number = 1; Name = 'User'; UPN = 'user@example.invalid'; State = 'enabled' }) -SearchTerm 'user'
			$userScreen = Get-IntunerTerminalGuiScreen -Prompt 'Select a user number: ' -SingleKey
			if ($userScreen.Grids.Count -ne 1 -or -not $userScreen.Grids[0].ActivateNumber -or
				$userScreen.Grids[0].Data.Rows[0].UPN -ne 'user@example.invalid') {
				throw 'Native user selection must retain numbered structured search results.'
			}
			Show-IntunerHeader -View 'Reports -> Native test'
			Write-IntunerBold -Text 'First counts' -ForegroundColor Cyan
			Write-IntunerCountHeader -ItemName 'items'
			Write-IntunerReportCount -Label 'First' -Count 1 -Total 2
			Write-Host
			Write-IntunerBold -Text 'Second counts' -ForegroundColor Cyan
			Write-IntunerCountHeader -ItemName 'items'
			Write-IntunerReportCount -Label 'Second' -Count 2 -Total 2
			Write-IntunerCatalogSearchResults -Rows @([pscustomobject]@{ Rank = 1; Name = 'Setting'; Type = 'Policy'; Description = 'Details'; Id = 'setting-id' }) -QueryTerms @([pscustomobject]@{ Text = 'Setting' })
			$reportScreen = Get-IntunerTerminalGuiScreen -Prompt 'Press ENTER or ESC to return: ' -SingleKey
			if ($reportScreen.Grids.Count -ne 3 -or $reportScreen.Grids[0].Data.Rows[0].Result -ne 'First' -or
				$reportScreen.Grids[1].Data.Rows[0].Result -ne 'Second' -or $reportScreen.Grids[2].Data.Rows[0].Id -ne 'setting-id') {
				throw 'Native reports must retain distinct count groups and catalog setting details.'
			}
			Write-IntunerPrompt -Prompt 'Press L to list unlinked, R to reload, or ENTER or ESC to return: '
			$reportActions = Get-IntunerTerminalGuiScreen -Prompt 'Report actions' -SingleKey
			if (@($reportActions.Shortcuts | Where-Object { $_.Key -eq '1' -and $_.Action -eq 'L' }).Count -ne 1 -or
				@($reportActions.Shortcuts | Where-Object { $_.Key -eq 'R' -and $_.Action -eq 'R' }).Count -ne 1 -or
				$reportActions.Prompt -notmatch '1 to list unlinked') {
				throw 'Prompt actions must be projected with the existing numeric and shared shortcuts.'
			}
			Show-IntunerHeader -View 'Intune Service Health'
			Write-IntunerBold -Text 'Latest Intune cases (including resolved)' -ForegroundColor Cyan
			Write-IntunerTable -Rows @(
				[pscustomobject]@{ ID = 'IT1'; Status = 'investigating'; Updated = '2026-12-01'; Resolved = $false; Title = 'Active case' }
				[pscustomobject]@{ ID = 'IT2'; Status = 'serviceRestored'; Updated = '2026-11-30'; Resolved = $true; Title = 'Resolved case' }
				[pscustomobject]@{ ID = 'IT3'; Status = 'unknownFutureValue'; Updated = '2026-11-29'; Resolved = $false; Title = 'Future status' }
				[pscustomobject]@{ ID = 'IT4'; Status = 'newStatus'; Updated = '2026-11-28'; Resolved = $false; Title = 'Unrecognized status' }
			) -Property @('ID', 'Status', 'Updated', 'Resolved', 'Title')
			$healthScreen = Get-IntunerTerminalGuiScreen -Prompt 'Press ENTER or ESC to return to Main Menu: ' -SingleKey
			if ($healthScreen.Grids.Count -ne 1 -or $healthScreen.Grids[0].Data.Rows.Count -ne 4 -or
				$healthScreen.Grids[0].Data.Rows[0].Title -ne 'Active case') {
				throw 'Latest Intune cases must be projected as a native structured table.'
			}
			Show-IntunerHeader -View 'Main Menu'
			Write-IntunerMenuOption -Key '2' -Text 'Device Lookup'
			$mainMenuScreen = Get-IntunerTerminalGuiScreen -Prompt 'Select an option: ' -SingleKey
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
			[Intuner.TerminalGui.Tests.NativeSmoke]::Run([Intuner.TerminalGui.Session], $screen, $actions, $mainMenuScreen, $healthScreen)
			$script:irUiActive = $false
		}
		Write-Output 'Terminal.Gui native smoke checks passed: real fake-driver controls, editing, row selection, shortcuts, resize, activity, errors and teardown.'
	}
	catch { $failures.Add(('Terminal.Gui native smoke regression: {0}' -f $_.Exception.GetBaseException().Message)) }
	finally { if ($null -ne $irNativeModule) { Remove-Module -ModuleInfo $irNativeModule -Force } }
}
