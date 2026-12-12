#requires -Version 5.1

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
	if (-not (Test-GraphAccess -RequiredScopes $script:serviceHealthScopes)) { return }
	try {
		$services = @(Invoke-WithSpinner -Action { Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/healthOverviews' } | Where-Object { $_.service -match '(?i)\bIntune\b' -or $_.id -ieq 'Intune' })
		if ($services.Count -eq 0) { Write-Host 'No Intune health overview was returned; this does not confirm that Intune is healthy.' -ForegroundColor Yellow }
		foreach ($service in $services) {
			Write-IntunerBold -Text $service.service -ForegroundColor Cyan
			Write-Host '------' -ForegroundColor Cyan
			Write-Host 'Status: ' -ForegroundColor White -NoNewline
			Write-Host $service.status -ForegroundColor (Get-IntunerServiceHealthColor -Status $service.status)
			Write-Host ('Checked: {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')) -ForegroundColor White
			try {
				$issues = @(Invoke-WithSpinner -Action {
					Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/issues' | Where-Object {
						$_.service -ieq $service.service -or ($service.id -ieq 'Intune' -and $_.service -match '(?i)\bIntune\b')
					}
				})
				Write-Host
				Write-Host
				Write-IntunerBold -Text 'Intune cases (including resolved)' -ForegroundColor Cyan
				$irSortedIssues = @($issues | Sort-Object @{ Expression = {
					$irModified = [DateTimeOffset]::MinValue
					if ([DateTimeOffset]::TryParse([string]$_.lastModifiedDateTime, [ref]$irModified)) { $irModified }
					else { [DateTimeOffset]::MinValue }
				}; Descending = $true }, @{ Expression = { [string]$_.id } })
				$irIssueRows = @($irSortedIssues | ForEach-Object {
					$irModified = [DateTimeOffset]::MinValue
					$irUpdated = if ([DateTimeOffset]::TryParse([string]$_.lastModifiedDateTime, [ref]$irModified)) { $irModified.ToLocalTime().ToString('yyyy-MM-dd HH:mm') } else { 'Unavailable' }
					[pscustomobject]@{ Updated = $irUpdated; ID = $_.id; Status = $_.status; Resolved = $_.isResolved; Title = $_.title }
				})
				$irIssueUrls = @($irSortedIssues | ForEach-Object {
					'https://admin.microsoft.com/Adminportal/Home#/servicehealth/:/alerts/{0}' -f [uri]::EscapeDataString([string]$_.id)
				})
				Write-IntunerTable -Rows $irIssueRows -Property @('ID', 'Status', 'Updated', 'Resolved', 'Title') -TabTitle 'Recent issues' -LinkColumn 'ID' -LinkUrls $irIssueUrls
			}
			catch {
				Write-Host ('Intune issue details unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Yellow
				Write-Host 'Issue check incomplete: cannot confirm whether there are current Intune issues.' -ForegroundColor Yellow
			}
		}
	}
	catch { Write-Host ('Intune service health request failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
	Write-Host
	Wait-IntunerReport -ReturnMenu 'Main Menu'
}
