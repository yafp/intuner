#requires -Version 7.6

# Report menus and shared report data helpers.

function Show-DeviceReportsMenu {
    <#
    .SYNOPSIS
        Routes numbered report selections and ESC/0 back to the main menu.
    .DESCRIPTION
        Routes numbered report selections and ESC/0 back to the main menu. Menu keys are bold and magenta. Category menus return with ENTER or ESC; the main menu exits with E.
    .EXAMPLE
        Show-DeviceReportsMenu
    .EXAMPLE
        Get-Help Show-DeviceReportsMenu -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    while ($true) {
            Show-IntunerHeader -View 'Reports -> Devices'
        Write-IntunerMenuOption -Key '1' -Text 'Device Compliance'

        Write-IntunerMenuOption -Key '2' -Text 'OS Versions'

        Write-IntunerMenuOption -Key '3' -Text 'Hardware Models'

        Write-IntunerMenuOption -Key '4' -Text 'Device Sync Age'

        Write-IntunerMenuOption -Key '5' -Text 'Enrollment-Age'

        Write-IntunerMenuOption -Key '6' -Text 'Duplicated devices'

        Write-IntunerMenuOption -Key '7' -Text 'Battery Capacity'

        Write-IntunerMenuOption -Key '8' -Text 'Primary user - none'

        Write-IntunerMenuOption -Key '9' -Text 'Primary user - mismatches'

        Write-Host
        $choice = Read-IntunerInput -Prompt 'Select an option: ' -SingleKey -ViewId 'reports.2'

        switch ($choice) {
            '1' { Invoke-IntunerReport -Action { Show-DeviceComplianceReport } }
            '2' { Invoke-IntunerReport -Action { Show-OsVersionsReport } }
            '3' { Invoke-IntunerReport -Action { Show-HardwareModelsReport } }
            '4' { Invoke-IntunerReport -Action { Show-DeviceSyncAgeReport } }
            '5' { Invoke-IntunerReport -Action { Show-DeviceLifecycleReport } }
            '6' { Invoke-IntunerReport -Action { Show-DuplicatedDevicesReport } }
            '7' { Invoke-IntunerReport -Action { Show-WindowsBatteryReport } }
            '8' { Invoke-IntunerReport -Action { Show-WindowsPrimaryUserReport } }
            '9' { Invoke-IntunerReport -Action { Show-PrimaryUserNotEqualLastLoggedInReport } }
            { $_ -in @('', '0', 'ESC') } { return }
            default { Write-Host 'Invalid menu selection.' -ForegroundColor Yellow }
        }
    }
}

function Show-PolicyReportsMenu {
    <#
    .SYNOPSIS
        Provides a separate menu for configuration-policy reporting.
    .DESCRIPTION
        Provides a separate menu for configuration-policy reporting. Menu keys are bold and magenta. Category menus return with ENTER or ESC; the main menu exits with E.
    .EXAMPLE
        Show-PolicyReportsMenu
    .EXAMPLE
        Get-Help Show-PolicyReportsMenu -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    while ($true) {
            Show-IntunerHeader -View 'Reports -> Policies'
        Write-IntunerMenuOption -Key '1' -Text 'Compliance policies'

        Write-Host
        $choice = Read-IntunerInput -Prompt 'Select an option: ' -SingleKey -ViewId 'reports.3'

        switch ($choice) {
            '1' { Invoke-IntunerReport -Action { Show-CompliancePoliciesReport } }
            { $_ -in @('', '0', 'ESC') } { return }
            default { Write-Host 'Invalid menu selection.' -ForegroundColor Yellow }
        }
    }
}

function Show-ScriptReportsMenu {
    <#
    .SYNOPSIS
        Keeps script and remediation reports separate from configuration policies.
    .DESCRIPTION
        Keeps script and remediation reports separate from configuration policies. Menu keys are bold and magenta. Category menus return with ENTER or ESC; the main menu exits with E.
    .EXAMPLE
        Show-ScriptReportsMenu
    .EXAMPLE
        Get-Help Show-ScriptReportsMenu -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    while ($true) {
            Show-IntunerHeader -View 'Reports -> Scripts'
        Write-IntunerBold -Text 'Windows only' -ForegroundColor Cyan
        Write-IntunerMenuOption -Key '1' -Text 'Remediations'
        Write-IntunerMenuOption -Key '2' -Text 'Remediation failures'
        Write-IntunerMenuOption -Key '3' -Text 'Platform scripts'
        $choice = Read-IntunerInput -Prompt 'Select an option: ' -SingleKey -ViewId 'reports.4'
        switch ($choice) {
            '1' { Invoke-IntunerReport -Action { Show-RemediationsOverviewReport } }
            '2' { Invoke-IntunerReport -Action { Show-RemediationFailuresReport } }
            '3' { Invoke-IntunerReport -Action { Show-PlatformScriptsOverviewReport } }
            { $_ -in @('', '0', 'ESC') } { return }
        }
    }
}

function Show-ReportCategoriesMenu {
    <#
    .SYNOPSIS
        Offers report categories in the prescribed order.
    .DESCRIPTION
        Offers report categories in the prescribed order. Menu keys are bold and magenta. Category menus return with ENTER or ESC; the main menu exits with E.
    .EXAMPLE
        Show-ReportCategoriesMenu
    .EXAMPLE
        Get-Help Show-ReportCategoriesMenu -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    while ($true) {
            Show-IntunerHeader -View 'Reports -> Report Categories'
        Write-IntunerMenuOption -Key '1' -Text 'Applications'
        Write-IntunerMenuOption -Key '2' -Text 'Devices'
        Write-IntunerMenuOption -Key '3' -Text 'Policies'
        Write-IntunerMenuOption -Key '4' -Text 'Scripts'
        Write-IntunerMenuOption -Key '5' -Text 'Hygiene Scanner'
        Write-Host
        Write-Host
        $choice = Read-IntunerInput -Prompt 'Select a category: ' -SingleKey -ViewId 'reports.categories'
        switch ($choice) {
            '1' { Show-AppReportsMenu }
            '2' { Show-DeviceReportsMenu }
            '3' { Show-PolicyReportsMenu }
            '4' { Show-ScriptReportsMenu }
            '5' {
                Show-IntunerHygieneMenu
            }
            { $_ -in @('', 'ESC') } { return }
        }
    }
}

function Get-IntunerReportDevices {
    <#
    .SYNOPSIS
        Retrieves selected managed-device fields for a report.
    .DESCRIPTION
        Reuses a fresh, identity-bound snapshot only when its API version, fields and platform scope cover the request; report reloads bypass snapshots.
    .PARAMETER platforms
        Operating systems selected for the report; an empty list selects all platforms.
    .PARAMETER select
        Comma-separated fields required by the report.
    .PARAMETER apiVersion
        Graph API version; defaults to v1.0. Beta requests bypass the v1.0 snapshot.
    .EXAMPLE
        Get-IntunerReportDevices -Platforms @('Windows') -Select 'id,operatingSystem'
    .EXAMPLE
        Get-Help Get-IntunerReportDevices -Full
    .NOTES
        The caller validates permissions. Incomplete requests are not cached.
    .LINK
        https://learn.microsoft.com/graph/api/intune-devices-manageddevice-list
    #>
    param([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$platforms, [Parameter(Mandatory)][string]$select, [ValidateSet('v1.0', 'beta')][string]$apiVersion = 'v1.0')
    $fields = @($select -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if ($null -eq $script:irReportDeviceCache) { $script:irReportDeviceCache = @{} }
    $cachePrefix = 'devices:{0}:' -f $apiVersion
    $scope = if ($platforms.Count -eq 1) { [string]$platforms[0] } else { '' }
    $cacheKey = $cachePrefix + (@($fields | Sort-Object -Unique) -join ',') + ':platform:' + $scope
    $identity = [string]$script:irGraphCacheIdentity
    $cached = $null
    foreach ($candidateKey in @($script:irReportDeviceCache.Keys | Where-Object { $_ -like "$cachePrefix*" })) {
        $candidate = Invoke-IntunerCache -Action Get -Cache $script:irReportDeviceCache -Key $candidateKey -Identity $identity
        if ($candidate -is [System.Collections.IDictionary] -and $candidate.Contains('PlatformScope') -and
            (-not $candidate.PlatformScope -or ($platforms.Count -eq 1 -and $candidate.PlatformScope -eq $platforms[0])) -and
            'operatingSystem' -in $candidate.Fields -and @($fields | Where-Object { $_ -notin $candidate.Fields }).Count -eq 0) {
            $cached = $candidate
            break
        }
    }
    if (-not $script:irReportForceDeviceRefresh -and $null -ne $cached -and
        'operatingSystem' -in $cached.Fields) {
        Register-IntunerCachedData -LoadedAtUtc $cached.LoadedAtUtc
        if ($platforms.Count -eq 0) { return @($cached.Items) }
        return @($cached.Items | Where-Object { $_.operatingSystem -in $platforms })
    }
    $items = @(Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $platforms -Select $select -ApiVersion $apiVersion))
    if ($identity) {
        [void](Invoke-IntunerCache -Action Set -Cache $script:irReportDeviceCache -Key $cacheKey -Identity $identity -Entry @{ LoadedAtUtc = [datetime]::UtcNow; Fields = $fields; PlatformScope = $scope; Items = $items })
    }
    return $items
}

function Get-IntunerAssignedObjects {
    <#
    .SYNOPSIS
        Reads assignment collections explicitly so missing expansions cannot look unassigned.
    .DESCRIPTION
        Reads assignment collections explicitly so missing expansions cannot look unassigned.
    .PARAMETER collectionUri
        Graph object collection whose assignment subcollections are loaded.
    .PARAMETER platforms
        Optional app platforms used to filter mobile apps before loading assignments.
    .EXAMPLE
        Get-IntunerAssignedObjects -CollectionUri 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps'
    .EXAMPLE
        Get-Help Get-IntunerAssignedObjects -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string]$collectionUri, [string[]]$platforms = @())

    $items = @(Get-GraphCollection -Uri $collectionUri)
    if ($platforms.Count -gt 0 -and $collectionUri -match '/mobileApps(?:\?|$)') {
        $items = @($items | Where-Object { @(Get-IntunerAppPlatforms -App $_ | Where-Object { $_ -in $platforms }).Count -gt 0 })
    }
    $collectionPath = (($collectionUri -replace '^https://graph\.microsoft\.com/beta', '').Split('?')[0])
    $requests = @(foreach ($item in $items) {
        @{ Item = $item; Url = ('{0}/{1}/assignments' -f $collectionPath, [uri]::EscapeDataString([string]$item.id)) }
    })
    foreach ($result in @(Get-IntunerBatchCollections -Collections $requests)) {
        [pscustomobject]@{ Item = $result.Request.Item; Assignments = $result.Items.ToArray(); Error = $(if ($result.Errors.Count) { $result.Errors -join '; ' } else { $null }) }
    }
}

function Show-IntunerReportList {
    <#
    .SYNOPSIS
        Displays a cached report list and returns to the previous report.
    .DESCRIPTION
        Uses the shared table and navigation without re-fetching Graph data.
    .PARAMETER view
        Breadcrumb for the list view.
    .PARAMETER rows
        Already retrieved report records.
    .PARAMETER property
        Columns displayed in the list.
    .PARAMETER notices
        Optional warnings shown before the table.
    .EXAMPLE
        Show-IntunerReportList -View 'Reports -> Apps' -Rows @() -Property @('Name')

        Opens an empty app list and returns to the previous report.
    .EXAMPLE
        Get-Help Show-IntunerReportList -Full

        Displays help for the list view.
    .NOTES
        The previous report state is restored on return.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_functions
    #>
    param([Parameter(Mandatory)][string]$view, [AllowEmptyCollection()][object[]]$rows = @(), [Parameter(Mandatory)][string[]]$property, [string[]]$notices = @())
    $irSaved = @{}
    foreach ($irName in @('irUiView', 'irUiLines', 'irUiCurrentLine', 'irUiPromptSegments', 'irUiActions', 'irUiLineItemIds', 'irUiCurrentItemId', 'irUiTableRecordPrefix', 'irUiItemCounter', 'irUiPageIndex', 'irUiPageCount', 'irUiPageSize', 'irUiPageAnchor', 'irUiPageItemNumbers', 'irUiPageItemIds', 'irUiPageStartLine', 'irUiWrappedAnchors', 'irUiLastContentWidth', 'irUiLastContentHeight', 'irUiInputBuffer', 'irUiActivity', 'irReportTables', 'irReportCountRows')) { $irSaved[$irName] = Get-Variable -Name $irName -Scope Script -ValueOnly -ErrorAction SilentlyContinue }
    $script:irReportTables = [System.Collections.Generic.List[object]]::new()
    $script:irReportCountRows = [System.Collections.Generic.List[object]]::new()
    try {
        Show-IntunerHeader -View $view
        foreach ($notice in $notices) { Write-Host $notice -ForegroundColor Yellow }
        if ($notices.Count -gt 0) { Write-Host }
        Write-IntunerTable -Rows $rows -Property $property
        do {
            $irChoice = Read-IntunerInput -Prompt 'Press C to export CSV, or ENTER to return: ' -SingleKey
            if ($irChoice -eq 'C') {
                Invoke-IntunerReportCsvExport -Tables $script:irReportTables.ToArray() -View $view
            }
        } until ($irChoice -in @('', 'ESC'))
    }
    finally { foreach ($irName in $irSaved.Keys) { Set-Variable -Name $irName -Scope Script -Value $irSaved[$irName] } }
}

function Test-IntunerGraphFields {
    <#
    .SYNOPSIS
        Checks that returned Graph records contain the fields needed by a report.
    .DESCRIPTION
        Accepts an empty collection and distinguishes an absent field from a present null value.
    .PARAMETER records
        Graph objects returned by a complete collection.
    .PARAMETER fields
        Required property names.
    .EXAMPLE
        Test-IntunerGraphFields -Records @(@{ id = '1'; status = $null }) -Fields @('id', 'status')
    .EXAMPLE
        Get-Help Test-IntunerGraphFields -Full
    .NOTES
        A present null value may still need feature-specific handling.
    .LINK
        https://learn.microsoft.com/graph/use-the-api
    #>
    param([AllowEmptyCollection()][object[]]$records = @(), [Parameter(Mandatory)][string[]]$fields)
    foreach ($record in $records) {
        if ($null -eq $record) { return $false }
        foreach ($field in $fields) {
            if ($record -is [System.Collections.IDictionary]) {
                if (-not $record.Contains($field)) { return $false }
            }
            elseif ($null -eq $record.PSObject.Properties[$field]) { return $false }
        }
    }
    return $true
}

function Get-IntunerReportRows {
    <#
    .SYNOPSIS
        Reads structured Intune reporting data without export files.
    .DESCRIPTION
        Parses JSON, UTF-8 streams, and base64-wrapped report responses using their Schema and Values arrays. Follows skip/top pagination and retains a returned session ID. Missing or changing schemas, changing totals, repeated pages, and incomplete responses are errors, not empty reports.
    .PARAMETER action
        Documented report action under deviceManagement/reports.
    .PARAMETER name
        Report dataset name requested by the action.
    .PARAMETER select
        Required report column names; missing columns fail validation.
    .PARAMETER filter
        Report filter expression, if needed.
    .EXAMPLE
        Get-IntunerReportRows -Action 'getConfigurationPolicyNonComplianceSummaryReport' -Name 'NonCompliantConfigurationPoliciesAggregateWithPF' -Select @('PolicyId', 'NumberOfErrorDevices')
    .EXAMPLE
        Get-Help Get-IntunerReportRows -Full
    .NOTES
        Caller checks Graph read scopes. A reporting POST retrieves data; it does not modify Intune objects.
    .LINK
        https://learn.microsoft.com/graph/api/resources/intune-reporting-devicemanagementreports?view=graph-rest-beta
    #>
    param([Parameter(Mandatory)][string]$action, [Parameter(Mandatory)][string]$name, [Parameter(Mandatory)][string[]]$select, [string]$filter = '')
    $cancelToken = Get-IntunerOperationCancellationToken
    $results = [System.Collections.Generic.List[object]]::new()
    $skip = 0; $sessionId = ''; $seenPages = @{}
    $previousColumns = $null; $expectedTotal = $null
    do {
        Assert-IntunerOperationActive -Token $cancelToken
        $body = @{ name = $name; select = $select; skip = $skip; top = 500; filter = $filter; orderBy = @() }
        if ($sessionId) { $body.sessionId = $sessionId }
        $reportUri = Resolve-IntunerGraphUri -Uri ('https://graph.microsoft.com/beta/deviceManagement/reports/{0}' -f $action) -AllowGlobalTemplate
        $attempt = 0
        while ($true) {
            try {
                Set-IntunerGraphRequestContext
                $response = Invoke-MgGraphRequest -Method POST -Uri $reportUri -Body ($body | ConvertTo-Json -Depth 6 -Compress) -ContentType 'application/json' -OutputType HttpResponseMessage -ErrorAction Stop
                break
            }
            catch {
                $errorText = '{0} {1}' -f $_.Exception.Message, $_.ErrorDetails.Message
                $status = $_.Exception.Response.StatusCode
                $transient = if ($null -ne $status) { $status -in @(429, 502, 503, 504) } else { $errorText -match '(?i)\b(?:429|502|503|504)\b|TooManyRequests|Too Many Requests|BadGateway|Bad Gateway|ServiceUnavailable|Service Unavailable|GatewayTimeout|Gateway Timeout' }
                if (-not $transient) { throw }
                $retryAfter = Get-IntunerGraphRetryAfter -Headers $_.Exception.Response.Headers -ErrorText $errorText
                $delay = Get-IntunerGraphRetryDelay -Attempt $attempt -RetryAfter $retryAfter
                if ($null -eq $delay) { throw }
                Wait-IntunerGraphRetry -Seconds $delay -Token $cancelToken
                $attempt++
            }
        }
        if ($response -is [System.Net.Http.HttpResponseMessage]) {
            $httpResponse = $response
            try {
                Assert-IntunerOperationActive -Token $cancelToken
                $responseBytes = $httpResponse.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
                $response = [System.Text.Encoding]::UTF8.GetString($responseBytes)
            }
            finally { $httpResponse.Dispose() }
        }
        if ($response -is [System.IO.Stream]) { $reader = [System.IO.StreamReader]::new($response); try { Assert-IntunerOperationActive -Token $cancelToken; $response = $reader.ReadToEnd() } finally { $reader.Dispose() } }
        Assert-IntunerOperationActive -Token $cancelToken
        if ($response -is [byte[]]) { $response = [System.Text.Encoding]::UTF8.GetString($response) }
        if ($response -is [string]) { $response = $response | ConvertFrom-Json -ErrorAction Stop }
        if ($response.value -is [string]) { $response = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($response.value)) | ConvertFrom-Json -ErrorAction Stop }
        $columnNames = @($response.Schema | ForEach-Object { [string]$_.Column })
        if (@($columnNames | Where-Object { [string]::IsNullOrWhiteSpace($_) }).Count -or
            @($columnNames | Select-Object -Unique).Count -ne $columnNames.Count) { throw ('Report {0} returned invalid or duplicate schema columns.' -f $name) }
        foreach ($column in $select) { if ($column -notin $columnNames) { throw ('Report {0} did not return required column {1}.' -f $name, $column) } }
        if ($null -ne $previousColumns -and (Compare-Object -ReferenceObject $previousColumns -DifferenceObject $columnNames -SyncWindow 0)) { throw ('Report {0} changed schema between pages.' -f $name) }
        $previousColumns = $columnNames
        $pageValues = @($response.Values)
        if ($null -eq $response.TotalRowCount) { throw ('Report {0} omitted TotalRowCount.' -f $name) }
        $total = [int]$response.TotalRowCount
        if ($total -lt 0 -or ($null -ne $expectedTotal -and $total -ne $expectedTotal)) { throw ('Report {0} returned an invalid or changing TotalRowCount.' -f $name) }
        $expectedTotal = $total
        if (($skip + $pageValues.Count) -gt $total) { throw ('Report {0} returned more rows than TotalRowCount.' -f $name) }
        if ($pageValues.Count -eq 0 -and $skip -lt $total) { throw ('Report {0} stopped before all rows were returned.' -f $name) }
        if ($pageValues.Count) {
            $pageJson = ConvertTo-Json -InputObject $pageValues -Depth 10 -Compress
            $fingerprint = [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($pageJson)))
            if ($seenPages.ContainsKey($fingerprint)) { throw ('Report {0} repeated a page.' -f $name) }
            $seenPages[$fingerprint] = $true
        }
        foreach ($values in $pageValues) {
            if (@($values).Count -ne $columnNames.Count) { throw ('Report {0} row/schema mismatch.' -f $name) }
            $row = [ordered]@{}
            for ($index = 0; $index -lt $columnNames.Count; $index++) { $row[$columnNames[$index]] = $values[$index] }
            $results.Add([pscustomobject]$row)
        }
        Add-IntunerPageProgress -RecordCount $pageValues.Count
        $skip += $pageValues.Count
        if ($response.SessionId) { $sessionId = [string]$response.SessionId }
        if ($skip -gt 1000000) { throw 'Report exceeds the one-million-row safety limit; narrow its filter.' }
    } while ($skip -lt $total)
    Assert-IntunerOperationActive -Token $cancelToken
    $results.ToArray()
}
