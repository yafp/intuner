$manifestData = Import-PowerShellDataFile -Path (Join-Path $irSourcePath 'Intuner.psd1')
$manifestVersion = [version]$manifestData.ModuleVersion
$irExpectedVersion = if ($manifestVersion.Revision -ge 0) { '{0}.{1}.{2:D8}-{3:D6}' -f $manifestVersion.Major, $manifestVersion.Minor, $manifestVersion.Build, $manifestVersion.Revision } else { $manifestVersion.ToString() }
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
if ($mainMenuText -notmatch "Write-IntunerMenuOption\s+-Key\s+'E'\s+-Text\s+'Exit'" -or
    $headerText -notmatch 'E to exit' -or $mainMenuText -notmatch "Write-IntunerMenuOption\s+-Key\s+'A'") {
    $failures.Add('Main Menu must offer About and a visible E exit option.')
}
$mainMenuAst = $functions | Where-Object Name -eq 'Start-Intuner' | Select-Object -First 1
$mainMenuCommands = $mainMenuAst.Body.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Write-IntunerMenuOption' }, $true)
$mainMenuOptions = @(foreach ($command in $mainMenuCommands) {
    $key = $null; $text = $null
    for ($index = 1; $index -lt $command.CommandElements.Count - 1; $index++) {
        if ($command.CommandElements[$index] -isnot [System.Management.Automation.Language.CommandParameterAst]) { continue }
        if ($command.CommandElements[$index].ParameterName -eq 'Key') { $key = $command.CommandElements[$index + 1].SafeGetValue() }
        if ($command.CommandElements[$index].ParameterName -eq 'Text') { $text = $command.CommandElements[$index + 1].SafeGetValue() }
    }
    '{0}:{1}' -f $key, $text
})
$expectedMainMenuOptions = @(
    '1:Search', '2:Reports', '3:Settings Catalog', '4:Audit Log', 'A:About',
    'S:Settings', 'H:Intune Service Health', 'N:Intune News',
    'E:Exit'
)
if (($mainMenuOptions -join '|') -ne ($expectedMainMenuOptions -join '|')) {
    $failures.Add('Main Menu options must match the requested entries and order.')
}
if ($mainMenuText -notmatch "(?s)Write-IntunerMenuOption -Key '4'.*?Write-IntunerMenuSpacer.*?Write-IntunerMenuOption -Key 'A'" -or
    $mainMenuText -notmatch "(?s)Write-IntunerMenuOption -Key 'N'.*?Write-IntunerMenuSpacer.*?Write-IntunerMenuOption -Key 'E'") {
    $failures.Add('Main Menu must separate the About and Exit groups with blank lines.')
}
foreach ($menuFunction in @('Show-IntunerGlobalSearch', 'Show-IntunerCatalogSettingsLookup', 'Show-ReportCategoriesMenu', 'Show-IntunerAuditMenu', 'Show-IntuneServiceHealthReport', 'Show-IntunerNewsMenu')) {
    if ($mainMenuText -notmatch [regex]::Escape($menuFunction)) {
        $failures.Add(('Main Menu must route to {0}.' -f $menuFunction))
    }
}
if ($functionBodies['Show-IntunerNewsMenu'] -notmatch 'Start-Process.*learn\.microsoft\.com/en-us/intune/whats-new/') {
    $failures.Add('Intune News must open Microsoft Intune news in the default browser.')
}

$categoryMenuText = $functionBodies['Show-ReportCategoriesMenu']
$categoryMatches = [regex]::Matches($categoryMenuText, "Write-IntunerMenuOption -Key '\d+' -Text '([^']+)'")
$categoryNames = @($categoryMatches | ForEach-Object { $_.Groups[1].Value })
$expectedCategories = @('Applications', 'Devices', 'Policies', 'Scripts', 'Hygiene Scanner')
if (($categoryNames -join '|') -ne ($expectedCategories -join '|')) {
    $failures.Add('Report categories are missing or out of the required order.')
}
if ($categoryMenuText -notmatch '\$_ -in @\('''', ''ESC''\)') {
    $failures.Add('Report Categories must show its return-navigation hint.')
}

$aboutText = $functionBodies['Show-AboutIntuner']
if ($aboutText -notmatch 'intunerDescriptionLong' -or $aboutText -notmatch 'Sort-Object\s+-Unique' -or
    $aboutText -notmatch 'Write-IntunerTable\s+-Rows\s+\$irScopeRows\s+-Property\s+@\(''Scope'', ''Status'', ''URL''\)\s+-TabTitle\s+''Graph Scopes''') {
    $failures.Add('ABOUT must show column-style metadata and alphabetically sorted scopes in a native structured table.')
}
foreach ($scopeVariable in [regex]::Matches($source, '(?m)^\$script:(?<name>\w+Scopes)\s*=')) {
    $scopeReference = '$script:' + $scopeVariable.Groups['name'].Value
    if (-not $aboutText.Contains($scopeReference)) {
        $failures.Add(('ABOUT is missing scope group {0}.' -f $scopeVariable.Groups['name'].Value))
    }
}
if ($aboutText -notmatch '\$script:userLookupScopes') {
    $failures.Add('ABOUT must list the Users Graph scope.')
}

$globalSearchText = $functionBodies['Show-IntunerGlobalSearch']
$searchCategoriesText = $functionBodies['Get-IntunerSearchCategories']
foreach ($categoryName in @('Devices', 'Apps', 'Policies & Configurations', 'Scripts & Remediations')) {
    if ($searchCategoriesText -notmatch ("Name\s*=\s*'{0}'" -f [regex]::Escape($categoryName))) {
        $failures.Add(('Global Search is missing the {0} category.' -f $categoryName))
    }
}
$searchEndpointPaths = @([regex]::Matches($searchCategoriesText, "Path\s*=\s*'(?<path>[^']+)'") | ForEach-Object { $_.Groups['path'].Value })
foreach ($endpointPath in @(
    'deviceManagement/managedDevices',
    'deviceAppManagement/mobileApps',
    'deviceManagement/deviceConfigurations',
    'deviceManagement/configurationPolicies',
    'deviceManagement/groupPolicyConfigurations',
    'deviceManagement/deviceCompliancePolicies',
    'deviceManagement/deviceManagementScripts',
    'deviceManagement/deviceShellScripts',
    'deviceManagement/deviceHealthScripts'
)) {
    if ($endpointPath -notin $searchEndpointPaths) {
        $failures.Add(('Global Search is missing inventory endpoint {0}.' -f $endpointPath))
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
    $failures.Add('Users must highlight search matches, color disabled accounts, and select single-digit results immediately.')
}
if ($aboutText -notmatch 'Press ENTER to return to Main Menu') {
    $failures.Add('ABOUT must show its Main Menu navigation options.')
}
if ($aboutText -notmatch "Press ENTER to return to Main Menu, M to request missing scopes" -or
    $aboutText -notmatch 'Start-IntunerGraphScopeRequest -Scopes \$missingScopes' -or
    $aboutText -notmatch 'missingScopes = @\(\$scopes \| Where-Object' -or
    $aboutText -match 'Connect-MgGraph') {
    $failures.Add('ABOUT must offer an isolated request for only missing Graph scopes.')
}
if (-not $aboutText.Contains("if (`$action -eq 'R')") -or
    $aboutText -notmatch 'Update-IntunerGraphScopes -Scopes \$reconnectScopes' -or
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
$scopeSection = [regex]::Match($readme, '(?ms)^##### GRAPH SCOPES\s*\r?\n(?<body>.*?)(?=^#{1,5}\s|\z)')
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
$menuLoopIndex = $mainMenuText.IndexOf('while ($true)')
$connectionActionIndex = $mainMenuText.IndexOf('& $ensureGraphConnection')
if ($menuLoopIndex -lt 0 -or $connectionActionIndex -lt $menuLoopIndex -or
    $mainMenuText -notmatch '\$ensureGraphConnection\s*=\s*\{\s*if \(-not \(Connect-IntunerGraph\)\)') {
    $failures.Add('Start-Intuner must show the Main Menu before connecting to Microsoft Graph.')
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
    if ($reportText -notmatch 'Write-IntunerCountHeader|Write-IntunerTable') {
        $failures.Add(('{0} must use a shared responsive table.' -f $functionName))
    }
}

$irVersionPattern = '(?im)^## VERSION\r?\n{0}\r?$' -f [regex]::Escape($irExpectedVersion)
if ($readme -notmatch $irVersionPattern) {
    $failures.Add('README version metadata must match the displayed application version.')
}

$documentedFeatures = @(
    'Search', 'Reports', 'Settings Catalog', 'Audit Log', 'Settings', 'Intune Service Health', 'Intune News'
)
foreach ($featureName in $documentedFeatures) {
    if ($readme -notmatch ('(?m)^-\s+\*\*' + [regex]::Escape($featureName) + '\*\*(?:\s|:|$)')) {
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
    $failures.Add('Devices must not add an extra blank line before the device heading.')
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
    if ($reportFunction.Name -notin @('Show-IntuneServiceHealthReport', 'Show-IntunerAppUpdateReport', 'Show-RemediationsOverviewReport', 'Show-RemediationFailuresReport', 'Show-PlatformScriptsOverviewReport', 'Show-HardwareModelsReport', 'Show-DuplicatedDevicesReport', 'Show-WindowsPrimaryUserReport', 'Show-PrimaryUserNotEqualLastLoggedInReport') -and $reportText -notmatch '(?i)managed devices|overall .*devices|total devices|total windows devices|windows total') {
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
