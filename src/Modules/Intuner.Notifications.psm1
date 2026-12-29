#requires -Version 7.6

function Show-IntunerDesktopNotification {
    <#
    .SYNOPSIS
        Shows an enabled Intuner desktop notification.
    .DESCRIPTION
        Uses the Intuner icon in the Windows notification area and notification balloon for CSV export and Intune service-health events. Notifications are shown only when the app-wide and matching section preferences are enabled.
    .PARAMETER section
        Notification section: CsvExport or ServiceHealth.
    .PARAMETER message
        Non-sensitive notification text.
    .EXAMPLE
        Show-IntunerDesktopNotification -Section CsvExport -Message 'C:\Users\user\Downloads\report.csv'
    .EXAMPLE
        Show-IntunerDesktopNotification -Section ServiceHealth -Message 'Intune is reporting service issues.'
    .NOTES
        Uses the bundled Intuner icon; no third-party notification package is required. Windows controls the balloon's presentation.
    .LINK
        https://learn.microsoft.com/windows/win32/api/shellapi/nf-shellapi-shell_notifyiconw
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
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        if ($null -eq ('Intuner.Notifications.TrayNotification' -as [type])) {
            Add-Type -Path (Join-Path $script:irTerminalGuiSourcePath 'Notifications\IntunerTrayNotification.cs') -ErrorAction Stop
        }
        $appIcon = $null
        try {
            $appIcon = [System.Drawing.Icon]::new((Join-Path $script:irTerminalGuiSourcePath 'Assets\intuner.ico'))
            $tip = ([string]$script:intunerName).Substring(0, [Math]::Min(63, ([string]$script:intunerName).Length))
            $script:irNotificationIcon = [Intuner.Notifications.TrayNotification]::new($appIcon.Handle, $tip)
            $script:irNotificationAppIcon = $appIcon
        }
        catch {
            if ($null -ne $appIcon) { $appIcon.Dispose() }
            throw
        }
    }

    $title = '{0} - {1}' -f $script:intunerName, $(if ($section -eq 'CsvExport') { 'CSV export' } else { 'Service health' })
    if ($title.Length -gt 63) { $title = $title.Substring(0, 60) + '...' }
    $notificationText = if ($message.Length -gt 255) { $message.Substring(0, 252) + '...' } else { $message }
    $script:irNotificationIcon.Show($title, $notificationText)
    return $true
}

function Close-IntunerDesktopNotifications {
    <#
    .SYNOPSIS
        Releases the notification-area icon when Intuner exits.
    .DESCRIPTION
        Removes and disposes the lazily created Windows notification icon.
    .EXAMPLE
        Close-IntunerDesktopNotifications
    .EXAMPLE
        Get-Help Close-IntunerDesktopNotifications -Full
    .NOTES
        Internal application cleanup helper.
    .LINK
        https://learn.microsoft.com/windows/win32/api/shellapi/nf-shellapi-shell_notifyiconw
    #>
    if ($null -ne $script:irNotificationIcon) {
        try { $script:irNotificationIcon.Dispose() }
        finally {
            $script:irNotificationIcon = $null
            if ($null -ne $script:irNotificationAppIcon) { $script:irNotificationAppIcon.Dispose(); $script:irNotificationAppIcon = $null }
        }
    }
}

