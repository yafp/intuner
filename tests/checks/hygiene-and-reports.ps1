
try {
    & {
        foreach ($irName in @('Get-IntunerSearchCategories', 'Get-IntunerHygieneChecks', 'Get-IntunerSearchRank', 'ConvertFrom-IntunerSearchQuery', 'Write-IntunerReportWarnings', 'Read-IntunerMenuSelection', 'Read-IntunerPlatformSelection')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        $irReadme = Get-Content -LiteralPath (Join-Path $irProjectPath 'README.md') -Raw
        $irCountClaims = [regex]::Matches($irReadme, '(?i)Hygiene Scanner offers\s+(\d+)\s+review-only checks\b')
        if ($irCountClaims.Count -ne 1 -or [int]$irCountClaims[0].Groups[1].Value -ne @(Get-IntunerHygieneChecks).Count) {
            throw 'README Hygiene Scanner count must match the defined checks.'
        }
        if (@(Get-IntunerHygieneChecks | Where-Object { 'Available Catalog Settings' -in $_.Categories }).Count) { throw 'Catalog definitions must not enter hygiene scans.' }
        $irTerms = @(ConvertFrom-IntunerSearchQuery 'alpha beta')
        $irTitle = Get-IntunerSearchRank -Name 'Alpha control' -SearchableText 'Alpha control beta' -QueryTerms $irTerms -AllowPartialMatches
        $irDescription = Get-IntunerSearchRank -Name 'Other control' -SearchableText 'Other control alpha beta' -QueryTerms $irTerms -AllowPartialMatches
        $irRepeated = Get-IntunerSearchRank -Name 'Other control' -SearchableText 'Other control alpha beta alpha' -QueryTerms $irTerms -AllowPartialMatches
        $irPartial = Get-IntunerSearchRank -Name 'Alpha' -SearchableText ('Alpha ' * 100) -QueryTerms $irTerms -AllowPartialMatches
        if ($irTitle -le $irDescription -or $irRepeated -le $irDescription -or $irDescription -le $irPartial) { throw 'Ranking must reward titles, frequency and full term coverage without repetition overwhelming coverage.' }
        $irMessages = [collections.generic.list[string]]::new()
        function Write-Host { param($Object, $ForegroundColor) $irMessages.Add([string]$Object) }
        $irWarnings = @(1..30 | ForEach-Object { "Policy $_ assignments unavailable: HTTP 400: Missing assignments." })
        $irWarnings += @('Group membership unavailable for 12f33207-7281-416b-8c5d-7f5e1b62be14: Resource 12f33207-7281-416b-8c5d-7f5e1b62be14 does not exist.', 'Group membership unavailable for 1efa473f-bb46-4dcf-8b54-0672bb92c021: Resource 1efa473f-bb46-4dcf-8b54-0672bb92c021 does not exist.', 'Another failure')
        Write-IntunerReportWarnings -Warnings $irWarnings
        if ($irMessages.Count -ne 3 -or $irMessages[0] -notmatch '30 occurrences' -or $irMessages[1] -notmatch '2 occurrences' -or $irMessages[2] -notmatch '1 additional') { throw 'Repeated assignment and missing-group errors must be grouped and bounded.' }
        $irMessages.Clear()
        Write-IntunerReportWarnings -Warnings @('Assignments unavailable: error', 'Filter data unavailable: error', 'Coverage note') -MaxGroups 8
        if ($irMessages.Count -ne 3 -or ($irMessages -join ' ') -notmatch 'Assignments unavailable' -or ($irMessages -join ' ') -notmatch 'Filter data unavailable') { throw 'Warning summaries must be able to display all source failures.' }
        if ($functionBodies['Show-IntunerHygieneScan'] -notmatch 'Write-IntunerReportWarnings -Warnings \$data.Warnings') { throw 'Hygiene views must use bounded warning summaries.' }
        $irInputState = @{ Answers = [collections.generic.queue[string]]::new(); Modes = [collections.generic.list[bool]]::new() }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irInputState.Modes.Add([bool]$SingleKey); return $irInputState.Answers.Dequeue() }
        foreach ($irCase in @(@{ Key = '4'; Expected = '4' }, @{ Key = 'A'; Expected = '10' }, @{ Key = 'G'; Expected = '16' }, @{ Key = '0'; Expected = 'ALL' }, @{ Key = 'ESC'; Expected = 'ESC' })) {
            $irInputState.Answers.Enqueue($irCase.Key)
            if ((Read-IntunerMenuSelection -Prompt 'Select search categories: ' -ChoiceCount 16) -ne $irCase.Expected -or -not $irInputState.Modes[-1]) { throw 'Menu shortcuts must resolve immediately without ENTER.' }
        }
        $irInputState.Answers.Enqueue('M'); $irInputState.Answers.Enqueue('1,10,16')
        if ((Read-IntunerMenuSelection -Prompt 'Select search categories: ' -ChoiceCount 16) -ne '1,10,16' -or -not $irInputState.Modes[-2] -or $irInputState.Modes[-1]) { throw 'Global Search M must enable editable multi-selection.' }
        function Show-IntunerHeader { param($View) }
        function Write-IntunerMenuOption { param($Key, $Text) }
        $script:reportSelections = @{}
        $irInputState.Answers.Enqueue('1')
        if ((Read-IntunerPlatformSelection -ReportName 'Test' -AllowMultiple) -ne 'Windows' -or -not $irInputState.Modes[-1]) { throw 'Single platform choices must be immediate even when multi-selection is available.' }
        $script:reportSelections.Clear()
        $irInputState.Answers.Enqueue('M'); $irInputState.Answers.Enqueue('1,3')
        if (((Read-IntunerPlatformSelection -ReportName 'Test' -AllowMultiple) -join ',') -ne 'Windows,Android' -or $irInputState.Modes[-1]) { throw 'Explicit platform multi-selection must remain available.' }
        $script:reportSelections = $null
    }
}
catch { $failures.Add(('Hygiene and relevance core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        $definition = $functions | Where-Object Name -eq 'Read-IntunerInput' | Select-Object -First 1
        Set-Item -LiteralPath 'Function:\Read-IntunerInput' -Value $definition.Body.GetScriptBlock()
        $script:reportSelections = @{ 'search.term' = 'saved' }
        $script:irMenuSelections = @{ 'reports.2' = '3' }
        $script:irUiView = 'renamed display title'
        if ((Read-IntunerInput -Prompt 'New wording' -CacheKey 'search.term') -ne 'saved' -or
            (Read-IntunerInput -Prompt 'Different wording' -SingleKey -ViewId 'reports.2') -ne '3' -or
            $script:irMenuSelections.ContainsKey('reports.2')) {
            throw 'Cached answers and pending menu selections must use explicit identifiers, independent of display text.'
        }
    }
}
catch { $failures.Add(('Explicit input identifiers regression: {0}' -f $_.Exception.Message)) }
finally { $script:reportSelections = $null; $script:irMenuSelections = $null }

try {
    & {
        foreach ($name in @('Get-IntunerHygieneChecks', 'Show-IntunerHygieneScan')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value ($definition.Body.GetScriptBlock())
        }
        $expected = @(
            'Unused apps', 'Unused policies', 'Unused scripts', 'Unused filters', 'Targeted empty groups', 'Policies without success',
            'App assignment overlap', 'Group include/exclude overlap', 'User-targeted device settings', 'Device-targeted user settings',
            'Beta configurations', 'Possible script secrets', 'Missing script metadata', 'Missing assignment filters',
            'Policies with no applicable devices', 'Policies without descriptions'
        )
        $probe = @{ Tables = [collections.generic.list[object]]::new(); Empty = $false; Error = '' }
        function Get-IntunerSearchCategories { @(@{ Name = 'Apps'; Scopes = @() }) }
        $checks = @(Get-IntunerHygieneChecks)
        function Show-IntunerHeader { param($View) }
        function Test-GraphAccess { param($RequiredScopes) $true }
        function Read-IntunerInput { param($Prompt) 'NONE' }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-IntunerHygieneData { param($Checks) @{ Warnings = @() } }
        function Find-IntunerHygieneIssues {
            param($Data, $Checks, $ExpectedFilterIds)
            foreach ($check in $Checks) {
                if ($probe.Empty -and $check.Id -eq 1) { continue }
                [pscustomobject]@{ Check = $check.Id; Object = 'Example'; Category = 'Test'; Severity = 'Review'; Evidence = 'Evidence'; Id = 'id' }
            }
        }
        function Write-IntunerBold { param($Text, $ForegroundColor) }
        function Write-IntunerTable { param($Rows, $Property, $TabTitle) $probe.Tables.Add(@{ Title = $TabTitle; Rows = $Rows; Property = $Property }) }
        function Write-IntunerReportWarnings { param($Warnings) }
        function Write-Host { param($Object, $ForegroundColor) if ($Object -like 'Hygiene scan failed:*') { $probe.Error = $Object } }
        function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
        function Wait-IntunerReport { param($ReturnMenu) }
        Show-IntunerHygieneScan -Checks $checks
        if ($probe.Error -or ($probe.Tables.Title -join '|') -ne ($expected -join '|') -or
            @($probe.Tables.Title | Select-Object -Unique).Count -ne 16 -or 'Notes' -notin $probe.Tables[2].Property) {
            throw ('All sixteen checks must use their requested unique tab titles, including the scripts table: {0}' -f $probe.Error)
        }
        $probe.Tables.Clear(); $probe.Empty = $true
        Show-IntunerHygieneScan -Checks @($checks[0], $checks[2])
        if ($probe.Error -or $probe.Tables.Count -ne 1 -or $probe.Tables[0].Title -ne 'Unused scripts') {
            throw 'Checks without findings must retain their existing no-table behavior.'
        }
    }
}
catch { $failures.Add(('Hygiene tab-title regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerSearchCategories', 'Get-IntunerHygieneChecks', 'Get-IntunerHygieneData', 'Find-IntunerHygieneIssues')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        $irRequests = [collections.generic.list[string]]::new()
        function Get-IntunerBatchCollections {
            param($Collections)
            foreach ($irCollection in $Collections) {
                $irRequests.Add([string]$irCollection.Url)
                if ($irCollection.Url -match '/configurationSettings') { throw 'Catalog definitions must never be scanned for assignments.' }
                $irItems = [collections.generic.list[object]]::new()
                if ($irCollection.FirstPageOnly) { [pscustomobject]@{ Request = $irCollection; Items = $irItems; Errors = @('Group not found'); HasNext = $false }; continue }
                if ($irCollection.Url -match '/assignments$') {
                    $irItems.Add(@{ target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'missing-group'; deviceAndAppManagementAssignmentFilterId = 'used-filter' } })
                    $irItems.Add(@{ target = @{ '@odata.type' = '#microsoft.graph.exclusionGroupAssignmentTarget'; groupId = 'missing-group' } })
                }
                elseif ($irCollection.Path -eq 'deviceManagement/configurationPolicies') { $irItems.Add(@{ id = 'policy'; name = 'Test policy' }) }
                [pscustomobject]@{ Request = $irCollection; Items = $irItems; Errors = @() }
            }
        }
        function Get-IntunerAssignmentCollectionUri { param($CollectionPath, $Item) return "/$CollectionPath/$($Item.id)/assignments" }
        function Get-GraphCollection { param($Uri) return @(@{ id = 'used-filter'; displayName = 'Used' }, @{ id = 'unused-filter'; displayName = 'Unused' }) }
        function Invoke-MgGraphRequest { param($Method, $Uri, $ErrorAction) throw 'Request_ResourceNotFound: Group does not exist.' }
        function Get-GraphErrorDetail { param($ErrorRecord) return $ErrorRecord.Exception.Message }
        $irChecks = @(Get-IntunerHygieneChecks | Where-Object { $_.Id -in @(4, 5, 8) })
        $irData = Get-IntunerHygieneData -Checks $irChecks
        $irFindings = @(Find-IntunerHygieneIssues -Data $irData -Checks $irChecks)
        if ($irData.Objects.Count -ne 1 -or -not $irData.CompleteAssignments -or -not $irData.Objects[0].AssignmentsComplete -or @($irRequests | Where-Object { $_ -match '/assignments$' }).Count -ne 1) { throw 'Hygiene must load only assignable inventories and preserve complete assignment coverage.' }
        if (@($irFindings | Where-Object { $_.Check -eq 4 -and $_.Id -eq 'unused-filter' }).Count -ne 1 -or @($irFindings | Where-Object { $_.Id -eq 'used-filter' }).Count) { throw 'Unused-filter findings must respect actual assignment references.' }
        if (@($irFindings | Where-Object { $_.Check -eq 8 -and $_.Id -eq 'policy' }).Count -ne 1) { throw 'Include/exclude conflicts must remain detectable.' }
        if ($irData.GroupCounts.ContainsKey('missing-group') -or @($irFindings | Where-Object { $_.Check -eq 5 -and $_.Severity -eq 'Unassessed' }).Count -ne 1 -or @($irFindings | Where-Object { $_.Check -eq 5 -and $_.Severity -ne 'Unassessed' }).Count) { throw 'Missing group membership must be unassessed, never an empty-group finding.' }
    }
}
catch { $failures.Add(('Hygiene data flow core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Get-IntunerHygieneChecks', 'Get-IntunerHygieneData', 'Find-IntunerHygieneIssues')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
        }
        function Get-IntunerSearchCategories { @(@{ Name = 'Configuration Policies'; Endpoints = @(@{ Path = 'deviceManagement/configurationPolicies'; Property = 'name' }) }) }
        function Get-IntunerBatchCollections {
            param($Collections)
            foreach ($request in $Collections) {
                $items = [collections.generic.list[object]]::new()
                if ($request.Path) {
                    foreach ($id in @('empty', 'blank', 'described', 'unknown')) { $items.Add(@{ id = $id; name = $id }) }
                }
                elseif ($request.Url -match '/empty$') { $items.Add(@{ id = 'empty'; description = $null }) }
                elseif ($request.Url -match '/blank$') { $items.Add([pscustomobject]@{ id = 'blank'; description = '  ' }) }
                elseif ($request.Url -match '/described$') { $items.Add(@{ id = 'described'; description = 'Documented' }) }
                else { $items.Add(@{ id = 'unknown' }) }
                [pscustomobject]@{ Request = $request; Items = $items; Errors = @() }
            }
        }
        $checks = @(Get-IntunerHygieneChecks | Where-Object Id -eq 16)
        $data = Get-IntunerHygieneData -Checks $checks
        $findings = @(Find-IntunerHygieneIssues -Data $data -Checks $checks)
        if ((@($findings | Where-Object Severity -eq 'Review' | ForEach-Object Id | Sort-Object) -join ',') -ne 'blank,empty' -or
            @($findings | Where-Object Severity -eq 'Unassessed').Count -ne 1 -or $data.Warnings.Count -ne 1) {
            throw ('Description checks must report blank values and mark missing metadata unassessed. Objects: {0}; categories: {1}; findings: {2}; warnings: {3}' -f (($data.Objects | ForEach-Object { $_.Id + ':' + $_.Category + ':' + $_.MetadataComplete }) -join ','), ($checks[0].Categories -join ','), (($findings | ForEach-Object { $_.Id + ':' + $_.Severity + ':' + $_.Evidence }) -join ','), $data.Warnings.Count)
        }
    }
}
catch { $failures.Add(('Hygiene missing-description regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerSearchCategories', 'Get-IntunerHygieneChecks', 'Get-IntunerHygieneData', 'Find-IntunerHygieneIssues')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        function Get-IntunerBatchCollections {
            param($Collections)
            foreach ($request in $Collections) {
                $items = [collections.generic.list[object]]::new()
                if ($request.FirstPageOnly) {
                    $errors = if (Test-IntunerGraphCollectionResponse -Response $irMembershipBody) { @() } else { @('invalid collection') }
                    if (-not $errors.Count) { foreach ($member in $irMembershipBody.value) { $items.Add($member) } }
                    [pscustomobject]@{ Request = $request; Items = $items; Errors = $errors; HasNext = [bool]$irMembershipBody.'@odata.nextLink' }
                    continue
                }
                if ($request.Url -match '/assignments$') { $items.Add(@{ target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'group' } }) }
                elseif ($request.Path -eq 'deviceAppManagement/mobileApps') { $items.Add(@{ id = 'app'; displayName = 'App' }) }
                [pscustomobject]@{ Request = $request; Items = $items; Errors = @() }
            }
        }
        function Get-IntunerAssignmentCollectionUri { param($CollectionPath, $Item) "/$CollectionPath/$($Item.id)/assignments" }
        $irChecks = @(Get-IntunerHygieneChecks | Where-Object Id -eq 5)
        foreach ($irCase in @(@{ Body = @{}; Expected = 'unknown' }, @{ Body = @{ value = $null }; Expected = 'unknown' }, @{ Body = @{ value = @() }; Expected = 'empty' }, @{ Body = @{ value = @(@{ id = 'member' }) }; Expected = 'nonempty' })) {
            $irMembershipBody = $irCase.Body
            $data = Get-IntunerHygieneData -Checks $irChecks
            $findings = @(Find-IntunerHygieneIssues -Data $data -Checks $irChecks)
            if ($irCase.Expected -eq 'unknown' -and ($data.GroupCounts.ContainsKey('group') -or $data.Warnings.Count -eq 0 -or @($findings | Where-Object Severity -eq 'Unassessed').Count -ne 1)) { throw 'Malformed membership must remain unassessed with a warning.' }
            if ($irCase.Expected -eq 'empty' -and ($data.GroupCounts['group'] -ne 0 -or @($findings | Where-Object Severity -eq 'Review').Count -ne 1)) { throw 'A confirmed empty group must remain a review finding.' }
            if ($irCase.Expected -eq 'nonempty' -and ($data.GroupCounts['group'] -ne 1 -or $findings.Count -ne 0)) { throw 'A nonempty group must not be reported as empty.' }
        }
    }
}
catch { $failures.Add(('Hygiene membership validation regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Test-IntunerGraphCollectionResponse', 'Get-IntunerSearchCategories', 'Get-IntunerHygieneChecks', 'Get-IntunerHygieneData', 'Find-IntunerHygieneIssues', 'Get-IntunerBatchCollections', 'Get-IntunerAssignmentCollectionUri', 'Show-IntunerHygieneScan')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        function Get-IntunerGraphEndpoint { 'https://graph.microsoft.com' }
        function Invoke-GraphBatch {
            param($Requests, $ApiVersion)
            foreach ($request in $Requests) {
                $body = switch -Regex ($request.url) {
                    '^/deviceAppManagement/mobileApps\?' { @{ value = @(@{ id = 'assigned'; displayName = 'Assigned'; isAssigned = $true }, @{ id = 'empty'; displayName = 'Empty'; isAssigned = $false }, @{ id = 'contradiction'; displayName = 'Contradiction'; isAssigned = $true }, @{ id = 'invalid'; displayName = 'Invalid'; isAssigned = $false }, @{ id = 'failed'; displayName = 'Failed'; isAssigned = $false }) }; break }
                    '/assigned/assignments$' { @{ value = @(); '@odata.nextLink' = 'https://graph.microsoft.com/beta/next-assignment' }; break }
                    '^/next-assignment$' { @{ value = @(@{ id = 'assignment'; intent = 'required' }) }; break }
                    '/invalid/assignments$' { @{}; break }
                    '/failed/assignments$' { $null; break }
                    default { @{ value = @() } }
                }
                if ($null -eq $body) { @{ id = $request.id; status = 403; body = @{ error = @{ message = 'Denied' } } } }
                else { @{ id = $request.id; status = 200; body = $body } }
            }
        }
        $irChecks = @(Get-IntunerHygieneChecks | Where-Object { $_.Id -eq 1 })
        $irData = Get-IntunerHygieneData -Checks $irChecks
        $irFindings = @(Find-IntunerHygieneIssues -Data $irData -Checks $irChecks)
        $irReviews = @($irFindings | Where-Object Severity -eq 'Review')
        if ($irReviews.Count -ne 1 -or $irReviews[0].Id -ne 'empty' -or $irData.CompleteAssignments -or @($irFindings | Where-Object Severity -eq 'Unassessed').Count -ne 1 -or $irData.Warnings.Count -ne 3) { throw 'Assignment pagination, empty, conflicting, malformed and denied responses must not create false findings.' }
        if (@($irData.Objects | Where-Object { $_.Id -eq 'assigned' -and $_.Assignments.Count -eq 1 -and $_.AssignmentsComplete }).Count -ne 1) { throw 'Paged app assignments must be preserved.' }

        $irMessages = [collections.generic.list[string]]::new()
        $irViews = [collections.generic.list[string]]::new()
        function Show-IntunerHeader { param($View) $irViews.Add($View) }
        function Test-GraphAccess { param($RequiredScopes) $true }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Write-Host { param($Object, $ForegroundColor) $irMessages.Add([string]$Object) }
        function Write-IntunerBold { param($Text, $ForegroundColor) }
        function Write-IntunerTable { param($Rows, $Property) }
        function Write-IntunerReportWarnings { param($Warnings) }
        function Wait-IntunerReport { param($ReturnMenu) }
        function Get-IntunerHygieneData { param($Checks) @{ Warnings = @() } }
        function Find-IntunerHygieneIssues { param($Data, $Checks, $ExpectedFilterIds) $irScanFindings }
        foreach ($irCase in @(@{ Rows = @(); Expected = 0 }, @{ Rows = @(@{ Check = 1; Severity = 'Unassessed' }); Expected = 0 }, @{ Rows = @(@{ Check = 1; Severity = 'Review' }); Expected = 1 })) {
            $irScanFindings = $irCase.Rows
            $irMessages.Clear()
            Show-IntunerHygieneScan -Checks $irChecks
            if ($irViews[-1] -ne ('Reports -> Hygiene Scanner -> {0} -> {1}' -f $irChecks[0].Section, $irChecks[0].Name)) { throw 'Hygiene findings must use their report-category breadcrumb.' }
            if (@($irMessages | Where-Object { $_ -like 'Review findings before acting*' }).Count -ne $irCase.Expected) { throw 'Review warning must appear only for review findings.' }
        }
    }
}
catch { $failures.Add(('Hygiene assignment and warning regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Get-IntunerSearchCategories', 'Get-IntunerHygieneChecks', 'Show-IntunerHygieneScan', 'Find-IntunerHygieneIssues')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        $checks = @(Get-IntunerHygieneChecks)
        if ($checks.Count -ne 16 -or (($checks | ForEach-Object { $_.Id }) -join ',') -ne ((1..16) -join ',') -or $checks[6].Name -ne 'App assignment overlap' -or $checks[15].Name -ne 'Policies without descriptions') { throw 'Hygiene checks must include the description check with consecutive IDs.' }
        $scriptCheck = @($checks | Where-Object Id -eq 3)
        $data = @{ Objects = @(
            [pscustomobject]@{ Id = 'empty'; Name = 'Empty'; Category = 'Scripts'; Assignments = @(); AssignmentsComplete = $true },
            [pscustomobject]@{ Id = 'unknown'; Name = 'Unknown'; Category = 'Scripts'; Assignments = @(); AssignmentsComplete = $false },
            [pscustomobject]@{ Id = 'assigned'; Name = 'Assigned'; Category = 'Remediations'; Assignments = @(@{ id = 'a' }); AssignmentsComplete = $true }
        ); CompleteAssignments = $false; Warnings = @() }
        $findings = @(Find-IntunerHygieneIssues -Data $data -Checks $scriptCheck)
        if (@($findings | Where-Object Severity -eq 'Review').Count -ne 1 -or @($findings | Where-Object Severity -eq 'Unassessed').Count -ne 1) { throw 'Only confirmed empty assignment collections are findings; incomplete coverage must be retained.' }
        $probe = @{ Rows = @(); Property = @() }
        function Show-IntunerHeader { param($View) }
        function Test-GraphAccess { param($RequiredScopes) $true }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-IntunerHygieneData { param($Checks) $data }
        function Write-Host { param($Object, $ForegroundColor) }
        function Write-IntunerBold { param($Text, $ForegroundColor) }
        function Write-IntunerTable { param($Rows, $Property) $probe.Rows = @($Rows); $probe.Property = @($Property) }
        function Write-IntunerReportWarnings { param($Warnings) }
        function Wait-IntunerReport { param($ReturnMenu) }
        Show-IntunerHygieneScan -Checks $scriptCheck
        if (($probe.Property -join ',') -ne 'Object,Category,Notes,Id' -or $probe.Rows[0].Notes -ne 'No assignments detected, please confirm manually before removal.' -or $probe.Rows[1].Notes -notmatch 'coverage incomplete') { throw 'Script findings must show Notes and preserve incomplete-coverage information.' }
    }
}
catch { $failures.Add(('Hygiene script notes regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Write-IntunerCountHeader', 'Show-RemediationsOverviewReport')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        $probe = @{ Output = [collections.generic.list[object]]::new(); Count = 0; Scopes = @() }
        $oldActive = $script:irUiActive; $oldRendering = $script:irUiRenderingTable; $oldWidth = $script:irUiTableWidth; $oldScopes = $script:scriptReportScopes
        try {
        $script:irUiActive = $false
        $script:irUiRenderingTable = $true
        $script:irUiTableWidth = 60
        $script:scriptReportScopes = @('DeviceManagementScripts.Read.All')
        function Get-IntunerLayout { param($Width, $Height) @{ ContentWidth = 62 } }
        function Write-Host { param($Object, $ForegroundColor) $probe.Output.Add(@{ Text = [string]$Object; Color = [string]$ForegroundColor }) }
        function Write-IntunerBold { param($Text, $ForegroundColor) $probe.Output.Add(@{ Text = [string]$Text; Color = [string]$ForegroundColor }) }
        function Show-IntunerHeader { param($View) }
        function Test-GraphAccess { param($RequiredScopes) $probe.Scopes = @($RequiredScopes); $true }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-IntunerAssignedObjects { param($CollectionUri) for ($i = 0; $i -lt $probe.Count; $i++) { [pscustomobject]@{ Item = @{ id = "$i"; displayName = "Package $i" }; Assignments = @(); Error = $null } } }
        function Get-IntunerReportDevices { throw 'Device inventory must not be queried.' }
        function Write-IntunerReportCount { param($Label, $Count, $Total, $Color, [switch]$Bold) $probe.Output.Add(@{ Text = $Label; Color = $Color }) }
        function Wait-IntunerReport { param($ReturnMenu, $UnlinkedRows) }
        function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
        foreach ($case in @(@{ Count = 0; Color = 'Yellow' }, @{ Count = 179; Color = 'Yellow' }, @{ Count = 180; Color = 'Red' }, @{ Count = 200; Color = 'Red' })) {
            $probe.Output.Clear(); $probe.Count = $case.Count
            Show-RemediationsOverviewReport
            $notice = @($probe.Output | Where-Object { $_.Text -like 'Notice:*' })
            if ($notice.Count -ne 1 -or $notice[0].Color -ne $case.Color -or $probe.Output[0].Text -notmatch '^Result\s+Count\s+%$' -or @($probe.Output | Where-Object { $_.Text -like 'Overall Windows devices*' }).Count -or ($probe.Scopes -join ',') -ne 'DeviceManagementScripts.Read.All') { throw "Remediation report layout, scope, or threshold failed at $($case.Count)." }
            $noticeIndex = $probe.Output.IndexOf($notice[0])
            if ($noticeIndex -lt 1 -or $probe.Output[$noticeIndex - 1].Text -ne '') { throw 'Remediation limit notice must follow a blank line.' }
        }
        }
        finally {
            $script:irUiActive = $oldActive; $script:irUiRenderingTable = $oldRendering; $script:irUiTableWidth = $oldWidth; $script:scriptReportScopes = $oldScopes
        }
    }
}
catch { $failures.Add(('Remediations overview layout regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        $irParsedFunction = ($functions | Where-Object Name -eq 'Show-IntunerAppReport' | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        $irReport = @{ Rows = [collections.generic.list[object]]::new(); Titles = [collections.generic.list[string]]::new(); Warnings = @(); Counts = @{}; Fail = $false; Multiple = $false; Audit = $false }
        function Test-GraphAccess { param($RequiredScopes) $true }
        function Show-IntunerHeader { param($View) }
        function Invoke-WithSpinner { param($Action) & $Action }
        function New-ManagedDeviceCollectionUri { param($Platforms, $Select) 'devices' }
        function Get-IntunerReportDevices { param($Platforms, $Select) Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $Platforms -Select $Select) }
        function Get-GraphCollection { param($Uri) @() }
        function Get-IntunerAssignedObjects {
            param($CollectionUri, $Platforms)
            [pscustomobject]@{ Item = @{ id = 'app'; displayName = 'Test app' }; Error = ''; Assignments = @(@{ intent = 'required'; target = @{} }) }
            if ($irReport.Audit) {
                [pscustomobject]@{ Item = @{ id = 'unassigned'; displayName = 'Empty app' }; Error = ''; Assignments = @() }
                [pscustomobject]@{ Item = @{ id = 'denied'; displayName = 'Denied app' }; Error = 'HTTP 403'; Assignments = @(@{ intent = 'required'; target = @{} }) }
            }
        }
        function Get-IntunerAppPlatforms { param($App) 'Windows' }
        function Get-IntunerReportRows {
            param($Action, $Name, $Select)
            if ($irReport.Fail) { throw 'report failed' }
            if ($Action -ne 'getAppsInstallSummaryReport' -or $Name -ne 'AppInstallStatusAggregate') { throw 'Wrong app report.' }
            $row = [pscustomobject]@{ ApplicationId = 'app'; AppVersion = '1'; FailedDeviceCount = 2; PendingInstallDeviceCount = 3; InstalledDeviceCount = 4; NotInstalledDeviceCount = 5; NotApplicableDeviceCount = 6 }
            $row
            if ($irReport.Multiple) { [pscustomobject]@{ ApplicationId = 'app'; AppVersion = '2'; FailedDeviceCount = 1; PendingInstallDeviceCount = 0; InstalledDeviceCount = 1; NotInstalledDeviceCount = 0; NotApplicableDeviceCount = 0 } }
        }
        function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
        function Write-IntunerReportCount {
            param($Label, $Count, $Total, [switch]$Bold, $Color)
            if ($Label -like 'Overall * devices') { $irReport.Platform = $Label }
            if ($irReport.Platform -eq 'Overall Windows devices') { $irReport.Counts[$Label] = $Count }
        }
        function Write-IntunerCountHeader { param($ItemName) }
        function Write-IntunerTable { param($Rows, $Property, $TabTitle) if ($TabTitle) { $irReport.Titles.Add([string]$TabTitle) }; foreach ($row in $Rows) { $irReport.Rows.Add($row) } }
        function Write-IntunerReportWarnings { param($Warnings) $irReport.Warnings = @($Warnings) }
        function Write-Host { param($Object, $ForegroundColor) }
        function Wait-IntunerReport { param($ReturnMenu) }
        Show-IntunerAppReport -Kind Deployment
        $row = $irReport.Rows[0]
        if ($row.Failed -ne 2 -or $row.Pending -ne 3 -or $row.Success -ne 4 -or $row.Other -ne 11 -or $row.Devices -ne 20 -or $row.Errors -ne 'Unavailable' -or
            $irReport.Titles.Count -ne 6 -or $irReport.Titles[0] -ne 'Windows (1 apps)' -or @($irReport.Titles | Select-Object -Unique).Count -ne 6 -or
            @($irReport.Counts.Keys | Where-Object { $_ -like 'Overall * devices' }).Count -gt 0) { throw 'Deployment health must show one unique platform/count tab, without an extra device-count summary, and retain valid aggregate counts.' }
        $irReport.Rows.Clear(); $irReport.Titles.Clear(); $irReport.Multiple = $true
        Show-IntunerAppReport -Kind Deployment
        if ($irReport.Rows[0].Failed -ne 'Unavailable' -or ($irReport.Warnings -join ' ') -notmatch 'multiple or duplicate') { throw 'Multiple-version aggregates must remain unavailable rather than summing potentially overlapping devices.' }
        $irReport.Rows.Clear(); $irReport.Titles.Clear(); $irReport.Fail = $true
        Show-IntunerAppReport -Kind Deployment
        if ($irReport.Rows[0].Failed -ne 'Unavailable' -or ($irReport.Warnings -join ' ') -notmatch 'report failed') { throw 'Failed aggregates must remain unavailable and display the failure.' }
        $irReport.Rows.Clear(); $irReport.Titles.Clear(); $irReport.Audit = $true
        $irAuditData = [pscustomobject]@{ Devices = @(); Entries = @(Get-IntunerAssignedObjects) }
        Show-IntunerAppReport -Kind Audit -SelectedPlatforms @('Windows') -ReportData $irAuditData
        if ($irReport.Counts['Unassigned apps'] -ne 1 -or $irReport.Counts['Assignments unavailable'] -ne 1 -or $irReport.Counts['Apps with required assignments'] -ne 1 -or @($irReport.Rows | Where-Object { $_.Application -eq 'Denied app' -and $_.Intent -eq 'Unavailable' }).Count -ne 1 -or ($irReport.Warnings -join ' ') -notmatch 'HTTP 403') { throw 'Assignment failures and partial results must be unavailable, not unassigned or included in intent counts.' }
    }
}
catch { $failures.Add(('Deployment aggregate regression: {0}' -f $_.Exception.Message)) }
