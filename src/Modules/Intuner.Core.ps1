#requires -Version 7.6

$script:deviceLookupScopes = @('DeviceManagementManagedDevices.Read.All')
$script:optionalDeviceLookupScopes = @('DeviceManagementRBAC.Read.All')
$script:deviceReportScopes = @('DeviceManagementManagedDevices.Read.All')
$script:policyReportScopes = @('DeviceManagementConfiguration.Read.All')
$script:scriptReportScopes = @('DeviceManagementScripts.Read.All')
$script:appReportScopes = @('DeviceManagementApps.Read.All')
$script:appAuditScopes = @('Group.Read.All')
$script:deviceSyncScopes = @('DeviceManagementManagedDevices.PrivilegedOperations.All')
$script:serviceConfigScopes = @('DeviceManagementServiceConfig.Read.All')
$script:userLookupScopes = @('User.Read.All')
$script:optionalUserDeviceScopes = @('Device.Read.All', 'DeviceManagementManagedDevices.Read.All')
$script:serviceHealthScopes = @('ServiceHealth.Read.All')
$script:assignmentLookupScopes = @('User.Read.All', 'Device.Read.All')
$script:appOnlyAssignmentScopes = @('Directory.Read.All')
$script:auditHistoryScopes = @('DeviceManagementApps.Read.All')
$script:tenantNameScopes = @('Organization.Read.All')
$script:irTenantNameAlternatives = @('Directory.Read.All', 'Organization.ReadWrite.All', 'Directory.ReadWrite.All')
$script:irTenantDisplayName = ''
$script:irTenantHeaderWarning = ''

# Draws the shared title and current-view area used by every screen.
function Show-IntunerHeader {
    <#
    .SYNOPSIS
        Draws the shared title and current-view area used by every screen.
    .DESCRIPTION
        Draws the shared title and current-view area used by every screen.
    .PARAMETER view
        Name of the current screen shown below the application header.
    .EXAMPLE
        Show-IntunerHeader -View 'Main Menu'
    .EXAMPLE
        Get-Help Show-IntunerHeader -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string]$view)

    if ($script:irUiCachedDataView -and $view -ne $script:irUiCachedDataView -and -not $view.StartsWith($script:irUiCachedDataView + ' -> ')) {
        $script:irUiCachedDataView = ''
        $script:irUiCachedDataOldestUtc = $null
    }
    $script:irUiActive = $true
    $script:irUiView = $view
    $script:irUiLines = [System.Collections.Generic.List[object]]::new()
    $script:irUiCurrentLine = [System.Collections.Generic.List[object]]::new()
    $script:irUiPromptSegments = [System.Collections.Generic.List[object]]::new()
    $script:irUiActions = [System.Collections.Generic.List[object]]::new()
    $script:irUiMenuOptions = [System.Collections.Generic.List[object]]::new()
    $script:irUiSelectedTab = ''
    $script:irUiNotice = ''
    $script:irUiLineItemIds = [System.Collections.Generic.List[string]]::new()
    $script:irUiCurrentItemId = ''
    $script:irUiTableRecordPrefix = ''
    $script:irUiItemCounter = 0
    $script:irUiPageIndex = 0
    $script:irUiPageCount = 1
    $script:irUiPageAnchor = ''
    $script:irUiPageItemNumbers = @()
    $script:irUiPageItemIds = @()
    $script:irUiPageStartLine = 0
    $script:irUiLastContentHeight = 0
    $script:irUiWrappedAnchors = @()
    $script:irUiLastContentWidth = 0
    $script:irUiInputBuffer = ''
    $script:irUiActivity = ''
}

function Write-IntunerBold {
    <#
    .SYNOPSIS
        Uses ANSI bold text while retaining the requested console foreground color.
    .DESCRIPTION
        Uses ANSI bold text while retaining the requested console foreground color.
    .PARAMETER text
        Text to display using the requested console style.
    .PARAMETER foregroundColor
        Console foreground color for the displayed text.
    .PARAMETER noNewline
        Keep the cursor on the same line after writing the text.
    .EXAMPLE
        Write-IntunerBold -Text 'ENTER' -ForegroundColor Magenta
    .EXAMPLE
        Get-Help Write-IntunerBold -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param(
        [Parameter(Mandatory)][string]$text,
        [ConsoleColor]$foregroundColor = [ConsoleColor]::White,
        [switch]$noNewline
    )

    $escape = [char]27
    Write-Host ("{0}[1m{1}{0}[0m" -f $escape, $text) -ForegroundColor $foregroundColor -NoNewline:$noNewline
}

function Write-IntunerPrompt {
    <#
    .SYNOPSIS
        Highlights individual navigation keys without making surrounding prose bold.
    .DESCRIPTION
        Highlights individual navigation keys without making surrounding prose bold.
    .PARAMETER prompt
        Dialog text; navigation keys are rendered bold and magenta.
    .EXAMPLE
        Write-IntunerPrompt -Prompt 'Press ENTER or ESC: '
    .EXAMPLE
        Get-Help Write-IntunerPrompt -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string]$prompt)

    $script:irUiPromptSegments = [System.Collections.Generic.List[object]]::new()
    if ($script:irUiActive) {
        $script:irUiCapturingPrompt = $true
        $actionMatches = if ($prompt -match '^Press ') { [regex]::Matches($prompt, '(?i)\b(?<key>ENTER|ESC|PAGE UP|PAGE DOWN|[A-Z0-9])\s+(?:to|for)\s+(?<description>[^,;:.]+)') } else { @() }
        foreach ($match in $actionMatches) {
            $key = $match.Groups['key'].Value.ToUpperInvariant()
            if ($key -in @('ENTER', 'ESC', 'PAGE UP', 'PAGE DOWN')) { continue }
            $description = $match.Groups['description'].Value.Trim()
            if (-not @($script:irUiActions | Where-Object { $_.Key -eq $key }).Count) { $script:irUiActions.Add([pscustomobject]@{ Key = $key; Text = $description }) }
        }
        if ($prompt -match '^Press ') {
            $numberedActions = @(Get-IntunerNumberedActions -Actions $script:irUiActions.ToArray())
            $prompt = [regex]::Replace($prompt, '(?i)\b(?<key>[A-Z0-9])(?=\s+(?:to|for)\s+)', {
                param($match)
                $action = @($numberedActions | Where-Object { $_.OriginalKey -eq $match.Groups['key'].Value } | Select-Object -First 1)
                if ($action.Count) { return $action[0].Key }
                return $match.Value
            })
        }
    }
    try {
    Write-Host
    $offset = 0
    foreach ($match in [regex]::Matches($prompt, '\b(?:PAGE UP|PAGE DOWN|PGUP|PGDN|ENTER|ESC|R|[YyNn]|E|S|A|B|C|D|F|G|M|ALL|L|[0-9])\b')) {
        Write-Host $prompt.Substring($offset, $match.Index - $offset) -ForegroundColor White -NoNewline
        Write-IntunerBold -Text $match.Value -ForegroundColor Magenta -NoNewline
        $offset = $match.Index + $match.Length
    }
    Write-Host $prompt.Substring($offset) -ForegroundColor White -NoNewline
    }
    finally { $script:irUiCapturingPrompt = $false }
}

function Write-IntunerMenuOption {
    <#
    .SYNOPSIS
        Displays menu keys consistently with the dialog navigation keys.
    .DESCRIPTION
        Displays menu keys consistently with the dialog navigation keys and retains structured options for native report, audit and hygiene menus.
    .PARAMETER key
        Keyboard key shown next to a menu option.
    .PARAMETER text
        Text to display using the requested console style.
    .PARAMETER alert
        Optional red alert appended to the menu option.
    .EXAMPLE
        Write-IntunerMenuOption -Key '1' -Text 'Reports'
    .EXAMPLE
        Get-Help Write-IntunerMenuOption -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string]$key, [Parameter(Mandatory)][string]$text, [string]$alert)

    if ($script:irTerminalGuiActive -and $script:irUiView -eq 'Main Menu') {
        $script:irUiMenuOptions.Add([pscustomobject]@{ Key = $key; Text = $text; Alert = $alert; Spacer = $false })
        return
    }
    if ($script:irTerminalGuiActive -and
        ($script:irUiView -like 'Reports -> *' -or $script:irUiView -in @('Search', 'Global Search', 'Audit Log', 'Intune News'))) {
        $script:irUiMenuOptions.Add([pscustomobject]@{ Key = $key; Text = $text; Alert = $alert; LineIndex = $script:irUiLines.Count })
    }

    Write-IntunerBold -Text ('[{0}]' -f $key) -ForegroundColor Magenta -NoNewline
    Write-Host (' {0}' -f $text) -ForegroundColor White -NoNewline:([bool]$alert)
    if ($alert) { Write-Host (' {0}' -f $alert) -ForegroundColor Red }
}

function Write-IntunerMenuSpacer {
    <#
    .SYNOPSIS
        Adds a blank visual row between Main Menu groups.
    .DESCRIPTION
        Preserves menu spacing in both the native table and the standard console renderer.
    .EXAMPLE
        Write-IntunerMenuSpacer
    .EXAMPLE
        Get-Help Write-IntunerMenuSpacer -Full
    .NOTES
        Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    if ($script:irTerminalGuiActive -and $script:irUiView -eq 'Main Menu') {
        $script:irUiMenuOptions.Add([pscustomobject]@{ Key = ''; Text = ''; Alert = ''; Spacer = $true })
        return
    }
    Write-Host
}

function Show-IntunerUnexpectedError {
    <#
    .SYNOPSIS
        Reports an unexpected action failure without recording tenant data.
    .DESCRIPTION
        Logs only a fixed operation label and standard error classification, then waits before returning to the menu.
    .PARAMETER errorRecord
        Error record used only to identify its standard category.
    .PARAMETER operation
        Application-owned action boundary where the error occurred.
    .EXAMPLE
        Show-IntunerUnexpectedError -ErrorRecord $Error[0] -Operation Report
    .EXAMPLE
        Get-Help Show-IntunerUnexpectedError -Full
    .NOTES
        No exception messages, stack traces, identifiers, or Graph requests are logged.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_try_catch_finally
    #>
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'This interactive view renders an error directly.')]
    param([Parameter(Mandatory)][System.Management.Automation.ErrorRecord]$errorRecord, [Parameter(Mandatory)][ValidateSet('MainMenu', 'Report')][string]$operation)

    Show-IntunerHeader -View 'Unexpected error'
    Write-Host 'The action failed unexpectedly. Return to the menu and try again.' -ForegroundColor Red
    try {
        if ([string]::IsNullOrWhiteSpace($script:irThemePreferencePath)) { throw 'Settings directory unavailable.' }
        $directory = Split-Path -Parent $script:irThemePreferencePath
        [void][System.IO.Directory]::CreateDirectory($directory)
        $category = [System.Management.Automation.ErrorCategory]$errorRecord.CategoryInfo.Category
        $kind = switch ($errorRecord.Exception) {
            { $_ -is [System.UnauthorizedAccessException] } { 'Access'; break }
            { $_ -is [System.IO.IOException] } { 'IO'; break }
            { $_ -is [System.TimeoutException] } { 'Timeout'; break }
            { $_ -is [System.Net.Http.HttpRequestException] } { 'Network'; break }
            default { 'Other' }
        }
        $line = '{0} operation={1} category={2} kind={3}' -f [DateTimeOffset]::UtcNow.ToString('o'), $operation, $category, $kind
        [System.IO.File]::AppendAllText((Join-Path $directory 'errors.log'), $line + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
        Write-Host 'A privacy-safe diagnostic was saved as errors.log in the INTUNER settings folder.' -ForegroundColor Yellow
    }
    catch { Write-Host 'The diagnostic could not be saved locally.' -ForegroundColor Yellow }
    [void](Read-IntunerInput -Prompt 'Press ENTER to return: ' -SingleKey)
}

function Invoke-IntunerReport {
    <#
    .SYNOPSIS
        Runs one report repeatedly, preserving its selections only during that report visit.
    .DESCRIPTION
        Runs one report repeatedly, preserving its selections only during that report visit.
    .PARAMETER action
        Script block to execute for the report or Graph fetch operation.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-DeviceComplianceReport }
    .EXAMPLE
        Get-Help Invoke-IntunerReport -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][scriptblock]$action)

    $previousSelections = $script:reportSelections
    $previousReload = $script:reloadReport
    $previousReportTables = $script:irReportTables
    $previousReportCountRows = $script:irReportCountRows
    $previousDeviceRefresh = $script:irReportForceDeviceRefresh
    $script:reportSelections = @{}
    $script:irReportTables = [System.Collections.Generic.List[object]]::new()
    $script:irReportCountRows = [System.Collections.Generic.List[object]]::new()
    $script:irReportForceDeviceRefresh = $false
    $script:reloadReport = $false
    try {
        do {
            if ($script:reloadReport) { $script:irReportForceDeviceRefresh = $true }
            $script:reloadReport = $false
            $script:irReportTables.Clear()
            $script:irReportCountRows.Clear()
            & $action
        } while ($script:reloadReport)
    }
    catch [Intuner.NavigationException] { throw }
    catch [System.OperationCanceledException] { $script:reloadReport = $false }
    catch {
        if ($_.Exception.GetBaseException().Data.Contains('IntunerTerminalGuiFailure')) { throw }
        Show-IntunerUnexpectedError -ErrorRecord $_ -Operation Report
    }
    finally {
        $script:reportSelections = $previousSelections
        $script:reloadReport = $previousReload
        $script:irReportTables = $previousReportTables
        $script:irReportCountRows = $previousReportCountRows
        $script:irReportForceDeviceRefresh = $previousDeviceRefresh
    }
}

function Wait-IntunerReport {
    <#
    .SYNOPSIS
        Waits after report output or a fetch error and offers an iterative reload.
    .DESCRIPTION
        Waits after report output or a fetch error. Numbered actions offer reload, export, and optionally a new search with cleared inputs. N remains a supported shortcut for a new search.
    .PARAMETER returnMenu
        Name of the menu reached with ENTER or ESC.
    .PARAMETER allowNextSearch
        Offer an action to start a new search with fresh category and term inputs.
    .PARAMETER unlinkedRows
        When supplied, offers a separate list of already-fetched unlinked remediation records.
    .PARAMETER navigationChoice
        Optional reference receiving the final navigation key.
    .PARAMETER additionalActionKey
        Optional single key that returns to the caller for a report-specific action.
    .PARAMETER additionalActionText
        Description of the report-specific action for the navigation prompt.
    .NOTES
        PowerShell 7.6 or newer. Offers a numbered action to export structured report tables and count summaries as CSV.
    .EXAMPLE
        Wait-IntunerReport -ReturnMenu 'Device Reports'

        Offers the standard Device Reports navigation and CSV export.
    .EXAMPLE
        Get-Help Wait-IntunerReport -Full

        Displays help for this internal navigation helper.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string]$returnMenu, [switch]$allowNextSearch, [AllowEmptyCollection()][object[]]$unlinkedRows, [ref]$navigationChoice, [string]$additionalActionKey, [string]$additionalActionText)

    while ($true) {
        $prompt = if ($allowNextSearch) { 'Press S for a new search, R to reload, or ENTER to return to {0}: ' -f $returnMenu }
        else { 'Press R to reload, or ENTER to return to {0}: ' -f $returnMenu }
        if ($PSBoundParameters.ContainsKey('unlinkedRows')) { $prompt = 'Press L to list unlinked, R to reload, or ENTER to return to {0}: ' -f $returnMenu }
        if ($additionalActionKey) { $prompt = $prompt -replace '^Press ', ('Press {0} to {1}, ' -f $additionalActionKey, $additionalActionText) }
        $irHasExportData = ($null -ne $script:irReportTables -and $script:irReportTables.Count -gt 0) -or ($null -ne $script:irReportCountRows -and $script:irReportCountRows.Count -gt 0)
        if ($irHasExportData) { $prompt = $prompt -replace ': $', ', C to export CSV: ' }
        $choice = Read-IntunerInput -Prompt $prompt -SingleKey
        if ($additionalActionKey -and $choice -eq $additionalActionKey) {
            if ($null -ne $navigationChoice) { $navigationChoice.Value = $choice }
            return
        }
        if ($PSBoundParameters.ContainsKey('unlinkedRows') -and $choice -eq 'L') {
            Show-IntunerReportList -View ('{0} -> Unlinked remediations' -f $script:irUiView) -Rows @($unlinkedRows) -Property @('Name', 'Id')
            continue
        }
        if ($irHasExportData -and $choice -eq 'C') {
            $irExportTables = @($script:irReportTables.ToArray())
            if ($script:irReportCountRows.Count -gt 0) {
                $irExportTables += [pscustomobject]@{
                    Rows = @($script:irReportCountRows.ToArray())
                    Property = @('Label', 'Count', 'Total', 'Percent')
                }
            }
            Invoke-IntunerReportCsvExport -Tables $irExportTables -View $script:irUiView
            continue
        }
        if ($allowNextSearch -and $choice -in @('S', 'N')) {
            if ($null -ne $script:reportSelections) { $script:reportSelections.Clear() }
            if ($null -ne $navigationChoice) { $navigationChoice.Value = $choice }
            $script:reloadReport = $true
            return
        }
        if ($choice -eq 'R') { if ($null -ne $navigationChoice) { $navigationChoice.Value = $choice }; $script:reloadReport = $true; return }
        if ($choice -in @('', 'ESC')) { if ($null -ne $navigationChoice) { $navigationChoice.Value = $choice }; return }
    }
}

function Read-IntunerInput {
    <#
    .SYNOPSIS
        Reads editable text or a single menu key, caching report parameters for reload.
    .DESCRIPTION
        Reads editable text or a single menu key, caching report parameters for reload. Terminal.Gui owns interactive rendering and input; menu-bar navigation unwinds the active workflow.
    .PARAMETER prompt
        Dialog text; navigation keys are rendered bold and magenta.
    .PARAMETER singleKey
        Accept a menu or reload key immediately, without requiring ENTER.
    .PARAMETER idleTimeoutSeconds
        Return IDLE after this many seconds without input; zero disables the timeout.
    .PARAMETER liveFilter
        Filter the first displayed native table as the user edits the input.
    .PARAMETER initialInputText
        Text prefilled in the editable input field.
    .PARAMETER confirmationTitle
        Show a modal confirmation over the current native view with this title.
    .PARAMETER confirmationMessage
        Optional explanatory text inside the confirmation.
    .PARAMETER cacheKey
        Stable identifier for a report parameter to reuse on reload.
    .PARAMETER viewId
        Stable identifier for a menu receiving a pending navigation selection.
    .EXAMPLE
        Read-IntunerInput -Prompt 'Select an option: ' -SingleKey
    .EXAMPLE
        Get-Help Read-IntunerInput -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string]$prompt, [switch]$singleKey, [int]$idleTimeoutSeconds = 0, [switch]$liveFilter, [string]$initialInputText = '', [string]$confirmationTitle = '', [string]$confirmationMessage = '', [string]$cacheKey = '', [string]$viewId = '')

    if ($singleKey -and $viewId -and $null -ne $script:irMenuSelections -and $script:irMenuSelections.ContainsKey($viewId)) {
        $selection = $script:irMenuSelections[$viewId]
        [void]$script:irMenuSelections.Remove($viewId)
        return $selection
    }
    $cacheSelection = $cacheKey -and $null -ne $script:reportSelections
    if ($cacheSelection -and $script:reportSelections.ContainsKey($cacheKey)) { return $script:reportSelections[$cacheKey] }
    if ($script:irTerminalGuiActive) {
        Write-IntunerPrompt -Prompt $prompt
        $screen = Get-IntunerTerminalGuiScreen -Prompt $prompt -SingleKey:$singleKey -IdleTimeoutSeconds $idleTimeoutSeconds -LiveFilter:$liveFilter -InitialInputText $initialInputText
        $selection = if ($confirmationTitle) { $script:irTerminalGuiSession.ReadConfirmation($screen, $confirmationTitle, $confirmationMessage) }
        else { $script:irTerminalGuiSession.Read($screen) }
        if ($selection.StartsWith(([string][char]1 + 'NAV:'))) {
            throw [Intuner.NavigationException]::new($selection.Substring(5))
        }
        if ($cacheSelection -and -not $singleKey -and $selection -notin @('', 'ESC')) { $script:reportSelections[$cacheKey] = $selection }
        return $selection
    }
    if ($script:irUiView -like 'Reports -> *' -and $prompt -match '^Press ENTER to return') { $prompt = ' ' }
    Write-IntunerPrompt -Prompt $prompt
    $numberedActions = if ($singleKey -and $script:irUiActive) { @(Get-IntunerNumberedActions -Actions $script:irUiActions.ToArray()) } else { @() }
    $script:irUiInputBuffer = ''
    $inputText = [System.Text.StringBuilder]::new($initialInputText)
    Write-IntunerScreen -Prompt $prompt -InputText $inputText.ToString()
    $lastWidth = [int]$Host.UI.RawUI.WindowSize.Width
    $lastHeight = [int]$Host.UI.RawUI.WindowSize.Height
    $idleSince = [datetime]::UtcNow
    while ($true) {
        $layout = Get-IntunerLayout -Width $Host.UI.RawUI.WindowSize.Width -Height $Host.UI.RawUI.WindowSize.Height
        if ($layout.TooSmall) {
            Write-IntunerScreen -Prompt $prompt -InputText $inputText.ToString()
            [System.Threading.Thread]::Sleep(100)
            continue
        }
        if ([Console]::IsInputRedirected) { throw 'Interactive keyboard input is unavailable. Run Intuner in an interactive terminal.' }
        try { $keyAvailable = [Console]::KeyAvailable }
        catch { throw [System.InvalidOperationException]::new('Cannot read keyboard input from this terminal.', $_.Exception) }
        if (-not $keyAvailable) {
            if ($idleTimeoutSeconds -gt 0 -and ([datetime]::UtcNow - $idleSince).TotalSeconds -ge $idleTimeoutSeconds) { return 'IDLE' }
            $width = [int]$Host.UI.RawUI.WindowSize.Width
            $height = [int]$Host.UI.RawUI.WindowSize.Height
            if ($width -ne $lastWidth -or $height -ne $lastHeight) {
                $lastWidth = $width
                $lastHeight = $height
                Write-IntunerScreen -Prompt $prompt -InputText $inputText.ToString()
            }
            [System.Threading.Thread]::Sleep(75)
            continue
        }
        try { $key = [Console]::ReadKey($true) }
        catch { throw [System.InvalidOperationException]::new('Cannot read keyboard input from this terminal.', $_.Exception) }
        $idleSince = [datetime]::UtcNow
        if ($singleKey -and $key.Key.ToString() -match '^F([1-9]|1[0-2])$') {
            $script:irUiPromptSegments.Clear()
            return $key.Key.ToString().ToUpperInvariant()
        }
        switch ($key.Key) {
            'PageUp' {
                if ($script:irUiPageCount -gt 1) {
                    $script:irUiPageIndex = [math]::Max(0, $script:irUiPageIndex - 1)
                    Write-IntunerScreen -Prompt $prompt -InputText $inputText.ToString()
                }
            }
            'PageDown' {
                if ($script:irUiPageCount -gt 1) {
                    $script:irUiPageIndex = [math]::Min($script:irUiPageCount - 1, $script:irUiPageIndex + 1)
                    Write-IntunerScreen -Prompt $prompt -InputText $inputText.ToString()
                }
            }
            'Escape' {
                $script:irUiPromptSegments.Clear()
                return 'ESC'
            }
            'Enter' {
                $script:irUiPromptSegments.Clear()
                if ($cacheSelection -and $inputText.Length -gt 0) { $script:reportSelections[$cacheKey] = $inputText.ToString() }
                return $inputText.ToString()
            }
            'Backspace' {
                if ($inputText.Length -gt 0) {
                    $inputText.Length--
                    Write-IntunerScreen -Prompt $prompt -InputText $inputText.ToString()
                }
            }
            default {
                if (-not [char]::IsControl($key.KeyChar)) {
                    if ($singleKey) {
                        $pressed = Resolve-IntunerActionKey -Key $key.KeyChar.ToString().ToUpperInvariant() -Actions $numberedActions
                        if ($null -eq $pressed) { continue }
                        $script:irUiPromptSegments.Clear()
                        return $pressed
                    }
                    [void]$inputText.Append($key.KeyChar)
                    Write-IntunerScreen -Prompt $prompt -InputText $inputText.ToString()
                }
            }
        }
    }
}

function Read-IntunerMenuSelection {
    <#
    .SYNOPSIS
        Reads an immediate menu shortcut or an explicit multi-selection.
    .DESCRIPTION
        Maps 1-9 and A-G to numbered entries, 0 to ALL, and M to editable comma-separated input. Preserves search selections for report reload.
    .PARAMETER prompt
        Menu prompt describing shortcuts and return options.
    .PARAMETER choiceCount
        Number of numbered menu entries, up to sixteen.
    .PARAMETER cacheKey
        Stable identifier for the selection during a report visit.
    .EXAMPLE
        Read-IntunerMenuSelection -Prompt 'Select search categories: ' -ChoiceCount 12
    .EXAMPLE
        Get-Help Read-IntunerMenuSelection -Full
    .NOTES
        Multi-character selections require ENTER only after M is pressed.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_switch
    #>
    param([Parameter(Mandatory)][string]$prompt, [ValidateRange(1, 16)][int]$choiceCount, [string]$cacheKey = '')
    $irSelection = Read-IntunerInput -Prompt $prompt -SingleKey -CacheKey $cacheKey
    if ($irSelection -eq 'M') {
        $irSelection = Read-IntunerInput -Prompt 'Enter selection numbers separated by commas, or ALL (ENTER to confirm): '
    }
    elseif ($irSelection -eq '0') { $irSelection = 'ALL' }
    elseif ($irSelection -in @('D', 'U')) { }
    elseif ($irSelection -match '^[A-G]$') {
        $irNumber = [int][char]$irSelection.ToUpperInvariant() - [int][char]'A' + 10
        $irSelection = if ($irNumber -le $choiceCount) { [string]$irNumber } else { '?' }
    }
    if ($cacheKey -and $null -ne $script:reportSelections) {
        if ($irSelection -in @('', 'ESC')) { $script:reportSelections.Remove($cacheKey) }
        else { $script:reportSelections[$cacheKey] = $irSelection }
    }
    return $irSelection
}

function Add-IntunerPageProgress {
    <#
    .SYNOPSIS
        Updates the current operation's processed-page count.
    .DESCRIPTION
        Reports completed pages and records without estimating an unknown total.
    .PARAMETER recordCount
        Number of records in the completed page.
    .PARAMETER pageCount
        Number of completed pages represented by the record count.
    .EXAMPLE
        Add-IntunerPageProgress -RecordCount 25
    .EXAMPLE
        Get-Help Add-IntunerPageProgress -Full
    .NOTES
        No progress is collected when the preference is disabled.
    .LINK
        https://learn.microsoft.com/graph/paging
    #>
    param([int]$recordCount, [int]$pageCount = 1)
    if (-not $script:irShowDataStatus -or $null -eq $script:irDataProgress) { return }
    $script:irDataProgress.Pages += $pageCount
    $script:irDataProgress.Records += $recordCount
    $script:irTerminalGuiSession.UpdateProgress($script:irDataProgress.Pages, $script:irDataProgress.Records)
}

function Register-IntunerCachedData {
    <#
    .SYNOPSIS
        Records the oldest cache timestamp used by the current view.
    .DESCRIPTION
        Makes cached-data age visible only when the user has enabled data status.
    .PARAMETER loadedAtUtc
        UTC time when the complete cached snapshot started loading.
    .EXAMPLE
        Register-IntunerCachedData -LoadedAtUtc ([datetime]::UtcNow)
    .EXAMPLE
        Get-Help Register-IntunerCachedData -Full
    .NOTES
        Multiple snapshots are represented by their oldest timestamp.
    .LINK
        https://learn.microsoft.com/graph/paging
    #>
    param([datetime]$loadedAtUtc)
    if (-not $script:irShowDataStatus) { return }
    if (-not $script:irUiCachedDataView -or ($script:irUiView -ne $script:irUiCachedDataView -and -not $script:irUiView.StartsWith($script:irUiCachedDataView + ' -> '))) {
        $script:irUiCachedDataView = $script:irUiView
        $script:irUiCachedDataOldestUtc = $null
    }
    if ($null -eq $script:irUiCachedDataOldestUtc -or $loadedAtUtc -lt $script:irUiCachedDataOldestUtc) { $script:irUiCachedDataOldestUtc = $loadedAtUtc }
}

function Invoke-IntunerCache {
    <#
    .SYNOPSIS
        Reads, writes, or removes an identity-bound cache entry.
    .DESCRIPTION
        Applies a common account-identity and age check to cached Graph data, removing stale entries before returning a miss.
    .PARAMETER action
        Cache operation: Get, Set, or Remove.
    .PARAMETER cache
        Hashtable storing cache entries by key.
    .PARAMETER key
        Cache entry key.
    .PARAMETER identity
        Active Graph account identity that owns the entry; defaults to the current session identity.
    .PARAMETER maxAgeMinutes
        Maximum age allowed for a cached entry.
    .PARAMETER entry
        Hashtable to store when Action is Set.
    .PARAMETER timestampProperty
        Entry property containing its UTC creation time.
    .EXAMPLE
        $entry = Invoke-IntunerCache -Action Get -Cache $cache -Key 'devices'
    .EXAMPLE
        Invoke-IntunerCache -Action Set -Cache $cache -Key 'devices' -Entry @{ Items = $devices; LoadedAtUtc = [datetime]::UtcNow }
    .NOTES
        Graph results are cached only when the active account identity is known and unchanged.
    .LINK
        https://learn.microsoft.com/graph/best-practices-concept
    #>
    param(
        [Parameter(Mandatory)][ValidateSet('Get', 'Set', 'Remove')][string]$action,
        [Parameter(Mandatory)][hashtable]$cache,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$key,
        [string]$identity = [string]$script:irGraphCacheIdentity,
        [ValidateRange(0.01, 1440)][double]$maxAgeMinutes = 2,
        [AllowNull()][object]$entry,
        [ValidateNotNullOrEmpty()][string]$timestampProperty = 'LoadedAtUtc'
    )

    if ($action -eq 'Remove') {
        $cache.Remove($key)
        return
    }
    if ($action -eq 'Set') {
        if ([string]::IsNullOrWhiteSpace($identity) -or $identity -cne [string]$script:irGraphCacheIdentity) { return $false }
        if ($entry -isnot [System.Collections.IDictionary]) { throw 'Cache entries must be dictionaries.' }
        if (-not $entry.Contains($timestampProperty)) { $entry[$timestampProperty] = [datetime]::UtcNow }
        $loadedAtUtc = [datetime]::MinValue
        if (-not [datetime]::TryParse([string]$entry[$timestampProperty], [ref]$loadedAtUtc)) { return $false }
        $age = [datetime]::UtcNow - $loadedAtUtc
        if ($age.TotalMinutes -lt 0 -or $age.TotalMinutes -ge $maxAgeMinutes) { return $false }
        $entry['Identity'] = $identity
        $cache[$key] = $entry
        return $true
    }

    if (-not $cache.ContainsKey($key)) { return }
    $cached = $cache[$key]
    if ([string]::IsNullOrWhiteSpace($identity) -or $identity -cne [string]$script:irGraphCacheIdentity -or $null -eq $cached) {
        $cache.Remove($key)
        return
    }
    $cachedIdentity = if ($cached -is [System.Collections.IDictionary]) {
        if ($cached.Contains('Identity')) { [string]$cached['Identity'] } else { '' }
    }
    else {
        $identityProperty = $cached.PSObject.Properties['Identity']
        if ($null -ne $identityProperty) { [string]$identityProperty.Value } else { '' }
    }
    $loadedAt = if ($cached -is [System.Collections.IDictionary]) {
        if ($cached.Contains($timestampProperty)) { $cached[$timestampProperty] } else { $null }
    }
    else {
        $timestamp = $cached.PSObject.Properties[$timestampProperty]
        if ($null -ne $timestamp) { $timestamp.Value } else { $null }
    }
    $loadedAtUtc = [datetime]::MinValue
    if ($cachedIdentity -cne $identity -or $null -eq $loadedAt -or -not [datetime]::TryParse([string]$loadedAt, [ref]$loadedAtUtc)) {
        $cache.Remove($key)
        return
    }
    $age = [datetime]::UtcNow - $loadedAtUtc
    if ($age.TotalMinutes -lt 0 -or $age.TotalMinutes -ge $maxAgeMinutes) {
        $cache.Remove($key)
        return
    }
    return $cached
}

function Invoke-WithSpinner {
    <#
    .SYNOPSIS
        Runs a synchronous action while a .NET timer thread animates the activity indicator.
    .DESCRIPTION
        Runs a synchronous action while Terminal.Gui animates the activity indicator. Paginated Graph reads can be cancelled with Escape.
    .PARAMETER action
        Script block to execute for the report or Graph fetch operation.
    .EXAMPLE
        Invoke-WithSpinner -Action { Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices' }
    .EXAMPLE
        Get-Help Invoke-WithSpinner -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][scriptblock]$action)

    if ($script:irTerminalGuiActive) {
        $script:irDataProgress = if ($script:irShowDataStatus) { @{ Pages = 0; Records = 0 } } else { $null }
        $script:irUiCachedDataView = $script:irUiView
        $script:irUiCachedDataOldestUtc = $null
        $script:irTerminalGuiSession.Busy((Get-IntunerTerminalGuiScreen))
        $loadTimer = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $result = & $action
            if ($script:irTerminalGuiSession.CancellationRequested) { throw [System.OperationCanceledException]::new('Operation cancelled; partial results were discarded.') }
            return $result
        }
        catch {
            if ($script:irTerminalGuiSession.CancellationRequested) { throw [System.OperationCanceledException]::new('Operation cancelled; partial results were discarded.') }
            throw
        }
        finally {
            $loadTimer.Stop()
            $script:irUiLastLoadDurationSeconds = $loadTimer.Elapsed.TotalSeconds
            $script:irUiLastLoadView = $script:irUiView
            $script:irDataProgress = $null
            $script:irTerminalGuiSession.EndBusy()
        }
    }
    if ($null -eq ('IntunerSpinnerLoadingMagentaV2' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Threading;

public sealed class IntunerSpinnerLoadingMagentaV2 : IDisposable
{
	private readonly string message = "... fetching data ... ";
    private readonly string[] frames = new[] { "|", "/", "-", "\\" };
    private readonly Timer timer;
	private readonly int column;
	private readonly int row;
    private int frameIndex;
    private int disposed;
	private static readonly object consoleLock = new object();

	public IntunerSpinnerLoadingMagentaV2(int intervalMilliseconds, int contentColumn, int contentRow)
    {
		column = contentColumn;
		row = contentRow;
		WriteFrame(null);
        timer = new Timer(WriteFrame, null, intervalMilliseconds, intervalMilliseconds);
    }

    private void WriteFrame(object state)
    {
        if (Volatile.Read(ref disposed) != 0) return;
        int index = Interlocked.Increment(ref frameIndex) % frames.Length;
		lock (consoleLock)
		{
			try
			{
				int oldLeft = Console.CursorLeft;
				int oldTop = Console.CursorTop;
				ConsoleColor oldColor = Console.ForegroundColor;
				int x = Console.WindowLeft + column;
				int y = Console.WindowTop + row;
				if (x < Console.WindowLeft || x >= Console.WindowLeft + Console.WindowWidth || y < Console.WindowTop || y >= Console.WindowTop + Console.WindowHeight) return;
				Console.SetCursorPosition(x, y);
				Console.ForegroundColor = ConsoleColor.Magenta;
				string output = message + frames[index];
				Console.Write(output.PadRight(Math.Min(output.Length + 4, Console.WindowLeft + Console.WindowWidth - x)));
				Console.ForegroundColor = oldColor;
				if (oldLeft >= Console.WindowLeft && oldLeft < Console.WindowLeft + Console.WindowWidth && oldTop >= Console.WindowTop && oldTop < Console.WindowTop + Console.WindowHeight) Console.SetCursorPosition(oldLeft, oldTop);
			}
			catch {
				// Spinner output is best-effort; a closed or resized console must not terminate data loading.
			}
		}
    }

    public void Dispose()
    {
        Interlocked.Exchange(ref disposed, 1);
        timer.Dispose();
		lock (consoleLock)
		{
			try
			{
				ConsoleColor oldColor = Console.ForegroundColor;
				Console.SetCursorPosition(Console.WindowLeft + column, Console.WindowTop + row);
				Console.Write(new string(' ', Math.Min(message.Length + 4, Console.WindowWidth - column)));
				Console.ForegroundColor = oldColor;
			}
			catch {
				// Clearing the spinner is best-effort after the action has already completed.
			}
		}
    }
}
'@
    }

    if ($script:irUiActive) { Write-IntunerScreen }
    $spinner = [IntunerSpinnerLoadingMagentaV2]::new(250, 2, ($Host.UI.RawUI.WindowSize.Height - 4))
    $loadTimer = [System.Diagnostics.Stopwatch]::StartNew()
    $loadView = $script:irUiView

    try {
        return (& $action)
    }
    finally {
        $loadTimer.Stop()
        $script:irUiLastLoadDurationSeconds = $loadTimer.Elapsed.TotalSeconds
        $script:irUiLastLoadView = $loadView
        $spinner.Dispose()
        if ($script:irUiActive) { Write-IntunerScreen }
    }
}







function Write-IntunerReportWarnings {
    <#
    .SYNOPSIS
        Displays a concise, deduplicated set of report-source errors.
    .DESCRIPTION
        Groups repeated application, assignment and group-membership failures, shows up to two distinct errors, and reports when additional errors were omitted.
    .PARAMETER warnings
        Source errors collected while building a report.
    .PARAMETER maxGroups
        Maximum distinct warning groups to display.
    .EXAMPLE
        Write-IntunerReportWarnings -Warnings $report.Warnings
    .EXAMPLE
        Get-Help Write-IntunerReportWarnings -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([string[]]$warnings = @(), [ValidateRange(1, 100)][int]$maxGroups = 2)

    $groups = [System.Collections.Generic.List[object]]::new()
    $groupByKey = @{}
    foreach ($warning in $warnings) {
        if ([string]::IsNullOrWhiteSpace($warning)) { continue }
        $appMatch = [regex]::Match($warning, '^(?<app>.+?): installation results unavailable - (?<detail>.+)$')
        $key = if ($appMatch.Success) { 'app|' + $appMatch.Groups['detail'].Value } else { 'warning|' + $warning }
        $irSourceMatch = [regex]::Match($warning, '^(?:(?<operation>Group membership|Assignments) unavailable for .+?|.+? (?<operation>assignments) unavailable): (?<detail>.+)$')
        if ($irSourceMatch.Success) {
            $irDetail = $irSourceMatch.Groups['detail'].Value -replace '(?i)\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b', '<object ID>'
            $key = $irSourceMatch.Groups['operation'].Value + '|' + $irDetail
        }
        if (-not $groupByKey.ContainsKey($key)) {
            $group = [pscustomobject]@{
                IsApplication = $appMatch.Success
                Detail = if ($appMatch.Success) { $appMatch.Groups['detail'].Value } else { '' }
                Warning = $warning
                Count = 0
                Applications = [System.Collections.Generic.List[string]]::new()
            }
            $groupByKey[$key] = $group
            $groups.Add($group)
        }
        $group = $groupByKey[$key]
        $group.Count++
        if ($appMatch.Success -and $appMatch.Groups['app'].Value -notin $group.Applications) {
            $group.Applications.Add($appMatch.Groups['app'].Value)
        }
    }

    $shown = 0
    foreach ($group in $groups) {
        if ($shown -ge $maxGroups) { break }
        if ($group.IsApplication) {
            $applicationLabel = if ($group.Count -eq 1) { 'app' } else { 'apps' }
            $examples = @($group.Applications | Select-Object -First 2) -join ', '
            Write-Host ('Installation results unavailable for {0} {1} (first: {2}): {3}' -f $group.Count, $applicationLabel, $examples, $group.Detail) -ForegroundColor Yellow
        }
        elseif ($group.Count -gt 1) {
            Write-Host ('{0} ({1} occurrences)' -f $group.Warning, $group.Count) -ForegroundColor Yellow
        }
        else {
            Write-Host $group.Warning -ForegroundColor Yellow
        }
        $shown++
    }
    $omitted = $groups.Count - $shown
    if ($omitted -gt 0) { Write-Host ('{0} additional distinct error(s) omitted.' -f $omitted) -ForegroundColor Yellow }
}

function Get-OsVersionLabel {
    <#
    .SYNOPSIS
        Converts known Windows build numbers to friendly release names for grouping.
    .DESCRIPTION
        Converts known Windows build numbers to friendly release names for grouping.
    .PARAMETER operatingSystem
        Operating-system name used to choose a friendly version label.
    .PARAMETER version
        Reported operating-system version string.
    .EXAMPLE
        Get-OsVersionLabel -OperatingSystem 'Windows' -Version '10.0.22631.0'
    .EXAMPLE
        Get-Help Get-OsVersionLabel -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param(
        [Parameter(Mandatory)][string]$operatingSystem,
        [string]$version
    )

    if ([string]::IsNullOrWhiteSpace($version)) {
        return ('{0} (Unknown version)' -f $operatingSystem)
    }

    if ($operatingSystem -ieq 'Windows' -and $version -match '(?i)26H2') {
        return 'Windows 11 26H2'
    }

    if ($operatingSystem -ieq 'Windows' -and $version -match '(?:^|[^0-9])(?:(?:\d+\.){2})?(?<build>\d{5})(?:\.|$)') {
        $build = [int]$Matches.build
        $release = switch ($build) {
            20348 { 'Windows Server 2022' }
            10240 { '1507' }
            10586 { '1511' }
            14393 { '1607' }
            15063 { '1703' }
            16299 { '1709' }
            17134 { '1803' }
            17763 { '1809' }
            18362 { '1903' }
            18363 { '1909' }
            19041 { '2004' }
            19042 { '20H2' }
            19043 { '21H1' }
            19044 { '21H2' }
            19045 { '22H2' }
            22000 { '21H2' }
            22621 { '22H2' }
            22631 { '23H2' }
            26100 { '24H2' }
            26200 { '25H2' }
            26300 { '26H2' }
            28000 { '26H1' }
            9600 { 'Windows 8.1' }
        }

        if ($release) {
            if ($build -in @(9600, 20348)) {
                return $release
            }
            $windowsVersion = if ($build -ge 22000) { 'Windows 11' } else { 'Windows 10' }
            return ('{0} {1}' -f $windowsVersion, $release)
        }

        $windowsVersion = if ($build -ge 22000) { 'Windows 11' } else { 'Windows' }
        return ('{0} (build {1})' -f $windowsVersion, $build)
    }

    return ('{0} {1}' -f $operatingSystem, $version)
}

function Format-DeviceCapacity {
    <#
    .SYNOPSIS
        Converts device memory and storage values from bytes to readable gigabytes.
    .DESCRIPTION
        Converts device memory and storage values from bytes to readable gigabytes.
    .PARAMETER bytes
        Capacity in bytes; missing values are displayed as unavailable.
    .EXAMPLE
        Format-DeviceCapacity -Bytes 1073741824
    .EXAMPLE
        Get-Help Format-DeviceCapacity -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([object]$bytes)

    if ($null -eq $bytes -or [double]$bytes -le 0) {
        return 'Unavailable'
    }

    return ('{0:N1} GB' -f ([double]$bytes / 1GB))
}

function Format-EndpointAnalyticsScore {
    <#
    .SYNOPSIS
        Formats Endpoint Analytics values with a fixed-width number for aligned rows.
    .DESCRIPTION
        Formats Endpoint Analytics values with a fixed-width number for aligned rows.
    .PARAMETER score
        Endpoint Analytics score; missing values remain unavailable.
    .EXAMPLE
        Format-EndpointAnalyticsScore -Score 85
    .EXAMPLE
        Get-Help Format-EndpointAnalyticsScore -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([object]$score)

    if ($null -eq $score -or [double]$score -lt 0) {
        return 'Unavailable'
    }

    return ('{0,5:N1} / 100' -f [double]$score)
}

function Read-IntunerPlatformSelection {
    <#
    .SYNOPSIS
        Prompts for one or all supported operating-system platforms, with immediate keys and an explicit multi-selection mode.
    .DESCRIPTION
        Prompts for one or all supported operating-system platforms.
    .PARAMETER reportName
        Report name displayed while selecting its platform.
    .PARAMETER returnMenu
        Name of the menu reached with ENTER or ESC.
    .PARAMETER viewName
        Optional override for the platform-selector view title.
        .PARAMETER allowMultiple
            Offer M for comma-separated platform numbers, with 6 selecting all platforms immediately.
    .EXAMPLE
        Read-IntunerPlatformSelection -ReportName 'OS Versions'
    .EXAMPLE
        Get-Help Read-IntunerPlatformSelection -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param(
        [Parameter(Mandatory)][string]$reportName,
        [string]$returnMenu = 'Device Reports',
        [string]$viewName,
        [switch]$allowMultiple
    )

    $prompt = if ($allowMultiple) { 'Select a platform (1-5, 6 for All, M for multiple): ' }
    else { 'Select a platform: ' }
    while ($true) {
        $cached = $null -ne $script:reportSelections -and $script:reportSelections.ContainsKey('platform')
        if (-not $cached) {
            $view = if ([string]::IsNullOrWhiteSpace($viewName)) { 'Reports -> {0} -> {1} -> Platform selection' -f $returnMenu, $reportName }
            elseif ($viewName.StartsWith('Reports -> ')) { $viewName }
            else { 'Reports -> {0} -> {1} -> Platform selection' -f $returnMenu, ($viewName -replace '\s*-\s*Platform$', '') }
            Show-IntunerHeader -View $view
            $names = @('Windows', 'iOS', 'Android', 'Linux', 'macOS', 'All')
            for ($index = 0; $index -lt $names.Count; $index++) { Write-IntunerMenuOption -Key ([string]($index + 1)) -Text $names[$index] }
            if ($allowMultiple) { Write-IntunerMenuOption -Key 'M' -Text 'Multiple platforms' }
        }
        $choice = Read-IntunerInput -Prompt $prompt -SingleKey -CacheKey 'platform'
        if ($allowMultiple -and $choice -eq 'M') { $choice = Read-IntunerInput -Prompt 'Enter platform numbers (e.g. 1,3 or 6 for All; ENTER to confirm): ' }
        if ($choice -in @('', '0', 'ESC')) { return }
                $selectedNumbers = @($choice -split ',' | ForEach-Object { $_.Trim() })
                $validSelection = $selectedNumbers.Count -gt 0 -and @($selectedNumbers | Where-Object { $_ -notmatch '^[1-6]$' }).Count -eq 0
                if (-not $allowMultiple -and $selectedNumbers.Count -ne 1) { $validSelection = $false }
                if ($allowMultiple -and '6' -in $selectedNumbers -and $selectedNumbers.Count -ne 1) { $validSelection = $false }
                if ($validSelection) {
            if ($null -ne $script:reportSelections) { $script:reportSelections['platform'] = $choice }
                        if ('6' -in $selectedNumbers) { return @('Windows', 'iOS', 'Android', 'Linux', 'macOS') }
                        $platformIndexes = @($selectedNumbers | ForEach-Object { [int]$_ } | Sort-Object -Unique)
                        return @($platformIndexes | ForEach-Object { @('Windows', 'iOS', 'Android', 'Linux', 'macOS')[$_ - 1] })
        }
        if ($null -ne $script:reportSelections) { $script:reportSelections.Remove('platform') }
                $selectionHint = if ($allowMultiple) { 'Choose 1-5, a comma-separated list such as 1,3, or 6 for All.' } else { 'Choose a platform from 1 to 6.' }
                Write-Host $selectionHint -ForegroundColor Yellow
    }
}



function Exit-Intuner {
    <#
    .SYNOPSIS
        Offers to disconnect an existing Graph context before exiting the application.
    .DESCRIPTION
        Offers to disconnect an existing Graph context before exiting the application.
    .EXAMPLE
        Exit-Intuner
    .EXAMPLE
        Get-Help Exit-Intuner -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    $context = if (Get-Module -Name 'Microsoft.Graph.Authentication') { Get-MgContext -ErrorAction SilentlyContinue }
    if ($null -ne $context) {
        Write-Host
        $disconnect = Read-IntunerInput -Prompt 'Disconnect Microsoft Graph before exiting? (y/N): ' -SingleKey -ConfirmationTitle 'Microsoft Graph' -ConfirmationMessage 'An active Microsoft Graph connection was found.'
        if ($disconnect -match '^(y|yes)$') {
            if (Get-Command Disconnect-MgGraph -ErrorAction SilentlyContinue) {
                try {
                    $disconnectWarnings = @()
                    Disconnect-MgGraph -ErrorAction Stop -WarningAction SilentlyContinue -WarningVariable disconnectWarnings | Out-Null
                    $remainingContext = Get-MgContext -ErrorAction SilentlyContinue
                    if ($null -ne $remainingContext) {
                        Write-Host 'Microsoft Graph remains connected; Disconnect-MgGraph did not clear the active context.' -ForegroundColor Red
                    }
                    else {
                        Write-Host 'Disconnected from Microsoft Graph.' -ForegroundColor Green
                        foreach ($warning in $disconnectWarnings) {
                            # Retry only the known authority failure; preserve all other SDK warnings.
                            if ([string]$warning -match 'Failed to clear the persisted MSAL token cache during Disconnect-MgGraph:.*authority') {
                                try {
                                    Clear-IntunerGraphAccountCache -Context $context
                                    Write-Host 'Cleared the persisted Microsoft Graph token cache for the disconnected account.' -ForegroundColor Green
                                }
                                catch {
                                    Write-Host ('The session is disconnected, but persisted token-cache cleanup failed: {0}' -f $_.Exception.Message) -ForegroundColor Yellow
                                }
                                }
                                else {
                                    Write-Host ([string]$warning) -ForegroundColor Yellow
                                }
                        }
                    }
                }
                catch {
                    Write-Host ('Could not disconnect from Microsoft Graph: {0}' -f $_.Exception.Message) -ForegroundColor Red
                }
            }
        }
    }
    else {
        Write-Host 'No active Microsoft Graph connection; skipping disconnect prompt.' -ForegroundColor Blue
    }

    if ($script:irTerminalGuiActive -and $null -ne $context -and $disconnect -match '^(y|yes)$') {
        [void](Read-IntunerInput -Prompt 'Press ENTER or ESC to exit: ' -SingleKey)
    }
    elseif ($script:irUiActive -and -not $script:irTerminalGuiActive) { Write-IntunerScreen }
    $script:irTenantDisplayName = ''
    $script:irTenantHeaderWarning = ''
    if (-not $script:irTerminalGuiActive) { Stop-IntunerScreen }
}







function Show-AboutIntuner {
    <#
    .SYNOPSIS
        Displays INTUNER identity and Microsoft Graph scope status.
    .DESCRIPTION
        Lists the sorted, unique Graph scopes used by all features, including optional data sources and device sync. Omits a missing organization-read scope when an existing alternative can read the tenant name. Shows exact or higher permissions in the active context, not whether tenant consent exists. Numbered actions open an isolated consent flow or reconnect after approval.
    .EXAMPLE
        Show-AboutIntuner
    .EXAMPLE
        Get-Help Show-AboutIntuner -Full
    .NOTES
        PowerShell 7.6 or newer. Internal view in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    while ($true) {
        Show-IntunerHeader -View 'About'
        $script:irUiNotice = 'Select a URL cell and press ENTER, or left-click it to open the link.'
        Write-Host ('{0,-14}{1}' -f 'NAME', $script:intunerName) -ForegroundColor White
        $irDescription = if ([string]::IsNullOrWhiteSpace($script:intunerDescriptionLong)) { $script:intunerDescription } else { $script:intunerDescriptionLong }
        Write-Host ('{0,-14}{1}' -f 'Description', $irDescription) -ForegroundColor White
        Write-Host ('{0,-14}{1}' -f 'Version', $script:intunerVersion) -ForegroundColor White
        $githubUrl = 'https://github.com/yafp/intuner'
        Write-IntunerTable -Rows @([pscustomobject]@{ URL = $githubUrl }) -Property @('URL') -TabTitle 'Overview' -LinkColumn 'URL' -LinkUrls @($githubUrl)

        $context = if (Get-Module -Name 'Microsoft.Graph.Authentication') { Get-MgContext -ErrorAction SilentlyContinue }
        $grantedScopes = if ($null -ne $context) { @($context.Scopes) } else { @() }
        $tenantNameAlternative = @($grantedScopes | Where-Object { $_ -in $script:irTenantNameAlternatives }).Count -gt 0 -or ($null -ne $context -and $context.AuthType -eq 'Delegated' -and 'User.Read' -in $grantedScopes)
        $tenantScopes = if ('Organization.Read.All' -in $grantedScopes -or -not $tenantNameAlternative) { $script:tenantNameScopes } else { @() }
        $scopes = @($script:deviceLookupScopes + $script:optionalDeviceLookupScopes + $script:deviceReportScopes + $script:policyReportScopes + $script:scriptReportScopes + $script:appReportScopes + $script:appAuditScopes + $script:deviceSyncScopes + $script:serviceConfigScopes + $script:userLookupScopes + $script:optionalUserDeviceScopes + $script:serviceHealthScopes + $script:assignmentLookupScopes + $script:auditHistoryScopes + $tenantScopes + $(if (Test-IntunerApplicationAuth -Context $context) { $script:appOnlyAssignmentScopes }) | Sort-Object -Unique)
        $irScopeRows = @($scopes | ForEach-Object {
            [pscustomobject]@{
                Scope = $_
                Status = if ($_ -in $grantedScopes) { 'In session' } elseif (Test-IntunerGraphScope -RequiredScope $_ -GrantedScopes $grantedScopes) { 'Satisfied by higher permission' } else { 'Missing session' }
                URL = 'https://learn.microsoft.com/en-us/graph/permissions-reference#{0}' -f ($_ -replace '\.', '').ToLowerInvariant()
            }
        })
        Write-IntunerTable -Rows $irScopeRows -Property @('Scope', 'Status', 'URL') -TabTitle 'Graph Scopes' -LinkColumn 'URL' -LinkUrls @($irScopeRows | ForEach-Object { $_.URL })

        Write-Host
        $action = Read-IntunerInput -Prompt 'Press ENTER to return to Main Menu, M to request missing scopes, R to reconnect after approval: ' -SingleKey
        if ($action -eq 'R') {
            if ($null -eq $context) {
                if (-not (Connect-IntunerGraph)) { return }
                Set-IntunerTenantHeader
                continue
            }
            if (-not (Connect-IntunerGraph)) { continue }
            $reconnectScopes = @($scopes | Where-Object { $_ -in $grantedScopes -or -not (Test-IntunerGraphScope -RequiredScope $_ -GrantedScopes $grantedScopes) })
            if (Update-IntunerGraphScopes -Scopes $reconnectScopes) { Set-IntunerTenantHeader }
            [void](Read-IntunerInput -Prompt 'Press ENTER to return to About: ')
            continue
        }
        if ($action -ne 'M') { return }
        if ($null -eq $context) {
            if (-not (Connect-IntunerGraph)) { return }
            Set-IntunerTenantHeader
            continue
        }

        if (Test-IntunerApplicationAuth -Context $context) {
            Write-Host 'Application permissions must be granted to the app by an administrator; delegated scope requests do not change app-only permissions.' -ForegroundColor Yellow
            continue
        }
        $missingScopes = @($scopes | Where-Object { -not (Test-IntunerGraphScope -RequiredScope $_ -GrantedScopes $grantedScopes) })
        if ($missingScopes.Count -eq 0) {
            Write-Host 'No missing Microsoft Graph scopes to request.' -ForegroundColor Green
            continue
        }

        Write-Host ('Requesting Microsoft Graph scope(s): {0}' -f ($missingScopes -join ', ')) -ForegroundColor Yellow
        try {
            Start-IntunerGraphScopeRequest -Scopes $missingScopes -LoginHint ([string]$context.Account) -ClientId ([string]$context.ClientId) -TenantId ([string]$context.TenantId) -Environment ([string]$context.Environment)
            Write-Host 'A separate PowerShell window was opened. Enter the reason in the approval window if prompted; use the reconnect action in About after approval.' -ForegroundColor Green
        }
        catch {
            Write-Host ('Could not open the Microsoft Graph scope request: {0}' -f $_.Exception.Message) -ForegroundColor Red
            [void](Read-IntunerInput -Prompt 'Press ENTER to return to About: ')
        }
    }
}

function Test-GraphAccess {
    <#
    .SYNOPSIS
        Confirms Graph commands, an active context, and all required permissions.
    .DESCRIPTION
        Confirms Graph commands, an active context, and all required permissions or documented higher equivalents. Explains how to resolve missing permissions and normally waits for acknowledgement. It does not initiate sign-in or elevate permissions.
    .PARAMETER requiredScopes
        Graph scopes or application roles required before any query is attempted.
    .PARAMETER noWaitOnMissingScopes
        Returns immediately when a required scope is missing.
    .EXAMPLE
        Test-GraphAccess -RequiredScopes @('DeviceManagementManagedDevices.Read.All')
    .EXAMPLE
        Get-Help Test-GraphAccess -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string[]]$requiredScopes, [switch]$noWaitOnMissingScopes)

    $access = Get-IntunerGraphAccess -RequiredScopes $requiredScopes
    if ($access.Status -ne 'Ready') {
        Write-Host $access.Message -ForegroundColor Red
        if (-not $noWaitOnMissingScopes) {
            if ($access.Status -eq 'MissingScopes') {
                Write-Host 'The current Graph session does not contain these permissions; this operation was not sent to Graph.' -ForegroundColor Yellow
                if ($access.AuthType -eq 'UserProvidedAccessToken') {
                    Write-Host 'Ask the token issuer or administrator for a new token with the required permissions, then reconnect.' -ForegroundColor Yellow
                }
                elseif ($access.IsApplication) {
                    Write-Host 'Ask an administrator to grant the required application permissions to this app, then reconnect.' -ForegroundColor Yellow
                }
                else {
                    Write-Host 'In Main Menu > About, use the action to request all missing listed permissions; administrator approval may be needed.' -ForegroundColor Yellow
                    Write-Host 'After approval, use the reconnect action to load all listed permissions.' -ForegroundColor Yellow
                }
            }
            [void](Read-IntunerInput -Prompt 'Press ENTER to return: ')
        }
        return $false
    }

    return $true
}

function Connect-IntunerGraph {
    <#
    .SYNOPSIS
        Connects with the Graph application's already-consented permissions.
    .DESCRIPTION
        Requests Graph's .default scope to load existing consent grants, including approved Intuner permissions. Refreshes an existing delegated connection using its account, tenant, client and cloud; otherwise prompts Y/N before sign-in. Does not explicitly request unapproved individual scopes. Existing app-only sessions are left unchanged.
    .EXAMPLE
        Connect-IntunerGraph
    .EXAMPLE
        Get-Help Connect-IntunerGraph -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    $script:irGraphConnectionAttempted = $true
    if (-not (Get-Module -Name 'Microsoft.Graph.Authentication')) {
        try {
            [void](Invoke-WithSpinner -Action { Import-Module -Name 'Microsoft.Graph.Authentication' -ErrorAction Stop })
        }
        catch {
            Write-Host ('Could not load Microsoft Graph Authentication: {0}' -f $_.Exception.Message) -ForegroundColor Red
            return $false
        }
    }

    if (-not (Get-Command Get-MgContext -ErrorAction SilentlyContinue)) {
        Write-Host 'Microsoft Graph Authentication commands are not available after loading the module.' -ForegroundColor Red
        return $false
    }
    $context = Get-MgContext -ErrorAction SilentlyContinue
    if ($null -ne $context -and $context.AuthType -ne 'Delegated') {
        $script:irGraphConnectionInitialized = $true
        return $true
    }
    if ($null -ne $context -and $script:irGraphConnectionInitialized) { return $true }

    Show-IntunerHeader -View 'Connect to Microsoft Graph'
    if ($null -eq $context) {
        Write-Host 'No active Microsoft Graph connection was found.' -ForegroundColor Yellow
        $connect = Read-IntunerInput -Prompt 'Connect to Microsoft Graph now? (Y/n): ' -SingleKey -ConfirmationTitle 'Microsoft Graph' -ConfirmationMessage 'No active Microsoft Graph connection was found.'
        if ([string]::IsNullOrWhiteSpace($connect)) { $connect = 'Y' }
        if ($connect -notmatch '^(y|yes)$') {
            Write-Host 'INTUNER will return to the Main Menu without a Graph connection.' -ForegroundColor Blue
            return $false
        }
    }

    if (-not (Get-Command Get-MgContext -ErrorAction SilentlyContinue) -or -not (Get-Command Connect-MgGraph -ErrorAction SilentlyContinue)) {
        Write-Host 'Microsoft Graph Authentication commands are not available after loading the module.' -ForegroundColor Red
        return $false
    }

    try {
        $irGraphEndpoint = 'https://graph.microsoft.com'
        $irConnectParameters = @{ ContextScope = 'Process'; ErrorAction = 'Stop' }
        foreach ($irName in @('ClientId', 'TenantId', 'Environment')) {
            if (-not [string]::IsNullOrWhiteSpace([string]$context.$irName)) {
                $irConnectParameters[$irName] = [string]$context.$irName
            }
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$context.Account)) {
            $irConnectParameters.LoginHint = [string]$context.Account
        }
        if ($irConnectParameters.ContainsKey('Environment')) {
            $irGraphEndpoint = (Get-MgEnvironment -Name $irConnectParameters.Environment -ErrorAction Stop).GraphEndpoint
            if ([string]::IsNullOrWhiteSpace($irGraphEndpoint)) { throw 'The Graph cloud endpoint could not be resolved.' }
        }
        # .default uses existing consent rather than asking for every missing scope.
        $irConnectParameters.Scopes = @($irGraphEndpoint.TrimEnd('/') + '/.default')
        Write-Host 'Connecting with already-consented Microsoft Graph permissions...' -ForegroundColor Magenta
        $result = if ($script:irTerminalGuiActive) { Invoke-IntunerTerminalGuiConsoleAction -Action { Connect-IntunerGraphSession -Parameters $irConnectParameters } }
        else { Connect-IntunerGraphSession -Parameters $irConnectParameters }
    }
    catch {
        if ($_.Exception.GetBaseException().Data.Contains('IntunerTerminalGuiFailure')) { throw }
        Write-Host ('Could not connect to Microsoft Graph: {0}' -f $_.Exception.Message) -ForegroundColor Red
        return $false
    }

    if ($result.Status -ne 'Connected') {
        $message = if ($result.Status -eq 'Failed') { 'Could not connect to Microsoft Graph: {0}' -f $result.Message } else { $result.Message }
        Write-Host $message -ForegroundColor Red
        return $false
    }

    $script:irGraphConnectionInitialized = $true
    Write-Host 'Connected to Microsoft Graph.' -ForegroundColor Green
    return $true
}

function Start-IntunerGraphScopeRequest {
    <#
    .SYNOPSIS
        Opens an isolated Graph sign-in for additional delegated scopes.
    .DESCRIPTION
        Starts a separate PowerShell process using the active account, tenant, client, and cloud when available. Only the supplied missing scopes are requested, leaving INTUNER's Graph context untouched.
    .PARAMETER scopes
        Missing delegated Microsoft Graph scopes to request.
    .PARAMETER loginHint
        Account from the active Graph context.
    .PARAMETER clientId
        Client ID from the active Graph context.
    .PARAMETER tenantId
        Tenant ID from the active Graph context.
    .PARAMETER environment
        Microsoft Graph cloud from the active Graph context.
    .EXAMPLE
        Start-IntunerGraphScopeRequest -Scopes @('User.Read.All') -LoginHint 'user@contoso.com'
    .EXAMPLE
        Get-Help Start-IntunerGraphScopeRequest -Full
    .NOTES
        No access token is passed to the child process. Use the reconnect action in About after consent to load newly granted scopes.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.graph.authentication/connect-mggraph
    #>
    param(
        [Parameter(Mandatory)][string[]]$scopes,
        [string]$loginHint,
        [string]$clientId,
        [string]$tenantId,
        [string]$environment
    )

    $request = @{
        Scopes = @($scopes)
        LoginHint = [string]$loginHint
        ClientId = [string]$clientId
        TenantId = [string]$tenantId
        Environment = [string]$environment
    }
    $requestJson = ConvertTo-Json -InputObject $request -Compress
    $requestBase64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($requestJson))
    $childScript = @"
	`$requestJson = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$requestBase64'))
	`$request = ConvertFrom-Json -InputObject `$requestJson
	Import-Module Microsoft.Graph.Authentication -ErrorAction Stop
	Write-Host 'Requesting these Microsoft Graph scopes:' -ForegroundColor Cyan
	`$request.Scopes | ForEach-Object { Write-Host ('  {0}' -f `$_) -ForegroundColor White }
	`$connectParameters = @{
		Scopes = @(`$request.Scopes)
		ContextScope = 'Process'
		ErrorAction = 'Stop'
	}
	foreach (`$name in @('LoginHint', 'ClientId', 'TenantId', 'Environment')) {
		if (-not [string]::IsNullOrWhiteSpace([string]`$request.`$name)) {
			`$connectParameters[`$name] = [string]`$request.`$name
		}
	}
	try {
		Connect-MgGraph @connectParameters | Out-Null
		Write-Host 'Scope request completed in this separate process.' -ForegroundColor Green
	}
	catch {
		  if ([string]`$_.Exception.Message -match '(?i)InteractiveBrowserCredential authentication failed') {
			  Write-Host 'Sign-in did not complete, so Microsoft Graph returned no token.' -ForegroundColor Yellow
				  Write-Host 'If Microsoft displayed "Request sent", your admin approval request was submitted successfully; this follow-up sign-in message does not mean submission failed.' -ForegroundColor Yellow
			  Write-Host 'If you did not see that confirmation, submission cannot be verified.' -ForegroundColor White
		  }
		  else {
			  Write-Host ('Scope request did not complete: {0}' -f `$_.Exception.Message) -ForegroundColor Red
		  }
	}
	Read-Host 'Press ENTER to close this request window'
"@
    $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($childScript))
    $executablePath = Join-Path $PSHOME 'pwsh.exe'
    if (-not (Test-Path -LiteralPath $executablePath -PathType Leaf)) {
        throw ('PowerShell executable was not found: {0}' -f $executablePath)
    }

    Start-Process -FilePath $executablePath -ArgumentList ('-NoProfile -NoExit -EncodedCommand ' + $encodedCommand) -ErrorAction Stop | Out-Null
    }

function Update-IntunerGraphScopes {
    <#
    .SYNOPSIS
        Reconnects the active delegated Graph session with requested scopes.
    .DESCRIPTION
        Preserves the current account, tenant, client and cloud. Requests all supplied scopes plus existing session scopes using Process context, then checks the returned context. Does not disconnect first, so a failed sign-in need not discard the existing session.
    .PARAMETER scopes
        Delegated scopes to include in the refreshed session.
    .EXAMPLE
        Update-IntunerGraphScopes -Scopes @('User.Read.All')
    .EXAMPLE
        Get-Help Update-IntunerGraphScopes -Full
    .NOTES
        Explicit user action only. Tenant consent and session scopes are distinct.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.graph.authentication/connect-mggraph
    #>
    param([Parameter(Mandatory)][string[]]$scopes)
    try {
        $context = Get-MgContext -ErrorAction Stop
        if ($null -ne $context -and $context.AuthType -ne 'Delegated') {
            Write-Host 'Scope reconnect requires a delegated Microsoft Graph connection.' -ForegroundColor Yellow
            return $false
        }
        $connectParameters = @{
            Scopes = @($scopes + @($context.Scopes) | Where-Object { $_ } | Sort-Object -Unique)
            ContextScope = 'Process'
            ErrorAction = 'Stop'
        }
        foreach ($name in @('ClientId', 'TenantId', 'Environment')) {
            if (-not [string]::IsNullOrWhiteSpace([string]$context.$name)) {
                $connectParameters[$name] = [string]$context.$name
            }
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$context.Account)) {
            $connectParameters.LoginHint = [string]$context.Account
        }
        $result = if ($script:irTerminalGuiActive) { Invoke-IntunerTerminalGuiConsoleAction -Action { Connect-IntunerGraphSession -Parameters $connectParameters -RequiredScopes $scopes } }
        else { Connect-IntunerGraphSession -Parameters $connectParameters -RequiredScopes $scopes }
        if ($result.Status -ne 'Connected') {
            if ($result.Status -eq 'Failed') { Write-Host ('Could not reconnect to Microsoft Graph: {0}' -f $result.Message) -ForegroundColor Red }
            else { Write-Host ('Reconnect did not provide all requested session scopes: {0}' -f ($result.MissingScopes -join ', ')) -ForegroundColor Yellow }
            return $false
        }
        Write-Host 'Microsoft Graph session reconnected with the requested scopes.' -ForegroundColor Green
        return $true
    }
    catch {
        if ($_.Exception.GetBaseException().Data.Contains('IntunerTerminalGuiFailure')) { throw }
        Write-Host ('Could not reconnect to Microsoft Graph: {0}' -f $_.Exception.Message) -ForegroundColor Red
        return $false
    }
}
