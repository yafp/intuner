#requires -Version 7.6

# Validation and version comparison helpers for Windows app update reporting.

function Get-IntunerAppUpdateMappings {
    <#
    .SYNOPSIS
        Reads and validates the explicitly configured app mappings.
    .DESCRIPTION
        Reads the Mappings array from a PowerShell data file. Rejects incomplete,
        invalid, and duplicate mappings so unrelated products are not matched by guesswork.
    .PARAMETER path
        Path to the PowerShell data file containing Mappings.
    .EXAMPLE
        Get-IntunerAppUpdateMappings -Path '.\src\AppUpdateMappings.psd1'

        Reads the project's app update mappings from the repository root.
    .EXAMPLE
        Get-Help Get-IntunerAppUpdateMappings -Full

        Displays help for the mapping validator.
    .NOTES
        Intune app IDs and discovered app name/publisher pairs are optional individually, but at least one target is required.
    .LINK
        https://learn.microsoft.com/powershell/module/microsoft.powershell.utility/import-powershelldatafile
    #>
    param([Parameter(Mandatory)][string]$path)
    $data = Import-PowerShellDataFile -Path $path -ErrorAction Stop
    if (-not $data.ContainsKey('Mappings')) { throw 'App update mapping file must contain Mappings.' }
    $ids = @{}
    $detectedKeys = @{}
    $result = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in @($data.Mappings)) {
        if ($entry -isnot [System.Collections.IDictionary]) { throw 'Each app update mapping must be a hashtable.' }
        $wingetId = ([string]$entry.WingetId).Trim()
        $appId = ([string]$entry.IntuneAppId).Trim()
        $name = ([string]$entry.DetectedName).Trim()
        $publisher = ([string]$entry.DetectedPublisher).Trim()
        if ($wingetId -notmatch '^[A-Za-z0-9][A-Za-z0-9._+-]*$') { throw 'Each mapping needs a valid winget package ID.' }
        $guid = [guid]::Empty
        if ($appId -and -not [guid]::TryParse($appId, [ref]$guid)) { throw ('Invalid Intune app ID in mapping for {0}.' -f $wingetId) }
        if ([bool]$name -ne [bool]$publisher -or (-not $appId -and -not $name)) { throw ('Mapping for {0} needs an Intune app ID, a discovered name and publisher, or both.' -f $wingetId) }
        if ($appId) {
            $appId = $guid.ToString()
            if ($ids.ContainsKey($appId)) { throw ('Duplicate Intune app ID in mapping: {0}' -f $appId) }
            $ids[$appId] = $true
        }
        if ($name) {
            $key = '{0}{1}{2}' -f $name.ToLowerInvariant(), [char]0, $publisher.ToLowerInvariant()
            if ($detectedKeys.ContainsKey($key)) { throw ('Duplicate discovered app name and publisher in mapping: {0}' -f $name) }
            $detectedKeys[$key] = $true
        }
        $result.Add([pscustomobject]@{ WingetId = $wingetId; IntuneAppId = $appId; DetectedName = $name; DetectedPublisher = $publisher })
    }
    return $result.ToArray()
}

function Compare-IntunerAppVersion {
    <#
    .SYNOPSIS
        Compares numeric dotted application versions conservatively.
    .DESCRIPTION
        Returns Outdated, Current, Newer, or Unknown; nonnumeric or missing versions are not guessed.
    .PARAMETER installed
        Reported package or device version.
    .PARAMETER latest
        Latest version in the selected winget package.
    .EXAMPLE
        Compare-IntunerAppVersion -Installed '1.2' -Latest '1.3'

        Returns Outdated because the installed version is older.
    .EXAMPLE
        Get-Help Compare-IntunerAppVersion -Full

        Displays help for the version comparison helper.
    .NOTES
        Numeric segments are compared without integer overflow; missing trailing segments are zero.
    .LINK
        https://learn.microsoft.com/windows/package-manager/winget/
    #>
    param([AllowEmptyString()][string]$installed, [AllowEmptyString()][string]$latest)
    if ($installed -notmatch '^\d+(?:\.\d+)*$' -or $latest -notmatch '^\d+(?:\.\d+)*$') { return 'Unknown' }
    $left = $installed.Split('.')
    $right = $latest.Split('.')
    for ($i = 0; $i -lt [math]::Max($left.Count, $right.Count); $i++) {
        $a = if ($i -lt $left.Count) { $left[$i].TrimStart('0') } else { '' }
        $b = if ($i -lt $right.Count) { $right[$i].TrimStart('0') } else { '' }
        if ($a.Length -lt $b.Length) { return 'Outdated' }
        if ($a.Length -gt $b.Length) { return 'Newer' }
        $comparison = [string]::CompareOrdinal($a, $b)
        if ($comparison -lt 0) { return 'Outdated' }
        if ($comparison -gt 0) { return 'Newer' }
    }
    return 'Current'
}

Export-ModuleMember -Function 'Get-IntunerAppUpdateMappings', 'Compare-IntunerAppVersion'
