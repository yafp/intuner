#requires -Version 7.6

$script:irUiActive = $false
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
$script:irUiPageSize = 1
$script:irUiPageAnchor = ''
$script:irUiPageItemNumbers = @()
$script:irUiPageItemIds = @()
$script:irUiPageStartLine = 0
$script:irUiLastContentHeight = 0
$script:irUiInputBuffer = ''
$script:irUiCapturingPrompt = $false
$script:irUiActivity = ''
$script:irUiView = ''

function Get-IntunerLayout {
    <#
    .SYNOPSIS
        Calculates the responsive terminal layout for an INTUNER view.
    .DESCRIPTION
        Returns centrally managed minimum dimensions, responsive mode, panel widths, and content height for a supplied terminal size.
    .PARAMETER width
        Available terminal columns.
    .PARAMETER height
        Available terminal rows.
    .EXAMPLE
        Get-IntunerLayout -Width 140 -Height 40
    .EXAMPLE
        Get-IntunerLayout -Width 64 -Height 20
    .NOTES
        FULL begins at 110 columns, COMPACT at 78, and MINIMAL hides the Sidebar. Minimum supported size is 56 by 12.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_functions
    #>
    param([Parameter(Mandatory)][int]$width, [Parameter(Mandatory)][int]$height)

    $mode = if ($width -ge 110) { 'FULL' } elseif ($width -ge 78) { 'COMPACT' } else { 'MINIMAL' }
    $hasSidebar = $mode -ne 'MINIMAL'
    $innerWidth = [math]::Max(1, $width - 2)
    $sidebarWidth = if ($hasSidebar) { [math]::Max(18, [int][math]::Round($innerWidth * 0.2)) } else { 0 }
    $contentWidth = if ($hasSidebar) { [math]::Max(24, $innerWidth - $sidebarWidth - 1) } else { $innerWidth }
    [pscustomobject]@{
        Mode = $mode
        Width = $width
        Height = $height
        MinimumWidth = 56
        MinimumHeight = 12
        TooSmall = $width -lt 56 -or $height -lt 12
        HasSidebar = $hasSidebar
        ContentWidth = $contentWidth
        SidebarWidth = $sidebarWidth
        BodyHeight = [math]::Max(1, $height - 8)
    }
}

function Get-IntunerDisplayedPrompt {
    <#
    .SYNOPSIS
        Removes prompt actions already displayed in the Sidebar.
    .DESCRIPTION
        Projects the buffered prompt for the current layout without changing it, so resizing restores the original instructions.
    .PARAMETER segments
        Buffered, styled prompt segments.
    .PARAMETER visibleKeys
        Contextual action keys actually drawn in the Sidebar.
    .EXAMPLE
        Get-IntunerDisplayedPrompt -Segments $segments -VisibleKeys @('R')
    .EXAMPLE
        Get-IntunerDisplayedPrompt -Segments $segments -VisibleKeys @()
    .NOTES
        Input and confirmation prompts remain unchanged.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_functions
    #>
    param([AllowEmptyCollection()][object[]]$segments, [AllowEmptyCollection()][string[]]$visibleKeys)

    $text = ($segments | ForEach-Object { [string]$_.Text }) -join ''
    if ($visibleKeys.Count -eq 0 -or $text -notmatch '^Press ') { return $segments }
    $display = [regex]::Replace($text, '(?i)\b(?<key>[A-Z0-9])\s+(?:to|for)\s+[^,;:.]+', {
        param($match)
        if ($match.Groups['key'].Value.ToUpperInvariant() -in $visibleKeys) { return '' }
        return $match.Value
    })
    if ($display -eq $text) { return $segments }
    $display = $display -replace '^Press\s*(?:,\s*)+(?:or\s+)?', 'Press '
    $display = $display -replace '(?:,\s*)+(?=:)', ''
    if ($display -match '^Press\s*:\s*$') { return @() }

    $result = [System.Collections.Generic.List[object]]::new()
    $offset = 0
    foreach ($match in [regex]::Matches($display, '\b(?:PAGE UP|PAGE DOWN|PGUP|PGDN|ENTER|ESC|R|[YyNn]|E|S|A|B|C|D|F|G|M|ALL|L|[0-9])\b')) {
        if ($match.Index -gt $offset) { $result.Add([pscustomobject]@{ Text = $display.Substring($offset, $match.Index - $offset); Color = 'White'; Bold = $false; Background = '' }) }
        $result.Add([pscustomobject]@{ Text = $match.Value; Color = 'Magenta'; Bold = $true; Background = '' })
        $offset = $match.Index + $match.Length
    }
    if ($offset -lt $display.Length) { $result.Add([pscustomobject]@{ Text = $display.Substring($offset); Color = 'White'; Bold = $false; Background = '' }) }
    return $result.ToArray()
}

function Get-IntunerNumberedActions {
    <#
    .SYNOPSIS
        Assigns shared character or view-specific numeric shortcuts to contextual actions.
    .DESCRIPTION
        Preserves R for reload, C for CSV export, and S for search; preserves existing numeric keys and assigns unused digits to view-specific actions.
    .PARAMETER actions
        Current contextual actions.
    .EXAMPLE
        Get-IntunerNumberedActions -Actions @([pscustomobject]@{ Key = 'R'; Text = 'Reload' })
    .EXAMPLE
        Get-Help Get-IntunerNumberedActions -Full
    .NOTES
        OriginalKey identifies the action for its existing handler. Group identifies shared or view-specific sidebar actions.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_functions
    #>
    param([AllowEmptyCollection()][object[]]$actions)
    $digits = @('1', '2', '3', '4', '5', '6', '7', '8', '9', '0')
    $used = @($actions | Where-Object { [string]$_.Key -match '^[0-9]$' } | ForEach-Object { [string]$_.Key })
    foreach ($action in $actions) {
        $original = [string]$action.Key
        $text = [string]$action.Text
        $group = 'View'
        $isSharedAction = ($original -eq 'R' -and $text -match '(?i)\b(?:reload|refresh)\b') -or
            ($original -eq 'C' -and $text -match '(?i)\b(?:csv|export)\b') -or
            ($original -eq 'S' -and $text -match '(?i)\bsearch\b')
        if ($isSharedAction) {
            $number = $original
            $group = 'Shared'
            $text = switch ($original) {
                'R' { 'Reload' }
                'C' { 'CSV' }
                'S' { 'Search' }
            }
        }
        elseif ($original -match '^[0-9]$') { $number = $original }
        else {
            $number = @($digits | Where-Object { $_ -notin $used } | Select-Object -First 1)
            if ($number.Count -eq 0) { throw 'Too many contextual actions for numeric shortcuts.' }
            $number = [string]$number[0]
            $used += $number
        }
        [pscustomobject]@{ Key = $number; OriginalKey = $original; Text = $text; Group = $group }
    }
}

function Resolve-IntunerActionKey {
    <#
    .SYNOPSIS
        Resolves a displayed action shortcut to its internal key.
    .DESCRIPTION
        Resolves shared character shortcuts and view-specific numeric shortcuts, rejecting replaced view-specific letters.
    .PARAMETER key
        Single key entered by the user.
    .PARAMETER actions
        Actions from Get-IntunerNumberedActions.
    .EXAMPLE
        Resolve-IntunerActionKey -Key 'R' -Actions $actions
    .EXAMPLE
        Get-Help Resolve-IntunerActionKey -Full
    .NOTES
        Unrelated input is returned unchanged for the current view to handle.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_functions
    #>
    param([Parameter(Mandatory)][string]$key, [AllowEmptyCollection()][object[]]$actions)
    $mapped = @($actions | Where-Object { $_.Key -eq $key } | Select-Object -First 1)
    if ($mapped.Count) { return [string]$mapped[0].OriginalKey }
    if (@($actions | Where-Object { $_.OriginalKey -eq $key -and $_.Key -ne $key }).Count) { return }
    return $key
}

function Get-IntunerActionRows {
    <#
    .SYNOPSIS
        Lays out contextual actions that do not fit in the Sidebar.
    .DESCRIPTION
        Wraps actions into the available rows, shortening labels if necessary while retaining every key.
    .PARAMETER actions
        Actions to display.
    .PARAMETER width
        Available content width.
    .PARAMETER maximumRows
        Maximum rows available for actions.
    .EXAMPLE
        Get-IntunerActionRows -Actions $actions -Width 52 -MaximumRows 2
    .EXAMPLE
        Get-IntunerActionRows -Actions @() -Width 52 -MaximumRows 2
    .NOTES
        The action rows are a responsive fallback, not persistent view state.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_functions
    #>
    param([AllowEmptyCollection()][object[]]$actions, [int]$width, [int]$maximumRows)

    $maxLabelLength = 0
    foreach ($action in $actions) { $maxLabelLength = [math]::Max($maxLabelLength, ([string]$action.Text).Length) }
    do {
        $rows = [System.Collections.Generic.List[object]]::new()
        $segments = [System.Collections.Generic.List[object]]::new()
        $used = 0
        foreach ($action in $actions) {
            $key = '[{0}]' -f $action.Key
            $label = [string]$action.Text
            if ($label.Length -gt $maxLabelLength) {
                $label = if ($maxLabelLength -gt 3) { $label.Substring(0, $maxLabelLength - 3) + '...' } else { $label.Substring(0, $maxLabelLength) }
            }
            $label = if ($label) { ' ' + $label } else { '' }
            $itemWidth = $key.Length + $label.Length
            if ($used -gt 0 -and ($used + 2 + $itemWidth) -gt $width) {
                $rows.Add([pscustomobject]@{ Segments = $segments.ToArray() })
                $segments = [System.Collections.Generic.List[object]]::new()
                $used = 0
            }
            if ($used -gt 0) { $segments.Add([pscustomobject]@{ Text = '  '; Color = 'White'; Bold = $false; Background = '' }); $used += 2 }
            $segments.Add([pscustomobject]@{ Text = $key; Color = 'Magenta'; Bold = $true; Background = '' })
            if ($label) { $segments.Add([pscustomobject]@{ Text = $label; Color = 'White'; Bold = $false; Background = '' }) }
            $used += $itemWidth
        }
        if ($segments.Count -gt 0) { $rows.Add([pscustomobject]@{ Segments = $segments.ToArray() }) }
        $maxLabelLength--
    } while ($rows.Count -gt $maximumRows -and $maxLabelLength -ge 0)
    return [pscustomobject]@{ Rows = $rows.ToArray() }
}

function ConvertTo-IntunerWrappedLines {
    <#
    .SYNOPSIS
        Wraps styled content into terminal-width lines.
    .DESCRIPTION
        Preserves each segment's style and associates every wrapped line with its source anchor and item ID.
    .PARAMETER sourceLines
        Buffered lines containing Segments, Block, Offset, and ItemId.
    .PARAMETER width
        Available content width in characters.
    .EXAMPLE
        ConvertTo-IntunerWrappedLines -SourceLines $lines -Width 52

        Reflows buffered lines for a 52-character content pane.
    .EXAMPLE
        ConvertTo-IntunerWrappedLines -SourceLines @() -Width 52

        Returns a single empty line for an empty view.
    .NOTES
        The returned Lines, ItemIds, and Anchors preserve input order without changing source data.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_functions
    #>
    param([AllowEmptyCollection()][object[]]$sourceLines, [ValidateRange(1, [int]::MaxValue)][int]$width)

    $wrapped = [System.Collections.Generic.List[object]]::new()
    $itemIds = [System.Collections.Generic.List[string]]::new()
    $anchors = [System.Collections.Generic.List[object]]::new()
    foreach ($sourceLine in $sourceLines) {
        $line = $sourceLine.Segments
        $pieces = [System.Collections.Generic.List[object]]::new()
        $pieceLength = 0
        foreach ($segment in $line) {
            $remaining = [string]$segment.Text
            while ($remaining.Length -gt 0) {
                $take = [math]::Min($remaining.Length, $width - $pieceLength)
                $pieces.Add([pscustomobject]@{ Text = $remaining.Substring(0, $take); Color = $segment.Color; Bold = $segment.Bold; Background = $segment.Background })
                $pieceLength += $take
                $remaining = $remaining.Substring($take)
                if ($pieceLength -ge $width) {
                    $wrapped.Add($pieces.ToArray())
                    $itemIds.Add([string]$sourceLine.ItemId)
                    $anchors.Add([pscustomobject]@{ Block = $sourceLine.Block; Offset = $sourceLine.Offset })
                    $pieces = [System.Collections.Generic.List[object]]::new()
                    $pieceLength = 0
                }
            }
        }
        if ($pieces.Count -gt 0 -or $line.Count -eq 0) {
            $wrapped.Add($pieces.ToArray())
            $itemIds.Add([string]$sourceLine.ItemId)
            $anchors.Add([pscustomobject]@{ Block = $sourceLine.Block; Offset = $sourceLine.Offset })
        }
    }
    if ($wrapped.Count -eq 0) { $wrapped.Add(@()); $itemIds.Add('empty') }
    [pscustomobject]@{ Lines = $wrapped; ItemIds = $itemIds; Anchors = $anchors }
}

function Get-IntunerScreenPageLayout {
    <#
    .SYNOPSIS
        Groups wrapped screen lines into pages without splitting records when possible.
    .DESCRIPTION
        Builds page boundaries, record numbers, and stable selection anchors for the shared screen renderer.
    .PARAMETER wrappedLines
        Rendered screen lines after width-based wrapping.
    .PARAMETER itemIds
        Stable logical item identifier for each wrapped line.
    .PARAMETER pageSize
        Maximum number of wrapped lines per page.
    .PARAMETER anchors
        Source block and line offsets for the wrapped screen lines.
    .PARAMETER oldAnchor
        Previously selected source anchor to preserve after a resize.
    .PARAMETER pageStartLine
        Previously visible first line when no source anchor needs remapping.
    .PARAMETER pageIndex
        Previously selected page index.
    .EXAMPLE
        Get-IntunerScreenPageLayout -WrappedLines $lines -ItemIds $ids -PageSize 20 -Anchors $anchors
    .EXAMPLE
        Get-Help Get-IntunerScreenPageLayout -Full
    .NOTES
        This helper only calculates pagination; the caller owns screen state and rendering.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_functions
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$wrappedLines,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$itemIds,
        [Parameter(Mandatory)][ValidateRange(1, 32767)][int]$pageSize,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$anchors,
        [AllowNull()][object]$oldAnchor,
        [int]$pageStartLine = 0,
        [int]$pageIndex = 0
    )

    if ($null -ne $oldAnchor) {
        $fallbackIndex = -1
        for ($anchorIndex = 0; $anchorIndex -lt $anchors.Count; $anchorIndex++) {
            if ($anchors[$anchorIndex].Block -eq $oldAnchor.Block) {
                $fallbackIndex = $anchorIndex
                if ($anchors[$anchorIndex].Offset -ge $oldAnchor.Offset) { break }
            }
        }
        if ($fallbackIndex -ge 0) { $pageStartLine = $fallbackIndex }
    }

    $items = [System.Collections.Generic.List[object]]::new()
    $recordCount = 0
    for ($wrappedIndex = 0; $wrappedIndex -lt $wrappedLines.Count; $wrappedIndex++) {
        $itemId = $itemIds[$wrappedIndex]
        if ($items.Count -eq 0 -or $items[$items.Count - 1].Id -ne $itemId) {
            $recordNumber = 0
            if ($itemId -match '^table:\d+:record:\d+$') { $recordCount++; $recordNumber = $recordCount }
            $items.Add([pscustomobject]@{ Id = $itemId; RecordNumber = $recordNumber; Lines = [System.Collections.Generic.List[int]]::new() })
        }
        $items[$items.Count - 1].Lines.Add($wrappedIndex)
    }

    $pages = [System.Collections.Generic.List[object]]::new()
    $pageLines = [System.Collections.Generic.List[int]]::new()
    $pageItemNumbers = [System.Collections.Generic.List[int]]::new()
    $pageItemIds = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $items) {
        if ($item.Lines.Count -gt $pageSize) {
            $lineOffset = 0
            while ($lineOffset -lt $item.Lines.Count) {
                if ($pageLines.Count -eq $pageSize) {
                    $pages.Add([pscustomobject]@{ Lines = $pageLines.ToArray(); ItemNumbers = $pageItemNumbers.ToArray(); ItemIds = $pageItemIds.ToArray() })
                    $pageLines = [System.Collections.Generic.List[int]]::new()
                    $pageItemNumbers = [System.Collections.Generic.List[int]]::new()
                    $pageItemIds = [System.Collections.Generic.List[string]]::new()
                }
                $lineEnd = [math]::Min($item.Lines.Count, $lineOffset + $pageSize - $pageLines.Count)
                while ($lineOffset -lt $lineEnd) { $pageLines.Add($item.Lines[$lineOffset]); $lineOffset++ }
                if ($item.RecordNumber) { $pageItemNumbers.Add($item.RecordNumber) }
                $pageItemIds.Add([string]$item.Id)
            }
            continue
        }
        if ($pageLines.Count -gt 0 -and ($pageLines.Count + $item.Lines.Count) -gt $pageSize) {
            $pages.Add([pscustomobject]@{ Lines = $pageLines.ToArray(); ItemNumbers = $pageItemNumbers.ToArray(); ItemIds = $pageItemIds.ToArray() })
            $pageLines = [System.Collections.Generic.List[int]]::new()
            $pageItemNumbers = [System.Collections.Generic.List[int]]::new()
            $pageItemIds = [System.Collections.Generic.List[string]]::new()
        }
        foreach ($lineIndex in $item.Lines) { $pageLines.Add($lineIndex) }
        if ($item.RecordNumber) { $pageItemNumbers.Add($item.RecordNumber) }
        $pageItemIds.Add([string]$item.Id)
    }
    if ($pageLines.Count -gt 0) { $pages.Add([pscustomobject]@{ Lines = $pageLines.ToArray(); ItemNumbers = $pageItemNumbers.ToArray(); ItemIds = $pageItemIds.ToArray() }) }
    if ($pages.Count -eq 0) { $pages.Add([pscustomobject]@{ Lines = @(0); ItemNumbers = @(); ItemIds = @('empty') }) }
    if ($null -ne $oldAnchor) {
        for ($candidatePage = 0; $candidatePage -lt $pages.Count; $candidatePage++) {
            if ($pageStartLine -in $pages[$candidatePage].Lines) { $pageIndex = $candidatePage; break }
        }
    }
    $pageIndex = [math]::Max(0, [math]::Min($pageIndex, $pages.Count - 1))
    $page = $pages[$pageIndex]
    return [pscustomobject]@{
        Pages = $pages.ToArray()
        Page = $page
        PageIndex = $pageIndex
        PageSize = $pageSize
        RecordCount = $recordCount
        ItemNumbers = @($page.ItemNumbers)
        ItemIds = @($page.ItemIds)
        StartLine = [int]$page.Lines[0]
        Anchor = [string]$page.ItemIds[0]
    }
}

function Write-IntunerScreen {
    <#
    .SYNOPSIS
        Renders the shared INTUNER frame, content, Sidebar, and navigation footer.
    .DESCRIPTION
        Wraps buffered content to the current Content width, paginates it by available height, and redraws cleanly when terminal dimensions change.
    .PARAMETER prompt
        Current input prompt to display in the Content area.
    .PARAMETER inputText
        Editable text currently entered by the user.
    .EXAMPLE
        Write-IntunerScreen -Prompt 'Select an option: '
    .EXAMPLE
        Write-IntunerScreen -Prompt 'Search: ' -InputText 'device'
    .NOTES
        Views supply content and actions; this function alone owns global screen regions.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_console
    #>
    param([string]$prompt = '', [string]$inputText = '')

    if (-not $script:irUiActive) { return }
    try {
        $window = $Host.UI.RawUI.WindowSize
        $width = [int]$window.Width
        $height = [int]$window.Height
    }
    catch {
        # RawUI is unavailable in some hosts; Console is the supported fallback.
        $width = [Console]::WindowWidth
        $height = [Console]::WindowHeight
    }
    $layout = Get-IntunerLayout -Width $width -Height $height
    $escape = [char]27
    $irFrame = [System.Text.StringBuilder]::new()
    $irAnsiColors = @(30, 34, 32, 36, 31, 35, 33, 37, 90, 94, 92, 96, 91, 95, 93, 97)
    $irFlushFrame = {
        $irCursorVisible = $true
        try { $irCursorVisible = [Console]::CursorVisible } catch { $irCursorVisible = $true }
        $irCursorState = if ($irCursorVisible) { "$escape[?25h" } else { "$escape[?25l" }
        [Console]::Write("$escape[?2026h$escape[?25l$escape[?7l" + $irFrame.ToString() + "$escape[0m$escape[?7h$irCursorState$escape[?2026l")
    }
    $drawAt = {
        param([int]$row, [int]$column, [string]$text, [string]$color = 'White', [switch]$bold, [string]$background = '')
        if ($row -lt 0 -or $row -ge $height -or $column -lt 0 -or $column -ge $width) { return }
        $available = $width - $column
        if ($text.Length -gt $available) { $text = $text.Substring(0, $available) }
        $irWeight = if ($bold) { 1 } else { 0 }
        $irBackgroundCode = if ($background) { ';' + ($irAnsiColors[[int][ConsoleColor]::$background] + 10) } else { '' }
        [void]$irFrame.Append(('{0}[{1};{2}H{0}[{3};{4}{5}m{6}' -f $escape, ($row + 1), ($column + 1), $irWeight, $irAnsiColors[[int][ConsoleColor]::$color], $irBackgroundCode, $text))
    }
    $drawSegments = {
        param([int]$row, [int]$column, [object[]]$segments, [int]$maximumWidth)
        $used = 0
        foreach ($segment in $segments) {
            if ($used -ge $maximumWidth) { break }
            $value = [string]$segment.Text
            if ($value.Length -gt ($maximumWidth - $used)) { $value = $value.Substring(0, $maximumWidth - $used) }
            & $drawAt $row ($column + $used) $value ([string]$segment.Color) -Bold:([bool]$segment.Bold) -Background ([string]$segment.Background)
            $used += $value.Length
        }
    }
    $border = ('+' + ('-' * [math]::Max(0, $width - 2)) + '+')
    if ($layout.TooSmall) {
        [void]$irFrame.Append("$escape[2J")
        & $drawAt 0 0 ('INTUNER requires a larger terminal. Current: {0} x {1}; minimum: {2} x {3}.' -f $width, $height, $layout.MinimumWidth, $layout.MinimumHeight) 'Yellow'
        & $drawAt 2 0 'Resize the terminal to resume.' 'White'
        & $irFlushFrame
        return
    }

    for ($row = 0; $row -lt $height; $row++) { & $drawAt $row 0 (' ' * $width) 'White' }
    & $drawAt 0 0 $border 'DarkGray'
    & $drawAt ($height - 1) 0 $border 'DarkGray'
    for ($row = 1; $row -lt ($height - 1); $row++) {
        & $drawAt $row 0 '|' 'DarkGray'
        & $drawAt $row ($width - 1) '|' 'DarkGray'
    }
    & $drawAt 2 0 ('+' + ('-' * ($width - 2)) + '+') 'DarkGray'
    & $drawAt 4 0 ('+' + ('-' * ($width - 2)) + '+') 'DarkGray'
    & $drawAt ($height - 3) 0 ('+' + ('-' * ($width - 2)) + '+') 'DarkGray'
    & $drawAt 1 2 $script:intunerName.Substring(0, [math]::Max(0, $script:intunerName.Length - 1)) 'Cyan' -Bold
    if ($script:intunerName.Length -gt 0) { & $drawAt 1 (2 + $script:intunerName.Length - 1) $script:intunerName.Substring($script:intunerName.Length - 1) 'Magenta' -Bold }
    $irTenantText = if ([string]::IsNullOrWhiteSpace([string]$script:irTenantDisplayName)) { '' } else { 'Tenant: {0}' -f $script:irTenantDisplayName }
    $irTenantMaxWidth = [math]::Max(0, $width - $script:intunerName.Length - 6)
    if ($irTenantText.Length -gt $irTenantMaxWidth) {
        $irTenantText = if ($irTenantMaxWidth -gt 3) { $irTenantText.Substring(0, $irTenantMaxWidth - 3) + '...' } else { '' }
    }
    if ($irTenantText) { & $drawAt 1 ($width - 2 - $irTenantText.Length) $irTenantText 'DarkGray' }
    & $drawAt 3 2 'VIEW: ' 'White' -Bold
    $crumbs = [regex]::Split([string]$script:irUiView, '\s*->\s*')
    $crumbColumn = 8
    $crumbWidth = $width - 1 - $crumbColumn
    $crumbText = $crumbs -join ' > '
    if ($crumbText.Length -gt $crumbWidth) {
        $crumbText = '...' + $crumbText.Substring($crumbText.Length - ($crumbWidth - 3))
        $crumbs = [regex]::Split($crumbText, '\s*>\s*')
    }
    for ($index = 0; $index -lt $crumbs.Count; $index++) {
        if ($index -gt 0 -and $crumbColumn -lt ($width - 1)) {
            $irCrumbSeparator = ' > '.Substring(0, [math]::Min(3, $width - 1 - $crumbColumn))
            & $drawAt 3 $crumbColumn $irCrumbSeparator 'White'; $crumbColumn += $irCrumbSeparator.Length
        }
        if ($crumbColumn -ge ($width - 1)) { break }
        $irCrumb = $crumbs[$index].Substring(0, [math]::Min($crumbs[$index].Length, $width - 1 - $crumbColumn))
        & $drawAt 3 $crumbColumn $irCrumb 'Cyan'
        $crumbColumn += $irCrumb.Length
    }

    $contentX = 1
    $contentWidth = [math]::Max(1, $layout.ContentWidth - 2)
    $sidebarX = 1 + $layout.ContentWidth
    $irMainMenu = $script:irUiView -eq 'Main Menu'
    $irSidebarActions = if ($irMainMenu) { @() } else { @(Get-IntunerNumberedActions -Actions @($script:irUiActions.ToArray() | Where-Object { $_.Key -notin @('ENTER', 'ESC') })) }
    $irReturnAction = if ($irMainMenu) { @() } else { @([pscustomobject]@{ Key = 'ESC'; OriginalKey = 'ESC'; Text = 'Return'; Group = 'Universal' }) }
    $irSharedActions = @($irSidebarActions | Where-Object Group -eq 'Shared' | Sort-Object { @('R', 'C', 'S').IndexOf([string]$_.Key) })
    $irViewActions = @($irSidebarActions | Where-Object Group -ne 'Shared')
    $irVisibleSidebarActions = [System.Collections.Generic.List[object]]::new()
    $irVisibleActionKeys = [System.Collections.Generic.List[string]]::new()
    if ($layout.HasSidebar) {
        for ($row = 5; $row -lt ($height - 3); $row++) { & $drawAt $row $sidebarX '|' 'DarkGray' }
        if (-not $irMainMenu) { & $drawAt 5 ($sidebarX + 2) 'ACTIONS' 'Cyan' -Bold }
        # Reserve space for Return, both group separators, and page controls before view-specific actions.
        $irSidebarActionSlots = [math]::Max(0, $height - 15)
        foreach ($action in $irReturnAction) { $irVisibleSidebarActions.Add($action) }
        foreach ($action in @($irSharedActions) + @($irViewActions)) {
            if ($irSidebarActionSlots -le 0) { break }
            $irVisibleSidebarActions.Add($action)
            $irSidebarActionSlots--
        }
    }

    $irVisibleSidebarKeys = @($irVisibleSidebarActions | ForEach-Object { [string]$_.Key })
    $irAllSidebarActions = @($irReturnAction) + @($irSidebarActions)
    $irSupplementalActions = @($irAllSidebarActions | Where-Object { $_.Key -notin $irVisibleSidebarKeys })
    $irActionRows = (Get-IntunerActionRows -Actions $irSupplementalActions -Width $contentWidth -MaximumRows ([math]::Min(2, $layout.BodyHeight - 2))).Rows
    foreach ($action in $irSupplementalActions) { $irVisibleActionKeys.Add([string]$action.Key) }
    $irEffectiveBodyHeight = $layout.BodyHeight - @($irActionRows).Count
    $irLayoutChanged = $script:irUiLastContentWidth -ne $contentWidth -or $script:irUiLastContentHeight -ne $irEffectiveBodyHeight
    $irOldAnchor = if ($irLayoutChanged -and $script:irUiPageStartLine -lt @($script:irUiWrappedAnchors).Count) { $script:irUiWrappedAnchors[$script:irUiPageStartLine] } else { $null }
    $irSourceLines = [System.Collections.Generic.List[object]]::new()
    for ($irBlockIndex = 0; $irBlockIndex -lt $script:irUiLines.Count; $irBlockIndex++) {
        $irBlock = $script:irUiLines[$irBlockIndex]
        if ($irBlock -is [pscustomobject] -and $irBlock.Kind -eq 'Table') {
            if ($irBlock.CachedWidth -ne $contentWidth) {
                $irSavedLines = $script:irUiLines
                $irSavedCurrentLine = $script:irUiCurrentLine
                    $irSavedLineItemIds = $script:irUiLineItemIds
                    $irSavedItemCounter = $script:irUiItemCounter
                    $irSavedCurrentItemId = $script:irUiCurrentItemId
                    $irSavedTableRecordPrefix = $script:irUiTableRecordPrefix
                $irSavedRenderingTable = $script:irUiRenderingTable
                $irSavedTableWidth = $script:irUiTableWidth
                try {
                    $script:irUiLines = [System.Collections.Generic.List[object]]::new()
                    $script:irUiCurrentLine = [System.Collections.Generic.List[object]]::new()
                    $script:irUiLineItemIds = [System.Collections.Generic.List[string]]::new()
                    $script:irUiItemCounter = 0
                    $script:irUiCurrentItemId = ('table:{0}' -f $irBlockIndex)
                    $script:irUiTableRecordPrefix = ('table:{0}' -f $irBlockIndex)
                    $script:irUiRenderingTable = $true
                    $script:irUiTableWidth = [math]::Max(20, $contentWidth)
                    $irTableParameters = $irBlock.Parameters
                    & $irBlock.Writer @irTableParameters
                    $irBlock.CachedLines = @($script:irUiLines.ToArray())
                    $irBlock.CachedLineItemIds = @($script:irUiLineItemIds.ToArray())
                    $irBlock.CachedWidth = $contentWidth
                }
                finally {
                    $script:irUiLines = $irSavedLines
                    $script:irUiCurrentLine = $irSavedCurrentLine
                    $script:irUiLineItemIds = $irSavedLineItemIds
                    $script:irUiItemCounter = $irSavedItemCounter
                    $script:irUiCurrentItemId = $irSavedCurrentItemId
                    $script:irUiTableRecordPrefix = $irSavedTableRecordPrefix
                    $script:irUiRenderingTable = $irSavedRenderingTable
                    $script:irUiTableWidth = $irSavedTableWidth
                }
            }
            for ($irLineIndex = 0; $irLineIndex -lt $irBlock.CachedLines.Count; $irLineIndex++) {
                $irItemId = if ($irLineIndex -lt $irBlock.CachedLineItemIds.Count) { $irBlock.CachedLineItemIds[$irLineIndex] } else { 'table:{0}:record:0' -f $irBlockIndex }
                $irSourceLines.Add([pscustomobject]@{ Segments = $irBlock.CachedLines[$irLineIndex]; Block = $irBlockIndex; Offset = $irLineIndex; ItemId = $irItemId })
            }
        }
        elseif ($irBlock -is [pscustomobject] -and $irBlock.Kind -eq 'Separator') {
            $irSourceLines.Add([pscustomobject]@{ Segments = @([pscustomobject]@{ Text = ([string]$irBlock.Character * $contentWidth); Color = $irBlock.Color; Bold = $false; Background = $irBlock.Background }); Block = $irBlockIndex; Offset = 0; ItemId = 'line:{0}' -f $irBlockIndex })
        }
        else {
            $irItemId = if ($irBlockIndex -lt $script:irUiLineItemIds.Count) { $script:irUiLineItemIds[$irBlockIndex] } else { 'line:{0}' -f $irBlockIndex }
            $irSourceLines.Add([pscustomobject]@{ Segments = $irBlock; Block = $irBlockIndex; Offset = 0; ItemId = $irItemId })
        }
    }
    $irWrappedContent = ConvertTo-IntunerWrappedLines -SourceLines $irSourceLines.ToArray() -Width $contentWidth
    $wrapped = $irWrappedContent.Lines
    $irWrappedItemIds = $irWrappedContent.ItemIds
    $irAnchors = $irWrappedContent.Anchors
    $script:irUiWrappedAnchors = $irAnchors.ToArray()
    $script:irUiLastContentWidth = $contentWidth
    $script:irUiLastContentHeight = $irEffectiveBodyHeight
    $pageSize = [math]::Max(1, $irEffectiveBodyHeight - 1)
    $irPageLayout = Get-IntunerScreenPageLayout -WrappedLines $wrapped -ItemIds $irWrappedItemIds -PageSize $pageSize -Anchors $irAnchors -OldAnchor $irOldAnchor -PageStartLine $script:irUiPageStartLine -PageIndex $script:irUiPageIndex
    $pageCount = $irPageLayout.Pages.Count
    $script:irUiPageCount = $pageCount
    $script:irUiPageSize = $irPageLayout.PageSize
    $script:irUiPageIndex = $irPageLayout.PageIndex
    $page = $script:irUiPageIndex
    $currentPage = $irPageLayout.Page
    $irRecordCount = $irPageLayout.RecordCount
    $script:irUiPageItemNumbers = $irPageLayout.ItemNumbers
    $script:irUiPageItemIds = $irPageLayout.ItemIds
    $script:irUiPageStartLine = $irPageLayout.StartLine
    $script:irUiPageAnchor = $irPageLayout.Anchor

    if ($layout.HasSidebar -and -not $irMainMenu) {
        $irSidebarCursor = [pscustomobject]@{ Row = 6 }
        $irSidebarLastRow = $height - 4
        $drawSidebarAction = {
            param($action)
            if ($irSidebarCursor.Row -ge $irSidebarLastRow) { return }
            $irVisibleActionKeys.Add([string]$action.Key)
            & $drawAt $irSidebarCursor.Row ($sidebarX + 2) ('[{0}]' -f $action.Key) 'Magenta' -Bold
            & $drawAt $irSidebarCursor.Row ($sidebarX + 2 + [string]$action.Key.Length + 2) ([string]$action.Text) 'White'
            $irSidebarCursor.Row++
        }
        foreach ($action in $irVisibleSidebarActions | Where-Object Group -eq 'Universal') { & $drawSidebarAction $action }
        if ($irSidebarCursor.Row -lt $irSidebarLastRow) { $irSidebarCursor.Row++ }
        foreach ($action in $irVisibleSidebarActions | Where-Object Group -eq 'Shared') { & $drawSidebarAction $action }
        if ($pageCount -gt 1) {
            foreach ($action in @(
                [pscustomobject]@{ Key = 'PgUp'; Text = 'Previous page' }
                [pscustomobject]@{ Key = 'PgDn'; Text = 'Next page' }
            )) {
                if ($irSidebarCursor.Row -ge $irSidebarLastRow) { break }
                & $drawSidebarAction $action
            }
        }
        if ($irSidebarCursor.Row -lt $irSidebarLastRow) { $irSidebarCursor.Row++ }
        foreach ($action in $irVisibleSidebarActions | Where-Object Group -eq 'View') { & $drawSidebarAction $action }
    }

    for ($offset = 0; $offset -lt [math]::Min($pageSize, $currentPage.Lines.Count); $offset++) {
        $lineIndex = $currentPage.Lines[$offset]
        & $drawSegments (5 + $offset) ($contentX + 1) $wrapped[$lineIndex] $contentWidth
    }
    for ($irActionRowIndex = 0; $irActionRowIndex -lt @($irActionRows).Count; $irActionRowIndex++) {
        & $drawSegments ($height - 4 - @($irActionRows).Count + $irActionRowIndex) ($contentX + 1) $irActionRows[$irActionRowIndex].Segments $contentWidth
    }
    if (-not [string]::IsNullOrWhiteSpace($script:irUiActivity)) {
        & $drawAt ($height - 4) ($contentX + 1) $script:irUiActivity 'Magenta' -Bold
    }
    $promptSegments = @(Get-IntunerDisplayedPrompt -Segments $script:irUiPromptSegments.ToArray() -VisibleKeys $irVisibleActionKeys.ToArray())
    if ($inputText.Length -gt 0) { $promptSegments += [pscustomobject]@{ Text = $inputText; Color = 'White'; Bold = $false } }
    & $drawSegments ($height - 4) ($contentX + 1) $promptSegments $contentWidth
    $footer = if ($pageCount -gt 1) {
        $irPageLabel = 'Page {0} of {1}' -f ($page + 1), $pageCount
        if ($currentPage.ItemNumbers.Count -gt 0) { $irPageLabel += ' | Items {0}-{1} of {2}' -f $currentPage.ItemNumbers[0], $currentPage.ItemNumbers[-1], $irRecordCount }
        $irPageLabel + ' | PgUp Previous | PgDn Next'
    }
    elseif ($irMainMenu) { 'Single page | Select a menu option | E to exit' }
    elseif ($layout.HasSidebar -and $irSidebarActions.Count -gt 0) { 'Single page | Use Sidebar actions or ESC to return' }
    else { 'Single page | ESC to return' }
    if ($pageCount -gt 1 -and -not $irMainMenu) { $footer += ' | ESC to return' }
    $irLookupSelection = (($script:irUiPromptSegments | ForEach-Object { $_.Text }) -join '') -match '^Select a (?:device|user) number: '
    if ($irLookupSelection) { $footer += ' | ENTER for new search' }
    if ($footer.Length -gt ($width - 4) -and -not $irMainMenu) {
        $footer = if ($irLookupSelection) {
            if ($pageCount -gt 1) { 'Page {0}/{1} | PgUp/PgDn | ESC | ENTER new search' -f ($page + 1), $pageCount } else { 'ESC to return | ENTER for new search' }
        } elseif ($pageCount -gt 1) { 'Page {0}/{1} | PgUp | PgDn | ESC to return' -f ($page + 1), $pageCount } else { 'ESC to return' }
    }
    $menuViews = @('Main Menu', 'Search', 'Global Search', 'Settings Catalog', 'Devices', 'Devices (only Intune-managed devices)', 'Users', 'Reports -> Report Categories', 'Reports -> Applications', 'Reports -> Devices', 'Reports -> Policies', 'Reports -> Scripts', 'Reports -> Hygiene Scanner', 'Audit Log', 'Intune News')
    $loadTime = ''
    if ($null -ne $script:irUiLastLoadDurationSeconds -and $script:irUiLastLoadView -eq $script:irUiView -and $script:irUiView -notin $menuViews) {
        $loadTime = '{0:0.##} sec' -f $script:irUiLastLoadDurationSeconds
        $footerMaximum = [math]::Max(0, $width - $loadTime.Length - 6)
        if ($footer.Length -gt $footerMaximum) { $footer = $footer.Substring(0, $footerMaximum).TrimEnd() }
    }
    & $drawAt ($height - 2) 2 $footer 'White'
    if ($loadTime) { & $drawAt ($height - 2) ($width - $loadTime.Length - 2) $loadTime 'Cyan' }
    foreach ($irFooterKey in [regex]::Matches($footer, '\b(?:PgUp|PgDn|ESC|ENTER|E)\b')) {
        & $drawAt ($height - 2) (2 + $irFooterKey.Index) $irFooterKey.Value 'Magenta' -Bold
    }
    if ($promptSegments.Count -gt 0) {
        $cursorColumn = 2 + [math]::Min($contentWidth - 1, (($promptSegments | ForEach-Object { ([string]$_.Text).Length } | Measure-Object -Sum).Sum))
        [void]$irFrame.Append(('{0}[{1};{2}H' -f $escape, ($height - 3), ($cursorColumn + 1)))
    }
    & $irFlushFrame
}

function Stop-IntunerScreen {
    <#
    .SYNOPSIS
        Returns terminal output to the shell below the INTUNER frame.
    .DESCRIPTION
        Moves to the bottom terminal row, restores normal text and cursor visibility, and leaves a blank line before the shell prompt.
    .EXAMPLE
        Stop-IntunerScreen
    .EXAMPLE
        Get-Help Stop-IntunerScreen -Full
    .NOTES
        Only releases an active view; subsequent output is no longer buffered.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_console
    #>
    if (-not $script:irUiActive) { return }
    $irHeight = [math]::Max(1, [int]$Host.UI.RawUI.WindowSize.Height)
    $irEscape = [char]27
    [Console]::Write(("{0}[0m{0}[?7h{0}[?25h{0}[{1};1H`r`n`r`n" -f $irEscape, $irHeight))
    $script:irUiActive = $false
}

function Write-Host {
    <#
    .SYNOPSIS
        Routes feature output through the active INTUNER Content pane.
    .DESCRIPTION
        Preserves the normal Write-Host behavior outside an INTUNER view and buffers styled output inside the centrally managed responsive layout.
    .PARAMETER object
        Text or objects to display.
    .PARAMETER foregroundColor
        Console color for the output.
    .PARAMETER backgroundColor
        Background color for the output.
    .PARAMETER noNewline
        Keep output on the current content line.
    .PARAMETER separator
        Text placed between values in an object collection.
    .EXAMPLE
        Write-Host 'Device lookup complete.' -ForegroundColor Green
    .EXAMPLE
        Write-Host 'Loading' -NoNewline
    .NOTES
        Internal UI adapter that keeps feature modules independent of terminal coordinates.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/write-host
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0, ValueFromPipeline = $true)][AllowNull()][object]$object,
        [ConsoleColor]$foregroundColor = [ConsoleColor]::White,
        [ConsoleColor]$backgroundColor = [ConsoleColor]::Black,
        [switch]$noNewline,
        [string]$separator = ' '
    )
    process {
        if (-not $script:irUiActive) {
            Microsoft.PowerShell.Utility\Write-Host @PSBoundParameters
            return
        }
        $text = if ($null -eq $object) { '' } elseif ($object -is [array]) { (@($object | ForEach-Object { [string]$_ }) -join $separator) } else { [string]$object }
        $text = $text -replace "\x1b\[(?:0|1)m", ''
        if (-not $script:irUiCapturingPrompt -and -not $script:irUiRenderingTable -and -not $noNewline -and $script:irUiCurrentLine.Count -eq 0 -and $text -match '^[-=]{6,}$') {
            $background = if ($PSBoundParameters.ContainsKey('backgroundColor')) { [string]$backgroundColor } else { '' }
            $script:irUiLines.Add([pscustomobject]@{ Kind = 'Separator'; Character = [string]$text[0]; Color = [string]$foregroundColor; Background = $background })
            $script:irUiItemCounter++
            $script:irUiLineItemIds.Add(('line:{0}' -f $script:irUiItemCounter))
            return
        }
        if (-not $script:irUiCapturingPrompt -and $text -match '^[-=]{6,}$') {
            $width = $Host.UI.RawUI.WindowSize.Width
            $layout = Get-IntunerLayout -Width $width -Height $Host.UI.RawUI.WindowSize.Height
            $text = ([string]$text[0]) * [math]::Max(1, $layout.ContentWidth - 2)
        }
        $bold = ([string]$object) -match '\x1b\[1m'
        $background = if ($PSBoundParameters.ContainsKey('backgroundColor')) { [string]$backgroundColor } else { '' }
        if ($script:irUiCapturingPrompt) {
            if ($text.Length -gt 0) { $script:irUiPromptSegments.Add([pscustomobject]@{ Text = $text; Color = [string]$foregroundColor; Bold = $bold; Background = $background }) }
            return
        }
        foreach ($run in [regex]::Matches($text, '[^\r\n\t]+|[\r\n\t]')) {
            $value = $run.Value
            if ($value -eq "`r") { continue }
            if ($value -eq "`n") {
                $script:irUiLines.Add($script:irUiCurrentLine.ToArray())
                $itemId = $script:irUiCurrentItemId
                if (-not $itemId) { $script:irUiItemCounter++; $itemId = 'line:{0}' -f $script:irUiItemCounter }
                $script:irUiLineItemIds.Add($itemId)
                $script:irUiCurrentLine.Clear()
                continue
            }
            if ($value -eq "`t") { $value = '    ' }
            if ($script:irUiCurrentLine.Count -gt 0 -and $script:irUiCurrentLine[$script:irUiCurrentLine.Count - 1].Color -eq [string]$foregroundColor -and $script:irUiCurrentLine[$script:irUiCurrentLine.Count - 1].Bold -eq $bold -and $script:irUiCurrentLine[$script:irUiCurrentLine.Count - 1].Background -eq $background) {
                $script:irUiCurrentLine[$script:irUiCurrentLine.Count - 1].Text += $value
            }
            else { $script:irUiCurrentLine.Add([pscustomobject]@{ Text = $value; Color = [string]$foregroundColor; Bold = $bold; Background = $background }) }
        }
        if (-not $noNewline) {
            $script:irUiLines.Add($script:irUiCurrentLine.ToArray())
            $itemId = $script:irUiCurrentItemId
            if (-not $itemId) { $script:irUiItemCounter++; $itemId = 'line:{0}' -f $script:irUiItemCounter }
            $script:irUiLineItemIds.Add($itemId)
            $script:irUiCurrentLine.Clear()
        }
    }
}
