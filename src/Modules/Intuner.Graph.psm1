#requires -Version 7.6

function Get-IntunerGraphEndpoint {
    <#
    .SYNOPSIS
        Resolves the Graph endpoint for the active session.
    .DESCRIPTION
        Uses the Graph SDK environment instead of assuming the global cloud.
    .EXAMPLE
        Get-IntunerGraphEndpoint
    .EXAMPLE
        Get-Help Get-IntunerGraphEndpoint -Full
    .NOTES
        Fails when the session or environment cannot be resolved.
    .LINK
        https://learn.microsoft.com/graph/deployments
    #>
    $context = Get-MgContext -ErrorAction Stop
    if ($null -eq $context -or [string]::IsNullOrWhiteSpace([string]$context.Environment)) { throw 'The active Graph environment is unavailable.' }
    $environment = Get-MgEnvironment -Name ([string]$context.Environment) -ErrorAction Stop
    $endpoint = [string]$environment.GraphEndpoint
    $parsed = $null
    if (-not [uri]::TryCreate($endpoint, [UriKind]::Absolute, [ref]$parsed) -or $parsed.Scheme -ne 'https' -or $parsed.UserInfo -or $parsed.AbsolutePath -ne '/' -or $parsed.Query -or $parsed.Fragment) {
        throw 'The active Graph environment has an invalid endpoint.'
    }
    return $parsed.GetLeftPart([UriPartial]::Authority).TrimEnd('/')
}

function Set-IntunerGraphRequestContext {
    <#
    .SYNOPSIS
        Configures bounded Microsoft Graph SDK requests without SDK retries.
    .DESCRIPTION
        Sets a 60-second HTTP timeout and disables SDK retries so application-level retry handling remains the only retry policy.
    .EXAMPLE
        Set-IntunerGraphRequestContext
    .EXAMPLE
        Get-Help Set-IntunerGraphRequestContext -Full
    .NOTES
        Call before each Graph SDK request; paginated and batch reads apply the application's bounded transient retry policy.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.graph.authentication/set-mgrequestcontext
    #>
    Set-MgRequestContext -ClientTimeout 60 -MaxRetry 0 -ErrorAction Stop | Out-Null
}

function Resolve-IntunerGraphUri {
    <#
    .SYNOPSIS
        Resolves an application Graph URL against the current cloud.
    .DESCRIPTION
        Translates global-cloud template URLs and rejects URLs outside the active Graph endpoint.
    .PARAMETER uri
        Absolute Graph URL to validate.
    .PARAMETER allowGlobalTemplate
        Translate an initial global-cloud template to the active endpoint.
    .EXAMPLE
        Resolve-IntunerGraphUri -Uri 'https://graph.microsoft.com/v1.0/users' -AllowGlobalTemplate
    .EXAMPLE
        Get-Help Resolve-IntunerGraphUri -Full
    .NOTES
        Paging links must already belong to the active endpoint.
    .LINK
        https://learn.microsoft.com/graph/deployments
    #>
    param([Parameter(Mandatory)][string]$uri, [switch]$allowGlobalTemplate)
    $endpoint = Get-IntunerGraphEndpoint
    $global = 'https://graph.microsoft.com'
    if ($allowGlobalTemplate -and $uri.StartsWith($global + '/', [StringComparison]::OrdinalIgnoreCase)) { $uri = $endpoint + $uri.Substring($global.Length) }
    $parsed = $null
    if (-not [uri]::TryCreate($uri, [UriKind]::Absolute, [ref]$parsed) -or $parsed.UserInfo -or $parsed.Fragment -or $parsed.GetLeftPart([UriPartial]::Authority) -ine $endpoint) { throw 'Graph URL does not belong to the active cloud endpoint.' }
    return $uri
}

function Test-IntunerGraphCollectionResponse {
    <#
    .SYNOPSIS
        Validates a Graph collection response.
    .DESCRIPTION
        Requires a non-null value array without null records.
    .PARAMETER response
        Graph response body to validate.
    .EXAMPLE
        Test-IntunerGraphCollectionResponse -Response @{ value = @() }
    .EXAMPLE
        Get-Help Test-IntunerGraphCollectionResponse -Full
    .NOTES
        Missing or malformed collections are not evidence of an empty result.
    .LINK
        https://learn.microsoft.com/graph/paging
    #>
    param([AllowNull()][object]$response)
    $hasValue = if ($response -is [System.Collections.IDictionary]) { $response.Contains('value') } else { $null -ne $response -and $null -ne $response.PSObject.Properties['value'] }
    return $hasValue -and $null -ne $response.value -and $response.value -is [System.Collections.IList] -and @($response.value | Where-Object { $null -eq $_ }).Count -eq 0
}

function Get-IntunerGraphRetryDelay {
    <#
    .SYNOPSIS
        Determines the bounded delay for a transient Graph retry.
    .DESCRIPTION
        Uses Retry-After seconds or an HTTP date when supplied, otherwise exponential backoff.
        Returns no delay after two retries, or above 60 seconds unless longer waits are explicitly allowed.
    .PARAMETER attempt
        Zero-based number of retries already attempted.
    .PARAMETER retryAfter
        Optional Retry-After header value.
    .PARAMETER allowLongDelay
        Allow server-directed waits longer than 60 seconds.
    .EXAMPLE
        Get-IntunerGraphRetryDelay -Attempt 0 -RetryAfter '3'

        Returns a three-second delay for the first retry.
    .EXAMPLE
        Get-IntunerGraphRetryDelay -Attempt 1

        Returns the ten-second fallback delay for the second retry.
    .NOTES
        Callers classify transient failures and handle exhaustion; this helper does not sleep.
    .LINK
        https://learn.microsoft.com/graph/throttling
    #>
    param([int]$attempt, [string]$retryAfter, [switch]$allowLongDelay)

    if ($attempt -ge 2) { return }
    $delay = 5 * [math]::Pow(2, $attempt)
    $seconds = 0
    if ([int]::TryParse($retryAfter, [ref]$seconds)) { $delay = [math]::Max(1, $seconds) }
    elseif ($retryAfter) {
        $retryDate = [datetimeoffset]::MinValue
        if ([datetimeoffset]::TryParse($retryAfter, [ref]$retryDate)) { $delay = [math]::Max(1, [math]::Ceiling(($retryDate - [datetimeoffset]::UtcNow).TotalSeconds)) }
    }
    if ($allowLongDelay -or $delay -le 60) { return $delay }
}

function Get-IntunerGraphRetryAfter {
    <#
    .SYNOPSIS
        Reads a Retry-After value from a Graph response.
    .DESCRIPTION
        Handles typed HTTP headers, dictionary-style headers and error text.
    .PARAMETER headers
        Response headers, if available.
    .PARAMETER errorText
        Error text that may include a Retry-After header.
    .EXAMPLE
        Get-IntunerGraphRetryAfter -Headers @{ 'Retry-After' = '3' }
    .EXAMPLE
        Get-Help Get-IntunerGraphRetryAfter -Full
    .NOTES
        Returns an empty string when no header is available.
    .LINK
        https://learn.microsoft.com/graph/throttling
    #>
    param([AllowNull()][object]$headers, [string]$errorText = '')
    $value = if ($null -ne $headers) { [string]$headers.RetryAfter } else { '' }
    if (-not $value -and $headers -is [System.Collections.Specialized.NameValueCollection]) { $value = [string]$headers['Retry-After'] }
    if (-not $value -and $null -ne $headers) { $value = [string]$headers.'Retry-After' }
    if (-not $value -and $errorText -match '(?im)^\s*Retry-After:\s*([^\r\n]+)') { $value = $Matches[1].Trim() }
    return $value
}

function Get-IntunerOperationCancellationToken {
    <#
    .SYNOPSIS
        Enables cancellation of the current paginated read.
    .DESCRIPTION
        Returns the busy view's cancellation token, or a non-cancellable token outside an active view.
    .EXAMPLE
        Get-IntunerOperationCancellationToken
    .EXAMPLE
        $token = Get-IntunerOperationCancellationToken
    .NOTES
        Does not enable cancellation for state-changing requests.
    .LINK
        https://learn.microsoft.com/dotnet/standard/threading/cancellation-in-managed-threads
    #>
    if ($script:irTerminalGuiActive -and $null -ne $script:irTerminalGuiSession) {
        return $script:irTerminalGuiSession.EnableCancellation()
    }
    return [System.Threading.CancellationToken]::None
}

function Assert-IntunerOperationActive {
    <#
    .SYNOPSIS
        Stops a cancelled read without returning partial results.
    .DESCRIPTION
        Throws an explicit cancellation error when Escape was requested.
    .PARAMETER token
        Cancellation token for the current operation.
    .EXAMPLE
        Assert-IntunerOperationActive -Token ([System.Threading.CancellationToken]::None)
    .EXAMPLE
        Get-Help Assert-IntunerOperationActive -Full
    .NOTES
        Call between requests and before publishing results.
    .LINK
        https://learn.microsoft.com/dotnet/standard/threading/cancellation-in-managed-threads
    #>
    param([System.Threading.CancellationToken]$token)
    if ($token.IsCancellationRequested) { throw [System.OperationCanceledException]::new('Operation cancelled; partial results were discarded.') }
}

function Wait-IntunerGraphRetry {
    <#
    .SYNOPSIS
        Waits for a retry delay or cancellation.
    .DESCRIPTION
        Respects the full Graph retry delay unless the active read is cancelled.
    .PARAMETER seconds
        Retry delay in seconds.
    .PARAMETER token
        Cancellation token for the current operation.
    .EXAMPLE
        Wait-IntunerGraphRetry -Seconds 1 -Token ([System.Threading.CancellationToken]::None)
    .EXAMPLE
        Get-Help Wait-IntunerGraphRetry -Full
    .NOTES
        Without a cancellable view, uses the normal PowerShell sleep.
    .LINK
        https://learn.microsoft.com/graph/throttling
    #>
    param([double]$seconds, [System.Threading.CancellationToken]$token)
    do {
        Assert-IntunerOperationActive -Token $token
        $interval = [math]::Min(60.0, $seconds)
        if ($token.CanBeCanceled) { [void]$token.WaitHandle.WaitOne([timespan]::FromSeconds($interval)) }
        else { Start-Sleep -Seconds $interval }
        $seconds -= $interval
    } while ($seconds -gt 0)
    Assert-IntunerOperationActive -Token $token
}

function Get-GraphCollection {
    <#
    .SYNOPSIS
        Reads every page, rejects malformed or repeated pages, and retries transient failures.
    .DESCRIPTION
        Reads every page of a Graph collection by following its @odata.nextLink.
    .PARAMETER uri
        Graph collection endpoint; all @odata.nextLink pages are followed.
    .PARAMETER retryThrottle
        Retry transient GET failures twice by default; pass false to disable retries.
    .PARAMETER onPage
        Optional callback receiving each validated page; the caller must discard staged output if retrieval fails.
    .EXAMPLE
        Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices'
    .EXAMPLE
        Get-Help Get-GraphCollection -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string]$uri, [switch]$retryThrottle = $true, [scriptblock]$onPage)

    $cancelToken = Get-IntunerOperationCancellationToken
    $results = [System.Collections.Generic.List[object]]::new()
    $nextUri = Resolve-IntunerGraphUri -Uri $uri -AllowGlobalTemplate
    $seenUris = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    while (-not [string]::IsNullOrWhiteSpace($nextUri)) {
        Assert-IntunerOperationActive -Token $cancelToken
        if (-not $seenUris.Add($nextUri)) { throw 'Graph collection returned a repeated paging URL.' }
        $attempt = 0
        while ($true) {
            try {
                Set-IntunerGraphRequestContext
                $response = Invoke-MgGraphRequest -Method GET -Uri $nextUri -ErrorAction Stop
                break
            }
            catch {
                $errorText = '{0} {1}' -f $_.Exception.Message, $_.ErrorDetails.Message
                $status = $_.Exception.Response.StatusCode
                $exception = $_.Exception
                $timedOut = $false
                while ($null -ne $exception) {
                    if ($exception -is [TimeoutException] -or $exception -is [System.Threading.Tasks.TaskCanceledException]) { $timedOut = $true; break }
                    $exception = $exception.InnerException
                }
                $transient = if ($null -ne $status) { $status -in @(408, 429, 500, 502, 503, 504) } else { $timedOut -or $errorText -match '(?i)\b(?:408|429|500|502|503|504)\b|TooManyRequests|Too Many Requests|RequestTimeout|Request Timeout|InternalServerError|Internal Server Error|BadGateway|Bad Gateway|ServiceUnavailable|Service Unavailable|GatewayTimeout|Gateway Timeout|timed?\s*out' }
                if (-not $retryThrottle -or -not $transient) { throw }
                $retryAfter = Get-IntunerGraphRetryAfter -Headers $_.Exception.Response.Headers -ErrorText $errorText
                $delay = Get-IntunerGraphRetryDelay -Attempt $attempt -RetryAfter $retryAfter -AllowLongDelay
                if ($null -eq $delay) { throw }
                $delay += [Random]::Shared.NextDouble()
                Assert-IntunerOperationActive -Token $cancelToken
                $showWait = $delay -gt 60 -and $script:irTerminalGuiActive -and $null -ne $script:irTerminalGuiSession
                if ($showWait) { $script:irTerminalGuiSession.UpdateRetryWait([int][math]::Ceiling($delay)) }
                try { Wait-IntunerGraphRetry -Seconds $delay -Token $cancelToken }
                finally { if ($showWait) { $script:irTerminalGuiSession.UpdateRetryWait(0) } }
                $attempt++
            }
        }
        Assert-IntunerOperationActive -Token $cancelToken
        if (-not (Test-IntunerGraphCollectionResponse -Response $response)) { throw 'Graph collection returned a missing or invalid value array.' }
        if ($null -ne $onPage) { [void](& $onPage @($response.value)) }
        else { foreach ($item in $response.value) { $results.Add($item) } }
        Add-IntunerPageProgress -RecordCount @($response.value).Count
        $nextUri = $response.'@odata.nextLink'
        if ($nextUri) { $nextUri = Resolve-IntunerGraphUri -Uri $nextUri }
    }

    Assert-IntunerOperationActive -Token $cancelToken
    return $results.ToArray()
}

function New-ManagedDeviceCollectionUri {
    <#
    .SYNOPSIS
        Builds a managed-device collection URI and filters at Graph for a single platform.
    .DESCRIPTION
        Builds a managed-device collection URI and filters at Graph for a single platform.
    .PARAMETER platforms
            Operating-system names selected for this report; an empty list selects all platforms.
    .PARAMETER select
        Comma-separated Graph property names to request.
    .PARAMETER apiVersion
        Graph API version; defaults to v1.0.
    .EXAMPLE
        New-ManagedDeviceCollectionUri -Platforms @('Windows') -Select 'id,deviceName'
    .EXAMPLE
        Get-Help New-ManagedDeviceCollectionUri -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$platforms,
        [Parameter(Mandatory)][string]$select,
        [ValidateSet('v1.0', 'beta')][string]$apiVersion = 'v1.0'
    )

    $uri = 'https://graph.microsoft.com/{0}/deviceManagement/managedDevices?$select={1}' -f $apiVersion, $select
    $platformList = @($platforms)
    if ($platformList.Count -eq 1) {
        $filterValue = [uri]::EscapeDataString("operatingSystem eq '$($platformList[0])'")
        $uri += "&`$filter=$filterValue"
    }

    return $uri
}

function Invoke-GraphBatch {
    <#
    .SYNOPSIS
        Sends Graph collection GETs in batches of at most 20 requests.
    .DESCRIPTION
        Sends Graph collection GETs in batches of at most 20 requests.
    .PARAMETER requests
        Graph batch request objects containing id, method, and url.
    .PARAMETER apiVersion
        Graph API version shared by all requests in the batch; defaults to v1.0.
    .EXAMPLE
        Invoke-GraphBatch -Requests @(@{ id = '1'; method = 'GET'; url = '/deviceManagement/managedDevices?$top=1' })
    .EXAMPLE
        Get-Help Invoke-GraphBatch -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param(
        [Parameter(Mandatory)][object[]]$requests,
        [ValidateSet('v1.0', 'beta')][string]$apiVersion = 'v1.0'
    )

    $responses = [System.Collections.Generic.List[object]]::new()
    for ($offset = 0; $offset -lt $requests.Count; $offset += 20) {
        $lastIndex = [math]::Min($offset + 19, $requests.Count - 1)
        $batchRequests = @($requests[$offset..$lastIndex])
        $body = @{ requests = $batchRequests } | ConvertTo-Json -Depth 8 -Compress
        $batchUri = '{0}/{1}/$batch' -f (Get-IntunerGraphEndpoint), $apiVersion
        Set-IntunerGraphRequestContext
        $batchResponse = Invoke-MgGraphRequest -Method POST -Uri $batchUri -Body $body -ContentType 'application/json' -ErrorAction Stop
        foreach ($response in @($batchResponse.responses)) {
            $responses.Add($response)
        }
    }

    return $responses.ToArray()
}

function Get-GraphErrorDetail {
    <#
    .SYNOPSIS
        Extracts useful response text from Graph PowerShell errors for user warnings.
    .DESCRIPTION
        Extracts useful response text from Graph PowerShell errors for user warnings.
    .PARAMETER errorRecord
        Caught PowerShell error record whose Graph response details are displayed.
    .EXAMPLE
        Get-GraphErrorDetail -ErrorRecord $Error[0]
    .EXAMPLE
        Get-Help Get-GraphErrorDetail -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][System.Management.Automation.ErrorRecord]$errorRecord)

    $responseBodyProperty = $errorRecord.Exception.PSObject.Properties['ResponseBody']
    $candidates = @(
        [string]$errorRecord.ErrorDetails.Message
        if ($null -ne $responseBodyProperty) { [string]$responseBodyProperty.Value }
        [string]$errorRecord.Exception.Message
    )
    if (($candidates -join ' ') -match '(?i)\bTooManyRequests\b|\bToo Many Requests\b|\b(?:HTTP|status(?:\s+code)?)\s*[:=]?\s*429\b') {
        return 'Microsoft Graph is throttling requests (HTTP 429). Try again later; automatic retries may already have been attempted.'
    }
    foreach ($candidate in $candidates) {
        if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
        $candidate = $candidate.Trim()
        $jsonMatch = [regex]::Match($candidate, '(?s)\{\s*"error"\s*:\s*\{.*\}\s*$')
        if ($jsonMatch.Success) {
            $graphError = $null
            try {
                $graphError = ConvertFrom-Json -InputObject $jsonMatch.Value -ErrorAction Stop
            }
            catch [System.ArgumentException] { $graphError = $null }
            if ($null -ne $graphError -and -not [string]::IsNullOrWhiteSpace([string]$graphError.error.message)) {
                $irMessage = [string]$graphError.error.message
                if ($irMessage.TrimStart().StartsWith('{')) {
                    $irInnerError = $null
                    try { $irInnerError = ConvertFrom-Json -InputObject $irMessage -ErrorAction Stop }
                    catch [System.ArgumentException] { $irInnerError = $null }
                    if ($null -ne $irInnerError) {
                        if ([string]$irInnerError.Message -match '(?i)Operation ID .* - Activity ID: .* - Url:') { $irMessage = 'Intune service reported an internal error.' }
                        elseif ($irInnerError.Message) { $irMessage = [string]$irInnerError.Message }
                    }
                }
                if (-not [string]::IsNullOrWhiteSpace([string]$graphError.error.code)) {
                    return ('{0}: {1}' -f $graphError.error.code, $irMessage)
                }
                return $irMessage
            }
        }

        $coreLines = @($candidate -split '\r?\n' | Where-Object {
            $line = $_.Trim()
            $line -and $line -notmatch '^(HTTP/\S+|Cache-Control:|Vary:|Strict-Transport-Security:|request-id:|client-request-id:|x-instance:|x-ms-[^:]+:|x-ms-resource-unit:|Date:|Content-Type:|Content-Language:|GET\s+https?://|POST\s+https?://|PATCH\s+https?://|DELETE\s+https?://)'
        })
        if ($coreLines.Count -gt 0) {
            $detail = $coreLines[0].Trim()
            if ($detail.Length -gt 320) { $detail = $detail.Substring(0, 317) + '...' }
            return $detail
        }
    }

    return 'Graph request failed without additional error details.'
}

function Test-IntunerApplicationAuth {
    <#
    .SYNOPSIS
        Identifies Graph sessions requiring application permissions.
    .DESCRIPTION
        Recognizes app-only, managed-identity and environment credentials. A supplied token without a user account is treated conservatively as application authentication.
    .PARAMETER context
        Current Microsoft Graph context.
    .EXAMPLE
        Test-IntunerApplicationAuth -Context (Get-MgContext)
    .EXAMPLE
        Get-Help Test-IntunerApplicationAuth -Full
    .NOTES
        No tokens are read or decoded by this helper.
    .LINK
        https://learn.microsoft.com/powershell/microsoftgraph/authentication-commands
    #>
    param([AllowNull()][object]$context)
    return $null -ne $context -and ($context.AuthType -in @('AppOnly', 'ManagedIdentity', 'EnvironmentVariable') -or ($context.AuthType -eq 'UserProvidedAccessToken' -and [string]::IsNullOrWhiteSpace([string]$context.Account)))
}

function Test-IntunerGraphScope {
    <#
    .SYNOPSIS
        Checks whether a Graph permission is satisfied by the current grants.
    .DESCRIPTION
        Accepts exact permissions and explicitly mapped higher read-write permissions, without inferring access from arbitrary names.
    .PARAMETER requiredScope
        Permission required for the operation.
    .PARAMETER grantedScopes
        Permissions present in the active Graph context.
    .EXAMPLE
        Test-IntunerGraphScope -RequiredScope 'User.Read.All' -GrantedScopes @('User.ReadWrite.All')
    .EXAMPLE
        Get-Help Test-IntunerGraphScope -Full
    .NOTES
        Checks existing grants only; it does not request permissions or establish Intune RBAC access.
    .LINK
        https://learn.microsoft.com/graph/permissions-reference
    #>
    param([Parameter(Mandatory)][string]$requiredScope, [AllowEmptyCollection()][string[]]$grantedScopes = @())
    if ($requiredScope -in $grantedScopes) { return $true }
    $higherPermissions = @{
        'DeviceManagementManagedDevices.Read.All' = 'DeviceManagementManagedDevices.ReadWrite.All'
        'DeviceManagementConfiguration.Read.All' = 'DeviceManagementConfiguration.ReadWrite.All'
        'DeviceManagementScripts.Read.All' = 'DeviceManagementScripts.ReadWrite.All'
        'DeviceManagementApps.Read.All' = 'DeviceManagementApps.ReadWrite.All'
        'DeviceManagementRBAC.Read.All' = 'DeviceManagementRBAC.ReadWrite.All'
        'DeviceManagementServiceConfig.Read.All' = 'DeviceManagementServiceConfig.ReadWrite.All'
        'User.Read.All' = 'User.ReadWrite.All'
        'Device.Read.All' = 'Device.ReadWrite.All'
        'Group.Read.All' = 'Group.ReadWrite.All'
        'Directory.Read.All' = 'Directory.ReadWrite.All'
        'Organization.Read.All' = 'Organization.ReadWrite.All'
    }
    return $higherPermissions.ContainsKey($requiredScope) -and $higherPermissions[$requiredScope] -in $grantedScopes
}

function Test-GraphAccess {
    <#
    .SYNOPSIS
        Confirms Graph commands, an active context, and all required permissions.
    .DESCRIPTION
        Confirms Graph commands, an active context, and all required permissions or documented higher equivalents. Explains how to resolve missing permissions and normally waits for acknowledgement. It does not initiate sign-in or elevate permissions.
    .PARAMETER requiredScopes
        Graph scopes or application roles required before any query is attempted.
    .PARAMETER noWaitOnMissingScopes
        Returns immediately when a required scope is missing.
    .EXAMPLE
        Test-GraphAccess -RequiredScopes @('DeviceManagementManagedDevices.Read.All')
    .EXAMPLE
        Get-Help Test-GraphAccess -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string[]]$requiredScopes, [switch]$noWaitOnMissingScopes)

    if (-not (Get-Command Get-MgContext -ErrorAction SilentlyContinue)) {
        Write-Host 'Microsoft Graph PowerShell is not available in this session.' -ForegroundColor Red
        if (-not $noWaitOnMissingScopes) { [void](Read-IntunerInput -Prompt 'Press ENTER to return: ') }
        return $false
    }

    $context = Get-MgContext
    if ($null -eq $context) {
        $script:irGraphCacheIdentity = $null
        $script:irSearchInventoryCache = @{}
        Write-Host 'There is no active Microsoft Graph connection.' -ForegroundColor Red
        if (-not $noWaitOnMissingScopes) { [void](Read-IntunerInput -Prompt 'Press ENTER to return: ') }
        return $false
    }

    if (-not (Get-Command Invoke-MgGraphRequest -ErrorAction SilentlyContinue)) {
        Write-Host 'The Microsoft Graph request command is not available.' -ForegroundColor Red
        if (-not $noWaitOnMissingScopes) { [void](Read-IntunerInput -Prompt 'Press ENTER to return: ') }
        return $false
    }

    $identityComplete = -not [string]::IsNullOrWhiteSpace([string]$context.TenantId) -and -not [string]::IsNullOrWhiteSpace([string]$context.ClientId) -and -not [string]::IsNullOrWhiteSpace([string]$context.AuthType) -and ($context.AuthType -notin @('Delegated', 'UserProvidedAccessToken') -or -not [string]::IsNullOrWhiteSpace([string]$context.Account))
    $cacheIdentity = if ($identityComplete) {
        ConvertTo-Json -Compress -InputObject @([string]$context.TenantId, [string]$context.ClientId, [string]$context.AuthType, [string]$context.Account, [string]$context.Environment, (@($context.Scopes | Sort-Object -Unique) -join ','))
    }
    if (-not $identityComplete -or $cacheIdentity -ne $script:irGraphCacheIdentity) {
        $script:irLookupInventoryCache = @{}
        $script:irLookupSummaryCache = @{}
        $script:irSearchInventoryCache = @{}
        $script:irDeviceAssignmentCategorySnapshots = @{}
        $script:irDeviceMembershipCache = $null
        $script:irDeviceAppStateCache = $null
        $script:irGraphCacheIdentity = $cacheIdentity
    }

    $missingScopes = @($requiredScopes | Where-Object { -not (Test-IntunerGraphScope -RequiredScope $_ -GrantedScopes @($context.Scopes)) })
    if ($missingScopes.Count -gt 0) {
        Write-Host ('Missing required Graph scope(s): {0}' -f ($missingScopes -join ', ')) -ForegroundColor Red
        if (-not $noWaitOnMissingScopes) {
            Write-Host 'The current Graph session does not contain these permissions; this operation was not sent to Graph.' -ForegroundColor Yellow
            if ($context.AuthType -eq 'UserProvidedAccessToken') {
                Write-Host 'Ask the token issuer or administrator for a new token with the required permissions, then reconnect.' -ForegroundColor Yellow
            }
            elseif (Test-IntunerApplicationAuth -Context $context) {
                Write-Host 'Ask an administrator to grant the required application permissions to this app, then reconnect.' -ForegroundColor Yellow
            }
            else {
                Write-Host 'In Main Menu > About, use the action to request all missing listed permissions; administrator approval may be needed.' -ForegroundColor Yellow
                Write-Host 'After approval, use the reconnect action to load all listed permissions.' -ForegroundColor Yellow
            }
            [void](Read-IntunerInput -Prompt 'Press ENTER to return: ')
        }
        return $false
    }

    return $true
}

function Set-IntunerTenantHeader {
    <#
    .SYNOPSIS
        Sets the tenant label displayed in the shared application header.
    .DESCRIPTION
        Uses the active Graph tenant ID as a fallback and reads the organization name using an already-granted organization permission or delegated User.Read.
    .EXAMPLE
        Set-IntunerTenantHeader
    .EXAMPLE
        Get-Help Set-IntunerTenantHeader -Full
    .NOTES
        Does not initiate sign-in or request additional consent.
    .LINK
        https://learn.microsoft.com/graph/api/organization-list
    #>
    $script:irTenantDisplayName = ''
    $script:irTenantHeaderWarning = ''
    $script:irTenantHeaderId = ''
    if (-not (Get-Module -Name 'Microsoft.Graph.Authentication')) { return }

    $context = Get-MgContext -ErrorAction SilentlyContinue
    if ($null -eq $context) { return }

    $tenantId = ([string]$context.TenantId).Trim()
    $script:irTenantHeaderId = $tenantId
    $script:irTenantDisplayName = $tenantId
    if ([string]::IsNullOrWhiteSpace($tenantId)) {
        $script:irTenantHeaderWarning = 'Tenant name unavailable: the active Graph context has no tenant ID.'
        return
    }
    $allowedScopes = @($script:tenantNameScopes + $script:irTenantNameAlternatives)
    if ($context.AuthType -eq 'Delegated') { $allowedScopes = @('User.Read') + $allowedScopes }
    $requiredScope = @($allowedScopes | Where-Object { $_ -in @($context.Scopes) } | Select-Object -First 1)
    if ($requiredScope.Count -eq 0) {
        $script:irTenantHeaderWarning = 'Tenant name unavailable: grant Organization.Read.All or delegated User.Read; showing tenant ID.'
        return
    }
    if (-not (Test-GraphAccess -RequiredScopes $requiredScope -NoWaitOnMissingScopes)) {
        $script:irTenantHeaderWarning = 'Tenant name unavailable: Graph access could not be validated; showing tenant ID.'
        return
    }

    try {
        $graphEndpoint = 'https://graph.microsoft.com'
        if (-not [string]::IsNullOrWhiteSpace([string]$context.Environment)) {
            $environment = Get-MgEnvironment -Name ([string]$context.Environment) -ErrorAction Stop
            if (-not [string]::IsNullOrWhiteSpace([string]$environment.GraphEndpoint)) {
                $graphEndpoint = [string]$environment.GraphEndpoint
            }
        }
        $organizations = @(Get-GraphCollection -Uri ('{0}/v1.0/organization?$select=id,displayName' -f $graphEndpoint.TrimEnd('/')))
        $organization = $organizations | Where-Object { [string]$_.id -ieq $tenantId } | Select-Object -First 1
        if ($null -eq $organization -or [string]::IsNullOrWhiteSpace([string]$organization.displayName)) {
            $script:irTenantHeaderWarning = 'The organization display name was not returned; showing the tenant ID.'
            return
        }
        $script:irTenantDisplayName = [string]$organization.displayName
    }
    catch {
        $script:irTenantHeaderWarning = 'Tenant display name unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)
    }
}

function Clear-IntunerGraphAccountCache {
    <#
    .SYNOPSIS
        Retries the SDK's account-scoped cache cleanup with a normalized authority.
    .DESCRIPTION
        Retries the SDK's account-scoped cache cleanup with a normalized authority.
    .PARAMETER context
        Disconnected CurrentUser Graph context identifying the account and cloud.
    .EXAMPLE
        Clear-IntunerGraphAccountCache -Context $disconnectedContext
    .EXAMPLE
        Get-Help Clear-IntunerGraphAccountCache -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Uses an internal SDK helper only for the known authority cleanup failure. Requires an identifiable CurrentUser account; do not call as a general cache wipe.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory = $true)]$context)

    # Never fall back to clearing every account in the shared Graph cache.
    if ([string]$context.ContextScope -ne 'CurrentUser' -or [string]::IsNullOrWhiteSpace($context.HomeAccountId)) {
        throw 'The disconnected account cannot be identified safely for persisted-cache cleanup.'
    }

    $environment = Get-MgEnvironment -Name $context.Environment -ErrorAction Stop
    $endpoint = ([string]$environment.AzureADEndpoint).Trim().TrimEnd('/')
    $tenant = ([string]$context.TenantId).Trim()
    if ([string]::IsNullOrWhiteSpace($tenant)) { $tenant = 'common' }
    $authority = '{0}/{1}' -f $endpoint, $tenant
    $authorityUri = [uri]$authority
    if (-not $authorityUri.IsAbsoluteUri -or $authorityUri.Scheme -ne 'https' -or $authorityUri.AbsolutePath -ne "/$tenant") {
        throw 'The Graph environment and tenant do not form a valid HTTPS authority.'
    }

    # Resolve the already-loaded SDK assembly, including its isolated PowerShell 7 load context.
    $cacheType = $null
    foreach ($assembly in [AppDomain]::CurrentDomain.GetAssemblies()) {
        $cacheType = $assembly.GetType('Microsoft.Graph.PowerShell.Authentication.Core.Utilities.TokenCacheUtilities', $false)
        if ($null -ne $cacheType) { break }
    }
    if ($null -eq $cacheType) { throw 'This Graph SDK does not expose the cache-cleanup helper.' }
    $method = $cacheType.GetMethod('ClearPersistedTokenCacheAsync', [System.Reflection.BindingFlags]'Public,Static')
    if ($null -eq $method -or $method.GetParameters().Count -ne 4) {
        throw 'This Graph SDK does not support account-scoped cache-cleanup retry.'
    }

    # Reuse the SDK cache name and storage implementation; do not delete cache files manually.
    $constantsType = $cacheType.Assembly.GetType('Microsoft.Graph.PowerShell.Authentication.Core.Constants', $true)
    $cacheName = $constantsType.GetField('CacheName', [System.Reflection.BindingFlags]'NonPublic,Static').GetValue($null)
    $cleanupTask = $method.Invoke($null, @($cacheName, [string]$context.ClientId, $authority, [string]$context.HomeAccountId))
    $cleanupTask.GetAwaiter().GetResult() | Out-Null
}

function Connect-IntunerGraph {
    <#
    .SYNOPSIS
        Connects with the Graph application's already-consented permissions.
    .DESCRIPTION
        Requests Graph's .default scope to load existing consent grants, including approved Intuner permissions. Refreshes an existing delegated connection using its account, tenant, client and cloud; otherwise prompts Y/N before sign-in. Does not explicitly request unapproved individual scopes. Existing app-only sessions are left unchanged.
    .EXAMPLE
        Connect-IntunerGraph
    .EXAMPLE
        Get-Help Connect-IntunerGraph -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    $script:irGraphConnectionAttempted = $true
    if (-not (Get-Module -Name 'Microsoft.Graph.Authentication')) {
        try {
            [void](Invoke-WithSpinner -Action { Import-Module -Name 'Microsoft.Graph.Authentication' -ErrorAction Stop })
        }
        catch {
            Write-Host ('Could not load Microsoft Graph Authentication: {0}' -f $_.Exception.Message) -ForegroundColor Red
            return $false
        }
    }

    if (-not (Get-Command Get-MgContext -ErrorAction SilentlyContinue)) {
        Write-Host 'Microsoft Graph Authentication commands are not available after loading the module.' -ForegroundColor Red
        return $false
    }
    $context = Get-MgContext -ErrorAction SilentlyContinue
    if ($null -ne $context -and $context.AuthType -ne 'Delegated') {
        $script:irGraphConnectionInitialized = $true
        return $true
    }
    if ($null -ne $context -and $script:irGraphConnectionInitialized) { return $true }

    Show-IntunerHeader -View 'Connect to Microsoft Graph'
    if ($null -eq $context) {
        Write-Host 'No active Microsoft Graph connection was found.' -ForegroundColor Yellow
        $connect = Read-IntunerInput -Prompt 'Connect to Microsoft Graph now? (Y/n): ' -SingleKey -ConfirmationTitle 'Microsoft Graph' -ConfirmationMessage 'No active Microsoft Graph connection was found.'
        if ([string]::IsNullOrWhiteSpace($connect)) { $connect = 'Y' }
        if ($connect -notmatch '^(y|yes)$') {
            Write-Host 'INTUNER will return to the Main Menu without a Graph connection.' -ForegroundColor Blue
            return $false
        }
    }

    if (-not (Get-Command Get-MgContext -ErrorAction SilentlyContinue) -or -not (Get-Command Connect-MgGraph -ErrorAction SilentlyContinue)) {
        Write-Host 'Microsoft Graph Authentication commands are not available after loading the module.' -ForegroundColor Red
        return $false
    }

    try {
        $irGraphEndpoint = 'https://graph.microsoft.com'
        $irConnectParameters = @{ ContextScope = 'Process'; ErrorAction = 'Stop' }
        foreach ($irName in @('ClientId', 'TenantId', 'Environment')) {
            if (-not [string]::IsNullOrWhiteSpace([string]$context.$irName)) {
                $irConnectParameters[$irName] = [string]$context.$irName
            }
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$context.Account)) {
            $irConnectParameters.LoginHint = [string]$context.Account
        }
        if ($irConnectParameters.ContainsKey('Environment')) {
            $irGraphEndpoint = (Get-MgEnvironment -Name $irConnectParameters.Environment -ErrorAction Stop).GraphEndpoint
            if ([string]::IsNullOrWhiteSpace($irGraphEndpoint)) { throw 'The Graph cloud endpoint could not be resolved.' }
        }
        # .default uses existing consent rather than asking for every missing scope.
        $irConnectParameters.Scopes = @($irGraphEndpoint.TrimEnd('/') + '/.default')
        Write-Host 'Connecting with already-consented Microsoft Graph permissions...' -ForegroundColor Magenta
        if ($script:irTerminalGuiActive) { Invoke-IntunerTerminalGuiConsoleAction -Action { Connect-MgGraph @irConnectParameters | Out-Null } }
        else { Connect-MgGraph @irConnectParameters | Out-Null }
    }
    catch {
        if ($_.Exception.GetBaseException().Data.Contains('IntunerTerminalGuiFailure')) { throw }
        Write-Host ('Could not connect to Microsoft Graph: {0}' -f $_.Exception.Message) -ForegroundColor Red
        return $false
    }

    if ($null -eq (Get-MgContext -ErrorAction SilentlyContinue)) {
        Write-Host 'Microsoft Graph did not establish a connection.' -ForegroundColor Red
        return $false
    }

    $script:irGraphConnectionInitialized = $true
    Write-Host 'Connected to Microsoft Graph.' -ForegroundColor Green
    return $true
}

function Start-IntunerGraphScopeRequest {
    <#
    .SYNOPSIS
        Opens an isolated Graph sign-in for additional delegated scopes.
    .DESCRIPTION
        Starts a separate PowerShell process using the active account, tenant, client, and cloud when available. Only the supplied missing scopes are requested, leaving INTUNER's Graph context untouched.
    .PARAMETER scopes
        Missing delegated Microsoft Graph scopes to request.
    .PARAMETER loginHint
        Account from the active Graph context.
    .PARAMETER clientId
        Client ID from the active Graph context.
    .PARAMETER tenantId
        Tenant ID from the active Graph context.
    .PARAMETER environment
        Microsoft Graph cloud from the active Graph context.
    .EXAMPLE
        Start-IntunerGraphScopeRequest -Scopes @('User.Read.All') -LoginHint 'user@contoso.com'
    .EXAMPLE
        Get-Help Start-IntunerGraphScopeRequest -Full
    .NOTES
        No access token is passed to the child process. Use the reconnect action in About after consent to load newly granted scopes.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.graph.authentication/connect-mggraph
    #>
    param(
        [Parameter(Mandatory)][string[]]$scopes,
        [string]$loginHint,
        [string]$clientId,
        [string]$tenantId,
        [string]$environment
    )

    $request = @{
        Scopes = @($scopes)
        LoginHint = [string]$loginHint
        ClientId = [string]$clientId
        TenantId = [string]$tenantId
        Environment = [string]$environment
    }
    $requestJson = ConvertTo-Json -InputObject $request -Compress
    $requestBase64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($requestJson))
    $childScript = @"
	`$requestJson = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$requestBase64'))
	`$request = ConvertFrom-Json -InputObject `$requestJson
	Import-Module Microsoft.Graph.Authentication -ErrorAction Stop
	Write-Host 'Requesting these Microsoft Graph scopes:' -ForegroundColor Cyan
	`$request.Scopes | ForEach-Object { Write-Host ('  {0}' -f `$_) -ForegroundColor White }
	`$connectParameters = @{
		Scopes = @(`$request.Scopes)
		ContextScope = 'Process'
		ErrorAction = 'Stop'
	}
	foreach (`$name in @('LoginHint', 'ClientId', 'TenantId', 'Environment')) {
		if (-not [string]::IsNullOrWhiteSpace([string]`$request.`$name)) {
			`$connectParameters[`$name] = [string]`$request.`$name
		}
	}
	try {
		Connect-MgGraph @connectParameters | Out-Null
		Write-Host 'Scope request completed in this separate process.' -ForegroundColor Green
	}
	catch {
		  if ([string]`$_.Exception.Message -match '(?i)InteractiveBrowserCredential authentication failed') {
			  Write-Host 'Sign-in did not complete, so Microsoft Graph returned no token.' -ForegroundColor Yellow
				  Write-Host 'If Microsoft displayed "Request sent", your admin approval request was submitted successfully; this follow-up sign-in message does not mean submission failed.' -ForegroundColor Yellow
			  Write-Host 'If you did not see that confirmation, submission cannot be verified.' -ForegroundColor White
		  }
		  else {
			  Write-Host ('Scope request did not complete: {0}' -f `$_.Exception.Message) -ForegroundColor Red
		  }
	}
	Read-Host 'Press ENTER to close this request window'
"@
    $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($childScript))
    $executablePath = Join-Path $PSHOME 'pwsh.exe'
    if (-not (Test-Path -LiteralPath $executablePath -PathType Leaf)) {
        throw ('PowerShell executable was not found: {0}' -f $executablePath)
    }

    Start-Process -FilePath $executablePath -ArgumentList ('-NoProfile -NoExit -EncodedCommand ' + $encodedCommand) -ErrorAction Stop | Out-Null
    }

function Update-IntunerGraphScopes {
    <#
    .SYNOPSIS
        Reconnects the active delegated Graph session with requested scopes.
    .DESCRIPTION
        Preserves the current account, tenant, client and cloud. Requests all supplied scopes plus existing session scopes using Process context, then checks the returned context. Does not disconnect first, so a failed sign-in need not discard the existing session.
    .PARAMETER scopes
        Delegated scopes to include in the refreshed session.
    .EXAMPLE
        Update-IntunerGraphScopes -Scopes @('User.Read.All')
    .EXAMPLE
        Get-Help Update-IntunerGraphScopes -Full
    .NOTES
        Explicit user action only. Tenant consent and session scopes are distinct.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.graph.authentication/connect-mggraph
    #>
    param([Parameter(Mandatory)][string[]]$scopes)
    try {
        $context = Get-MgContext -ErrorAction Stop
        if ($null -ne $context -and $context.AuthType -ne 'Delegated') {
            Write-Host 'Scope reconnect requires a delegated Microsoft Graph connection.' -ForegroundColor Yellow
            return $false
        }
        $connectParameters = @{
            Scopes = @($scopes + @($context.Scopes) | Where-Object { $_ } | Sort-Object -Unique)
            ContextScope = 'Process'
            ErrorAction = 'Stop'
        }
        foreach ($name in @('ClientId', 'TenantId', 'Environment')) {
            if (-not [string]::IsNullOrWhiteSpace([string]$context.$name)) {
                $connectParameters[$name] = [string]$context.$name
            }
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$context.Account)) {
            $connectParameters.LoginHint = [string]$context.Account
        }
        if ($script:irTerminalGuiActive) { Invoke-IntunerTerminalGuiConsoleAction -Action { Connect-MgGraph @connectParameters | Out-Null } }
        else { Connect-MgGraph @connectParameters | Out-Null }
        $updatedContext = Get-MgContext -ErrorAction Stop
        $missingScopes = @($scopes | Where-Object { -not (Test-IntunerGraphScope -RequiredScope $_ -GrantedScopes @($updatedContext.Scopes)) })
        if ($null -eq $updatedContext -or $missingScopes.Count -gt 0) {
            Write-Host ('Reconnect did not provide all requested session scopes: {0}' -f ($missingScopes -join ', ')) -ForegroundColor Yellow
            return $false
        }
        Write-Host 'Microsoft Graph session reconnected with the requested scopes.' -ForegroundColor Green
        return $true
    }
    catch {
        if ($_.Exception.GetBaseException().Data.Contains('IntunerTerminalGuiFailure')) { throw }
        Write-Host ('Could not reconnect to Microsoft Graph: {0}' -f $_.Exception.Message) -ForegroundColor Red
        return $false
    }
}
