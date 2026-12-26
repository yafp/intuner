$ErrorActionPreference = 'Stop'
$null = . (Join-Path $PSScriptRoot 'Probe-TerminalGui26.ps1')
$names = @{}
foreach ($path in $paths) { $names[[IO.Path]::GetFileName($path)] = $true }
$refs = @($paths) + @(Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' |
    Where-Object { -not $names.ContainsKey($_.Name) } | Select-Object -ExpandProperty FullName)
$source = $bridgePath
$temporary = [IO.Path]::GetTempPath()
$output = Join-Path $temporary ('intuner-bridge-test-' + [guid]::NewGuid().ToString('N') + '.dll')
$diagnostics = Join-Path $temporary ('intuner-bridge-test-' + [guid]::NewGuid().ToString('N') + '.txt')
try {
    $result = @(Add-Type -TypeDefinition ([IO.File]::ReadAllText($source)) -ReferencedAssemblies $refs -OutputAssembly $output -CompilerOptions '/nowarn:1701,0618' -ErrorAction Continue 2>&1)
    Set-Content -LiteralPath $diagnostics -Value @($result | ForEach-Object { $_.ToString() })
    $errors = @(Select-String -LiteralPath $diagnostics -Pattern 'error CS')
    Write-Output ("v2.6 bridge compiler errors: {0}" -f $errors.Count)
    Get-Content -LiteralPath $diagnostics -TotalCount 45
    if ($errors.Count -gt 0 -or -not (Test-Path -LiteralPath $output)) { exit 1 }
}
finally {
    foreach ($path in @($output, $diagnostics)) {
        if (Test-Path -LiteralPath $path -PathType Leaf) { Remove-Item -LiteralPath $path -Force }
    }
}
