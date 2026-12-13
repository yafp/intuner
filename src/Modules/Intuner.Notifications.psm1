#requires -Version 5.1

function Show-IntunerDesktopNotification {
	<#
	.SYNOPSIS
	    Shows an enabled Intuner desktop notification.
	.DESCRIPTION
	    Uses the Windows notification-area icon for CSV export and Intune service-health events. Notifications are shown only when the app-wide and matching section preferences are enabled.
	.PARAMETER section
	    Notification section: CsvExport or ServiceHealth.
	.PARAMETER message
	    Non-sensitive notification text.
	.EXAMPLE
	    Show-IntunerDesktopNotification -Section CsvExport -Message 'C:\Users\user\Downloads\report.csv'
	.EXAMPLE
	    Show-IntunerDesktopNotification -Section ServiceHealth -Message 'Intune is reporting service issues.'
	.NOTES
	    Uses the built-in Windows application icon; no third-party notification package is required.
	.LINK
	    https://learn.microsoft.com/dotnet/api/system.windows.forms.notifyicon
	#>
	param(
		[Parameter(Mandatory)][ValidateSet('CsvExport', 'ServiceHealth')][string]$section,
		[Parameter(Mandatory)][AllowEmptyString()][string]$message
	)

	if (-not $script:irNotificationsEnabled) { return $false }
	if ($section -eq 'CsvExport' -and -not $script:irCsvExportNotificationsEnabled) { return $false }
	if ($section -eq 'ServiceHealth' -and -not $script:irServiceHealthNotificationsEnabled) { return $false }
	if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { throw 'Desktop notifications are supported only on Windows.' }

	if ($null -eq $script:irNotificationIcon) {
		Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
		Add-Type -AssemblyName System.Drawing -ErrorAction Stop
		$notificationIcon = New-Object System.Windows.Forms.NotifyIcon
		try {
			$notificationIcon.Icon = [System.Drawing.SystemIcons]::Application
			$notificationIcon.Text = ([string]$script:intunerName).Substring(0, [Math]::Min(63, ([string]$script:intunerName).Length))
			$notificationIcon.Visible = $true
			$script:irNotificationIcon = $notificationIcon
		}
		catch {
			$notificationIcon.Dispose()
			throw
		}
	}

	$title = '{0} - {1}' -f $script:intunerName, $(if ($section -eq 'CsvExport') { 'CSV export' } else { 'Service health' })
	if ($title.Length -gt 63) { $title = $title.Substring(0, 60) + '...' }
	$notificationText = if ($message.Length -gt 255) { $message.Substring(0, 252) + '...' } else { $message }
	$script:irNotificationIcon.ShowBalloonTip(10000, $title, $notificationText, [System.Windows.Forms.ToolTipIcon]::Info)
	return $true
}

function Close-IntunerDesktopNotifications {
	<#
	.SYNOPSIS
	    Releases the notification-area icon when Intuner exits.
	.DESCRIPTION
	    Hides and disposes the lazily created Windows notification icon.
	.EXAMPLE
	    Close-IntunerDesktopNotifications
	.EXAMPLE
	    Get-Help Close-IntunerDesktopNotifications -Full
	.NOTES
	    Internal application cleanup helper.
	.LINK
	    https://learn.microsoft.com/dotnet/api/system.windows.forms.notifyicon.dispose
	#>
	if ($null -ne $script:irNotificationIcon) {
		$script:irNotificationIcon.Visible = $false
		$script:irNotificationIcon.Dispose()
		$script:irNotificationIcon = $null
	}
}

