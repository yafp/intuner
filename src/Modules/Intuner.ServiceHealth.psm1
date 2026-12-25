#requires -Version 7.4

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
		$services = @(Invoke-WithSpinner -Action { Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/healthOverviews' } | Where-Object { $_.service -match '(?i)\bIntune\b' -or $_.id -ieq 'Intune' })
		if ($services.Count -eq 0) { $script:irCurrentServiceHealthState = 'Unknown'; Write-Host 'No Intune health overview was returned; this does not confirm that Intune is healthy.' -ForegroundColor Yellow }
		$issuesAvailable = $false
		$allIssues = @()
		if ($services.Count -gt 0) {
			try {
				$allIssues = @(Invoke-WithSpinner -Action {
					Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/issues' | Where-Object {
						$_.service -match '(?i)\bIntune\b'
					}
				})
				$issuesAvailable = $true
				$activeIssues = @($allIssues | Where-Object { $_.isResolved -eq $false -or ($null -eq $_.isResolved -and (Get-IntunerServiceHealthColor -Status $_.status) -eq 'Red') })
				$hasIssues = @($services | Where-Object { (Get-IntunerServiceHealthColor -Status $_.status) -eq 'Red' }).Count -gt 0 -or $activeIssues.Count -gt 0
				$knownHealthy = @($services | Where-Object { (Get-IntunerServiceHealthColor -Status $_.status) -ne 'Green' }).Count -eq 0
				$healthState = if ($hasIssues) { 'Issues' } elseif ($knownHealthy) { 'Healthy' } else { 'Unknown' }
				if ($healthState -in @('Healthy', 'Issues')) {
					$fingerprint = Get-IntunerServiceHealthFingerprint -Services $services -Issues $activeIssues
					try { [void](Update-IntunerServiceHealthNotificationState -State $healthState -IssueFingerprint $fingerprint) }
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
