#requires -Version 7.6

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$OutFile
)

$ErrorActionPreference = 'Stop'
$builtInModules = [System.IO.Path]::GetFullPath((Join-Path $PSHOME 'Modules')).TrimEnd([System.IO.Path]::DirectorySeparatorChar)
$excludedModulePaths = @(
    $env:PSModulePath -split [regex]::Escape([string][System.IO.Path]::PathSeparator) |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        ForEach-Object { [System.IO.Path]::GetFullPath($_).TrimEnd([System.IO.Path]::DirectorySeparatorChar) } |
        Where-Object { $_ -ne $builtInModules } |
        Select-Object -Unique
)
foreach ($excludedModulePath in $excludedModulePaths) {
    if ($builtInModules.StartsWith($excludedModulePath + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Cannot exclude module path containing PowerShell's built-in modules: $excludedModulePath"
    }
}

$profileParameters = @{ OutFile = $OutFile; ErrorAction = 'Stop'; WarningAction = 'SilentlyContinue'; WarningVariable = 'profileWarnings' }
if ($excludedModulePaths.Count -gt 0) {
    $profileParameters.ExcludeModulePathPrefix = $excludedModulePaths
}
$profileWarnings = @()
New-PSCompatibilityProfile @profileParameters | Out-Null

$ignoredWarnings = 0
foreach ($profileWarning in $profileWarnings) {
    $message = $profileWarning.Message
    $pattern = "(?s)^Microsoft\.PowerShell\.CrossCompatibility\.CompatibilityAnalysisException: Unable to load PSHOME DLL at path '([^']+)'\s+---> System\.(BadImageFormatException|IO\.FileNotFoundException):"
    if ($message -notmatch $pattern) {
        throw "Compatibility profile collection reported an unexpected warning: $message"
    }

    $dllPath = [System.IO.Path]::GetFullPath($Matches[1])
    $exceptionType = $Matches[2]
    if ([System.IO.Path]::GetDirectoryName($dllPath) -ne $PSHOME -or [System.IO.Path]::GetExtension($dllPath) -ne '.dll') {
        throw "Compatibility profile collection reported an unexpected DLL: $dllPath"
    }

    # CoreLib is already loaded by the runtime and cannot be loaded again by path.
    if ($exceptionType -eq 'IO.FileNotFoundException' -and $dllPath -eq [object].Assembly.Location -and
        (Test-Path -LiteralPath $dllPath -PathType Leaf)) {
        $ignoredWarnings++
        continue
    }
    if ($exceptionType -ne 'BadImageFormatException') {
        throw "Compatibility profile collection reported an unexpected warning: $message"
    }

    # The collector attempts to load native PSHOME DLLs as managed assemblies.
    $stream = [System.IO.File]::OpenRead($dllPath)
    try {
        $reader = [System.Reflection.PortableExecutable.PEReader]::new($stream)
        try {
            if ($reader.HasMetadata) {
                throw "Compatibility profile collection could not load managed DLL: $dllPath"
            }
        }
        finally { $reader.Dispose() }
    }
    finally { $stream.Dispose() }
    $ignoredWarnings++
}

if (-not (Test-Path -LiteralPath $OutFile -PathType Leaf)) {
    throw 'The analyzer compatibility profile was not generated.'
}
if ($ignoredWarnings -gt 0) {
    Write-Output "Compatibility profile: verified and ignored $ignoredWarnings native or already-loaded runtime DLL warnings."
}
