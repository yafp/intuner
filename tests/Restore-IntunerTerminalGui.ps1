#requires -Version 5.1
<#
.SYNOPSIS
    Downloads the pinned Terminal.Gui dependencies required by Intuner.
.DESCRIPTION
    Restores NuGet packages into src\lib\TerminalGui without installing modules or changing the machine.
    Run explicitly; INTUNER never downloads dependencies at startup.
.EXAMPLE
    .\tests\Restore-IntunerTerminalGui.ps1

    Restores the packages from NuGet over HTTPS.
.EXAMPLE
    Get-Help .\tests\Restore-IntunerTerminalGui.ps1 -Full

    Displays setup help without downloading packages.
.NOTES
    Requires internet access to api.nuget.org. Package licenses remain in the restored directories.
.LINK
    https://www.nuget.org/packages/Terminal.Gui/1.19.0
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$sourcePath = Join-Path (Split-Path -Parent $PSScriptRoot) 'src'
$configuration = Import-PowerShellDataFile -LiteralPath (Join-Path $sourcePath 'TerminalGui.Dependencies.psd1')
$destination = Join-Path $sourcePath 'lib\TerminalGui'
[void][System.IO.Directory]::CreateDirectory($destination)
Add-Type -AssemblyName System.IO.Compression.FileSystem
$previousProtocol = [Net.ServicePointManager]::SecurityProtocol
try {
    [Net.ServicePointManager]::SecurityProtocol = $previousProtocol -bor [Net.SecurityProtocolType]::Tls12
    foreach ($package in $configuration.Packages) {
        $name = '{0}.{1}' -f $package.Id.ToLowerInvariant(), $package.Version
        $target = Join-Path $destination $name
        if (Test-Path -LiteralPath (Join-Path $target '.restored') -PathType Leaf) { continue }
        if (Test-Path -LiteralPath $target) {
            throw "Incomplete package directory exists: $target. Remove that directory and retry."
        }
        $archive = Join-Path $destination ($name + '.nupkg')
        $staging = Join-Path $destination ($name + '.staging-' + [guid]::NewGuid().ToString('N'))
        try {
            $url = 'https://api.nuget.org/v3-flatcontainer/{0}/{1}/{0}.{1}.nupkg' -f $package.Id.ToLowerInvariant(), $package.Version
            Invoke-WebRequest -Uri $url -OutFile $archive -UseBasicParsing -ErrorAction Stop
            [IO.Compression.ZipFile]::ExtractToDirectory($archive, $staging)
            [IO.File]::WriteAllText((Join-Path $staging '.restored'), $url)
            Move-Item -LiteralPath $staging -Destination $target -ErrorAction Stop
            Write-Output ('Restored {0} {1}' -f $package.Id, $package.Version)
        }
        finally {
            if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive -Force }
            if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
        }
    }
}
finally { [Net.ServicePointManager]::SecurityProtocol = $previousProtocol }
