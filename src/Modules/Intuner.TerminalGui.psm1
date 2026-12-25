#requires -Version 5.1

# Native UI backend. Feature modules retain ownership of Graph calls and actions.
$script:irTerminalGuiActive = $false
$script:irTerminalGuiSession = $null

function Initialize-IntunerTerminalGui {
	<#
	.SYNOPSIS
		Loads the explicitly restored Terminal.Gui dependencies.
	.DESCRIPTION
		Loads the pinned runtime-specific assemblies and compiles each version of the native UI bridge once per process. Never installs or downloads software.
	.EXAMPLE
		Initialize-IntunerTerminalGui

		Loads the backend without connecting to Graph.
	.EXAMPLE
		Get-Help Initialize-IntunerTerminalGui -Full

		Shows dependency-loading help.
	.NOTES
		Terminal.Gui v1 is pinned to retain Windows PowerShell 5.1 support.
	.LINK
		https://www.nuget.org/packages/Terminal.Gui/1.19.0
	#>
	$bridgePath = Join-Path $script:irTerminalGuiSourcePath 'TerminalGui\IntunerTerminalGui.cs'
	$sourceHash = (Get-FileHash -LiteralPath $bridgePath -Algorithm SHA256 -ErrorAction Stop).Hash
	$bridgeNamespace = 'Intuner.TerminalGui.H{0}' -f $sourceHash
	$bridgeType = ('{0}.Session' -f $bridgeNamespace) -as [type]
	if ($null -ne $bridgeType) {
		$script:irTerminalGuiSessionType = $bridgeType
		$script:irTerminalGuiScreenType = $bridgeType.Assembly.GetType("$bridgeNamespace.Screen", $true)
		$script:irTerminalGuiGridType = $bridgeType.Assembly.GetType("$bridgeNamespace.Grid", $true)
		$script:irTerminalGuiStyledLineType = $bridgeType.Assembly.GetType("$bridgeNamespace.StyledLine", $true)
		$script:irTerminalGuiShortcutType = $bridgeType.Assembly.GetType("$bridgeNamespace.Shortcut", $true)
		return
	}
	if ($PSVersionTable.PSVersion.Major -gt 5 -and [Environment]::Version.Major -lt 8) {
		throw 'Terminal.Gui requires Windows PowerShell 5.1 or PowerShell 7.4+ (.NET 8+). INTUNER targets PowerShell 7.6.'
	}
	$basePath = Join-Path $script:irTerminalGuiSourcePath 'lib\TerminalGui'
	$framework = if ($PSVersionTable.PSVersion.Major -le 5) { 'net472' } else { 'net8.0' }
	$terminalPath = Join-Path $basePath ('terminal.gui.1.19.0\lib\{0}\Terminal.Gui.dll' -f $framework)
	$nstackPath = Join-Path $basePath 'nstack.core.1.1.1\lib\netstandard2.0\NStack.dll'
	$dependencyManifestPath = Join-Path $script:irTerminalGuiSourcePath 'TerminalGui.Dependencies.psd1'
	if (-not (Test-Path -LiteralPath $dependencyManifestPath -PathType Leaf)) {
		throw 'The Terminal.Gui dependency manifest is missing. Restore the project files, then restart INTUNER.'
	}
	$dependencyConfiguration = Import-PowerShellDataFile -Path $dependencyManifestPath -ErrorAction Stop
	$missingPackages = @($dependencyConfiguration.Packages | Where-Object {
		$packageDirectory = '{0}.{1}' -f $_.Id.ToLowerInvariant(), $_.Version
		-not (Test-Path -LiteralPath (Join-Path (Join-Path $basePath $packageDirectory) '.restored') -PathType Leaf)
	})
	if ($missingPackages.Count -gt 0) {
		$packageNames = @($missingPackages | ForEach-Object { '{0} {1}' -f $_.Id, $_.Version }) -join ', '
		throw ('Required Terminal.Gui packages are missing or incomplete: {0}. Run .\tests\Restore-IntunerTerminalGui.ps1 from the project directory, then restart INTUNER.' -f $packageNames)
	}
	$valueTupleFramework = if ($PSVersionTable.PSVersion.Major -le 5) { 'net461' } else { 'netstandard1.0' }
	$valueTuplePath = Join-Path $basePath ('system.valuetuple.4.5.0\lib\{0}\System.ValueTuple.dll' -f $valueTupleFramework)
	$requiredPaths = @($terminalPath, $nstackPath, $valueTuplePath)
	$systemCodeDomPath = $null
	$systemManagementPath = $null
	if ($PSVersionTable.PSVersion.Major -gt 5) {
		$systemCodeDomPath = Join-Path $basePath 'system.codedom.9.0.4\lib\net8.0\System.CodeDom.dll'
		$systemManagementPath = Join-Path $basePath 'system.management.9.0.4\runtimes\win\lib\net8.0\System.Management.dll'
		$requiredPaths += @($systemCodeDomPath, $systemManagementPath)
	}
	$missingPaths = @($requiredPaths | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) })
	if ($missingPaths.Count -gt 0) {
		throw ('Required Terminal.Gui assemblies are missing: {0}. Run .\tests\Restore-IntunerTerminalGui.ps1 from the project directory, then restart INTUNER.' -f ($missingPaths -join ', '))
	}
	$loaded = 'Terminal.Gui.Application' -as [type]
	if ($null -ne $loaded) {
		$loadedVersion = @($loaded.Assembly.GetCustomAttributes([Reflection.AssemblyInformationalVersionAttribute], $false))
		$expectedIdentity = [Reflection.AssemblyName]::GetAssemblyName($terminalPath).FullName
		if ($loaded.Assembly.FullName -ne $expectedIdentity -or $loadedVersion.Count -ne 1 -or
			$loadedVersion[0].InformationalVersion -notmatch '^1\.19\.0(?:\+|$)') {
			throw 'A different Terminal.Gui version is already loaded. Start INTUNER in a fresh PowerShell process.'
		}
	}
	if ($PSVersionTable.PSVersion.Major -gt 5) {
		Add-Type -Path $systemCodeDomPath -ErrorAction Stop
		Add-Type -Path $systemManagementPath -ErrorAction Stop
	}
	else { Add-Type -AssemblyName System.Management -ErrorAction Stop }
	Add-Type -Path $nstackPath -ErrorAction Stop
	Add-Type -Path $terminalPath -ErrorAction Stop
	$references = @($terminalPath, $nstackPath)
	if ($PSVersionTable.PSVersion.Major -le 5) {
		$references += @('System.dll', 'System.Core.dll', 'System.Data.dll', 'System.Xml.dll', ([Reflection.Assembly]::Load('netstandard, Version=2.0.0.0, Culture=neutral, PublicKeyToken=cc7b13ffcd2ddd51')).Location)
	}
	else { $references += @(Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' -File | Select-Object -ExpandProperty FullName) }
	# PowerShell 7.6 runs .NET 10; its runtime unifies Terminal.Gui's .NET 8 framework references.
	$compilerParameters = @{}
	if ($PSVersionTable.PSVersion.Major -gt 5) { $compilerParameters.CompilerOptions = @('/nowarn:1701') }
	$bridgeSource = [IO.File]::ReadAllText($bridgePath)
	if ((Get-FileHash -LiteralPath $bridgePath -Algorithm SHA256 -ErrorAction Stop).Hash -ne $sourceHash) {
		throw 'The Terminal.Gui bridge changed while loading. Start INTUNER again.'
	}
	if (-not $bridgeSource.Contains('namespace Intuner.TerminalGui')) {
		throw 'The Terminal.Gui bridge namespace is missing.'
	}
	$bridgeSource = $bridgeSource.Replace('namespace Intuner.TerminalGui', "namespace $bridgeNamespace")
	Add-Type -TypeDefinition $bridgeSource -ReferencedAssemblies $references @compilerParameters -ErrorAction Stop
	Initialize-IntunerTerminalGui
}

function ConvertTo-IntunerTerminalGuiTable {
	<#
	.SYNOPSIS
		Projects structured lookup rows into a native table.
	.DESCRIPTION
		Keeps every supplied record and column, independent of terminal size. Display strings do not replace the original Graph objects.
	.PARAMETER rows
		Structured rows already loaded by a feature.
	.PARAMETER property
		Column names in display order.
	.EXAMPLE
		ConvertTo-IntunerTerminalGuiTable -Rows @([pscustomobject]@{ Name = 'PC-1' }) -Property Name

		Creates a one-row native table.
	.EXAMPLE
		Get-Help ConvertTo-IntunerTerminalGuiTable -Full

		Shows projection help.
	.NOTES
		Control characters are removed from display cells, not from source objects.
	.LINK
		https://learn.microsoft.com/dotnet/api/system.data.datatable
	#>
	param([AllowEmptyCollection()][object[]]$rows, [Parameter(Mandatory)][string[]]$property)
	$table = [System.Data.DataTable]::new()
	foreach ($name in $property) { [void]$table.Columns.Add($name, [string]) }
	foreach ($row in $rows) {
		$values = @($property | ForEach-Object { ([string]$row.$_) -replace '[\x00-\x1f\x7f]', ' ' })
		[void]$table.Rows.Add([object[]]$values)
	}
	return ,$table
}

function Get-IntunerMenuHelp {
	<#
	.SYNOPSIS
		Builds local contextual help for a menu option.
	.DESCRIPTION
		Describes the selected workflow and its Graph requirements without connecting to Graph.
	.PARAMETER view
		Current menu breadcrumb.
	.PARAMETER option
		Structured menu option with a key and label.
	.EXAMPLE
		Get-IntunerMenuHelp -View 'Main Menu' -Option @{ Key = 'S'; Text = 'Settings' }

		Describes the local settings menu.
	.EXAMPLE
		Get-Help Get-IntunerMenuHelp -Full

		Shows the helper documentation.
	.NOTES
		Scopes for category-dependent workflows are derived from their local definitions.
	.LINK
		https://learn.microsoft.com/graph/permissions-reference
	#>
	param([Parameter(Mandatory)][string]$view, [Parameter(Mandatory)]$option)

	$text = [string]$option.Text
	$description = ''
	$requirement = 'No authentication or live tenant is required.'
	$scopes = @()
	$scopeNote = ''
	if ($view -eq 'Main Menu') {
		switch ([string]$option.Key) {
			'1' { $description = 'Search inventory by category, or open device and user lookup.'; $scopeNote = 'Depend on the selected workflow.' }
			'2' { $description = 'Browse application, device, policy and script reports.'; $scopeNote = 'Depend on the report selected.' }
			'3' { $description = 'Search available Settings Catalog definitions and their metadata.'; $scopes = $script:policyReportScopes }
			'4' { $description = 'Explore Intune audit events and administrative changes.'; $scopes = $script:auditHistoryScopes }
			'A' { $description = 'View application information and Graph permissions. Optional permission and reconnect actions require authentication.' }
			'S' { $description = 'Change the theme, timing, data status and notification preferences.' }
			'H' { $description = 'View the Intune service health overview and issues.'; $scopes = $script:serviceHealthScopes; $scopeNote = 'An authorized service-health role is also required.' }
			'N' { $description = 'Browse Microsoft Intune production and development news.' }
			'E' { $description = 'Exit, with an option to disconnect an existing Graph session.' }
		}
		if ([string]$option.Key -in @('1', '2', '3', '4', 'H')) { $requirement = 'Authentication and a live tenant are required.' }
	}
	elseif ($view -eq 'Intune News') {
		$description = if ($option.Key -eq 'P') { 'Open Microsoft Intune production news in a browser.' } else { 'Open Microsoft Intune features in development in a browser.' }
	}
	elseif ($view -in @('Search', 'Global Search')) {
		$description = if ($option.Key -eq '9') { 'Find a user and inspect the profile and related data.' }
			elseif ($option.Key -eq 'M') { 'Choose multiple inventory categories to search.' }
			elseif ($option.Key -eq '0') { 'Search all available inventory categories.' }
			else { 'Search the selected Intune inventory category by name.' }
		$categories = @(Get-IntunerSearchCategories)
		if ($option.Key -eq '9') { $scopes = $script:userLookupScopes; $scopeNote = 'Related device data may require additional device permissions.' }
		elseif ($option.Key -eq 'M') { $scopeNote = 'Depend on the categories selected.' }
		else { $scopes = @($categories | Where-Object { $option.Key -eq '0' -or $_.Name -eq $text } | ForEach-Object { $_.Scopes } | Sort-Object -Unique) }
		$requirement = 'Authentication and a live tenant are required for the search.'
	}
	elseif ($view -eq 'Reports -> Hygiene Scanner') {
		$description = 'Review findings for {0}. The scan does not modify or delete objects.' -f $text.ToLowerInvariant()
		$check = @(Get-IntunerHygieneChecks | Where-Object { $_.Name -eq $text } | Select-Object -First 1)
		if ($check.Count) {
			$scopes = @(Get-IntunerSearchCategories | Where-Object { $_.Name -in $check[0].Categories } | ForEach-Object { $_.Scopes })
			if ($check[0].Id -eq 5) { $scopes += $script:appAuditScopes }
			$scopes = @($scopes | Sort-Object -Unique)
		}
		$requirement = 'Authentication and a live tenant are required for the scan.'
	}
	elseif ($view -eq 'Audit Log') {
		$description = 'Query Intune audit events for {0}. Results depend on retention and RBAC.' -f $text.ToLowerInvariant()
		$scopes = $script:auditHistoryScopes
		$requirement = 'Authentication and a live tenant are required for the query.'
	}
	elseif ($view -like 'Reports -> *') {
		$requirement = 'Authentication and a live tenant are required for reports.'
		if ($view -eq 'Reports -> Report Categories') {
			$description = 'Browse {0} reports.' -f $text.ToLowerInvariant()
			$scopeNote = 'Depend on the report selected.'
		}
		elseif ($view -like '*Platform selection') {
			$description = if ($text -eq 'Multiple platforms') { 'Choose multiple platforms for this report.' } else { 'Run this report for {0}.' -f $text }
			if ($view -like '*App overview and assignment audit*') { $scopes = @($script:appReportScopes + $script:deviceReportScopes) }
			elseif ($view -like '*Compliance policies*') { $scopes = @($script:policyReportScopes + $script:deviceReportScopes) }
			else { $scopes = $script:deviceReportScopes }
		}
		elseif ($view -like '*View selection') {
			$description = if ($text -eq 'Default view') { 'Show the standard sync-age buckets.' } else { 'Show devices older than a chosen sync-age threshold.' }
			$scopes = $script:deviceReportScopes
		}
		elseif ($view -eq 'Reports -> Devices') {
			$descriptions = @{
				'Device Compliance' = 'Summarize device compliance and optionally inspect policy causes.'
				'OS Versions' = 'Summarize managed-device operating system versions.'
				'Hardware Models' = 'Summarize managed devices by manufacturer and model.'
				'Device Sync Age' = 'Group devices by last sync age or use a custom threshold.'
				'Enrollment-Age' = 'Summarize device enrollment age by platform.'
				'Duplicated devices' = 'Find devices sharing a serial number.'
				'Battery Capacity' = 'Review Windows device battery capacity.'
				'Primary user - none' = 'Find Windows devices without a primary user.'
				'Primary user - mismatches' = 'Find devices whose primary user differs from the last signed-in user.'
			}
			$description = $descriptions[$text]
			$scopes = $script:deviceReportScopes
			if ($text -eq 'Device Compliance') { $scopeNote = 'The policy drill-down also requires DeviceManagementConfiguration.Read.All.' }
		}
		elseif ($view -eq 'Reports -> Policies') {
			$description = 'Review compliance policies and their device status.'
			$scopes = @($script:policyReportScopes + $script:deviceReportScopes)
		}
		elseif ($view -eq 'Reports -> Scripts') {
			$description = switch ($text) {
				'Remediations' { 'Review Windows remediation assignments and execution results.' }
				'Remediation failures' { 'Review failed Windows remediation results.' }
				'Platform scripts' { 'Review Windows platform script assignments and results.' }
			}
			$scopes = $script:scriptReportScopes
		}
		elseif ($view -eq 'Reports -> Applications') {
			$description = switch ($text) {
				'Deployment Health' { 'Review application deployment health.' }
				'App overview and assignment audit' { 'Review applications by platform and optionally audit assignments.' }
				'App updates - Windows only' { 'Review available Windows application updates.' }
			}
			$scopes = @($script:appReportScopes)
			if ($text -ne 'Deployment Health') { $scopes += $script:deviceReportScopes }
			if ($text -eq 'App overview and assignment audit') { $scopeNote = 'Assignment audit additionally requires Group.Read.All and DeviceManagementConfiguration.Read.All.' }
		}
	}
	if (-not $description) { $description = 'Contextual help is not available for this option.'; $requirement = 'Requirements are unavailable.' }
	$lines = @($text, '', $description, '', $requirement)
	if ($scopes.Count) { $lines += '', ('Graph scopes: {0}' -f (@($scopes | Sort-Object -Unique) -join ', ')) }
	if ($scopeNote) { $lines += '', ('Graph scopes: {0}' -f $scopeNote) }
	$lines += '', ('Shortcut: {0}' -f $option.Key)
	return $lines -join [Environment]::NewLine
}

function Get-IntunerTerminalGuiScreen {
	<#
	.SYNOPSIS
		Projects the existing view buffer into native controls.
	.DESCRIPTION
		Uses structured table blocks and menu options rather than parsing rendered console tables. Report notices appear below tables; other diagnostics retain their native text views.
	.PARAMETER prompt
		Current workflow prompt.
	.PARAMETER singleKey
		Use immediate contextual shortcuts instead of editable text.
	.PARAMETER idleTimeoutSeconds
		Return IDLE after this many seconds without input; zero disables the timeout.
		.PARAMETER liveFilter
		Filter the first displayed table as the input changes.
		.PARAMETER initialInputText
		Prefill the editable input field.
	.EXAMPLE
		Get-IntunerTerminalGuiScreen -Prompt 'Enter hostname: '

		Creates the current native screen model.
	.EXAMPLE
		Get-Help Get-IntunerTerminalGuiScreen -Full

		Shows backend projection help.
	.NOTES
		This adapter performs no Graph calls and never changes the loaded records.
	.LINK
		https://gui-cs.github.io/Terminal.GuiV1Docs/
	#>
	param([string]$prompt = '', [switch]$singleKey, [int]$idleTimeoutSeconds = 0, [switch]$liveFilter, [string]$initialInputText = '')
	$screen = $script:irTerminalGuiScreenType::new()
	$screen.Header = 'Version: {0} | Tenant: {1}' -f $script:intunerVersion, $script:irTenantDisplayName
	$screen.TenantHasHealthIssues = $script:irCurrentServiceHealthState -eq 'Issues' -and
		-not [string]::IsNullOrWhiteSpace([string]$script:irTenantHeaderId) -and $script:irTenantHeaderId -eq $script:irServiceHealthTenantId
	$screen.View = $script:irUiView
	$screen.Theme = $script:irTheme
	$screen.SelectedTab = $script:irUiSelectedTab
	$script:irUiSelectedTab = ''
	$screen.TextAboveTables = $script:irUiView -eq 'About'
	$screen.Prompt = if ($prompt -and $script:irUiPromptSegments.Count) { @($script:irUiPromptSegments | ForEach-Object { $_.Text }) -join '' } else { $prompt }
	$screen.SingleKey = $singleKey.IsPresent
	$screen.EditableReload = -not $singleKey -and $script:irUiView -eq 'Users' -and @($script:irUiActions | Where-Object { $_.Key -eq 'R' }).Count -gt 0
	$screen.IdleTimeoutSeconds = $idleTimeoutSeconds
	$screen.LiveFilter = $liveFilter.IsPresent
	$screen.InitialInputText = $initialInputText
	$screen.ShowTimings = [bool]$script:irShowTimings
	$screen.ShowDataStatus = [bool]$script:irShowDataStatus
	$statusParts = [System.Collections.Generic.List[string]]::new()
	if ($script:irShowTimings -and $null -ne $script:irUiLastLoadDurationSeconds -and $script:irUiLastLoadView -eq $script:irUiView) {
		$statusParts.Add(('Last data operation: {0:N1} ms' -f ($script:irUiLastLoadDurationSeconds * 1000)))
	}
	if ($script:irShowDataStatus -and $null -ne $script:irUiCachedDataOldestUtc -and $script:irUiCachedDataView -and
		($script:irUiView -eq $script:irUiCachedDataView -or $script:irUiView.StartsWith($script:irUiCachedDataView + ' -> '))) {
		$statusParts.Add(('Oldest cached data: {0}' -f $script:irUiCachedDataOldestUtc.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss')))
	}
	$screen.Timing = $statusParts -join ' | '
	$text = [System.Collections.Generic.List[string]]::new()
	$styledLines = [System.Collections.Generic.List[object]]::new()
	$headings = [System.Collections.Generic.List[string]]::new()
	$grids = [System.Collections.Generic.List[object]]::new()
	$counts = [System.Collections.Generic.List[object]]::new()
	$noticeCount = 0
	$tableCaption = ''
	$countCaption = ''
	$countActivateEnter = $false
	$structuredMenu = $script:irUiView -ne 'Main Menu' -and $script:irUiMenuOptions.Count -gt 0
	$viewParts = @($script:irUiView -split ' -> ')
	$reportTitle = if ($viewParts.Count -ge 3 -and $viewParts[0] -eq 'Reports' -and $viewParts[1] -in @('Applications', 'Devices', 'Policies', 'Scripts')) { $viewParts[2] } else { '' }
	$platformDeviceCounts = $viewParts.Count -eq 4 -and $viewParts[0] -eq 'Reports' -and $viewParts[1] -eq 'Devices' -and $reportTitle -in @('Device Compliance', 'Device Sync Age')
	$inlineReportText = [bool]$reportTitle -and -not $structuredMenu
	$screen.TextBelowTables = $inlineReportText
	$menuRows = [System.Collections.Generic.List[object]]::new()
	$menuKeys = [System.Collections.Generic.List[string]]::new()
	$menuColors = [System.Collections.Generic.List[string]]::new()
	$menuHelp = [System.Collections.Generic.List[string]]::new()
	$menuByLine = @{}
	if ($structuredMenu) {
		foreach ($option in $script:irUiMenuOptions) { $menuByLine[[int]$option.LineIndex] = $option }
	}
	$appendCounts = {
		if ($counts.Count -eq 0) { return }
		$grid = $script:irTerminalGuiGridType::new()
		$caption = if ($countCaption) { $countCaption.Trim() } else { 'Counts' }
		if ($viewParts.Count -ge 4 -and $script:irUiView -like 'Reports -> Applications -> App overview and assignment audit -> *' -and $viewParts[3] -ne 'Assignment audit') {
			$grid.Title = '{0} ({1})' -f $caption, $counts[0].Count
		}
		elseif (($platformDeviceCounts -or $script:irUiView -like 'Reports -> Devices -> Enrollment-Age -> *') -and $caption -match '^(?<platform>.+) devices$') {
			$grid.Title = '{0} ({1})' -f $Matches.platform, $counts[0].Count
			$grid.PreserveTabTitleOnFilter = $platformDeviceCounts
		}
		elseif ($script:irUiView -eq 'Reports -> Devices -> Battery -> Windows') {
			$grid.Title = 'Battery Capacity'
		}
		elseif ($script:irUiView -like 'Reports -> Scripts -> Remediations -> *') {
			$grid.Title = $reportTitle
		}
		else {
			$grid.Title = if ($reportTitle) { '{0} - {1}' -f $reportTitle, $caption } else { '{0}: {1}' -f ($grids.Count + 1), $caption }
		}
		$grid.Data = ConvertTo-IntunerTerminalGuiTable -Rows $counts.ToArray() -Property @('Result', 'Count', 'Percent')
		$grid.ActivateEnter = $countActivateEnter
		$grids.Add($grid)
		$counts.Clear()
		$countActivateEnter = $false
	}
	for ($lineIndex = 0; $lineIndex -lt $script:irUiLines.Count; $lineIndex++) {
		$block = $script:irUiLines[$lineIndex]
		if ($structuredMenu -and $menuByLine.ContainsKey($lineIndex)) {
			$option = $menuByLine[$lineIndex]
			$label = [string]$option.Text
			if (-not [string]::IsNullOrWhiteSpace([string]$option.Alert)) { $label += ' ' + [string]$option.Alert }
			$menuRows.Add([pscustomobject]@{ Key = '[{0}]' -f $option.Key; Option = $label })
			$menuKeys.Add([string]$option.Key)
			$menuColors.Add('White')
			$menuHelp.Add((Get-IntunerMenuHelp -View $script:irUiView -Option $option))
			continue
		}
		if ($block -is [pscustomobject] -and $block.Kind -eq 'Table') {
			if ($block.Writer -ne 'Write-IntunerReportCount') { & $appendCounts }
			switch ($block.Writer) {
				'Write-IntunerCountHeader' {
					if ($platformDeviceCounts -or $script:irUiView -like 'Reports -> Devices -> Enrollment-Age -> *') {
						$countCaption = [string]$block.Parameters.itemName
					}
					elseif ($viewParts.Count -ge 4 -and $script:irUiView -like 'Reports -> Applications -> App overview and assignment audit -> *' -and $viewParts[3] -ne 'Assignment audit') {
						$countCaption = [string]$block.Parameters.itemName
					}
				}
				'Write-IntunerReportCount' {
					if ($counts.Count -eq 0 -and -not $countCaption) { $countCaption = $tableCaption }
					$parameters = $block.Parameters
					if ($parameters.activateEnter) { $countActivateEnter = $true }
					$percent = if ($parameters.total -gt 0) { 100.0 * $parameters.count / $parameters.total } else { 0.0 }
					$counts.Add([pscustomobject]@{ Result = $parameters.label; Count = $parameters.count; Percent = ('{0:N2}%' -f $percent) })
				}
				{ $_ -in @('Write-IntunerTable', 'Write-IntunerSearchMatch', 'Write-IntunerCatalogSearchResults') } {
					$grid = $script:irTerminalGuiGridType::new()
					$selection = $prompt -in @('Select a device number: ', 'Select a user number: ')
					$caption = if ($prompt -eq 'Select a device number: ') { 'Matching devices' } elseif ($prompt -eq 'Select a user number: ') { 'Matching users' } elseif ($tableCaption) { $tableCaption.Trim() } else { 'Results' }
					$grid.Title = if ($block.Parameters.ContainsKey('tabTitle') -and $block.Parameters.tabTitle) {
						[string]$block.Parameters.tabTitle
					} elseif ($script:irUiView -eq 'About') {
						'Overview'
					} elseif ($script:irUiView -eq 'Intune Service Health') {
						'Recent issues'
					} elseif ($block.Writer -eq 'Write-IntunerCatalogSearchResults' -and $viewParts.Count -ge 2 -and $viewParts[0] -eq 'Settings Catalog') {
						$catalogRowCount = @($block.Parameters.rows).Count
						'{0} ({1})' -f $viewParts[1], $catalogRowCount
					} elseif ($reportTitle) {
						'{0} - {1}' -f $reportTitle, $caption
					} else {
						if (@($grids | Where-Object { $_.Title -eq $caption }).Count) { '{0} {1}' -f $caption, ($grids.Count + 1) } else { $caption }
					}
					$properties = switch ($block.Writer) {
						'Write-IntunerSearchMatch' { @('Number', 'Name', 'UPN', 'State') }
						'Write-IntunerCatalogSearchResults' { @('Rank', 'Name', 'Category', 'Id') }
						default { $block.Parameters.property }
					}
					$grid.Data = ConvertTo-IntunerTerminalGuiTable -Rows $block.Parameters.rows -Property $properties
					$grid.PreserveTabTitleOnFilter = $viewParts.Count -eq 4 -and $script:irUiView -like 'Reports -> Policies -> Compliance Policies -> *'
					$grid.ActivateEnter = [bool]$block.Parameters.activateEnter
					if ($block.Writer -eq 'Write-IntunerSearchMatch') {
						$grid.SearchTerms = @([string]$block.Parameters.SearchTerm)
						$grid.SearchColumns = @('Name', 'UPN')
						$grid.SearchWildcard = $true
					}
					elseif ($block.Writer -eq 'Write-IntunerCatalogSearchResults') {
						$grid.SearchTerms = @($block.Parameters.QueryTerms | ForEach-Object { [string]$_.Text })
						$grid.SearchColumns = @('Name', 'Category')
						$grid.SearchWildcard = $true
					}
					elseif ($block.Parameters.ContainsKey('searchTerms')) {
						$grid.SearchTerms = @($block.Parameters.searchTerms)
						$grid.SearchWildcard = [bool]$block.Parameters.searchWildcard -or $prompt -eq 'Select a device number: '
					}
					elseif ($block.Parameters.ContainsKey('searchTerm')) {
						$grid.SearchTerms = @(([string]$block.Parameters.searchTerm).Trim())
						$grid.SearchWildcard = [bool]$block.Parameters.searchWildcard -or $prompt -eq 'Select a device number: '
					}
					if ($block.Writer -eq 'Write-IntunerCatalogSearchResults') {
						$grid.DetailData = ConvertTo-IntunerTerminalGuiTable -Rows $block.Parameters.rows -Property @('Rank', 'Name', 'Category', 'Type', 'Description', 'Id')
					}
					if ($block.Parameters.ContainsKey('emptyMessage')) { $grid.EmptyMessage = [string]$block.Parameters.emptyMessage }
					$grid.ActivateNumber = $selection -or $script:irUiView -eq 'Settings'
					if ($block.Writer -eq 'Write-IntunerCatalogSearchResults') {
						$grid.DetailLinkUrls = @($block.Parameters.rows | ForEach-Object {
							'https://learn.microsoft.com/graph/api/resources/intune-deviceconfig-devicemanagementconfigurationsettingdefinition?view=graph-rest-beta'
						})
					}
					if ($block.Parameters.ContainsKey('linkColumn')) { $grid.LinkColumn = [string]$block.Parameters.linkColumn }
					if ($block.Parameters.ContainsKey('linkUrls')) { $grid.LinkUrls = @($block.Parameters.linkUrls) }
					$grids.Add($grid)
				}
				default { throw ('Unsupported native table writer: {0}' -f $block.Writer) }
			}
		}
		elseif ($block -is [pscustomobject] -and $block.Kind -eq 'Separator') { & $appendCounts; $text.Add('----------------------------------------') }
		else {
			& $appendCounts
			$line = @($block | ForEach-Object { $_.Text }) -join ''
			if ($structuredMenu) {
				$menuRows.Add([pscustomobject]@{ Key = ''; Option = $line })
				$menuKeys.Add('')
				$lineColor = @($block | Where-Object { $_.Text -and $_.Color -in @('Cyan', 'Yellow', 'Red') } | Select-Object -First 1)
				$menuColors.Add($(if ($lineColor.Count) { [string]$lineColor[0].Color } else { 'White' }))
				$menuHelp.Add('')
				if (@($block | Where-Object { $_.Color -in @('Yellow', 'Red') }).Count) { $noticeCount++ }
				continue
			}
			$text.Add($line)
			$styled = $script:irTerminalGuiStyledLineType::new()
			$styled.Text = $line
			$styled.Segments = @($block | ForEach-Object { [string]$_.Text })
			$styled.Colors = @($block | ForEach-Object { [string]$_.Color })
			$styled.Backgrounds = @($block | ForEach-Object { [string]$_.Background })
			$styledLines.Add($styled)
			if (-not [string]::IsNullOrWhiteSpace($line) -and @($block | Where-Object { $_.Text -and $_.Color -ne 'Cyan' }).Count -eq 0) {
				$headings.Add($line.Trim())
			}
			if (-not [string]::IsNullOrWhiteSpace($line)) { $tableCaption = $line }
			if (@($block | Where-Object { $_.Color -in @('Yellow', 'Red') }).Count) { $noticeCount++ }
		}
	}
	& $appendCounts
	if ($script:irUiCurrentLine.Count) { $text.Add((@($script:irUiCurrentLine | ForEach-Object { $_.Text }) -join '')) }
	$screen.Text = $text -join [Environment]::NewLine
	$screen.StyledLines = $styledLines.ToArray()
	$screen.Headings = $headings.ToArray()
	$diagnosticTab = if ($structuredMenu) { 'Menu' } elseif ($screen.TextAboveTables -and $grids.Count) { 'Overview' } elseif ($inlineReportText) { '{0} ({1})' -f $reportTitle, $(if ($grids.Count) { $grids[0].Data.Rows.Count } else { 0 }) } elseif (@($grids | Where-Object { $_.Title -in @('Default View', 'Profile') }).Count) { 'Diagnostics' } elseif ($script:irUiView -eq 'Intune Service Health') { 'Overall Status' } else { 'Results' }
	$screen.Notice = if ($script:irUiNotice) {
		if ($noticeCount) { '{0} | {1} warning/error line(s) - review {2}' -f $script:irUiNotice, $noticeCount, $diagnosticTab }
		else { $script:irUiNotice }
	}
	elseif ($noticeCount) { '{0} warning/error line(s) - review {1}' -f $noticeCount, $diagnosticTab }
	else { '' }
	$screen.Grids = $grids.ToArray()
	if ($script:irUiView -eq 'Intune Service Health') {
		foreach ($grid in $screen.Grids) { $grid.Title = '{0} ({1})' -f $grid.Title, $grid.Data.Rows.Count }
	}
	if ($structuredMenu) {
		$menuGrid = $script:irTerminalGuiGridType::new()
		$menuGrid.Title = 'Menu'
		$menuGrid.Data = ConvertTo-IntunerTerminalGuiTable -Rows $menuRows.ToArray() -Property @('Key', 'Option')
		$menuGrid.ActivateMenu = $true
		$menuGrid.SkipMenuLabels = $true
		$menuGrid.MenuKeys = $menuKeys.ToArray()
		$menuGrid.MenuTextColors = $menuColors.ToArray()
		$menuGrid.MenuHelp = $menuHelp.ToArray()
		$screen.Grids = @($menuGrid) + @($screen.Grids)
	}
	if ($script:irUiView -eq 'Main Menu' -and $script:irUiMenuOptions.Count -gt 0) {
		$menuRows = @($script:irUiMenuOptions | ForEach-Object {
			if ($_.Spacer) {
				[pscustomobject]@{ Key = ''; Option = '' }
			}
			else {
				[pscustomobject]@{ Key = '[{0}]' -f $_.Key; Option = [string]$_.Text }
			}
		})
		$menuGrid = $script:irTerminalGuiGridType::new()
		$menuGrid.Title = 'Menu'
		$menuGrid.Data = ConvertTo-IntunerTerminalGuiTable -Rows $menuRows -Property @('Key', 'Option')
		$menuGrid.ActivateMenu = $true
		$menuGrid.SkipMenuLabels = $true
		$menuGrid.MenuKeys = @($script:irUiMenuOptions | ForEach-Object { if ($_.Spacer) { '' } else { [string]$_.Key } })
		$menuGrid.MenuHelp = @($script:irUiMenuOptions | ForEach-Object { if ($_.Spacer) { '' } else { Get-IntunerMenuHelp -View $script:irUiView -Option $_ } })
		$screen.Grids = @($menuGrid) + @($screen.Grids)
	}
	$isDataView = $script:irUiView -match '^(Search|Global Search|Settings Catalog|Reports ->|Devices|Users|Audit Log ->|Intune Service Health)'
	if ($isDataView -and -not $structuredMenu -and $screen.Grids.Count -gt 0 -and @($screen.Grids | Where-Object { $_.ActivateMenu }).Count -eq 0) {
		foreach ($grid in $screen.Grids) {
			if ($grid.Title -ne 'Profile' -and -not ($script:irUiView -eq 'Reports -> Devices -> Battery -> Windows' -and $grid.Title -eq 'Battery Capacity') -and $grid.Title -notmatch '\(\d+(?: apps)?\)$') { $grid.Title = '{0} ({1})' -f $grid.Title, $grid.Data.Rows.Count }
		}
		if ($singleKey) { $screen.LiveFilter = $true }
		elseif (-not $liveFilter -and @($screen.Grids | Where-Object { $_.ActivateNumber }).Count -gt 0) {
			$screen.LiveFilter = $true
			$screen.SeparateLiveFilter = $true
		}
	}
	$numberedActions = @(Get-IntunerNumberedActions -Actions $script:irUiActions.ToArray())
	$orderedActions = @($numberedActions | Where-Object Group -eq 'Shared' | Sort-Object { @('R', 'C', 'S').IndexOf([string]$_.Key) }) + @($numberedActions | Where-Object Group -ne 'Shared')
	$screen.Shortcuts = @(foreach ($action in $orderedActions) {
		$shortcut = $script:irTerminalGuiShortcutType::new()
		$shortcut.Key = $action.Key
		$shortcut.Action = $action.OriginalKey
		$shortcut.Text = $action.Text
		$shortcut.Group = $action.Group
		$shortcut
	})
	if ($singleKey -and $screen.Shortcuts.Count -gt 0 -and $screen.Prompt -match '^Press ') {
		$enterHint = [regex]::Match($screen.Prompt, '(?i)\bENTER\s+(?:to|for)\s+([^,:;]+)')
		$screen.Prompt = if ($enterHint.Success -and $enterHint.Groups[1].Value.Trim() -ne 'return') {
			'Enter: {0}' -f $enterHint.Groups[1].Value.Trim()
		} else { '' }
	}
	$usedGridTitles = @{}
	foreach ($grid in $screen.Grids) {
		$baseTitle = [string]$grid.Title
		if ([string]::IsNullOrWhiteSpace($baseTitle)) { $baseTitle = 'Results' }
		$title = $baseTitle
		$suffix = 2
		while ($usedGridTitles.ContainsKey($title)) {
			$title = '{0} ({1})' -f $baseTitle, $suffix
			$suffix++
		}
		$usedGridTitles[$title] = $true
		$grid.Title = $title
	}
	return $screen
}

function Start-IntunerTerminalGui {
	<#
	.SYNOPSIS
		Starts the native application session.
	.DESCRIPTION
		Checks the interactive terminal and loads the pinned bridge before taking terminal ownership.
	.EXAMPLE
		Start-IntunerTerminalGui

		Starts the native session.
	.EXAMPLE
		Get-Help Start-IntunerTerminalGui -Full

		Shows native startup help.
	.NOTES
		The caller must dispose the session on exit.
	.LINK
		https://gui-cs.github.io/Terminal.GuiV1Docs/
	#>
	Initialize-IntunerTerminalGui
	if ([Console]::IsInputRedirected) { throw 'Terminal.Gui requires an interactive terminal.' }
	$script:irTerminalGuiSession = $script:irTerminalGuiSessionType::new()
	$script:irTerminalGuiActive = $true
}

function Invoke-IntunerTerminalGuiConsoleAction {
	<#
	.SYNOPSIS
		Temporarily releases the terminal for an interactive console operation.
	.DESCRIPTION
		Stops the native session while the action runs, then starts a new session even if the action fails. Buffered application state is retained.
	.PARAMETER action
		Console operation to execute on the calling PowerShell runspace.
	.EXAMPLE
		Invoke-IntunerTerminalGuiConsoleAction -Action { Connect-MgGraph -Scopes 'User.Read' }

		Lets the Graph authentication provider use the terminal.
	.EXAMPLE
		Get-Help Invoke-IntunerTerminalGuiConsoleAction -Full

		Shows terminal ownership help.
	.NOTES
		When the native session is not active, executes the action directly.
	.LINK
		https://gui-cs.github.io/Terminal.GuiV1Docs/
	#>
	param([Parameter(Mandatory)][scriptblock]$action)
	if (-not $script:irTerminalGuiActive) { return (& $action) }
	$session = $script:irTerminalGuiSession
	$script:irTerminalGuiSession = $null
	$session.Dispose()
	try { return (& $action) }
	finally {
		$script:irTerminalGuiSession = $script:irTerminalGuiSessionType::new()
	}
}
