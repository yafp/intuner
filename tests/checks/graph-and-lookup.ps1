
function Set-MgRequestContext {
    [CmdletBinding()]
    param([int]$ClientTimeout, [int]$MaxRetry)
    $script:irGraphRequestContextProbe = @{ ClientTimeout = $ClientTimeout; MaxRetry = $MaxRetry }
}

try {
    Set-IntunerGraphRequestContext
    if ($script:irGraphRequestContextProbe.ClientTimeout -ne 60 -or $script:irGraphRequestContextProbe.MaxRetry -ne 0) {
        throw 'Graph SDK requests must use a finite timeout and leave retries to the application.'
    }
}
catch { $failures.Add(('Graph request context core regression: {0}' -f $_.Exception.Message)) }

try {
    $previousIdentity = $script:irGraphCacheIdentity
    $script:irGraphCacheIdentity = 'account-a'
    $cache = @{}
    $written = Invoke-IntunerCache -Action Set -Cache $cache -Key 'devices' -Entry @{ LoadedAtUtc = [datetime]::UtcNow; Items = @('device') }
    $read = Invoke-IntunerCache -Action Get -Cache $cache -Key 'devices'
    if (-not $written -or $read.Identity -ne 'account-a' -or $read.Items[0] -ne 'device') {
        throw 'Cache writes and reads must retain the active Graph account identity.'
    }
    if ($null -ne (Invoke-IntunerCache -Action Get -Cache $cache -Key 'devices' -Identity 'account-b') -or $cache.ContainsKey('devices')) {
        throw 'A cache entry must be removed when read under a different account identity.'
    }
    $cache['expired'] = @{ Identity = 'account-a'; LoadedAtUtc = [datetime]::UtcNow.AddMinutes(-3); Value = 'old' }
    if ($null -ne (Invoke-IntunerCache -Action Get -Cache $cache -Key 'expired') -or $cache.ContainsKey('expired')) {
        throw 'Expired cache entries must be removed rather than returned.'
    }
    if (Invoke-IntunerCache -Action Set -Cache $cache -Key 'wrong-account' -Identity 'account-b' -Entry @{ Value = 'unsafe' }) {
        throw 'Cache writes must be rejected when the requested identity is not the active account.'
    }
    [void](Invoke-IntunerCache -Action Set -Cache $cache -Key 'snapshot' -MaxAgeMinutes 5 -TimestampProperty 'CreatedAtUtc' -Entry @{ CreatedAtUtc = [datetime]::UtcNow; Value = 'complete' })
    if ((Invoke-IntunerCache -Action Get -Cache $cache -Key 'snapshot' -MaxAgeMinutes 5 -TimestampProperty 'CreatedAtUtc').Value -ne 'complete') {
        throw 'Cache expiry must use the requested timestamp and lifetime for longer-lived snapshots.'
    }
}
catch { $failures.Add(('Identity-bound cache core regression: {0}' -f $_.Exception.Message)) }
finally { $script:irGraphCacheIdentity = $previousIdentity }

$previousGraphCacheIdentity = $script:irGraphCacheIdentity
$previousLookupInventoryCache = $script:irLookupInventoryCache
$previousReportDeviceCache = $script:irReportDeviceCache
$previousReportForceDeviceRefresh = $script:irReportForceDeviceRefresh
try {
    & {
        foreach ($name in @('New-ManagedDeviceCollectionUri', 'Get-IntunerReportDevices')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value ($definition.Body.GetScriptBlock())
        }
        $defaultUri = New-ManagedDeviceCollectionUri -Platforms @('Windows') -Select 'id'
        $betaUri = New-ManagedDeviceCollectionUri -Platforms @('Windows') -Select 'id,usersLoggedOn' -ApiVersion beta
        if ($defaultUri -notlike 'https://graph.microsoft.com/v1.0/*' -or
            $betaUri -notlike 'https://graph.microsoft.com/beta/*' -or $betaUri -notmatch '\$filter=') {
            throw 'Device URIs must default to v1.0 and preserve the platform filter for beta.'
        }
        $script:irGraphCacheIdentity = 'test'
        $script:irReportForceDeviceRefresh = $false
        $script:irReportDeviceCache = @{}
        $script:irLookupInventoryCache = @{ devices = @{ LoadedAtUtc = [datetime]::UtcNow; Fields = @('id', 'operatingSystem', 'usersLoggedOn'); Items = @(@{ id = 'cached'; operatingSystem = 'Windows' }) } }
        $probe = @{ Requests = 0 }
        function Get-GraphCollection { param($Uri) if ($Uri -notlike 'https://graph.microsoft.com/beta/*') { throw 'Expected a beta request.' }; $probe.Requests++; return @{ id = 'fresh'; operatingSystem = 'Windows' } }
        $result = @(Get-IntunerReportDevices -Platforms @('Windows') -Select 'id,operatingSystem,usersLoggedOn' -ApiVersion beta)
        $cachedResult = @(Get-IntunerReportDevices -Platforms @('Windows') -Select 'id,operatingSystem,usersLoggedOn' -ApiVersion beta)
        $script:irReportForceDeviceRefresh = $true
        $refreshedResult = @(Get-IntunerReportDevices -Platforms @('Windows') -Select 'id,operatingSystem,usersLoggedOn' -ApiVersion beta)
        if ($result.Count -ne 1 -or $result[0].id -ne 'fresh' -or
            $cachedResult.Count -ne 1 -or $cachedResult[0].id -ne 'fresh' -or $probe.Requests -ne 2 -or
            $refreshedResult.Count -ne 1 -or $refreshedResult[0].id -ne 'fresh') {
            throw 'Beta report snapshots must be reused by API version and refreshed when forced.'
        }
        $script:irReportForceDeviceRefresh = $false
        $script:irReportDeviceCache = @{}
        $probe.Requests = 0
        function Get-GraphCollection {
            param($Uri)
            $probe.Requests++
            $devices = @(@{ id = 'win'; operatingSystem = 'Windows' }, @{ id = 'mac'; operatingSystem = 'macOS' })
            if ($Uri -match '\$filter=') {
                $decoded = [uri]::UnescapeDataString($Uri)
                return @($devices | Where-Object { $decoded.Contains("'$($_.operatingSystem)'") })
            }
            return $devices
        }
        $windows = @(Get-IntunerReportDevices -Platforms @('Windows') -Select 'id,operatingSystem')
        $mac = @(Get-IntunerReportDevices -Platforms @('macOS') -Select 'id,operatingSystem')
        $all = @(Get-IntunerReportDevices -Platforms @() -Select 'id,operatingSystem')
        $windowsAgain = @(Get-IntunerReportDevices -Platforms @('Windows') -Select 'id,operatingSystem')
        if ($windows.Count -ne 1 -or $windows[0].id -ne 'win' -or
            $mac.Count -ne 1 -or $mac[0].id -ne 'mac' -or
            $all.Count -ne 2 -or $windowsAgain.Count -ne 1 -or $windowsAgain[0].id -ne 'win' -or $probe.Requests -ne 3) {
            throw 'Filtered device snapshots must not satisfy other platforms or unfiltered requests.'
        }
    }
}
catch { $failures.Add(('Managed-device API version core regression: {0}' -f $_.Exception.Message)) }
finally {
    $script:irGraphCacheIdentity = $previousGraphCacheIdentity
    $script:irLookupInventoryCache = $previousLookupInventoryCache
    $script:irReportDeviceCache = $previousReportDeviceCache
    $script:irReportForceDeviceRefresh = $previousReportForceDeviceRefresh
}

$previousDeviceTimelineScopes = $script:deviceLookupScopes
$previousAuditTimelineScopes = $script:auditHistoryScopes
try {
    & {
        $definition = $functions | Where-Object Name -eq 'Get-IntunerDeviceTimeline' | Select-Object -First 1
        Set-Item -LiteralPath ('Function:\' + $definition.Name) -Value ($definition.Body.GetScriptBlock())
        $script:deviceLookupScopes = @('device-read')
        $script:auditHistoryScopes = @('audit-read')
        $probe = @{ DenyAudit = $false; FailAudit = $false; FailDevice = $false; AuditCalls = 0; DeviceCalls = 0 }
        function Test-GraphAccess { param($RequiredScopes, [switch]$NoWaitOnMissingScopes) return -not ($probe.DenyAudit -and 'audit-read' -in $RequiredScopes) }
        function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) return $Uri }
        function Get-GraphErrorDetail { param($ErrorRecord) return $ErrorRecord.Exception.Message }
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $ErrorAction)
            $probe.DeviceCalls++
            if ($probe.FailDevice) { throw 'HTTP 503' }
            return @{ lastSyncDateTime = [datetimeoffset]::UtcNow.AddHours(-2).ToString('o'); deviceActionResults = @(
                @{ actionName = 'reboot'; actionState = 'failed'; lastUpdatedDateTime = [datetimeoffset]::UtcNow.AddHours(-1).ToString('o') },
                @{ actionName = 'old'; actionState = 'done'; lastUpdatedDateTime = [datetimeoffset]::UtcNow.AddDays(-31).ToString('o') }
            ) }
        }
        function Get-GraphCollection {
            param($Uri, $OnPage)
            $probe.AuditCalls++
            if ($Uri -notmatch 'auditEvents\?\$filter=') { throw 'Expected a bounded audit query.' }
            & $OnPage @(
                @{ activityDateTime = [datetimeoffset]::UtcNow.AddMinutes(-10).ToString('o'); activity = 'Matched audit'; activityResult = 'success'; resources = @(@{ resourceId = 'device-id' }) },
                @{ activityDateTime = [datetimeoffset]::UtcNow.AddMinutes(-5).ToString('o'); activity = 'Other device'; activityResult = 'success'; resources = @(@{ resourceId = 'other-id' }) },
                @{ activityDateTime = 'invalid'; activity = 'Bad date'; resources = @(@{ resourceId = 'device-id' }) }
            )
            if ($probe.FailAudit) { throw 'HTTP 403' }
        }
        $device = @{ id = 'device-id'; azureADDeviceId = 'entra-id' }
        $result = Get-IntunerDeviceTimeline -Device $device
        if (($result.Rows.Event -join ',') -ne 'Matched audit,Device action reboot: failed,Last reported device sync' -or ($result.Rows.Result -join ',') -ne 'success,failed,success' -or $result.Warnings.Count -ne 0 -or $probe.AuditCalls -ne 1 -or $probe.DeviceCalls -ne 1) { throw 'Timeline must filter device IDs and dates, sort newest first and preserve source states.' }
        $probe.DenyAudit = $true
        $result = Get-IntunerDeviceTimeline -Device $device
        if ($result.Rows.Count -ne 2 -or $result.Warnings.Count -ne 1 -or $probe.AuditCalls -ne 1) { throw 'Missing audit permission must retain device activity and skip the audit request with a warning.' }
        $probe.DenyAudit = $false; $probe.FailAudit = $true
        $result = Get-IntunerDeviceTimeline -Device $device
        if ($result.Rows.Count -ne 2 -or ($result.Warnings -join ' ') -notmatch 'HTTP 403') { throw 'Audit failures must be surfaced without losing device activity.' }
        $probe.FailAudit = $false; $probe.FailDevice = $true
        $result = Get-IntunerDeviceTimeline -Device $device
        if ($result.Rows.Count -ne 1 -or $result.Rows[0].Source -ne 'Intune audit' -or ($result.Warnings -join ' ') -notmatch 'HTTP 503') { throw 'Device request failures must be surfaced without losing audit activity.' }
    }
}
catch { $failures.Add(('Device timeline core regression: {0}' -f $_.Exception.Message)) }
finally {
    $script:deviceLookupScopes = $previousDeviceTimelineScopes
    $script:auditHistoryScopes = $previousAuditTimelineScopes
}

try {
    $pastDate = [datetimeoffset]::UtcNow.AddMinutes(-1).ToString('r')
    if ((Get-IntunerGraphRetryDelay -Attempt 0) -ne 5 -or
        (Get-IntunerGraphRetryDelay -Attempt 1) -ne 10 -or
        (Get-IntunerGraphRetryDelay -Attempt 0 -RetryAfter '7') -ne 7 -or
        (Get-IntunerGraphRetryDelay -Attempt 0 -RetryAfter $pastDate) -ne 1 -or
        (Get-IntunerGraphRetryDelay -Attempt 0 -RetryAfter 'invalid') -ne 5 -or
        $null -ne (Get-IntunerGraphRetryDelay -Attempt 0 -RetryAfter '61') -or
        $null -ne (Get-IntunerGraphRetryDelay -Attempt 2 -RetryAfter '1')) {
        throw 'Retry delays must honor Retry-After, fallback, attempt and maximum-delay limits.'
    }
}
catch { $failures.Add(('Graph retry policy core regression: {0}' -f $_.Exception.Message)) }

$graphLayerSource = Get-Content -LiteralPath (Join-Path $irSourcePath 'Modules\Intuner.Graph.ps1') -Raw
if ($graphLayerSource -match '\b(?:Write-Host|Read-IntunerInput)\b|\$script:irTerminalGui(?:Session|Active)') {
    $failures.Add('Graph data operations must not render output, prompt, or access the Terminal.Gui session.')
}

try {
    & {
        $definition = $functions | Where-Object Name -eq 'Connect-IntunerGraphSession' | Select-Object -First 1
        Set-Item -LiteralPath 'Function:\Connect-IntunerGraphSession' -Value $definition.Body.GetScriptBlock()
        $probe = @{ Mode = 'Success' }
        function Connect-MgGraph { param($ErrorAction) if ($probe.Mode -eq 'Failure') { throw 'Mock sign-in failure' } }
        function Get-MgContext { param($ErrorAction) if ($probe.Mode -ne 'NoContext') { return @{ Scopes = @('User.Read.All') } } }
        $parameters = @{ ErrorAction = 'Stop' }
        if ((Connect-IntunerGraphSession -Parameters $parameters).Status -ne 'Connected') { throw 'Successful authentication must return Connected.' }
        $result = Connect-IntunerGraphSession -Parameters $parameters -RequiredScopes @('Device.Read.All')
        if ($result.Status -ne 'MissingScopes' -or ($result.MissingScopes -join ',') -ne 'Device.Read.All') { throw 'Missing reconnect scopes must be returned explicitly.' }
        $probe.Mode = 'NoContext'
        if ((Connect-IntunerGraphSession -Parameters $parameters).Status -ne 'NoConnection') { throw 'An absent context must not report success.' }
        $probe.Mode = 'Failure'
        $result = Connect-IntunerGraphSession -Parameters $parameters
        if ($result.Status -ne 'Failed' -or $result.Message -ne 'Mock sign-in failure') { throw 'Authentication failures must be returned explicitly.' }
    }
}
catch { $failures.Add(('Graph connection result core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        $waits = [collections.generic.list[double]]::new()
        function Start-Sleep {
            param($Seconds)
            if ($waits.Count -ge 3) { throw 'Retry wait failed to make progress.' }
            $waits.Add([double]$Seconds)
        }
        Wait-IntunerGraphRetry -Seconds 61.25 -Token ([Threading.CancellationToken]::None)
        if ($waits.Count -ne 2 -or $waits[0] -ne 60 -or $waits[1] -ne 1.25) {
            throw 'Long fractional waits must preserve their full duration in bounded intervals.'
        }
    }
}
catch { $failures.Add(('Graph retry wait core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Test-IntunerGraphCollectionResponse', 'Get-GraphCollection')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
        }
        $oldActive = $script:irTerminalGuiActive; $oldSession = $script:irTerminalGuiSession; $oldCallbacks = $script:irGraphOperationCallbacks
        $source = [Threading.CancellationTokenSource]::new()
        $session = [pscustomobject]@{ Token = $source.Token; Messages = [collections.generic.list[int]]::new() }
        $session | Add-Member ScriptMethod EnableCancellation { $this.Token }
        $session | Add-Member ScriptMethod UpdateRetryWait { param($seconds) $this.Messages.Add($seconds) }
        $script:irTerminalGuiActive = $true; $script:irTerminalGuiSession = $session
        $script:irGraphOperationCallbacks = @{
            CancellationToken = { $script:irTerminalGuiSession.EnableCancellation() }
            RetryWait = { param($seconds) $script:irTerminalGuiSession.UpdateRetryWait($seconds) }
        }
        $probe = @{ Calls = 0; Failure = ''; Delay = 0; Cancel = $false }
        function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) $Uri }
        function Wait-IntunerGraphRetry {
            param($Seconds, $Token)
            $probe.Delay = $Seconds
            if ($probe.Cancel) { $source.Cancel() }
            Assert-IntunerOperationActive -Token $Token
        }
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $ErrorAction)
            $probe.Calls++
            if ($Uri -like '*first') { return @{ value = @('first'); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/next' } }
            if ($probe.Calls -eq 2) {
                if ($probe.Failure -eq 'timeout') { throw [TimeoutException]::new('Request timed out') }
                if ($probe.Failure -eq 'task') { throw [Threading.Tasks.TaskCanceledException]::new('Request timed out') }
                $response = [Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode][int]$probe.Failure)
                $response.Headers.TryAddWithoutValidation('Retry-After', '120') | Out-Null
                $exception = [Exception]::new('Mock Graph failure')
                $exception | Add-Member NoteProperty Response $response
                throw $exception
            }
            return @{ value = @('second') }
        }
        try {
            foreach ($case in @('408', '429', '500', '502', '503', '504', 'timeout', 'task')) {
                $probe.Calls = 0; $probe.Failure = $case; $probe.Delay = 0; $session.Messages.Clear()
                $rows = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/first')
                if (($rows -join ',') -ne 'first,second' -or $probe.Calls -ne 3) { throw "GET retry failed for $case." }
                $base = if ($case -in @('timeout', 'task')) { 5 } else { 120 }
                if ($probe.Delay -lt $base -or $probe.Delay -ge ($base + 1)) { throw "Incorrect retry delay for $case." }
                if ($base -eq 120 -and ($session.Messages.Count -ne 2 -or $session.Messages[0] -notin @(120, 121) -or $session.Messages[1] -ne 0)) { throw 'Long retry waits must be visible and then cleared.' }
            }
            $probe.Calls = 0; $probe.Failure = '403'; $failed = $false
            try { [void](Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/first') } catch { $failed = $true }
            if (-not $failed -or $probe.Calls -ne 2) { throw 'Permanent failures must not be retried.' }
            $probe.Calls = 0; $probe.Failure = '429'; $probe.Cancel = $true; $rows = @(); $cancelled = $false
            try { $rows = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/first') }
            catch [OperationCanceledException] { $cancelled = $true }
            if (-not $cancelled -or $rows.Count -or $probe.Calls -ne 2) { throw 'Cancelling a long retry must discard earlier pages.' }
        }
        finally {
            $source.Dispose()
            $script:irTerminalGuiActive = $oldActive; $script:irTerminalGuiSession = $oldSession; $script:irGraphOperationCallbacks = $oldCallbacks
        }
    }
}
catch { $failures.Add(('Graph collection transient retry core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        Add-Type -AssemblyName System.Net.Http -ErrorAction Stop
        $response = [System.Net.Http.HttpResponseMessage]::new()
        try {
            $response.Headers.RetryAfter = [System.Net.Http.Headers.RetryConditionHeaderValue]::new([timespan]::FromSeconds(7))
            if ((Get-IntunerGraphRetryAfter -Headers $response.Headers) -ne '7') { throw 'Typed RetryAfter delta must be read as seconds.' }
            $past = [datetimeoffset]::UtcNow.AddMinutes(-1)
            $response.Headers.RetryAfter = [System.Net.Http.Headers.RetryConditionHeaderValue]::new($past)
            if ((Get-IntunerGraphRetryDelay -Attempt 0 -RetryAfter (Get-IntunerGraphRetryAfter -Headers $response.Headers)) -ne 1) { throw 'Typed RetryAfter date must be parsed.' }
            $legacy = [System.Net.WebHeaderCollection]::new()
            $legacy.Add('Retry-After', '4')
            if ((Get-IntunerGraphRetryAfter -Headers $legacy) -ne '4' -or
                (Get-IntunerGraphRetryAfter -Headers @{ 'Retry-After' = '3' }) -ne '3' -or
                (Get-IntunerGraphRetryAfter -ErrorText "HTTP 503`nRetry-After: $($past.ToString('r'))") -ne $past.ToString('r')) {
                throw 'Legacy, batch, and textual Retry-After headers must be read.'
            }
        }
        finally { $response.Dispose() }
    }
}
catch { $failures.Add(('Graph Retry-After header core regression: {0}' -f $_.Exception.Message)) }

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
        foreach ($status in @('502', '504')) {
            $probe.Calls = 0; $probe.Delays.Clear(); $probe.Failure = $status
            $irRows = @(Get-IntunerReportRows -Action 'mockReport' -Name 'mockDataset' -Select @('DeviceId'))
            if ($irRows.Count -ne 1 -or $probe.Calls -ne 2 -or ($probe.Delays -join ',') -ne '5') { throw ('Read-only report requests must retry HTTP {0}.' -f $status) }
        }
        $probe.Calls = 0; $probe.Delays.Clear()
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $Body, $ContentType, $OutputType, $ErrorAction)
            $probe.Calls++
            if ($probe.Calls -eq 1) {
                $response = [System.Net.Http.HttpResponseMessage]::new([enum]::ToObject([System.Net.HttpStatusCode], 429))
                $response.Headers.RetryAfter = [System.Net.Http.Headers.RetryConditionHeaderValue]::new([timespan]::FromSeconds(3))
                $exception = [System.Exception]::new('Throttled')
                $exception | Add-Member -NotePropertyName Response -NotePropertyValue $response
                throw $exception
            }
            return @{ Schema = @(@{ Column = 'DeviceId' }); Values = @(@('device-1')); TotalRowCount = 1 }
        }
        $irRows = @(Get-IntunerReportRows -Action 'mockReport' -Name 'mockDataset' -Select @('DeviceId'))
        if ($irRows.Count -ne 1 -or $probe.Calls -ne 2 -or ($probe.Delays -join ',') -ne '3') { throw ('Report requests must honor typed RetryAfter headers: rows={0}, calls={1}, delays={2}.' -f $irRows.Count, $probe.Calls, ($probe.Delays -join ',')) }
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $Body, $ContentType, $OutputType, $ErrorAction)
            $probe.Calls++
            if ($probe.Failure -eq '403' -or $probe.Calls -eq 1) { throw ('HTTP {0}' -f $probe.Failure) }
            return @{ Schema = @(@{ Column = 'DeviceId' }); Values = @(@('device-1')); TotalRowCount = 1 }
        }
        $probe.Calls = 0; $probe.Delays.Clear(); $probe.Failure = '403'; $failed = $false
        try { [void](Get-IntunerReportRows -Action 'mockReport' -Name 'mockDataset' -Select @('DeviceId')) } catch { $failed = $true }
        if (-not $failed -or $probe.Calls -ne 1 -or $probe.Delays.Count) { throw 'Permanent report request failures must not be retried.' }
        $reportPages = @{ Mode = 'valid'; Calls = 0 }
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $Body, $ContentType, $OutputType, $ErrorAction)
            $reportPages.Calls++
            $columns = @(@{ Column = 'DeviceId' }, @{ Column = 'State' })
            if ($reportPages.Mode -eq 'schema' -and $reportPages.Calls -eq 2) { $columns = @(@{ Column = 'State' }, @{ Column = 'DeviceId' }) }
            if ($reportPages.Mode -eq 'duplicate') { $columns = @(@{ Column = 'DeviceId' }, @{ Column = 'DeviceId' }) }
            $total = if ($reportPages.Mode -eq 'total' -and $reportPages.Calls -eq 2) { 1 } elseif ($reportPages.Mode -in @('excess', 'empty')) { 0 } else { 2 }
            if ($reportPages.Mode -eq 'empty') { return @{ Schema = $columns; Values = @(); TotalRowCount = $total } }
            return @{ Schema = $columns; Values = ,@("device-$($reportPages.Calls)", 'ready'); TotalRowCount = $total }
        }
        $rows = @(Get-IntunerReportRows -Action 'mockReport' -Name 'mockDataset' -Select @('DeviceId'))
        if ($rows.Count -ne 2 -or $rows[1].DeviceId -ne 'device-2') { throw 'Valid report pages must retain all rows.' }
        $reportPages.Mode = 'empty'; $reportPages.Calls = 0
        if (@(Get-IntunerReportRows -Action 'mockReport' -Name 'mockDataset' -Select @('DeviceId')).Count -ne 0) { throw 'An empty report must remain valid.' }
        foreach ($case in @(@{ Mode = 'schema'; Error = 'changed schema' }, @{ Mode = 'duplicate'; Error = 'duplicate schema' }, @{ Mode = 'total'; Error = 'changing TotalRowCount' }, @{ Mode = 'excess'; Error = 'more rows than TotalRowCount' })) {
            $reportPages.Mode = $case.Mode; $reportPages.Calls = 0; $rows = @(); $errorMessage = ''
            try { $rows = @(Get-IntunerReportRows -Action 'mockReport' -Name 'mockDataset' -Select @('DeviceId')) } catch { $errorMessage = $_.Exception.Message }
            if ($errorMessage -notlike ('*' + $case.Error + '*') -or $rows.Count -ne 0) { throw ('Report {0} must fail without returning partial rows: {1}' -f $case.Mode, $errorMessage) }
        }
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
        foreach ($name in @('Test-IntunerGraphCollectionResponse', 'Get-GraphCollection', 'Get-IntunerBatchCollections')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value ($definition.Body.GetScriptBlock())
        }
        $oldActive = $script:irTerminalGuiActive; $oldSession = $script:irTerminalGuiSession; $oldCallbacks = $script:irGraphOperationCallbacks
        $oldPreference = $script:irShowDataStatus; $oldProgress = $script:irDataProgress
        $session = [pscustomobject]@{ Updates = [collections.generic.list[string]]::new() }
        $session | Add-Member ScriptMethod EnableCancellation { [System.Threading.CancellationToken]::None }
        $session | Add-Member ScriptMethod UpdateProgress { param($pages, $records) $this.Updates.Add(('{0}:{1}' -f $pages, $records)) }
        $script:irTerminalGuiActive = $true; $script:irTerminalGuiSession = $session
        $script:irGraphOperationCallbacks = @{
            CancellationToken = { $script:irTerminalGuiSession.EnableCancellation() }
            PageProgress = { param($count) Add-IntunerPageProgress -RecordCount $count }
        }
        function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) $Uri }
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $ErrorAction)
            if ($Uri -like '*first') { return @{ value = @('one', 'two'); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/next' } }
            return @{ value = @('three') }
        }
        function Invoke-GraphBatch {
            param($Requests, $ApiVersion)
            foreach ($request in $Requests) { @{ id = $request.id; status = 200; body = @{ value = @('one', 'two') } } }
        }
        try {
            $script:irShowDataStatus = $false; $script:irDataProgress = @{ Pages = 0; Records = 0 }
            [void](Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/first')
            if ($session.Updates.Count -or $script:irDataProgress.Pages) { throw 'Disabled data status must not collect or display page counts.' }
            $script:irShowDataStatus = $true
            [void](Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/first')
            if (($session.Updates -join ',') -ne '1:2,2:3') { throw 'Collection progress must count each completed page and its records.' }
            $session.Updates.Clear(); $script:irDataProgress = @{ Pages = 0; Records = 0 }
            [void](Get-IntunerBatchCollections -Collections @(1..21 | ForEach-Object { @{ Url = ('/item{0}' -f $_) } }))
            if (($session.Updates -join ',') -ne '20:40,21:42') { throw 'Batch progress must update once per chunk with cumulative page and record counts.' }
        }
        finally {
            $script:irTerminalGuiActive = $oldActive; $script:irTerminalGuiSession = $oldSession; $script:irGraphOperationCallbacks = $oldCallbacks
            $script:irShowDataStatus = $oldPreference; $script:irDataProgress = $oldProgress
        }
    }
}
catch { $failures.Add(('Graph data progress core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Test-IntunerGraphCollectionResponse', 'Get-GraphCollection', 'Get-IntunerBatchCollections', 'Get-IntunerReportRows', 'Invoke-WithSpinner')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value ($definition.Body.GetScriptBlock())
        }
        $oldActive = $script:irTerminalGuiActive
        $oldSession = $script:irTerminalGuiSession
        $oldCallbacks = $script:irGraphOperationCallbacks
        $session = [pscustomobject]@{ Source = [System.Threading.CancellationTokenSource]::new(); Ended = $false }
        $session | Add-Member -MemberType ScriptMethod -Name EnableCancellation -Value { return $this.Source.Token }
        $session | Add-Member -MemberType ScriptMethod -Name Busy -Value { param($screen) }
        $session | Add-Member -MemberType ScriptMethod -Name EndBusy -Value { $this.Ended = $true }
        $session | Add-Member -MemberType ScriptProperty -Name CancellationRequested -Value { return $this.Source.IsCancellationRequested }
        $script:irTerminalGuiSession = $session
        $script:irTerminalGuiActive = $true
        $script:irGraphOperationCallbacks = @{ CancellationToken = { $script:irTerminalGuiSession.EnableCancellation() } }
        $probe = @{ Calls = 0; BatchCalls = 0 }
        function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) $Uri }
        function Get-IntunerTerminalGuiScreen { return @{} }
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $ErrorAction, $Body, $ContentType, $OutputType)
            $probe.Calls++
            return @{ value = @('first'); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/next' }
        }
        function Invoke-GraphBatch {
            param($Requests, $ApiVersion)
            $probe.BatchCalls++
            $session.Source.Cancel()
            foreach ($request in $Requests) { @{ id = $request.id; status = 200; body = @{ value = @('partial') } } }
        }
        try {
            $cancelled = $false
            try {
                [void](Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/first' -OnPage { param($items) $session.Source.Cancel() })
            }
            catch [System.OperationCanceledException] { $cancelled = $true }
            if (-not $cancelled -or $probe.Calls -ne 1) { throw 'Cancellation between collection pages must prevent the next request.' }

            $session.Source.Dispose(); $session.Source = [System.Threading.CancellationTokenSource]::new()
            $cancelled = $false
            $published = [collections.generic.list[object]]::new()
            try { Get-IntunerBatchCollections -Collections @(1..21 | ForEach-Object { @{ Url = ('/item{0}' -f $_) } }) | ForEach-Object { $published.Add($_) } }
            catch [System.OperationCanceledException] { $cancelled = $true }
            if (-not $cancelled -or $probe.BatchCalls -ne 1 -or $published.Count) { throw 'Cancellation must stop later batch chunks and withhold their results.' }

            $session.Source.Dispose(); $session.Source = [System.Threading.CancellationTokenSource]::new()
            $session.Source.CancelAfter(100)
            $timer = [System.Diagnostics.Stopwatch]::StartNew()
            $cancelled = $false
            try { Wait-IntunerGraphRetry -Seconds 10 -Token $session.Source.Token }
            catch [System.OperationCanceledException] { $cancelled = $true }
            $timer.Stop()
            if (-not $cancelled -or $timer.Elapsed.TotalSeconds -ge 5) { throw 'Cancellation must interrupt a retry wait promptly.' }

            $session.Source.Dispose(); $session.Source = [System.Threading.CancellationTokenSource]::new()
            $probe.Calls = 0
            function Invoke-MgGraphRequest {
                param($Method, $Uri, $ErrorAction, $Body, $ContentType, $OutputType)
                $probe.Calls++
                if ($probe.Calls -eq 2) { $session.Source.Cancel() }
                return @{ Schema = @(@{ Column = 'Id' }); Values = @(@('one')); TotalRowCount = 2 }
            }
            $cancelled = $false
            $published.Clear()
            try { Get-IntunerReportRows -Action 'test' -Name 'test' -Select @('Id') | ForEach-Object { $published.Add($_) } }
            catch [System.OperationCanceledException] { $cancelled = $true }
            if (-not $cancelled -or $probe.Calls -ne 2 -or $published.Count) { throw 'Cancelled paginated reports must not return their staged rows.' }

            $session.Source.Dispose(); $session.Source = [System.Threading.CancellationTokenSource]::new()
            $published.Clear(); $cancelled = $false
            try { Invoke-WithSpinner -Action { 'partial'; $session.Source.Cancel(); 'incomplete' } | ForEach-Object { $published.Add($_) } }
            catch [System.OperationCanceledException] { $cancelled = $true }
            if (-not $cancelled -or $published.Count -or -not $session.Ended) { throw 'The busy wrapper must discard output after cancellation and always stop the indicator.' }
        }
        finally {
            $session.Source.Dispose()
            $script:irTerminalGuiActive = $oldActive
            $script:irTerminalGuiSession = $oldSession
            $script:irGraphOperationCallbacks = $oldCallbacks
        }
    }
}
catch { $failures.Add(('Graph cancellation core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Test-IntunerGraphCollectionResponse', 'Get-GraphCollection')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $definition.Name) -Value ($definition.Body.GetScriptBlock())
        }
        $probe = @{ Mode = 'Throttle'; Calls = 0; Delays = [collections.generic.list[int]]::new() }
        function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) $Uri }
        function Start-Sleep { param($Seconds) $probe.Delays.Add([int][math]::Floor([double]$Seconds)) }
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $ErrorAction)
            $probe.Calls++
            if ($probe.Mode -eq 'Forbidden') { throw 'HTTP 403' }
            if ($probe.Mode -eq 'Repeated') { return @{ value = @('first'); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/first' } }
            if ($Uri -like '*first') { return @{ value = @('first'); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/next' } }
            if ($probe.Mode -eq 'Invalid') { return @{ value = $null } }
            if ($probe.Calls -eq 2) { throw "HTTP 429`nRetry-After: 3" }
            return @{ value = @('second') }
        }
        $items = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/first')
        if (($items -join ',') -ne 'first,second' -or $probe.Calls -ne 3 -or ($probe.Delays -join ',') -ne '3') { throw 'Collection pagination must retry a throttled page using Retry-After.' }
        foreach ($status in @(502, 504)) {
            $probe.Mode = 'Gateway'; $probe.Status = $status; $probe.Calls = 0; $probe.Delays.Clear()
            function Invoke-MgGraphRequest {
                param($Method, $Uri, $ErrorAction)
                $probe.Calls++
                if ($probe.Calls -eq 1) {
                    $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]$probe.Status)
                    $response.Headers.RetryAfter = [System.Net.Http.Headers.RetryConditionHeaderValue]::new([timespan]::FromSeconds(2))
                    $exception = [System.Exception]::new('Gateway error')
                    $exception | Add-Member -NotePropertyName Response -NotePropertyValue $response
                    throw $exception
                }
                return @{ value = @('recovered') }
            }
            $items = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/first')
            if (($items -join ',') -ne 'recovered' -or $probe.Calls -ne 2 -or ($probe.Delays -join ',') -ne '2') { throw ('HTTP {0} must use the typed RetryAfter header.' -f $status) }
        }
        $probe.Calls = 0; $probe.Delays.Clear()
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $ErrorAction)
            $probe.Calls++
            $response = [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Forbidden)
            $exception = [System.Exception]::new('HTTP 502 in unrelated error detail')
            $exception | Add-Member -NotePropertyName Response -NotePropertyValue $response
            throw $exception
        }
        $failed = $false
        try { [void](Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/first') } catch { $failed = $true }
        if (-not $failed -or $probe.Calls -ne 1 -or $probe.Delays.Count) { throw 'A known permanent HTTP status must not be overridden by transient-looking error text.' }
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $ErrorAction)
            $probe.Calls++
            if ($probe.Mode -eq 'Forbidden') { throw 'HTTP 403' }
            if ($probe.Mode -eq 'Repeated') { return @{ value = @('first'); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/first' } }
            if ($Uri -like '*first') { return @{ value = @('first'); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/next' } }
            if ($probe.Mode -eq 'Invalid') { return @{ value = $null } }
            return @{ value = @('second') }
        }
        foreach ($mode in @('Forbidden', 'Repeated', 'Invalid')) {
            $probe.Mode = $mode; $probe.Calls = 0; $probe.Delays.Clear()
            $items = @(); $failed = $false
            try { $items = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/first') } catch { $failed = $true }
            if (-not $failed -or $items.Count -ne 0 -or $probe.Delays.Count -ne 0 -or ($mode -eq 'Forbidden' -and $probe.Calls -ne 1)) { throw ('{0} must fail without retries or partial collection output.' -f $mode) }
        }
    }
}
catch { $failures.Add(('Graph collection pagination and retry core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Get-IntunerLayout', 'Write-IntunerPrompt')) {
            $irDefinition = $functions | Where-Object { $_.Name -eq $irName }
            Set-Item -LiteralPath ('Function:\' + $irDefinition.Name) -Value ($irDefinition.Body.GetScriptBlock())
        }
        $irLines = [collections.generic.list[object]]::new()
        function Write-Host { param($Object, $ForegroundColor, [switch]$NoNewline) $irLines.Add(@{ Text = [string]$Object; Color = [string]$ForegroundColor }) }
        function Write-IntunerBold { param($Text, $ForegroundColor, [switch]$NoNewline) $irLines.Add(@{ Text = [string]$Text; Color = [string]$ForegroundColor }) }
        Write-IntunerPrompt -Prompt 'Press R to reload, or ENTER to return.'
        if ($irLines.Count -eq 0 -or $irLines[0].Text -ne '') { throw 'Navigation tips must start after a blank line.' }
    }
}
catch { $failures.Add(('Shared UI formatting core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Get-IntunerGraphAccess', 'Test-GraphAccess', 'Test-IntunerApplicationAuth', 'Get-IntunerAssignmentRequiredScopes')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        $script:assignmentLookupScopes = @('User.Read.All', 'Device.Read.All')
        $script:appOnlyAssignmentScopes = @('Directory.Read.All')
        $irProbe = @{ Context = @{ TenantId = 'tenant-a'; ClientId = 'client'; AuthType = 'Delegated'; Account = 'user-a'; Environment = 'Global'; Scopes = @('User.Read.All', 'Device.Read.All') } }
        function Get-MgContext { return $irProbe.Context }
        function Invoke-MgGraphRequest { throw 'Unexpected Graph request' }
        $irAccessMessages = [System.Collections.Generic.List[string]]::new()
        $irAcknowledgements = [System.Collections.Generic.List[string]]::new()
        function Write-Host { param($Object, $ForegroundColor) $irAccessMessages.Add([string]$Object) }
        function Read-IntunerInput { param($Prompt) $irAcknowledgements.Add([string]$Prompt); return '' }
        $script:irGraphCacheIdentity = $null
        if (-not (Test-GraphAccess -RequiredScopes @('User.Read.All') -NoWaitOnMissingScopes)) { throw 'Delegated access should succeed.' }
        foreach ($authType in @('Delegated', 'AppOnly')) {
            $irProbe.Context.AuthType = $authType
            $irProbe.Context.Scopes = @('User.ReadWrite.All', 'DeviceManagementConfiguration.ReadWrite.All')
            if (-not (Test-GraphAccess -RequiredScopes @('User.Read.All', 'DeviceManagementConfiguration.Read.All') -NoWaitOnMissingScopes) -or
                (Test-GraphAccess -RequiredScopes @('DeviceManagementManagedDevices.PrivilegedOperations.All') -NoWaitOnMissingScopes) -or
                (Test-GraphAccess -RequiredScopes @('Unknown.Read.All') -NoWaitOnMissingScopes)) {
                throw 'Higher permissions must satisfy only their explicitly mapped read scopes.'
            }
            $irProbe.Context.Scopes = @('User.Read.All')
            if (Test-GraphAccess -RequiredScopes @('User.ReadWrite.All') -NoWaitOnMissingScopes) { throw 'Read access must not satisfy a write permission.' }
        }
        $irProbe.Context.AuthType = 'Delegated'; $irProbe.Context.Scopes = @('User.Read.All', 'Device.Read.All')
        foreach ($name in @('DeviceManagementManagedDevices', 'DeviceManagementConfiguration', 'DeviceManagementScripts', 'DeviceManagementApps', 'DeviceManagementRBAC', 'DeviceManagementServiceConfig', 'User', 'Device', 'Group', 'Directory', 'Organization')) {
            if (-not (Test-IntunerGraphScope -RequiredScope ($name + '.Read.All') -GrantedScopes @(($name + '.ReadWrite.All')))) { throw ('Expected documented higher permission for {0}.' -f $name) }
        }
        [void](Test-GraphAccess -RequiredScopes @('User.Read.All') -NoWaitOnMissingScopes)
        $script:irLookupInventoryCache['users'] = 'cached'
        $script:irLookupSummaryCache['users'] = 'cached'
        $script:irSearchInventoryCache['apps'] = 'cached'
        $script:irDeviceAssignmentCategorySnapshots['Apps'] = 'cached'
        $script:irDeviceMembershipCache = 'cached'
        $script:irDeviceAppStateCache = 'cached'
        [void](Test-GraphAccess -RequiredScopes @('User.Read.All') -NoWaitOnMissingScopes)
        if ($script:irLookupInventoryCache['users'] -ne 'cached' -or $script:irSearchInventoryCache['apps'] -ne 'cached') { throw 'The same Graph identity must retain caches.' }
        foreach ($field in @('Account', 'TenantId', 'ClientId', 'Environment', 'Scopes', 'AuthType')) {
            $irProbe.Context[$field] = switch ($field) { 'Scopes' { @('User.Read.All', 'Device.Read.All', 'new-scope') } 'AuthType' { 'AppOnly' } default { 'changed-' + $field } }
            [void](Test-GraphAccess -RequiredScopes @('User.Read.All') -NoWaitOnMissingScopes)
            if ($script:irLookupInventoryCache.Count -or $script:irLookupSummaryCache.Count -or $script:irSearchInventoryCache.Count -or $script:irDeviceAssignmentCategorySnapshots.Count -or $script:irDeviceMembershipCache -or $script:irDeviceAppStateCache) { throw ('Changing {0} must clear all session caches.' -f $field) }
            $script:irLookupInventoryCache['users'] = 'cached'
            $script:irLookupSummaryCache['users'] = 'cached'
            $script:irSearchInventoryCache['apps'] = 'cached'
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
        $irProbe.Context.TenantId = 'tenant-a'
        $irProbe.Context.Scopes = @('User.Read.All')
        $accessResult = Get-IntunerGraphAccess -RequiredScopes @('User.Read.All', 'Device.Read.All')
        if ($accessResult.Status -ne 'MissingScopes' -or ($accessResult.MissingScopes -join ',') -ne 'Device.Read.All' -or $accessResult.Message -notmatch 'Device\.Read\.All') {
            throw 'Graph access evaluation must return a structured missing-permissions result.'
        }
        $irAccessMessages.Clear()
        $irAcknowledgements.Clear()
        if (Test-GraphAccess -RequiredScopes @('User.Read.All', 'Device.Read.All', 'Group.Read.All')) { throw 'Missing permissions must block access.' }
        $irText = $irAccessMessages -join ' '
        if ($irText -notmatch 'Device\.Read\.All' -or $irText -notmatch 'Group\.Read\.All' -or $irText -match 'User\.Read\.All' -or $irText -notmatch 'About' -or $irText -notmatch 'all missing listed' -or $irText -notmatch 'reconnect action' -or $irAcknowledgements.Count -ne 1) { throw 'Delegated missing-scope feedback must identify only missing scopes and explain the explicit About workflow.' }
        $irProbe.Context.AuthType = 'AppOnly'
        $irAccessMessages.Clear()
        if (Test-GraphAccess -RequiredScopes @('Device.Read.All')) { throw 'Missing application permissions must block access.' }
        $irText = $irAccessMessages -join ' '
        if ($irText -notmatch 'application permissions' -or $irText -notmatch 'administrator' -or $irText -match 'About') { throw 'Application permission feedback must direct the user to an administrator, not delegated consent.' }
        $irProbe.Context.AuthType = 'UserProvidedAccessToken'
        $irAccessMessages.Clear()
        if (Test-GraphAccess -RequiredScopes @('Device.Read.All')) { throw 'Missing token permissions must block access.' }
        if (($irAccessMessages -join ' ') -notmatch 'new token') { throw 'Supplied-token feedback must explain that a new token is needed.' }
        $irAccessMessages.Clear()
        $irAcknowledgements.Clear()
        if (Test-GraphAccess -RequiredScopes @('Device.Read.All') -NoWaitOnMissingScopes) { throw 'Background permission checks must still block access.' }
        if (($irAccessMessages -join ' ') -notmatch 'Device\.Read\.All' -or $irAcknowledgements.Count -ne 0) { throw 'Background missing-scope checks must report the scope without waiting.' }
    }
}
catch { $failures.Add(('Graph session cache and assignment permissions core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        $definition = $functions | Where-Object Name -eq 'Invoke-ManagedDeviceSync' | Select-Object -First 1
        Set-Item -LiteralPath 'Function:\Invoke-ManagedDeviceSync' -Value ($definition.Body.GetScriptBlock())
        $probe = @{ Allowed = $true; Uris = [collections.generic.list[string]]::new(); Messages = [collections.generic.list[string]]::new() }
        function Test-GraphAccess { param($RequiredScopes) $probe.Allowed }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) $Uri }
        function Invoke-MgGraphRequest { param($Method, $Uri, $ErrorAction) if ($Method -ne 'POST') { throw 'Expected POST.' }; $probe.Uris.Add($Uri) }
        function Write-Host { param($Object, $ForegroundColor) $probe.Messages.Add([string]$Object) }
        Invoke-ManagedDeviceSync -DeviceId 'id/part?x#y% z'
        if ($probe.Uris.Count -ne 1 -or $probe.Uris[0] -ne 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices/id%2Fpart%3Fx%23y%25%20z/syncDevice' -or
            ($probe.Messages -join ' ') -notmatch 'accepted') { throw 'Sync must encode the device ID as one path segment.' }
        $probe.Allowed = $false
        Invoke-ManagedDeviceSync -DeviceId 'another'
        if ($probe.Uris.Count -ne 1 -or ($probe.Messages -join ' ') -notmatch 'not sent') { throw 'Sync must still enforce access before sending.' }
    }
}
catch { $failures.Add(('Managed-device sync URI core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        $definition = $functions | Where-Object Name -eq 'Resolve-IntunerAssignmentTargets' | Select-Object -First 1
        $writesMatches = $definition.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                $node.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and $node.Left.VariablePath.UserPath -ieq 'matches'
        }, $true)
        if (@($writesMatches).Count) { throw 'Assignment evaluation must not assign to the automatic Matches variable.' }
        Set-Item -LiteralPath 'Function:\Resolve-IntunerAssignmentTargets' -Value ($definition.Body.GetScriptBlock())
        $result = @(Resolve-IntunerAssignmentTargets -Assignments @(@{ target = @{ '@odata.type' = '#microsoft.graph.allDevicesAssignmentTarget' }; intent = 'required' }) -Contexts @(@{ Kind = 'Device'; Label = 'Device'; Groups = @{}; Complete = $true }))
        if ($result.Count -ne 1 -or $result[0].Context -ne 'Device') { throw 'Renaming the match flag must preserve assignment resolution.' }
    }
}
catch { $failures.Add(('Assignment match-variable core regression: {0}' -f $_.Exception.Message)) }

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
            if ($Uri -match '/users') { return @{ value = @(@{ id = '1'; displayName = 'Florian Test'; userPrincipalName = 'florian@contoso.com'; mail = 'florian@contoso.com'; mailNickname = 'florian'; department = 'Engineering'; officeLocation = 'Redmond'; companyName = 'Fabrikam'; jobTitle = 'Systems Engineer' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/users?$skiptoken=next' } }
            if ($Uri -notmatch '/deviceManagement/managedDevices') { throw 'Device search must query only Intune-managed devices.' }
            return @{ value = @(@{ id = '1'; deviceName = 'CHAR_HOSTNAME-01' }); '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?$skiptoken=next' }
        }
        $irUserSelect = 'id,displayName,userPrincipalName,mail,mailNickname,department,officeLocation,companyName,jobTitle'
        foreach ($irCollection in @('users', 'devices')) {
            $irSelect = if ($irCollection -eq 'users') { $irUserSelect } else { 'id,deviceName' }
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
            else {
                $irWildcard = @(Find-IntunerLookupMatches -Collection users -SearchTerm 'flo*test' -Select $irSelect)
                $irAllUsers = @(Find-IntunerLookupMatches -Collection users -SearchTerm '*' -Select $irSelect)
                if ($irWildcard.Count -ne 1 -or $irWildcard[0].id -ne '1' -or $irAllUsers.Count -ne 4) { throw 'User * wildcards must match ordered substrings and * must include every user.' }
            }
            if ($irTest.Uris.Count -ne $irRequestCountAfterFirstSearch) { throw 'Repeated substring searches must reuse the short-lived inventory snapshot.' }
            if (@(Find-IntunerLookupMatches -Collection $irCollection -SearchTerm 'nomatch' -Select $irSelect).Count -ne 0) { throw 'No-match search failed.' }
        }
        if (@(Find-IntunerLookupMatches -Collection users -SearchTerm 'DDLE@' -Select $irUserSelect).Count -ne 1) { throw 'Email substring search failed.' }
        foreach ($irSearchField in @(@('Engineering', 'Department'), @('Redmond', 'Office'), @('Fabrikam', 'Company'), @('Systems Engineer', 'Job Title'))) {
            $irFieldMatches = @(Find-IntunerLookupMatches -Collection users -SearchTerm $irSearchField[0] -Select $irUserSelect)
            if ($irFieldMatches.Count -ne 1 -or $irFieldMatches[0].id -ne '1') {
                throw ('User lookup must match the {0} field for "{1}"; matched {2} records.' -f $irSearchField[1], $irSearchField[0], $irFieldMatches.Count)
            }
        }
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
        if ($functionBodies['Show-DeviceLookupMenu'] -notmatch '\* = wildcard' -or $functionBodies['Show-UserLookupMenu'] -notmatch '\* = wildcard' -or
            $functionBodies['Get-IntunerUserDevices'] -notmatch 'serialNumber' -or
            $functionBodies['Get-IntunerUserDevices'] -notmatch 'Serial = \$device\.serialNumber' -or
            $functionBodies['Invoke-UserLookup'] -notmatch "'Name', 'Serial'") { throw 'Devices must explain * wildcards and user device results must include serial numbers.' }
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
            if (($irTest.Events -join ',') -ne 'prompt' -or $irTest.Requests.Count -ne 0 -or $irTest.Rows.Count -ne 0) {
                throw 'Users must show its search prompt without loading or rendering directory totals.'
            }
        }
        $irTest.Requests.Clear(); $irTest.Rows.Clear(); $irTest.Events.Clear()
        Show-DeviceLookupMenu
        if ($irTest.View -ne 'Devices') { throw 'Devices must use the concise heading.' }
        if (($irTest.Events -join ',') -ne 'prompt' -or $irTest.Requests.Count -ne 0 -or $irTest.Rows.Count -ne 0) { throw 'Devices must show its search prompt without loading or rendering counts.' }
        [void](Find-IntunerLookupMatches -Collection devices -SearchTerm '*' -Select $script:irDeviceLookupSelect)
        if ($irTest.Requests.Count -ne 2 -or @($irTest.Requests | Where-Object { $_.Uri -match '/\$count' }).Count -ne 0) {
            throw 'Devices must defer its managed-device inventory query until the user starts a search.'
        }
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
        $script:irLookupInventoryCache = @{ users = 'cached'; devices = 'keep' }
        $script:irLookupSummaryCache = @{ users = 'cached'; devices = 'keep' }
        $irAnswers = [collections.generic.queue[string]]::new()
        $irAnswers.Enqueue(([string][char]1 + 'RELOAD')); $irAnswers.Enqueue('ESC')
        function Read-IntunerInput { param($Prompt) return $irAnswers.Dequeue() }
        Show-UserLookupMenu
        if ($script:irLookupInventoryCache.ContainsKey('users') -or $script:irLookupSummaryCache.ContainsKey('users') -or
            $script:irLookupInventoryCache.devices -ne 'keep' -or $script:irLookupSummaryCache.devices -ne 'keep') {
            throw 'User Reload must clear both user caches without affecting device caches.'
        }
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
            foreach ($irItemName in @('users', 'Windows devices', 'assigned scripts')) {
                foreach ($irShort in @($false, $true)) {
                    [void]$irCountOutput.Clear()
                    Write-IntunerCountHeader -ItemName $irItemName -ShortPercent:$irShort
                    $irHeader = $irCountOutput.ToString()
                    if ($irHeader.Length -ne (2 * ($irContentWidth - 2)) -or $irHeader.Substring(0, $irContentWidth - 2) -notmatch '^Result\s+Count\s+%$') { throw 'Count headers must fit and use % for all object types.' }
                }
            }
        }
    }
}
catch { $failures.Add(('Count row width core regression: {0}' -f $_.Exception.Message)) }
