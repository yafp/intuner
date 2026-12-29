#requires -Version 7.6

# BRWI: Windows app update reporting using explicit mappings and the public winget index.

function Get-IntunerWingetVersions {
    <#
    .SYNOPSIS
        Loads the public winget catalog into a local package/version lookup.
    .DESCRIPTION
        Downloads and verifies the signed full catalog, then reads its SQLite index locally. No Intune app names, IDs, or inventory are sent to the catalog service.
    .EXAMPLE
        Get-IntunerWingetVersions
    .EXAMPLE
        Get-Help Get-IntunerWingetVersions -Full
    .NOTES
        Requires Windows, network access, and the built-in Windows SQLite library. The catalog format can change.
    .LINK
        https://learn.microsoft.com/windows/package-manager/winget/
    #>
    if (-not ('IntunerWingetIndexReader' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class IntunerWingetIndexReader {
    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)] private static extern int sqlite3_open_v2(byte[] path, out IntPtr db, int flags, IntPtr vfs);
    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)] private static extern int sqlite3_prepare_v2(IntPtr db, byte[] sql, int length, out IntPtr statement, IntPtr tail);
    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)] private static extern int sqlite3_step(IntPtr statement);
    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)] private static extern IntPtr sqlite3_column_text(IntPtr statement, int column);
    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)] private static extern int sqlite3_column_bytes(IntPtr statement, int column);
    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)] private static extern int sqlite3_finalize(IntPtr statement);
    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)] private static extern int sqlite3_close(IntPtr db);
    private static string Text(IntPtr statement, int column) {
        IntPtr pointer = sqlite3_column_text(statement, column);
        if (pointer == IntPtr.Zero) return null;
        byte[] bytes = new byte[sqlite3_column_bytes(statement, column)];
        Marshal.Copy(pointer, bytes, 0, bytes.Length);
        return Encoding.UTF8.GetString(bytes);
    }
    public static Dictionary<string, string> Read(string path) {
        IntPtr db = IntPtr.Zero;
        IntPtr statement = IntPtr.Zero;
        try {
            int rc = sqlite3_open_v2(Encoding.UTF8.GetBytes(path + "\0"), out db, 1, IntPtr.Zero);
            if (rc != 0) throw new InvalidOperationException("Cannot open winget catalog (SQLite " + rc + ").");
            rc = sqlite3_prepare_v2(db, Encoding.UTF8.GetBytes("SELECT id, latest_version FROM packages\0"), -1, out statement, IntPtr.Zero);
            if (rc != 0) throw new InvalidOperationException("Unsupported winget catalog format (SQLite " + rc + ").");
            var result = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            while ((rc = sqlite3_step(statement)) == 100) {
                string id = Text(statement, 0);
                string version = Text(statement, 1);
                if (String.IsNullOrWhiteSpace(id) || String.IsNullOrWhiteSpace(version) || result.ContainsKey(id))
                    throw new InvalidOperationException("The winget catalog contains an invalid or duplicate package entry.");
                result.Add(id, version);
            }
            if (rc != 101) throw new InvalidOperationException("Cannot read winget catalog (SQLite " + rc + ").");
            return result;
        } finally {
            if (statement != IntPtr.Zero) sqlite3_finalize(statement);
            if (db != IntPtr.Zero) sqlite3_close(db);
        }
    }
}
'@ -ErrorAction Stop
    }
    $base = Join-Path ([System.IO.Path]::GetTempPath()) ('intuner-winget-' + [guid]::NewGuid().ToString('N'))
    $archivePath = $base + '.msix'
    $databasePath = $base + '.db'
    try {
        Invoke-WebRequest -Uri 'https://cdn.winget.microsoft.com/cache/source2.msix' -OutFile $archivePath -UseBasicParsing -TimeoutSec 120 -ErrorAction Stop
        $signature = Get-AuthenticodeSignature -LiteralPath $archivePath -ErrorAction Stop
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)O=Microsoft Corporation(?:,|$)') { throw 'The winget catalog signature is not valid or not signed by Microsoft.' }
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
        $archive = [System.IO.Compression.ZipFile]::OpenRead($archivePath)
        try {
            $entry = $archive.GetEntry('Public/index.db')
            if ($null -eq $entry -or $entry.Length -gt 100MB) { throw 'The winget catalog index is missing or unexpectedly large.' }
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $databasePath)
        }
        finally { $archive.Dispose() }
        return ,([IntunerWingetIndexReader]::Read($databasePath))
    }
    finally {
        if (Test-Path -LiteralPath $archivePath) { Remove-Item -LiteralPath $archivePath -Force }
        if (Test-Path -LiteralPath $databasePath) { Remove-Item -LiteralPath $databasePath -Force }
    }
}

function Get-IntunerAppUpdateCollection {
    <#
    .SYNOPSIS
        Retrieves an app inventory using the most selective supported query.
    .DESCRIPTION
        Tries filtered and selected queries first; only an unsupported-query response permits a less selective retry.
    .PARAMETER uris
        Ordered Graph collection URLs, from most selective to the unfiltered fallback.
    .EXAMPLE
        Get-IntunerAppUpdateCollection -Uris @('https://graph.microsoft.com/v1.0/deviceManagement/detectedApps')
    .EXAMPLE
        Get-Help Get-IntunerAppUpdateCollection -Full
    .NOTES
        The caller validates scopes. Authentication and transient failures never trigger fallback.
    .LINK
        https://learn.microsoft.com/graph/query-parameters
    #>
    param([Parameter(Mandatory)][string[]]$uris)
    for ($index = 0; $index -lt $uris.Count; $index++) {
        try {
            $items = @(Get-GraphCollection -Uri $uris[$index])
            return [pscustomobject]@{ Items = $items; UsedFallback = ($index -gt 0); QueryIndex = $index }
        }
        catch [System.OperationCanceledException] { throw }
        catch {
            $status = $_.Exception.Response.StatusCode
            $unsupported = if ($null -ne $status) { [int]$status -in @(400, 501) } else { $_.Exception.Message -match '(?i)\bHTTP\s*(400|501)\b|\bBadRequest\b|\bNotImplemented\b' }
            if (-not $unsupported -or $index -eq ($uris.Count - 1)) { throw }
        }
    }
}

function Show-IntunerAppUpdateReport {
    <#
    .SYNOPSIS
        Reports Windows Intune app packages and discovered device versions against winget.
    .DESCRIPTION
        Uses explicit mappings, Graph inventory, and the public winget index. Reports unmapped or unavailable versions as unknown and never changes applications or devices.
    .EXAMPLE
        Invoke-IntunerReport -Action { Show-IntunerAppUpdateReport }
    .EXAMPLE
        Get-Help Show-IntunerAppUpdateReport -Full
    .NOTES
        Discovered inventory may be stale or incomplete; beta is needed for Win32 displayVersion.
    .LINK
        https://learn.microsoft.com/intune/app-management/discovered-apps
    #>
    Show-IntunerHeader -View 'Reports -> Applications -> App updates -> Windows'
    if (-not (Test-GraphAccess -RequiredScopes @($script:appReportScopes + $script:deviceReportScopes | Sort-Object -Unique))) { return }
    try {
        $mappings = @(Get-IntunerAppUpdateMappings -Path $script:irAppUpdateMappingPath)
        $data = Invoke-WithSpinner -Action {
            $appInventory = Get-IntunerAppUpdateCollection -Uris @(
                'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?$select=id,displayName,displayVersion,msiInformation&$filter=isof(%27microsoft.graph.win32LobApp%27)'
                'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?$select=id,displayName,displayVersion,msiInformation'
                'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps'
            )
            $detectedInventory = Get-IntunerAppUpdateCollection -Uris @(
                'https://graph.microsoft.com/v1.0/deviceManagement/detectedApps?$select=id,displayName,publisher,version,deviceCount,platform&$filter=platform%20eq%20%27windows%27'
                'https://graph.microsoft.com/v1.0/deviceManagement/detectedApps?$select=id,displayName,publisher,version,deviceCount,platform'
                'https://graph.microsoft.com/v1.0/deviceManagement/detectedApps'
            )
            if (-not (Test-IntunerGraphFields -Records $appInventory.Items -Fields @('id', 'displayName', '@odata.type')) -or
                -not (Test-IntunerGraphFields -Records $detectedInventory.Items -Fields @('id', 'displayName', 'platform'))) {
                throw 'App inventory data unavailable: Graph omitted required fields.'
            }
            $apps = @($appInventory.Items | Where-Object { $_.'@odata.type' -eq '#microsoft.graph.win32LobApp' })
            if ($appInventory.QueryIndex -lt 2 -and @($apps | Where-Object {
                -not (Test-IntunerGraphFields -Records @($_) -Fields @('displayVersion')) -and
                -not (Test-IntunerGraphFields -Records @($_) -Fields @('msiInformation'))
            }).Count) {
                $fullInventory = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps')
                if (-not (Test-IntunerGraphFields -Records $fullInventory -Fields @('id', 'displayName', '@odata.type'))) { throw 'App inventory data unavailable: Graph omitted required fields.' }
                $apps = @($fullInventory | Where-Object { $_.'@odata.type' -eq '#microsoft.graph.win32LobApp' })
                $appInventory.UsedFallback = $true
            }
            $detected = @($detectedInventory.Items | Where-Object { $_.platform -eq 'windows' })
            $catalog = if ($mappings.Count) { Get-IntunerWingetVersions } else { @{} }
            $requests = @(foreach ($item in $detected) {
                $mapping = @($mappings | Where-Object { $_.DetectedName -and $_.DetectedName -ieq [string]$item.displayName -and $_.DetectedPublisher -ieq [string]$item.publisher } | Select-Object -First 1)
                if ($mapping.Count) { @{ Id = [string]$item.id; Url = ('/deviceManagement/detectedApps/{0}/managedDevices?$select=id,deviceName,operatingSystem' -f [uri]::EscapeDataString([string]$item.id)) } }
            })
            $devices = @{}
            foreach ($response in @(Get-IntunerBatchCollections -Collections $requests -ApiVersion 'v1.0')) { $devices[[string]$response.Request.Id] = $response }
            [pscustomobject]@{ Apps = $apps; Detected = $detected; Catalog = $catalog; Devices = $devices; UsedFallback = ($appInventory.UsedFallback -or $detectedInventory.UsedFallback) }
        }
        $rows = [System.Collections.Generic.List[object]]::new()
        $warnings = [System.Collections.Generic.List[string]]::new()
        if ($data.UsedFallback) { $warnings.Add('Graph did not support an optimized app inventory query; a less selective query was used.') }
        foreach ($mapping in $mappings) {
            if (-not $data.Catalog.ContainsKey($mapping.WingetId)) { $warnings.Add(('Package not found in winget catalog: {0}' -f $mapping.WingetId)) }
            if ($mapping.IntuneAppId -and -not @($data.Apps | Where-Object { [string]$_.id -ieq $mapping.IntuneAppId }).Count) { $warnings.Add(('Mapped Intune Win32 app not found: {0}' -f $mapping.IntuneAppId)) }
            if ($mapping.DetectedName -and -not @($data.Detected | Where-Object { [string]$_.displayName -ieq $mapping.DetectedName -and [string]$_.publisher -ieq $mapping.DetectedPublisher }).Count) { $warnings.Add(('Mapped Windows discovered app not found: {0} ({1})' -f $mapping.DetectedName, $mapping.DetectedPublisher)) }
        }
        foreach ($app in $data.Apps) {
            $mapping = @($mappings | Where-Object { $_.IntuneAppId -and $_.IntuneAppId -ieq [string]$app.id } | Select-Object -First 1)
            $latest = if ($mapping.Count -and $data.Catalog.ContainsKey($mapping[0].WingetId)) { [string]$data.Catalog[$mapping[0].WingetId] } else { '' }
            $version = if ($app.displayVersion) { [string]$app.displayVersion } else { [string]$app.msiInformation.productVersion }
            $rows.Add([pscustomobject]@{ Kind = 'Package'; Application = $app.displayName; Device = '-'; Version = $version; Latest = $latest; Status = (Compare-IntunerAppVersion -Installed $version -Latest $latest); Reference = [string]$app.id })
        }
        foreach ($item in $data.Detected) {
            $mapping = @($mappings | Where-Object { $_.DetectedName -and $_.DetectedName -ieq [string]$item.displayName -and $_.DetectedPublisher -ieq [string]$item.publisher } | Select-Object -First 1)
            $latest = if ($mapping.Count -and $data.Catalog.ContainsKey($mapping[0].WingetId)) { [string]$data.Catalog[$mapping[0].WingetId] } else { '' }
            $version = [string]$item.version
            $response = $data.Devices[[string]$item.id]
            if (-not $mapping.Count) {
                $rows.Add([pscustomobject]@{ Kind = 'Discovered'; Application = $item.displayName; Device = ('{0} reported' -f $item.deviceCount); Version = $version; Latest = ''; Status = 'Unknown'; Reference = [string]$item.publisher })
            }
            elseif ($null -eq $response -or $response.Errors.Count) {
                $reason = if ($null -eq $response) { 'Missing device response' } else { $response.Errors -join '; ' }
                $warnings.Add(('{0}: device inventory unavailable - {1}' -f $item.displayName, $reason))
                $rows.Add([pscustomobject]@{ Kind = 'Discovered'; Application = $item.displayName; Device = 'Unavailable'; Version = $version; Latest = $latest; Status = 'Unknown'; Reference = [string]$item.publisher })
            }
            else {
                $windowsDevices = @($response.Items | Where-Object { $_.operatingSystem -eq 'Windows' })
                if ($windowsDevices.Count -eq 0) {
                    $rows.Add([pscustomobject]@{ Kind = 'Discovered'; Application = $item.displayName; Device = 'None reported'; Version = $version; Latest = $latest; Status = 'Unknown'; Reference = [string]$item.publisher })
                }
                foreach ($device in $windowsDevices) {
                    $rows.Add([pscustomobject]@{ Kind = 'Device'; Application = $item.displayName; Device = $device.deviceName; Version = $version; Latest = $latest; Status = (Compare-IntunerAppVersion -Installed $version -Latest $latest); Reference = [string]$item.publisher })
                }
            }
        }
        Write-Host 'Package reference = Intune app ID; discovered/device reference = publisher.' -ForegroundColor White
        Write-Host 'Unknown includes unmapped apps, missing catalog entries, and unsupported version formats.' -ForegroundColor Yellow
        Write-Host 'Only Windows-labeled discoveries are shown. Inventory may be stale or incomplete; latest does not mean approved.' -ForegroundColor Yellow
        if (-not $mappings.Count) { Write-Host ('No mappings configured. Edit {0} and reload.' -f $script:irAppUpdateMappingPath) -ForegroundColor Yellow }
        Write-IntunerTable -Rows @($rows.ToArray() | Sort-Object Kind, Application, Device, Version) -Property @('Application', 'Status', 'Device', 'Version', 'Latest', 'Kind', 'Reference')
        Write-IntunerReportWarnings -Warnings $warnings.ToArray()
    }
    catch { Write-Host ('App update report failed: {0}' -f (Get-GraphErrorDetail -ErrorRecord $_)) -ForegroundColor Red }
    Wait-IntunerReport -ReturnMenu 'Application Reports'
}
