#requires -Version 7.6

function Write-IntunerReportCount {
    <#
    .SYNOPSIS
        Prints object counts against the report's object total, with an empty-safe percentage.
    .DESCRIPTION
        Prints object counts against the report's object total, with an empty-safe percentage.
    .PARAMETER label
        Description of the metric or result row.
    .PARAMETER count
        Number of objects represented by this result row.
    .PARAMETER total
        Parent object count used as the percentage denominator; zero is handled safely.
    .PARAMETER color
        Console color for the numeric result columns.
    .PARAMETER bold
        Render the numeric result columns in bold.
    .PARAMETER activateEnter
        Allow ENTER on the corresponding native report count row to open its records.
    .EXAMPLE
        Write-IntunerReportCount -Label 'Linked apps' -Count 5 -Total 10 -Color Green
    .EXAMPLE
        Get-Help Write-IntunerReportCount -Full
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param(
        [Parameter(Mandatory)][string]$label,
        [Parameter(Mandatory)][int]$count,
        [Parameter(Mandatory)][int]$total,
        [ConsoleColor]$color = [ConsoleColor]::White,
        [switch]$bold,
        [switch]$activateEnter
    )

    $percentage = if ($total -gt 0) { 100.0 * $count / $total } else { 0.0 }
    if ($null -ne $script:irReportCountRows -and -not $script:irUiRenderingTable) {
        $script:irReportCountRows.Add([pscustomobject]@{ Label = $label; Count = $count; Total = $total; Percent = $percentage })
    }
    if ($script:irUiActive -and -not $script:irUiRenderingTable) {
        if ($script:irUiCurrentLine.Count -gt 0) { Write-Host }
        $irParameters = @{}
        foreach ($irParameter in $PSBoundParameters.Keys) { $irParameters[$irParameter] = $PSBoundParameters[$irParameter] }
        $script:irUiLineItemIds.Add(('block:{0}' -f $script:irUiLines.Count))
        $script:irUiLines.Add([pscustomobject]@{ Kind = 'Table'; Writer = 'Write-IntunerReportCount'; Parameters = $irParameters; CachedWidth = 0; CachedLines = @(); CachedLineItemIds = @() })
        return
    }
    $layout = Get-IntunerLayout -Width $Host.UI.RawUI.WindowSize.Width -Height $Host.UI.RawUI.WindowSize.Height
    $width = if ($script:irUiRenderingTable) { $script:irUiTableWidth } else { $layout.ContentWidth - 2 }
    $labelWidth = [math]::Max(8, $width - 26)
    $displayLabel = if ($label.Length -gt $labelWidth) { $label.Substring(0, [math]::Max(1, $labelWidth - 3)).TrimEnd() + '...' } else { $label }
    $labelFormat = '{0,-' + $labelWidth + '} '
    $formattedLabel = $labelFormat -f $displayLabel
    if ($formattedLabel -match '^\[([1-3])\]') {
        Write-IntunerBold -Text $Matches[0] -ForegroundColor Magenta -NoNewline
        Write-Host $formattedLabel.Substring($Matches[0].Length) -ForegroundColor White -NoNewline
    }
    else { Write-Host $formattedLabel -ForegroundColor White -NoNewline }
    $values = '{0,10} {1,13:N2}%' -f $count, $percentage
    if ($bold) { Write-IntunerBold -Text $values -ForegroundColor $color }
    else { Write-Host $values -ForegroundColor $color }
}

function Write-IntunerCountHeader {
    <#
    .SYNOPSIS
        Displays a responsive count-table header.
    .DESCRIPTION
        Displays Result, Count, and % headings aligned with report count rows.
    .PARAMETER itemName
        Object type retained for compatibility with existing report callers.
    .PARAMETER shortPercent
        Retained for compatibility; the percentage heading is always %.
    .EXAMPLE
        Write-IntunerCountHeader -ItemName 'apps'

        Displays the standard count-table header.
    .EXAMPLE
        Get-Help Write-IntunerCountHeader -Full

        Displays help for the count-table header.
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([Parameter(Mandatory)][string]$itemName, [switch]$shortPercent)

    if ($script:irUiActive -and -not $script:irUiRenderingTable) {
        if ($script:irUiCurrentLine.Count -gt 0) { Write-Host }
        $script:irUiLineItemIds.Add(('block:{0}' -f $script:irUiLines.Count))
        $script:irUiLines.Add([pscustomobject]@{ Kind = 'Table'; Writer = 'Write-IntunerCountHeader'; Parameters = @{ ItemName = $itemName; ShortPercent = $shortPercent }; CachedWidth = 0; CachedLines = @(); CachedLineItemIds = @() })
        return
    }
    $layout = Get-IntunerLayout -Width $Host.UI.RawUI.WindowSize.Width -Height $Host.UI.RawUI.WindowSize.Height
    $width = if ($script:irUiRenderingTable) { $script:irUiTableWidth } else { [math]::Max(20, $layout.ContentWidth - 2) }
    $labelWidth = [math]::Max(8, $width - 26)
    $headerFormat = '{0,-' + $labelWidth + '} {1,10} {2,14}'
    Write-IntunerBold -Text ($headerFormat -f 'Result', 'Count', '%') -ForegroundColor Cyan
    Write-Host ('-' * $width) -ForegroundColor Cyan
}

function Write-IntunerSearchMatch {
        <#
        .SYNOPSIS
            Shows user results with the searched text highlighted in names and UPNs.
        .DESCRIPTION
            Prints Number, Name, UPN and State columns, reserving more space for UPN than Name. Colors literal case-insensitive matches in names and UPNs green; enabled states stay white, while disabled or unknown states are yellow.
        .PARAMETER rows
            Numbered user records containing Name, UPN and State fields.
        .PARAMETER searchTerm
            Text highlighted in each displayed name and UPN.
        .EXAMPLE
            Write-IntunerSearchMatch -Rows $users -SearchTerm 'florian'
        .EXAMPLE
            Get-Help Write-IntunerSearchMatch -Full
        .NOTES
            PowerShell 7.6 or newer. Internal helper in the INTUNER application.
        .LINK
            https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
        #>
        param([Parameter(Mandatory)][object[]]$rows, [Parameter(Mandatory)][string]$searchTerm)

        if ($script:irUiActive -and -not $script:irUiRenderingTable) {
            if ($script:irUiCurrentLine.Count -gt 0) { Write-Host }
            $script:irUiLineItemIds.Add(('block:{0}' -f $script:irUiLines.Count))
            $script:irUiLines.Add([pscustomobject]@{ Kind = 'Table'; Writer = 'Write-IntunerSearchMatch'; Parameters = @{ Rows = @($rows); SearchTerm = $searchTerm }; CachedWidth = 0; CachedLines = @(); CachedLineItemIds = @() })
            return
        }
        if ($script:irUiRenderingTable) { $script:irUiCurrentItemId = ('{0}:record:0' -f $script:irUiTableRecordPrefix) }
        $searchPattern = [regex]::Escape($searchTerm)
        $writeHighlighted = {
                param([string]$text)
                $offset = 0
                foreach ($match in [regex]::Matches($text, $searchPattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
                        if ($match.Index -gt $offset) { Write-Host $text.Substring($offset, $match.Index - $offset) -ForegroundColor White -NoNewline }
                        Write-Host $match.Value -ForegroundColor Green -NoNewline
                        $offset = $match.Index + $match.Length
                }
                Write-Host $text.Substring($offset) -ForegroundColor White -NoNewline
        }

        $layout = Get-IntunerLayout -Width $Host.UI.RawUI.WindowSize.Width -Height $Host.UI.RawUI.WindowSize.Height
        $contentWidth = if ($script:irUiRenderingTable) { $script:irUiTableWidth } else { [math]::Max(20, $layout.ContentWidth - 2) }
        $nameWidth = [math]::Max(10, [int][math]::Floor(($contentWidth - 17) * 0.4))
        $upnWidth = [math]::Max(10, $contentWidth - 17 - $nameWidth)
        $headerFormat = '{0,-6} {1,-' + $nameWidth + '} {2,-' + $upnWidth + '} {3,-8}'
        Write-IntunerBold -Text ($headerFormat -f 'Number', 'Name', 'UPN', 'State') -ForegroundColor Cyan
        Write-Host ('-' * ($layout.ContentWidth - 2)) -ForegroundColor Cyan
        $rowIndex = 0
        foreach ($row in $rows) {
            if ($script:irUiRenderingTable) { $script:irUiCurrentItemId = ('{0}:record:{1}' -f $script:irUiTableRecordPrefix, $rowIndex) }
                $name = [string]$row.Name
                $upn = [string]$row.UPN
                if ($name.Length -gt $nameWidth) { $name = $name.Substring(0, [math]::Max(1, $nameWidth - 3)) + '...' }
                if ($upn.Length -gt $upnWidth) { $upn = $upn.Substring(0, [math]::Max(1, $upnWidth - 3)) + '...' }
                Write-Host ('{0,-6} ' -f $row.Number) -ForegroundColor White -NoNewline
                & $writeHighlighted $name
                if ($name.Length -lt $nameWidth) { Write-Host (' ' * ($nameWidth - $name.Length)) -NoNewline }
                Write-Host ' ' -NoNewline
                & $writeHighlighted $upn
                if ($upn.Length -lt $upnWidth) { Write-Host (' ' * ($upnWidth - $upn.Length)) -NoNewline }
                Write-Host ' ' -NoNewline
                $irStateText = if ($row.State -in @('enabled', 'disabled')) { [string]$row.State } else { 'unknown' }
                Write-Host $irStateText -ForegroundColor $(if ($irStateText -eq 'enabled') { 'White' } else { 'Yellow' })
            $rowIndex++
        }
}

function Write-IntunerTable {
    <#
    .SYNOPSIS
        Formats detailed report records with wrapping so long app names and filters stay visible.
    .DESCRIPTION
        Formats detailed report records with wrapping. Windows compliance setting tables give the setting name the remaining width after reserving space for the count and platform.
    .PARAMETER rows
        Report records displayed as a wrapped column-based table.
    .PARAMETER property
        Record properties to display, in column order.
    .PARAMETER boldFirstRow
        Render the first data row in bold, for a report baseline.
        .PARAMETER colorCompliance
        Color only compliant/noncompliant cells in the Compliance column.
        .PARAMETER highlightFalseValue
            Display user account status as a padded black-on-green or black-on-red badge.
    .PARAMETER searchTerm
        Literal case-insensitive substring to highlight in green in result rows.
    .PARAMETER searchTerms
        Individual search terms for native result highlighting.
    .PARAMETER searchWildcard
        Treat * as a wildcard in the highlighted search term.
    .PARAMETER colorResult
        Color successful Result cells green, known failures red, and other nonempty results yellow.
    .PARAMETER colorManagement
        Highlight non-Intune Management cells in yellow.
    .PARAMETER colorAppState
        Color reported app installation states without treating unknown states as success.
    .PARAMETER linkColumn
        Name of the displayed column whose cells open the corresponding link.
    .PARAMETER linkUrls
        URLs aligned with the supplied rows for the clickable column.
    .PARAMETER tabTitle
        Optional stable native tab name for this table.
    .PARAMETER emptyMessage
        Text shown in an empty native table.
    .PARAMETER activateEnter
        Allow ENTER on a selected native table row to open its related records.
    .EXAMPLE
        Write-IntunerTable -Rows @([pscustomobject]@{ Application = 'Example'; Failed = 0 }) -Property @('Application', 'Failed')

        Displays an application and its failure count.
    .EXAMPLE
        Get-Help Write-IntunerTable -Full

        Displays help for the shared table renderer.
    .NOTES
        PowerShell 7.6 or newer. Internal helper in the INTUNER application.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
    #>
    param([AllowEmptyCollection()][object[]]$rows = @(), [Parameter(Mandatory)][string[]]$property, [switch]$boldFirstRow, [switch]$colorCompliance, [switch]$highlightFalseValue, [string]$searchTerm, [switch]$colorResult, [switch]$colorManagement, [switch]$searchWildcard, [switch]$colorAppState, [string]$linkColumn, [AllowEmptyCollection()][string[]]$linkUrls, [string]$tabTitle, [string]$emptyMessage = 'No results', [string[]]$searchTerms, [switch]$activateEnter)

    if ($rows.Count -eq 0 -and -not ($tabTitle -and $script:irUiActive -and -not $script:irUiRenderingTable)) { Write-Host $emptyMessage -ForegroundColor White; return }
    if ($linkColumn -and $linkColumn -notin $property) { throw 'The clickable column must be included in the displayed properties.' }
    if ($null -ne $linkUrls -and $linkUrls.Count -ne $rows.Count) { throw 'Clickable URLs must match the number of displayed rows.' }
    if ($rows.Count -gt 0 -and $null -ne $script:irReportTables -and -not $script:irUiRenderingTable) {
        $script:irReportTables.Add([pscustomobject]@{
            Rows = @($rows | Select-Object -Property $property)
            Property = @($property)
        })
    }
    if ($script:irUiActive -and -not $script:irUiRenderingTable) {
        if ($script:irUiCurrentLine.Count -gt 0) { Write-Host }
        $irParameters = @{}
        foreach ($irParameter in $PSBoundParameters.Keys) { $irParameters[$irParameter] = $PSBoundParameters[$irParameter] }
        $script:irUiLineItemIds.Add(('block:{0}' -f $script:irUiLines.Count))
        $irParameters['rows'] = @($rows)
        $irParameters['property'] = @($property)
        $script:irUiLines.Add([pscustomobject]@{ Kind = 'Table'; Writer = 'Write-IntunerTable'; Parameters = $irParameters; CachedWidth = 0; CachedLines = @(); CachedLineItemIds = @() })
        return
    }
    $layout = Get-IntunerLayout -Width $Host.UI.RawUI.WindowSize.Width -Height $Host.UI.RawUI.WindowSize.Height
    $width = if ($script:irUiRenderingTable) { $script:irUiTableWidth } else { [math]::Max(20, $layout.ContentWidth - 2) }
    # Explicit widths prevent Format-Table from dropping the last columns in narrow consoles.
    $irComplianceSettingLayout = ($property -join '|') -eq 'Setting|Devices|Platform'
    $minimumWidths = @($property | ForEach-Object { if ($irComplianceSettingLayout -and $_ -eq 'Platform') { 17 } elseif ($colorCompliance -and $_ -ieq 'Compliance') { 13 } elseif ($colorResult -and $_ -eq 'Result') { 10 } elseif ($_ -eq 'Last Sync') { 16 } else { [math]::Max(6, $_.Length) } })
    $irPolicyLayout = $property -contains 'Policy' -and $property -contains 'NonCompliantDevices' -and $property -contains 'PercentOfPlatform'
    $weights = @($property | ForEach-Object { if ($irComplianceSettingLayout) { if ($_ -eq 'Setting') { 1 } else { 0 } } elseif ($irPolicyLayout) { if ($_ -eq 'Policy') { 1 } else { 0 } } elseif ($_ -eq 'Number') { 0 } elseif ($_ -in @('Name', 'Application', 'Target', 'Filter', 'Errors')) { 3 } else { 1 } })
    while ($property.Count -gt 2 -and (($minimumWidths | Measure-Object -Sum).Sum + 2 * ($property.Count - 1)) -gt $width) {
        $property = @($property | Select-Object -First ($property.Count - 1))
        $minimumWidths = @($minimumWidths | Select-Object -First $property.Count)
        $weights = @($weights | Select-Object -First $property.Count)
    }
    $remainingWidth = [math]::Max(0, $width - 2 * $property.Count - ($minimumWidths | Measure-Object -Sum).Sum)
    $totalWeight = ($weights | Measure-Object -Sum).Sum
    $columns = for ($index = 0; $index -lt $property.Count; $index++) {
        $irColumn = @{ Label = $property[$index]; Expression = $property[$index]; Width = $minimumWidths[$index] + [int][math]::Floor($remainingWidth * $weights[$index] / $totalWeight) }
        if ($property[$index] -eq 'Number') { $irColumn.Alignment = 'Left' }
        $irColumn
    }
    do {
        $irMarker = '~' + [guid]::NewGuid().ToString('N').Substring(0, 4) + '~'
        $irMarkerExists = ($property -join ' ').Contains($irMarker)
        foreach ($row in $rows) {
            foreach ($name in $property) {
                if (([string]$row.$name).Contains($irMarker)) { $irMarkerExists = $true; break }
            }
            if ($irMarkerExists) { break }
        }
    } while ($irMarkerExists)
    $irMarkerFields = @{}
    foreach ($name in $property) { $irMarkerFields[$name] = $null }
    $irMarkerFields[$property[0]] = $irMarker
    $irMarkerRow = [pscustomobject]$irMarkerFields
    $tableOutput = (& { foreach ($row in $rows) { $row; $irMarkerRow } } | Format-Table -Property $columns -Wrap | Out-String -Width $width).TrimEnd()
    $tableLines = [System.Collections.Generic.List[string]]::new()
    $irLineRowIndexes = [System.Collections.Generic.List[int]]::new()
    $irRowIndex = 0
    foreach ($line in ($tableOutput -split '\r?\n')) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line.Trim() -ceq $irMarker) { $irRowIndex++; continue }
        $tableLines.Add($line)
        $irLineRowIndexes.Add([math]::Min($irRowIndex, $rows.Count - 1))
    }
    if ($irRowIndex -ne $rows.Count) { throw 'Could not identify all formatted table records.' }
    if ($script:irUiRenderingTable) { $script:irUiCurrentItemId = ('{0}:record:0' -f $script:irUiTableRecordPrefix) }
    Write-IntunerBold -Text $tableLines[0] -ForegroundColor Cyan
    if ($tableLines.Count -gt 1) {
        Write-Host $tableLines[1] -ForegroundColor Cyan
    }
    $complianceIndex = -1
    for ($index = 0; $index -lt $property.Count; $index++) {
        if ($property[$index] -ieq 'Compliance') { $complianceIndex = $index; break }
    }
    $complianceStart = if ($colorCompliance -and $complianceIndex -ge 0) { $tableLines[0].IndexOf('Compliance', [StringComparison]::OrdinalIgnoreCase) } else { -1 }
    $resultIndex = [array]::IndexOf($property, 'Result')
    $resultStart = if ($colorResult -and $resultIndex -ge 0) { $tableLines[0].IndexOf('Result') } else { -1 }
    $managementIndex = [array]::IndexOf($property, 'Management')
    $managementStart = if ($colorManagement -and $managementIndex -ge 0) { $tableLines[0].IndexOf('Management') } else { -1 }
    $appStateIndex = [array]::IndexOf($property, 'State')
    $appStateStart = if ($colorAppState -and $appStateIndex -ge 0) { $tableLines[0].IndexOf('State') } else { -1 }
    for ($lineIndex = 2; $lineIndex -lt $tableLines.Count; $lineIndex++) {
        if ($script:irUiRenderingTable) {
            $rowIndex = if ($lineIndex -lt $irLineRowIndexes.Count) { $irLineRowIndexes[$lineIndex] } else { $rows.Count - 1 }
            $script:irUiCurrentItemId = ('{0}:record:{1}' -f $script:irUiTableRecordPrefix, $rowIndex)
        }
        if ($resultStart -ge 0 -and $tableLines[$lineIndex].Length -gt $resultStart) {
            $cellLength = [math]::Min($columns[$resultIndex].Width, $tableLines[$lineIndex].Length - $resultStart)
            $cell = $tableLines[$lineIndex].Substring($resultStart, $cellLength)
            $rowIndex = if ($lineIndex -lt $irLineRowIndexes.Count) { $irLineRowIndexes[$lineIndex] } else { $rows.Count - 1 }
            $result = ([string]$rows[$rowIndex].Result).Trim()
            $cellColor = if (-not $cell.Trim()) { 'White' } elseif ($result -ieq 'success') { 'Green' } elseif ($result -match '(?i)fail|error|denied|blocked|cancel') { 'Red' } else { 'Yellow' }
            Write-Host $tableLines[$lineIndex].Substring(0, $resultStart) -ForegroundColor White -NoNewline
            Write-Host $cell -ForegroundColor $cellColor -NoNewline
            Write-Host $tableLines[$lineIndex].Substring($resultStart + $cellLength) -ForegroundColor White
            continue
        }
        if ($appStateStart -ge 0 -and $tableLines[$lineIndex].Length -gt $appStateStart) {
            $rowIndex = if ($lineIndex -lt $irLineRowIndexes.Count) { $irLineRowIndexes[$lineIndex] } else { $rows.Count - 1 }
            $states = @(([string]$rows[$rowIndex].State) -split ',\s*')
            $cellColor = if (@($states | Where-Object { $_ -in @('failed', 'uninstallFailed') }).Count) { 'Red' } elseif ($states.Count -eq 1 -and $states[0] -eq 'installed') { 'Green' } else { 'Yellow' }
            $cellLength = [math]::Min($columns[$appStateIndex].Width, $tableLines[$lineIndex].Length - $appStateStart)
            Write-Host $tableLines[$lineIndex].Substring(0, $appStateStart) -ForegroundColor White -NoNewline
            Write-Host $tableLines[$lineIndex].Substring($appStateStart, $cellLength) -ForegroundColor $cellColor -NoNewline
            Write-Host $tableLines[$lineIndex].Substring($appStateStart + $cellLength) -ForegroundColor White
            continue
        }
        if (-not [string]::IsNullOrWhiteSpace($searchTerm) -and (-not $searchWildcard -or $searchTerm -notmatch '^\*+$')) {
            $irOffset = 0
            $irHighlightPattern = [regex]::Escape($searchTerm.Trim())
            if ($searchWildcard) { $irHighlightPattern = $irHighlightPattern.Replace('\*', '.*?') }
            foreach ($irMatch in [regex]::Matches($tableLines[$lineIndex], $irHighlightPattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
                Write-Host $tableLines[$lineIndex].Substring($irOffset, $irMatch.Index - $irOffset) -ForegroundColor White -NoNewline
                Write-Host $irMatch.Value -ForegroundColor Green -NoNewline
                $irOffset = $irMatch.Index + $irMatch.Length
            }
            Write-Host $tableLines[$lineIndex].Substring($irOffset) -ForegroundColor White
            continue
        }
        $lineOffset = 0
        if ($managementStart -ge 0 -and $tableLines[$lineIndex].Length -gt $managementStart) {
            $cellLength = [math]::Min($columns[$managementIndex].Width, $tableLines[$lineIndex].Length - $managementStart)
            $cell = $tableLines[$lineIndex].Substring($managementStart, $cellLength)
            $cellColor = if ($cell.Trim() -and $cell.Trim() -ine 'Intune') { 'Yellow' } else { 'White' }
            Write-Host $tableLines[$lineIndex].Substring(0, $managementStart) -ForegroundColor White -NoNewline
            Write-Host $cell -ForegroundColor $cellColor -NoNewline
            $lineOffset = $managementStart + $cellLength
        }
        if ($complianceStart -ge $lineOffset -and $complianceStart -ge 0 -and $tableLines[$lineIndex].Length -gt $complianceStart) {
            $cellLength = [math]::Min($columns[$complianceIndex].Width, $tableLines[$lineIndex].Length - $complianceStart)
            $cell = $tableLines[$lineIndex].Substring($complianceStart, $cellLength)
            $state = $cell.Trim() -replace '[\s-]', ''
            $cellColor = if ($state -ieq 'compliant') { 'Green' } elseif ($state -ieq 'noncompliant') { 'Red' } else { 'White' }
            Write-Host $tableLines[$lineIndex].Substring($lineOffset, $complianceStart - $lineOffset) -ForegroundColor White -NoNewline
            Write-Host $cell -ForegroundColor $cellColor -NoNewline
            Write-Host $tableLines[$lineIndex].Substring($complianceStart + $cellLength) -ForegroundColor White
            continue
        }
        if ($lineOffset -gt 0) { Write-Host $tableLines[$lineIndex].Substring($lineOffset) -ForegroundColor White; continue }
        $isAccountEnabledRow = $highlightFalseValue -and $tableLines[$lineIndex] -match '^\s*Account enabled\s+'
        $statusMatch = if ($isAccountEnabledRow) { [regex]::Match($tableLines[$lineIndex], '(?i)\b(?:True|False)\b') }
        if ($statusMatch.Success) {
            $badgeColor = if ($statusMatch.Value -ieq 'True') { 'Green' } else { 'Red' }
            Write-Host $tableLines[$lineIndex].Substring(0, $statusMatch.Index) -ForegroundColor White -NoNewline
            Write-Host (' {0} ' -f $statusMatch.Value) -ForegroundColor Black -BackgroundColor $badgeColor -NoNewline
            Write-Host $tableLines[$lineIndex].Substring($statusMatch.Index + $statusMatch.Length) -ForegroundColor White
            continue
        }
        if ($boldFirstRow -and $lineIndex -eq 2) { Write-IntunerBold -Text $tableLines[$lineIndex] -ForegroundColor White }
        else { Write-Host $tableLines[$lineIndex] -ForegroundColor White }
    }
}

function Export-IntunerReportCsv {
    <#
    .SYNOPSIS
        Exports the structured tables from the current report as UTF-8 CSV files.
    .DESCRIPTION
        Writes each report table directly to the user's Downloads folder, or to a supplied directory. Formula-like text is prefixed with an apostrophe in the CSV; the original report data is unchanged.
    .PARAMETER tables
        Structured report tables containing Rows and Property values.
    .PARAMETER view
        Report breadcrumb used to name the exported files.
    .PARAMETER exportDirectory
        Optional output directory; defaults to the user's configured Downloads folder.
    .EXAMPLE
        Export-IntunerReportCsv -Tables $tables -View 'Reports -> Devices'
    .EXAMPLE
        Get-Help Export-IntunerReportCsv -Full
    .NOTES
        Uses UTF-8 CSV output and does not overwrite existing files.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/export-csv
    #>
    param(
        [Parameter(Mandatory)][object[]]$tables,
        [Parameter(Mandatory)][string]$view,
        [string]$exportDirectory
    )

    if ([string]::IsNullOrWhiteSpace($exportDirectory)) {
        $irDownloadsPath = Get-ItemPropertyValue -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -Name '{374DE290-123F-4565-9164-39C4925E467B}' -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($irDownloadsPath)) { throw 'The current user Downloads folder could not be resolved.' }
        $exportDirectory = [Environment]::ExpandEnvironmentVariables($irDownloadsPath)
    }
    [void][System.IO.Directory]::CreateDirectory($exportDirectory)
    $viewName = ($view -replace '^Reports\s*->\s*', '') -replace '[^A-Za-z0-9]+', '-'
    $viewName = $viewName.Trim('-')
    if ([string]::IsNullOrWhiteSpace($viewName)) { $viewName = 'Report' }
    if ($viewName.Length -gt 80) { $viewName = $viewName.Substring(0, 80).TrimEnd('-') }
    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmssfff'
    $exportedPaths = [System.Collections.Generic.List[string]]::new()
    for ($index = 0; $index -lt $tables.Count; $index++) {
        $table = $tables[$index]
        $rows = @($table.Rows)
        $property = @($table.Property)
        if ($rows.Count -eq 0 -or $property.Count -eq 0) { continue }
        $baseName = 'Intuner_{0}_{1}' -f $viewName, $timestamp
        if ($tables.Count -gt 1) { $baseName += '_{0:D2}' -f ($index + 1) }
        $path = Join-Path $exportDirectory ($baseName + '.csv')
        $suffix = 1
        while (Test-Path -LiteralPath $path) {
            $path = Join-Path $exportDirectory ('{0}_{1}.csv' -f $baseName, $suffix)
            $suffix++
        }
        $irCsvParameters = @{ Path = $path; Encoding = 'UTF8'; NoClobber = $true; ErrorAction = 'Stop' }
        $exportRows = foreach ($row in $rows) {
            $exportRow = [ordered]@{}
            foreach ($column in $property) {
                $value = $row.$column
                if ($value -is [string] -and $value -match '^(?:[\s\uFEFF]*[=+\-@\uFF1D\uFF0B\uFF0D\uFF20]|[\t\r\n])') { $value = "'" + $value }
                $exportRow[$column] = $value
            }
            [pscustomobject]$exportRow
        }
        $exportRows | Export-Csv @irCsvParameters
        $exportedPaths.Add($path)
    }
    $exportedPaths.ToArray()
}

function Invoke-IntunerReportCsvExport {
    <#
    .SYNOPSIS
        Exports report tables and displays the result before restoring the report.
    .DESCRIPTION
        Shows saved paths or an export error in a separate standard view, keeping messages visible even when the report has multiple pages.
    .PARAMETER tables
        Structured report tables to export.
    .PARAMETER view
        Report breadcrumb used for the export name and result view.
    .EXAMPLE
        Invoke-IntunerReportCsvExport -Tables $tables -View 'Reports -> Devices'
    .EXAMPLE
        Get-Help Invoke-IntunerReportCsvExport -Full
    .NOTES
        Restores the report's buffered content, actions and pagination on return.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/export-csv
    #>
    param([Parameter(Mandatory)][object[]]$tables, [Parameter(Mandatory)][string]$view)

    $irSavedUi = @{}
    foreach ($irVariable in @(Get-Variable -Name 'irUi*' -Scope Script)) { $irSavedUi[$irVariable.Name] = $irVariable.Value }
    try {
        Show-IntunerHeader -View ('{0} -> CSV export' -f $view)
        try {
            $irPaths = @(Export-IntunerReportCsv -Tables $tables -View $view)
            if ($irPaths.Count -eq 0) { throw 'No report rows were available to export.' }
            Write-Host ('CSV export complete: {0} file(s).' -f $irPaths.Count) -ForegroundColor Green
            Write-Host 'Formula-like text is prefixed with an apostrophe in CSV; original report data is unchanged.' -ForegroundColor Yellow
            Write-Host 'Spreadsheet software may remove this protection when saving and reopening CSV files.' -ForegroundColor Yellow
            foreach ($irPath in $irPaths) {
                Write-Host
                Write-Host $irPath -ForegroundColor White
                try {
                    [void](Show-IntunerDesktopNotification -Section CsvExport -Message $irPath)
                }
                catch {
                    Write-Host ('Desktop notification could not be shown: {0}' -f $_.Exception.Message) -ForegroundColor Yellow
                }
            }
        }
        catch { Write-Host ('CSV export failed: {0}' -f $_.Exception.Message) -ForegroundColor Red }
        do { $irChoice = Read-IntunerInput -Prompt 'Press ENTER to return to the report: ' -SingleKey } until ($irChoice -in @('', 'ESC'))
    }
    finally { foreach ($irName in $irSavedUi.Keys) { Set-Variable -Name $irName -Scope Script -Value $irSavedUi[$irName] } }
}
