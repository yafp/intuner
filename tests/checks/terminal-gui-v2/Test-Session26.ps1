$ErrorActionPreference = 'Stop'
$null = . (Join-Path $PSScriptRoot 'Probe-TerminalGui26.ps1')
$names = @{}
foreach ($path in $paths) { $names[[IO.Path]::GetFileName($path)] = $true }
$refs = @($paths) + @(Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' |
    Where-Object { -not $names.ContainsKey($_.Name) } | Select-Object -ExpandProperty FullName)
$bridge = [IO.File]::ReadAllText($bridgePath)
$source = $bridge.Substring(0, $bridge.LastIndexOf('}', [StringComparison]::Ordinal))
$source += @'
    public static class Session26Test
    {
        private static void Check(bool condition, string message)
        {
            if (!condition) throw new Exception(message);
        }

        private static IApplication CreateApplication(CancellationTokenSource cts)
        {
            var terminal = typeof(IApplication).Assembly;
            var outputType = terminal.GetType("Terminal.Gui.Drivers.AnsiOutput", true);
            var output = Activator.CreateInstance(outputType, new object[] { AppModel.FullScreen });
            outputType.GetProperty("CaptureOutput").SetValue(output, true);
            outputType.GetMethod("SetSize").Invoke(output, new object[] { 100, 30 });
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
            return (IApplication)ctor.Invoke(new[] { factory });
        }

        private static object Field(Session session, string name)
        {
            return typeof(Session).GetField(name, BindingFlags.Instance | BindingFlags.NonPublic).GetValue(session);
        }

        private static void Ui(Session session, Action action)
        {
            typeof(Session).GetMethod("Dispatch", BindingFlags.Instance | BindingFlags.NonPublic)
                .Invoke(session, new object[] { action });
        }

        private static void WaitForRead(Session session)
        {
            bool waiting = false;
            Check(SpinWait.SpinUntil(() => {
                Ui(session, () => waiting = (bool)Field(session, "waiting"));
                return waiting;
            }, TimeSpan.FromSeconds(10)), "screen became ready for input");
        }

        public static void Run()
        {
            var data = new DataTable();
            data.Columns.Add("Name");
            data.Rows.Add("alpha");
            data.Rows.Add("beta");
            var screen = new Screen {
                Header = "Test",
                View = "Results",
                Theme = "Dracula",
                Text = "",
                Notice = "",
                Prompt = "",
                LiveFilter = true,
                SingleKey = true,
                SeparateLiveFilter = true,
                ShowDataStatus = true,
                Grids = new[] { new Grid { Title = "Devices (2)", Data = data } },
                Shortcuts = new[] { new Shortcut { Key = "R", Text = "Reload" } }
            };
            using (var cts = new CancellationTokenSource())
            using (var session = new Session(() => CreateApplication(cts)))
            {
                session.Busy(screen);
                var token = session.EnableCancellation();
                session.UpdateProgress(3, 14);
                Ui(session, () => Check(((Label)Field(session, "cancelHint")).Text.Contains("3 pages 14 records"),
                    "busy progress displays page and record counts"));
                Ui(session, () => ((Window)Field(session, "window")).NewKeyDownEvent(Key.Esc));
                Check(token.IsCancellationRequested, "busy screen cancellation");
                session.EndBusy();

                var reading = System.Threading.Tasks.Task.Run(() => session.Read(screen));
                WaitForRead(session);
                Ui(session, () => {
                    var tables = (List<StyledTableView>)Field(session, "tables");
                    tables[0].NewKeyDownEvent(Key.Space);
                    var details = (TextView)Field(session, "recordDetailsText");
                    Check(details != null && details.Text.Contains("alpha"), "space opens selected record details");
                    details.SetFocus();
                    details.NewMouseEvent(new Mouse { Flags = MouseFlags.RightButtonClicked, Position = new Point(1, 1) });
                    Check(details.ContextMenu.Visible, "right click opens details context menu");
                    var copy = details.ContextMenu.Root.SubViews.OfType<MenuItem>().First(item => item.Title == "_Copy");
                    Check(!copy.Enabled, "copy disabled without selection");
                    var selectAll = details.ContextMenu.Root.SubViews.OfType<MenuItem>().First(item => item.Title == "Select _all");
                    selectAll.NewKeyDownEvent(Key.Enter);
                    Check(details.SelectedLength > 0, "context menu selects all details");
                    details.NewMouseEvent(new Mouse { Flags = MouseFlags.RightButtonClicked, Position = new Point(1, 1) });
                    Check(details.ContextMenu.Visible && copy.Enabled, "copy enabled with selection");
                    details.ContextMenu.Visible = false;
                    details.NewKeyDownEvent(Key.PageDown);
                    Check(details.Text.Contains("beta") && tables[0].SelectedRow == 1, "page down displays next record");
                    details.NewKeyDownEvent(Key.Esc);
                    Check(Field(session, "recordDetailsPopup") == null, "Escape closes record details");
                    var input = (TextField)Field(session, "filterInput");
                    input.SetFocus();
                    Check(input.HasFocus, "filter field receives focus");
                    input.Text = "beta";
                    tables[0].SetFocus();
                    Check(data.Rows.Count == 1 && (string)data.Rows[0][0] == "beta", "live filter applies to real session");
                    Check(tables[0].SelectedRow == 0, "filtered selection remains valid");
                    var gridTabs = (List<TabView.Tab>)Field(session, "gridTabs");
                    Check(gridTabs[0].Text.Contains("(1 of 2)"), "filtered tab count updated");
                    input.Text = "no match";
                    typeof(Session).GetMethod("FlushPendingFilter", BindingFlags.Instance | BindingFlags.NonPublic)
                        .Invoke(session, null);
                    Check(data.Rows.Count == 0, "filter supports no matches");
                    input.Text = "";
                    typeof(Session).GetMethod("FlushPendingFilter", BindingFlags.Instance | BindingFlags.NonPublic)
                        .Invoke(session, null);
                    Check(data.Rows.Count == 2 && gridTabs[0].Text.Contains("(2)"), "clearing filter restores rows and count");
                    ((Window)Field(session, "window")).NewKeyDownEvent(Key.Esc);
                });
                Check(reading.Wait(TimeSpan.FromSeconds(10)) && reading.Result == "ESC", "read completes on Escape");
                reading = System.Threading.Tasks.Task.Run(() => session.Read(screen));
                WaitForRead(session);
                int activated = 0, accepted = 0;
                string state = "";
                Ui(session, () => {
                    var bar = (MenuBar)Field(session, "menuBar");
                    var main = bar.SubViews.OfType<MenuBarItem>().First(item => item.Title.Trim() == "Main Menu");
                    main.Activated += (sender, args) => activated++;
                    main.Accepted += (sender, args) => accepted++;
                    state = "initialized=" + main.IsInitialized + ", enabled=" + main.Enabled + ", frame=" + main.Frame;
                    main.NewMouseEvent(new Mouse { Flags = MouseFlags.LeftButtonClicked, Position = new Point(1, 0) });
                });
                Check(reading.Wait(TimeSpan.FromSeconds(10)) && reading.Result == "\u0001NAV:MAIN",
                    "top-level menu click requests navigation, activated=" + activated + ", accepted=" + accepted + ", " + state);
                reading = System.Threading.Tasks.Task.Run(() => session.Read(screen));
                WaitForRead(session);
                Ui(session, () => {
                    var bar = (MenuBar)Field(session, "menuBar");
                    var main = bar.SubViews.OfType<MenuBarItem>().First(item => item.Title.Trim() == "Main Menu");
                    main.NewKeyDownEvent(Key.Enter);
                });
                Check(reading.Wait(TimeSpan.FromSeconds(10)) && reading.Result == "\u0001NAV:MAIN",
                    "top-level menu Enter requests navigation");
                reading = System.Threading.Tasks.Task.Run(() => session.Read(screen));
                WaitForRead(session);
                Ui(session, () => {
                    var bar = (MenuBar)Field(session, "menuBar");
                    var app = (IApplication)Field(session, "app");
                    app.Keyboard.RaiseKeyDownEvent(Key.F9);
                    Check(bar.IsOpen(), "F9 opens the reports menu");
                    var reports = bar.SubViews.OfType<MenuBarItem>().First(item => item.Title.Trim() == "Reports");
                    Check(reports.PopoverMenu.Visible, "reports popover is visible");
                    var category = reports.PopoverMenu.Root.SubViews.OfType<MenuItem>()
                        .First(item => item.Title == "Devices");
                    Check(category.SubMenu != null, "report category has nested menu");
                    category.SetFocus();
                    app.Keyboard.RaiseKeyDownEvent(Key.CursorRight);
                    Check(category.SubMenu.Visible, "report category opens its nested menu");
                    var item = category.SubMenu.SubViews.OfType<MenuItem>()
                        .First(child => child.Title == "Device Compliance");
                    item.NewKeyDownEvent(Key.Enter);
                });
                Check(reading.Wait(TimeSpan.FromSeconds(10)) && reading.Result == "\u0001NAV:2/2/1",
                    "nested report Enter requests navigation");
                var issues = new DataTable();
                foreach (var column in new[] { "ID", "Status", "Updated", "Resolved", "Title" }) issues.Columns.Add(column);
                issues.Rows.Add("A", "serviceDegradation", "today", "", "First issue");
                issues.Rows.Add("B", "serviceRestored", "yesterday", "", "Second issue");
                var healthScreen = new Screen {
                    Header = "Test", View = "Intune Service Health", Theme = "Dracula",
                    Text = "", Headings = new string[0], StyledLines = new StyledLine[0],
                    Notice = "", Prompt = "", SingleKey = true, LiveFilter = true,
                    Grids = new[] { new Grid { Title = "Recent issues (2)", Data = issues, LinkColumn = "ID" } },
                    Shortcuts = new Shortcut[0]
                };
                reading = System.Threading.Tasks.Task.Run(() => session.Read(healthScreen));
                WaitForRead(session);
                Ui(session, () => {
                    var app = (IApplication)Field(session, "app");
                    var table = ((List<StyledTableView>)Field(session, "tables"))[0];
                    table.SetFocus();
                    Check(table.HasFocus, "recent issues table receives focus");
                    var cellToScreen = typeof(StyledTableView).GetMethod("CellToScreen", BindingFlags.Instance | BindingFlags.NonPublic);
                    var origin = table.FrameToScreen().Location;
                    Action draw = () => {
                        app.Driver.Clip = new Region(app.Driver.Screen);
                        table.SetNeedsDraw();
                        table.Draw(new DrawContext());
                    };
                    Func<int, int, Color> background = (column, row) => {
                        var cell = ((Point?)cellToScreen.Invoke(table, new object[] { column, row })).Value;
                        return app.Driver.Contents[origin.Y + cell.Y, origin.X + cell.X].Attribute.Value.Background.GetClosestNamedColor16();
                    };
                    draw();
                    Check(background(0, 0) == ThemePalette.Selection.Background.GetClosestNamedColor16() &&
                        background(1, 0) == ThemePalette.Selection.Background.GetClosestNamedColor16(),
                        "recent issue selection highlights both link and status columns");
                    table.NewKeyDownEvent(new Key(Key.CursorDown));
                    Check(table.SelectedRow == 1, "down selects the next issue");
                    draw();
                    Check(background(0, 1) == ThemePalette.Selection.Background.GetClosestNamedColor16() &&
                        background(1, 1) == ThemePalette.Selection.Background.GetClosestNamedColor16() &&
                        background(0, 0) == ThemePalette.Background, "highlight follows the selected issue");
                    var statusCell = ((Point?)cellToScreen.Invoke(table, new object[] { 1, 0 })).Value;
                    Check(app.Driver.Contents[origin.Y + statusCell.Y, origin.X + statusCell.X].Attribute.Value.Foreground.GetClosestNamedColor16() ==
                        ThemePalette.Foreground(Color.BrightRed), "unselected issue retains its status color");
                    table.NewKeyDownEvent(new Key(Key.CursorUp));
                    Check(table.SelectedRow == 0, "up selects the previous issue");
                    table.NewKeyDownEvent(new Key(Key.CursorRight));
                    Check(table.SelectedColumn == 1, "issue table retains horizontal navigation");
                    table.NewKeyDownEvent(new Key(Key.CursorLeft));
                    Check(table.SelectedColumn == 0, "issue link column remains reachable");
                    table.NewKeyDownEvent(new Key(Key.Enter));
                    Check(((Label)Field(session, "notice")).Text.Contains("Link unavailable"),
                        "Enter still activates the selected issue link");
                    ((Window)Field(session, "window")).NewKeyDownEvent(Key.Esc);
                });
                Check(reading.Wait(TimeSpan.FromSeconds(10)) && reading.Result == "ESC", "service health closes on Escape");
                var menuData = new DataTable();
                menuData.Columns.Add("Key");
                menuData.Columns.Add("Option");
                menuData.Rows.Add("", "Heading");
                menuData.Rows.Add("[1]", "First");
                menuData.Rows.Add("", "");
                menuData.Rows.Add("[2]", "Second");
                menuData.Rows.Add("", "");
                var menuScreen = new Screen {
                    Header = "Test",
                    View = "Main Menu",
                    Theme = "Dracula",
                    Notice = "",
                    Prompt = "",
                    SingleKey = true,
                    Grids = new[] { new Grid {
                        Title = "Options", Data = menuData, ActivateMenu = true, SkipMenuLabels = true,
                        MenuKeys = new[] { "", "1", "", "2", "" }
                    } },
                    Shortcuts = new Shortcut[0]
                };
                reading = System.Threading.Tasks.Task.Run(() => session.Read(menuScreen));
                WaitForRead(session);
                bool tableFocused = false;
                string focusState = "";
                Ui(session, () => {
                    var table = ((List<StyledTableView>)Field(session, "tables"))[0];
                    tableFocused = table.HasFocus;
                    focusState = "visible=" + table.Visible + ", canFocus=" + table.CanFocus +
                        ", parent=" + table.SuperView + ", parentCanFocus=" + table.SuperView.CanFocus +
                        ", tabsCanFocus=" + ((TabView)Field(session, "tabs")).CanFocus +
                        ", windowFocus=" + ((Window)Field(session, "window")).MostFocused;
                    for (View v = table; v != null; v = v.SuperView)
                        focusState += "; " + v.GetType().Name + "(visible=" + v.Visible + ",enabled=" + v.Enabled +
                            ",focusable=" + v.CanFocus + ",tab=" + v.TabStop + ",focused=" + v.HasFocus + ")";
                    Check(table.SelectedRow == 1, "menu initially selects first actionable row");
                    Check(tableFocused, "main menu initially focuses its table: " + focusState);
                    var app = (IApplication)Field(session, "app");
                    app.Driver.Clip = new Region(app.Driver.Screen);
                    table.SetNeedsDraw();
                    table.Draw(new DrawContext());
                    var origin = table.FrameToScreen().Location;
                    var cellToScreen = typeof(StyledTableView).GetMethod("CellToScreen", BindingFlags.Instance | BindingFlags.NonPublic);
                    var firstCell = ((Point?)cellToScreen.Invoke(table, new object[] { 0, 1 })).Value;
                    var secondCell = ((Point?)cellToScreen.Invoke(table, new object[] { 1, 1 })).Value;
                    var selectionBackground = ThemePalette.Selection.Background.GetClosestNamedColor16();
                    for (int x = firstCell.X; x < Math.Min(table.Viewport.Width - 1, table.GetContentSize().Width - 1); x++)
                        Check(app.Driver.Contents[origin.Y + firstCell.Y, origin.X + x].Attribute.Value.Background.GetClosestNamedColor16() == selectionBackground,
                            "selected menu row spans both columns at x=" + x + ": " +
                            app.Driver.Contents[origin.Y + firstCell.Y, origin.X + x].Attribute);
                    foreach (var x in new[] { firstCell.X + 4, secondCell.X + 7 })
                        Check(app.Driver.Contents[origin.Y + 1, origin.X + x].Attribute.Value.Background.GetClosestNamedColor16() == ThemePalette.Background,
                            "header padding uses canvas background at x=" + x + ": " + app.Driver.Contents[origin.Y + 1, origin.X + x].Attribute);
                    app.Keyboard.RaiseKeyDownEvent(Key.CursorDown);
                    Check(table.SelectedRow == 3, "menu skips spacer when moving down");
                    app.Driver.Clip = new Region(app.Driver.Screen);
                    table.SetNeedsDraw();
                    table.Draw(new DrawContext());
                    var nextCell = ((Point?)cellToScreen.Invoke(table, new object[] { 1, 3 })).Value;
                    Check(app.Driver.Contents[origin.Y + nextCell.Y, origin.X + nextCell.X].Attribute.Value.Background.GetClosestNamedColor16() == selectionBackground,
                        "highlight follows keyboard selection");
                    Check(app.Driver.Contents[origin.Y + firstCell.Y, origin.X + firstCell.X].Attribute.Value.Background.GetClosestNamedColor16() == ThemePalette.Background,
                        "previous row loses selection highlight");
                    app.Keyboard.RaiseKeyDownEvent(Key.CursorDown);
                    Check(table.SelectedRow == 1, "menu wraps from last to first action");
                    app.Keyboard.RaiseKeyDownEvent(Key.CursorUp);
                    Check(table.SelectedRow == 3, "menu wraps from first to last action");
                    app.Keyboard.RaiseKeyDownEvent(Key.Enter);
                });
                bool finished = reading.Wait(TimeSpan.FromSeconds(10));
                Check(finished && reading.Result == "2",
                    "Enter activates selected menu action, finished=" + finished + ", result=" +
                    (finished ? reading.Result : "<none>") + ", focus=" + tableFocused + ", " + focusState);
                reading = System.Threading.Tasks.Task.Run(() => session.Read(menuScreen));
                WaitForRead(session);
                Ui(session, () => {
                    var table = ((List<StyledTableView>)Field(session, "tables"))[0];
                    var method = typeof(StyledTableView).GetMethod("CellToScreen", BindingFlags.Instance | BindingFlags.NonPublic);
                    var cell = (Point?)method.Invoke(table, new object[] { 0, 3 });
                    Check(cell.HasValue, "action row is visible");
                    table.NewMouseEvent(new Mouse { Flags = MouseFlags.LeftButtonClicked, Position = cell.Value });
                });
                Check(reading.Wait(TimeSpan.FromSeconds(10)) && reading.Result == "2",
                    "mouse click activates selected menu action");
                var preferences = new DataTable();
                preferences.Columns.Add("Number");
                preferences.Columns.Add("Preference");
                preferences.Columns.Add("Value");
                preferences.Rows.Add("1", "Show data status", "Off");
                var settings = new Screen {
                    Header = "Test",
                    View = "Settings",
                    Theme = "Dracula",
                    Notice = "",
                    Prompt = "",
                    SingleKey = true,
                    Grids = new[] { new Grid { Title = "Preferences", Data = preferences } },
                    Shortcuts = new Shortcut[0]
                };
                reading = System.Threading.Tasks.Task.Run(() => session.Read(settings));
                WaitForRead(session);
                Ui(session, () => {
                    var tabs = (TabView)Field(session, "tabs");
                    var checkbox = tabs.SelectedTab.View.SubViews.OfType<PreferenceCheckBox>().Single();
                    Check(checkbox.HasFocus, "settings checkbox initially focused");
                    checkbox.NewKeyDownEvent(Key.Space);
                });
                Check(reading.Wait(TimeSpan.FromSeconds(10)) && reading.Result == "1",
                    "settings checkbox toggle selects preference");
                cts.Cancel();
            }
        }
    }
}
'@
$output = Join-Path ([IO.Path]::GetTempPath()) ('intuner-session-' + [guid]::NewGuid().ToString('N') + '.dll')
try {
    Add-Type -TypeDefinition $source -ReferencedAssemblies $refs -OutputAssembly $output -CompilerOptions '/nowarn:1701,0618'
    $assembly = Import-TerminalGuiTestAssembly -Path $output
    $assembly.GetType('Intuner.TerminalGui.Session26Test', $true).GetMethod('Run').Invoke($null, @())
}
catch {
    Write-Error -Message $_.Exception.ToString() -ErrorAction Continue
    throw
}
finally {
    if (Test-Path -LiteralPath $output -PathType Leaf) { Remove-Item -LiteralPath $output -Force }
}
Write-Output 'v2.6 full session, progress, cancellation, filtering, details, menus and settings checks passed.'
