namespace Intuner.TerminalGui
{
    public sealed partial class Session
    {
        public Session() : this(() => Application.Create()) { }

        internal Session(Func<IApplication> applicationFactory) : this(applicationFactory, TimeSpan.FromSeconds(30)) { }

        internal Session(Func<IApplication> applicationFactory, TimeSpan waitTimeout) : this(applicationFactory, waitTimeout, WriteDiagnostic) { }

        internal Session(Func<IApplication> applicationFactory, TimeSpan waitTimeout, Action<string> diagnostic)
        {
            this.applicationFactory = applicationFactory ?? throw new ArgumentNullException(nameof(applicationFactory));
            this.diagnostic = diagnostic ?? throw new ArgumentNullException(nameof(diagnostic));
            if (waitTimeout <= TimeSpan.Zero || waitTimeout.TotalMilliseconds > Int32.MaxValue)
                throw new ArgumentOutOfRangeException(nameof(waitTimeout));
            this.waitTimeout = waitTimeout;
            thread = new Thread(Run) { IsBackground = true, Name = "INTUNER Terminal.Gui" };
            thread.SetApartmentState(ApartmentState.STA);
            thread.Start();
            if (!ready.Task.Wait(waitTimeout))
            {
                Abandon();
                throw MarkTerminalFailure(new TimeoutException("Terminal.Gui startup timed out; restart INTUNER."));
            }
            CheckFailure();
        }

        private void Run()
        {
            try
            {
                app = applicationFactory();
                if (app == null) throw new InvalidOperationException("The Terminal.Gui application factory returned null.");
                app.Init();
                window = new StyledWindow { App = app };
                window.SetScheme(GrayColors());
                window.KeyDown += HandleKey;
                app.AddTimeout(TimeSpan.FromMilliseconds(150), () =>
                {
                    if (loading && activityProgress != null && activityProgress.Frame.Width >= 3)
                        activityProgress.Pulse();
                    if (pendingFilter != null && Stopwatch.GetTimestamp() >= filterDueTicks) FlushPendingFilter();
                    Resize();
                    if (waiting && menuHelpPopup == null && confirmationPopup == null &&
                        (menuBar == null || !menuBar.IsOpen()) && screen.IdleTimeoutSeconds > 0)
                    {
                        if (window.Frame.Width < 54 || window.Frame.Height < 10) lastInput = DateTime.UtcNow;
                        else if ((DateTime.UtcNow - lastInput).TotalSeconds >= screen.IdleTimeoutSeconds) Complete("IDLE");
                    }
                    return true;
                });
                app.Invoke(() =>
                {
                    if (Volatile.Read(ref abandoned) != 0) app.RequestStop();
                    ready.TrySetResult(true);
                });
                app.Run(window);
            }
            catch (Exception ex) { failure = ex; }
            finally
            {
                try { if (window != null) window.Dispose(); }
                catch (Exception ex) { if (failure == null) failure = ex; }
                try { if (app != null) app.Dispose(); }
                catch (Exception ex) { if (failure == null) failure = ex; }
                try { if (operationCancellation != null) operationCancellation.Dispose(); }
                catch (Exception ex) { if (failure == null) failure = ex; }
                if (Volatile.Read(ref abandoned) != 0) RestoreTerminal();
                ready.TrySetResult(true);
                stopped.TrySetResult(true);
            }
        }

        private void CheckFailure()
        {
            if (failure != null)
            {
                Abandon();
                throw MarkTerminalFailure(new InvalidOperationException("Terminal.Gui failed.", failure));
            }
            if (Volatile.Read(ref abandoned) != 0) throw MarkTerminalFailure(new InvalidOperationException("Terminal.Gui is unavailable after a timeout; restart INTUNER."));
            if (stopped.Task.IsCompleted)
            {
                Abandon();
                throw MarkTerminalFailure(new InvalidOperationException("Terminal.Gui closed unexpectedly."));
            }
        }

        private void Dispatch(Action action)
        {
            CheckFailure();
            var done = new TaskCompletionSource<Exception>(TaskCreationOptions.RunContinuationsAsynchronously);
            Task.Run(() =>
            {
                try
                {
                    app.Invoke(() =>
                    {
                        Exception error = null;
                        try { if (Volatile.Read(ref abandoned) == 0) action(); }
                        catch (Exception ex) { error = ex; }
                        finally
                        {
                            if (Volatile.Read(ref abandoned) != 0)
                            {
                                try { app.RequestStop(); }
                                catch (Exception) { LogFailure("StopAfterTimeout"); }
                            }
                            done.TrySetResult(error);
                        }
                    });
                }
                catch (Exception ex) { done.TrySetResult(ex); }
            });
            if (Task.WaitAny(new Task[] { done.Task, stopped.Task }, waitTimeout) == -1)
            {
                Abandon();
                throw MarkTerminalFailure(new TimeoutException("Terminal.Gui did not respond; restart INTUNER."));
            }
            if (!done.Task.IsCompleted) CheckFailure();
            if (failure != null) CheckFailure();
            if (done.Task.Result != null) throw new InvalidOperationException("Cannot update Terminal.Gui.", done.Task.Result);
        }

        public void Dispose()
        {
            if (Interlocked.Exchange(ref disposed, 1) != 0) return;
            try
            {
                if (!stopped.Task.IsCompleted && Volatile.Read(ref abandoned) == 0)
                    Dispatch(() => { waiting = false; app.RequestStop(); });
                if (!thread.Join(waitTimeout))
                    throw new TimeoutException("Terminal.Gui shutdown timed out.");
                if (failure != null) throw new InvalidOperationException("Terminal.Gui shutdown failed.", failure);
            }
            catch (Exception)
            {
                bool alreadyAbandoned = Volatile.Read(ref abandoned) != 0;
                Abandon();
                LogFailure("Shutdown");
                if (!alreadyAbandoned)
                {
                    try { Console.Error.WriteLine("Terminal.Gui shutdown failed; restart INTUNER."); }
                    catch (Exception) { LogFailure("ShutdownWarning"); }
                }
            }
        }

        private void Abandon()
        {
            Interlocked.Exchange(ref abandoned, 1);
            RestoreTerminal();
        }

        private static T MarkTerminalFailure<T>(T error) where T : Exception
        {
            error.Data["IntunerTerminalGuiFailure"] = true;
            error.GetBaseException().Data["IntunerTerminalGuiFailure"] = true;
            return error;
        }

        private void RestoreTerminal()
        {
            try
            {
                if (!Console.IsOutputRedirected) Console.Write("\u001b[0m\u001b[?7h\u001b[?25h\u001b[?1049l");
            }
            catch (Exception) { LogFailure("TerminalRestore"); }
        }

        private void LogFailure(string kind)
        {
            try { diagnostic(kind); }
            catch (Exception)
            {
                Interlocked.Exchange(ref diagnosticWriteFailed, 1);
                try { Console.Error.WriteLine("Terminal.Gui diagnostic could not be saved."); }
                catch (Exception) { Interlocked.Exchange(ref diagnosticWriteFailed, 1); }
            }
        }

        public bool DiagnosticWriteFailed { get { return Volatile.Read(ref diagnosticWriteFailed) != 0; } }

        private static void WriteDiagnostic(string kind)
        {
            string root = Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);
            if (String.IsNullOrWhiteSpace(root)) throw new InvalidOperationException("Settings directory unavailable.");
            string directory = System.IO.Path.Combine(root, "INTUNER");
            System.IO.Directory.CreateDirectory(directory);
            string line = DateTimeOffset.UtcNow.ToString("o") + " operation=TerminalGui kind=" + kind + Environment.NewLine;
            System.IO.File.AppendAllText(System.IO.Path.Combine(directory, "errors.log"), line, new UTF8Encoding(false));
        }
    }
}
