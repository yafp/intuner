namespace Intuner.TerminalGui
{
    public sealed partial class Session
    {
        private void Build(Screen value, bool busy)
        {
            SavePosition();
            var timer = Stopwatch.StartNew();
            var saved = PrepareProjection(value, busy);
            var breadcrumb = CreateProjectionHeader(value, busy);
            var layout = CreateProjectionBody(value, busy);
            var diagnostics = CreateProjectionText(value, layout.TextAboveTables, layout.TextBelowTables);
            foreach (var grid in value.Grids)
            {
                var table = CreateProjectionTable(value, grid);
                ConfigureProjectionColumns(value, grid, table);
                ConfigureProjectionInteraction(value, grid, table, saved);
                AddProjectionGridView(value, grid, table, layout.TextAboveTables, layout.TextBelowTables);
            }
            FinishProjectionTabs(value, saved, diagnostics);
            actions = new FrameView { Title = "Actions", X = Pos.AnchorEnd(25), Y = layout.CompactSearchMenu ? 3 : 4, Width = 25, Height = Dim.Fill(layout.FooterHeight) };
            actions.Add(CreateActions(value.Shortcuts, value.View != "Main Menu"));
            var prompt = CreateKeyLegend(value.Prompt);
            promptView = prompt;
            prompt.Y = Pos.AnchorEnd(layout.FooterHeight);
            CreateProjectionInput(value, layout.ShowInput, layout.BorderInput, saved);
            CreateProjectionFooter(value, busy, breadcrumb, prompt);
            FinishProjection(value, busy, layout.TextAboveTables, timer);
        }

        private ViewPosition PrepareProjection(Screen value, bool busy)
        {
            foreach (var old in new List<View>(window.SubViews)) { window.Remove(old); old.Dispose(); }
            recordDetailsPopup = null;
            recordDetailsBackdrop = null;
            recordDetailsTable = null;
            recordDetailsGrid = null;
            recordDetailsText = null;
            recordDetailsCopyHint = null;
            menuHelpPopup = null;
            menuHelpBackdrop = null;
            menuHelpTable = null;
            screen = value;
            filterInput = null;
            filterBorder = null;
            pendingFilter = null;
            liveFilterRows = value.LiveFilter && value.Grids != null && value.Grids.Length > 0
                ? value.Grids.Select(grid => grid.Data.Rows.Cast<DataRow>().Select(row => row.ItemArray.ToArray()).ToArray()).ToArray()
                : null;
            liveFilterLinks = liveFilterRows == null ? null : value.Grids.Select(grid => grid.LinkUrls == null ? null : grid.LinkUrls.ToArray()).ToArray();
            liveFilterDetailLinks = liveFilterRows == null ? null : value.Grids.Select(grid => grid.DetailLinkUrls == null ? null : grid.DetailLinkUrls.ToArray()).ToArray();
            liveFilterIndexes = liveFilterRows == null ? null : liveFilterRows.Select(rows => Enumerable.Range(0, rows.Length).ToArray()).ToArray();
            ThemePalette.Current = value.Theme ?? "Dracula";
            window.WithScheme(GrayColors());
            ViewPosition saved;
            positions.TryGetValue(value.View, out saved);
            loading = busy;
            busyView = busy;
            tables.Clear();
            gridTabs.Clear();
            gridEmptyLabels.Clear();
            window.Title = " | INTUNER | " + value.Header + " | ";
            ((StyledWindow)window).TenantHasHealthIssues = value.TenantHasHealthIssues;

            return saved;
        }

        private View CreateProjectionHeader(Screen value, bool busy)
        {
            string activeTitle = value.View.Split(new[] { " -> " }, StringSplitOptions.None)[0];
            if (activeTitle == "Devices" || activeTitle == "Users") activeTitle = "Search";
            menuBar = new StyledMenuBar { X = 0, Y = 0, Width = Dim.Fill(), Height = 1, Enabled = !busy, ActiveTitle = activeTitle }.WithScheme(ColorsFor(Color.BrightCyan));
            menuBar.HotKeyBindings.Remove(menuBar.Key);
            menuBar.KeyBindings.Remove(menuBar.Key);
            menuBar.Key = Key.F9;
            menuBar.HotKeyBindings.Add(menuBar.Key, Command.HotKey);
            menuBar.KeyBindings.Add(menuBar.Key, Command.Quit);
            showActiveMenuPage = true;
            var breadcrumb = new View { X = 0, Y = 2, Width = Dim.Fill(), Height = 1 };
            var crumbWhite = ColorsFor(Color.White) with { Normal = ThemePalette.Make(Color.White, Color.Black) };
            breadcrumb.Add(new Label { Text = "VIEW: ", X = 0, Y = 0, Width = 6, Height = 1 }.WithScheme(crumbWhite));
            int crumbOffset = 6;
            var crumbs = value.View.Split(new[] { " -> " }, StringSplitOptions.None);
            for (int i = 0; i < crumbs.Length; i++)
            {
                if (i > 0)
                {
                    breadcrumb.Add(new Label { Text = " > ", X = crumbOffset, Width = 3, Height = 1 }.WithScheme(crumbWhite));
                    crumbOffset += 3;
                }
                breadcrumb.Add(new Label { Text = crumbs[i], X = crumbOffset, Width = crumbs[i].Length, Height = 1 }.WithScheme(ColorsFor(Color.BrightCyan)));
                crumbOffset += crumbs[i].Length;
            }
            return breadcrumb;
        }

        private (bool ShowInput, bool BorderInput, bool CompactSearchMenu, int FooterHeight, bool TextAboveTables, bool TextBelowTables) CreateProjectionBody(Screen value, bool busy)
        {
            notice = new Label { Text = value.Notice, X = 0, Y = 3, Width = Dim.Fill(), Height = 1 }.WithScheme(ColorsFor(Color.White));
            if (value.Notice != null && value.Notice.Contains("warning/error")) notice.WithScheme(CellColors("unavailable"));
            bool showInput = (!value.SingleKey || value.LiveFilter) && !busy;
            bool borderInput = showInput;
            bool compactSearchMenu = value.View == "Search" && String.IsNullOrWhiteSpace(value.Notice) &&
                value.Grids.Any(grid => grid.ActivateMenu);
            notice.Visible = !compactSearchMenu;
            int footerHeight = borderInput ? (value.SeparateLiveFilter ? 7 : 6) : compactSearchMenu ? 1 : 4;
            fullFooterHeight = compactSearchMenu ? 4 : footerHeight;
            hasInputBorder = borderInput;
            hasSeparateFilter = value.SeparateLiveFilter;
            body = new View { X = 0, Y = compactSearchMenu ? 3 : 4, Width = Dim.Fill(), Height = Dim.Fill(footerHeight), CanFocus = true }.WithScheme(ColorsFor(Color.White));
            tabs = new StyledTabView { X = 0, Y = 0, Width = Dim.Fill(), Height = Dim.Fill() }.WithScheme(ColorsFor(Color.White));
            var tabBaseColors = ColorsFor(Color.White);
            var tabHighlight = ThemePalette.Make(Color.BrightCyan, Color.Black);
            var tabColors = tabBaseColors with { Focus = tabBaseColors.Normal, HotNormal = tabHighlight, HotFocus = tabHighlight };
            tabs.WithScheme(tabColors);
            bool textAboveTables = value.TextAboveTables && value.Grids.Length > 0 && !String.IsNullOrWhiteSpace(value.Text);
            bool textBelowTables = value.TextBelowTables && value.Grids.Length > 0 && !String.IsNullOrWhiteSpace(value.Text);
            return (showInput, borderInput, compactSearchMenu, footerHeight, textAboveTables, textBelowTables);
        }

        private View CreateProjectionText(Screen value, bool textAboveTables, bool textBelowTables)
        {
            View diagnostics = null;
            if (!String.IsNullOrWhiteSpace(value.Text) && !textAboveTables && !textBelowTables)
            {
                var text = new DetailsView(value.Headings, value.StyledLines) { Text = value.Text, ReadOnly = true, WordWrap = true, Width = Dim.Fill(), Height = Dim.Fill() };
                text.WithScheme(ColorsFor(Color.White));
                text.WithScheme(text.GetScheme() with { Focus = text.GetScheme().Normal });
                text.KeyDown += HandleKey;
                text.KeyDown += (sender, args) =>
                {
                    if (value.SingleKey && args == Key.Enter) { Complete(""); args.Handled = true; }
                };
                if (value.Grids.Any(grid => grid.Title == "Profile" || grid.Title == "Default View" || grid.Title.StartsWith("Default View ("))) diagnostics = text;
                else
                {
                    var parts = value.View.Split(new[] { " -> " }, StringSplitOptions.None);
                    var title = value.View == "Intune Service Health" ? "Overall Status" :
                        parts.Length >= 3 && parts[0] == "Reports" && parts[1].EndsWith(" Reports")
                            ? parts[2] + " (0)" : "Results";
                    tabs.AddTab(new TabView.Tab(" " + title + " ", text), true);
                }
            }
            return diagnostics;
        }

        private void FinishProjectionTabs(Screen value, ViewPosition saved, View diagnostics)
        {
            if (diagnostics != null) tabs.AddTab(new TabView.Tab(" Diagnostics ", diagnostics), false);
            if (saved != null && saved.Tab != null)
            {
                var savedTabs = tabs.Tabs.ToList();
                if (saved.TabIndex >= 0 && saved.TabIndex < savedTabs.Count && StyledTabView.NameOf(savedTabs[saved.TabIndex]) == saved.Tab)
                    tabs.SelectedTab = savedTabs[saved.TabIndex];
                else
                    foreach (var tab in savedTabs)
                        if (Regex.Replace(StyledTabView.NameOf(tab), @" \(\d+(?: of \d+)?\)$", "") ==
                            Regex.Replace(saved.Tab, @" \(\d+(?: of \d+)?\)$", "")) { tabs.SelectedTab = tab; break; }
            }
            if (!String.IsNullOrWhiteSpace(value.SelectedTab))
                foreach (var tab in tabs.Tabs)
                    if (Regex.Replace(StyledTabView.NameOf(tab), @" \(\d+(?: of \d+)?\)$", "") == value.SelectedTab) { tabs.SelectedTab = tab; break; }
            body.Add(tabs);
        }
    }
}
