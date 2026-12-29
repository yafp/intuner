$profileScript = Join-Path $irProjectPath '.github\New-IntunerCompatibilityProfile.ps1'
$nativeDll = Join-Path $PSHOME 'clretwrc.dll'
$managedDll = [System.Management.Automation.PSObject].Assembly.Location
$coreDll = [object].Assembly.Location

if ($IsWindows -and (Test-Path -LiteralPath $nativeDll -PathType Leaf)) {
    $warningPrefix = 'Microsoft.PowerShell.CrossCompatibility.CompatibilityAnalysisException: Unable to load PSHOME DLL at path '
    $warningSuffix = "`n ---> System.BadImageFormatException: Bad IL format."
    $missingSuffix = "`n ---> System.IO.FileNotFoundException: Could not load file or assembly."
    $cases = @(
        @{ Name = 'no warnings'; Warning = ''; OutFile = $nativeDll; ExpectedError = '' }
        @{ Name = 'native DLL warning'; Warning = "$warningPrefix'$nativeDll'$warningSuffix"; OutFile = $nativeDll; ExpectedError = '' }
        @{ Name = 'already loaded CoreLib warning'; Warning = "$warningPrefix'$coreDll'$missingSuffix"; OutFile = $nativeDll; ExpectedError = '' }
        @{ Name = 'missing managed DLL warning'; Warning = "$warningPrefix'$managedDll'$missingSuffix"; OutFile = $nativeDll; ExpectedError = 'unexpected warning' }
        @{ Name = 'managed DLL warning'; Warning = "$warningPrefix'$managedDll'$warningSuffix"; OutFile = $nativeDll; ExpectedError = 'could not load managed DLL' }
        @{ Name = 'outside PSHOME'; Warning = "$warningPrefix'$(Join-Path ([System.IO.Path]::GetTempPath()) 'native.dll')'$warningSuffix"; OutFile = $nativeDll; ExpectedError = 'unexpected DLL' }
        @{ Name = 'unexpected warning'; Warning = 'Unexpected collection problem'; OutFile = $nativeDll; ExpectedError = 'unexpected warning' }
        @{ Name = 'missing profile'; Warning = ''; OutFile = (Join-Path $nativeDll 'missing.json'); ExpectedError = 'was not generated' }
        @{ Name = 'collection error'; Warning = ''; OutFile = $nativeDll; CollectionError = $true; ExpectedError = 'Collection failed' }
    )
    foreach ($case in $cases) {
        $actualError = ''
        try {
            & {
                $WarningPreference = 'Stop'
                function New-PSCompatibilityProfile {
                    [CmdletBinding()]
                    param([string]$OutFile, [string[]]$ExcludeModulePathPrefix)
                    if ($case.CollectionError) { Write-Error 'Collection failed' }
                    if ($case.Warning) { Write-Warning $case.Warning }
                }
                & $profileScript -OutFile $case.OutFile 3>$null | Out-Null
            }
        }
        catch { $actualError = $_.Exception.Message }
        if (($case.ExpectedError -and -not $actualError.Contains($case.ExpectedError)) -or
            (-not $case.ExpectedError -and $actualError)) {
            $failures.Add(('Analyzer compatibility profile check failed: {0}. {1}' -f $case.Name, $actualError))
        }
    }
}
