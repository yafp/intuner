#requires -Version 7.6

# Native UI backend. Feature modules retain ownership of Graph calls and actions.
$script:irTerminalGuiActive = $false
$script:irTerminalGuiSession = $null

function Get-IntunerTerminalGuiBridge26 {
    <#
    .SYNOPSIS
        Loads the Terminal.Gui bridge and its isolated dependency set.
    .DESCRIPTION
        Verifies pinned assembly assets and bridge source files, compiles the bridge to a temporary file, and loads Terminal.Gui 2 dependencies in a dedicated assembly load context. No packages are installed or downloaded.
    .PARAMETER bridgePath
        Path to the bridge's shared-using source file; other C# files in the same directory are compiled with it.
    .PARAMETER packages
        Pinned packages and managed asset metadata.
    .PARAMETER nativePath
        Architecture-specific Onigwrap native library.
    .PARAMETER nativeSha256
        Pinned SHA-256 for the native library.
    .EXAMPLE
        Get-IntunerTerminalGuiBridge26 -BridgePath $bridgePath -Packages $packages -NativePath $nativePath -NativeSha256 $hash
    .EXAMPLE
        Get-Help Get-IntunerTerminalGuiBridge26 -Full
    .NOTES
        Private loader for the PowerShell 7.6+ Terminal.Gui 2.6 adapter.
    .LINK
        https://www.nuget.org/packages/Terminal.Gui/2.6.0
    #>
    param(
        [Parameter(Mandatory)][string]$bridgePath,
        [Parameter(Mandatory)][object[]]$packages,
        [Parameter(Mandatory)][string]$nativePath,
        [Parameter(Mandatory)][string]$nativeSha256
    )
    if (-not ('IntunerTerminalGuiBridgeLoader26' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Runtime.Loader;
using System.Security.Cryptography;
using System.Threading;

public sealed class IntunerTerminalGuiBridgeLoader26 : AssemblyLoadContext
{
    private readonly Dictionary<string, (string Path, string Hash, AssemblyName Identity)> assemblies = new(StringComparer.OrdinalIgnoreCase);
    private readonly string nativePath;
    private readonly string nativeHash;
    private static readonly Dictionary<string, Assembly> loaded = new(StringComparer.Ordinal);
    private static readonly object gate = new();
    private static readonly SemaphoreSlim compilationGate = new(1, 1);

    private IntunerTerminalGuiBridgeLoader26(string[] paths, string[] hashes, string nativePath, string nativeHash) : base(isCollectible: false)
    {
        if (paths.Length != hashes.Length) throw new ArgumentException("Dependency paths and hashes do not match.");
        for (int i = 0; i < paths.Length; i++)
        {
            var identity = AssemblyName.GetAssemblyName(paths[i]);
            if (!assemblies.TryAdd(identity.Name, (paths[i], hashes[i], identity)))
                throw new InvalidOperationException("Duplicate dependency assembly: " + identity.Name);
        }
        this.nativePath = nativePath;
        this.nativeHash = nativeHash;
    }

    protected override Assembly Load(AssemblyName name)
    {
        if (!assemblies.TryGetValue(name.Name, out var dependency)) return null;
        if (name.Version != null && dependency.Identity.Version < name.Version)
            throw new FileLoadException("Incompatible dependency version: " + name.FullName);
        var token = name.GetPublicKeyToken();
        if (token?.Length > 0)
        {
            var dependencyToken = dependency.Identity.GetPublicKeyToken();
            if (dependencyToken == null || !token.AsSpan().SequenceEqual(dependencyToken))
                throw new FileLoadException("Incompatible dependency identity: " + name.FullName);
        }
        if (!string.IsNullOrEmpty(name.CultureName) &&
            !string.Equals(name.CultureName, dependency.Identity.CultureName, StringComparison.OrdinalIgnoreCase))
            throw new FileLoadException("Incompatible dependency culture: " + name.FullName);
        using var stream = new MemoryStream(ReadVerified(dependency.Path, dependency.Hash), writable: false);
        return LoadFromStream(stream);
    }

    protected override IntPtr LoadUnmanagedDll(string name)
    {
        if (!name.Equals("libonigwrap", StringComparison.OrdinalIgnoreCase)) return IntPtr.Zero;
        ReadVerified(nativePath, nativeHash);
        return LoadUnmanagedDllFromPath(nativePath);
    }

    private static byte[] ReadVerified(string path, string expectedHash)
    {
        var bytes = File.ReadAllBytes(path);
        var actualHash = Convert.ToHexString(SHA256.HashData(bytes));
        if (!string.Equals(actualHash, expectedHash, StringComparison.OrdinalIgnoreCase))
            throw new FileLoadException("Dependency asset hash mismatch: " + path);
        return bytes;
    }

    public static void EnterCompilation() => compilationGate.Wait();
    public static void ExitCompilation() => compilationGate.Release();

    public static Assembly Find(string key)
    {
        lock (gate) return loaded.TryGetValue(key, out var result) ? result : null;
    }

    public static Assembly LoadBridge(string key, byte[] bridge, string[] paths, string[] hashes, string nativePath, string nativeHash)
    {
        lock (gate)
        {
            if (loaded.TryGetValue(key, out var result)) return result;
            var context = new IntunerTerminalGuiBridgeLoader26(paths, hashes, nativePath, nativeHash);
            using var stream = new MemoryStream(bridge, writable: false);
            result = context.LoadFromStream(stream);
            loaded.Add(key, result);
            return result;
        }
    }
}
'@ -ErrorAction Stop
    }
    if ([Environment]::Version.Major -lt 10) {
        throw 'Terminal.Gui 2.6 requires PowerShell 7.6 or newer (.NET 10 or newer).'
    }
    $resolvedBridge = (Resolve-Path -LiteralPath $bridgePath -ErrorAction Stop).Path
    $resolvedNative = [IO.Path]::GetFullPath($nativePath)
    $paths = @()
    $hashes = @()
    $seenNames = @{}
    $identity = [System.Collections.Generic.List[string]]::new()
    foreach ($package in $packages) {
        $name = '{0}.{1}' -f $package.Id.ToLowerInvariant(), $package.Version
        $packageDirectory = Join-Path (Join-Path $script:irTerminalGuiSourcePath 'lib\TerminalGui') $name
        $assemblyPath = [IO.Path]::GetFullPath((Join-Path $packageDirectory $package.Assembly))
        $marker = Join-Path $packageDirectory '.restored'
        if (-not (Test-Path -LiteralPath $marker -PathType Leaf) -or
            [IO.File]::ReadAllText($marker).Trim() -ne $package.Sha256) {
            throw "Terminal.Gui dependency $name is not restored or its marker is invalid. Run .\tests\Restore-IntunerTerminalGui.ps1, then restart INTUNER."
        }
        if ($package.AssemblySha256 -notmatch '^[A-Fa-f0-9]{64}$' -or
            -not (Test-Path -LiteralPath $assemblyPath -PathType Leaf) -or
            (Get-FileHash -LiteralPath $assemblyPath -Algorithm SHA256 -ErrorAction Stop).Hash -ne $package.AssemblySha256) {
            throw "Terminal.Gui dependency asset is missing or changed: $assemblyPath. Restore packages again."
        }
        $assemblyName = [Reflection.AssemblyName]::GetAssemblyName($assemblyPath)
        if ($seenNames.ContainsKey($assemblyName.Name)) { throw "Duplicate Terminal.Gui dependency assembly: $($assemblyName.Name)" }
        $seenNames[$assemblyName.Name] = $true
        $paths += $assemblyPath
        $hashes += $package.AssemblySha256
        $identity.Add("$($package.Id)|$($package.Version)|$assemblyPath|$($package.Sha256)|$($package.AssemblySha256)")
    }
    if ($nativeSha256 -notmatch '^[A-Fa-f0-9]{64}$' -or
        -not (Test-Path -LiteralPath $resolvedNative -PathType Leaf) -or
        (Get-FileHash -LiteralPath $resolvedNative -Algorithm SHA256 -ErrorAction Stop).Hash -ne $nativeSha256) {
        throw "Terminal.Gui native dependency is missing or changed: $resolvedNative. Restore packages again."
    }
    $identity.Add("native|$resolvedNative|$nativeSha256")
    $bridgeDirectory = Split-Path -Parent $resolvedBridge
    $sourcePaths = @($resolvedBridge) + @(Get-ChildItem -LiteralPath $bridgeDirectory -Filter '*.cs' -File |
        Where-Object { $_.FullName -ne $resolvedBridge } | Sort-Object Name | Select-Object -ExpandProperty FullName)
    if ($sourcePaths.Count -lt 2) { throw 'The Terminal.Gui bridge source files are missing. Restore the project files.' }
    $sourceParts = [System.Collections.Generic.List[string]]::new()
    foreach ($sourcePath in $sourcePaths) {
        $sourceHash = (Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256 -ErrorAction Stop).Hash
        $sourceParts.Add([IO.File]::ReadAllText($sourcePath))
        if ((Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256 -ErrorAction Stop).Hash -ne $sourceHash) {
            throw 'The Terminal.Gui bridge changed while loading. Start INTUNER again.'
        }
        $identity.Add("source|$([IO.Path]::GetFileName($sourcePath))|$sourceHash")
    }
    $currentSources = @(Get-ChildItem -LiteralPath $bridgeDirectory -Filter '*.cs' -File | Sort-Object Name | Select-Object -ExpandProperty FullName)
    if ((@($sourcePaths | Sort-Object) -join "`n") -cne ($currentSources -join "`n")) { throw 'The Terminal.Gui bridge changed while loading. Start INTUNER again.' }
    $bridgeSource = $sourceParts -join [Environment]::NewLine
    if (-not $bridgeSource.Contains('namespace Intuner.TerminalGui')) { throw 'The Terminal.Gui bridge namespace is missing.' }
    $identityBytes = [Text.Encoding]::UTF8.GetBytes(($identity.ToArray() | ConvertTo-Json -Compress))
    $identityHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($identityBytes))
    $key = $identityHash
    $bridgeNamespace = 'Intuner.TerminalGui.H{0}' -f $key
    [IntunerTerminalGuiBridgeLoader26]::EnterCompilation()
    try {
        $assembly = [IntunerTerminalGuiBridgeLoader26]::Find($key)
        if ($null -eq $assembly) {
            $source = $bridgeSource.Replace('namespace Intuner.TerminalGui', "namespace $bridgeNamespace")
            $dependencyNames = @{}
            foreach ($path in $paths) { $dependencyNames[[IO.Path]::GetFileName($path)] = $true }
            $references = @($paths) + @(Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' -File |
                Where-Object { -not $dependencyNames.ContainsKey($_.Name) } | Select-Object -ExpandProperty FullName)
            $tempRoot = [IO.Path]::GetTempPath()
            $output = Join-Path $tempRoot ('intuner-bridge-' + [guid]::NewGuid().ToString('N') + '.dll')
            try {
                # The multiline record-details view still uses Terminal.Gui's obsolete TextView API.
                Add-Type -TypeDefinition $source -ReferencedAssemblies $references -OutputAssembly $output -CompilerOptions '/nowarn:1701,0618' -ErrorAction Stop
                $assemblyHashes = @($hashes)
                $assembly = [IntunerTerminalGuiBridgeLoader26]::LoadBridge($key, [IO.File]::ReadAllBytes($output),
                    [string[]]$paths, [string[]]$assemblyHashes, $resolvedNative, $nativeSha256)
            }
            finally {
                if (Test-Path -LiteralPath $output -PathType Leaf) { Remove-Item -LiteralPath $output -Force -ErrorAction Stop }
            }
        }
    }
    finally { [IntunerTerminalGuiBridgeLoader26]::ExitCompilation() }
    return [pscustomobject]@{
        Identity = $key
        Session = $assembly.GetType("$bridgeNamespace.Session", $true)
        Screen = $assembly.GetType("$bridgeNamespace.Screen", $true)
        Grid = $assembly.GetType("$bridgeNamespace.Grid", $true)
        StyledLine = $assembly.GetType("$bridgeNamespace.StyledLine", $true)
        Shortcut = $assembly.GetType("$bridgeNamespace.Shortcut", $true)
    }
}

function Initialize-IntunerTerminalGui {
    <#
    .SYNOPSIS
        Loads the explicitly restored Terminal.Gui dependencies.
    .DESCRIPTION
        Loads the pinned Terminal.Gui 2.6 dependency closure into an isolated context and compiles each bridge/dependency identity once per process. Never installs or downloads software.
    .EXAMPLE
        Initialize-IntunerTerminalGui

        Loads the backend without connecting to Graph.
    .EXAMPLE
        Get-Help Initialize-IntunerTerminalGui -Full

        Shows dependency-loading help.
    .NOTES
        Terminal.Gui 2.6 and its runtime dependencies are pinned for PowerShell 7.6 and newer.
    .LINK
        https://www.nuget.org/packages/Terminal.Gui/2.6.0
    #>
    $basePath = Join-Path $script:irTerminalGuiSourcePath 'lib\TerminalGui'
    $dependencyManifestPath = Join-Path $script:irTerminalGuiSourcePath 'TerminalGui.Dependencies.psd1'
    if (-not (Test-Path -LiteralPath $dependencyManifestPath -PathType Leaf)) {
        throw 'The Terminal.Gui dependency manifest is missing. Restore the project files, then restart INTUNER.'
    }
    $configuration = Import-PowerShellDataFile -LiteralPath $dependencyManifestPath -ErrorAction Stop
    $terminalPackages = @($configuration.Packages | Where-Object Id -eq 'Terminal.Gui')
    $onigPackages = @($configuration.Packages | Where-Object Id -eq 'Onigwrap')
    if ($terminalPackages.Count -ne 1 -or $terminalPackages[0].Version -ne '2.6.0' -or
        $onigPackages.Count -ne 1 -or $configuration.Native.Count -eq 0) {
        throw 'The Terminal.Gui dependency manifest must pin Terminal.Gui 2.6.0 and one Onigwrap package with native assets.'
    }
    $architecture = [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture.ToString().ToLowerInvariant()
    $runtime = "win-$architecture"
    if (-not $configuration.Native.ContainsKey($runtime) -or -not $configuration.NativeSha256.ContainsKey($runtime)) {
        throw "Terminal.Gui has no native Onigwrap asset for $runtime."
    }
    $onigName = 'onigwrap.{0}' -f $onigPackages[0].Version
    $nativePath = Join-Path (Join-Path $basePath $onigName) $configuration.Native[$runtime]
    $bridgePath = Join-Path $script:irTerminalGuiSourcePath 'TerminalGui\IntunerTerminalGui.cs'
    $bridge = Get-IntunerTerminalGuiBridge26 -BridgePath $bridgePath -Packages $configuration.Packages `
        -NativePath $nativePath -NativeSha256 $configuration.NativeSha256[$runtime]
    $script:irTerminalGuiSessionType = $bridge.Session
    $script:irTerminalGuiScreenType = $bridge.Screen
    $script:irTerminalGuiGridType = $bridge.Grid
    $script:irTerminalGuiStyledLineType = $bridge.StyledLine
    $script:irTerminalGuiShortcutType = $bridge.Shortcut
    $script:irTerminalGuiBridgeIdentity = $bridge.Identity
}

function ConvertTo-IntunerTerminalGuiTable {
    <#
    .SYNOPSIS
        Projects structured lookup rows into a native table.
    .DESCRIPTION
        Keeps every supplied record and column, independent of terminal size. Display strings do not replace the original Graph objects.
    .PARAMETER rows
        Structured rows already loaded by a feature.
    .PARAMETER property
        Column names in display order.
    .EXAMPLE
        ConvertTo-IntunerTerminalGuiTable -Rows @([pscustomobject]@{ Name = 'PC-1' }) -Property Name

        Creates a one-row native table.
    .EXAMPLE
        Get-Help ConvertTo-IntunerTerminalGuiTable -Full

        Shows projection help.
    .NOTES
        Control characters are removed from display cells, not from source objects.
    .LINK
        https://learn.microsoft.com/dotnet/api/system.data.datatable
    #>
    param([AllowEmptyCollection()][object[]]$rows, [Parameter(Mandatory)][string[]]$property)
    $table = [System.Data.DataTable]::new()
    foreach ($name in $property) { [void]$table.Columns.Add($name, [string]) }
    foreach ($row in $rows) {
        $values = @($property | ForEach-Object { ([string]$row.$_) -replace '[\x00-\x1f\x7f]', ' ' })
        [void]$table.Rows.Add([object[]]$values)
    }
    return ,$table
}

function Get-IntunerMenuHelp {
    <#
    .SYNOPSIS
        Builds local contextual help for a menu option.
    .DESCRIPTION
        Describes the selected workflow and its Graph requirements without connecting to Graph.
    .PARAMETER view
        Current menu breadcrumb.
    .PARAMETER option
        Structured menu option with a key and label.
    .EXAMPLE
        Get-IntunerMenuHelp -View 'Main Menu' -Option @{ Key = 'S'; Text = 'Settings' }

        Describes the local settings menu.
    .EXAMPLE
        Get-Help Get-IntunerMenuHelp -Full

        Shows the helper documentation.
    .NOTES
        Scopes for category-dependent workflows are derived from their local definitions.
    .LINK
        https://learn.microsoft.com/graph/permissions-reference
    #>
    param([Parameter(Mandatory)][string]$view, [Parameter(Mandatory)]$option)

    $text = [string]$option.Text
    $description = ''
    $requirement = 'No authentication or live tenant is required.'
    $scopes = @()
    $scopeNote = ''
    if ($view -eq 'Main Menu') {
        switch ([string]$option.Key) {
            '1' { $description = 'Search inventory by category, or open device and user lookup.'; $scopeNote = 'Depend on the selected workflow.' }
            '2' { $description = 'Browse application, device, policy and script reports.'; $scopeNote = 'Depend on the report selected.' }
            '3' { $description = 'Search available Settings Catalog definitions and their metadata.'; $scopes = $script:policyReportScopes }
            '4' { $description = 'Explore Intune audit events and administrative changes.'; $scopes = $script:auditHistoryScopes }
            'A' { $description = 'View application information and Graph permissions. Optional permission and reconnect actions require authentication.' }
            'S' { $description = 'Change the theme, timing, data status and notification preferences.' }
            'H' { $description = 'View the Intune service health overview and issues.'; $scopes = $script:serviceHealthScopes; $scopeNote = 'An authorized service-health role is also required.' }
            'N' { $description = 'Browse Microsoft Intune production and development news.' }
            'E' { $description = 'Exit, with an option to disconnect an existing Graph session.' }
        }
        if ([string]$option.Key -in @('1', '2', '3', '4', 'H')) { $requirement = 'Authentication and a live tenant are required.' }
    }
    elseif ($view -eq 'Intune News') {
        $description = if ($option.Key -eq 'P') { 'Open Microsoft Intune production news in a browser.' } else { 'Open Microsoft Intune features in development in a browser.' }
    }
    elseif ($view -in @('Search', 'Global Search')) {
        $description = if ($option.Key -eq '9') { 'Find a user and inspect the profile and related data.' }
            elseif ($option.Key -eq 'M') { 'Choose multiple inventory categories to search.' }
            elseif ($option.Key -eq '0') { 'Search all available inventory categories.' }
            else { 'Search the selected Intune inventory category by name.' }
        $categories = @(Get-IntunerSearchCategories)
        if ($option.Key -eq '9') { $scopes = $script:userLookupScopes; $scopeNote = 'Related device data may require additional device permissions.' }
        elseif ($option.Key -eq 'M') { $scopeNote = 'Depend on the categories selected.' }
        else { $scopes = @($categories | Where-Object { $option.Key -eq '0' -or $_.Name -eq $text } | ForEach-Object { $_.Scopes } | Sort-Object -Unique) }
        $requirement = 'Authentication and a live tenant are required for the search.'
    }
    elseif ($view -eq 'Reports -> Hygiene Scanner') {
        $description = 'Review findings for {0}. The scan does not modify or delete objects.' -f $text.ToLowerInvariant()
        $check = @(Get-IntunerHygieneChecks | Where-Object { $_.Name -eq $text } | Select-Object -First 1)
        if ($check.Count) {
            $scopes = @(Get-IntunerSearchCategories | Where-Object { $_.Name -in $check[0].Categories } | ForEach-Object { $_.Scopes })
            if ($check[0].Id -eq 5) { $scopes += $script:appAuditScopes }
            $scopes = @($scopes | Sort-Object -Unique)
        }
        $requirement = 'Authentication and a live tenant are required for the scan.'
    }
    elseif ($view -eq 'Audit Log') {
        $description = 'Query Intune audit events for {0}. Results depend on retention and RBAC.' -f $text.ToLowerInvariant()
        $scopes = $script:auditHistoryScopes
        $requirement = 'Authentication and a live tenant are required for the query.'
    }
    elseif ($view -like 'Reports -> *') {
        $requirement = 'Authentication and a live tenant are required for reports.'
        if ($view -eq 'Reports -> Report Categories') {
            $description = 'Browse {0} reports.' -f $text.ToLowerInvariant()
            $scopeNote = 'Depend on the report selected.'
        }
        elseif ($view -like '*Platform selection') {
            $description = if ($text -eq 'Multiple platforms') { 'Choose multiple platforms for this report.' } else { 'Run this report for {0}.' -f $text }
            if ($view -like '*App overview and assignment audit*') { $scopes = @($script:appReportScopes + $script:deviceReportScopes) }
            elseif ($view -like '*Compliance policies*') { $scopes = @($script:policyReportScopes + $script:deviceReportScopes) }
            else { $scopes = $script:deviceReportScopes }
        }
        elseif ($view -like '*View selection') {
            $description = if ($text -eq 'Default view') { 'Show the standard sync-age buckets.' } else { 'Show devices older than a chosen sync-age threshold.' }
            $scopes = $script:deviceReportScopes
        }
        elseif ($view -eq 'Reports -> Devices') {
            $descriptions = @{
                'Device Compliance' = 'Summarize device compliance and optionally inspect policy causes.'
                'OS Versions' = 'Summarize managed-device operating system versions.'
                'Hardware Models' = 'Summarize managed devices by manufacturer and model.'
                'Device Sync Age' = 'Group devices by last sync age or use a custom threshold.'
                'Enrollment-Age' = 'Summarize device enrollment age by platform.'
                'Duplicated devices' = 'Find devices sharing a serial number.'
                'Battery Capacity' = 'Review Windows device battery capacity.'
                'Primary user - none' = 'Find Windows devices without a primary user.'
                'Primary user - mismatches' = 'Find devices whose primary user differs from the last signed-in user.'
            }
            $description = $descriptions[$text]
            $scopes = $script:deviceReportScopes
            if ($text -eq 'Device Compliance') { $scopeNote = 'The policy drill-down also requires DeviceManagementConfiguration.Read.All.' }
            elseif ($text -eq 'Primary user - mismatches') { $scopes = @($script:deviceReportScopes + $script:userLookupScopes) }
        }
        elseif ($view -eq 'Reports -> Policies') {
            $description = 'Review compliance policies and their device status.'
            $scopes = @($script:policyReportScopes + $script:deviceReportScopes)
        }
        elseif ($view -eq 'Reports -> Scripts') {
            $description = switch ($text) {
                'Remediations' { 'Review Windows remediation assignments and execution results.' }
                'Remediation failures' { 'Review failed Windows remediation results.' }
                'Platform scripts' { 'Review Windows platform script assignments and results.' }
            }
            $scopes = $script:scriptReportScopes
        }
        elseif ($view -eq 'Reports -> Applications') {
            $description = switch ($text) {
                'Deployment Health' { 'Review application deployment health.' }
                'App overview and assignment audit' { 'Review applications by platform and optionally audit assignments.' }
                'App updates - Windows only' { 'Review available Windows application updates.' }
            }
            $scopes = @($script:appReportScopes)
            if ($text -ne 'Deployment Health') { $scopes += $script:deviceReportScopes }
            if ($text -eq 'App overview and assignment audit') { $scopeNote = 'Assignment audit additionally requires Group.Read.All and DeviceManagementConfiguration.Read.All.' }
        }
    }
    if (-not $description) { $description = 'Contextual help is not available for this option.'; $requirement = 'Requirements are unavailable.' }
    $lines = @($text, '', $description, '', $requirement)
    if ($scopes.Count) { $lines += '', ('Graph scopes: {0}' -f (@($scopes | Sort-Object -Unique) -join ', ')) }
    if ($scopeNote) { $lines += '', ('Graph scopes: {0}' -f $scopeNote) }
    $lines += '', ('Shortcut: {0}' -f $option.Key)
    return $lines -join [Environment]::NewLine
}

function Complete-IntunerTerminalGuiScreenProjection {
    <#
    .SYNOPSIS
        Completes data-view controls and shortcuts on a projected Terminal.Gui screen.
    .DESCRIPTION
        Applies data-view filtering, contextual shortcuts, prompt hints, and unique tab titles after buffer projection.
    .PARAMETER screen
        Native screen model populated from the current view buffer.
    .PARAMETER prompt
        Current workflow prompt used to identify selection views.
    .PARAMETER singleKey
        Indicates the view accepts immediate contextual shortcuts.
    .PARAMETER liveFilter
        Indicates that live filtering was requested by the caller.
    .PARAMETER structuredMenu
        Indicates the view is represented as a native menu.
    .PARAMETER reportTitle
        Report title inferred from the current breadcrumb.
    .PARAMETER viewParts
        Current breadcrumb path split into view components.
    .EXAMPLE
        Complete-IntunerTerminalGuiScreenProjection -Screen $screen -Prompt 'Search: '
    .EXAMPLE
        Get-Help Complete-IntunerTerminalGuiScreenProjection -Full
    .NOTES
        This adapter helper changes only the native screen projection, not the underlying view data.
    .LINK
        https://tui-cs.github.io/Terminal.Gui/docs/
    #>
    param(
        [Parameter(Mandatory)][object]$screen,
        [string]$prompt = '',
        [switch]$singleKey,
        [switch]$liveFilter,
        [switch]$structuredMenu,
        [string]$reportTitle = '',
        [AllowEmptyCollection()][string[]]$viewParts = @()
    )

    $isDataView = $script:irUiView -match '^(Search|Global Search|Settings Catalog|Reports ->|Devices|Users|Audit Log ->|Intune Service Health)'
    if ($isDataView -and -not $structuredMenu -and $screen.Grids.Count -gt 0 -and @($screen.Grids | Where-Object { $_.ActivateMenu }).Count -eq 0) {
        foreach ($grid in $screen.Grids) {
            if ($grid.Title -ne 'Profile' -and -not ($script:irUiView -eq 'Reports -> Devices -> Battery -> Windows' -and $grid.Title -eq 'Battery Capacity') -and $grid.Title -notmatch '\(\d+(?: apps)?\)$') { $grid.Title = '{0} ({1})' -f $grid.Title, $grid.Data.Rows.Count }
        }
        if ($singleKey) { $screen.LiveFilter = $true }
        elseif (-not $liveFilter -and @($screen.Grids | Where-Object { $_.ActivateNumber }).Count -gt 0) {
            $screen.LiveFilter = $true
            $screen.SeparateLiveFilter = $true
        }
    }
    $numberedActions = @(Get-IntunerNumberedActions -Actions $script:irUiActions.ToArray())
    $orderedActions = @($numberedActions | Where-Object Group -eq 'Shared' | Sort-Object { @('R', 'C', 'S').IndexOf([string]$_.Key) }) + @($numberedActions | Where-Object Group -ne 'Shared')
    $screen.Shortcuts = @(foreach ($action in $orderedActions) {
        $shortcut = $script:irTerminalGuiShortcutType::new()
        $shortcut.Key = $action.Key
        $shortcut.Action = $action.OriginalKey
        $shortcut.Text = $action.Text
        $shortcut.Group = $action.Group
        $shortcut
    })
    if ($singleKey -and $screen.Shortcuts.Count -gt 0 -and $screen.Prompt -match '^Press ') {
        $enterHint = [regex]::Match($screen.Prompt, '(?i)\bENTER\s+(?:to|for)\s+([^,:;]+)')
        $screen.Prompt = if ($enterHint.Success -and $enterHint.Groups[1].Value.Trim() -ne 'return') {
            'Enter: {0}' -f $enterHint.Groups[1].Value.Trim()
        } else { '' }
    }
    $usedGridTitles = @{}
    foreach ($grid in $screen.Grids) {
        $baseTitle = [string]$grid.Title
        if ([string]::IsNullOrWhiteSpace($baseTitle)) { $baseTitle = 'Results' }
        $title = $baseTitle
        $suffix = 2
        while ($usedGridTitles.ContainsKey($title)) {
            $title = '{0} ({1})' -f $baseTitle, $suffix
            $suffix++
        }
        $usedGridTitles[$title] = $true
        $grid.Title = $title
    }
}

function Get-IntunerTerminalGuiScreen {
    <#
    .SYNOPSIS
        Projects the existing view buffer into native controls.
    .DESCRIPTION
        Uses structured table blocks and menu options rather than parsing rendered console tables. Report notices appear below tables; other diagnostics retain their native text views.
    .PARAMETER prompt
        Current workflow prompt.
    .PARAMETER singleKey
        Use immediate contextual shortcuts instead of editable text.
    .PARAMETER idleTimeoutSeconds
        Return IDLE after this many seconds without input; zero disables the timeout.
        .PARAMETER liveFilter
        Filter the first displayed table as the input changes.
        .PARAMETER initialInputText
        Prefill the editable input field.
    .EXAMPLE
        Get-IntunerTerminalGuiScreen -Prompt 'Enter hostname: '

        Creates the current native screen model.
    .EXAMPLE
        Get-Help Get-IntunerTerminalGuiScreen -Full

        Shows backend projection help.
    .NOTES
        This adapter performs no Graph calls and never changes the loaded records.
    .LINK
        https://tui-cs.github.io/Terminal.Gui/docs/
    #>
    param([string]$prompt = '', [switch]$singleKey, [int]$idleTimeoutSeconds = 0, [switch]$liveFilter, [string]$initialInputText = '')
    $screen = $script:irTerminalGuiScreenType::new()
    $screen.Header = 'Version: {0} | Tenant: {1}' -f $script:intunerVersion, $script:irTenantDisplayName
    $screen.TenantHasHealthIssues = $script:irCurrentServiceHealthState -eq 'Issues' -and
        -not [string]::IsNullOrWhiteSpace([string]$script:irTenantHeaderId) -and $script:irTenantHeaderId -eq $script:irServiceHealthTenantId
    $screen.View = $script:irUiView
    $screen.Theme = $script:irTheme
    $screen.SelectedTab = $script:irUiSelectedTab
    $script:irUiSelectedTab = ''
    $screen.TextAboveTables = $script:irUiView -eq 'About'
    $screen.Prompt = if ($prompt -and $script:irUiPromptSegments.Count) { @($script:irUiPromptSegments | ForEach-Object { $_.Text }) -join '' } else { $prompt }
    $screen.SingleKey = $singleKey.IsPresent
    $screen.EditableReload = -not $singleKey -and $script:irUiView -eq 'Users' -and @($script:irUiActions | Where-Object { $_.Key -eq 'R' }).Count -gt 0
    $screen.IdleTimeoutSeconds = $idleTimeoutSeconds
    $screen.LiveFilter = $liveFilter.IsPresent
    $screen.InitialInputText = $initialInputText
    $screen.ShowTimings = [bool]$script:irShowTimings
    $screen.ShowDataStatus = [bool]$script:irShowDataStatus
    $statusParts = [System.Collections.Generic.List[string]]::new()
    if ($script:irShowTimings -and $null -ne $script:irUiLastLoadDurationSeconds -and $script:irUiLastLoadView -eq $script:irUiView) {
        $statusParts.Add(('Last data operation: {0:N1} ms' -f ($script:irUiLastLoadDurationSeconds * 1000)))
    }
    if ($script:irShowDataStatus -and $null -ne $script:irUiCachedDataOldestUtc -and $script:irUiCachedDataView -and
        ($script:irUiView -eq $script:irUiCachedDataView -or $script:irUiView.StartsWith($script:irUiCachedDataView + ' -> '))) {
        $statusParts.Add(('Oldest cached data: {0}' -f $script:irUiCachedDataOldestUtc.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss')))
    }
    $screen.Timing = $statusParts -join ' | '
    $text = [System.Collections.Generic.List[string]]::new()
    $styledLines = [System.Collections.Generic.List[object]]::new()
    $headings = [System.Collections.Generic.List[string]]::new()
    $grids = [System.Collections.Generic.List[object]]::new()
    $counts = [System.Collections.Generic.List[object]]::new()
    $noticeCount = 0
    $tableCaption = ''
    $countCaption = ''
    $countActivateEnter = $false
    $structuredMenu = $script:irUiView -ne 'Main Menu' -and $script:irUiMenuOptions.Count -gt 0
    $viewParts = @($script:irUiView -split ' -> ')
    $reportTitle = if ($viewParts.Count -ge 3 -and $viewParts[0] -eq 'Reports' -and $viewParts[1] -in @('Applications', 'Devices', 'Policies', 'Scripts')) { $viewParts[2] } else { '' }
    $platformDeviceCounts = $viewParts.Count -eq 4 -and $viewParts[0] -eq 'Reports' -and $viewParts[1] -eq 'Devices' -and $reportTitle -in @('Device Compliance', 'Device Sync Age')
    $inlineReportText = [bool]$reportTitle -and -not $structuredMenu
    $screen.TextBelowTables = $inlineReportText
    $menuRows = [System.Collections.Generic.List[object]]::new()
    $menuKeys = [System.Collections.Generic.List[string]]::new()
    $menuColors = [System.Collections.Generic.List[string]]::new()
    $menuHelp = [System.Collections.Generic.List[string]]::new()
    $menuByLine = @{}
    if ($structuredMenu) {
        foreach ($option in $script:irUiMenuOptions) { $menuByLine[[int]$option.LineIndex] = $option }
    }
    $appendCounts = {
        if ($counts.Count -eq 0) { return }
        $grid = $script:irTerminalGuiGridType::new()
        $caption = if ($countCaption) { $countCaption.Trim() } else { 'Counts' }
        if ($viewParts.Count -ge 4 -and $script:irUiView -like 'Reports -> Applications -> App overview and assignment audit -> *' -and $viewParts[3] -ne 'Assignment audit') {
            $grid.Title = '{0} ({1})' -f $caption, $counts[0].Count
        }
        elseif (($platformDeviceCounts -or $script:irUiView -like 'Reports -> Devices -> Enrollment-Age -> *') -and $caption -match '^(?<platform>.+) devices$') {
            $grid.Title = '{0} ({1})' -f $Matches.platform, $counts[0].Count
            $grid.PreserveTabTitleOnFilter = $platformDeviceCounts
        }
        elseif ($script:irUiView -eq 'Reports -> Devices -> Battery -> Windows') {
            $grid.Title = 'Battery Capacity'
        }
        elseif ($script:irUiView -like 'Reports -> Scripts -> Remediations -> *') {
            $grid.Title = $reportTitle
        }
        else {
            $grid.Title = if ($reportTitle) { '{0} - {1}' -f $reportTitle, $caption } else { '{0}: {1}' -f ($grids.Count + 1), $caption }
        }
        $grid.Data = ConvertTo-IntunerTerminalGuiTable -Rows $counts.ToArray() -Property @('Result', 'Count', 'Percent')
        $grid.ActivateEnter = $countActivateEnter
        $grids.Add($grid)
        $counts.Clear()
        $countActivateEnter = $false
    }
    for ($lineIndex = 0; $lineIndex -lt $script:irUiLines.Count; $lineIndex++) {
        $block = $script:irUiLines[$lineIndex]
        if ($structuredMenu -and $menuByLine.ContainsKey($lineIndex)) {
            $option = $menuByLine[$lineIndex]
            $label = [string]$option.Text
            if (-not [string]::IsNullOrWhiteSpace([string]$option.Alert)) { $label += ' ' + [string]$option.Alert }
            $menuRows.Add([pscustomobject]@{ Key = '[{0}]' -f $option.Key; Option = $label })
            $menuKeys.Add([string]$option.Key)
            $menuColors.Add('White')
            $menuHelp.Add((Get-IntunerMenuHelp -View $script:irUiView -Option $option))
            continue
        }
        if ($block -is [pscustomobject] -and $block.Kind -eq 'Table') {
            if ($block.Writer -ne 'Write-IntunerReportCount') { & $appendCounts }
            switch ($block.Writer) {
                'Write-IntunerCountHeader' {
                    if ($platformDeviceCounts -or $script:irUiView -like 'Reports -> Devices -> Enrollment-Age -> *') {
                        $countCaption = [string]$block.Parameters.itemName
                    }
                    elseif ($viewParts.Count -ge 4 -and $script:irUiView -like 'Reports -> Applications -> App overview and assignment audit -> *' -and $viewParts[3] -ne 'Assignment audit') {
                        $countCaption = [string]$block.Parameters.itemName
                    }
                }
                'Write-IntunerReportCount' {
                    if ($counts.Count -eq 0 -and -not $countCaption) { $countCaption = $tableCaption }
                    $parameters = $block.Parameters
                    if ($parameters.activateEnter) { $countActivateEnter = $true }
                    $percent = if ($parameters.total -gt 0) { 100.0 * $parameters.count / $parameters.total } else { 0.0 }
                    $counts.Add([pscustomobject]@{ Result = $parameters.label; Count = $parameters.count; Percent = ('{0:N2}%' -f $percent) })
                }
                { $_ -in @('Write-IntunerTable', 'Write-IntunerSearchMatch', 'Write-IntunerCatalogSearchResults') } {
                    $grid = $script:irTerminalGuiGridType::new()
                    $selection = $prompt -in @('Select a device number: ', 'Select a user number: ')
                    $caption = if ($prompt -eq 'Select a device number: ') { 'Matching devices' } elseif ($prompt -eq 'Select a user number: ') { 'Matching users' } elseif ($tableCaption) { $tableCaption.Trim() } else { 'Results' }
                    $grid.Title = if ($block.Parameters.ContainsKey('tabTitle') -and $block.Parameters.tabTitle) {
                        [string]$block.Parameters.tabTitle
                    } elseif ($script:irUiView -eq 'About') {
                        'Overview'
                    } elseif ($script:irUiView -eq 'Intune Service Health') {
                        'Recent issues'
                    } elseif ($block.Writer -eq 'Write-IntunerCatalogSearchResults' -and $viewParts.Count -ge 2 -and $viewParts[0] -eq 'Settings Catalog') {
                        $catalogRowCount = @($block.Parameters.rows).Count
                        '{0} ({1})' -f $viewParts[1], $catalogRowCount
                    } elseif ($reportTitle) {
                        '{0} - {1}' -f $reportTitle, $caption
                    } else {
                        if (@($grids | Where-Object { $_.Title -eq $caption }).Count) { '{0} {1}' -f $caption, ($grids.Count + 1) } else { $caption }
                    }
                    $properties = switch ($block.Writer) {
                        'Write-IntunerSearchMatch' { @('Number', 'Name', 'UPN', 'State') }
                        'Write-IntunerCatalogSearchResults' { @('Rank', 'Name', 'Category', 'Id') }
                        default { $block.Parameters.property }
                    }
                    $grid.Data = ConvertTo-IntunerTerminalGuiTable -Rows $block.Parameters.rows -Property $properties
                    $grid.PreserveTabTitleOnFilter = $viewParts.Count -eq 4 -and $script:irUiView -like 'Reports -> Policies -> Compliance Policies -> *'
                    $grid.ActivateEnter = [bool]$block.Parameters.activateEnter
                    if ($block.Writer -eq 'Write-IntunerSearchMatch') {
                        $grid.SearchTerms = @([string]$block.Parameters.SearchTerm)
                        $grid.SearchColumns = @('Name', 'UPN')
                        $grid.SearchWildcard = $true
                    }
                    elseif ($block.Writer -eq 'Write-IntunerCatalogSearchResults') {
                        $grid.SearchTerms = @($block.Parameters.QueryTerms | ForEach-Object { [string]$_.Text })
                        $grid.SearchColumns = @('Name', 'Category')
                        $grid.SearchWildcard = $true
                    }
                    elseif ($block.Parameters.ContainsKey('searchTerms')) {
                        $grid.SearchTerms = @($block.Parameters.searchTerms)
                        $grid.SearchWildcard = [bool]$block.Parameters.searchWildcard -or $prompt -eq 'Select a device number: '
                    }
                    elseif ($block.Parameters.ContainsKey('searchTerm')) {
                        $grid.SearchTerms = @(([string]$block.Parameters.searchTerm).Trim())
                        $grid.SearchWildcard = [bool]$block.Parameters.searchWildcard -or $prompt -eq 'Select a device number: '
                    }
                    if ($block.Writer -eq 'Write-IntunerCatalogSearchResults') {
                        $grid.DetailData = ConvertTo-IntunerTerminalGuiTable -Rows $block.Parameters.rows -Property @('Rank', 'Name', 'Category', 'Type', 'Description', 'Id')
                    }
                    if ($block.Parameters.ContainsKey('emptyMessage')) { $grid.EmptyMessage = [string]$block.Parameters.emptyMessage }
                    $grid.ActivateNumber = $selection -or $script:irUiView -eq 'Settings'
                    if ($block.Writer -eq 'Write-IntunerCatalogSearchResults') {
                        $grid.DetailLinkUrls = @($block.Parameters.rows | ForEach-Object {
                            'https://learn.microsoft.com/graph/api/resources/intune-deviceconfig-devicemanagementconfigurationsettingdefinition?view=graph-rest-beta'
                        })
                    }
                    if ($block.Parameters.ContainsKey('linkColumn')) { $grid.LinkColumn = [string]$block.Parameters.linkColumn }
                    if ($block.Parameters.ContainsKey('linkUrls')) { $grid.LinkUrls = @($block.Parameters.linkUrls) }
                    $grids.Add($grid)
                }
                default { throw ('Unsupported native table writer: {0}' -f $block.Writer) }
            }
        }
        elseif ($block -is [pscustomobject] -and $block.Kind -eq 'Separator') { & $appendCounts; $text.Add('----------------------------------------') }
        else {
            & $appendCounts
            $line = @($block | ForEach-Object { $_.Text }) -join ''
            if ($structuredMenu) {
                $menuRows.Add([pscustomobject]@{ Key = ''; Option = $line })
                $menuKeys.Add('')
                $lineColor = @($block | Where-Object { $_.Text -and $_.Color -in @('Cyan', 'Yellow', 'Red') } | Select-Object -First 1)
                $menuColors.Add($(if ($lineColor.Count) { [string]$lineColor[0].Color } else { 'White' }))
                $menuHelp.Add('')
                if (@($block | Where-Object { $_.Color -in @('Yellow', 'Red') }).Count) { $noticeCount++ }
                continue
            }
            $text.Add($line)
            $styled = $script:irTerminalGuiStyledLineType::new()
            $styled.Text = $line
            $styled.Segments = @($block | ForEach-Object { [string]$_.Text })
            $styled.Colors = @($block | ForEach-Object { [string]$_.Color })
            $styled.Backgrounds = @($block | ForEach-Object { [string]$_.Background })
            $styledLines.Add($styled)
            if (-not [string]::IsNullOrWhiteSpace($line) -and @($block | Where-Object { $_.Text -and $_.Color -ne 'Cyan' }).Count -eq 0) {
                $headings.Add($line.Trim())
            }
            if (-not [string]::IsNullOrWhiteSpace($line)) { $tableCaption = $line }
            if (@($block | Where-Object { $_.Color -in @('Yellow', 'Red') }).Count) { $noticeCount++ }
        }
    }
    & $appendCounts
    if ($script:irUiCurrentLine.Count) { $text.Add((@($script:irUiCurrentLine | ForEach-Object { $_.Text }) -join '')) }
    $screen.Text = $text -join [Environment]::NewLine
    $screen.StyledLines = $styledLines.ToArray()
    $screen.Headings = $headings.ToArray()
    $diagnosticTab = if ($structuredMenu) { 'Menu' } elseif ($screen.TextAboveTables -and $grids.Count) { 'Overview' } elseif ($inlineReportText) { '{0} ({1})' -f $reportTitle, $(if ($grids.Count) { $grids[0].Data.Rows.Count } else { 0 }) } elseif (@($grids | Where-Object { $_.Title -in @('Default View', 'Profile') }).Count) { 'Diagnostics' } elseif ($script:irUiView -eq 'Intune Service Health') { 'Overall Status' } else { 'Results' }
    $screen.Notice = if ($script:irUiNotice) {
        if ($noticeCount) { '{0} | {1} warning/error line(s) - review {2}' -f $script:irUiNotice, $noticeCount, $diagnosticTab }
        else { $script:irUiNotice }
    }
    elseif ($noticeCount) { '{0} warning/error line(s) - review {1}' -f $noticeCount, $diagnosticTab }
    else { '' }
    $screen.Grids = $grids.ToArray()
    if ($script:irUiView -eq 'Intune Service Health') {
        foreach ($grid in $screen.Grids) { $grid.Title = '{0} ({1})' -f $grid.Title, $grid.Data.Rows.Count }
    }
    if ($structuredMenu) {
        $menuGrid = $script:irTerminalGuiGridType::new()
        $menuGrid.Title = 'Menu'
        $menuGrid.Data = ConvertTo-IntunerTerminalGuiTable -Rows $menuRows.ToArray() -Property @('Key', 'Option')
        $menuGrid.ActivateMenu = $true
        $menuGrid.SkipMenuLabels = $true
        $menuGrid.MenuKeys = $menuKeys.ToArray()
        $menuGrid.MenuTextColors = $menuColors.ToArray()
        $menuGrid.MenuHelp = $menuHelp.ToArray()
        $screen.Grids = @($menuGrid) + @($screen.Grids)
    }
    if ($script:irUiView -eq 'Main Menu' -and $script:irUiMenuOptions.Count -gt 0) {
        $menuRows = @($script:irUiMenuOptions | ForEach-Object {
            if ($_.Spacer) {
                [pscustomobject]@{ Key = ''; Option = '' }
            }
            else {
                [pscustomobject]@{ Key = '[{0}]' -f $_.Key; Option = [string]$_.Text }
            }
        })
        $menuGrid = $script:irTerminalGuiGridType::new()
        $menuGrid.Title = 'Menu'
        $menuGrid.Data = ConvertTo-IntunerTerminalGuiTable -Rows $menuRows -Property @('Key', 'Option')
        $menuGrid.ActivateMenu = $true
        $menuGrid.SkipMenuLabels = $true
        $menuGrid.MenuKeys = @($script:irUiMenuOptions | ForEach-Object { if ($_.Spacer) { '' } else { [string]$_.Key } })
        $menuGrid.MenuHelp = @($script:irUiMenuOptions | ForEach-Object { if ($_.Spacer) { '' } else { Get-IntunerMenuHelp -View $script:irUiView -Option $_ } })
        $screen.Grids = @($menuGrid) + @($screen.Grids)
    }
    Complete-IntunerTerminalGuiScreenProjection -Screen $screen -Prompt $prompt -SingleKey:$singleKey -LiveFilter:$liveFilter -StructuredMenu:$structuredMenu -ReportTitle $reportTitle -ViewParts $viewParts
    return $screen
}

function Start-IntunerTerminalGui {
    <#
    .SYNOPSIS
        Starts the native application session.
    .DESCRIPTION
        Checks the interactive terminal and loads the pinned bridge before taking terminal ownership.
    .EXAMPLE
        Start-IntunerTerminalGui

        Starts the native session.
    .EXAMPLE
        Get-Help Start-IntunerTerminalGui -Full

        Shows native startup help.
    .NOTES
        The caller must dispose the session on exit.
    .LINK
        https://tui-cs.github.io/Terminal.Gui/docs/
    #>
    Initialize-IntunerTerminalGui
    if ([Console]::IsInputRedirected) { throw 'Terminal.Gui requires an interactive terminal.' }
    $script:irTerminalGuiSession = $script:irTerminalGuiSessionType::new()
    $script:irTerminalGuiActive = $true
    $script:irGraphOperationCallbacks = @{
        CancellationToken = {
            if ($script:irTerminalGuiActive -and $null -ne $script:irTerminalGuiSession) { return $script:irTerminalGuiSession.EnableCancellation() }
            return [System.Threading.CancellationToken]::None
        }
        RetryWait = { param($seconds) if ($script:irTerminalGuiActive -and $null -ne $script:irTerminalGuiSession) { $script:irTerminalGuiSession.UpdateRetryWait($seconds) } }
        PageProgress = { param($count) Add-IntunerPageProgress -RecordCount $count }
    }
}

function Invoke-IntunerTerminalGuiConsoleAction {
    <#
    .SYNOPSIS
        Temporarily releases the terminal for an interactive console operation.
    .DESCRIPTION
        Stops the native session while the action runs, then starts a new session even if the action fails. A failed restart disables the GUI and reports an error.
    .PARAMETER action
        Console operation to execute on the calling PowerShell runspace.
    .EXAMPLE
        Invoke-IntunerTerminalGuiConsoleAction -Action { Connect-MgGraph -Scopes 'User.Read' }

        Lets the Graph authentication provider use the terminal.
    .EXAMPLE
        Get-Help Invoke-IntunerTerminalGuiConsoleAction -Full

        Shows terminal ownership help.
    .NOTES
        When the native session is not active, executes the action directly.
    .LINK
        https://tui-cs.github.io/Terminal.Gui/docs/
    #>
    param([Parameter(Mandatory)][scriptblock]$action)
    if (-not $script:irTerminalGuiActive) { return (& $action) }
    $session = $script:irTerminalGuiSession
    $script:irTerminalGuiSession = $null
    $script:irTerminalGuiActive = $false
    $session.Dispose()
    try { return (& $action) }
    finally {
        try {
            $script:irTerminalGuiSession = $script:irTerminalGuiSessionType::new()
            $script:irTerminalGuiActive = $true
        }
        catch {
            $cause = $_.Exception.GetBaseException()
            $cause.Data['IntunerTerminalGuiFailure'] = $true
            $failure = [InvalidOperationException]::new('Terminal.Gui could not restart after the console operation. Restart INTUNER.', $cause)
            $failure.Data['IntunerTerminalGuiFailure'] = $true
            throw $failure
        }
    }
}
