#requires -Version 7.6

function Get-IntunerServiceHealthColor {
    <#
    .SYNOPSIS
        Maps Microsoft service-health states to the shared health colors.
    .DESCRIPTION
        Returns green for completed or healthy states, red for active issues, and yellow for unknown states.
    .PARAMETER status
        Service-health overview or issue status returned by Graph.
    .EXAMPLE
        Get-IntunerServiceHealthColor -Status 'resolved'
    .EXAMPLE
        Get-IntunerServiceHealthColor -Status 'investigating'
    .NOTES
        Unrecognized and empty states remain yellow for forward compatibility.
    .LINK
        https://learn.microsoft.com/graph/api/resources/servicehealthissue
    #>
    param([AllowNull()][AllowEmptyString()][string]$status)

    if ($status -in @('serviceOperational', 'serviceRestored', 'resolved', 'resolvedExternal', 'falsePositive', 'postIncidentReviewPublished')) { return 'Green' }
    if ($status -in @('reported', 'confirmed', 'investigating', 'serviceDegradation', 'serviceInterruption', 'restoringService', 'verifyingService', 'extendedRecovery', 'investigationSuspended', 'mitigated', 'mitigatedExternal')) { return 'Red' }
    return 'Yellow'
}

function Get-IntunerServiceHealthFingerprint {
    <#
    .SYNOPSIS
        Builds an in-memory signature of current Intune service issues.
    .DESCRIPTION
        Orders overview statuses and active issue IDs, statuses, and modification times so changes can trigger a notification.
    .PARAMETER services
        Intune service-health overview records.
    .PARAMETER issues
        Active Intune service-health issues.
    .EXAMPLE
        Get-IntunerServiceHealthFingerprint -Services @(@{ id = 'Intune'; status = 'serviceOperational' }) -Issues @()
    .EXAMPLE
        Get-Help Get-IntunerServiceHealthFingerprint -Full
    .NOTES
        The signature is retained only in memory for the current session.
    .LINK
        https://learn.microsoft.com/graph/api/resources/servicehealthissue
    #>
    param([object[]]$services = @(), [object[]]$issues = @())
    $parts = @(
        foreach ($service in $services) { 'S:' + (ConvertTo-Json -Compress -InputObject @([string]$service.id, [string]$service.status)) }
        foreach ($issue in $issues) { 'I:' + (ConvertTo-Json -Compress -InputObject @([string]$issue.id, [string]$issue.status, [string]$issue.lastModifiedDateTime)) }
    )
    return (($parts | Sort-Object) -join '|')
}

function Get-IntunerServiceHealthData {
    <#
    .SYNOPSIS
        Retrieves Intune service health and issue history in a batch.
    .DESCRIPTION
        Follows all pages, retries an unsupported issue filter without it, and keeps incomplete sources distinct from empty results.
    .EXAMPLE
        Get-IntunerServiceHealthData
    .EXAMPLE
        Get-Help Get-IntunerServiceHealthData -Full
    .NOTES
        The caller validates permissions and handles notification and display behavior.
    .LINK
        https://learn.microsoft.com/graph/api/serviceannouncement-list-issues
    #>
    $filter = [uri]::EscapeDataString("contains(tolower(service),'intune')")
    $requests = @(
        @{ Name = 'Overview'; Url = '/admin/serviceAnnouncement/healthOverviews' }
        @{ Name = 'Issues'; Url = '/admin/serviceAnnouncement/issues?$filter=' + $filter }
    )
    $results = @(Get-IntunerBatchCollections -Collections $requests -ApiVersion 'v1.0')
    $overview = @($results | Where-Object { $_.Request.Name -eq 'Overview' } | Select-Object -First 1)
    $issues = @($results | Where-Object { $_.Request.Name -eq 'Issues' } | Select-Object -First 1)
    $usedFallback = $false
    if ($issues.Count -and $issues[0].Errors.Count -and
        @($issues[0].Errors | Where-Object { $_ -notmatch '^HTTP (400|501):' }).Count -eq 0) {
        $usedFallback = $true
        $issues = @(Get-IntunerBatchCollections -Collections @(@{ Name = 'Issues'; Url = '/admin/serviceAnnouncement/issues' }) -ApiVersion 'v1.0')
    }
    $overviewError = if (-not $overview.Count) { 'Missing overview response' } elseif ($overview[0].Errors.Count) { $overview[0].Errors -join '; ' } else { '' }
    $issueError = if (-not $issues.Count) { 'Missing issue response' } elseif ($issues[0].Errors.Count) { $issues[0].Errors -join '; ' } else { '' }
    $services = @(if (-not $overviewError) { $overview[0].Items | Where-Object { $_.service -match '(?i)\bIntune\b' -or $_.id -ieq 'Intune' } })
    $allIssues = @(if (-not $issueError) { $issues[0].Items | Where-Object { $_.service -match '(?i)\bIntune\b' } })
    $activeIssues = @($allIssues | Where-Object { $_.isResolved -eq $false -or ($null -eq $_.isResolved -and (Get-IntunerServiceHealthColor -Status $_.status) -eq 'Red') })
    $hasIssues = @($services | Where-Object { (Get-IntunerServiceHealthColor -Status $_.status) -eq 'Red' }).Count -gt 0 -or $activeIssues.Count -gt 0
    $knownHealthy = $services.Count -gt 0 -and @($services | Where-Object { (Get-IntunerServiceHealthColor -Status $_.status) -ne 'Green' }).Count -eq 0
    $state = if ($overviewError -or $issueError) { 'Unknown' } elseif ($hasIssues) { 'Issues' } elseif ($knownHealthy) { 'Healthy' } else { 'Unknown' }
    return [pscustomobject]@{
        Services = @($services); Issues = @($allIssues); OverviewError = $overviewError; IssueError = $issueError
        State = $state; IssueCount = $activeIssues.Count; UsedFallback = $usedFallback
        Fingerprint = Get-IntunerServiceHealthFingerprint -Services $services -Issues $activeIssues
    }
}

function Update-IntunerServiceHealthNotificationState {
    <#
    .SYNOPSIS
        Persists a complete Intune health state and notifies on a transition.
    .DESCRIPTION
        Compares healthy/issues states per tenant using a SHA-256 tenant key. A first detected issue, changed active issue, and subsequent state transitions notify when enabled.
    .PARAMETER state
        Confirmed health classification: Healthy or Issues.
    .PARAMETER issueFingerprint
        In-memory signature of the complete current overview and active issues.
    .EXAMPLE
        Update-IntunerServiceHealthNotificationState -State Issues
    .EXAMPLE
        Get-Help Update-IntunerServiceHealthNotificationState -Full
    .NOTES
        Unknown or incomplete Graph results must not be passed to this helper.
    .LINK
        https://learn.microsoft.com/graph/api/resources/servicehealthissue
    #>
    param([Parameter(Mandatory)][ValidateSet('Healthy', 'Issues')][string]$state, [string]$issueFingerprint = '')

    $tenantId = [string](Get-MgContext).TenantId
    if ([string]::IsNullOrWhiteSpace($tenantId)) { throw 'The active Graph tenant could not be identified for service-health notifications.' }
    $firstSessionCheck = $script:irServiceHealthTenantId -ne $tenantId -or $script:irCurrentServiceHealthState -notin @('Healthy', 'Issues') -or -not $script:irServiceHealthNotificationReady
    $issueChanged = -not $firstSessionCheck -and $state -eq 'Issues' -and $script:irCurrentServiceHealthState -eq 'Issues' -and
        -not [string]::IsNullOrWhiteSpace($issueFingerprint) -and -not [string]::IsNullOrWhiteSpace([string]$script:irServiceHealthIssueFingerprint) -and
        $issueFingerprint -ne $script:irServiceHealthIssueFingerprint
    $script:irServiceHealthTenantId = $tenantId
    $script:irCurrentServiceHealthState = $state
    $hashAlgorithm = [System.Security.Cryptography.SHA256]::Create()
    try {
        $tenantKey = [BitConverter]::ToString($hashAlgorithm.ComputeHash([Text.Encoding]::UTF8.GetBytes($tenantId.Trim().ToLowerInvariant()))).Replace('-', '')
    }
    finally { $hashAlgorithm.Dispose() }

    if ($null -eq $script:irServiceHealthStates) { $script:irServiceHealthStates = @{} }
    $previousState = if ($script:irServiceHealthStates.ContainsKey($tenantKey)) { [string]$script:irServiceHealthStates[$tenantKey] } else { '' }
    $stateChanged = -not [string]::IsNullOrWhiteSpace($previousState) -and $previousState -ne $state
    $script:irServiceHealthStates[$tenantKey] = $state
    try { Save-IntunerThemePreference -Theme $script:irTheme }
    catch {
        if ([string]::IsNullOrWhiteSpace($previousState)) { [void]$script:irServiceHealthStates.Remove($tenantKey) }
        else { $script:irServiceHealthStates[$tenantKey] = $previousState }
        throw
    }
    $script:irServiceHealthNotificationReady = $true
    $script:irServiceHealthIssueFingerprint = if ($state -eq 'Issues') { $issueFingerprint } else { '' }

    $notificationShown = $false
    if ($stateChanged -or $issueChanged -or ($firstSessionCheck -and $state -eq 'Issues')) {
        $message = if ($issueChanged) { 'Intune service issues have changed.' } elseif ($state -eq 'Issues') { 'Intune is reporting service issues.' } else { 'Intune service health has returned to normal.' }
        $notificationShown = [bool](Show-IntunerDesktopNotification -Section ServiceHealth -Message $message)
    }
    return [pscustomobject]@{ State = $state; Changed = ($stateChanged -or $issueChanged); NotificationShown = $notificationShown }
}

function ConvertTo-IntunerServiceHealthIssueRows {
    <#
    .SYNOPSIS
        Builds ordered service-health issue rows.
    .DESCRIPTION
        Selects issues for the service and prepares their display values and links without Graph or UI operations.
    .PARAMETER issues
        Retrieved service-health issues.
    .PARAMETER service
        Intune service overview used to select matching issues.
    .EXAMPLE
        ConvertTo-IntunerServiceHealthIssueRows -Issues @() -Service @{ id = 'Intune'; service = 'Microsoft Intune' }

        Returns no rows for an empty issue collection.
    .EXAMPLE
        Get-Help ConvertTo-IntunerServiceHealthIssueRows -Full

        Shows the row-building helper documentation.
    .NOTES
        Invalid modification dates sort last and display as unavailable.
    .LINK
        https://learn.microsoft.com/graph/api/resources/servicehealthissue
    #>
    param([object[]]$issues = @(), [Parameter(Mandatory)]$service)

    $selected = @($issues | Where-Object { $_.service -ieq $service.service -or ($service.id -ieq 'Intune' -and $_.service -match '(?i)\bIntune\b') })
    $sorted = @($selected | Sort-Object @{ Expression = {
        $modified = [DateTimeOffset]::MinValue
        if ([DateTimeOffset]::TryParse([string]$_.lastModifiedDateTime, [ref]$modified)) { $modified }
        else { [DateTimeOffset]::MinValue }
    }; Descending = $true }, @{ Expression = { [string]$_.id } })
    foreach ($issue in $sorted) {
        $modified = [DateTimeOffset]::MinValue
        $updated = if ([DateTimeOffset]::TryParse([string]$issue.lastModifiedDateTime, [ref]$modified)) { $modified.ToLocalTime().ToString('yyyy-MM-dd HH:mm') } else { 'Unavailable' }
        [pscustomobject]@{
            Updated = $updated; ID = $issue.id; Status = $issue.status; Resolved = $issue.isResolved; Title = $issue.title
            Url = 'https://admin.microsoft.com/Adminportal/Home#/servicehealth/:/alerts/{0}' -f [uri]::EscapeDataString([string]$issue.id)
        }
    }
}

function Show-IntuneServiceHealthReport {
    <#
    .SYNOPSIS
        Lists the tenant's Microsoft Intune service health.
    .DESCRIPTION
        Reads the v1.0 health overview and tenant service-health issues, including resolved cases. Shows the current Intune state followed by every returned Intune issue. Unavailable issue data is not reported as healthy.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-IntuneServiceHealthReport }
    .EXAMPLE
        Get-Help Show-IntuneServiceHealthReport -Full
    .NOTES
        Requires ServiceHealth.Read.All and an authorized service-health role. A numbered action reloads; ENTER/ESC returns to Main Menu.
    .LINK
        https://learn.microsoft.com/graph/api/serviceannouncement-list-healthoverviews
    #>
    Show-IntunerHeader -View 'Intune Service Health'
    if (-not (Test-GraphAccess -RequiredScopes $script:serviceHealthScopes)) { $script:irCurrentServiceHealthState = 'Unknown'; return }
    try {
        $healthData = Invoke-WithSpinner -Action { Get-IntunerServiceHealthData }
        if ($healthData.OverviewError) { throw $healthData.OverviewError }
        if ($healthData.UsedFallback) { Write-Host 'The service did not support the issue filter; all service issues were retrieved.' -ForegroundColor Yellow }
        $services = @($healthData.Services)
        if ($services.Count -eq 0) { $script:irCurrentServiceHealthState = 'Unknown'; Write-Host 'No Intune health overview was returned; this does not confirm that Intune is healthy.' -ForegroundColor Yellow }
        $issuesAvailable = -not $healthData.IssueError
        $allIssues = @($healthData.Issues)
        $issueLoadError = $healthData.IssueError
        if ($services.Count -gt 0) {
            try {
                if (-not $issuesAvailable) { throw $issueLoadError }
                $healthState = $healthData.State
                if ($healthState -in @('Healthy', 'Issues')) {
                    try { [void](Update-IntunerServiceHealthNotificationState -State $healthState -IssueFingerprint $healthData.Fingerprint) }
                    catch { Write-Host ('Service-health notification state could not be updated: {0}' -f $_.Exception.Message) -ForegroundColor Yellow }
                }
                else { $script:irCurrentServiceHealthState = 'Unknown' }
            }
            catch { $script:irCurrentServiceHealthState = 'Unknown'; $issueLoadError = Get-GraphErrorDetail -ErrorRecord $_ }
        }
        foreach ($service in $services) {
            Write-IntunerBold -Text $service.service -ForegroundColor Cyan
            Write-Host '------' -ForegroundColor Cyan
            Write-Host 'Status: ' -ForegroundColor White -NoNewline
            Write-Host $service.status -ForegroundColor (Get-IntunerServiceHealthColor -Status $service.status)
            Write-Host ('Checked: {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')) -ForegroundColor White
            if ($issuesAvailable) {
                Write-Host
                Write-Host
                Write-IntunerBold -Text 'Intune cases (including resolved)' -ForegroundColor Cyan
                $irIssueRows = @(ConvertTo-IntunerServiceHealthIssueRows -Issues $allIssues -Service $service)
                Write-IntunerTable -Rows $irIssueRows -Property @('ID', 'Status', 'Updated', 'Resolved', 'Title') -TabTitle 'Recent issues' -LinkColumn 'ID' -LinkUrls @($irIssueRows | ForEach-Object { $_.Url })
            }
            else {
                Write-Host ('Intune issue details unavailable: {0}' -f $issueLoadError) -ForegroundColor Yellow
                Write-Host 'Issue check incomplete: cannot confirm whether there are current Intune issues.' -ForegroundColor Yellow
            }
        }
    }
    catch { $script:irCurrentServiceHealthState = 'Unknown'; Write-Host ('Intune service health request failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
    Write-Host
    Wait-IntunerReport -ReturnMenu 'Main Menu'
}
