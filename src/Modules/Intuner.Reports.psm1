#requires -Version 5.1

# BRWI edits: add the Windows app update report to Application Reports.

# Intune reports and report presentation.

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
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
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

function Show-DeviceReportsMenu {
	<#
	.SYNOPSIS
	    Routes numbered report selections and ESC/0 back to the main menu.
	.DESCRIPTION
	    Routes numbered report selections and ESC/0 back to the main menu. Menu keys are bold and magenta. Category menus return with ENTER or ESC; the main menu exits with E.
	.EXAMPLE
	    Show-DeviceReportsMenu
	.EXAMPLE
	    Get-Help Show-DeviceReportsMenu -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	while ($true) {
			Show-IntunerHeader -View 'Reports -> Device Reports'
		Write-IntunerMenuOption -Key '1' -Text 'Device Compliance'

		Write-IntunerMenuOption -Key '2' -Text 'OS Versions'

		Write-IntunerMenuOption -Key '3' -Text 'Hardware Models'

		Write-IntunerMenuOption -Key '4' -Text 'Device Sync Age'

		Write-IntunerMenuOption -Key '5' -Text 'Enrollment-Age'

		Write-IntunerMenuOption -Key '6' -Text 'Duplicated Devices'

		Write-IntunerMenuOption -Key '7' -Text 'Battery - Windows only (slow)'

		Write-IntunerMenuOption -Key '8' -Text 'Primary User - Windows Only'

		Write-Host
		$choice = Read-IntunerInput -Prompt 'Select an option: ' -SingleKey

		switch ($choice) {
			'1' { Invoke-IntunerReport -Action { Show-DeviceComplianceReport } }
			'2' { Invoke-IntunerReport -Action { Show-OsVersionsReport } }
			'3' { Invoke-IntunerReport -Action { Show-HardwareModelsReport } }
			'4' { Invoke-IntunerReport -Action { Show-DeviceSyncAgeReport } }
			'5' { Invoke-IntunerReport -Action { Show-DeviceLifecycleReport } }
			'6' { Invoke-IntunerReport -Action { Show-DuplicatedDevicesReport } }
			'7' { Invoke-IntunerReport -Action { Show-WindowsBatteryReport } }
			'8' { Invoke-IntunerReport -Action { Show-WindowsPrimaryUserReport } }
			{ $_ -in @('', '0', 'ESC') } { return }
			default { Write-Host 'Invalid menu selection.' -ForegroundColor Yellow }
		}
	}
}

function Show-PolicyReportsMenu {
	<#
	.SYNOPSIS
	    Provides a separate menu for configuration-policy reporting.
	.DESCRIPTION
	    Provides a separate menu for configuration-policy reporting. Menu keys are bold and magenta. Category menus return with ENTER or ESC; the main menu exits with E.
	.EXAMPLE
	    Show-PolicyReportsMenu
	.EXAMPLE
	    Get-Help Show-PolicyReportsMenu -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	while ($true) {
			Show-IntunerHeader -View 'Reports -> Policy Reports'
		Write-IntunerMenuOption -Key '1' -Text 'Compliance policies'

		Write-Host
		$choice = Read-IntunerInput -Prompt 'Select an option: ' -SingleKey

		switch ($choice) {
			'1' { Invoke-IntunerReport -Action { Show-CompliancePoliciesReport } }
			{ $_ -in @('', '0', 'ESC') } { return }
			default { Write-Host 'Invalid menu selection.' -ForegroundColor Yellow }
		}
	}
}

function Show-ScriptReportsMenu {
	<#
	.SYNOPSIS
	    Keeps script and remediation reports separate from configuration policies.
	.DESCRIPTION
	    Keeps script and remediation reports separate from configuration policies. Menu keys are bold and magenta. Category menus return with ENTER or ESC; the main menu exits with E.
	.EXAMPLE
	    Show-ScriptReportsMenu
	.EXAMPLE
	    Get-Help Show-ScriptReportsMenu -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	while ($true) {
			Show-IntunerHeader -View 'Reports -> Script Reports'
		Write-IntunerMenuOption -Key '1' -Text 'Remediations Overview - Windows only'
		Write-IntunerMenuOption -Key '2' -Text 'Remediations - Failures - Windows only'
		Write-IntunerMenuOption -Key '3' -Text 'Platform Scripts Overview - Windows only'
		$choice = Read-IntunerInput -Prompt 'Select an option: ' -SingleKey
		switch ($choice) {
			'1' { Invoke-IntunerReport -Action { Show-RemediationsOverviewReport } }
			'2' { Invoke-IntunerReport -Action { Show-RemediationFailuresReport } }
			'3' { Invoke-IntunerReport -Action { Show-PlatformScriptsOverviewReport } }
			{ $_ -in @('', '0', 'ESC') } { return }
		}
	}
}

function Show-ReportCategoriesMenu {
	<#
	.SYNOPSIS
	    Offers report categories in the prescribed order.
	.DESCRIPTION
	    Offers report categories in the prescribed order. Menu keys are bold and magenta. Category menus return with ENTER or ESC; the main menu exits with E.
	.EXAMPLE
	    Show-ReportCategoriesMenu
	.EXAMPLE
	    Get-Help Show-ReportCategoriesMenu -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	while ($true) {
			Show-IntunerHeader -View 'Reports -> Report Categories'
		Write-IntunerMenuOption -Key '1' -Text 'Intune Operational Overview'
		Write-IntunerMenuOption -Key '2' -Text 'Application Reports'
		Write-IntunerMenuOption -Key '3' -Text 'Device Reports'
		Write-IntunerMenuOption -Key '4' -Text 'Policy Reports'
		Write-IntunerMenuOption -Key '5' -Text 'Script Reports'
		Write-Host
		Write-Host
		$choice = Read-IntunerInput -Prompt 'Select a category: ' -SingleKey
		switch ($choice) {
			'1' { Invoke-IntunerReport -Action { Show-IntunerOperationalOverview } }
			'2' { Show-AppReportsMenu }
			'3' { Show-DeviceReportsMenu }
			'4' { Show-PolicyReportsMenu }
			'5' { Show-ScriptReportsMenu }
			{ $_ -in @('', 'ESC') } { return }
		}
	}
}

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
	.EXAMPLE
	    Write-IntunerReportCount -Label 'Linked apps' -Count 5 -Total 10 -Color Green
	.EXAMPLE
	    Get-Help Write-IntunerReportCount -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	param(
		[Parameter(Mandatory)][string]$label,
		[Parameter(Mandatory)][int]$count,
		[Parameter(Mandatory)][int]$total,
		[ConsoleColor]$color = [ConsoleColor]::White,
		[switch]$bold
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

function Write-IntunerReportRow {
	<#
	.SYNOPSIS
	    Writes a report row with styling confined to its metric columns.
	.DESCRIPTION
	    Writes descriptive labels and suffixes in white while applying severity and bold styling only to metric columns.
	.PARAMETER label
	    Left-hand descriptive columns for the row.
	.PARAMETER values
	    Formatted numeric columns for the row.
	.PARAMETER suffix
	    Optional descriptive column after the metrics.
	.PARAMETER color
	    Console color for the metric columns.
	.PARAMETER bold
	    Render the metric columns in bold.
	.EXAMPLE
	    Write-IntunerReportRow -Label 'Windows`tOverall devices`t' -Values '100`t100.00%' -Color Cyan -Bold
	.EXAMPLE
	    Get-Help Write-IntunerReportRow -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	param(
		[Parameter(Mandatory)][string]$label,
		[Parameter(Mandatory)][string]$values,
		[string]$suffix = '',
		[ConsoleColor]$color = [ConsoleColor]::White,
		[switch]$bold
	)

	Write-Host $label -ForegroundColor White -NoNewline
	if ($bold) { Write-IntunerBold -Text $values -ForegroundColor $color -NoNewline }
	else { Write-Host $values -ForegroundColor $color -NoNewline }
	if ([string]::IsNullOrEmpty($suffix)) { Write-Host }
	else { Write-Host $suffix -ForegroundColor White }
}

function Write-IntunerCountHeader {
	<#
	.SYNOPSIS
	    Labels the count columns with their actual object denominator, not the device baseline.
	.DESCRIPTION
	    Labels the count columns with their actual object denominator, not the device baseline.
	.PARAMETER itemName
	    Object type used to label the percentage column.
	.EXAMPLE
	    Write-IntunerCountHeader -ItemName 'apps'
	.EXAMPLE
	    Get-Help Write-IntunerCountHeader -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	param([Parameter(Mandatory)][string]$itemName)

	if ($script:irUiActive -and -not $script:irUiRenderingTable) {
		if ($script:irUiCurrentLine.Count -gt 0) { Write-Host }
		$script:irUiLineItemIds.Add(('block:{0}' -f $script:irUiLines.Count))
		$script:irUiLines.Add([pscustomobject]@{ Kind = 'Table'; Writer = 'Write-IntunerCountHeader'; Parameters = @{ ItemName = $itemName }; CachedWidth = 0; CachedLines = @(); CachedLineItemIds = @() })
		return
	}
	$layout = Get-IntunerLayout -Width $Host.UI.RawUI.WindowSize.Width -Height $Host.UI.RawUI.WindowSize.Height
	$width = if ($script:irUiRenderingTable) { $script:irUiTableWidth } else { [math]::Max(20, $layout.ContentWidth - 2) }
	$labelWidth = [math]::Max(8, $width - 26)
	$headerFormat = '{0,-' + $labelWidth + '} {1,10} {2,14}'
	Write-IntunerBold -Text ($headerFormat -f 'Result', 'Count', ('% of {0}' -f $itemName)) -ForegroundColor Cyan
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
			PowerShell 5.1 or newer. Internal helper in the INTUNER application.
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
	    Formats detailed report records with wrapping so long app names and filters stay visible.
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
	.PARAMETER searchWildcard
	    Treat * as a wildcard in the highlighted search term.
	.PARAMETER colorResult
	    Highlight non-success Result cells in yellow.
	.PARAMETER colorManagement
	    Highlight non-Intune Management cells in yellow.
	.PARAMETER colorAppState
	    Color reported app installation states without treating unknown states as success.
	.EXAMPLE
	    Write-IntunerTable -Rows @([pscustomobject]@{ Application = 'Example'; Failed = 0 }) -Property @('Application', 'Failed')
	.EXAMPLE
	    Get-Help Write-IntunerTable -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	param([AllowEmptyCollection()][object[]]$rows = @(), [Parameter(Mandatory)][string[]]$property, [switch]$boldFirstRow, [switch]$colorCompliance, [switch]$highlightFalseValue, [string]$searchTerm, [switch]$colorResult, [switch]$colorManagement, [switch]$searchWildcard, [switch]$colorAppState)

	if ($rows.Count -eq 0) { Write-Host 'No matching results.' -ForegroundColor White; return }
	if ($null -ne $script:irReportTables -and -not $script:irUiRenderingTable) {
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
	$minimumWidths = @($property | ForEach-Object { if ($colorCompliance -and $_ -eq 'Compliance') { 13 } elseif ($colorResult -and $_ -eq 'Result') { 10 } elseif ($_ -eq 'Last Sync') { 16 } else { [math]::Max(6, $_.Length) } })
	$irPolicyLayout = $property -contains 'Policy' -and $property -contains 'NonCompliantDevices' -and $property -contains 'PercentOfPlatform'
	$weights = @($property | ForEach-Object { if ($irPolicyLayout) { if ($_ -eq 'Policy') { 1 } else { 0 } } elseif ($_ -eq 'Number') { 0 } elseif ($_ -in @('Name', 'Application', 'Target', 'Filter', 'Errors')) { 3 } else { 1 } })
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
	$tableOutput = ($rows | Format-Table -Property $columns -Wrap | Out-String -Width $width).TrimEnd()
	$tableLines = @($tableOutput -split '\r?\n' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
	$irRowLineCounts = [System.Collections.Generic.List[int]]::new()
	foreach ($row in $rows) {
		$singleTableOutput = ($row | Format-Table -Property $columns -Wrap | Out-String -Width $width).TrimEnd()
		$singleTableLines = @($singleTableOutput -split '\r?\n' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
		$irRowLineCounts.Add([math]::Max(1, $singleTableLines.Count - 2))
	}
	$irLineRowIndexes = [System.Collections.Generic.List[int]]::new()
	$irLineRowIndexes.Add(0)
	$irLineRowIndexes.Add(0)
	for ($irRowIndex = 0; $irRowIndex -lt $rows.Count; $irRowIndex++) { for ($irRowLineIndex = 0; $irRowLineIndex -lt $irRowLineCounts[$irRowIndex]; $irRowLineIndex++) { $irLineRowIndexes.Add($irRowIndex) } }
	if ($script:irUiRenderingTable) { $script:irUiCurrentItemId = ('{0}:record:0' -f $script:irUiTableRecordPrefix) }
	Write-IntunerBold -Text $tableLines[0] -ForegroundColor Cyan
	if ($tableLines.Count -gt 1) {
		Write-Host $tableLines[1] -ForegroundColor Cyan
	}
	$complianceIndex = [array]::IndexOf($property, 'Compliance')
	$complianceStart = if ($colorCompliance -and $complianceIndex -ge 0) { $tableLines[0].IndexOf('Compliance') } else { -1 }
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
			$cellColor = if ($cell.Trim() -and $cell.Trim() -ine 'success') { 'Yellow' } else { 'White' }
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
	    Export-IntunerReportCsv -Tables $tables -View 'Reports -> Device Reports'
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
		if ($PSVersionTable.PSVersion.Major -lt 6) { $irCsvParameters.NoTypeInformation = $true }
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
	    Invoke-IntunerReportCsvExport -Tables $tables -View 'Reports -> Device Reports'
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
			}
		}
		catch { Write-Host ('CSV export failed: {0}' -f $_.Exception.Message) -ForegroundColor Red }
		do { $irChoice = Read-IntunerInput -Prompt 'Press ENTER or ESC to return to the report: ' -SingleKey } until ($irChoice -in @('', 'ESC'))
	}
	finally { foreach ($irName in $irSavedUi.Keys) { Set-Variable -Name $irName -Scope Script -Value $irSavedUi[$irName] } }
}

function Get-IntunerAssignedObjects {
	<#
	.SYNOPSIS
	    Reads assignment collections explicitly so missing expansions cannot look unassigned.
	.DESCRIPTION
	    Reads assignment collections explicitly so missing expansions cannot look unassigned.
	.PARAMETER collectionUri
	    Graph object collection whose assignment subcollections are loaded.
	.PARAMETER platforms
	    Optional app platforms used to filter mobile apps before loading assignments.
	.EXAMPLE
	    Get-IntunerAssignedObjects -CollectionUri 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps'
	.EXAMPLE
	    Get-Help Get-IntunerAssignedObjects -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	param([Parameter(Mandatory)][string]$collectionUri, [string[]]$platforms = @())

	$items = @(Get-GraphCollection -Uri $collectionUri)
	if ($platforms.Count -gt 0 -and $collectionUri -match '/mobileApps(?:\?|$)') {
		$items = @($items | Where-Object { @(Get-IntunerAppPlatforms -App $_ | Where-Object { $_ -in $platforms }).Count -gt 0 })
	}
	$collectionPath = (($collectionUri -replace '^https://graph\.microsoft\.com/beta', '').Split('?')[0])
	$requests = @(foreach ($item in $items) {
		@{ Item = $item; Url = ('{0}/{1}/assignments' -f $collectionPath, [uri]::EscapeDataString([string]$item.id)) }
	})
	foreach ($result in @(Get-IntunerBatchCollections -Collections $requests)) {
		[pscustomobject]@{ Item = $result.Request.Item; Assignments = $result.Items.ToArray(); Error = $(if ($result.Errors.Count) { $result.Errors -join '; ' } else { $null }) }
	}
}

function Show-RemediationsOverviewReport {
	<#
	.SYNOPSIS
	    Shows all Windows remediation packages and whether they have assignments.
	.DESCRIPTION
	    Shows all Windows remediation packages and whether they have assignments. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-RemediationsOverviewReport }
	.EXAMPLE
	    Get-Help Show-RemediationsOverviewReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	if (-not (Test-GraphAccess -RequiredScopes @($script:scriptReportScopes + $script:deviceReportScopes))) { return }
	Show-IntunerHeader -View 'Reports -> Script Reports -> Remediations Overview -> Windows'
	try {
		$data = Invoke-WithSpinner -Action {
			[pscustomobject]@{
				Devices = @(Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms @('Windows') -Select 'id,operatingSystem'))
				Packages = @(Get-IntunerAssignedObjects -CollectionUri 'https://graph.microsoft.com/beta/deviceManagement/deviceHealthScripts' | Where-Object { $_.Item.deviceHealthScriptType -ne 'managedInstallerScript' })
			}
		}
		$total = $data.Packages.Count
		$linked = @($data.Packages | Where-Object { -not $_.Error -and $_.Assignments.Count -gt 0 }).Count
		$unlinked = @($data.Packages | Where-Object { -not $_.Error -and $_.Assignments.Count -eq 0 }).Count
		$unavailable = @($data.Packages | Where-Object Error).Count
		Write-IntunerReportCount -Label 'Overall Windows devices' -Count $data.Devices.Count -Total $data.Devices.Count -Bold
		Write-IntunerCountHeader -ItemName 'remediations'
		Write-IntunerReportCount -Label 'Remediations overall' -Count $total -Total $total -Bold
		Write-IntunerReportCount -Label 'Linked remediations' -Count $linked -Total $total -Color Green
		Write-IntunerReportCount -Label 'Unlinked remediations' -Count $unlinked -Total $total -Color Yellow
		Write-IntunerReportCount -Label 'Remediation assignments unavailable' -Count $unavailable -Total $total -Color Yellow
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
	    Reports current remediation execution failures, as requested, without inventing history. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-RemediationFailuresReport }
	.EXAMPLE
	    Get-Help Show-RemediationFailuresReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change. Reports current remediationFailed/scriptError states, not historical repeating failures.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	if (-not (Test-GraphAccess -RequiredScopes @($script:scriptReportScopes + $script:deviceReportScopes))) { return }
	Show-IntunerHeader -View 'Reports -> Script Reports -> Remediations - Failures -> Windows'
	try {
		$data = Invoke-WithSpinner -Action {
			$devices = @(Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms @('Windows') -Select 'id,operatingSystem'))
			$packages = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/beta/deviceManagement/deviceHealthScripts?$select=id,displayName,deviceHealthScriptType' | Where-Object { $_.deviceHealthScriptType -ne 'managedInstallerScript' })
			$requests = @(foreach ($package in $packages) { @{ Id = [string]$package.id; Name = [string]$package.displayName; Url = ('/deviceManagement/deviceHealthScripts/{0}/deviceRunStates?$select=id,remediationState' -f [uri]::EscapeDataString([string]$package.id)) } })
			$stateResults = @(Get-IntunerBatchCollections -Collections $requests)
			$stateIndex = @{}
			foreach ($result in $stateResults) { $stateIndex[[string]$result.Request.Id] = $result }
			$rows = foreach ($package in $packages) {
				$result = $stateIndex[[string]$package.id]
				$errorMessage = if ($null -eq $result) { 'Missing batch response' } elseif ($result.Errors.Count) { $result.Errors -join '; ' } else { $null }
				$states = if ($errorMessage) { @() } else { $result.Items.ToArray() }
				[pscustomobject]@{ Name = $package.displayName; Failures = @($states | Where-Object { $_.remediationState -in @('remediationFailed', 'scriptError') }).Count; Results = $states.Count; Error = $errorMessage }
			}
			[pscustomobject]@{ Devices = $devices; Rows = @($rows) }
		}
		$total = $data.Rows.Count
		$failed = @($data.Rows | Where-Object { -not $_.Error -and $_.Failures -gt 0 }).Count
		$clean = @($data.Rows | Where-Object { -not $_.Error -and $_.Results -gt 0 -and $_.Failures -eq 0 }).Count
		$noResults = @($data.Rows | Where-Object { -not $_.Error -and $_.Results -eq 0 }).Count
		$unavailable = @($data.Rows | Where-Object { $_.Error }).Count
		Write-IntunerReportCount -Label 'Overall Windows devices' -Count $data.Devices.Count -Total $data.Devices.Count -Bold
		Write-Host 'Latest remediation results only; repeating execution history is not evaluated.' -ForegroundColor Yellow
		Write-IntunerCountHeader -ItemName 'remediations'
		Write-IntunerReportCount -Label 'Remediations overall' -Count $total -Total $total -Bold
		Write-IntunerReportCount -Label 'Remediations with no reported failures' -Count $clean -Total $total -Color Green
		Write-IntunerReportCount -Label 'Remediations with failures' -Count $failed -Total $total -Color Red
		Write-IntunerReportCount -Label 'Remediations without execution results' -Count $noResults -Total $total -Color Yellow
		Write-IntunerReportCount -Label 'Remediations with unavailable results' -Count $unavailable -Total $total -Color Yellow
		$failureRows = foreach ($row in @($data.Rows | Where-Object { $_.Error -or $_.Failures -gt 0 } | Sort-Object -Property @{ Expression = 'Failures'; Descending = $true }, Name)) {
			[pscustomobject]@{ Remediation = $row.Name; FailedDevices = if ($row.Error) { 'Unavailable' } else { $row.Failures }; Errors = $row.Error }
		}
		Write-IntunerTable -Rows @($failureRows) -Property @('Remediation', 'FailedDevices', 'Errors')
	}
	catch { Write-Host ('Remediation Failures failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
	Wait-IntunerReport -ReturnMenu 'Script Reports'
}

function Show-PlatformScriptsOverviewReport {
	<#
	.SYNOPSIS
	    Splits Windows platform scripts by assignment and latest device execution errors.
	.DESCRIPTION
	    Splits Windows platform scripts by assignment and latest device execution errors. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-PlatformScriptsOverviewReport }
	.EXAMPLE
	    Get-Help Show-PlatformScriptsOverviewReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	if (-not (Test-GraphAccess -RequiredScopes @($script:scriptReportScopes + $script:deviceReportScopes))) { return }
	Show-IntunerHeader -View 'Reports -> Script Reports -> Platform Scripts Overview -> Windows'
	try {
		$data = Invoke-WithSpinner -Action {
			$devices = @(Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms @('Windows') -Select 'id,operatingSystem'))
			$entries = @(Get-IntunerAssignedObjects -CollectionUri 'https://graph.microsoft.com/beta/deviceManagement/deviceManagementScripts')
			$requests = @(foreach ($entry in $entries | Where-Object { $_.Assignments.Count -gt 0 -and -not $_.Error }) { @{ Id = [string]$entry.Item.id; Url = ('/deviceManagement/deviceManagementScripts/{0}/deviceRunStates?$select=id,runState,errorCode' -f [uri]::EscapeDataString([string]$entry.Item.id)) } })
			$stateResults = @(Get-IntunerBatchCollections -Collections $requests)
			$stateIndex = @{}
			foreach ($result in $stateResults) { $stateIndex[[string]$result.Request.Id] = $result }
			$rows = foreach ($entry in $entries) {
				$result = $stateIndex[[string]$entry.Item.id]
				$errorMessage = if ($entry.Error) { $entry.Error } elseif ($entry.Assignments.Count -gt 0 -and $null -eq $result) { 'Missing batch response' } elseif ($result.Errors.Count) { $result.Errors -join '; ' } else { $null }
				$states = if ($errorMessage -or $entry.Assignments.Count -eq 0) { @() } else { $result.Items.ToArray() }
				$failures = @($states | Where-Object { $_.runState -in @('fail', 'scriptError') -or ($null -ne $_.errorCode -and [long]$_.errorCode -ne 0) }).Count
				[pscustomobject]@{ Name = $entry.Item.displayName; Assigned = $entry.Assignments.Count -gt 0; Failures = $failures; Results = $states.Count; Error = $errorMessage }
			}
			[pscustomobject]@{ Devices = $devices; Rows = @($rows) }
		}
		$total = $data.Rows.Count
		$assigned = @($data.Rows | Where-Object { $_.Assigned -and -not $_.Error })
		$assignmentUnavailable = @($data.Rows | Where-Object { $_.Error -and -not $_.Assigned }).Count
		$failed = @($assigned | Where-Object { -not $_.Error -and $_.Failures -gt 0 }).Count
		$noErrors = @($assigned | Where-Object { -not $_.Error -and $_.Failures -eq 0 }).Count
		Write-IntunerReportCount -Label 'Overall Windows devices' -Count $data.Devices.Count -Total $data.Devices.Count -Bold
		Write-IntunerCountHeader -ItemName 'scripts'
		Write-IntunerReportCount -Label 'Platform scripts overall' -Count $total -Total $total -Bold
		Write-IntunerReportCount -Label 'Scripts with assignments' -Count $assigned.Count -Total $total
		Write-IntunerReportCount -Label 'Scripts without assignments' -Count @($data.Rows | Where-Object { -not $_.Assigned -and -not $_.Error }).Count -Total $total -Color Yellow
		Write-IntunerReportCount -Label 'Script assignment status unavailable' -Count $assignmentUnavailable -Total $total -Color Yellow
		Write-Host
		Write-IntunerCountHeader -ItemName 'assigned scripts'
		Write-IntunerReportCount -Label '  Without reported errors' -Count $noErrors -Total $assigned.Count -Color Green
		Write-IntunerReportCount -Label '  With errors' -Count $failed -Total $assigned.Count -Color Red
		Write-IntunerReportCount -Label '  Results unavailable' -Count @($assigned | Where-Object { $_.Error }).Count -Total $assigned.Count -Color Yellow
		$notRun = @($assigned | Where-Object { -not $_.Error -and $_.Results -eq 0 }).Count
		if ($notRun -gt 0) { Write-Host ('{0} assigned script(s) have no execution results; no reported errors does not imply success.' -f $notRun) -ForegroundColor Yellow }
		$failureRows = foreach ($row in @($assigned | Where-Object { $_.Error -or $_.Failures -gt 0 })) {
			[pscustomobject]@{ Script = $row.Name; FailedDevices = if ($row.Error) { 'Unavailable' } else { $row.Failures }; Errors = $row.Error }
		}
		Write-IntunerTable -Rows @($failureRows) -Property @('Script', 'FailedDevices', 'Errors')
	}
	catch { Write-Host ('Platform Scripts Overview failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
	Wait-IntunerReport -ReturnMenu 'Script Reports'
}

function Show-AppReportsMenu {
	<#
	.SYNOPSIS
	    Routes the three app reports through their shared data-loading and display path.
	.DESCRIPTION
	    Routes the three app reports through their shared data-loading and display path. Menu keys are bold and magenta. Category menus return with ENTER or ESC; the main menu exits with E.
	.EXAMPLE
	    Show-AppReportsMenu
	.EXAMPLE
	    Get-Help Show-AppReportsMenu -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	while ($true) {
			Show-IntunerHeader -View 'Reports -> Application Reports'
		Write-IntunerMenuOption -Key '1' -Text 'Deployment Health'

		Write-IntunerMenuOption -Key '2' -Text 'App overview'

		Write-IntunerMenuOption -Key '3' -Text 'App assignment audit'

		Write-IntunerMenuOption -Key '4' -Text 'App updates - Windows only'

		Write-Host
		$choice = Read-IntunerInput -Prompt 'Select an option: ' -SingleKey
		switch ($choice) {
			'1' { Invoke-IntunerReport -Action { Show-IntunerAppReport -Kind Deployment } }
			'2' { Invoke-IntunerReport -Action { Show-IntunerAppReport -Kind Overview } }
			'3' { Invoke-IntunerReport -Action { Show-IntunerAppReport -Kind Audit } }
			'4' { Invoke-IntunerReport -Action { Show-IntunerAppUpdateReport } }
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
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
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

function Get-IntunerAppDeploymentSummary {
	<#
	.SYNOPSIS
	    Counts the latest available app result per device, avoiding duplicate user rows.
	.DESCRIPTION
	    Counts the latest available app result per device, avoiding duplicate user rows.
	.PARAMETER states
	    Latest app installation results returned by Graph for reporting devices.
	.EXAMPLE
	    Get-IntunerAppDeploymentSummary -States @(@{ deviceId = 'device1'; installState = 'installed' })
	.EXAMPLE
	    Get-Help Get-IntunerAppDeploymentSummary -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	param([AllowEmptyCollection()][object[]]$states = @())

	$latest = @(foreach ($group in @($states | Group-Object -Property { if ($_.deviceId) { [string]$_.deviceId } else { [string]$_.id } })) {
		$group.Group | Sort-Object -Property @{ Expression = { if ($_.lastSyncDateTime) { [datetimeoffset]$_.lastSyncDateTime } else { [datetimeoffset]::MinValue } }; Descending = $true } | Select-Object -First 1
	})
	$failed = @($latest | Where-Object { $_.installState -eq 'failed' })
	$pending = @($latest | Where-Object { $_.installState -in @('pendingInstall', 'notInstalled') })
	$successful = @($latest | Where-Object { $_.installState -eq 'installed' })
	$errorCounts = @(foreach ($group in @($failed | Group-Object -Property { if ($null -ne $_.errorCode) { [string]$_.errorCode } else { 'Not reported' } })) {
		[pscustomobject]@{ Code = $group.Name; Devices = $group.Count }
	})
	[pscustomobject]@{
		Failed = $failed.Count
		Pending = $pending.Count
		Successful = $successful.Count
		Other = $latest.Count - $failed.Count - $pending.Count - $successful.Count
		Devices = $latest.Count
		ErrorCounts = $errorCounts
	}
}

function Show-IntunerReportList {
	<#
	.SYNOPSIS
	    Displays a cached report list and returns to the previous report.
	.DESCRIPTION
	    Uses the shared table and navigation without re-fetching Graph data.
	.PARAMETER view
	    Breadcrumb for the list view.
	.PARAMETER rows
	    Already retrieved report records.
	.PARAMETER property
	    Columns displayed in the list.
	.EXAMPLE
	    Show-IntunerReportList -View 'Reports -> Apps' -Rows @() -Property @('Name')
	.EXAMPLE
	    Get-Help Show-IntunerReportList -Full
	.NOTES
	    The previous report state is restored on return.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_functions
	#>
	param([Parameter(Mandatory)][string]$view, [AllowEmptyCollection()][object[]]$rows = @(), [Parameter(Mandatory)][string[]]$property)
	$irSaved = @{}
	foreach ($irName in @('irUiView', 'irUiLines', 'irUiCurrentLine', 'irUiPromptSegments', 'irUiActions', 'irUiLineItemIds', 'irUiCurrentItemId', 'irUiTableRecordPrefix', 'irUiItemCounter', 'irUiPageIndex', 'irUiPageCount', 'irUiPageSize', 'irUiPageAnchor', 'irUiPageItemNumbers', 'irUiPageItemIds', 'irUiPageStartLine', 'irUiWrappedAnchors', 'irUiLastContentWidth', 'irUiLastContentHeight', 'irUiInputBuffer', 'irUiActivity', 'irReportTables', 'irReportCountRows')) { $irSaved[$irName] = Get-Variable -Name $irName -Scope Script -ValueOnly -ErrorAction SilentlyContinue }
	$script:irReportTables = [System.Collections.Generic.List[object]]::new()
	$script:irReportCountRows = [System.Collections.Generic.List[object]]::new()
	try {
		Show-IntunerHeader -View $view
		Write-IntunerTable -Rows $rows -Property $property
		do {
			$irChoice = Read-IntunerInput -Prompt 'Press C to export CSV, or ENTER or ESC to return: ' -SingleKey
			if ($irChoice -eq 'C') {
				Invoke-IntunerReportCsvExport -Tables $script:irReportTables.ToArray() -View $view
			}
		} until ($irChoice -in @('', 'ESC'))
	}
	finally { foreach ($irName in $irSaved.Keys) { Set-Variable -Name $irName -Scope Script -Value $irSaved[$irName] } }
}

function Show-IntunerAppReport {
	<#
	.SYNOPSIS
	    Loads app assignments once per report and resolves audit targets only when needed.
	.DESCRIPTION
	    Loads app assignments once per report and resolves audit targets only when needed. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.PARAMETER kind
	    App report to run: Overview, Deployment, or Audit.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-IntunerAppReport -Kind Overview }
	.EXAMPLE
	    Get-Help Show-IntunerAppReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	param([Parameter(Mandatory)][ValidateSet('Overview', 'Deployment', 'Audit')][string]$kind)

	$requiredScopes = @($script:appReportScopes + $script:deviceReportScopes)
	if ($kind -eq 'Audit') { $requiredScopes += $script:appAuditScopes + $script:policyReportScopes }
	if (-not (Test-GraphAccess -RequiredScopes $requiredScopes)) { return }
	$view = switch ($kind) { 'Overview' { 'App overview' }; 'Deployment' { 'Deployment Health' }; 'Audit' { 'App assignment audit' } }
	$platforms = @('Windows', 'iOS', 'Android', 'Linux', 'macOS', 'Unknown')
	if ($kind -eq 'Overview') {
		$platforms = @(Read-IntunerPlatformSelection -ReportName $view -ReturnMenu 'Application Reports')
		if ($platforms.Count -eq 0) { return }
		if ($platforms.Count -eq 5) { $platforms += 'Unknown' }
	}
	Show-IntunerHeader -View ('Reports -> Application Reports -> {0} -> {1}' -f $view, ($platforms -join ', '))
	$data = $null
	$irOverviewRows = [System.Collections.Generic.List[object]]::new()
	try {
		$data = Invoke-WithSpinner -Action {
			$devices = @(Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $platforms -Select 'id,operatingSystem'))
			$entries = @(Get-IntunerAssignedObjects -CollectionUri 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps' -Platforms $platforms)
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
			foreach ($entry in $entries) {
				if ($entry.Error) { continue }
				if ($kind -eq 'Audit') {
					foreach ($assignment in $entry.Assignments) {
						$groupId = [string]$assignment.target.groupId
						$filterId = [string]$assignment.target.deviceAndAppManagementAssignmentFilterId
						if ($groupId -and -not $groups.ContainsKey($groupId)) {
							try {
								$groupUri = Resolve-IntunerGraphUri -Uri ('https://graph.microsoft.com/v1.0/groups/{0}?$select=id,displayName' -f [uri]::EscapeDataString($groupId)) -AllowGlobalTemplate
								$group = Invoke-MgGraphRequest -Method GET -Uri $groupUri -ErrorAction Stop
								$groups[$groupId] = [string]$group.displayName
								}
							catch { $groups[$groupId] = 'Unavailable'; $warnings.Add(('Group {0}: {1}' -f $groupId, (Get-GraphErrorDetail -ErrorRecord $_))) }
							}
						if ($filterId -and -not $filters.ContainsKey($filterId)) {
							try {
								$filterUri = Resolve-IntunerGraphUri -Uri ('https://graph.microsoft.com/beta/deviceManagement/assignmentFilters/{0}' -f [uri]::EscapeDataString($filterId)) -AllowGlobalTemplate
								$filters[$filterId] = Invoke-MgGraphRequest -Method GET -Uri $filterUri -ErrorAction Stop
								}
							catch { $filters[$filterId] = @{ displayName = 'Unavailable'; rule = 'Unavailable' }; $warnings.Add(('Filter {0}: {1}' -f $filterId, (Get-GraphErrorDetail -ErrorRecord $_))) }
							}
					}
				}
			}
			[pscustomobject]@{ Devices = $devices; Entries = $entries; Deployments = $deployments; Groups = $groups; Filters = $filters; Warnings = $warnings.ToArray() }
		}
		foreach ($platform in $platforms) {
			$platformEntries = @($data.Entries | Where-Object { $platform -in @(Get-IntunerAppPlatforms -App $_.Item) })
			$deviceCount = @($data.Devices | Where-Object { $_.operatingSystem -eq $platform }).Count
			Write-IntunerReportCount -Label ('Overall {0} devices' -f $platform) -Count $deviceCount -Total $deviceCount -Bold
			$total = $platformEntries.Count
			Write-IntunerCountHeader -ItemName 'apps'
			Write-IntunerReportCount -Label $(if ($kind -eq 'Overview') { '[1] Apps overall' } else { 'Apps overall' }) -Count $total -Total $total -Bold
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
				Write-IntunerReportCount -Label 'Apps with required assignments' -Count $requiredEntries.Count -Total $total
				$rows = @(foreach ($entry in $requiredEntries) {
					$summary = $data.Deployments[[string]$entry.Item.id]
					[pscustomobject]@{ Name = $entry.Item.displayName; Summary = $summary; Failed = if ($null -ne $summary) { $summary.Failed } else { -1 }; Pending = if ($null -ne $summary) { $summary.Pending } else { -1 }; Successful = if ($null -ne $summary) { $summary.Successful } else { -1 } }
				})
				$deploymentRows = foreach ($row in @($rows | Sort-Object -Property @{ Expression = 'Failed'; Descending = $true }, @{ Expression = 'Pending'; Descending = $true }, @{ Expression = 'Successful'; Descending = $true }, Name)) {
					if ($null -eq $row.Summary) { [pscustomobject]@{ Application = $row.Name; Failed = 'Unavailable'; Pending = '-'; Success = '-'; Other = '-'; Devices = '-'; Errors = '-' }; continue }
					[pscustomobject]@{ Application = $row.Name; Failed = $row.Failed; Pending = $row.Pending; Success = $row.Successful; Other = $row.Summary.Other; Devices = $row.Summary.Devices; Errors = 'Unavailable' }
				}
				Write-IntunerTable -Rows @($deploymentRows) -Property @('Application', 'Failed', 'Pending', 'Success', 'Other', 'Devices', 'Errors')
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
		foreach ($irListAction in @(@('1', 'List all apps'), @('2', 'List linked apps'), @('3', 'List unlinked apps'), @('4', 'List unavailable assignments'))) {
			$script:irUiActions.Add([pscustomobject]@{ Key = $irListAction[0]; Text = $irListAction[1] })
		}
		while ($true) {
			$irChoice = Read-IntunerInput -Prompt 'Press R to reload, or ENTER or ESC to return: ' -SingleKey
			if ($irChoice -eq 'R') { $script:reloadReport = $true; return }
			if ($irChoice -in @('', 'ESC')) { return }
			if ($irChoice -notin @('1', '2', '3', '4')) { continue }
			$irListName = switch ($irChoice) { '1' { 'Apps overall' }; '2' { 'Apps linked' }; '3' { 'Apps unlinked' }; '4' { 'Assignments unavailable' } }
			$irSelectedRows = @($irOverviewRows | Where-Object { $irChoice -eq '1' -or ($irChoice -eq '2' -and $_.Assignment -eq 'Linked') -or ($irChoice -eq '3' -and $_.Assignment -eq 'Unlinked') -or ($irChoice -eq '4' -and $_.Assignment -eq 'Unavailable') } | Sort-Object @{ Expression = { [string]$_.Platform } }, @{ Expression = { [string]$_.Application } }, @{ Expression = { [string]$_.Id } })
			Show-IntunerReportList -View ('Reports -> Application Reports -> App overview -> {0} -> {1}' -f ($platforms -join ', '), $irListName) -Rows $irSelectedRows -Property @('Platform', 'Application', 'Assignment', 'Id')
		}
	}
	Wait-IntunerReport -ReturnMenu 'Application Reports'
}

function Show-DeviceComplianceReport {
	<#
	.SYNOPSIS
	    Summarizes compliant, non-compliant, and other compliance states by platform.
	.DESCRIPTION
	    Summarizes compliant, non-compliant, and other compliance states by platform. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-DeviceComplianceReport }
	.EXAMPLE
	    Get-Help Show-DeviceComplianceReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
		return
	}

	$platforms = @(Read-IntunerPlatformSelection -ReportName 'Device Compliance')
	if ($platforms.Count -eq 0) { return }

	$managedDevicesUri = New-ManagedDeviceCollectionUri -Platforms $platforms -Select 'deviceName,operatingSystem,complianceState'

	try {
		$devices = @(Invoke-WithSpinner -Action {
			Get-GraphCollection -Uri $managedDevicesUri
		})
	}
	catch {
		Write-Host ('Device Compliance report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
		Wait-IntunerReport -ReturnMenu 'Device Reports'
		return
	}

	Show-IntunerHeader -View ('Reports -> Device Reports -> Device Compliance -> {0}' -f ($platforms -join ', '))
	foreach ($platform in $platforms) {
		$platformDevices = @($devices | Where-Object { $_.operatingSystem -ieq $platform })
		$total = $platformDevices.Count
		$compliant = @($platformDevices | Where-Object { $_.complianceState -ieq 'compliant' }).Count
		$nonCompliant = @($platformDevices | Where-Object { $_.complianceState -ieq 'noncompliant' }).Count
		$other = $total - $compliant - $nonCompliant
		Write-IntunerCountHeader -ItemName ('{0} devices' -f $platform)
		Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold
		Write-IntunerReportCount -Label 'Compliant' -Count $compliant -Total $total -Color $(if ($compliant -gt 0) { 'Green' } else { 'White' })
		Write-IntunerReportCount -Label 'Non-compliant' -Count $nonCompliant -Total $total -Color $(if ($nonCompliant -gt 0) { 'Red' } else { 'White' })
		Write-IntunerReportCount -Label 'Other states' -Count $other -Total $total -Color $(if ($other -gt 0) { 'Yellow' } else { 'White' })
		Write-Host
	}

	Write-Host
	Wait-IntunerReport -ReturnMenu 'Device Reports'
}

function Show-OsVersionsReport {
	<#
	.SYNOPSIS
	    Counts friendly OS release labels within each selected platform.
	.DESCRIPTION
	    Counts friendly OS release labels within each selected platform. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-OsVersionsReport }
	.EXAMPLE
	    Get-Help Show-OsVersionsReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
		return
	}

	$platforms = @(Read-IntunerPlatformSelection -ReportName 'OS Versions' -AllowMultiple)
	if ($platforms.Count -eq 0) { return }

	try {
		$devices = @(Invoke-WithSpinner -Action {
			Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $platforms -Select 'operatingSystem,osVersion')
		})
	}
	catch {
		Write-Host ('OS Versions report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
		Wait-IntunerReport -ReturnMenu 'Device Reports'
		return
	}

	Show-IntunerHeader -View ('Reports -> Device Reports -> OS Versions -> {0}' -f ($platforms -join ', '))
	foreach ($platform in $platforms) {
		$platformDevices = @($devices | Where-Object { $_.operatingSystem -ieq $platform })
		$total = $platformDevices.Count
		Write-IntunerCountHeader -ItemName ('{0} devices' -f $platform)
		Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold

		$versionRows = @($platformDevices | ForEach-Object {
			Get-OsVersionLabel -OperatingSystem $_.operatingSystem -Version $_.osVersion
		} | Group-Object | Sort-Object @{ Expression = 'Count'; Descending = $true }, @{ Expression = 'Name'; Descending = $false })
		foreach ($versionRow in $versionRows) {
			$count = $versionRow.Count
			Write-IntunerReportCount -Label $versionRow.Name -Count $count -Total $total
		}
		Write-Host
	}

	Write-Host
	Wait-IntunerReport -ReturnMenu 'Device Reports'
}

function Show-HardwareModelsReport {
	<#
	.SYNOPSIS
	    Counts normalized manufacturer/model labels within each selected platform.
	.DESCRIPTION
	    Counts normalized manufacturer/model labels within each selected platform. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-HardwareModelsReport }
	.EXAMPLE
	    Get-Help Show-HardwareModelsReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
		return
	}

	$platforms = @(Read-IntunerPlatformSelection -ReportName 'Hardware Models')
	if ($platforms.Count -eq 0) { return }

	try {
		$devices = @(Invoke-WithSpinner -Action {
			Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $platforms -Select 'operatingSystem,manufacturer,model')
		})
	}
	catch {
		Write-Host ('Hardware Models report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
		Wait-IntunerReport -ReturnMenu 'Device Reports'
		return
	}

	Show-IntunerHeader -View ('Reports -> Device Reports -> Hardware Models -> {0}' -f ($platforms -join ', '))
	foreach ($platform in $platforms) {
		$platformDevices = @($devices | Where-Object { $_.operatingSystem -ieq $platform })
		$total = $platformDevices.Count
		Write-IntunerCountHeader -ItemName ('{0} devices' -f $platform)
		Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold

		$modelRows = @($platformDevices | ForEach-Object {
			$vendor = if ([string]::IsNullOrWhiteSpace([string]$_.manufacturer)) { 'Unknown vendor' } else { ([string]$_.manufacturer).Trim() }
			$model = if ([string]::IsNullOrWhiteSpace([string]$_.model)) { 'Unknown model' } else { ([string]$_.model).Trim() }
			[pscustomobject]@{ Vendor = $vendor; Model = $model }
		} | Group-Object -Property Vendor, Model | Sort-Object @{ Expression = 'Count'; Descending = $true }, @{ Expression = 'Name'; Descending = $false })
		$modelDisplayRows = @($modelRows | ForEach-Object {
			[pscustomobject]@{ Vendor = $_.Group[0].Vendor; Model = $_.Group[0].Model; Devices = $_.Count; Percent = if ($total -gt 0) { '{0:N2}%' -f (100.0 * $_.Count / $total) } else { '0.00%' } }
		})
		Write-IntunerTable -Rows $modelDisplayRows -Property @('Vendor', 'Model', 'Devices', 'Percent')
		Write-Host
	}

	Write-Host
	Wait-IntunerReport -ReturnMenu 'Device Reports'
}

function Show-DeviceSyncAgeReport {
	<#
	.SYNOPSIS
	    Buckets each platform's devices by last successful sync time; missing dates are unknown.
	.DESCRIPTION
	    Buckets each platform's devices by last successful sync time; missing dates are unknown. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-DeviceSyncAgeReport }
	.EXAMPLE
	    Get-Help Show-DeviceSyncAgeReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
		return
	}

	$platforms = @(Read-IntunerPlatformSelection -ReportName 'Device Sync Age')
	if ($platforms.Count -eq 0) { return }

	try {
		$devices = @(Invoke-WithSpinner -Action {
			Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $platforms -Select 'operatingSystem,lastSyncDateTime')
		})
	}
	catch {
		Write-Host ('Device Sync Age report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
		Wait-IntunerReport -ReturnMenu 'Device Reports'
		return
	}

	$now = [DateTimeOffset]::UtcNow
	Show-IntunerHeader -View ('Reports -> Device Reports -> Device Sync Age -> {0}' -f ($platforms -join ', '))
	foreach ($platform in $platforms) {
		$platformDevices = @($devices | Where-Object { $_.operatingSystem -ieq $platform })
		$total = $platformDevices.Count
		$recentCount = 0
		$oneToTwoMonthsCount = 0
		$twoToSixMonthsCount = 0
		$olderOrUnknownCount = 0

		foreach ($device in $platformDevices) {
			$lastSync = [DateTimeOffset]::MinValue
			if (-not [DateTimeOffset]::TryParse([string]$device.lastSyncDateTime, [ref]$lastSync)) {
				$olderOrUnknownCount++
				continue
			}

			$ageInDays = ($now - $lastSync.ToUniversalTime()).TotalDays
			if ($ageInDays -le 30) {
				$recentCount++
			}
			elseif ($ageInDays -le 60) {
				$oneToTwoMonthsCount++
			}
			elseif ($ageInDays -le 180) {
				$twoToSixMonthsCount++
			}
			else {
				$olderOrUnknownCount++
			}
		}

		Write-IntunerCountHeader -ItemName ('{0} devices' -f $platform)
		Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold
		Write-IntunerReportCount -Label '0-30 days' -Count $recentCount -Total $total -Color $(if ($recentCount -gt 0) { 'Green' } else { 'White' })
		Write-IntunerReportCount -Label '31-60 days' -Count $oneToTwoMonthsCount -Total $total -Color $(if ($oneToTwoMonthsCount -gt 0) { 'Yellow' } else { 'White' })
		Write-IntunerReportCount -Label '61-180 days' -Count $twoToSixMonthsCount -Total $total -Color $(if ($twoToSixMonthsCount -gt 0) { 'DarkYellow' } else { 'White' })
		Write-IntunerReportCount -Label 'Over 180 / unknown' -Count $olderOrUnknownCount -Total $total -Color $(if ($olderOrUnknownCount -gt 0) { 'Red' } else { 'White' })
		Write-Host
	}

	Write-Host
	Wait-IntunerReport -ReturnMenu 'Device Reports'
}

function Show-DeviceLifecycleReport {
	<#
	.SYNOPSIS
	    Uses enrolledDateTime as a proxy for device lifecycle age, not hardware manufacture age.
	.DESCRIPTION
	    Uses enrolledDateTime as a proxy for device lifecycle age, not hardware manufacture age. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-DeviceLifecycleReport }
	.EXAMPLE
	    Get-Help Show-DeviceLifecycleReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
		return
	}

	$platforms = @(Read-IntunerPlatformSelection -ReportName 'Enrollment-Age')
	if ($platforms.Count -eq 0) { return }

	try {
		$devices = @(Invoke-WithSpinner -Action {
			Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $platforms -Select 'operatingSystem,enrolledDateTime')
		})
	}
	catch {
		Write-Host ('Enrollment-Age report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
		Wait-IntunerReport -ReturnMenu 'Device Reports'
		return
	}

	$now = [DateTimeOffset]::UtcNow
	$oneYearAgo = $now.AddYears(-1)
	$twoYearsAgo = $now.AddYears(-2)
	$threeYearsAgo = $now.AddYears(-3)
	$fourYearsAgo = $now.AddYears(-4)
	Show-IntunerHeader -View ('Reports -> Device Reports -> Enrollment-Age -> {0}' -f ($platforms -join ', '))
	foreach ($platform in $platforms) {
		$platformDevices = @($devices | Where-Object { $_.operatingSystem -ieq $platform })
		$total = $platformDevices.Count
		$underOneYear = 0
		$oneToTwoYears = 0
		$twoToThreeYears = 0
		$threeToFourYears = 0
		$overFourYears = 0
		$unknownAge = 0

		foreach ($device in $platformDevices) {
			$enrolledDate = [DateTimeOffset]::MinValue
			if (-not [DateTimeOffset]::TryParse([string]$device.enrolledDateTime, [ref]$enrolledDate)) {
				$unknownAge++
				continue
			}

			$enrolledDate = $enrolledDate.ToUniversalTime()
			if ($enrolledDate -gt $oneYearAgo) {
				$underOneYear++
			}
			elseif ($enrolledDate -gt $twoYearsAgo) {
				$oneToTwoYears++
			}
			elseif ($enrolledDate -gt $threeYearsAgo) {
				$twoToThreeYears++
			}
			elseif ($enrolledDate -gt $fourYearsAgo) {
				$threeToFourYears++
			}
			else {
				$overFourYears++
			}
		}

		Write-IntunerCountHeader -ItemName ('{0} devices' -f $platform)
		Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold
		$ageBuckets = @(
			@{ Label = 'Below 1 year'; Count = $underOneYear },
			@{ Label = '1-2 years'; Count = $oneToTwoYears },
			@{ Label = '2-3 years'; Count = $twoToThreeYears },
			@{ Label = '3-4 years'; Count = $threeToFourYears },
			@{ Label = 'Older than 4 years'; Count = $overFourYears },
			@{ Label = 'Unknown enrollment date'; Count = $unknownAge }
		)
		foreach ($bucket in $ageBuckets) {
			Write-IntunerReportCount -Label $bucket.Label -Count $bucket.Count -Total $total
		}
		Write-Host
	}

	Write-Host
	Wait-IntunerReport -ReturnMenu 'Device Reports'
}

function Show-DuplicatedDevicesReport {
	<#
	.SYNOPSIS
	    Detects repeated serial numbers per platform and reports missing serial numbers.
	.DESCRIPTION
	    Detects repeated serial numbers per platform and reports missing serial numbers. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-DuplicatedDevicesReport }
	.EXAMPLE
	    Get-Help Show-DuplicatedDevicesReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
		return
	}

	$platforms = @(Read-IntunerPlatformSelection -ReportName 'Duplicated Devices')
	if ($platforms.Count -eq 0) { return }

	try {
		$devices = @(Invoke-WithSpinner -Action {
			Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $platforms -Select 'operatingSystem,serialNumber')
		})
	}
	catch {
		Write-Host ('Duplicated Devices report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
		Wait-IntunerReport -ReturnMenu 'Device Reports'
		return
	}

	Show-IntunerHeader -View ('Reports -> Device Reports -> Duplicated Devices -> {0}' -f ($platforms -join ', '))
	foreach ($platform in $platforms) {
		$platformDevices = @($devices | Where-Object { $_.operatingSystem -ieq $platform })
		$total = $platformDevices.Count
		$serialDevices = @($platformDevices | Where-Object { -not [string]::IsNullOrWhiteSpace($_.serialNumber) })
		$missingSerialCount = $total - $serialDevices.Count
		$serialGroups = @($serialDevices | Group-Object -Property { $_.serialNumber.Trim() })
		$distinctCount = $serialGroups.Count
		$duplicateCount = [int](($serialGroups | Measure-Object -Property Count -Sum).Sum) - $distinctCount
		if ($null -eq $duplicateCount) {
			$duplicateCount = 0
		}

		Write-IntunerCountHeader -ItemName ('{0} devices' -f $platform)
		Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold
		$results = @(
			@{ Label = 'Distinct devices (serial)'; Count = $distinctCount },
			@{ Label = 'Duplicate records'; Count = $duplicateCount },
			@{ Label = 'Missing serial'; Count = $missingSerialCount }
		)
		foreach ($result in $results) {
			$resultColor = if ($result.Label -eq 'Duplicate records' -and $result.Count -gt 0) { 'Red' } elseif ($result.Label -eq 'Missing serial' -and $result.Count -gt 0) { 'Yellow' } else { 'White' }
			Write-IntunerReportCount -Label $result.Label -Count $result.Count -Total $total -Color $resultColor
		}
		Write-Host
	}

	Write-Host
	Wait-IntunerReport -ReturnMenu 'Device Reports'
}

function Show-CompliancePoliciesReport {
	<#
	.SYNOPSIS
	    Lists policies by platform and ranks them by distinct non-compliant devices.
	.DESCRIPTION
	    Lists policies by platform and ranks them by distinct non-compliant devices. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-CompliancePoliciesReport }
	.EXAMPLE
	    Get-Help Show-CompliancePoliciesReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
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
			$managedDevices = @(Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms $platforms -Select 'id,operatingSystem'))
			$policies = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/deviceManagement/deviceCompliancePolicies?$select=id,displayName')
			$platformPolicies = @($policies | Where-Object { (Get-CompliancePolicyPlatform -Policy $_) -in $platforms })
			$failedDeviceCountByPolicy = @{}
			$policyOverviewErrors = @{}
			$requestIdToPolicyId = @{}
			$overviewRequests = [System.Collections.Generic.List[object]]::new()
			$requestIndex = 0

			foreach ($policy in $platformPolicies) {
				$requestId = [string]$requestIndex
				$requestIdToPolicyId[$requestId] = [string]$policy.id
				$overviewRequests.Add([pscustomobject]@{
					id = $requestId
					method = 'GET'
					url = '/deviceManagement/deviceCompliancePolicies/{0}/deviceStatusOverview' -f [uri]::EscapeDataString([string]$policy.id)
				})
				$requestIndex++
			}

			# Batching reduces round trips while keeping one identifiable result per policy.
			foreach ($response in @(Invoke-GraphBatch -Requests $overviewRequests.ToArray())) {
				$policyId = $requestIdToPolicyId[[string]$response.id]
				if ($response.status -ge 200 -and $response.status -lt 300 -and $null -ne $response.body.failedCount) {
					$failedDeviceCountByPolicy[$policyId] = [int]$response.body.failedCount
				}
				else {
					$errorMessage = if ($response.body.error.message) { [string]$response.body.error.message } else { 'Graph subrequest returned HTTP {0}.' -f $response.status }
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

	Show-IntunerHeader -View ('Reports -> Policy Reports -> Compliance Policies -> {0}' -f ($platforms -join ', '))
	foreach ($platform in $platforms) {
		$platformPolicies = @($reportData.Policies | Where-Object { (Get-CompliancePolicyPlatform -Policy $_) -eq $platform })
		$deviceTotal = @($reportData.Devices | Where-Object { $_.operatingSystem -eq $platform }).Count
		$policyRows = foreach ($policy in $platformPolicies) {
			$policyId = [string]$policy.id
			$overviewUnavailable = $reportData.PolicyOverviewErrors.ContainsKey($policyId)
			$failedDeviceCount = if ($overviewUnavailable) { -1 } elseif ($reportData.FailedDeviceCountByPolicy.ContainsKey($policyId)) { $reportData.FailedDeviceCountByPolicy[$policyId] } else { 0 }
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
		Write-IntunerTable -Rows @($displayRows) -Property @('Policy', 'NonCompliantDevices', 'PercentOfPlatform') -BoldFirstRow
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

function Show-WindowsBatteryReport {
	<#
	.SYNOPSIS
	    Compares Windows Endpoint Analytics battery-health scores with a user threshold.
	.DESCRIPTION
	    Compares Windows Endpoint Analytics battery-health scores with a user threshold. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-WindowsBatteryReport }
	.EXAMPLE
	    Get-Help Show-WindowsBatteryReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	Show-IntunerHeader -View 'Reports -> Device Reports -> Battery -> Windows'
	if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
		return
	}

		$thresholdInput = Read-IntunerInput -Prompt 'Enter battery-health threshold (1-100): '
	if ([string]::IsNullOrWhiteSpace($thresholdInput) -or $thresholdInput -eq 'ESC') {
		return
	}
	$threshold = 0
	if (-not [int]::TryParse($thresholdInput, [ref]$threshold) -or $threshold -lt 1 -or $threshold -gt 100) {
		Write-Host 'Enter a whole-number threshold from 1 to 100.' -ForegroundColor Yellow
		return
	}

	try {
		$reportData = Invoke-WithSpinner -Action {
			$devices = @(Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms @('Windows') -Select 'deviceName,operatingSystem'))
			$scores = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/beta/deviceManagement/userExperienceAnalyticsDeviceScores?$select=deviceName,batteryHealthScore')
			[pscustomobject]@{ Devices = $devices; Scores = $scores }
		}
	}
	catch {
		Write-Host ('Windows Battery report failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red
		Wait-IntunerReport -ReturnMenu 'Device Reports'
		return
	}

	$windowsDevices = @($reportData.Devices | Where-Object { $_.operatingSystem -ieq 'Windows' })
	$total = $windowsDevices.Count
	$aboveThreshold = 0
	$belowThreshold = 0
	$atThreshold = 0
	$unavailable = 0
	$unavailableReasons = [ordered]@{ 'No analytics record' = 0; 'Ambiguous name match' = 0; 'Score not reported' = 0 }
	# Index once rather than scanning every analytics record for each Windows device.
	$scoresByName = @{}
	foreach ($record in $reportData.Scores) {
		if ([string]::IsNullOrWhiteSpace([string]$record.deviceName)) { continue }
		$nameKey = [string]$record.deviceName
		if (-not $scoresByName.ContainsKey($nameKey)) { $scoresByName[$nameKey] = [System.Collections.Generic.List[object]]::new() }
		$scoresByName[$nameKey].Add($record)
	}
	foreach ($device in $windowsDevices) {
		$matchingScores = @()
		if (-not [string]::IsNullOrWhiteSpace([string]$device.deviceName) -and $scoresByName.ContainsKey([string]$device.deviceName)) {
			$matchingScores = @($scoresByName[[string]$device.deviceName].ToArray())
		}
		$reason = if ($matchingScores.Count -eq 0) { 'No analytics record' }
		elseif ($matchingScores.Count -gt 1) { 'Ambiguous name match' }
		elseif ((Format-EndpointAnalyticsScore -Score $matchingScores[0].batteryHealthScore) -eq 'Unavailable') { 'Score not reported' }
		else { $null }
		if ($null -ne $reason) {
			$unavailable++
			$unavailableReasons[$reason]++
			continue
		}

		$score = [double]$matchingScores[0].batteryHealthScore
		if ($score -gt $threshold) {
			$aboveThreshold++
		}
		elseif ($score -lt $threshold) {
			$belowThreshold++
		}
		else {
			$atThreshold++
		}
	}

	Show-IntunerHeader -View 'Reports -> Device Reports -> Battery -> Windows'
	Write-IntunerCountHeader -ItemName 'Windows devices'
	Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold
	Write-IntunerReportCount -Label ('Above {0}' -f $threshold) -Count $aboveThreshold -Total $total -Color Green
	Write-IntunerReportCount -Label ('Below {0}' -f $threshold) -Count $belowThreshold -Total $total -Color Red
	Write-IntunerReportCount -Label ('At {0}' -f $threshold) -Count $atThreshold -Total $total -Color Yellow
	Write-IntunerReportCount -Label 'Score unavailable' -Count $unavailable -Total $total
	foreach ($reason in $unavailableReasons.Keys) {
		$reasonCount = $unavailableReasons[$reason]
		Write-IntunerReportCount -Label ('  {0}' -f $reason) -Count $reasonCount -Total $total -Color Yellow
	}
	Write-Host 'Unavailable reasons are a breakdown of Score unavailable, not additional devices.' -ForegroundColor White
	Write-Host 'Missing or negative scores can reflect absent battery telemetry or unsupported devices, not poor battery health.' -ForegroundColor Yellow
	Write-Host
	Wait-IntunerReport -ReturnMenu 'Device Reports'
}

function Show-WindowsPrimaryUserReport {
	<#
	.SYNOPSIS
	    Counts Windows devices with and without a populated primary-user identity.
	.DESCRIPTION
	    Counts Windows devices with and without a populated primary-user identity. Checks Graph access before queries, fetches current data with the shared spinner, and offers R to reload or ENTER/ESC to return. Platform and threshold selections are retained during a reload.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-WindowsPrimaryUserReport }
	.EXAMPLE
	    Get-Help Show-WindowsPrimaryUserReport -Full
	.NOTES
	    PowerShell 5.1 or newer. Internal helper in the INTUNER application. Object percentages use their labeled parent count; device-based percentages use the platform device total. Graph beta endpoints may change.
	.LINK
	    https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_comment_based_help
	#>
	Show-IntunerHeader -View 'Reports -> Device Reports -> Primary User -> Windows'
	if (-not (Test-GraphAccess -RequiredScopes $script:deviceReportScopes)) {
		return
	}

	try {
		$devices = @(Invoke-WithSpinner -Action {
			Get-GraphCollection -Uri (New-ManagedDeviceCollectionUri -Platforms @('Windows') -Select 'deviceName,operatingSystem,userId,userPrincipalName,userDisplayName')
		})
	}
	catch {
		Write-Host ('Primary User report failed: {0}' -f $_.Exception.Message) -ForegroundColor Red
		Wait-IntunerReport -ReturnMenu 'Device Reports'
		return
	}

	$windowsDevices = @($devices | Where-Object { $_.operatingSystem -ieq 'Windows' })
	$total = $windowsDevices.Count
	$withPrimaryUser = @($windowsDevices | Where-Object {
		-not [string]::IsNullOrWhiteSpace([string]$_.userId) -or
		-not [string]::IsNullOrWhiteSpace([string]$_.userPrincipalName) -or
		-not [string]::IsNullOrWhiteSpace([string]$_.userDisplayName)
	}).Count
	$withoutPrimaryUser = $total - $withPrimaryUser
	$withPercent = if ($total -gt 0) { ($withPrimaryUser / $total) * 100 } else { 0 }
	$withoutPercent = if ($total -gt 0) { ($withoutPrimaryUser / $total) * 100 } else { 0 }

	Show-IntunerHeader -View 'Reports -> Device Reports -> Primary User -> Windows'
	$script:irUiActions.Add([pscustomobject]@{ Key = 'L'; Text = 'List devices without user' })
	Write-IntunerCountHeader -ItemName 'Windows devices'
	Write-IntunerReportCount -Label 'Overall devices' -Count $total -Total $total -Bold
	Write-IntunerReportCount -Label 'With primary user' -Count $withPrimaryUser -Total $total -Color Green
	Write-IntunerReportCount -Label 'Without primary user' -Count $withoutPrimaryUser -Total $total -Color $(if ($withoutPrimaryUser -gt 0) { 'Yellow' } else { 'White' })
	Write-Host
	$irDeviceRowsWithoutUser = @($windowsDevices | Where-Object {
		[string]::IsNullOrWhiteSpace([string]$_.userId) -and
		[string]::IsNullOrWhiteSpace([string]$_.userPrincipalName) -and
		[string]::IsNullOrWhiteSpace([string]$_.userDisplayName)
	} | ForEach-Object { [pscustomobject]@{ Hostname = $_.deviceName; 'Primary user' = '' } } | Sort-Object @{ Expression = { [string]$_.Hostname } })
	while ($true) {
		$irChoice = Read-IntunerInput -Prompt 'Press L to list devices without user, R to reload: ' -SingleKey
		if ($irChoice -eq 'R') { $script:reloadReport = $true; return }
		if ($irChoice -in @('', 'ESC')) { return }
		if ($irChoice -eq 'L') { Show-IntunerReportList -View 'Reports -> Device Reports -> Primary User -> Windows -> Without primary user' -Rows $irDeviceRowsWithoutUser -Property @('Hostname', 'Primary user') }
	}
}

function Get-IntunerServiceHealthColor {
	<#
	.SYNOPSIS
	    Maps Microsoft service-health states to the shared health colors.
	.DESCRIPTION
	    Returns green for completed or healthy states, red for active issues, and yellow for unknown states.
	.PARAMETER status
	    Service-health overview or issue status returned by Graph.
	.EXAMPLE
	    Get-IntunerServiceHealthColor -Status 'resolved'
	.EXAMPLE
	    Get-IntunerServiceHealthColor -Status 'investigating'
	.NOTES
	    Unrecognized and empty states remain yellow for forward compatibility.
	.LINK
	    https://learn.microsoft.com/graph/api/resources/servicehealthissue
	#>
	param([AllowNull()][AllowEmptyString()][string]$status)

	if ($status -in @('serviceOperational', 'serviceRestored', 'resolved', 'resolvedExternal', 'falsePositive', 'postIncidentReviewPublished')) { return 'Green' }
	if ($status -in @('reported', 'confirmed', 'investigating', 'serviceDegradation', 'serviceInterruption', 'restoringService', 'verifyingService', 'extendedRecovery', 'investigationSuspended', 'mitigated', 'mitigatedExternal')) { return 'Red' }
	return 'Yellow'
}

function Show-IntuneServiceHealthReport {
	<#
	.SYNOPSIS
	    Lists the tenant's Microsoft Intune service health.
	.DESCRIPTION
	    Reads the v1.0 health overview and tenant service-health issues, including resolved cases. Shows the current Intune state followed by a table of the five most recently updated Intune issues. Unavailable issue data is not reported as healthy.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-IntuneServiceHealthReport }
	.EXAMPLE
	    Get-Help Show-IntuneServiceHealthReport -Full
	.NOTES
	    Requires ServiceHealth.Read.All and an authorized service-health role. R reloads; ENTER/ESC returns to Main Menu.
	.LINK
	    https://learn.microsoft.com/graph/api/serviceannouncement-list-healthoverviews
	#>
	Show-IntunerHeader -View 'Intune Service Health'
	if (-not (Test-GraphAccess -RequiredScopes $script:serviceHealthScopes)) { return }
	try {
		$services = @(Invoke-WithSpinner -Action { Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/healthOverviews' } | Where-Object { $_.service -match '(?i)\bIntune\b' -or $_.id -ieq 'Intune' })
		if ($services.Count -eq 0) { Write-Host 'No Intune health overview was returned; this does not confirm that Intune is healthy.' -ForegroundColor Yellow }
		foreach ($service in $services) {
			Write-IntunerBold -Text $service.service -ForegroundColor Cyan
			Write-Host '------' -ForegroundColor Cyan
			Write-Host 'Status: ' -ForegroundColor White -NoNewline
			Write-Host $service.status -ForegroundColor (Get-IntunerServiceHealthColor -Status $service.status)
			if ($service.status -eq 'serviceOperational') {
				Write-Host 'Overview: Microsoft reports Intune as operational.' -ForegroundColor White
			}
			Write-Host ('Checked: {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')) -ForegroundColor White
			try {
				$issues = @(Invoke-WithSpinner -Action {
					Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/admin/serviceAnnouncement/issues' | Where-Object {
						$_.service -ieq $service.service -or ($service.id -ieq 'Intune' -and $_.service -match '(?i)\bIntune\b')
					}
				})
				Write-Host
				Write-Host
				Write-IntunerBold -Text 'Latest Intune cases (including resolved)' -ForegroundColor Cyan
				Write-Host ('Issues returned: {0}' -f $issues.Count) -ForegroundColor White
				if ($issues.Count -eq 0) {
					Write-Host 'No Intune issues were returned by Microsoft Graph.' -ForegroundColor White
				}
				$irLatestIssues = @($issues | Sort-Object @{ Expression = {
					$irModified = [DateTimeOffset]::MinValue
					if ([DateTimeOffset]::TryParse([string]$_.lastModifiedDateTime, [ref]$irModified)) { $irModified }
					else { [DateTimeOffset]::MinValue }
				}; Descending = $true }, @{ Expression = { [string]$_.id } } | Select-Object -First 5)
				$irIssueRows = @($irLatestIssues | ForEach-Object {
					$irModified = [DateTimeOffset]::MinValue
					$irUpdated = if ([DateTimeOffset]::TryParse([string]$_.lastModifiedDateTime, [ref]$irModified)) { $irModified.ToLocalTime().ToString('yyyy-MM-dd HH:mm') } else { 'Unavailable' }
					[pscustomobject]@{ Updated = $irUpdated; Id = $_.id; Status = $_.status; Resolved = $_.isResolved; Title = $_.title }
				})
				if ($irIssueRows.Count -gt 0) {
					$irStatusWidth = [math]::Max(18, ($irIssueRows | ForEach-Object { ([string]$_.Status).Length } | Measure-Object -Maximum).Maximum)
					Write-Host (('{0,-34} {1,-' + $irStatusWidth + '} {2,-16} {3,-8}') -f 'ID', 'Status', 'Updated', 'Resolved') -ForegroundColor Cyan
					Write-Host '------' -ForegroundColor Cyan
					foreach ($irIssueRow in $irIssueRows) {
						Write-Host ('{0,-34} ' -f $irIssueRow.Id) -ForegroundColor White -NoNewline
						Write-Host (('{0,-' + $irStatusWidth + '}') -f $irIssueRow.Status) -ForegroundColor (Get-IntunerServiceHealthColor -Status $irIssueRow.Status) -NoNewline
						Write-Host (' {0,-16} {1,-8}' -f $irIssueRow.Updated, $irIssueRow.Resolved) -ForegroundColor White
						Write-Host ('Title: {0}' -f $irIssueRow.Title) -ForegroundColor White
						Write-Host
					}
				}
			}
			catch {
				Write-Host ('Intune issue details unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Yellow
				Write-Host 'Issue check incomplete: cannot confirm whether there are current Intune issues.' -ForegroundColor Yellow
			}
		}
	}
	catch { Write-Host ('Intune service health request failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
	Write-Host
	Wait-IntunerReport -ReturnMenu 'Main Menu'
}

function Get-IntunerReportRows {
	<#
	.SYNOPSIS
	    Reads structured Intune reporting data without export files.
	.DESCRIPTION
	    Parses JSON, UTF-8 streams, and base64-wrapped report responses using their Schema and Values arrays. Follows skip/top pagination and retains a returned session ID. Missing or changing schemas, repeated pages, and incomplete responses are errors, not empty reports.
	.PARAMETER action
	    Documented report action under deviceManagement/reports.
	.PARAMETER name
	    Report dataset name requested by the action.
	.PARAMETER select
	    Required report column names; missing columns fail validation.
	.PARAMETER filter
	    Report filter expression, if needed.
	.EXAMPLE
	    Get-IntunerReportRows -Action 'getConfigurationPolicyNonComplianceSummaryReport' -Name 'NonCompliantConfigurationPoliciesAggregateWithPF' -Select @('PolicyId', 'NumberOfErrorDevices')
	.EXAMPLE
	    Get-Help Get-IntunerReportRows -Full
	.NOTES
	    Caller checks Graph read scopes. A reporting POST retrieves data; it does not modify Intune objects.
	.LINK
	    https://learn.microsoft.com/graph/api/resources/intune-reporting-devicemanagementreports?view=graph-rest-beta
	#>
	param([Parameter(Mandatory)][string]$action, [Parameter(Mandatory)][string]$name, [Parameter(Mandatory)][string[]]$select, [string]$filter = '')
	$results = [System.Collections.Generic.List[object]]::new()
	$skip = 0; $sessionId = ''; $seenPages = @{}
	do {
		$body = @{ name = $name; select = $select; skip = $skip; top = 500; filter = $filter; orderBy = @() }
		if ($sessionId) { $body.sessionId = $sessionId }
		$reportUri = Resolve-IntunerGraphUri -Uri ('https://graph.microsoft.com/beta/deviceManagement/reports/{0}' -f $action) -AllowGlobalTemplate
		$response = Invoke-MgGraphRequest -Method POST -Uri $reportUri -Body ($body | ConvertTo-Json -Depth 6 -Compress) -ContentType 'application/json' -OutputType HttpResponseMessage -ErrorAction Stop
		if ($response -is [System.Net.Http.HttpResponseMessage]) {
			$httpResponse = $response
			try {
				$responseBytes = $httpResponse.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
				$response = [System.Text.Encoding]::UTF8.GetString($responseBytes)
			}
			finally { $httpResponse.Dispose() }
		}
		if ($response -is [System.IO.Stream]) { $reader = [System.IO.StreamReader]::new($response); try { $response = $reader.ReadToEnd() } finally { $reader.Dispose() } }
		if ($response -is [byte[]]) { $response = [System.Text.Encoding]::UTF8.GetString($response) }
		if ($response -is [string]) { $response = $response | ConvertFrom-Json -ErrorAction Stop }
		if ($response.value -is [string]) { $response = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($response.value)) | ConvertFrom-Json -ErrorAction Stop }
		$columnNames = @($response.Schema | ForEach-Object { [string]$_.Column })
		foreach ($column in $select) { if ($column -notin $columnNames) { throw ('Report {0} did not return required column {1}.' -f $name, $column) } }
		$pageValues = @($response.Values)
		if ($null -eq $response.TotalRowCount) { throw ('Report {0} omitted TotalRowCount.' -f $name) }
		$total = [int]$response.TotalRowCount
		if ($pageValues.Count -eq 0 -and $skip -lt $total) { throw ('Report {0} stopped before all rows were returned.' -f $name) }
		if ($pageValues.Count) {
			$fingerprint = ConvertTo-Json -InputObject $pageValues -Depth 10 -Compress
			if ($seenPages.ContainsKey($fingerprint)) { throw ('Report {0} repeated a page.' -f $name) }
			$seenPages[$fingerprint] = $true
		}
		foreach ($values in $pageValues) {
			if (@($values).Count -ne $columnNames.Count) { throw ('Report {0} row/schema mismatch.' -f $name) }
			$row = [ordered]@{}
			for ($index = 0; $index -lt $columnNames.Count; $index++) { $row[$columnNames[$index]] = $values[$index] }
			$results.Add([pscustomobject]$row)
		}
		$skip += $pageValues.Count
		if ($response.SessionId) { $sessionId = [string]$response.SessionId }
		if ($skip -gt 1000000) { throw 'Report exceeds the one-million-row safety limit; narrow its filter.' }
	} while ($skip -lt $total)
	$results.ToArray()
}

function Get-IntunerWindowsSupport {
	<#
	.SYNOPSIS
	    Identifies known end-of-support Windows 11 releases conservatively.
	.DESCRIPTION
	    Uses published maximum Enterprise/Education end dates for known Windows 11 builds. Windows 10 is unassessed because ESU/LTSC cannot be inferred from OS version. Unknown/new builds and earlier Home/Pro expiry need edition-aware review.
	.PARAMETER osVersion
	    Managed-device operating-system version.
	.PARAMETER now
	    Date used for lifecycle evaluation.
	.EXAMPLE
	    Get-IntunerWindowsSupport -OsVersion '10.0.22000.1000'
	.EXAMPLE
	    Get-Help Get-IntunerWindowsSupport -Full
	.NOTES
	    Conservative lifecycle baseline dated November 2026; not an ESU entitlement check. Review edition-specific support before acting.
	.LINK
	    https://learn.microsoft.com/windows/release-health/windows11-release-information
	#>
	param([string]$osVersion, [datetimeoffset]$now = [datetimeoffset]::UtcNow)
	$version = $null
	if (-not [version]::TryParse($osVersion, [ref]$version)) { return 'Unassessed' }
	if ($version.Build -eq 26100) { return 'Edition review' }
	$endDates = @{ 22000 = '2024-10-08'; 22621 = '2025-10-14'; 22631 = '2026-11-10'; 26100 = '2027-10-12'; 26200 = '2028-10-10' }
	if (-not $endDates.ContainsKey($version.Build)) { return 'Unassessed' }
	if ($now.UtcDateTime.Date -gt [datetime]$endDates[$version.Build]) { return 'Unsupported' }
	return 'Edition review'
}

function Get-IntunerDeviceOverviewMetrics {
	<#
	.SYNOPSIS
	    Computes the device and platform hygiene portions of Operational Overview.
	.DESCRIPTION
	    Counts unique managed IDs, noncompliance, valid check-in dates older than 30/90 days, missing primary-user metadata, and excess same-platform serial records. Missing dates/versions and lifecycle ambiguity remain visible.
	.PARAMETER devices
	    Current managed devices with ID, OS, version, serial, user and check-in fields.
	.PARAMETER now
	    Reference instant for date calculations.
	.EXAMPLE
	    Get-IntunerDeviceOverviewMetrics -Devices @()
	.EXAMPLE
	    Get-Help Get-IntunerDeviceOverviewMetrics -Full
	.NOTES
	    No-sync buckets overlap. Duplicate count is extra records beyond one per serial/platform, not a deletion recommendation. Missing primary-user metadata is a proxy, not proof about all signed-in users.
	.LINK
	    https://learn.microsoft.com/graph/api/resources/intune-devices-manageddevice
	#>
	param([object[]]$devices = @(), [datetimeoffset]$now = [datetimeoffset]::UtcNow)
	$unique = @($devices | Group-Object -Property { [string]$_.id } | ForEach-Object { $_.Group[0] })
	$old30 = 0; $old90 = 0; $unknownSync = 0; $unsupported = 0; $unassessed = 0
	foreach ($device in $unique) {
		$sync = [datetimeoffset]::MinValue
		if ([datetimeoffset]::TryParse([string]$device.lastSyncDateTime, [ref]$sync) -and $sync.Year -gt 1970 -and $sync -le $now) {
			if ($sync -lt $now.AddDays(-30)) { $old30++ }
			if ($sync -lt $now.AddDays(-90)) { $old90++ }
		}
		else { $unknownSync++ }
		if ($device.operatingSystem -ieq 'Windows') {
			$support = Get-IntunerWindowsSupport -OsVersion $device.osVersion -Now $now
			if ($support -eq 'Unsupported') { $unsupported++ } else { $unassessed++ }
		}
	}
	$duplicates = 0
	$serialDevices = @($unique | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.serialNumber) -and ([string]$_.serialNumber).Trim() -notmatch '(?i)^(unknown|0|default string|to be filled by o\.?e\.?m\.?|system serial number)$' })
	foreach ($group in @($serialDevices | Group-Object -Property { '{0}|{1}' -f $_.operatingSystem, ([string]$_.serialNumber).Trim() })) { if ($group.Count -gt 1) { $duplicates += $group.Count - 1 } }
	[pscustomobject]@{ Managed = $unique.Count; Noncompliant = @($unique | Where-Object { $_.complianceState -ieq 'noncompliant' }).Count; Old30 = $old30; Old90 = $old90; UnknownSync = $unknownSync; NoPrimaryUser = @($unique | Where-Object { -not $_.userId -and -not $_.userPrincipalName }).Count; Duplicates = $duplicates; Unsupported = $unsupported; WindowsReview = $unassessed }
}

function Get-IntunerOperationalData {
	<#
	.SYNOPSIS
	    Fetches live Operational Overview sources.
	.DESCRIPTION
	    Reads managed devices/apps, the paginated tenant app-install aggregate, configuration reporting summaries/details, and enrollment failures. No per-app installSummary/deviceStatuses relationship is assumed. MAM-only and web-link apps are excluded with coverage guidance. Each failed source is recorded independently; no failed query supplies a zero metric.
	.EXAMPLE
	    Get-IntunerOperationalData
	.EXAMPLE
	    Get-Help Get-IntunerOperationalData -Full
	.NOTES
	    Caller checks managed-device, configuration, and application read scopes and uses the spinner. Policy detail status needs a recognized textual/localized value to identify unique error devices.
	.LINK
	    https://learn.microsoft.com/graph/api/resources/intune-reporting-devicemanagementreports?view=graph-rest-beta
	#>
	$data = @{ Devices = $null; Apps = $null; AppFailures = $null; FailedInstallations = $null; Policies = $null; ErrorDevices = $null; Enrollment = $null; Warnings = [System.Collections.Generic.List[string]]::new() }
	try { $data.Devices = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?$select=id,deviceName,operatingSystem,osVersion,serialNumber,userId,userPrincipalName,lastSyncDateTime,complianceState') }
	catch { $data.Warnings.Add(('Devices unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_))) }
	try {
		$data.Apps = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/deviceAppManagement/mobileApps?$select=id,displayName')
		$reportingApps = @($data.Apps | Where-Object { [string]$_.'@odata.type' -notmatch '(?i)\.(?:managed(?:Android|IOS)(?:Store|Lob)App|webApp)$' })
		$excludedCount = $data.Apps.Count - $reportingApps.Count
		if ($excludedCount) { $data.Warnings.Add(('App failure totals exclude {0} MAM-only/web-link app objects without device installation reporting.' -f $excludedCount)) }
		if ($reportingApps.Count -eq 0) { $data.AppFailures = 0; $data.FailedInstallations = 0 }
		else {
			$installRows = @(Get-IntunerReportRows -Action 'getAppsInstallSummaryReport' -Name 'AppInstallStatusAggregate' -Select @('ApplicationId', 'AppVersion', 'FailedDeviceCount'))
			if ($installRows.Count -eq 0) { throw 'The app-install aggregate returned no rows despite deployment apps in inventory; coverage is unknown.' }
			$appIds = @{}
			foreach ($app in $reportingApps) { $appIds[[string]$app.id] = $true }
			$failedApps = @{}; $versionCounts = @{}; $failedInstallations = [long]0
			foreach ($row in $installRows) {
				if (-not $row.ApplicationId -or [string]$row.FailedDeviceCount -notmatch '^\d+$') { throw 'The app-install aggregate omitted a valid ApplicationId or FailedDeviceCount.' }
				if (-not $appIds.ContainsKey([string]$row.ApplicationId)) { continue }
				$key = '{0}|{1}' -f $row.ApplicationId, $row.AppVersion
				$count = [long]$row.FailedDeviceCount
				if ($versionCounts.ContainsKey($key)) {
					if ($versionCounts[$key] -ne $count) { throw 'The app-install aggregate returned conflicting counts for the same app/version.' }
					continue
				}
				$versionCounts[$key] = $count
				if ($count -gt 0) { $failedApps[[string]$row.ApplicationId] = $true }
				$failedInstallations += $count
			}
			if ($versionCounts.Count -eq 0) { throw 'No app-install aggregate rows matched the current deployment-app inventory.' }
			$data.AppFailures = $failedApps.Count; $data.FailedInstallations = $failedInstallations
			$data.Warnings.Add('App failure totals use the returned app/version reporting snapshot; apps absent from that snapshot are not confirmed healthy.')
		}
	}
	catch { $data.Warnings.Add(('Applications unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_))) }
	try {
		$policies = @(Get-IntunerReportRows -Action 'getConfigurationPolicyNonComplianceSummaryReport' -Name 'NonCompliantConfigurationPoliciesAggregateWithPF' -Select @('PolicyId', 'NumberOfErrorDevices', 'NumberOfConflictDevices'))
		foreach ($policy in $policies) {
			foreach ($column in @('NumberOfErrorDevices', 'NumberOfConflictDevices')) { if ([string]$policy.$column -notmatch '^\d+$') { throw 'Configuration summary contains an unknown count.' } }
		}
		$data.Policies = $policies
	}
	catch { $data.Warnings.Add(('Configuration summary unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_))) }
	try {
		$details = @(Get-IntunerReportRows -Action 'getConfigurationPolicyNonComplianceReport' -Name 'PolicyNonComplianceNew' -Select @('PolicyId', 'IntuneDeviceId', 'PolicyStatus'))
		$errorIds = @{}
		foreach ($row in $details) {
			$status = if ($row.PolicyStatus_loc) { [string]$row.PolicyStatus_loc } else { [string]$row.PolicyStatus }
			if ($status -match '^\d+$') { throw 'Policy status enums are not localized; unique error-device count cannot be safely interpreted.' }
			if ($status -ieq 'error' -and $row.IntuneDeviceId) { $errorIds[[string]$row.IntuneDeviceId] = $true }
		}
		$data.ErrorDevices = $errorIds.Count
	}
	catch { $data.Warnings.Add(('Configuration error-device count unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_))) }
	try {
		$cutoff = [datetimeoffset]::UtcNow.AddDays(-30).ToString('yyyy-MM-ddTHH:mm:ssZ')
		$data.Enrollment = @(Get-IntunerReportRows -Action 'retrieveEnrollmentTimeGroupingFailureReport' -Name 'DeviceEnrollmentFailures' -Select @('FailureGuid', 'EnrollmentFailureDateTime') -Filter ("EnrollmentFailureDateTime ge datetime'$cutoff'"))
	}
	catch { $data.Warnings.Add(('Enrollment failure data unavailable: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_))) }
	[pscustomobject]$data
}

function Show-IntunerOperationalOverview {
	<#
	.SYNOPSIS
	    Displays the Intune Operational Overview.
	.DESCRIPTION
	    Presents Devices, Configuration, Applications, Enrollment, and Platform hygiene with live counts. Source failures are shown as Unavailable. R fetches fresh data; ENTER/ESC returns to Report Categories.
	.EXAMPLE
	    Invoke-IntunerReport -Action { Show-IntunerOperationalOverview }
	.EXAMPLE
	    Get-Help Show-IntunerOperationalOverview -Full
	.NOTES
	    Requires device/configuration/application read scopes. Reporting snapshots may lag; counts are not transactional across independent sources.
	.LINK
	    https://learn.microsoft.com/intune/intune-service/fundamentals/reports-export-graph-available-reports
	#>
	Show-IntunerHeader -View 'Reports -> Operational Overview -> All platforms'
	if (-not (Test-GraphAccess -RequiredScopes @($script:deviceReportScopes + $script:policyReportScopes + $script:appReportScopes))) { return }
	try {
		$data = Invoke-WithSpinner -Action { Get-IntunerOperationalData }
		$deviceMetrics = if ($null -ne $data.Devices) { Get-IntunerDeviceOverviewMetrics -Devices $data.Devices } else { $null }
		$policiesError = if ($null -ne $data.Policies) { @($data.Policies | Where-Object { [int]$_.NumberOfErrorDevices -gt 0 } | Select-Object -ExpandProperty PolicyId -Unique).Count } else { $null }
		$policiesConflict = if ($null -ne $data.Policies) { @($data.Policies | Where-Object { [int]$_.NumberOfConflictDevices -gt 0 } | Select-Object -ExpandProperty PolicyId -Unique).Count } else { $null }
		$failed7 = $null; $failed30 = $null
		if ($null -ne $data.Enrollment) {
			try {
			$ids7 = @{}; $ids30 = @{}
			foreach ($failure in $data.Enrollment) {
				$time = [datetimeoffset]::MinValue
				if (-not $failure.FailureGuid -or -not [datetimeoffset]::TryParse([string]$failure.EnrollmentFailureDateTime, [ref]$time)) { throw 'Enrollment failure data omitted its ID or timestamp.' }
				if ($time -le [datetimeoffset]::UtcNow -and $time -ge [datetimeoffset]::UtcNow.AddDays(-30)) { $ids30[[string]$failure.FailureGuid] = $true }
				if ($time -le [datetimeoffset]::UtcNow -and $time -ge [datetimeoffset]::UtcNow.AddDays(-7)) { $ids7[[string]$failure.FailureGuid] = $true }
			}
			$failed7 = $ids7.Count; $failed30 = $ids30.Count
			}
			catch { $data.Warnings.Add('Enrollment rows lack reliable IDs/timestamps; enrollment metrics are unavailable.') }
		}
		$sections = [ordered]@{
			Devices = [ordered]@{ 'Managed devices' = $deviceMetrics.Managed; 'Noncompliant' = $deviceMetrics.Noncompliant; 'No sync >30 days' = $deviceMetrics.Old30; 'No sync >90 days' = $deviceMetrics.Old90 }
			Configuration = [ordered]@{ 'Policies containing errors' = $policiesError; 'Policies containing conflicts' = $policiesConflict; 'Devices affected by errors' = $data.ErrorDevices }
			Applications = [ordered]@{ 'Managed applications' = $(if ($null -ne $data.Apps) { $data.Apps.Count } else { $null }); 'Apps with installation failures' = $data.AppFailures; 'Failed installations' = $data.FailedInstallations }
			Enrollment = [ordered]@{ 'Failed enrollments, last 7 days' = $failed7; 'Failed enrollments, last 30 days' = $failed30 }
			'Platform hygiene' = [ordered]@{ 'Devices without primary user' = $deviceMetrics.NoPrimaryUser; 'Potential duplicate records' = $deviceMetrics.Duplicates; 'Unsupported Windows releases' = $deviceMetrics.Unsupported }
		}
		Write-IntunerBold -Text 'INTUNE OPERATIONAL OVERVIEW' -ForegroundColor Cyan
		Write-Host ('-' * 64) -ForegroundColor Cyan
		foreach ($section in $sections.Keys) {
			Write-Host
			Write-IntunerBold -Text ('# {0}' -f $section) -ForegroundColor Cyan
			foreach ($metric in $sections[$section].Keys) {
				$value = $sections[$section][$metric]
				Write-Host ('  {0,-42}' -f $metric) -ForegroundColor White -NoNewline
				Write-Host $(if ($null -eq $value) { 'Unavailable' } else { '{0,12:N0}' -f $value }) -ForegroundColor $(if ($null -eq $value) { 'Yellow' } else { 'White' })
			}
		}
		if ($null -ne $deviceMetrics) { Write-Host ('Coverage: {0} unknown check-ins; {1} Windows records need edition/ESU/LTSC lifecycle review.' -f $deviceMetrics.UnknownSync, $deviceMetrics.WindowsReview) -ForegroundColor Yellow }
		Write-Host '30/90-day and 7/30-day periods overlap. Primary-user metadata and duplicates are review candidates.' -ForegroundColor Yellow
		Write-IntunerReportWarnings -Warnings @($data.Warnings | Sort-Object @{ Expression = { if ($_ -match '(?i)unavailable|cannot|unknown') { 0 } else { 1 } } }) -MaxGroups 8
	}
	catch { Write-Host ('Operational Overview failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
	Wait-IntunerReport -ReturnMenu 'Report Categories'
}
