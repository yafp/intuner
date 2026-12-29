
try {
    & {
        foreach ($irName in @('Write-IntunerTable', 'Write-IntunerSearchMatch', 'Invoke-UserLookup', 'Show-IntunerGlobalSearch', 'Get-IntunerSearchCategories', 'Show-IntunerHygieneMenu', 'Get-IntunerHygieneChecks')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        $irProbe = @{ Lines = [collections.generic.list[string]]::new(); Colors = [collections.generic.list[object]]::new(); Pending = ''; Width = 110; Answer = 'ESC'; Choices = @(); Prompts = [collections.generic.list[string]]::new() }
        $script:irUiActive = $false
        $script:irUiRenderingTable = $false
        function Get-IntunerLayout { param($Width, $Height) return @{ ContentWidth = $irProbe.Width + 2 } }
        function Write-Host {
            param($Object, $ForegroundColor, [switch]$NoNewline)
            $irProbe.Colors.Add(@{ Text = [string]$Object; Color = [string]$ForegroundColor })
            $irProbe.Pending += [string]$Object
            if (-not $NoNewline) { $irProbe.Lines.Add($irProbe.Pending); $irProbe.Pending = '' }
        }
        function Write-IntunerBold { param($Text, $ForegroundColor) Write-Host $Text -ForegroundColor $ForegroundColor }
        $irDeviceRow = [pscustomobject]@{ Number = 1; Name = 'HOST-01'; OS = 'Windows'; Vendor = 'Vendor'; Serial = 'ABC123'; 'Last Sync' = '2026-11-11 08:15' }
        foreach ($irWidth in @(52, 62, 110)) {
            $irProbe.Width = $irWidth; $irProbe.Lines.Clear()
            Write-IntunerTable -Rows @($irDeviceRow) -Property @('Number', 'Name', 'OS', 'Vendor', 'Serial', 'Last Sync') -SearchTerm 'HOST'
            if ($irProbe.Lines[0] -notmatch '^Number\s+Name' -or $irProbe.Lines[2] -notmatch '^1\s+HOST' -or @($irProbe.Lines | Where-Object { $_.Length -gt $irWidth }).Count) { throw ('Device numbering must start at the left edge and table rows must fit at width {0}. Lines: [{1}]' -f $irWidth, ($irProbe.Lines -join '] [')) }
            if ($irWidth -eq 110 -and ($irProbe.Lines[0] -notmatch 'OS\s+Vendor\s+Serial\s+Last Sync' -or ($irProbe.Lines -join ' ') -notmatch '2026-11-11 08:15')) { throw 'Wide device results must retain all six columns and the last-sync value.' }
            $irProbe.Lines.Clear(); $irProbe.Colors.Clear()
            Write-IntunerSearchMatch -Rows @([pscustomobject]@{ Number = 1; Name = 'Person'; UPN = 'person.long@contoso.com'; State = 'enabled' }, [pscustomobject]@{ Number = 2; Name = 'Person 2'; UPN = 'person2@contoso.com'; State = 'disabled' }) -SearchTerm 'person'
            if ($irProbe.Lines[0] -notmatch '^Number\s+Name\s+UPN\s+State' -or @($irProbe.Lines | Where-Object { $_.Length -gt $irWidth }).Count -or @($irProbe.Colors | Where-Object { $_.Text -eq 'enabled' -and $_.Color -eq 'White' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text -eq 'disabled' -and $_.Color -eq 'Yellow' }).Count -ne 1) { throw 'User results must fit and color enabled/disabled states correctly.' }
            if ($irWidth -eq 110 -and ($irProbe.Lines -join ' ') -notmatch 'person.long@contoso.com') { throw 'UPN must use the available width rather than the old 18-character cap.' }
        }
        $irProbe.Colors.Clear(); $irProbe.Lines.Clear()
        Write-IntunerTable -Rows @([pscustomobject]@{ Activity = 'Sync'; Result = 'Success' }, [pscustomobject]@{ Activity = 'Wipe'; Result = 'failure' }, [pscustomobject]@{ Activity = 'Other'; Result = 'unknown' }) -Property @('Activity', 'Result') -ColorResult
        if (@($irProbe.Colors | Where-Object { $_.Text.Trim() -eq 'Success' -and $_.Color -eq 'Green' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text.Trim() -eq 'failure' -and $_.Color -eq 'Red' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text.Trim() -eq 'unknown' -and $_.Color -eq 'Yellow' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text -match 'Wipe' -and $_.Color -ne 'White' }).Count -ne 0) { throw 'Audit Result must distinguish success, failures and unknown states without coloring other columns.' }
        $irProbe.Colors.Clear(); $irProbe.Lines.Clear()
        Write-IntunerTable -Rows @([pscustomobject]@{ Name = 'A'; Management = 'Intune'; COMPLIANCE = 'compliant' }, [pscustomobject]@{ Name = 'B'; Management = 'Entra association only'; COMPLIANCE = 'noncompliant' }) -Property @('Name', 'Management', 'COMPLIANCE') -ColorCompliance -ColorManagement
        if (@($irProbe.Colors | Where-Object { $_.Text.Trim() -eq 'Intune' -and $_.Color -eq 'White' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text -match 'Entra' -and $_.Color -eq 'Yellow' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text.Trim() -eq 'compliant' -and $_.Color -eq 'Green' }).Count -ne 1 -or @($irProbe.Colors | Where-Object { $_.Text.Trim() -eq 'noncompliant' -and $_.Color -eq 'Red' }).Count -ne 1) { throw 'Management warnings and compliance colors must coexist in the same table.' }
        $irProbe.Width = 52; $irProbe.Colors.Clear(); $irProbe.Lines.Clear()
        Write-IntunerTable -Rows @([pscustomobject]@{ Name = 'A'; OS = 'Windows'; Relationship = 'owned'; Management = 'Entra association only'; Compliance = 'unknown'; LastSync = '' }) -Property @('Name', 'OS', 'Relationship', 'Management', 'Compliance', 'LastSync') -ColorCompliance -ColorManagement
        if (@($irProbe.Colors | Where-Object { $_.Text -match 'Entra' -and $_.Color -eq 'Yellow' }).Count -ne 1 -or @($irProbe.Lines | Where-Object { $_.Length -gt 52 }).Count) { throw 'Management warnings must remain visible and fit in narrow tables.' }
        $irProbe.Width = 110; $irProbe.Colors.Clear(); $irProbe.Lines.Clear()
        Write-IntunerTable -Rows @([pscustomobject]@{ Policy = 'Policy with a long descriptive name'; NonCompliantDevices = 5; PercentOfPlatform = '1.00%' }) -Property @('Policy', 'NonCompliantDevices', 'PercentOfPlatform')
        if ($irProbe.Lines[0].IndexOf('NonCompliantDevices') -lt 55) { throw 'Policy names must receive the majority of available table width.' }
        foreach ($irWidth in @(52, 110)) {
            $irProbe.Width = $irWidth; $irProbe.Lines.Clear()
            Write-IntunerTable -Rows @([pscustomobject]@{ Setting = 'Require secure boot'; Devices = 23; Platform = 'windows10AndLater' }) -Property @('Setting', 'Devices', 'Platform')
            if ($irProbe.Lines[0].IndexOf('Devices') -lt ($irWidth - 32) -or $irProbe.Lines[2] -notmatch 'Require secure boot\s+23\s+windows10AndLater' -or @($irProbe.Lines | Where-Object { $_.Length -gt $irWidth }).Count) { throw 'Compliance settings must use spare width while retaining complete count and platform columns.' }
        }
        function Show-IntunerHeader { param($View) $irProbe.View = $View }
        function Write-IntunerMenuOption { param($Key, $Text) Write-Host ("[$Key] $Text") }
        function Read-IntunerMenuSelection { param($Prompt, $ChoiceCount) $irProbe.Prompt = $Prompt; return 'ESC' }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irProbe.Prompt = $Prompt; return 'ESC' }
        foreach ($irMenu in @('Show-IntunerGlobalSearch', 'Show-IntunerHygieneMenu')) {
            $irProbe.Lines.Clear()
            & $irMenu
            $irAllIndex = $irProbe.Lines.FindIndex([Predicate[string]]{ param($irText) $irText -match '^\[0\]' })
            $irUsersIndex = $irProbe.Lines.FindIndex([Predicate[string]]{ param($irText) $irText -eq '[9] Users' })
            if (($irMenu -eq 'Show-IntunerGlobalSearch' -and ($irUsersIndex -lt 0 -or $irAllIndex -ne ($irUsersIndex + 2) -or $irProbe.Lines[$irUsersIndex + 1] -ne '')) -or
                ($irMenu -eq 'Show-IntunerHygieneMenu' -and $irAllIndex -ge 0) -or
                @($irProbe.Lines | Where-Object { $_ -match '^\[[1-9A-G]\] \d+ - ' }).Count) {
                throw 'Search must place [9] Users before a blank separator and All categories, and Hygiene must omit that option and duplicate numbers.'
            }
            if ($irMenu -eq 'Show-IntunerHygieneMenu') {
                if ($irProbe.View -ne 'Reports -> Hygiene Scanner') { throw 'The Hygiene Scanner menu must use its report-category breadcrumb.' }
                $unusedIndex = $irProbe.Lines.FindIndex([Predicate[string]]{ param($irText) $irText -eq '# Unused objects' })
                $suspiciousIndex = $irProbe.Lines.FindIndex([Predicate[string]]{ param($irText) $irText -eq '# Suspicious configurations' })
                if ($irProbe.Prompt -ne 'Select query: ' -or $unusedIndex -ne 0 -or $suspiciousIndex -le $unusedIndex -or $irProbe.Lines[$suspiciousIndex - 1] -ne '' -or @($irProbe.Lines | Where-Object { $_ -match '^\[M\]' }).Count) { throw 'Hygiene must omit the initial heading gap and multiple-query action while retaining its section separator.' }
            }
        }
        function Test-GraphAccess { param($RequiredScopes) return $true }
        function Get-MgContext { return @{ AuthType = 'Delegated'; Account = 'user' } }
        function Test-IntunerApplicationAuth { param($Context) return $Context.AuthType -eq 'AppOnly' }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-GraphErrorDetail { param($ErrorRecord) return $ErrorRecord.Exception.Message }
        function Find-IntunerLookupMatches { param($Collection, $SearchTerm, $Select) return @(@{ displayName = 'Person'; userPrincipalName = 'person@contoso.com'; accountEnabled = $true }, @{ displayName = 'Person 2'; userPrincipalName = 'person2@contoso.com'; accountEnabled = $false }) }
        function Write-IntunerSearchMatch { param($Rows, $SearchTerm) $irProbe.Choices = $Rows }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irProbe.Prompt = $Prompt; return $irProbe.Answer }
        foreach ($irAnswer in @('', 'ESC')) {
            $irProbe.Answer = $irAnswer
            if ((Invoke-UserLookup -Identity 'person') -ne $irAnswer -or $irProbe.Prompt -ne 'Select a user number: ' -or ($irProbe.Choices.State -join ',') -ne 'enabled,disabled') { throw 'User chooser must preserve ENTER/ESC navigation, state values and its concise prompt.' }
        }
        $irProbe.Answers = [collections.generic.queue[string]]::new()
        $irProbe.Tables = [collections.generic.list[object]]::new()
        $irProbe.ScreenTables = [collections.generic.list[object]]::new()
        $irProbe.TabSnapshots = [collections.generic.list[string]]::new()
        $irProbe.RelatedCalls = [collections.generic.list[string]]::new()
        $irProbe.Scopes = [collections.generic.list[string]]::new()
        $script:userLookupScopes = @('User.Read.All')
        function Find-IntunerLookupMatches { param($Collection, $SearchTerm, $Select) return @([pscustomobject]@{ id = 'user-id'; displayName = 'Person'; userPrincipalName = 'person@contoso.com'; assignedLicenses = @(@{ skuId = 'sku-id' }) }) }
        function Test-GraphAccess { param($RequiredScopes) $irProbe.Scopes.Add(($RequiredScopes -join ',')); return $true }
        function Read-IntunerInput {
            param($Prompt, [switch]$SingleKey)
            $irProbe.Prompts.Add([string]$Prompt)
            $irProbe.TabSnapshots.Add((($irProbe.ScreenTables.TabTitle -join ',') + '|' + $script:irUiSelectedTab))
            $profileTabs = @($irProbe.ScreenTables | Where-Object { $_.TabTitle -eq 'Profile' })
            if ($profileTabs.Count -ne 1 -or @($profileTabs[0].Rows | Where-Object { $_.Property -eq 'Name' -and $_.Value -eq 'Person' }).Count -ne 1) {
                throw 'User actions must leave the default profile intact on every redraw.'
            }
            return $irProbe.Answers.Dequeue()
        }
        function Show-IntunerHeader { param($View) $irProbe.ScreenTables.Clear() }
        function Write-IntunerTable { param($Rows, $Property, $TabTitle, $EmptyMessage, [switch]$HighlightFalseValue, [switch]$ColorCompliance, [switch]$ColorManagement) $table = @{ Rows = @($Rows); Property = @($Property); TabTitle = $TabTitle; EmptyMessage = $EmptyMessage }; $irProbe.Tables.Add($table); $irProbe.ScreenTables.Add($table) }
        function Get-IntunerUserDevices {
            param($User)
            $irProbe.RelatedCalls.Add('devices')
            $serial = if ($irProbe.DeviceFailure) { 'RETRY-{0}' -f @($irProbe.RelatedCalls | Where-Object { $_ -eq 'devices' }).Count } else { 'SERIAL-01' }
            return [pscustomobject]@{ Rows = @([pscustomobject]@{ Name = 'HOST-01'; Serial = $serial }); Warnings = $(if ($irProbe.DeviceFailure) { @('incomplete') } else { @() }) }
        }
        function Get-IntunerLicenseReference {
            if ($irProbe.ReferenceFailure) { throw 'Reference offline' }
            return @(
                [pscustomobject]@{ GUID = 'sku-id'; String_Id = 'M365'; Product_Display_Name = 'Microsoft 365'; Service_Plan_Id = 'plan-id'; Service_Plan_Name = 'EXCHANGE_CODE'; Service_Plans_Included_Friendly_Names = 'Exchange Online' },
                [pscustomobject]@{ GUID = 'ambiguous'; String_Id = 'AMBIG'; Product_Display_Name = 'Product A'; Service_Plan_Id = 'shared-plan'; Service_Plan_Name = 'SHARED'; Service_Plans_Included_Friendly_Names = 'Service A' },
                [pscustomobject]@{ GUID = 'ambiguous'; String_Id = 'AMBIG'; Product_Display_Name = 'Product B'; Service_Plan_Id = 'shared-plan'; Service_Plan_Name = 'SHARED'; Service_Plans_Included_Friendly_Names = 'Service B' }
            )
        }
        function Get-GraphCollection {
            param($Uri)
            $irProbe.RelatedCalls.Add('licenses'); $irProbe.LicenseUri = $Uri
            return @([pscustomobject]@{ skuId = 'sku-id'; skuPartNumber = 'M365'; servicePlans = @(
                [pscustomobject]@{ servicePlanId = 'plan-id'; servicePlanName = 'EXCHANGE_CODE'; provisioningStatus = 'Success' },
                [pscustomobject]@{ servicePlanId = 'other-id'; servicePlanName = 'EXCHANGE_CODE'; provisioningStatus = 'Disabled' }
            ) }, [pscustomobject]@{ skuPartNumber = 'M365'; servicePlans = @() }, [pscustomobject]@{
                skuId = 'ambiguous'; skuPartNumber = 'AMBIG'; servicePlans = @([pscustomobject]@{ servicePlanId = 'shared-plan'; servicePlanName = 'SHARED'; provisioningStatus = 'Success' })
            })
        }
        $script:irGraphCacheIdentity = 'test-identity'
        $irProbe.Answers.Enqueue('D'); $irProbe.Answers.Enqueue('L'); $irProbe.Answers.Enqueue('D'); $irProbe.Answers.Enqueue('ESC')
        $irUserResult = Invoke-UserLookup -Identity 'person'
        if ($irUserResult -ne 'ESC') { throw ('User related-data view must return on ESC. Result=[{0}], calls=[{1}], prompts=[{2}], output=[{3}]' -f $irUserResult, ($irProbe.RelatedCalls -join ','), ($irProbe.Prompts -join '|'), ($irProbe.Lines -join '|')) }
        if (($irProbe.RelatedCalls -join ',') -ne 'devices,licenses' -or $irProbe.LicenseUri -notmatch '/users/user-id/licenseDetails' -or $irProbe.Scopes.Count -ne 4 -or @($irProbe.Scopes | Where-Object { $_ -ne 'User.Read.All' }).Count -gt 0) { throw ('User device and license data must each load on demand behind the user Graph scope check. calls=[{0}], uri=[{1}], scopes=[{2}]' -f ($irProbe.RelatedCalls -join ','), $irProbe.LicenseUri, ($irProbe.Scopes -join ';')) }
        if (-not @($irProbe.Tables | Where-Object { 'Serial' -in $_.Property -and $_.Rows[0].Serial -eq 'SERIAL-01' }).Count -or
            -not @($irProbe.Tables | Where-Object { 'Service plan' -in $_.Property -and $_.Rows[0].License -eq 'Microsoft 365' -and $_.Rows[0].'Service plan' -eq 'Exchange Online' -and $_.Rows[0].Status -eq 'Success' -and $_.Rows[1].'Service plan' -eq 'Unknown service (plan: EXCHANGE_CODE)' -and $_.Rows[1].Status -eq 'Disabled' -and $_.Rows[2].License -eq 'Microsoft 365' -and $_.Rows[2].'Service plan' -eq 'None reported' -and $_.Rows[3].License -eq 'Unknown product (SKU: AMBIG)' -and $_.Rows[3].'Service plan' -eq 'Unknown service (plan: SHARED)' }).Count -or
            $irProbe.Prompts[-1] -ne 'Press ENTER for another user: ') { throw 'User related-data actions must show serial-numbered devices and license service plans.' }
        if (($irProbe.TabSnapshots -join ';') -ne 'Profile|Profile;Profile,Devices|Devices;Profile,Devices,Licenses|Licenses;Profile,Devices,Licenses|Devices' -or
            @($irProbe.ScreenTables.TabTitle | Group-Object | Where-Object Count -ne 1).Count -or
            @($irProbe.ScreenTables | Where-Object { $_.TabTitle -eq 'Profile' -and @($_.Rows | Where-Object { $_.Property -eq 'Name' -and $_.Value -eq 'Person' }).Count -eq 1 }).Count -ne 1) {
            throw 'The default profile and each action tab must persist without duplication, and repeated actions must select their tab.'
        }
        if (($irProbe.Lines -join ' ') -notmatch 'not uniquely available') { throw 'Unmapped service names must be explicitly identified.' }
        $irProbe.TabSnapshots.Clear(); $irProbe.RelatedCalls.Clear()
        foreach ($answer in @('L', 'D', 'L', 'ESC')) { $irProbe.Answers.Enqueue($answer) }
        [void](Invoke-UserLookup -Identity 'person')
        if (($irProbe.TabSnapshots -join ';') -ne 'Profile|Profile;Profile,Licenses|Licenses;Profile,Licenses,Devices|Devices;Profile,Licenses,Devices|Licenses') {
            throw 'Action tabs must retain their insertion order and be reused when actions are repeated.'
        }
        $script:irGraphCacheIdentity = 'test-identity'; $irProbe.RelatedCalls.Clear()
        foreach ($answer in @('D', 'L', 'D', 'L', 'ESC')) { $irProbe.Answers.Enqueue($answer) }
        [void](Invoke-UserLookup -Identity 'person')
        if (($irProbe.RelatedCalls -join ',') -ne 'devices,licenses') { throw 'Complete user details must be reused within the identity-bound view.' }
        $irProbe.DeviceFailure = $true; $irProbe.RelatedCalls.Clear()
        foreach ($answer in @('D', 'L', 'D', 'ESC')) { $irProbe.Answers.Enqueue($answer) }
        [void](Invoke-UserLookup -Identity 'person')
        if (($irProbe.RelatedCalls -join ',') -ne 'devices,licenses,devices' -or
            ($irProbe.ScreenTables.TabTitle -join ',') -ne 'Profile,Devices,Licenses' -or
            @($irProbe.ScreenTables | Where-Object { $_.TabTitle -eq 'Devices' -and $_.Rows[0].Serial -eq 'RETRY-2' }).Count -ne 1) {
            throw 'Retrying incomplete device details must update its existing tab and retain the other action tab.'
        }
        $irProbe.DeviceFailure = $false
        $script:irUiActive = $true; $script:irUiActions = [collections.generic.list[object]]::new()
        $irProbe.ActionSnapshots = [collections.generic.list[string]]::new()
        function Show-IntunerHeader { param($View) $script:irUiActions.Clear() }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) if ($Prompt -like 'Press ENTER for another user*') { $irProbe.ActionSnapshots.Add(($script:irUiActions.Key -join ',')) }; return $irProbe.Answers.Dequeue() }
        $irProbe.Answers.Enqueue('D'); $irProbe.Answers.Enqueue('ESC')
        [void](Invoke-UserLookup -Identity 'person')
        if ($irProbe.ActionSnapshots.Count -ne 2 -or @($irProbe.ActionSnapshots | Where-Object { $_ -ne 'D,L' }).Count) { throw 'User sidebar actions must survive detail-view redraws.' }
        $script:irUiActive = $false
        function Show-IntunerHeader { param($View) }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irProbe.Prompts.Add([string]$Prompt); return $irProbe.Answers.Dequeue() }
        $irProbe.ReferenceFailure = $true; $irProbe.Lines.Clear(); $irProbe.Tables.Clear()
        $irProbe.Answers.Enqueue('L'); $irProbe.Answers.Enqueue('ESC')
        [void](Invoke-UserLookup -Identity 'person')
        if (($irProbe.Lines -join ' ') -notmatch 'reference unavailable: Reference offline' -or -not @($irProbe.Tables | Where-Object { 'Service plan' -in $_.Property -and $_.Rows[0].License -eq 'Unknown product (SKU: M365)' -and $_.Rows[0].'Service plan' -eq 'Unknown service (plan: EXCHANGE_CODE)' }).Count) { throw 'Reference failures must show usable license states and an explicit warning.' }
        function Get-MgContext { return @{ AuthType = 'AppOnly' } }
        $irProbe.RelatedCalls.Clear(); $irProbe.Lines.Clear()
        $irProbe.Answers.Enqueue('D'); $irProbe.Answers.Enqueue('L'); $irProbe.Answers.Enqueue('ESC')
        [void](Invoke-UserLookup -Identity 'person')
        if (($irProbe.RelatedCalls -join ',') -ne 'devices' -or
            -not @($irProbe.Tables | Where-Object { $_.TabTitle -eq 'Licenses' -and $_.Rows.Count -eq 0 -and $_.EmptyMessage -match 'require a verifiable delegated session' }).Count) {
            throw 'App-only license lookup must explain its limitation without a license request or blocking devices.'
        }
    }
}
catch { $failures.Add(('Lookup tables and simplified menus core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        $irParsedFunction = ($functions | Where-Object Name -eq 'Get-IntunerLicenseReference' | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        $script:irLicenseReference = $null
        $irReferenceProbe = @{ Calls = 0 }
        function Invoke-WebRequest {
            param($Uri, [switch]$UseBasicParsing, $TimeoutSec, $ErrorAction)
            $irReferenceProbe.Calls++
            $csv = "Product_Display_Name,String_Id,GUID,Service_Plan_Name,Service_Plan_Id,Service_Plans_Included_Friendly_Names`nExample Product,SKU,sku-id,PLAN,plan-id,Example Service"
            return [pscustomobject]@{ Content = [System.Text.Encoding]::UTF8.GetBytes($csv) }
        }
        $irFirst = @(Get-IntunerLicenseReference)
        $irSecond = @(Get-IntunerLicenseReference)
        if ($irReferenceProbe.Calls -ne 1 -or $irFirst.Count -ne 1 -or $irSecond[0].Product_Display_Name -ne 'Example Product' -or $irSecond[0].Service_Plans_Included_Friendly_Names -ne 'Example Service') { throw 'The UTF-8 reference must be decoded, parsed and cached.' }
        $script:irLicenseReference = $null
        function Invoke-WebRequest { param($Uri, [switch]$UseBasicParsing, $TimeoutSec, $ErrorAction) return [pscustomobject]@{ Content = "Wrong`nvalue" } }
        $irRejected = $false
        try { Get-IntunerLicenseReference } catch { $irRejected = $_.Exception.Message -match 'missing column' }
        if (-not $irRejected -or $null -ne $script:irLicenseReference) { throw 'Invalid reference data must fail explicitly and must not be cached.' }
    }
}
catch { $failures.Add(('License name reference core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Get-IntunerAuditViews', 'Select-IntunerAuditRows', 'Show-IntunerAuditHistory', 'Get-IntunerSearchCategories')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        $script:policyReportScopes = @('DeviceManagementConfiguration.Read.All')
        $irCategory = @(Get-IntunerSearchCategories | Where-Object Name -eq 'Policies & Configurations')
        $irPaths = @($irCategory[0].Endpoints | ForEach-Object { $_.Path })
        if ($irCategory.Count -ne 1 -or ($irPaths -join ',') -ne 'deviceManagement/deviceConfigurations,deviceManagement/configurationPolicies,deviceManagement/groupPolicyConfigurations,deviceManagement/deviceCompliancePolicies,deviceManagement/windowsFeatureUpdateProfiles,deviceManagement/windowsQualityUpdateProfiles,deviceManagement/windowsDriverUpdateProfiles' -or ($irCategory[0].Scopes -join ',') -ne 'DeviceManagementConfiguration.Read.All' -or $functionBodies['Show-AboutIntuner'] -notmatch '\$script:policyReportScopes') { throw 'Policies & Configurations search must include configuration, compliance, and all Windows Update policies with the documented read scope in About.' }
        if ($functionBodies['Read-IntunerInput'] -notmatch "Key.ToString\(\).*F\(\[1-9\]" -or $functionBodies['Read-IntunerInput'] -notmatch 'return \$key.Key.ToString\(\).ToUpperInvariant\(\)') { throw 'Single-key input must return function keys immediately.' }
        $irState = @{ Answers = [collections.generic.queue[string]]::new(); Tables = [collections.generic.list[object]]::new(); Requests = 0; Actions = @() }
        foreach ($irAnswer in @('30', '2', '3', '4', '5', '6', '7', '8', '1', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
        function Show-IntunerHeader { param($View) $script:irUiActions = [collections.generic.list[object]]::new() }
        function Test-GraphAccess { param($RequiredScopes) return $true }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) if ($SingleKey) { $irState.Actions = @($script:irUiActions.ToArray()) }; return $irState.Answers.Dequeue() }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-GraphCollection {
            param($Uri, $OnPage)
            $irState.Requests++
            $events = @(foreach ($irOperation in @('syncDevice', 'retire', 'wipe', 'reboot', 'shutDown', 'remoteLock', 'locateDevice')) { @{ activityDateTime = [datetimeoffset]::UtcNow.ToString('o'); activity = $irOperation; activityType = $irOperation; activityResult = 'success'; actor = @{}; resources = @() } })
            [void](& $OnPage $events)
        }
        function Write-Host { param($Object, $ForegroundColor) }
        function Write-IntunerTable { param($Rows, $Property, [switch]$ColorResult) if (-not $ColorResult) { throw 'Remote-action Result colors are disabled.' }; $irState.Tables.Add(@($Rows)) }
        function Wait-IntunerReport { param($ReturnMenu) }
        Show-IntunerAuditHistory -Mode 7
        if ($irState.Requests -ne 1 -or (($irState.Tables | ForEach-Object { $_.Count }) -join ',') -ne '7,1,1,1,1,1,1,1,7' -or ((1..7 | ForEach-Object { $irState.Tables[$_][0].Activity }) -join ',') -ne 'syncDevice,retire,wipe,reboot,shutDown,remoteLock,locateDevice' -or (($irState.Actions | ForEach-Object Key) -join ',') -ne '1,2,3,4,5,6,7,8') { throw 'Remote-action keys must filter cached events exclusively, reset, and expose every action.' }
        $irState.Tables.Clear(); $irState.Answers.Enqueue('10'); $irState.Answers.Enqueue('C')
        function Write-IntunerTable { param($Rows, $Property, [switch]$ColorResult) $irState.Tables.Add(@($Rows)) }
        Show-IntunerAuditHistory -Mode 1
        if ($irState.Tables.Count -ne 1 -or $irState.Tables[0].Count -ne 4 -or 'syncDevice' -notin $irState.Tables[0].Activity) { throw 'The configurable lookback must render its matching audit events, not just their count.' }
        $irState.Tables.Clear(); $irState.Answers.Enqueue('10'); $irState.Answers.Enqueue('A')
        Show-IntunerAuditHistory -Mode 1
        if ($irState.Tables.Count -ne 1 -or $irState.Tables[0].Count -ne 7) { throw 'Activity-by-date must switch between all activity and likely changes.' }
        $irState.Columns = [collections.generic.list[object]]::new(); $irState.ResultColors = [collections.generic.list[bool]]::new()
        function Write-IntunerTable { param($Rows, $Property, [switch]$ColorResult) $irState.Columns.Add(@($Property)); $irState.ResultColors.Add([bool]$ColorResult) }
        foreach ($irMode in 1..8) {
            $irState.Answers.Enqueue('30')
            if ($irMode -eq 1) { $irState.Answers.Enqueue('A') }
            if ($irMode -in @(3, 8)) { $irState.Answers.Enqueue('test') }
            if ($irMode -eq 7) { $irState.Answers.Enqueue('ESC') }
            Show-IntunerAuditHistory -Mode $irMode
            $irHasChangedFields = 'ChangedFields' -in $irState.Columns[$irMode - 1]
            if ($irHasChangedFields -ne ($irMode -in @(1, 2, 7)) -or $irState.ResultColors[$irMode - 1] -ne ($irMode -in @(3, 4, 5, 6, 7, 8)) -or 'EventId' -notin $irState.Columns[$irMode - 1]) { throw "Audit columns or result colors are incorrect for mode $irMode." }
        }
    }
}
catch { $failures.Add(('Remote actions and Windows Update search core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Test-IntunerGraphCollectionResponse', 'Get-GraphCollection', 'Get-IntunerAuditViews', 'Select-IntunerAuditRows', 'Show-IntunerAuditHistory')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        $probe = @{ FailNext = $false; Rows = @(); Messages = [collections.generic.list[string]]::new() }
        function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) $Uri }
        function Test-GraphAccess { param($RequiredScopes) $true }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $ErrorAction)
            if ($Uri -eq 'page2' -and $probe.FailNext) { throw 'Mock audit page failure' }
            $event = @{ activityDateTime = [datetimeoffset]::UtcNow.ToString('o'); activity = 'Update'; activityType = 'Update'; actor = @{}; resources = @() }
            if ($Uri -eq 'page2') { return @{ value = @($event) } }
            return @{ value = @($event); '@odata.nextLink' = 'page2' }
        }
        function Show-IntunerHeader { param($View) }
        function Write-IntunerTable { param($Rows, $Property, [switch]$ColorResult) $probe.Rows = @($Rows) }
        function Write-Host { param($Object, $ForegroundColor) if ($Object) { $probe.Messages.Add([string]$Object) } }
        function Wait-IntunerReport { param($ReturnMenu) }
        function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
        $probe.Answers = [collections.generic.queue[string]]::new()
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $probe.Answers.Dequeue() }
        $probe.Answers.Enqueue('30'); $probe.Answers.Enqueue('A')
        Show-IntunerAuditHistory -Mode 1
        if ($probe.Rows.Count -ne 2) { throw 'Audit streaming must preserve all complete pages.' }
        $probe.Rows = @(); $probe.Messages.Clear(); $probe.FailNext = $true
        $probe.Answers.Enqueue('30'); $probe.Answers.Enqueue('A')
        Show-IntunerAuditHistory -Mode 1
        if ($probe.Rows.Count -ne 0 -or ($probe.Messages -join ' ') -notmatch 'Mock audit page failure') { throw 'Audit must not display staged rows after a later page fails.' }
    }
}
catch { $failures.Add(('Audit page streaming core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Get-IntunerUserDevices', 'Get-IntunerSearchCategories', 'Get-IntunerHygieneChecks', 'Show-IntunerHygieneMenu')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        function Get-MgContext { return @{ Scopes = @('Device.Read.All', 'DeviceManagementManagedDevices.Read.All') } }
        function Get-IntunerLookupInventory { param($Collection, $Select) return @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices') }
        function Get-GraphCollection {
            param($Uri)
            if ($Uri -match '/users/user/managedDevices') { return @(@{ id = '1'; deviceName = 'zeta'; azureADDeviceId = 'z' }, @{ id = '2'; deviceName = 'Alpha'; azureADDeviceId = 'a' }) }
            if ($Uri -match '/users/user/ownedDevices') { return @{ id = '3'; displayName = 'Bravo'; deviceId = 'b' } }
            return @()
        }
        $irDevices = Get-IntunerUserDevices -User @{ id = 'user'; userPrincipalName = 'person@example.com' }
        if (($irDevices.Rows.Name -join ',') -ne 'Alpha,Bravo,zeta' -or ($irDevices.Rows.Management -join ',') -ne 'Intune,Entra association only,Intune') { throw 'Associated devices must be sorted by hostname across Intune and Entra sources.' }
        function Get-MgContext { return @{ Scopes = @('Device.ReadWrite.All', 'DeviceManagementManagedDevices.ReadWrite.All') } }
        $irDevices = Get-IntunerUserDevices -User @{ id = 'user'; userPrincipalName = 'person@example.com' }
        if (($irDevices.Rows.Name -join ',') -ne 'Alpha,Bravo,zeta' -or $irDevices.Warnings.Count) { throw 'Higher device permissions must enable both associated-device sources.' }
        function Get-GraphErrorDetail { param($ErrorRecord) return 'ResourceNotFound: internal response' }
        function Get-GraphCollection { param($Uri) if ($Uri -match '/users/user/managedDevices') { throw '404' }; return @() }
        $irDevices = Get-IntunerUserDevices -User @{ id = 'user'; userPrincipalName = 'person@example.com' }
        if ($irDevices.Rows.Count -ne 0 -or $irDevices.Warnings.Count -ne 1 -or $irDevices.Warnings[0] -notmatch 'relationship not found.*incomplete' -or $irDevices.Warnings[0] -match 'internal response') { throw 'A missing relationship is incomplete coverage, not a confirmed empty inventory or raw backend output.' }
        $irState = @{ Answers = [collections.generic.queue[string]]::new(); Scans = [collections.generic.list[string]]::new(); Prompts = [collections.generic.list[string]]::new(); Options = [collections.generic.list[string]]::new(); SingleKeys = [collections.generic.list[bool]]::new() }
        foreach ($irAnswer in @('0', 'M', 'A', '1', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
        function Show-IntunerHeader { param($View) }
        function Write-IntunerMenuOption { param($Key, $Text) $irState.Options.Add([string]$Key) }
        function Write-IntunerBold { param($Text, $ForegroundColor) }
        function Write-Host { param($Object, $ForegroundColor) }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) $irState.Prompts.Add($Prompt); $irState.SingleKeys.Add([bool]$SingleKey); return $irState.Answers.Dequeue() }
        function Invoke-IntunerReport { param($Action) & $Action }
        function Show-IntunerHygieneScan { param($Checks) $irState.Scans.Add(($Checks.Id -join ',')) }
        Show-IntunerHygieneMenu
        if (($irState.Scans -join '|') -ne '10|1' -or $irState.Options -contains 'M' -or ($irState.Prompts -join '|') -ne 'Select query: |Select query: |Select query: |Select query: |Select query: ' -or @($irState.SingleKeys | Where-Object { -not $_ }).Count -gt 0) { throw 'Hygiene must reject multi-selection and run one immediate check at a time.' }
    }
}
catch { $failures.Add(('User device order and Hygiene selection core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Get-IntunerLookupInventory', 'Get-IntunerUserDevices')) { $irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
        $probe = @{ Uris = [collections.generic.list[string]]::new() }
        $script:irGraphCacheIdentity = 'identity'
        $fields = 'id,deviceName,serialNumber,operatingSystem,model,complianceState,lastSyncDateTime,azureADDeviceId,userId,userPrincipalName'
        $script:irLookupInventoryCache = @{ devices = @{ Identity = 'identity'; LoadedAtUtc = [datetime]::UtcNow; Fields = @($fields -split ','); Items = @(@{ id = '1'; deviceName = 'Cache'; userId = 'user' }) } }
        function Get-MgContext { @{ Scopes = @('DeviceManagementManagedDevices.Read.All') } }
        function Get-GraphCollection { param($Uri) $probe.Uris.Add($Uri); if ($Uri -match '/deviceManagement/managedDevices\?') { return @(@{ id = '2'; deviceName = 'Fresh'; userId = 'user' }) }; return @() }
        function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
        $device = Get-IntunerUserDevices -User @{ id = 'user'; userPrincipalName = 'person@example.test' }
        if ($device.Rows.Count -ne 1 -or $device.Rows[0].Name -ne 'Cache' -or @($probe.Uris | Where-Object { $_ -match '/deviceManagement/managedDevices\?' }).Count) { throw 'User lookup must reuse a compatible managed-device inventory.' }
        $script:irLookupInventoryCache.devices.LoadedAtUtc = [datetime]::UtcNow.AddMinutes(-3)
        $device = Get-IntunerUserDevices -User @{ id = 'user'; userPrincipalName = 'person@example.test' }
        if ($device.Rows.Count -ne 1 -or $device.Rows[0].Name -ne 'Fresh' -or @($probe.Uris | Where-Object { $_ -match '/deviceManagement/managedDevices\?' }).Count -ne 1) { throw 'An expired managed-device inventory must be fetched again.' }
    }
}
catch { $failures.Add(('User device inventory reuse core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Show-IntunerAppReport', 'Show-WindowsPrimaryUserReport', 'Show-DuplicatedDevicesReport', 'Get-IntunerReportSyncSortTime', 'Get-IntunerAppPlatforms')) { $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
        $irState = @{ Answers = [collections.generic.queue[string]]::new(); Lists = [collections.generic.list[object]]::new(); Tables = [collections.generic.list[object]]::new(); Counts = [collections.generic.list[string]]::new(); Inputs = [collections.generic.list[object]]::new(); FilterResponse = ''; Select = ''; Requests = 0 }
        function Test-GraphAccess { param($RequiredScopes) return $true }
        function Read-IntunerPlatformSelection { param($ReportName, $ReturnMenu) return @('Windows', 'iOS') }
        function Show-IntunerHeader { param($View) }
        function Invoke-WithSpinner { param($Action) & $Action }
        function New-ManagedDeviceCollectionUri { param($Platforms, $Select) return 'managedDevices' }
        function Get-IntunerReportDevices { param($Platforms, $Select) $irState.Select = $Select; Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $Platforms -Select $Select) }
        function Get-GraphCollection { param($Uri) $irState.Requests++; return @(
            @{ id = '1'; deviceName = 'zeta'; operatingSystem = 'Windows'; serialNumber = ' ABC '; lastSyncDateTime = '2026-01-01T00:00:00Z'; complianceState = 'compliant' },
            @{ id = '2'; deviceName = 'Alpha'; operatingSystem = 'Windows'; serialNumber = 'abc'; lastSyncDateTime = '2026-02-01T00:00:00Z'; userPrincipalName = 'person@example.com' },
            @{ id = '3'; deviceName = 'No date'; operatingSystem = 'Windows'; serialNumber = 'ABC'; lastSyncDateTime = 'invalid' },
            @{ id = '4'; deviceName = 'Latest'; operatingSystem = 'Windows'; serialNumber = 'unique'; lastSyncDateTime = '2026-03-01T00:00:00Z'; complianceState = 'noncompliant' },
            @{ id = '5'; deviceName = 'No serial'; operatingSystem = 'Windows'; serialNumber = ''; complianceState = 'compliant' },
            @{ id = '6'; deviceName = 'Other 1'; operatingSystem = 'Windows'; serialNumber = 'XYZ'; lastSyncDateTime = '2026-03-01T01:00:00+02:00'; userId = 'user' },
            @{ id = '7'; deviceName = 'Other 2'; operatingSystem = 'Windows'; serialNumber = 'xyz'; lastSyncDateTime = '2026-03-01T00:00:00Z'; userDisplayName = 'Person' }
        ) }
        function Get-IntunerAssignedObjects { param($CollectionUri) return @(@{ Item = @{ id = 'a'; displayName = 'Linked'; '@odata.type' = '#microsoft.graph.win32LobApp' }; Assignments = @(@{ id = 'assignment' }) }, @{ Item = @{ id = 'b'; displayName = 'Unlinked'; '@odata.type' = '#microsoft.graph.iosLobApp' }; Assignments = @() }) }
        function Write-IntunerReportCount { param($Label, $Count, $Total, $Color, [switch]$Bold) $irState.Counts.Add([string]$Label) }
        function Write-IntunerCountHeader { param($ItemName) }
        function Write-IntunerBold { param($Text, $ForegroundColor) }
        function Write-Host { param($Object, $ForegroundColor) }
        function Write-IntunerTable { param([AllowEmptyCollection()][object[]]$Rows, $Property, $TabTitle, [switch]$ColorCompliance) $irState.Tables.Add([pscustomobject]@{ Rows = @($Rows); Title = $TabTitle; Property = $Property; ColorCompliance = $ColorCompliance }) }
        function Wait-IntunerReport { param($ReturnMenu, $AdditionalActionKey, $AdditionalActionText, [ref]$NavigationChoice) }
        function Write-IntunerReportWarnings { param($Warnings) }
        function Read-IntunerInput {
            param($Prompt, [switch]$SingleKey, [switch]$LiveFilter, $InitialInputText)
            if ($Prompt -like 'Filter loaded devices*') {
                $irState.Inputs.Add([pscustomobject]@{ Prompt = $Prompt; LiveFilter = $LiveFilter; InitialInputText = $InitialInputText })
                $answer = $irState.FilterResponse
                $irState.FilterResponse = ''
                return $answer
            }
            return $irState.Answers.Dequeue()
        }
        function Show-IntunerReportList { param($View, $Rows, $Property) $irState.Lists.Add(@($Rows)) }
        foreach ($irAnswer in @('1', '2', '3', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
        Show-IntunerAppReport -Kind Overview
        if ($irState.Requests -ne 1 -or (($irState.Lists | ForEach-Object Count) -join ',') -ne '2,1,1' -or $irState.Lists[1][0].Application -ne 'Linked' -or $irState.Lists[2][0].Application -ne 'Unlinked' -or @($irState.Counts | Where-Object { $_ -like 'Overall * devices' }).Count -gt 0) { throw ('App overview must omit device-count tabs and retain drill-downs; requests={0}, counts={1}.' -f $irState.Requests, (($irState.Lists | ForEach-Object Count) -join ',')) }
        $irState.Lists.Clear(); $irState.Tables.Clear(); $irState.Requests = 0
        $irState.FilterResponse = 'Latest'
        Show-WindowsPrimaryUserReport
        if ($irState.Requests -ne 1 -or $irState.Tables.Count -ne 2 -or $irState.Tables[0].Title -ne 'Devices' -or $irState.Tables[1].Title -ne 'Devices' -or
            ($irState.Tables[0].Rows.Hostname -join ',') -ne 'Latest,zeta,No date,No serial' -or
            $irState.Tables[1].Rows.Count -ne 1 -or $irState.Tables[1].Rows[0].Hostname -ne 'Latest' -or
            ($irState.Tables[1].Property -join ',') -ne 'Hostname,Last sync,COMPLIANCE,Id' -or
            $irState.Tables[1].Rows[0].COMPLIANCE -ne 'noncompliant' -or -not $irState.Tables[1].ColorCompliance -or
            $irState.Select -notmatch '(^|,)complianceState($|,)' -or
            -not $irState.Inputs[0].LiveFilter -or $irState.Inputs[0].Prompt -notmatch 'Filter loaded devices') {
            throw 'Primary-user report must sort and live-filter loaded rows, show compliance, and retain the full loaded table for export.'
        }
        if ($script:irReportTables.Count -ne 1 -or $script:irReportTables[0].Rows.Count -ne 4 -or
            $script:irReportTables[0].Rows[0].COMPLIANCE -ne 'noncompliant') { throw 'Filtering must not limit the primary-user CSV export data.' }
        $irState.Tables.Clear(); $irState.Requests = 0
        Show-DuplicatedDevicesReport
        if ($irState.Requests -ne 1 -or $irState.Tables.Count -ne 1 -or $irState.Tables[0].Title -ne 'Duplicated devices' -or
            ($irState.Tables[0].Rows.Hostname -join ',') -ne 'Alpha,zeta,No date,Other 2,Other 1') { throw 'Duplicate report must show all matching records grouped by serial and ordered by sync.' }
        function Get-GraphCollection { param($Uri) return @(@{ deviceName = 'Assigned'; operatingSystem = 'Windows'; userId = 'user'; serialNumber = 'unique' }) }
        $irState.Tables.Clear()
        Show-WindowsPrimaryUserReport
        Show-DuplicatedDevicesReport
        if ($irState.Tables.Count -ne 3 -or $irState.Tables[0].Rows.Count -ne 0 -or $irState.Tables[1].Rows.Count -ne 0 -or $irState.Tables[2].Rows.Count -ne 0) { throw ('Empty report tables were [{0}].' -f (($irState.Tables | ForEach-Object { $_.Title + ':' + $_.Rows.Count }) -join ', ')) }
    }
}
catch { $failures.Add(('App and primary-user drill-down core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Show-IntunerAppReport', 'Get-IntunerAssignedObjects', 'Get-IntunerAppPlatforms', 'Show-AppReportsMenu')) { $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
        $script:appReportScopes = @('app-read'); $script:deviceReportScopes = @('device-read'); $script:appAuditScopes = @('group-read'); $script:policyReportScopes = @('policy-read')
        $script:reloadReport = $false
        $irState = @{ Answers = [collections.generic.queue[string]]::new(); Scopes = [collections.generic.list[string]]::new(); Requests = [collections.generic.list[string]]::new(); Assignments = [collections.generic.list[string]]::new(); Rows = [collections.generic.list[object]]::new(); Warnings = @(); DenyAudit = $true; Restored = 0; Routes = [collections.generic.list[string]]::new(); Options = [collections.generic.list[string]]::new() }
        function Test-GraphAccess {
            param($RequiredScopes)
            $irState.Scopes.Add(($RequiredScopes -join ','))
            if ('group-read' -in $RequiredScopes -and $irState.DenyAudit) { $irState.DenyAudit = $false; return $false }
            return $true
        }
        function Read-IntunerPlatformSelection { param($ReportName, $ReturnMenu) return 'Windows' }
        function Show-IntunerHeader {
            param($View)
            $script:irUiView = $View
            $script:irUiActions = [collections.generic.list[object]]::new()
            $script:irUiPageIndex = if ($View -like '*-> Assignment audit*') { 0 } else { 3 }
        }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Import-IntunerFeatureModules { param($Group) }
        function New-ManagedDeviceCollectionUri { param($Platforms, $Select) if (($Platforms -join ',') -ne 'Windows') { throw 'Device query ignored the platform selection.' }; return 'devices' }
        function Get-IntunerReportDevices { param($Platforms, $Select) Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $Platforms -Select $Select) }
        function Get-GraphCollection {
            param($Uri)
            $irState.Requests.Add($Uri)
            if ($Uri -eq 'devices') { return @{ id = 'device'; operatingSystem = 'Windows' } }
            return @(
                @{ id = 'linked'; displayName = 'Linked'; '@odata.type' = '#microsoft.graph.win32LobApp' },
                @{ id = 'unlinked'; displayName = 'Unlinked'; '@odata.type' = '#microsoft.graph.win32LobApp' },
                @{ id = 'denied'; displayName = 'Denied'; '@odata.type' = '#microsoft.graph.win32LobApp' },
                @{ id = 'ios'; displayName = 'iOS app'; '@odata.type' = '#microsoft.graph.iosLobApp' }
            )
        }
        function Get-IntunerBatchCollections {
            param($Collections, $ApiVersion)
            foreach ($request in $Collections) {
                if ($request.Single) {
                    $irState.Requests.Add($request.Url)
                    $singleItems = [collections.generic.list[object]]::new()
                    if ($request.Url -match '/groups/') { $singleItems.Add(@{ displayName = 'Group name' }) } else { $singleItems.Add(@{ displayName = 'Filter name'; rule = 'device.rule' }) }
                    [pscustomobject]@{ Request = $request; Items = $singleItems; Errors = @() }
                    continue
                }
                $irState.Assignments.Add($request.Item.id)
                $items = [collections.generic.list[object]]::new(); $errors = [collections.generic.list[string]]::new()
                if ($request.Item.id -eq 'linked') { $items.Add(@{ intent = 'required'; source = 'direct'; target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'group'; deviceAndAppManagementAssignmentFilterId = 'filter'; deviceAndAppManagementAssignmentFilterType = 'include' } }) }
                if ($request.Item.id -eq 'denied') { $errors.Add('HTTP 403') }
                [pscustomobject]@{ Request = $request; Items = $items; Errors = $errors }
            }
        }
        function Resolve-IntunerGraphUri { param($Uri, [switch]$AllowGlobalTemplate) return $Uri }
        function Invoke-MgGraphRequest {
            param($Method, $Uri, $ErrorAction)
            $irState.Requests.Add($Uri)
            if ($Uri -match '/groups/') { return @{ displayName = 'Group name' } }
            return @{ displayName = 'Filter name'; rule = 'device.rule' }
        }
        function Write-IntunerReportCount { param($Label, $Count, $Total, $Color, [switch]$Bold) }
        function Write-IntunerCountHeader { param($ItemName) }
        function Write-IntunerTable { param($Rows, $Property) foreach ($row in $Rows) { $irState.Rows.Add($row) } }
        function Write-IntunerReportWarnings { param($Warnings) $irState.Warnings = @($Warnings) }
        function Write-Host { param($Object, $ForegroundColor) }
        function Read-IntunerInput {
            param($Prompt, [switch]$SingleKey)
            if ($irState.Scopes.Count -gt 1) {
                if ($script:irUiView -notlike '*App overview and assignment audit -> Windows' -or $script:irUiPageIndex -ne 3 -or -not [object]::ReferenceEquals($script:irReportTables, $irOriginalTables)) { throw 'Returning from audit must restore the overview and its export state.' }
                $irState.Restored++
            }
            return $irState.Answers.Dequeue()
        }
        function Wait-IntunerReport { param($ReturnMenu) }
        $script:irReportTables = [collections.generic.list[object]]::new()
        $irOriginalTables = $script:irReportTables
        foreach ($irAnswer in @('A', 'A', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
        Show-IntunerAppReport -Kind Overview
        if (($irState.Scopes -join '|') -ne 'app-read,device-read|app-read,device-read,group-read,policy-read|app-read,device-read,group-read,policy-read') { throw 'Audit permissions must be checked only when requested.' }
        if (($irState.Assignments -join ',') -ne 'linked,unlinked,denied' -or $irState.Requests.Count -ne 4 -or $irState.Restored -ne 2) { throw 'Audit must reuse the selected-platform inventory and restore the overview after denial and success.' }
        if (@($irState.Rows | Where-Object { $_.Application -eq 'Linked' -and $_.Target -match 'Group name' -and $_.Filter -match 'Filter name' }).Count -ne 1 -or @($irState.Rows | Where-Object { $_.Application -eq 'Unlinked' -and $_.Intent -eq 'Unassigned' }).Count -ne 1 -or @($irState.Rows | Where-Object { $_.Application -eq 'Denied' -and $_.Intent -eq 'Unavailable' }).Count -ne 1 -or ($irState.Warnings -join ' ') -notmatch 'HTTP 403') { throw 'Audit must retain assignment details and expose unavailable assignments.' }

        $irParsedFunction = ($functions | Where-Object Name -eq 'Invoke-IntunerReport' | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) return $irState.Answers.Dequeue() }
        function Wait-IntunerReport { param($ReturnMenu) $irState.AuditVisits++; if ($irState.AuditVisits -eq 1) { $script:reloadReport = $true } }
        $irState.AuditVisits = 0; $irState.Assignments.Clear(); $irState.Requests.Clear()
        foreach ($irAnswer in @('A', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
        Invoke-IntunerReport -Action { Show-IntunerAppReport -Kind Overview }
        if ($irState.AuditVisits -ne 2 -or $irState.Assignments.Count -ne 6 -or $irState.Answers.Count -ne 0) { throw 'Reloading the audit must refresh the inventory and return to the audit without prompting again.' }

        function Write-IntunerMenuOption { param($Key, $Text) $irState.Options.Add(('{0}:{1}' -f $Key, $Text)) }
        function Invoke-IntunerReport { param($Action) & $Action }
        function Show-IntunerAppReport { param($Kind) $irState.Routes.Add($Kind) }
        function Show-IntunerAppUpdateReport { $irState.Routes.Add('Updates') }
        foreach ($irAnswer in @('1', '2', '3', 'ESC')) { $irState.Answers.Enqueue($irAnswer) }
        Show-AppReportsMenu
        if (($irState.Routes -join ',') -ne 'Deployment,Overview,Updates' -or (($irState.Options | Select-Object -First 3) -join '|') -ne '1:Deployment Health|2:App overview and assignment audit|3:App updates - Windows only') { throw 'Application report entries must be merged, renumbered and routed correctly.' }
    }
}
catch { $failures.Add(('Merged app report core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Show-HardwareModelsReport', 'Show-OsVersionsReport', 'Get-IntunerLoggedOnUsers')) { $irParsedFunction = ($functions | Where-Object Name -eq $name | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
        $irOutput = [collections.generic.list[string]]::new()
        $irTabTitles = [collections.generic.list[string]]::new()
        $irDeviceDetails = [collections.generic.list[object]]::new()
        $irDeviceSelects = [collections.generic.list[string]]::new()
        $irDeviceApiVersions = [collections.generic.list[string]]::new()
        $irLoggedOnRequests = [collections.generic.list[object]]::new()
        function Test-GraphAccess { param($RequiredScopes) return $true }
        function Read-IntunerPlatformSelection { param($ReportName) return 'Windows' }
        function New-ManagedDeviceCollectionUri { param($Platforms, $Select) return 'devices' }
        function Get-IntunerReportDevices { param($Platforms, $Select, $ApiVersion = 'v1.0') $irDeviceSelects.Add($Select); $irDeviceApiVersions.Add($ApiVersion); Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $Platforms -Select $Select) }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-GraphCollection { param($Uri) return @(@{ operatingSystem = 'Windows'; manufacturer = 'Vendor A'; model = 'Model X' }, @{ operatingSystem = 'Windows'; manufacturer = 'Vendor B'; model = 'Model X' }) }
        function Show-IntunerHeader { param($View) }
        function Write-IntunerBold { param($Text, $ForegroundColor) $irOutput.Add($Text) }
        function Write-IntunerCountHeader { param($ItemName) $irOutput.Add($ItemName) }
        function Write-IntunerReportCount { param($Label, $Count, $Total, $Color, [switch]$Bold) $irOutput.Add($Label) }
        function Write-IntunerTable {
            param($Rows, $Property, $TabTitle, [switch]$ActivateEnter)
            $irTabTitles.Add([string]$TabTitle)
            $irOutput.Add(($Property -join ' '))
            foreach ($row in $Rows) { $irOutput.Add(('{0} {1}' -f $row.Vendor, $row.Model)) }
        }
        function Write-Host { param($Object, $ForegroundColor) $irOutput.Add([string]$Object) }
        function Wait-IntunerReport { param($ReturnMenu) }
        function Read-IntunerInput {
            param($Prompt, [switch]$SingleKey)
            if ($irDeviceDetails.Count -eq 0) { return ([string][char]2 + 'ROW:0:' + [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('10'))) }
            return 'ESC'
        }
        function Show-IntunerReportList { param($View, $Rows, $Property) $irDeviceDetails.Add([pscustomobject]@{ View = $View; Rows = @($Rows); Property = @($Property) }) }
        Show-HardwareModelsReport
        if (($irOutput -join ' ') -notmatch 'Vendor Model Devices Percent' -or @($irOutput | Where-Object { $_ -match 'Vendor A.*Model X' }).Count -ne 1 -or @($irOutput | Where-Object { $_ -match 'Vendor B.*Model X' }).Count -ne 1 -or 'Overall devices' -in $irOutput) { throw 'Hardware models must group by vendor and model without a separate overall count.' }
        if ($irTabTitles.Count -ne 1 -or $irTabTitles[0] -ne 'Windows (2)') { throw 'Hardware tabs must identify their platform and device count.' }
        $irOutput.Clear(); $irTabTitles.Clear()
        function Read-IntunerPlatformSelection { param($ReportName, [switch]$AllowMultiple) return @('Windows', 'iOS') }
        $irOsDevices = @(
            @{ id = 'win-1'; deviceName = 'PC-10-A'; operatingSystem = 'Windows'; osVersion = '10'; lastSyncDateTime = '2026-12-02T10:00:00Z' },
            @{ id = 'win-2'; deviceName = 'PC-10-B'; operatingSystem = 'Windows'; osVersion = '10'; lastSyncDateTime = '2026-12-02T11:00:00Z' },
            @{ id = 'win-3'; deviceName = 'PC-11'; operatingSystem = 'Windows'; osVersion = '11'; lastSyncDateTime = '2026-12-01T10:00:00Z' },
            @{ id = 'ios-1'; deviceName = 'Phone-17'; operatingSystem = 'iOS'; osVersion = '17'; lastSyncDateTime = '2026-12-01T10:00:00Z' }
        )
        $irLoggedOnById = @{
            'win-1' = @(@{ lastLogOnDateTime = '2026-12-01T10:00:00Z' })
            'win-2' = @(@{ lastLogOnDateTime = '2026-12-02T09:00:00Z' })
            'win-3' = @()
            'ios-1' = @()
        }
        function Get-GraphCollection {
            param($Uri)
            return @(
                @{ operatingSystem = 'Windows'; manufacturer = 'Vendor A'; model = 'Model X' },
                @{ operatingSystem = 'Windows'; manufacturer = 'Vendor B'; model = 'Model X' }
            )
        }
        function Get-IntunerReportDevices { param($Platforms, $Select, $ApiVersion = 'v1.0') $irDeviceSelects.Add($Select); $irDeviceApiVersions.Add($ApiVersion); if ($Select -match 'manufacturer') { return @(Get-GraphCollection -Uri 'devices') }; return $irOsDevices }
        function Get-IntunerBatchCollections {
            param($Collections, $ApiVersion)
            foreach ($request in $Collections) {
                $irLoggedOnRequests.Add($request)
                [pscustomobject]@{ Request = $request; Items = @(@{ usersLoggedOn = $irLoggedOnById[$request.DeviceId] }); Errors = @() }
            }
        }
        function Get-OsVersionLabel { param($OperatingSystem, $Version) return $Version }
        function Write-IntunerTable { param($Rows, $Property, $TabTitle, [switch]$ActivateEnter) $irTabTitles.Add([string]$TabTitle); $irOutput.Add($TabTitle); foreach ($row in $Rows) { $irOutput.Add(('{0}:{1}' -f $row.Version, $row.Devices)) } }
        Show-OsVersionsReport
        if (($irOutput -join '|') -ne 'Windows (2)|Overall devices:3|10:2|11:1|iOS (1)|Overall devices:1|17:1' -or ($irTabTitles -join '|') -ne 'Windows (2)|iOS (1)') { throw 'OS Versions must render one platform-specific table with the distinct OS-version count in its title.' }
        if ($irDeviceSelects[-1] -ne 'id,deviceName,operatingSystem,osVersion,lastSyncDateTime' -or $irDeviceApiVersions[-1] -ne 'beta' -or
            $irLoggedOnRequests.Count -ne 2 -or @($irLoggedOnRequests | Where-Object { -not $_.Single -or $_.Url -notmatch '\$select=id,usersLoggedOn' }).Count -ne 0 -or
            $irDeviceDetails.Count -ne 1 -or $irDeviceDetails[0].Rows.Count -ne 2 -or
            ($irDeviceDetails[0].Rows.DeviceName -join ',') -ne 'PC-10-A,PC-10-B' -or
            $irDeviceDetails[0].Rows[0].LastSignInDateTime -ne '2026-12-01T10:00:00.0000000+00:00' -or
            $irDeviceDetails[0].Rows[0].LastSyncDateTime -ne '2026-12-02T10:00:00.0000000+00:00') {
            throw 'Activating an OS version must list its devices with last sign-in and sync timestamps.'
        }
    }
}
catch { $failures.Add(('Hardware vendor core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($name in @('Show-RemediationFailuresReport', 'Show-PlatformScriptsOverviewReport', 'Test-IntunerGraphFields')) {
            $definition = $functions | Where-Object Name -eq $name | Select-Object -First 1
            Set-Item -LiteralPath ('Function:\' + $name) -Value $definition.Body.GetScriptBlock()
        }
        $probe = @{ Tables = [collections.generic.list[object]]::new(); Messages = [collections.generic.list[string]]::new(); Scopes = @(); MissingFields = $false }
        $script:scriptReportScopes = @('scripts')
        function Test-GraphAccess { param($RequiredScopes) $probe.Scopes = @($RequiredScopes); $true }
        function Show-IntunerHeader { param($View) }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-IntunerReportDevices { throw 'Device totals must not be fetched.' }
        function Get-GraphCollection { param($Uri) @(@{ id = 'failed'; displayName = 'Failure' }, @{ id = 'clean'; displayName = 'Clean' }, @{ id = 'missing'; displayName = 'Missing' }) }
        function Get-IntunerAssignedObjects {
            param($CollectionUri)
            @(
                @{ Item = @{ id = 'failed'; displayName = 'Assigned' }; Assignments = @(@{ id = 'a' }); Error = $null },
                @{ Item = @{ id = 'clean'; displayName = 'Unassigned' }; Assignments = @(); Error = $null },
                @{ Item = @{ id = 'missing'; displayName = 'Unknown' }; Assignments = @(); Error = 'Denied' }
            )
        }
        function Get-IntunerBatchCollections {
            param($Collections)
            foreach ($request in $Collections) {
                $items = [collections.generic.list[object]]::new()
                $errors = [collections.generic.list[string]]::new()
                if ($request.Id -eq 'missing') { $errors.Add('Denied') }
                elseif ($request.Id -eq 'failed' -and $probe.MissingFields -eq 'Missing') { $items.Add(@{ id = 'incomplete' }) }
                elseif ($request.Id -eq 'failed' -and $probe.MissingFields -eq 'Unknown') { $items.Add(@{ remediationState = 'unknownFutureValue'; runState = 'newState'; errorCode = 0 }) }
                elseif ($request.Id -eq 'failed') { $items.Add(@{ remediationState = 'remediationFailed'; runState = 'fail'; errorCode = 1 }) }
                else { $items.Add(@{ remediationState = 'success'; runState = 'success'; errorCode = 0 }) }
                [pscustomobject]@{ Request = $request; Items = $items; Errors = $errors }
            }
        }
        function Write-IntunerTable { param($Rows, $Property, $TabTitle) $probe.Tables.Add([pscustomobject]@{ Rows = @($Rows); Title = $TabTitle }) }
        function Write-IntunerReportCount { throw 'These reports must not create count tabs.' }
        function Write-Host { param($Object, $ForegroundColor) $probe.Messages.Add([string]$Object) }
        function Get-GraphErrorDetail { param($ErrorRecord) $ErrorRecord.Exception.Message }
        function Wait-IntunerReport { param($ReturnMenu) }
        Show-RemediationFailuresReport
        if ($probe.Tables.Count -ne 1 -or $probe.Tables[0].Title -ne 'Remediation failures' -or
            ($probe.Tables[0].Rows.Remediation -join ',') -ne 'Failure,Missing' -or
            $probe.Tables[0].Rows[1].FailedDevices -ne 'Unavailable' -or ($probe.Scopes -join ',') -ne 'scripts' -or
            ($probe.Messages -join ' ') -notmatch 'repeating execution history') { throw 'Failures must show only failed or unavailable results and their limitation.' }
        $probe.Tables.Clear(); $probe.Messages.Clear()
        Show-PlatformScriptsOverviewReport
        $rows = $probe.Tables[0].Rows
        if ($probe.Tables.Count -ne 1 -or $probe.Tables[0].Title -ne 'Platform scripts' -or
            ($rows.Assignment -join ',') -ne 'Assigned,Unassigned,Unavailable' -or $rows[0].FailedDevices -ne 1 -or
            $rows[1].FailedDevices -ne 'Not applicable' -or $rows[2].Errors -ne 'Denied') {
            throw 'Platform scripts must include assigned, unassigned, and unavailable scripts in one table.'
        }
        foreach ($probeMode in @('Missing', 'Unknown')) {
            $probe.MissingFields = $probeMode; $probe.Tables.Clear()
            Show-RemediationFailuresReport
            if (@($probe.Tables[0].Rows | Where-Object { $_.Remediation -eq 'Failure' -and $_.FailedDevices -eq 'Unavailable' }).Count -ne 1) { throw 'Missing or unknown remediation state must not be reported as zero failures.' }
            $probe.Tables.Clear()
            Show-PlatformScriptsOverviewReport
            if (@($probe.Tables[0].Rows | Where-Object { $_.Script -eq 'Assigned' -and $_.FailedDevices -eq 'Unavailable' }).Count -ne 1) { throw 'Missing or unknown script execution fields must not be reported as zero failures.' }
        }
    }
}
catch { $failures.Add(('Script report single-table regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Show-IntunerHeader', 'Show-IntunerReportList')) { $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
        function Write-IntunerTable { param($Rows, $Property) }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey) return 'ESC' }
        Show-IntunerHeader -View 'Previous'
        $irOriginalLines = $script:irUiLines
        $irOriginalActions = $script:irUiActions
        $script:irUiPageStartLine = 7
        Show-IntunerReportList -View 'List' -Rows @() -Property @('Name')
        if ($script:irUiView -ne 'Previous' -or -not [object]::ReferenceEquals($script:irUiLines, $irOriginalLines) -or -not [object]::ReferenceEquals($script:irUiActions, $irOriginalActions) -or $script:irUiPageStartLine -ne 7) { throw 'Returning from drill-down must restore the previous report and page.' }
        $script:irUiActive = $false
    }
}
catch { $failures.Add(('Drill-down navigation core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Start-Intuner', 'Get-IntunerServiceHealthColor')) { $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
        $irState = @{ Answers = [collections.generic.queue[string]]::new(); Requests = 0; Alerts = [collections.generic.list[string]]::new(); HealthStates = [collections.generic.list[string]]::new(); Timeouts = [collections.generic.list[int]]::new(); Messages = [collections.generic.list[string]]::new(); Mode = ''; Context = [pscustomobject]@{ AuthType = 'Delegated' } }
        function Clear-Host { }
        function Start-IntunerTerminalGui { }
        function Connect-IntunerGraph { $script:irGraphConnectionAttempted = $true; return $irState.Mode -ne 'Unloaded' }
        function Set-IntunerTenantHeader { }
        function Get-Module { param($Name) if ($Name -eq 'Microsoft.Graph.Authentication' -and $irState.Mode -ne 'Unloaded') { return [pscustomobject]@{ Name = $Name } } }
        function Get-MgContext { param($ErrorAction) if ($irState.Mode -eq 'Unloaded') { throw 'Idle health must not load Graph.' }; return $irState.Context }
        function Import-IntunerFeatureModules { param($Group) }
        function Show-IntunerHeader { param($View) }
        function Write-IntunerMenuOption { param($Key, $Text, $Alert) if ($Key -eq 'H') { $irState.Alerts.Add([string]$Alert); $irState.HealthStates.Add([string]$script:irCurrentServiceHealthState) } }
        function Write-IntunerMenuSpacer { }
        function Write-Host { param($Object, $ForegroundColor) $irState.Messages.Add([string]$Object) }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey, $IdleTimeoutSeconds) $irState.Timeouts.Add($IdleTimeoutSeconds); return $irState.Answers.Dequeue() }
        function Test-GraphAccess { param($RequiredScopes, [switch]$NoWaitOnMissingScopes) return $irState.Mode -ne 'NoScope' }
        function Invoke-WithSpinner { param($Action) & $Action }
        function Get-IntunerServiceHealthFingerprint { param($Services, $Issues) return 'fingerprint' }
        function Update-IntunerServiceHealthNotificationState { param($State) $script:irCurrentServiceHealthState = $State }
        function Show-ReportCategoriesMenu { }
        function Get-IntunerServiceHealthData {
            $irState.Requests += if ($irState.Mode -eq 'Failure') { 1 } else { 2 }
            if ($irState.Mode -eq 'Failure') { throw 'Mock Graph failure' }
            return @{ State = $(if ($irState.Mode -eq 'Active') { 'Issues' } else { 'Healthy' }); Fingerprint = 'fingerprint'; OverviewError = ''; IssueError = '' }
        }
        function Show-DeviceLookupMenu { }
        function Exit-Intuner { }
        foreach ($irMode in @('Active', 'Healthy', 'NoScope', 'Failure', 'Unloaded')) {
            $irState.Mode = $irMode; $irState.Requests = 0; $irState.Alerts.Clear(); $irState.HealthStates.Clear(); $irState.Timeouts.Clear(); $irState.Messages.Clear(); $irState.Answers.Clear()
            foreach ($irAnswer in @('IDLE', 'IDLE', '2', 'E')) { $irState.Answers.Enqueue($irAnswer) }
            Start-Intuner
            $expectedHealth = if ($irMode -eq 'Active') { 'Issues' } elseif ($irMode -eq 'Healthy') { 'Healthy' } else { 'Unknown' }
            if ($irState.Timeouts.Count -ne 4 -or $irState.Timeouts[0] -notin @(2, 3) -or $irState.Timeouts[1] -notin @(29, 30) -or
                $irState.Timeouts[2] -lt 299 -or $irState.Timeouts[3] -lt 299 -or
                $irState.Requests -ne $(if ($irMode -in @('NoScope', 'Unloaded')) { 0 } elseif ($irMode -eq 'Failure') { 1 } else { 2 }) -or
                @($irState.Alerts | Where-Object { $_ }).Count -ne 0 -or $irState.HealthStates[-1] -ne $expectedHealth) {
                throw ('Idle health check failed for {0}: timeouts={1}, requests={2}, states={3}' -f $irMode, ($irState.Timeouts -join ','), $irState.Requests, ($irState.HealthStates -join ','))
            }
            if ($irMode -eq 'NoScope' -and ($irState.Messages -join ' ') -notmatch 'ServiceHealth.Read.All') { throw 'Missing health permissions must be visible.' }
            if ($irMode -eq 'Failure' -and ($irState.Messages -join ' ') -notmatch 'health check failed') { throw 'Health query failures must be visible.' }
        }
    }
}
catch { $failures.Add(('Main Menu idle health core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Start-Intuner', 'Show-IntunerNewsMenu')) {
            $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1)
            Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock())
        }
        $irState = @{ Answers = [collections.generic.queue[string]]::new(); Options = [collections.generic.list[string]]::new(); Urls = [collections.generic.list[string]]::new(); Messages = [collections.generic.list[string]]::new(); Fail = $false }
        function Clear-Host { }
        function Start-IntunerTerminalGui { }
        function Connect-IntunerGraph { throw 'Intune News must not require Graph authentication.' }
        function Set-IntunerTenantHeader { }
        function Show-IntunerHeader { param($View) }
        function Write-IntunerMenuOption { param($Key, $Text, $Alert) $irState.Options.Add(('{0}:{1}' -f $Key, $Text)) }
        function Write-IntunerMenuSpacer { }
        function Write-Host { param($Object, $ForegroundColor) $irState.Messages.Add([string]$Object) }
        function Read-IntunerInput { param($Prompt, [switch]$SingleKey, $IdleTimeoutSeconds) return $irState.Answers.Dequeue() }
        function Start-Process { param($FilePath, $ErrorAction) $irState.Urls.Add($FilePath); if ($irState.Fail) { throw 'Browser launch failed' } }
        function Exit-Intuner { }
        foreach ($irLink in @(
            @{ Key = 'P'; Label = "Microsoft - What's new in Production"; Url = 'https://learn.microsoft.com/en-us/intune/whats-new/' }
            @{ Key = 'D'; Label = "Microsoft - What's new in Development"; Url = 'https://learn.microsoft.com/en-us/intune/whats-new/in-development' }
        )) {
            foreach ($irFail in @($false, $true)) {
                $irState.Fail = $irFail; $irState.Options.Clear(); $irState.Urls.Clear(); $irState.Messages.Clear(); $irState.Answers.Clear()
                foreach ($irAnswer in $(if ($irFail) { @('N', $irLink.Key, 'ESC', 'ESC', 'E') } else { @('N', $irLink.Key, 'ESC', 'E') })) { $irState.Answers.Enqueue($irAnswer) }
                Start-Intuner
                if (-not $irState.Options.Contains('N:Intune News') -or -not $irState.Options.Contains(('{0}:{1}' -f $irLink.Key, $irLink.Label)) -or $irState.Urls.Count -ne 1 -or $irState.Urls[0] -ne $irLink.Url) { throw "Intune News shortcut $($irLink.Key) must display its submenu entry and open the correct URL." }
                if ($irFail -and ($irState.Messages -join ' ') -notmatch 'Could not open the default browser: Browser launch failed') { throw "Shortcut $($irLink.Key) must report browser launch failures." }
            }
        }
    }
}
catch { $failures.Add(('Main Menu news links core regression: {0}' -f $_.Exception.Message)) }

try {
    & {
        foreach ($irName in @('Get-IntunerAssignedObjects', 'Get-IntunerAppPlatforms', 'Get-IntunerAuditViews')) { $irParsedFunction = ($functions | Where-Object Name -eq $irName | Select-Object -First 1); Set-Item -LiteralPath ('Function:\' + $irParsedFunction.Name) -Value ($irParsedFunction.Body.GetScriptBlock()) }
        $irState = @{ BatchCount = 0; BatchUrls = [collections.generic.list[string]]::new() }
        function Get-GraphCollection { param($Uri) @(@{ id = 'windows-app'; displayName = 'Windows app'; '@odata.type' = '#microsoft.graph.win32LobApp' }, @{ id = 'ios-app'; displayName = 'iOS app'; '@odata.type' = '#microsoft.graph.iosLobApp' }) }
        function Get-IntunerBatchCollections {
            param($Collections, $ApiVersion)
            $irState.BatchCount++
            foreach ($request in $Collections) {
                $irState.BatchUrls.Add([string]$request.Url)
                [pscustomobject]@{ Request = $request; Items = [collections.generic.list[object]]::new(); Errors = [collections.generic.list[string]]::new() }
            }
        }
        $irEntries = @(Get-IntunerAssignedObjects -CollectionUri 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?$select=id,displayName' -Platforms @('Windows'))
        if ($irEntries.Count -ne 1 -or $irEntries[0].Item.id -ne 'windows-app' -or $irState.BatchCount -ne 1 -or $irState.BatchUrls[0] -ne '/deviceAppManagement/mobileApps/windows-app/assignments') { throw 'App platform filtering must happen before one batched assignment request, with a valid relative URL.' }
        if ($functionBodies['Show-RemediationFailuresReport'] -notmatch 'Get-IntunerBatchCollections -Collections \$requests' -or $functionBodies['Show-PlatformScriptsOverviewReport'] -notmatch 'Get-IntunerBatchCollections -Collections \$requests' -or $functionBodies['Show-IntunerAppReport'] -notmatch "Get-IntunerReportRows -Action 'getAppsInstallSummaryReport'") { throw 'Remediation and script states must use paginated batches; app health must use the paginated install aggregate.' }
        if ($functionBodies['Get-IntunerHygieneData'] -notmatch 'Get-IntunerBatchCollections -Collections \$groupRequests') { throw 'Hygiene group-membership probes must use retry-aware batching.' }
        $irAssignmentBody = $functionBodies['Get-IntunerDeviceAssignments']
        $irMembershipIndex = $irAssignmentBody.IndexOf('memberOf')
        $irSnapshotIndex = $irAssignmentBody.IndexOf('$inventorySnapshot = Invoke-IntunerCache')
        if ($irMembershipIndex -lt 0 -or $irSnapshotIndex -le $irMembershipIndex) { throw 'Device and user memberships must be refreshed before assignment inventories are reused.' }
        if ($functionBodies['Invoke-DeviceLookup'] -match 'userExperienceAnalyticsDeviceScores|Write-EndpointAnalyticsScore') { throw 'Endpoint Analytics must not load in the basic Devices view.' }
        $irAuditViews = @(Get-IntunerAuditViews)
        if ($irAuditViews.Count -ne 8 -or $irAuditViews[0] -ne 'Intune activity by date' -or $functionBodies['Show-IntunerAuditHistory'] -notmatch 'Enter audit lookback days \(1-365' -or $functionBodies['Show-IntunerAuditHistory'] -notmatch 'Changes only') { throw 'Audit must expose a configurable lookback and all-activity/changes-only choice.' }
    }
}
catch { $failures.Add(('Batched query and configurable audit core regression: {0}' -f $_.Exception.Message)) }
