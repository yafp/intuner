#requires -Version 7.6

# Audit history views and menu.

function Get-IntunerAuditViews {
    <#
    .SYNOPSIS
        Defines the Audit Log menu.
    .DESCRIPTION
        Keeps view names and numeric choices shared by navigation and report headings.
    .EXAMPLE
        Get-IntunerAuditViews
    .EXAMPLE
        Get-Help Get-IntunerAuditViews -Full
    .NOTES
        All views use Intune auditEvents, not Entra directory audit logs.
    .LINK
        https://learn.microsoft.com/graph/api/intune-auditing-auditevent-list
    #>
    'Intune activity by date', 'Failed administrative operations', 'Changes by administrator', 'Changes to policies', 'Changes to applications', 'Deleted objects', 'Remote device actions', 'Search audit log'
}

function Select-IntunerAuditRows {
    <#
    .SYNOPSIS
        Selects and formats one audit view from retrieved events.
    .DESCRIPTION
        Uses operation/resource metadata for changes, policies, apps, deletion, and remote actions. Search terms are literal case-insensitive substrings. Displays changed field names but never old/new values, which can contain secrets.
    .PARAMETER events
        Retrieved Intune audit events.
    .PARAMETER mode
        Audit view number 1 through 8; the menu maps 1 to search (view 8).
    .PARAMETER changesOnly
        For the activity-by-date view, show only likely changes instead of all activity.
    .PARAMETER term
        Administrator identity substring or audit-search substring.
    .PARAMETER since
        UTC lower bound, checked locally as well as in the Graph query.
    .EXAMPLE
        Select-IntunerAuditRows -Events @() -Mode 1 -Since ([datetimeoffset]::UtcNow.AddDays(-7))
    .EXAMPLE
        Get-Help Select-IntunerAuditRows -Full
    .NOTES
        Unknown activity labels can require review; audit retention and RBAC limit coverage.
    .LINK
        https://learn.microsoft.com/graph/api/resources/intune-auditing-auditevent
    #>
    param([object[]]$events = @(), [ValidateRange(1, 8)][int]$mode = 1, [string]$term = '', [Parameter(Mandatory)][datetimeoffset]$since, [switch]$changesOnly)
    $rows = foreach ($event in $events) {
        $time = [datetimeoffset]::MinValue
        if (-not [datetimeoffset]::TryParse([string]$event.activityDateTime, [ref]$time) -or $time -lt $since -or $time -gt [datetimeoffset]::UtcNow) { continue }
        $actor = @($event.actor.userPrincipalName, $event.actor.applicationDisplayName, $event.actor.servicePrincipalName, $event.actor.userId, $event.actor.applicationId) -join ' '
        $resourceTypes = @($event.resources | ForEach-Object { $_.type; $_.auditResourceType }) -join ' '
        $operation = '{0} {1} {2}' -f $event.activityType, $event.activityOperationType, $event.activity
        $isChange = $operation -match '(?i)create|update|delete|assign|patch|put|post|remove|set|sync|wipe|retire|reboot|reset'
        $keep = switch ($mode) {
            1 { -not $changesOnly -or $isChange }
            2 { [string]$event.activityResult -match '(?i)fail|error|denied' }
            3 { $isChange -and $actor.IndexOf($term, [StringComparison]::OrdinalIgnoreCase) -ge 0 }
            4 { $isChange -and ('{0} {1}' -f $event.category, $resourceTypes) -match '(?i)policy|configuration|compliance|template' }
            5 { $isChange -and ('{0} {1}' -f $event.category, $resourceTypes) -match '(?i)application|mobileApp|managedApp' }
            6 { $operation -match '(?i)delete|remove' }
            7 { $operation -match '(?i)syncDevice|sync device|wipe|retire|reboot|remote.?lock|reset.?passcode|locate.?device|collect.?diagnostic|rotate.?bitlocker|clean.?windows|shut.?down|remote.?action' }
            8 {
                $text = @($actor, $event.activity, $event.displayName, $event.category, $event.id, $event.correlationId, $event.activityResult, $resourceTypes, @($event.resources | ForEach-Object { $_.displayName; $_.resourceId }) -join ' ') -join ' '
                $text.IndexOf($term, [StringComparison]::OrdinalIgnoreCase) -ge 0
            }
        }
        if (-not $keep) { continue }
        $administrator = if ($event.actor.userPrincipalName) { $event.actor.userPrincipalName } elseif ($event.actor.applicationDisplayName) { $event.actor.applicationDisplayName } else { $actor.Trim() }
        [pscustomobject]@{
            UTC = $time.ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss')
            Administrator = $administrator
            Activity = $(if ($event.activity) { $event.activity } else { $event.displayName })
            Operation = $operation
            Result = $event.activityResult
            Resources = @($event.resources | ForEach-Object { '{0} ({1})' -f $_.displayName, $_.resourceId }) -join '; '
            ChangedFields = @($event.resources | ForEach-Object { $_.modifiedProperties } | ForEach-Object { $_.displayName } | Sort-Object -Unique) -join ', '
            EventId = $event.id
        }
    }
    @($rows | Sort-Object UTC -Descending)
}

function Show-IntunerAuditHistory {
    <#
    .SYNOPSIS
        Displays one Audit Log query.
    .DESCRIPTION
        Checks Intune audit read permissions, limits the request by UTC time, follows all pages, and filters the selected activity type locally. Reload retains query parameters; ENTER/ESC returns to the audit menu. Remote-action filters reset on reload.
    .PARAMETER mode
        Menu choice from Get-IntunerAuditViews.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-IntunerAuditHistory -Mode 1 }
    .EXAMPLE
        Get-Help Show-IntunerAuditHistory -Full
    .NOTES
        All views accept a lookback of 1-365 days; the activity view also distinguishes all activity from likely changes. Actual tenant retention may be shorter.
    .LINK
        https://learn.microsoft.com/graph/api/intune-auditing-auditevent-list
    #>
    param([ValidateRange(1, 8)][int]$mode = 1)
    Show-IntunerHeader -View ('Audit Log -> {0}' -f @(Get-IntunerAuditViews)[$mode - 1])
    if (-not (Test-GraphAccess -RequiredScopes $script:auditHistoryScopes)) { return }
    $days = 30
    $inputDays = Read-IntunerInput -Prompt 'Enter audit lookback days (1-365): ' -CacheKey 'audit.days'
    if ($inputDays -in @('', 'ESC')) { return }
    if (-not [int]::TryParse($inputDays, [ref]$days) -or $days -lt 1 -or $days -gt 365) { Write-Host 'Enter 1-365 days.' -ForegroundColor Yellow; return }
    $changesOnly = $false
    if ($mode -eq 1) {
        while ($true) {
            $activityChoice = Read-IntunerInput -Prompt 'Show [A]ll activity or [C]hanges only: ' -SingleKey
            if ([string]::IsNullOrWhiteSpace($activityChoice) -or $activityChoice -eq 'ESC') { return }
            if ($activityChoice -match '^[AC]$') { $changesOnly = $activityChoice.ToUpperInvariant() -eq 'C'; break }
            Write-Host 'Enter A for all activity or C for changes only.' -ForegroundColor Yellow
        }
    }
    $term = ''
    if ($mode -in @(3, 8)) {
        $term = Read-IntunerInput -Prompt 'Enter audit search text or administrator: ' -CacheKey 'audit.term'
        if ([string]::IsNullOrWhiteSpace($term) -or $term -eq 'ESC') { return }
        $term = $term.Trim()
    }
    $since = [datetimeoffset]::UtcNow.AddDays(-$days)
    try {
        $filter = [uri]::EscapeDataString('activityDateTime ge ' + $since.ToString('yyyy-MM-ddTHH:mm:ssZ'))
        $stagedRows = [System.Collections.Generic.List[object]]::new()
        Invoke-WithSpinner -Action {
            Get-GraphCollection -Uri ('https://graph.microsoft.com/v1.0/deviceManagement/auditEvents?$filter={0}' -f $filter) -OnPage {
                param($events)
                foreach ($row in @(Select-IntunerAuditRows -Events $events -Mode $mode -Term $term -Since $since -ChangesOnly:$changesOnly)) { $stagedRows.Add($row) }
            }
        }
        $rows = @($stagedRows.ToArray() | Sort-Object UTC -Descending)
        $filterKey = '1'
        do {
            Show-IntunerHeader -View ('Audit Log -> {0}' -f @(Get-IntunerAuditViews)[$mode - 1])
            $patterns = @{ '2' = 'sync'; '3' = 'retire'; '4' = 'wipe'; '5' = 'reboot'; '6' = 'shut.?down'; '7' = 'lock'; '8' = 'locate' }
            $visibleRows = if ($mode -eq 7 -and $patterns.ContainsKey($filterKey)) { @($rows | Where-Object { $_.Operation -match $patterns[$filterKey] }) } else { @($rows) }
            if ($mode -eq 7) {
                foreach ($action in @(@('1', 'Unset Filters'), @('2', 'Filter Sync'), @('3', 'Filter Retire'), @('4', 'Filter Wipe'), @('5', 'Filter Reboot'), @('6', 'Filter Shutdown'), @('7', 'Filter Lock'), @('8', 'Filter Locate'))) {
                    $script:irUiActions.Add([pscustomobject]@{ Key = $action[0]; Text = $action[1] })
                }
            }
            Write-Host ('UTC period: {0} to {1}; {2} matching events' -f $since.ToString('u'), [datetimeoffset]::UtcNow.ToString('u'), $visibleRows.Count) -ForegroundColor White
            if ($mode -eq 7 -and $filterKey -ne '1') { Write-Host ('Filter: {0}' -f $patterns[$filterKey].Replace('.?', '')) -ForegroundColor White }
            $columns = @('UTC', 'Administrator', 'Activity', 'Result', 'Resources')
            if ($mode -in @(1, 2, 7)) { $columns += 'ChangedFields' }
            $columns += 'EventId'
            $colorResult = if ($mode -eq 1) { $changesOnly } else { $mode -in @(3, 4, 5, 6, 7, 8) }
            Write-IntunerTable -Rows $visibleRows -Property $columns -ColorResult:$colorResult
            Write-Host 'Coverage is limited by audit retention/RBAC. Changed values are intentionally not displayed.' -ForegroundColor Yellow
            if ($mode -ne 7) { break }
            $choice = Read-IntunerInput -Prompt 'Press R to reload: ' -SingleKey
            if ($choice -eq 'R') { $script:reloadReport = $true; return }
            if ($choice -in @('', 'ESC')) { return }
            if ($choice -in @('1', '2', '3', '4', '5', '6', '7', '8')) { $filterKey = $choice }
        } while ($true)
    }
    catch [Intuner.NavigationException] { throw }
    catch { Write-Host ('Audit query failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
    Wait-IntunerReport -ReturnMenu 'Audit Log'
}

function Show-IntunerAuditMenu {
    <#
    .SYNOPSIS
        Offers the Audit Log menu.
    .DESCRIPTION
        Displays eight audit queries in the requested order. Search is available on key 1; ENTER/ESC returns to Main Menu.
    .EXAMPLE
        Show-IntunerAuditMenu
    .EXAMPLE
        Get-Help Show-IntunerAuditMenu -Full
    .NOTES
        Each report checks access and uses the shared iterative reload workflow.
    .LINK
        https://learn.microsoft.com/graph/api/intune-auditing-auditevent-list
    #>
    while ($true) {
        Show-IntunerHeader -View 'Audit Log'
        $views = @(Get-IntunerAuditViews)
        Write-IntunerMenuOption -Key '1' -Text $views[7]
        for ($index = 0; $index -lt 7; $index++) {
            $key = [string]($index + 2)
            Write-IntunerMenuOption -Key $key -Text $views[$index]
        }
        Write-Host
        $choice = Read-IntunerInput -Prompt 'Select an audit query: ' -SingleKey
        if ($choice -in @('', 'ESC')) { return }
        $mode = 0
        if ($choice -eq '1') { $mode = 8 }
        elseif ([int]::TryParse($choice, [ref]$mode) -and $mode -ge 2 -and $mode -le 8) { $mode-- }
        else { $mode = 0; Write-Host 'Enter a query number from 1 to 8.' -ForegroundColor Yellow }
        if ($mode -ge 1 -and $mode -le 8) { Invoke-IntunerReport -Action { Show-IntunerAuditHistory -Mode $mode } }
    }
}
