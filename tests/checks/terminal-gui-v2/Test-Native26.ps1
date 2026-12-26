$ErrorActionPreference = 'Stop'
$hostJson = [System.Text.Json.JsonSerializer].Assembly
$null = . (Join-Path $PSScriptRoot 'Probe-TerminalGui26.ps1')
$onigPackage = @($manifest.Packages | Where-Object Id -eq 'Onigwrap')
if ($onigPackage.Count -ne 1) { throw 'Expected one Onigwrap package.' }
$nativeAssembly = Join-Path (Join-Path $packageRoot ('onigwrap.' + $onigPackage[0].Version)) $onigPackage[0].Assembly
$contexts = @($context, [TerminalGuiProbeContext]::new([string[]]$paths, $nativePath))
foreach ($loadContext in $contexts) {
    $assembly = $loadContext.LoadFromAssemblyPath($nativeAssembly)
    $regex = [Activator]::CreateInstance($assembly.GetType('Onigwrap.OnigRegExp', $true), @('test'))
    $match = $regex.Search('a test', 0)
    if ($null -eq $match -or $match.LocationAt(0) -ne 2) {
        throw 'The isolated native regular expression did not match at the expected offset.'
    }
}
if (-not [object]::ReferenceEquals($hostJson, [System.Text.Json.JsonSerializer].Assembly)) {
    throw 'The host JSON assembly changed after loading isolated dependencies.'
}
Write-Output 'v2.6 native dependency loaded in two isolated contexts without replacing the host JSON assembly.'
