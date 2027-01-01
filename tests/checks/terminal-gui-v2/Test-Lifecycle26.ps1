$ErrorActionPreference = 'Stop'
$null = . (Join-Path $PSScriptRoot 'Probe-TerminalGui26.ps1')
$names = @{}
foreach ($path in $paths) { $names[[IO.Path]::GetFileName($path)] = $true }
$refs = @($paths) + @(Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' |
    Where-Object { -not $names.ContainsKey($_.Name) } | Select-Object -ExpandProperty FullName)
$bridge = $bridgeSource
$source = $bridge.Substring(0, $bridge.LastIndexOf('}', [StringComparison]::Ordinal))
$source += @'
    public static class Lifecycle26Test
    {
        private static void Check(bool condition, string message)
        {
            if (!condition) throw new Exception(message);
        }

        private static void Call(Session session, Action action)
        {
            try
            {
                typeof(Session).GetMethod("Dispatch", BindingFlags.Instance | BindingFlags.NonPublic)
                    .Invoke(session, new object[] { action });
            }
            catch (TargetInvocationException ex) { throw ex.InnerException; }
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
                    using (var session = new Session(() => CreateApplication(cts, out reference)))
                    {
                        int owner = Thread.CurrentThread.ManagedThreadId;
                        int uiThread = 0;
                        Call(session, () => uiThread = Thread.CurrentThread.ManagedThreadId);
                        Check(uiThread != 0 && uiThread != owner, "updates run on the UI thread");
                        try
                        {
                            Call(session, () => throw new ArgumentException("expected test failure"));
                            throw new Exception("dispatch failure was not propagated");
                        }
                        catch (InvalidOperationException ex)
                        {
                            Check(ex.InnerException is ArgumentException, "dispatch failure preserved");
                        }
                        bool continued = false;
                        Call(session, () => continued = true);
                        Check(continued, "dispatch remains available after action failure");
                        cts.Cancel();
                    }
                    Check(reference != null && !reference[0].Initialized, "application disposed after loop");
                }
            }
            try
            {
                new Session(() => throw new ArgumentException("startup failure"));
                throw new Exception("startup failure was not propagated");
            }
            catch (InvalidOperationException ex)
            {
                Check(ex.InnerException is ArgumentException, "startup failure preserved");
            }

            using (var gate = new ManualResetEventSlim())
            using (var finished = new ManualResetEventSlim())
            {
                try
                {
                    new Session(() => { gate.Wait(); finished.Set(); throw new InvalidOperationException(); },
                        TimeSpan.FromMilliseconds(250));
                    throw new Exception("startup timeout was not reported");
                }
                catch (TimeoutException ex) { Check(ex.Data.Contains("IntunerTerminalGuiFailure"), "startup timeout is fatal"); }
                finally { gate.Set(); }
                Check(finished.Wait(TimeSpan.FromSeconds(5)), "timed-out startup thread can finish");
            }

            using (var cts = new CancellationTokenSource())
            using (var gate = new ManualResetEventSlim())
            using (var entered = new ManualResetEventSlim())
            {
                IApplication[] reference = null;
                var diagnostics = new System.Collections.Concurrent.ConcurrentQueue<string>();
                var session = new Session(() => CreateApplication(cts, out reference), TimeSpan.FromSeconds(2),
                    kind => diagnostics.Enqueue(kind));
                try
                {
                    try
                    {
                        Call(session, () => { entered.Set(); gate.Wait(); });
                        throw new Exception("dispatch timeout was not reported");
                    }
                    catch (TimeoutException ex)
                    {
                        Check(entered.IsSet && ex.Data.Contains("IntunerTerminalGuiFailure"), "stalled action reports a fatal timeout");
                        session.EndBusy();
                    }
                }
                finally { gate.Set(); session.Dispose(); }
                Check(!reference[0].Initialized, "timed-out session eventually releases the application");
            }

            using (var cts = new CancellationTokenSource())
            using (var gate = new ManualResetEventSlim())
            using (var entered = new ManualResetEventSlim())
            {
                IApplication[] reference = null;
                var diagnostics = new System.Collections.Concurrent.ConcurrentQueue<string>();
                var session = new Session(() => CreateApplication(cts, out reference), TimeSpan.FromSeconds(2),
                    kind => diagnostics.Enqueue(kind));
                var blocked = Task.Run(() =>
                {
                    try { Call(session, () => { entered.Set(); gate.Wait(); }); }
                    catch (TimeoutException) { }
                });
                try
                {
                    Check(entered.Wait(TimeSpan.FromSeconds(5)), "shutdown test action started");
                    var timer = Stopwatch.StartNew();
                    session.Dispose();
                    Check(timer.Elapsed < TimeSpan.FromSeconds(6), "shutdown does not wait indefinitely");
                }
                finally { gate.Set(); }
                Check(blocked.Wait(TimeSpan.FromSeconds(5)), "stalled action completes after release");
                Check(SpinWait.SpinUntil(() => !reference[0].Initialized, TimeSpan.FromSeconds(5)), "shutdown releases the application after the stall");
                Check(diagnostics.Contains("Shutdown"), "shutdown failure is logged");
            }

            using (var cts = new CancellationTokenSource())
            {
                IApplication[] reference = null;
                var diagnostics = new System.Collections.Concurrent.ConcurrentQueue<string>();
                var session = new Session(() => CreateApplication(cts, out reference), TimeSpan.FromSeconds(2),
                    kind => diagnostics.Enqueue(kind));
                Call(session, () => reference[0].RequestStop());
                var stopped = (TaskCompletionSource<bool>)typeof(Session).GetField("stopped", BindingFlags.Instance | BindingFlags.NonPublic).GetValue(session);
                Check(stopped.Task.Wait(TimeSpan.FromSeconds(5)), "session stopped before shutdown error test");
                typeof(Session).GetField("failure", BindingFlags.Instance | BindingFlags.NonPublic)
                    .SetValue(session, new InvalidOperationException("test shutdown failure"));
                var original = new ArgumentException("original failure");
                var previousError = Console.Error;
                var warning = new System.IO.StringWriter();
                try
                {
                    Console.SetError(warning);
                    try
                    {
                        try { throw original; }
                        finally { session.Dispose(); }
                    }
                    catch (ArgumentException ex) { Check(ReferenceEquals(ex, original), "shutdown does not hide the original error"); }
                }
                finally { Console.SetError(previousError); }
                Check(diagnostics.Contains("Shutdown"), "shutdown error is logged after releasing resources");
                Check(warning.ToString().Trim() == "Terminal.Gui shutdown failed; restart INTUNER.", "shutdown produces one clear warning");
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
