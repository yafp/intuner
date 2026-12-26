$ErrorActionPreference = 'Stop'
$null = . (Join-Path $PSScriptRoot 'Test-Init26.ps1') -KeepOpen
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
$source += Get-Part '    public sealed class StyledLine' '    internal sealed class StyledMenuBar'
$source += Get-Part '    internal sealed class StyledMenuBar' '    internal sealed class PreferenceCheckBox'
$source += Get-Part '    internal sealed class PreferenceCheckBox' '    internal sealed class StyledWindow'
$source += Get-Part '    internal sealed class StyledWindow' '    internal sealed class DetailsView'
$source += Get-Part '    internal sealed class DetailsView' '    internal sealed class ActionLabel'
$source += Get-Part '    internal sealed class ActionLabel' '    internal sealed class StyledTabView'
$source += Get-Part '    internal sealed class StyledTabView' '    internal sealed class StyledTableView'
$source += Get-Part '    internal sealed class StyledTableView' '    internal sealed class GridBottomLine'
$source += Get-Part '    internal sealed class GridBottomLine' '    internal sealed class DimmedBackdrop'
$source += Get-Part '    internal sealed class DimmedBackdrop' '    public sealed class Screen'
$source += @'
    public static class Details26Test
    {
        private static void Check(bool condition, string message)
        {
            if (!condition) throw new Exception(message);
        }

        public static void Run(IApplication app)
        {
            ThemePalette.Current = "Transylvania";
            using (var styled = new Label())
            {
                var scheme = new ColorScheme {
                    Normal = ThemePalette.Make(Color.White, Color.Black),
                    Focus = ThemePalette.Make(Color.BrightCyan, Color.Black)
                };
                Check(ReferenceEquals(styled.WithScheme(scheme), styled), "styling preserves control type and instance");
                Check(styled.GetScheme().Equals(scheme), "explicit scheme applied");
                var updated = scheme with { Focus = scheme.Normal };
                styled.WithScheme(updated);
                Check(styled.GetScheme().Focus == scheme.Normal, "immutable scheme update applied");
                Check(scheme.Focus != scheme.Normal, "previous scheme remains unchanged");
            }
            var input = new StyledLine {
                Text = "a\u0301😀z",
                Segments = new[] { "a", "\u0301😀", "z" },
                Colors = new[] { "Red", "Green", "Cyan" },
                Backgrounds = new[] { "Blue", "Black", "Black" }
            };
            using (var view = new DetailsView(new[] { "Heading" }, new[] { input }))
            {
                var cells = new List<Cell> {
                    new Cell(null, false, "á"),
                    new Cell(null, false, "😀"),
                    new Cell(null, false, "z")
                };
                const BindingFlags flags = BindingFlags.Instance | BindingFlags.NonPublic;
                var draw = typeof(DetailsView).GetMethod("OnDrawReadOnlyColor", flags);
                draw.Invoke(view, new object[] { cells, 0, 0 });
                var offsets = (List<int>)typeof(DetailsView).GetField("lineOffsets", flags).GetValue(view);
                var colors = (List<Color>)typeof(DetailsView).GetField("lineColors", flags).GetValue(view);
                var backgrounds = (List<Color>)typeof(DetailsView).GetField("lineBackgrounds", flags).GetValue(view);
                Check(offsets.SequenceEqual(new[] { 0, 1, 3 }), "grapheme offsets");
                Check(colors[offsets[0]] == Color.BrightRed, "combined grapheme color");
                Check(backgrounds[offsets[0]] == Color.BrightBlue, "combined grapheme background");
                Check(colors[offsets[1]] == Color.BrightGreen, "supplementary grapheme color");
                Check(colors[offsets[2]] == Color.BrightCyan, "subsequent grapheme color");
                view.App = app;
                view.Frame = new System.Drawing.Rectangle(0, 0, 12, 2);
                view.Text = "a\u0301😀z\nHeading";
                view.ReadOnly = true;
                view.BeginInit();
                view.EndInit();
                view.Draw(new DrawContext());
                var displayed = app.Driver.Contents[0, 0];
                Check(displayed.Grapheme == "á", "combined grapheme displayed: " + displayed.Grapheme + ", " + view.Viewport);
                Check(displayed.Attribute.Value.Foreground.GetClosestNamedColor16() == Color.BrightRed, "combined grapheme style displayed");
            }
            int calls = 0;
            using (var action = new ActionLabel("Test", () => calls++))
            {
                var mouse = typeof(ActionLabel).GetMethod("OnMouseEvent", BindingFlags.Instance | BindingFlags.NonPublic);
                var left = new Mouse { Flags = MouseFlags.LeftButtonClicked };
                Check((bool)mouse.Invoke(action, new object[] { left }), "left click handled");
                Check(calls == 1, "left click activates once");
                var right = new Mouse { Flags = MouseFlags.RightButtonClicked };
                mouse.Invoke(action, new object[] { right });
                Check(calls == 1, "right click does not activate");
            }
            using (var list = new ActionList { App = app, Frame = new Rect(0, 0, 20, 3) })
            {
                for (int i = 0; i < 10; i++) list.Add(new Label { Text = "Action " + i, X = 0, Y = i, Width = 15, Height = 1 });
                list.SetContentSize(new System.Drawing.Size(20, 10));
                list.BeginInit();
                list.EndInit();
                list.NewKeyDownEvent(Key.CursorDown);
                Check(list.Viewport.Y == 1, "sidebar scrolls with down arrow");
                list.NewKeyDownEvent(Key.PageDown);
                Check(list.Viewport.Y == 4, "sidebar scrolls by one page");
                list.NewMouseEvent(new Mouse { Flags = MouseFlags.WheeledUp, Position = new Point(1, 1) });
                Check(list.Viewport.Y == 1, "sidebar scrolls with mouse wheel");
                list.NewKeyDownEvent(Key.PageUp);
                Check(list.Viewport.Y == 0, "sidebar scrolling clamps at top");
            }
            app.Driver.Clip = new Region(app.Driver.Screen);
            using (var line = new GridBottomLine { App = app, Frame = new System.Drawing.Rectangle(0, 0, 6, 1) })
            {
                line.BeginInit();
                line.EndInit();
                line.Draw(new DrawContext());
                for (int x = 0; x < 6; x++)
                    Check(app.Driver.Contents[0, x].Grapheme == Glyphs.HLine.ToString(), "bottom line at " + x);
            }
            app.Driver.Clip = new Region(app.Driver.Screen);
            app.Driver.Move(0, 0);
            app.Driver.SetAttribute(new Terminal.Gui.Drawing.Attribute(Color.White, Color.Black));
            app.Driver.AddStr("A😀z");
            using (var backdrop = new DimmedBackdrop { App = app, Frame = new System.Drawing.Rectangle(0, 0, 6, 1) })
            {
                backdrop.BeginInit();
                backdrop.EndInit();
                backdrop.Draw(new DrawContext());
                Check(app.Driver.Contents[0, 0].Grapheme == "A", "backdrop retains first character");
                Check(app.Driver.Contents[0, 1].Grapheme == "😀", "backdrop retains wide character");
                Check(app.Driver.Contents[0, 3].Grapheme == "z", "backdrop retains following character");
                Check(app.Driver.Contents[0, 0].Attribute.Value.Foreground.GetClosestNamedColor16() == Color.DarkGray, "backdrop dims first character");
                Check(app.Driver.Contents[0, 3].Attribute.Value.Foreground.GetClosestNamedColor16() == Color.DarkGray, "backdrop dims following character");
                var mouse = typeof(DimmedBackdrop).GetMethod("OnMouseEvent", BindingFlags.Instance | BindingFlags.NonPublic);
                Check((bool)mouse.Invoke(backdrop, new object[] { new Mouse { Flags = MouseFlags.LeftButtonClicked } }), "backdrop blocks click");
            }
            app.Driver.Clip = new Region(app.Driver.Screen);
            using (var checkbox = new PreferenceCheckBox("Option", true) { App = app, Frame = new System.Drawing.Rectangle(0, 0, 20, 1) })
            {
                checkbox.BeginInit();
                checkbox.EndInit();
                checkbox.Draw(new DrawContext());
                string text = "";
                for (int x = 0; x < 10; x++) text += app.Driver.Contents[0, x].Grapheme;
                Check(text == "[x] Option", "checked option text: " + text);
                app.Driver.Clip = new Region(app.Driver.Screen);
                checkbox.Value = CheckState.UnChecked;
                checkbox.SetNeedsDraw();
                checkbox.Draw(new DrawContext());
                text = "";
                for (int x = 0; x < 10; x++) text += app.Driver.Contents[0, x].Grapheme;
                Check(text == "[ ] Option", "unchecked option text: " + text);
                int changes = 0;
                checkbox.ValueChanged += (sender, args) => changes++;
                checkbox.NewKeyDownEvent(Key.Space);
                Check(changes == 1 && checkbox.Value == CheckState.Checked, "keyboard toggle raises one value change");
                checkbox.NewMouseEvent(new Mouse { Flags = MouseFlags.LeftButtonClicked, Position = new Point(1, 0) });
                Check(changes == 2 && checkbox.Value == CheckState.UnChecked, "mouse toggle raises one value change");
            }
            using (var button = new Button { App = app, Frame = new Rect(0, 0, 15, 1), Text = "Documentation" })
            {
                button.BeginInit();
                button.EndInit();
                int accepted = 0;
                button.Accepted += (sender, args) => accepted++;
                button.NewKeyDownEvent(Key.Enter);
                button.NewMouseEvent(new Mouse { Flags = MouseFlags.LeftButtonClicked, Position = new Point(1, 0) });
                Check(accepted == 2, "button accepts both Enter and mouse click");
            }
            app.Driver.Clip = new Region(app.Driver.Screen);
            using (var menu = new StyledMenuBar {
                App = app,
                Frame = new System.Drawing.Rectangle(0, 0, 30, 1),
                ActiveTitle = "Reports",
                Menus = new[] {
                    new MenuBarItem("Main Menu ", new View[0]),
                    new MenuBarItem("Reports ", new View[0])
                }
            })
            {
                menu.BeginInit();
                menu.EndInit();
                menu.Draw(new DrawContext());
                string text = "";
                for (int x = 0; x < 20; x++) text += app.Driver.Contents[0, x].Grapheme;
                Check(text == " Main Menu | Reports", "menu text: " + text);
                Check(app.Driver.Contents[0, 13].Attribute.Value.Background.GetClosestNamedColor16() == Color.White, "active menu background");
            }
            app.Driver.Clip = new Region(app.Driver.Screen);
            const string windowTitle = " INTUNER | Version: 0.4 | Tenant: T😀 | ";
            using (var window = new StyledWindow {
                App = app, Frame = new Rect(3, 3, 70, 8), Title = windowTitle, TenantHasHealthIssues = true
            })
            {
                window.BeginInit();
                window.EndInit();
                window.Draw(new DrawContext());
                int start = 3 + 70 - 2 - windowTitle.GetColumns();
                int appName = start + windowTitle.IndexOf("INTUNER", StringComparison.Ordinal);
                int tenant = start + windowTitle.IndexOf("T😀", StringComparison.Ordinal);
                Check(app.Driver.Contents[3, appName].Grapheme == "I", "window title text");
                Check(app.Driver.Contents[3, appName].Attribute.Value.Foreground.GetClosestNamedColor16() ==
                    ThemePalette.Make(Color.BrightCyan, Color.Black).Foreground.GetClosestNamedColor16(), "window app name color");
                Check(app.Driver.Contents[3, tenant].Grapheme == "T" &&
                    app.Driver.Contents[3, tenant + 1].Grapheme == "😀", "window title preserves wide grapheme");
                Check(app.Driver.Contents[3, tenant].Attribute.Value.Foreground.GetClosestNamedColor16() ==
                    new Terminal.Gui.Drawing.Attribute(Color.BrightRed, ThemePalette.Background).Foreground.GetClosestNamedColor16(),
                    "tenant issue color");
                window.TenantHasHealthIssues = false;
                app.Driver.Clip = new Region(app.Driver.Screen);
                window.SetNeedsDraw();
                window.Draw(new DrawContext());
                Check(app.Driver.Contents[3, tenant].Attribute.Value.Foreground.GetClosestNamedColor16() ==
                    ThemePalette.Make(Color.BrightCyan, Color.Black).Foreground.GetClosestNamedColor16(), "healthy tenant color");
                window.Frame = new Rect(3, 3, 14, 8);
                window.Title = "1234567😀tail";
                app.Driver.Clip = new Region(app.Driver.Screen);
                window.SetNeedsDraw();
                window.Draw(new DrawContext());
                int shortStart = 3 + 14 - 2 - 7;
                string shortened = "";
                for (int x = shortStart; x < shortStart + 7; x++) shortened += app.Driver.Contents[3, x].Grapheme;
                Check(shortened == "1234567", "window title truncates at grapheme boundaries");
            }
            app.Driver.Clip = new Region(app.Driver.Screen);
            using (var tabs = new StyledTabView { App = app, Frame = new Rect(0, 0, 30, 8) })
            {
                var firstTab = new TabView.Tab(" Devices (2) ", new View());
                var secondTab = new TabView.Tab(" Reports ", new View());
                tabs.BeginInit();
                tabs.AddTab(firstTab, true);
                tabs.AddTab(secondTab, false);
                tabs.EndInit();
                tabs.Layout();
                tabs.Draw(new DrawContext());
                Check(tabs.SelectedTab == firstTab && tabs.Tabs.SequenceEqual(new[] { firstTab, secondTab }), "tab order and selection");
                Check(StyledTabView.NameOf(firstTab) == "Devices (2)", "tab name");
                var firstBorder = (BorderView)firstTab.View.Border.View;
                var secondBorder = (BorderView)secondTab.View.Border.View;
                Check(firstBorder.TabOffset == 0 && secondBorder.TabOffset > firstBorder.TabOffset, "tab border positions");
                Check(app.Driver.Contents[0, firstBorder.TabOffset].Grapheme == Glyphs.ULCorner.ToString(), "tab corner rendered");
                Check(app.Driver.Contents[0, firstBorder.TabOffset].Attribute.Value.Foreground.GetClosestNamedColor16() ==
                    ThemePalette.Make(Color.BrightCyan, Color.Black).Foreground.GetClosestNamedColor16(), "selected tab border color");
                tabs.SelectedTab = secondTab;
                Check(tabs.SelectedTab == secondTab, "changing selected tab");
                app.Driver.Clip = new Region(app.Driver.Screen);
                tabs.SetNeedsDraw();
                tabs.Draw(new DrawContext());
                Check(app.Driver.Contents[0, firstBorder.TabOffset + 2].Attribute.Value.Foreground.GetClosestNamedColor16() ==
                    ThemePalette.Make(Color.White, Color.Black).Foreground.GetClosestNamedColor16(), "unselected tab border color");
                Check(app.Driver.Contents[0, secondBorder.TabOffset + 2].Attribute.Value.Foreground.GetClosestNamedColor16() ==
                    ThemePalette.Make(Color.BrightCyan, Color.Black).Foreground.GetClosestNamedColor16(), "changed selection border color");
                tabs.InvokeCommand(Command.Right);
                Check(tabs.SelectedTab == firstTab, "keyboard navigation wraps to the first tab");
                secondBorder.TitleView.NewMouseEvent(new Mouse { Flags = MouseFlags.LeftButtonClicked, Position = new Point(1, 1) });
                Check(tabs.SelectedTab == secondTab, "mouse selects tab title");
                int previousOffset = secondBorder.TabOffset;
                firstTab.Text = " Devices (12345) ";
                tabs.Layout();
                Check(secondBorder.TabOffset > previousOffset && StyledTabView.NameOf(firstTab) == "Devices (12345)",
                    "renamed tab updates subsequent tab offset: " + previousOffset + " => " + secondBorder.TabOffset +
                    ", length " + firstBorder.EffectiveTabLength + ", title " + firstTab.Text);
                tabs.Frame = new Rect(0, 0, 12, 8);
                tabs.Layout();
                tabs.TabScrollOffset = 0;
                tabs.EnsureSelectedTabIsVisible();
                Check(tabs.TabScrollOffset > 0, "selected overflowing tab is scrolled into view");
                app.Driver.Clip = new Region(app.Driver.Screen);
                tabs.SetNeedsDraw();
                tabs.Draw(new DrawContext());
                Check(secondBorder.TabOffset < tabs.Viewport.Width &&
                    secondBorder.TabOffset + secondBorder.EffectiveTabLength > 0, "selected tab remains visible after scroll");
                tabs.Frame = new Rect(0, 0, 12, 1);
                tabs.Layout();
                app.Driver.Clip = new Region(app.Driver.Screen);
                tabs.SetNeedsDraw();
                tabs.Draw(new DrawContext());
            }
            app.Driver.Clip = new Region(app.Driver.Screen);
            var data = new DataTable();
            data.Columns.Add("First");
            data.Columns.Add("Second");
            data.Columns.Add("Third");
            for (int i = 0; i < 12; i++) data.Rows.Add("link" + i, "value" + i, "tail" + i);
            using (var table = new StyledTableView(data) { App = app, Frame = new Rect(0, 0, 14, 6) })
            {
                table.BottomLine = null;
                table.SearchPatterns = null;
                table.SearchColumns = null;
                table.Style.AlwaysShowHeaders = true;
                table.Style.ShowHorizontalHeaderOverline = true;
                table.Style.ShowHorizontalHeaderUnderline = true;
                table.Style.ShowVerticalHeaderLines = true;
                table.BeginInit();
                table.EndInit();
                table.Draw(new DrawContext());
                var cellToScreen = typeof(StyledTableView).GetMethod("CellToScreen", BindingFlags.Instance | BindingFlags.NonPublic);
                var first = (Point?)cellToScreen.Invoke(table, new object[] { 0, 0 });
                Check(first != null && table.ScreenToCell(first.Value.X, first.Value.Y) == new Point(0, 0), "initial cell mapping");
                Check(app.Driver.Contents[first.Value.Y, first.Value.X].Grapheme == "l", "cell origin is first rendered character");
                int clicked = 0;
                bool? mouseActivation = null;
                int? activatedRow = null;
                int accepted = 0;
                table.Activated += (sender, args) => mouseActivation = table.IsMouseActivation;
                table.Activated += (sender, args) => activatedRow = table.SelectedRow;
                table.Accepted += (sender, args) => accepted++;
                table.CellClick = (row, column) => { if (row == 0 && column == 0) clicked++; };
                var mouse = typeof(StyledTableView).GetMethod("OnMouseEvent", BindingFlags.Instance | BindingFlags.NonPublic);
                table.NewMouseEvent(new Mouse { Flags = MouseFlags.LeftButtonClicked, Position = first.Value });
                Check(clicked == 1, "click on first text character activates");
                Check(mouseActivation == true, "mouse activation identified during command dispatch");
                table.InvokeCommand(Command.Activate);
                Check(mouseActivation == false && !table.IsMouseActivation, "keyboard activation is not treated as mouse input");
                table.NewKeyDownEvent(Key.Enter);
                Check(accepted == 1, "Enter accepts selected table cell");
                var secondRow = (Point?)cellToScreen.Invoke(table, new object[] { 0, 1 });
                table.NewMouseEvent(new Mouse { Flags = MouseFlags.LeftButtonClicked, Position = secondRow.Value });
                Check(activatedRow == 1, "mouse activation observes clicked selection");
                table.SetSelection(0, 0, false);
                mouse.Invoke(table, new object[] { new Mouse { Flags = MouseFlags.LeftButtonClicked, Position = new Point(first.Value.X + 5, first.Value.Y) } });
                Check(clicked == 1, "click on cell padding does not activate");
                Check((bool)mouse.Invoke(table, new object[] { new Mouse { Flags = MouseFlags.RightButtonClicked, Position = first.Value } }), "right click blocked");
                ThemePalette.Current = "Old-School";
                table.SetSelection(0, 1, false);
                app.Driver.Clip = new Region(app.Driver.Screen);
                table.SetNeedsDraw();
                table.Draw(new DrawContext());
                var unmatchedColor = app.Driver.Contents[first.Value.Y, first.Value.X].Attribute;
                var previousMatchColor = app.Driver.Contents[first.Value.Y, first.Value.X + 1].Attribute;
                table.SearchPatterns = new[] { new Regex("ink") };
                table.SearchColumns = new[] { "First" };
                app.Driver.Clip = new Region(app.Driver.Screen);
                table.SetNeedsDraw();
                table.Draw(new DrawContext());
                Check(app.Driver.Contents[first.Value.Y, first.Value.X + 1].Attribute.Value.Background.GetClosestNamedColor16() == Color.BrightYellow,
                    "matching text highlighted");
                Check(app.Driver.Contents[first.Value.Y, first.Value.X + 1].Attribute != previousMatchColor,
                    "matching text style changed: " + previousMatchColor + " => " + app.Driver.Contents[first.Value.Y, first.Value.X + 1].Attribute);
                Check(app.Driver.Contents[first.Value.Y, first.Value.X].Attribute == unmatchedColor,
                    "nonmatching text not highlighted");
                table.RowOffset = 4;
                var scrolled = (Point?)cellToScreen.Invoke(table, new object[] { 0, 4 });
                Check(scrolled != null && table.ScreenToCell(scrolled.Value.X, scrolled.Value.Y) == new Point(0, 4), "vertical scroll cell mapping");
                table.ColumnOffset = 1;
                var second = (Point?)cellToScreen.Invoke(table, new object[] { 1, 4 });
                Check(second != null && table.ScreenToCell(Math.Max(0, second.Value.X), second.Value.Y) == new Point(1, 4), "horizontal scroll cell mapping");
                Check(cellToScreen.Invoke(table, new object[] { 0, -1 }) == null, "invalid row rejected");
                table.Style.AlwaysShowHeaders = false;
                table.ColumnOffset = 0;
                table.Viewport = new Rect(table.Viewport.X, 1, table.Viewport.Width, table.Viewport.Height);
                var partialHeader = (Point?)cellToScreen.Invoke(table, new object[] { 0, 0 });
                Check(partialHeader != null && table.ScreenToCell(partialHeader.Value.X, partialHeader.Value.Y) == new Point(0, 0),
                    "partially scrolled header cell mapping");
                table.SelectedColumn = 1;
                table.SelectedRow = 8;
                Check(table.SelectedColumn == 1 && table.SelectedRow == 8, "selected row and column restored");
                data.Rows.Clear();
                table.RefreshContentSize();
                table.Update();
                table.SelectedRow = 0;
                Check(table.SelectedRow == 0, "selection remains valid after clearing rows");
                data.Rows.Add("fresh", "longer replacement value", "tail");
                table.RefreshContentSize();
                table.Update();
                table.SelectedRow = 0;
                table.EnsureSelectedCellIsVisible();
                Check(table.Value != null && table.SelectedRow == 0 && table.Table.Rows == 1, "selection restored after rows reload");
            }
            app.Driver.Clip = new Region(app.Driver.Screen);
            var wideData = new DataTable();
            wideData.Columns.Add("A");
            wideData.Rows.Add("😀");
            using (var table = new StyledTableView(wideData) { App = app, Frame = new Rect(0, 0, 8, 4), MaxCellWidth = 1 })
            {
                table.BottomLine = null;
                table.SearchPatterns = null;
                table.SearchColumns = null;
                table.Style.ExpandLastColumn = false;
                table.BeginInit();
                table.EndInit();
                table.Draw(new DrawContext());
                var cellToScreen = typeof(StyledTableView).GetMethod("CellToScreen", BindingFlags.Instance | BindingFlags.NonPublic);
                var cell = (Point?)cellToScreen.Invoke(table, new object[] { 0, 0 });
                Check(cell != null, "truncated wide cell mapped");
                int clicked = 0;
                table.CellClick = (row, column) => clicked++;
                table.NewMouseEvent(new Mouse { Flags = MouseFlags.LeftButtonClicked, Position = cell.Value });
                Check(clicked == 0, "truncated wide glyph is not clickable");
            }
        }
    }
}
'@
$output = Join-Path ([IO.Path]::GetTempPath()) ('intuner-details-' + [guid]::NewGuid().ToString('N') + '.dll')
try {
    Add-Type -TypeDefinition $source -ReferencedAssemblies $refs -OutputAssembly $output -CompilerOptions '/nowarn:1701,0618'
    $assembly = Import-TerminalGuiTestAssembly -Path $output
    $assembly.GetType('Intuner.TerminalGui.Details26Test', $true).GetMethod('Run').Invoke($null, @($app))
    Write-Output 'v2.6 window header, detail, action click, tab layout and selection, table rendering and input, table rule, backdrop, checkbox and menu checks passed.'
}
finally {
    $cts.Cancel()
    $app.Dispose()
    $cts.Dispose()
    if (Test-Path -LiteralPath $output -PathType Leaf) { Remove-Item -LiteralPath $output -Force }
}
