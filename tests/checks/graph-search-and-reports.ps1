
try {
    & {
        foreach ($name in @('ConvertFrom-IntunerSearchQuery', 'Get-IntunerSearchRank', 'Format-IntunerCatalogDescription', 'ConvertTo-IntunerSettingSearchText', 'Get-IntunerSearchResults')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value ($definition.Body.GetScriptBlock())
        }
        $probe = @{ Fail = $false; FailAfter = $false; SettingsCalls = 0; MissingDefinitions = $false; Urls = [collections.generic.list[string]]::new() }
        $script:irGraphCacheIdentity = $null
        $script:irSearchInventoryCache = @{}
        function Get-IntunerBatchCollections {
            param($Collections, $OnPage)
            foreach ($request in $Collections) {
                $probe.Urls.Add($request.Url)
                $errors = [collections.generic.list[string]]::new()
                $items = @()
                if ($request.Url.StartsWith('/deviceManagement/configurationPolicies?')) {
                    & $OnPage $request @(@{ id = 'policy-id'; name = 'Workstations' })
                }
                else {
                    $probe.SettingsCalls++
                    if ($probe.Fail) { $errors.Add('HTTP 403') }
                    elseif ($probe.MissingDefinitions) { $items = @(@{ settingInstance = @{ settingDefinitionId = 'id' } }) }
                    else {
                        $items = @(@{
                            settingDefinitions = @(@{ id = 'def'; displayName = 'BitLocker recovery'; options = @(@{ itemId = 'choice-1'; displayName = 'Enabled option' }, @{ itemId = 'choice-2'; displayName = 'Unused option' }) })
                            settingInstance = @{ settingDefinitionId = 'def'; choiceSettingValue = @{ value = 'choice-1'; children = @(@{ simpleSettingValue = @{ value = 'recovery phrase' } }) } }
                        })
                    }
                    if ($items.Count) { & $OnPage $request $items; $items = @() }
                    if ($probe.FailAfter) { $errors.Add('Later page failed') }
                }
                [pscustomobject]@{ Request = $request; Errors = $errors; Items = $items }
            }
        }
        $categories = @(@{ Name = 'Policies'; Endpoints = @(@{ Path = 'deviceManagement/configurationPolicies'; Property = 'name' }) })
        $result = @(Get-IntunerSearchResults -Categories $categories -SearchTerm 'BitLocker')
        if ($result[0].Matches.Count -ne 1 -or $result[0].Matches[0].Name -ne 'Workstations' -or
            $result[0].Matches[0].Setting -ne 'BitLocker recovery' -or $result[0].Errors.Count) {
            throw ('A configured setting name must return its policy and setting label: matches={0}; setting={1}; errors={2}; calls={3}; urls={4}' -f $result[0].Matches.Count, $result[0].Matches[0].Setting, ($result[0].Errors -join '; '), $probe.SettingsCalls, ($probe.Urls -join ','))
        }
        $result = @(Get-IntunerSearchResults -Categories $categories -SearchTerm '"recovery phrase"')
        if ($result[0].Matches.Count -ne 1) { throw 'Nested configured setting values must be searchable.' }
        $result = @(Get-IntunerSearchResults -Categories $categories -SearchTerm 'Workstations BitLocker')
        if ($result[0].Matches.Count -ne 1 -or $result[0].Matches[0].Setting -ne 'BitLocker recovery') { throw 'Search terms may match the policy name and an individual setting together.' }
        $result = @(Get-IntunerSearchResults -Categories $categories -SearchTerm 'simpleSettingValue')
        if ($result[0].Matches.Count -ne 0) { throw 'Graph property names must not be treated as configured setting text.' }
        $result = @(Get-IntunerSearchResults -Categories $categories -SearchTerm '"Unused option"')
        if ($result[0].Matches.Count -ne 0) { throw 'Unselected definition options must not be treated as configured values.' }
        $result = @(Get-IntunerSearchResults -Categories $categories -SearchTerm '"Enabled option"')
        if ($result[0].Matches.Count -ne 1) { throw 'Selected option labels must be searchable.' }
        $result = @(Get-IntunerSearchResults -Categories $categories -SearchTerm 'Workstations')
        if ($result[0].Matches.Count -ne 1 -or $result[0].Matches[0].Setting) { throw 'Name-only matches must remain unique without unrelated setting labels.' }
        $calls = $probe.SettingsCalls
        $result = @(Get-IntunerSearchResults -Categories $categories -SearchTerm '*')
        if ($result[0].Matches.Count -ne 1 -or $probe.SettingsCalls -ne $calls) { throw 'An all-records query must not load policy settings unnecessarily.' }
        $probe.Fail = $true
        $result = @(Get-IntunerSearchResults -Categories $categories -SearchTerm 'BitLocker')
        if ($result[0].Errors.Count -ne 1) { throw 'A failed settings request must mark the category incomplete.' }
        $probe.Fail = $false; $probe.MissingDefinitions = $true
        $result = @(Get-IntunerSearchResults -Categories $categories -SearchTerm 'BitLocker')
        if ($result[0].Errors.Count -ne 1) { throw 'Missing expanded definitions must mark the category incomplete.' }
        $probe.MissingDefinitions = $false; $script:irGraphCacheIdentity = 'identity-a'; $script:irSearchInventoryCache = @{}
        $calls = $probe.SettingsCalls
        $first = @(Get-IntunerSearchResults -Categories $categories -SearchTerm 'BitLocker')
        $second = @(Get-IntunerSearchResults -Categories $categories -SearchTerm '"recovery phrase"')
        $settingsKey = @($script:irSearchInventoryCache.Keys | Where-Object { $_ -like '*/settings?*' })[0]
        if ($first[0].Matches.Count -ne 1 -or $second[0].Matches.Count -ne 1 -or $probe.SettingsCalls -ne $calls + 1 -or -not $settingsKey) { throw 'Complete policy settings must be reused for a different search term.' }
        $script:irSearchInventoryCache[$settingsKey].LoadedAtUtc = [datetime]::UtcNow.AddMinutes(-3)
        [void](Get-IntunerSearchResults -Categories $categories -SearchTerm 'BitLocker')
        if ($probe.SettingsCalls -ne $calls + 2) { throw 'Expired policy settings must be fetched again.' }
        $script:irGraphCacheIdentity = 'identity-b'
        [void](Get-IntunerSearchResults -Categories $categories -SearchTerm 'BitLocker')
        if ($probe.SettingsCalls -ne $calls + 3) { throw 'Policy settings must not be reused across Graph identities.' }
        $script:irSearchInventoryCache = @{}; $probe.FailAfter = $true
        $partial = @(Get-IntunerSearchResults -Categories $categories -SearchTerm 'BitLocker')
        if ($partial[0].Errors.Count -ne 1 -or @($script:irSearchInventoryCache.Keys | Where-Object { $_ -like '*/settings?*' }).Count) { throw 'A later settings page failure must never cache partial settings.' }
        $probe.FailAfter = $false; $probe.MissingDefinitions = $true
        [void](Get-IntunerSearchResults -Categories $categories -SearchTerm 'BitLocker')
        if (@($script:irSearchInventoryCache.Keys | Where-Object { $_ -like '*/settings?*' }).Count) { throw 'Settings without complete definitions must never be cached.' }
        $probe.MissingDefinitions = $false; $script:irSearchInventoryCache = @{
            occupied = @{ Identity = 'identity-b'; LoadedAtUtc = [datetime]::UtcNow; SizeBytes = 32MB; Items = @() }
        }
        [void](Get-IntunerSearchResults -Categories $categories -SearchTerm 'BitLocker')
        if (@($script:irSearchInventoryCache.Keys | Where-Object { $_ -like '*/settings?*' }).Count) { throw 'Policy settings must respect the shared search cache budget.' }
        $script:irGraphCacheIdentity = $null; $script:irSearchInventoryCache = @{}
        $calls = $probe.SettingsCalls
        [void](Get-IntunerSearchResults -Categories $categories -SearchTerm 'BitLocker')
        [void](Get-IntunerSearchResults -Categories $categories -SearchTerm 'BitLocker')
        if ($probe.SettingsCalls -ne $calls + 2 -or $script:irSearchInventoryCache.Count) { throw 'Policy settings must not be cached without a complete Graph identity.' }
        foreach ($name in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerBatchCollections')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value ($definition.Body.GetScriptBlock())
        }
        function Get-IntunerGraphEndpoint { 'https://graph.microsoft.com' }
        function Invoke-GraphBatch {
            param($Requests, $ApiVersion)
            foreach ($request in $Requests) {
                $probe.Urls.Add($request.url)
                $body = if ($request.url.StartsWith('/deviceManagement/configurationPolicies?')) {
                    @{ value = @(@{ id = 'policy-id'; name = 'Workstations' }) }
                }
                elseif ($request.url.Contains('/settings?')) {
                    @{ value = @(); '@odata.nextLink' = 'https://graph.microsoft.com/beta/next' }
                }
                else {
                    @{ value = @(@{ settingDefinitions = @(@{ displayName = 'BitLocker recovery' }); settingInstance = @{ value = 'enabled' } }) }
                }
                @{ id = $request.id; status = 200; body = $body }
            }
        }
        $result = @(Get-IntunerSearchResults -Categories $categories -SearchTerm 'BitLocker')
        if ($result[0].Matches.Count -ne 1 -or $result[0].Matches[0].Setting -ne 'BitLocker recovery' -or $result[0].Errors.Count) {
            throw ('Policy setting search must stream paginated results through the real batch helper: matches={0}; setting={1}; errors={2}; urls={3}' -f $result[0].Matches.Count, $result[0].Matches[0].Setting, ($result[0].Errors -join '; '), ($probe.Urls -join ','))
        }
    }
}
catch { $failures.Add(('Configuration policy setting search core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Get-IntunerWindowsComplianceSettingSummaries', 'Show-DeviceComplianceReport', 'Wait-IntunerReport')) {
            $parsed = ($functions | Where-Object Name -eq $name | Select-Object -First 1)
            Set-Item -LiteralPath ('Function:\' + $name) -Value ($parsed.Body.GetScriptBlock())
        }
        $probe = @{ Requests = 0; Access = 0; Lists = 0; Exports = 0; Errors = [collections.generic.list[string]]::new(); Keys = [collections.generic.queue[string]]::new(); Platform = 'Windows'; Fail = $false }
        function Get-GraphCollection {
            param($Uri)
            $probe.Requests++
            if ($Uri -ne 'https://graph.microsoft.com/v1.0/deviceManagement/deviceCompliancePolicySettingStateSummaries') { throw 'Unexpected endpoint.' }
            if ($probe.Fail) { throw 'Graph unavailable' }
            @(
                @{ id = '1'; platformType = 'windows10AndLater'; settingName = 'BitLocker'; nonCompliantDeviceCount = 2 }
                @{ id = '2'; platformType = 'windows81AndLater'; settingName = 'Password'; nonCompliantDeviceCount = 9 }
                @{ id = '3'; platformType = 'windows10AndLater'; settingName = 'BitLocker'; nonCompliantDeviceCount = 3 }
                @{ id = '4'; platformType = 'windows10AndLater'; settingName = 'No count' }
                @{ id = '5'; platformType = 'windows10AndLater'; settingName = 'Zero'; nonCompliantDeviceCount = 0 }
                @{ id = '6'; platformType = 'all'; settingName = 'Cross platform'; nonCompliantDeviceCount = 30 }
                @{ id = '7'; platformType = 'iOS'; settingName = 'iOS'; nonCompliantDeviceCount = 20 }
            )
        }
        $result = Get-IntunerWindowsComplianceSettingSummaries
        if (($result.Rows.Devices -join ',') -ne '9,3,2' -or ($result.Rows.Id -join ',') -ne '2,3,1' -or $result.UnavailableCounts -ne 1) { throw 'Windows summaries must remain separate, sort by count, omit other platforms, and expose unavailable counts.' }
        function Test-GraphAccess { param($RequiredScopes) if ($RequiredScopes -contains 'policy') { $probe.Access++; return ($probe.Access -ne 1) }; return $true }
        function Read-IntunerPlatformSelection { param($ReportName) $probe.Platform }
        function Get-IntunerReportDevices { param($Platforms, $Select) @{ operatingSystem = $probe.Platform; complianceState = 'noncompliant' } }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Show-IntunerHeader { param($View) $script:irUiActions = [collections.generic.list[object]]::new() }
        function Write-IntunerCountHeader { param($ItemName) }
        function Write-IntunerReportCount { param($Label, $Count, $Total, $Color, [switch]$Bold) }
        function Write-Host { param($Object, $ForegroundColor) if ($ForegroundColor -eq 'Red') { $probe.Errors.Add([string]$Object) } }
        function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
        function Invoke-IntunerReportCsvExport { param($Tables, $View) $probe.Exports++ }
        function Show-IntunerReportList {
            param($View, $Rows, $Property, $Notices)
            $probe.Lists++
            if (($Rows.Devices -join ',') -ne '9,3,2' -or ($Property -join ',') -ne 'Setting,Devices,Platform' -or ($Notices -join ' ') -notmatch 'unavailable counts' -or ($Notices -join ' ') -notmatch 'snapshot') { throw 'Drill-down must retain sorted rows and coverage warnings with the requested three columns.' }
        }
        $script:deviceReportScopes = @('device')
        $script:policyReportScopes = @('policy')
        $script:irReportTables = [collections.generic.list[object]]::new()
        $script:irReportCountRows = [collections.generic.list[object]]::new()
        $script:irReportCountRows.Add(@{ Label = 'Overall' })
        $probe.Requests = 0
        $probe.Keys.Enqueue('C'); $probe.Keys.Enqueue('L'); $probe.Keys.Enqueue('L'); $probe.Keys.Enqueue('ESC'); $probe.Keys.Enqueue('L'); $probe.Keys.Enqueue('ESC')
        $probe.Fail = $true
        # The first denied access is followed by a failed request and then a successful request.
        function Read-IntunerInput {
            param($Prompt, [switch]$SingleKey)
            $key = $probe.Keys.Dequeue()
            if ($Prompt -like 'Press ENTER*') { $probe.Fail = $false }
            return $key
        }
        Show-DeviceComplianceReport
        if ($probe.Exports -ne 1 -or $probe.Access -ne 3 -or $probe.Requests -ne 2 -or $probe.Lists -ne 1 -or ($probe.Errors -join ' ') -notmatch 'Graph unavailable') { throw 'Drill-down must defer permissions, preserve export, and surface Graph failures before a successful retry.' }
        $probe.Platform = 'iOS'; $probe.Keys.Enqueue('ESC'); $probe.Requests = 0; $probe.Access = 0
        Show-DeviceComplianceReport
        if ($probe.Requests -ne 0 -or $probe.Access -ne 0 -or $script:irUiActions.Count -ne 0) { throw 'Non-Windows reports must not offer or query Windows setting summaries.' }
    }
}
catch { $failures.Add(('Windows compliance reasons core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerBatchCollections')) { $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
        $irProbe = @{ Calls = 0; Time = 0.0; Urls = [collections.generic.list[string]]::new(); Delays = [collections.generic.list[int]]::new() }
        function Get-IntunerBatchClock { $irProbe.Time }
        function Start-Sleep { param($Seconds) $irProbe.Delays.Add([int]$Seconds); $irProbe.Time += $Seconds }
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
        foreach ($mode in @('inner', 'outer')) {
            $irProbe.Calls = 0; $irProbe.Delays.Clear()
            function Invoke-GraphBatch {
                param($Requests, $ApiVersion)
                $irProbe.Calls++
                if ($irProbe.Calls -eq 1 -and $mode -eq 'outer') {
                    $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::GatewayTimeout)
                    $response.Headers.RetryAfter = [System.Net.Http.Headers.RetryConditionHeaderValue]::new([timespan]::FromSeconds(2))
                    $exception = [System.Exception]::new('Gateway error')
                    $exception | Add-Member -NotePropertyName Response -NotePropertyValue $response
                    throw $exception
                }
                foreach ($request in $Requests) {
                    if ($irProbe.Calls -eq 1) { @{ id = $request.id; status = 502; headers = @{ 'Retry-After' = '2' }; body = @{ error = @{ message = 'Bad Gateway' } } } }
                    else { @{ id = $request.id; status = 200; body = @{ value = @('recovered') } } }
                }
            }
            $irResult = @(Get-IntunerBatchCollections -Collections @(@{ Url = '/gateway' }))
            if ($irResult[0].Errors.Count -or $irResult[0].Items[0] -ne 'recovered' -or $irProbe.Calls -ne 2 -or ($irProbe.Delays -join ',') -ne '2') {
                throw ('A {0} gateway failure must retry with Retry-After.' -f $mode)
            }
        }
    }
}
catch { $failures.Add(('Batch throttling core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerBatchCollections')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
        }
        $probe = @{ Calls = 0; Waits = 0 }
        function Get-IntunerGraphRetryDelay { param($Attempt, $RetryAfter) 0.1 }
        function Wait-IntunerGraphRetry { param($Seconds, $Token) $probe.Waits++; [System.Threading.Thread]::Sleep([int][Math]::Ceiling($Seconds * 1000)) }
        function Invoke-GraphBatch {
            param($Requests, $ApiVersion)
            $probe.Calls++
            if ($probe.Calls -eq 2) { [System.Threading.Thread]::Sleep(250) }
            foreach ($request in $Requests) {
                if ($probe.Calls -eq 1 -and $request.url -eq '/1') {
                    @{ id = $request.id; status = 429; headers = @{ 'Retry-After' = '1' }; body = @{ error = @{ message = 'throttled' } } }
                }
                else { @{ id = $request.id; status = 200; body = @{ value = @($request.url) } } }
            }
        }
        $results = @(Get-IntunerBatchCollections -Collections @(1..21 | ForEach-Object { @{ Url = "/$_" } }))
        if ($probe.Waits -ne 0 -or $probe.Calls -ne 3 -or $results[0].Items[0] -ne '/1') {
            throw 'Time spent on the next batch must count towards an earlier retry delay.'
        }
    }
}
catch { $failures.Add(('Batch retry due-time regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        $definition = $functions | Where-Object Name -eq 'Get-IntunerReportRows' | Select-Object -First 1
        Set-Item -LiteralPath 'Function:\Get-IntunerReportRows' -Value $definition.Body.GetScriptBlock()
        $probe = @{ Repeated = $false }
        function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) $Uri }
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $Body, $ContentType, $OutputType, $ErrorAction)
            $request = $Body | ConvertFrom-Json
            $value = if ($request.skip -eq 0 -or $probe.Repeated) { 'first' } else { 'second' }
            @{ Schema = @(@{ Column = 'Name' }); Values = @(,@($value)); TotalRowCount = 2 }
        }
        $rows = @(Get-IntunerReportRows -Action 'test' -Name 'test' -Select 'Name')
        if (($rows.Name -join ',') -ne 'first,second') { throw 'Distinct pages must remain available.' }
        $probe.Repeated = $true
        try { [void](Get-IntunerReportRows -Action 'test' -Name 'test' -Select 'Name'); throw 'Repeated page was accepted.' }
        catch { if ($_.Exception.Message -notmatch 'repeated a page') { throw } }
    }
}
catch { $failures.Add(('Report page fingerprint regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerBatchCollections', 'Get-CompliancePolicyPlatform', 'Show-CompliancePoliciesReport')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        $probe = @{ Time = 0.0; Urls = [collections.generic.list[string]]::new(); Rows = @(); Delays = [collections.generic.list[int]]::new(); Attempts = 0; TabTitles = [collections.generic.list[string]]::new() }
        function Get-IntunerBatchClock { $probe.Time }
        function Get-IntunerGraphEndpoint { 'https://graph.microsoft.com' }
        function Start-Sleep { param($Seconds) $probe.Delays.Add([int]$Seconds); $probe.Time += $Seconds }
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
        function Write-IntunerTable { param($Rows, $Property, [switch]$BoldFirstRow, $TabTitle) $probe.Rows = @($Rows); $probe.TabTitle = $TabTitle; $probe.TabTitles.Add($TabTitle) }
        function Write-Host { param($Object, $ForegroundColor) }
        function Wait-IntunerReport { param($ReturnMenu) }
        Show-CompliancePoliciesReport
        $missing = @($probe.Rows | Where-Object Policy -eq 'Missing')
        $ok = @($probe.Rows | Where-Object Policy -eq 'OK')
        if ($missing.Count -ne 1 -or $missing[0].NonCompliantDevices -ne 'Unavailable' -or $ok.Count -ne 1 -or $ok[0].NonCompliantDevices -ne 2 -or ($probe.Delays -join ',') -ne '1' -or $probe.TabTitle -ne 'Windows (2)') { throw 'Policy tabs must count policies without the device baseline; missing responses must remain unavailable and throttled reads must retry.' }
        $probe.TabTitles.Clear()
        function Read-IntunerPlatformSelection { param($ReportName, $ReturnMenu, $ViewName) @('Windows', 'iOS') }
        Show-CompliancePoliciesReport
        if (($probe.TabTitles -join '|') -ne 'Windows (2)|iOS (0)') { throw 'Policy tabs must distinguish platforms and count zero policies without counting the baseline row.' }
    }
}
catch { $failures.Add(('Policy response and first-page batch core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Get-IntunerReportDevices', 'Invoke-IntunerReport')) { $irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
        $script:irGraphCacheIdentity = 'identity'
        $script:irReportForceDeviceRefresh = $false
        $script:irReportDeviceCache = @{ 'devices:v1.0:id,model,operatingSystem:platform:' = @{ Identity = 'identity'; LoadedAtUtc = [datetime]::UtcNow; Fields = @('id', 'operatingSystem', 'model'); PlatformScope = ''; Items = @(@{ id = 'win'; operatingSystem = 'Windows'; model = 'M' }, @{ id = 'ios'; operatingSystem = 'iOS'; model = 'I' }) } }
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
        $irProbe = @{ Time = 0.0; Events = [collections.generic.list[string]]::new(); SlowAttempts = 0; FailNext = $false }
        function Get-IntunerBatchClock { $irProbe.Time }
        function Get-IntunerGraphEndpoint { 'https://graph.microsoft.com' }
        function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
        function Start-Sleep { param($Seconds) $irProbe.Events.Add(('sleep:{0}' -f $Seconds)); $irProbe.Time += $Seconds }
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
        $irProbe = @{ Choice = ''; Fail = $false; Category = 'Apps'; Routed = 0; InputReads = 0 }
        function Show-IntunerHeader { param($View) }
        function Get-IntunerSearchCategories { return @{ Name = $irProbe.Category; Scopes = @('read') } }
        function Show-DeviceLookupMenu { $irProbe.Routed++ }
        function Write-IntunerMenuOption { param($Key, $Text) }
        function Write-Host { param($Object, $ForegroundColor, [switch]$NoNewline) }
        function Write-IntunerBold { param($Text, $ForegroundColor, [switch]$NoNewline) }
        function Read-IntunerMenuSelection { param($Prompt, $ChoiceCount) return '1' }
        function Test-GraphAccess { param($RequiredScopes) return $true }
        function Read-IntunerInput { param($Prompt) $irProbe.InputReads++; return 'Alpha' }
        function ConvertFrom-IntunerSearchQuery { param($SearchTerm) return @{ Text = 'Alpha' } }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-IntunerSearchResults {
            param($Categories, $SearchTerm)
            if ($irProbe.Fail) { throw 'Search failed' }
            return [pscustomobject]@{ Category = 'Apps'; Matches = [collections.generic.list[object]]::new(); Errors = [collections.generic.list[string]]::new() }
        }
        function Get-GraphErrorDetail { param($ErrorRecord) return $ErrorRecord.Exception.Message }
        function Wait-IntunerReport { param($ReturnMenu, [switch]$AllowNextSearch, [ref]$NavigationChoice) $NavigationChoice.Value = $irProbe.Choice }
        foreach ($irCase in @(@{ Choice = 'R'; Fail = $false; Retained = $false }, @{ Choice = 'S'; Fail = $false; Retained = $true }, @{ Choice = 'R'; Fail = $true; Retained = $false })) {
            $irProbe.Choice = $irCase.Choice; $irProbe.Fail = $irCase.Fail; $script:irSearchInventoryCache = @{ cached = 'value' }
            Show-IntunerGlobalSearch
            if ([bool]$script:irSearchInventoryCache.Count -ne $irCase.Retained) { throw 'R must clear search inventories after success or failure; S must retain them.' }
        }
        $irProbe.Category = 'Devices'
        $readsBeforeDeviceRoute = $irProbe.InputReads
        Show-IntunerGlobalSearch
        if ($irProbe.Routed -ne 1 -or $irProbe.InputReads -ne $readsBeforeDeviceRoute) { throw 'Selecting only Devices must open Devices without starting Global Search.' }
    }
}
catch { $failures.Add(('Search refresh navigation core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Get-IntunerSearchCategories', 'Show-IntunerGlobalSearch', 'Read-IntunerMenuSelection', 'ConvertFrom-IntunerSearchQuery')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        $probe = @{ Inputs = [collections.generic.queue[string]]::new(); Options = [collections.generic.list[string]]::new(); Headings = [collections.generic.list[string]]::new(); Selected = @(); Scopes = @(); DeviceLookupOpens = 0; UserLookupOpens = 0 }
        function Show-IntunerHeader { param($View) }
        function Write-IntunerMenuOption { param($Key, $Text) $probe.Options.Add("$Key`:$Text") }
        function Write-IntunerBold { param($Text, $ForegroundColor, [switch]$NoNewline) $probe.Headings.Add($Text) }
        function Write-Host { param($Object, $ForegroundColor) }
        function Show-DeviceLookupMenu { $probe.DeviceLookupOpens++ }
        function Show-UserLookupMenu { $probe.UserLookupOpens++ }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $probe.Inputs.Dequeue() }
        function Test-GraphAccess { param($RequiredScopes) $probe.Scopes = @($RequiredScopes); $true }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-IntunerSearchResults { param($Categories, $SearchTerm) $probe.Selected = @($Categories | ForEach-Object Name) }
        function Wait-IntunerReport { param($ReturnMenu, [switch]$AllowNextSearch, [ref]$NavigationChoice) }
        $expectedNames = @('Apps', 'App Configuration Policies', 'App Protection Policies', 'Devices', 'Autopilot Profiles', 'Enrollment Configurations', 'Policies & Configurations', 'Scripts & Remediations')
        $keys = @('1', '2', '3', '4', '5', '6', '7', '8')
        $previousSelections = $script:reportSelections
        try {
            $script:reportSelections = @{}
            $policyCategory = @(Get-IntunerSearchCategories | Where-Object Name -eq 'Policies & Configurations')
            $scriptCategory = @(Get-IntunerSearchCategories | Where-Object Name -eq 'Scripts & Remediations')
            $policyPaths = @($policyCategory[0].Endpoints | ForEach-Object Path)
            $scriptPaths = @($scriptCategory[0].Endpoints | ForEach-Object Path)
            if ($policyCategory.Count -ne 1 -or ($policyPaths -join '|') -ne 'deviceManagement/deviceConfigurations|deviceManagement/configurationPolicies|deviceManagement/groupPolicyConfigurations|deviceManagement/deviceCompliancePolicies|deviceManagement/windowsFeatureUpdateProfiles|deviceManagement/windowsQualityUpdateProfiles|deviceManagement/windowsDriverUpdateProfiles' -or
                $scriptCategory.Count -ne 1 -or ($scriptPaths -join '|') -ne 'deviceManagement/deviceManagementScripts|deviceManagement/deviceShellScripts|deviceManagement/deviceHealthScripts') {
                throw 'Merged Search categories must retain every policy, script, and remediation inventory.'
            }
            foreach ($index in 0..7) {
                $probe.Options.Clear(); $probe.Headings.Clear()
                $probe.Inputs.Enqueue($keys[$index])
                if ($index -ne 3) { $probe.Inputs.Enqueue('test') }
                Show-IntunerGlobalSearch
                if ($index -eq 3) {
                    if ($probe.DeviceLookupOpens -ne 1) { throw 'Selecting the Devices category must open Devices.' }
                    continue
                }
                if (($probe.Selected -join ',') -ne $expectedNames[$index]) { throw "Shortcut $($keys[$index]) selected the wrong category." }
                if ($index -eq 0) {
                    $expectedOptions = @(for ($i = 0; $i -lt $keys.Count; $i++) { "$($keys[$i]):$($expectedNames[$i])" }) + @('9:Users', '0:All categories', 'M:Multiple categories')
                    if (($probe.Options -join '|') -ne ($expectedOptions -join '|')) {
                        throw ('Global Search menu mismatch: options={0}' -f ($probe.Options -join '|'))
                    }
                }
            }
            $probe.Inputs.Enqueue('0'); $probe.Inputs.Enqueue('test')
            Show-IntunerGlobalSearch
            if (($probe.Selected -join '|') -ne ($expectedNames -join '|')) { throw 'All must search every displayed Global Search category in menu order.' }
            $probe.Inputs.Enqueue('M'); $probe.Inputs.Enqueue('1,7,8'); $probe.Inputs.Enqueue('test')
            Show-IntunerGlobalSearch
            if (($probe.Selected -join '|') -ne 'Apps|Policies & Configurations|Scripts & Remediations') { throw 'Multiple selection must map numbers to the displayed categories.' }
            $probe.Inputs.Enqueue('9')
            Show-IntunerGlobalSearch
            if ($probe.DeviceLookupOpens -ne 1 -or $probe.UserLookupOpens -ne 1) { throw 'Devices must retain its direct lookup, and Users must open the existing user lookup UI.' }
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
catch { $failures.Add(('Devices page benchmark core regression: {0}' -f $_.Exception.Message)) }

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
        function Start-Sleep { param($Seconds) $irProbe.Delays.Add([int][math]::Floor([double]$Seconds)) }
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
        function Invoke-MgGraphRequest { param($Method, $Uri, $ErrorAction) $irProbe.Calls++; if ($irProbe.Calls -eq 1) { throw "HTTP 429`nRetry-After: 61" }; return @{ value = @('recovered') } }
        $irProbe.Calls = 0; $irProbe.Delays.Clear()
        if ((@(Get-GraphCollection -Uri 'page1') -join ',') -ne 'recovered' -or
            $irProbe.Calls -ne 2 -or ($irProbe.Delays -join ',') -ne '60,1') {
            throw 'Collection retries must honor longer Retry-After delays.'
        }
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
        $probe = @{ Answers = [collections.generic.queue[string]]::new(); Prompts = [collections.generic.list[string]]::new(); Counts = [collections.generic.list[object]]::new(); Headers = [collections.generic.list[object]]::new(); Platforms = [collections.generic.list[string]]::new(); Exports = [collections.generic.list[object]]::new(); Selects = [collections.generic.list[string]]::new(); Refresh = [collections.generic.list[bool]]::new(); Drilldowns = [collections.generic.list[object]]::new() }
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
            param($Prompt, [switch]$SingleKey, $CacheKey)
            $probe.Prompts.Add($Prompt)
            if ($CacheKey -and $script:reportSelections.ContainsKey($CacheKey)) { return $script:reportSelections[$CacheKey] }
            return $probe.Answers.Dequeue()
        }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-IntunerReportDevices { param($Platforms, $Select) $probe.Selects.Add($Select); $probe.Refresh.Add([bool]$script:irReportForceDeviceRefresh); $devices }
        function Write-IntunerCountHeader { param($ItemName, [switch]$ShortPercent) $probe.Headers.Add(@{ Name = $ItemName; Short = [bool]$ShortPercent }) }
        function Write-IntunerReportCount {
            param($Label, $Count, $Total, $Color, [switch]$Bold, [switch]$ActivateEnter)
            $row = [pscustomobject]@{ Label = $Label; Count = $Count; Total = $Total; Percent = 0 }
            $probe.Counts.Add($row)
            $script:irReportCountRows.Add($row)
        }
        function Show-IntunerReportList { param($View, $Rows, $Property) $probe.Drilldowns.Add([pscustomobject]@{ View = $View; Rows = @($Rows); Property = @($Property) }) }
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
        if ($probe.Selects[0] -ne 'id,deviceName,serialNumber,operatingSystem,lastSyncDateTime' -or -not $probe.Headers[0].Short -or $probe.Counts[1].Label -ne '0-14 days' -or $probe.Counts[1].Count -ne 3 -or $probe.Counts[7].Count -ne 2) { throw 'Default sync-age buckets must retain device totals and unknown dates.' }
        $probe.Counts.Clear(); $probe.Exports.Clear()
        $devices = @(
            foreach ($days in @(0, 14, 14.5, 15, 30, 30.5, 31, 60, 60.5, 61, 90, 90.5, 91, 180, 180.5, 181, 365, -1)) {
                @{ operatingSystem = 'Windows'; lastSyncDateTime = $irFixedNow.AddDays(-$days).ToString('o') }
            }
            @{ operatingSystem = 'Windows'; lastSyncDateTime = 'invalid' }
            @{ operatingSystem = 'Windows'; lastSyncDateTime = $null }
            @{ operatingSystem = 'iOS'; lastSyncDateTime = $irFixedNow.AddDays(-181).ToString('o') }
        )
        foreach ($answer in @('1', '1', 'C', 'ESC')) { $probe.Answers.Enqueue($answer) }
        Invoke-IntunerReport -Action { Show-DeviceSyncAgeReport }
        if (($probe.Counts.Label -join ',') -ne 'Overall devices,0-14 days,15-30 days,31-60 days,61-90 days,91-180 days,181+ days,Unknown last sync' -or
            (@($probe.Counts | ForEach-Object { $_.Count }) -join ',') -ne '20,4,3,3,3,3,2,2' -or
            @($probe.Counts | Where-Object { $_.Total -ne 20 }).Count -ne 0) {
            throw 'Default sync-age buckets must classify every completed-day boundary once and separate unknown dates.'
        }
        if ($probe.Exports.Count -ne 1 -or $probe.Exports[0].Count -ne 1 -or
            ($probe.Exports[0][0].Property -join ',') -ne 'Label,Count,Total,Percent' -or
            ($probe.Exports[0][0].Rows.Label -join ',') -ne ($probe.Counts.Label -join ',')) {
            throw 'Default sync-age CSV export must include each displayed bucket and the unknown count.'
        }
        $probe.Drilldowns.Clear()
        $devices = @(
            @{ id = 'in-bucket'; deviceName = 'PC-91'; serialNumber = 'S91'; operatingSystem = 'Windows'; lastSyncDateTime = $irFixedNow.AddDays(-91).ToString('o') },
            @{ id = 'outside'; deviceName = 'PC-90'; operatingSystem = 'Windows'; lastSyncDateTime = $irFixedNow.AddDays(-90).ToString('o') }
        )
        $bucketSelection = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('91-180 days'))
        foreach ($answer in @('1', '1', ([string][char]2 + 'ROW:0:' + $bucketSelection), 'ESC')) { $probe.Answers.Enqueue($answer) }
        Invoke-IntunerReport -Action { Show-DeviceSyncAgeReport }
        if ($probe.Drilldowns.Count -ne 1 -or $probe.Drilldowns[0].Rows.Count -ne 1 -or
            $probe.Drilldowns[0].Rows[0].DeviceName -ne 'PC-91' -or
            $probe.Drilldowns[0].Rows[0].LastSyncDateTime -notmatch '2026-09-03') {
            throw 'Activating the 91-180 day bucket must list only its matching device and last-sync timestamp.'
        }
        $probe.Selects.Clear()
        foreach ($answer in @('1', '2', 'ESC')) { $probe.Answers.Enqueue($answer) }
        Invoke-IntunerReport -Action { Show-DeviceSyncAgeReport }
        if ($probe.Selects.Count -ne 0) { throw 'Cancelling threshold input must not fetch devices.' }
    }
}
catch { $failures.Add(('Device sync-age threshold core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Show-DeviceReportsMenu', 'Show-PrimaryUserNotEqualLastLoggedInReport', 'Get-IntunerMenuHelp', 'Test-IntunerGraphFields')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $definition.Name) -Value ($definition.Body.GetScriptBlock())
        }
        $probe = @{
            Answers = [collections.generic.queue[string]]::new()
            Menu = [collections.generic.list[string]]::new()
            Scopes = @()
            Uri = ''
            Rows = @()
            Properties = @()
            TabTitle = ''
            ReturnMenu = ''
            DeviceCalls = 0
            BatchCalls = 0
            Requests = @()
            ApiVersion = ''
            ScopesAllowed = $true
            BatchFailure = $false
            Messages = [collections.generic.list[string]]::new()
        }
        $primaryId = '11111111-1111-1111-1111-111111111111'
        $lastId = '22222222-2222-2222-2222-222222222222'
        $missingId = '33333333-3333-3333-3333-333333333333'
        $otherId = '44444444-4444-4444-4444-444444444444'
        $displayOnlyId = '55555555-5555-5555-5555-555555555555'
        $devices = @(
            @{
                deviceName = 'Matching device'; operatingSystem = 'Windows'; userId = $primaryId
                usersLoggedOn = @(
                    @{ userId = $otherId; lastLogOnDateTime = '2026-12-01T10:00:00Z' }
                    @{ userId = $primaryId; lastLogOnDateTime = '2026-12-02T10:00:00Z' }
                )
            }
            @{
                deviceName = 'Mismatch device'; operatingSystem = 'Android'; userId = $primaryId; userPrincipalName = 'primary@example.test'
                usersLoggedOn = @(
                    @{ userId = $otherId; lastLogOnDateTime = '2026-12-01T10:00:00Z' }
                    @{ userId = $lastId; lastLogOnDateTime = '2026-12-03T10:00:00Z' }
                )
            }
            @{
                deviceName = 'Missing primary name'; operatingSystem = 'Windows'; userId = $primaryId; userPrincipalName = '   '
                usersLoggedOn = @(@{ userId = $lastId; lastLogOnDateTime = '2026-12-04T10:00:00Z' })
            }
            @{
                deviceName = 'Missing directory user'; operatingSystem = 'Windows'; userId = $primaryId; userPrincipalName = 'primary@example.test'
                usersLoggedOn = @(@{ userId = $missingId; lastLogOnDateTime = '2026-12-05T10:00:00Z' })
            }
            @{
                deviceName = 'Invalid directory user'; operatingSystem = 'Windows'; userId = $primaryId; userPrincipalName = 'primary@example.test'
                usersLoggedOn = @(@{ userId = 'bad/id'; lastLogOnDateTime = '2026-12-05T10:00:00Z' })
            }
            @{
                deviceName = 'Display name only'; operatingSystem = 'Windows'; userId = $primaryId; userPrincipalName = 'primary@example.test'
                usersLoggedOn = @(@{ userId = $displayOnlyId; lastLogOnDateTime = '2026-12-05T10:00:00Z' })
            }
            @{
                deviceName = 'No primary user'; operatingSystem = 'iOS'; userId = ''
                usersLoggedOn = @(@{ userId = $lastId; lastLogOnDateTime = '2026-12-03T10:00:00Z' })
            }
            @{
                deviceName = 'No timestamp'; operatingSystem = 'Windows'; userId = $primaryId
                usersLoggedOn = @(@{ userId = $lastId; lastLogOnDateTime = 'invalid' })
            }
        )
        $script:deviceReportScopes = @('DeviceManagementManagedDevices.Read.All')
        $script:userLookupScopes = @('User.Read.All')
        function Show-IntunerHeader { param($View) }
        function Write-IntunerMenuOption { param($Key, $Text) $probe.Menu.Add("$Key|$Text") }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $probe.Answers.Dequeue() }
        function Invoke-IntunerReport { param($Action) & $Action }
        function Test-GraphAccess { param($RequiredScopes) $probe.Scopes = @($RequiredScopes); $probe.ScopesAllowed }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-IntunerReportDevices { param($Platforms, $Select, $ApiVersion) $probe.DeviceCalls++; $probe.Platforms = @($Platforms); $probe.Select = $Select; $probe.ReportApiVersion = $ApiVersion; $devices }
        function Get-IntunerBatchCollections {
            param($Collections, $ApiVersion)
            $probe.BatchCalls++; $probe.Requests = @($Collections); $probe.ApiVersion = $ApiVersion
            if ($probe.BatchFailure) { throw 'Directory lookup failed' }
            foreach ($request in $Collections) {
                $errors = @(); $items = @()
                if ($request.UserId -eq $missingId) { $errors = @('HTTP 404: User not found') }
                elseif ($request.UserId -eq $lastId) { $items = @(@{ userPrincipalName = 'last@example.test' }) }
                elseif ($request.UserId -eq $primaryId) { $items = @(@{ userPrincipalName = 'primary@example.test' }) }
                elseif ($request.UserId -eq $displayOnlyId) { $items = @(@{ displayName = 'Example User' }) }
                else { throw 'Unexpected user lookup' }
                [pscustomobject]@{ Request = $request; Items = $items; Errors = $errors }
            }
        }
        function Write-IntunerTable { param($Rows, $Property, $TabTitle) $probe.Rows = @($Rows); $probe.Properties = @($Property); $probe.TabTitle = $TabTitle }
        function Write-Host { param($Object, $ForegroundColor) $probe.Messages.Add([string]$Object) }
        function Wait-IntunerReport { param($ReturnMenu) $probe.ReturnMenu = $ReturnMenu }

        $probe.Answers.Enqueue('9')
        $probe.Answers.Enqueue('ESC')
        Show-DeviceReportsMenu

        if ('9|Primary user - mismatches' -notin $probe.Menu -or
            $probe.Platforms.Count -ne 0 -or $probe.ReportApiVersion -ne 'beta' -or
            $probe.Select -ne 'id,deviceName,operatingSystem,userId,userPrincipalName,userDisplayName,usersLoggedOn' -or
            ($probe.Scopes -join ',') -ne 'DeviceManagementManagedDevices.Read.All,User.Read.All') {
            throw 'The report must require permissions before using the shared all-platform beta device inventory.'
        }
        $mismatch = @($probe.Rows | Where-Object Hostname -eq 'Mismatch device')[0]
        $missingPrimary = @($probe.Rows | Where-Object Hostname -eq 'Missing primary name')[0]
        $missingUser = @($probe.Rows | Where-Object Hostname -eq 'Missing directory user')[0]
        $invalidUser = @($probe.Rows | Where-Object Hostname -eq 'Invalid directory user')[0]
        $displayUser = @($probe.Rows | Where-Object Hostname -eq 'Display name only')[0]
        if ($probe.Rows.Count -ne 5 -or $mismatch.'Primary user' -ne 'primary@example.test' -or
            $mismatch.'Last logged in user' -ne 'last@example.test' -or
            $mismatch.'Last logon' -ne '2026-12-03T10:00:00Z' -or
            $missingPrimary.'Primary user' -ne 'primary@example.test' -or
            $missingPrimary.'Last logged in user' -ne 'last@example.test' -or
            $missingUser.'Last logged in user' -ne 'Unavailable' -or $invalidUser.'Last logged in user' -ne 'Unavailable' -or
            $displayUser.'Last logged in user' -ne 'Example User' -or
            ($probe.Properties -join ',') -ne 'Hostname,Platform,Primary user,Last logged in user,Last logon' -or
            $probe.TabTitle -ne 'Devices' -or $probe.ReturnMenu -ne 'Device Reports') {
            throw 'The report must show resolved usernames, preserve mismatches and mark unresolved users.'
        }
        if ($probe.BatchCalls -ne 1 -or $probe.ApiVersion -ne 'v1.0' -or $probe.Requests.Count -ne 4 -or
            @($probe.Requests | Where-Object { -not $_.Single -or $_.Url -notmatch '^/users/[0-9a-f-]+\?\$select=id,userPrincipalName,displayName$' }).Count -ne 0 -or
            ($probe.Messages -join ' ') -notmatch 'Could not resolve 2 user\(s\)' -or
            ($probe.Messages -join ' ') -notmatch 'HTTP 404' -or ($probe.Messages -join ' ') -notmatch 'Invalid user ID') {
            throw 'User lookups must be deduplicated and report invalid or unavailable directory users.'
        }
        $helpText = Get-IntunerMenuHelp -View 'Reports -> Devices' -Option @{ Key = '9'; Text = 'Primary user - mismatches' }
        if ($helpText -notmatch 'DeviceManagementManagedDevices.Read.All' -or $helpText -notmatch 'User.Read.All') {
            throw 'Mismatch report help must show both required Graph permissions.'
        }
        $probe.ScopesAllowed = $false
        $deviceCalls = $probe.DeviceCalls; $batchCalls = $probe.BatchCalls
        Show-PrimaryUserNotEqualLastLoggedInReport
        if ($probe.DeviceCalls -ne $deviceCalls -or $probe.BatchCalls -ne $batchCalls) { throw 'Missing user permissions must prevent Graph queries.' }
        $probe.ScopesAllowed = $true
        $probe.BatchFailure = $true; $probe.Messages.Clear()
        Show-PrimaryUserNotEqualLastLoggedInReport
        if (($probe.Messages -join ' ') -notmatch 'user lookup failed: Directory lookup failed') { throw 'Directory query failures must be reported.' }
        $probe.BatchFailure = $false
        $batchCalls = $probe.BatchCalls
        $devices = @($devices | Where-Object deviceName -eq 'Matching device')
        Show-PrimaryUserNotEqualLastLoggedInReport
        if ($probe.Rows.Count -ne 0 -or $probe.BatchCalls -ne $batchCalls) { throw 'No mismatches must not trigger directory lookups.' }
        $probe.Messages.Clear(); $devices = @(@{ userId = $primaryId; deviceName = 'Incomplete' })
        Show-PrimaryUserNotEqualLastLoggedInReport
        if (($probe.Messages -join ' ') -notmatch 'data unavailable' -or $probe.BatchCalls -ne $batchCalls) { throw 'Missing logged-on-user fields must not be shown as an empty mismatch result.' }
    }
}
catch { $failures.Add(('Primary-user mismatch report core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Show-WindowsBatteryReport', 'Format-EndpointAnalyticsScore', 'Test-IntunerGraphFields')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
        }
        $probe = @{ Missing = $true; Messages = [collections.generic.list[string]]::new(); Counts = @{} }
        function Show-IntunerHeader { param($View) }
        function Test-GraphAccess { param($RequiredScopes) return $true }
        function Read-IntunerInput { param($Prompt) return '80' }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-IntunerReportDevices { param($Platforms, $Select) return @{ deviceName = 'PC'; operatingSystem = 'Windows' } }
        function Get-GraphCollection { param($Uri) if ($probe.Missing) { return @{ deviceName = 'PC' } }; return @{ deviceName = 'PC'; batteryHealthScore = $null } }
        function Write-Host { param($Object, $ForegroundColor) $probe.Messages.Add([string]$Object) }
        function Wait-IntunerReport { param($ReturnMenu) }
        function Write-IntunerCountHeader { param($ItemName) }
        function Write-IntunerReportCount { param($Label, $Count, $Total, $Color, [switch]$Bold) $probe.Counts[$Label] = $Count }
        Show-WindowsBatteryReport
        if (($probe.Messages -join ' ') -notmatch 'data unavailable' -or $probe.Counts.Count) { throw 'Missing beta score fields must not produce misleading counts.' }
        $probe.Missing = $false; $probe.Messages.Clear()
        Show-WindowsBatteryReport
        if ($probe.Counts['Score unavailable'] -ne 1 -or $probe.Counts['  Score not reported'] -ne 1) { throw 'A present null score must remain an unavailable device score.' }
    }
}
catch { $failures.Add(('Battery response schema regression: {0}' -f $_.Exception.Message)) }
