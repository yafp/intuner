#requires -Version 7.6

# User lookup and related device associations.

function Get-IntunerLicenseReference {
    <#
    .SYNOPSIS
        Retrieves Microsoft's public license and service-plan name reference.
    .DESCRIPTION
        Downloads the published CSV without sending tenant data, validates its columns, and caches it for the current process.
    .EXAMPLE
        Get-IntunerLicenseReference
    .EXAMPLE
        Get-Help Get-IntunerLicenseReference -Full
    .NOTES
        The reference is maintained by Microsoft and may not include every license or plan.
    .LINK
        https://learn.microsoft.com/entra/identity/users/licensing-service-plan-reference
    #>
    if ($null -ne $script:irLicenseReference) {
        if ($null -ne $script:irLicenseReferenceLoadedAtUtc) { Register-IntunerCachedData -LoadedAtUtc $script:irLicenseReferenceLoadedAtUtc }
        return $script:irLicenseReference
    }
    $startedAtUtc = [datetime]::UtcNow
    $uri = 'https://download.microsoft.com/download/e/3/e/e3e9faf2-f28b-490a-9ada-c6089a1fc5b0/Product%20names%20and%20service%20plan%20identifiers%20for%20licensing.csv'
    $response = Invoke-WebRequest -Uri $uri -UseBasicParsing -TimeoutSec 20 -ErrorAction Stop
    $content = if ($response.Content -is [byte[]]) { [System.Text.Encoding]::UTF8.GetString($response.Content) } else { [string]$response.Content }
    $reference = @($content.TrimStart([char]0xfeff) | ConvertFrom-Csv)
    if ($reference.Count -eq 0) { throw 'Microsoft license reference is empty.' }
    foreach ($column in @('Product_Display_Name', 'String_Id', 'GUID', 'Service_Plan_Name', 'Service_Plan_Id', 'Service_Plans_Included_Friendly_Names')) {
        if ($column -notin $reference[0].PSObject.Properties.Name) { throw ('Microsoft license reference is missing column {0}.' -f $column) }
    }
    $script:irLicenseReference = $reference
    $script:irLicenseReferenceLoadedAtUtc = $startedAtUtc
    return $script:irLicenseReference
}

function Get-IntunerUserDevices {
    <#
    .SYNOPSIS
        Retrieves devices associated with one user across all platforms.
    .DESCRIPTION
        Combines permitted Intune and Entra association sources. Skips sources whose device-read scope is missing and returns a scope warning. Joins Entra deviceId to Intune azureADDeviceId, never by display name. Source failures remain visible as warnings.
    .PARAMETER user
        Selected Graph user with id and userPrincipalName properties.
    .EXAMPLE
        Get-IntunerUserDevices -User @{ id = 'USER-ID'; userPrincipalName = 'user@example.com' }
    .EXAMPLE
        Get-Help Get-IntunerUserDevices -Full
    .NOTES
        Caller checks User.Read.All and connection. Device.Read.All and managed-device read access are optional, independently checked before their source queries. Association does not prove recent device usage.
    .LINK
        https://learn.microsoft.com/graph/api/user-list-owneddevices
    #>
    param([Parameter(Mandatory)][object]$user)
    $userId = [uri]::EscapeDataString([string]$user.id)
    $warnings = [System.Collections.Generic.List[string]]::new()
    $managed = @{}
    $directoryLinks = @{}
    $grantedScopes = @((Get-MgContext).Scopes)
    $select = 'id,deviceName,serialNumber,operatingSystem,model,complianceState,lastSyncDateTime,azureADDeviceId,userId,userPrincipalName'
    $managedSources = @(
        "https://graph.microsoft.com/v1.0/users/$userId/managedDevices?`$select=$select",
        ('https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?$select={0}' -f $select)
    )
    if (-not (Test-IntunerGraphScope -RequiredScope 'DeviceManagementManagedDevices.Read.All' -GrantedScopes $grantedScopes)) {
        $warnings.Add('Intune device data unavailable: missing scope DeviceManagementManagedDevices.Read.All.')
        $managedSources = @()
    }
    foreach ($source in $managedSources) {
        try {
            $isUserRelationship = $source.StartsWith("https://graph.microsoft.com/v1.0/users/$userId/")
            $sourceDevices = if ($isUserRelationship) { @(Get-GraphCollection -Uri $source) } else { @(Get-IntunerLookupInventory -Collection devices -Select $select) }
            foreach ($device in $sourceDevices) {
                # Intune rejects identity OR filters; match only this user's inventory records locally.
                if ($isUserRelationship -or ($user.id -and $device.userId -ieq $user.id) -or ($user.userPrincipalName -and $device.userPrincipalName -ieq $user.userPrincipalName)) { $managed[[string]$device.id] = $device }
            }
        }
        catch {
            $detail = Get-GraphErrorDetail -ErrorRecord $_
            if ($source -like '*/users/*/managedDevices*' -and $detail -match '(?i)ResourceNotFound|\b404\b') { $warnings.Add('Intune user-device relationship not found; associated-device coverage may be incomplete.') }
            else { $warnings.Add(('Intune device association source unavailable: {0}' -f $detail)) }
        }
    }
    $relationships = @('ownedDevices', 'registeredDevices')
    if (-not (Test-IntunerGraphScope -RequiredScope 'Device.Read.All' -GrantedScopes $grantedScopes)) {
        $warnings.Add('Entra owned/registered device data unavailable: missing scope Device.Read.All.')
        $relationships = @()
    }
    foreach ($relationship in $relationships) {
        try {
            foreach ($device in @(Get-GraphCollection -Uri "https://graph.microsoft.com/v1.0/users/$userId/$relationship")) {
                if ($device.'@odata.type' -and $device.'@odata.type' -ne '#microsoft.graph.device') { continue }
                $key = if ($device.deviceId) { [string]$device.deviceId } else { 'directory:' + [string]$device.id }
                if (-not $directoryLinks.ContainsKey($key)) { $directoryLinks[$key] = @{ Device = $device; Relations = [System.Collections.Generic.List[string]]::new() } }
                if ($relationship -notin $directoryLinks[$key].Relations) { $directoryLinks[$key].Relations.Add($relationship) }
            }
        }
        catch { $warnings.Add(('{0} unavailable: {1}' -f $relationship, (Get-GraphErrorDetail -ErrorRecord $_))) }
    }
    $rows = [System.Collections.Generic.List[object]]::new()
    $linked = @{}
    foreach ($device in $managed.Values) {
        $relations = @('Intune user')
        $key = [string]$device.azureADDeviceId
        if ($key -and $directoryLinks.ContainsKey($key)) { $relations += $directoryLinks[$key].Relations.ToArray(); $linked[$key] = $true }
        $rows.Add([pscustomobject]@{ Name = $device.deviceName; Serial = $device.serialNumber; OS = $device.operatingSystem; Relationship = $relations -join ', '; Management = 'Intune'; Compliance = $device.complianceState; LastSync = $device.lastSyncDateTime; Id = $device.id })
    }
    foreach ($key in $directoryLinks.Keys) {
        if ($linked.ContainsKey($key)) { continue }
        $entry = $directoryLinks[$key]
        $rows.Add([pscustomobject]@{ Name = $(if ($entry.Device.displayName) { $entry.Device.displayName } else { $entry.Device.id }); Serial = ''; OS = $entry.Device.operatingSystem; Relationship = $entry.Relations -join ', '; Management = 'Entra association only'; Compliance = 'Not available'; LastSync = ''; Id = $entry.Device.id })
    }
    [pscustomobject]@{ Rows = @($rows.ToArray() | Sort-Object @{ Expression = { [string]$_.Name } }, @{ Expression = { [string]$_.Id } }); Warnings = $warnings.ToArray() }
}

function Invoke-UserLookup {
    <#
    .SYNOPSIS
        Looks up a user and loads related devices or licenses on demand.
    .DESCRIPTION
        Searches substrings of names, logins, mail aliases, email addresses, department, office, company and job title with User.Read.All. Requires explicit selection when multiple users match. Shows the profile in Default View; D loads associated devices and L loads license details, each in its own persistent tab.
    .PARAMETER identity
        Case-insensitive substring of a name, login alias, UPN, email address, department, office, company or job title.
    .EXAMPLE
        Invoke-UserLookup -Identity 'fpk'
    .EXAMPLE
        Get-Help Invoke-UserLookup -Full
    .NOTES
        ENTER starts another lookup; ESC returns to Main Menu. No Graph sign-in or additional consent is initiated.
    .LINK
        https://learn.microsoft.com/graph/api/user-list
    #>
    param([Parameter(Mandatory)][string]$identity)
    Show-IntunerHeader -View ('Users -> {0}' -f $identity.Trim())
    if (-not (Test-GraphAccess -RequiredScopes $script:userLookupScopes)) { return }
    $select = 'id,displayName,userPrincipalName,mail,mailNickname,accountEnabled,userType,jobTitle,department,companyName,officeLocation,mobilePhone,businessPhones,usageLocation,onPremisesSyncEnabled,assignedLicenses'
    try {
        $users = @(Invoke-WithSpinner -Action { Find-IntunerLookupMatches -Collection users -SearchTerm $identity -Select $select } | Sort-Object @{ Expression = { [string]$_.displayName } }, @{ Expression = { [string]$_.userPrincipalName } })
        if ($users.Count -eq 0) {
            Write-Host 'No matching users were found.' -ForegroundColor Yellow
            return (Read-IntunerInput -Prompt 'Press ENTER for another user lookup: ' -SingleKey)
        }
        $user = $users[0]
        if ($users.Count -gt 1) {
            $choices = @(for ($index = 0; $index -lt $users.Count; $index++) {
                $irAccountState = if ($null -eq $users[$index].accountEnabled) { 'unknown' } elseif ($users[$index].accountEnabled) { 'enabled' } else { 'disabled' }
                [pscustomobject]@{ Number = $index + 1; Name = $users[$index].displayName; UPN = $users[$index].userPrincipalName; State = $irAccountState }
            })
            Write-IntunerSearchMatch -Rows $choices -SearchTerm $identity
            while ($true) {
                $singleDigitSelection = $users.Count -le 9
                $selectionPrompt = 'Select a user number: '
                $choice = Read-IntunerInput -Prompt $selectionPrompt -SingleKey:$singleDigitSelection
                if ($choice -in @('', 'ESC')) { return $choice }
                $number = 0
                if ([int]::TryParse($choice, [ref]$number) -and $number -ge 1 -and $number -le $users.Count) { $user = $users[$number - 1]; break }
                Write-Host 'Enter a valid user number.' -ForegroundColor Yellow
            }
        }
        $renderUserProfile = {
            $profile = @(
                @{ Property = 'Name'; Value = $user.displayName }, @{ Property = 'UPN'; Value = $user.userPrincipalName },
                @{ Property = 'Email'; Value = $user.mail }, @{ Property = 'User ID'; Value = $user.id },
                @{ Property = 'Account enabled'; Value = $user.accountEnabled }, @{ Property = 'User type'; Value = $user.userType },
                @{ Property = 'Job title'; Value = $user.jobTitle }, @{ Property = 'Department'; Value = $user.department },
                @{ Property = 'Company'; Value = $user.companyName }, @{ Property = 'Office'; Value = $user.officeLocation },
                @{ Property = 'Phone'; Value = (@($user.businessPhones) + @($user.mobilePhone) | Where-Object { $_ }) -join ', ' },
                @{ Property = 'Usage location'; Value = $user.usageLocation }, @{ Property = 'Directory synced'; Value = $user.onPremisesSyncEnabled },
                @{ Property = 'Assigned licenses'; Value = @($user.assignedLicenses | Where-Object { $null -ne $_ }).Count }
            ) | ForEach-Object { [pscustomobject]$_ }
            Write-IntunerTable -Rows $profile -Property @('Property', 'Value') -HighlightFalseValue -TabTitle 'Profile'
            Write-Host
        }
        $detailCache = @{}
        $actionResults = [ordered]@{}
        $selectedActionTab = 'Profile'
        while ($true) {
            Show-IntunerHeader -View ('Users -> {0}' -f $user.userPrincipalName)
            if ($script:irUiActive) {
                foreach ($irAction in @(@('D', 'Devices'), @('L', 'Licenses'))) {
                    if (-not @($script:irUiActions | Where-Object { $_.Key -eq $irAction[0] }).Count) { $script:irUiActions.Add([pscustomobject]@{ Key = $irAction[0]; Text = $irAction[1] }) }
                }
            }
            & $renderUserProfile
            foreach ($resultName in @($actionResults.Keys)) {
                $result = $actionResults[$resultName]
                if ($result.Warnings.Count -gt 0) { Write-IntunerBold -Text $result.Caption -ForegroundColor Cyan }
                $displayRows = @($result.Rows)
                $displayProperties = @($result.Property)
                Write-IntunerTable -Rows $displayRows -Property $displayProperties -TabTitle $resultName -EmptyMessage $result.EmptyMessage
                foreach ($warning in $result.Warnings) { Write-Host $warning -ForegroundColor Yellow }
                if ($result.Warnings.Count -gt 0) { Write-Host }
            }
            $script:irUiSelectedTab = $selectedActionTab
            $action = Read-IntunerInput -Prompt 'Press ENTER for another user: ' -SingleKey
            if ($action -in @('', 'ESC')) { return $action }
            if ($action -notin @('D', 'L')) { continue }

            if ($action -eq 'D') {
                if (-not (Test-GraphAccess -RequiredScopes $script:userLookupScopes)) { continue }
                try {
                    $detailCacheIdentity = [string]$script:irGraphCacheIdentity
                    $startedAtUtc = [datetime]::UtcNow
                    $cachedDevices = Invoke-IntunerCache -Action Get -Cache $detailCache -Key 'Devices' -Identity $detailCacheIdentity
                    if ($null -ne $cachedDevices) {
                        Register-IntunerCachedData -LoadedAtUtc $cachedDevices.LoadedAtUtc
                        $data = $cachedDevices.Data
                    }
                    else {
                        $data = Invoke-WithSpinner -Action { Get-IntunerUserDevices -User $user }
                        if ($data.Warnings.Count -eq 0) {
                            [void](Invoke-IntunerCache -Action Set -Cache $detailCache -Key 'Devices' -Identity $detailCacheIdentity -Entry @{ LoadedAtUtc = $startedAtUtc; Data = $data })
                        }
                    }
                    $deviceSummary = if ($data.Warnings.Count -gt 0) { 'Associated devices: {0} returned (incomplete; see warnings)' -f $data.Rows.Count }
                    else { 'Associated devices: {0}' -f $data.Rows.Count }
                    $actionResults['Devices'] = @{
                        Caption = $deviceSummary
                        Rows = @($data.Rows)
                        Property = @('Name', 'Serial', 'OS', 'Relationship', 'Management', 'Compliance', 'LastSync')
                        EmptyMessage = if ($data.Warnings.Count -gt 0) { 'Device associations are incomplete; see warnings in Diagnostics.' } else { 'No associated devices were found.' }
                        Warnings = @($data.Warnings)
                    }
                }
                catch {
                    $actionResults['Devices'] = @{
                        Caption = 'Associated devices unavailable'
                        Rows = @()
                        Property = @('Name', 'Serial', 'OS', 'Relationship', 'Management', 'Compliance', 'LastSync')
                        EmptyMessage = 'Device association data is unavailable.'
                        Warnings = @(('Additional device data unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)))
                    }
                }
                $selectedActionTab = 'Devices'
                continue
            }

            if (-not (Test-GraphAccess -RequiredScopes $script:userLookupScopes)) { continue }
            if (Test-IntunerApplicationAuth -Context (Get-MgContext)) {
                $actionResults['Licenses'] = @{
                    Caption = 'Licenses unavailable'
                    Rows = @()
                    Property = @('License', 'Service plan', 'Status')
                    EmptyMessage = 'License details require a verifiable delegated session.'
                    Warnings = @('Microsoft Graph does not support application permissions for this request.')
                }
                $selectedActionTab = 'Licenses'
                continue
            }
            try {
                $detailCacheIdentity = [string]$script:irGraphCacheIdentity
                $licenseUri = 'https://graph.microsoft.com/v1.0/users/{0}/licenseDetails?$select=skuPartNumber,skuId,servicePlans' -f [uri]::EscapeDataString([string]$user.id)
                $startedAtUtc = [datetime]::UtcNow
                $cachedLicenses = Invoke-IntunerCache -Action Get -Cache $detailCache -Key 'Licenses' -Identity $detailCacheIdentity
                if ($null -ne $cachedLicenses) {
                    Register-IntunerCachedData -LoadedAtUtc $cachedLicenses.LoadedAtUtc
                    $licenseDetails = @($cachedLicenses.Data)
                }
                else {
                    $licenseDetails = @(Invoke-WithSpinner -Action { Get-GraphCollection -Uri $licenseUri })
                    [void](Invoke-IntunerCache -Action Set -Cache $detailCache -Key 'Licenses' -Identity $detailCacheIdentity -Entry @{ LoadedAtUtc = $startedAtUtc; Data = $licenseDetails })
                }
                $licenseReference = @()
                $referenceError = ''
                if ($licenseDetails.Count -gt 0) {
                    try { $licenseReference = @(Invoke-WithSpinner -Action { Get-IntunerLicenseReference }) }
                    catch { $referenceError = $_.Exception.Message }
                }
                $unresolvedNames = $false
                $licenseRows = @(
                    foreach ($license in $licenseDetails) {
                        $skuRows = @()
                        if ($license.skuId) { $skuRows = @($licenseReference | Where-Object { $_.GUID -ieq [string]$license.skuId }) }
                        if ($skuRows.Count -eq 0 -and $license.skuPartNumber) { $skuRows = @($licenseReference | Where-Object { $_.String_Id -ieq [string]$license.skuPartNumber -and (-not $license.skuId -or [string]::IsNullOrWhiteSpace([string]$_.GUID)) }) }
                        $productNames = @($skuRows | ForEach-Object { $_.Product_Display_Name } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique)
                        $skuIdentifier = if ($license.skuPartNumber) { [string]$license.skuPartNumber } elseif ($license.skuId) { [string]$license.skuId } else { 'not reported' }
                        $licenseName = if ($productNames.Count -eq 1) { $productNames[0] } else { $unresolvedNames = $true; 'Unknown product (SKU: {0})' -f $skuIdentifier }
                        $plans = @($license.servicePlans | Where-Object { $null -ne $_ })
                        if ($plans.Count -eq 0) { [pscustomobject]@{ License = $licenseName; 'Service plan' = 'None reported'; Status = '' } }
                        foreach ($plan in $plans) {
                            $planRows = @()
                            if ($plan.servicePlanId) { $planRows = @($skuRows | Where-Object { $_.Service_Plan_Id -ieq [string]$plan.servicePlanId }) }
                            if ($planRows.Count -eq 0 -and $plan.servicePlanName) { $planRows = @($skuRows | Where-Object { $_.Service_Plan_Name -ieq [string]$plan.servicePlanName -and (-not $plan.servicePlanId -or [string]::IsNullOrWhiteSpace([string]$_.Service_Plan_Id)) }) }
                            $planNames = @($planRows | ForEach-Object { $_.Service_Plans_Included_Friendly_Names } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique)
                            $planIdentifier = if ($plan.servicePlanName) { [string]$plan.servicePlanName } elseif ($plan.servicePlanId) { [string]$plan.servicePlanId } else { 'not reported' }
                            $planName = if ($planNames.Count -eq 1) { $planNames[0] } else { $unresolvedNames = $true; 'Unknown service (plan: {0})' -f $planIdentifier }
                            [pscustomobject]@{ License = $licenseName; 'Service plan' = $planName; Status = $plan.provisioningStatus }
                        }
                    }
                )
                $licenseWarnings = @()
                if ($referenceError) { $licenseWarnings += 'Microsoft license name reference unavailable: {0}' -f $referenceError }
                elseif ($unresolvedNames) { $licenseWarnings += 'Some license or service names are not uniquely available in Microsoft''s reference; identifiers are shown for those entries.' }
                $actionResults['Licenses'] = @{
                    Caption = 'Licenses: {0}' -f $licenseDetails.Count
                    Rows = @($licenseRows)
                    Property = @('License', 'Service plan', 'Status')
                    EmptyMessage = if ($licenseDetails.Count -eq 0) { 'No licenses are assigned to this user.' } else { 'No license detail rows were returned.' }
                    Warnings = $licenseWarnings
                }
            }
            catch {
                $actionResults['Licenses'] = @{
                    Caption = 'License details unavailable'
                    Rows = @()
                    Property = @('License', 'Service plan', 'Status')
                    EmptyMessage = 'License details are unavailable.'
                    Warnings = @(('License details unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)))
                }
            }
            $selectedActionTab = 'Licenses'
        }
    }
    catch [Intuner.NavigationException] { throw }
    catch { Write-Host ('User lookup failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
    Read-IntunerInput -Prompt 'Press ENTER for another user lookup: ' -SingleKey
}

function Show-UserLookupMenu {
    <#
    .SYNOPSIS
        Offers repeated lookups by user initials or identity.
    .DESCRIPTION
        Searches with optional * wildcards. Ctrl+R or the Reload action clears the cached user inventory; the next search retrieves fresh data.
    .EXAMPLE
        Show-UserLookupMenu
    .EXAMPLE
        Get-Help Show-UserLookupMenu -Full
    .NOTES
        Graph permissions are checked inside Invoke-UserLookup before querying.
    .LINK
        https://learn.microsoft.com/graph/api/user-list
    #>
    while ($true) {
        Show-IntunerHeader -View 'Users'
        $script:irUiActions.Add([pscustomobject]@{ Key = 'R'; Text = 'Reload' })
        $identity = Read-IntunerInput -Prompt 'Search user (* = wildcard; Ctrl+R = reload): '
        if ([string]::IsNullOrWhiteSpace($identity) -or $identity -eq 'ESC') { return }
        if ($identity -ceq ([string][char]1 + 'RELOAD')) { $script:irLookupInventoryCache.Remove('users'); $script:irLookupSummaryCache.Remove('users'); continue }
        if ((Invoke-UserLookup -Identity $identity.Trim()) -eq 'ESC') { return }
    }
}
