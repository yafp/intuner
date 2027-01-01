#requires -Version 7.6

function Get-IntunerLoggedOnUsers {
    <#
    .SYNOPSIS
        Retrieves logged-on-user details for selected managed devices.
    .DESCRIPTION
        Loads the beta usersLoggedOn property only for devices requested by a report drill-down and returns per-device errors separately.
    .PARAMETER devices
        Selected managed devices with IDs.
    .EXAMPLE
        Get-IntunerLoggedOnUsers -Devices $selectedDevices
    .EXAMPLE
        Get-Help Get-IntunerLoggedOnUsers -Full
    .NOTES
        The caller validates Graph access and decides how to present incomplete device details.
    .LINK
        https://learn.microsoft.com/graph/api/intune-devices-manageddevice-get?view=graph-rest-beta
    #>
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$devices)

    $requests = [System.Collections.Generic.List[object]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()
    foreach ($device in $devices) {
        $deviceId = [string]$device.id
        if ([string]::IsNullOrWhiteSpace($deviceId)) {
            $warnings.Add('Logged-on-user details unavailable for a device without an ID.')
            continue
        }
        $requests.Add(@{
            DeviceId = $deviceId
            Single = $true
            Url = '/deviceManagement/managedDevices/{0}?$select=id,usersLoggedOn' -f [uri]::EscapeDataString($deviceId)
        })
    }
    $usersByDeviceId = @{}
    foreach ($result in @(Get-IntunerBatchCollections -Collections $requests.ToArray() -ApiVersion 'beta')) {
        $deviceId = [string]$result.Request.DeviceId
        if ($result.Errors.Count -gt 0) {
            $warnings.Add(('Logged-on-user details unavailable for {0}: {1}' -f $deviceId, ($result.Errors -join '; ')))
            continue
        }
        if ($result.Items.Count -ne 1 -or $null -eq $result.Items[0]) {
            $warnings.Add(('Graph returned no logged-on-user details for {0}.' -f $deviceId))
            continue
        }
        $usersByDeviceId[$deviceId] = @($result.Items[0].usersLoggedOn)
    }
    return [pscustomobject]@{ UsersByDeviceId = $usersByDeviceId; Warnings = $warnings.ToArray() }
}

function Show-DeviceComplianceReport {
    <#
    .SYNOPSIS
        Summarizes compliant, non-compliant, and other compliance states by platform.
    .DESCRIPTION
        Summarizes compliant, non-compliant, and other compliance states by platform. The Windows view offers an on-demand Graph setting-summary drill-down; its snapshot and coverage can differ from the device counts. Offers numbered reload and export actions or ENTER/ESC to return.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-DeviceComplianceReport }

        Opens the interactive compliance report.
    .EXAMPLE
        Get-Help Show-DeviceComplianceReport -Full

        Displays help for the compliance report.
    .NOTES
        The drill-down requires DeviceManagementConfiguration.Read.All and never requests additional consent. Setting counts can overlap and do not cover every cause.
    .LINK
        https://learn.microsoft.com/graph/api/intune-deviceconfig-devicecompliancepolicysettingstatesummary-list
    #>
    if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
        return
    }

    $platforms = @(Read-IntunerPlatformSelection -ReportName 'Device Compliance')
    if ($platforms.Count -eq 0) { return }

    try {
        $devices = @(Invoke-WithSpinner -Action {
            Get-IntunerReportDevices -Platforms $platforms -Select 'deviceName,operatingSystem,complianceState'
        })
    }
    catch {
        Write-Host ('Device Compliance report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
        Wait-IntunerReport -ReturnMenu 'Device Reports'
        return
    }

    Show-IntunerHeader -View ('Reports -> Devices -> Device Compliance -> {0}' -f ($platforms -join ', '))
    if ('Windows' -in $platforms) { $script:irUiActions.Add([pscustomobject]@{ Key = 'L'; Text = 'Noncompliant setting reasons' }) }
    foreach ($platform in $platforms) {
        $platformDevices = @($devices | Where-Object { $_.operatingSystem -ieq $platform })
        $total = $platformDevices.Count
        $compliant = @($platformDevices | Where-Object { $_.complianceState -ieq 'compliant' }).Count
        $nonCompliant = @($platformDevices | Where-Object { $_.complianceState -ieq 'noncompliant' }).Count
        $other = $total - $compliant - $nonCompliant
        Write-IntunerCountHeader -ItemName ('{0} devices' -f $platform)
        Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold
        Write-IntunerReportCount -Label 'Compliant' -Count $compliant -Total $total -Color $(if ($compliant -gt 0) { 'Green' } else { 'White' })
        Write-IntunerReportCount -Label 'Non-compliant' -Count $nonCompliant -Total $total -Color $(if ($nonCompliant -gt 0) { 'Red' } else { 'White' })
        Write-IntunerReportCount -Label 'Other states' -Count $other -Total $total -Color $(if ($other -gt 0) { 'Yellow' } else { 'White' })
        Write-Host
    }

    Write-Host
    if ('Windows' -notin $platforms) { Wait-IntunerReport -ReturnMenu 'Device Reports'; return }
    while ($true) {
        $choice = ''
        Wait-IntunerReport -ReturnMenu 'Device Reports' -AdditionalActionKey 'L' -AdditionalActionText 'view noncompliant setting reasons' -NavigationChoice ([ref]$choice)
        if ($choice -ne 'L') { return }
        if (-not (Test-GraphAccess -RequiredScopes $script:policyReportScopes)) { continue }
        try {
            $result = Invoke-WithSpinner -Action { Get-IntunerWindowsComplianceSettingSummaries }
        }
        catch {
            Write-Host ('Noncompliant setting summaries could not be loaded: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red
            [void](Read-IntunerInput -Prompt 'Press ENTER to return: ' -SingleKey)
            continue
        }
        $notices = @(
            'Graph setting snapshots may differ from the device report and may not include every cause of noncompliance.'
            'Only Windows-specific settings are included; cross-platform settings are omitted. Counts can overlap.'
        )
        if ($result.UnavailableCounts -gt 0) { $notices += ('{0} Windows setting summaries had unavailable counts and were omitted.' -f $result.UnavailableCounts) }
        Show-IntunerReportList -View 'Reports -> Devices -> Device Compliance -> Windows -> Noncompliant setting reasons' -Rows $result.Rows -Property @('Setting', 'Devices', 'Platform') -Notices $notices
    }
}

function Show-OsVersionsReport {
    <#
    .SYNOPSIS
        Counts friendly OS release labels within each selected platform.
    .DESCRIPTION
        Counts friendly OS release labels within each selected platform and lets a selected version open its managed devices with last sign-in and sync timestamps. Loads Graph beta usersLoggedOn details only for devices selected in a drill-down, checks Graph access before queries, and offers reload or ENTER/ESC to return.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-OsVersionsReport }
    .EXAMPLE
        Get-Help Show-OsVersionsReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
        return
    }

    $platforms = @(Read-IntunerPlatformSelection -ReportName 'OS Versions' -AllowMultiple)
    if ($platforms.Count -eq 0) { return }

    try {
        $devices = @(Invoke-WithSpinner -Action {
            Get-IntunerReportDevices -Platforms $platforms -Select 'id,deviceName,operatingSystem,osVersion,lastSyncDateTime' -ApiVersion 'beta'
        })
    }
    catch {
        Write-Host ('OS Versions report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
        Wait-IntunerReport -ReturnMenu 'Device Reports'
        return
    }

    Show-IntunerHeader -View ('Reports -> Devices -> OS Versions -> {0}' -f ($platforms -join ', '))
    $loggedOnUsersByDeviceId = @{}
    foreach ($platform in $platforms) {
        $platformDevices = @($devices | Where-Object { $_.operatingSystem -ieq $platform })
        $total = $platformDevices.Count
        $versionRows = @($platformDevices | ForEach-Object {
            Get-OsVersionLabel -OperatingSystem $_.operatingSystem -Version $_.osVersion
        } | Group-Object | Sort-Object @{ Expression = 'Count'; Descending = $true }, @{ Expression = 'Name'; Descending = $false })
        $displayRows = [collections.generic.list[object]]::new()
        $displayRows.Add([pscustomobject]@{ Version = 'Overall devices'; Devices = $total; Percent = if ($total -gt 0) { '100.00%' } else { '0.00%' } })
        foreach ($versionRow in $versionRows) {
            $displayRows.Add([pscustomobject]@{ Version = $versionRow.Name; Devices = $versionRow.Count; Percent = if ($total -gt 0) { '{0:N2}%' -f (100.0 * $versionRow.Count / $total) } else { '0.00%' } })
        }
        Write-IntunerTable -Rows $displayRows.ToArray() -Property @('Version', 'Devices', 'Percent') -TabTitle ('{0} ({1})' -f $platform, $versionRows.Count) -ActivateEnter
    }
    while ($true) {
        $choice = Read-IntunerInput -Prompt 'Press ENTER on a version row to list devices, R to reload, C to export CSV, or ESC to return: ' -SingleKey
        $selection = [regex]::Match([string]$choice, '^\x02ROW:(\d+):([A-Za-z0-9+/]*={0,2})$')
        if ($selection.Success) {
            $tableIndex = [int]$selection.Groups[1].Value
            if ($tableIndex -ge 0 -and $tableIndex -lt $platforms.Count) {
                $version = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($selection.Groups[2].Value))
                $platform = $platforms[$tableIndex]
                $platformDevices = @($devices | Where-Object { $_.operatingSystem -ieq $platform })
                $selectedDevices = if ($version -eq 'Overall devices') {
                    $platformDevices
                }
                else {
                    @($platformDevices | Where-Object { (Get-OsVersionLabel -OperatingSystem $_.operatingSystem -Version $_.osVersion) -eq $version })
                }
                $missingLoggedOnDetails = @($selectedDevices | Where-Object { -not $loggedOnUsersByDeviceId.ContainsKey([string]$_.id) })
                $loggedOnWarnings = @()
                if ($missingLoggedOnDetails.Count -gt 0) {
                    $loggedOnDetails = Invoke-WithSpinner -Action { Get-IntunerLoggedOnUsers -Devices $missingLoggedOnDetails }
                    foreach ($deviceId in $loggedOnDetails.UsersByDeviceId.Keys) {
                        $loggedOnUsersByDeviceId[$deviceId] = @($loggedOnDetails.UsersByDeviceId[$deviceId])
                    }
                    $loggedOnWarnings = @($loggedOnDetails.Warnings)
                }
                $deviceRows = @($selectedDevices | ForEach-Object {
                    $device = $_
                    $lastSignIn = [DateTimeOffset]::MinValue
                    foreach ($loggedOnUser in @($loggedOnUsersByDeviceId[[string]$device.id])) {
                        $loggedOnAt = [DateTimeOffset]::MinValue
                        if ([DateTimeOffset]::TryParse([string]$loggedOnUser.lastLogOnDateTime, [ref]$loggedOnAt) -and $loggedOnAt -gt $lastSignIn) {
                            $lastSignIn = $loggedOnAt
                        }
                    }
                    $lastSync = [DateTimeOffset]::MinValue
                    $syncValue = if ([DateTimeOffset]::TryParse([string]$device.lastSyncDateTime, [ref]$lastSync)) { $lastSync.ToUniversalTime().ToString('o') } else { 'Unknown' }
                    [pscustomobject]@{
                        DeviceName = if ([string]::IsNullOrWhiteSpace([string]$device.deviceName)) { 'Unknown' } else { [string]$device.deviceName }
                        LastSignInDateTime = if ($lastSignIn -eq [DateTimeOffset]::MinValue) { 'Unknown' } else { $lastSignIn.ToUniversalTime().ToString('o') }
                        LastSyncDateTime = $syncValue
                    }
                })
                Show-IntunerReportList -View ('Reports -> Devices -> OS Versions -> {0} -> {1} devices' -f $platform, $version) -Rows $deviceRows -Property @('DeviceName', 'LastSignInDateTime', 'LastSyncDateTime')
                if ($loggedOnWarnings.Count -gt 0) { Write-IntunerReportWarnings -Warnings $loggedOnWarnings }
                continue
            }
        }
        if ($choice -eq 'R') { $script:reloadReport = $true; return }
        if ($choice -eq 'C') {
            Invoke-IntunerReportCsvExport -Tables $script:irReportTables.ToArray() -View $script:irUiView
            continue
        }
        if ($choice -in @('', 'ESC')) { return }
    }
}

function Show-HardwareModelsReport {
    <#
    .SYNOPSIS
        Counts normalized manufacturer/model labels within each selected platform.
    .DESCRIPTION
        Counts normalized manufacturer/model labels within each selected platform. Checks Graph access before queries, fetches current data with the shared spinner, and offers reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-HardwareModelsReport }
    .EXAMPLE
        Get-Help Show-HardwareModelsReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
        return
    }

    $platforms = @(Read-IntunerPlatformSelection -ReportName 'Hardware Models')
    if ($platforms.Count -eq 0) { return }

    try {
        $devices = @(Invoke-WithSpinner -Action {
            Get-IntunerReportDevices -Platforms $platforms -Select 'operatingSystem,manufacturer,model'
        })
    }
    catch {
        Write-Host ('Hardware Models report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
        Wait-IntunerReport -ReturnMenu 'Device Reports'
        return
    }

    Show-IntunerHeader -View ('Reports -> Devices -> Hardware Models -> {0}' -f ($platforms -join ', '))
    foreach ($platform in $platforms) {
        $platformDevices = @($devices | Where-Object { $_.operatingSystem -ieq $platform })
        $total = $platformDevices.Count
        $modelRows = @($platformDevices | ForEach-Object {
            $vendor = if ([string]::IsNullOrWhiteSpace([string]$_.manufacturer)) { 'Unknown vendor' } else { ([string]$_.manufacturer).Trim() }
            $model = if ([string]::IsNullOrWhiteSpace([string]$_.model)) { 'Unknown model' } else { ([string]$_.model).Trim() }
            [pscustomobject]@{ Vendor = $vendor; Model = $model }
        } | Group-Object -Property Vendor, Model | Sort-Object @{ Expression = 'Count'; Descending = $true }, @{ Expression = 'Name'; Descending = $false })
        $modelDisplayRows = @($modelRows | ForEach-Object {
            [pscustomobject]@{ Vendor = $_.Group[0].Vendor; Model = $_.Group[0].Model; Devices = $_.Count; Percent = if ($total -gt 0) { '{0:N2}%' -f (100.0 * $_.Count / $total) } else { '0.00%' } }
        })
        Write-IntunerTable -Rows $modelDisplayRows -Property @('Vendor', 'Model', 'Devices', 'Percent') -TabTitle ('{0} ({1})' -f $platform, $total)
        Write-Host
    }

    Write-Host
    Wait-IntunerReport -ReturnMenu 'Device Reports'
}

function Show-DeviceSyncAgeReport {
    <#
    .SYNOPSIS
        Reports sync-age buckets or devices older than a custom threshold.
    .DESCRIPTION
        Reports default sync-age buckets using completed days or a custom day threshold. Selecting a count row opens the devices in that group. Missing or invalid timestamps are counted separately in both views, and selections are retained on reload.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-DeviceSyncAgeReport }
    .EXAMPLE
        Get-Help Show-DeviceSyncAgeReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
        return
    }

    $platforms = @(Read-IntunerPlatformSelection -ReportName 'Device Sync Age')
    if ($platforms.Count -eq 0) { return }

    $modeKey = 'deviceSyncAgeMode'
    $thresholdKey = 'deviceSyncAgeThreshold'
    $mode = if ($null -ne $script:reportSelections) { $script:reportSelections[$modeKey] }
    if (-not $mode) {
        Show-IntunerHeader -View ('Reports -> Devices -> Device Sync Age -> {0} -> View selection' -f ($platforms -join ', '))
        Write-IntunerMenuOption -Key '1' -Text 'Default view'
        Write-IntunerMenuOption -Key '2' -Text 'Custom threshold in days'
        do {
            $mode = Read-IntunerInput -Prompt 'Select a view: ' -SingleKey
            if ($mode -in @('', 'ESC')) { return }
            if ($mode -notin @('1', '2')) { Write-Host 'Choose 1 or 2.' -ForegroundColor Yellow }
        } until ($mode -in @('1', '2'))
        if ($null -ne $script:reportSelections) { $script:reportSelections[$modeKey] = $mode }
    }
    $threshold = 0
    if ($mode -eq '2') {
        $thresholdInput = if ($null -ne $script:reportSelections) { $script:reportSelections[$thresholdKey] }
        while (-not [int]::TryParse([string]$thresholdInput, [ref]$threshold) -or $threshold -lt 1) {
            $thresholdInput = Read-IntunerInput -Prompt 'Enter sync-age threshold in days (positive whole number): '
            if ([string]::IsNullOrWhiteSpace($thresholdInput) -or $thresholdInput -eq 'ESC') { return }
            if (-not [int]::TryParse([string]$thresholdInput, [ref]$threshold) -or $threshold -lt 1) {
                Write-Host 'Enter a positive whole number of days.' -ForegroundColor Yellow
            }
        }
        if ($null -ne $script:reportSelections) { $script:reportSelections[$thresholdKey] = $threshold }
    }

    try {
        $devices = @(Invoke-WithSpinner -Action {
            $select = 'id,deviceName,serialNumber,operatingSystem,lastSyncDateTime'
            Get-IntunerReportDevices -Platforms $platforms -Select $select
        })
    }
    catch {
        Write-Host ('Device Sync Age report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
        Wait-IntunerReport -ReturnMenu 'Device Reports'
        return
    }

    $now = [DateTimeOffset](Get-Date).ToUniversalTime()
    Show-IntunerHeader -View ('Reports -> Devices -> Device Sync Age -> {0}' -f ($platforms -join ', '))
    $drilldownPlatforms = [System.Collections.Generic.List[object]]::new()
    $toDeviceRow = {
        param($device, [string]$syncDateTime)
        [pscustomobject]@{
            DeviceName = if ([string]::IsNullOrWhiteSpace([string]$device.deviceName)) { 'Unknown' } else { [string]$device.deviceName }
            SerialNumber = [string]$device.serialNumber
            OperatingSystem = [string]$device.operatingSystem
            LastSyncDateTime = $syncDateTime
            Id = [string]$device.id
        }
    }
    foreach ($platform in $platforms) {
        $platformDevices = @($devices | Where-Object { $_.operatingSystem -ieq $platform })
        $total = $platformDevices.Count
        if ($platforms.Count -gt 1) { Write-IntunerBold -Text $platform -ForegroundColor Cyan }
        if ($mode -eq '2') {
            $matchingDevices = [System.Collections.Generic.List[object]]::new()
            $unknownDevices = [System.Collections.Generic.List[object]]::new()
            $unknownCount = 0
            foreach ($device in $platformDevices) {
                $lastSync = [DateTimeOffset]::MinValue
                if (-not [DateTimeOffset]::TryParse([string]$device.lastSyncDateTime, [ref]$lastSync)) {
                    $unknownCount++
                    $unknownDevices.Add((& $toDeviceRow $device 'Unknown'))
                    continue
                }
                if (($now - $lastSync.ToUniversalTime()).TotalDays -gt $threshold) {
                    $matchingDevices.Add((& $toDeviceRow $device $lastSync.ToUniversalTime().ToString('o')))
                }
            }
            Write-IntunerCountHeader -ItemName ('{0} devices' -f $platform) -ShortPercent
            Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold -ActivateEnter
            Write-IntunerReportCount -Label ('Not synced for more than {0} days' -f $threshold) -Count $matchingDevices.Count -Total $total -Color $(if ($matchingDevices.Count -gt 0) { 'Yellow' } else { 'White' }) -ActivateEnter
            Write-IntunerReportCount -Label 'Unknown last sync' -Count $unknownCount -Total $total -Color $(if ($unknownCount -gt 0) { 'Yellow' } else { 'White' }) -ActivateEnter
            if ($matchingDevices.Count -gt 0 -and $null -ne $script:irReportTables) {
                $script:irReportTables.Add([pscustomobject]@{ Rows = $matchingDevices.ToArray(); Property = @('DeviceName', 'SerialNumber', 'OperatingSystem', 'LastSyncDateTime', 'Id') })
            }
            $allDevices = @($platformDevices | ForEach-Object {
                $device = $_
                $lastSync = [DateTimeOffset]::MinValue
                $syncDateTime = if ([DateTimeOffset]::TryParse([string]$device.lastSyncDateTime, [ref]$lastSync)) { $lastSync.ToUniversalTime().ToString('o') } else { 'Unknown' }
                & $toDeviceRow $device $syncDateTime
            })
            $drilldownPlatforms.Add([pscustomobject]@{
                Platform = $platform; AllDevices = $allDevices; MatchingDevices = $matchingDevices.ToArray(); UnknownDevices = $unknownDevices.ToArray()
            })
            Write-Host
            continue
        }
        $buckets = @(
            @{ Label = '0-14 days'; Limit = 15; Color = 'Green'; Count = 0; Devices = [System.Collections.Generic.List[object]]::new() }
            @{ Label = '15-30 days'; Limit = 31; Color = 'Green'; Count = 0; Devices = [System.Collections.Generic.List[object]]::new() }
            @{ Label = '31-60 days'; Limit = 61; Color = 'Yellow'; Count = 0; Devices = [System.Collections.Generic.List[object]]::new() }
            @{ Label = '61-90 days'; Limit = 91; Color = 'DarkYellow'; Count = 0; Devices = [System.Collections.Generic.List[object]]::new() }
            @{ Label = '91-180 days'; Limit = 181; Color = 'DarkYellow'; Count = 0; Devices = [System.Collections.Generic.List[object]]::new() }
            @{ Label = '181+ days'; Limit = [double]::PositiveInfinity; Color = 'Red'; Count = 0; Devices = [System.Collections.Generic.List[object]]::new() }
        )
        $unknownCount = 0
        $unknownDevices = [System.Collections.Generic.List[object]]::new()

        foreach ($device in $platformDevices) {
            $lastSync = [DateTimeOffset]::MinValue
            if (-not [DateTimeOffset]::TryParse([string]$device.lastSyncDateTime, [ref]$lastSync)) {
                $unknownCount++
                $unknownDevices.Add((& $toDeviceRow $device 'Unknown'))
                continue
            }

            $ageInDays = ($now - $lastSync.ToUniversalTime()).TotalDays
            $deviceRow = & $toDeviceRow $device $lastSync.ToUniversalTime().ToString('o')
            foreach ($bucket in $buckets) {
                if ($ageInDays -lt $bucket.Limit) {
                    $bucket.Count++
                    $bucket.Devices.Add($deviceRow)
                    break
                }
            }
        }

        Write-IntunerCountHeader -ItemName ('{0} devices' -f $platform) -ShortPercent
        Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold -ActivateEnter
        foreach ($bucket in $buckets) {
            Write-IntunerReportCount -Label $bucket.Label -Count $bucket.Count -Total $total -Color $(if ($bucket.Count -gt 0) { $bucket.Color } else { 'White' }) -ActivateEnter
        }
        Write-IntunerReportCount -Label 'Unknown last sync' -Count $unknownCount -Total $total -Color $(if ($unknownCount -gt 0) { 'Red' } else { 'White' }) -ActivateEnter
        $allDevices = @($platformDevices | ForEach-Object {
            $device = $_
            $lastSync = [DateTimeOffset]::MinValue
            $syncDateTime = if ([DateTimeOffset]::TryParse([string]$device.lastSyncDateTime, [ref]$lastSync)) { $lastSync.ToUniversalTime().ToString('o') } else { 'Unknown' }
            & $toDeviceRow $device $syncDateTime
        })
        $drilldownPlatforms.Add([pscustomobject]@{
            Platform = $platform; AllDevices = $allDevices
            Buckets = @($buckets | ForEach-Object { [pscustomobject]@{ Label = $_.Label; Devices = $_.Devices.ToArray() } })
            UnknownDevices = $unknownDevices.ToArray()
        })
        Write-Host
    }

    while ($true) {
        $choice = Read-IntunerInput -Prompt 'Press ENTER on a sync-age row to list devices, R to reload, C to export CSV, or ESC to return: ' -SingleKey
        $selection = [regex]::Match([string]$choice, '^\x02ROW:(\d+):([A-Za-z0-9+/]*={0,2})$')
        if ($selection.Success) {
            $tableIndex = [int]$selection.Groups[1].Value
            if ($tableIndex -ge 0 -and $tableIndex -lt $drilldownPlatforms.Count) {
                $label = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($selection.Groups[2].Value))
                $reportPlatform = $drilldownPlatforms[$tableIndex]
                $selectedDevices = @()
                if ($label -eq 'Overall devices') { $selectedDevices = @($reportPlatform.AllDevices) }
                elseif ($label -eq 'Unknown last sync') { $selectedDevices = @($reportPlatform.UnknownDevices) }
                elseif ($mode -eq '2' -and $label -eq ('Not synced for more than {0} days' -f $threshold)) { $selectedDevices = @($reportPlatform.MatchingDevices) }
                elseif ($mode -ne '2') {
                    $bucket = @($reportPlatform.Buckets | Where-Object Label -eq $label | Select-Object -First 1)
                    if ($bucket.Count) { $selectedDevices = @($bucket[0].Devices) }
                }
                Show-IntunerReportList -View ('Reports -> Devices -> Device Sync Age -> {0} -> {1}' -f $reportPlatform.Platform, $label) -Rows $selectedDevices -Property @('DeviceName', 'OperatingSystem', 'SerialNumber', 'LastSyncDateTime')
                continue
            }
        }
        if ($choice -eq 'R') { $script:reloadReport = $true; return }
        if ($choice -eq 'C') {
            $irExportTables = @($script:irReportTables.ToArray())
            if ($script:irReportCountRows.Count -gt 0) {
                $irExportTables += [pscustomobject]@{ Rows = @($script:irReportCountRows.ToArray()); Property = @('Label', 'Count', 'Total', 'Percent') }
            }
            Invoke-IntunerReportCsvExport -Tables $irExportTables -View $script:irUiView
            continue
        }
        if ($choice -in @('', 'ESC')) { return }
    }
}

function Show-DeviceLifecycleReport {
    <#
    .SYNOPSIS
        Uses enrolledDateTime as a proxy for device lifecycle age, not hardware manufacture age.
    .DESCRIPTION
        Uses enrolledDateTime as a proxy for device lifecycle age, not hardware manufacture age. Checks Graph access before queries, fetches current data with the shared spinner, and offers reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-DeviceLifecycleReport }
    .EXAMPLE
        Get-Help Show-DeviceLifecycleReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
        return
    }

    $platforms = @(Read-IntunerPlatformSelection -ReportName 'Enrollment-Age')
    if ($platforms.Count -eq 0) { return }

    try {
        $devices = @(Invoke-WithSpinner -Action {
            Get-IntunerReportDevices -Platforms $platforms -Select 'operatingSystem,enrolledDateTime'
        })
    }
    catch {
        Write-Host ('Enrollment-Age report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
        Wait-IntunerReport -ReturnMenu 'Device Reports'
        return
    }

    $now = [DateTimeOffset]::UtcNow
    $oneYearAgo = $now.AddYears(-1)
    $twoYearsAgo = $now.AddYears(-2)
    $threeYearsAgo = $now.AddYears(-3)
    $fourYearsAgo = $now.AddYears(-4)
    Show-IntunerHeader -View ('Reports -> Devices -> Enrollment-Age -> {0}' -f ($platforms -join ', '))
    foreach ($platform in $platforms) {
        $platformDevices = @($devices | Where-Object { $_.operatingSystem -ieq $platform })
        $total = $platformDevices.Count
        $underOneYear = 0
        $oneToTwoYears = 0
        $twoToThreeYears = 0
        $threeToFourYears = 0
        $overFourYears = 0
        $unknownAge = 0

        foreach ($device in $platformDevices) {
            $enrolledDate = [DateTimeOffset]::MinValue
            if (-not [DateTimeOffset]::TryParse([string]$device.enrolledDateTime, [ref]$enrolledDate)) {
                $unknownAge++
                continue
            }

            $enrolledDate = $enrolledDate.ToUniversalTime()
            if ($enrolledDate -gt $oneYearAgo) {
                $underOneYear++
            }
            elseif ($enrolledDate -gt $twoYearsAgo) {
                $oneToTwoYears++
            }
            elseif ($enrolledDate -gt $threeYearsAgo) {
                $twoToThreeYears++
            }
            elseif ($enrolledDate -gt $fourYearsAgo) {
                $threeToFourYears++
            }
            else {
                $overFourYears++
            }
        }

        Write-IntunerCountHeader -ItemName ('{0} devices' -f $platform)
        Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold
        $ageBuckets = @(
            @{ Label = 'Below 1 year'; Count = $underOneYear },
            @{ Label = '1-2 years'; Count = $oneToTwoYears },
            @{ Label = '2-3 years'; Count = $twoToThreeYears },
            @{ Label = '3-4 years'; Count = $threeToFourYears },
            @{ Label = 'Older than 4 years'; Count = $overFourYears },
            @{ Label = 'Unknown enrollment date'; Count = $unknownAge }
        )
        foreach ($bucket in $ageBuckets) {
            Write-IntunerReportCount -Label $bucket.Label -Count $bucket.Count -Total $total
        }
        Write-Host
    }

    Write-Host
    Wait-IntunerReport -ReturnMenu 'Device Reports'
}

function Get-IntunerReportSyncSortTime {
    <#
    .SYNOPSIS
        Converts a device sync timestamp to a sortable instant.
    .DESCRIPTION
        Missing or invalid timestamps sort after valid timestamps in descending order.
    .PARAMETER value
        Managed-device lastSyncDateTime value.
    .EXAMPLE
        Get-IntunerReportSyncSortTime -Value '2026-01-01T00:00:00Z'
    .EXAMPLE
        Get-IntunerReportSyncSortTime -Value $null
    .NOTES
        Intune sync is not the same as a device sign-in.
    .LINK
        https://learn.microsoft.com/graph/api/resources/intune-devices-manageddevice
    #>
    param([AllowNull()][object]$value)
    $timestamp = [DateTimeOffset]::MinValue
    if ([DateTimeOffset]::TryParse([string]$value, [ref]$timestamp)) { return $timestamp }
    return [DateTimeOffset]::MinValue
}

function Show-DuplicatedDevicesReport {
    <#
    .SYNOPSIS
        Lists managed devices sharing a serial number.
    .DESCRIPTION
        Groups repeated nonempty serial numbers and sorts each group by most recent Intune sync. Checks Graph access and offers reload or return.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-DuplicatedDevicesReport }
    .EXAMPLE
        Get-Help Show-DuplicatedDevicesReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
        return
    }

    $platforms = @(Read-IntunerPlatformSelection -ReportName 'Duplicated devices')
    if ($platforms.Count -eq 0) { return }

    try {
        $devices = @(Invoke-WithSpinner -Action {
            Get-IntunerReportDevices -Platforms $platforms -Select 'id,deviceName,operatingSystem,serialNumber,lastSyncDateTime'
        })
    }
    catch {
        Write-Host ('Duplicated Devices report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
        Wait-IntunerReport -ReturnMenu 'Device Reports'
        return
    }

    Show-IntunerHeader -View ('Reports -> Devices -> Duplicated devices -> {0}' -f ($platforms -join ', '))
    $groups = @($devices | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.serialNumber) } |
        Group-Object -Property { ([string]$_.serialNumber).Trim() } | Where-Object { $_.Count -gt 1 } | Sort-Object Name)
    $rows = @(foreach ($group in $groups) {
        foreach ($device in @($group.Group | Sort-Object @{ Expression = { Get-IntunerReportSyncSortTime -Value $_.lastSyncDateTime }; Descending = $true }, @{ Expression = { [string]$_.deviceName } })) {
            [pscustomobject]@{ Serial = $group.Name; Hostname = $device.deviceName; Platform = $device.operatingSystem; 'Last sync' = $device.lastSyncDateTime; Id = $device.id }
        }
    })
    Write-IntunerTable -Rows $rows -Property @('Serial', 'Hostname', 'Platform', 'Last sync', 'Id') -TabTitle 'Duplicated devices'
    Wait-IntunerReport -ReturnMenu 'Device Reports'
}

function Show-WindowsBatteryReport {
    <#
    .SYNOPSIS
        Compares Windows Endpoint Analytics battery-health scores with a user threshold.
    .DESCRIPTION
        Compares Windows Endpoint Analytics battery-health scores with a user threshold. Checks Graph access before queries, fetches current data with the shared spinner, and offers reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-WindowsBatteryReport }
    .EXAMPLE
        Get-Help Show-WindowsBatteryReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    Show-IntunerHeader -View 'Reports -> Devices -> Battery -> Windows'
    if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
        return
    }

        $thresholdInput = Read-IntunerInput -Prompt 'Enter battery-health threshold (1-100): ' -CacheKey 'battery.threshold'
    if ([string]::IsNullOrWhiteSpace($thresholdInput) -or $thresholdInput -eq 'ESC') {
        return
    }
    $threshold = 0
    if (-not [int]::TryParse($thresholdInput, [ref]$threshold) -or $threshold -lt 1 -or $threshold -gt 100) {
        Write-Host 'Enter a whole-number threshold from 1 to 100.' -ForegroundColor Yellow
        return
    }

    try {
        $reportData = Invoke-WithSpinner -Action {
            $devices = @(Get-IntunerReportDevices -Platforms @('Windows') -Select 'deviceName,operatingSystem')
            $scores = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/beta/deviceManagement/userExperienceAnalyticsDeviceScores?$select=deviceName,batteryHealthScore')
            [pscustomobject]@{ Devices = $devices; Scores = $scores }
        }
    }
    catch {
        Write-Host ('Windows Battery report failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red
        Wait-IntunerReport -ReturnMenu 'Device Reports'
        return
    }
    if (-not (Test-IntunerGraphFields -Records $reportData.Scores -Fields @('deviceName', 'batteryHealthScore'))) {
        Write-Host 'Battery data unavailable: the analytics response omitted required fields.' -ForegroundColor Yellow
        Wait-IntunerReport -ReturnMenu 'Device Reports'
        return
    }

    $windowsDevices = @($reportData.Devices | Where-Object { $_.operatingSystem -ieq 'Windows' })
    $total = $windowsDevices.Count
    $aboveThreshold = 0
    $belowThreshold = 0
    $atThreshold = 0
    $unavailable = 0
    $unavailableReasons = [ordered]@{ 'No analytics record' = 0; 'Ambiguous name match' = 0; 'Score not reported' = 0 }
    # Index once rather than scanning every analytics record for each Windows device.
    $scoresByName = @{}
    foreach ($record in $reportData.Scores) {
        if ([string]::IsNullOrWhiteSpace([string]$record.deviceName)) { continue }
        $nameKey = [string]$record.deviceName
        if (-not $scoresByName.ContainsKey($nameKey)) { $scoresByName[$nameKey] = [System.Collections.Generic.List[object]]::new() }
        $scoresByName[$nameKey].Add($record)
    }
    foreach ($device in $windowsDevices) {
        $matchingScores = @()
        if (-not [string]::IsNullOrWhiteSpace([string]$device.deviceName) -and $scoresByName.ContainsKey([string]$device.deviceName)) {
            $matchingScores = @($scoresByName[[string]$device.deviceName].ToArray())
        }
        $reason = if ($matchingScores.Count -eq 0) { 'No analytics record' }
        elseif ($matchingScores.Count -gt 1) { 'Ambiguous name match' }
        elseif ((Format-EndpointAnalyticsScore -Score $matchingScores[0].batteryHealthScore) -eq 'Unavailable') { 'Score not reported' }
        else { $null }
        if ($null -ne $reason) {
            $unavailable++
            $unavailableReasons[$reason]++
            continue
        }

        $score = [double]$matchingScores[0].batteryHealthScore
        if ($score -gt $threshold) {
            $aboveThreshold++
        }
        elseif ($score -lt $threshold) {
            $belowThreshold++
        }
        else {
            $atThreshold++
        }
    }

    Show-IntunerHeader -View 'Reports -> Devices -> Battery -> Windows'
    Write-IntunerCountHeader -ItemName 'Windows devices'
    Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold
    Write-IntunerReportCount -Label ('Above {0}' -f $threshold) -Count $aboveThreshold -Total $total -Color Green
    Write-IntunerReportCount -Label ('Below {0}' -f $threshold) -Count $belowThreshold -Total $total -Color Red
    Write-IntunerReportCount -Label ('At {0}' -f $threshold) -Count $atThreshold -Total $total -Color Yellow
    Write-IntunerReportCount -Label 'Score unavailable' -Count $unavailable -Total $total
    foreach ($reason in $unavailableReasons.Keys) {
        $reasonCount = $unavailableReasons[$reason]
        Write-IntunerReportCount -Label ('  {0}' -f $reason) -Count $reasonCount -Total $total -Color Yellow
    }
    Write-Host 'Unavailable reasons are a breakdown of Score unavailable, not additional devices.' -ForegroundColor White
    Write-Host 'Missing or negative scores can reflect absent battery telemetry or unsupported devices, not poor battery health.' -ForegroundColor Yellow
    Write-Host
    Wait-IntunerReport -ReturnMenu 'Device Reports'
}

function Show-WindowsPrimaryUserReport {
    <#
    .SYNOPSIS
        Lists Windows devices without a populated primary-user identity.
    .DESCRIPTION
        Sorts Windows devices without a primary user by most recent Intune sync. Shows compliance status and lets the user filter loaded rows before exporting or returning.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-WindowsPrimaryUserReport }
    .EXAMPLE
        Get-Help Show-WindowsPrimaryUserReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    Show-IntunerHeader -View 'Reports -> Devices -> No primary user -> Windows'
    if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
        return
    }

    try {
        $devices = @(Invoke-WithSpinner -Action {
            Get-IntunerReportDevices -Platforms @('Windows') -Select 'id,deviceName,operatingSystem,userId,userPrincipalName,userDisplayName,lastSyncDateTime,complianceState'
        })
    }
    catch {
        Write-Host ('Primary User report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
        Wait-IntunerReport -ReturnMenu 'Device Reports'
        return
    }

    Show-IntunerHeader -View 'Reports -> Devices -> No primary user -> Windows'
    $irDeviceRowsWithoutUser = @($devices | Where-Object {
        $_.operatingSystem -ieq 'Windows' -and
        [string]::IsNullOrWhiteSpace([string]$_.userId) -and
        [string]::IsNullOrWhiteSpace([string]$_.userPrincipalName) -and
        [string]::IsNullOrWhiteSpace([string]$_.userDisplayName)
    } | Sort-Object @{ Expression = { Get-IntunerReportSyncSortTime -Value $_.lastSyncDateTime }; Descending = $true }, @{ Expression = { [string]$_.deviceName } } |
        ForEach-Object { [pscustomobject]@{ Hostname = $_.deviceName; 'Last sync' = $_.lastSyncDateTime; COMPLIANCE = if ($_.complianceState) { $_.complianceState } else { 'unknown' }; Id = $_.id } })
    $properties = @('Hostname', 'Last sync', 'COMPLIANCE', 'Id')
    if ($null -eq $script:irReportTables) { $script:irReportTables = [System.Collections.Generic.List[object]]::new() }
    $filterText = ''
    $editFilter = $true
    while ($true) {
        if ($editFilter) {
            Show-IntunerHeader -View 'Reports -> Devices -> No primary user -> Windows'
            Write-IntunerTable -Rows $irDeviceRowsWithoutUser -Property $properties -ColorCompliance -TabTitle 'Devices'
            $enteredFilter = Read-IntunerInput -Prompt 'Filter loaded devices (type to filter; ENTER to confirm): ' -LiveFilter -InitialInputText $filterText
            if ($enteredFilter -ne 'ESC') { $filterText = $enteredFilter }
        }
        $visibleRows = @()
        if ([string]::IsNullOrWhiteSpace($filterText)) {
            $visibleRows = $irDeviceRowsWithoutUser
        }
        else {
            $visibleRows = @($irDeviceRowsWithoutUser | Where-Object {
                $row = $_
                @($properties | Where-Object { ([string]$row.$_).IndexOf($filterText, [StringComparison]::OrdinalIgnoreCase) -ge 0 }).Count -gt 0
            })
        }
        Show-IntunerHeader -View 'Reports -> Devices -> No primary user -> Windows'
        Write-IntunerTable -Rows $visibleRows -Property $properties -ColorCompliance -TabTitle 'Devices'
        $script:irReportTables.Clear()
        $script:irReportTables.Add([pscustomobject]@{
            Rows = @($irDeviceRowsWithoutUser | Select-Object -Property $properties)
            Property = $properties
        })
        $navigationChoice = ''
        Wait-IntunerReport -ReturnMenu 'Device Reports' -AdditionalActionKey '1' -AdditionalActionText 'filter devices' -NavigationChoice ([ref]$navigationChoice)
        if ($navigationChoice -ne '1') { return }
        $editFilter = $true
    }
}

function Show-PrimaryUserNotEqualLastLoggedInReport {
    <#
    .SYNOPSIS
        Lists devices whose primary user differs from their most recently logged-on user.
    .DESCRIPTION
        Compares each managed device's primary-user ID with the user ID from its latest
        timestamped logged-on-user record. Devices without both identities are excluded.
        Resolves user IDs to user principal names in batches, reporting unresolved users.
        Checks Graph access and offers reload, CSV export, or return to Device Reports.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-PrimaryUserNotEqualLastLoggedInReport }

        Displays all-platform devices with a confirmed primary-user/sign-in mismatch.
    .EXAMPLE
        Get-Help Show-PrimaryUserNotEqualLastLoggedInReport -Full

        Displays the full help for this report.
    .NOTES
        Uses the Intune managed-device beta endpoint and the Graph v1.0 user endpoint.
        Requires DeviceManagementManagedDevices.Read.All and User.Read.All.
    .LINK
        https://learn.microsoft.com/graph/api/resources/intune-devices-manageddevice?view=graph-rest-beta
    #>
    Show-IntunerHeader -View 'Reports -> Devices -> Primary user mismatch'
    if (-not (Test-GraphAccess -RequiredScopes @($script:deviceReportScopes + $script:userLookupScopes))) {
        return
    }

    try {
        $devices = @(Invoke-WithSpinner -Action {
            Get-IntunerReportDevices -Platforms @() -Select 'id,deviceName,operatingSystem,userId,userPrincipalName,userDisplayName,usersLoggedOn' -ApiVersion 'beta'
        })
    }
    catch {
        Write-Host ('Primary-user mismatch report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
        Wait-IntunerReport -ReturnMenu 'Device Reports'
        return
    }
    if (-not (Test-IntunerGraphFields -Records $devices -Fields @('userId', 'usersLoggedOn'))) {
        Write-Host 'Primary-user mismatch data unavailable: the device response omitted required fields.' -ForegroundColor Yellow
        Wait-IntunerReport -ReturnMenu 'Device Reports'
        return
    }
    foreach ($device in $devices) {
        if ($null -ne $device.usersLoggedOn -and -not (Test-IntunerGraphFields -Records @($device.usersLoggedOn) -Fields @('userId', 'lastLogOnDateTime'))) {
            Write-Host 'Primary-user mismatch data unavailable: logged-on user records omitted required fields.' -ForegroundColor Yellow
            Wait-IntunerReport -ReturnMenu 'Device Reports'
            return
        }
    }

    $irMismatchRows = [System.Collections.Generic.List[object]]::new()
    $userIds = @{}
    foreach ($device in $devices) {
        $primaryUserId = [string]$device.userId
        if ([string]::IsNullOrWhiteSpace($primaryUserId)) { continue }

        $latestLoggedOnUser = $null
        $latestLogOnDateTime = [datetimeoffset]::MinValue
        foreach ($loggedOnUser in @($device.usersLoggedOn)) {
            $loggedOnUserId = [string]$loggedOnUser.userId
            if ([string]::IsNullOrWhiteSpace($loggedOnUserId)) { continue }

            $logOnDateTime = [datetimeoffset]::MinValue
            if (-not [datetimeoffset]::TryParse([string]$loggedOnUser.lastLogOnDateTime, [ref]$logOnDateTime)) { continue }
            if ($null -eq $latestLoggedOnUser -or $logOnDateTime -gt $latestLogOnDateTime) {
                $latestLoggedOnUser = $loggedOnUser
                $latestLogOnDateTime = $logOnDateTime
            }
        }

        if ($null -eq $latestLoggedOnUser -or $primaryUserId -ieq [string]$latestLoggedOnUser.userId) { continue }

        $lastUserId = [string]$latestLoggedOnUser.userId
        $userIds[$lastUserId] = $true
        if ([string]::IsNullOrWhiteSpace([string]$device.userPrincipalName)) { $userIds[$primaryUserId] = $true }

        $irMismatchRows.Add([pscustomobject]@{
            Hostname = [string]$device.deviceName
            Platform = [string]$device.operatingSystem
            'Primary user' = [string]$device.userPrincipalName
            'Last logged in user' = ''
            'Last logon' = [string]$latestLoggedOnUser.lastLogOnDateTime
            PrimaryUserId = $primaryUserId
            PrimaryUserDisplayName = [string]$device.userDisplayName
            LastUserId = $lastUserId
        })
    }
    $userNames = @{}
    $userErrors = [System.Collections.Generic.List[string]]::new()
    $requests = [System.Collections.Generic.List[object]]::new()
    foreach ($userId in $userIds.Keys) {
        $parsedId = [guid]::Empty
        if (-not [guid]::TryParse($userId, [ref]$parsedId) -or $parsedId -eq [guid]::Empty) {
            $userErrors.Add('Invalid user ID')
            continue
        }
        $requests.Add(@{ UserId = $userId; Single = $true; Url = ('/users/{0}?$select=id,userPrincipalName,displayName' -f $parsedId) })
    }
    if ($requests.Count -gt 0) {
        try {
            $users = @(Invoke-WithSpinner -Action { Get-IntunerBatchCollections -Collections $requests.ToArray() -ApiVersion 'v1.0' })
        }
        catch {
            Write-Host ('Primary-user mismatch user lookup failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
            Wait-IntunerReport -ReturnMenu 'Device Reports'
            return
        }
        foreach ($result in $users) {
            if ($result.Errors.Count -gt 0) {
                $userErrors.Add(($result.Errors -join '; '))
                continue
            }
            $user = @($result.Items | Select-Object -First 1)
            $name = if ($user.Count -and -not [string]::IsNullOrWhiteSpace([string]$user[0].userPrincipalName)) {
                [string]$user[0].userPrincipalName
            }
            elseif ($user.Count -and -not [string]::IsNullOrWhiteSpace([string]$user[0].displayName)) {
                [string]$user[0].displayName
            }
            else { '' }
            if ($name) { $userNames[[string]$result.Request.UserId] = $name }
            else { $userErrors.Add('User has no principal or display name') }
        }
    }
    foreach ($row in $irMismatchRows) {
        if ([string]::IsNullOrWhiteSpace($row.'Primary user')) {
            $row.'Primary user' = if ($userNames.ContainsKey($row.PrimaryUserId)) { $userNames[$row.PrimaryUserId] }
                elseif (-not [string]::IsNullOrWhiteSpace($row.PrimaryUserDisplayName)) { $row.PrimaryUserDisplayName } else { 'Unavailable' }
        }
        $row.'Last logged in user' = if ($userNames.ContainsKey($row.LastUserId)) { $userNames[$row.LastUserId] } else { 'Unavailable' }
    }
    $irMismatchRows = @($irMismatchRows | Sort-Object Hostname)
    Write-IntunerTable -Rows $irMismatchRows -Property @('Hostname', 'Platform', 'Primary user', 'Last logged in user', 'Last logon') -TabTitle 'Devices'
    if ($userErrors.Count -gt 0) {
        $summary = @($userErrors | Group-Object | ForEach-Object { '{0} ({1})' -f $_.Name, $_.Count }) -join '; '
        Write-Host ('Could not resolve {0} user(s): {1}' -f $userErrors.Count, $summary) -ForegroundColor Yellow
    }
    Write-Host 'Devices without a primary-user ID or timestamped sign-in are excluded.' -ForegroundColor White
    Wait-IntunerReport -ReturnMenu 'Device Reports'
}
