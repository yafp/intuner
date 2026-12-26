$ErrorActionPreference = 'Stop'
$null = . (Join-Path $PSScriptRoot 'Probe-TerminalGui26.ps1')
$names = @{}
foreach ($path in $paths) { $names[[IO.Path]::GetFileName($path)] = $true }
$refs = @($paths) + @(Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' |
    Where-Object { -not $names.ContainsKey($_.Name) } | Select-Object -ExpandProperty FullName)
$bridge = [IO.File]::ReadAllText($bridgePath)
$end = $bridge.IndexOf('    public sealed class Grid', [StringComparison]::Ordinal)
if ($end -lt 0) { throw 'Cannot find the end of the palette.' }
$output = Join-Path ([IO.Path]::GetTempPath()) ('intuner-palette-' + [guid]::NewGuid().ToString('N') + '.dll')
try {
    Add-Type -TypeDefinition ($bridge.Substring(0, $end) + '}') -ReferencedAssemblies $refs -OutputAssembly $output -CompilerOptions '/nowarn:1701'
    $assembly = Import-TerminalGuiTestAssembly -Path $output
$palette = $assembly.GetType('Intuner.TerminalGui.ThemePalette', $true)
$color = $terminal.GetType('Terminal.Gui.Drawing.ColorName16', $true)
$flags = [Reflection.BindingFlags]'Static,Public,NonPublic'
$current = $palette.GetField('Current', $flags)
$foreground = $palette.GetMethod('Foreground', $flags)
$background = $palette.GetProperty('Background', $flags)
$overrides = @{
    Dracula = @{ White = 'Gray'; Gray = 'DarkGray'; BrightBlue = 'Blue'; BrightCyan = 'Cyan'; BrightGreen = 'Green'; BrightMagenta = 'Magenta'; BrightRed = 'Red'; BrightYellow = 'Yellow' }
    'Gray-ish' = @{ Black = 'Black'; White = 'Black'; Gray = 'Black'; BrightCyan = 'BrightYellow'; BrightMagenta = 'BrightYellow' }
    Monokai = @{ White = 'Gray'; Gray = 'DarkGray'; BrightBlue = 'Magenta'; BrightCyan = 'Cyan'; BrightGreen = 'Green'; BrightMagenta = 'Blue'; BrightRed = 'Red'; BrightYellow = 'Yellow' }
    'Old-School' = @{ White = 'Gray' }
    Redmondish = @{ White = 'Black'; Gray = 'DarkGray'; BrightCyan = 'BrightBlue'; BrightMagenta = 'Blue' }
    Transylvania = @{}
}
$backgrounds = @{ Dracula = 'Black'; 'Gray-ish' = 'DarkGray'; Monokai = 'Black'; 'Old-School' = 'Blue'; Redmondish = 'White'; Transylvania = 'Black' }
foreach ($theme in $overrides.Keys) {
    $current.SetValue($null, $theme)
    foreach ($name in [Enum]::GetNames($color)) {
        $normalized = $name -replace '^Brown$', 'Yellow'
        $expected = if ($overrides[$theme].ContainsKey($normalized)) { $overrides[$theme][$normalized] } elseif ($theme -eq 'Gray-ish') { 'White' } else { $normalized }
        $actual = $foreground.Invoke($null, @([Enum]::Parse($color, $name))).ToString() -replace '^Brown$', 'Yellow'
        if ($actual -ne $expected) { throw "$theme maps $normalized to $actual; expected $expected." }
    }
    $actualBackground = $background.GetValue($null).ToString() -replace '^Brown$', 'Yellow'
    if ($actualBackground -ne $backgrounds[$theme]) { throw "$theme background is $actualBackground; expected $($backgrounds[$theme])." }
}
}
finally {
    if (Test-Path -LiteralPath $output -PathType Leaf) { Remove-Item -LiteralPath $output -Force }
}
'Terminal.Gui v2.6 color-role mapping passed for all supported themes.'
