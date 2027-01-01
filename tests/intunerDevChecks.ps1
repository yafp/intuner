#requires -Version 7.6

[CmdletBinding()]
param(
    [switch]$FullTestSuite,
    [switch]$TerminalGuiSmokeTest,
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
if (-not ('Intuner.NavigationException' -as [type])) {
    Add-Type -Path (Join-Path $irSourcePath 'IntunerNavigationException.cs') -ErrorAction Stop
}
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
if ([string]::IsNullOrWhiteSpace($DeviceId)) { throw 'Devices benchmark requires -BenchmarkDeviceId.' }
$requiredScopes = @(Get-IntunerAssignmentRequiredScopes -AdditionalScopes @($script:deviceLookupScopes + $script:policyReportScopes + $script:appReportScopes + $script:scriptReportScopes))
if (-not (Test-GraphAccess -RequiredScopes $requiredScopes -NoWaitOnMissingScopes)) {
	throw 'Devices benchmark requires an existing Graph connection with the lookup, policy, app, script and assignment scopes.'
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
	throw 'Users and Audit benchmark requires an existing Graph connection with user and Intune audit read scopes.'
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
$featureFiles = @(Get-ChildItem -LiteralPath (Join-Path $irSourcePath 'Modules') -Filter '*.ps1' -File)
$sourceFiles = @((Get-Item -LiteralPath $appPath)) + $moduleFiles + $featureFiles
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
$additionalSyntaxFiles = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1' -File -Recurse) +
    @(Get-ChildItem -LiteralPath $irSourcePath -Filter '*.psd1' -File -Recurse | Where-Object { $_.FullName -notmatch '[\\/](?:\.old|lib)(?:[\\/]|$)' }) +
    @(Get-Item -LiteralPath (Join-Path $irProjectPath '.github\New-IntunerCompatibilityProfile.ps1'))
foreach ($syntaxFile in $additionalSyntaxFiles) {
    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($syntaxFile.FullName, [ref]$tokens, [ref]$parseErrors)
    foreach ($parseError in $parseErrors) {
        $failures.Add(('Syntax error in {0} at line {1}: {2}' -f $syntaxFile.FullName, $parseError.Extent.StartLineNumber, $parseError.Message))
    }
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

foreach ($irHelperName in @('Get-IntunerBatchClock', 'Get-IntunerGraphRetryDelay', 'Get-IntunerGraphRetryAfter', 'Get-IntunerOperationCancellationToken', 'Assert-IntunerOperationActive', 'Wait-IntunerGraphRetry', 'Add-IntunerPageProgress', 'Register-IntunerCachedData', 'Invoke-IntunerCache', 'Set-IntunerGraphRequestContext', 'Test-IntunerGraphScope', 'ConvertTo-IntunerWrappedLines', 'Get-IntunerScreenPageLayout', 'Get-IntunerNumberedActions', 'Resolve-IntunerActionKey')) {
    $irHelper = $functions | Where-Object Name -eq $irHelperName | Select-Object -First 1
    Set-Item -LiteralPath ('Function:\' + $irHelperName) -Value ($irHelper.Body.GetScriptBlock())
}

# Area checks share the parsed source and failure list; keep their execution order.
. (Join-Path $PSScriptRoot 'checks\ui-and-module.ps1')
. (Join-Path $PSScriptRoot 'checks\graph-and-lookup.ps1')
. (Join-Path $PSScriptRoot 'checks\startup-and-views.ps1')
. (Join-Path $PSScriptRoot 'checks\hygiene-and-reports.ps1')
. (Join-Path $PSScriptRoot 'checks\lookup-and-audit.ps1')
. (Join-Path $PSScriptRoot 'checks\graph-search-and-reports.ps1')
. (Join-Path $PSScriptRoot 'checks\terminal-gui.ps1')
. (Join-Path $PSScriptRoot 'checks\analyzer-workflow.ps1')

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
                $failures.Add(('Devices page benchmark failed for {0}, top={1}.' -f $row.Endpoint, $row.PageSize))
            }
        }
    }
    catch { $failures.Add(('Devices page benchmark: {0}' -f $_.Exception.Message)) }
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
    Write-Output ('INTUNER core checks passed: syntax/help, search matching/highlighting, device selection/staged loading, report controls, metadata, scopes, and complete service health history ({0} functions).' -f $functions.Count)
    return
}

. (Join-Path $PSScriptRoot 'checks\full-suite.ps1')
if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Output ('FAIL: {0}' -f $_) }
    exit 1
}
Write-Output ('INTUNER development checks passed: {0} functions and {1} report views.' -f $functions.Count, $reportFunctions.Count)
