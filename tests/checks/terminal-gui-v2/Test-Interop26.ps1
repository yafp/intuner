$ErrorActionPreference = 'Stop'
$null = . (Join-Path $PSScriptRoot 'Probe-TerminalGui26.ps1')
$names = @{}
foreach ($path in $paths) { $names[[IO.Path]::GetFileName($path)] = $true }
$refs = @($paths) + @(Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' |
    Where-Object { -not $names.ContainsKey($_.Name) } | Select-Object -ExpandProperty FullName)
$output = Join-Path ([IO.Path]::GetTempPath()) ('intuner-interop-' + [guid]::NewGuid().ToString('N') + '.dll')
try {
    Add-Type -TypeDefinition ([IO.File]::ReadAllText($bridgePath)) -ReferencedAssemblies $refs `
        -OutputAssembly $output -CompilerOptions '/nowarn:1701,0618'
    $bridge = Import-TerminalGuiTestAssembly -Path $output
}
finally {
    if (Test-Path -LiteralPath $output -PathType Leaf) { Remove-Item -LiteralPath $output -Force }
}
$gridType = $bridge.GetType('Intuner.TerminalGui.Grid', $true)
$screenType = $bridge.GetType('Intuner.TerminalGui.Screen', $true)
$shortcutType = $bridge.GetType('Intuner.TerminalGui.Shortcut', $true)
$data = [System.Data.DataTable]::new()
[void]$data.Columns.Add('Name')
[void]$data.Rows.Add('Example')
$grid = [Activator]::CreateInstance($gridType)
$grid.Title = 'Devices (1)'
$grid.Data = $data
$grids = [Array]::CreateInstance($gridType, 1)
$grids.SetValue($grid, 0)
$shortcut = [Activator]::CreateInstance($shortcutType)
$shortcut.Key = 'R'
$shortcut.Text = 'Reload'
$shortcuts = [Array]::CreateInstance($shortcutType, 1)
$shortcuts.SetValue($shortcut, 0)
$screen = [Activator]::CreateInstance($screenType)
$screen.Header = 'Test'
$screen.Grids = $grids
$screen.Shortcuts = $shortcuts
if ($screen.Grids[0].Data.Rows[0]['Name'] -ne 'Example' -or $screen.Shortcuts[0].Key -ne 'R') {
    throw 'PowerShell could not populate isolated bridge screen objects.'
}
if (-not [object]::ReferenceEquals($data, $screen.Grids[0].Data)) {
    throw 'The bridge did not retain the host DataTable.'
}
Write-Output 'PowerShell populated isolated bridge objects and shared a host DataTable successfully.'
