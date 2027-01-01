#requires -Version 7.6

# Device lookup and managed-device actions.

if ($null -eq $script:irLookupInventoryCache) { $script:irLookupInventoryCache = @{} }
if ($null -eq $script:irLookupSummaryCache) { $script:irLookupSummaryCache = @{} }
$script:irDeviceLookupSelect = 'id,deviceName,azureADDeviceId,userId,complianceState,model,manufacturer,operatingSystem,osVersion,userDisplayName,userPrincipalName,serialNumber,lastSyncDateTime,physicalMemoryInBytes,totalStorageSpaceInBytes,freeStorageSpaceInBytes'

function Get-IntunerLookupInventory {
    <#
    .SYNOPSIS
        Loads a paginated lookup inventory, reusing a short-lived session snapshot.
    .DESCRIPTION
        Caches complete user/device inventories for two minutes and refreshes when requested properties are not present in the cached snapshot.
    .PARAMETER collection
        Lookup inventory: users or Intune-managed devices.
    .PARAMETER select
        Comma-separated Graph fields required by the caller.
    .EXAMPLE
        Get-IntunerLookupInventory -Collection devices -Select 'id,deviceName'
    .EXAMPLE
        Get-Help Get-IntunerLookupInventory -Full
    .NOTES
        Callers validate permissions before inventory access; no incomplete pages are cached.
    .LINK
        https://learn.microsoft.com/graph/api/user-list
    #>
    param([Parameter(Mandatory)][ValidateSet('users', 'devices')][string]$collection, [Parameter(Mandatory)][string]$select)
    $requestedFields = @($select -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $identity = [string]$script:irGraphCacheIdentity
    $cached = Invoke-IntunerCache -Action Get -Cache $script:irLookupInventoryCache -Key $collection -Identity $identity
    if ($null -ne $cached -and @($requestedFields | Where-Object { $_ -notin $cached.Fields }).Count -eq 0) {
        Register-IntunerCachedData -LoadedAtUtc $cached.LoadedAtUtc
        return $cached.Items
    }
    $path = if ($collection -eq 'users') { 'users' } else { 'deviceManagement/managedDevices' }
    $startedAtUtc = [datetime]::UtcNow
    $items = @(Get-GraphCollection -Uri ('https://graph.microsoft.com/v1.0/{0}?$select={1}' -f $path, $select))
    [void](Invoke-IntunerCache -Action Set -Cache $script:irLookupInventoryCache -Key $collection -Identity $identity -Entry @{ LoadedAtUtc = $startedAtUtc; Fields = $requestedFields; Items = $items })
    return $items
}

function Write-IntunerDeviceProperty {
        <#
        .SYNOPSIS
            Writes a device property with white labels and yellow unavailable values.
        .DESCRIPTION
            Keeps property names white and highlights unavailable or unreported values in yellow.
        .PARAMETER property
            Device property label.
        .PARAMETER value
            Device property value to display.
        .EXAMPLE
            Write-IntunerDeviceProperty -Property 'Serial number' -Value $device.serialNumber
        .EXAMPLE
            Get-Help Write-IntunerDeviceProperty -Full
        .NOTES
            Null, empty, and unavailable values are shown as warnings.
        .LINK
            https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
        #>
        param([Parameter(Mandatory)][string]$property, [AllowNull()][object]$value)

        $valueText = if ($null -eq $value -or [string]::IsNullOrWhiteSpace([string]$value)) { 'Unavailable' } else { [string]$value }
        $color = if ($valueText -match '(?i)\b(unavailable|unknown|not reported|no states reported)\b') { 'Yellow' } else { 'White' }
        Write-Host ("{0,-30}`t" -f $property) -ForegroundColor White -NoNewline
        Write-Host $valueText -ForegroundColor $color
}

function Find-IntunerLookupMatches {
    <#
    .SYNOPSIS
        Finds users or Intune-managed devices containing the supplied text.
    .DESCRIPTION
        Reads all inventory pages and matches locally because Graph filters do not support arbitrary contains searches. User searches match names, UPNs, email addresses, aliases, departments, office locations, companies and job titles; device searches match managed-device names. Both searches treat * as a wildcard; other punctuation is literal.
    .PARAMETER collection
        Lookup inventory: users or devices. Devices always refers to Intune-managed devices.
    .PARAMETER searchTerm
        Nonempty substring to match, ignoring case and surrounding whitespace. An asterisk matches any sequence.
    .PARAMETER select
        Comma-separated Graph properties needed by the caller, including the matching fields.
    .EXAMPLE
        Find-IntunerLookupMatches -Collection users -SearchTerm 'lorian' -Select 'id,displayName,userPrincipalName,mail,mailNickname'
    .EXAMPLE
        Find-IntunerLookupMatches -Collection devices -SearchTerm 'HOST*02' -Select 'id,deviceName'
    .NOTES
        Caller validates Graph scopes and wraps the query with the shared spinner. No partial results are returned when pagination fails.
    .LINK
        https://learn.microsoft.com/graph/api/user-list
    #>
    param(
        [Parameter(Mandatory)][ValidateSet('users', 'devices')][string]$collection,
        [Parameter(Mandatory)][string]$searchTerm,
        [Parameter(Mandatory)][string]$select
    )
    $irTerm = $searchTerm.Trim()
    if ([string]::IsNullOrWhiteSpace($irTerm)) { return }
    $irProperties = if ($collection -eq 'users') { @('displayName', 'userPrincipalName', 'mail', 'mailNickname', 'department', 'officeLocation', 'companyName', 'jobTitle') } else { @('deviceName') }
    $irPattern = if ($irTerm.Contains('*')) {
        '.*{0}.*' -f [regex]::Escape($irTerm).Replace('\*', '.*')
    }
    $irRecords = @(Get-IntunerLookupInventory -Collection $collection -Select $select)
    foreach ($irRecord in $irRecords) {
        foreach ($irProperty in $irProperties) {
            $irValue = [string]$irRecord.$irProperty
            $irMatches = if ($null -ne $irPattern) {
                [regex]::IsMatch($irValue, $irPattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::CultureInvariant)
            }
            else {
                $irValue.IndexOf($irTerm, [StringComparison]::OrdinalIgnoreCase) -ge 0
            }
            if ($irMatches) {
                $irRecord
                break
            }
        }
    }
}

function Write-IntunerDeviceDetails {
    <#
    .SYNOPSIS
        Displays the basic details for a managed device.
    .DESCRIPTION
        Renders device metadata through the shared UI; the serial number is the final detail.
    .PARAMETER device
        Managed-device inventory record.
    .PARAMETER hardwareDetails
        Optional per-device Graph response containing hardware capacity values.
    .EXAMPLE
        Write-IntunerDeviceDetails -Device $device
    .EXAMPLE
        Get-Help Write-IntunerDeviceDetails -Full
    .NOTES
        Hardware capacity values fall back to fields already present in the inventory record.
    .LINK
        https://learn.microsoft.com/graph/api/intune-devices-manageddevice-get
    #>
    param([Parameter(Mandatory)][object]$device, [AllowNull()][object]$hardwareDetails)

    Write-IntunerBold -Text ('Device: {0}' -f $device.deviceName) -ForegroundColor Cyan
    Write-Host
    Write-IntunerBold -Text ("{0,-30}`t{1}" -f 'Property', 'Value') -ForegroundColor Cyan
    Write-Host '------' -ForegroundColor Cyan
    $complianceColor = if ($device.complianceState -ieq 'compliant') { 'Green' } elseif ($device.complianceState -ieq 'noncompliant') { 'Red' } else { 'Yellow' }
    Write-Host ("{0,-30}`t" -f 'Compliance') -ForegroundColor White -NoNewline
    if ($complianceColor -in @('Green', 'Red')) { Write-Host (' {0} ' -f $device.complianceState) -ForegroundColor White -BackgroundColor $complianceColor }
    else { Write-Host $device.complianceState -ForegroundColor Yellow }
    Write-IntunerDeviceProperty -Property 'Manufacturer' -Value $device.manufacturer
    Write-IntunerDeviceProperty -Property 'Model' -Value $device.model
    $memoryBytes = if ($null -ne $hardwareDetails) { $hardwareDetails.physicalMemoryInBytes } else { $device.physicalMemoryInBytes }
    $totalStorageBytes = if ($null -ne $hardwareDetails) { $hardwareDetails.totalStorageSpaceInBytes } else { $device.totalStorageSpaceInBytes }
    $freeStorageBytes = if ($null -ne $hardwareDetails) { $hardwareDetails.freeStorageSpaceInBytes } else { $device.freeStorageSpaceInBytes }
    Write-IntunerDeviceProperty -Property 'Memory' -Value (Format-DeviceCapacity -Bytes $memoryBytes)
    $diskTotal = Format-DeviceCapacity -Bytes $totalStorageBytes
    $diskFree = Format-DeviceCapacity -Bytes $freeStorageBytes
    $diskDisplay = if ($diskTotal -eq 'Unavailable') { 'Unavailable' } elseif ($diskFree -eq 'Unavailable') { $diskTotal } else { '{0} total; {1} free' -f $diskTotal, $diskFree }
    Write-IntunerDeviceProperty -Property 'Disk size' -Value $diskDisplay
    $osLabel = Get-OsVersionLabel -OperatingSystem ([string]$device.operatingSystem) -Version ([string]$device.osVersion)
    if (-not [string]::IsNullOrWhiteSpace([string]$device.osVersion)) { $osLabel = '{0} ({1})' -f $osLabel, $device.osVersion }
    Write-IntunerDeviceProperty -Property 'OS' -Value $osLabel
    $lastCheckIn = [DateTimeOffset]::MinValue
    $lastCheckInText = if ([DateTimeOffset]::TryParse([string]$device.lastSyncDateTime, [ref]$lastCheckIn)) { $lastCheckIn.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss zzz') } else { 'Unavailable' }
    Write-IntunerDeviceProperty -Property 'Last check in' -Value $lastCheckInText
    Write-IntunerDeviceProperty -Property 'Primary user' -Value $(if ($device.userDisplayName) { $device.userDisplayName } else { $device.userPrincipalName })
    Write-IntunerDeviceProperty -Property 'Serial number' -Value $device.serialNumber
    Write-Host
}

function Add-IntunerDeviceAppStates {
    <#
    .SYNOPSIS
        Adds device-reported installation states to app assignment matches.
    .DESCRIPTION
        Streams each matched app's paginated statuses and matches only the managed-device ID. Complete results are reused briefly for the current device; unavailable sources are warned.
    .PARAMETER device
        Selected managed device.
    .PARAMETER assignmentData
        Assignment rows and warnings returned by Get-IntunerDeviceAssignments.
    .EXAMPLE
        Add-IntunerDeviceAppStates -Device $device -AssignmentData $data
    .EXAMPLE
        Get-Help Add-IntunerDeviceAppStates -Full
    .NOTES
        Uses the Graph beta deviceStatuses relationship; absence of a result is not proof of installation or failure.
    .LINK
        https://learn.microsoft.com/graph/api/intune-apps-mobileappinstallstatus-list?view=graph-rest-beta
    #>
    param([Parameter(Mandatory)][object]$device, [Parameter(Mandatory)][object]$assignmentData)
    $states = @{}
    $warnings = [System.Collections.Generic.List[string]]::new()
    foreach ($warning in @($assignmentData.Warnings)) { if ($warning) { $warnings.Add([string]$warning) } }
    $identity = $script:irGraphCacheIdentity
    if (-not $identity -or $null -eq $script:irDeviceAppStateCache -or $script:irDeviceAppStateCache.Identity -ne $identity -or $script:irDeviceAppStateCache.DeviceId -ne [string]$device.id) {
        $script:irDeviceAppStateCache = @{ Identity = $identity; DeviceId = [string]$device.id; Entries = @{} }
    }
    $startedAtUtc = [datetime]::UtcNow
    $staged = @{}
    $requests = @(foreach ($id in @($assignmentData.Rows | Where-Object { $_.Category -eq 'Apps' -and $_.Id } | Select-Object -ExpandProperty Id -Unique)) {
        $id = [string]$id
        $cached = Invoke-IntunerCache -Action Get -Cache $script:irDeviceAppStateCache.Entries -Key $id -Identity $identity
        if ($null -ne $cached) {
            Register-IntunerCachedData -LoadedAtUtc $cached.LoadedAtUtc
            $states[$id] = $cached.State
        }
        else {
            $staged[$id] = [System.Collections.Generic.List[string]]::new()
            @{ Id = $id; Url = ('/deviceAppManagement/mobileApps/{0}/deviceStatuses' -f [uri]::EscapeDataString($id)) }
        }
    })
    foreach ($result in @(Get-IntunerBatchCollections -Collections $requests -OnPage {
        param($request, $items)
        foreach ($item in $items) {
            if ([string]$item.deviceId -eq [string]$device.id -and -not [string]::IsNullOrWhiteSpace([string]$item.installState)) {
                $staged[[string]$request.Id].Add([string]$item.installState)
            }
        }
    })) {
        $id = [string]$result.Request.Id
        if ($result.Errors.Count -gt 0) {
            $states[$id] = 'Unavailable'
            $warnings.Add(('App installation state unavailable for {0}: {1}' -f $id, ($result.Errors -join '; ')))
            continue
        }
        $reported = @($staged[$id] | Sort-Object -Unique)
        $states[$id] = if ($reported.Count) { $reported -join ', ' } else { 'Not reported' }
        if ($identity -and $script:irGraphCacheIdentity -eq $identity) {
            [void](Invoke-IntunerCache -Action Set -Cache $script:irDeviceAppStateCache.Entries -Key $id -Identity $identity -Entry @{ LoadedAtUtc = $startedAtUtc; State = $states[$id] })
        }
    }
    foreach ($row in @($assignmentData.Rows | Where-Object { $_.Category -eq 'Apps' })) {
        $state = if ($row.Id -and $states.ContainsKey([string]$row.Id)) { $states[[string]$row.Id] } else { 'Unavailable' }
        $row | Add-Member -NotePropertyName State -NotePropertyValue $state -Force
    }
    $assignmentData.Warnings = @($warnings.ToArray())
}

function Get-IntunerDeviceComplianceDiagnostics {
    <#
    .SYNOPSIS
        Retrieves a device's compliance policy and setting diagnostics.
    .DESCRIPTION
        Loads device-reported policy states with setting details and matching policy definitions, reusing a short-lived snapshot for the selected device.
    .PARAMETER device
        Selected Intune-managed device.
    .PARAMETER cache
        Per-device diagnostic cache maintained by the lookup view.
    .EXAMPLE
        Get-IntunerDeviceComplianceDiagnostics -Device $device -Cache $cache
    .EXAMPLE
        Get-Help Get-IntunerDeviceComplianceDiagnostics -Full
    .NOTES
        Requires managed-device and compliance-configuration read scopes. Missing sources are returned as warnings, not treated as healthy.
    .LINK
        https://learn.microsoft.com/graph/api/intune-devices-manageddevice-list-devicecompliancepolicystates
    #>
    param([Parameter(Mandatory)][object]$device, [Parameter(Mandatory)][hashtable]$cache)
    $identity = [string]$script:irGraphCacheIdentity
    $cached = Invoke-IntunerCache -Action Get -Cache $cache -Key 'ComplianceDiagnostics' -Identity $identity
    if ($null -ne $cached) {
        Register-IntunerCachedData -LoadedAtUtc $cached.LoadedAtUtc
        return $cached.Data
    }

    $warnings = [System.Collections.Generic.List[string]]::new()
    $records = [System.Collections.Generic.List[object]]::new()
    $requiredScopes = @($script:deviceLookupScopes + $script:policyReportScopes | Sort-Object -Unique)
    if (-not (Test-GraphAccess -RequiredScopes $requiredScopes -NoWaitOnMissingScopes)) {
        $warnings.Add('Compliance diagnostics unavailable: required Graph access is missing.')
        $data = [pscustomobject]@{ PolicyRecords = @(); Warnings = $warnings.ToArray(); Available = $false }
        return $data
    }

    $policyStates = @()
    try {
        $policyStates = @(Invoke-WithSpinner -Action {
            $encodedDeviceId = [uri]::EscapeDataString([string]$device.id)
            Get-GraphCollection -Uri ('https://graph.microsoft.com/v1.0/deviceManagement/managedDevices/{0}/deviceCompliancePolicyStates?$expand=settingStates' -f $encodedDeviceId) -RetryThrottle
        })
    }
    catch [System.OperationCanceledException] { throw }
    catch {
        $warnings.Add(('Compliance policy states unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)))
    }

    $policies = @()
    try {
        $policies = @(Invoke-WithSpinner -Action {
            Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/deviceManagement/deviceCompliancePolicies?$expand=scheduledActionsForRule' -RetryThrottle
        })
    }
    catch [System.OperationCanceledException] { throw }
    catch {
        $warnings.Add(('Compliance policy definitions unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)))
    }

    foreach ($policyState in $policyStates) {
        $policyMatches = @($policies | Where-Object { [string]$_.id -eq [string]$policyState.id })
        if ($policyMatches.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace([string]$policyState.displayName)) {
            $policyMatches = @($policies | Where-Object { [string]$_.displayName -eq [string]$policyState.displayName })
        }
        $policy = if ($policyMatches.Count -eq 1) { $policyMatches[0] } else { $null }
        foreach ($setting in @($policyState.settingStates)) {
            if ($null -eq $setting) { continue }
            $records.Add([pscustomobject]@{
                PolicyState = $policyState
                Policy = $policy
                Setting = $setting
            })
        }
        $records.Add([pscustomobject]@{
            PolicyState = $policyState
            Policy = $policy
            Setting = $null
        })
    }

    if ($policyStates.Count -gt 0 -and @($policyStates | Where-Object { @($_.settingStates).Count -gt 0 }).Count -eq 0) {
        $warnings.Add('Graph returned policy states without per-setting details.')
    }
    if ($policyStates.Count -gt 0 -and $policies.Count -eq 0) {
        $warnings.Add('Policy actions and configured requirements could not be matched to the reported policy states.')
    }

    $data = [pscustomobject]@{ PolicyRecords = $records.ToArray(); Warnings = $warnings.ToArray(); Available = $true }
    [void](Invoke-IntunerCache -Action Set -Cache $cache -Key 'ComplianceDiagnostics' -Identity $identity -Entry @{ LoadedAtUtc = [datetime]::UtcNow; Data = $data })
    return $data
}

function Format-IntunerDeviceAge {
    <#
    .SYNOPSIS
        Formats the age of a timestamp without assigning a freshness threshold.
    .DESCRIPTION
        Returns a concise local-time-relative age or Unavailable when the timestamp cannot be parsed.
    .PARAMETER value
        Timestamp returned by Microsoft Graph.
    .EXAMPLE
        Format-IntunerDeviceAge -Value $device.lastSyncDateTime
    .EXAMPLE
        Format-IntunerDeviceAge -Value 'not-a-date'
    .NOTES
        This helper reports elapsed time only; freshness depends on tenant policy.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_datetime
    #>
    param([AllowNull()][object]$value)
    $timestamp = [datetimeoffset]::MinValue
    if (-not [datetimeoffset]::TryParse([string]$value, [ref]$timestamp)) { return 'Unavailable' }
    $age = [datetimeoffset]::UtcNow - $timestamp.ToUniversalTime()
    if ($age.TotalMinutes -lt 0) { return 'timestamp is in the future' }
    if ($age.TotalDays -ge 1) { return ('{0} days ago' -f [math]::Floor($age.TotalDays)) }
    if ($age.TotalHours -ge 1) { return ('{0} hours ago' -f [math]::Floor($age.TotalHours)) }
    if ($age.TotalMinutes -ge 1) { return ('{0} minutes ago' -f [math]::Floor($age.TotalMinutes)) }
    return 'less than a minute ago'
}

function Show-IntunerDeviceHealthCheck {
    <#
    .SYNOPSIS
        Displays an evidence-based health summary for a managed device.
    .DESCRIPTION
        Combines the selected device snapshot with available Entra, compliance, and app installation data. Unknown or unavailable signals are not treated as healthy.
    .PARAMETER device
        Selected Intune-managed device.
    .PARAMETER managedDeviceDetails
        Per-device Graph details including health attestation and device action results.
    .PARAMETER cache
        Per-device diagnostic cache maintained by the lookup view.
    .EXAMPLE
        Show-IntunerDeviceHealthCheck -Device $device -ManagedDeviceDetails $details -Cache $cache
    .EXAMPLE
        Get-Help Show-IntunerDeviceHealthCheck -Full
    .NOTES
        No fixed freshness or Windows support thresholds are used; unsupported telemetry is shown as unknown or unavailable.
    .LINK
        https://learn.microsoft.com/graph/api/intune-devices-manageddevice-get
    #>
    param(
        [Parameter(Mandatory)][object]$device,
        [AllowNull()][object]$managedDeviceDetails,
        [Parameter(Mandatory)][hashtable]$cache
    )

    $diagnostics = Get-IntunerDeviceComplianceDiagnostics -Device $device -Cache $cache
    $directoryDevice = $null
    $directoryWarning = ''
    $entraDeviceId = [guid]::Empty
    if ([guid]::TryParse([string]$device.azureADDeviceId, [ref]$entraDeviceId) -and $entraDeviceId -ne [guid]::Empty) {
        if (Test-GraphAccess -RequiredScopes @('Device.Read.All') -NoWaitOnMissingScopes) {
            try {
                $encodedDeviceId = [uri]::EscapeDataString($entraDeviceId.ToString())
                $directoryDevice = Invoke-WithSpinner -Action {
                    $uri = Resolve-IntunerGraphUri -Uri "https://graph.microsoft.com/v1.0/devices(deviceId='$encodedDeviceId')?`$select=id,accountEnabled,trustType" -AllowGlobalTemplate
                    Set-IntunerGraphRequestContext
                    Invoke-MgGraphRequest -Method GET -Uri $uri -ErrorAction Stop
                }
            }
            catch { $directoryWarning = 'Entra device details unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_) }
        }
        else { $directoryWarning = 'Entra device details unavailable: Device.Read.All is not available.' }
    }
    else { $directoryWarning = 'Entra device details unavailable: no valid Entra device ID was reported.' }

    $appData = $null
    $appWarning = ''
    $appScopes = @(Get-IntunerAssignmentRequiredScopes -AdditionalScopes @($script:deviceReportScopes + $script:appReportScopes))
    if (Test-GraphAccess -RequiredScopes $appScopes -NoWaitOnMissingScopes) {
        try {
            $appData = Invoke-WithSpinner -Action {
                $data = Get-IntunerDeviceAssignments -Device $device -Category 'Apps'
                Add-IntunerDeviceAppStates -Device $device -AssignmentData $data
                $data
            }
        }
        catch { $appWarning = 'Application installation data unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_) }
    }
    else { $appWarning = 'Application installation data unavailable: required Graph access is missing.' }

    $settingRecords = @($diagnostics.PolicyRecords | Where-Object { $null -ne $_.Setting })
    $healthCounts = @{ Warnings = 0; Unknown = 0 }
    $healthLine = {
        param([string]$status, [string]$label, [string]$value, [int]$issues = 1)
        $marker = switch ($status) { 'OK' { '[OK]' }; 'WARNING' { '[!!]' }; 'INFO' { '[i]' }; default { '[??]' } }
        $color = switch ($status) { 'OK' { 'Green' }; 'WARNING' { 'Red' }; 'INFO' { 'Cyan' }; default { 'Yellow' } }
        if ($status -eq 'WARNING') { $healthCounts.Warnings += [math]::Max(1, $issues) }
        if ($status -eq 'UNKNOWN') { $healthCounts.Unknown++ }
        Write-Host ('{0} {1}: {2}' -f $marker, $label, $value) -ForegroundColor $color
    }
    $writeSection = { param([string]$title) Write-Host; Write-IntunerBold -Text $title -ForegroundColor Cyan }
    $findSetting = {
        param([string]$pattern)
        @($settingRecords | Where-Object { [string]$_.Setting.settingName -match $pattern } | Sort-Object { [string]$_.Setting.settingName } | Select-Object -First 1)
    }

    Write-IntunerBold -Text 'DEVICE HEALTH CHECK' -ForegroundColor Cyan
    & $writeSection 'GENERAL'
    & $healthLine 'OK' 'Intune managed' 'Yes'
    if ($null -eq $directoryDevice) {
        & $healthLine 'UNKNOWN' 'Entra joined' $directoryWarning
        & $healthLine 'UNKNOWN' 'Device enabled' 'Unavailable'
    }
    else {
        $trustType = [string]$directoryDevice.trustType
        $joinStatus = if ($trustType -eq 'AzureAd') { 'OK' } elseif ($trustType -eq 'ServerAd') { 'INFO' } else { 'UNKNOWN' }
        $joinValue = if ($trustType) { $trustType } else { 'Not reported' }
        & $healthLine $joinStatus 'Entra join type' $joinValue
        if ($directoryDevice.accountEnabled -is [bool]) {
            $enabledStatus = if ($directoryDevice.accountEnabled) { 'OK' } else { 'WARNING' }
            $enabledValue = if ($directoryDevice.accountEnabled) { 'Yes' } else { 'No' }
            & $healthLine $enabledStatus 'Device enabled' $enabledValue
        }
        else { & $healthLine 'UNKNOWN' 'Device enabled' 'Not reported' }
    }
    $syncAge = Format-IntunerDeviceAge -Value $device.lastSyncDateTime
    if ($syncAge -eq 'Unavailable' -or $syncAge -eq 'timestamp is in the future') {
        & $healthLine 'UNKNOWN' 'Last sync' $syncAge
    }
    else { & $healthLine 'INFO' 'Last sync' $syncAge }
    $complianceStatus = [string]$device.complianceState
    if ($complianceStatus -ieq 'compliant') { & $healthLine 'OK' 'Compliance' 'Compliant' }
    elseif ($complianceStatus -ieq 'noncompliant') { & $healthLine 'WARNING' 'Compliance' 'Noncompliant' }
    else { & $healthLine 'UNKNOWN' 'Compliance' $(if ($complianceStatus) { $complianceStatus } else { 'Not reported' }) }

    & $writeSection 'SECURITY'
    $attestation = if ($null -ne $managedDeviceDetails) { $managedDeviceDetails.deviceHealthAttestationState } else { $null }
    $bitLockerStatus = [string]$attestation.bitLockerStatus
    if ($bitLockerStatus -match '^(?i:on|enabled|true)$' -or ($null -ne $managedDeviceDetails -and $managedDeviceDetails.isEncrypted -eq $true)) {
        & $healthLine 'OK' 'BitLocker' 'Enabled'
    }
    elseif ($bitLockerStatus -match '^(?i:off|disabled|false)$' -or ($null -ne $managedDeviceDetails -and $managedDeviceDetails.isEncrypted -eq $false)) {
        & $healthLine 'WARNING' 'BitLocker' 'Disabled'
    }
    else { & $healthLine 'UNKNOWN' 'BitLocker' 'Not reported' }
    $threatState = [string]$device.partnerReportedThreatState
    if (-not $threatState -and $null -ne $managedDeviceDetails) { $threatState = [string]$managedDeviceDetails.partnerReportedThreatState }
    if ($threatState -ieq 'secured') { & $healthLine 'OK' 'Threat protection' 'Secured' }
    elseif ($threatState -match '^(?i:compromised|highSeverity)$') { & $healthLine 'WARNING' 'Threat protection' $threatState }
    else { & $healthLine 'UNKNOWN' 'Threat protection' $(if ($threatState) { $threatState } else { 'Not reported' }) }
    $firewallRecord = & $findSetting '(?i)firewall'
    if ($firewallRecord.Count -gt 0) {
        $firewallState = [string]$firewallRecord[0].Setting.state
        if ($firewallState -in @('compliant', 'remediated')) { & $healthLine 'OK' 'Firewall' $firewallState }
        elseif ($firewallState -in @('nonCompliant', 'error', 'conflict')) { & $healthLine 'WARNING' 'Firewall' $firewallState }
        else { & $healthLine 'UNKNOWN' 'Firewall' $firewallState }
    }
    else { & $healthLine 'UNKNOWN' 'Firewall' 'No firewall compliance setting was reported' }

    & $writeSection 'UPDATES'
    & $healthLine 'UNKNOWN' 'Last quality update' 'Not reported by the available Graph device data'
    $minimumOsRecord = & $findSetting '(?i)minimum.*(?:operating system|os).*version'
    if ($minimumOsRecord.Count -gt 0) {
        $minimumOs = $minimumOsRecord[0]
        $minimumOsState = [string]$minimumOs.Setting.state
        if ($minimumOsState -in @('compliant', 'remediated')) { & $healthLine 'OK' 'Minimum OS policy' 'Compliant' }
        elseif ($minimumOsState -in @('nonCompliant', 'error', 'conflict')) { & $healthLine 'WARNING' 'Minimum OS policy' $minimumOsState }
        else { & $healthLine 'UNKNOWN' 'Minimum OS policy' $minimumOsState }
    }
    else { & $healthLine 'UNKNOWN' 'Minimum OS policy' 'No minimum-version result was reported' }

    & $writeSection 'APPLICATIONS'
    if ($null -eq $appData) {
        & $healthLine 'UNKNOWN' 'Managed applications' $appWarning
        & $healthLine 'UNKNOWN' 'Failed installations' 'Unavailable'
    }
    else {
        $appRows = @($appData.Rows | Where-Object { $_.Category -eq 'Apps' })
        & $healthLine 'OK' 'Managed applications' ([string]$appRows.Count) 0
        $failedApps = @($appRows | Where-Object { [string]$_.State -match '(?i)(^|,\s*)(failed|error|installFailed)(\s*,|$)' })
        if ($failedApps.Count -gt 0) { & $healthLine 'WARNING' 'Failed installations' ([string]$failedApps.Count) $failedApps.Count }
        elseif (@($appData.Warnings).Count -gt 0) { & $healthLine 'UNKNOWN' 'Failed installations' 'Incomplete device installation data' }
        else { & $healthLine 'OK' 'Failed installations' '0' 0 }
    }
    if ($appWarning) { Write-Host $appWarning -ForegroundColor Yellow }

    & $writeSection 'ACTIVITY'
    $deviceActions = if ($null -ne $managedDeviceDetails) { @($managedDeviceDetails.deviceActionResults | Where-Object { $null -ne $_ } | Sort-Object { [string]$_.lastUpdatedDateTime } -Descending | Select-Object -First 3) } else { @() }
    if ($deviceActions.Count -gt 0) {
        foreach ($action in $deviceActions) {
            $actionName = if ($action.actionName) { [string]$action.actionName } else { 'Device action' }
            $actionState = if ($action.actionState) { [string]$action.actionState } else { 'unknown' }
            Write-Host ('{0}: {1} ({2})' -f $actionName, $actionState, (Format-IntunerDeviceAge -Value $action.lastUpdatedDateTime)) -ForegroundColor White
        }
    }
    else { Write-Host 'No device action activity was reported.' -ForegroundColor Yellow }

    $overallStatus = if ($healthCounts.Warnings -gt 0) { 'WARNING' } elseif ($healthCounts.Unknown -gt 0) { 'UNKNOWN' } else { 'HEALTHY' }
    $overallColor = if ($overallStatus -eq 'WARNING') { 'Red' } elseif ($overallStatus -eq 'UNKNOWN') { 'Yellow' } else { 'Green' }
    Write-Host
    Write-IntunerBold -Text ('OVERALL HEALTH: {0}' -f $overallStatus) -ForegroundColor $overallColor
    Write-Host ('Detected issues: {0}' -f $healthCounts.Warnings) -ForegroundColor $overallColor
    foreach ($warning in @($appData.Warnings | Where-Object { $_ } | Select-Object -Unique)) { Write-Host $warning -ForegroundColor Yellow }
    foreach ($warning in @($diagnostics.Warnings | Select-Object -Unique)) { Write-Host $warning -ForegroundColor Yellow }
}

function Show-IntunerComplianceTroubleshooter {
    <#
    .SYNOPSIS
        Explains reported compliance failures for a managed device.
    .DESCRIPTION
        Shows device-reported failing settings, actual values and errors, policy evaluation times, configured grace periods, and policy noncompliance actions where Graph provides them.
    .PARAMETER device
        Selected Intune-managed device.
    .PARAMETER cache
        Per-device diagnostic cache maintained by the lookup view.
    .EXAMPLE
        Show-IntunerComplianceTroubleshooter -Device $device -Cache $cache
    .EXAMPLE
        Get-Help Show-IntunerComplianceTroubleshooter -Full
    .NOTES
        Does not infer requirements or causes when policy configuration or device telemetry is unavailable.
    .LINK
        https://learn.microsoft.com/graph/api/intune-devices-manageddevice-list-devicecompliancepolicystates
    #>
    param([Parameter(Mandatory)][object]$device, [Parameter(Mandatory)][hashtable]$cache)
    $diagnostics = Get-IntunerDeviceComplianceDiagnostics -Device $device -Cache $cache
    $records = @($diagnostics.PolicyRecords)
    $settings = @($records | Where-Object { $null -ne $_.Setting })
    $failedSettings = @($settings | Where-Object { [string]$_.Setting.state -in @('nonCompliant', 'error', 'conflict') })
    $noncompliantPolicies = @($records | Where-Object { $null -eq $_.Setting -and [string]$_.PolicyState.state -ieq 'noncompliant' })

    Write-IntunerBold -Text 'COMPLIANCE TROUBLESHOOTER' -ForegroundColor Cyan
    Write-Host
    Write-IntunerBold -Text 'FAILED CHECKS' -ForegroundColor Cyan
    Write-Host ('-' * 42) -ForegroundColor Cyan
    if ($failedSettings.Count -gt 0) {
        foreach ($record in $failedSettings) {
            $setting = $record.Setting
            $settingName = if ($setting.settingName) { [string]$setting.settingName } elseif ($setting.setting) { [string]$setting.setting } else { 'Unknown setting' }
            $statusText = [string]$setting.state
            $color = if ($statusText -ieq 'conflict') { 'Yellow' } else { 'Red' }
            Write-Host ('[!!] {0} ({1})' -f $settingName, $statusText) -ForegroundColor $color
            if ($record.PolicyState.displayName) { Write-Host ('     Policy: {0}' -f $record.PolicyState.displayName) -ForegroundColor White }
            $expected = $null
            if ($settingName -match '(?i)minimum.*(?:operating system|os).*version' -and $null -ne $record.Policy) { $expected = $record.Policy.minimumOsVersion }
            if (-not [string]::IsNullOrWhiteSpace([string]$expected)) { Write-Host ('     Required: {0}' -f $expected) -ForegroundColor White }
            if (-not [string]::IsNullOrWhiteSpace([string]$setting.currentValue)) { Write-Host ('     Actual:   {0}' -f $setting.currentValue) -ForegroundColor White }
            if ($setting.errorCode) { Write-Host ('     Error code: {0}' -f $setting.errorCode) -ForegroundColor Yellow }
            if ($setting.errorDescription) { Write-Host ('     Error: {0}' -f $setting.errorDescription) -ForegroundColor Yellow }
            if ($statusText -ieq 'conflict' -and @($setting.sources).Count -gt 0) {
                $sourceNames = @($setting.sources | ForEach-Object { if ($_.displayName) { [string]$_.displayName } elseif ($_.id) { [string]$_.id } } | Where-Object { $_ } | Sort-Object -Unique)
                if ($sourceNames.Count -gt 0) { Write-Host ('     Conflicting sources: {0}' -f ($sourceNames -join ', ')) -ForegroundColor Yellow }
            }
            $graceExpiry = [datetimeoffset]::MinValue
            if ([datetimeoffset]::TryParse([string]$setting.complianceGracePeriodExpirationDateTime, [ref]$graceExpiry)) {
                Write-Host ('     Compliance grace expires: {0}' -f $graceExpiry.ToLocalTime().ToString('yyyy-MM-dd HH:mm zzz')) -ForegroundColor White
            }
            Write-Host
        }
    }
    elseif ($noncompliantPolicies.Count -gt 0) {
        foreach ($record in $noncompliantPolicies) { Write-Host ('[!!] {0}: noncompliant; Graph did not report failing setting details.' -f $record.PolicyState.displayName) -ForegroundColor Red }
    }
    elseif ($settings.Count -gt 0) { Write-Host '[OK] No noncompliant, error, or conflict setting states were reported.' -ForegroundColor Green }
    elseif ($records.Count -eq 0) { Write-Host 'No compliance policy state details were reported.' -ForegroundColor Yellow }
    else { Write-Host 'No per-setting results were reported.' -ForegroundColor Yellow }

    Write-Host
    Write-IntunerBold -Text 'COMPLIANCE DETAILS' -ForegroundColor Cyan
    Write-Host ('-' * 42) -ForegroundColor Cyan
    Write-Host ('Last check-in:       {0}' -f (Format-IntunerDeviceAge -Value $device.lastSyncDateTime)) -ForegroundColor White
    $policyStates = @($records | Where-Object { $null -eq $_.Setting } | ForEach-Object { $_.PolicyState })
    $lastEvaluation = @($policyStates | Where-Object { $_.lastReportedDateTime } | Sort-Object { [datetimeoffset]::Parse([string]$_.lastReportedDateTime) } -Descending | Select-Object -First 1)
    $lastEvaluationText = if ($lastEvaluation.Count -gt 0) { Format-IntunerDeviceAge -Value $lastEvaluation[0].lastReportedDateTime } else { 'Unavailable' }
    Write-Host ('Last evaluation:     {0}' -f $lastEvaluationText) -ForegroundColor White
    $validityDays = @($records | Where-Object { $null -eq $_.Setting -and $null -ne $_.Policy -and $null -ne $_.Policy.validityPeriodInDays } | ForEach-Object { [string]$_.Policy.validityPeriodInDays } | Sort-Object -Unique)
    $validityText = if ($validityDays.Count -gt 0) { '{0} days' -f ($validityDays -join ', ') } else { 'Not exposed by the available policy data' }
    Write-Host ('Compliance validity: {0}' -f $validityText) -ForegroundColor White
    $reportedActions = [System.Collections.Generic.List[string]]::new()
    foreach ($record in $records | Where-Object { $null -eq $_.Setting -and $null -ne $_.Policy }) {
        foreach ($rule in @($record.Policy.scheduledActionsForRule)) {
            foreach ($action in @($rule.scheduledActionConfigurations)) {
                if ($null -eq $action) { continue }
                $reportedActions.Add(('{0}: {1} (grace period {2} hours)' -f $record.Policy.displayName, $action.actionType, $action.gracePeriodHours))
            }
        }
    }
    if ($reportedActions.Count -gt 0) {
        Write-Host 'Configured noncompliance actions:' -ForegroundColor White
        foreach ($action in @($reportedActions | Sort-Object -Unique)) { Write-Host ('  {0}' -f $action) -ForegroundColor White }
    }
    else { Write-Host 'Configured noncompliance actions: Unavailable' -ForegroundColor Yellow }

    Write-Host
    Write-IntunerBold -Text 'POSSIBLE CAUSE' -ForegroundColor Cyan
    Write-Host ('-' * 42) -ForegroundColor Cyan
    if ($failedSettings.Count -gt 0) {
        Write-Host 'Intune reported the settings marked above as noncompliant, errored, or conflicting.' -ForegroundColor White
        if (@($failedSettings | Where-Object { $_.Setting.state -ieq 'conflict' }).Count -gt 0) {
            Write-Host 'Conflicting setting sources are shown where Graph returned them; review overlapping policy assignments.' -ForegroundColor Yellow
        }
    }
    elseif ($noncompliantPolicies.Count -gt 0) {
        Write-Host 'The device reports noncompliant policies, but Graph did not include per-setting details. Check the device in and review the policy states in Intune.' -ForegroundColor Yellow
    }
    elseif ($records.Count -eq 0) {
        Write-Host 'The cause cannot be determined because no device compliance policy states were reported.' -ForegroundColor Yellow
    }
    else { Write-Host 'No failing setting was reported in this snapshot.' -ForegroundColor Green }
    foreach ($warning in @($diagnostics.Warnings | Select-Object -Unique)) { Write-Host $warning -ForegroundColor Yellow }
}

function Get-IntunerDeviceTimeline {
    <#
    .SYNOPSIS
        Retrieves timestamped activity for one managed device.
    .DESCRIPTION
        Combines the latest reported sync and remote-action states with matching Intune audit events from the last 30 days.
    .PARAMETER device
        Selected managed device, including its managed and Entra device IDs.
    .EXAMPLE
        Get-IntunerDeviceTimeline -Device $device
    .EXAMPLE
        Get-Help Get-IntunerDeviceTimeline -Full
    .NOTES
        Audit matching uses exact resource IDs; retention, RBAC and missing timestamps limit coverage.
    .LINK
        https://learn.microsoft.com/graph/api/intune-auditing-auditevent-list
    #>
    param([Parameter(Mandatory)][object]$device)
    if ([string]::IsNullOrWhiteSpace([string]$device.id)) { throw 'The selected device has no managed-device ID.' }
    $since = [datetimeoffset]::UtcNow.AddDays(-30)
    $now = [datetimeoffset]::UtcNow
    $candidates = [System.Collections.Generic.List[object]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()
    if (Test-GraphAccess -RequiredScopes $script:deviceLookupScopes -NoWaitOnMissingScopes) {
        try {
            $uri = Resolve-IntunerGraphUri -Uri ('https://graph.microsoft.com/v1.0/deviceManagement/managedDevices/{0}?$select=lastSyncDateTime,deviceActionResults' -f [uri]::EscapeDataString([string]$device.id)) -AllowGlobalTemplate
            Set-IntunerGraphRequestContext
            $details = Invoke-MgGraphRequest -Method GET -Uri $uri -ErrorAction Stop
            if ($null -eq $details) { throw 'Graph returned no managed-device details.' }
            foreach ($property in @('lastSyncDateTime', 'deviceActionResults')) {
                $present = if ($details -is [System.Collections.IDictionary]) { $details.Contains($property) } else { $null -ne $details.PSObject.Properties[$property] }
                if (-not $present) { $warnings.Add(('Device activity is incomplete: Graph did not return {0}.' -f $property)) }
            }
            $candidates.Add([pscustomobject]@{ Time = $details.lastSyncDateTime; Result = 'success'; Event = 'Last reported device sync'; Source = 'Device' })
            foreach ($action in @($details.deviceActionResults | Where-Object { $null -ne $_ })) {
                $state = [string]$action.actionState
                $result = if ($state -eq 'done') { 'success' } elseif ($state -in @('failed', 'canceled')) { 'failed' } else { 'unknown' }
                $time = if ($action.lastUpdatedDateTime) { $action.lastUpdatedDateTime } else { $action.startDateTime }
                $candidates.Add([pscustomobject]@{ Time = $time; Result = $result; Event = ('Device action {0}: {1}' -f $action.actionName, $state); Source = 'Device' })
            }
        }
        catch { $warnings.Add(('Device activity unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_))) }
    }
    else { $warnings.Add('Device activity unavailable: missing Graph access.') }
    if (Test-GraphAccess -RequiredScopes $script:auditHistoryScopes -NoWaitOnMissingScopes) {
        try {
            $filter = [uri]::EscapeDataString('activityDateTime ge ' + $since.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))
            $ids = @($device.id, $device.azureADDeviceId | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
            $auditCandidates = [System.Collections.Generic.List[object]]::new()
            Get-GraphCollection -Uri ('https://graph.microsoft.com/v1.0/deviceManagement/auditEvents?$filter={0}' -f $filter) -OnPage {
                param($events)
                foreach ($event in $events) {
                    if (-not @($event.resources | Where-Object { [string]$_.resourceId -in $ids }).Count) { continue }
                    $result = if ([string]$event.activityResult -ieq 'success') { 'success' } elseif ([string]$event.activityResult -match '(?i)fail|error|denied|blocked|cancel') { 'failed' } else { 'unknown' }
                    $label = if ($event.activity) { [string]$event.activity } elseif ($event.displayName) { [string]$event.displayName } else { 'Intune audit event' }
                    $auditCandidates.Add([pscustomobject]@{ Time = $event.activityDateTime; Result = $result; Event = $label; Source = 'Intune audit' })
                }
            }
            foreach ($candidate in $auditCandidates) { $candidates.Add($candidate) }
        }
        catch { $warnings.Add(('Intune audit activity unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_))) }
    }
    else { $warnings.Add('Intune audit activity unavailable: missing Graph access.') }
    $rows = foreach ($candidate in $candidates) {
        $time = [datetimeoffset]::MinValue
        if (-not [datetimeoffset]::TryParse([string]$candidate.Time, [ref]$time) -or $time -lt $since -or $time -gt $now) { continue }
        [pscustomobject]@{ Timestamp = $time; Date = $time.ToLocalTime().ToString('yyyy-MM-dd HH:mm'); Result = $candidate.Result; Event = $candidate.Event; Source = $candidate.Source }
    }
    [pscustomobject]@{ Rows = @($rows | Sort-Object Timestamp -Descending); Warnings = $warnings.ToArray() }
}

function Invoke-DeviceLookup {
    <#
    .SYNOPSIS
        Loads a managed device and its basic details, then fetches selected related data on demand.
    .DESCRIPTION
        Requires explicit selection when multiple managed devices match. Initially shows only device details; sidebar actions load related data on demand or request a sync.
    .PARAMETER deviceName
        Case-insensitive hostname substring or * wildcard used to find managed devices.
    .EXAMPLE
        Invoke-DeviceLookup -DeviceName 'HOSTNAME'
    .EXAMPLE
        Get-Help Invoke-DeviceLookup -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string]$deviceName)
    Show-IntunerHeader -View ('Devices -> {0}' -f $deviceName.Trim())

    if (-not (Test-GraphAccess -RequiredScopes $script:deviceLookupScopes)) {
        return
    }

    try {
        $devices = @(Invoke-WithSpinner -Action {
            Find-IntunerLookupMatches -Collection devices -SearchTerm $deviceName -Select $script:irDeviceLookupSelect
        } | Sort-Object @{ Expression = { [string]$_.deviceName } }, @{ Expression = { [string]$_.id } })

        if ($devices.Count -eq 0) {
            Write-Host 'No matching managed devices were found.' -ForegroundColor Yellow
            if ($script:irTerminalGuiActive) { return (Read-IntunerInput -Prompt 'Press ENTER for another device: ' -SingleKey) }
            return
        }

        if ($devices.Count -gt 1) {
            $irChoices = @(for ($irIndex = 0; $irIndex -lt $devices.Count; $irIndex++) {
                $irLastSync = [DateTimeOffset]::MinValue
                $irLastSyncText = if ([DateTimeOffset]::TryParse([string]$devices[$irIndex].lastSyncDateTime, [ref]$irLastSync)) { $irLastSync.ToLocalTime().ToString('yyyy-MM-dd HH:mm') } else { 'Unavailable' }
                [pscustomobject]@{ Number = $irIndex + 1; Name = $devices[$irIndex].deviceName; OS = $devices[$irIndex].operatingSystem; Vendor = $devices[$irIndex].manufacturer; Serial = $devices[$irIndex].serialNumber; 'Last Sync' = $irLastSyncText }
            })
            Write-IntunerTable -Rows $irChoices -Property @('Number', 'Name', 'OS', 'Vendor', 'Serial', 'Last Sync') -SearchTerm $deviceName.Trim()
            while ($true) {
                $irSelection = Read-IntunerInput -Prompt 'Select a device number: ' -SingleKey:($devices.Count -le 9)
                if ($irSelection -in @('', 'ESC')) { return $irSelection }
                $irNumber = 0
                if ([int]::TryParse($irSelection, [ref]$irNumber) -and $irNumber -ge 1 -and $irNumber -le $devices.Count) {
                    $devices = @($devices[$irNumber - 1])
                    break
                }
                Write-Host 'Enter a valid device number.' -ForegroundColor Yellow
            }
        }

        foreach ($device in $devices) {
            Show-IntunerHeader -View ('Devices -> {0}' -f $device.deviceName)
            $detailWarnings = [System.Collections.Generic.List[string]]::new()
            $hardwareDetails = $null

            # Graph list responses can omit physical memory; request capacity from the individual device resource.
            try {
                if (-not (Test-GraphAccess -RequiredScopes $script:deviceLookupScopes)) { return }
                $hardwareDetails = Invoke-WithSpinner -Action {
                    $encodedDeviceId = [uri]::EscapeDataString([string]$device.id)
                    $uri = Resolve-IntunerGraphUri -Uri "https://graph.microsoft.com/v1.0/deviceManagement/managedDevices/$($encodedDeviceId)?`$select=physicalMemoryInBytes,totalStorageSpaceInBytes,freeStorageSpaceInBytes,isEncrypted,partnerReportedThreatState,deviceHealthAttestationState,deviceActionResults" -AllowGlobalTemplate
                    Set-IntunerGraphRequestContext
                    Invoke-MgGraphRequest -Method GET -Uri $uri -ErrorAction Stop
                }
            }
            catch {
                $detailWarnings.Add(('Hardware capacity details unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)))
            }

            Write-IntunerDeviceDetails -Device $device -HardwareDetails $hardwareDetails
            foreach ($warning in ($detailWarnings | Select-Object -Unique)) {
                Write-Host $warning -ForegroundColor Yellow
            }

            $policyCache = @{}
            $policyCacheIdentity = $script:irGraphCacheIdentity
            $diagnosticCache = @{}
            while ($true) {
                if ($script:irUiActive) {
                    foreach ($irAction in @(@('S', 'Sync'), @('C', 'Compliance policies'), @('P', 'Configuration policies'), @('A', 'Apps'), @('T', 'Scripts'), @('L', 'Timeline'), @('H', 'Health check'), @('X', 'Compliance troubleshooter'))) {
                        if (-not @($script:irUiActions | Where-Object { $_.Key -eq $irAction[0] }).Count) { $script:irUiActions.Add([pscustomobject]@{ Key = $irAction[0]; Text = $irAction[1] }) }
                    }
                }
                $actionChoice = Read-IntunerInput -Prompt 'Press ENTER for another device: ' -SingleKey
                if ($actionChoice -eq 'S') {
                    Invoke-ManagedDeviceSync -DeviceId $device.id
                    continue
                }
                if ($actionChoice -in @('', 'ESC')) { return $actionChoice }
                if ($actionChoice -notin @('C', 'P', 'A', 'T', 'L', 'H', 'X')) { continue }

                Show-IntunerHeader -View ('Devices -> {0}' -f $device.deviceName)
                Write-IntunerDeviceDetails -Device $device -HardwareDetails $hardwareDetails
                foreach ($warning in ($detailWarnings | Select-Object -Unique)) { Write-Host $warning -ForegroundColor Yellow }

                if ($actionChoice -eq 'H') {
                    $diagnosticDetails = $hardwareDetails
                    if ($null -eq $diagnosticDetails) { $diagnosticDetails = $device }
                    Show-IntunerDeviceHealthCheck -Device $device -ManagedDeviceDetails $diagnosticDetails -Cache $diagnosticCache
                    continue
                }
                if ($actionChoice -eq 'X') {
                    Show-IntunerComplianceTroubleshooter -Device $device -Cache $diagnosticCache
                    continue
                }

                if ($actionChoice -eq 'L') {
                    $timeline = Invoke-WithSpinner -Action { Get-IntunerDeviceTimeline -Device $device }
                    Write-IntunerBold -Text 'Device timeline - last 30 days' -ForegroundColor Cyan
                    if ($timeline.Rows.Count) { Write-IntunerTable -Rows $timeline.Rows -Property @('Date', 'Result', 'Event', 'Source') -ColorResult }
                    elseif ($timeline.Warnings.Count) { Write-Host 'Timeline activity is unavailable or incomplete; see warnings.' -ForegroundColor Yellow }
                    else { Write-Host 'No timestamped activity was reported in this period.' -ForegroundColor Yellow }
                    Write-Host 'Sync is the latest reported snapshot; audit coverage depends on retention, RBAC and matching device IDs. Compliance, app-install and Defender history are not included.' -ForegroundColor Yellow
                    Write-IntunerReportWarnings -Warnings $timeline.Warnings
                    continue
                }

                if ($actionChoice -in @('C', 'P')) {
                    $isCompliance = $actionChoice -eq 'C'
                    $policyType = if ($isCompliance) { 'Compliance policies' } else { 'Configuration policies' }
                    $statePath = if ($isCompliance) { 'deviceCompliancePolicyStates' } else { 'deviceConfigurationStates' }
                    if (-not (Test-GraphAccess -RequiredScopes @($script:deviceLookupScopes + $script:policyReportScopes | Sort-Object -Unique))) { continue }
                    if ($policyCacheIdentity -ne $script:irGraphCacheIdentity -or -not $script:irGraphCacheIdentity) {
                        $policyCache = @{}
                        $policyCacheIdentity = $script:irGraphCacheIdentity
                    }
                    try {
                        $cachedPolicy = Invoke-IntunerCache -Action Get -Cache $policyCache -Key $statePath -Identity $policyCacheIdentity
                        if ($null -eq $cachedPolicy) {
                            $policyStates = @(Invoke-WithSpinner -Action { Get-GraphCollection -Uri "https://graph.microsoft.com/v1.0/deviceManagement/managedDevices/$($device.id)/$statePath" -RetryThrottle })
                            [void](Invoke-IntunerCache -Action Set -Cache $policyCache -Key $statePath -Identity $policyCacheIdentity -Entry @{ LoadedAtUtc = [datetime]::UtcNow; States = $policyStates })
                        }
                        else {
                            Register-IntunerCachedData -LoadedAtUtc $cachedPolicy.LoadedAtUtc
                            $policyStates = @($cachedPolicy.States)
                            Write-Host 'Using policy results loaded within the last two minutes.' -ForegroundColor Yellow
                        }
                        Write-IntunerBold -Text $policyType -ForegroundColor Cyan
                        if ($policyStates.Count -gt 0) {
                            $policyRows = if ($isCompliance) {
                                @($policyStates | Group-Object -Property displayName | Sort-Object Name | ForEach-Object {
                                    [pscustomobject]@{ Name = $_.Name; State = (@($_.Group | ForEach-Object { [string]$_.state } | Sort-Object -Unique) -join ', ') }
                                })
                            }
                            else { @($policyStates | ForEach-Object { [pscustomobject]@{ Name = $_.displayName; State = $_.state } }) }
                            Write-IntunerTable -Rows $policyRows -Property @('Name', 'State')
                        }
                        else { Write-Host ('No {0} were reported for this device.' -f $policyType.ToLowerInvariant()) -ForegroundColor Yellow }
                        if (-not $isCompliance) { Write-Host 'Device-reported configuration states may not include every policy type.' -ForegroundColor Yellow }
                    }
                    catch { Write-Host ('{0} unavailable: {1}' -f $policyType, (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
                    continue
                }

                $assignmentCategory = if ($actionChoice -eq 'A') { 'Apps' } else { 'Scripts' }
                $categoryScopes = if ($actionChoice -eq 'A') { $script:appReportScopes } else { $script:scriptReportScopes }
                $requiredScopes = @(Get-IntunerAssignmentRequiredScopes -AdditionalScopes @($script:deviceReportScopes + $categoryScopes))
                if (-not (Test-GraphAccess -RequiredScopes $requiredScopes)) { continue }
                try {
                    $assignmentData = Invoke-WithSpinner -Action {
                        $data = Get-IntunerDeviceAssignments -Device $device -Category $assignmentCategory
                        if ($assignmentCategory -eq 'Apps') { Add-IntunerDeviceAppStates -Device $device -AssignmentData $data }
                        $data
                    }
                    Write-IntunerBold -Text ('{0} assignments' -f $assignmentCategory) -ForegroundColor Cyan
                    $assignmentRows = @($assignmentData.Rows | Where-Object { $_.Category -in @($assignmentCategory, $(if ($assignmentCategory -eq 'Scripts') { 'Remediations' })) })
                    if ($assignmentRows.Count -gt 0) {
                        if ($assignmentCategory -eq 'Apps') {
                            Write-IntunerTable -Rows $assignmentRows -Property @('Name', 'State', 'Context', 'Intent', 'Target', 'Evaluation') -ColorAppState
                            Write-Host 'Targets are potential assignments; state is the device-reported installation result.' -ForegroundColor Yellow
                        }
                        else { Write-IntunerTable -Rows $assignmentRows -Property @('Category', 'Name', 'Context', 'Intent', 'Target', 'Evaluation') }
                    }
                    elseif ($assignmentCategory -eq 'Apps' -and @($assignmentData.Warnings).Count -gt 0) { Write-Host 'No matching app assignments were confirmed; see warnings.' -ForegroundColor Yellow }
                    else { Write-Host ('No {0} assignments were reported for this device.' -f $assignmentCategory.ToLowerInvariant()) -ForegroundColor Yellow }
                    Write-IntunerReportWarnings -Warnings $assignmentData.Warnings
                }
                catch { Write-Host ('{0} lookup failed: {1}' -f $assignmentCategory, (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
            }
        }
    }
    catch [Intuner.NavigationException] { throw }
    catch {
        Write-Host ('Device search failed for {0}: {1}' -f $deviceName, $_.Exception.Message) -ForegroundColor Red
        if ($script:irTerminalGuiActive) { return (Read-IntunerInput -Prompt 'Press ENTER to return: ' -SingleKey) }
    }
}

function Invoke-ManagedDeviceSync {
    <#
    .SYNOPSIS
        Requests an Intune device sync only when the active Graph context has its privileged scope.
    .DESCRIPTION
        Requests an Intune device sync only when the active Graph context has its privileged scope. Appends timestamped acceptance or failure feedback; acceptance does not mean the device has completed its sync.
    .PARAMETER deviceId
        Loaded managed-device identifier used for the user-triggered sync action.
    .EXAMPLE
        Invoke-ManagedDeviceSync -DeviceId 'MANAGED-DEVICE-ID'
    .EXAMPLE
        Get-Help Invoke-ManagedDeviceSync -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string]$deviceId)

    if (-not (Test-GraphAccess -RequiredScopes $script:deviceSyncScopes)) {
        Write-Host ('[{0}] Sync not sent: required Graph access is unavailable.' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')) -ForegroundColor Yellow
        return
    }

    try {
        Invoke-WithSpinner -Action {
            $encodedDeviceId = [uri]::EscapeDataString($deviceId)
            $uri = Resolve-IntunerGraphUri -Uri "https://graph.microsoft.com/v1.0/deviceManagement/managedDevices/$encodedDeviceId/syncDevice" -AllowGlobalTemplate
            Set-IntunerGraphRequestContext
            Invoke-MgGraphRequest -Method POST -Uri $uri -ErrorAction Stop | Out-Null
        }
        Write-Host ('[{0}] Sync request accepted by Graph; device completion is not yet confirmed.' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')) -ForegroundColor Green
    }
    catch {
        $errorDetail = Get-GraphErrorDetail -ErrorRecord $_
        if ($_.Exception.Message -match '(?i)\b403\b|forbidden' -or $errorDetail -match '(?i)\b403\b|forbidden') {
            Write-Host ('[{0}] Sync request denied: {1}. Confirm Intune RBAC includes Remote tasks > Sync devices and the assigned scope covers this device.' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'), $errorDetail) -ForegroundColor Yellow
        }
        else {
            Write-Host ('[{0}] Sync request failed: {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'), $errorDetail) -ForegroundColor Red
        }
    }
}

function Show-IntunerLookupSummary {
    <#
    .SYNOPSIS
        Shows user account counts or Intune-managed device counts by platform.
    .DESCRIPTION
        Uses server-side directory counts for users and a paginated Intune managed-device inventory for devices. Device totals and platform percentages exclude Entra-only device registrations. Missing permissions or query errors leave search available without inventing zero totals.
    .PARAMETER collection
        Lookup inventory to summarize: directory users or Intune-managed devices.
    .EXAMPLE
        Show-IntunerLookupSummary -Collection users
    .EXAMPLE
        Show-IntunerLookupSummary -Collection devices
    .NOTES
        Requires User.Read.All for users or DeviceManagementManagedDevices.Read.All for devices.
    .LINK
        https://learn.microsoft.com/graph/aad-advanced-queries
    #>
    param([Parameter(Mandatory)][ValidateSet('users', 'devices')][string]$collection)

    $irScope = if ($collection -eq 'users') { 'User.Read.All' } else { 'DeviceManagementManagedDevices.Read.All' }
    if (-not (Test-GraphAccess -RequiredScopes @($irScope) -NoWaitOnMissingScopes)) {
        Write-Host 'Lookup totals are unavailable; lookup remains available with its own required permissions.' -ForegroundColor Yellow
        Write-Host
        return
    }
    try {
        if ($collection -eq 'devices') {
            $irDevices = @(Invoke-WithSpinner -Action {
                Get-IntunerLookupInventory -Collection devices -Select $script:irDeviceLookupSelect
            })
            Write-IntunerCountHeader -ItemName 'devices' -ShortPercent
            Write-IntunerReportCount -Label 'All managed devices' -Count $irDevices.Count -Total $irDevices.Count -Bold
            $irPlatforms = @($irDevices | Group-Object -Property {
                if ([string]::IsNullOrWhiteSpace([string]$_.operatingSystem)) { 'Unknown' }
                else { ([string]$_.operatingSystem).Trim() }
            } | Sort-Object @{ Expression = { $_.Count }; Descending = $true }, @{ Expression = { [string]$_.Name } })
            foreach ($irPlatform in $irPlatforms) {
                Write-IntunerReportCount -Label $irPlatform.Name -Count $irPlatform.Count -Total $irDevices.Count
            }
            Write-Host
            return
        }
        $irCachedCounts = Invoke-IntunerCache -Action Get -Cache $script:irLookupSummaryCache -Key $collection
        if ($null -ne $irCachedCounts) {
            Register-IntunerCachedData -LoadedAtUtc $irCachedCounts.LoadedAtUtc
            $irCounts = $irCachedCounts.Counts
        }
        else {
            $irCounts = Invoke-WithSpinner -Action {
            $irResults = @{}
            foreach ($irState in @('All', 'Enabled', 'Disabled')) {
                $irUri = 'https://graph.microsoft.com/v1.0/{0}/$count' -f $collection
                if ($irState -ne 'All') {
                    $irEnabled = if ($irState -eq 'Enabled') { 'true' } else { 'false' }
                    $irUri += '?$filter=' + [uri]::EscapeDataString('accountEnabled eq ' + $irEnabled)
                }
                Set-IntunerGraphRequestContext
                $irResponse = Invoke-MgGraphRequest -Method GET -Uri (Resolve-IntunerGraphUri -Uri $irUri -AllowGlobalTemplate) -Headers @{ ConsistencyLevel = 'eventual' } -OutputType PSObject -ErrorAction Stop
                $irCount = 0
                if (-not [int]::TryParse([string]$irResponse, [ref]$irCount) -or $irCount -lt 0) {
                    throw ('Graph returned an invalid {0} count.' -f $irState.ToLowerInvariant())
                }
                $irResults[$irState] = $irCount
            }
            return $irResults
            }
            [void](Invoke-IntunerCache -Action Set -Cache $script:irLookupSummaryCache -Key $collection -Entry @{ LoadedAtUtc = [datetime]::UtcNow; Counts = $irCounts })
        }
        Write-IntunerCountHeader -ItemName $collection -ShortPercent
        Write-IntunerReportCount -Label ('All {0}' -f $collection) -Count $irCounts.All -Total $irCounts.All -Bold
        Write-IntunerReportCount -Label ('Enabled {0}' -f $collection) -Count $irCounts.Enabled -Total $irCounts.All -Color Green
        Write-IntunerReportCount -Label ('Disabled {0}' -f $collection) -Count $irCounts.Disabled -Total $irCounts.All -Color Yellow
        if ($irCounts.All -ne ($irCounts.Enabled + $irCounts.Disabled)) {
            Write-Host 'Directory counts do not reconcile; account status may be unknown or the directory snapshot may be changing.' -ForegroundColor Yellow
        }
    }
    catch {
        $irInventory = if ($collection -eq 'devices') { 'Intune-managed device' } else { 'Directory' }
        Write-Host ('{0} totals are unavailable: {1}' -f $irInventory, $_.Exception.Message) -ForegroundColor Yellow
    }
    Write-Host
}

function Show-DeviceLookupMenu {
    <#
    .SYNOPSIS
        Repeats hostname lookups until the user chooses to return to the main menu.
    .DESCRIPTION
        Repeats hostname lookups until the user chooses to return to the main menu. At the hostname prompt, ENTER or ESC returns to the main menu; enter !refresh to clear device and assignment caches.
    .EXAMPLE
        Show-DeviceLookupMenu
    .EXAMPLE
        Get-Help Show-DeviceLookupMenu -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    while ($true) {
        Show-IntunerHeader -View 'Devices'
        $deviceName = Read-IntunerInput -Prompt 'Enter hostname or part of hostname (* = wildcard): '
        if ([string]::IsNullOrWhiteSpace($deviceName) -or $deviceName -eq 'ESC') {
            return
        }
        if ($deviceName -ceq '!refresh') {
            $script:irLookupInventoryCache.Remove('devices')
            $script:irLookupSummaryCache.Remove('devices')
            $script:irDeviceAssignmentCategorySnapshots = @{}
            $script:irDeviceMembershipCache = $null
            $script:irDeviceAppStateCache = $null
            continue
        }

        $lookupResult = Invoke-DeviceLookup -DeviceName $deviceName.Trim()
        if ($lookupResult -eq 'ESC') {
            return
        }
    }
}
