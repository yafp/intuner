try {
    $wrappedLines = @(0..5 | ForEach-Object { "line$_" })
    $itemIds = @('table:0:record:1', 'table:0:record:1', 'line:1', 'table:2:record:2', 'table:2:record:2', 'table:2:record:2')
    $anchors = @(0..5 | ForEach-Object { [pscustomobject]@{ Block = [math]::Floor($_ / 2); Offset = $_ % 2 } })
    $pageLayout = Get-IntunerScreenPageLayout -WrappedLines $wrappedLines -ItemIds $itemIds -PageSize 3 -Anchors $anchors
    if ($pageLayout.Pages.Count -ne 2 -or $pageLayout.RecordCount -ne 2 -or
        ($pageLayout.Pages[0].ItemNumbers -join ',') -ne '1' -or
        ($pageLayout.Pages[1].ItemNumbers -join ',') -ne '2') {
        throw 'Screen pagination must keep short records together and split long records into sequential pages.'
    }
    $oldAnchor = [pscustomobject]@{ Block = 2; Offset = 1 }
    $anchoredPage = Get-IntunerScreenPageLayout -WrappedLines $wrappedLines -ItemIds $itemIds -PageSize 3 -Anchors $anchors -OldAnchor $oldAnchor -PageIndex 0
    if ($anchoredPage.PageIndex -ne 1 -or $anchoredPage.StartLine -ne 3 -or $anchoredPage.Anchor -ne 'table:2:record:2') {
        throw 'Screen pagination must retain the selected source location after the content is reflowed.'
    }
}
catch { $failures.Add(('Screen pagination core regression: {0}' -f $_.Exception.Message)) }

try {
    $irNumbered = @(Get-IntunerNumberedActions -Actions @(
        [pscustomobject]@{ Key = '1'; Text = 'Existing' }
        [pscustomobject]@{ Key = 'L'; Text = 'Timeline' }
        [pscustomobject]@{ Key = '4'; Text = 'Existing four' }
        [pscustomobject]@{ Key = 'R'; Text = 'Reload' }
        [pscustomobject]@{ Key = 'C'; Text = 'export CSV' }
        [pscustomobject]@{ Key = 'S'; Text = 'new search' }
        [pscustomobject]@{ Key = 'S'; Text = 'Sync' }
        [pscustomobject]@{ Key = 'C'; Text = 'Compliance policies' }
    ))
    if (($irNumbered.Key -join ',') -ne '1,2,4,R,C,S,3,5' -or
        (Resolve-IntunerActionKey -Key '2' -Actions $irNumbered) -ne 'L' -or
        (Resolve-IntunerActionKey -Key '4' -Actions $irNumbered) -ne '4' -or
        $null -ne (Resolve-IntunerActionKey -Key 'L' -Actions $irNumbered) -or
        (Resolve-IntunerActionKey -Key 'R' -Actions $irNumbered) -ne 'R' -or
        (Resolve-IntunerActionKey -Key 'C' -Actions $irNumbered) -ne 'C' -or
        (Resolve-IntunerActionKey -Key 'S' -Actions $irNumbered) -ne 'S' -or
        (Resolve-IntunerActionKey -Key '3' -Actions $irNumbered) -ne 'S' -or
        @($irNumbered | Where-Object { $_.Group -eq 'Shared' }).Count -ne 3 -or
        (Resolve-IntunerActionKey -Key 'Z' -Actions $irNumbered) -ne 'Z') {
        throw 'Shared character shortcuts and view-specific numeric shortcuts must preserve handlers and reject replaced view-specific letters.'
    }
    $irViewAction = @(Get-IntunerNumberedActions -Actions @([pscustomobject]@{ Key = 'S'; Text = 'Sync' }))
    if ($irViewAction[0].Key -ne '1' -or $null -ne (Resolve-IntunerActionKey -Key 'S' -Actions $irViewAction)) {
        throw 'A view-specific action that happens to use a shared character must still receive a number.'
    }
}
catch { $failures.Add(('Sidebar shortcut core regression: {0}' -f $_.Exception.Message)) }

try {
    $tokens = $null; $parseErrors = $null
    $launcherAst = [System.Management.Automation.Language.Parser]::ParseFile($appPath, [ref]$tokens, [ref]$parseErrors)
    $animationAst = $launcherAst.Find({
        param($node)
        $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
            $node.Left.Extent.Text -eq '$animation'
    }, $true)
    $animation = $animationAst.Right.Expression.ScriptBlock.GetScriptBlock()
    $cancellation = [System.Threading.CancellationTokenSource]::new()
    $worker = [PowerShell]::Create()
    $originalOutput = [Console]::Out
    $output = [System.IO.StringWriter]::new()
    $pending = $null
    try {
        [Console]::SetOut($output)
        [void]$worker.AddScript($animation.ToString()).AddArgument($cancellation.Token)
        $pending = $worker.BeginInvoke()
        Start-Sleep -Milliseconds 1000
        $cancellation.Cancel()
        if (-not $pending.AsyncWaitHandle.WaitOne(5000)) { throw 'Startup animation did not stop after cancellation.' }
        [void]$worker.EndInvoke($pending)
        if ([regex]::Matches($output.ToString(), "`r").Count -lt 2 -or $worker.Streams.Error.Count -ne 0) {
            throw 'Startup animation must render repeatedly without errors.'
        }
    }
    finally {
        $cancellation.Cancel()
        if ($null -ne $pending -and -not $pending.IsCompleted) { $worker.Stop() }
        [Console]::SetOut($originalOutput)
        $worker.Dispose(); $cancellation.Dispose(); $output.Dispose()
    }
}
catch { $failures.Add(('Startup animation core regression: {0}' -f $_.Exception.Message)) }

try {
    $moduleInfo = Import-Module -Name (Join-Path $irSourcePath 'Intuner.psd1') -Force -PassThru -ErrorAction Stop
    if ($moduleInfo.ExportedCommands.Count -ne 1 -or -not $moduleInfo.ExportedCommands.ContainsKey('Start-Intuner')) {
        throw 'The root module must export only Start-Intuner.'
    }
    & $moduleInfo {
        if (-not (Get-Command Get-GraphCollection -ErrorAction SilentlyContinue) -or
            -not (Get-Command Get-IntunerGraphEndpoint -ErrorAction SilentlyContinue) -or
            -not (Get-Command Test-GraphAccess -ErrorAction SilentlyContinue) -or
            -not (Get-Command Connect-IntunerGraph -ErrorAction SilentlyContinue)) {
            throw 'Core startup must load the shared Graph request and authentication layers.'
        }
        if ((Get-Command Show-DeviceLookupMenu -ErrorAction SilentlyContinue) -or
            (Get-Command Show-ReportCategoriesMenu -ErrorAction SilentlyContinue) -or
            (Get-Command Show-IntunerAuditMenu -ErrorAction SilentlyContinue)) {
            throw 'Feature modules must remain unloaded until requested.'
        }
        Import-IntunerFeatureModules -Group Audit
        if (-not (Get-Command Show-IntunerAuditMenu -ErrorAction SilentlyContinue) -or
            (Get-Command Show-DeviceLookupMenu -ErrorAction SilentlyContinue)) {
            throw 'Loading one feature group must not load other feature modules.'
        }
        Import-IntunerFeatureModules -Group Reports
        if (-not (Get-Command Write-IntunerTable -ErrorAction SilentlyContinue) -or
            (Get-Command Show-DeviceLookupMenu -ErrorAction SilentlyContinue) -or
            (Get-Command Show-IntunerGlobalSearch -ErrorAction SilentlyContinue) -or
            (Get-Command Show-DeviceComplianceReport -ErrorAction SilentlyContinue) -or
            (Get-Command Show-AppReportsMenu -ErrorAction SilentlyContinue)) {
            throw 'Settings and About must load shared report helpers without activating Graph feature or report-view modules.'
        }
        Import-IntunerFeatureModules -Group ReportViews
        if (-not (Get-Command Show-DeviceComplianceReport -ErrorAction SilentlyContinue) -or
            -not (Get-Command Show-AppReportsMenu -ErrorAction SilentlyContinue) -or
            (Get-Command Get-IntunerServiceHealthColor -ErrorAction SilentlyContinue)) {
            throw 'Report Views must load device and workload reports without loading service-health views.'
        }
        Import-IntunerFeatureModules -Group ServiceHealth
        if (-not (Get-Command Get-IntunerServiceHealthColor -ErrorAction SilentlyContinue) -or
            -not (Get-Command Show-IntuneServiceHealthReport -ErrorAction SilentlyContinue)) {
            throw 'The ServiceHealth group must load its report and status helper.'
        }
    }
    $irLauncherHelp = Get-Help $appPath -Full
    if ($irLauncherHelp.Synopsis -ne 'Starts the interactive Intuner application.' -or @($irLauncherHelp.Examples.Example).Count -lt 2) {
        throw 'The launcher must expose its comment-based help and examples without starting Intuner.'
    }
    $irExpectedMetadata = Import-PowerShellDataFile -Path (Join-Path $irSourcePath 'Intuner.psd1')
    if ('Microsoft.Graph.Authentication' -in @($irExpectedMetadata.RequiredModules)) {
        throw 'The module manifest must not load Microsoft.Graph.Authentication during startup.'
    }
    $irDependencyDefinition = $functions | Where-Object { $_.Name -eq 'Test-IntunerGraphAuthenticationDependency' }
    if ($null -eq $irDependencyDefinition) {
        throw 'The launcher must check for the Microsoft Graph Authentication dependency.'
    }
    & {
        $irDependencyTest = @{ Available = $false; Messages = [System.Collections.Generic.List[string]]::new() }
        Set-Item -LiteralPath ('Function:\' + $irDependencyDefinition.Name) -Value ($irDependencyDefinition.Body.GetScriptBlock())
        function Get-Module {
            param([switch]$ListAvailable, [string]$Name)
            if ($ListAvailable -and $Name -eq 'Microsoft.Graph.Authentication' -and $irDependencyTest.Available) {
                return [pscustomobject]@{ Name = $Name }
            }
        }
        function Write-Host { param($Object, $ForegroundColor) $irDependencyTest.Messages.Add([string]$Object) }
        if (Test-IntunerGraphAuthenticationDependency) { throw 'A missing Graph dependency must fail its check.' }
        if (-not ($irDependencyTest.Messages -contains 'Microsoft.Graph.Authentication is not installed; Graph-backed features are unavailable.') -or
            -not ($irDependencyTest.Messages -contains 'Install-Module -Name Microsoft.Graph.Authentication -Scope CurrentUser -Repository PSGallery')) {
            throw 'A missing Graph dependency must display installation guidance.'
        }
        $irDependencyTest.Available = $true
        $irDependencyTest.Messages.Clear()
        if (-not (Test-IntunerGraphAuthenticationDependency) -or $irDependencyTest.Messages.Count -ne 0) {
            throw 'An installed Graph dependency must pass without displaying a warning.'
        }
    }
    $irTerminalGuiInitializer = $functionBodies['Initialize-IntunerTerminalGui'] + $functionBodies['Get-IntunerTerminalGuiBridge26']
    if ($irTerminalGuiInitializer -notmatch 'TerminalGui\.Dependencies\.psd1' -or
        $irTerminalGuiInitializer -notmatch '\.restored' -or
        $irTerminalGuiInitializer -notmatch 'AssemblySha256' -or
        $irTerminalGuiInitializer -notmatch 'NativeSha256' -or
        $irTerminalGuiInitializer -notmatch 'Get-IntunerTerminalGuiBridge26') {
        throw 'Startup must validate pinned Terminal.Gui managed/native assets and load the bridge in its isolated context.'
    }
    $irTerminalGuiDependencyManifest = Import-PowerShellDataFile -Path (Join-Path $irSourcePath 'TerminalGui.Dependencies.psd1')
    $irTerminalGuiDependencyDocumentation = [regex]::Match(
        (Get-Content -LiteralPath (Join-Path $irProjectPath 'README.md') -Raw),
        '(?ms)^#### TERMINAL\.GUI DEPENDENCIES\r?\n(?<body>.*?)(?=^#{1,4} |\z)'
    ).Groups['body'].Value
    foreach ($irPackage in $irTerminalGuiDependencyManifest.Packages) {
        if ([string]::IsNullOrWhiteSpace($irPackage.Assembly)) { throw ('Missing runtime assembly for {0}.' -f $irPackage.Id) }
        if ($irPackage.AssemblySha256 -notmatch '^[A-Fa-f0-9]{64}$') { throw ('Missing asset hash for {0}.' -f $irPackage.Id) }
    }
    if ($irTerminalGuiDependencyDocumentation -notmatch 'Terminal\.Gui` 2\.6\.0' -or
        $irTerminalGuiDependencyDocumentation -notmatch 'isolated assembly load context' -or
        $irTerminalGuiDependencyDocumentation -notmatch 'architecture-specific native asset hashes') {
        throw 'README must document the v2.6 dependency model and runtime integrity checks.'
    }
    $irHelpProbe = [scriptblock]::Create(@'
foreach ($name in @('Start-Intuner', 'Get-IntunerAppUpdateMappings', 'Compare-IntunerAppVersion')) {
	$help = Get-Help $name -Full
	if ([string]::IsNullOrWhiteSpace([string]$help.Synopsis) -or -not $help.Description -or @($help.Examples.Example).Count -lt 2 -or -not $help.Examples.Example[0].Remarks.Text) {
		throw ('The imported command {0} must expose descriptive help and explained examples.' -f $name)
	}
}
'@)
    & $moduleInfo.NewBoundScriptBlock($irHelpProbe)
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
Export-IntunerReportCsv -Tables $tables -View 'Reports -> Devices' -ExportDirectory $directory -WarningAction Stop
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
$script:irNotificationCalls = [System.Collections.Generic.List[string]]::new()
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
function Show-IntunerDesktopNotification {
	param($Section, $Message)
	$script:irNotificationCalls.Add(('{0}:{1}' -f $Section, $Message))
	return $true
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
if ($script:irNotificationCalls.Count -ne 1 -or $script:irNotificationCalls[0] -ne 'CsvExport:test.csv') { throw 'Successful CSV exports must notify with the exported file path; failed exports must not notify.' }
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
    $irScopeSection = [regex]::Match($irDocumentation, '(?m)^##### GRAPH SCOPES\r?\n(?<body>(?:- `[^\r\n]+`\r?\n)+)').Groups['body'].Value.Trim()
    $irExpectedScopeSection = ($irDocumentedScopes | ForEach-Object { '- `{0}`' -f $_ }) -join "`n"
    if (($irScopeSection -replace '\r\n', "`n") -ne $irExpectedScopeSection) { throw 'README scopes must be minimal, sorted, unique and match the implemented scope groups.' }
    $irMainMenu = $functions | Where-Object Name -eq 'Start-Intuner' | Select-Object -First 1
    $irMenuCommands = $irMainMenu.Body.FindAll({ param($irNode) $irNode -is [System.Management.Automation.Language.CommandAst] -and $irNode.GetCommandName() -eq 'Write-IntunerMenuOption' }, $true)
    $irFeatureNames = @(foreach ($irCommand in $irMenuCommands) {
        for ($irIndex = 0; $irIndex -lt ($irCommand.CommandElements.Count - 1); $irIndex++) {
            $irElement = $irCommand.CommandElements[$irIndex]
            if ($irElement -is [System.Management.Automation.Language.CommandParameterAst] -and $irElement.ParameterName -eq 'Text') {
                $irMenuText = $irCommand.CommandElements[$irIndex + 1].SafeGetValue()
                if ($irMenuText -notin @('About', 'Exit')) { $irMenuText }
            }
        }
    })
    $irFeatureSection = [regex]::Match($irDocumentation, '(?ms)^## FEATURES\r?\n(?<body>.*?)(?=^## |\z)').Groups['body'].Value.Trim()
    $irDocumentedFeatures = @([regex]::Matches($irFeatureSection, '(?m)^- \*\*([^*\r\n]+)\*\*') | ForEach-Object { $_.Groups[1].Value })
    if ((@($irDocumentedFeatures | Sort-Object) -join '|') -ne (@($irFeatureNames | Sort-Object) -join '|')) { throw 'README features must match the user-triggered Main Menu actions, excluding About and Exit.' }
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
            Write-IntunerMenuOption -Key '2' -Text 'Devices'
            Write-IntunerPrompt -Prompt 'Select an option: '
            if ($irDraws.Count -ne 0) { throw 'View construction must buffer output without drawing incomplete frames.' }
            if ($script:irUiLines.Count -ne 2 -or $script:irUiActions.Count -ne 0 -or $script:irUiPromptSegments.Count -eq 0) { throw 'Deferred drawing must preserve content without registering menu options or footer navigation as Sidebar actions.' }
            Write-IntunerScreen
            if ($irDraws.Count -ne 1) { throw 'A completed menu must require only one draw.' }
            $irSpinnerBody = $functionBodies['Invoke-WithSpinner']
            $irActivityDrawIndex = $irSpinnerBody.IndexOf('if ($script:irUiActive) { Write-IntunerScreen }')
            if ($irActivityDrawIndex -lt 0 -or $irActivityDrawIndex -gt $irSpinnerBody.IndexOf('$spinner = [IntunerSpinnerLoadingMagentaV2]::new')) { throw 'Buffered content must be drawn before the activity indicator starts.' }
            if ($functionBodies['Exit-Intuner'] -notmatch "Press ENTER or ESC to exit" -or $functionBodies['Exit-Intuner'] -notmatch 'Write-IntunerScreen') { throw 'Exit must display buffered disconnect messages before returning in either renderer.' }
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
            foreach ($irMenuView in @('Global Search', 'Settings Catalog', 'Devices', 'Users', 'Reports -> Report Categories', 'Reports -> Devices', 'Audit Log', 'Reports -> Hygiene Scanner')) {
                [void]$irCapture.GetStringBuilder().Clear()
                Show-IntunerHeader -View $irMenuView
                Write-IntunerMenuOption -Key '1' -Text 'Menu item'
                Write-IntunerScreen
                $irSubmenuFrame = $irCapture.ToString()
                if ([regex]::Matches($irSubmenuFrame, 'Menu item').Count -ne 1 -or $irSubmenuFrame -match 'Use Sidebar actions' -or $script:irUiActions.Count -ne 0) { throw ('Menu options must appear only in content: {0}.' -f $irMenuView) }
                if ($irLayout.HasSidebar -and ($irSubmenuFrame -notmatch 'ACTIONS' -or $irSubmenuFrame -notmatch '\[1;95m\[ESC\]' -or $irSubmenuFrame -notmatch 'Return')) { throw ('Non-main menu views must show their universal Return action: {0}.' -f $irMenuView) }
                if ($irLayout.HasSidebar -and -not $irSubmenuFrame.Contains(("{0}[6;{1}H{0}[0;90m|" -f $irEscape, (2 + $irLayout.ContentWidth)))) { throw 'Menu Sidebar cleanup must preserve the shared frame.' }
                [void]$irCapture.GetStringBuilder().Clear()
                Write-IntunerPrompt -Prompt 'Press R to reload, or ENTER to return: '
                Write-IntunerScreen
                $irActionFrame = $irCapture.ToString()
                if (($script:irUiActions.Key -join ',') -ne 'R') { throw 'Prompt navigation must not be registered as a view-specific action.' }
                if ($irActionFrame -notmatch '\[1;95m\[ESC\]' -or $irActionFrame -notmatch 'Return' -or $irActionFrame -notmatch '\[1;95m\[R\]' -or $irActionFrame -notmatch 'Reload') { throw 'Every non-main view must show universal Return and shared reload actions when available.' }
                if ($irActionFrame -notmatch '\[1;95mESC') { throw 'Footer ESC must be bold magenta.' }
            }
            foreach ($irPlainPrompt in @('Enter hostname or part of hostname: ', 'Enter part of a user name, login, UPN, or email: ', 'Select a category: ')) {
                Write-IntunerPrompt -Prompt $irPlainPrompt
                if (@($script:irUiPromptSegments | Where-Object { $_.Color -ne 'White' -or $_.Bold }).Count) { throw 'Ordinary prompt words such as Enter and a must stay white.' }
            }
            foreach ($irCase in @(
                @{ Prompt = 'Press S for a new search, R to reload, or ENTER to return: '; Keys = @('S', 'R'); Expected = 'Press ENTER to return: ' }
                @{ Prompt = 'Press L to list unlinked, R to reload, or ENTER to return, C to export CSV: '; Keys = @('1', 'R', 'C'); Expected = 'Press ENTER to return: ' }
                @{ Prompt = 'Press ENTER to return to Main Menu, M to request missing scopes, R to reconnect after approval: '; Keys = @('1', '2'); Expected = 'Press ENTER to return to Main Menu: ' }
                @{ Prompt = 'Press C to export CSV, or ENTER to return: '; Keys = @('C'); Expected = 'Press ENTER to return: ' }
                @{ Prompt = 'Press R to reload: '; Keys = @('R'); Expected = '' }
                @{ Prompt = 'Press L to list devices without user, R to reload: '; Keys = @('1', 'R'); Expected = '' }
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
                Write-IntunerPrompt -Prompt 'Press ENTER for another device: '
                $irTestWidth = 64
                [void]$irCapture.GetStringBuilder().Clear()
                Write-IntunerScreen
                $irMinimalFrame = $irCapture.ToString()
                foreach ($irKey in @('1', '2', '3', '4', '5')) {
                    if (-not $irMinimalFrame.Contains(("[1;95m[{0}]" -f $irKey))) { throw 'Minimal layout must expose all device actions.' }
                }
                if ($irMinimalFrame -match 'ACTIONS') { throw 'Minimal layout must not draw a Sidebar.' }
                $irTestWidth = 110
                [void]$irCapture.GetStringBuilder().Clear()
                Write-IntunerScreen
                $irResizedFrame = $irCapture.ToString()
                if ($irResizedFrame -notmatch 'ACTIONS' -or [regex]::Matches($irResizedFrame, 'Compliance policies').Count -ne 1) { throw 'Resizing must restore the Sidebar without duplicating its actions.' }
                Show-IntunerHeader -View 'Reports -> Example'
                Write-IntunerPrompt -Prompt 'Press R to reload, or ENTER to return, C to export CSV: '
                foreach ($irTestWidth in @(110, 64)) {
                    [void]$irCapture.GetStringBuilder().Clear()
                    Write-IntunerScreen
                    $irReportFrame = $irCapture.ToString()
                    $irReloadCount = [regex]::Matches($irReportFrame, 'Reload').Count
                    $irCsvCount = [regex]::Matches($irReportFrame, 'CSV').Count
                    $irHasEnter = $irReportFrame -match '\[1;95mENTER'
                    $irHasEsc = $irReportFrame -match '\[1;95mESC'
                    if ($irReloadCount -ne 1 -or $irCsvCount -ne 1 -or -not $irHasEnter -or -not $irHasEsc) { throw 'Report actions must be displayed once while return keys remain visible after resizing.' }
                }
                $irTestWidth = 110
                Show-IntunerHeader -View 'Reports -> Paginated example'
                Write-IntunerPrompt -Prompt 'Press S for a new search, R to reload, or ENTER to return, C to export CSV, L to show details: '
                for ($irIndex = 0; $irIndex -lt ($irLayout.BodyHeight + 2); $irIndex++) { Write-Host "Result $irIndex" }
                [void]$irCapture.GetStringBuilder().Clear()
                Write-IntunerScreen
                $irPaginatedFrame = [regex]::Replace($irCapture.ToString(), '\x1b\[[0-9;?]*[A-Za-z]', '')
                $irActionKeyMatches = [regex]::Matches($irCapture.ToString(), '\x1b\[(\d+);\d+H\x1b\[1;95m\[(ESC|R|C|S|PgUp|PgDn|1)\]')
                $irActionRows = @($irActionKeyMatches | ForEach-Object { [int]$_.Groups[1].Value })
                if ($irPaginatedFrame.IndexOf('[ESC]') -ge $irPaginatedFrame.IndexOf('[R]') -or
                    $irPaginatedFrame.IndexOf('[R]') -ge $irPaginatedFrame.IndexOf('[C]') -or
                    $irPaginatedFrame.IndexOf('[C]') -ge $irPaginatedFrame.IndexOf('[S]') -or
                    $irPaginatedFrame.IndexOf('[S]') -ge $irPaginatedFrame.IndexOf('[PgUp]') -or
                    $irPaginatedFrame.IndexOf('[PgUp]') -ge $irPaginatedFrame.IndexOf('[PgDn]') -or
                    $irPaginatedFrame.IndexOf('[PgDn]') -ge $irPaginatedFrame.IndexOf('[1]') -or
                    $irActionRows.Count -lt 7 -or
                    ($irActionRows[1] - $irActionRows[0]) -ne 2 -or
                    ($irActionRows[6] - $irActionRows[5]) -ne 2) {
                    throw 'Sidebar actions must be grouped as ESC, shared R/C/S, page navigation, and numbered view actions with blank separators.'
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
            Show-IntunerHeader -View 'Reports -> Devices -> OS Versions -> Windows'
            Write-IntunerPrompt -Prompt 'Press R to reload, or ENTER to return to Device Reports: '
            if ($script:irUiPromptSegments.Count -eq 0 -or $script:irUiCapturingPrompt -or ($script:irUiActions.Key -join ',') -ne 'R') { throw 'OS Versions must retain its prompt and Reload action for responsive rendering.' }
            [void]$irCapture.GetStringBuilder().Clear()
            Show-IntunerHeader -View 'Intune Service Health'
            Write-IntunerPrompt -Prompt 'Press R to reload, or ENTER to return to Main Menu: '
            if ($script:irUiPromptSegments.Count -eq 0 -or $script:irUiCapturingPrompt -or ($script:irUiActions.Key -join ',') -ne 'R') { throw 'Service Health must retain its prompt and Reload action for responsive rendering.' }
            for ($irLineIndex = 0; $irLineIndex -lt ($irLayout.BodyHeight + 2); $irLineIndex++) { Write-Host ('Health item {0}' -f $irLineIndex) }
            Write-IntunerScreen
            $irHealthFrame = $irCapture.ToString()
            if ($irHealthFrame -notmatch 'PgDn.*ESC to return' -or $irHealthFrame -notmatch '\[1;95mESC' -or [regex]::Matches($irHealthFrame, '\[1;95m\[ESC\]').Count -ne 1 -or $irHealthFrame -notmatch 'Return' -or $irHealthFrame -match 'Press R|\[ENTER\]') { throw 'Paginated Service Health must expose one universal Sidebar Return action and retain magenta footer navigation.' }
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
            Show-IntunerHeader -View 'Users -> Test'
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
            Show-IntunerHeader -View 'Table row mapping'
            Write-IntunerTable -Rows @(
                [pscustomobject]@{ Name = 'First event with a long wrapped description'; Result = 'success' }
                [pscustomobject]@{ Name = ''; Result = '' }
                [pscustomobject]@{ Name = 'Third event'; Result = 'failed' }
            ) -Property @('Name', 'Result') -ColorResult
            Write-IntunerScreen
            $irTable = $script:irUiLines[0]
            $irSuccess = @(); $irFailure = @()
            for ($irIndex = 0; $irIndex -lt $irTable.CachedLines.Count; $irIndex++) {
                foreach ($irSegment in $irTable.CachedLines[$irIndex]) {
                    if ($irSegment.Text.Trim() -eq 'success') { $irSuccess += @{ Id = $irTable.CachedLineItemIds[$irIndex]; Color = $irSegment.Color } }
                    if ($irSegment.Text.Trim() -eq 'failed') { $irFailure += @{ Id = $irTable.CachedLineItemIds[$irIndex]; Color = $irSegment.Color } }
                }
            }
            if ($irSuccess.Count -ne 1 -or $irSuccess[0].Id -notmatch ':record:0$' -or $irSuccess[0].Color -ne 'Green' -or $irFailure.Count -ne 1 -or $irFailure[0].Id -notmatch ':record:2$' -or $irFailure[0].Color -ne 'Red') { throw 'Wrapped and empty records must retain their own pagination identity and result color.' }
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
            Show-IntunerHeader -View 'Audit Log -> Changes during last x days'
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
            $irPreviousPageAnchor = $script:irUiPageAnchor
            $irContentWidth = 60
            Write-IntunerScreen
            if ($irPreviousPageAnchor -notin $script:irUiPageItemIds) { throw 'Resizing after page navigation must retain the current logical record when possible.' }
            $irContentWidth = 42
            Write-IntunerScreen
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
    $irSource = @(
        [pscustomobject]@{ Segments = @([pscustomobject]@{ Text = 'abcd'; Color = 'White'; Bold = $false; Background = '' }, [pscustomobject]@{ Text = 'ef'; Color = 'Green'; Bold = $true; Background = '' }); Block = 2; Offset = 1; ItemId = 'record' }
        [pscustomobject]@{ Segments = @(); Block = 3; Offset = 0; ItemId = 'blank' }
    )
    $irNarrow = ConvertTo-IntunerWrappedLines -SourceLines $irSource -Width 4
    $irWide = ConvertTo-IntunerWrappedLines -SourceLines $irSource -Width 6
    if ($irNarrow.Lines.Count -ne 3 -or $irWide.Lines.Count -ne 2 -or
        $irNarrow.Lines[1][0].Text -ne 'ef' -or $irNarrow.Lines[1][0].Color -ne 'Green' -or -not $irNarrow.Lines[1][0].Bold -or
        ($irNarrow.ItemIds -join ',') -ne 'record,record,blank' -or $irNarrow.Anchors[1].Block -ne 2 -or
        $irWide.Lines[0][1].Text -ne 'ef' -or $irSource[0].Segments[0].Text -ne 'abcd') {
        throw 'Wrapping must retain styles, source anchors, blank lines, and original content across widths.'
    }
}
catch { $failures.Add(('Wrapped line core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        $irDefinition = $functions | Where-Object Name -eq 'Read-IntunerInput' | Select-Object -First 1
        Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
        function Write-IntunerPrompt { param($Prompt) }
        function Write-IntunerScreen { param($Prompt, $InputText) }
        function Get-IntunerLayout { param($Width, $Height) throw 'Mock layout failure' }
        $oldView = $script:irUiView; $oldSelections = $script:reportSelections
        try {
            $script:irUiView = ''; $script:reportSelections = $null
            $irFailure = $null
            try { Read-IntunerInput -Prompt 'Test: ' } catch { $irFailure = $_ }
            if ($null -eq $irFailure -or $irFailure.Exception.Message -notmatch 'Mock layout failure') { throw 'Input must not swallow unexpected layout errors.' }
            if ([Console]::IsInputRedirected) {
                function Get-IntunerLayout { param($Width, $Height) @{ TooSmall = $false } }
                $irFailure = $null
                try { Read-IntunerInput -Prompt 'Test: ' } catch { $irFailure = $_ }
                if ($null -eq $irFailure -or $irFailure.Exception.Message -notmatch 'interactive terminal') { throw 'Redirected keyboard input must fail with actionable feedback.' }
            }
        }
        finally { $script:irUiView = $oldView; $script:reportSelections = $oldSelections }
    }
}
catch { $failures.Add(('Interactive input error handling core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        $definition = $functions | Where-Object Name -eq 'Write-Host' | Select-Object -First 1
        Set-Item Function:\Write-Host $definition.Body.GetScriptBlock()
        $names = @('irUiActive', 'irUiCapturingPrompt', 'irUiRenderingTable', 'irUiCurrentLine', 'irUiLines', 'irUiLineItemIds', 'irUiItemCounter', 'irUiCurrentItemId')
        $previous = @{}
        foreach ($name in $names) { $previous[$name] = Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction SilentlyContinue }
        try {
            $script:irUiActive = $true; $script:irUiCapturingPrompt = $false; $script:irUiRenderingTable = $false
            $script:irUiCurrentLine = [collections.generic.list[object]]::new()
            $script:irUiLines = [collections.generic.list[object]]::new()
            $script:irUiLineItemIds = [collections.generic.list[object]]::new()
            $script:irUiItemCounter = 0; $script:irUiCurrentItemId = ''
            Write-Host "a`rb`tcd`ne" -ForegroundColor Cyan -NoNewline
            Write-Host 'f' -ForegroundColor Cyan -NoNewline
            Write-Host 'g' -ForegroundColor Yellow
            if ($script:irUiLines.Count -ne 2 -or $script:irUiLines[0].Count -ne 1 -or
                $script:irUiLines[0][0].Text -ne 'ab    cd' -or
                $script:irUiLines[1].Count -ne 2 -or $script:irUiLines[1][0].Text -ne 'ef' -or
                $script:irUiLines[1][1].Text -ne 'g' -or $script:irUiLines[1][1].Color -ne 'Yellow') {
                throw 'Capture must retain control characters, line boundaries and style changes.'
            }
        }
        finally { foreach ($name in $names) { Set-Variable -Name $name -Scope Script -Value $previous[$name] } }
    }
}
catch { $failures.Add(('Console capture runs core regression: {0}' -f $_.Exception.Message)) }
