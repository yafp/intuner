$ErrorActionPreference = 'Stop'
$null = . (Join-Path $PSScriptRoot 'Probe-TerminalGui26.ps1')
$names = @{}
foreach ($path in $paths) { $names[[IO.Path]::GetFileName($path)] = $true }
$refs = @($paths) + @(Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' |
    Where-Object { -not $names.ContainsKey($_.Name) } | Select-Object -ExpandProperty FullName)
$bridge = [IO.File]::ReadAllText($bridgePath)
function Get-Part([string]$Start, [string]$End) {
    $startIndex = $bridge.IndexOf($Start, [StringComparison]::Ordinal)
    if ($startIndex -lt 0) { throw "Cannot find source region: $Start" }
    $endIndex = $bridge.IndexOf($End, $startIndex, [StringComparison]::Ordinal)
    if ($endIndex -lt 0) { throw "Cannot find source region end: $End" }
    return $bridge.Substring($startIndex, $endIndex - $startIndex)
}
$source = $bridge.Substring(0, $bridge.IndexOf('    public sealed class Grid', [StringComparison]::Ordinal))
$source += Get-Part '    internal sealed class StyledWindow' '    internal sealed class DetailsView'
$source += @'
    internal sealed class SessionLifecycleProbe : IDisposable
    {
        private readonly ManualResetEvent ready = new ManualResetEvent(false);
        private readonly ManualResetEvent stopped = new ManualResetEvent(false);
        private readonly AutoResetEvent answered = new AutoResetEvent(false);
        private readonly Thread thread;
        private readonly Func<IApplication> applicationFactory;
        private IApplication app;
        private Exception failure;
        private Window window;
        private bool loading = false;
        private bool waiting = false;
        private ProgressBar activityProgress = null;
        private string pendingFilter = null;
        private long filterDueTicks = 0;
        private object menuHelpPopup = null;
        private object confirmationPopup = null;
        private FakeMenu menuBar = null;
        private readonly ProbeScreen screen = new ProbeScreen();
        private DateTime lastInput;
        private CancellationTokenSource operationCancellation = null;
        private sealed class FakeMenu { public bool IsOpen() { return false; } }
        private sealed class ProbeScreen { public int IdleTimeoutSeconds { get { return 0; } } }
        private static Scheme GrayColors() { return new Scheme(); }
        private void HandleKey(object sender, Key key) { }
        private void FlushPendingFilter() { }
        private void Resize() { }
        private void Complete(string answer) { }
'@
$constructors = Get-Part '        public Session() : this(' '        private void Run()'
$constructors = $constructors.Replace('public Session()', 'public SessionLifecycleProbe()')
$constructors = $constructors.Replace('internal Session(', 'internal SessionLifecycleProbe(')
$source += $constructors
$source += Get-Part '        private void Run()' '        public string Read('
$source += @'
        public void Call(Action action) { Dispatch(action); }
'@
$dispose = $bridge.Substring($bridge.LastIndexOf('        public void Dispose()', [StringComparison]::Ordinal))
$source += $dispose.Substring(0, $dispose.LastIndexOf('    }', [StringComparison]::Ordinal))
$source += @'
    }

    public static class Lifecycle26Test
    {
        private static void Check(bool condition, string message)
        {
            if (!condition) throw new Exception(message);
        }

        private static IApplication CreateApplication(CancellationTokenSource cts, out IApplication[] reference)
        {
            var terminal = typeof(IApplication).Assembly;
            var outputType = terminal.GetType("Terminal.Gui.Drivers.AnsiOutput", true);
            var output = Activator.CreateInstance(outputType, new object[] { AppModel.FullScreen });
            outputType.GetProperty("CaptureOutput").SetValue(output, true);
            outputType.GetMethod("SetSize").Invoke(output, new object[] { 80, 25 });
            var inputType = terminal.GetType("Terminal.Gui.Drivers.AnsiInput", true);
            var input = Activator.CreateInstance(inputType);
            inputType.GetProperty("ExternalCancellationTokenSource").SetValue(input, cts);
            var monitorType = terminal.GetType("Terminal.Gui.Drivers.SizeMonitorImpl", true);
            var monitor = Activator.CreateInstance(monitorType, new object[] { output });
            var factoryType = terminal.GetType("Terminal.Gui.Drivers.AnsiComponentFactory", true);
            var factory = Activator.CreateInstance(factoryType, new[] { input, output, monitor });
            var appType = terminal.GetType("Terminal.Gui.App.ApplicationImpl", true);
            var ctor = appType.GetConstructors(BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)
                .Single(c => c.GetParameters().Length == 1 && c.GetParameters()[0].ParameterType.Name == "IComponentFactory");
            var app = (IApplication)ctor.Invoke(new[] { factory });
            reference = new[] { app };
            return app;
        }

        public static void Run()
        {
            using (var probe = new StyledWindow { TenantHasHealthIssues = false }) { }
            for (int iteration = 0; iteration < 2; iteration++)
            {
                using (var cts = new CancellationTokenSource())
                {
                    IApplication[] reference = null;
                    using (var session = new SessionLifecycleProbe(() => CreateApplication(cts, out reference)))
                    {
                        int owner = Thread.CurrentThread.ManagedThreadId;
                        int uiThread = 0;
                        session.Call(() => uiThread = Thread.CurrentThread.ManagedThreadId);
                        Check(uiThread != 0 && uiThread != owner, "updates run on the UI thread");
                        try
                        {
                            session.Call(() => throw new ArgumentException("expected test failure"));
                            throw new Exception("dispatch failure was not propagated");
                        }
                        catch (InvalidOperationException ex)
                        {
                            Check(ex.InnerException is ArgumentException, "dispatch failure preserved");
                        }
                        bool continued = false;
                        session.Call(() => continued = true);
                        Check(continued, "dispatch remains available after action failure");
                        cts.Cancel();
                    }
                    Check(reference != null && !reference[0].Initialized, "application disposed after loop");
                }
            }
            try
            {
                new SessionLifecycleProbe(() => throw new ArgumentException("startup failure"));
                throw new Exception("startup failure was not propagated");
            }
            catch (InvalidOperationException ex)
            {
                Check(ex.InnerException is ArgumentException, "startup failure preserved");
            }
        }
    }
}
'@
$output = Join-Path ([IO.Path]::GetTempPath()) ('intuner-lifecycle-' + [guid]::NewGuid().ToString('N') + '.dll')
try {
    Add-Type -TypeDefinition $source -ReferencedAssemblies $refs -OutputAssembly $output -CompilerOptions '/nowarn:1701,0618'
    $assembly = Import-TerminalGuiTestAssembly -Path $output
    $assembly.GetType('Intuner.TerminalGui.Lifecycle26Test', $true).GetMethod('Run').Invoke($null, @())
    Write-Output 'v2.6 repeated startup, UI dispatch, failures and shutdown checks passed.'
}
finally {
    if (Test-Path -LiteralPath $output -PathType Leaf) { Remove-Item -LiteralPath $output -Force }
}
