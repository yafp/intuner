#requires -Version 7.6

# Global search and assignment inventory.
if ($null -eq $script:irDeviceAssignmentCategorySnapshots) { $script:irDeviceAssignmentCategorySnapshots = @{} }
if ($null -eq $script:irSearchInventoryCache) { $script:irSearchInventoryCache = @{} }

function Get-IntunerSearchCategories {
    <#
    .SYNOPSIS
        Defines the category menu for Global-search.
    .DESCRIPTION
        Covers common Intune inventories, including legacy and modern configuration policies. Searches object names and configured Settings Catalog policy settings; catalog definitions are also available separately. Script contents, assignments, and Entra objects are not searched.
    .EXAMPLE
        Get-IntunerSearchCategories
    .EXAMPLE
        Get-Help Get-IntunerSearchCategories -Full
    .NOTES
        Collections use Graph beta within a single batch API version. No write permissions are needed.
    .LINK
        https://learn.microsoft.com/graph/api/overview?view=graph-rest-beta
    #>
    @(
        @{ Group = 'APPLICATIONS'; Name = 'Apps'; Scopes = $script:appReportScopes; Endpoints = @(@{ Path = 'deviceAppManagement/mobileApps'; Property = 'displayName' }) }
        @{ Group = 'APPLICATIONS'; Name = 'App Configuration Policies'; Scopes = $script:appReportScopes; Endpoints = @(@{ Path = 'deviceAppManagement/mobileAppConfigurations'; Property = 'displayName' }, @{ Path = 'deviceAppManagement/targetedManagedAppConfigurations'; Property = 'displayName' }) }
        @{ Group = 'APPLICATIONS'; Name = 'App Protection Policies'; Scopes = $script:appReportScopes; Endpoints = @(@{ Path = 'deviceAppManagement/managedAppPolicies'; Property = 'displayName' }) }
        @{ Group = 'DEVICES & ENROLLMENT'; Name = 'Devices'; Scopes = $script:deviceReportScopes; Endpoints = @(@{ Path = 'deviceManagement/managedDevices'; Property = 'deviceName' }) }
        @{ Group = 'DEVICES & ENROLLMENT'; Name = 'Autopilot Profiles'; Scopes = $script:serviceConfigScopes; Endpoints = @(@{ Path = 'deviceManagement/windowsAutopilotDeploymentProfiles'; Property = 'displayName' }) }
        @{ Group = 'DEVICES & ENROLLMENT'; Name = 'Enrollment Configurations'; Scopes = $script:serviceConfigScopes; Endpoints = @(@{ Path = 'deviceManagement/deviceEnrollmentConfigurations'; Property = 'displayName' }) }
        @{ Group = 'POLICIES & CONFIGURATION'; Name = 'Policies & Configurations'; Scopes = $script:policyReportScopes; Endpoints = @(@{ Path = 'deviceManagement/deviceConfigurations'; Property = 'displayName' }, @{ Path = 'deviceManagement/configurationPolicies'; Property = 'name' }, @{ Path = 'deviceManagement/groupPolicyConfigurations'; Property = 'displayName' }, @{ Path = 'deviceManagement/deviceCompliancePolicies'; Property = 'displayName' }, @{ Path = 'deviceManagement/windowsFeatureUpdateProfiles'; Property = 'displayName' }, @{ Path = 'deviceManagement/windowsQualityUpdateProfiles'; Property = 'displayName' }, @{ Path = 'deviceManagement/windowsDriverUpdateProfiles'; Property = 'displayName' }) }
        @{ Group = 'SCRIPTS & REMEDIATIONS'; Name = 'Scripts & Remediations'; Scopes = $script:scriptReportScopes; Endpoints = @(@{ Path = 'deviceManagement/deviceManagementScripts'; Property = 'displayName' }, @{ Path = 'deviceManagement/deviceShellScripts'; Property = 'displayName' }, @{ Path = 'deviceManagement/deviceHealthScripts'; Property = 'displayName' }) }
    )
}

function Get-IntunerCatalogSettingsCategory {
    <#
    .SYNOPSIS
        Defines the Settings Catalog reference lookup.
    .DESCRIPTION
        Searches available setting definitions, category names, and metadata, not configured policy instances.
    .EXAMPLE
        Get-IntunerCatalogSettingsCategory
    .EXAMPLE
        Get-Help Get-IntunerCatalogSettingsCategory -Full
    .NOTES
        Uses the Settings Catalog Graph definition and category collections and policy read scope.
    .LINK
        https://learn.microsoft.com/graph/api/resources/intune-deviceconfig-devicemanagementconfigurationsettingdefinition?view=graph-rest-beta
    #>
    @{ Group = 'POLICIES & CONFIGURATION'; Name = 'Available Catalog Settings'; Scopes = $script:policyReportScopes; CategoryEndpoint = 'deviceManagement/configurationCategories'; Endpoints = @(@{ Path = 'deviceManagement/configurationSettings'; Property = 'displayName'; CategoryIdProperty = 'categoryId'; SearchProperties = @('name', 'displayName', 'description', 'helpText', 'keywords'); AllowPartialMatches = $true }) }
}

function ConvertFrom-IntunerSearchQuery {
    <#
    .SYNOPSIS
        Splits a global-search query into words and quoted phrases.
    .DESCRIPTION
        Unquoted words and double-quoted phrases become separate required search terms. Matching is case-insensitive; * matches any sequence.
    .PARAMETER searchTerm
        User-entered search query.
    .EXAMPLE
        ConvertFrom-IntunerSearchQuery -SearchTerm 'word1 "word2 phrase"'
    .EXAMPLE
        Get-Help ConvertFrom-IntunerSearchQuery -Full
    .NOTES
        PowerShell 7.6 or newer. Unmatched quote characters are treated as part of a word and ignored for matching.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_regular_expressions
    #>
    param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$searchTerm)

    $terms = [System.Collections.Generic.List[object]]::new()
    foreach ($match in [regex]::Matches($searchTerm, '"(?<phrase>[^"]+)"|(?<word>\S+)')) {
        $isPhrase = $match.Groups['phrase'].Success
        $text = if ($isPhrase) { $match.Groups['phrase'].Value } else { $match.Groups['word'].Value.Trim('"') }
        if (-not [string]::IsNullOrWhiteSpace($text)) { $terms.Add([pscustomobject]@{ Text = $text; IsPhrase = $isPhrase }) }
    }
    return $terms.ToArray()
}

function Get-IntunerSearchRank {
    <#
    .SYNOPSIS
        Scores a result against parsed global-search terms.
    .DESCRIPTION
        Awards 1000 points per matching term, 500 for complete coverage, 100 for a title match versus 20 for metadata only, and bounded occurrence bonuses. Exact and prefix titles receive additional weight. Requires every term unless partial matching is enabled.
    .PARAMETER name
        Primary display name for the result.
    .PARAMETER searchableText
        Combined text fields searched for the result.
    .PARAMETER queryTerms
        Parsed words and quoted phrases from ConvertFrom-IntunerSearchQuery.
    .PARAMETER allowPartialMatches
        Allow a result to match a subset of terms; each additional matching term increases its rank.
    .EXAMPLE
        Get-IntunerSearchRank -Name 'Wi-Fi policy' -SearchableText 'Wi-Fi policy settings' -QueryTerms @((ConvertFrom-IntunerSearchQuery 'Wi-Fi policy'))
    .EXAMPLE
        Get-Help Get-IntunerSearchRank -Full
    .NOTES
        The integer score is intended for ordering within a category, not as a probability.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comparison_operators
    #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$name, [Parameter(Mandatory)][AllowEmptyString()][string]$searchableText, [Parameter(Mandatory)][object[]]$queryTerms, [switch]$allowPartialMatches)

    $rank = 0
    $matchedTermCount = 0
    $nameText = [string]$name
    if ($queryTerms.Count -eq 1 -and $queryTerms[0].Text -eq '*') { return 1 }
    foreach ($term in $queryTerms) {
        $text = [string]$term.Text
        $irPattern = [regex]::Escape($text).Replace('\*', '.*?')
        $irOptions = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::Singleline
        $irTextMatches = [regex]::Matches($searchableText, $irPattern, $irOptions)
        if ($irTextMatches.Count -eq 0) {
            if ($allowPartialMatches) { continue }
            return 0
        }
        $matchedTermCount++
        $rank += 1000
        $rank += 2 * [Math]::Min(10, $irTextMatches.Count)
        $irNameMatches = [regex]::Matches($nameText, $irPattern, $irOptions)
        $nameIndex = if ($irNameMatches.Count -gt 0) { $irNameMatches[0].Index } else { -1 }
        if ($nameIndex -ge 0) {
            $rank += 100
            $rank += 5 * [Math]::Min(10, $irNameMatches.Count)
            if ($nameIndex -eq 0) { $rank += 25 }
            if ($nameText.Equals($text, [StringComparison]::OrdinalIgnoreCase)) { $rank += 75 }
        }
        else { $rank += 20 }
    }
    if ($matchedTermCount -eq 0) { return 0 }
    if ($matchedTermCount -eq $queryTerms.Count) { $rank += 500 }
    $queryText = ($queryTerms | ForEach-Object { [string]$_.Text }) -join ' '
    if ($nameText.Equals($queryText, [StringComparison]::OrdinalIgnoreCase)) { $rank += 500 }
    elseif ($nameText.StartsWith($queryText, [StringComparison]::OrdinalIgnoreCase)) { $rank += 150 }
    return $rank
}

function Format-IntunerCatalogDescription {
    <#
    .SYNOPSIS
        Cleans and shortens a settings-catalog description.
    .DESCRIPTION
        Removes leading list items and blank lines, collapses repeated whitespace, retains at most the first two sentences, and caps the result at 240 characters.
    .PARAMETER description
        Raw description text returned by the settings catalog.
    .EXAMPLE
        Format-IntunerCatalogDescription -Description "- option one`n- option two`nFirst sentence. Second sentence."
    .EXAMPLE
        Get-Help Format-IntunerCatalogDescription -Full
    .NOTES
        Pure text formatting; does not alter source Graph data.
    .LINK
        https://learn.microsoft.com/graph/api/resources/intune-deviceconfig-devicemanagementconfigurationsettingdefinition?view=graph-rest-beta
    #>
    param([AllowNull()][string]$description)

    if ([string]::IsNullOrWhiteSpace($description)) { return '' }
    $lines = @([regex]::Split($description.Trim(), '\r?\n') | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    while ($lines.Count -gt 0 -and $lines[0] -match '^(?:[-*]|\u2022|\u25AA|\u25E6|\d+[.)]|[A-Za-z][.)])\s+') {
        $lines = @($lines | Select-Object -Skip 1)
    }
    if ($lines.Count -eq 0) { return '' }
    $text = (($lines -join ' ') -replace '\s{2,}', ' ').Trim()
    $sentenceEnds = [regex]::Matches($text, '[.!?](?=\s|$)')
    if ($sentenceEnds.Count -gt 2) { $text = $text.Substring(0, $sentenceEnds[1].Index + 1) }
    if ($text.Length -gt 240) {
        $text = $text.Substring(0, 237)
        $lastSpace = $text.LastIndexOf(' ')
        if ($lastSpace -gt 0) { $text = $text.Substring(0, $lastSpace) }
        $text = $text.TrimEnd() + '...'
    }
    return $text.Trim()
}

function ConvertTo-IntunerSettingSearchText {
    <#
    .SYNOPSIS
        Extracts searchable values from a configured policy setting.
    .DESCRIPTION
        Traverses Graph setting instances and definitions without matching JSON property names or OData type metadata.
    .PARAMETER value
        A setting, nested value, or collection returned by Microsoft Graph.
    .EXAMPLE
        ConvertTo-IntunerSettingSearchText -Value @{ displayName = 'BitLocker'; value = 'Enabled' }
    .EXAMPLE
        Get-Help ConvertTo-IntunerSettingSearchText -Full
    .NOTES
        Values remain in memory and are not written to disk.
    .LINK
        https://learn.microsoft.com/graph/api/resources/intune-deviceconfigv2-devicemanagementconfigurationsetting
    #>
    param([AllowNull()]$value)
    if ($null -eq $value) { return }
    if ($value -is [string] -or $value -is [ValueType]) { [string]$value; return }
    if ($value -is [System.Collections.IDictionary]) {
        foreach ($key in $value.Keys) {
            if ([string]$key -eq '@odata.type') { continue }
            ConvertTo-IntunerSettingSearchText -Value $value[$key]
        }
        return
    }
    if ($value -is [System.Collections.IEnumerable]) {
        foreach ($item in $value) { ConvertTo-IntunerSettingSearchText -Value $item }
        return
    }
    foreach ($property in $value.PSObject.Properties) {
        if ($property.Name -eq '@odata.type') { continue }
        ConvertTo-IntunerSettingSearchText -Value $property.Value
    }
}

function Get-IntunerSearchResults {
    <#
    .SYNOPSIS
        Searches selected Intune inventories by words and quoted phrases.
    .DESCRIPTION
        Streams and searches selected collection pages, reusing complete identity-bound inventories and policy settings for two minutes when they fit the cache. Also searches individual configured Settings Catalog policy settings and their definitions. A failed category is explicitly incomplete. Matching ignores case and supports * as a wildcard.
    .PARAMETER categories
        Selected category definitions from Get-IntunerSearchCategories.
    .PARAMETER searchTerm
        Non-empty query of required words and double-quoted phrases.
    .EXAMPLE
        Get-IntunerSearchResults -Categories @(Get-IntunerSearchCategories) -SearchTerm '"BitLocker" recovery'
    .EXAMPLE
        Get-Help Get-IntunerSearchResults -Full
    .NOTES
        Caller must check selected permissions before invoking. Batch retries are bounded; incomplete categories remain explicit.
    .LINK
        https://learn.microsoft.com/graph/json-batching
    #>
    param([Parameter(Mandatory)][object[]]$categories, [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$searchTerm)

    $irSearchQueryTerms = @(ConvertFrom-IntunerSearchQuery -SearchTerm $searchTerm)
    if ($irSearchQueryTerms.Count -eq 0) { throw 'Enter at least one search word or quoted phrase.' }
    $irSearchResults = @($categories | ForEach-Object { [pscustomobject]@{ Category = $_.Name; Matches = [System.Collections.Generic.List[object]]::new(); Errors = [System.Collections.Generic.List[string]]::new(); Seen = @{} } })
    if ($null -eq $script:irSearchInventoryCache) { $script:irSearchInventoryCache = @{} }
    $irCatalogCategoryNames = @{}
    $irFailedCategoryLookups = @{}
    for ($categoryIndex = 0; $categoryIndex -lt $categories.Count; $categoryIndex++) {
        if (-not $categories[$categoryIndex].CategoryEndpoint) { continue }
        try {
            $categoryUri = 'https://graph.microsoft.com/beta/{0}?$select=id,displayName' -f $categories[$categoryIndex].CategoryEndpoint
            foreach ($catalogCategory in @(Get-GraphCollection -Uri $categoryUri)) {
                if (-not [string]::IsNullOrWhiteSpace([string]$catalogCategory.id) -and -not [string]::IsNullOrWhiteSpace([string]$catalogCategory.displayName)) {
                    $irCatalogCategoryNames[[string]$catalogCategory.id] = [string]$catalogCategory.displayName
                }
            }
        }
        catch {
            $irSearchResults[$categoryIndex].Errors.Add(('Settings Catalog categories: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)))
            $irFailedCategoryLookups[$categoryIndex] = $true
        }
    }
    $irSearchIdentity = $script:irGraphCacheIdentity
    $irSearchCacheAllowed = -not [string]::IsNullOrWhiteSpace([string]$irSearchIdentity)
    $irSearchCacheLimit = 32MB
    foreach ($irKey in @($script:irSearchInventoryCache.Keys)) {
        [void](Invoke-IntunerCache -Action Get -Cache $script:irSearchInventoryCache -Key $irKey -Identity $irSearchIdentity)
    }
    $irSearchBudget = @{ UsedBytes = 0 }
    foreach ($entry in $script:irSearchInventoryCache.Values) { $irSearchBudget.UsedBytes += $entry.SizeBytes }
    $irSearchPending = [System.Collections.Generic.List[object]]::new()
    $irPolicySettingRequests = [System.Collections.Generic.List[object]]::new()
    $irSearchPageAction = {
        param($page, $items)
        $result = $irSearchResults[$page.CategoryIndex]
        foreach ($item in $items) {
            if ($page.Stage.Cacheable) {
                $itemBytes = 128
                foreach ($property in @('id', '@odata.type') + $page.SearchProperties) {
                    foreach ($value in @($item.($property))) { $itemBytes += 2 * ([string]$value).Length }
                }
                if ($irSearchBudget.UsedBytes + $itemBytes -le $irSearchCacheLimit) {
                    $page.Stage.SizeBytes += $itemBytes
                    $irSearchBudget.UsedBytes += $itemBytes
                    $page.Stage.Items.Add($item)
                }
                else {
                    $irSearchBudget.UsedBytes -= $page.Stage.SizeBytes
                    $page.Stage.Cacheable = $false
                    $page.Stage.Items.Clear()
                }
            }
            # The managedAppPolicies base collection also contains MAM configuration policies.
            if ($page.Endpoint -eq 'deviceAppManagement/managedAppPolicies' -and $item.'@odata.type' -eq '#microsoft.graph.targetedManagedAppConfiguration') { continue }
            $name = [string]$item.($page.Property)
            if ([string]::IsNullOrWhiteSpace($name) -and $page.SearchProperties -contains 'name') { $name = [string]$item.name }
            if ($page.Endpoint -eq 'deviceManagement/configurationPolicies' -and $searchTerm.Trim() -ne '*') {
                if ([string]::IsNullOrWhiteSpace([string]$item.id)) {
                    $result.Errors.Add('A configuration policy has no ID; its settings could not be searched.')
                }
                else {
                    $irPolicySettingRequests.Add(@{
                        CategoryIndex = $page.CategoryIndex; PolicyId = [string]$item.id; PolicyName = $name
                        Url = '/deviceManagement/configurationPolicies/{0}/settings?$expand=settingDefinitions' -f [uri]::EscapeDataString([string]$item.id)
                        Stage = @{ Cacheable = $irSearchCacheAllowed; StartedAtUtc = [datetime]::UtcNow; SizeBytes = 0; Items = [System.Collections.Generic.List[object]]::new() }
                    })
                }
            }
            $searchText = @($page.SearchProperties | ForEach-Object { @($item.($_)) -join ' ' }) -join ' '
            $categoryName = ''
            if ($page.CategoryIdProperty) {
                $categoryId = [string]$item.($page.CategoryIdProperty)
                if ($irCatalogCategoryNames.ContainsKey($categoryId)) { $categoryName = [string]$irCatalogCategoryNames[$categoryId] }
                if ($categoryName) { $searchText = '{0} {1}' -f $searchText, $categoryName }
            }
            $itemKey = '{0}/{1}' -f $page.Endpoint, $item.id
            $rank = Get-IntunerSearchRank -Name $name -SearchableText $searchText -QueryTerms $irSearchQueryTerms -AllowPartialMatches:$page.AllowPartialMatches
            if ($rank -gt 0 -and -not $result.Seen.ContainsKey($itemKey)) {
                $result.Seen[$itemKey] = $true
                $description = [string]$item.description
                if ([string]::IsNullOrWhiteSpace($description)) { $description = [string]$item.helpText }
                if ($page.AllowPartialMatches) { $description = Format-IntunerCatalogDescription -Description $description }
                $categoryDisplayName = if ($page.CategoryIdProperty) { if ($categoryName) { $categoryName } else { 'Uncategorized' } } else { '' }
                $result.Matches.Add([pscustomobject]@{ Rank = $rank; Name = $name; Category = $categoryDisplayName; Id = $item.id; Type = $page.Endpoint.Split('/')[-1]; Description = $description; Setting = '' })
            }
        }
    }
    for ($categoryIndex = 0; $categoryIndex -lt $categories.Count; $categoryIndex++) {
        if ($irFailedCategoryLookups.ContainsKey($categoryIndex)) { continue }
        foreach ($endpoint in $categories[$categoryIndex].Endpoints) {
            $searchProperties = if ($endpoint.SearchProperties) { @($endpoint.SearchProperties) } else { @($endpoint.Property) }
            $selectProperties = @('id') + @($searchProperties | Select-Object -Unique)
            if ($endpoint.CategoryIdProperty) { $selectProperties += [string]$endpoint.CategoryIdProperty }
            $page = @{ CategoryIndex = $categoryIndex; Endpoint = $endpoint.Path; Property = $endpoint.Property; SearchProperties = $searchProperties; CategoryIdProperty = [string]$endpoint.CategoryIdProperty; AllowPartialMatches = [bool]$endpoint.AllowPartialMatches; Url = ('/{0}?$select={1}' -f $endpoint.Path, ($selectProperties -join ',')); Stage = @{ Cacheable = $irSearchCacheAllowed; StartedAtUtc = [datetime]::UtcNow; SizeBytes = 0; Items = [System.Collections.Generic.List[object]]::new() } }
            $cached = if ($irSearchCacheAllowed) { Invoke-IntunerCache -Action Get -Cache $script:irSearchInventoryCache -Key $page.Url -Identity $irSearchIdentity } else { $null }
            if ($null -ne $cached) {
                Register-IntunerCachedData -LoadedAtUtc $cached.LoadedAtUtc
                $page.Stage.Cacheable = $false
                & $irSearchPageAction $page $cached.Items
            }
            else { $irSearchPending.Add($page) }
        }
    }
    foreach ($source in @(Get-IntunerBatchCollections -Collections $irSearchPending.ToArray() -OnPage $irSearchPageAction)) {
        $page = $source.Request
        foreach ($detail in $source.Errors) { $irSearchResults[$page.CategoryIndex].Errors.Add(('{0}: {1}' -f $page.Endpoint, $detail)) }
        if ($source.Errors.Count -eq 0 -and $page.Stage.Cacheable) {
            [void](Invoke-IntunerCache -Action Set -Cache $script:irSearchInventoryCache -Key $page.Url -Identity $irSearchIdentity -Entry @{ LoadedAtUtc = $page.Stage.StartedAtUtc; SizeBytes = $page.Stage.SizeBytes; Items = $page.Stage.Items })
        }
    }
    $irPolicySettingPageAction = {
        param($request, $settings)
        $result = $irSearchResults[$request.CategoryIndex]
        foreach ($setting in $settings) {
            if ($request.FromCache) {
                $settingText = $setting.Text
                $settingLabel = $setting.Label
            }
            else {
                $definitions = @($setting.settingDefinitions)
                if ($null -eq $setting.settingInstance -or $null -eq $setting.settingDefinitions -or $setting.'settingDefinitions@odata.nextLink') {
                    $result.Errors.Add(('Settings for policy {0}: setting instance or complete definitions unavailable.' -f $request.PolicyName))
                    if ($request.Stage.Cacheable) {
                        $irSearchBudget.UsedBytes -= $request.Stage.SizeBytes
                        $request.Stage.Cacheable = $false
                        $request.Stage.Items.Clear()
                    }
                    continue
                }
                $settingNames = @($definitions | ForEach-Object { if ($_.displayName) { [string]$_.displayName } elseif ($_.name) { [string]$_.name } } | Select-Object -Unique)
                $settingValues = @(ConvertTo-IntunerSettingSearchText -Value $setting.settingInstance)
                $selectedOptions = @($definitions | ForEach-Object { $_.options } | Where-Object { $_.itemId -and $_.itemId -in $settingValues } | ForEach-Object { if ($_.displayName) { [string]$_.displayName } elseif ($_.name) { [string]$_.name } })
                $settingText = @($settingValues + $settingNames + $selectedOptions) -join ' '
                $settingLabel = if ($settingNames.Count) { $settingNames -join ', ' } else { [string]$setting.settingInstance.settingDefinitionId }
                if ($request.Stage.Cacheable) {
                    $itemBytes = 128 + 2 * ($settingText.Length + $settingLabel.Length)
                    if ($irSearchBudget.UsedBytes + $itemBytes -le $irSearchCacheLimit) {
                        $request.Stage.SizeBytes += $itemBytes
                        $irSearchBudget.UsedBytes += $itemBytes
                        $request.Stage.Items.Add([pscustomobject]@{ Text = $settingText; Label = $settingLabel })
                    }
                    else {
                        $irSearchBudget.UsedBytes -= $request.Stage.SizeBytes
                        $request.Stage.Cacheable = $false
                        $request.Stage.Items.Clear()
                    }
                }
            }
            $settingRank = Get-IntunerSearchRank -Name '' -SearchableText $settingText -QueryTerms $irSearchQueryTerms -AllowPartialMatches
            if ($settingRank -le 0) { continue }
            $rank = Get-IntunerSearchRank -Name $request.PolicyName -SearchableText ($request.PolicyName + ' ' + $settingText) -QueryTerms $irSearchQueryTerms
            if ($rank -le 0) { continue }
            $match = @($result.Matches | Where-Object { $_.Type -eq 'configurationPolicies' -and $_.Id -eq $request.PolicyId } | Select-Object -First 1)
            if ($match.Count) {
                if ($rank -gt $match[0].Rank) { $match[0].Rank = $rank }
                if ($settingLabel -and $settingLabel -notin @($match[0].Setting -split '; ')) {
                    $match[0].Setting = (@($match[0].Setting, $settingLabel) | Where-Object { $_ }) -join '; '
                }
            }
            else {
                $result.Matches.Add([pscustomobject]@{ Rank = $rank; Name = $request.PolicyName; Category = ''; Id = $request.PolicyId; Type = 'configurationPolicies'; Description = ''; Setting = $settingLabel })
            }
        }
    }
    $irPolicySettingPending = [System.Collections.Generic.List[object]]::new()
    foreach ($request in $irPolicySettingRequests) {
        $cached = if ($irSearchCacheAllowed) { Invoke-IntunerCache -Action Get -Cache $script:irSearchInventoryCache -Key $request.Url -Identity $irSearchIdentity } else { $null }
        if ($null -ne $cached) {
            Register-IntunerCachedData -LoadedAtUtc $cached.LoadedAtUtc
            $request.FromCache = $true
            & $irPolicySettingPageAction $request $cached.Items
        }
        else { $irPolicySettingPending.Add($request) }
    }
    foreach ($source in @(Get-IntunerBatchCollections -Collections $irPolicySettingPending.ToArray() -OnPage $irPolicySettingPageAction)) {
        foreach ($detail in $source.Errors) { $irSearchResults[$source.Request.CategoryIndex].Errors.Add(('Settings for policy {0}: {1}' -f $source.Request.PolicyName, $detail)) }
        $stage = $source.Request.Stage
        if ($source.Errors.Count -eq 0 -and $stage.Cacheable) {
            [void](Invoke-IntunerCache -Action Set -Cache $script:irSearchInventoryCache -Key $source.Request.Url -Identity $irSearchIdentity -Entry @{ LoadedAtUtc = $stage.StartedAtUtc; SizeBytes = $stage.SizeBytes; Items = $stage.Items })
        }
        elseif ($stage.Cacheable) { $irSearchBudget.UsedBytes -= $stage.SizeBytes }
    }
    return $irSearchResults
}

function Write-IntunerCatalogSearchResults {
    <#
    .SYNOPSIS
        Displays catalog settings with rank, name, category, and identifier; full metadata remains available in record details.
    .DESCRIPTION
        Shows rank and name, with endpoint type only when multiple types are present, followed by wrapped description and ID lines. Every matching query term is highlighted in descriptions.
    .PARAMETER rows
        Ranked catalog-setting matches containing name, category, type, description, and ID.
    .PARAMETER queryTerms
        Parsed words and quoted phrases to highlight in descriptions.
    .EXAMPLE
        Write-IntunerCatalogSearchResults -Rows $matches -QueryTerms @(ConvertFrom-IntunerSearchQuery 'Defender')
    .EXAMPLE
        Get-Help Write-IntunerCatalogSearchResults -Full
    .NOTES
        Category names are resolved from each setting definition's categoryId.
    .LINK
        https://learn.microsoft.com/graph/api/overview?view=graph-rest-beta
    #>
    param([AllowEmptyCollection()][object[]]$rows = @(), [Parameter(Mandatory)][object[]]$queryTerms)

    if ($rows.Count -eq 0) { Write-Host 'No matching results.' -ForegroundColor White; return }
    if ($script:irUiActive -and -not $script:irUiRenderingTable) {
        if ($script:irUiCurrentLine.Count -gt 0) { Write-Host }
        $script:irUiLineItemIds.Add(('block:{0}' -f $script:irUiLines.Count))
        $script:irUiLines.Add([pscustomobject]@{ Kind = 'Table'; Writer = 'Write-IntunerCatalogSearchResults'; Parameters = @{ Rows = @($rows); QueryTerms = @($queryTerms) }; CachedWidth = 0; CachedLines = @(); CachedLineItemIds = @() })
        return
    }
    if ($script:irUiRenderingTable) { $script:irUiCurrentItemId = ('{0}:record:0' -f $script:irUiTableRecordPrefix) }
    $layout = Get-IntunerLayout -Width $Host.UI.RawUI.WindowSize.Width -Height $Host.UI.RawUI.WindowSize.Height
    $width = if ($script:irUiRenderingTable) { $script:irUiTableWidth } else { [math]::Max(20, $layout.ContentWidth - 2) }
    $categoryWidth = 20
    $nameWidth = [math]::Max(8, $width - 6 - $categoryWidth - 2)
    $columnFormat = '{0,-6} {1,-' + $nameWidth + '} {2,-' + $categoryWidth + '}'
    $header = $columnFormat -f 'Rank', 'Name', 'Category'
    Write-IntunerBold -Text $header.TrimEnd() -ForegroundColor Cyan
    Write-Host ('-' * $width) -ForegroundColor Cyan

    $writeHighlighted = {
        param([string]$text)
        $offset = 0
        while ($offset -lt $text.Length) {
            $nextMatch = $null
            foreach ($term in $queryTerms) {
                $termText = [string]$term.Text
                if ([string]::IsNullOrEmpty($termText) -or $termText -match '^\*+$') { continue }
                $pattern = [regex]::Escape($termText).Replace('\*', '.*?')
                $match = [regex]::Match($text.Substring($offset), $pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
                $matchIndex = $offset + $match.Index
                if ($match.Success -and $match.Length -gt 0 -and ($null -eq $nextMatch -or $matchIndex -lt $nextMatch.Index)) {
                    $nextMatch = [pscustomobject]@{ Index = $matchIndex; Length = $match.Length }
                }
            }
            if ($null -eq $nextMatch) {
                Write-Host $text.Substring($offset) -ForegroundColor White -NoNewline
                break
            }
            if ($nextMatch.Index -gt $offset) { Write-Host $text.Substring($offset, $nextMatch.Index - $offset) -ForegroundColor White -NoNewline }
            Write-Host $text.Substring($nextMatch.Index, $nextMatch.Length) -ForegroundColor Green -NoNewline
            $offset = $nextMatch.Index + $nextMatch.Length
        }
    }
    $rowIndex = 0
    foreach ($row in $rows) {
        if ($script:irUiRenderingTable) { $script:irUiCurrentItemId = ('{0}:record:{1}' -f $script:irUiTableRecordPrefix, $rowIndex) }
        $name = [string]$row.Name
        if ($name.Length -gt $nameWidth) { $name = $name.Substring(0, $nameWidth - 3) + '...' }
        $category = [string]$row.Category
        if ($category.Length -gt $categoryWidth) { $category = $category.Substring(0, $categoryWidth - 3) + '...' }
        Write-Host ('{0,-6} ' -f $row.Rank) -ForegroundColor White -NoNewline
        & $writeHighlighted $name
        Write-Host ' ' -NoNewline
        & $writeHighlighted $category
        Write-Host
        Write-Host ('  ID: {0}' -f $row.Id) -ForegroundColor White
        Write-Host
        $rowIndex++
    }
}

function Show-IntunerGlobalSearch {
    <#
    .SYNOPSIS
        Runs the Global Search or Settings Catalog workflow.
    .DESCRIPTION
        Search offers category searches and a Users action. Category search accepts immediate shortcuts, 0 for ALL or M for comma-separated numbers. Selecting only Devices opens the existing device lookup. CatalogOnly searches the Settings Catalog reference category.
    .PARAMETER catalogOnly
        Search only available Settings Catalog definitions instead of showing the Global Search category menu.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-IntunerGlobalSearch }
    .EXAMPLE
        Show-IntunerGlobalSearch -CatalogOnly
    .EXAMPLE
        Get-Help Show-IntunerGlobalSearch -Full
    .NOTES
        PowerShell 7.6 or newer. Global Search searches names and configured Settings Catalog policy settings; catalog lookup searches available setting-definition metadata.
    .LINK
        https://learn.microsoft.com/graph/api/overview?view=graph-rest-beta
    #>
    param([switch]$catalogOnly)
    $searchView = if ($catalogOnly) { 'Settings Catalog' } else { 'Search' }
    Show-IntunerHeader -View $searchView
    if ($catalogOnly) {
        $selectedCategories = @(Get-IntunerCatalogSettingsCategory)
    }
    else {
        $categories = @(Get-IntunerSearchCategories)
        for ($categoryIndex = 0; $categoryIndex -lt $categories.Count; $categoryIndex++) {
            $irKey = if ($categoryIndex -lt 9) { [string]($categoryIndex + 1) } else { [string][char](65 + $categoryIndex - 9) }
            Write-IntunerMenuOption -Key $irKey -Text $categories[$categoryIndex].Name
        }
        Write-IntunerMenuOption -Key '9' -Text 'Users'
        Write-Host
        Write-IntunerMenuOption -Key '0' -Text 'All categories'
        Write-IntunerMenuOption -Key 'M' -Text 'Multiple categories'
        $irSelectionPrompt = 'Select a search category (9 for Users, 0 for All, M for multiple): '
        while ($true) {
            $selection = Read-IntunerMenuSelection -Prompt $irSelectionPrompt -ChoiceCount $categories.Count -CacheKey 'search.categories'
            if ([string]::IsNullOrWhiteSpace($selection) -or $selection -eq 'ESC') { return }
            if ($selection -eq '9') {
                Show-UserLookupMenu
                return
            }
            if ($selection.Trim() -ieq 'ALL') { $selectedCategories = $categories; break }
            $selectedNumbers = @($selection.Split(',') | ForEach-Object { $_.Trim() })
            $invalid = @($selectedNumbers | Where-Object { $_ -notmatch '^\d{1,2}$' -or [int]$_ -lt 1 -or [int]$_ -gt $categories.Count })
            if ($invalid.Count -eq 0) {
                $selectedCategories = @($selectedNumbers | ForEach-Object { [int]$_ - 1 } | Sort-Object -Unique | ForEach-Object { $categories[$_] })
                break
            }
            if ($null -ne $script:reportSelections) { $script:reportSelections.Remove('search.categories') }
            Write-Host 'Enter valid category numbers separated by commas, or ALL.' -ForegroundColor Yellow
        }
    }
    if (-not $catalogOnly -and $selectedCategories.Count -eq 1 -and $selectedCategories[0].Name -eq 'Devices') {
        Show-DeviceLookupMenu
        return
    }
    $requiredScopes = @($selectedCategories | ForEach-Object { $_.Scopes } | Sort-Object -Unique)
    $scopePath = @($selectedCategories | ForEach-Object { $_.Name }) -join ', '
    Show-IntunerHeader -View ('{0} -> {1}' -f $searchView, $scopePath)
    if (-not (Test-GraphAccess -RequiredScopes $requiredScopes)) { return }
    $searchTerm = Read-IntunerInput -Prompt 'Search with words or double-quoted phrases (* = all records): ' -CacheKey 'search.term'
    if ([string]::IsNullOrWhiteSpace($searchTerm) -or $searchTerm -eq 'ESC') { return }
    $queryTerms = @(ConvertFrom-IntunerSearchQuery -SearchTerm $searchTerm.Trim())
    if ($queryTerms.Count -eq 0) { Write-Host 'Enter at least one search word or quoted phrase.' -ForegroundColor Yellow; return }
    $highlightTerm = ($queryTerms | ForEach-Object { [string]$_.Text }) -join ' '
    try { $results = @(Invoke-WithSpinner -Action { Get-IntunerSearchResults -Categories $selectedCategories -SearchTerm $searchTerm.Trim() }) }
    catch {
        Write-Host ('{0} failed: {1}' -f $(if ($catalogOnly) { 'Settings Catalog' } else { 'Global Search' }), (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red
        $irNavigationChoice = ''
        Wait-IntunerReport -ReturnMenu 'Main Menu' -AllowNextSearch -NavigationChoice ([ref]$irNavigationChoice)
        if ($irNavigationChoice -eq 'R') { $script:irSearchInventoryCache = @{} }
        return
    }
    Show-IntunerHeader -View ('{0} -> {1} -> {2}' -f $searchView, $scopePath, $searchTerm.Trim())
    Write-IntunerBold -Text ('Results for: {0}' -f $searchTerm.Trim()) -ForegroundColor Cyan
    Write-Host
    foreach ($result in $results) {
        if ($result.Errors.Count -gt 0) {
            Write-IntunerBold -Text ('{0}: incomplete (results withheld)' -f $result.Category) -ForegroundColor Yellow
            foreach ($detail in @($result.Errors | Select-Object -Unique)) { Write-Host $detail -ForegroundColor Red }
        }
        else {
            Write-IntunerBold -Text ('{0}: ' -f $result.Category) -ForegroundColor Cyan -NoNewline
            $irCountColor = if ($result.Matches.Count -gt 0) { 'Green' } else { 'Yellow' }
            Write-IntunerBold -Text ([string]$result.Matches.Count) -ForegroundColor $irCountColor -NoNewline
            Write-IntunerBold -Text ' detected' -ForegroundColor Cyan
            if ($result.Matches.Count -gt 0) {
                $sortedMatches = @($result.Matches.ToArray() | Sort-Object @{ Expression = { $_.Rank }; Descending = $true }, Name, Type, Id)
                if ($result.Category -eq 'Available Catalog Settings') { Write-IntunerCatalogSearchResults -Rows $sortedMatches -QueryTerms $queryTerms }
                else {
                    $properties = if ($result.Category -eq 'Policies & Configurations') { @('Rank', 'Name', 'Setting', 'Type', 'Id') } else { @('Rank', 'Name', 'Type', 'Id') }
                    Write-IntunerTable -Rows $sortedMatches -Property $properties -SearchTerm $highlightTerm -SearchTerms @($queryTerms | ForEach-Object { [string]$_.Text }) -SearchWildcard
                }
            }
        }
        Write-Host
    }
    $irNavigationChoice = ''
    Wait-IntunerReport -ReturnMenu 'Main Menu' -AllowNextSearch -NavigationChoice ([ref]$irNavigationChoice)
    if ($irNavigationChoice -eq 'R') { $script:irSearchInventoryCache = @{} }
}

function Show-IntunerCatalogSettingsLookup {
    <#
    .SYNOPSIS
        Searches available Settings Catalog definitions.
    .DESCRIPTION
        Opens the reference-only catalog lookup from the Main Menu without searching tenant policy instances.
    .EXAMPLE
        Show-IntunerCatalogSettingsLookup
    .EXAMPLE
        Get-Help Show-IntunerCatalogSettingsLookup -Full
    .NOTES
        Uses the shared Global Search query, ranking, and result workflow.
    .LINK
        https://learn.microsoft.com/graph/api/resources/intune-deviceconfig-devicemanagementconfigurationsettingdefinition?view=graph-rest-beta
    #>
    Show-IntunerGlobalSearch -CatalogOnly
}

function Get-IntunerBatchClock {
    <#
    .SYNOPSIS
        Returns monotonic time for batch retry scheduling.
    .DESCRIPTION
        Uses a monotonic clock so wall-clock corrections do not change retry delays.
    .EXAMPLE
        Get-IntunerBatchClock
    .EXAMPLE
        $now = Get-IntunerBatchClock
    .NOTES
        The value is elapsed seconds from an unspecified origin.
    .LINK
        https://learn.microsoft.com/dotnet/api/system.diagnostics.stopwatch.gettimestamp
    #>
    return [System.Diagnostics.Stopwatch]::GetTimestamp() / [double][System.Diagnostics.Stopwatch]::Frequency
}

function Get-IntunerBatchCollections {
    <#
    .SYNOPSIS
        Loads multiple beta collections in batches of up to 20 requests.
    .DESCRIPTION
        Follows each collection's nextLink, preserving request metadata and collecting source errors separately. Used for assignment inventories and their assignment subcollections; incomplete sources must not be interpreted as empty.
    .PARAMETER collections
        Descriptors with a relative Url and caller metadata. Single=true reads an individual resource; FirstPageOnly=true reads only the first collection page and reports HasNext.
    .PARAMETER apiVersion
        Shared Graph API version for the requests; defaults to beta.
    .PARAMETER onPage
        Optional callback receiving the original request descriptor and each page's items.
    .PARAMETER metrics
        Optional hashtable populated with subrequest, page, retry and throttle counts.
    .EXAMPLE
        Get-IntunerBatchCollections -Collections @(@{ Url = '/deviceAppManagement/mobileApps?$select=id,displayName' })
    .EXAMPLE
        Get-Help Get-IntunerBatchCollections -Full
    .NOTES
        Caller checks Graph permissions and runs the shared spinner. Throttled requests are retried twice.
    .LINK
        https://learn.microsoft.com/graph/json-batching
    #>
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$collections, [ValidateSet('beta', 'v1.0')][string]$apiVersion = 'beta', [scriptblock]$onPage, [hashtable]$metrics)
    $cancelToken = Get-IntunerOperationCancellationToken
    if ($null -ne $metrics) { $metrics.Requests = 0; $metrics.Pages = 0; $metrics.Retries = 0; $metrics.Throttles = 0 }
    $results = @($collections | ForEach-Object { [pscustomobject]@{ Request = $_; Items = [System.Collections.Generic.List[object]]::new(); Errors = [System.Collections.Generic.List[string]]::new(); Links = @{}; HasNext = $false } })
    $ready = [System.Collections.Generic.Queue[object]]::new()
    $delayed = [System.Collections.Generic.PriorityQueue[object, double]]::new()
    for ($index = 0; $index -lt $collections.Count; $index++) { $ready.Enqueue(@{ Index = $index; Url = $collections[$index].Url; Attempt = 0 }) }
    while ($ready.Count -gt 0 -or $delayed.Count -gt 0) {
        Assert-IntunerOperationActive -Token $cancelToken
        $now = Get-IntunerBatchClock
        $nextPage = $null; $due = 0.0
        while ($delayed.TryPeek([ref]$nextPage, [ref]$due) -and $due -le $now) { $ready.Enqueue($delayed.Dequeue()) }
        if ($ready.Count -eq 0) {
            Wait-IntunerGraphRetry -Seconds ($due - $now) -Token $cancelToken
            continue
        }
        $pageCount = [Math]::Min(20, $ready.Count)
        $pages = @(for ($index = 0; $index -lt $pageCount; $index++) { $ready.Dequeue() })
        $requests = @(for ($index = 0; $index -lt $pages.Count; $index++) { @{ id = [string]$index; method = 'GET'; url = $pages[$index].Url } })
        if ($null -ne $metrics) { $metrics.Requests += $requests.Count }
        $responseIndex = @{}
        $requestErrors = @{}
        for ($offset = 0; $offset -lt $requests.Count; $offset += 20) {
            Assert-IntunerOperationActive -Token $cancelToken
            $lastIndex = [math]::Min($offset + 19, $requests.Count - 1)
            $batchRequests = @($requests[$offset..$lastIndex])
            $batchResponses = @()
            try {
                $batchResponses = @(Invoke-GraphBatch -Requests $batchRequests -ApiVersion $apiVersion)
            }
            catch {
                $errorText = '{0} {1}' -f $_.Exception.Message, $_.ErrorDetails.Message
                $status = $_.Exception.Response.StatusCode
                $retryStatus = if ($null -ne $status) { if ($status -in @(429, 502, 503, 504)) { [int]$status } else { 0 } } elseif ($errorText -match '(?i)\b429\b|TooManyRequests|Too Many Requests') { 429 } elseif ($errorText -match '(?i)\b502\b|BadGateway|Bad Gateway') { 502 } elseif ($errorText -match '(?i)\b503\b|ServiceUnavailable|Service Unavailable') { 503 } elseif ($errorText -match '(?i)\b504\b|GatewayTimeout|Gateway Timeout') { 504 } else { 0 }
                if ($retryStatus) {
                    $retryAfter = Get-IntunerGraphRetryAfter -Headers $_.Exception.Response.Headers -ErrorText $errorText
                    foreach ($request in $batchRequests) { $responseIndex[[string]$request.id] = @{ id = $request.id; status = $retryStatus; headers = @{ 'Retry-After' = $retryAfter }; body = @{ error = @{ message = (Get-GraphErrorDetail -ErrorRecord $_) } } } }
                }
                else { foreach ($request in $batchRequests) { $requestErrors[[string]$request.id] = Get-GraphErrorDetail -ErrorRecord $_ } }
            }
            Assert-IntunerOperationActive -Token $cancelToken
            $batchPageCount = 0
            $batchRecordCount = 0
            foreach ($response in $batchResponses) {
                $responseId = [string]$response.id
                $index = 0
                if (-not $responseIndex.ContainsKey($responseId) -and [int]::TryParse($responseId, [ref]$index) -and
                    $index -ge $offset -and $index -le $lastIndex -and [int]$response.status -eq 200) {
                    $request = $results[$pages[$index].Index].Request
                    if ($request.Single) { $batchPageCount++; $batchRecordCount++ }
                    elseif (Test-IntunerGraphCollectionResponse -Response $response.body) { $batchPageCount++; $batchRecordCount += @($response.body.value).Count }
                }
                $responseIndex[$responseId] = $response
            }
            if ($batchPageCount) { Add-IntunerPageProgress -PageCount $batchPageCount -RecordCount $batchRecordCount }
        }
        for ($index = 0; $index -lt $pages.Count; $index++) {
            Assert-IntunerOperationActive -Token $cancelToken
            $page = $pages[$index]; $result = $results[$page.Index]; $response = $responseIndex[[string]$index]
            if ($requestErrors.ContainsKey([string]$index)) { $result.Errors.Add($requestErrors[[string]$index]); continue }
            if ($null -eq $response -or [int]$response.status -ne 200) {
                if ($null -ne $metrics -and $null -ne $response -and [int]$response.status -eq 429) { $metrics.Throttles++ }
                $message = if ($null -eq $response) { 'Missing batch response' } else { 'HTTP {0}: {1}' -f $response.status, $response.body.error.message }
                if ($null -ne $response -and [int]$response.status -in @(429, 502, 503, 504)) {
                    $retryAfter = Get-IntunerGraphRetryAfter -Headers $response.headers
                    $delay = Get-IntunerGraphRetryDelay -Attempt $page.Attempt -RetryAfter $retryAfter
                    if ($null -ne $delay) {
                        if ($null -ne $metrics) { $metrics.Retries++ }
                        $dueAt = (Get-IntunerBatchClock) + $delay
                        $delayed.Enqueue(@{ Index = $page.Index; Url = $page.Url; Attempt = $page.Attempt + 1 }, $dueAt)
                        continue
                    }
                    $message += ('; Retry-After: {0}' -f $retryAfter)
                }
                $result.Errors.Add($message); continue
            }
            if ($result.Request.Single) {
                if ($null -ne $metrics) { $metrics.Pages++ }
                if ($null -ne $onPage) { [void](& $onPage $result.Request @($response.body)) }
                else { $result.Items.Add($response.body) }
            }
            else {
                if (-not (Test-IntunerGraphCollectionResponse -Response $response.body)) { $result.Errors.Add('Invalid collection response: missing or invalid value array'); continue }
                if ($null -ne $metrics) { $metrics.Pages++ }
                if ($null -ne $onPage) { [void](& $onPage $result.Request @($response.body.value)) }
                else { foreach ($item in $response.body.value) { $result.Items.Add($item) } }
            }
            $nextLink = [string]$response.body.'@odata.nextLink'
            if ($nextLink) {
                $result.HasNext = $true
                if ($result.Request.FirstPageOnly) { continue }
                $prefix = (Get-IntunerGraphEndpoint) + '/' + $apiVersion
                if (-not $nextLink.StartsWith($prefix + '/', [StringComparison]::OrdinalIgnoreCase) -or $result.Links.ContainsKey($nextLink)) { $result.Errors.Add('Unexpected or repeated paging URL'); continue }
                $result.Links[$nextLink] = $true
                $ready.Enqueue(@{ Index = $page.Index; Url = $nextLink.Substring($prefix.Length); Attempt = 0 })
            }
        }
    }
    Assert-IntunerOperationActive -Token $cancelToken
    return $results
}

function Get-IntunerAssignmentRequiredScopes {
    <#
    .SYNOPSIS
        Determines permissions required for assignment lookup.
    .DESCRIPTION
        Adds the application-only directory permission for application and managed-identity sessions.
    .PARAMETER additionalScopes
        Feature-specific permissions required alongside assignment permissions.
    .EXAMPLE
        Get-IntunerAssignmentRequiredScopes -AdditionalScopes @('DeviceManagementApps.Read.All')
    .EXAMPLE
        Get-Help Get-IntunerAssignmentRequiredScopes -Full
    .NOTES
        Permission checks remain the caller's responsibility; this does not request consent.
    .LINK
        https://learn.microsoft.com/graph/api/user-list-memberof
    #>
    param([string[]]$additionalScopes = @())
    $context = if (Get-Command Get-MgContext -ErrorAction SilentlyContinue) { Get-MgContext -ErrorAction SilentlyContinue }
    @($script:assignmentLookupScopes + $additionalScopes + $(if (Test-IntunerApplicationAuth -Context $context) { $script:appOnlyAssignmentScopes }) | Sort-Object -Unique)
}

function Resolve-IntunerAssignmentTargets {
    <#
    .SYNOPSIS
        Matches Intune assignment targets to device and user contexts.
    .DESCRIPTION
        Handles allDevices, allLicensedUsers, included groups and excluded groups. Exclusions apply within the same device/user context and app intent. Filters, unknown target types, and incomplete group membership are explicitly unresolved; platform and licensing applicability are not inferred.
    .PARAMETER assignments
        Complete assignment collection for one Intune object.
    .PARAMETER contexts
        Device/user contexts with Kind, Label, Groups dictionary, and Complete flag.
    .PARAMETER requireKnownTarget
        Exclude unknown target types and groups whose membership is not established.
    .EXAMPLE
        Resolve-IntunerAssignmentTargets -Assignments @() -Contexts @()
    .EXAMPLE
        Get-Help Resolve-IntunerAssignmentTargets -Full
    .NOTES
        Pure offline helper. Target matches are not proof of deployment or device applicability.
    .LINK
        https://learn.microsoft.com/intune/intune-service/configuration/device-profile-assign
    #>
    param([AllowEmptyCollection()][object[]]$assignments = @(), [AllowEmptyCollection()][object[]]$contexts = @(), [switch]$requireKnownTarget)
    foreach ($assignment in $assignments) {
        $target = $assignment.target
        $type = ([string]$target.'@odata.type').TrimStart('#').Split('.')[-1]
        if ($type -eq 'exclusionGroupAssignmentTarget') { continue }
        if ($type -notin @('allDevicesAssignmentTarget', 'allLicensedUsersAssignmentTarget', 'groupAssignmentTarget')) {
            if (-not $requireKnownTarget) { [pscustomobject]@{ Context = 'Unknown'; Intent = $assignment.intent; Target = $type; Evaluation = 'Unresolved target type' } }
            continue
        }
        foreach ($context in $contexts) {
            $targetMatches = ($type -eq 'allDevicesAssignmentTarget' -and $context.Kind -eq 'Device') -or ($type -eq 'allLicensedUsersAssignmentTarget' -and $context.Kind -eq 'User') -or ($type -eq 'groupAssignmentTarget' -and ($context.Groups.ContainsKey([string]$target.groupId) -or (-not $requireKnownTarget -and -not $context.Complete)))
            if (-not $targetMatches) { continue }
            $excluded = @($assignments | Where-Object { ([string]$_.target.'@odata.type').EndsWith('exclusionGroupAssignmentTarget') -and $context.Groups.ContainsKey([string]$_.target.groupId) -and ([string]$_.intent -eq [string]$assignment.intent) })
            $evaluation = 'Target match; verify platform/licensing'
            if ($excluded.Count -gt 0) {
                if (@($excluded | Where-Object { $_.target.deviceAndAppManagementAssignmentFilterId }).Count -gt 0) { $evaluation = 'Exclusion filter unresolved' }
                else { continue }
            }
            if (-not $context.Complete) { $evaluation = 'Group membership/exclusions incomplete' }
            if ($target.deviceAndAppManagementAssignmentFilterId) { $evaluation += ('; filter {0}: {1} unresolved' -f $target.deviceAndAppManagementAssignmentFilterType, $target.deviceAndAppManagementAssignmentFilterId) }
            $targetLabel = if ($target.groupId) { [string]$target.groupId } else { $type }
            [pscustomobject]@{ Context = $context.Label; Intent = $assignment.intent; Target = $targetLabel; Evaluation = $evaluation }
        }
    }
}

function Get-IntunerAssignmentCollectionUri {
    <#
    .SYNOPSIS
        Builds a supported relative assignment collection URI.
    .DESCRIPTION
        Uses the normal object collection for most Intune inventories. Resolves managedAppPolicies to its concrete protection/configuration collection because the base resource does not expose assignments.
    .PARAMETER collectionPath
        Relative inventory path without API version or leading slash.
    .PARAMETER item
        Graph object with id and, for managedAppPolicies, @odata.type.
    .EXAMPLE
        Get-IntunerAssignmentCollectionUri -CollectionPath 'deviceAppManagement/managedAppPolicies' -Item @{ id = 'policy'; '@odata.type' = '#microsoft.graph.iosManagedAppProtection' }
    .EXAMPLE
        Get-Help Get-IntunerAssignmentCollectionUri -Full
    .NOTES
        Unknown managed-policy types are errors, never silently treated as unassigned.
    .LINK
        https://learn.microsoft.com/graph/api/intune-mam-targetedmanagedapppolicyassignment-list?view=graph-rest-beta
    #>
    param([Parameter(Mandatory)][string]$collectionPath, [Parameter(Mandatory)][object]$item)
    if ($collectionPath -eq 'deviceAppManagement/managedAppPolicies') {
        $type = ([string]$item.'@odata.type').TrimStart('#').Split('.')[-1]
        $collections = @{
            iosManagedAppProtection = 'iosManagedAppProtections'
            androidManagedAppProtection = 'androidManagedAppProtections'
            windowsManagedAppProtection = 'windowsManagedAppProtections'
            windowsInformationProtectionPolicy = 'windowsInformationProtectionPolicies'
            mdmWindowsInformationProtectionPolicy = 'mdmWindowsInformationProtectionPolicies'
            targetedManagedAppConfiguration = 'targetedManagedAppConfigurations'
        }
        if (-not $collections.ContainsKey($type)) { throw ('Cannot resolve assignment endpoint for app policy type: {0}' -f $type) }
        $collectionPath = 'deviceAppManagement/' + $collections[$type]
    }
    '/{0}/{1}/assignments' -f $collectionPath, [uri]::EscapeDataString([string]$item.id)
}

function Get-IntunerDeviceAssignments {
    <#
    .SYNOPSIS
        Collects assignment target matches for a loaded Intune device.
    .DESCRIPTION
        Reuses complete direct membership snapshots briefly, then batches the selected inventories and assignment collections. Apps are limited to known platform and target matches. Inaccessible sources are warnings, never proof of no assignments.
    .PARAMETER device
        Managed device with id, azureADDeviceId, operatingSystem, and optional userId.
    .PARAMETER category
        Assignment category to load: Apps or Scripts.
    .EXAMPLE
        Get-IntunerDeviceAssignments -Device $device -Category Scripts
    .EXAMPLE
        Get-IntunerDeviceAssignments -Device $device -Category Apps
    .NOTES
        Caller checks inventory and directory scopes. Direct memberships avoid incorrectly treating nested groups as supported Intune assignments. This is a targeting snapshot, not the Intune applicability engine.
    .LINK
        https://learn.microsoft.com/graph/api/device-list-memberof
    #>
    param([Parameter(Mandatory)][object]$device, [Parameter(Mandatory)][ValidateSet('Apps', 'Scripts')][string]$category)
    $warnings = [System.Collections.Generic.List[string]]::new()
    $contexts = [System.Collections.Generic.List[object]]::new()
    $identity = $script:irGraphCacheIdentity
    $membershipKey = ConvertTo-Json -Compress -InputObject @([string]$device.id, [string]$device.azureADDeviceId, [string]$device.userId, [string]$device.userPrincipalName)
    $startedAtUtc = [datetime]::UtcNow
    $membershipCacheStore = @{ Membership = $script:irDeviceMembershipCache }
    $membershipCache = Invoke-IntunerCache -Action Get -Cache $membershipCacheStore -Key 'Membership' -Identity $identity
    if ($null -ne $membershipCache -and $membershipCache.Key -eq $membershipKey) {
        Register-IntunerCachedData -LoadedAtUtc $membershipCache.LoadedAtUtc
        foreach ($context in $membershipCache.Contexts) { $contexts.Add($context) }
    }
    else {
        $script:irDeviceMembershipCache = $null
        $deviceContext = @{ Kind = 'Device'; Label = 'Device'; Groups = @{}; Complete = $false }
        $contexts.Add($deviceContext)
        $requests = [System.Collections.Generic.List[object]]::new()
        $entraId = [guid]::Empty
        if ([guid]::TryParse([string]$device.azureADDeviceId, [ref]$entraId) -and $entraId -ne [guid]::Empty) {
            $requests.Add(@{ Context = $deviceContext; Url = "/devices(deviceId='$entraId')/memberOf" })
        }
        else { $warnings.Add('No valid Entra device ID; device-group targeting cannot be confirmed.') }
        $users = @{}
        try { foreach ($user in @(Get-GraphCollection -Uri ('https://graph.microsoft.com/v1.0/deviceManagement/managedDevices/{0}/users' -f [uri]::EscapeDataString([string]$device.id)))) { $users[[string]$user.id] = $user } }
        catch { $warnings.Add(('Associated users unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_))) }
        if ($device.userId -and -not $users.ContainsKey([string]$device.userId)) { $users[[string]$device.userId] = @{ id = $device.userId; userPrincipalName = $device.userPrincipalName } }
        foreach ($user in $users.Values) {
            $userContext = @{ Kind = 'User'; Label = $(if ($user.userPrincipalName) { $user.userPrincipalName } else { [string]$user.id }); Groups = @{}; Complete = $false }
            $contexts.Add($userContext)
            $requests.Add(@{ Context = $userContext; Url = ('/users/{0}/memberOf?$select=id' -f [uri]::EscapeDataString([string]$user.id)) })
        }
        foreach ($result in @(Get-IntunerBatchCollections -Collections $requests.ToArray() -ApiVersion 'v1.0')) {
            $context = $result.Request.Context
            if ($result.Errors.Count) {
                $label = if ($context.Kind -eq 'Device') { 'Device group membership unavailable' } else { 'User group membership unavailable for {0}' -f $context.Label }
                $warnings.Add(('{0}: {1}' -f $label, ($result.Errors -join '; ')))
                continue
            }
            foreach ($group in $result.Items) { if ($group.'@odata.type' -eq '#microsoft.graph.group') { $context.Groups[[string]$group.id] = $true } }
            $context.Complete = $true
        }
        if ($warnings.Count -eq 0) {
            [void](Invoke-IntunerCache -Action Set -Cache $membershipCacheStore -Key 'Membership' -Identity $identity -Entry @{ Key = $membershipKey; LoadedAtUtc = $startedAtUtc; Contexts = $contexts.ToArray() })
            $script:irDeviceMembershipCache = $membershipCacheStore.Membership
        }
    }
    $devicePlatform = ([string]$device.operatingSystem).Trim()
    if ($devicePlatform -ieq 'iPadOS') { $devicePlatform = 'iOS' }
    $snapshotKey = if ($category -eq 'Apps') {
        if ($devicePlatform -in @('Windows', 'iOS', 'Android', 'macOS', 'Linux')) { 'Apps:' + $devicePlatform.ToLowerInvariant() } else { 'Apps:unsupported' }
    } else { $category }
    $inventorySnapshot = Invoke-IntunerCache -Action Get -Cache $script:irDeviceAssignmentCategorySnapshots -Key $snapshotKey -Identity $identity -MaxAgeMinutes 5 -TimestampProperty 'CreatedAtUtc'
    if ($null -eq $inventorySnapshot) {
        $snapshotStartedAtUtc = [datetime]::UtcNow
        $snapshotWarnings = [System.Collections.Generic.List[string]]::new()
        $searchCategories = @(Get-IntunerSearchCategories | Where-Object {
            if ($category -eq 'Scripts') { $_.Name -eq 'Scripts & Remediations' }
            else { $_.Name -eq $category }
        })
        $collections = @(foreach ($searchCategory in $searchCategories) {
            foreach ($endpoint in $searchCategory.Endpoints) {
                $assignmentCategory = if ($category -eq 'Scripts' -and $endpoint.Path -eq 'deviceManagement/deviceHealthScripts') { 'Remediations' }
                    elseif ($category -eq 'Scripts') { 'Scripts' }
                    else { $searchCategory.Name }
                @{ Category = $assignmentCategory; Endpoint = $endpoint.Path; Property = $endpoint.Property; Url = ('/{0}?$select=id,{1}' -f $endpoint.Path, $endpoint.Property) }
            }
        })
        $assignmentRequests = [System.Collections.Generic.List[object]]::new()
        foreach ($inventory in @(Get-IntunerBatchCollections -Collections $collections)) {
            if ($inventory.Errors.Count) { $snapshotWarnings.Add(('{0} inventory incomplete: {1}' -f $inventory.Request.Endpoint, ($inventory.Errors -join '; '))); continue }
            foreach ($item in $inventory.Items) {
                if ($inventory.Request.Endpoint -eq 'deviceAppManagement/managedAppPolicies' -and $item.'@odata.type' -eq '#microsoft.graph.targetedManagedAppConfiguration') { continue }
                try {
                    $assignmentUri = Get-IntunerAssignmentCollectionUri -CollectionPath $inventory.Request.Endpoint -Item $item
                    $platforms = if ($inventory.Request.Category -eq 'Apps') { @(Get-IntunerAppPlatforms -App $item) } else { @() }
                    if ($category -eq 'Apps' -and 'Unknown' -notin $platforms -and $devicePlatform -notin $platforms) { continue }
                    $assignmentRequests.Add(@{ Category = $inventory.Request.Category; Name = $item.($inventory.Request.Property); Id = $item.id; Url = $assignmentUri; Platforms = $platforms })
                }
                catch { $snapshotWarnings.Add(('Assignments unavailable for {0}: {1}' -f $item.($inventory.Request.Property), $_.Exception.Message)) }
            }
        }
        $inventorySnapshot = @{
            CreatedAtUtc = $snapshotStartedAtUtc
            Warnings = @($snapshotWarnings.ToArray())
            Sources = @(Get-IntunerBatchCollections -Collections $assignmentRequests.ToArray())
        }
        $incompleteSources = @($inventorySnapshot.Sources | Where-Object { $_.Errors.Count -gt 0 })
        if ($inventorySnapshot.Warnings.Count -eq 0 -and $incompleteSources.Count -eq 0) {
            [void](Invoke-IntunerCache -Action Set -Cache $script:irDeviceAssignmentCategorySnapshots -Key $snapshotKey -Identity $identity -MaxAgeMinutes 5 -TimestampProperty 'CreatedAtUtc' -Entry $inventorySnapshot)
        }
        else { [void](Invoke-IntunerCache -Action Remove -Cache $script:irDeviceAssignmentCategorySnapshots -Key $snapshotKey) }
    }
    else { Register-IntunerCachedData -LoadedAtUtc $inventorySnapshot.CreatedAtUtc }
    foreach ($warning in $inventorySnapshot.Warnings) { $warnings.Add($warning) }
    $rows = [System.Collections.Generic.List[object]]::new()
    if ($category -eq 'Apps' -and $devicePlatform -notin @('Windows', 'iOS', 'Android', 'macOS', 'Linux')) {
        $warnings.Add('Device platform is unavailable or unsupported; app platform matches cannot be determined.')
    }
    $unknownPlatformCount = 0
    $unknownTargetCount = 0
    foreach ($source in $inventorySnapshot.Sources) {
        if ($source.Errors.Count) { $warnings.Add(('{0} assignments incomplete: {1}' -f $source.Request.Name, ($source.Errors -join '; '))); continue }
        $assignmentMatches = @(Resolve-IntunerAssignmentTargets -Assignments $source.Items.ToArray() -Contexts $contexts.ToArray() -RequireKnownTarget:($category -eq 'Apps'))
        if ($category -eq 'Apps') {
            $platforms = @($source.Request.Platforms)
            if ('Unknown' -in $platforms -and $assignmentMatches.Count -gt 0) { $unknownPlatformCount++ }
            if ($devicePlatform -notin @('Windows', 'iOS', 'Android', 'macOS', 'Linux') -or $devicePlatform -notin $platforms) { continue }
            if (@($source.Items | Where-Object { ([string]$_.target.'@odata.type').TrimStart('#').Split('.')[-1] -notin @('allDevicesAssignmentTarget', 'allLicensedUsersAssignmentTarget', 'groupAssignmentTarget', 'exclusionGroupAssignmentTarget') }).Count -gt 0) { $unknownTargetCount++ }
        }
        foreach ($match in $assignmentMatches) {
            $rows.Add([pscustomobject]@{ Category = $source.Request.Category; Name = $source.Request.Name; Context = $match.Context; Intent = $match.Intent; Target = $match.Target; Evaluation = $match.Evaluation; Id = $source.Request.Id })
        }
    }
    if ($unknownPlatformCount -gt 0) { $warnings.Add(('{0} targeted app(s) omitted because their platform could not be determined.' -f $unknownPlatformCount)) }
    if ($unknownTargetCount -gt 0) { $warnings.Add(('{0} platform-matching app(s) have unsupported assignment targets that could not be evaluated.' -f $unknownTargetCount)) }
    [pscustomobject]@{ Rows = @($rows.ToArray() | Sort-Object Category, Name, Context, Intent, Id, Target, Evaluation -Unique); Warnings = @($warnings.ToArray() | Select-Object -Unique) }
}

