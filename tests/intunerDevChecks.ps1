#requires -Version 5.1

# BRWI edits: exclude archived files and cover tenant header and Windows app update behavior.

[CmdletBinding()]
param(
	[switch]$FullTestSuite,
	[switch]$SearchPageBenchmark,
	[switch]$DeviceLookupPageBenchmark,
	[switch]$LookupAuditPageBenchmark,
	[string]$BenchmarkDeviceId,
	[string]$BenchmarkAppId,
	[string]$BenchmarkEntraDeviceId,
	[string]$BenchmarkUserId
)

# INTUNER offline checks: validate syntax and recurring project conventions without running the app or connecting to Graph.
$ErrorActionPreference = 'Stop'
$irProjectPath = Split-Path -Parent $PSScriptRoot
$irSourcePath = Join-Path $irProjectPath 'src'
$appPath = Join-Path $irSourcePath 'intuner.ps1'
$failures = [System.Collections.Generic.List[string]]::new()
$irSearchBenchmark = [scriptblock]::Create(@'
$categories = @(Get-IntunerSearchCategories)
$requiredScopes = @($categories | ForEach-Object { $_.Scopes } | Sort-Object -Unique)
if (-not (Test-GraphAccess -RequiredScopes $requiredScopes -NoWaitOnMissingScopes)) {
	throw 'Search page benchmark requires an existing Graph connection with all Global Search scopes.'
}
foreach ($category in $categories) {
	foreach ($endpoint in $category.Endpoints) {
		$properties = if ($endpoint.SearchProperties) { @($endpoint.SearchProperties) } else { @($endpoint.Property) }
		$select = (@('id') + @($properties | Select-Object -Unique)) -join ','
		foreach ($pageSize in @('default', '100')) {
			$url = '/{0}?$select={1}' -f $endpoint.Path, $select
			if ($pageSize -ne 'default') { $url += '&$top=' + $pageSize }
			$metrics = @{}
			$sample = @{ Items = 0 }
			$timer = [System.Diagnostics.Stopwatch]::StartNew()
			$source = @(Get-IntunerBatchCollections -Collections @(@{ Url = $url }) -Metrics $metrics -OnPage { param($request, $items) $sample.Items += @($items).Count })
			$timer.Stop()
			[pscustomobject]@{
				Category = $category.Name; Endpoint = $endpoint.Path; PageSize = $pageSize
				Requests = $metrics.Requests; Pages = $metrics.Pages; Retries = $metrics.Retries
				Throttles = $metrics.Throttles; Items = $sample.Items; ElapsedMs = $timer.ElapsedMilliseconds
				Error = ($source[0].Errors -join '; ')
			}
		}
	}
}
'@)
$irDeviceLookupBenchmark = [scriptblock]::Create(@'
param($DeviceId, $AppId, $EntraDeviceId, $UserId)
if ([string]::IsNullOrWhiteSpace($DeviceId)) { throw 'Device Lookup benchmark requires -BenchmarkDeviceId.' }
$requiredScopes = @(Get-IntunerAssignmentRequiredScopes -AdditionalScopes @($script:deviceLookupScopes + $script:policyReportScopes + $script:appReportScopes + $script:scriptReportScopes))
if (-not (Test-GraphAccess -RequiredScopes $requiredScopes -NoWaitOnMissingScopes)) {
	throw 'Device Lookup benchmark requires an existing Graph connection with the lookup, policy, app, script and assignment scopes.'
}
$device = [uri]::EscapeDataString($DeviceId)
$sources = @(
	@{ Name = 'Managed devices'; ApiVersion = 'v1.0'; Url = '/deviceManagement/managedDevices?$select=id,deviceName,operatingSystem' }
	@{ Name = 'Associated users'; ApiVersion = 'v1.0'; Url = "/deviceManagement/managedDevices/$device/users" }
	@{ Name = 'Compliance states'; ApiVersion = 'v1.0'; Url = "/deviceManagement/managedDevices/$device/deviceCompliancePolicyStates" }
	@{ Name = 'Configuration states'; ApiVersion = 'v1.0'; Url = "/deviceManagement/managedDevices/$device/deviceConfigurationStates" }
	@{ Name = 'Apps'; ApiVersion = 'beta'; Url = '/deviceAppManagement/mobileApps?$select=id,displayName' }
	@{ Name = 'PowerShell scripts'; ApiVersion = 'beta'; Url = '/deviceManagement/deviceManagementScripts?$select=id,displayName' }
	@{ Name = 'Shell scripts'; ApiVersion = 'beta'; Url = '/deviceManagement/deviceShellScripts?$select=id,displayName' }
	@{ Name = 'Remediations'; ApiVersion = 'beta'; Url = '/deviceManagement/deviceHealthScripts?$select=id,displayName' }
)
if ($AppId) {
	$app = [uri]::EscapeDataString($AppId)
	$sources += @{ Name = 'App assignments'; ApiVersion = 'beta'; Url = "/deviceAppManagement/mobileApps/$app/assignments" }
	$sources += @{ Name = 'App device statuses'; ApiVersion = 'beta'; Url = "/deviceAppManagement/mobileApps/$app/deviceStatuses" }
}
if ($EntraDeviceId) {
	$entra = [guid]::Empty
	if (-not [guid]::TryParse($EntraDeviceId, [ref]$entra) -or $entra -eq [guid]::Empty) { throw 'BenchmarkEntraDeviceId must be a nonempty GUID.' }
	$sources += @{ Name = 'Device memberships'; ApiVersion = 'v1.0'; Url = "/devices(deviceId='$entra')/memberOf" }
}
if ($UserId) {
	$user = [uri]::EscapeDataString($UserId)
	$sources += @{ Name = 'User memberships'; ApiVersion = 'v1.0'; Url = "/users/$user/memberOf?`$select=id" }
}
foreach ($source in $sources) {
	foreach ($pageSize in @('default', '100')) {
		$url = $source.Url
		if ($pageSize -ne 'default') { $url += $(if ($url.Contains('?')) { '&' } else { '?' }) + '$top=' + $pageSize }
		$metrics = @{}
		$sample = @{ Items = 0 }
		$timer = [System.Diagnostics.Stopwatch]::StartNew()
		$result = @(Get-IntunerBatchCollections -Collections @(@{ Url = $url }) -ApiVersion $source.ApiVersion -Metrics $metrics -OnPage { param($request, $items) $sample.Items += @($items).Count })
		$timer.Stop()
		[pscustomobject]@{
			Endpoint = $source.Name; PageSize = $pageSize; Requests = $metrics.Requests; Pages = $metrics.Pages
			Retries = $metrics.Retries; Throttles = $metrics.Throttles; Items = $sample.Items; ElapsedMs = $timer.ElapsedMilliseconds
			Error = ($result[0].Errors -join '; ')
		}
	}
}
'@)
$irLookupAuditBenchmark = [scriptblock]::Create(@'
$requiredScopes = @($script:userLookupScopes + $script:auditHistoryScopes | Sort-Object -Unique)
if (-not (Test-GraphAccess -RequiredScopes $requiredScopes -NoWaitOnMissingScopes)) {
	throw 'User Lookup and Audit benchmark requires an existing Graph connection with user and Intune audit read scopes.'
}
$since = [datetimeoffset]::UtcNow.AddDays(-7).ToString('yyyy-MM-ddTHH:mm:ssZ')
$filter = [uri]::EscapeDataString('activityDateTime ge ' + $since)
$sources = @(
	@{ Name = 'User inventory'; Url = '/users?$select=id,displayName,userPrincipalName,mail,mailNickname' }
	@{ Name = 'Intune audit events (7 days)'; Url = ('/deviceManagement/auditEvents?$filter={0}' -f $filter) }
)
foreach ($source in $sources) {
	foreach ($pageSize in @('default', '100')) {
		$url = $source.Url
		if ($pageSize -ne 'default') { $url += '&$top=' + $pageSize }
		$metrics = @{}
		$sample = @{ Items = 0 }
		$timer = [System.Diagnostics.Stopwatch]::StartNew()
		$result = @(Get-IntunerBatchCollections -Collections @(@{ Url = $url }) -ApiVersion 'v1.0' -Metrics $metrics -OnPage { param($request, $items) $sample.Items += @($items).Count })
		$timer.Stop()
		[pscustomobject]@{
			Endpoint = $source.Name; PageSize = $pageSize; Requests = $metrics.Requests; Pages = $metrics.Pages
			Retries = $metrics.Retries; Throttles = $metrics.Throttles; Items = $sample.Items; ElapsedMs = $timer.ElapsedMilliseconds
			Error = ($result[0].Errors -join '; ')
		}
	}
}
'@)

if (-not (Test-Path -LiteralPath $appPath -PathType Leaf)) {
	throw ('INTUNER script not found: {0}' -f $appPath)
}
$moduleFiles = @(Get-ChildItem -LiteralPath $irSourcePath -Filter '*.psm1' -File -Recurse | Where-Object { $_.FullName -notmatch '[\\/]\.old(?:[\\/]|$)' })
$sourceFiles = @((Get-Item -LiteralPath $appPath)) + $moduleFiles
$source = ($sourceFiles | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join [Environment]::NewLine
$functions = @()
foreach ($sourceFile in $sourceFiles) {
	$tokens = $null
	$parseErrors = $null
	$fileAst = [System.Management.Automation.Language.Parser]::ParseFile($sourceFile.FullName, [ref]$tokens, [ref]$parseErrors)
	foreach ($parseError in $parseErrors) {
		$failures.Add(('Syntax error in {0} at line {1}: {2}' -f $sourceFile.Name, $parseError.Extent.StartLineNumber, $parseError.Message))
	}
	$functions += @($fileAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true))
}

$functionBodies = @{}
foreach ($function in $functions) {
	$functionText = $function.Body.Extent.Text
	$functionBodies[$function.Name] = $functionText
	foreach ($tag in @('SYNOPSIS', 'DESCRIPTION', 'EXAMPLE', 'NOTES', 'LINK')) {
		if ($functionText -notmatch ('(?im)^\s*\.' + $tag + '\b')) {
			$failures.Add(('{0} is missing .{1} help.' -f $function.Name, $tag))
		}
	}
	if ([regex]::Matches($functionText, '(?im)^\s*\.EXAMPLE\b').Count -lt 2) {
		$failures.Add(('{0} must include two .EXAMPLE sections.' -f $function.Name))
	}
	$parameterNames = @()
	if ($null -ne $function.Body.ParamBlock) {
		$parameterNames = @($function.Body.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
	}
	foreach ($parameterName in $parameterNames) {
		if ($functionText -notmatch ('(?im)^\s*\.PARAMETER\s+' + [regex]::Escape($parameterName) + '\s*$')) {
			$failures.Add(('{0} is missing help for parameter {1}.' -f $function.Name, $parameterName))
		}
	}
}

try {
	$moduleInfo = Import-Module -Name (Join-Path $irSourcePath 'Intuner.psd1') -Force -PassThru -ErrorAction Stop
	if ($moduleInfo.ExportedCommands.Count -ne 1 -or -not $moduleInfo.ExportedCommands.ContainsKey('Start-Intuner')) {
		throw 'The root module must export only Start-Intuner.'
	}
	$moduleProbe = [scriptblock]::Create(@'
(Get-Command Show-IntunerHeader -CommandType Function -ErrorAction Stop).Name
(Get-Command Write-IntunerMenuOption -CommandType Function -ErrorAction Stop).Name
(Get-Command Connect-IntunerGraph -CommandType Function -ErrorAction Stop).Name
$script:intunerName
$script:intunerDescription
$script:intunerVersion
'@)
	$boundProbe = $moduleInfo.NewBoundScriptBlock($moduleProbe)
	$irProbeResults = @(& $boundProbe)
	$irExpectedMetadata = @(Import-PowerShellDataFile -Path (Join-Path $irSourcePath 'Intuner.psd1'))
	$irModuleVersion = [version]$irExpectedMetadata.ModuleVersion
	$irExpectedVersion = if ($irModuleVersion.Revision -ge 0) { '{0}.{1}.{2:D8}-{3:D6}' -f $irModuleVersion.Major, $irModuleVersion.Minor, $irModuleVersion.Build, $irModuleVersion.Revision } else { $irModuleVersion.ToString() }
	$irExpectedValues = @('Show-IntunerHeader', 'Write-IntunerMenuOption', 'Connect-IntunerGraph', $irExpectedMetadata.PrivateData.Intuner.Name, $irExpectedMetadata.PrivateData.Intuner.Description, $irExpectedVersion)
	if (($irProbeResults -join '|') -ne ($irExpectedValues -join '|')) {
		throw 'The root module cannot resolve helpers or manifest app metadata.'
	}
	$irVersionProbe = [scriptblock]::Create(@'
$versions = @(
	Format-IntunerVersion -ModuleVersion ([version]'0.5.0')
	Format-IntunerVersion -ModuleVersion ([version]'0.4.20261202.1')
	Format-IntunerVersion -ModuleVersion ([version]'0.4.20261202.235959')
)
$invalidRejected = $false
try { Format-IntunerVersion -ModuleVersion ([version]'0.4.20260230.240000') }
catch { $invalidRejected = $true }
if (-not $invalidRejected) { throw 'Invalid build timestamps must be rejected.' }
$versions
'@)
	$irVersions = @(& $moduleInfo.NewBoundScriptBlock($irVersionProbe))
	if (($irVersions -join '|') -ne '0.5.0|0.4.20261202-000001|0.4.20261202-235959') { throw 'Milestone and development versions must retain their intended display format.' }
	$irIsolatedProbe = [scriptblock]::Create("`$command = Get-Command Compare-IntunerAppVersion -CommandType Function; @(`$command.ModuleName, (Compare-IntunerAppVersion -Installed '1.0' -Latest '2.0'))")
	$irIsolatedResults = @(& $moduleInfo.NewBoundScriptBlock($irIsolatedProbe))
	if (($irIsolatedResults -join ',') -ne 'Intuner.AppUpdateData,Outdated') { throw 'App update data helpers must resolve from their isolated module.' }
	$irCsvTestDirectory = Join-Path ([System.IO.Path]::GetTempPath()) ('IntunerCsvTest-{0}' -f [guid]::NewGuid().ToString('N'))
	try {
		$irCsvProbe = [scriptblock]::Create(@'
param($directory)
$tables = @(
	[pscustomobject]@{ Rows = @([pscustomobject]@{ Name = 'Device, One'; Status = 'Ready' }); Property = @('Name', 'Status') }
	[pscustomobject]@{ Rows = @([pscustomobject]@{ Label = 'Compliant'; Count = 2; Total = 4; Percent = 50 }); Property = @('Label', 'Count', 'Total', 'Percent') }
)
Export-IntunerReportCsv -Tables $tables -View 'Reports -> Device Reports' -ExportDirectory $directory -WarningAction Stop
'@)
		$irCsvPaths = @(& $moduleInfo.NewBoundScriptBlock($irCsvProbe) $irCsvTestDirectory)
		if ($irCsvPaths.Count -ne 2) { throw 'CSV export must create one file for each report table.' }
		$irCsvRows = @(Import-Csv -LiteralPath $irCsvPaths[0])
		if ($irCsvRows.Count -ne 1 -or $irCsvRows[0].Name -ne 'Device, One' -or $irCsvRows[0].Status -ne 'Ready') { throw 'CSV export must preserve displayed column names and values.' }
		$irCountCsvRows = @(Import-Csv -LiteralPath $irCsvPaths[1])
		if ($irCountCsvRows.Count -ne 1 -or $irCountCsvRows[0].Count -ne '2' -or $irCountCsvRows[0].Percent -ne '50') { throw 'CSV export must preserve count-summary fields.' }
		$irFormulaProbe = [scriptblock]::Create(@'
param($directory)
$rows = @([pscustomobject]@{ Text = '=1+1'; Number = -3 }, [pscustomobject]@{ Text = " `t@cmd"; Number = 4 }, [pscustomobject]@{ Text = "`nhello"; Number = 5 }, [pscustomobject]@{ Text = 'safe, "quoted"'; Number = 6 }, [pscustomobject]@{ Text = "$([char]0xff1d)1+1"; Number = 7 })
$paths = @(Export-IntunerReportCsv -Tables @([pscustomobject]@{ Rows = $rows; Property = @('Text', 'Number') }) -View 'Formula test' -ExportDirectory $directory)
[pscustomobject]@{ Paths = $paths; Original = $rows[0].Text }
'@)
		$irFormulaResult = & $moduleInfo.NewBoundScriptBlock($irFormulaProbe) $irCsvTestDirectory
		$irFormulaRows = @(Import-Csv -LiteralPath $irFormulaResult.Paths[0])
		if ($irFormulaResult.Original -ne '=1+1' -or $irFormulaRows[0].Text -ne "'=1+1" -or $irFormulaRows[0].Number -ne '-3' -or $irFormulaRows[1].Text -ne "' `t@cmd" -or $irFormulaRows[2].Text -ne "'`nhello" -or $irFormulaRows[3].Text -ne 'safe, "quoted"' -or $irFormulaRows[4].Text -ne "'$([char]0xff1d)1+1") { throw 'CSV must neutralize formula-like text without altering source rows, numeric values or ordinary text.' }
		$irDownloadsProbe = [scriptblock]::Create(@'
param($directory)
function Get-ItemPropertyValue {
	param($LiteralPath, $Name, $ErrorAction)
	if ($LiteralPath -ne 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -or $Name -ne '{374DE290-123F-4565-9164-39C4925E467B}') { throw 'Expected the configured Downloads folder.' }
	return $directory
}
Export-IntunerReportCsv -Tables @([pscustomobject]@{ Rows = @([pscustomobject]@{ Name = 'PC-1' }); Property = @('Name') }) -View 'Reports -> Downloads test' -WarningAction Stop
'@)
		$irDownloadsPaths = @(& $moduleInfo.NewBoundScriptBlock($irDownloadsProbe) $irCsvTestDirectory)
		if ($irDownloadsPaths.Count -ne 1 -or (Split-Path -Parent $irDownloadsPaths[0]) -ne $irCsvTestDirectory -or -not (Test-Path -LiteralPath $irDownloadsPaths[0] -PathType Leaf)) { throw 'CSV exports must be saved directly in the configured Downloads folder without a subfolder.' }
	}
	finally {
		if (Test-Path -LiteralPath $irCsvTestDirectory) { Remove-Item -LiteralPath $irCsvTestDirectory -Recurse -Force }
	}
	$irReportExportProbe = [scriptblock]::Create(@'
$script:irWaitPrompts = [System.Collections.Generic.List[string]]::new()
$script:irWaitAnswers = [System.Collections.Generic.Queue[string]]::new()
$script:irWaitAnswers.Enqueue('C')
$script:irWaitAnswers.Enqueue('ESC')
$script:irWaitAnswers.Enqueue('ESC')
$script:irExportResultText = [System.Collections.Generic.List[string]]::new()
$script:irUiView = 'Reports -> Test Report'
$script:irUiActive = $true
$script:irUiRenderingTable = $false
$script:irUiCurrentLine = [System.Collections.Generic.List[object]]::new()
$script:irUiLineItemIds = [System.Collections.Generic.List[object]]::new()
$script:irUiLines = [System.Collections.Generic.List[object]]::new()
function Read-IntunerInput {
	param([string]$Prompt, [switch]$SingleKey)
	$script:irWaitPrompts.Add($Prompt)
	if ($script:irUiView -like '* -> CSV export') {
		$script:irExportResultText.Add(($script:irUiLines | ForEach-Object { ($_ | ForEach-Object { $_.Text }) -join '' }) -join "`n")
		if ($script:irUiPageIndex -ne 0) { throw 'Export results must start on the first page.' }
	}
	return $script:irWaitAnswers.Dequeue()
}
function Export-IntunerReportCsv {
	param([object[]]$Tables, [string]$View)
	if ($script:irExportShouldFail) { throw 'Test export access denied.' }
	$script:irWaitExportView = $View
	$script:irWaitExportTables = @($Tables)
	return 'test.csv'
}
Invoke-IntunerReport -Action {
	Write-IntunerReportCount -Label 'Compliant' -Count 2 -Total 4
	Write-IntunerTable -Rows @([pscustomobject]@{ Device = 'PC-1'; Status = 'Ready' }) -Property @('Device', 'Status')
	$script:irUiPageIndex = 5
	$irOriginalLines = $script:irUiLines
	Wait-IntunerReport -ReturnMenu 'Device Reports'
	if ($script:irUiPageIndex -ne 5 -or $script:irUiView -ne 'Reports -> Test Report' -or -not [object]::ReferenceEquals($irOriginalLines, $script:irUiLines)) { throw 'Export must restore the report page and content.' }
}
$script:irExportShouldFail = $true
$script:irWaitAnswers.Enqueue('ESC')
Invoke-IntunerReportCsvExport -Tables @([pscustomobject]@{ Rows = @(); Property = @('Name') }) -View 'Reports -> Test Report'
if ($script:irExportResultText.Count -ne 2 -or $script:irExportResultText[0] -notmatch 'CSV export complete: 1 file\(s\)' -or $script:irExportResultText[0] -notmatch 'test.csv' -or $script:irExportResultText[1] -notmatch 'CSV export failed: Test export access denied') { throw 'Export results must visibly show saved paths and errors before returning.' }
[pscustomobject]@{ Prompts = @($script:irWaitPrompts.ToArray()); View = $script:irWaitExportView; Tables = @($script:irWaitExportTables) }
'@)
	$irReportExportResults = @(& $moduleInfo.NewBoundScriptBlock($irReportExportProbe))
	if ($irReportExportResults.Count -ne 1 -or $irReportExportResults[0].Prompts[0] -notmatch 'C to export CSV') { throw 'Report prompts must expose the CSV action when structured rows are available.' }
	if ($irReportExportResults[0].View -ne 'Reports -> Test Report' -or $irReportExportResults[0].Tables.Count -ne 2) { throw 'CSV action must export both report tables and captured count summaries.' }
	$irDocumentationProbe = [scriptblock]::Create(@'
@(Get-Variable -Scope Script -Name '*Scopes' | ForEach-Object { $_.Value } | Sort-Object -Unique)
'@)
	$irDocumentedScopes = @(& $moduleInfo.NewBoundScriptBlock($irDocumentationProbe))
	$irDocumentation = Get-Content -LiteralPath (Join-Path $irProjectPath 'README.md') -Raw
	$irScopeSection = [regex]::Match($irDocumentation, '(?m)^## GRAPH SCOPES\r?\n(?<body>(?:- `[^\r\n]+`\r?\n)+)').Groups['body'].Value.Trim()
	$irExpectedScopeSection = ($irDocumentedScopes | ForEach-Object { '- `{0}`' -f $_ }) -join "`n"
	if (($irScopeSection -replace '\r\n', "`n") -ne $irExpectedScopeSection) { throw 'README scopes must be minimal, sorted, unique and match the implemented scope groups.' }
	$irMainMenu = $functions | Where-Object Name -eq 'Start-Intuner' | Select-Object -First 1
	$irMenuCommands = $irMainMenu.Body.FindAll({ param($irNode) $irNode -is [System.Management.Automation.Language.CommandAst] -and $irNode.GetCommandName() -eq 'Write-IntunerMenuOption' }, $true)
	$irFeatureNames = @(foreach ($irCommand in $irMenuCommands) {
		for ($irIndex = 0; $irIndex -lt ($irCommand.CommandElements.Count - 1); $irIndex++) {
			$irElement = $irCommand.CommandElements[$irIndex]
			if ($irElement -is [System.Management.Automation.Language.CommandParameterAst] -and $irElement.ParameterName -eq 'Text') {
				$irMenuText = $irCommand.CommandElements[$irIndex + 1].SafeGetValue()
				if ($irMenuText -ne 'About Intuner') { $irMenuText }
			}
		}
	})
	$irFeatureSection = [regex]::Match($irDocumentation, '(?ms)^## FUNCTIONS\r?\n(?<body>.*?)(?=^## |\z)').Groups['body'].Value.Trim()
	$irDocumentedFeatures = @([regex]::Matches($irFeatureSection, '(?m)^- ([^\r\n]+)') | ForEach-Object { $_.Groups[1].Value.Trim() })
	if (($irDocumentedFeatures -join '|') -ne ($irFeatureNames -join '|')) { throw 'README features must match the user-triggered Main Menu actions, excluding About.' }
	$irLauncher = Get-Content -LiteralPath $appPath -Raw
	if ($irLauncher -notmatch ('(?m)^# - INTUNER {0}:' -f [regex]::Escape($irExpectedVersion))) { throw 'Launcher header version must match the displayed application version.' }
}
catch {
	$failures.Add(('Root module load regression: {0}' -f $_.Exception.Message))
}
finally {
	if ($null -ne $moduleInfo) {
		Remove-Module -ModuleInfo $moduleInfo -Force -ErrorAction SilentlyContinue
	}
}

try {
	& {
		$irLayoutDefinition = $functions | Where-Object { $_.Name -eq 'Get-IntunerLayout' }
		Set-Item -LiteralPath ('Function:\' + $irLayoutDefinition.Name) -Value ($irLayoutDefinition.Body.GetScriptBlock())
		$irFullLayout = Get-IntunerLayout -Width 150 -Height 40
		$irCompactLayout = Get-IntunerLayout -Width 90 -Height 24
		$irMinimalLayout = Get-IntunerLayout -Width 64 -Height 18
		$irSmallLayout = Get-IntunerLayout -Width 55 -Height 11
		if ($irFullLayout.Mode -ne 'FULL' -or -not $irFullLayout.HasSidebar -or $irFullLayout.ContentWidth -lt 100) { throw 'FULL layout must retain an approximately 80/20 Content/Sidebar split.' }
		if ($irCompactLayout.Mode -ne 'COMPACT' -or -not $irCompactLayout.HasSidebar -or $irCompactLayout.SidebarWidth -lt 18) { throw 'COMPACT layout must retain a usable minimum Sidebar.' }
		if ($irMinimalLayout.Mode -ne 'MINIMAL' -or $irMinimalLayout.HasSidebar -or $irMinimalLayout.ContentWidth -ne 62) { throw 'MINIMAL layout must use the available width without a Sidebar.' }
		if (-not $irSmallLayout.TooSmall -or $irSmallLayout.MinimumWidth -ne 56 -or $irSmallLayout.MinimumHeight -ne 12) { throw 'Minimum terminal dimensions must be centrally enforced.' }
	}
}
catch { $failures.Add(('Responsive UI layout core regression: {0}' -f $_.Exception.Message)) }

# Core behavior checks run entirely inside isolated mock scopes.
try {
	& {
		foreach ($irName in @('Show-IntunerHeader', 'Write-Host', 'Write-IntunerBold', 'Write-IntunerMenuOption', 'Write-IntunerPrompt')) {
			$irDefinition = $functions | Where-Object { $_.Name -eq $irName }
			Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		}
		$irDraws = [collections.generic.list[string]]::new()
		function Write-IntunerScreen { $irDraws.Add('draw') }
		$irPreviousActive = $script:irUiActive
		try {
			Show-IntunerHeader -View 'Main Menu'
			Write-IntunerMenuOption -Key '1' -Text 'Reports'
			Write-IntunerMenuOption -Key '2' -Text 'Device Lookup'
			Write-IntunerPrompt -Prompt 'Select an option or ESC to return: '
			if ($irDraws.Count -ne 0) { throw 'View construction must buffer output without drawing incomplete frames.' }
			if ($script:irUiLines.Count -ne 2 -or $script:irUiActions.Count -ne 0 -or $script:irUiPromptSegments.Count -eq 0) { throw 'Deferred drawing must preserve content without registering menu options or footer navigation as Sidebar actions.' }
			Write-IntunerScreen
			if ($irDraws.Count -ne 1) { throw 'A completed menu must require only one draw.' }
			$irSpinnerBody = $functionBodies['Invoke-WithSpinner']
			$irActivityDrawIndex = $irSpinnerBody.IndexOf('if ($script:irUiActive) { Write-IntunerScreen }')
			if ($irActivityDrawIndex -lt 0 -or $irActivityDrawIndex -gt $irSpinnerBody.IndexOf('$spinner = [IntunerSpinnerLoadingMagentaV2]::new')) { throw 'Buffered content must be drawn before the activity indicator starts.' }
			if ($functionBodies['Exit-Intuner'] -notmatch 'if \(\$script:irUiActive\) \{ Write-IntunerScreen \}') { throw 'Exit must draw buffered disconnect messages before returning.' }
		}
		finally { $script:irUiActive = $irPreviousActive }
	}
}
catch { $failures.Add(('Buffered menu drawing core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Get-IntunerLayout', 'Get-IntunerDisplayedPrompt', 'Get-IntunerActionRows', 'Show-IntunerHeader', 'Write-Host', 'Write-IntunerBold', 'Write-IntunerMenuOption', 'Write-IntunerPrompt', 'Write-IntunerScreen', 'Stop-IntunerScreen')) {
			$irDefinition = $functions | Where-Object { $_.Name -eq $irName }
			Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		}
		$irPreviousActive = $script:irUiActive
		$irPreviousName = $script:intunerName
		$irPreviousTenantName = $script:irTenantDisplayName
		$irPreviousLoadDuration = $script:irUiLastLoadDurationSeconds
		$irPreviousLoadView = $script:irUiLastLoadView
		$irConsoleOutput = [Console]::Out
		$irCapture = [System.IO.StringWriter]::new()
		try {
			$script:intunerName = 'INTUNER'
			$script:irTenantDisplayName = 'Example Tenant'
			Show-IntunerHeader -View 'Main Menu'
			Write-IntunerMenuOption -Key '1' -Text 'Reports'
			Write-IntunerPrompt -Prompt 'Select an option: '
			[Console]::SetOut($irCapture)
			Write-IntunerScreen
			$irFrameText = $irCapture.ToString()
			$irEscape = [string][char]27
			if (-not $irFrameText.StartsWith("$irEscape[?2026h$irEscape[?25l$irEscape[?7l") -or -not $irFrameText.EndsWith("$irEscape[?2026l")) { throw 'Frames must synchronize output, hide the cursor during drawing and prevent bottom-right wrapping.' }
			if ($irFrameText -notmatch 'Reports' -or $irFrameText -notmatch 'Select an option:' -or $irFrameText -notmatch '\[0;96m' -or $irFrameText -notmatch 'Tenant: Example Tenant') { throw 'Frame buffering must preserve content, prompts, colors, and the tenant label.' }
			if ($irFrameText -notmatch '\[1;96mINTUNE' -or $irFrameText -notmatch '\[1;95mR') { throw 'The app name must be bold cyan with its final character bold magenta.' }
			[void]$irCapture.GetStringBuilder().Clear()
			Show-IntunerHeader -View 'Device detail'
			Write-Host ' Compliance ' -ForegroundColor White -BackgroundColor Green
			Write-Host ' Noncompliant ' -ForegroundColor White -BackgroundColor Red
			Write-IntunerScreen
			if ($irCapture.ToString() -notmatch '\[0;97;102m Compliance ' -or $irCapture.ToString() -notmatch '\[0;97;101m Noncompliant ') { throw 'Buffered colored backgrounds must reach the rendered frame with padding.' }
			if ([regex]::Matches($irFrameText, 'Reports').Count -ne 1 -or $irFrameText -match 'ACTIONS|Use Sidebar actions|ESC to return' -or $irFrameText -notmatch 'E to exit') { throw 'Main Menu must retain content without mirroring options into the Sidebar or advertising return navigation.' }
			$irLayout = Get-IntunerLayout -Width $Host.UI.RawUI.WindowSize.Width -Height $Host.UI.RawUI.WindowSize.Height
			if ($irLayout.HasSidebar -and -not $irFrameText.Contains(("{0}[6;{1}H{0}[0;90m|" -f $irEscape, (2 + $irLayout.ContentWidth)))) { throw 'An empty Main Menu Sidebar must retain its template divider.' }
			foreach ($irMenuView in @('Global Search', 'Device Lookup', 'User Lookup', 'Reports -> Report Categories', 'Reports -> Device Reports', 'Audit & Change History', 'Hygiene Scanner')) {
				[void]$irCapture.GetStringBuilder().Clear()
				Show-IntunerHeader -View $irMenuView
				Write-IntunerMenuOption -Key '1' -Text 'Menu item'
				Write-IntunerScreen
				$irSubmenuFrame = $irCapture.ToString()
				if ([regex]::Matches($irSubmenuFrame, 'Menu item').Count -ne 1 -or $irSubmenuFrame -match 'ACTIONS|Use Sidebar actions' -or $script:irUiActions.Count -ne 0) { throw ('Menu options must appear only in content: {0}.' -f $irMenuView) }
				if ($irLayout.HasSidebar -and -not $irSubmenuFrame.Contains(("{0}[6;{1}H{0}[0;90m|" -f $irEscape, (2 + $irLayout.ContentWidth)))) { throw 'Menu Sidebar cleanup must preserve the shared frame.' }
				[void]$irCapture.GetStringBuilder().Clear()
				Write-IntunerPrompt -Prompt 'Press R to reload, or ENTER or ESC to return: '
				Write-IntunerScreen
				$irActionFrame = $irCapture.ToString()
				if (($script:irUiActions.Key -join ',') -ne 'R') { throw 'Only contextual reload, not ENTER/ESC navigation, belongs in Sidebar actions.' }
				if ($irMenuView -ne 'Reports -> Device Reports' -and $irActionFrame -match 'ACTIONS') { throw 'Entry-view Sidebars must stay empty even when prompt actions are registered.' }
				if ($irActionFrame -notmatch '\[1;95mESC') { throw 'Footer ESC must be bold magenta.' }
			}
			foreach ($irPlainPrompt in @('Enter hostname or part of hostname: ', 'Enter part of a user name, login, UPN, or email: ', 'Select a category: ')) {
				Write-IntunerPrompt -Prompt $irPlainPrompt
				if (@($script:irUiPromptSegments | Where-Object { $_.Color -ne 'White' -or $_.Bold }).Count) { throw 'Ordinary prompt words such as Enter and a must stay white.' }
			}
			foreach ($irCase in @(
				@{ Prompt = 'Press S for a new search, R to reload, or ENTER or ESC to return: '; Keys = @('S', 'R'); Expected = 'Press ENTER or ESC to return: ' }
				@{ Prompt = 'Press L to list unlinked, R to reload, or ENTER or ESC to return, C to export CSV: '; Keys = @('L', 'R', 'C'); Expected = 'Press ENTER or ESC to return: ' }
				@{ Prompt = 'Press ENTER or ESC to return to Main Menu, M to request missing scopes, R to reconnect after approval: '; Keys = @('M', 'R'); Expected = 'Press ENTER or ESC to return to Main Menu: ' }
				@{ Prompt = 'Press C to export CSV, or ENTER or ESC to return: '; Keys = @('C'); Expected = 'Press ENTER or ESC to return: ' }
				@{ Prompt = 'Press R to reload: '; Keys = @('1', '2', '3', '4', 'R'); Expected = '' }
				@{ Prompt = 'Press L to list devices without user, R to reload: '; Keys = @('L'); Expected = 'Press R to reload: ' }
			)) {
				Show-IntunerHeader -View 'Test detail'
				Write-IntunerPrompt -Prompt $irCase.Prompt
				$irOriginalPrompt = ($script:irUiPromptSegments | ForEach-Object { $_.Text }) -join ''
				$irDisplayedPrompt = (Get-IntunerDisplayedPrompt -Segments $script:irUiPromptSegments.ToArray() -VisibleKeys $irCase.Keys | ForEach-Object { $_.Text }) -join ''
				$irHiddenSidebarPrompt = (Get-IntunerDisplayedPrompt -Segments $script:irUiPromptSegments.ToArray() -VisibleKeys @() | ForEach-Object { $_.Text }) -join ''
				if ($irDisplayedPrompt -cne $irCase.Expected -or $irHiddenSidebarPrompt -cne $irOriginalPrompt) { throw ('Responsive prompt projection failed: {0}' -f $irCase.Prompt) }
			}
			Show-IntunerHeader -View 'Platform selection'
			Write-IntunerPrompt -Prompt 'Select a platform (1-5, 6 for All, M for multiple): '
			if ($script:irUiActions.Count -ne 0) { throw 'Platform menu options must not be duplicated as contextual actions.' }
			$irFallbackActions = @(1..8 | ForEach-Object { [pscustomobject]@{ Key = [string]$_; Text = "Filter action $_" } })
			$irFallbackRows = @(Get-IntunerActionRows -Actions $irFallbackActions -Width 52 -MaximumRows 2 | ForEach-Object { $_.Rows })
			$irFallbackKeys = @($irFallbackRows | ForEach-Object { $_.Segments } | Where-Object { $_.Bold } | ForEach-Object { $_.Text.Trim('[', ']') })
			if ($irFallbackRows.Count -gt 2 -or ($irFallbackKeys -join ',') -ne '1,2,3,4,5,6,7,8') { throw 'Hidden or overflowing Sidebar actions must retain every key in the available rows.' }
			foreach ($irFallbackRow in $irFallbackRows) {
				if ((($irFallbackRow.Segments | ForEach-Object { $_.Text }) -join '').Length -gt 52) { throw 'Fallback actions must fit inside the content width.' }
			}
			$irRealLayout = (Get-Command Get-IntunerLayout -CommandType Function).ScriptBlock
			function Get-IntunerLayout {
				param([int]$width, [int]$height)
				& $irRealLayout -Width $irTestWidth -Height $height
			}
			try {
				Show-IntunerHeader -View 'Device detail'
				foreach ($irAction in @(@('S', 'Sync'), @('C', 'Compliance policies'), @('P', 'Configuration policies'), @('A', 'Apps'), @('T', 'Scripts'))) {
					$script:irUiActions.Add([pscustomobject]@{ Key = $irAction[0]; Text = $irAction[1] })
				}
				Write-IntunerPrompt -Prompt 'Press ENTER for another device, or ESC to return: '
				$irTestWidth = 64
				[void]$irCapture.GetStringBuilder().Clear()
				Write-IntunerScreen
				$irMinimalFrame = $irCapture.ToString()
				foreach ($irKey in @('S', 'C', 'P', 'A', 'T')) {
					if (-not $irMinimalFrame.Contains(("[1;95m[{0}]" -f $irKey))) { throw 'Minimal layout must expose all device actions.' }
				}
				if ($irMinimalFrame -match 'ACTIONS') { throw 'Minimal layout must not draw a Sidebar.' }
				$irTestWidth = 110
				[void]$irCapture.GetStringBuilder().Clear()
				Write-IntunerScreen
				$irResizedFrame = $irCapture.ToString()
				if ($irResizedFrame -notmatch 'ACTIONS' -or [regex]::Matches($irResizedFrame, 'Compliance policies').Count -ne 1) { throw 'Resizing must restore the Sidebar without duplicating its actions.' }
				Show-IntunerHeader -View 'Reports -> Example'
				Write-IntunerPrompt -Prompt 'Press R to reload, or ENTER or ESC to return, C to export CSV: '
				foreach ($irTestWidth in @(110, 64)) {
					[void]$irCapture.GetStringBuilder().Clear()
					Write-IntunerScreen
					$irReportFrame = $irCapture.ToString()
					if ([regex]::Matches($irReportFrame, 'reload').Count -ne 1 -or [regex]::Matches($irReportFrame, 'export CSV').Count -ne 1 -or $irReportFrame -notmatch '\[1;95mENTER' -or $irReportFrame -notmatch '\[1;95mESC') { throw 'Report actions must be displayed once while return keys remain visible after resizing.' }
				}
			}
			finally { Set-Item -Path Function:\Get-IntunerLayout -Value $irRealLayout }
			foreach ($irLookupType in @('device', 'user')) {
				foreach ($irPaginated in @($false, $true)) {
					[void]$irCapture.GetStringBuilder().Clear()
					Show-IntunerHeader -View 'Lookup results'
					if ($irPaginated) { for ($irIndex = 0; $irIndex -lt ($irLayout.BodyHeight + 2); $irIndex++) { Write-Host "Result $irIndex" } }
					Write-IntunerPrompt -Prompt ('Select a {0} number: ' -f $irLookupType)
					Write-IntunerScreen
					$irLookupFrame = $irCapture.ToString()
					if ($irLookupFrame -notmatch 'ENTER (?:for )?new search' -or $irLookupFrame -notmatch '\[1;95mENTER' -or $irLookupFrame -notmatch '\[1;95mESC') { throw 'Lookup footers must retain magenta ENTER and ESC on single and multiple pages.' }
				}
			}
			foreach ($irConfirmation in @('Connect to Microsoft Graph now? (Y/n): ', 'Disconnect Microsoft Graph before exiting? (y/N): ')) {
				Write-IntunerPrompt -Prompt $irConfirmation
				$irKeys = @($script:irUiPromptSegments | Where-Object { $_.Color -eq 'Magenta' -and $_.Bold })
				if ($irKeys.Count -ne 2 -or ($irKeys.Text -join '') -cnotin @('Yn', 'yN')) { throw 'Both confirmation keys must be bold magenta, preserving their case.' }
				if (-not @($script:irUiPromptSegments | Where-Object { $_.Text -eq '/' -and $_.Color -eq 'White' -and -not $_.Bold }).Count) { throw 'Confirmation slash must stay white.' }
			}
			$irNavigationKeys = @('PAGE UP', 'PAGE DOWN', 'PGUP', 'PGDN', 'ENTER', 'ESC', 'R', 'E', 'S', 'A', 'B', 'C', 'D', 'F', 'G', 'M', 'ALL', 'L', '0', '1', '2', '3', '4', '5', '6', '7', '8', '9')
			Write-IntunerPrompt -Prompt ('Press {0}: ' -f ($irNavigationKeys -join ', '))
			$irHighlightedKeys = @($script:irUiPromptSegments | Where-Object { $_.Color -eq 'Magenta' -and $_.Bold } | ForEach-Object { $_.Text })
			if (($irHighlightedKeys -join '|') -ne ($irNavigationKeys -join '|')) { throw 'Navigation keys must be individually highlighted in bold magenta.' }
			Show-IntunerHeader -View 'Reports -> Device Reports -> OS Versions -> Windows'
			Write-IntunerPrompt -Prompt 'Press R to reload, or ENTER or ESC to return to Device Reports: '
			if ($script:irUiPromptSegments.Count -eq 0 -or $script:irUiCapturingPrompt -or ($script:irUiActions.Key -join ',') -ne 'R') { throw 'OS Versions must retain its prompt and Reload action for responsive rendering.' }
			[void]$irCapture.GetStringBuilder().Clear()
			Show-IntunerHeader -View 'Intune Service Health'
			Write-IntunerPrompt -Prompt 'Press R to reload, or ENTER or ESC to return to Main Menu: '
			if ($script:irUiPromptSegments.Count -eq 0 -or $script:irUiCapturingPrompt -or ($script:irUiActions.Key -join ',') -ne 'R') { throw 'Service Health must retain its prompt and Reload action for responsive rendering.' }
			for ($irLineIndex = 0; $irLineIndex -lt ($irLayout.BodyHeight + 2); $irLineIndex++) { Write-Host ('Health item {0}' -f $irLineIndex) }
			Write-IntunerScreen
			$irHealthFrame = $irCapture.ToString()
			if ($irHealthFrame -notmatch 'PgDn.*ESC to return' -or $irHealthFrame -notmatch '\[1;95mESC' -or $irHealthFrame -match 'Press R|\[ENTER\]|\[ESC\]') { throw 'Paginated Service Health must expose magenta ESC after pagination without duplicate return actions.' }
			$script:irUiLastLoadDurationSeconds = 4
			$script:irUiLastLoadView = 'Intune Service Health'
			[void]$irCapture.GetStringBuilder().Clear()
			Write-IntunerScreen
			if ($irCapture.ToString() -notmatch '4 sec') { throw 'Elapsed query time must appear in the report footer.' }
			[void]$irCapture.GetStringBuilder().Clear()
			Show-IntunerHeader -View 'Main Menu'
			Write-IntunerScreen
			if ($irCapture.ToString() -match '4 sec') { throw 'Elapsed query time must not appear in menus.' }
			[void]$irCapture.GetStringBuilder().Clear()
			Stop-IntunerScreen
			$irExitText = $irCapture.ToString()
			if ($script:irUiActive -or -not $irExitText.EndsWith(("{0}[{1};1H`r`n`r`n" -f $irEscape, $Host.UI.RawUI.WindowSize.Height))) { throw 'Exit must release UI buffering and place a blank line below the frame before the shell prompt.' }
			if ($functionBodies['Exit-Intuner'].IndexOf('Stop-IntunerScreen') -lt $functionBodies['Exit-Intuner'].IndexOf('if ($script:irUiActive) { Write-IntunerScreen }')) { throw 'Exit must release the terminal only after drawing final messages.' }
			if ([regex]::Matches($functionBodies['Write-IntunerScreen'], '\[Console\]::Write\(').Count -ne 1 -or $functionBodies['Write-IntunerScreen'] -match '\[Console\]::Clear\(') { throw 'Each frame must use one console write without visibly clearing the screen first.' }
		}
		finally {
			[Console]::SetOut($irConsoleOutput)
			$irCapture.Dispose()
			$script:irUiActive = $irPreviousActive
			$script:intunerName = $irPreviousName
			$script:irTenantDisplayName = $irPreviousTenantName
			$script:irUiLastLoadDurationSeconds = $irPreviousLoadDuration
			$script:irUiLastLoadView = $irPreviousLoadView
		}
	}
}
catch { $failures.Add(('Atomic frame output core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Get-IntunerDisplayedPrompt', 'Get-IntunerActionRows', 'Show-IntunerHeader', 'Write-Host', 'Write-IntunerBold', 'Write-IntunerPrompt', 'Write-IntunerScreen', 'Write-IntunerTable', 'Write-IntunerSearchMatch', 'Write-IntunerReportCount', 'Write-IntunerCountHeader', 'Write-IntunerCatalogSearchResults')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$irContentWidth = 42
		function Get-IntunerLayout {
			param($Width, $Height)
			return @{ ContentWidth = $irContentWidth + 2; HasSidebar = $false; TooSmall = $false; BodyHeight = [math]::Max(1, $Height - 8); MinimumWidth = 56; MinimumHeight = 12 }
		}
		$irOriginalOutput = [Console]::Out
		$irCapture = [System.IO.StringWriter]::new()
		$irPreviousActive = $script:irUiActive
		$irPreviousName = $script:intunerName
		try {
			$script:intunerName = 'INTUNER'
			Show-IntunerHeader -View 'User Lookup -> Test'
			Write-IntunerTable -Rows @([pscustomobject]@{ Property = 'Account enabled'; Value = $true }, [pscustomobject]@{ Property = 'Account enabled'; Value = $false }, [pscustomobject]@{ Property = 'Other'; Value = $false }) -Property @('Property', 'Value') -HighlightFalseValue
			Write-IntunerTable -Rows @([pscustomobject]@{ Name = 'A very long device name for testing'; OS = 'Windows'; Relationship = 'owned'; Management = 'Intune'; Compliance = 'compliant'; LastSync = '2026-11-12' }) -Property @('Name', 'OS', 'Relationship', 'Management', 'Compliance', 'LastSync') -ColorCompliance -ColorManagement
			Write-IntunerSearchMatch -Rows @([pscustomobject]@{ Number = 1; Name = 'Long name'; UPN = 'person.long.email.address@example.com'; State = 'enabled' }) -SearchTerm 'person'
			Write-IntunerCountHeader -ItemName 'devices'
			Write-IntunerReportCount -Label 'A long device label to test resizing' -Count 1 -Total 2
			Write-IntunerCatalogSearchResults -Rows @([pscustomobject]@{ Rank = 1; Name = 'A long catalog setting for testing resize behavior'; Type = 'settings'; Description = 'Setting description'; Id = 'setting' }) -QueryTerms @(@{ Text = 'setting' })
			Write-IntunerPrompt -Prompt 'Select a user number: '
			$irBlocks = @($script:irUiLines | Where-Object { $_ -is [pscustomobject] -and $_.Kind -eq 'Table' })
			if ($irBlocks.Count -ne 6) { throw 'Tables and summaries must remain structured in the view buffer.' }
			[Console]::SetOut($irCapture)
			Write-IntunerScreen -InputText 'typed'
			$irProfileSegments = @($irBlocks[0].CachedLines | ForEach-Object { $_ })
			if (@($irProfileSegments | Where-Object { $_.Text -ceq ' True ' -and $_.Color -eq 'Black' -and $_.Background -eq 'Green' }).Count -ne 1 -or @($irProfileSegments | Where-Object { $_.Text -ceq ' False ' -and $_.Color -eq 'Black' -and $_.Background -eq 'Red' }).Count -ne 1) { throw 'Account enabled True/False must have padded black-on-green/red badges.' }
			$irSmallHeader = ($irBlocks[1].CachedLines[0] | ForEach-Object { $_.Text }) -join ''
			$irSmallUser = ($irBlocks[2].CachedLines | ForEach-Object { $_ } | ForEach-Object { $_.Text }) -join ''
			if ($irSmallHeader -match 'LastSync' -or $irSmallUser -notmatch '\.\.\.') { throw 'Narrow tables must reduce columns and truncate long user results.' }
			$irContentWidth = 100
			[void]$irCapture.GetStringBuilder().Clear()
			Write-IntunerScreen -InputText 'typed'
			$irWideHeader = ($irBlocks[1].CachedLines[0] | ForEach-Object { $_.Text }) -join ''
			$irWideUser = ($irBlocks[2].CachedLines | ForEach-Object { $_ } | ForEach-Object { $_.Text }) -join ''
			$irWideCount = ($irBlocks[4].CachedLines | ForEach-Object { $_ } | ForEach-Object { $_.Text }) -join ''
			$irWideCatalog = ($irBlocks[5].CachedLines | ForEach-Object { $_ } | ForEach-Object { $_.Text }) -join ''
			if ($irWideHeader -notmatch 'LastSync' -or $irWideUser -notmatch 'person.long.email.address@example.com' -or $irWideCount -notmatch 'A long device label to test resizing' -or $irWideCatalog -notmatch 'A long catalog setting for testing resize behavior' -or $irBlocks[1].CachedWidth -ne 100 -or $irCapture.ToString() -notmatch 'typed') { throw 'A wider redraw must restore columns, labels and full search values without losing input.' }
			$irContentWidth = 42
			Write-IntunerScreen -InputText 'typed'
			if ($irBlocks[1].CachedWidth -ne 42 -or $irBlocks[1].Parameters.Rows[0].Name -ne 'A very long device name for testing') { throw 'Shrinking must reflow without changing fetched records.' }
			Show-IntunerHeader -View ('Main Menu -> ' + ('Long breadcrumb -> ' * 20) + 'Current view')
			Write-Host '------' -ForegroundColor Cyan
			[void]$irCapture.GetStringBuilder().Clear()
			Write-IntunerScreen
			$irEscape = [char]27
			$irSeparatorPrefix = [regex]::Escape(("{0}[6;3H{0}[0;96m" -f $irEscape))
			if ($script:irUiLines[0].Kind -ne 'Separator' -or $irCapture.ToString() -notmatch ($irSeparatorPrefix + '-{42}' + [regex]::Escape([string]$irEscape))) { throw 'A content separator must use the current content width.' }
			$irTerminalWidth = $Host.UI.RawUI.WindowSize.Width
			$irBreadcrumbDraws = [regex]::Matches($irCapture.ToString(), ([regex]::Escape([string]$irEscape) + '\[4;(\d+)H' + [regex]::Escape([string]$irEscape) + '\[[0-9;]+m([^\x1b]*)'))
			foreach ($irDraw in $irBreadcrumbDraws) {
				if ([int]$irDraw.Groups[1].Value -ge 9 -and [int]$irDraw.Groups[1].Value -lt $irTerminalWidth -and ([int]$irDraw.Groups[1].Value - 1 + $irDraw.Groups[2].Value.Length) -gt ($irTerminalWidth - 1)) { throw 'Breadcrumbs must not overwrite the right border.' }
			}
			$irContentWidth = 100
			[void]$irCapture.GetStringBuilder().Clear()
			Write-IntunerScreen
			if ($irCapture.ToString() -notmatch ($irSeparatorPrefix + '-{100}' + [regex]::Escape([string]$irEscape))) { throw 'A separator must expand after resize.' }
			$irContentWidth = 42
			Show-IntunerHeader -View 'Audit & Change History -> Changes during last x days'
			Write-Host 'UTC period: test; 281 matching events'
			Write-IntunerTable -Rows @(1..281 | ForEach-Object { [pscustomobject]@{ Name = ('EVENT-{0}' -f $_); Value = if ($_ -eq 1) { 'Long event detail ' * 100 } else { 'Event detail' } } }) -Property @('Name', 'Value')
			[void]$irCapture.GetStringBuilder().Clear()
			Write-IntunerScreen
			if ($irCapture.ToString() -notmatch 'UTC period:' -or $irCapture.ToString() -notmatch 'EVENT-1' -or $irCapture.ToString() -notmatch 'of 281' -or $script:irUiPageCount -le 1 -or 1 -notin $script:irUiPageItemNumbers) { throw 'An oversized first audit event must start on the summary page and preserve all 281 records in pagination.' }
			Show-IntunerHeader -View 'Pagination test'
			Write-IntunerTable -Rows @(1..40 | ForEach-Object { [pscustomobject]@{ Name = ('Device {0}' -f $_); Value = if ($_ -eq 40) { 'Long detail ' * 1000 } else { 'Long detail ' * 8 } } }) -Property @('Name', 'Value')
			Write-Host 'After table'
			Write-IntunerScreen
			$irPagerRecordIds = @($script:irUiLines[0].CachedLineItemIds | Select-Object -Unique)
			if ($irPagerRecordIds.Count -ne 40 -or $irCapture.ToString() -notmatch 'of 40') { throw 'Pagination totals must count 40 table records, not trailing content or wrapped lines.' }
			$tallRecordPages = 0
			for ($irPageIndex = 0; $irPageIndex -lt $script:irUiPageCount; $irPageIndex++) {
				$script:irUiPageIndex = $irPageIndex
				Write-IntunerScreen
				if (40 -in $script:irUiPageItemNumbers) { $tallRecordPages++ }
			}
			if ($tallRecordPages -lt 2) { throw 'A record taller than one page must continue across pages without becoming multiple items.' }
			$script:irUiPageIndex = 1
			[void]$irCapture.GetStringBuilder().Clear()
			Write-IntunerScreen
			if ($script:irUiPageIndex -ne 1 -or $irCapture.ToString() -notmatch 'Page 2 of') { throw 'Pagination navigation must advance by logical pages.' }
			$script:irUiPageIndex = 0
			$script:irUiPageStartLine = [math]::Max(1, [int]($script:irUiWrappedAnchors.Count / 2))
			Write-IntunerScreen
			$irOldAnchor = $script:irUiWrappedAnchors[$script:irUiPageStartLine]
			$irContentWidth = 100
			Write-IntunerScreen
			$irPageEnd = [math]::Min($script:irUiWrappedAnchors.Count - 1, $script:irUiPageStartLine + [math]::Max(1, $Host.UI.RawUI.WindowSize.Height - 9) - 1)
			if (-not @($script:irUiWrappedAnchors[$script:irUiPageStartLine..$irPageEnd] | Where-Object { $_.Block -eq $irOldAnchor.Block -and $_.Offset -ge $irOldAnchor.Offset }).Count -and $irOldAnchor.Offset -lt ($script:irUiLines[0].CachedLines.Count - 1)) { throw 'Resizing must retain the visible table position when possible.' }
			Show-IntunerHeader -View 'Text-only pages'
			1..100 | ForEach-Object { Write-Host ('Note {0}' -f $_) }
			[void]$irCapture.GetStringBuilder().Clear()
			Write-IntunerScreen
			if ($script:irUiPageCount -le 1 -or $script:irUiPageItemNumbers.Count -ne 0 -or $irCapture.ToString() -match 'Items \d') { throw 'Text-only pages must not report item counts.' }
		}
		finally { [Console]::SetOut($irOriginalOutput); $irCapture.Dispose(); $script:irUiActive = $irPreviousActive; $script:intunerName = $irPreviousName }
	}
}
catch { $failures.Add(('Resizable table and account badge core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		Add-Type -AssemblyName System.Net.Http -ErrorAction Stop
		$irReportBody = '{"Schema":[{"Column":"DeviceId"}],"Values":[["device-1"]],"TotalRowCount":1}'
		$irDefinition = $functions | Where-Object { $_.Name -eq 'Get-IntunerReportRows' }
		Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) return $Uri }
		function Invoke-MgGraphRequest {
			param($Method, $Uri, $Body, $ContentType, $OutputType, $ErrorAction)
			if ($OutputType -ne 'HttpResponseMessage') { throw 'Report requests must bypass automatic binary-file handling.' }
			$irResponse = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::OK)
			$irResponse.Content = [System.Net.Http.StringContent]::new($irReportBody, [System.Text.Encoding]::UTF8, 'application/octet-stream')
			return $irResponse
		}
		$irRows = @(Get-IntunerReportRows -Action 'mockReport' -Name 'mockDataset' -Select @('DeviceId'))
		if ($irRows.Count -ne 1 -or $irRows[0].DeviceId -ne 'device-1') { throw 'Octet-stream report JSON was not parsed.' }
		$probe = @{ Calls = 0; Delays = [collections.generic.list[int]]::new(); Failure = '429' }
		function Start-Sleep { param($Seconds) $probe.Delays.Add([int]$Seconds) }
		function Invoke-MgGraphRequest {
			param($Method, $Uri, $Body, $ContentType, $OutputType, $ErrorAction)
			$probe.Calls++
			if ($probe.Failure -eq '403' -or $probe.Calls -eq 1) { throw ('HTTP {0}' -f $probe.Failure) }
			return @{ Schema = @(@{ Column = 'DeviceId' }); Values = @(@('device-1')); TotalRowCount = 1 }
		}
		$irRows = @(Get-IntunerReportRows -Action 'mockReport' -Name 'mockDataset' -Select @('DeviceId'))
		if ($irRows.Count -ne 1 -or $probe.Calls -ne 2 -or ($probe.Delays -join ',') -ne '5') { throw 'Read-only report requests must retry transient failures.' }
		$probe.Calls = 0; $probe.Delays.Clear(); $probe.Failure = '403'; $failed = $false
		try { [void](Get-IntunerReportRows -Action 'mockReport' -Name 'mockDataset' -Select @('DeviceId')) } catch { $failed = $true }
		if (-not $failed -or $probe.Calls -ne 1 -or $probe.Delays.Count) { throw 'Permanent report request failures must not be retried.' }
	}
}
catch { $failures.Add(('Raw report response core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerGraphEndpoint', 'Resolve-IntunerGraphUri', 'Get-GraphCollection', 'Invoke-GraphBatch', 'Get-IntunerBatchCollections')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$irProbe = @{ Environment = 'USGov'; Requests = [collections.generic.list[string]]::new(); BadNext = $false }
		function Get-MgContext { param($ErrorAction) return @{ Environment = $irProbe.Environment } }
		function Get-MgEnvironment {
			param($Name, $ErrorAction)
			return @{ GraphEndpoint = $(switch ($Name) { 'USGov' { 'https://graph.microsoft.us' } 'China' { 'https://microsoftgraph.chinacloudapi.cn' } default { 'https://graph.microsoft.com' } }) }
		}
		function Invoke-MgGraphRequest {
			param($Method, $Uri, $Body, $ContentType, $ErrorAction)
			$irProbe.Requests.Add([string]$Uri)
			if ($Method -eq 'POST') { return @{ responses = @(@{ id = '1'; status = 200 }) } }
			if ($Uri -match 'page=2') { return @{ value = @('second') } }
			$next = if ($irProbe.BadNext) { 'https://graph.microsoft.com/v1.0/users?page=2' } else { 'https://graph.microsoft.us/v1.0/users?page=2' }
			return @{ value = @('first'); '@odata.nextLink' = $next }
		}
		if ((@(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/users') -join ',') -ne 'first,second' -or ($irProbe.Requests -join ',') -ne 'https://graph.microsoft.us/v1.0/users,https://graph.microsoft.us/v1.0/users?page=2') { throw 'Collection and pagination must use the active cloud.' }
		[void](Invoke-GraphBatch -Requests @(@{ id = '1'; method = 'GET'; url = '/users' }))
		if ($irProbe.Requests[-1] -ne 'https://graph.microsoft.us/v1.0/$batch') { throw 'Batch requests must use the active cloud.' }
		$irProbe.Requests.Clear(); $irProbe.BadNext = $true
		try { [void](Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/users'); throw 'Expected paging origin rejection.' }
		catch { if ($_.Exception.Message -notmatch 'active cloud endpoint') { throw } }
		if ($irProbe.Requests.Count -ne 1) { throw 'An unexpected paging origin must not be requested.' }
		function Invoke-GraphBatch {
			param($Requests, $ApiVersion)
			foreach ($request in $Requests) {
				if ($request.url -eq '/first') { @{ id = $request.id; status = 200; body = @{ value = @('first'); '@odata.nextLink' = 'https://graph.microsoft.us/beta/next' } } }
				else { @{ id = $request.id; status = 200; body = @{ value = @('second') } } }
			}
		}
		$irBatch = @(Get-IntunerBatchCollections -Collections @(@{ Url = '/first' }))
		if (($irBatch[0].Items -join ',') -ne 'first,second' -or $irBatch[0].Errors.Count) { throw 'Batch pagination must accept next links from the active cloud.' }
		$irProbe.Environment = 'Global'
		if ((Resolve-IntunerGraphUri -Uri 'https://graph.microsoft.com/v1.0/users' -AllowGlobalTemplate) -ne 'https://graph.microsoft.com/v1.0/users') { throw 'Global cloud routing must remain unchanged.' }
		$irProbe.Environment = 'China'
		if ((Resolve-IntunerGraphUri -Uri 'https://graph.microsoft.com/v1.0/users' -AllowGlobalTemplate) -ne 'https://microsoftgraph.chinacloudapi.cn/v1.0/users') { throw 'China cloud routing must use the SDK environment.' }
		try { [void](Resolve-IntunerGraphUri -Uri 'https://microsoftgraph.chinacloudapi.cn@invalid.example/v1.0/users'); throw 'Expected invalid origin rejection.' }
		catch { if ($_.Exception.Message -notmatch 'active cloud endpoint') { throw } }
		$irProbe.Environment = ''
		try { [void](Get-IntunerGraphEndpoint); throw 'Expected missing environment failure.' }
		catch { if ($_.Exception.Message -notmatch 'environment is unavailable') { throw } }
	}
}
catch { $failures.Add(('Graph cloud routing core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Get-IntunerLayout', 'Format-EndpointAnalyticsScore', 'Write-EndpointAnalyticsScore', 'Write-IntunerPrompt')) {
			$irDefinition = $functions | Where-Object { $_.Name -eq $irName }
			Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		}
		$irLines = [collections.generic.list[object]]::new()
		function Write-Host { param($Object, $ForegroundColor, [switch]$NoNewline) $irLines.Add(@{ Text = [string]$Object; Color = [string]$ForegroundColor }) }
		function Write-IntunerBold { param($Text, $ForegroundColor, [switch]$NoNewline) $irLines.Add(@{ Text = [string]$Text; Color = [string]$ForegroundColor }) }
		Write-EndpointAnalyticsScore -Label 'Battery health' -Score 25.5
		if ($irLines.Count -ne 2 -or $irLines[0].Color -ne 'White' -or $irLines[0].Text -notmatch 'Battery health' -or $irLines[1].Color -ne 'Red' -or $irLines[1].Text -match 'Battery health') { throw 'Endpoint Analytics must color only the score value.' }
		$irLines.Clear()
		Write-IntunerPrompt -Prompt 'Press R to reload, or ENTER or ESC to return.'
		if ($irLines.Count -eq 0 -or $irLines[0].Text -ne '') { throw 'Navigation tips must start after a blank line.' }
	}
}
catch { $failures.Add(('Shared UI formatting core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Test-GraphAccess', 'Test-IntunerApplicationAuth', 'Get-IntunerAssignmentRequiredScopes')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$script:assignmentLookupScopes = @('User.Read.All', 'Device.Read.All')
		$script:appOnlyAssignmentScopes = @('Directory.Read.All')
		$irProbe = @{ Context = @{ TenantId = 'tenant-a'; ClientId = 'client'; AuthType = 'Delegated'; Account = 'user-a'; Environment = 'Global'; Scopes = @('User.Read.All', 'Device.Read.All') } }
		function Get-MgContext { return $irProbe.Context }
		function Invoke-MgGraphRequest { throw 'Unexpected Graph request' }
		function Write-Host { param($Object, $ForegroundColor) }
		$script:irGraphCacheIdentity = $null
		if (-not (Test-GraphAccess -RequiredScopes @('User.Read.All') -NoWaitOnMissingScopes)) { throw 'Delegated access should succeed.' }
		$script:irLookupInventoryCache['users'] = 'cached'
		$script:irLookupSummaryCache['users'] = 'cached'
		$script:irSearchInventoryCache['apps'] = 'cached'
		$script:irDeviceAssignmentSnapshot = 'cached'
		$script:irDeviceAssignmentCategorySnapshots['Apps'] = 'cached'
		$script:irDeviceMembershipCache = 'cached'
		$script:irDeviceAppStateCache = 'cached'
		[void](Test-GraphAccess -RequiredScopes @('User.Read.All') -NoWaitOnMissingScopes)
		if ($script:irLookupInventoryCache['users'] -ne 'cached' -or $script:irSearchInventoryCache['apps'] -ne 'cached') { throw 'The same Graph identity must retain caches.' }
		foreach ($field in @('Account', 'TenantId', 'ClientId', 'Environment', 'Scopes', 'AuthType')) {
			$irProbe.Context[$field] = switch ($field) { 'Scopes' { @('User.Read.All', 'Device.Read.All', 'new-scope') } 'AuthType' { 'AppOnly' } default { 'changed-' + $field } }
			[void](Test-GraphAccess -RequiredScopes @('User.Read.All') -NoWaitOnMissingScopes)
			if ($script:irLookupInventoryCache.Count -or $script:irLookupSummaryCache.Count -or $script:irSearchInventoryCache.Count -or $script:irDeviceAssignmentSnapshot -or $script:irDeviceAssignmentCategorySnapshots.Count -or $script:irDeviceMembershipCache -or $script:irDeviceAppStateCache) { throw ('Changing {0} must clear all session caches.' -f $field) }
			$script:irLookupInventoryCache['users'] = 'cached'
			$script:irLookupSummaryCache['users'] = 'cached'
			$script:irSearchInventoryCache['apps'] = 'cached'
			$script:irDeviceAssignmentSnapshot = 'cached'
			$script:irDeviceAssignmentCategorySnapshots['Apps'] = 'cached'
			$script:irDeviceMembershipCache = 'cached'
			$script:irDeviceAppStateCache = 'cached'
		}
		$irProbe.Context.Scopes = @('User.Read.All', 'Device.Read.All', 'DeviceManagementApps.Read.All')
		$irAppScopes = @(Get-IntunerAssignmentRequiredScopes -AdditionalScopes @('DeviceManagementApps.Read.All'))
		if ('Directory.Read.All' -notin $irAppScopes -or (Test-GraphAccess -RequiredScopes $irAppScopes -NoWaitOnMissingScopes)) { throw 'App-only assignment lookup must fail before Graph access when Directory.Read.All is missing.' }
		$irProbe.Context.Scopes += 'Directory.Read.All'
		if (-not (Test-GraphAccess -RequiredScopes $irAppScopes -NoWaitOnMissingScopes)) { throw 'App-only assignment lookup should accept its complete permissions.' }
		foreach ($irAuthType in @('ManagedIdentity', 'EnvironmentVariable', 'UserProvidedAccessToken')) {
			$irProbe.Context.AuthType = $irAuthType
			$irProbe.Context.Account = ''
			if ('Directory.Read.All' -notin @(Get-IntunerAssignmentRequiredScopes -AdditionalScopes @())) { throw ('{0} must require application directory permission.' -f $irAuthType) }
		}
		[void](Test-GraphAccess -RequiredScopes @('User.Read.All') -NoWaitOnMissingScopes)
		$script:irLookupInventoryCache['users'] = 'cached'
		[void](Test-GraphAccess -RequiredScopes @('User.Read.All') -NoWaitOnMissingScopes)
		if ($script:irLookupInventoryCache.Count) { throw 'Supplied tokens without an identifiable account must not reuse cached data.' }
		$irProbe.Context.AuthType = 'Delegated'
		$irProbe.Context.Account = 'user'
		if ('Directory.Read.All' -in @(Get-IntunerAssignmentRequiredScopes -AdditionalScopes @())) { throw 'Delegated assignment lookup must not require Directory.Read.All.' }
		$irProbe.Context.TenantId = ''
		[void](Test-GraphAccess -RequiredScopes @('User.Read.All') -NoWaitOnMissingScopes)
		$script:irLookupInventoryCache['users'] = 'cached'
		[void](Test-GraphAccess -RequiredScopes @('User.Read.All') -NoWaitOnMissingScopes)
		if ($script:irLookupInventoryCache.Count) { throw 'An incomplete session identity must not reuse cached data.' }
	}
}
catch { $failures.Add(('Graph session cache and assignment permissions core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-GraphCollection', 'Get-IntunerLookupInventory', 'Find-IntunerLookupMatches')) {
			$irDefinition = $functions | Where-Object { $_.Name -eq $irName }
			Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		}
		function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) return $Uri }
		$script:irLookupInventoryCache = @{}
		$irTest = @{ FailPage = $false; Uris = [collections.generic.list[string]]::new() }
		function Invoke-MgGraphRequest {
			param($Method, $Uri, $ErrorAction)
			$irTest.Uris.Add($Uri)
			if ($Uri -match 'skiptoken=next') {
				if ($irTest.FailPage) { throw 'Mock next-page failure' }
				if ($Uri -match '/users') { return @{ value = @(@{ id = '2'; displayName = 'Florian Other'; userPrincipalName = 'other@contoso.com' }, @{ id = '3'; displayName = 'Literal'; mailNickname = "o'brien[*]" }, @{ id = '4'; displayName = 'Unrelated'; mail = 'middle@example.com' }) } }
				return @{ value = @(@{ id = '2'; deviceName = 'CHAR_HOSTNAME-02' }, @{ id = '3'; deviceName = "o'brien[*]" }) }
			}
			if ($Uri -match '/users') { return @{ value = @(@{ id = '1'; displayName = 'Florian Test'; userPrincipalName = 'florian@contoso.com'; mail = 'florian@contoso.com'; mailNickname = 'florian' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users?$skiptoken=next' } }
			if ($Uri -notmatch '/deviceManagement/managedDevices') { throw 'Device search must query only Intune-managed devices.' }
			return @{ value = @(@{ id = '1'; deviceName = 'CHAR_HOSTNAME-01' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?$skiptoken=next' }
		}
		foreach ($irCollection in @('users', 'devices')) {
			$irSelect = if ($irCollection -eq 'users') { 'id,displayName,userPrincipalName,mail,mailNickname' } else { 'id,deviceName' }
			$irTerm = if ($irCollection -eq 'users') { ' LORIAN ' } else { ' HAR_HOSTNAME ' }
			$irMatches = @(Find-IntunerLookupMatches -Collection $irCollection -SearchTerm $irTerm -Select $irSelect)
			if (($irMatches.id -join ',') -ne '1,2') { throw 'Substring, case, pagination or duplicate suppression failed.' }
			$irRequestCountAfterFirstSearch = $irTest.Uris.Count
			foreach ($irLiteral in @("o'brien", '[*]')) {
				if (@(Find-IntunerLookupMatches -Collection $irCollection -SearchTerm $irLiteral -Select $irSelect).Count -ne 1) { throw 'Literal punctuation search failed.' }
			}
			if ($irCollection -eq 'devices') {
				$irWildcard = @(Find-IntunerLookupMatches -Collection devices -SearchTerm 'CHAR*02' -Select $irSelect)
				$irAllDevices = @(Find-IntunerLookupMatches -Collection devices -SearchTerm '*' -Select $irSelect)
				if ($irWildcard.Count -ne 1 -or $irWildcard[0].id -ne '2' -or $irAllDevices.Count -ne 3) { throw 'Device * wildcards must match ordered substrings and * must include every managed device.' }
			}
			if ($irTest.Uris.Count -ne $irRequestCountAfterFirstSearch) { throw 'Repeated substring searches must reuse the short-lived inventory snapshot.' }
			if (@(Find-IntunerLookupMatches -Collection $irCollection -SearchTerm 'nomatch' -Select $irSelect).Count -ne 0) { throw 'No-match search failed.' }
		}
		if (@(Find-IntunerLookupMatches -Collection users -SearchTerm 'DDLE@' -Select 'id,displayName,userPrincipalName,mail,mailNickname').Count -ne 1) { throw 'Email substring search failed.' }
		$irTest.Uris.Clear()
		if (@(Find-IntunerLookupMatches -Collection users -SearchTerm '  ' -Select 'id,displayName').Count -ne 0 -or $irTest.Uris.Count -ne 0) { throw 'Blank query fetched inventory.' }
		$script:irLookupInventoryCache.Remove('users')
		$irTest.FailPage = $true
		$irPartial = @(); $irFailed = $false
		try { $irPartial = @(Find-IntunerLookupMatches -Collection users -SearchTerm 'lorian' -Select 'id,displayName') } catch { $irFailed = $true }
		if (-not $irFailed -or $irPartial.Count -ne 0) { throw 'Failed pagination yielded partial matches.' }
		if ($functionBodies['Invoke-UserLookup'] -notmatch 'Find-IntunerLookupMatches -Collection users -SearchTerm \$identity' -or
			$functionBodies['Invoke-UserLookup'] -match 'startswith\(' -or
			$functionBodies['Invoke-DeviceLookup'] -notmatch 'Find-IntunerLookupMatches -Collection devices -SearchTerm \$deviceName' -or
			$functionBodies['Find-IntunerLookupMatches'] -match 'deviceName eq') { throw 'Inventory searches must retain substring matching rather than an exact Graph filter.' }
		if ($functionBodies['Invoke-UserLookup'] -notmatch 'if \(\$users.Count -gt 1\)' -or $functionBodies['Invoke-UserLookup'] -notmatch 'Write-IntunerSearchMatch') { throw 'User substring matches must retain explicit multiple-result selection.' }
		if ($functionBodies['Show-DeviceLookupMenu'] -notmatch '\* = wildcard' -or
			$functionBodies['Get-IntunerUserDevices'] -notmatch 'serialNumber' -or
			$functionBodies['Get-IntunerUserDevices'] -notmatch 'Serial = \$device\.serialNumber' -or
			$functionBodies['Invoke-UserLookup'] -notmatch "'Name', 'Serial'") { throw 'Device Lookup must explain * wildcards and user device results must include serial numbers.' }
	}
}
catch { $failures.Add(('Substring lookup core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Get-IntunerSearchCategories', 'Get-IntunerDeviceAssignments', 'Get-IntunerAppPlatforms')) {
			$irDefinition = $functions | Where-Object { $_.Name -eq $irName } | Select-Object -First 1
			Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		}
		$script:deviceReportScopes = @('DeviceManagementManagedDevices.Read.All')
		$script:scriptReportScopes = @('DeviceManagementScripts.Read.All')
		$script:policyReportScopes = @('DeviceManagementConfiguration.Read.All')
		$script:appReportScopes = @('DeviceManagementApps.Read.All')
		$script:serviceConfigScopes = @('DeviceManagementServiceConfig.Read.All')
		$script:irDeviceAssignmentSnapshot = $null
		$script:irDeviceAssignmentCategorySnapshots = @{}
		$script:irGraphCacheIdentity = 'test-identity'
		$script:irDeviceMembershipCache = $null
		$irAssignmentTest = @{ Urls = [collections.generic.list[string]]::new(); Failure = '' }
		function Get-GraphCollection { param($Uri) return @() }
		function Get-IntunerBatchCollections {
			param($Collections)
			foreach ($request in $Collections) {
				$irAssignmentTest.Urls.Add([string]$request.Url)
				$items = [collections.generic.list[object]]::new()
				if ($request.Endpoint) {
					$itemId = ([string]$request.Endpoint -replace '/', '-') + '-item'
					$items.Add([pscustomobject]@{ id = $itemId; displayName = 'Mock item'; name = 'Mock item'; '@odata.type' = '#microsoft.graph.win32LobApp' })
				}
				$errors = [collections.generic.list[string]]::new()
				if (($irAssignmentTest.Failure -eq 'inventory' -and $request.Endpoint) -or ($irAssignmentTest.Failure -eq 'assignments' -and -not $request.Endpoint)) { $errors.Add('HTTP 429') }
				[pscustomobject]@{ Request = $request; Items = $items; Errors = $errors }
			}
		}
		function Get-IntunerAssignmentCollectionUri { param($CollectionPath, $Item) return ('/{0}/{1}/assignments' -f $CollectionPath, $Item.id) }
		function Resolve-IntunerAssignmentTargets { param($Assignments, $Contexts, [switch]$RequireKnownTarget) return @() }
		$irDevice = @{ id = 'managed-device'; azureADDeviceId = ''; userId = ''; operatingSystem = 'Windows' }
		[void](Get-IntunerDeviceAssignments -Device $irDevice -Category Apps)
		if ($irAssignmentTest.Urls.Count -ne 2 -or @($irAssignmentTest.Urls | Where-Object { $_ -notmatch 'deviceAppManagement/mobileApps' }).Count -gt 0) { throw 'Apps action must load only mobile-app inventory and its assignments.' }
		$irAssignmentTest.Urls.Clear()
		[void](Get-IntunerDeviceAssignments -Device $irDevice -Category Scripts)
		if ($irAssignmentTest.Urls.Count -ne 6 -or @($irAssignmentTest.Urls | Where-Object { $_ -notmatch 'deviceManagement/(deviceManagementScripts|deviceShellScripts|deviceHealthScripts)' }).Count -gt 0) { throw 'Scripts action must load only script and remediation inventories and their assignments.' }
		foreach ($irFailure in @('inventory', 'assignments')) {
			$script:irDeviceAssignmentCategorySnapshots = @{}
			$irAssignmentTest.Failure = $irFailure
			[void](Get-IntunerDeviceAssignments -Device $irDevice -Category Apps)
			if ($script:irDeviceAssignmentCategorySnapshots.ContainsKey('Apps:windows')) { throw 'Incomplete snapshots must not be cached.' }
			$irAssignmentTest.Urls.Clear()
			$irAssignmentTest.Failure = ''
			[void](Get-IntunerDeviceAssignments -Device $irDevice -Category Apps)
			if ($irAssignmentTest.Urls.Count -ne 2 -or -not $script:irDeviceAssignmentCategorySnapshots.ContainsKey('Apps:windows')) { throw 'A later lookup must retry incomplete sources and cache the complete result.' }
		}
	}
}
catch { $failures.Add(('Device assignment category core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Get-IntunerSearchCategories', 'Get-IntunerDeviceAssignments', 'Get-IntunerAppPlatforms', 'Resolve-IntunerAssignmentTargets', 'Get-IntunerAssignmentCollectionUri')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$script:irDeviceAssignmentCategorySnapshots = @{}
		$script:irGraphCacheIdentity = 'test-identity'
		$script:irDeviceMembershipCache = $null
		$irProbe = @{ FailMembership = $false; BatchCount = 0; MembershipBatches = 0; AssignmentIds = [collections.generic.list[string]]::new() }
		function Get-GraphCollection {
			param($Uri)
			if ($Uri -match '/managedDevices/.*/users$') { return @(@{ id = 'user'; userPrincipalName = 'user@example.test' }) }
			return @()
		}
		function Get-GraphErrorDetail { param($ErrorRecord) return $ErrorRecord.Exception.Message }
		function Get-IntunerBatchCollections {
			param($Collections, $ApiVersion)
			if ($ApiVersion -eq 'v1.0') { $irProbe.MembershipBatches++ } else { $irProbe.BatchCount++ }
			foreach ($request in $Collections) {
				$items = [collections.generic.list[object]]::new()
				$errors = [collections.generic.list[string]]::new()
				if ($request.Context) {
					if ($request.Context.Kind -eq 'Device' -and $irProbe.FailMembership) { $errors.Add('Device membership unavailable') }
					else {
						$groupId = if ($request.Context.Kind -eq 'Device') { 'device-group' } else { 'user-group' }
						$items.Add(@{ id = $groupId; '@odata.type' = '#microsoft.graph.group' })
					}
				}
				elseif ($request.Endpoint) {
					foreach ($app in @(
						@{ id = 'windows'; displayName = 'Windows'; '@odata.type' = '#microsoft.graph.win32LobApp' },
						@{ id = 'ios'; displayName = 'iOS'; '@odata.type' = '#microsoft.graph.iosStoreApp' },
						@{ id = 'web'; displayName = 'Web'; '@odata.type' = '#microsoft.graph.webApp' },
						@{ id = 'other'; displayName = 'Unlinked'; '@odata.type' = '#microsoft.graph.win32LobApp' },
						@{ id = 'user'; displayName = 'User group'; '@odata.type' = '#microsoft.graph.win32LobApp' },
						@{ id = 'excluded'; displayName = 'Excluded'; '@odata.type' = '#microsoft.graph.win32LobApp' },
						@{ id = 'unresolved'; displayName = 'Unsupported target'; '@odata.type' = '#microsoft.graph.win32LobApp' },
						@{ id = 'unknown'; displayName = 'Unknown'; '@odata.type' = '#microsoft.graph.newAppType' }
					)) { $items.Add($app) }
				}
				else {
					$irProbe.AssignmentIds.Add([string]$request.Id)
					$target = switch ($request.Id) {
						'windows' { @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'device-group' } }
						'ios' { @{ '@odata.type' = '#microsoft.graph.allDevicesAssignmentTarget' } }
						'web' { @{ '@odata.type' = '#microsoft.graph.allLicensedUsersAssignmentTarget' } }
						'other' { @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'other-group' } }
						'user' { @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'user-group' } }
						'excluded' { @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'device-group' } }
						'unresolved' { @{ '@odata.type' = '#microsoft.graph.futureAssignmentTarget' } }
						'unknown' { @{ '@odata.type' = '#microsoft.graph.allDevicesAssignmentTarget' } }
					}
					$items.Add(@{ intent = 'required'; target = $target })
					if ($request.Id -eq 'excluded') { $items.Add(@{ intent = 'required'; target = @{ '@odata.type' = '#microsoft.graph.exclusionGroupAssignmentTarget'; groupId = 'device-group' } }) }
				}
				[pscustomobject]@{ Request = $request; Items = $items; Errors = $errors }
			}
		}
		$device = @{ id = 'device'; azureADDeviceId = '11111111-1111-1111-1111-111111111111'; operatingSystem = 'Windows' }
		$windows = Get-IntunerDeviceAssignments -Device $device -Category Apps
		if ((@($windows.Rows | ForEach-Object Id | Sort-Object) -join ',') -ne 'user,web,windows' -or @($windows.Warnings | Where-Object { $_ -match 'platform could not be determined' }).Count -ne 1 -or @($windows.Warnings | Where-Object { $_ -match 'unsupported assignment targets' }).Count -ne 1) { throw 'Windows results must contain only known platform and user/device target matches, with unresolved-source warnings.' }
		if ('ios' -in $irProbe.AssignmentIds -or 'unknown' -notin $irProbe.AssignmentIds) { throw 'Incompatible apps must be skipped before assignment requests, while unknown platforms remain evaluable.' }
		$irProbe.AssignmentIds.Clear()
		$device.operatingSystem = 'iOS'
		$ios = Get-IntunerDeviceAssignments -Device $device -Category Apps
		if ((@($ios.Rows | ForEach-Object Id | Sort-Object) -join ',') -ne 'ios,web' -or $irProbe.BatchCount -ne 4 -or $irProbe.MembershipBatches -ne 1 -or 'windows' -in $irProbe.AssignmentIds) { throw 'Platform snapshots must be isolated and complete memberships reused.' }
		$script:irDeviceMembershipCache.LoadedAtUtc = [datetime]::UtcNow.AddMinutes(-3)
		$device.operatingSystem = 'Windows'; $irProbe.FailMembership = $true
		$incomplete = Get-IntunerDeviceAssignments -Device $device -Category Apps
		if ((@($incomplete.Rows | ForEach-Object Id | Sort-Object) -join ',') -ne 'user,web' -or @($incomplete.Warnings | Where-Object { $_ -match 'Device group membership unavailable' }).Count -ne 1 -or $null -ne $script:irDeviceMembershipCache) { throw 'Incomplete group membership must not invent matches or be cached.' }
		$device.operatingSystem = ''
		$unknown = Get-IntunerDeviceAssignments -Device $device -Category Apps
		if ($unknown.Rows.Count -ne 0 -or @($unknown.Warnings | Where-Object { $_ -match 'Device platform is unavailable' }).Count -ne 1) { throw 'Unknown device platform must not display unrelated apps.' }
	}
}
catch { $failures.Add(('Device app platform and target core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerLayout', 'Get-GraphCollection', 'Get-IntunerLookupInventory', 'Find-IntunerLookupMatches', 'Show-IntunerLookupSummary', 'Show-DeviceLookupMenu', 'Show-UserLookupMenu')) {
			$irDefinition = $functions | Where-Object { $_.Name -eq $irName }
			Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		}
		$script:irLookupInventoryCache = @{}
		$script:irLookupSummaryCache = @{}
		$script:irDeviceLookupSelect = 'id,deviceName,azureADDeviceId,userId,complianceState,model,manufacturer,operatingSystem,osVersion,userDisplayName,userPrincipalName,serialNumber,lastSyncDateTime,physicalMemoryInBytes,totalStorageSpaceInBytes,freeStorageSpaceInBytes'
		$irTest = @{ Allowed = $true; Mode = 'Normal'; Requests = [collections.generic.list[object]]::new(); Rows = [collections.generic.list[object]]::new(); Events = [collections.generic.list[string]]::new(); Messages = [collections.generic.list[string]]::new() }
		function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) return $Uri }
		function Test-GraphAccess { param($RequiredScopes, [switch]$NoWaitOnMissingScopes) $irTest.Scope = $RequiredScopes[0]; return $irTest.Allowed }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Invoke-MgGraphRequest {
			param($Method, $Uri, $Headers, $OutputType, $ErrorAction)
			$irTest.Requests.Add($PSBoundParameters)
			if ($irTest.Mode -eq 'Failure') { throw 'Mock forbidden' }
			if ($Uri -match '/deviceManagement/managedDevices') {
				if ($irTest.Mode -eq 'Empty') { return @{ value = @() } }
				if ($Uri -match 'skiptoken=next') {
					if ($irTest.Mode -eq 'PageFailure') { throw 'Mock next-page failure' }
					return @{ value = @(@{ id = '4'; operatingSystem = 'Windows' }, @{ id = '5'; operatingSystem = 'iOS' }, @{ id = '6'; operatingSystem = $null }) }
				}
				return @{ value = @(@{ id = '1'; operatingSystem = 'Windows' }, @{ id = '2'; operatingSystem = 'Windows' }, @{ id = '3'; operatingSystem = 'iOS' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?$skiptoken=next' }
			}
			if ($irTest.Mode -eq 'Empty') { return 0 }
			if ($irTest.Mode -eq 'Invalid') { return 'invalid' }
			if ($Uri -match '%20true') { return '8' }
			if ($Uri -match '%20false') { return '2' }
			if ($irTest.Mode -eq 'Changing') { return '11' }
			return '10'
		}
		function Write-IntunerCountHeader { param($ItemName, [switch]$ShortPercent) if (-not $ShortPercent) { throw 'Lookup percentage header must be short.' } }
		function Write-IntunerBold { param($Text, $ForegroundColor) }
		function Write-IntunerReportCount {
			param($Label, $Count, $Total, $Color, [switch]$Bold)
			$irTest.Rows.Add($PSBoundParameters)
			$irTest.Events.Add('row')
		}
		function Write-Host { param($Object, $ForegroundColor, [switch]$NoNewline) if ($Object) { $irTest.Messages.Add([string]$Object) } }
		function Show-IntunerHeader { param($View) $irTest.View = $View }
		function Read-IntunerInput { param($Prompt) $irTest.Events.Add('prompt'); return 'ESC' }
		foreach ($irCollection in @('users')) {
			$irTest.Requests.Clear(); $irTest.Rows.Clear(); $irTest.Events.Clear()
			if ($irCollection -eq 'users') { Show-UserLookupMenu } else { Show-DeviceLookupMenu }
			if (($irTest.Events -join ',') -ne 'row,row,row,prompt') { throw 'Lookup totals must appear before the search prompt.' }
			$irExpectedScope = 'User.Read.All'
			if ($irTest.Scope -ne $irExpectedScope -or $irTest.Requests.Count -ne 3) { throw 'Wrong lookup scope or number of queries.' }
			if ($irTest.Rows[0].Count -ne 10 -or $irTest.Rows[1].Count -ne 8 -or $irTest.Rows[2].Count -ne 2 -or -not $irTest.Rows[0].Bold) { throw 'Wrong all/enabled/disabled counts or baseline emphasis.' }
			foreach ($irRow in $irTest.Rows) { if ($irRow.Total -ne 10) { throw 'Wrong percentage denominator.' } }
			foreach ($irRequest in $irTest.Requests) {
				if ($irRequest.Headers.ConsistencyLevel -ne 'eventual' -or $irRequest.Method -ne 'GET' -or $irRequest.Uri -notlike "*/$irCollection/`$count*") { throw 'Wrong directory query or consistency header.' }
			}
		}
		$irTest.Requests.Clear(); $irTest.Rows.Clear(); $irTest.Events.Clear()
		Show-DeviceLookupMenu
		if ($irTest.View -ne 'Device Lookup (only Intune-managed devices)') { throw 'Device Lookup must identify the managed-device scope in its heading.' }
		if (($irTest.Events -join ',') -ne 'row,row,row,row,prompt') { throw 'Managed-device totals and platforms must appear before search.' }
		if ($irTest.Scope -ne 'DeviceManagementManagedDevices.Read.All' -or $irTest.Requests.Count -ne 2) { throw 'Managed-device summary must use Intune permission and follow pagination.' }
		[void](Find-IntunerLookupMatches -Collection devices -SearchTerm '*' -Select $script:irDeviceLookupSelect)
		if ($irTest.Requests.Count -ne 2) { throw 'The first device search must reuse the inventory loaded for the summary.' }
		if ($irTest.Rows[0].Label -ne 'All managed devices' -or $irTest.Rows[0].Count -ne 6 -or -not $irTest.Rows[0].Bold) { throw 'Wrong managed-device baseline.' }
		if ($irTest.Rows[1].Label -ne 'Windows' -or $irTest.Rows[1].Count -ne 3 -or $irTest.Rows[2].Label -ne 'iOS' -or $irTest.Rows[2].Count -ne 2 -or $irTest.Rows[3].Label -ne 'Unknown' -or $irTest.Rows[3].Count -ne 1) { throw 'Wrong managed-device platform breakdown.' }
		foreach ($irRow in $irTest.Rows) { if ($irRow.Total -ne 6 -or $irRow.Label -match 'Enabled|Disabled') { throw 'Managed-device percentages must use the inventory total, not Entra account status.' } }
		foreach ($irRequest in $irTest.Requests) { if ($irRequest.Method -ne 'GET' -or $irRequest.Uri -notmatch '/deviceManagement/managedDevices') { throw 'Device summary queried an inventory outside Intune.' } }
		foreach ($irMode in @('Empty', 'Failure', 'PageFailure')) {
			$irTest.Mode = $irMode; $irTest.Rows.Clear(); $irTest.Messages.Clear()
			$script:irLookupInventoryCache.Remove('devices')
			Show-IntunerLookupSummary -Collection devices
			if ($irMode -eq 'Empty' -and ($irTest.Rows.Count -ne 1 -or $irTest.Rows[0].Count -ne 0)) { throw 'Empty managed-device inventory failed.' }
			if ($irMode -ne 'Empty' -and ($irTest.Rows.Count -ne 0 -or ($irTest.Messages -join ' ') -notmatch 'unavailable')) { throw 'Failed inventory pages must not display partial managed-device totals.' }
		}
		foreach ($irMode in @('Empty', 'Failure', 'Invalid', 'Changing')) {
			$irTest.Mode = $irMode; $irTest.Rows.Clear(); $irTest.Messages.Clear()
			$script:irLookupSummaryCache.Remove('users')
			Show-IntunerLookupSummary -Collection users
			if ($irMode -eq 'Empty' -and ($irTest.Rows.Count -ne 3 -or $irTest.Rows[0].Total -ne 0)) { throw 'Empty-directory totals failed.' }
			if ($irMode -in @('Failure', 'Invalid') -and ($irTest.Rows.Count -ne 0 -or ($irTest.Messages -join ' ') -notmatch 'unavailable')) { throw 'Failed count query must warn without rendering fabricated totals.' }
			if ($irMode -eq 'Changing' -and ($irTest.Messages -join ' ') -notmatch 'do not reconcile') { throw 'Inconsistent counts must warn.' }
			if ($irMode -eq 'Changing') {
				$irRequestCountAfterSummary = $irTest.Requests.Count
				$irTest.Mode = 'Failure'
				Show-IntunerLookupSummary -Collection users
				if ($irTest.Requests.Count -ne $irRequestCountAfterSummary) { throw 'Repeated lookup visits must reuse cached summary counts.' }
			}
		}
		$irTest.Allowed = $false; $irTest.Requests.Clear(); $irTest.Events.Clear()
		Show-DeviceLookupMenu
		if ($irTest.Requests.Count -ne 0 -or ($irTest.Events -join ',') -ne 'prompt') { throw 'Missing count permission must skip queries but preserve the search prompt.' }
		# Exercise the real shared formatter for percentages and the zero denominator.
		$irDefinition = $functions | Where-Object { $_.Name -eq 'Write-IntunerReportCount' }
		Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		$irTest.Messages.Clear()
		Write-IntunerReportCount -Label 'Enabled users' -Count 8 -Total 10
		Write-IntunerReportCount -Label 'Disabled users' -Count 2 -Total 10
		Write-IntunerReportCount -Label 'All users' -Count 0 -Total 0
		$irOutput = $irTest.Messages -join ' '
		if ($irOutput -notmatch '80[.,]00%' -or $irOutput -notmatch '20[.,]00%' -or $irOutput -notmatch '\s0[.,]00%') { throw 'Lookup percentages or zero denominator failed.' }
	}
}
catch { $failures.Add(('Lookup summary core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Write-IntunerReportCount', 'Write-IntunerCountHeader')) {
			$irDefinition = $functions | Where-Object { $_.Name -eq $irName }
			Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		}
		$irCountOutput = [System.Text.StringBuilder]::new()
		function Get-IntunerLayout { param($Width, $Height) return @{ ContentWidth = $irContentWidth } }
		function Write-Host { param($Object, $ForegroundColor, [switch]$NoNewline) [void]$irCountOutput.Append([string]$Object) }
		function Write-IntunerBold { param($Text, $ForegroundColor, [switch]$NoNewline) [void]$irCountOutput.Append($Text) }
		foreach ($irContentWidth in @(38, 62, 94)) {
			foreach ($irLabel in @('All users', 'All managed devices')) {
				[void]$irCountOutput.Clear()
				Write-IntunerReportCount -Label $irLabel -Count 123456 -Total 123456 -Bold
				if ($irCountOutput.Length -ne ($irContentWidth - 2) -or $irCountOutput.ToString() -notmatch '100[.,]00%$') { throw 'Count rows must keep the percentage sign within Content width.' }
			}
			[void]$irCountOutput.Clear()
			Write-IntunerCountHeader -ItemName 'users'
			if ($irCountOutput.Length -ne (2 * ($irContentWidth - 2))) { throw 'Count header and separator must match count-row width.' }
		}
	}
}
catch { $failures.Add(('Count row width core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Get-IntunerAuditViews', 'Show-IntunerAuditMenu')) {
			$irDefinition = $functions | Where-Object { $_.Name -eq $irName }
			Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		}
		$irAuditState = @{ Keys = [collections.generic.list[string]]::new(); Modes = [collections.generic.list[int]]::new(); Answers = [collections.generic.queue[string]]::new() }
		$irAuditState.Answers.Enqueue('0'); $irAuditState.Answers.Enqueue('ESC')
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
		if (($irAuditState.Keys | Select-Object -First 9) -join ',' -ne '0,1,2,3,4,5,6,7,8' -or ($irAuditState.Modes -join ',') -ne '9') { throw 'Audit search must be first and key 0 must invoke mode 9 after merging the time-window views.' }
		foreach ($irEntryFunction in @('Show-DeviceLookupMenu', 'Show-UserLookupMenu', 'Show-IntunerGlobalSearch', 'Show-IntunerHygieneMenu')) {
			if ($functionBodies[$irEntryFunction] -match 'hostname \(blank or ESC|email \(ENTER or ESC|multiple; ENTER or ESC') { throw 'Entry prompts must not repeat return navigation from the footer.' }
		}
	}
}
catch { $failures.Add(('Audit menu and entry prompts core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		$irDefinition = $functions | Where-Object { $_.Name -eq 'Connect-IntunerGraph' }
		Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		$irTest = @{ Context = $null; Answer = ''; Mode = 'Success'; Parameters = $null; Prompts = 0 }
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
		if (-not (Connect-IntunerGraph) -or $irTest.Parameters.Scopes[0] -ne 'https://graph.microsoft.com/.default' -or $irTest.Parameters.ContextScope -ne 'Process' -or $irTest.Prompts -ne 1) { throw 'Fresh startup must request consented defaults with Process context.' }
		$irTest.Context = [pscustomobject]@{ AuthType = 'Delegated'; Scopes = @('User.Read.All'); Account = 'user@contoso.com'; ClientId = 'client'; TenantId = 'tenant'; Environment = 'USGov' }
		$irTest.Prompts = 0
		if (-not (Connect-IntunerGraph)) { throw 'Existing delegated session refresh failed.' }
		if ($irTest.Parameters.Scopes[0] -ne 'https://graph.microsoft.us/.default' -or $irTest.Parameters.LoginHint -ne 'user@contoso.com' -or $irTest.Parameters.ClientId -ne 'client' -or $irTest.Parameters.TenantId -ne 'tenant' -or $irTest.Parameters.Environment -ne 'USGov' -or $irTest.Prompts -ne 0) { throw 'Existing account, tenant, client or cloud was lost.' }
		$irTest.Mode = 'Failure'
		if (Connect-IntunerGraph) { throw 'Failed sign-in must not report success.' }
		$irTest.Context = $null; $irTest.Answer = ''; $irTest.Mode = 'NoContext'
		if (Connect-IntunerGraph) { throw 'Sign-in without a context must not report success.' }
		$irTest.Context = $null; $irTest.Answer = 'N'; $irTest.Parameters = $null
		if ((Connect-IntunerGraph) -or $null -ne $irTest.Parameters) { throw 'Declined connection must not authenticate.' }
		$irTest.Context = [pscustomobject]@{ AuthType = 'AppOnly' }; $irTest.Parameters = $null
		if (-not (Connect-IntunerGraph) -or $null -ne $irTest.Parameters) { throw 'App-only session must be unchanged.' }
		$irAboutText = $functionBodies['Show-AboutIntuner']
		if ($irAboutText -match 'Other scopes enabled|\$irAdditionalScopes' -or
			-not $irAboutText.Contains('foreach ($scope in $scopes)') -or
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
		function Get-MgContext { param($ErrorAction) return $irTest.Context }
		function Test-GraphAccess { param($RequiredScopes, [switch]$NoWaitOnMissingScopes) $irTest.Required = @($RequiredScopes); return $true }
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
		$irTest = @{ Context = $null; Lines = [collections.generic.list[string]]::new(); Answers = [collections.generic.queue[string]]::new(); Requested = @(); Reconnect = @() }
		function Get-MgContext { param($ErrorAction) return $irTest.Context }
		function Test-IntunerApplicationAuth { param($Context) return $null -eq $Context -or $Context.AuthType -ne 'Delegated' }
		function Show-IntunerHeader { param($View) }
		function Write-Host { param($Object, $ForegroundColor, [switch]$NoNewline) $irTest.Lines.Add([string]$Object) }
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
				$irTest.Lines.Clear(); $irTest.Answers.Enqueue('ESC')
				Show-AboutIntuner
				$irShown = @($irTest.Lines | Where-Object { $_ -match '^Organization\.Read\.All\s*$' }).Count -gt 0
				if ($irShown -ne $irCase.Visible) { throw ('Wrong organization scope visibility for {0}: {1}' -f $irCase.AuthType, ($irCase.Scopes -join ',')) }
			}
			$irTest.Context = [pscustomobject]@{ AuthType = 'Delegated'; Scopes = @('User.Read'); Account = 'user'; ClientId = 'client'; TenantId = 'tenant'; Environment = 'Global' }
			$irTest.Answers.Enqueue('M'); $irTest.Answers.Enqueue('R'); $irTest.Answers.Enqueue(''); $irTest.Answers.Enqueue('ESC')
			Show-AboutIntuner
			if ('Organization.Read.All' -in $irTest.Requested -or 'Organization.Read.All' -in $irTest.Reconnect -or 'DeviceManagementManagedDevices.Read.All' -notin $irTest.Requested) { throw 'About must exclude an unnecessary organization scope from requests and reconnects while retaining other missing scopes.' }
			$irTest.Context.Scopes = @('User.Read.All'); $irTest.Requested = @()
			$irTest.Answers.Enqueue('M'); $irTest.Answers.Enqueue('ESC')
			Show-AboutIntuner
			if ('Organization.Read.All' -notin $irTest.Requested) { throw 'About must retain the organization scope request when no suitable alternative is present.' }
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
		foreach ($irName in @('Show-IntunerAppUpdateReport', 'Compare-IntunerAppVersion')) {
			$irDefinition = $functions | Where-Object { $_.Name -eq $irName }
			Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		}
		$irTest = @{ Rows = @(); Warnings = @(); Requests = @(); Failure = $false }
		function Show-IntunerHeader { param($View) }
		function Test-GraphAccess { param($RequiredScopes) return $true }
		function Get-IntunerAppUpdateMappings { param($Path) return [pscustomobject]@{ WingetId = 'Example.App'; IntuneAppId = '11111111-1111-1111-1111-111111111111'; DetectedName = 'Example'; DetectedPublisher = 'Example Corp' } }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Get-GraphCollection {
			param($Uri)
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
		if (@($irTest.Rows | Where-Object { $_.Kind -eq 'Package' -and $_.Application -eq 'Example' -and $_.Status -eq 'Outdated' }).Count -ne 1 -or
			@($irTest.Rows | Where-Object { $_.Kind -eq 'Device' -and $_.Device -eq 'PC-1' -and $_.Status -eq 'Current' }).Count -ne 1 -or
			@($irTest.Rows | Where-Object { $_.Device -eq 'Mac-1' }).Count -ne 0 -or
			@($irTest.Rows | Where-Object { $_.Application -eq 'Other' -and $_.Status -eq 'Unknown' }).Count -ne 2) { throw 'Package, device, platform, or unmapped results are incorrect.' }
		$irTest.Failure = $true
		Show-IntunerAppUpdateReport
		if (@($irTest.Rows | Where-Object { $_.Device -eq 'Unavailable' -and $_.Status -eq 'Unknown' }).Count -ne 1 -or ($irTest.Warnings -join ' ') -notmatch 'HTTP 403') { throw 'Incomplete device inventory must remain unknown and show its error.' }
	}
}
catch { $failures.Add(('Windows app update report regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Get-GraphErrorDetail', 'Get-IntunerServiceHealthColor', 'Show-IntuneServiceHealthReport')) {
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
		$irState = @{ Mode = 'DetailFailure'; Output = [collections.generic.list[string]]::new(); Rows = @(); Pending = ''; Colors = [collections.generic.list[object]]::new() }
		function Show-IntunerHeader { param($View) }
		function Test-GraphAccess { param($RequiredScopes) return $true }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Write-Host {
			param($Object, $ForegroundColor, [switch]$NoNewline)
			$irState.Colors.Add(@{ Text = [string]$Object; Color = [string]$ForegroundColor })
			$irState.Pending += [string]$Object
			if (-not $NoNewline) { $irState.Output.Add($irState.Pending); $irState.Pending = '' }
		}
		function Write-IntunerBold { param($Text, $ForegroundColor) $irState.Output.Add([string]$Text) }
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
				foreach ($irNumber in @(3, 1, 7, 2, 6, 4, 5)) {
					$irModified = '2026-11-0{0}T00:00:00Z' -f $irNumber
					if ($irNumber -eq 6) { $irModified = '2026-11-07T01:00:00+02:00' }
					[pscustomobject]@{ id = "IT$irNumber"; service = 'Microsoft Intune'; title = "Case $irNumber"; status = 'serviceRestored'; isResolved = $true; lastModifiedDateTime = $irModified }
				}
				[pscustomobject]@{ id = 'EX9'; service = 'Exchange'; title = 'Unrelated'; lastModifiedDateTime = '2026-12-01T00:00:00Z' }
				return
			}
			return @()
		}
		foreach ($irMode in @('DetailFailure', 'Empty', 'Found', 'OverviewFailure', 'History')) {
			$irState.Mode = $irMode; $irState.Output.Clear(); $irState.Rows = @(); $irState.Colors.Clear()
			Show-IntuneServiceHealthReport
			$irOutput = $irState.Output -join ' '
			if ($irOutput -match 'Exchange') { throw 'Non-Intune service health was displayed.' }
			if ($irMode -eq 'Found' -and @($irState.Colors | Where-Object { $_.Text.Trim() -eq 'investigating' -and $_.Color -eq 'Red' }).Count -ne 1) { throw 'Only the issue status cell must receive its health color.' }
			if ($irMode -eq 'DetailFailure' -and ($irOutput -notmatch 'Issue check incomplete' -or $irOutput -match 'No Intune issues|Issues returned: 0|x-instance:')) { throw 'Failed issue check was reported as no issues or contained header noise.' }
			if ($irMode -eq 'Empty' -and ($irOutput -notmatch 'Issues returned: 0' -or $irOutput -notmatch 'No Intune issues were returned' -or $irOutput -match 'incomplete')) { throw 'Successful empty issue check failed.' }
						if ($irMode -eq 'Found' -and ($irOutput -notmatch 'ID\s+Status\s+Updated\s+Resolved' -or $irOutput -notmatch 'IT123\s+investigating' -or $irOutput -notmatch 'Title: Mock Intune issue' -or $irOutput -match 'No Intune issues')) { throw 'Populated issue layout failed.' }
			if ($irMode -eq 'OverviewFailure' -and ($irOutput -notmatch 'service health request failed' -or $irOutput -match 'reports Intune as operational')) { throw 'Failed overview was reported as operational.' }
			if ($irMode -eq 'History') {
				$irRows = @($irState.Output | Where-Object { $_ -match '^IT\d+\s+' })
				$irIds = @($irRows | ForEach-Object { ($_ -split '\s+')[0] })
				if (($irIds -join ',') -ne 'IT7,IT6,IT5,IT4,IT3' -or @($irState.Output | Where-Object { $_ -match 'Title: Case [1-7]' }).Count -ne 5) { throw 'Intune-only latest-five history, resolved inclusion or timestamp ordering failed.' }
								$irHeader = @($irState.Output | Where-Object { $_ -match '^ID\s+Status\s+Updated\s+Resolved$' }) | Select-Object -First 1
								if (-not $irHeader -or $irState.Output.IndexOf('Status: serviceOperational') -ge $irState.Output.IndexOf($irHeader)) { throw 'Current service state must precede the four-column cases table.' }
								$irTitleIndex = $irState.Output.IndexOf('Title: Case 7')
								$irNextRow = @($irRows | Where-Object { $_ -match '^IT6\s+' }) | Select-Object -First 1
								if ($irTitleIndex -lt 0 -or $irTitleIndex -ge $irState.Output.IndexOf($irNextRow) -or $irState.Output[$irTitleIndex + 1] -ne '') { throw 'Case title must occupy its own line with a blank line before the next record.' }
			}
		}
	}
}
catch { $failures.Add(('Service health core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Get-IntunerLayout', 'Get-GraphErrorDetail', 'Write-IntunerDeviceDetails', 'Invoke-DeviceLookup', 'Test-IntunerApplicationAuth', 'Get-IntunerAssignmentRequiredScopes', 'Show-IntunerGlobalSearch', 'Read-IntunerMenuSelection', 'Write-IntunerTable', 'Write-IntunerCatalogSearchResults', 'ConvertFrom-IntunerSearchQuery', 'Wait-IntunerReport', 'Show-ReportCategoriesMenu', 'Show-RemediationsOverviewReport')) {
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
			param($RequiredScopes)
			$irState.CheckedScopes = @($RequiredScopes)
			if ($irState.DenyPolicy -and 'DeviceManagementConfiguration.Read.All' -in $RequiredScopes) { return $false }
			return $true
		}
		function Invoke-WithSpinner { param($Action) & $Action }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irState.Prompts.Add([string]$Prompt); return $irState.Answers.Dequeue() }
		function Write-Host { param($Object, $ForegroundColor, $BackgroundColor, [switch]$NoNewline) $irState.Colors.Add(@{ Text = [string]$Object; Color = [string]$ForegroundColor; Background = [string]$BackgroundColor }) }
		function Write-IntunerBold { param($Text, $ForegroundColor, [switch]$NoNewline) $irState.Colors.Add(@{ Text = [string]$Text; Color = [string]$ForegroundColor }) }
		Write-IntunerTable -Rows @([pscustomobject]@{ Name = 'Config [x] [X]'; Id = 'one' }) -Property @('Name', 'Id') -SearchTerm '[x]'
		if (@($irState.Colors | Where-Object { $_.Color -eq 'Green' -and $_.Text -imatch '^\[x\]$' }).Count -ne 2) { throw 'Literal repeated result highlighting failed.' }
		function Write-IntunerTable { param($Rows, $Property, $SearchTerm, [switch]$ColorAppState) $irState.Rows = $Rows; $irState.TableProperty = @($Property); $irState.SearchTerm = $SearchTerm; if ('Number' -in $Property) { $irState.Choices = $Rows } }
		function Find-IntunerLookupMatches { param($Collection, $SearchTerm, $Select) return @([pscustomobject]@{ id = 'b'; deviceName = 'ASC-DE32'; serialNumber = 'B'; complianceState = 'noncompliant' }, [pscustomobject]@{ id = 'a'; deviceName = 'ASC-DE31'; serialNumber = 'A'; complianceState = 'compliant' }) }
		function Invoke-MgGraphRequest { param($Method, $Uri, $ErrorAction) $irState.Events.Add($Uri); return @{} }
		function Get-GraphCollection {
			param($Uri, [switch]$RetryThrottle)
			if ($Uri -match '/deviceCompliancePolicyStates$') { $irState.Events.Add('compliance') }
			if ($irState.Throttle -and $Uri -match '/device(?:CompliancePolicy|Configuration)States$') { throw ('TooManyRequests: internal payload ' * 100) }
			if ($Uri -match '/deviceCompliancePolicyStates$') { return @([pscustomobject]@{ displayName = 'Compliance A'; state = 'compliant' }, [pscustomobject]@{ displayName = 'Compliance A'; state = 'compliant' }, [pscustomobject]@{ displayName = 'Compliance A'; state = 'error' }) }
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
		if ($irState.Events[-1] -ne 'Serial number' -or @($irState.Events | Where-Object { $_ -in @('compliance', 'configuration', 'analytics') }).Count -gt 0 -or $irState.Prompts[-1] -ne 'Press ENTER for another device, or ESC to return: ') { throw 'Initial device view must stop at serial and defer related data until an action.' }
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
		if ((Invoke-DeviceLookup -DeviceName 'SC-DE3') -ne 'ESC' -or 'sync:a' -notin $irState.Events -or @($irState.Events | Where-Object { $_ -match '/managedDevices/a\?' }).Count -ne 1 -or @($irState.Prompts | Where-Object { $_ -eq 'Select a device number: ' }).Count -ne 1 -or @($irState.Prompts | Where-Object { $_ -eq 'Press ENTER for another device, or ESC to return: ' }).Count -ne 2) { throw 'Sync must target the selected device and stay on its detail view without repeating the search.' }
		$script:irUiActive = $true; $script:irUiActions = [collections.generic.list[object]]::new()
		$irState.ActionSnapshots = [collections.generic.list[string]]::new()
		function Show-IntunerHeader { param($View) $script:irUiActions.Clear() }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) if ($Prompt -like 'Press ENTER for another device*') { $irState.ActionSnapshots.Add(($script:irUiActions.Key -join ',')) }; return $irState.Answers.Dequeue() }
		$irState.Answers.Enqueue('1'); $irState.Answers.Enqueue('C'); $irState.Answers.Enqueue('ESC')
		[void](Invoke-DeviceLookup -DeviceName 'SC-DE3')
		if ($irState.ActionSnapshots.Count -ne 2 -or @($irState.ActionSnapshots | Where-Object { $_ -ne 'S,C,P,A,T' }).Count) { throw 'Device sidebar actions must survive detail-view redraws.' }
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
		if (($irState.Routes -join ',') -ne 'Apps,Devices,Policies,Scripts' -or (($irState.Keys | Select-Object -First 4) -join ',') -ne '1,2,3,4' -or $irState.Labels[0] -ne 'Application Reports') { throw 'Report category order, label, numbering or routing failed.' }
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
		if (@($irState.Colors | Where-Object { $_.Text -eq '0' -and $_.Color -eq 'Yellow' }).Count -ne 1 -or @($irState.Colors | Where-Object { $_.Text -eq '1' -and $_.Color -eq 'Green' }).Count -ne 1 -or $irState.SearchTerm -ne 'needle' -or $irState.TableProperty[0] -ne 'Rank' -or $irState.Rows[0].Rank -ne 42 -or @($irState.Prompts | Where-Object { $_ -match 'Search with words' -and $_ -match '\bENTER\b' }).Count -gt 0 -or $functionBodies['Read-IntunerInput'] -notmatch '\^Search with words') { throw 'Global-search count colors, result highlighting, ranked result column, or search prompt/cache wording regressed.' }
		$irState.Colors.Clear(); $irState.Answers.Enqueue('1'); $irState.Answers.Enqueue('  "one two" *  '); $irState.Answers.Enqueue('ESC')
		Show-IntunerGlobalSearch
		if (($irState.SelectedCategories -join ',') -ne 'Scripts') { throw 'Search shortcuts must select the category shown at that position.' }
		if ($irState.RequestedSearchTerm -cne '"one two" *' -or @($irState.Colors | Where-Object { $_.Text -ceq 'Results for: "one two" *' }).Count -ne 1) { throw 'Results must preserve the submitted quoted phrase and wildcard after trimming surrounding whitespace.' }
		foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerSearchCategories', 'ConvertFrom-IntunerSearchQuery', 'Get-IntunerSearchRank', 'Format-IntunerCatalogDescription', 'Get-IntunerSearchResults', 'Get-IntunerBatchCollections')) {
			$irDefinition = $functions | Where-Object { $_.Name -eq $irName } | Select-Object -First 1
			Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
		}
		$script:policyReportScopes = @('read')
		$script:irGraphCacheIdentity = $null
		$script:irSearchInventoryCache = @{}
		$irSearchTerms = @(@{ id = '1'; deviceName = 'Alpha Beta Setting' }, @{ id = '2'; deviceName = 'Beta Alpha Setting' }, @{ id = '3'; deviceName = 'Alpha Only' })
		$irSearchSettings = @(@{ id = '1'; displayName = 'Require Wi-Fi encryption'; name = 'device_wifi_encryption'; description = 'Set wireless security'; helpText = ''; keywords = @('wireless', 'protection') }, @{ id = '2'; displayName = 'Encryption choice'; name = 'encryption'; description = 'For Wi-Fi devices'; helpText = ''; keywords = @() }, @{ id = '3'; displayName = 'Wi-Fi protection'; name = 'wireless'; description = 'Encryption control'; helpText = ''; keywords = @() }, @{ id = '4'; displayName = 'Wi-Fi network'; name = 'wireless'; description = 'Network options'; helpText = ''; keywords = @() })
		$irSearchRequests = [collections.generic.list[string]]::new()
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
		function Start-Sleep { param($Seconds) $irState.SearchDelay = $Seconds }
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
		$irCatalog = @(Get-IntunerSearchCategories | Where-Object Name -eq 'Available Catalog Settings')
		$irCatalogMatches = @(Get-IntunerSearchResults -Categories $irCatalog -SearchTerm 'Wi-Fi encryption')
		if ($irCatalog.Count -ne 1 -or $irCatalog[0].Endpoints[0].Path -ne 'deviceManagement/configurationSettings' -or $irCatalogMatches[0].Matches.Count -ne 4 -or $irCatalogMatches[0].Matches[0].Rank -le $irCatalogMatches[0].Matches[1].Rank -or $irCatalogMatches[0].Matches[0].Description -ne 'Set wireless security') { throw 'Available catalog settings category, partial metadata search, or ranking failed.' }
		$irCatalogPhrase = @(Get-IntunerSearchResults -Categories $irCatalog -SearchTerm '"Wi-Fi encryption"')
		if ($irCatalogPhrase[0].Matches.Count -ne 1 -or $irSearchRequests[$irSearchRequests.Count - 1] -notmatch 'deviceManagement/configurationSettings\?\$select=id,name,displayName,description,helpText,keywords' -or $irSearchRequests[$irSearchRequests.Count - 1] -match 'category') { throw 'Available catalog settings phrase or supported metadata request failed.' }
		$irCatalogRow = [pscustomobject]@{ Rank = 125; Name = 'Defender Wi-Fi protection'; Type = 'configurationSettings'; Description = 'Enable Wi-Fi protection for Defender'; Id = ('setting-' + ('x' * 90)) }
		$irState.Colors.Clear()
		Write-IntunerCatalogSearchResults -Rows @($irCatalogRow) -QueryTerms @(ConvertFrom-IntunerSearchQuery 'Wi-Fi Defender')
		$irCatalogOutput = @($irState.Colors | ForEach-Object { $_.Text })
		$irCatalogCombined = $irCatalogOutput -join ''
		$irFirstCatalogRow = @($irState.Colors | Where-Object { $_.Text -match '^125\s+Defender Wi-Fi protection' }) | Select-Object -First 1
		$irHighlightedCatalogTerms = @($irState.Colors | Where-Object { $_.Color -eq 'Green' } | ForEach-Object { $_.Text }) -join ''
		if (-not $irFirstCatalogRow -or $irCatalogOutput[0] -notmatch '^Rank\s+Name' -or $irCatalogOutput[0] -match 'Category' -or $irCatalogCombined -notmatch 'Description: Enable Wi-Fi protection for Defender' -or $irCatalogCombined -notmatch 'ID: setting-' -or $irHighlightedCatalogTerms -notmatch 'Wi-Fi.*Defender' -or $irCatalogOutput[-1] -ne '' -or $irCatalogOutput[-2] -ne '') { throw 'Catalog results must use full-width rank/name rows, wrapped description and ID lines, term highlighting, and blank separators.' }
		$irState.Colors.Clear()
		$irAlternateCatalogRow = [pscustomobject]@{ Rank = 100; Name = 'Another setting'; Type = 'anotherCatalog'; Category = 'Network'; Description = 'Defender setting'; Id = 'setting-2' }
		Write-IntunerCatalogSearchResults -Rows @($irCatalogRow, $irAlternateCatalogRow) -QueryTerms @(ConvertFrom-IntunerSearchQuery 'Defender')
		if (@($irState.Colors | Where-Object { $_.Text -match '^Rank\s+Name\s+Type' }).Count -ne 1) { throw 'Catalog Type must appear only when results span multiple endpoint types.' }
		function Get-IntunerSearchCategories { return @(@{ Name = 'Available Catalog Settings'; Scopes = @('read') }) }
		function Get-IntunerSearchResults { param($Categories, $SearchTerm) $irMatches = [collections.generic.list[object]]::new(); $irMatches.Add($irCatalogRow); return @([pscustomobject]@{ Category = 'Available Catalog Settings'; Errors = @(); Matches = $irMatches }) }
		$irState.TableProperty = @(); $irState.Colors.Clear()
		$irState.Answers.Enqueue('ALL'); $irState.Answers.Enqueue('Defender'); $irState.Answers.Enqueue('ESC')
		Show-IntunerGlobalSearch
		$irGlobalCatalogOutput = @($irState.Colors | ForEach-Object { $_.Text }) -join ''
		if ($irState.TableProperty.Count -gt 0 -or $irGlobalCatalogOutput -notmatch 'Description:.*ID: setting-') { throw 'Available Catalog Settings must use its dedicated result renderer.' }
		function New-ManagedDeviceCollectionUri { param($Platforms, $Select) return 'managedDevices' }
		function Get-IntunerReportDevices { param($Platforms, $Select) Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $Platforms -Select $Select) }
		function Get-IntunerAssignedObjects {
			param($CollectionUri)
			return @([pscustomobject]@{ Item = @{ displayName = 'Unlinked package'; id = 'u' }; Assignments = @() }, [pscustomobject]@{ Item = @{ displayName = 'Linked package'; id = 'l' }; Assignments = @(@{ id = 'assignment' }) })
		}
		function Write-IntunerReportCount { param($Label, $Count, $Total, $Color, [switch]$Bold) }
		function Write-IntunerCountHeader { param($ItemName, [switch]$ShortPercent) }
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
				$irVersionPattern = '(?m)^## VERSION\r?\n{0}\r?$' -f [regex]::Escape($irExpectedVersion)
				if ($irReadme -notmatch $irVersionPattern) { throw 'README version must match the displayed application version.' }
	}
}
catch { $failures.Add(('Interactive view core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Get-IntunerSearchCategories', 'Get-IntunerHygieneChecks', 'Get-IntunerSearchRank', 'ConvertFrom-IntunerSearchQuery', 'Write-IntunerReportWarnings', 'Read-IntunerMenuSelection', 'Read-IntunerPlatformSelection')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		if (@(Get-IntunerHygieneChecks | Where-Object { 'Available Catalog Settings' -in $_.Categories }).Count) { throw 'Catalog definitions must not enter hygiene scans.' }
		$irTerms = @(ConvertFrom-IntunerSearchQuery 'alpha beta')
		$irTitle = Get-IntunerSearchRank -Name 'Alpha control' -SearchableText 'Alpha control beta' -QueryTerms $irTerms -AllowPartialMatches
		$irDescription = Get-IntunerSearchRank -Name 'Other control' -SearchableText 'Other control alpha beta' -QueryTerms $irTerms -AllowPartialMatches
		$irRepeated = Get-IntunerSearchRank -Name 'Other control' -SearchableText 'Other control alpha beta alpha' -QueryTerms $irTerms -AllowPartialMatches
		$irPartial = Get-IntunerSearchRank -Name 'Alpha' -SearchableText ('Alpha ' * 100) -QueryTerms $irTerms -AllowPartialMatches
		if ($irTitle -le $irDescription -or $irRepeated -le $irDescription -or $irDescription -le $irPartial) { throw 'Ranking must reward titles, frequency and full term coverage without repetition overwhelming coverage.' }
		$irMessages = [collections.generic.list[string]]::new()
		function Write-Host { param($Object, $ForegroundColor) $irMessages.Add([string]$Object) }
		$irWarnings = @(1..30 | ForEach-Object { "Policy $_ assignments unavailable: HTTP 400: Missing assignments." })
		$irWarnings += @('Group membership unavailable for 12f33207-7281-416b-8c5d-7f5e1b62be14: Resource 12f33207-7281-416b-8c5d-7f5e1b62be14 does not exist.', 'Group membership unavailable for 1efa473f-bb46-4dcf-8b54-0672bb92c021: Resource 1efa473f-bb46-4dcf-8b54-0672bb92c021 does not exist.', 'Another failure')
		Write-IntunerReportWarnings -Warnings $irWarnings
		if ($irMessages.Count -ne 3 -or $irMessages[0] -notmatch '30 occurrences' -or $irMessages[1] -notmatch '2 occurrences' -or $irMessages[2] -notmatch '1 additional') { throw 'Repeated assignment and missing-group errors must be grouped and bounded.' }
		$irMessages.Clear()
		Write-IntunerReportWarnings -Warnings @('Assignments unavailable: error', 'Filter data unavailable: error', 'Coverage note') -MaxGroups 8
		if ($irMessages.Count -ne 3 -or ($irMessages -join ' ') -notmatch 'Assignments unavailable' -or ($irMessages -join ' ') -notmatch 'Filter data unavailable') { throw 'Warning summaries must be able to display all source failures.' }
		if ($functionBodies['Show-IntunerHygieneScan'] -notmatch 'Write-IntunerReportWarnings -Warnings \$data.Warnings') { throw 'Hygiene views must use bounded warning summaries.' }
		$irInputState = @{ Answers = [collections.generic.queue[string]]::new(); Modes = [collections.generic.list[bool]]::new() }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irInputState.Modes.Add([bool]$SingleKey); return $irInputState.Answers.Dequeue() }
		foreach ($irCase in @(@{ Key = '4'; Expected = '4' }, @{ Key = 'A'; Expected = '10' }, @{ Key = 'G'; Expected = '16' }, @{ Key = '0'; Expected = 'ALL' }, @{ Key = 'ESC'; Expected = 'ESC' })) {
			$irInputState.Answers.Enqueue($irCase.Key)
			if ((Read-IntunerMenuSelection -Prompt 'Select queries: ' -ChoiceCount 16) -ne $irCase.Expected -or -not $irInputState.Modes[-1]) { throw 'Menu shortcuts must resolve immediately without ENTER.' }
		}
		$irInputState.Answers.Enqueue('0')
		if ((Read-IntunerMenuSelection -Prompt 'Select queries: ' -ChoiceCount 16 -NoAll) -ne '?') { throw 'Hygiene Scanner must reject the 0 shortcut without changing other menus.' }
		$irInputState.Answers.Enqueue('F'); $irInputState.Answers.Enqueue('G')
		if ((Read-IntunerMenuSelection -Prompt 'Select queries: ' -ChoiceCount 15 -NoAll) -ne '15' -or (Read-IntunerMenuSelection -Prompt 'Select queries: ' -ChoiceCount 15 -NoAll) -ne '?') { throw 'Hygiene shortcuts must end at F after removing the age check.' }
		$irInputState.Answers.Enqueue('M'); $irInputState.Answers.Enqueue('1,10,16')
		if ((Read-IntunerMenuSelection -Prompt 'Select queries: ' -ChoiceCount 16) -ne '1,10,16' -or -not $irInputState.Modes[-2] -or $irInputState.Modes[-1]) { throw 'M must enable editable multi-selection.' }
		function Show-IntunerHeader { param($View) }
		function Write-IntunerMenuOption { param($Key, $Text) }
		$script:reportSelections = @{}
		$irInputState.Answers.Enqueue('1')
		if ((Read-IntunerPlatformSelection -ReportName 'Test' -AllowMultiple) -ne 'Windows' -or -not $irInputState.Modes[-1]) { throw 'Single platform choices must be immediate even when multi-selection is available.' }
		$script:reportSelections.Clear()
		$irInputState.Answers.Enqueue('M'); $irInputState.Answers.Enqueue('1,3')
		if (((Read-IntunerPlatformSelection -ReportName 'Test' -AllowMultiple) -join ',') -ne 'Windows,Android' -or $irInputState.Modes[-1]) { throw 'Explicit platform multi-selection must remain available.' }
		$script:reportSelections = $null
	}
}
catch { $failures.Add(('Hygiene and relevance core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerSearchCategories', 'Get-IntunerHygieneChecks', 'Get-IntunerHygieneData', 'Find-IntunerHygieneIssues')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$irRequests = [collections.generic.list[string]]::new()
		function Get-IntunerBatchCollections {
			param($Collections)
			foreach ($irCollection in $Collections) {
				$irRequests.Add([string]$irCollection.Url)
				if ($irCollection.Url -match '/configurationSettings') { throw 'Catalog definitions must never be scanned for assignments.' }
				$irItems = [collections.generic.list[object]]::new()
				if ($irCollection.FirstPageOnly) { [pscustomobject]@{ Request = $irCollection; Items = $irItems; Errors = @('Group not found'); HasNext = $false }; continue }
				if ($irCollection.Url -match '/assignments$') {
					$irItems.Add(@{ target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'missing-group'; deviceAndAppManagementAssignmentFilterId = 'used-filter' } })
					$irItems.Add(@{ target = @{ '@odata.type' = '#microsoft.graph.exclusionGroupAssignmentTarget'; groupId = 'missing-group' } })
				}
				elseif ($irCollection.Path -eq 'deviceManagement/configurationPolicies') { $irItems.Add(@{ id = 'policy'; name = 'Test policy' }) }
				[pscustomobject]@{ Request = $irCollection; Items = $irItems; Errors = @() }
			}
		}
		function Get-IntunerAssignmentCollectionUri { param($CollectionPath, $Item) return "/$CollectionPath/$($Item.id)/assignments" }
		function Get-GraphCollection { param($Uri) return @(@{ id = 'used-filter'; displayName = 'Used' }, @{ id = 'unused-filter'; displayName = 'Unused' }) }
		function Invoke-MgGraphRequest { param($Method, $Uri, $ErrorAction) throw 'Request_ResourceNotFound: Group does not exist.' }
		function Get-GraphErrorDetail { param($ErrorRecord) return $ErrorRecord.Exception.Message }
		$irChecks = @(Get-IntunerHygieneChecks | Where-Object { $_.Id -in @(4, 5, 8) })
		$irData = Get-IntunerHygieneData -Checks $irChecks
		$irFindings = @(Find-IntunerHygieneIssues -Data $irData -Checks $irChecks)
		if ($irData.Objects.Count -ne 1 -or -not $irData.CompleteAssignments -or -not $irData.Objects[0].AssignmentsComplete -or @($irRequests | Where-Object { $_ -match '/assignments$' }).Count -ne 1) { throw 'Hygiene must load only assignable inventories and preserve complete assignment coverage.' }
		if (@($irFindings | Where-Object { $_.Check -eq 4 -and $_.Id -eq 'unused-filter' }).Count -ne 1 -or @($irFindings | Where-Object { $_.Id -eq 'used-filter' }).Count) { throw 'Unused-filter findings must respect actual assignment references.' }
		if (@($irFindings | Where-Object { $_.Check -eq 8 -and $_.Id -eq 'policy' }).Count -ne 1) { throw 'Include/exclude conflicts must remain detectable.' }
		if ($irData.GroupCounts.ContainsKey('missing-group') -or @($irFindings | Where-Object { $_.Check -eq 5 -and $_.Severity -eq 'Unassessed' }).Count -ne 1 -or @($irFindings | Where-Object { $_.Check -eq 5 -and $_.Severity -ne 'Unassessed' }).Count) { throw 'Missing group membership must be unassessed, never an empty-group finding.' }
	}
}
catch { $failures.Add(('Hygiene data flow core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerSearchCategories', 'Get-IntunerHygieneChecks', 'Get-IntunerHygieneData', 'Find-IntunerHygieneIssues')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		function Get-IntunerBatchCollections {
			param($Collections)
			foreach ($request in $Collections) {
				$items = [collections.generic.list[object]]::new()
				if ($request.FirstPageOnly) {
					$errors = if (Test-IntunerGraphCollectionResponse -Response $irMembershipBody) { @() } else { @('invalid collection') }
					if (-not $errors.Count) { foreach ($member in $irMembershipBody.value) { $items.Add($member) } }
					[pscustomobject]@{ Request = $request; Items = $items; Errors = $errors; HasNext = [bool]$irMembershipBody.'@odata.nextLink' }
					continue
				}
				if ($request.Url -match '/assignments$') { $items.Add(@{ target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'group' } }) }
				elseif ($request.Path -eq 'deviceAppManagement/mobileApps') { $items.Add(@{ id = 'app'; displayName = 'App' }) }
				[pscustomobject]@{ Request = $request; Items = $items; Errors = @() }
			}
		}
		function Get-IntunerAssignmentCollectionUri { param($CollectionPath, $Item) "/$CollectionPath/$($Item.id)/assignments" }
		$irChecks = @(Get-IntunerHygieneChecks | Where-Object Id -eq 5)
		foreach ($irCase in @(@{ Body = @{}; Expected = 'unknown' }, @{ Body = @{ value = $null }; Expected = 'unknown' }, @{ Body = @{ value = @() }; Expected = 'empty' }, @{ Body = @{ value = @(@{ id = 'member' }) }; Expected = 'nonempty' })) {
			$irMembershipBody = $irCase.Body
			$data = Get-IntunerHygieneData -Checks $irChecks
			$findings = @(Find-IntunerHygieneIssues -Data $data -Checks $irChecks)
			if ($irCase.Expected -eq 'unknown' -and ($data.GroupCounts.ContainsKey('group') -or $data.Warnings.Count -eq 0 -or @($findings | Where-Object Severity -eq 'Unassessed').Count -ne 1)) { throw 'Malformed membership must remain unassessed with a warning.' }
			if ($irCase.Expected -eq 'empty' -and ($data.GroupCounts['group'] -ne 0 -or @($findings | Where-Object Severity -eq 'Review').Count -ne 1)) { throw 'A confirmed empty group must remain a review finding.' }
			if ($irCase.Expected -eq 'nonempty' -and ($data.GroupCounts['group'] -ne 1 -or $findings.Count -ne 0)) { throw 'A nonempty group must not be reported as empty.' }
		}
	}
}
catch { $failures.Add(('Hygiene membership validation regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerSearchCategories', 'Get-IntunerHygieneChecks', 'Get-IntunerHygieneData', 'Find-IntunerHygieneIssues', 'Get-IntunerBatchCollections', 'Get-IntunerAssignmentCollectionUri', 'Show-IntunerHygieneScan')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		function Get-IntunerGraphEndpoint { 'https://graph.microsoft.com' }
		function Invoke-GraphBatch {
			param($Requests, $ApiVersion)
			foreach ($request in $Requests) {
				$body = switch -Regex ($request.url) {
					'^/deviceAppManagement/mobileApps\?' { @{ value = @(@{ id = 'assigned'; displayName = 'Assigned'; isAssigned = $true }, @{ id = 'empty'; displayName = 'Empty'; isAssigned = $false }, @{ id = 'contradiction'; displayName = 'Contradiction'; isAssigned = $true }, @{ id = 'invalid'; displayName = 'Invalid'; isAssigned = $false }, @{ id = 'failed'; displayName = 'Failed'; isAssigned = $false }) }; break }
					'/assigned/assignments$' { @{ value = @(); '@odata.nextLink' = 'https://graph.microsoft.com/beta/next-assignment' }; break }
					'^/next-assignment$' { @{ value = @(@{ id = 'assignment'; intent = 'required' }) }; break }
					'/invalid/assignments$' { @{}; break }
					'/failed/assignments$' { $null; break }
					default { @{ value = @() } }
				}
				if ($null -eq $body) { @{ id = $request.id; status = 403; body = @{ error = @{ message = 'Denied' } } } }
				else { @{ id = $request.id; status = 200; body = $body } }
			}
		}
		$irChecks = @(Get-IntunerHygieneChecks | Where-Object { $_.Id -eq 1 })
		$irData = Get-IntunerHygieneData -Checks $irChecks
		$irFindings = @(Find-IntunerHygieneIssues -Data $irData -Checks $irChecks)
		$irReviews = @($irFindings | Where-Object Severity -eq 'Review')
		if ($irReviews.Count -ne 1 -or $irReviews[0].Id -ne 'empty' -or $irData.CompleteAssignments -or @($irFindings | Where-Object Severity -eq 'Unassessed').Count -ne 1 -or $irData.Warnings.Count -ne 3) { throw 'Assignment pagination, empty, conflicting, malformed and denied responses must not create false findings.' }
		if (@($irData.Objects | Where-Object { $_.Id -eq 'assigned' -and $_.Assignments.Count -eq 1 -and $_.AssignmentsComplete }).Count -ne 1) { throw 'Paged app assignments must be preserved.' }

		$irMessages = [collections.generic.list[string]]::new()
		function Show-IntunerHeader { param($View) }
		function Test-GraphAccess { param($RequiredScopes) $true }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Write-Host { param($Object, $ForegroundColor) $irMessages.Add([string]$Object) }
		function Write-IntunerBold { param($Text, $ForegroundColor) }
		function Write-IntunerTable { param($Rows, $Property) }
		function Write-IntunerReportWarnings { param($Warnings) }
		function Wait-IntunerReport { param($ReturnMenu) }
		function Get-IntunerHygieneData { param($Checks) @{ Warnings = @() } }
		function Find-IntunerHygieneIssues { param($Data, $Checks, $ExpectedFilterIds) $irScanFindings }
		foreach ($irCase in @(@{ Rows = @(); Expected = 0 }, @{ Rows = @(@{ Check = 1; Severity = 'Unassessed' }); Expected = 0 }, @{ Rows = @(@{ Check = 1; Severity = 'Review' }); Expected = 1 })) {
			$irScanFindings = $irCase.Rows
			$irMessages.Clear()
			Show-IntunerHygieneScan -Checks $irChecks
			if (@($irMessages | Where-Object { $_ -like 'Review findings before acting*' }).Count -ne $irCase.Expected) { throw 'Review warning must appear only for review findings.' }
		}
	}
}
catch { $failures.Add(('Hygiene assignment and warning regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($name in @('Get-IntunerSearchCategories', 'Get-IntunerHygieneChecks', 'Show-IntunerHygieneScan', 'Find-IntunerHygieneIssues')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$checks = @(Get-IntunerHygieneChecks)
		if ($checks.Count -ne 15 -or (($checks | ForEach-Object { $_.Id }) -join ',') -ne ((1..15) -join ',') -or $checks[6].Name -ne 'Required app and uninstall assignment overlap' -or $checks[14].Name -ne 'Policies with zero applicable devices') { throw 'Hygiene checks must be consecutive after removing the age check.' }
		$scriptCheck = @($checks | Where-Object Id -eq 3)
		$data = @{ Objects = @(
			[pscustomobject]@{ Id = 'empty'; Name = 'Empty'; Category = 'Scripts'; Assignments = @(); AssignmentsComplete = $true },
			[pscustomobject]@{ Id = 'unknown'; Name = 'Unknown'; Category = 'Scripts'; Assignments = @(); AssignmentsComplete = $false },
			[pscustomobject]@{ Id = 'assigned'; Name = 'Assigned'; Category = 'Remediations'; Assignments = @(@{ id = 'a' }); AssignmentsComplete = $true }
		); CompleteAssignments = $false; Warnings = @() }
		$findings = @(Find-IntunerHygieneIssues -Data $data -Checks $scriptCheck)
		if (@($findings | Where-Object Severity -eq 'Review').Count -ne 1 -or @($findings | Where-Object Severity -eq 'Unassessed').Count -ne 1) { throw 'Only confirmed empty assignment collections are findings; incomplete coverage must be retained.' }
		$probe = @{ Rows = @(); Property = @() }
		function Show-IntunerHeader { param($View) }
		function Test-GraphAccess { param($RequiredScopes) $true }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Get-IntunerHygieneData { param($Checks) $data }
		function Write-Host { param($Object, $ForegroundColor) }
		function Write-IntunerBold { param($Text, $ForegroundColor) }
		function Write-IntunerTable { param($Rows, $Property) $probe.Rows = @($Rows); $probe.Property = @($Property) }
		function Write-IntunerReportWarnings { param($Warnings) }
		function Wait-IntunerReport { param($ReturnMenu) }
		Show-IntunerHygieneScan -Checks $scriptCheck
		if (($probe.Property -join ',') -ne 'Object,Category,Notes,Id' -or $probe.Rows[0].Notes -ne 'No assignments detected, please confirm manually before removal.' -or $probe.Rows[1].Notes -notmatch 'coverage incomplete') { throw 'Script findings must show Notes and preserve incomplete-coverage information.' }
	}
}
catch { $failures.Add(('Hygiene script notes regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($name in @('Write-IntunerCountHeader', 'Show-RemediationsOverviewReport')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$probe = @{ Output = [collections.generic.list[object]]::new(); Count = 0; Scopes = @() }
		$oldActive = $script:irUiActive; $oldRendering = $script:irUiRenderingTable; $oldWidth = $script:irUiTableWidth; $oldScopes = $script:scriptReportScopes
		try {
		$script:irUiActive = $false
		$script:irUiRenderingTable = $true
		$script:irUiTableWidth = 60
		$script:scriptReportScopes = @('DeviceManagementScripts.Read.All')
		function Get-IntunerLayout { param($Width, $Height) @{ ContentWidth = 62 } }
		function Write-Host { param($Object, $ForegroundColor) $probe.Output.Add(@{ Text = [string]$Object; Color = [string]$ForegroundColor }) }
		function Write-IntunerBold { param($Text, $ForegroundColor) $probe.Output.Add(@{ Text = [string]$Text; Color = [string]$ForegroundColor }) }
		function Show-IntunerHeader { param($View) }
		function Test-GraphAccess { param($RequiredScopes) $probe.Scopes = @($RequiredScopes); $true }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Get-IntunerAssignedObjects { param($CollectionUri) for ($i = 0; $i -lt $probe.Count; $i++) { [pscustomobject]@{ Item = @{ id = "$i"; displayName = "Package $i" }; Assignments = @(); Error = $null } } }
		function Get-IntunerReportDevices { throw 'Device inventory must not be queried.' }
		function Write-IntunerReportCount { param($Label, $Count, $Total, $Color, [switch]$Bold) $probe.Output.Add(@{ Text = $Label; Color = $Color }) }
		function Wait-IntunerReport { param($ReturnMenu, $UnlinkedRows) }
		function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
		foreach ($case in @(@{ Count = 0; Color = 'Yellow' }, @{ Count = 179; Color = 'Yellow' }, @{ Count = 180; Color = 'Red' }, @{ Count = 200; Color = 'Red' })) {
			$probe.Output.Clear(); $probe.Count = $case.Count
			Show-RemediationsOverviewReport
			$notice = @($probe.Output | Where-Object { $_.Text -like 'Notice:*' })
			if ($notice.Count -ne 1 -or $notice[0].Color -ne $case.Color -or $probe.Output[0].Text -notmatch '^Result\s+Count\s+%$' -or @($probe.Output | Where-Object { $_.Text -like 'Overall Windows devices*' }).Count -or ($probe.Scopes -join ',') -ne 'DeviceManagementScripts.Read.All') { throw "Remediation report layout, scope, or threshold failed at $($case.Count)." }
			$noticeIndex = $probe.Output.IndexOf($notice[0])
			if ($noticeIndex -lt 1 -or $probe.Output[$noticeIndex - 1].Text -ne '') { throw 'Remediation limit notice must follow a blank line.' }
		}
		}
		finally {
			$script:irUiActive = $oldActive; $script:irUiRenderingTable = $oldRendering; $script:irUiTableWidth = $oldWidth; $script:scriptReportScopes = $oldScopes
		}
	}
}
catch { $failures.Add(('Remediations overview layout regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		$irParsedFunction = ($functions | Where-Object Name -eq 'Show-IntunerAppReport' | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		$irReport = @{ Rows = [collections.generic.list[object]]::new(); Warnings = @(); Counts = @{}; Fail = $false; Multiple = $false; Audit = $false }
		function Test-GraphAccess { param($RequiredScopes) $true }
		function Show-IntunerHeader { param($View) }
		function Invoke-WithSpinner { param($Action) & $Action }
		function New-ManagedDeviceCollectionUri { param($Platforms, $Select) 'devices' }
		function Get-IntunerReportDevices { param($Platforms, $Select) Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $Platforms -Select $Select) }
		function Get-GraphCollection { param($Uri) @() }
		function Get-IntunerAssignedObjects {
			param($CollectionUri, $Platforms)
			[pscustomobject]@{ Item = @{ id = 'app'; displayName = 'Test app' }; Error = ''; Assignments = @(@{ intent = 'required'; target = @{} }) }
			if ($irReport.Audit) {
				[pscustomobject]@{ Item = @{ id = 'unassigned'; displayName = 'Empty app' }; Error = ''; Assignments = @() }
				[pscustomobject]@{ Item = @{ id = 'denied'; displayName = 'Denied app' }; Error = 'HTTP 403'; Assignments = @(@{ intent = 'required'; target = @{} }) }
			}
		}
		function Get-IntunerAppPlatforms { param($App) 'Windows' }
		function Get-IntunerReportRows {
			param($Action, $Name, $Select)
			if ($irReport.Fail) { throw 'report failed' }
			if ($Action -ne 'getAppsInstallSummaryReport' -or $Name -ne 'AppInstallStatusAggregate') { throw 'Wrong app report.' }
			$row = [pscustomobject]@{ ApplicationId = 'app'; AppVersion = '1'; FailedDeviceCount = 2; PendingInstallDeviceCount = 3; InstalledDeviceCount = 4; NotInstalledDeviceCount = 5; NotApplicableDeviceCount = 6 }
			$row
			if ($irReport.Multiple) { [pscustomobject]@{ ApplicationId = 'app'; AppVersion = '2'; FailedDeviceCount = 1; PendingInstallDeviceCount = 0; InstalledDeviceCount = 1; NotInstalledDeviceCount = 0; NotApplicableDeviceCount = 0 } }
		}
		function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
		function Write-IntunerReportCount {
			param($Label, $Count, $Total, [switch]$Bold, $Color)
			if ($Label -like 'Overall * devices') { $irReport.Platform = $Label }
			if ($irReport.Platform -eq 'Overall Windows devices') { $irReport.Counts[$Label] = $Count }
		}
		function Write-IntunerCountHeader { param($ItemName) }
		function Write-IntunerTable { param($Rows, $Property) foreach ($row in $Rows) { $irReport.Rows.Add($row) } }
		function Write-IntunerReportWarnings { param($Warnings) $irReport.Warnings = @($Warnings) }
		function Write-Host { param($Object, $ForegroundColor) }
		function Wait-IntunerReport { param($ReturnMenu) }
		Show-IntunerAppReport -Kind Deployment
		$row = $irReport.Rows[0]
		if ($row.Failed -ne 2 -or $row.Pending -ne 3 -or $row.Success -ne 4 -or $row.Other -ne 11 -or $row.Devices -ne 20 -or $row.Errors -ne 'Unavailable') { throw 'Deployment health must display valid aggregate counts without inventing error codes.' }
		$irReport.Rows.Clear(); $irReport.Multiple = $true
		Show-IntunerAppReport -Kind Deployment
		if ($irReport.Rows[0].Failed -ne 'Unavailable' -or ($irReport.Warnings -join ' ') -notmatch 'multiple or duplicate') { throw 'Multiple-version aggregates must remain unavailable rather than summing potentially overlapping devices.' }
		$irReport.Rows.Clear(); $irReport.Fail = $true
		Show-IntunerAppReport -Kind Deployment
		if ($irReport.Rows[0].Failed -ne 'Unavailable' -or ($irReport.Warnings -join ' ') -notmatch 'report failed') { throw 'Failed aggregates must remain unavailable and display the failure.' }
		$irReport.Rows.Clear(); $irReport.Audit = $true
		$irAuditData = [pscustomobject]@{ Devices = @(); Entries = @(Get-IntunerAssignedObjects) }
		Show-IntunerAppReport -Kind Audit -SelectedPlatforms @('Windows') -ReportData $irAuditData
		if ($irReport.Counts['Unassigned apps'] -ne 1 -or $irReport.Counts['Assignments unavailable'] -ne 1 -or $irReport.Counts['Apps with required assignments'] -ne 1 -or @($irReport.Rows | Where-Object { $_.Application -eq 'Denied app' -and $_.Intent -eq 'Unavailable' }).Count -ne 1 -or ($irReport.Warnings -join ' ') -notmatch 'HTTP 403') { throw 'Assignment failures and partial results must be unavailable, not unassigned or included in intent counts.' }
	}
}
catch { $failures.Add(('Deployment aggregate regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Write-IntunerTable', 'Write-IntunerSearchMatch', 'Invoke-UserLookup', 'Show-IntunerGlobalSearch', 'Get-IntunerSearchCategories', 'Show-IntunerHygieneMenu', 'Get-IntunerHygieneChecks')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$irProbe = @{ Lines = [collections.generic.list[string]]::new(); Colors = [collections.generic.list[object]]::new(); Pending = ''; Width = 110; Answer = 'ESC'; Choices = @(); Prompts = [collections.generic.list[string]]::new() }
		function Get-IntunerLayout { param($Width, $Height) return @{ ContentWidth = $irProbe.Width + 2 } }
		function Write-Host {
			param($Object, $ForegroundColor, [switch]$NoNewline)
			$irProbe.Colors.Add(@{ Text = [string]$Object; Color = [string]$ForegroundColor })
			$irProbe.Pending += [string]$Object
			if (-not $NoNewline) { $irProbe.Lines.Add($irProbe.Pending); $irProbe.Pending = '' }
		}
		function Write-IntunerBold { param($Text, $ForegroundColor) Write-Host $Text -ForegroundColor $ForegroundColor }
		$irDeviceRow = [pscustomobject]@{ Number = 1; Name = 'HOST-01'; OS = 'Windows'; Vendor = 'Vendor'; Serial = 'ABC123'; 'Last Sync' = '2026-11-11 08:15' }
		foreach ($irWidth in @(52, 62, 110)) {
			$irProbe.Width = $irWidth; $irProbe.Lines.Clear()
			Write-IntunerTable -Rows @($irDeviceRow) -Property @('Number', 'Name', 'OS', 'Vendor', 'Serial', 'Last Sync') -SearchTerm 'HOST'
			if ($irProbe.Lines[0] -notmatch '^Number\s+Name' -or $irProbe.Lines[2] -notmatch '^1\s+HOST' -or @($irProbe.Lines | Where-Object { $_.Length -gt $irWidth }).Count) { throw 'Device numbering must start at the left edge and table rows must fit.' }
			if ($irWidth -eq 110 -and ($irProbe.Lines[0] -notmatch 'OS\s+Vendor\s+Serial\s+Last Sync' -or ($irProbe.Lines -join ' ') -notmatch '2026-11-11 08:15')) { throw 'Wide device results must retain all six columns and the last-sync value.' }
			$irProbe.Lines.Clear(); $irProbe.Colors.Clear()
			Write-IntunerSearchMatch -Rows @([pscustomobject]@{ Number = 1; Name = 'Person'; UPN = 'person.long@contoso.com'; State = 'enabled' }, [pscustomobject]@{ Number = 2; Name = 'Person 2'; UPN = 'person2@contoso.com'; State = 'disabled' }) -SearchTerm 'person'
			if ($irProbe.Lines[0] -notmatch '^Number\s+Name\s+UPN\s+State' -or @($irProbe.Lines | Where-Object { $_.Length -gt $irWidth }).Count -or @($irProbe.Colors | Where-Object { $_.Text -eq 'enabled' -and $_.Color -eq 'White' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text -eq 'disabled' -and $_.Color -eq 'Yellow' }).Count -ne 1) { throw 'User results must fit and color enabled/disabled states correctly.' }
			if ($irWidth -eq 110 -and ($irProbe.Lines -join ' ') -notmatch 'person.long@contoso.com') { throw 'UPN must use the available width rather than the old 18-character cap.' }
		}
		$irProbe.Colors.Clear(); $irProbe.Lines.Clear()
		Write-IntunerTable -Rows @([pscustomobject]@{ Activity = 'Sync'; Result = 'Success' }, [pscustomobject]@{ Activity = 'Wipe'; Result = 'failure' }, [pscustomobject]@{ Activity = 'Other'; Result = 'unknown' }) -Property @('Activity', 'Result') -ColorResult
		if (@($irProbe.Colors | Where-Object { $_.Text.Trim() -eq 'Success' -and $_.Color -eq 'Green' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text.Trim() -eq 'failure' -and $_.Color -eq 'Red' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text.Trim() -eq 'unknown' -and $_.Color -eq 'Yellow' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text -match 'Wipe' -and $_.Color -ne 'White' }).Count -ne 0) { throw 'Audit Result must distinguish success, failures and unknown states without coloring other columns.' }
		$irProbe.Colors.Clear(); $irProbe.Lines.Clear()
		Write-IntunerTable -Rows @([pscustomobject]@{ Name = 'A'; Management = 'Intune'; Compliance = 'compliant' }, [pscustomobject]@{ Name = 'B'; Management = 'Entra association only'; Compliance = 'noncompliant' }) -Property @('Name', 'Management', 'Compliance') -ColorCompliance -ColorManagement
		if (@($irProbe.Colors | Where-Object { $_.Text.Trim() -eq 'Intune' -and $_.Color -eq 'White' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text -match 'Entra' -and $_.Color -eq 'Yellow' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text.Trim() -eq 'compliant' -and $_.Color -eq 'Green' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text.Trim() -eq 'noncompliant' -and $_.Color -eq 'Red' }).Count -ne 1) { throw 'Management warnings and compliance colors must coexist in the same table.' }
		$irProbe.Width = 52; $irProbe.Colors.Clear(); $irProbe.Lines.Clear()
		Write-IntunerTable -Rows @([pscustomobject]@{ Name = 'A'; OS = 'Windows'; Relationship = 'owned'; Management = 'Entra association only'; Compliance = 'unknown'; LastSync = '' }) -Property @('Name', 'OS', 'Relationship', 'Management', 'Compliance', 'LastSync') -ColorCompliance -ColorManagement
		if (@($irProbe.Colors | Where-Object { $_.Text -match 'Entra' -and $_.Color -eq 'Yellow' }).Count -ne 1 -or @($irProbe.Lines | Where-Object { $_.Length -gt 52 }).Count) { throw 'Management warnings must remain visible and fit in narrow tables.' }
		$irProbe.Width = 110; $irProbe.Colors.Clear(); $irProbe.Lines.Clear()
		Write-IntunerTable -Rows @([pscustomobject]@{ Policy = 'Policy with a long descriptive name'; NonCompliantDevices = 5; PercentOfPlatform = '1.00%' }) -Property @('Policy', 'NonCompliantDevices', 'PercentOfPlatform')
		if ($irProbe.Lines[0].IndexOf('NonCompliantDevices') -lt 55) { throw 'Policy names must receive the majority of available table width.' }
		function Show-IntunerHeader { param($View) }
		function Write-IntunerMenuOption { param($Key, $Text) Write-Host ("[$Key] $Text") }
		function Read-IntunerMenuSelection { param($Prompt, $ChoiceCount, [switch]$NoAll) $irProbe.Prompt = $Prompt; return 'ESC' }
		foreach ($irMenu in @('Show-IntunerGlobalSearch', 'Show-IntunerHygieneMenu')) {
			$irProbe.Lines.Clear()
			& $irMenu
			$irAllIndex = $irProbe.Lines.FindIndex([Predicate[string]]{ param($irText) $irText -match '^\[0\]' })
			if (($irMenu -eq 'Show-IntunerGlobalSearch' -and ($irAllIndex -le 0 -or $irProbe.Lines[$irAllIndex - 1] -ne '')) -or ($irMenu -eq 'Show-IntunerHygieneMenu' -and $irAllIndex -ge 0) -or @($irProbe.Lines | Where-Object { $_ -match '^\[[1-9A-G]\] \d+ - ' }).Count) { throw 'Search and Hygiene menus must show the correct All option and omit duplicate numbers.' }
			if ($irMenu -eq 'Show-IntunerHygieneMenu' -and $irProbe.Prompt -ne 'Select queries: ') { throw 'Hygiene prompt must remain concise.' }
		}
		function Test-GraphAccess { param($RequiredScopes) return $true }
		function Get-MgContext { return @{ AuthType = 'Delegated'; Account = 'user' } }
		function Test-IntunerApplicationAuth { param($Context) return $Context.AuthType -eq 'AppOnly' }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Get-GraphErrorDetail { param($ErrorRecord) return $ErrorRecord.Exception.Message }
		function Find-IntunerLookupMatches { param($Collection, $SearchTerm, $Select) return @(@{ displayName = 'Person'; userPrincipalName = 'person@contoso.com'; accountEnabled = $true }, @{ displayName = 'Person 2'; userPrincipalName = 'person2@contoso.com'; accountEnabled = $false }) }
		function Write-IntunerSearchMatch { param($Rows, $SearchTerm) $irProbe.Choices = $Rows }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irProbe.Prompt = $Prompt; return $irProbe.Answer }
		foreach ($irAnswer in @('', 'ESC')) {
			$irProbe.Answer = $irAnswer
			if ((Invoke-UserLookup -Identity 'person') -ne $irAnswer -or $irProbe.Prompt -ne 'Select a user number: ' -or ($irProbe.Choices.State -join ',') -ne 'enabled,disabled') { throw 'User chooser must preserve ENTER/ESC navigation, state values and its concise prompt.' }
		}
		$irProbe.Answers = [collections.generic.queue[string]]::new()
		$irProbe.Tables = [collections.generic.list[object]]::new()
		$irProbe.RelatedCalls = [collections.generic.list[string]]::new()
		$irProbe.Scopes = [collections.generic.list[string]]::new()
		$script:userLookupScopes = @('User.Read.All')
		function Find-IntunerLookupMatches { param($Collection, $SearchTerm, $Select) return @([pscustomobject]@{ id = 'user-id'; displayName = 'Person'; userPrincipalName = 'person@contoso.com'; assignedLicenses = @(@{ skuId = 'sku-id' }) }) }
		function Test-GraphAccess { param($RequiredScopes) $irProbe.Scopes.Add(($RequiredScopes -join ',')); return $true }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irProbe.Prompts.Add([string]$Prompt); return $irProbe.Answers.Dequeue() }
		function Write-IntunerTable { param($Rows, $Property, [switch]$HighlightFalseValue, [switch]$ColorCompliance, [switch]$ColorManagement) $irProbe.Tables.Add(@{ Rows = @($Rows); Property = @($Property) }) }
		function Get-IntunerUserDevices { param($User) $irProbe.RelatedCalls.Add('devices'); return [pscustomobject]@{ Rows = @([pscustomobject]@{ Name = 'HOST-01'; Serial = 'SERIAL-01' }); Warnings = $(if ($irProbe.DeviceFailure) { @('incomplete') } else { @() }) } }
		function Get-IntunerLicenseReference {
			if ($irProbe.ReferenceFailure) { throw 'Reference offline' }
			return @(
				[pscustomobject]@{ GUID = 'sku-id'; String_Id = 'M365'; Product_Display_Name = 'Microsoft 365'; Service_Plan_Id = 'plan-id'; Service_Plan_Name = 'EXCHANGE_CODE'; Service_Plans_Included_Friendly_Names = 'Exchange Online' },
				[pscustomobject]@{ GUID = 'ambiguous'; String_Id = 'AMBIG'; Product_Display_Name = 'Product A'; Service_Plan_Id = 'shared-plan'; Service_Plan_Name = 'SHARED'; Service_Plans_Included_Friendly_Names = 'Service A' },
				[pscustomobject]@{ GUID = 'ambiguous'; String_Id = 'AMBIG'; Product_Display_Name = 'Product B'; Service_Plan_Id = 'shared-plan'; Service_Plan_Name = 'SHARED'; Service_Plans_Included_Friendly_Names = 'Service B' }
			)
		}
		function Get-GraphCollection {
			param($Uri)
			$irProbe.RelatedCalls.Add('licenses'); $irProbe.LicenseUri = $Uri
			return @([pscustomobject]@{ skuId = 'sku-id'; skuPartNumber = 'M365'; servicePlans = @(
				[pscustomobject]@{ servicePlanId = 'plan-id'; servicePlanName = 'EXCHANGE_CODE'; provisioningStatus = 'Success' },
				[pscustomobject]@{ servicePlanId = 'other-id'; servicePlanName = 'EXCHANGE_CODE'; provisioningStatus = 'Disabled' }
			) }, [pscustomobject]@{ skuPartNumber = 'M365'; servicePlans = @() }, [pscustomobject]@{
				skuId = 'ambiguous'; skuPartNumber = 'AMBIG'; servicePlans = @([pscustomobject]@{ servicePlanId = 'shared-plan'; servicePlanName = 'SHARED'; provisioningStatus = 'Success' })
			})
		}
		$irProbe.Answers.Enqueue('D'); $irProbe.Answers.Enqueue('L'); $irProbe.Answers.Enqueue('ESC')
		$irUserResult = Invoke-UserLookup -Identity 'person'
		if ($irUserResult -ne 'ESC') { throw ('User related-data view must return on ESC. Result=[{0}], calls=[{1}], prompts=[{2}], output=[{3}]' -f $irUserResult, ($irProbe.RelatedCalls -join ','), ($irProbe.Prompts -join '|'), ($irProbe.Lines -join '|')) }
		if (($irProbe.RelatedCalls -join ',') -ne 'devices,licenses' -or $irProbe.LicenseUri -notmatch '/users/user-id/licenseDetails' -or $irProbe.Scopes.Count -ne 3 -or @($irProbe.Scopes | Where-Object { $_ -ne 'User.Read.All' }).Count -gt 0) { throw ('User device and license data must each load on demand behind the user Graph scope check. calls=[{0}], uri=[{1}], scopes=[{2}]' -f ($irProbe.RelatedCalls -join ','), $irProbe.LicenseUri, ($irProbe.Scopes -join ';')) }
		if (-not @($irProbe.Tables | Where-Object { 'Serial' -in $_.Property -and $_.Rows[0].Serial -eq 'SERIAL-01' }).Count -or
			-not @($irProbe.Tables | Where-Object { 'Service plan' -in $_.Property -and $_.Rows[0].License -eq 'Microsoft 365' -and $_.Rows[0].'Service plan' -eq 'Exchange Online' -and $_.Rows[0].Status -eq 'Success' -and $_.Rows[1].'Service plan' -eq 'Unknown service (plan: EXCHANGE_CODE)' -and $_.Rows[1].Status -eq 'Disabled' -and $_.Rows[2].License -eq 'Microsoft 365' -and $_.Rows[2].'Service plan' -eq 'None reported' -and $_.Rows[3].License -eq 'Unknown product (SKU: AMBIG)' -and $_.Rows[3].'Service plan' -eq 'Unknown service (plan: SHARED)' }).Count -or
			$irProbe.Prompts[-1] -ne 'Press ENTER for another user, or ESC to return: ') { throw 'User related-data actions must show serial-numbered devices and license service plans.' }
		if (($irProbe.Lines -join ' ') -notmatch 'not uniquely available') { throw 'Unmapped service names must be explicitly identified.' }
		$script:irGraphCacheIdentity = 'test-identity'; $irProbe.RelatedCalls.Clear()
		foreach ($answer in @('D', 'L', 'D', 'L', 'ESC')) { $irProbe.Answers.Enqueue($answer) }
		[void](Invoke-UserLookup -Identity 'person')
		if (($irProbe.RelatedCalls -join ',') -ne 'devices,licenses') { throw 'Complete user details must be reused within the identity-bound view.' }
		$irProbe.DeviceFailure = $true; $irProbe.RelatedCalls.Clear()
		foreach ($answer in @('D', 'D', 'ESC')) { $irProbe.Answers.Enqueue($answer) }
		[void](Invoke-UserLookup -Identity 'person')
		if (($irProbe.RelatedCalls -join ',') -ne 'devices,devices') { throw 'Incomplete user device details must not be cached.' }
		$irProbe.DeviceFailure = $false
		$script:irUiActive = $true; $script:irUiActions = [collections.generic.list[object]]::new()
		$irProbe.ActionSnapshots = [collections.generic.list[string]]::new()
		function Show-IntunerHeader { param($View) $script:irUiActions.Clear() }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) if ($Prompt -like 'Press ENTER for another user*') { $irProbe.ActionSnapshots.Add(($script:irUiActions.Key -join ',')) }; return $irProbe.Answers.Dequeue() }
		$irProbe.Answers.Enqueue('D'); $irProbe.Answers.Enqueue('ESC')
		[void](Invoke-UserLookup -Identity 'person')
		if ($irProbe.ActionSnapshots.Count -ne 2 -or @($irProbe.ActionSnapshots | Where-Object { $_ -ne 'D,L' }).Count) { throw 'User sidebar actions must survive detail-view redraws.' }
		$script:irUiActive = $false
		function Show-IntunerHeader { param($View) }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irProbe.Prompts.Add([string]$Prompt); return $irProbe.Answers.Dequeue() }
		$irProbe.ReferenceFailure = $true; $irProbe.Lines.Clear(); $irProbe.Tables.Clear()
		$irProbe.Answers.Enqueue('L'); $irProbe.Answers.Enqueue('ESC')
		[void](Invoke-UserLookup -Identity 'person')
		if (($irProbe.Lines -join ' ') -notmatch 'reference unavailable: Reference offline' -or -not @($irProbe.Tables | Where-Object { 'Service plan' -in $_.Property -and $_.Rows[0].License -eq 'Unknown product (SKU: M365)' -and $_.Rows[0].'Service plan' -eq 'Unknown service (plan: EXCHANGE_CODE)' }).Count) { throw 'Reference failures must show usable license states and an explicit warning.' }
		function Get-MgContext { return @{ AuthType = 'AppOnly' } }
		$irProbe.RelatedCalls.Clear(); $irProbe.Lines.Clear()
		$irProbe.Answers.Enqueue('D'); $irProbe.Answers.Enqueue('L'); $irProbe.Answers.Enqueue('ESC')
		[void](Invoke-UserLookup -Identity 'person')
		if (($irProbe.RelatedCalls -join ',') -ne 'devices' -or ($irProbe.Lines -join ' ') -notmatch 'require a verifiable delegated session') { throw 'App-only license lookup must explain its limitation without a license request or blocking devices.' }
	}
}
catch { $failures.Add(('Lookup tables and simplified menus core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		$irParsedFunction = ($functions | Where-Object Name -eq 'Get-IntunerLicenseReference' | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		$script:irLicenseReference = $null
		$irReferenceProbe = @{ Calls = 0 }
		function Invoke-WebRequest {
			param($Uri, [switch]$UseBasicParsing, $TimeoutSec, $ErrorAction)
			$irReferenceProbe.Calls++
			$csv = "Product_Display_Name,String_Id,GUID,Service_Plan_Name,Service_Plan_Id,Service_Plans_Included_Friendly_Names`nExample Product,SKU,sku-id,PLAN,plan-id,Example Service"
			return [pscustomobject]@{ Content = [System.Text.Encoding]::UTF8.GetBytes($csv) }
		}
		$irFirst = @(Get-IntunerLicenseReference)
		$irSecond = @(Get-IntunerLicenseReference)
		if ($irReferenceProbe.Calls -ne 1 -or $irFirst.Count -ne 1 -or $irSecond[0].Product_Display_Name -ne 'Example Product' -or $irSecond[0].Service_Plans_Included_Friendly_Names -ne 'Example Service') { throw 'The UTF-8 reference must be decoded, parsed and cached.' }
		$script:irLicenseReference = $null
		function Invoke-WebRequest { param($Uri, [switch]$UseBasicParsing, $TimeoutSec, $ErrorAction) return [pscustomobject]@{ Content = "Wrong`nvalue" } }
		$irRejected = $false
		try { Get-IntunerLicenseReference } catch { $irRejected = $_.Exception.Message -match 'missing column' }
		if (-not $irRejected -or $null -ne $script:irLicenseReference) { throw 'Invalid reference data must fail explicitly and must not be cached.' }
	}
}
catch { $failures.Add(('License name reference core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Get-IntunerAuditViews', 'Select-IntunerAuditRows', 'Show-IntunerAuditHistory', 'Get-IntunerSearchCategories')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$script:policyReportScopes = @('DeviceManagementConfiguration.Read.All')
		$irCategory = @(Get-IntunerSearchCategories | Where-Object Name -eq 'Windows Update Policies')
		$irPaths = @($irCategory[0].Endpoints | ForEach-Object { $_.Path })
		if ($irCategory.Count -ne 1 -or ($irPaths -join ',') -ne 'deviceManagement/windowsFeatureUpdateProfiles,deviceManagement/windowsQualityUpdateProfiles,deviceManagement/windowsDriverUpdateProfiles' -or ($irCategory[0].Scopes -join ',') -ne 'DeviceManagementConfiguration.Read.All' -or $functionBodies['Show-AboutIntuner'] -notmatch '\$script:policyReportScopes') { throw 'Windows Update search must include feature, quality and driver profiles with the documented read scope in About.' }
		if ($functionBodies['Read-IntunerInput'] -notmatch "Key.ToString\(\).*F\(\[1-9\]" -or $functionBodies['Read-IntunerInput'] -notmatch 'return \$key.Key.ToString\(\).ToUpperInvariant\(\)') { throw 'Single-key input must return function keys immediately.' }
		$irState = @{ Answers = [collections.generic.queue[string]]::new(); Tables = [collections.generic.list[object]]::new(); Requests = 0; Actions = @() }
		foreach ($irAnswer in @('30', '2', '3', '4', '5', '6', '7', '8', '1', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
		function Show-IntunerHeader { param($View) $script:irUiActions = [collections.generic.list[object]]::new() }
		function Test-GraphAccess { param($RequiredScopes) return $true }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) if ($SingleKey) { $irState.Actions = @($script:irUiActions.ToArray()) }; return $irState.Answers.Dequeue() }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Get-GraphCollection {
			param($Uri, $OnPage)
			$irState.Requests++
			$events = @(foreach ($irOperation in @('syncDevice', 'retire', 'wipe', 'reboot', 'shutDown', 'remoteLock', 'locateDevice')) { @{ activityDateTime = [datetimeoffset]::UtcNow.ToString('o'); activity = $irOperation; activityType = $irOperation; activityResult = 'success'; actor = @{}; resources = @() } })
			[void](& $OnPage $events)
		}
		function Write-Host { param($Object, $ForegroundColor) }
		function Write-IntunerTable { param($Rows, $Property, [switch]$ColorResult) if (-not $ColorResult) { throw 'Remote-action Result colors are disabled.' }; $irState.Tables.Add(@($Rows)) }
		function Wait-IntunerReport { param($ReturnMenu) }
		Show-IntunerAuditHistory -Mode 8
		if ($irState.Requests -ne 1 -or (($irState.Tables | ForEach-Object { $_.Count }) -join ',') -ne '7,1,1,1,1,1,1,1,7' -or ((1..7 | ForEach-Object { $irState.Tables[$_][0].Activity }) -join ',') -ne 'syncDevice,retire,wipe,reboot,shutDown,remoteLock,locateDevice' -or (($irState.Actions | ForEach-Object Key) -join ',') -ne '1,2,3,4,5,6,7,8') { throw 'Remote-action keys must filter cached events exclusively, reset, and expose every action.' }
		$irState.Tables.Clear(); $irState.Answers.Enqueue('10')
		function Write-IntunerTable { param($Rows, $Property, [switch]$ColorResult) $irState.Tables.Add(@($Rows)) }
		Show-IntunerAuditHistory -Mode 2
		if ($irState.Tables.Count -ne 1 -or $irState.Tables[0].Count -ne 4 -or 'syncDevice' -notin $irState.Tables[0].Activity) { throw 'The configurable lookback must render its matching audit events, not just their count.' }
		$irState.Columns = [collections.generic.list[object]]::new(); $irState.ResultColors = [collections.generic.list[bool]]::new()
		function Write-IntunerTable { param($Rows, $Property, [switch]$ColorResult) $irState.Columns.Add(@($Property)); $irState.ResultColors.Add([bool]$ColorResult) }
		foreach ($irMode in 1..9) {
			if ($irMode -ne 1) { $irState.Answers.Enqueue('30') }
			if ($irMode -in @(4, 9)) { $irState.Answers.Enqueue('test') }
			if ($irMode -eq 8) { $irState.Answers.Enqueue('ESC') }
			Show-IntunerAuditHistory -Mode $irMode
			$irHasChangedFields = 'ChangedFields' -in $irState.Columns[$irMode - 1]
			if ($irHasChangedFields -ne ($irMode -in @(1, 3, 8)) -or $irState.ResultColors[$irMode - 1] -ne ($irMode -in @(2, 4, 5, 6, 7, 8, 9)) -or 'EventId' -notin $irState.Columns[$irMode - 1]) { throw "Audit columns or result colors are incorrect for mode $irMode." }
		}
	}
}
catch { $failures.Add(('Remote actions and Windows Update search core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($name in @('Test-IntunerGraphCollectionResponse', 'Get-GraphCollection', 'Get-IntunerAuditViews', 'Select-IntunerAuditRows', 'Show-IntunerAuditHistory')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$probe = @{ FailNext = $false; Rows = @(); Messages = [collections.generic.list[string]]::new() }
		function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) $Uri }
		function Test-GraphAccess { param($RequiredScopes) $true }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Invoke-MgGraphRequest {
			param($Method, $Uri, $ErrorAction)
			if ($Uri -eq 'page2' -and $probe.FailNext) { throw 'Mock audit page failure' }
			$event = @{ activityDateTime = [datetimeoffset]::UtcNow.ToString('o'); activity = 'Update'; activityType = 'Update'; actor = @{}; resources = @() }
			if ($Uri -eq 'page2') { return @{ value = @($event) } }
			return @{ value = @($event); '@odata.nextLink' = 'page2' }
		}
		function Show-IntunerHeader { param($View) }
		function Write-IntunerTable { param($Rows, $Property, [switch]$ColorResult) $probe.Rows = @($Rows) }
		function Write-Host { param($Object, $ForegroundColor) if ($Object) { $probe.Messages.Add([string]$Object) } }
		function Wait-IntunerReport { param($ReturnMenu) }
		function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
		Show-IntunerAuditHistory -Mode 1
		if ($probe.Rows.Count -ne 2) { throw 'Audit streaming must preserve all complete pages.' }
		$probe.Rows = @(); $probe.Messages.Clear(); $probe.FailNext = $true
		Show-IntunerAuditHistory -Mode 1
		if ($probe.Rows.Count -ne 0 -or ($probe.Messages -join ' ') -notmatch 'Mock audit page failure') { throw 'Audit must not display staged rows after a later page fails.' }
	}
}
catch { $failures.Add(('Audit page streaming core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Get-IntunerUserDevices', 'Get-IntunerSearchCategories', 'Get-IntunerHygieneChecks', 'Show-IntunerHygieneMenu', 'Read-IntunerMenuSelection')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		function Get-MgContext { return @{ Scopes = @('Device.Read.All', 'DeviceManagementManagedDevices.Read.All') } }
		function Get-IntunerLookupInventory { param($Collection, $Select) return @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices') }
		function Get-GraphCollection {
			param($Uri)
			if ($Uri -match '/users/user/managedDevices') { return @(@{ id = '1'; deviceName = 'zeta'; azureADDeviceId = 'z' }, @{ id = '2'; deviceName = 'Alpha'; azureADDeviceId = 'a' }) }
			if ($Uri -match '/users/user/ownedDevices') { return @{ id = '3'; displayName = 'Bravo'; deviceId = 'b' } }
			return @()
		}
		$irDevices = Get-IntunerUserDevices -User @{ id = 'user'; userPrincipalName = 'person@example.com' }
		if (($irDevices.Rows.Name -join ',') -ne 'Alpha,Bravo,zeta' -or ($irDevices.Rows.Management -join ',') -ne 'Intune,Entra association only,Intune') { throw 'Associated devices must be sorted by hostname across Intune and Entra sources.' }
		function Get-GraphErrorDetail { param($ErrorRecord) return 'ResourceNotFound: internal response' }
		function Get-GraphCollection { param($Uri) if ($Uri -match '/users/user/managedDevices') { throw '404' }; return @() }
		$irDevices = Get-IntunerUserDevices -User @{ id = 'user'; userPrincipalName = 'person@example.com' }
		if ($irDevices.Rows.Count -ne 0 -or $irDevices.Warnings.Count -ne 1 -or $irDevices.Warnings[0] -notmatch 'relationship not found.*incomplete' -or $irDevices.Warnings[0] -match 'internal response') { throw 'A missing relationship is incomplete coverage, not a confirmed empty inventory or raw backend output.' }
		$irState = @{ Answers = [collections.generic.queue[string]]::new(); Scans = [collections.generic.list[string]]::new(); Prompts = [collections.generic.list[string]]::new() }
		foreach ($irAnswer in @('0', 'M', 'ALL', 'M', '1,2', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
		function Show-IntunerHeader { param($View) }
		function Write-IntunerMenuOption { param($Key, $Text) }
		function Write-IntunerBold { param($Text, $ForegroundColor) }
		function Write-Host { param($Object, $ForegroundColor) }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irState.Prompts.Add($Prompt); return $irState.Answers.Dequeue() }
		function Invoke-IntunerReport { param($Action) & $Action }
		function Show-IntunerHygieneScan { param($Checks) $irState.Scans.Add(($Checks.Id -join ',')) }
		Show-IntunerHygieneMenu
		if (($irState.Scans -join '|') -ne '1,2' -or @($irState.Prompts | Where-Object { $_ -match '^Enter selection' -and $_ -match 'ALL' }).Count) { throw 'Hygiene must reject 0 and ALL, while retaining multiple explicit selections.' }
	}
}
catch { $failures.Add(('User device order and Hygiene selection core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($name in @('Get-IntunerLookupInventory', 'Get-IntunerUserDevices')) { $irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
		$probe = @{ Uris = [collections.generic.list[string]]::new() }
		$script:irGraphCacheIdentity = 'identity'
		$fields = 'id,deviceName,serialNumber,operatingSystem,model,complianceState,lastSyncDateTime,azureADDeviceId,userId,userPrincipalName'
		$script:irLookupInventoryCache = @{ devices = @{ LoadedAtUtc = [datetime]::UtcNow; Fields = @($fields -split ','); Items = @(@{ id = '1'; deviceName = 'Cache'; userId = 'user' }) } }
		function Get-MgContext { @{ Scopes = @('DeviceManagementManagedDevices.Read.All') } }
		function Get-GraphCollection { param($Uri) $probe.Uris.Add($Uri); if ($Uri -match '/deviceManagement/managedDevices\?') { return @(@{ id = '2'; deviceName = 'Fresh'; userId = 'user' }) }; return @() }
		function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
		$device = Get-IntunerUserDevices -User @{ id = 'user'; userPrincipalName = 'person@example.test' }
		if ($device.Rows.Count -ne 1 -or $device.Rows[0].Name -ne 'Cache' -or @($probe.Uris | Where-Object { $_ -match '/deviceManagement/managedDevices\?' }).Count) { throw 'User lookup must reuse a compatible managed-device inventory.' }
		$script:irLookupInventoryCache.devices.LoadedAtUtc = [datetime]::UtcNow.AddMinutes(-3)
		$device = Get-IntunerUserDevices -User @{ id = 'user'; userPrincipalName = 'person@example.test' }
		if ($device.Rows.Count -ne 1 -or $device.Rows[0].Name -ne 'Fresh' -or @($probe.Uris | Where-Object { $_ -match '/deviceManagement/managedDevices\?' }).Count -ne 1) { throw 'An expired managed-device inventory must be fetched again.' }
	}
}
catch { $failures.Add(('User device inventory reuse core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Show-IntunerAppReport', 'Show-WindowsPrimaryUserReport', 'Get-IntunerAppPlatforms')) { $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
		$irState = @{ Answers = [collections.generic.queue[string]]::new(); Lists = [collections.generic.list[object]]::new(); Tables = [collections.generic.list[object]]::new(); Requests = 0 }
		function Test-GraphAccess { param($RequiredScopes) return $true }
		function Read-IntunerPlatformSelection { param($ReportName, $ReturnMenu) return @('Windows', 'iOS') }
		function Show-IntunerHeader { param($View) }
		function Invoke-WithSpinner { param($Action) & $Action }
		function New-ManagedDeviceCollectionUri { param($Platforms, $Select) return 'managedDevices' }
		function Get-IntunerReportDevices { param($Platforms, $Select) Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $Platforms -Select $Select) }
		function Get-GraphCollection { param($Uri) $irState.Requests++; return @(@{ deviceName = 'zeta'; operatingSystem = 'Windows'; userId = '' }, @{ deviceName = 'Alpha'; operatingSystem = 'Windows'; userPrincipalName = 'person@example.com' }) }
		function Get-IntunerAssignedObjects { param($CollectionUri) return @(@{ Item = @{ id = 'a'; displayName = 'Linked'; '@odata.type' = '#microsoft.graph.win32LobApp' }; Assignments = @(@{ id = 'assignment' }) }, @{ Item = @{ id = 'b'; displayName = 'Unlinked'; '@odata.type' = '#microsoft.graph.iosLobApp' }; Assignments = @() }) }
		function Write-IntunerReportCount { param($Label, $Count, $Total, $Color, [switch]$Bold) }
		function Write-IntunerCountHeader { param($ItemName) }
		function Write-IntunerReportRow { param($Label, $Values, $Color, [switch]$Bold) }
		function Write-IntunerBold { param($Text, $ForegroundColor) }
		function Write-Host { param($Object, $ForegroundColor) }
		function Write-IntunerTable { param($Rows, $Property) $irState.Tables.Add(@($Rows)) }
		function Write-IntunerReportWarnings { param($Warnings) }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) return $irState.Answers.Dequeue() }
		function Show-IntunerReportList { param($View, $Rows, $Property) $irState.Lists.Add(@($Rows)) }
		foreach ($irAnswer in @('1', '2', '3', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
		Show-IntunerAppReport -Kind Overview
		if ($irState.Requests -ne 1 -or (($irState.Lists | ForEach-Object Count) -join ',') -ne '2,1,1' -or $irState.Lists[1][0].Application -ne 'Linked' -or $irState.Lists[2][0].Application -ne 'Unlinked') { throw 'App drill-downs must use the fetched multi-platform overall, linked and unlinked records.' }
		$irState.Lists.Clear(); $irState.Tables.Clear(); $irState.Requests = 0
		foreach ($irAnswer in @('L', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
		Show-WindowsPrimaryUserReport
		if ($irState.Requests -ne 1 -or $irState.Tables.Count -ne 0 -or $irState.Lists.Count -ne 1 -or $irState.Lists[0].Count -ne 1 -or $irState.Lists[0][0].Hostname -ne 'zeta') { throw 'Primary-user report must show only totals and list only no-user devices on demand.' }
	}
}
catch { $failures.Add(('App and primary-user drill-down core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Show-IntunerAppReport', 'Get-IntunerAssignedObjects', 'Get-IntunerAppPlatforms', 'Show-AppReportsMenu')) { $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
		$script:appReportScopes = @('app-read'); $script:deviceReportScopes = @('device-read'); $script:appAuditScopes = @('group-read'); $script:policyReportScopes = @('policy-read')
		$script:reloadReport = $false
		$irState = @{ Answers = [collections.generic.queue[string]]::new(); Scopes = [collections.generic.list[string]]::new(); Requests = [collections.generic.list[string]]::new(); Assignments = [collections.generic.list[string]]::new(); Rows = [collections.generic.list[object]]::new(); Warnings = @(); DenyAudit = $true; Restored = 0; Routes = [collections.generic.list[string]]::new(); Options = [collections.generic.list[string]]::new() }
		function Test-GraphAccess {
			param($RequiredScopes)
			$irState.Scopes.Add(($RequiredScopes -join ','))
			if ('group-read' -in $RequiredScopes -and $irState.DenyAudit) { $irState.DenyAudit = $false; return $false }
			return $true
		}
		function Read-IntunerPlatformSelection { param($ReportName, $ReturnMenu) return 'Windows' }
		function Show-IntunerHeader {
			param($View)
			$script:irUiView = $View
			$script:irUiActions = [collections.generic.list[object]]::new()
			$script:irUiPageIndex = if ($View -like '*-> Assignment audit*') { 0 } else { 3 }
		}
		function Invoke-WithSpinner { param($Action) & $Action }
		function New-ManagedDeviceCollectionUri { param($Platforms, $Select) if (($Platforms -join ',') -ne 'Windows') { throw 'Device query ignored the platform selection.' }; return 'devices' }
		function Get-IntunerReportDevices { param($Platforms, $Select) Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $Platforms -Select $Select) }
		function Get-GraphCollection {
			param($Uri)
			$irState.Requests.Add($Uri)
			if ($Uri -eq 'devices') { return @{ id = 'device'; operatingSystem = 'Windows' } }
			return @(
				@{ id = 'linked'; displayName = 'Linked'; '@odata.type' = '#microsoft.graph.win32LobApp' },
				@{ id = 'unlinked'; displayName = 'Unlinked'; '@odata.type' = '#microsoft.graph.win32LobApp' },
				@{ id = 'denied'; displayName = 'Denied'; '@odata.type' = '#microsoft.graph.win32LobApp' },
				@{ id = 'ios'; displayName = 'iOS app'; '@odata.type' = '#microsoft.graph.iosLobApp' }
			)
		}
		function Get-IntunerBatchCollections {
			param($Collections, $ApiVersion)
			foreach ($request in $Collections) {
				if ($request.Single) {
					$irState.Requests.Add($request.Url)
					$singleItems = [collections.generic.list[object]]::new()
					if ($request.Url -match '/groups/') { $singleItems.Add(@{ displayName = 'Group name' }) } else { $singleItems.Add(@{ displayName = 'Filter name'; rule = 'device.rule' }) }
					[pscustomobject]@{ Request = $request; Items = $singleItems; Errors = @() }
					continue
				}
				$irState.Assignments.Add($request.Item.id)
				$items = [collections.generic.list[object]]::new(); $errors = [collections.generic.list[string]]::new()
				if ($request.Item.id -eq 'linked') { $items.Add(@{ intent = 'required'; source = 'direct'; target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'group'; deviceAndAppManagementAssignmentFilterId = 'filter'; deviceAndAppManagementAssignmentFilterType = 'include' } }) }
				if ($request.Item.id -eq 'denied') { $errors.Add('HTTP 403') }
				[pscustomobject]@{ Request = $request; Items = $items; Errors = $errors }
			}
		}
		function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) return $Uri }
		function Invoke-MgGraphRequest {
			param($Method, $Uri, $ErrorAction)
			$irState.Requests.Add($Uri)
			if ($Uri -match '/groups/') { return @{ displayName = 'Group name' } }
			return @{ displayName = 'Filter name'; rule = 'device.rule' }
		}
		function Write-IntunerReportCount { param($Label, $Count, $Total, $Color, [switch]$Bold) }
		function Write-IntunerCountHeader { param($ItemName) }
		function Write-IntunerTable { param($Rows, $Property) foreach ($row in $Rows) { $irState.Rows.Add($row) } }
		function Write-IntunerReportWarnings { param($Warnings) $irState.Warnings = @($Warnings) }
		function Write-Host { param($Object, $ForegroundColor) }
		function Read-IntunerInput {
			param($Prompt, [switch]$SingleKey)
			if ($irState.Scopes.Count -gt 1) {
				if ($script:irUiView -notlike '*App overview and assignment audit -> Windows' -or $script:irUiPageIndex -ne 3 -or -not [object]::ReferenceEquals($script:irReportTables, $irOriginalTables)) { throw 'Returning from audit must restore the overview and its export state.' }
				$irState.Restored++
			}
			return $irState.Answers.Dequeue()
		}
		function Wait-IntunerReport { param($ReturnMenu) }
		$script:irReportTables = [collections.generic.list[object]]::new()
		$irOriginalTables = $script:irReportTables
		foreach ($irAnswer in @('A', 'A', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
		Show-IntunerAppReport -Kind Overview
		if (($irState.Scopes -join '|') -ne 'app-read,device-read|app-read,device-read,group-read,policy-read|app-read,device-read,group-read,policy-read') { throw 'Audit permissions must be checked only when requested.' }
		if (($irState.Assignments -join ',') -ne 'linked,unlinked,denied' -or $irState.Requests.Count -ne 4 -or $irState.Restored -ne 2) { throw 'Audit must reuse the selected-platform inventory and restore the overview after denial and success.' }
		if (@($irState.Rows | Where-Object { $_.Application -eq 'Linked' -and $_.Target -match 'Group name' -and $_.Filter -match 'Filter name' }).Count -ne 1 -or @($irState.Rows | Where-Object { $_.Application -eq 'Unlinked' -and $_.Intent -eq 'Unassigned' }).Count -ne 1 -or @($irState.Rows | Where-Object { $_.Application -eq 'Denied' -and $_.Intent -eq 'Unavailable' }).Count -ne 1 -or ($irState.Warnings -join ' ') -notmatch 'HTTP 403') { throw 'Audit must retain assignment details and expose unavailable assignments.' }

		$irParsedFunction = ($functions | Where-Object Name -eq 'Invoke-IntunerReport' | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) return $irState.Answers.Dequeue() }
		function Wait-IntunerReport { param($ReturnMenu) $irState.AuditVisits++; if ($irState.AuditVisits -eq 1) { $script:reloadReport = $true } }
		$irState.AuditVisits = 0; $irState.Assignments.Clear(); $irState.Requests.Clear()
		foreach ($irAnswer in @('A', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
		Invoke-IntunerReport -Action { Show-IntunerAppReport -Kind Overview }
		if ($irState.AuditVisits -ne 2 -or $irState.Assignments.Count -ne 6 -or $irState.Answers.Count -ne 0) { throw 'Reloading the audit must refresh the inventory and return to the audit without prompting again.' }

		function Write-IntunerMenuOption { param($Key, $Text) $irState.Options.Add(('{0}:{1}' -f $Key, $Text)) }
		function Invoke-IntunerReport { param($Action) & $Action }
		function Show-IntunerAppReport { param($Kind) $irState.Routes.Add($Kind) }
		function Show-IntunerAppUpdateReport { $irState.Routes.Add('Updates') }
		foreach ($irAnswer in @('1', '2', '3', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
		Show-AppReportsMenu
		if (($irState.Routes -join ',') -ne 'Deployment,Overview,Updates' -or (($irState.Options | Select-Object -First 3) -join '|') -ne '1:Deployment Health|2:App overview and assignment audit|3:App updates - Windows only') { throw 'Application report entries must be merged, renumbered and routed correctly.' }
	}
}
catch { $failures.Add(('Merged app report core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		$irParsedFunction = ($functions | Where-Object Name -eq 'Show-HardwareModelsReport' | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		$irOutput = [collections.generic.list[string]]::new()
		function Test-GraphAccess { param($RequiredScopes) return $true }
		function Read-IntunerPlatformSelection { param($ReportName) return 'Windows' }
		function New-ManagedDeviceCollectionUri { param($Platforms, $Select) return 'devices' }
		function Get-IntunerReportDevices { param($Platforms, $Select) Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $Platforms -Select $Select) }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Get-GraphCollection { param($Uri) return @(@{ operatingSystem = 'Windows'; manufacturer = 'Vendor A'; model = 'Model X' }, @{ operatingSystem = 'Windows'; manufacturer = 'Vendor B'; model = 'Model X' }) }
		function Show-IntunerHeader { param($View) }
		function Write-IntunerBold { param($Text, $ForegroundColor) $irOutput.Add($Text) }
		function Write-IntunerCountHeader { param($ItemName) $irOutput.Add($ItemName) }
		function Write-IntunerReportCount { param($Label, $Count, $Total, $Color, [switch]$Bold) $irOutput.Add($Label) }
		function Write-IntunerTable {
			param($Rows, $Property)
			$irOutput.Add(($Property -join ' '))
			foreach ($row in $Rows) { $irOutput.Add(('{0} {1}' -f $row.Vendor, $row.Model)) }
		}
		function Write-Host { param($Object, $ForegroundColor) $irOutput.Add([string]$Object) }
		function Wait-IntunerReport { param($ReturnMenu) }
		Show-HardwareModelsReport
		if (($irOutput -join ' ') -notmatch 'Vendor Model Devices Percent' -or @($irOutput | Where-Object { $_ -match 'Vendor A.*Model X' }).Count -ne 1 -or @($irOutput | Where-Object { $_ -match 'Vendor B.*Model X' }).Count -ne 1) { throw 'Hardware models must group by both vendor and model and display responsive separate columns.' }
	}
}
catch { $failures.Add(('Hardware vendor core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Show-IntunerHeader', 'Show-IntunerReportList')) { $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
		function Write-IntunerTable { param($Rows, $Property) }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) return 'ESC' }
		Show-IntunerHeader -View 'Previous'
		$irOriginalLines = $script:irUiLines
		$irOriginalActions = $script:irUiActions
		$script:irUiPageStartLine = 7
		Show-IntunerReportList -View 'List' -Rows @() -Property @('Name')
		if ($script:irUiView -ne 'Previous' -or -not [object]::ReferenceEquals($script:irUiLines, $irOriginalLines) -or -not [object]::ReferenceEquals($script:irUiActions, $irOriginalActions) -or $script:irUiPageStartLine -ne 7) { throw 'Returning from drill-down must restore the previous report and page.' }
		$script:irUiActive = $false
	}
}
catch { $failures.Add(('Drill-down navigation core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Start-Intuner', 'Get-IntunerServiceHealthColor')) { $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
		$irState = @{ Answers = [collections.generic.queue[string]]::new(); Requests = 0; Alerts = [collections.generic.list[string]]::new(); Timeouts = [collections.generic.list[int]]::new(); Messages = [collections.generic.list[string]]::new(); Mode = '' }
		function Clear-Host { }
		function Connect-IntunerGraph { return $true }
		function Set-IntunerTenantHeader { }
		function Show-IntunerHeader { param($View) }
		function Write-IntunerMenuOption { param($Key, $Text, $Alert) if ($Key -eq 'S') { $irState.Alerts.Add([string]$Alert) } }
		function Write-Host { param($Object, $ForegroundColor) $irState.Messages.Add([string]$Object) }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey, $IdleTimeoutSeconds) $irState.Timeouts.Add($IdleTimeoutSeconds); return $irState.Answers.Dequeue() }
		function Test-GraphAccess { param($RequiredScopes, [switch]$NoWaitOnMissingScopes) return $irState.Mode -ne 'NoScope' }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Get-GraphCollection {
			param($Uri)
			$irState.Requests++
			if ($irState.Mode -eq 'Failure') { throw 'Mock Graph failure' }
			if ($Uri -like '*/healthOverviews') { return @{ id = 'Intune'; service = 'Microsoft Intune'; status = 'serviceOperational' } }
			if ($irState.Mode -eq 'Active') { return @(@{ service = 'Microsoft Intune'; isResolved = $false; status = 'investigating' }, @{ service = 'Exchange'; isResolved = $false }) }
			return @{ service = 'Microsoft Intune'; isResolved = $true; status = 'resolved' }
		}
		function Show-DeviceLookupMenu { }
		function Exit-Intuner { }
		foreach ($irMode in @('Active', 'Healthy', 'NoScope', 'Failure')) {
			$irState.Mode = $irMode; $irState.Requests = 0; $irState.Alerts.Clear(); $irState.Timeouts.Clear(); $irState.Messages.Clear(); $irState.Answers.Clear()
			foreach ($irAnswer in @('IDLE', '2', 'E')) { $irState.Answers.Enqueue($irAnswer) }
			Start-Intuner
			if (($irState.Timeouts -join ',') -ne '30,0,0' -or $irState.Requests -ne $(if ($irMode -eq 'NoScope') { 0 } elseif ($irMode -eq 'Failure') { 1 } else { 2 }) -or [bool]$irState.Alerts[1] -ne ($irMode -eq 'Active')) { throw "Idle health check failed for $irMode." }
			if ($irMode -eq 'NoScope' -and ($irState.Messages -join ' ') -notmatch 'ServiceHealth.Read.All') { throw 'Missing health permissions must be visible.' }
			if ($irMode -eq 'Failure' -and ($irState.Messages -join ' ') -notmatch 'health check failed') { throw 'Health query failures must be visible.' }
		}
	}
}
catch { $failures.Add(('Main Menu idle health core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		$irParsedFunction = ($functions | Where-Object Name -eq 'Start-Intuner' | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		$irState = @{ Answers = [collections.generic.queue[string]]::new(); Options = [collections.generic.list[string]]::new(); Urls = [collections.generic.list[string]]::new(); Messages = [collections.generic.list[string]]::new(); Fail = $false }
		function Clear-Host { }
		function Connect-IntunerGraph { return $true }
		function Set-IntunerTenantHeader { }
		function Show-IntunerHeader { param($View) }
		function Write-IntunerMenuOption { param($Key, $Text, $Alert) $irState.Options.Add(('{0}:{1}' -f $Key, $Text)) }
		function Write-Host { param($Object, $ForegroundColor) $irState.Messages.Add([string]$Object) }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey, $IdleTimeoutSeconds) return $irState.Answers.Dequeue() }
		function Start-Process { param($FilePath, $ErrorAction) $irState.Urls.Add($FilePath); if ($irState.Fail) { throw 'Browser launch failed' } }
		function Exit-Intuner { }
		foreach ($irLink in @(
			@{ Key = 'P'; Label = 'Whats new in Microsoft Intune Prod'; Url = 'https://learn.microsoft.com/en-us/intune/whats-new/' }
			@{ Key = 'D'; Label = 'Whats new in Microsoft Intune Development'; Url = 'https://learn.microsoft.com/en-us/intune/whats-new/in-development' }
		)) {
			foreach ($irFail in @($false, $true)) {
				$irState.Fail = $irFail; $irState.Options.Clear(); $irState.Urls.Clear(); $irState.Messages.Clear(); $irState.Answers.Clear()
				foreach ($irAnswer in $(if ($irFail) { @($irLink.Key, 'ESC', 'E') } else { @($irLink.Key, 'E') })) { $irState.Answers.Enqueue($irAnswer) }
				Start-Intuner
				if (-not $irState.Options.Contains(('{0}:{1}' -f $irLink.Key, $irLink.Label)) -or $irState.Urls.Count -ne 1 -or $irState.Urls[0] -ne $irLink.Url) { throw "Shortcut $($irLink.Key) must display its menu entry and open the correct URL." }
				if ($irFail -and ($irState.Messages -join ' ') -notmatch 'Could not open the default browser: Browser launch failed') { throw "Shortcut $($irLink.Key) must report browser launch failures." }
			}
		}
	}
}
catch { $failures.Add(('Main Menu news links core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Get-IntunerAssignedObjects', 'Get-IntunerAppPlatforms', 'Get-IntunerAuditViews')) { $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
		$irState = @{ BatchCount = 0; BatchUrls = [collections.generic.list[string]]::new() }
		function Get-GraphCollection { param($Uri) @(@{ id = 'windows-app'; displayName = 'Windows app'; '@odata.type' = '#microsoft.graph.win32LobApp' }, @{ id = 'ios-app'; displayName = 'iOS app'; '@odata.type' = '#microsoft.graph.iosLobApp' }) }
		function Get-IntunerBatchCollections {
			param($Collections, $ApiVersion)
			$irState.BatchCount++
			foreach ($request in $Collections) {
				$irState.BatchUrls.Add([string]$request.Url)
				[pscustomobject]@{ Request = $request; Items = [collections.generic.list[object]]::new(); Errors = [collections.generic.list[string]]::new() }
			}
		}
		$irEntries = @(Get-IntunerAssignedObjects -CollectionUri 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?$select=id,displayName' -Platforms @('Windows'))
		if ($irEntries.Count -ne 1 -or $irEntries[0].Item.id -ne 'windows-app' -or $irState.BatchCount -ne 1 -or $irState.BatchUrls[0] -ne '/deviceAppManagement/mobileApps/windows-app/assignments') { throw 'App platform filtering must happen before one batched assignment request, with a valid relative URL.' }
		if ($functionBodies['Show-RemediationFailuresReport'] -notmatch 'Get-IntunerBatchCollections -Collections \$requests' -or $functionBodies['Show-PlatformScriptsOverviewReport'] -notmatch 'Get-IntunerBatchCollections -Collections \$requests' -or $functionBodies['Show-IntunerAppReport'] -notmatch "Get-IntunerReportRows -Action 'getAppsInstallSummaryReport'") { throw 'Remediation and script states must use paginated batches; app health must use the paginated install aggregate.' }
		if ($functionBodies['Get-IntunerHygieneData'] -notmatch 'Get-IntunerBatchCollections -Collections \$groupRequests') { throw 'Hygiene group-membership probes must use retry-aware batching.' }
		$irAssignmentBody = $functionBodies['Get-IntunerDeviceAssignments']
		$irMembershipIndex = $irAssignmentBody.IndexOf('memberOf')
		$irSnapshotIndex = $irAssignmentBody.IndexOf('$inventorySnapshot = if')
		if ($irMembershipIndex -lt 0 -or $irSnapshotIndex -le $irMembershipIndex) { throw 'Device and user memberships must be refreshed before assignment inventories are reused.' }
		if ($functionBodies['Invoke-DeviceLookup'] -match 'userExperienceAnalyticsDeviceScores|Write-EndpointAnalyticsScore') { throw 'Endpoint Analytics must not load in the basic Device Lookup view.' }
		$irAuditViews = @(Get-IntunerAuditViews)
		if ($irAuditViews.Count -ne 9 -or $irAuditViews[1] -ne 'Changes during last x days' -or $functionBodies['Show-IntunerAuditHistory'] -notmatch 'Enter audit lookback days \(1-365') { throw 'Audit must expose one configurable lookback option for changes.' }
	}
}
catch { $failures.Add(('Batched query and configurable audit core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerBatchCollections')) { $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
		$irProbe = @{ Calls = 0; Urls = [collections.generic.list[string]]::new(); Delays = [collections.generic.list[int]]::new() }
		function Start-Sleep { param($Seconds) $irProbe.Delays.Add([int]$Seconds) }
		function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
		function Get-IntunerGraphEndpoint { return 'https://graph.microsoft.com' }
		function Invoke-GraphBatch {
			param($Requests, $ApiVersion)
			$irProbe.Calls++
			foreach ($request in $Requests) {
				$irProbe.Urls.Add($request.url)
				if ($request.url -eq '/throttled' -and $irProbe.Calls -eq 1) { @{ id = $request.id; status = 429; headers = @{ 'Retry-After' = '7' }; body = @{ error = @{ message = 'throttled' } } } }
				elseif ($request.url -eq '/exhausted') { @{ id = $request.id; status = 503; headers = @{}; body = @{ error = @{ message = 'unavailable' } } } }
				elseif ($request.url -eq '/forbidden') { @{ id = $request.id; status = 403; body = @{ error = @{ message = 'denied' } } } }
				elseif ($request.url -eq '/first') { @{ id = $request.id; status = 200; body = @{ value = @('first'); '@odata.nextLink' = 'https://graph.microsoft.com/beta/next' } } }
				else { @{ id = $request.id; status = 200; body = @{ value = @($request.url) } } }
			}
		}
		$irResult = @(Get-IntunerBatchCollections -Collections @(@{ Url = '/first' }, @{ Url = '/throttled' }, @{ Url = '/exhausted' }, @{ Url = '/forbidden' }))
		if (($irResult[0].Items -join ',') -ne 'first,/next' -or ($irResult[1].Items -join ',') -ne '/throttled' -or $irResult[1].Errors.Count -ne 0) { throw 'Batch retry must retain successful pages and recover throttled requests.' }
		if ($irResult[2].Errors.Count -ne 1 -or $irResult[3].Errors.Count -ne 1 -or @($irProbe.Urls | Where-Object { $_ -eq '/exhausted' }).Count -ne 3 -or @($irProbe.Urls | Where-Object { $_ -eq '/forbidden' }).Count -ne 1 -or ($irProbe.Delays -join ',') -ne '5,2,8') { throw 'Batch retry must honor independent Retry-After delays, back off, and surface exhausted or non-retryable errors.' }
		$irProbe.Calls = 0; $irProbe.Urls.Clear(); $irProbe.Delays.Clear()
		function Invoke-GraphBatch {
			param($Requests, $ApiVersion)
			$irProbe.Calls++
			foreach ($request in $Requests) { $irProbe.Urls.Add($request.url) }
			if ($irProbe.Calls -eq 2) { throw "HTTP 429`nRetry-After: 3" }
			foreach ($request in $Requests) { @{ id = $request.id; status = 200; body = @{ value = @($request.url) } } }
		}
		$irResult = @(Get-IntunerBatchCollections -Collections @(1..21 | ForEach-Object { @{ Url = ('/item{0}' -f $_) } }))
		if ($irResult.Count -ne 21 -or $irResult[20].Items[0] -ne '/item21' -or @($irProbe.Urls | Where-Object { $_ -eq '/item1' }).Count -ne 1 -or @($irProbe.Urls | Where-Object { $_ -eq '/item21' }).Count -ne 2 -or ($irProbe.Delays -join ',') -ne '3') { throw 'A throttled outer batch must retry only its failed chunk and retain earlier successes.' }
	}
}
catch { $failures.Add(('Batch throttling core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($name in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerBatchCollections', 'Get-CompliancePolicyPlatform', 'Show-CompliancePoliciesReport')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$probe = @{ Urls = [collections.generic.list[string]]::new(); Rows = @(); Delays = [collections.generic.list[int]]::new(); Attempts = 0 }
		function Get-IntunerGraphEndpoint { 'https://graph.microsoft.com' }
		function Start-Sleep { param($Seconds) $probe.Delays.Add([int]$Seconds) }
		function Invoke-GraphBatch {
			param($Requests, $ApiVersion)
			foreach ($request in $Requests) {
				$probe.Urls.Add($request.url)
				if ($request.url -eq '/first') { @{ id = $request.id; status = 200; body = @{ value = @(@{ id = 'member' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/next' } } }
				elseif ($request.url -like '*/ok/deviceStatusOverview') {
					$probe.Attempts++
					if ($probe.Attempts -eq 1) { @{ id = $request.id; status = 429; headers = @{ 'Retry-After' = '1' }; body = @{ error = @{ message = 'throttled' } } } }
					else { @{ id = $request.id; status = 200; body = @{ failedCount = 2 } } }
				}
			}
		}
		$first = @(Get-IntunerBatchCollections -Collections @(@{ Url = '/first'; FirstPageOnly = $true }) -ApiVersion 'v1.0')
		if ($first[0].Items.Count -ne 1 -or -not $first[0].HasNext -or $probe.Urls.Count -ne 1) { throw 'First-page probes must not request the next page.' }
		function Test-GraphAccess { param($RequiredScopes) $true }
		function Read-IntunerPlatformSelection { param($ReportName, $ReturnMenu, $ViewName) 'Windows' }
		function Get-IntunerReportDevices { param($Platforms, $Select) @(@{ id = 'device'; operatingSystem = 'Windows' }) }
		function Get-GraphCollection { param($Uri) @(@{ id = 'ok'; displayName = 'OK'; '@odata.type' = '#microsoft.graph.windows10CompliancePolicy' }, @{ id = 'missing'; displayName = 'Missing'; '@odata.type' = '#microsoft.graph.windows10CompliancePolicy' }) }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Show-IntunerHeader { param($View) }
		function Write-IntunerTable { param($Rows, $Property, [switch]$BoldFirstRow) $probe.Rows = @($Rows) }
		function Write-Host { param($Object, $ForegroundColor) }
		function Wait-IntunerReport { param($ReturnMenu) }
		Show-CompliancePoliciesReport
		$missing = @($probe.Rows | Where-Object Policy -eq 'Missing')
		$ok = @($probe.Rows | Where-Object Policy -eq 'OK')
		if ($missing.Count -ne 1 -or $missing[0].NonCompliantDevices -ne 'Unavailable' -or $ok.Count -ne 1 -or $ok[0].NonCompliantDevices -ne 2 -or ($probe.Delays -join ',') -ne '1') { throw 'Missing policy responses must remain unavailable and throttled reads must retry.' }
	}
}
catch { $failures.Add(('Policy response and first-page batch core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($name in @('Get-IntunerReportDevices', 'Invoke-IntunerReport')) { $irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
		$script:irGraphCacheIdentity = 'identity'
		$script:irReportForceDeviceRefresh = $false
		$script:irLookupInventoryCache = @{ devices = @{ LoadedAtUtc = [datetime]::UtcNow; Fields = @('id', 'operatingSystem', 'model'); Items = @(@{ id = 'win'; operatingSystem = 'Windows'; model = 'M' }, @{ id = 'ios'; operatingSystem = 'iOS'; model = 'I' }) } }
		$probe = @{ Reads = 0; Iterations = 0; Seen = [collections.generic.list[string]]::new() }
		function New-ManagedDeviceCollectionUri { param($Platforms, $Select) 'devices' }
		function Get-GraphCollection { param($Uri) $probe.Reads++; @{ id = 'fresh'; operatingSystem = 'Windows'; model = 'M' } }
		if ((@(Get-IntunerReportDevices -Platforms @('Windows') -Select 'id,operatingSystem').id -join ',') -ne 'win' -or $probe.Reads) { throw 'Report must reuse only compatible cached platform records.' }
		[void](Get-IntunerReportDevices -Platforms @('Windows') -Select 'id,missing')
		if ($probe.Reads -ne 1) { throw 'Missing fields must trigger a Graph read.' }
		Invoke-IntunerReport -Action {
			$probe.Iterations++
			$probe.Seen.Add((@(Get-IntunerReportDevices -Platforms @('Windows') -Select 'id,operatingSystem').id -join ','))
			if ($probe.Iterations -eq 1) { $script:reloadReport = $true }
		}
		if (($probe.Seen -join ',') -ne 'win,fresh' -or $probe.Reads -ne 2 -or $script:irReportForceDeviceRefresh) { throw 'Report reload must bypass the device cache and restore prior state.' }
	}
}
catch { $failures.Add(('Report inventory reuse and reload core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerBatchCollections', 'ConvertFrom-IntunerSearchQuery', 'Get-IntunerSearchRank', 'Format-IntunerCatalogDescription', 'Get-IntunerSearchResults')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$irProbe = @{ Events = [collections.generic.list[string]]::new(); SlowAttempts = 0; FailNext = $false }
		function Get-IntunerGraphEndpoint { 'https://graph.microsoft.com' }
		function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
		function Start-Sleep { param($Seconds) $irProbe.Events.Add(('sleep:{0}' -f $Seconds)) }
		function Invoke-GraphBatch {
			param($Requests, $ApiVersion)
			foreach ($request in $Requests) {
				$irProbe.Events.Add(('request:{0}' -f $request.url))
				if ($request.url -eq '/slow') {
					$irProbe.SlowAttempts++
					if ($irProbe.SlowAttempts -eq 1) { @{ id = $request.id; status = 429; headers = @{ 'Retry-After' = '2' }; body = @{ error = @{ message = 'throttled' } } }; continue }
				}
				if ($request.url -eq '/fast' -or $request.url -like '/devices?*') {
					@{ id = $request.id; status = 200; body = @{ value = @(@{ id = '1'; deviceName = 'Alpha' }); '@odata.nextLink' = 'https://graph.microsoft.com/beta/next' } }
				}
				elseif ($request.url -eq '/next' -and $irProbe.FailNext) {
					@{ id = $request.id; status = 403; body = @{ error = @{ message = 'denied' } } }
				}
				else { @{ id = $request.id; status = 200; body = @{ value = @(@{ id = '2'; deviceName = 'Beta' }) } } }
			}
		}
		$metrics = @{}
		$irPages = @(Get-IntunerBatchCollections -Collections @(@{ Url = '/fast' }, @{ Url = '/slow' }) -Metrics $metrics -OnPage { param($request, $items) $irProbe.Events.Add(('page:{0}' -f $request.Url)) })
		if ($irProbe.Events.IndexOf('request:/next') -ge $irProbe.Events.IndexOf('sleep:2') -or $irProbe.Events.IndexOf('page:/fast') -ge $irProbe.Events.IndexOf('request:/next') -or $irPages[0].Items.Count -ne 0 -or $metrics.Requests -ne 4 -or $metrics.Pages -ne 3 -or $metrics.Retries -ne 1 -or $metrics.Throttles -ne 1) { throw 'Healthy pages must be streamed before waiting for a throttled source; metrics must count requests and retries.' }

		$script:irGraphCacheIdentity = 'identity-a'; $script:irSearchInventoryCache = @{}; $irProbe.Events.Clear()
		$categories = @(@{ Name = 'Devices'; Endpoints = @(@{ Path = 'devices'; Property = 'deviceName' }) })
		$first = @(Get-IntunerSearchResults -Categories $categories -SearchTerm 'Alpha')
		$second = @(Get-IntunerSearchResults -Categories $categories -SearchTerm 'Beta')
		if ($first[0].Matches.Count -ne 1 -or $second[0].Matches.Count -ne 1 -or $second[0].Matches[0].Name -ne 'Beta' -or @($irProbe.Events | Where-Object { $_ -like 'request:*' }).Count -ne 2 -or $script:irSearchInventoryCache.Count -ne 1) { throw 'A complete inventory must be reused for a different search term.' }
		$cacheKey = @($script:irSearchInventoryCache.Keys)[0]
		$script:irSearchInventoryCache[$cacheKey].LoadedAtUtc = [datetime]::UtcNow.AddMinutes(-3)
		$irProbe.Events.Clear(); $irProbe.FailNext = $true
		$partial = @(Get-IntunerSearchResults -Categories $categories -SearchTerm '*')
		if ($partial[0].Errors.Count -ne 1 -or $script:irSearchInventoryCache.Count -ne 0 -or @($irProbe.Events | Where-Object { $_ -like 'request:*' }).Count -ne 2) { throw 'Expired or incomplete inventories must not be cached.' }
		$irProbe.FailNext = $false; $irProbe.Events.Clear()
		[void](Get-IntunerSearchResults -Categories $categories -SearchTerm '*')
		if (@($irProbe.Events | Where-Object { $_ -like 'request:*' }).Count -ne 2 -or $script:irSearchInventoryCache.Count -ne 1) { throw 'An incomplete inventory must be fetched again.' }
		$script:irGraphCacheIdentity = $null; $irProbe.Events.Clear()
		[void](Get-IntunerSearchResults -Categories $categories -SearchTerm '*')
		if (@($irProbe.Events | Where-Object { $_ -like 'request:*' }).Count -ne 2) { throw 'An unidentified session must not reuse cached inventories.' }
	}
}
catch { $failures.Add(('Search streaming and inventory cache core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		$irParsedFunction = ($functions | Where-Object Name -eq 'Show-IntunerGlobalSearch' | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		$irProbe = @{ Choice = ''; Fail = $false }
		function Show-IntunerHeader { param($View) }
		function Get-IntunerSearchCategories { return @{ Name = 'Devices'; Scopes = @('read') } }
		function Write-IntunerMenuOption { param($Key, $Text) }
		function Write-Host { param($Object, $ForegroundColor, [switch]$NoNewline) }
		function Write-IntunerBold { param($Text, $ForegroundColor, [switch]$NoNewline) }
		function Read-IntunerMenuSelection { param($Prompt, $ChoiceCount) return '1' }
		function Test-GraphAccess { param($RequiredScopes) return $true }
		function Read-IntunerInput { param($Prompt) return 'Alpha' }
		function ConvertFrom-IntunerSearchQuery { param($SearchTerm) return @{ Text = 'Alpha' } }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Get-IntunerSearchResults {
			param($Categories, $SearchTerm)
			if ($irProbe.Fail) { throw 'Search failed' }
			return [pscustomobject]@{ Category = 'Devices'; Matches = [collections.generic.list[object]]::new(); Errors = [collections.generic.list[string]]::new() }
		}
		function Get-GraphErrorDetail { param($ErrorRecord) return $ErrorRecord.Exception.Message }
		function Wait-IntunerReport { param($ReturnMenu, [switch]$AllowNextSearch, [ref]$NavigationChoice) $NavigationChoice.Value = $irProbe.Choice }
		foreach ($irCase in @(@{ Choice = 'R'; Fail = $false; Retained = $false }, @{ Choice = 'S'; Fail = $false; Retained = $true }, @{ Choice = 'R'; Fail = $true; Retained = $false })) {
			$irProbe.Choice = $irCase.Choice; $irProbe.Fail = $irCase.Fail; $script:irSearchInventoryCache = @{ cached = 'value' }
			Show-IntunerGlobalSearch
			if ([bool]$script:irSearchInventoryCache.Count -ne $irCase.Retained) { throw 'R must clear search inventories after success or failure; S must retain them.' }
		}
	}
}
catch { $failures.Add(('Search refresh navigation core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($name in @('Get-IntunerSearchCategories', 'Show-IntunerGlobalSearch', 'Read-IntunerMenuSelection', 'ConvertFrom-IntunerSearchQuery')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$probe = @{ Inputs = [collections.generic.queue[string]]::new(); Options = [collections.generic.list[string]]::new(); Headings = [collections.generic.list[string]]::new(); Selected = @(); Scopes = @() }
		function Show-IntunerHeader { param($View) }
		function Write-IntunerMenuOption { param($Key, $Text) $probe.Options.Add("$Key`:$Text") }
		function Write-IntunerBold { param($Text, $ForegroundColor, [switch]$NoNewline) $probe.Headings.Add($Text) }
		function Write-Host { param($Object, $ForegroundColor) }
		function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $probe.Inputs.Dequeue() }
		function Test-GraphAccess { param($RequiredScopes) $probe.Scopes = @($RequiredScopes); $true }
		function Invoke-WithSpinner { param($Action) & $Action }
		function Get-IntunerSearchResults { param($Categories, $SearchTerm) $probe.Selected = @($Categories | ForEach-Object Name) }
		function Wait-IntunerReport { param($ReturnMenu, [switch]$AllowNextSearch, [ref]$NavigationChoice) }
		$expectedNames = @('Apps', 'App Configuration Policies', 'App Protection Policies', 'Devices', 'Autopilot Profiles', 'Enrollment Configurations', 'Configuration Policies', 'Compliance Policies', 'Available Catalog Settings', 'Windows Update Policies', 'Scripts', 'Remediations')
		$keys = @('1', '2', '3', '4', '5', '6', '7', '8', '9', 'A', 'B', 'C')
		$previousSelections = $script:reportSelections
		try {
			$script:reportSelections = @{}
			foreach ($index in 0..11) {
				$probe.Options.Clear(); $probe.Headings.Clear()
				$probe.Inputs.Enqueue($keys[$index]); $probe.Inputs.Enqueue('test')
				Show-IntunerGlobalSearch
				if (($probe.Selected -join ',') -ne $expectedNames[$index]) { throw "Shortcut $($keys[$index]) selected the wrong category." }
				if ($index -eq 0) {
					$expectedOptions = @(for ($i = 0; $i -lt $keys.Count; $i++) { "$($keys[$i]):$($expectedNames[$i])" }) + @('0:All categories', 'M:Select multiple categories')
					if (($probe.Options -join '|') -ne ($expectedOptions -join '|') -or (($probe.Headings | Select-Object -First 4) -join '|') -ne 'APPLICATIONS|DEVICES & ENROLLMENT|POLICIES & CONFIGURATION|SCRIPTS & REMEDIATIONS') { throw 'Global Search groups, order, shortcuts or actions do not match the menu.' }
				}
			}
			$probe.Inputs.Enqueue('0'); $probe.Inputs.Enqueue('test')
			Show-IntunerGlobalSearch
			if (($probe.Selected -join '|') -ne ($expectedNames -join '|')) { throw 'All must search every displayed category in menu order.' }
			$probe.Inputs.Enqueue('M'); $probe.Inputs.Enqueue('1,10,12'); $probe.Inputs.Enqueue('test')
			Show-IntunerGlobalSearch
			if (($probe.Selected -join '|') -ne 'Apps|Windows Update Policies|Remediations') { throw 'Multiple selection must map numbers to the displayed categories.' }
		}
		finally { $script:reportSelections = $previousSelections }
	}
}
catch { $failures.Add(('Global Search grouped menu regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		$irProbe = @{ Allowed = $true; Urls = [collections.generic.list[string]]::new() }
		function Get-IntunerSearchCategories { return @(@{ Name = 'Devices'; Scopes = @('read'); Endpoints = @(@{ Path = 'devices'; Property = 'deviceName' }) }) }
		function Test-GraphAccess { param($RequiredScopes, [switch]$NoWaitOnMissingScopes) return $irProbe.Allowed }
		function Get-IntunerBatchCollections {
			param($Collections, $Metrics, $OnPage)
			$irProbe.Urls.Add($Collections[0].Url)
			$Metrics.Requests = 2; $Metrics.Pages = 1; $Metrics.Retries = 1; $Metrics.Throttles = 1
			[void](& $OnPage $Collections[0] @(@{ id = 'private' }, @{ id = 'private2' }))
			return [pscustomobject]@{ Errors = @() }
		}
		$rows = @(& $irSearchBenchmark)
		if ($rows.Count -ne 2 -or $rows[0].PageSize -ne 'default' -or $rows[1].PageSize -ne '100' -or $rows[1].Items -ne 2 -or $rows[1].Requests -ne 2 -or $rows[1].Throttles -ne 1 -or $irProbe.Urls[0] -ne '/devices?$select=id,deviceName' -or $irProbe.Urls[1] -ne '/devices?$select=id,deviceName&$top=100') { throw 'Benchmark must compare both page sizes and report counts without returning records.' }
		$irProbe.Allowed = $false; $irProbe.Urls.Clear(); $denied = $false
		try { [void](& $irSearchBenchmark) } catch { $denied = $true }
		if (-not $denied -or $irProbe.Urls.Count) { throw 'Benchmark must not query Graph when access validation fails.' }
	}
}
catch { $failures.Add(('Search page benchmark core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		$irProbe = @{ Allowed = $true; Urls = [collections.generic.list[string]]::new() }
		function Get-IntunerAssignmentRequiredScopes { param($AdditionalScopes) return @('read') }
		function Test-GraphAccess { param($RequiredScopes, [switch]$NoWaitOnMissingScopes) return $irProbe.Allowed }
		function Get-IntunerBatchCollections {
			param($Collections, $ApiVersion, $Metrics, $OnPage)
			$irProbe.Urls.Add(('{0}:{1}' -f $ApiVersion, $Collections[0].Url))
			$Metrics.Requests = 1; $Metrics.Pages = 1; $Metrics.Retries = 0; $Metrics.Throttles = 0
			[void](& $OnPage $Collections[0] @(@{ id = 'private' }))
			return [pscustomobject]@{ Errors = @() }
		}
		$rows = @(& $irDeviceLookupBenchmark 'device' 'app' '11111111-1111-1111-1111-111111111111' 'user')
		if ($rows.Count -ne 24 -or @($rows | Where-Object { $_.Items -ne 1 -or $_.Error }).Count -or
			$irProbe.Urls[0] -ne 'v1.0:/deviceManagement/managedDevices?$select=id,deviceName,operatingSystem' -or
			$irProbe.Urls[1] -ne 'v1.0:/deviceManagement/managedDevices?$select=id,deviceName,operatingSystem&$top=100' -or
			@($irProbe.Urls | Where-Object { $_ -eq 'beta:/deviceAppManagement/mobileApps/app/deviceStatuses?$top=100' }).Count -ne 1) {
			throw 'Device benchmark must compare both page sizes and report counts for the selected read endpoints.'
		}
		$irProbe.Urls.Clear(); $irProbe.Allowed = $false; $denied = $false
		try { [void](& $irDeviceLookupBenchmark 'device' '' '' '') } catch { $denied = $true }
		if (-not $denied -or $irProbe.Urls.Count) { throw 'Device benchmark must not query Graph when access validation fails.' }
		$irProbe.Allowed = $true; $denied = $false
		try { [void](& $irDeviceLookupBenchmark '' '' '' '') } catch { $denied = $true }
		if (-not $denied -or $irProbe.Urls.Count) { throw 'Device benchmark must require a device ID before querying Graph.' }
	}
}
catch { $failures.Add(('Device Lookup page benchmark core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		$probe = @{ Allowed = $true; Urls = [collections.generic.list[string]]::new() }
		function Test-GraphAccess { param($RequiredScopes, [switch]$NoWaitOnMissingScopes) $probe.Allowed }
		function Get-IntunerBatchCollections {
			param($Collections, $ApiVersion, $Metrics, $OnPage)
			if ($ApiVersion -ne 'v1.0') { throw 'Benchmark must use v1.0.' }
			$probe.Urls.Add($Collections[0].Url)
			$Metrics.Requests = 1; $Metrics.Pages = 1; $Metrics.Retries = 0; $Metrics.Throttles = 0
			[void](& $OnPage $Collections[0] @(@{ id = 'private' }))
			[pscustomobject]@{ Errors = @() }
		}
		$rows = @(& $irLookupAuditBenchmark)
		if ($rows.Count -ne 4 -or @($rows | Where-Object { $_.Items -ne 1 -or $_.Error }).Count -or $probe.Urls[1] -notmatch '\&\$top=100$' -or $probe.Urls[2] -notmatch '^/deviceManagement/auditEvents\?\$filter=') { throw 'Lookup/Audit benchmark must report aggregate samples for both page sizes.' }
		$probe.Allowed = $false; $probe.Urls.Clear(); $denied = $false
		try { [void](& $irLookupAuditBenchmark) } catch { $denied = $true }
		if (-not $denied -or $probe.Urls.Count) { throw 'Lookup/Audit benchmark must not query without access.' }
	}
}
catch { $failures.Add(('Lookup/Audit page benchmark core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-GraphCollection', 'Add-IntunerDeviceAppStates', 'Get-IntunerLayout', 'Write-IntunerTable')) {
			$irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
		}
		$irProbe = @{ Calls = 0; Delays = [collections.generic.list[int]]::new(); Colors = [collections.generic.list[object]]::new() }
		function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) return $Uri }
		function Start-Sleep { param($Seconds) $irProbe.Delays.Add([int]$Seconds) }
		function Invoke-MgGraphRequest {
			param($Method, $Uri, $ErrorAction)
			$irProbe.Calls++
			if ($Uri -eq 'page1' -and $irProbe.Calls -eq 1) { throw "HTTP 429`nRetry-After: 7" }
			if ($Uri -eq 'page1') { return @{ value = @('first'); '@odata.nextLink' = 'page2' } }
			return @{ value = @('second') }
		}
		$irPages = @(Get-GraphCollection -Uri 'page1')
		if (($irPages -join ',') -ne 'first,second' -or $irProbe.Calls -ne 3 -or ($irProbe.Delays -join ',') -ne '7') { throw 'Throttled page must honor Retry-After and retain all pages.' }
		function Invoke-MgGraphRequest { param($Method, $Uri, $ErrorAction) $irProbe.Calls++; throw 'HTTP 429' }
		$irProbe.Calls = 0; $irProbe.Delays.Clear()
		try { Get-GraphCollection -Uri 'page1' -RetryThrottle; throw 'Expected throttling failure.' }
		catch { if ($_.Exception.Message -notmatch '429') { throw } }
		if ($irProbe.Calls -ne 3 -or ($irProbe.Delays -join ',') -ne '5,10') { throw 'Throttling retries must be bounded and back off when Retry-After is absent.' }
		function Invoke-MgGraphRequest { param($Method, $Uri, $ErrorAction) $irProbe.Calls++; throw 'HTTP 403' }
		$irProbe.Calls = 0; $irProbe.Delays.Clear()
		try { Get-GraphCollection -Uri 'page1' -RetryThrottle; throw 'Expected access failure.' }
		catch { if ($_.Exception.Message -notmatch '403') { throw } }
		if ($irProbe.Calls -ne 1 -or $irProbe.Delays.Count) { throw 'Non-throttling failures must not be retried.' }
		function Invoke-MgGraphRequest { param($Method, $Uri, $ErrorAction) $irProbe.Calls++; if ($irProbe.Calls -eq 1) { throw 'HTTP 503' }; return @{ value = @('recovered') } }
		$irProbe.Calls = 0; $irProbe.Delays.Clear()
		if ((@(Get-GraphCollection -Uri 'page1') -join ',') -ne 'recovered' -or $irProbe.Calls -ne 2 -or ($irProbe.Delays -join ',') -ne '5') { throw 'Collection requests must retry transient 503 errors by default.' }
		function Invoke-MgGraphRequest { param($Method, $Uri, $ErrorAction) $irProbe.Calls++; throw "HTTP 429`nRetry-After: 61" }
		$irProbe.Calls = 0; $irProbe.Delays.Clear()
		try { Get-GraphCollection -Uri 'page1'; throw 'Expected long retry delay failure.' }
		catch { if ($_.Exception.Message -notmatch '429') { throw } }
		if ($irProbe.Calls -ne 1 -or $irProbe.Delays.Count) { throw 'Collection retries must not wait beyond the 60-second limit.' }
		function Invoke-MgGraphRequest { param($Method, $Uri, $ErrorAction) $irProbe.Calls++; throw 'HTTP 429' }
		$irProbe.Calls = 0; $irProbe.Delays.Clear()
		try { Get-GraphCollection -Uri 'page1' -RetryThrottle:$false; throw 'Expected throttling failure.' }
		catch { if ($_.Exception.Message -notmatch '429') { throw } }
		if ($irProbe.Calls -ne 1 -or $irProbe.Delays.Count) { throw 'Explicitly disabling collection retries must be honored.' }
		foreach ($irInvalid in @(@{}, @{ value = $null }, @{ value = 'not-an-array' }, @{ value = @($null) })) {
			function Invoke-MgGraphRequest { param($Method, $Uri, $ErrorAction) $irInvalid }
			try { [void](Get-GraphCollection -Uri 'page1'); throw 'Expected malformed collection failure.' }
			catch { if ($_.Exception.Message -notmatch 'invalid value array') { throw } }
		}
		$irProbe.Calls = 0
		function Invoke-MgGraphRequest { param($Method, $Uri, $ErrorAction) $irProbe.Calls++; @{ value = @('record'); '@odata.nextLink' = 'page1' } }
		try { [void](Get-GraphCollection -Uri 'page1'); throw 'Expected repeated page failure.' }
		catch { if ($_.Exception.Message -notmatch 'repeated paging URL') { throw } }
		if ($irProbe.Calls -ne 1) { throw 'Repeated paging links must not be fetched again.' }
		function Get-IntunerBatchCollections {
			param($Collections, $OnPage)
			$irProbe.Requests = @($Collections)
			foreach ($request in $Collections) {
				$items = [collections.generic.list[object]]::new()
				$errors = [collections.generic.list[string]]::new()
				if ($request.Id -eq 'bad') {
					if ($null -ne $OnPage) { [void](& $OnPage $request @(@{ deviceId = 'device'; installState = 'installed' })) }
					$errors.Add('HTTP 429')
				}
				elseif ($request.Id -eq 'app') {
					$items.Add(@{ deviceId = 'device'; installState = 'installed' })
					$items.Add(@{ deviceId = 'device'; installState = 'failed' })
					$items.Add(@{ deviceId = 'other'; installState = 'notInstalled' })
				}
				if ($null -ne $OnPage -and $errors.Count -eq 0) { [void](& $OnPage $request $items.ToArray()) }
				[pscustomobject]@{ Request = $request; Items = $items; Errors = $errors }
			}
		}
		$script:irGraphCacheIdentity = 'test-identity'
		$script:irDeviceAppStateCache = $null
		$data = [pscustomobject]@{ Rows = @(
			[pscustomobject]@{ Category = 'Apps'; Id = 'app' },
			[pscustomobject]@{ Category = 'Apps'; Id = 'app' },
			[pscustomobject]@{ Category = 'Apps'; Id = 'bad' },
			[pscustomobject]@{ Category = 'Apps'; Id = 'empty' }
		); Warnings = @() }
		Add-IntunerDeviceAppStates -Device @{ id = 'device' } -AssignmentData $data
		if ($irProbe.Requests.Count -ne 3 -or $data.Rows[0].State -ne 'failed, installed' -or $data.Rows[1].State -ne $data.Rows[0].State -or $data.Rows[2].State -ne 'Unavailable' -or $data.Rows[3].State -ne 'Not reported' -or $data.Warnings.Count -ne 1) { throw 'App states must use device IDs, retain conflicting states, avoid duplicate requests and warn on failure.' }
		Add-IntunerDeviceAppStates -Device @{ id = 'device' } -AssignmentData $data
		if ($irProbe.Requests.Count -ne 1 -or $irProbe.Requests[0].Id -ne 'bad') { throw 'Only incomplete app states must be fetched again.' }
		$script:irDeviceAppStateCache.Entries['app'].LoadedAtUtc = [datetime]::UtcNow.AddMinutes(-3)
		Add-IntunerDeviceAppStates -Device @{ id = 'device' } -AssignmentData $data
		if ($irProbe.Requests.Count -ne 2) { throw 'Expired app states must be fetched again.' }
		Add-IntunerDeviceAppStates -Device @{ id = 'other' } -AssignmentData $data
		if ($irProbe.Requests.Count -ne 3 -or $data.Rows[0].State -ne 'notInstalled') { throw 'App states must not be reused across devices.' }
		$script:irGraphCacheIdentity = 'other-identity'
		Add-IntunerDeviceAppStates -Device @{ id = 'other' } -AssignmentData $data
		if ($irProbe.Requests.Count -ne 3) { throw 'App states must not be reused across Graph identities.' }
		function Write-Host { param($Object, $ForegroundColor, [switch]$NoNewline) $irProbe.Colors.Add(@{ Text = [string]$Object; Color = [string]$ForegroundColor }) }
		function Write-IntunerBold { param($Text, $ForegroundColor) }
		Write-IntunerTable -Rows @([pscustomobject]@{ Name = 'A'; State = 'installed' }, [pscustomobject]@{ Name = 'B'; State = 'failed' }, [pscustomobject]@{ Name = 'C'; State = 'Not reported' }) -Property @('Name', 'State') -ColorAppState
		foreach ($expected in @(@('installed', 'Green'), @('failed', 'Red'), @('Not reported', 'Yellow'))) {
			if (@($irProbe.Colors | Where-Object { $_.Text.Trim() -eq $expected[0] -and $_.Color -eq $expected[1] }).Count -ne 1) { throw ('App state color missing for {0}.' -f $expected[0]) }
		}
	}
}
catch { $failures.Add(('Device policy and app state core regression: {0}' -f $_.Exception.Message)) }

try {
	& {
		foreach ($name in @('Invoke-IntunerReport', 'Wait-IntunerReport', 'Read-IntunerPlatformSelection', 'Show-DeviceSyncAgeReport')) {
			$definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
			Set-Item -LiteralPath ('Function:\' + $definition.Name) -Value ($definition.Body.GetScriptBlock())
		}
		$irFixedNow = [datetimeoffset]::Parse('2026-12-03T12:00:00Z')
		function Get-Date { $irFixedNow.UtcDateTime }
		$probe = @{ Answers = [collections.generic.queue[string]]::new(); Prompts = [collections.generic.list[string]]::new(); Counts = [collections.generic.list[object]]::new(); Headers = [collections.generic.list[object]]::new(); Platforms = [collections.generic.list[string]]::new(); Exports = [collections.generic.list[object]]::new(); Selects = [collections.generic.list[string]]::new(); Refresh = [collections.generic.list[bool]]::new() }
		$devices = @(
			@{ id = 'old'; deviceName = 'Old'; serialNumber = 'S1'; operatingSystem = 'Windows'; lastSyncDateTime = $irFixedNow.AddDays(-11).ToString('o') },
			@{ id = 'boundary'; deviceName = 'Boundary'; operatingSystem = 'Windows'; lastSyncDateTime = $irFixedNow.AddDays(-10).ToString('o') },
			@{ id = 'recent'; deviceName = 'Recent'; operatingSystem = 'Windows'; lastSyncDateTime = $irFixedNow.AddDays(-9).ToString('o') },
			@{ id = 'unknown'; deviceName = 'Unknown'; operatingSystem = 'Windows'; lastSyncDateTime = 'invalid' },
			@{ id = 'missing'; deviceName = 'Missing'; operatingSystem = 'Windows'; lastSyncDateTime = $null },
			@{ id = 'ios-old'; deviceName = 'iOS old'; serialNumber = 'S2'; operatingSystem = 'iOS'; lastSyncDateTime = $irFixedNow.AddDays(-30).ToString('o') }
		)
		function Test-GraphAccess { param($RequiredScopes) $true }
		function Show-IntunerHeader { param($View) $script:irUiView = $View }
		function Write-IntunerMenuOption { param($Key, $Text) }
		function Write-Host { param($Object, $ForegroundColor) }
		function Write-IntunerBold { param($Text, $ForegroundColor) $probe.Platforms.Add($Text) }
		function Read-IntunerInput {
			param($Prompt, [switch]$SingleKey)
			$probe.Prompts.Add($Prompt)
			if ($Prompt -eq 'Select a platform: ' -and $script:reportSelections.ContainsKey($Prompt)) { return $script:reportSelections[$Prompt] }
			return $probe.Answers.Dequeue()
		}
		function Invoke-WithSpinner { param($Action) & $Action }
		function Get-IntunerReportDevices { param($Platforms, $Select) $probe.Selects.Add($Select); $probe.Refresh.Add([bool]$script:irReportForceDeviceRefresh); $devices }
		function Write-IntunerCountHeader { param($ItemName, [switch]$ShortPercent) $probe.Headers.Add(@{ Name = $ItemName; Short = [bool]$ShortPercent }) }
		function Write-IntunerReportCount {
			param($Label, $Count, $Total, $Color, [switch]$Bold)
			$row = [pscustomobject]@{ Label = $Label; Count = $Count; Total = $Total; Percent = 0 }
			$probe.Counts.Add($row)
			$script:irReportCountRows.Add($row)
		}
		function Invoke-IntunerReportCsvExport { param($Tables, $View) $probe.Exports.Add(@($Tables)) }
		$script:deviceReportScopes = @('DeviceManagementManagedDevices.Read.All')
		foreach ($answer in @('6', '2', 'bad', '10', 'C', 'R', 'ESC')) { $probe.Answers.Enqueue($answer) }
		Invoke-IntunerReport -Action { Show-DeviceSyncAgeReport }
		if ($probe.Answers.Count -ne 0 -or $probe.Selects.Count -ne 2 -or $probe.Selects[0] -ne 'id,deviceName,serialNumber,operatingSystem,lastSyncDateTime' -or $probe.Refresh[0] -or -not $probe.Refresh[1]) { throw 'Threshold report must request device identity and reload with retained selections.' }
		if (@($probe.Prompts | Where-Object { $_ -eq 'Select a view: ' }).Count -ne 1 -or @($probe.Prompts | Where-Object { $_ -like 'Enter sync-age threshold*' }).Count -ne 2) { throw 'Mode and valid threshold must be retained on reload; invalid thresholds must be retried.' }
		if (@($probe.Headers | Where-Object { -not $_.Short }).Count -or $probe.Headers.Count -ne 10) { throw 'Every selected platform must use a short percentage header.' }
		if (($probe.Platforms | Select-Object -First 5) -join ',' -ne 'Windows,iOS,Android,Linux,macOS') { throw 'All-platform reports must label each platform separately.' }
		$firstCounts = @($probe.Counts | Select-Object -First 15)
		if ($firstCounts[0].Count -ne 5 -or $firstCounts[1].Count -ne 1 -or $firstCounts[2].Count -ne 2 -or $firstCounts[4].Count -ne 1) { throw 'Threshold counts must exclude exact-boundary, recent and unknown dates across platforms.' }
		$export = $probe.Exports[0]
		if ($probe.Exports.Count -ne 1 -or $export.Count -ne 3 -or $export[0].Rows.Count -ne 1 -or $export[0].Rows[0].Id -ne 'old' -or $export[1].Rows[0].Id -ne 'ios-old' -or ($export[0].Property -join ',') -ne 'DeviceName,SerialNumber,OperatingSystem,LastSyncDateTime,Id') { throw 'CSV export must include all matching devices and the count summary without unknown or boundary devices.' }
		if (@($probe.Prompts | Where-Object { $_ -like '*C to export CSV*' }).Count -lt 1) { throw 'Threshold view must offer CSV export.' }
		$probe.Counts.Clear(); $probe.Headers.Clear(); $probe.Selects.Clear()
		foreach ($answer in @('1', '1', 'ESC')) { $probe.Answers.Enqueue($answer) }
		Invoke-IntunerReport -Action { Show-DeviceSyncAgeReport }
		if ($probe.Selects[0] -ne 'operatingSystem,lastSyncDateTime' -or -not $probe.Headers[0].Short -or $probe.Counts[1].Label -ne '0-30 days' -or $probe.Counts[1].Count -ne 3 -or $probe.Counts[4].Count -ne 2) { throw 'Default sync-age buckets must remain unchanged.' }
		$probe.Selects.Clear()
		foreach ($answer in @('1', '2', 'ESC')) { $probe.Answers.Enqueue($answer) }
		Invoke-IntunerReport -Action { Show-DeviceSyncAgeReport }
		if ($probe.Selects.Count -ne 0) { throw 'Cancelling threshold input must not fetch devices.' }
	}
}
catch { $failures.Add(('Device sync-age threshold core regression: {0}' -f $_.Exception.Message)) }

if ($LookupAuditPageBenchmark -and $failures.Count -eq 0) {
	$irBenchmarkModule = $null
	try {
		$irBenchmarkModule = Import-Module -Name (Join-Path $irSourcePath 'Intuner.psd1') -Force -PassThru -ErrorAction Stop
		foreach ($row in @(& $irBenchmarkModule.NewBoundScriptBlock($irLookupAuditBenchmark))) {
			Write-Output ('{0} | top={1} | requests={2} pages={3} retries={4} throttles={5} items={6} elapsedMs={7}' -f $row.Endpoint, $row.PageSize, $row.Requests, $row.Pages, $row.Retries, $row.Throttles, $row.Items, $row.ElapsedMs)
			if ($row.Error) {
				Write-Output ('  ERROR: {0}' -f $row.Error)
				$failures.Add(('Lookup/Audit page benchmark failed for {0}, top={1}.' -f $row.Endpoint, $row.PageSize))
			}
		}
	}
	catch { $failures.Add(('Lookup/Audit page benchmark: {0}' -f $_.Exception.Message)) }
	finally { if ($null -ne $irBenchmarkModule) { Remove-Module -ModuleInfo $irBenchmarkModule -Force -ErrorAction SilentlyContinue } }
}

if ($DeviceLookupPageBenchmark -and $failures.Count -eq 0) {
	$irBenchmarkModule = $null
	try {
		$irBenchmarkModule = Import-Module -Name (Join-Path $irSourcePath 'Intuner.psd1') -Force -PassThru -ErrorAction Stop
		foreach ($row in @(& $irBenchmarkModule.NewBoundScriptBlock($irDeviceLookupBenchmark) $BenchmarkDeviceId $BenchmarkAppId $BenchmarkEntraDeviceId $BenchmarkUserId)) {
			Write-Output ('{0} | top={1} | requests={2} pages={3} retries={4} throttles={5} items={6} elapsedMs={7}' -f $row.Endpoint, $row.PageSize, $row.Requests, $row.Pages, $row.Retries, $row.Throttles, $row.Items, $row.ElapsedMs)
			if ($row.Error) {
				Write-Output ('  ERROR: {0}' -f $row.Error)
				$failures.Add(('Device Lookup page benchmark failed for {0}, top={1}.' -f $row.Endpoint, $row.PageSize))
			}
		}
	}
	catch { $failures.Add(('Device Lookup page benchmark: {0}' -f $_.Exception.Message)) }
	finally { if ($null -ne $irBenchmarkModule) { Remove-Module -ModuleInfo $irBenchmarkModule -Force -ErrorAction SilentlyContinue } }
}

if ($SearchPageBenchmark -and $failures.Count -eq 0) {
	$irBenchmarkModule = $null
	try {
		$irBenchmarkModule = Import-Module -Name (Join-Path $irSourcePath 'Intuner.psd1') -Force -PassThru -ErrorAction Stop
		foreach ($row in @(& $irBenchmarkModule.NewBoundScriptBlock($irSearchBenchmark))) {
			Write-Output ('{0} | {1} | top={2} | requests={3} pages={4} retries={5} throttles={6} items={7} elapsedMs={8}' -f $row.Category, $row.Endpoint, $row.PageSize, $row.Requests, $row.Pages, $row.Retries, $row.Throttles, $row.Items, $row.ElapsedMs)
			if ($row.Error) {
				Write-Output ('  ERROR: {0}' -f $row.Error)
				$failures.Add(('Search page benchmark failed for {0}, top={1}.' -f $row.Endpoint, $row.PageSize))
			}
		}
	}
	catch { $failures.Add(('Search page benchmark: {0}' -f $_.Exception.Message)) }
	finally { if ($null -ne $irBenchmarkModule) { Remove-Module -ModuleInfo $irBenchmarkModule -Force -ErrorAction SilentlyContinue } }
}

if (-not $FullTestSuite) {
	if ($failures.Count -gt 0) {
		$failures | ForEach-Object { Write-Output ('FAIL: {0}' -f $_) }
		exit 1
	}
	Write-Output ('INTUNER core checks passed: syntax/help, search matching/highlighting, device selection/staged loading, report controls, metadata, scopes, and latest-five service health ({0} functions).' -f $functions.Count)
	return
}

 $manifestData = Import-PowerShellDataFile -Path (Join-Path $irSourcePath 'Intuner.psd1')
foreach ($metadata in @{
	intunerName = $manifestData.PrivateData.Intuner.Name
	intunerDescription = $manifestData.PrivateData.Intuner.Description
	intunerVersion = $irExpectedVersion
}.GetEnumerator()) {
	if ([string]::IsNullOrWhiteSpace([string]$metadata.Value)) {
		$failures.Add(('Missing non-empty app metadata: {0}' -f $metadata.Key))
	}
}

$headerText = $functionBodies['Write-IntunerScreen']

$mainMenuText = $functionBodies['Start-Intuner']
if ($mainMenuText -match "Write-IntunerMenuOption\s+-Key\s+'E'") {
	$failures.Add('Main Menu must use the E exit hint, not a separate E menu row.')
}
if ($headerText -notmatch 'E to exit' -or $mainMenuText -notmatch "Write-IntunerMenuOption\s+-Key\s+'A'") {
	$failures.Add('Main Menu must offer About and the E-to-exit hint.')
}
$mainMenuMatches = [regex]::Matches($mainMenuText, "Write-IntunerMenuOption\s+-Key\s+'([^']+)'\s+-Text\s+'([^']+)'")
$mainMenuOptions = @($mainMenuMatches | ForEach-Object { '{0}:{1}' -f $_.Groups[1].Value, $_.Groups[2].Value })
$expectedMainMenuOptions = @(
	'1:Global Search', '2:Device Lookup', '3:User Lookup', '4:Reports',
	'5:Audit & Change History', '6:Hygiene Scanner', 'A:About Intuner',
	'P:Whats new in Microsoft Intune Prod', 'D:Whats new in Microsoft Intune Development', 'S:Intune Service Health'
)
if (($mainMenuOptions -join '|') -ne ($expectedMainMenuOptions -join '|')) {
	$failures.Add('Main Menu options must match the requested entries and order.')
}
foreach ($menuFunction in @('Show-IntunerGlobalSearch', 'Show-DeviceLookupMenu', 'Show-UserLookupMenu', 'Show-ReportCategoriesMenu', 'Show-IntunerAuditMenu', 'Show-IntunerHygieneMenu', 'Show-IntuneServiceHealthReport')) {
	if ($mainMenuText -notmatch [regex]::Escape($menuFunction)) {
		$failures.Add(('Main Menu must route to {0}.' -f $menuFunction))
	}
}
if ($mainMenuText -notmatch 'Start-Process.*learn\.microsoft\.com/en-us/intune/whats-new/') {
	$failures.Add('Main Menu P action must open Microsoft Intune news in the default browser.')
}

$categoryMenuText = $functionBodies['Show-ReportCategoriesMenu']
$categoryMatches = [regex]::Matches($categoryMenuText, "Write-IntunerMenuOption -Key '\d+' -Text '([^']+)'")
$categoryNames = @($categoryMatches | ForEach-Object { $_.Groups[1].Value })
$expectedCategories = @('Application Reports', 'Device Reports', 'Policy Reports', 'Script Reports')
if (($categoryNames -join '|') -ne ($expectedCategories -join '|')) {
	$failures.Add('Report categories are missing or out of the required order.')
}
if ($categoryMenuText -notmatch '\$_ -in @\('''', ''ESC''\)') {
	$failures.Add('Report Categories must show its return-navigation hint.')
}

$aboutText = $functionBodies['Show-AboutIntuner']
if ($aboutText -notmatch 'intunerDescriptionLong' -or $aboutText -notmatch 'Property.*Value' -or $aboutText -notmatch 'Sort-Object\s+-Unique') {
	$failures.Add('ABOUT must show column-style metadata and alphabetically sorted scopes.')
}
foreach ($scopeVariable in [regex]::Matches($source, '(?m)^\$script:(?<name>\w+Scopes)\s*=')) {
	$scopeReference = '$script:' + $scopeVariable.Groups['name'].Value
	if (-not $aboutText.Contains($scopeReference)) {
		$failures.Add(('ABOUT is missing scope group {0}.' -f $scopeVariable.Groups['name'].Value))
	}
}
if ($aboutText -notmatch '\$script:userLookupScopes') {
	$failures.Add('ABOUT must list the User Lookup Graph scope.')
}

$globalSearchText = $functionBodies['Show-IntunerGlobalSearch']
$searchCategoriesText = $functionBodies['Get-IntunerSearchCategories']
foreach ($areaName in @('Devices', 'Apps', 'Configuration policies', 'Compliance policies', 'Scripts', 'Remediations')) {
	if ($searchCategoriesText -notmatch ("Name\s*=\s*'{0}'" -f [regex]::Escape($areaName))) {
		$failures.Add(('Global Search is missing the {0} area.' -f $areaName))
	}
}
if ($globalSearchText -notmatch 'Test-GraphAccess' -or
	$globalSearchText -notmatch 'Invoke-WithSpinner' -or
	$globalSearchText -notmatch 'Get-IntunerSearchResults' -or
	$globalSearchText -notmatch '\$selection\.Split' -or
	$globalSearchText -notmatch 'Sort-Object\s+-Unique' -or
	$globalSearchText -notmatch 'IsNullOrWhiteSpace\(\$selection\)' -or
	$globalSearchText -notmatch '\$selection -eq ''ESC''') {
	$failures.Add('Global Search must validate Graph scopes, paginate while fetching, and support selecting multiple areas.')
}

$userLookupText = $functionBodies['Invoke-UserLookup']
if ($userLookupText -notmatch 'Test-GraphAccess' -or
	$userLookupText -notmatch 'Write-IntunerSearchMatch' -or
	$userLookupText -notmatch '-HighlightFalseValue' -or
	$functionBodies['Write-IntunerTable'] -notmatch 'Account enabled' -or
	$userLookupText -notmatch 'singleDigitSelection' -or
	$functionBodies['Write-IntunerSearchMatch'] -notmatch 'RegexOptions\]::IgnoreCase' -or
	$functionBodies['Write-IntunerSearchMatch'] -notmatch 'ForegroundColor Green') {
	$failures.Add('User Lookup must highlight search matches, color disabled accounts, and select single-digit results immediately.')
}
if ($aboutText -notmatch 'Press ENTER or ESC to return to Main Menu') {
	$failures.Add('ABOUT must show its Main Menu navigation options.')
}
if ($aboutText -notmatch "Press ENTER or ESC to return to Main Menu, M to request missing scopes" -or
	$aboutText -notmatch 'Start-IntunerGraphScopeRequest -Scopes \$missingScopes' -or
	$aboutText -notmatch 'missingScopes = @\(\$scopes \| Where-Object' -or
	$aboutText -match 'Connect-MgGraph') {
	$failures.Add('ABOUT must offer an isolated request for only missing Graph scopes.')
}
if (-not $aboutText.Contains("if (`$action -eq 'R')") -or
	$aboutText -notmatch 'Update-IntunerGraphScopes -Scopes \$scopes' -or
	$aboutText -notmatch 'Missing session') {
	$failures.Add('ABOUT must distinguish session scopes and offer an explicit reconnect after approval.')
}

# Mock only the reconnect helper; never load the application or contact Graph.
try {
	& {
		$definition = $functions | Where-Object { $_.Name -eq 'Update-IntunerGraphScopes' }
		Set-Item -LiteralPath ('Function:\' + $definition.Name) -Value ($definition.Body.GetScriptBlock())
		$irTestContext = [pscustomobject]@{ AuthType = 'Delegated'; Scopes = @('User.Read.All'); Account = 'user@contoso.com'; TenantId = 'tenant'; ClientId = 'client'; Environment = 'Global' }
		$irTestState = @{ Mode = 'Success'; Parameters = $null }
		function Get-MgContext { param($ErrorAction) return $irTestContext }
		function Connect-MgGraph {
			param($Scopes, $ContextScope, $ErrorAction, $LoginHint, $ClientId, $TenantId, $Environment)
			$irTestState.Parameters = $PSBoundParameters
			if ($irTestState.Mode -eq 'Failure') { throw 'Mock sign-in failed' }
			if ($irTestState.Mode -eq 'Success') { $irTestContext.Scopes = @($Scopes) }
		}
		function Write-Host { param($Object, $ForegroundColor) }
		if (-not (Update-IntunerGraphScopes -Scopes @('Device.Read.All', 'Device.Read.All'))) { throw 'Reconnect failed.' }
		if (($irTestState.Parameters.Scopes -join ',') -ne 'Device.Read.All,User.Read.All') { throw 'Reconnect must merge and deduplicate existing and requested scopes.' }
		foreach ($name in @('ClientId', 'TenantId', 'Environment')) {
			if ($irTestState.Parameters[$name] -ne $irTestContext.$name) { throw ('Reconnect lost {0}.' -f $name) }
		}
		if ($irTestState.Parameters.LoginHint -ne $irTestContext.Account -or $irTestState.Parameters.ContextScope -ne 'Process') { throw 'Reconnect lost account or Process context.' }
		$irTestState.Mode = 'Incomplete'
		if (Update-IntunerGraphScopes -Scopes @('Group.Read.All')) { throw 'Incomplete session scopes must not report success.' }
		$irTestState.Mode = 'Failure'
		if (Update-IntunerGraphScopes -Scopes @('Group.Read.All')) { throw 'Failed sign-in must not report success.' }
		$irTestContext.AuthType = 'AppOnly'
		$irTestState.Parameters = $null
		if (Update-IntunerGraphScopes -Scopes @('Group.Read.All')) { throw 'App-only reconnect must not report success.' }
		if ($null -ne $irTestState.Parameters) { throw 'App-only reconnect must not initiate sign-in.' }
	}
}
catch {
	$failures.Add(('Graph scope reconnect regression: {0}' -f $_.Exception.Message))
}
$scopeRequestText = $functionBodies['Start-IntunerGraphScopeRequest']
if ($scopeRequestText -notmatch 'Start-Process' -or
	$scopeRequestText -notmatch 'Connect-MgGraph @connectParameters' -or
	$scopeRequestText -notmatch 'LoginHint' -or
	$scopeRequestText -notmatch 'ContextScope = ''Process''' -or
	$scopeRequestText -notmatch 'If Microsoft displayed "Request sent", your admin approval request was submitted successfully' -or
	$scopeRequestText -notmatch 'submission cannot be verified' -or
	$scopeRequestText -match 'Scope request failed:') {
	$failures.Add('Scope requests must run in a separate process using the current account context.')
}
$readme = Get-Content -LiteralPath (Join-Path $irProjectPath 'README.md') -Raw
$scopeSection = [regex]::Match($readme, '(?ms)^## GRAPH SCOPES\s*\r?\n(?<body>.*?)(?=^#{1,2}\s|\z)')
if (-not $scopeSection.Success) {
	$failures.Add('README must include a Graph scopes section.')
}
$documentedScopes = @([regex]::Matches($scopeSection.Groups['body'].Value, '(?m)^-\s+`(?<scope>[A-Za-z][A-Za-z0-9.]*\.All)`\s*$') | ForEach-Object { $_.Groups['scope'].Value })
$requiredScopes = @(
foreach ($scopeGroup in [regex]::Matches($source, '(?m)^\$script:\w+Scopes\s*=\s*@\((?<values>[^)]*)\)')) {
	foreach ($scopeMatch in [regex]::Matches($scopeGroup.Groups['values'].Value, "'(?<scope>[A-Za-z][A-Za-z0-9.]*\.All)'")) {
		$scopeMatch.Groups['scope'].Value
	}
}
)
$requiredScopes = @($requiredScopes | Sort-Object -Unique)
if (($documentedScopes -join '|') -ne ($requiredScopes -join '|')) {
	$failures.Add('README Graph scope list must contain the configured scopes once, in alphabetical order.')
}
if ($headerText -match 'intunerVersion|\(v\{0\}\)') {
	$failures.Add('The shared header must not display the app version.')
}
if ($headerText -match '\$script:intunerDescription') {
	$failures.Add('The shared header must not display the app description.')
}
$clearIndex = $mainMenuText.IndexOf('Clear-Host')
$connectIndex = $mainMenuText.IndexOf('Connect-IntunerGraph')
if ($clearIndex -lt 0 -or $connectIndex -lt 0 -or $clearIndex -gt $connectIndex) {
	$failures.Add('Start-Intuner must clear the screen before checking Graph connection.')
}
if ($source -notmatch 'DeviceManagementManagedDevices\.PrivilegedOperations\.All' -or $aboutText -notmatch '\$script:deviceSyncScopes') {
	$failures.Add('ABOUT must list the permission required for managed-device sync.')
}

$connectText = $functionBodies['Connect-IntunerGraph']
$connectPromptPattern = "Connect to Microsoft Graph now\? \(Y/n\)"
if ($connectText -notmatch $connectPromptPattern -or $connectText -notmatch 'IsNullOrWhiteSpace\(\$connect\)\) \{ \$connect = ''Y'' \}') {
	$failures.Add('The Graph connect prompt must default to Y on ENTER and display N as the lowercase alternative.')
}
$connectHeaderIndex = $connectText.IndexOf("Show-IntunerHeader -View 'Connect to Microsoft Graph'")
$connectPromptIndex = $connectText.IndexOf("Read-IntunerInput -Prompt 'Connect to Microsoft Graph now?")
if ($connectHeaderIndex -lt 0 -or $connectPromptIndex -lt 0 -or $connectHeaderIndex -gt $connectPromptIndex) {
	$failures.Add('The Graph connect question must be shown below the app header.')
}

$policyReportText = $functionBodies['Show-CompliancePoliciesReport']
if ($policyReportText -notmatch "Policy = 'Overall managed devices'" -or $policyReportText -notmatch 'Write-IntunerTable -Rows @\(\$displayRows\)') {
	$failures.Add('Compliance Policies must include its platform device baseline in the report table.')
}

$countHeaderText = $functionBodies['Write-IntunerCountHeader']
$tableText = $functionBodies['Write-IntunerTable']
if ($countHeaderText -notmatch 'Write-IntunerBold.*ForegroundColor Cyan' -or $countHeaderText -notmatch 'Write-Host \(''-'' \* \$width\) -ForegroundColor Cyan') {
	$failures.Add('Count-table headers must be bold cyan and followed by a cyan separator.')
}
if ($tableText -notmatch 'Write-IntunerBold -Text \$tableLines\[0\] -ForegroundColor Cyan' -or $tableText -notmatch '\$tableLines\[1\] -ForegroundColor Cyan') {
	$failures.Add('Detailed table headers and separators must be cyan, with bold headers.')
}
foreach ($functionName in @('Show-DeviceComplianceReport', 'Show-OsVersionsReport', 'Show-HardwareModelsReport', 'Show-DeviceSyncAgeReport', 'Show-DeviceLifecycleReport', 'Show-DuplicatedDevicesReport', 'Show-WindowsBatteryReport', 'Show-WindowsPrimaryUserReport')) {
	$reportText = $functionBodies[$functionName]
	if ($reportText -notmatch 'Write-IntunerCountHeader') {
		$failures.Add(('{0} must use the shared responsive count-table header.' -f $functionName))
	}
}

$irVersionPattern = '(?im)^## VERSION\r?\n{0}\r?$' -f [regex]::Escape($irExpectedVersion)
if ($readme -notmatch $irVersionPattern) {
	$failures.Add('README version metadata must match the displayed application version.')
}

$documentedFeatures = @(
	'Global Search', 'Device Lookup', 'User Lookup', 'Reports', 'Audit & Change History', 'Hygiene Scanner'
)
foreach ($featureName in $documentedFeatures) {
	if ($readme -notmatch ('(?m)^-\s+' + [regex]::Escape($featureName) + '\s*\r?$')) {
		$failures.Add(('README feature list is missing {0}.' -f $featureName))
	}
}

if ($functionBodies['Read-IntunerInput'] -notmatch 'Write-IntunerPrompt') {
	$failures.Add('Input prompts must use the shared navigation-key formatter.')
}
$exitText = $functionBodies['Exit-Intuner']
if ($exitText -notmatch 'Disconnect Microsoft Graph before exiting\? \(y/N\)' -or $exitText -notmatch '-SingleKey') {
	$failures.Add('The exit prompt must show N as the uppercase default and accept a single key.')
}
$platformSelectionText = $functionBodies['Read-IntunerPlatformSelection']
if ($platformSelectionText -notmatch 'allowMultiple' -or -not $platformSelectionText.Contains("'6' -in") -or -not $platformSelectionText.Contains('-SingleKey') -or $platformSelectionText -notmatch 'M for multiple' -or $functionBodies['Show-OsVersionsReport'] -notmatch '-AllowMultiple') {
	$failures.Add('OS Versions must allow one, comma-separated, or all-platform selections.')
}
$osLabelText = $functionBodies['Get-OsVersionLabel']
if ($osLabelText -notmatch '26200\s+\{\s*''25H2''\s*\}') {
	$failures.Add('Windows build 26200 must map to Windows 11 25H2.')
}
$deviceDetailsText = $functionBodies['Write-IntunerDeviceDetails']
if ($deviceDetailsText -notmatch 'Get-OsVersionLabel' -or $deviceDetailsText -notmatch 'Write-IntunerDeviceProperty' -or $functionBodies['Write-IntunerDeviceProperty'] -notmatch 'ForegroundColor \$color') {
	$failures.Add('Device details must use friendly OS labels and color unavailable values without coloring property labels.')
}
if ($deviceDetailsText -match "Write-Host\r?\n\s*Write-IntunerBold -Text \('Device:") {
	$failures.Add('Device Lookup must not add an extra blank line before the device heading.')
}
$spinnerText = $functionBodies['Invoke-WithSpinner']
if ($spinnerText -notmatch '\.\.\. fetching data \.\.\.' -or $spinnerText -notmatch 'ConsoleColor\.Magenta') {
	$failures.Add('Graph fetch activity must use the shared magenta spinner.')
}

$reportFunctions = @($functions | Where-Object { $_.Name -match '^Show-.*Report$' })
foreach ($reportFunction in $reportFunctions) {
	$reportText = $functionBodies[$reportFunction.Name]
	if ($reportFunction.Name -ne 'Show-IntuneServiceHealthReport' -and $reportText -notmatch 'Show-IntunerHeader\s+-View\s+.*Reports ->') {
		$failures.Add(('{0} must show the Reports/category/report/platform view path.' -f $reportFunction.Name))
	}
	$accessIndex = $reportText.IndexOf('Test-GraphAccess')
	$spinnerIndex = $reportText.IndexOf('Invoke-WithSpinner')
	if ($accessIndex -lt 0 -or $spinnerIndex -lt 0 -or $accessIndex -gt $spinnerIndex) {
		$failures.Add(('{0} must check Graph access before fetching with the shared spinner.' -f $reportFunction.Name))
	}
	if ($reportText -notmatch 'Wait-IntunerReport') {
		$failures.Add(('{0} must offer the shared reload/return navigation.' -f $reportFunction.Name))
	}
	if ($reportFunction.Name -notin @('Show-IntuneServiceHealthReport', 'Show-IntunerAppUpdateReport') -and $reportText -notmatch '(?i)managed devices|overall .*devices|total devices|total windows devices|windows total') {
		$failures.Add(('{0} must display an overall device baseline.' -f $reportFunction.Name))
	}
	if ($reportText -notmatch 'Write-IntunerCountHeader|Write-IntunerReportCount|Write-IntunerTable|% of platform|% of Windows|Write-Host.*-f') {
		$failures.Add(('{0} must use column-based report output.' -f $reportFunction.Name))
	}
}

foreach ($functionName in @('Invoke-DeviceLookup', 'Invoke-ManagedDeviceSync')) {
	$functionText = $functionBodies[$functionName]
	if ($functionText -notmatch 'Test-GraphAccess' -or $functionText -notmatch 'Invoke-WithSpinner') {
		$failures.Add(('{0} must check Graph access and use the shared spinner.' -f $functionName))
	}
}

if ($failures.Count -gt 0) {
	$failures | ForEach-Object { Write-Output ('FAIL: {0}' -f $_) }
	exit 1
}

Write-Output ('INTUNER development checks passed: {0} functions and {1} report views.' -f $functions.Count, $reportFunctions.Count)
