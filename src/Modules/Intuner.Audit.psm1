#requires -Version 5.1

# Audit history views and menu.

function Get-IntunerAuditViews {
	<#
	.SYNOPSIS
	    Defines the Audit & Change History menu.
	.DESCRIPTION
	    Keeps view names and numeric choices shared by navigation and report headings; configurable lookback replaces the fixed 24-hour and 7-day views.
	.EXAMPLE
	    Get-IntunerAuditViews
	.EXAMPLE
	    Get-Help Get-IntunerAuditViews -Full
	.NOTES
	    All views use Intune auditEvents, not Entra directory audit logs.
	.LINK
	    https://learn.microsoft.com/graph/api/intune-auditing-auditevent-list
	#>
	'Recent Intune activity', 'Changes during last x days', 'Failed administrative operations', 'Changes by administrator', 'Changes to policies', 'Changes to applications', 'Deleted objects', 'Remote device actions (Demo using filter)', 'Search audit log'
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
	    Audit view number 1 through 9; the menu maps 0 to search (view 9).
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
	param([object[]]$events = @(), [ValidateRange(1, 9)][int]$mode = 1, [string]$term = '', [Parameter(Mandatory)][datetimeoffset]$since)
	$rows = foreach ($event in $events) {
		$time = [datetimeoffset]::MinValue
		if (-not [datetimeoffset]::TryParse([string]$event.activityDateTime, [ref]$time) -or $time -lt $since -or $time -gt [datetimeoffset]::UtcNow) { continue }
		$actor = @($event.actor.userPrincipalName, $event.actor.applicationDisplayName, $event.actor.servicePrincipalName, $event.actor.userId, $event.actor.applicationId) -join ' '
		$resourceTypes = @($event.resources | ForEach-Object { $_.type; $_.auditResourceType }) -join ' '
		$operation = '{0} {1} {2}' -f $event.activityType, $event.activityOperationType, $event.activity
		$isChange = $operation -match '(?i)create|update|delete|assign|patch|put|post|remove|set|sync|wipe|retire|reboot|reset'
		$keep = switch ($mode) {
			1 { $true }
			2 { $isChange }
			3 { [string]$event.activityResult -match '(?i)fail|error|denied' }
			4 { $isChange -and $actor.IndexOf($term, [StringComparison]::OrdinalIgnoreCase) -ge 0 }
			5 { $isChange -and ('{0} {1}' -f $event.category, $resourceTypes) -match '(?i)policy|configuration|compliance|template' }
			6 { $isChange -and ('{0} {1}' -f $event.category, $resourceTypes) -match '(?i)application|mobileApp|managedApp' }
			7 { $operation -match '(?i)delete|remove' }
			8 { $operation -match '(?i)syncDevice|sync device|wipe|retire|reboot|remote.?lock|reset.?passcode|locate.?device|collect.?diagnostic|rotate.?bitlocker|clean.?windows|shut.?down|remote.?action' }
			9 {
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
	    Displays one Audit & Change History query.
	.DESCRIPTION
	    Checks Intune audit read permissions, limits the request by UTC time, follows all pages, and filters the selected activity type locally. Reload retains query parameters; ENTER/ESC returns to the audit menu. Remote-action filters reset on reload.
	.PARAMETER mode
	    Menu choice from Get-IntunerAuditViews.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-IntunerAuditHistory -Mode 2 }
	.EXAMPLE
	    Get-Help Show-IntunerAuditHistory -Full
	.NOTES
	    Recent activity defaults to 7 days. Other non-fixed views accept a lookback of 1-365 days; actual tenant retention may be shorter.
	.LINK
	    https://learn.microsoft.com/graph/api/intune-auditing-auditevent-list
	#>
	param([ValidateRange(1, 9)][int]$mode = 1)
	Show-IntunerHeader -View ('Audit & Change History -> {0}' -f @(Get-IntunerAuditViews)[$mode - 1])
	if (-not (Test-GraphAccess -RequiredScopes $script:auditHistoryScopes)) { return }
	$days = if ($mode -eq 1) { 7 } else { 30 }
	if ($mode -ne 1) {
		$inputDays = Read-IntunerInput -Prompt 'Enter audit lookback days (1-365; ENTER or ESC to return): '
		if ($inputDays -in @('', 'ESC')) { return }
		if (-not [int]::TryParse($inputDays, [ref]$days) -or $days -lt 1 -or $days -gt 365) { Write-Host 'Enter 1-365 days.' -ForegroundColor Yellow; return }
	}
	$term = ''
	if ($mode -in @(4, 9)) {
		$term = Read-IntunerInput -Prompt 'Enter audit search text or administrator (ENTER or ESC to return): '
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
				foreach ($row in @(Select-IntunerAuditRows -Events $events -Mode $mode -Term $term -Since $since)) { $stagedRows.Add($row) }
			}
		}
		$rows = @($stagedRows.ToArray() | Sort-Object UTC -Descending)
		$filterKey = '1'
		do {
			Show-IntunerHeader -View ('Audit & Change History -> {0}' -f @(Get-IntunerAuditViews)[$mode - 1])
			$patterns = @{ '2' = 'sync'; '3' = 'retire'; '4' = 'wipe'; '5' = 'reboot'; '6' = 'shut.?down'; '7' = 'lock'; '8' = 'locate' }
			$visibleRows = if ($mode -eq 8 -and $patterns.ContainsKey($filterKey)) { @($rows | Where-Object { $_.Operation -match $patterns[$filterKey] }) } else { @($rows) }
			if ($mode -eq 8) {
				foreach ($action in @(@('1', 'Unset Filters'), @('2', 'Filter Sync'), @('3', 'Filter Retire'), @('4', 'Filter Wipe'), @('5', 'Filter Reboot'), @('6', 'Filter Shutdown'), @('7', 'Filter Lock'), @('8', 'Filter Locate'))) {
					$script:irUiActions.Add([pscustomobject]@{ Key = $action[0]; Text = $action[1] })
				}
			}
			Write-Host ('UTC period: {0} to {1}; {2} matching events' -f $since.ToString('u'), [datetimeoffset]::UtcNow.ToString('u'), $visibleRows.Count) -ForegroundColor White
			if ($mode -eq 8 -and $filterKey -ne '1') { Write-Host ('Filter: {0}' -f $patterns[$filterKey].Replace('.?', '')) -ForegroundColor White }
			$columns = @('UTC', 'Administrator', 'Activity', 'Result', 'Resources')
			if ($mode -notin @(2, 4, 5, 6, 7, 9)) { $columns += 'ChangedFields' }
			$columns += 'EventId'
			Write-IntunerTable -Rows $visibleRows -Property $columns -ColorResult:($mode -in @(2, 4, 5, 6, 7, 8, 9))
			Write-Host 'Coverage is limited by audit retention/RBAC. Changed values are intentionally not displayed.' -ForegroundColor Yellow
			if ($mode -ne 8) { break }
			$choice = Read-IntunerInput -Prompt 'Press R to reload: ' -SingleKey
			if ($choice -eq 'R') { $script:reloadReport = $true; return }
			if ($choice -in @('', 'ESC')) { return }
			if ($choice -in @('1', '2', '3', '4', '5', '6', '7', '8')) { $filterKey = $choice }
		} while ($true)
	}
	catch { Write-Host ('Audit query failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
	Wait-IntunerReport -ReturnMenu 'Audit & Change History'
}

function Show-IntunerAuditMenu {
	<#
	.SYNOPSIS
	    Offers the Audit & Change History menu.
	.DESCRIPTION
	    Displays nine audit queries in the requested order. Search remains available on key 0; ENTER/ESC returns to Main Menu.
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
		Show-IntunerHeader -View 'Audit & Change History'
		$views = @(Get-IntunerAuditViews)
		Write-IntunerMenuOption -Key '0' -Text $views[8]
		for ($index = 0; $index -lt 8; $index++) {
			$key = [string]($index + 1)
			Write-IntunerMenuOption -Key $key -Text $views[$index]
		}
		Write-Host
		$choice = Read-IntunerInput -Prompt 'Select an audit query: ' -SingleKey
		if ($choice -in @('', 'ESC')) { return }
		$mode = 0
		if ($choice -eq '0') { $mode = 9 }
		elseif ([int]::TryParse($choice, [ref]$mode) -and $mode -ge 1 -and $mode -le 8) { }
		else { Write-Host 'Enter a query number from 1 to 8, or 0 for search.' -ForegroundColor Yellow }
		if ($mode -ge 1 -and $mode -le 9) { Invoke-IntunerReport -Action { Show-IntunerAuditHistory -Mode $mode } }
	}
}
