namespace Intuner.TerminalGui
{
    public sealed partial class Session
    {
        private void HandleKey(object sender, Key args)
        {
            if (loading && cancellationEnabled && args == Key.Esc)
            {
                operationCancellation.Cancel();
                cancelHint.Text = "Cancelling...";
                args.Handled = true;
                return;
            }
            if (!waiting) { args.Handled = true; return; }
            if (confirmationPopup != null)
            {
                HandleConfirmationKey(args);
                return;
            }
            if (menuHelpPopup != null) { args.Handled = true; return; }
            lastInput = DateTime.UtcNow;
            var key = args;
            if (key == Key.F1)
            {
                if (window.Frame.Width < 54 || window.Frame.Height < 10) { args.Handled = true; return; }
                for (int i = 0; i < tables.Count && i < screen.Grids.Length; i++)
                {
                    var grid = screen.Grids[i];
                    var table = tables[i];
                    if (!table.HasFocus || !grid.ActivateMenu || grid.MenuHelp == null ||
                        table.SelectedRow < 0 || table.SelectedRow >= grid.MenuHelp.Length ||
                        String.IsNullOrWhiteSpace(grid.MenuHelp[table.SelectedRow])) continue;
                    ShowMenuHelp(table, grid.MenuHelp[table.SelectedRow]);
                    args.Handled = true;
                    return;
                }
            }
            if (key == Key.Esc)
            {
                Complete("ESC");
                args.Handled = true;
                return;
            }
            if (screen.EditableReload && key == Key.R.WithCtrl)
            {
                Complete("\u0001RELOAD"); args.Handled = true; return;
            }
            if (!screen.SingleKey) return;
            var character = KeyCharacter(key);
            foreach (var shortcut in screen.Shortcuts)
            {
                if (character != shortcut.Key) continue;
                Complete(shortcut.Action);
                args.Handled = true;
                return;
            }
            foreach (var shortcut in screen.Shortcuts)
                if (character == shortcut.Action && shortcut.Key != shortcut.Action)
                {
                    args.Handled = true;
                    return;
                }
            foreach (var grid in screen.Grids)
            {
                if (!grid.ActivateNumber) continue;
                foreach (DataRow row in grid.Data.Rows)
                    if (Convert.ToString(row["Number"]) == character)
                    {
                        Complete(character);
                        args.Handled = true;
                        return;
                    }
            }
            if (character.Length == 1 && Char.IsLetterOrDigit(character[0]) &&
                IsUnmodified(key))
            {
                Complete(character);
                args.Handled = true;
                return;
            }
            if (key == Key.Enter)
            {
                for (int i = 0; i < tables.Count && i < screen.Grids.Length; i++)
                {
                    if (!tables[i].HasFocus || !screen.Grids[i].ActivateEnter) continue;
                    var row = tables[i].SelectedRow;
                    var value = row >= 0 && row < screen.Grids[i].Data.Rows.Count
                        ? Convert.ToString(screen.Grids[i].Data.Rows[row][0])
                        : "";
                    var encoded = Convert.ToBase64String(System.Text.Encoding.UTF8.GetBytes(value ?? ""));
                    Complete(String.Format("\u0002ROW:{0}:{1}", i, encoded));
                    args.Handled = true;
                    return;
                }
                if (tables.TrueForAll(t => !t.HasFocus))
                {
                    Complete("");
                    args.Handled = true;
                }
            }
        }

        private void HandleConfirmationKey(Key key)
        {
            if (key == Key.Enter) Complete("");
            else if (key == Key.Esc) Complete("ESC");
            else
            {
                var choice = KeyCharacter(key);
                if (IsUnmodified(key) && (choice == "Y" || choice == "N")) Complete(choice);
            }
            key.Handled = true;
        }

        private static bool IsSpaceKey(Key key)
        {
            return key.NoCtrl.NoAlt.NoShift.AsGrapheme == " ";
        }

        private static string KeyCharacter(Key key)
        {
            return (key.NoCtrl.NoAlt.NoShift.AsGrapheme ?? "").ToUpperInvariant();
        }

        private static bool IsUnmodified(Key key)
        {
            return !key.IsCtrl && !key.IsAlt && !key.IsShift;
        }

        private MenuBarItem NavigationItem(string title, string route)
        {
            return new StyledMenuBar.MenuActionItem(title, () => RequestNavigation(route));
        }

        private MenuItem ReportCategory(string title, string category, string[] reports)
        {
            var children = new List<MenuItem> { new MenuItem("Open " + title, "", () => RequestNavigation("2/" + category)) };
            for (int i = 0; i < reports.Length; i++)
            {
                string route = "2/" + category + "/" + (i + 1);
                children.Add(new MenuItem(reports[i], "", () => RequestNavigation(route)));
            }
            return new MenuItem { Title = title, SubMenu = new Menu(children) };
        }

        private MenuItem HygieneSection(string title, int firstId, string[] checks)
        {
            return new MenuItem { Title = title, SubMenu = new Menu(checks.Select((name, index) =>
            {
                string route = "2/5/" + (firstId + index);
                return new MenuItem(name, "", () => RequestNavigation(route));
            })) };
        }

        private MenuBarItem[] NavigationItems()
        {
            return new[]
            {
                NavigationItem("Main Menu", "MAIN"),
                NavigationItem("Search", "1"),
                new MenuBarItem("Reports", new MenuItem[]
                {
                    new MenuItem("Open Reports", "", () => RequestNavigation("2")),
                    ReportCategory("Applications", "1", new[] { "Deployment Health", "App overview and assignment audit", "App updates - Windows only" }),
                    ReportCategory("Devices", "2", new[] { "Device Compliance", "OS Versions", "Hardware Models", "Device Sync Age", "Enrollment-Age", "Duplicated devices", "Battery Capacity", "Primary user - none", "Primary user - mismatches" }),
                    ReportCategory("Policies", "3", new[] { "Compliance policies" }),
                    ReportCategory("Scripts", "4", new[] { "Remediations", "Remediation failures", "Platform scripts" }),
                    new MenuItem { Title = "Hygiene Scanner", SubMenu = new Menu(new MenuItem[]
                    {
                        new MenuItem("Open Hygiene Scanner", "", () => RequestNavigation("2/5")),
                        HygieneSection("Unused objects", 1, new[]
                        {
                            "Applications", "Policies", "Scripts", "Assignment filters", "Empty groups targeted",
                            "Policies with no successful device status"
                        }),
                        HygieneSection("Suspicious configurations", 7, new[]
                        {
                            "App assignment overlap", "Group included and excluded overlap",
                            "All user assignments for device-settings", "All devices assignments for user-settings",
                            "Configurations using /beta capabilities", "Scripts containing possible secrets", "Missing script metadata",
                            "Assignments missing intended filters", "Policies with zero applicable devices", "Policies without descriptions"
                        })
                    }) }
                }),
                NavigationItem("Settings Catalog", "3"),
                NavigationItem("Audit Log", "4")
            };
        }

        private void UpdateMenuBar()
        {
            if (menuBar == null) return;
            var items = NavigationItems();
            int available = Math.Max(1, window.Frame.Width - 10);
            var pages = new List<List<MenuBarItem>>();
            var page = new List<MenuBarItem>();
            int used = 0;
            foreach (var item in items)
            {
                int width = item.Title.ToString().Length + 3;
                if (page.Count > 0 && used + width > available)
                {
                    pages.Add(page);
                    page = new List<MenuBarItem>();
                    used = 0;
                }
                page.Add(item);
                used += width;
            }
            if (page.Count > 0) pages.Add(page);
            if (showActiveMenuPage)
            {
                string activeTitle = ((StyledMenuBar)menuBar).ActiveTitle;
                int activePage = pages.FindIndex(itemsOnPage => itemsOnPage.Any(item => item.Title.ToString() == activeTitle));
                if (activePage >= 0) menuPage = activePage;
                showActiveMenuPage = false;
            }
            menuPage = Math.Min(menuPage, pages.Count - 1);
            var visible = new List<MenuBarItem>();
            if (menuPage > 0) visible.Add(new StyledMenuBar.MenuActionItem("<", () => ChangeMenuPage(-1)));
            visible.AddRange(pages[menuPage]);
            if (menuPage < pages.Count - 1) visible.Add(new StyledMenuBar.MenuActionItem(">", () => ChangeMenuPage(1)));
            for (int i = 0; i < visible.Count - 1; i++)
                visible[i].Title = visible[i].Title.ToString() + " ";
            foreach (var item in visible) item.MenuOpenChanged += (sender, args) => lastInput = DateTime.UtcNow;
            menuBar.Menus = visible.ToArray();
            menuBar.SetNeedsDraw();
        }

        private void ChangeMenuPage(int direction)
        {
            menuPage += direction;
            lastInput = DateTime.UtcNow;
            var currentBar = menuBar;
            app.AddTimeout(TimeSpan.Zero, () => { if (menuBar == currentBar) UpdateMenuBar(); return false; });
        }

        private void RequestNavigation(string route)
        {
            if (!waiting || window.Frame.Width < 54 || window.Frame.Height < 10 ||
                menuHelpPopup != null || recordDetailsPopup != null || confirmationPopup != null) return;
            lastInput = DateTime.UtcNow;
            Complete("\u0001NAV:" + route);
        }
    }
}
