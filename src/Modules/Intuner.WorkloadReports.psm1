#requires -Version 7.6

function Get-CompliancePolicyPlatform {
    <#
    .SYNOPSIS
        Maps Graph's concrete compliance-policy type to the report's platform names.
    .DESCRIPTION
        Maps Graph's concrete compliance-policy type to the report's platform names.
    .PARAMETER policy
        Graph compliance-policy object to classify by concrete type.
    .EXAMPLE
        Get-CompliancePolicyPlatform -Policy @{ '@odata.type' = '#microsoft.graph.windows10CompliancePolicy' }
    .EXAMPLE
        Get-Help Get-CompliancePolicyPlatform -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][object]$policy)

    $typeName = '{0} {1}' -f $policy.'@odata.type', $policy.platformType
    switch -Regex ($typeName) {
        'windows' { return 'Windows' }
        'ios' { return 'iOS' }
        'android' { return 'Android' }
        'macos' { return 'macOS' }
        'linux' { return 'Linux' }
    }

    return 'Unknown'
}

function Show-RemediationsOverviewReport {
    <#
    .SYNOPSIS
        Shows all Windows remediation packages and whether they have assignments.
    .DESCRIPTION
        Shows all Windows remediation packages and whether they have assignments. Checks Graph access before queries, fetches current data with the shared spinner, and offers reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-RemediationsOverviewReport }
    .EXAMPLE
        Get-Help Show-RemediationsOverviewReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    if (-not (Test-GraphAccess -RequiredScopes $script:scriptReportScopes)) { return }
    Show-IntunerHeader -View 'Reports -> Scripts -> Remediations -> Windows'
    try {
        $data = Invoke-WithSpinner -Action {
            [pscustomobject]@{
                Packages = @(Get-IntunerAssignedObjects -CollectionUri 'https://graph.microsoft.com/beta/deviceManagement/deviceHealthScripts' | Where-Object { $_.Item.deviceHealthScriptType -ne 'managedInstallerScript' })
            }
        }
        $total = $data.Packages.Count
        $linked = @($data.Packages | Where-Object { -not $_.Error -and $_.Assignments.Count -gt 0 }).Count
        $unlinked = @($data.Packages | Where-Object { -not $_.Error -and $_.Assignments.Count -eq 0 }).Count
        $unavailable = @($data.Packages | Where-Object Error).Count
        Write-IntunerCountHeader -ItemName 'remediations' -ShortPercent
        Write-IntunerReportCount -Label 'Remediations overall' -Count $total -Total $total -Bold
        Write-IntunerReportCount -Label 'Linked remediations' -Count $linked -Total $total -Color Green
        Write-IntunerReportCount -Label 'Unlinked remediations' -Count $unlinked -Total $total -Color Yellow
        Write-IntunerReportCount -Label 'Remediation assignments unavailable' -Count $unavailable -Total $total -Color Yellow
        Write-Host
        Write-Host 'Notice: Microsoft currently supports up to 200 remediation scripts.' -ForegroundColor $(if ($total -ge 180) { 'Red' } else { 'Yellow' })
        $irUnlinkedRows = @($data.Packages | Where-Object { -not $_.Error -and $_.Assignments.Count -eq 0 } | ForEach-Object {
            [pscustomobject]@{ Name = $_.Item.displayName; Id = $_.Item.id }
        } | Sort-Object @{ Expression = { [string]$_.Name } }, @{ Expression = { [string]$_.Id } })
        Wait-IntunerReport -ReturnMenu 'Script Reports' -UnlinkedRows $irUnlinkedRows
        return
    }
    catch {
        Write-Host ('Remediations Overview failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red
    }
    Wait-IntunerReport -ReturnMenu 'Script Reports'
}

function Show-RemediationFailuresReport {
    <#
    .SYNOPSIS
        Reports current remediation execution failures, as requested, without inventing history.
    .DESCRIPTION
        Reports current remediation execution failures, as requested, without inventing history. Checks Graph access before queries, fetches current data with the shared spinner, and offers reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-RemediationFailuresReport }
    .EXAMPLE
        Get-Help Show-RemediationFailuresReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change. Reports current remediationFailed/scriptError states, not historical repeating failures.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    if (-not (Test-GraphAccess -RequiredScopes $script:scriptReportScopes)) { return }
    Show-IntunerHeader -View 'Reports -> Scripts -> Remediation failures -> Windows'
    try {
        $data = Invoke-WithSpinner -Action {
            $packages = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/beta/deviceManagement/deviceHealthScripts?$select=id,displayName,deviceHealthScriptType' | Where-Object { $_.deviceHealthScriptType -ne 'managedInstallerScript' })
            $requests = @(foreach ($package in $packages) { @{ Id = [string]$package.id; Name = [string]$package.displayName; Url = ('/deviceManagement/deviceHealthScripts/{0}/deviceRunStates?$select=id,remediationState' -f [uri]::EscapeDataString([string]$package.id)) } })
            $stateResults = @(Get-IntunerBatchCollections -Collections $requests)
            $stateIndex = @{}
            foreach ($result in $stateResults) { $stateIndex[[string]$result.Request.Id] = $result }
            $rows = foreach ($package in $packages) {
                $result = $stateIndex[[string]$package.id]
                $errorMessage = if ($null -eq $result) { 'Missing batch response' } elseif ($result.Errors.Count) { $result.Errors -join '; ' } else { $null }
                $states = if ($errorMessage) { @() } else { $result.Items.ToArray() }
                if (-not $errorMessage -and (-not (Test-IntunerGraphFields -Records $states -Fields @('remediationState')) -or
                    @($states | Where-Object { $_.remediationState -notin @('skipped', 'success', 'remediationFailed', 'scriptError') }).Count)) {
                    $errorMessage = 'Data unavailable: remediation state is missing or unrecognized.'
                }
                [pscustomobject]@{ Name = $package.displayName; Failures = @($states | Where-Object { $_.remediationState -in @('remediationFailed', 'scriptError') }).Count; Results = $states.Count; Error = $errorMessage }
            }
            [pscustomobject]@{ Rows = @($rows) }
        }
        $failureRows = foreach ($row in @($data.Rows | Where-Object { $_.Error -or $_.Failures -gt 0 } | Sort-Object -Property @{ Expression = 'Failures'; Descending = $true }, Name)) {
            [pscustomobject]@{ Remediation = $row.Name; FailedDevices = if ($row.Error) { 'Unavailable' } else { $row.Failures }; Errors = $row.Error }
        }
        Write-IntunerTable -Rows @($failureRows) -Property @('Remediation', 'FailedDevices', 'Errors') -TabTitle 'Remediation failures'
        Write-Host 'Latest remediation results only; repeating execution history is not evaluated.' -ForegroundColor Yellow
    }
    catch { Write-Host ('Remediation Failures failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
    Wait-IntunerReport -ReturnMenu 'Script Reports'
}

function Show-PlatformScriptsOverviewReport {
    <#
    .SYNOPSIS
        Splits Windows platform scripts by assignment and latest device execution errors.
    .DESCRIPTION
        Splits Windows platform scripts by assignment and latest device execution errors. Checks Graph access before queries, fetches current data with the shared spinner, and offers reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-PlatformScriptsOverviewReport }
    .EXAMPLE
        Get-Help Show-PlatformScriptsOverviewReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    if (-not (Test-GraphAccess -RequiredScopes $script:scriptReportScopes)) { return }
    Show-IntunerHeader -View 'Reports -> Scripts -> Platform scripts -> Windows'
    try {
        $data = Invoke-WithSpinner -Action {
            $entries = @(Get-IntunerAssignedObjects -CollectionUri 'https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts')
            $requests = @(foreach ($entry in $entries | Where-Object { $_.Assignments.Count -gt 0 -and -not $_.Error }) { @{ Id = [string]$entry.Item.id; Url = ('/deviceManagement/deviceManagementScripts/{0}/deviceRunStates?$select=id,runState,errorCode' -f [uri]::EscapeDataString([string]$entry.Item.id)) } })
            $stateResults = @(Get-IntunerBatchCollections -Collections $requests)
            $stateIndex = @{}
            foreach ($result in $stateResults) { $stateIndex[[string]$result.Request.Id] = $result }
            $rows = foreach ($entry in $entries) {
                $result = $stateIndex[[string]$entry.Item.id]
                $errorMessage = if ($entry.Error) { $entry.Error } elseif ($entry.Assignments.Count -gt 0 -and $null -eq $result) { 'Missing batch response' } elseif ($result.Errors.Count) { $result.Errors -join '; ' } else { $null }
                $states = if ($errorMessage -or $entry.Assignments.Count -eq 0) { @() } else { $result.Items.ToArray() }
                if (-not $errorMessage -and (-not (Test-IntunerGraphFields -Records $states -Fields @('runState', 'errorCode')) -or
                    @($states | Where-Object { $_.runState -notin @('success', 'fail', 'scriptError', 'pending', 'notApplicable') }).Count)) {
                    $errorMessage = 'Data unavailable: script execution fields are missing or unrecognized.'
                }
                $failures = @($states | Where-Object { $_.runState -in @('fail', 'scriptError') -or ($null -ne $_.errorCode -and [long]$_.errorCode -ne 0) }).Count
                [pscustomobject]@{ Name = $entry.Item.displayName; Assigned = $entry.Assignments.Count -gt 0; Failures = $failures; Results = $states.Count; Error = $errorMessage }
            }
            [pscustomobject]@{ Rows = @($rows) }
        }
        $assigned = @($data.Rows | Where-Object { $_.Assigned -and -not $_.Error })
        $scriptRows = @($data.Rows | Sort-Object Name | ForEach-Object {
            [pscustomobject]@{
                Script = $_.Name
                Assignment = if ($_.Error -and -not $_.Assigned) { 'Unavailable' } elseif ($_.Assigned) { 'Assigned' } else { 'Unassigned' }
                FailedDevices = if ($_.Error) { 'Unavailable' } elseif (-not $_.Assigned) { 'Not applicable' } else { $_.Failures }
                Results = if ($_.Error) { 'Unavailable' } elseif (-not $_.Assigned) { 'Not applicable' } else { $_.Results }
                Errors = $_.Error
            }
        })
        Write-IntunerTable -Rows $scriptRows -Property @('Script', 'Assignment', 'FailedDevices', 'Results', 'Errors') -TabTitle 'Platform scripts'
        $notRun = @($assigned | Where-Object { -not $_.Error -and $_.Results -eq 0 }).Count
        if ($notRun -gt 0) { Write-Host ('{0} assigned script(s) have no execution results; no reported errors does not imply success.' -f $notRun) -ForegroundColor Yellow }
    }
    catch { Write-Host ('Platform Scripts Overview failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
    Wait-IntunerReport -ReturnMenu 'Script Reports'
}

function Show-AppReportsMenu {
    <#
    .SYNOPSIS
        Routes application reports through their data-loading and display paths.
    .DESCRIPTION
        Routes application reports through their data-loading and display paths. Menu keys are bold and magenta. Category menus return with ENTER or ESC; the main menu exits with E.
    .EXAMPLE
        Show-AppReportsMenu
    .EXAMPLE
        Get-Help Show-AppReportsMenu -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    while ($true) {
            Show-IntunerHeader -View 'Reports -> Applications'
        Write-IntunerMenuOption -Key '1' -Text 'Deployment Health'

        Write-IntunerMenuOption -Key '2' -Text 'App overview and assignment audit'

        Write-IntunerMenuOption -Key '3' -Text 'App updates - Windows only'

        Write-Host
        $choice = Read-IntunerInput -Prompt 'Select an option: ' -SingleKey
        switch ($choice) {
            '1' { Invoke-IntunerReport -Action { Show-IntunerAppReport -Kind Deployment } }
            '2' { Invoke-IntunerReport -Action { Show-IntunerAppReport -Kind Overview } }
            '3' {
                [void](Invoke-WithSpinner -Action { Import-IntunerFeatureModules -Group AppUpdates })
                Invoke-IntunerReport -Action { Show-IntunerAppUpdateReport }
            }
            { $_ -in @('', '0', 'ESC') } { return }
            default { Write-Host 'Invalid menu selection.' -ForegroundColor Yellow }
        }
    }
}

function Get-IntunerAppPlatforms {
    <#
    .SYNOPSIS
        Uses concrete Graph app types; web links can apply to multiple platforms.
    .DESCRIPTION
        Uses concrete Graph app types; web links can apply to multiple platforms.
    .PARAMETER app
        Graph mobile-app object to classify by supported platform.
    .EXAMPLE
        Get-IntunerAppPlatforms -App @{ '@odata.type' = '#microsoft.graph.win32LobApp' }
    .EXAMPLE
        Get-Help Get-IntunerAppPlatforms -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)]$app)

    $typeName = [string]$app.'@odata.type'
    switch -Regex ($typeName) {
        'android' { return 'Android' }
        'ios' { return 'iOS' }
        'macos' { return 'macOS' }
        'windows|win32|winGet|microsoftStoreForBusiness|officeSuite' { return 'Windows' }
        'linux' { return 'Linux' }
        '\.webApp$' { return @('Windows', 'iOS', 'Android', 'Linux', 'macOS') }
    }
    return 'Unknown'
}

function Show-IntunerAppReport {
    <#
    .SYNOPSIS
        Loads app assignments once per report and resolves audit targets only when needed.
    .DESCRIPTION
        Loads app assignments once per report and resolves audit targets only when needed. Checks Graph access before queries, fetches current data with the shared spinner, and offers reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
    .PARAMETER kind
        App report to run: Overview, Deployment, or Audit.
    .PARAMETER selectedPlatforms
        Platforms selected in the overview, reused by the audit.
    .PARAMETER reportData
        Previously loaded overview data, reused by the audit.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-IntunerAppReport -Kind Overview }
    .EXAMPLE
        Get-Help Show-IntunerAppReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param(
        [Parameter(Mandatory)][ValidateSet('Overview', 'Deployment', 'Audit')][string]$kind,
        [string[]]$selectedPlatforms = @(),
        [object]$reportData
    )

    $requiredScopes = if ($kind -eq 'Deployment') { @($script:appReportScopes) } else { @($script:appReportScopes + $script:deviceReportScopes) }
    if ($kind -eq 'Audit') { $requiredScopes += $script:appAuditScopes + $script:policyReportScopes }
    if ($kind -eq 'Audit') {
        if ($null -eq $reportData -or $selectedPlatforms.Count -eq 0) { throw 'Assignment audit requires the loaded overview data and selected platforms.' }
        Show-IntunerHeader -View 'Reports -> Applications -> App overview and assignment audit -> Assignment audit'
    }
    if (-not (Test-GraphAccess -RequiredScopes $requiredScopes)) { return }
    $view = switch ($kind) { 'Overview' { 'App overview and assignment audit' }; 'Deployment' { 'Deployment Health' }; 'Audit' { 'App assignment audit' } }
    $platforms = @('Windows', 'iOS', 'Android', 'Linux', 'macOS', 'Unknown')
    if ($kind -eq 'Overview') {
        $platforms = @(Read-IntunerPlatformSelection -ReportName $view -ReturnMenu 'Application Reports')
        if ($platforms.Count -eq 0) { return }
        if ($platforms.Count -eq 5) { $platforms += 'Unknown' }
    }
    elseif ($kind -eq 'Audit') { $platforms = @($selectedPlatforms) }
    $viewPath = if ($kind -eq 'Audit') { 'App overview and assignment audit -> Assignment audit' } else { $view }
    Show-IntunerHeader -View ('Reports -> Applications -> {0} -> {1}' -f $viewPath, ($platforms -join ', '))
    $data = $null
    $irOverviewRows = [System.Collections.Generic.List[object]]::new()
    try {
        $data = Invoke-WithSpinner -Action {
            if ($kind -eq 'Audit') {
                $devices = @($reportData.Devices)
                $entries = @($reportData.Entries)
            }
            else {
                $devices = if ($kind -eq 'Deployment') { @() } else { @(Get-IntunerReportDevices -Platforms $platforms -Select 'id,operatingSystem') }
                $entries = @(Get-IntunerAssignedObjects -CollectionUri 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps' -Platforms $platforms)
            }
            $deployments = @{}
            $groups = @{}
            $filters = @{}
            $warnings = [System.Collections.Generic.List[string]]::new()
            foreach ($entry in $entries | Where-Object Error) { $warnings.Add(('{0}: assignments unavailable - {1}' -f $entry.Item.displayName, $entry.Error)) }
            if ($kind -eq 'Deployment') {
                try {
                    $columns = @('ApplicationId', 'AppVersion', 'FailedDeviceCount', 'PendingInstallDeviceCount', 'InstalledDeviceCount', 'NotInstalledDeviceCount', 'NotApplicableDeviceCount')
                    $installRows = @(Get-IntunerReportRows -Action 'getAppsInstallSummaryReport' -Name 'AppInstallStatusAggregate' -Select $columns)
                    foreach ($group in @($installRows | Group-Object ApplicationId)) {
                        if ([string]::IsNullOrWhiteSpace([string]$group.Name)) { throw 'App-install aggregate returned a row without an application ID.' }
                        $versions = @($group.Group | Group-Object AppVersion)
                        if ($versions.Count -ne 1 -or $group.Count -ne 1) {
                            $warnings.Add(('{0}: multiple or duplicate app-install aggregate rows; device counts may overlap.' -f $group.Name))
                            continue
                        }
                        $row = $group.Group[0]
                        $valid = $true
                        foreach ($column in $columns[2..6]) { if ([string]$row.$column -notmatch '^\d+$') { $valid = $false } }
                        if (-not $valid) { $warnings.Add(('{0}: invalid app-install aggregate counts.' -f $group.Name)); continue }
                        $failed = [long]$row.FailedDeviceCount
                        $pending = [long]$row.PendingInstallDeviceCount
                        $success = [long]$row.InstalledDeviceCount
                        $other = [long]$row.NotInstalledDeviceCount + [long]$row.NotApplicableDeviceCount
                        $deployments[[string]$group.Name] = [pscustomobject]@{ Failed = $failed; Pending = $pending; Successful = $success; Other = $other; Devices = $failed + $pending + $success + $other }
                    }
                }
                catch { $deployments = @{}; $warnings.Add(('App-install aggregate unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_))) }
            }
            if ($kind -eq 'Audit') {
                $assignments = @($entries | Where-Object { -not $_.Error } | ForEach-Object { $_.Assignments })
                $groupIds = @($assignments | ForEach-Object { [string]$_.target.groupId } | Where-Object { $_ } | Sort-Object -Unique)
                $filterIds = @($assignments | ForEach-Object { [string]$_.target.deviceAndAppManagementAssignmentFilterId } | Where-Object { $_ } | Sort-Object -Unique)
                $groupRequests = @(foreach ($id in $groupIds) { @{ Id = $id; Single = $true; Url = ('/groups/{0}?$select=id,displayName' -f [uri]::EscapeDataString($id)) } })
                $filterRequests = @(foreach ($id in $filterIds) { @{ Id = $id; Single = $true; Url = ('/deviceManagement/assignmentFilters/{0}' -f [uri]::EscapeDataString($id)) } })
                foreach ($result in $(if ($groupRequests.Count) { @(Get-IntunerBatchCollections -Collections $groupRequests -ApiVersion 'v1.0') })) {
                    $id = [string]$result.Request.Id
                    if ($result.Errors.Count -or $result.Items.Count -ne 1 -or $null -eq $result.Items[0]) {
                        $groups[$id] = 'Unavailable'
                        $detail = if ($result.Errors.Count) { $result.Errors -join '; ' } else { 'Invalid group response' }
                        $warnings.Add(('Group {0}: {1}' -f $id, $detail))
                    }
                    else { $groups[$id] = [string]$result.Items[0].displayName }
                }
                foreach ($result in $(if ($filterRequests.Count) { @(Get-IntunerBatchCollections -Collections $filterRequests -ApiVersion 'beta') })) {
                    $id = [string]$result.Request.Id
                    if ($result.Errors.Count -or $result.Items.Count -ne 1 -or $null -eq $result.Items[0]) {
                        $filters[$id] = @{ displayName = 'Unavailable'; rule = 'Unavailable' }
                        $detail = if ($result.Errors.Count) { $result.Errors -join '; ' } else { 'Invalid filter response' }
                        $warnings.Add(('Filter {0}: {1}' -f $id, $detail))
                    }
                    else { $filters[$id] = $result.Items[0] }
                }
            }
            [pscustomobject]@{ Devices = $devices; Entries = $entries; Deployments = $deployments; Groups = $groups; Filters = $filters; Warnings = $warnings.ToArray() }
        }
        foreach ($platform in $platforms) {
            $platformEntries = @($data.Entries | Where-Object { $platform -in @(Get-IntunerAppPlatforms -App $_.Item) })
            $total = $platformEntries.Count
            if ($kind -ne 'Deployment') {
                if ($kind -ne 'Overview') {
                    $deviceCount = @($data.Devices | Where-Object { $_.operatingSystem -eq $platform }).Count
                    Write-IntunerReportCount -Label ('Overall {0} devices' -f $platform) -Count $deviceCount -Total $deviceCount -Bold
                }
                Write-IntunerCountHeader -ItemName $(if ($kind -eq 'Overview') { $platform } else { 'apps' })
                Write-IntunerReportCount -Label $(if ($kind -eq 'Overview') { '[1] Apps overall' } else { 'Apps overall' }) -Count $total -Total $total -Bold
            }
            if ($kind -eq 'Overview') {
                $linked = @($platformEntries | Where-Object { -not $_.Error -and $_.Assignments.Count -gt 0 }).Count
                $unlinked = @($platformEntries | Where-Object { -not $_.Error -and $_.Assignments.Count -eq 0 }).Count
                $unavailable = @($platformEntries | Where-Object Error).Count
                Write-IntunerReportCount -Label '[2] Apps linked' -Count $linked -Total $total -Color Green
                Write-IntunerReportCount -Label '[3] Apps unlinked' -Count $unlinked -Total $total -Color Yellow
                Write-IntunerReportCount -Label '[4] Assignments unavailable' -Count $unavailable -Total $total -Color Yellow
                foreach ($entry in $platformEntries) { $irOverviewRows.Add([pscustomobject]@{ Platform = $platform; Application = $entry.Item.displayName; Assignment = if ($entry.Error) { 'Unavailable' } elseif ($entry.Assignments.Count -gt 0) { 'Linked' } else { 'Unlinked' }; Id = $entry.Item.id }) }
            }
            elseif ($kind -eq 'Deployment') {
                $requiredEntries = @($platformEntries | Where-Object { -not $_.Error -and @($_.Assignments | Where-Object { $_.intent -eq 'required' -and $_.target.'@odata.type' -notmatch 'exclusion' }).Count -gt 0 })
                $rows = @(foreach ($entry in $requiredEntries) {
                    $summary = $data.Deployments[[string]$entry.Item.id]
                    [pscustomobject]@{ Name = $entry.Item.displayName; Summary = $summary; Failed = if ($null -ne $summary) { $summary.Failed } else { -1 }; Pending = if ($null -ne $summary) { $summary.Pending } else { -1 }; Successful = if ($null -ne $summary) { $summary.Successful } else { -1 } }
                })
                $deploymentRows = foreach ($row in @($rows | Sort-Object -Property @{ Expression = 'Failed'; Descending = $true }, @{ Expression = 'Pending'; Descending = $true }, @{ Expression = 'Successful'; Descending = $true }, Name)) {
                    if ($null -eq $row.Summary) { [pscustomobject]@{ Application = $row.Name; Failed = 'Unavailable'; Pending = '-'; Success = '-'; Other = '-'; Devices = '-'; Errors = '-' }; continue }
                    [pscustomobject]@{ Application = $row.Name; Failed = $row.Failed; Pending = $row.Pending; Success = $row.Successful; Other = $row.Summary.Other; Devices = $row.Summary.Devices; Errors = 'Unavailable' }
                }
                Write-IntunerTable -Rows @($deploymentRows) -Property @('Application', 'Failed', 'Pending', 'Success', 'Other', 'Devices', 'Errors') -TabTitle ('{0} ({1} apps)' -f $platform, $requiredEntries.Count)
            }
            else {
                Write-IntunerReportCount -Label 'Unassigned apps' -Count @($platformEntries | Where-Object { -not $_.Error -and $_.Assignments.Count -eq 0 }).Count -Total $total -Color Yellow
                Write-IntunerReportCount -Label 'Assignments unavailable' -Count @($platformEntries | Where-Object Error).Count -Total $total -Color Yellow
                foreach ($intent in @('required', 'available', 'availableWithoutEnrollment', 'uninstall')) {
                    $intentLabel = if ($intent -eq 'availableWithoutEnrollment') { 'available (unenrolled)' } else { $intent }
                    Write-IntunerReportCount -Label ('Apps with {0} assignments' -f $intentLabel) -Count @($platformEntries | Where-Object { -not $_.Error -and $intent -in @($_.Assignments.intent) }).Count -Total $total
                }
                Write-Host 'Assignment intents overlap; intent totals are not a partition of apps.' -ForegroundColor Yellow
                $auditRows = foreach ($entry in @($platformEntries | Sort-Object -Property { $_.Item.displayName })) {
                    if ($entry.Error) { [pscustomobject]@{ Application = $entry.Item.displayName; Intent = 'Unavailable'; Target = '-'; Filter = '-'; Source = '-' }; continue }
                    if ($entry.Assignments.Count -eq 0) { [pscustomobject]@{ Application = $entry.Item.displayName; Intent = 'Unassigned'; Target = '-'; Filter = 'None'; Source = '-' } }
                    foreach ($assignment in $entry.Assignments) {
                        $target = $assignment.target
                        $targetName = switch -Regex ([string]$target.'@odata.type') {
                            'allDevices' { 'All devices'; break }
                            'allLicensedUsers' { 'All users'; break }
                            'exclusionGroup' { 'Excluded group: {0} [{1}]' -f $data.Groups[[string]$target.groupId], $target.groupId; break }
                            'groupAssignment' { 'Group: {0} [{1}]' -f $data.Groups[[string]$target.groupId], $target.groupId; break }
                            default { 'Target: {0}' -f $target.'@odata.type' }
                        }
                        $filterId = [string]$target.deviceAndAppManagementAssignmentFilterId
                        $filterDisplay = 'None'
                        if ($filterId) {
                            $filter = $data.Filters[$filterId]
                            $filterDisplay = '{0}: {1} [{2}]; {3}' -f $target.deviceAndAppManagementAssignmentFilterType, $filter.displayName, $filterId, $filter.rule
                        }
                        [pscustomobject]@{ Application = $entry.Item.displayName; Intent = $assignment.intent; Target = $targetName; Filter = $filterDisplay; Source = $assignment.source }
                    }
                }
                Write-IntunerTable -Rows @($auditRows) -Property @('Application', 'Intent', 'Target', 'Filter', 'Source')
            }
            Write-Host
        }
        if (@($data.Entries | Where-Object { $_.Item.'@odata.type' -match '\.webApp$' }).Count -gt 0) {
            Write-Host 'Web links are included in each supported platform; platform totals are not additive.' -ForegroundColor Yellow
        }
        if ($kind -eq 'Deployment') { Write-Host 'Counts are app-wide Intune install aggregates, not platform-specific. Other combines not installed and not applicable. Mixed assignment intents may be included; error codes and missing or multiple-version results are unavailable.' -ForegroundColor Yellow }
            Write-IntunerReportWarnings -Warnings $data.Warnings
    }
    catch { Write-Host ('{0} failed: {1}' -f $view, (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
    if ($kind -eq 'Overview' -and $null -ne $data) {
        foreach ($irListAction in @(@('1', 'List all apps'), @('2', 'List linked apps'), @('3', 'List unlinked apps'), @('4', 'List unavailable assignments'), @('A', 'Assignment audit'))) {
            $script:irUiActions.Add([pscustomobject]@{ Key = $irListAction[0]; Text = $irListAction[1] })
        }
        while ($true) {
            if ($null -ne $script:reportSelections -and $script:reportSelections.ContainsKey('appAssignmentAuditReload')) {
                $script:reportSelections.Remove('appAssignmentAuditReload')
                $irChoice = 'A'
            }
            else { $irChoice = Read-IntunerInput -Prompt 'Press A for assignment audit, R to reload, or ENTER to return: ' -SingleKey }
            if ($irChoice -eq 'R') { $script:reloadReport = $true; return }
            if ($irChoice -in @('', 'ESC')) { return }
            if ($irChoice -eq 'A') {
                $irSaved = @{}
                foreach ($irName in @('irUiView', 'irUiLines', 'irUiCurrentLine', 'irUiPromptSegments', 'irUiActions', 'irUiLineItemIds', 'irUiCurrentItemId', 'irUiTableRecordPrefix', 'irUiItemCounter', 'irUiPageIndex', 'irUiPageCount', 'irUiPageSize', 'irUiPageAnchor', 'irUiPageItemNumbers', 'irUiPageItemIds', 'irUiPageStartLine', 'irUiWrappedAnchors', 'irUiLastContentWidth', 'irUiLastContentHeight', 'irUiInputBuffer', 'irUiActivity', 'irReportTables', 'irReportCountRows')) { $irSaved[$irName] = Get-Variable -Name $irName -Scope Script -ValueOnly -ErrorAction SilentlyContinue }
                $script:irReportTables = [System.Collections.Generic.List[object]]::new()
                $script:irReportCountRows = [System.Collections.Generic.List[object]]::new()
                try { Show-IntunerAppReport -Kind Audit -SelectedPlatforms $platforms -ReportData $data }
                finally { foreach ($irName in $irSaved.Keys) { Set-Variable -Name $irName -Scope Script -Value $irSaved[$irName] } }
                if ($script:reloadReport) {
                    if ($null -ne $script:reportSelections) { $script:reportSelections['appAssignmentAuditReload'] = $true }
                    return
                }
                continue
            }
            if ($irChoice -notin @('1', '2', '3', '4')) { continue }
            $irListName = switch ($irChoice) { '1' { 'Apps overall' }; '2' { 'Apps linked' }; '3' { 'Apps unlinked' }; '4' { 'Assignments unavailable' } }
            $irSelectedRows = @($irOverviewRows | Where-Object { $irChoice -eq '1' -or ($irChoice -eq '2' -and $_.Assignment -eq 'Linked') -or ($irChoice -eq '3' -and $_.Assignment -eq 'Unlinked') -or ($irChoice -eq '4' -and $_.Assignment -eq 'Unavailable') } | Sort-Object @{ Expression = { [string]$_.Platform } }, @{ Expression = { [string]$_.Application } }, @{ Expression = { [string]$_.Id } })
            Show-IntunerReportList -View ('Reports -> Applications -> App overview and assignment audit -> {0} -> {1}' -f ($platforms -join ', '), $irListName) -Rows $irSelectedRows -Property @('Platform', 'Application', 'Assignment', 'Id')
        }
    }
    Wait-IntunerReport -ReturnMenu 'Application Reports'
}

function Get-IntunerWindowsComplianceSettingSummaries {
    <#
    .SYNOPSIS
        Retrieves Windows compliance setting summaries ordered by noncompliant device count.
    .DESCRIPTION
        Reads every Graph summary page and returns separate Windows setting rows. Missing or invalid Windows counts are reported separately instead of being treated as zero.
    .EXAMPLE
        Get-IntunerWindowsComplianceSettingSummaries

        Retrieves setting summaries after the caller validates Graph access.
    .EXAMPLE
        Get-Help Get-IntunerWindowsComplianceSettingSummaries -Full

        Displays help for this internal helper.
    .NOTES
        Counts are Graph setting snapshots, not a joined inventory of the parent report's devices. Rows can overlap.
    .LINK
        https://learn.microsoft.com/graph/api/intune-deviceconfig-devicecompliancepolicysettingstatesummary-list
    #>
    $summaries = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/deviceManagement/deviceCompliancePolicySettingStateSummaries')
    $rows = [System.Collections.Generic.List[object]]::new()
    $unavailable = 0
    foreach ($summary in $summaries) {
        if ([string]$summary.platformType -notin @('windows10AndLater', 'windows81AndLater')) { continue }
        $count = 0
        if (-not [int]::TryParse([string]$summary.nonCompliantDeviceCount, [ref]$count) -or $count -lt 0) { $unavailable++; continue }
        if ($count -eq 0) { continue }
        $name = [string]$summary.settingName
        if ([string]::IsNullOrWhiteSpace($name)) { $name = [string]$summary.setting }
        if ([string]::IsNullOrWhiteSpace($name)) { $name = 'Unknown setting' }
        $rows.Add([pscustomobject]@{ Setting = $name; Devices = $count; Platform = [string]$summary.platformType; Id = [string]$summary.id })
    }
    [pscustomobject]@{
        Rows = @($rows.ToArray() | Sort-Object @{ Expression = 'Devices'; Descending = $true }, @{ Expression = 'Setting' }, @{ Expression = 'Id' })
        UnavailableCounts = $unavailable
    }
}

function Show-CompliancePoliciesReport {
    <#
    .SYNOPSIS
        Lists policies by platform and ranks them by distinct non-compliant devices.
    .DESCRIPTION
        Lists policies by platform and ranks them by distinct non-compliant devices. Checks Graph access before queries, fetches current data with the shared spinner, and offers reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-CompliancePoliciesReport }
    .EXAMPLE
        Get-Help Show-CompliancePoliciesReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    if (-not (Test-GraphAccess -RequiredScopes @($script:policyReportScopes + $script:deviceReportScopes))) {
        return
    }

    $platforms = @(Read-IntunerPlatformSelection -ReportName 'Compliance policies' -ReturnMenu 'Policy Reports' -ViewName 'Compliance policies')
    if ($platforms.Count -eq 0) {
        return
    }

    try {
        $reportData = Invoke-WithSpinner -Action {
            $managedDevices = @(Get-IntunerReportDevices -Platforms $platforms -Select 'id,operatingSystem')
            $policies = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/deviceManagement/deviceCompliancePolicies?$select=id,displayName')
            $platformPolicies = @($policies | Where-Object { (Get-CompliancePolicyPlatform -Policy $_) -in $platforms })
            $failedDeviceCountByPolicy = @{}
            $policyOverviewErrors = @{}
            $overviewRequests = [System.Collections.Generic.List[object]]::new()

            foreach ($policy in $platformPolicies) {
                $overviewRequests.Add(@{ Id = [string]$policy.id; Single = $true; Url = ('/deviceManagement/deviceCompliancePolicies/{0}/deviceStatusOverview' -f [uri]::EscapeDataString([string]$policy.id)) })
            }

            foreach ($response in @(Get-IntunerBatchCollections -Collections $overviewRequests.ToArray() -ApiVersion 'v1.0')) {
                $policyId = [string]$response.Request.Id
                $count = 0
                if ($response.Errors.Count -eq 0 -and $response.Items.Count -eq 1 -and [int]::TryParse([string]$response.Items[0].failedCount, [ref]$count) -and $count -ge 0) {
                    $failedDeviceCountByPolicy[$policyId] = $count
                }
                else {
                    $errorMessage = if ($response.Errors.Count) { $response.Errors -join '; ' } else { 'Status overview returned an invalid failed count.' }
                    $policyOverviewErrors[$policyId] = $errorMessage
                }
            }

            [pscustomobject]@{
                Devices = $managedDevices
                Policies = $policies
                FailedDeviceCountByPolicy = $failedDeviceCountByPolicy
                PolicyOverviewErrors = $policyOverviewErrors
            }
        }
    }
    catch {
        Write-Host ('Compliance Policies report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
        Wait-IntunerReport -ReturnMenu 'Policy Reports'
        return
    }

    Show-IntunerHeader -View ('Reports -> Policies -> Compliance Policies -> {0}' -f ($platforms -join ', '))
    foreach ($platform in $platforms) {
        $platformPolicies = @($reportData.Policies | Where-Object { (Get-CompliancePolicyPlatform -Policy $_) -eq $platform })
        $deviceTotal = @($reportData.Devices | Where-Object { $_.operatingSystem -eq $platform }).Count
        $policyRows = foreach ($policy in $platformPolicies) {
            $policyId = [string]$policy.id
            $overviewUnavailable = $reportData.PolicyOverviewErrors.ContainsKey($policyId) -or -not $reportData.FailedDeviceCountByPolicy.ContainsKey($policyId)
            $failedDeviceCount = if ($overviewUnavailable) { -1 } else { $reportData.FailedDeviceCountByPolicy[$policyId] }
            [pscustomobject]@{ Name = [string]$policy.displayName; FailedDevices = $failedDeviceCount; OverviewAvailable = -not $overviewUnavailable }
        }
        $policyRows = @($policyRows | Sort-Object @{ Expression = 'FailedDevices'; Descending = $true }, @{ Expression = 'Name'; Descending = $false })

        $devicePercentage = if ($deviceTotal -gt 0) { '100.00%' } else { '0.00%' }
        $displayRows = @(
            [pscustomobject]@{ Policy = 'Overall managed devices'; NonCompliantDevices = $deviceTotal; PercentOfPlatform = $devicePercentage }
            foreach ($policyRow in $policyRows) {
            $failedDeviceDisplay = if ($policyRow.OverviewAvailable) { $policyRow.FailedDevices } else { 'Unavailable' }
            $percentage = if (-not $policyRow.OverviewAvailable) { 'Unavailable' } elseif ($deviceTotal -gt 0) { '{0:N2}%' -f (100.0 * $policyRow.FailedDevices / $deviceTotal) } else { '0.00%' }
            [pscustomobject]@{ Policy = $policyRow.Name; NonCompliantDevices = $failedDeviceDisplay; PercentOfPlatform = $percentage }
            }
        )
        Write-IntunerTable -Rows @($displayRows) -Property @('Policy', 'NonCompliantDevices', 'PercentOfPlatform') -BoldFirstRow -TabTitle ('{0} ({1})' -f $platform, $platformPolicies.Count)
        Write-Host ('{0}: {1} compliance policies' -f $platform, $platformPolicies.Count) -ForegroundColor White
        $unavailableOverviews = @($policyRows | Where-Object { -not $_.OverviewAvailable }).Count
        if ($unavailableOverviews -gt 0) {
            Write-Host ('Could not read the status overview for {0} policy/policies.' -f $unavailableOverviews) -ForegroundColor Yellow
        }
        Write-Host
    }
    Write-Host 'Per-policy device results may overlap; policy rows are not a device partition.' -ForegroundColor Yellow

    $unknownPlatformPolicies = @($reportData.Policies | Where-Object { (Get-CompliancePolicyPlatform -Policy $_) -eq 'Unknown' }).Count
    if ($unknownPlatformPolicies -gt 0) {
        Write-Host ('{0} policy/policies have an unrecognized platform and were omitted.' -f $unknownPlatformPolicies) -ForegroundColor Yellow
    }
    Wait-IntunerReport -ReturnMenu 'Policy Reports'
}
