#requires -Version 7.6
<#
.SYNOPSIS
    Restores the integrity-pinned Terminal.Gui 2.6.0 runtime packages.
.DESCRIPTION
    Downloads each pinned NuGet archive over HTTPS, verifies its SHA-256,
    extracts it to a staging directory, validates the selected managed/native
    assets, then atomically publishes the package directory. Startup never
    restores packages automatically.
.PARAMETER Destination
    Package installation directory. Defaults to src\lib\TerminalGui.
.PARAMETER ManifestPath
    Dependency manifest. Defaults to src\TerminalGui.Dependencies.psd1.
.PARAMETER PackageSource
    Optional local directory of package archives, primarily for offline testing.
.EXAMPLE
    .\tests\Restore-IntunerTerminalGui.ps1

    Restores verified packages from NuGet.org.
.EXAMPLE
    .\tests\Restore-IntunerTerminalGui.ps1 -Verbose

    Restores packages and reports retry information.
.NOTES
    Requires PowerShell 7.6 or newer and internet access unless PackageSource is supplied.
.LINK
    https://www.nuget.org/packages/Terminal.Gui/2.6.0
#>
[CmdletBinding()]
param(
    [string]$Destination = (Join-Path (Split-Path -Parent $PSScriptRoot) 'src\lib\TerminalGui'),
    [string]$ManifestPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'src\TerminalGui.Dependencies.psd1'),
    [string]$PackageSource
)

$ErrorActionPreference = 'Stop'
$manifest = Import-PowerShellDataFile -LiteralPath $ManifestPath

function Assert-RestoredPackage26 {
    param([string]$Directory, [hashtable]$Package, [hashtable]$Manifest)
    $marker = Join-Path $Directory '.restored'
    if (-not (Test-Path -LiteralPath $marker -PathType Leaf) -or
        [IO.File]::ReadAllText($marker).Trim() -ne $Package.Sha256) {
        throw "Incomplete or unverified package directory: $Directory. Remove that directory and retry."
    }
    Assert-PackageAssets26 $Directory $Package $Manifest
}

function Assert-PackageAssets26 {
    param([string]$Directory, [hashtable]$Package, [hashtable]$Manifest)
    $assets = @(@{ Path = $Package.Assembly; Sha256 = $Package.AssemblySha256 })
    if ($Package.Id -eq 'Onigwrap') {
        foreach ($runtime in @('win-x64', 'win-x86', 'win-arm64')) {
            $assets += @{ Path = $Manifest.Native[$runtime]; Sha256 = $Manifest.NativeSha256[$runtime] }
        }
    }
    $root = [IO.Path]::GetFullPath($Directory).TrimEnd('\') + '\'
    foreach ($asset in $assets) {
        if ([string]::IsNullOrWhiteSpace($asset.Path) -or $asset.Sha256 -notmatch '^[A-Fa-f0-9]{64}$') {
            throw "Missing or invalid asset metadata for $($Package.Id)."
        }
        $path = [IO.Path]::GetFullPath((Join-Path $Directory $asset.Path))
        if (-not $path.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Asset escapes package directory: $($asset.Path)"
        }
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Missing asset: $path. Remove the package directory and retry."
        }
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $asset.Sha256) {
            throw "Asset hash mismatch: $path. Remove the package directory and retry."
        }
    }
}

if (@($manifest.Packages).Count -eq 0) { throw 'The dependency manifest has no packages.' }
[void][IO.Directory]::CreateDirectory($Destination)
foreach ($package in $manifest.Packages) {
    if ($package.Id -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$' -or
        $package.Version -notmatch '^\d+\.\d+\.\d+(?:-[A-Za-z0-9.-]+)?$' -or
        $package.Sha256 -notmatch '^[A-Fa-f0-9]{64}$' -or
        $package.Assembly -notmatch '^[A-Za-z0-9._\\-]+\.dll$' -or
        $package.AssemblySha256 -notmatch '^[A-Fa-f0-9]{64}$') {
        throw "Invalid package metadata: $($package.Id) $($package.Version)"
    }
    $name = '{0}.{1}' -f $package.Id.ToLowerInvariant(), $package.Version
    $target = Join-Path $Destination $name
    $lockInput = [Text.Encoding]::UTF8.GetBytes([IO.Path]::GetFullPath($target).ToUpperInvariant())
    $lockName = 'Local\IntunerTerminalGuiRestore-' + [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($lockInput))
    $mutex = [Threading.Mutex]::new($false, $lockName)
    $acquired = $false
    try {
        try { $acquired = $mutex.WaitOne([TimeSpan]::FromMinutes(2)) }
        catch [Threading.AbandonedMutexException] {
            $acquired = $true
            Write-Warning "A previous restore was interrupted while processing $name; validating its result."
        }
        if (-not $acquired) { throw "Timed out waiting for another restore of $name." }
        if (Test-Path -LiteralPath $target) {
            Assert-RestoredPackage26 $target $package $manifest
            Write-Output "Verified $name"
            continue
        }
        $id = [guid]::NewGuid().ToString('N')
        $archive = Join-Path $Destination ($name + '.download-' + $id + '.nupkg')
        $staging = Join-Path $Destination ($name + '.staging-' + $id)
        try {
            if ($PackageSource) {
                Copy-Item -LiteralPath (Join-Path $PackageSource ($name + '.nupkg')) -Destination $archive
            }
            else {
                $url = 'https://api.nuget.org/v3-flatcontainer/{0}/{1}/{0}.{1}.nupkg' -f $package.Id.ToLowerInvariant(), $package.Version
                Invoke-WebRequest -Uri $url -OutFile $archive -ErrorAction Stop
            }
            if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $package.Sha256) {
                throw "Package hash mismatch: $name"
            }
            [IO.Compression.ZipFile]::ExtractToDirectory($archive, $staging)
            Assert-PackageAssets26 $staging $package $manifest
            [IO.File]::WriteAllText((Join-Path $staging '.restored'), $package.Sha256)
            for ($attempt = 0; ; $attempt++) {
                try {
                    [IO.Directory]::Move($staging, $target)
                    break
                }
                catch {
                    $cause = $_.Exception.InnerException
                    if ($attempt -ge 4 -or (Test-Path -LiteralPath $target) -or
                        ($cause -isnot [IO.IOException] -and $cause -isnot [UnauthorizedAccessException])) { throw }
                    Write-Verbose "Retrying package move for $name after: $($cause.Message)"
                    Start-Sleep -Milliseconds (100 * [Math]::Pow(2, $attempt))
                }
            }
            Write-Output "Restored $name"
        }
        finally {
            if (Test-Path -LiteralPath $archive -PathType Leaf) { Remove-Item -LiteralPath $archive -Force }
            if (Test-Path -LiteralPath $staging -PathType Container) { Remove-Item -LiteralPath $staging -Recurse -Force }
        }
    }
    finally {
        if ($acquired) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}
