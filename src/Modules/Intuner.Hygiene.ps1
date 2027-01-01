#requires -Version 7.6

# Configuration hygiene checks and scan views.

function Get-IntunerHygieneChecks {
    <#
    .SYNOPSIS
        Defines all sixteen Hygiene Scanner queries.
    .DESCRIPTION
        Groups six unused-object checks and ten suspicious-configuration checks. Each definition restricts its inventory scan and provides a concise result tab title.
    .EXAMPLE
        Get-IntunerHygieneChecks
    .EXAMPLE
        Get-Help Get-IntunerHygieneChecks -Full
    .NOTES
        Review findings never trigger writes or deletions.
    .LINK
        https://learn.microsoft.com/intune/intune-service/configuration/device-profile-assign
    #>
    $policyCategories = @('Compliance Policies', 'Configuration Policies', 'App Configuration Policies', 'App Protection Policies', 'Enrollment Configurations', 'Autopilot Profiles')
    $scriptCategories = @('Scripts', 'Remediations')
    $allCategories = @(Get-IntunerSearchCategories | Where-Object { $_.Name -ne 'Devices' } | ForEach-Object { $_.Name })
    @(
        @{ Id = 1; Section = 'Unused objects'; Name = 'Applications'; TabTitle = 'Unused apps'; Categories = @('Apps') }
        @{ Id = 2; Section = 'Unused objects'; Name = 'Policies'; TabTitle = 'Unused policies'; Categories = $policyCategories }
        @{ Id = 3; Section = 'Unused objects'; Name = 'Scripts'; TabTitle = 'Unused scripts'; Categories = $scriptCategories }
        @{ Id = 4; Section = 'Unused objects'; Name = 'Assignment filters'; TabTitle = 'Unused filters'; Categories = $allCategories }
        @{ Id = 5; Section = 'Unused objects'; Name = 'Empty groups targeted'; TabTitle = 'Targeted empty groups'; Categories = $allCategories }
        @{ Id = 6; Section = 'Unused objects'; Name = 'Policies with no successful device status'; TabTitle = 'Policies without success'; Categories = @('Configuration Policies') }
        @{ Id = 7; Section = 'Suspicious configurations'; Name = 'App assignment overlap'; TabTitle = 'App assignment overlap'; Categories = @('Apps') }
        @{ Id = 8; Section = 'Suspicious configurations'; Name = 'Group included and excluded overlap'; TabTitle = 'Group include/exclude overlap'; Categories = $allCategories }
        @{ Id = 9; Section = 'Suspicious configurations'; Name = 'All user assignments for device-settings'; TabTitle = 'User-targeted device settings'; Categories = @('Configuration Policies') }
        @{ Id = 10; Section = 'Suspicious configurations'; Name = 'All devices assignments for user-settings'; TabTitle = 'Device-targeted user settings'; Categories = @('Configuration Policies') }
        @{ Id = 11; Section = 'Suspicious configurations'; Name = 'Configurations using /beta capabilities'; TabTitle = 'Beta configurations'; Categories = $policyCategories }
        @{ Id = 12; Section = 'Suspicious configurations'; Name = 'Scripts containing possible secrets'; TabTitle = 'Possible script secrets'; Categories = $scriptCategories }
        @{ Id = 13; Section = 'Suspicious configurations'; Name = 'Missing script metadata'; TabTitle = 'Missing script metadata'; Categories = $scriptCategories }
        @{ Id = 14; Section = 'Suspicious configurations'; Name = 'Assignments missing intended filters'; TabTitle = 'Missing assignment filters'; Categories = $allCategories }
        @{ Id = 15; Section = 'Suspicious configurations'; Name = 'Policies with zero applicable devices'; TabTitle = 'Policies with no applicable devices'; Categories = @('Configuration Policies') }
        @{ Id = 16; Section = 'Suspicious configurations'; Name = 'Policies without descriptions'; TabTitle = 'Policies without descriptions'; Categories = @($policyCategories + @('Windows Update Policies')) }
    )
}

function Get-IntunerHygieneData {
    <#
    .SYNOPSIS
        Fetches the data needed for selected Hygiene Scanner checks.
    .DESCRIPTION
        Batches inventory, assignment, metadata, settings-scope and optional v1.0 probes. Script content is requested only for the possible-secrets check. Counts only a first membership page to identify empty target groups. Incomplete sources are recorded rather than treated as empty.
    .PARAMETER checks
        Selected definitions from Get-IntunerHygieneChecks.
    .EXAMPLE
        Get-IntunerHygieneData -Checks @(@(Get-IntunerHygieneChecks)[0])
    .EXAMPLE
        Get-Help Get-IntunerHygieneData -Full
    .NOTES
        Caller checks selected scopes and uses the spinner. No persistent cache or script contents are written to disk.
    .LINK
        https://learn.microsoft.com/graph/json-batching
    #>
    param([Parameter(Mandatory)][object[]]$checks)
    $checkIds = @($checks | ForEach-Object { $_.Id })
    $categoryNames = @($checks | ForEach-Object { $_.Categories } | Sort-Object -Unique)
    $warnings = [System.Collections.Generic.List[string]]::new()
    $collections = @(foreach ($category in @(Get-IntunerSearchCategories | Where-Object { $_.Name -in $categoryNames })) {
        foreach ($endpoint in $category.Endpoints) {
            $select = 'id,{0}' -f $endpoint.Property
            if ($category.Name -eq 'Apps') { $select += ',isAssigned' }
            @{ Category = $category.Name; Path = $endpoint.Path; Property = $endpoint.Property; Url = ('/{0}?$select={1}' -f $endpoint.Path, $select) }
        }
    })
    $objects = [System.Collections.Generic.List[object]]::new()
    $complete = $true
    foreach ($source in @(Get-IntunerBatchCollections -Collections $collections)) {
        if ($source.Errors.Count) { $complete = $false; $warnings.Add(('{0} inventory incomplete: {1}' -f $source.Request.Path, ($source.Errors -join '; '))); continue }
        foreach ($item in $source.Items) {
            if ($source.Request.Path -eq 'deviceAppManagement/managedAppPolicies' -and $item.'@odata.type' -eq '#microsoft.graph.targetedManagedAppConfiguration') { continue }
            $objects.Add([pscustomobject]@{ Id = [string]$item.id; Name = [string]$item.($source.Request.Property); Category = $source.Request.Category; Path = $source.Request.Path; Item = $item; Assignments = @(); AssignmentsComplete = $false; MetadataComplete = $false; SettingScope = ''; BetaProbe = ''; Key = $source.Request.Path + '/' + $item.id })
        }
    }
    $objectIndex = @{}
    foreach ($object in $objects) { $objectIndex[$object.Key] = $object }
    $needsAssignments = @($checkIds | Where-Object { $_ -in @(1, 2, 3, 4, 5, 7, 8, 9, 10, 14) }).Count -gt 0
    if ($needsAssignments) {
        $requests = @(foreach ($object in $objects) {
            try { @{ Key = $object.Key; Url = (Get-IntunerAssignmentCollectionUri -CollectionPath $object.Path -Item $object.Item) } }
            catch { $complete = $false; $warnings.Add(('Assignments unavailable for {0}: {1}' -f $object.Name, $_.Exception.Message)) }
        })
        foreach ($source in @(Get-IntunerBatchCollections -Collections $requests)) {
            $object = $objectIndex[$source.Request.Key]
            if ($source.Errors.Count) { $complete = $false; $warnings.Add(('{0} assignments unavailable: {1}' -f $object.Name, ($source.Errors -join '; '))); continue }
            $object.Assignments = $source.Items.ToArray()
            if ($object.Category -eq 'Apps' -and $object.Item.isAssigned -eq $true -and $object.Assignments.Count -eq 0) {
                $complete = $false
                $warnings.Add(('{0}: app reports assignments but its assignment collection is empty; verify in Intune.' -f $object.Name))
                continue
            }
            $object.AssignmentsComplete = $true
        }
    }
    if (12 -in $checkIds -or 13 -in $checkIds) {
        $requests = @($objects | Where-Object { $_.Category -in @('Scripts', 'Remediations') } | ForEach-Object {
            $url = '/{0}/{1}' -f $_.Path, [uri]::EscapeDataString($_.Id)
            if (12 -notin $checkIds) { $url += '?$select=id,displayName,description,lastModifiedDateTime'; if ($_.Category -eq 'Remediations') { $url += ',version' } }
            @{ Key = $_.Key; Url = $url; Single = $true }
        })
        foreach ($source in @(Get-IntunerBatchCollections -Collections $requests)) {
            $object = $objectIndex[$source.Request.Key]
            if ($source.Errors.Count -or $source.Items.Count -ne 1) { $warnings.Add(('Metadata unavailable for {0}: {1}' -f $object.Name, ($source.Errors -join '; '))); continue }
            $object.Item = $source.Items[0]; $object.MetadataComplete = $true
        }
    }
    if (16 -in $checkIds) {
        $descriptionCategories = @($checks | Where-Object { $_.Id -eq 16 } | ForEach-Object { $_.Categories })
        $requests = @($objects | Where-Object { $_.Category -in $descriptionCategories } | ForEach-Object {
            @{ Key = $_.Key; Url = ('/{0}/{1}' -f $_.Path, [uri]::EscapeDataString($_.Id)); Single = $true }
        })
        foreach ($source in @(Get-IntunerBatchCollections -Collections $requests)) {
            $object = $objectIndex[$source.Request.Key]
            $hasDescription = $false
            if ($source.Items.Count -eq 1) {
                $item = $source.Items[0]
                $hasDescription = if ($item -is [System.Collections.IDictionary]) { $item.Contains('description') } else { $null -ne $item.PSObject.Properties['description'] }
            }
            if ($source.Errors.Count -or -not $hasDescription) {
                $warnings.Add(('Description unavailable for {0}: {1}' -f $object.Name, ($source.Errors -join '; ')))
                continue
            }
            $object.Item = $source.Items[0]; $object.MetadataComplete = $true
        }
    }
    if (9 -in $checkIds -or 10 -in $checkIds) {
        $requests = @($objects | Where-Object { $_.Path -eq 'deviceManagement/configurationPolicies' } | ForEach-Object { @{ Key = $_.Key; Url = ('/{0}/{1}/settings?$expand=settingDefinitions' -f $_.Path, [uri]::EscapeDataString($_.Id)) } })
        foreach ($source in @(Get-IntunerBatchCollections -Collections $requests)) {
            $object = $objectIndex[$source.Request.Key]
            if ($source.Errors.Count) { $warnings.Add(('Setting scopes unavailable for {0}: {1}' -f $object.Name, ($source.Errors -join '; '))); continue }
            $scopes = @($source.Items | ForEach-Object { $_.settingDefinitions } | ForEach-Object { [string]$_.scope } | Sort-Object -Unique)
            if ($scopes.Count -eq 1 -and $scopes[0] -in @('device', 'user')) { $object.SettingScope = $scopes[0] }
        }
    }
    if (11 -in $checkIds) {
        $requests = @($objects | ForEach-Object { @{ Key = $_.Key; Url = ('/{0}/{1}' -f $_.Path, [uri]::EscapeDataString($_.Id)); Single = $true } })
        foreach ($source in @(Get-IntunerBatchCollections -Collections $requests -ApiVersion 'v1.0')) {
            $object = $objectIndex[$source.Request.Key]
            if ($source.Errors.Count -eq 0) { $object.BetaProbe = 'Available' }
            elseif (($source.Errors -join '; ') -match 'HTTP 404') { $object.BetaProbe = 'Review' }
            else { $warnings.Add(('v1.0 capability probe unavailable for {0}: {1}' -f $object.Name, ($source.Errors -join '; '))) }
        }
    }
    $filters = $null; $groupCounts = @{}; $policyStatuses = $null
    if (4 -in $checkIds) {
        try { $filters = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/beta/deviceManagement/assignmentFilters?$select=id,displayName') }
        catch { $warnings.Add(('Assignment filters unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_))) }
    }
    if (5 -in $checkIds) {
        $groupIds = @($objects | ForEach-Object { $_.Assignments } | ForEach-Object { $_.target.groupId } | Where-Object { $_ } | Sort-Object -Unique)
        $groupRequests = @(foreach ($groupId in $groupIds) {
            @{ Id = [string]$groupId; FirstPageOnly = $true; Url = ('/groups/{0}/members?$top=1&$select=id' -f [uri]::EscapeDataString([string]$groupId)) }
        })
        foreach ($response in @(Get-IntunerBatchCollections -Collections $groupRequests -ApiVersion 'v1.0')) {
            $groupId = [string]$response.Request.Id
            if ($response.Errors.Count) {
                $warnings.Add(('Group membership unavailable for {0}: {1}' -f $groupId, ($response.Errors -join '; ')))
                continue
            }
            if ($response.Items.Count -gt 0) { $groupCounts[$groupId] = 1 }
            elseif (-not $response.HasNext) { $groupCounts[$groupId] = 0 }
            else { $warnings.Add(('Group membership unavailable for {0}: first membership page was incomplete.' -f $groupId)) }
        }
    }
    if (6 -in $checkIds -or 15 -in $checkIds) {
        try {
            $columns = @('NumberOfCompliantDevices', 'NumberOfNonCompliantDevices', 'NumberOfErrorDevices', 'NumberOfConflictDevices', 'NumberOfNotApplicableDevices')
            $states = @(Get-IntunerReportRows -Action 'getConfigurationPolicyNonComplianceSummaryReport' -Name 'ConfigurationPolicyAggregate' -Select (@('PolicyId') + $columns))
            foreach ($state in $states) { foreach ($column in $columns) { if ([string]$state.$column -notmatch '^\d+$') { throw 'Policy aggregate contains an unknown status count.' } } }
            $policyStatuses = $states
        }
        catch { $warnings.Add(('Policy status aggregates unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_))) }
    }
    [pscustomobject]@{ Objects = $objects.ToArray(); CompleteAssignments = $complete; Filters = $filters; GroupCounts = $groupCounts; PolicyStatuses = $policyStatuses; Warnings = $warnings.ToArray() }
}

function Find-IntunerHygieneIssues {
    <#
    .SYNOPSIS
        Evaluates the selected unused/suspicious-configuration checks.
    .DESCRIPTION
        Produces review findings with check number, object ID, and evidence. Unknown coverage is Unassessed, never clean. Secret scanning reports only content field and line number, never a match/value. Filter intent is supplied by the operator.
    .PARAMETER data
        Snapshot from Get-IntunerHygieneData.
    .PARAMETER checks
        Selected check definitions.
    .PARAMETER expectedFilterIds
        Object IDs the operator expects to have assignment filters.
    .EXAMPLE
        Find-IntunerHygieneIssues -Data $snapshot -Checks @(Get-IntunerHygieneChecks)
    .EXAMPLE
        Get-Help Find-IntunerHygieneIssues -Full
    .NOTES
        Review candidates require human confirmation; platform applicability, group intersections, and undocumented/versioned capabilities are not inferred.
    .LINK
        https://learn.microsoft.com/intune/intune-service/fundamentals/reports
    #>
    param([Parameter(Mandatory)][object]$data, [Parameter(Mandatory)][object[]]$checks, [string[]]$expectedFilterIds = @())
    $findings = [System.Collections.Generic.List[object]]::new()
    $secretPatterns = @('(?im)(?:password|passwd|clientsecret|api[_-]?key|access[_-]?token)\s*[:=]\s*["''][^"'']{6,}["'']', '-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----', '(?i)AccountKey=[A-Za-z0-9+/=]{20,}', '(?i)https?://[^/\s:@]+:[^/\s@]+@')
    foreach ($check in $checks) {
        $checkFindings = [System.Collections.Generic.List[object]]::new()
        $objects = @($data.Objects | Where-Object { $_.Category -in $check.Categories })
        foreach ($object in $objects) {
            $evidence = ''; $severity = 'Review'
            $assignments = @($object.Assignments)
            switch ($check.Id) {
                { $_ -in @(1, 2, 3) } { if ($object.AssignmentsComplete -and $assignments.Count -eq 0) { $evidence = 'No assignments in the complete returned collection; confirm dependencies/policy sets before removal.' } }
                5 {
                    $emptyIds = @($assignments | Where-Object { ([string]$_.target.'@odata.type').EndsWith('groupAssignmentTarget') -and $data.GroupCounts.ContainsKey([string]$_.target.groupId) -and $data.GroupCounts[[string]$_.target.groupId] -eq 0 } | ForEach-Object { $_.target.groupId } | Sort-Object -Unique)
                    if ($emptyIds.Count) { $evidence = 'Empty included target groups: ' + ($emptyIds -join ', ') + '; dynamic membership can change.' }
                }
                7 {
                    $required = @($assignments | Where-Object { $_.intent -eq 'required' -and -not ([string]$_.target.'@odata.type').EndsWith('exclusionGroupAssignmentTarget') })
                    $uninstall = @($assignments | Where-Object { $_.intent -eq 'uninstall' -and -not ([string]$_.target.'@odata.type').EndsWith('exclusionGroupAssignmentTarget') })
                    foreach ($first in $required) { foreach ($second in $uninstall) {
                        $firstType = [string]$first.target.'@odata.type'; $secondType = [string]$second.target.'@odata.type'
                        if (($firstType -eq $secondType -and [string]$first.target.groupId -eq [string]$second.target.groupId) -or $firstType -match 'allDevices|allLicensedUsers' -or $secondType -match 'allDevices|allLicensedUsers') { $evidence = 'Required/uninstall target overlap candidate; verify group members, exclusions and filters.' }
                    } }
                }
                8 {
                    foreach ($included in @($assignments | Where-Object { ([string]$_.target.'@odata.type').EndsWith('.groupAssignmentTarget') })) {
                        if (@($assignments | Where-Object { ([string]$_.target.'@odata.type').EndsWith('exclusionGroupAssignmentTarget') -and $_.target.groupId -eq $included.target.groupId -and [string]$_.intent -eq [string]$included.intent }).Count) { $evidence = 'Group ' + $included.target.groupId + ' is included and excluded in the same intent; verify exclusions/filters.' }
                    }
                }
                9 { if ($object.SettingScope -eq 'device' -and @($assignments | Where-Object { ([string]$_.target.'@odata.type').EndsWith('allLicensedUsersAssignmentTarget') }).Count) { $evidence = 'Device-only setting definitions assigned to All users; review intended targeting.' } }
                10 { if ($object.SettingScope -eq 'user' -and @($assignments | Where-Object { ([string]$_.target.'@odata.type').EndsWith('allDevicesAssignmentTarget') }).Count) { $evidence = 'User-only setting definitions assigned to All devices; review intended targeting.' } }
                11 { if ($object.BetaProbe -eq 'Review') { $evidence = 'Present through beta but v1.0 resource probe returned 404; review beta-dependent capability/RBAC visibility.' } }
                12 {
                    if ($object.MetadataComplete) {
                        $readableFields = 0
                        foreach ($field in @('scriptContent', 'detectionScriptContent', 'remediationScriptContent')) {
                            $content = $object.Item.$field
                            if (-not $content) { continue }
                            try {
                                $bytes = if ($content -is [byte[]]) { $content } else { [Convert]::FromBase64String([string]$content) }
                                $stream = [System.IO.MemoryStream]::new([byte[]]$bytes)
                                $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8, $true)
                                try { $text = $reader.ReadToEnd() } finally { $reader.Dispose(); $stream.Dispose() }
                                $readableFields++
                            }
                            catch { $evidence = 'Script content could not be decoded; secret check unassessed.'; $severity = 'Unassessed'; continue }
                            foreach ($pattern in $secretPatterns) {
                                $match = [regex]::Match($text, $pattern)
                                if ($match.Success) { $line = [regex]::Matches($text.Substring(0, $match.Index), '\n').Count + 1; $evidence = 'Possible secret in ' + $field + ' at line ' + $line + '; matched value redacted.' }
                            }
                            $text = $null; $content = $null
                        }
                        if ($readableFields -eq 0) { $evidence = 'No readable script content returned; secret check unassessed.'; $severity = 'Unassessed' }
                    }
                }
                13 { if ($object.MetadataComplete -and ([string]::IsNullOrWhiteSpace([string]$object.Item.description) -or [string]::IsNullOrWhiteSpace([string]$object.Item.version))) { $evidence = 'Description or version missing/not exposed; platform-script APIs may not expose version metadata.' } }
                14 { if ($object.Id -in $expectedFilterIds -and $object.AssignmentsComplete -and @($assignments | Where-Object { -not ([string]$_.target.'@odata.type').EndsWith('exclusionGroupAssignmentTarget') -and -not $_.target.deviceAndAppManagementAssignmentFilterId }).Count) { $evidence = 'Operator expected a filter on this object; at least one included assignment has no filter ID.' } }
                16 { if ($object.MetadataComplete -and [string]::IsNullOrWhiteSpace([string]$object.Item.description)) { $evidence = 'Description is empty or missing.' } }
                { $_ -in @(6, 15) } {
                    $states = @($data.PolicyStatuses | Where-Object { $_.PolicyId -eq $object.Id })
                    if ($states.Count -gt 0) {
                        $success = ($states | Measure-Object NumberOfCompliantDevices -Sum).Sum
                        $applicable = $success + ($states | Measure-Object NumberOfNonCompliantDevices -Sum).Sum + ($states | Measure-Object NumberOfErrorDevices -Sum).Sum + ($states | Measure-Object NumberOfConflictDevices -Sum).Sum
                        $notApplicable = ($states | Measure-Object NumberOfNotApplicableDevices -Sum).Sum
                        if ($check.Id -eq 6 -and $success -eq 0 -and ($applicable + $notApplicable) -gt 0) { $evidence = 'No successful device status in returned configuration aggregate; reporting coverage may lag.' }
                        if ($check.Id -eq 15 -and $applicable -eq 0 -and $notApplicable -gt 0) { $evidence = 'Only not-applicable devices in returned status aggregate; pending/unknown devices need review.' }
                    }
                }
            }
            if ($evidence) { $checkFindings.Add([pscustomobject]@{ Check = $check.Id; Section = $check.Section; Query = $check.Name; Object = $object.Name; Category = $object.Category; Severity = $severity; Evidence = $evidence; Id = $object.Id }) }
        }
        if ($check.Id -eq 4 -and $null -ne $data.Filters -and $data.CompleteAssignments) {
            $used = @($data.Objects | ForEach-Object { $_.Assignments } | ForEach-Object { $_.target.deviceAndAppManagementAssignmentFilterId } | Where-Object { $_ } | Sort-Object -Unique)
            foreach ($filter in @($data.Filters | Where-Object { $_.id -notin $used })) { $checkFindings.Add([pscustomobject]@{ Check = 4; Section = $check.Section; Query = $check.Name; Object = $filter.displayName; Category = 'Assignment filters'; Severity = 'Review'; Evidence = 'Not referenced in complete scanned assignment collections; scope tags/policy-set usage may limit visibility.'; Id = $filter.id }) }
        }
        $unassessed = ''
        if (-not $data.CompleteAssignments) { $unassessed = 'Inventory/assignment coverage incomplete; findings are partial.' }
        if ($check.Id -eq 4 -and ($null -eq $data.Filters -or -not $data.CompleteAssignments)) { $unassessed = 'Cannot establish unused filters without a complete filter and assignment scan.' }
        if ($check.Id -eq 14 -and $expectedFilterIds.Count -eq 0) { $unassessed = 'No intended-filter baseline supplied; missing filters are not inferred.' }
        elseif ($check.Id -eq 14 -and @($expectedFilterIds | Where-Object { $_ -notin @($objects | ForEach-Object { $_.Id }) }).Count) { $unassessed = 'Some intended-filter object IDs were not found in visible inventories; check the supplied baseline and scope tags.' }
        if ($check.Id -in @(6, 15)) { $unassessed = 'Status checks cover configuration policies present in returned aggregates only; absent rows/other policy families are unassessed.' }
        if ($check.Id -in @(9, 10) -and @($objects | Where-Object { -not $_.SettingScope }).Count) { $unassessed = 'Mixed/unknown or legacy setting scopes are unassessed; only explicit all-device/all-user definitions are checked.' }
        if ($check.Id -eq 11) { $unassessed = 'Resource-presence probes cannot establish v1.0 support for every setting/capability; beta URL usage alone is not a finding.' }
        if ($check.Id -in @(12, 13) -and @($objects | Where-Object { -not $_.MetadataComplete }).Count) { $unassessed = 'Some object metadata/script contents were inaccessible; this check is incomplete.' }
        if ($check.Id -eq 16 -and @($objects | Where-Object { -not $_.MetadataComplete }).Count) { $unassessed = 'Some descriptions were unavailable; this check is incomplete.' }
        if ($check.Id -eq 5 -and @($objects | ForEach-Object { $_.Assignments } | ForEach-Object { $_.target.groupId } | Where-Object { $_ -and -not $data.GroupCounts.ContainsKey([string]$_) }).Count) { $unassessed = 'Some targeted group membership is unavailable; empty groups cannot be confirmed there.' }
        if ($unassessed) { $checkFindings.Add([pscustomobject]@{ Check = $check.Id; Section = $check.Section; Query = $check.Name; Object = '(coverage)'; Category = ''; Severity = 'Unassessed'; Evidence = $unassessed; Id = '' }) }
        foreach ($finding in $checkFindings) { $findings.Add($finding) }
    }
    $findings.ToArray()
}

function Show-IntunerHygieneScan {
    <#
    .SYNOPSIS
        Displays selected Hygiene Scanner findings grouped by query.
    .DESCRIPTION
        Checks only selected inventory scopes, asks for intended filter object IDs where needed, fetches once with the spinner, and separates Review findings from Unassessed coverage in concisely named tabs. R reloads selections; ENTER/ESC returns to the scanner menu.
    .PARAMETER checks
        Selected Hygiene Scanner definitions.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-IntunerHygieneScan -Checks @(Get-IntunerHygieneChecks) }
    .EXAMPLE
        Get-Help Show-IntunerHygieneScan -Full
    .NOTES
        Read-only. Possible secret values are not printed or persisted. Findings are not automatic cleanup recommendations.
    .LINK
        https://learn.microsoft.com/intune/intune-service/fundamentals/reports
    #>
    param([Parameter(Mandatory)][object[]]$checks)
    $checkPaths = @($checks | ForEach-Object { '{0} -> {1}' -f $_.Section, $_.Name })
    Show-IntunerHeader -View ('Reports -> Hygiene Scanner -> {0}' -f ($checkPaths -join '; '))
    $checkIds = @($checks | ForEach-Object { $_.Id })
    $categoryNames = @($checks | ForEach-Object { $_.Categories } | Sort-Object -Unique)
    $requiredScopes = @(Get-IntunerSearchCategories | Where-Object { $_.Name -in $categoryNames } | ForEach-Object { $_.Scopes })
    if (5 -in $checkIds) { $requiredScopes += $script:appAuditScopes }
    if (-not (Test-GraphAccess -RequiredScopes @($requiredScopes | Sort-Object -Unique))) { return }
    $expectedFilterIds = @()
    if (14 -in $checkIds) {
        $baseline = Read-IntunerInput -Prompt 'Enter hygiene object IDs expected to have filters (comma-separated, NONE if unknown): ' -CacheKey 'hygiene.filterIds'
        if ([string]::IsNullOrWhiteSpace($baseline) -or $baseline -eq 'ESC') { return }
        if ($baseline.Trim() -ine 'NONE') { $expectedFilterIds = @($baseline.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Sort-Object -Unique) }
    }
    try {
        $data = Invoke-WithSpinner -Action { Get-IntunerHygieneData -Checks $checks }
        $findings = @(Find-IntunerHygieneIssues -Data $data -Checks $checks -ExpectedFilterIds $expectedFilterIds)
        foreach ($check in $checks) {
            Write-Host
            $rows = @($findings | Where-Object { $_.Check -eq $check.Id })
            Write-IntunerBold -Text ('#{0} - {1}' -f $check.Section, $check.Name) -ForegroundColor Cyan
            if ($rows.Count -and $check.Id -eq 3) {
                $displayRows = @($rows | ForEach-Object {
                    [pscustomobject]@{ Object = $_.Object; Category = $_.Category; Notes = $(if ($_.Severity -eq 'Review') { 'No assignments detected, please confirm manually before removal.' } else { $_.Evidence }); Id = $_.Id }
                })
                Write-IntunerTable -Rows $displayRows -Property @('Object', 'Category', 'Notes', 'Id') -TabTitle $check.TabTitle
            }
            elseif ($rows.Count) { Write-IntunerTable -Rows $rows -Property @('Object', 'Category', 'Severity', 'Evidence', 'Id') -TabTitle $check.TabTitle }
            else { Write-Host 'No candidates detected in assessed data.' -ForegroundColor White }
        }
        Write-IntunerReportWarnings -Warnings $data.Warnings
        if (@($findings | Where-Object { $_.Severity -eq 'Review' }).Count -gt 0) {
            Write-Host 'Review findings before acting. This scan does not modify or delete Intune objects.' -ForegroundColor Yellow
        }
    }
    catch { Write-Host ('Hygiene scan failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
    Wait-IntunerReport -ReturnMenu 'hygiene scanner'
}

function Show-IntunerHygieneMenu {
    <#
    .SYNOPSIS
        Offers the grouped Hygiene Scanner menu.
    .DESCRIPTION
        Accepts one immediate numbered/letter shortcut. Keeps Unused objects and Suspicious configuration sections; ENTER/ESC returns to report categories.
    .EXAMPLE
        Show-IntunerHygieneMenu
    .EXAMPLE
        Get-Help Show-IntunerHygieneMenu -Full
    .NOTES
        A-G select checks 10-16 immediately.
    .LINK
        https://learn.microsoft.com/intune/intune-service/fundamentals/reports
    #>
    while ($true) {
        Show-IntunerHeader -View 'Reports -> Hygiene Scanner'
        $checks = @(Get-IntunerHygieneChecks); $section = ''
        foreach ($check in $checks) {
            if ($check.Section -ne $section) {
                if ($section) { Write-Host }
                $section = $check.Section
                Write-IntunerBold -Text ('# {0}' -f $section) -ForegroundColor Cyan
            }
            $irKey = if ($check.Id -le 9) { [string]$check.Id } else { [string][char](65 + $check.Id - 10) }
            Write-IntunerMenuOption -Key $irKey -Text $check.Name
        }
        $choice = Read-IntunerInput -Prompt 'Select query: ' -SingleKey -ViewId 'reports.5'
        if ([string]::IsNullOrWhiteSpace($choice) -or $choice -eq 'ESC') { return }
        $checkId = 0
        if ($choice -match '^[A-G]$') { $checkId = [int][char]$choice.ToUpperInvariant() - [int][char]'A' + 10 }
        elseif ($choice -match '^\d{1,2}$') { $checkId = [int]$choice }
        if ($checkId -lt 1 -or $checkId -gt $checks.Count) { Write-Host ('Enter a query number 1-{0} or its letter shortcut.' -f $checks.Count) -ForegroundColor Yellow; continue }
        $selected = @($checks | Where-Object { $_.Id -eq $checkId })
        Invoke-IntunerReport -Action { Show-IntunerHygieneScan -Checks $selected }
    }
}
