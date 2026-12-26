$ErrorActionPreference = 'Stop'
$null = . (Join-Path $PSScriptRoot 'Test-Init26.ps1') -KeepOpen
$names = @{}
foreach ($path in $paths) { $names[[IO.Path]::GetFileName($path)] = $true }
$refs = @($paths) + @(Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' |
    Where-Object { -not $names.ContainsKey($_.Name) } | Select-Object -ExpandProperty FullName)
$bridge = [IO.File]::ReadAllText($bridgePath)
$start = $bridge.IndexOf('        private void HandleKey(', [StringComparison]::Ordinal)
$end = $bridge.IndexOf('        private MenuBarItem NavigationItem(', $start, [StringComparison]::Ordinal)
if ($start -lt 0 -or $end -lt 0) { throw 'Cannot find the staged keyboard handler.' }
$source = $bridge.Substring(0, $bridge.IndexOf('    public sealed class Grid', [StringComparison]::Ordinal))
$source += @'
    public sealed class Keyboard26Test
    {
        private readonly Window window;
        private bool loading;
        private bool cancellationEnabled;
        private readonly CancellationTokenSource operationCancellation = new CancellationTokenSource();
        private readonly Label cancelHint = new Label();
        private bool waiting;
        private object confirmationPopup;
        private object menuHelpPopup = null;
        private DateTime lastInput;
        private readonly FakeScreen screen = new FakeScreen();
        private readonly List<FakeTable> tables = new List<FakeTable>();
        private string answer;
        private sealed class FakeScreen
        {
            public bool EditableReload;
            public bool SingleKey;
            public FakeGrid[] Grids = new FakeGrid[0];
            public FakeShortcut[] Shortcuts = new FakeShortcut[0];
        }
        private sealed class FakeGrid
        {
            public bool ActivateMenu = false;
            public bool ActivateNumber = false;
            public bool ActivateEnter = false;
            public string[] MenuHelp = null;
            public DataTable Data = new DataTable();
        }
        private sealed class FakeShortcut { public string Key; public string Action; }
        private sealed class FakeTable { public bool HasFocus = false; public int SelectedRow = 0; }
        private void ShowMenuHelp(FakeTable table, string help) { }
        private void Complete(string value) { answer = value; }
        private static void Check(bool condition, string message)
        {
            if (!condition) throw new Exception(message);
        }

        private Keyboard26Test(IApplication app)
        {
            window = new Window { App = app, Frame = new Rect(0, 0, 70, 10) };
            window.BeginInit();
            window.EndInit();
            window.KeyDown += HandleKey;
        }

        private void Send(Key key) { window.NewKeyDownEvent(key); }
'@
$source += $bridge.Substring($start, $end - $start)
$source += @'
        public static void Run(IApplication app)
        {
            var test = new Keyboard26Test(app);
            try
            {
                test.loading = true;
                test.cancellationEnabled = true;
                var escape = new Key(Key.Esc);
                test.Send(escape);
                Check(test.operationCancellation.IsCancellationRequested && escape.Handled, "escape cancels active operation");
                test.loading = false;
                test.waiting = true;
                test.confirmationPopup = new object();
                var ctrlY = new Key(Key.Y.WithCtrl);
                test.Send(ctrlY);
                Check(test.answer == null && ctrlY.Handled, "modified confirmation key is rejected");
                var yes = new Key(Key.Y);
                test.Send(yes);
                Check(test.answer == "Y" && yes.Handled, "unmodified confirmation key accepted");
                test.answer = null;
                test.confirmationPopup = null;
                test.screen.EditableReload = true;
                var reload = new Key(Key.R.WithCtrl);
                test.Send(reload);
                Check(test.answer == "\u0001RELOAD" && reload.Handled, "control-R reload");
                test.answer = null;
                test.screen.EditableReload = false;
                test.screen.SingleKey = true;
                var digit = new Key('5');
                test.Send(digit);
                Check(test.answer == "5" && digit.Handled, "single-key input");
                test.answer = null;
                test.screen.Shortcuts = new[] { new FakeShortcut { Key = "A", Action = "ABOUT" } };
                var shortcut = new Key(Key.A);
                test.Send(shortcut);
                Check(test.answer == "ABOUT" && shortcut.Handled, "shortcut activation");
                Check(IsSpaceKey(new Key(Key.Space.WithCtrl)) && !IsSpaceKey(new Key(Key.A)), "space key modifier handling");
                Check(KeyCharacter(new Key(Key.A.WithCtrl)) == "A", "shortcut character with modifier");
            }
            finally
            {
                test.operationCancellation.Dispose();
                test.window.Dispose();
            }
        }
    }
}
'@
$output = Join-Path ([IO.Path]::GetTempPath()) ('intuner-keyboard-' + [guid]::NewGuid().ToString('N') + '.dll')
try {
    Add-Type -TypeDefinition $source -ReferencedAssemblies $refs -OutputAssembly $output -CompilerOptions '/nowarn:1701,0618'
    $assembly = Import-TerminalGuiTestAssembly -Path $output
    $assembly.GetType('Intuner.TerminalGui.Keyboard26Test', $true).GetMethod('Run').Invoke($null, @($app))
    Write-Output 'v2.6 cancellation, confirmation, reload and shortcut key checks passed.'
}
finally {
    $cts.Cancel()
    $app.Dispose()
    $cts.Dispose()
    if (Test-Path -LiteralPath $output -PathType Leaf) { Remove-Item -LiteralPath $output -Force }
}
