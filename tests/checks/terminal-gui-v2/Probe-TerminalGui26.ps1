$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'Intuner.Dependencies26.psd1')) {
    $packageRoot = $PSScriptRoot
    $manifestPath = Join-Path $PSScriptRoot 'Intuner.Dependencies26.psd1'
    $bridgePath = Join-Path $PSScriptRoot 'IntunerTerminalGui.v26.cs'
}
else {
    $packageRoot = Join-Path $projectRoot 'src\lib\TerminalGui'
    $manifestPath = Join-Path $projectRoot 'src\TerminalGui.Dependencies.psd1'
    $bridgePath = Join-Path $projectRoot 'src\TerminalGui\IntunerTerminalGui.cs'
}
$manifest = Import-PowerShellDataFile -LiteralPath $manifestPath
$paths = foreach ($package in $manifest.Packages) {
    $name = '{0}.{1}' -f $package.Id.ToLowerInvariant(), $package.Version
    $path = Join-Path (Join-Path $packageRoot $name) $package.Assembly
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing assembly: $path" }
    $path
}
$loader = @'
using System;
using System.Collections.Generic;
using System.Reflection;
using System.Runtime.Loader;

public sealed class TerminalGuiProbeContext : AssemblyLoadContext
{
    private readonly Dictionary<string, string> assemblies = new(StringComparer.OrdinalIgnoreCase);
    private readonly string nativePath;
    public TerminalGuiProbeContext(string[] paths, string nativePath) : base(true)
    {
        foreach (var path in paths)
            assemblies.Add(AssemblyName.GetAssemblyName(path).Name, path);
        this.nativePath = nativePath;
    }
    protected override Assembly Load(AssemblyName name)
    {
        return assemblies.TryGetValue(name.Name, out var path) ? LoadFromAssemblyPath(path) : null;
    }
    protected override IntPtr LoadUnmanagedDll(string name)
    {
        return name.Equals("libonigwrap", StringComparison.OrdinalIgnoreCase)
            ? LoadUnmanagedDllFromPath(nativePath) : IntPtr.Zero;
    }
}
'@
if (-not ('TerminalGuiProbeContext' -as [type])) { Add-Type -TypeDefinition $loader }
$architecture = [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture.ToString().ToLowerInvariant()
$runtime = "win-$architecture"
if (-not $manifest.Native.ContainsKey($runtime)) { throw "Unsupported native architecture: $runtime" }
$onig = @($manifest.Packages | Where-Object Id -eq 'Onigwrap')
if ($onig.Count -ne 1) { throw 'Expected one Onigwrap package.' }
$nativePath = Join-Path (Join-Path $packageRoot ('onigwrap.' + $onig[0].Version)) $manifest.Native[$runtime]
if (-not (Test-Path -LiteralPath $nativePath -PathType Leaf)) { throw "Missing native Onigwrap library: $nativePath" }
$terminalPackage = @($manifest.Packages | Where-Object Id -eq 'Terminal.Gui')
if ($terminalPackage.Count -ne 1) { throw 'Expected one Terminal.Gui package.' }
$terminalPath = Join-Path (Join-Path $packageRoot ('terminal.gui.' + $terminalPackage[0].Version)) $terminalPackage[0].Assembly
$context = [TerminalGuiProbeContext]::new([string[]]$paths, $nativePath)
$terminal = $context.LoadFromAssemblyPath($terminalPath)

function Import-TerminalGuiTestAssembly {
    param([Parameter(Mandatory)][string]$Path)
    $stream = [IO.MemoryStream]::new([IO.File]::ReadAllBytes($Path), $false)
    try { return $context.LoadFromStream($stream) }
    finally { $stream.Dispose() }
}
