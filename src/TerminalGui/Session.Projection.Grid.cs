namespace Intuner.TerminalGui
{
    public sealed partial class Session
    {
        private StyledTableView CreateProjectionTable(Screen value, Grid grid)
        {
            bool serviceHealthTable = value.View == "Intune Service Health";
            var table = new StyledTableView(grid.Data)
            {
                Id = Regex.Replace(grid.Title, @" \(\d+\)$", "") + "#" + tables.Count, Width = Dim.Fill(), Height = Dim.Fill(1), FullRowSelect = serviceHealthTable || String.IsNullOrEmpty(grid.LinkColumn),
                MultiSelect = false,
                SearchColumns = grid.SearchColumns,
                SearchPatterns = ThemePalette.Current != "Old-School" ? new Regex[0] : (grid.SearchTerms ?? new string[0])
                    .Where(term => !String.IsNullOrWhiteSpace(term) && (!grid.SearchWildcard || term.Any(character => character != '*')))
                    .Select(term => new Regex(grid.SearchWildcard ? Regex.Escape(term).Replace(@"\*", ".*?") : Regex.Escape(term),
                        RegexOptions.IgnoreCase, TimeSpan.FromSeconds(1))).ToArray()
            }.WithScheme(GrayColors());
            table.KeyDown += HandleKey;
            table.KeyDown += (sender, args) =>
            {
                if (!grid.ActivateMenu && IsSpaceKey(args))
                {
                    ShowRecordDetails(table, grid);
                    args.Handled = true;
                    return;
                }
                if (value.View == "About" && grid.LinkColumn != null &&
                    (args == Key.CursorLeft || args == Key.CursorRight))
                {
                    args.Handled = true;
                    return;
                }
                if (!grid.ActivateMenu || grid.MenuKeys == null) return;
                int first = Array.FindIndex(grid.MenuKeys, key => !String.IsNullOrWhiteSpace(key));
                int last = Array.FindLastIndex(grid.MenuKeys, key => !String.IsNullOrWhiteSpace(key));
                int target = args == Key.CursorUp && table.SelectedRow == first ? last :
                    args == Key.CursorDown && table.SelectedRow == last ? first : -1;
                if (target < 0) return;
                table.SetSelection(table.SelectedColumn, target, false);
                table.EnsureSelectedCellIsVisible();
                args.Handled = true;
            };
            return table;
        }

        private void ConfigureProjectionColumns(Screen value, Grid grid, StyledTableView table)
        {
            bool serviceHealthTable = value.View == "Intune Service Health";
            table.Style.AlwaysShowHeaders = String.IsNullOrEmpty(grid.AlertColumn);
            table.Style.InvertSelectedCellFirstCharacter = false;
            table.WithScheme(table.GetScheme() with { HotNormal = ThemePalette.Selection, HotFocus = ThemePalette.Selection });
            foreach (DataColumn column in grid.Data.Columns)
            {
                var style = table.Style.GetOrCreateColumnStyle(column.Ordinal);
                if (!grid.ActivateMenu && !grid.ActivateNumber && grid.Data.Columns.Count > 1 &&
                    column.ColumnName != grid.LinkColumn &&
                    (column.ColumnName.Equals("Id", StringComparison.OrdinalIgnoreCase) || column.ColumnName.Equals("EventId", StringComparison.OrdinalIgnoreCase)))
                    style.Visible = false;
                bool alertColumn = column.ColumnName == grid.AlertColumn;
                style.MaxWidth = alertColumn
                    ? Math.Max(6, grid.Data.Rows.Cast<DataRow>().Select(row => (Convert.ToString(row[column]) ?? "").Length + 2).DefaultIfEmpty(6).Max())
                    : column.ColumnName == "Title" || column.ColumnName == "URL" ||
                    (grid.SkipMenuLabels && column.ColumnName == "Option")
                    ? Math.Max(55, grid.Data.Rows.Cast<DataRow>().Select(row => (Convert.ToString(row[column]) ?? "").Length + 2).DefaultIfEmpty(55).Max())
                    : 55;
                style.MinWidth = Math.Max(6, column.ColumnName.Length + 2);
                style.MinAcceptableWidth = 6;
                style.RepresentationGetter = cell => " " + (Convert.ToString(cell) ?? "") + " ";
                style.ColorGetter = cell =>
                {
                    var cellValue = Convert.ToString(cell.CellValue);
                    var healthStatus = column.ColumnName == "Status" && serviceHealthTable;
                    var menuAlert = column.ColumnName == grid.AlertColumn;
                    var colors = menuAlert
                        ? ColorsFor(Color.BrightRed)
                        : column.ColumnName == grid.LinkColumn
                        ? ColorsFor(Color.BrightCyan)
                        : grid.ActivateMenu && column.ColumnName == "Key"
                            ? ColorsFor(Color.BrightMagenta)
                            : grid.SkipMenuLabels && column.ColumnName == "Option" &&
                                grid.MenuTextColors != null && cell.RowIndex < grid.MenuTextColors.Length &&
                                grid.MenuTextColors[cell.RowIndex] == "Cyan"
                                ? ColorsFor(Color.BrightCyan)
                            : grid.SkipMenuLabels && column.ColumnName == "Option" &&
                                grid.MenuTextColors != null && cell.RowIndex < grid.MenuTextColors.Length &&
                                grid.MenuTextColors[cell.RowIndex] == "Yellow"
                                ? ColorsFor(Color.BrightYellow)
                            : grid.SkipMenuLabels && column.ColumnName == "Option" &&
                                grid.MenuTextColors != null && cell.RowIndex < grid.MenuTextColors.Length &&
                                grid.MenuTextColors[cell.RowIndex] == "Red"
                                ? ColorsFor(Color.BrightRed)
                            : healthStatus ? ServiceHealthColors(cellValue) : CellColors(cellValue);
                    if (menuAlert && cell.RowIndex == table.SelectedRow)
                    {
                        var selectedBackground = ThemePalette.Current == "Gray-ish"
                            ? Color.Gray
                            : ThemePalette.UsesDarkSelection ? Color.DarkGray : Color.White;
                        var alertHighlight = ThemePalette.Make(Color.BrightRed, selectedBackground);
                        colors = colors with { HotNormal = alertHighlight, HotFocus = alertHighlight };
                    }
                    else
                    {
                        colors = colors with { HotNormal = table.GetScheme().HotNormal, HotFocus = table.GetScheme().HotFocus };
                    }
                    if (grid.ActivateMenu || serviceHealthTable)
                        colors = colors with { Focus = menuAlert && cell.RowIndex == table.SelectedRow
                            ? colors.HotFocus : ThemePalette.Selection };
                    return colors;
                };
            }
            if (grid.ActivateMenu)
            {
                var selected = ThemePalette.Selection;
                table.WithScheme(table.GetScheme() with { Focus = selected, HotNormal = selected, HotFocus = selected });
            }
        }

        private void ConfigureProjectionInteraction(Screen value, Grid grid, StyledTableView table, ViewPosition saved)
        {
            if (grid.SkipMenuLabels)
            {
                table.ValueChanged += (sender, args) =>
                {
                    if (args.NewValue == null || args.OldValue == null) return;
                    var next = args.NewValue.SelectedCell;
                    var previous = args.OldValue.SelectedCell;
                    if (grid.MenuKeys == null || next.Y < 0 || next.Y >= grid.MenuKeys.Length ||
                        !String.IsNullOrWhiteSpace(grid.MenuKeys[next.Y])) return;
                    int direction = next.Y < previous.Y ? -1 : 1;
                    int row = next.Y;
                    while (row >= 0 && row < grid.MenuKeys.Length && String.IsNullOrWhiteSpace(grid.MenuKeys[row]))
                        row += direction;
                    if (row < 0 || row >= grid.MenuKeys.Length) row = previous.Y;
                    if (row >= 0 && row < grid.MenuKeys.Length && !String.IsNullOrWhiteSpace(grid.MenuKeys[row]))
                        table.SetSelection(next.X, row, false);
                };
            }
            table.CellClick = (row, column) =>
            {
                if (row < 0 || row >= grid.Data.Rows.Count || grid.LinkColumn == null ||
                    column != grid.Data.Columns.IndexOf(grid.LinkColumn)) return;
                if (grid.LinkUrls != null && row < grid.LinkUrls.Length)
                    OpenLink(grid.LinkUrls[row]);
                else
                    notice.Text = "Link unavailable: no target was provided.";
            };
            Action activateCell = () =>
            {
                int row = table.SelectedRow;
                int column = table.SelectedColumn;
                if (row >= 0 && row < grid.Data.Rows.Count &&
                    grid.LinkColumn != null && column == grid.Data.Columns.IndexOf(grid.LinkColumn))
                {
                    if (!table.IsMouseActivation)
                    {
                        if (grid.LinkUrls != null && row < grid.LinkUrls.Length)
                            OpenLink(grid.LinkUrls[row]);
                        else
                            notice.Text = "Link unavailable: no target was provided.";
                    }
                }
                else if (grid.ActivateMenu && value.SingleKey && row >= 0 && row < grid.Data.Rows.Count &&
                    grid.MenuKeys != null && row < grid.MenuKeys.Length &&
                    !String.IsNullOrWhiteSpace(grid.MenuKeys[row]))
                    Complete(grid.MenuKeys[row]);
                else if (grid.ActivateNumber && table.SelectedRow >= 0 && table.SelectedRow < grid.Data.Rows.Count)
                    Complete(Convert.ToString(grid.Data.Rows[table.SelectedRow]["Number"]));
                else if (!grid.ActivateMenu && !grid.ActivateNumber && value.SingleKey && !table.IsMouseActivation)
                    Complete("");
            };
            table.Activated += (sender, args) => activateCell();
            table.Accepted += (sender, args) => activateCell();
            int[] position;
            if (saved != null && saved.Tables.TryGetValue(table.Id.ToString(), out position) && grid.Data.Rows.Count > 0)
            {
                table.SelectedRow = Math.Min(position.Length > 2 ? position[2] : position[0], grid.Data.Rows.Count - 1);
                table.SelectedColumn = Math.Min(position[1], grid.Data.Columns.Count - 1);
            }
            if (value.View == "About" && grid.LinkColumn != null)
            {
                int linkColumn = grid.Data.Columns.IndexOf(grid.LinkColumn);
                if (linkColumn >= 0)
                {
                    table.ValueChanged += (sender, args) =>
                    {
                        if (args.NewValue != null && args.NewValue.SelectedCell.X != linkColumn)
                        {
                            table.SetSelection(linkColumn, args.NewValue.SelectedCell.Y, false);
                            table.EnsureSelectedCellIsVisible();
                        }
                    };
                    table.SelectedColumn = linkColumn;
                }
            }
            if (grid.SkipMenuLabels && grid.MenuKeys != null &&
                (table.SelectedRow >= grid.MenuKeys.Length || String.IsNullOrWhiteSpace(grid.MenuKeys[table.SelectedRow])))
            {
                var first = Array.FindIndex(grid.MenuKeys, key => !String.IsNullOrWhiteSpace(key));
                if (first >= 0) table.SetSelection(0, first, false);
            }
        }

        private void AddProjectionGridView(Screen value, Grid grid, StyledTableView table, bool textAboveTables, bool textBelowTables)
        {
            tables.Add(table);
            View tableView;
            table.BottomLine = new GridBottomLine { Y = Pos.AnchorEnd(1), Width = Dim.Fill(), Height = 1 };
            if (textBelowTables && tables.Count == 1)
            {
                table.Height = Dim.Percent(70);
                var details = new DetailsView(value.Headings, value.StyledLines)
                {
                    Text = value.Text, ReadOnly = true, WordWrap = true, Y = Pos.Bottom(table) + 1,
                    Width = Dim.Fill(), Height = Dim.Fill()
                }.WithScheme(ColorsFor(Color.White));
                table.BottomLine.Y = Pos.Bottom(table);
                tableView = new View { Width = Dim.Fill(), Height = Dim.Fill() };
                tableView.Add(table, table.BottomLine, details);
            }
            else if (textAboveTables && tables.Count == 1)
            {
                int textHeight = value.Text.Split(new[] { "\r\n", "\n" }, StringSplitOptions.None).Length;
                var details = new DetailsView(value.Headings, value.StyledLines)
                {
                    Text = value.Text, ReadOnly = true, WordWrap = true, Width = Dim.Fill(), Height = textHeight
                }.WithScheme(ColorsFor(Color.White));
                table.Y = textHeight;
                tableView = new View { Width = Dim.Fill(), Height = Dim.Fill() };
                tableView.Add(details, table, table.BottomLine);
            }
            else
            {
                tableView = new View { Width = Dim.Fill(), Height = Dim.Fill() };
                tableView.Add(table, table.BottomLine);
            }
            Label emptyLabel = null;
            if (!grid.ActivateMenu)
            {
                emptyLabel = new Label { Text = grid.EmptyMessage ?? "No results", X = 1, Y = 2, Width = Dim.Fill(2), Height = 1, Visible = grid.Data.Rows.Count == 0 }.WithScheme(ColorsFor(Color.Gray));
                tableView.Add(emptyLabel);
            }
            bool themeSettings = value.View == "Settings" && grid.Title == "Themes";
            bool preferenceSettings = value.View == "Settings" && (grid.Title == "Preferences" || grid.Title == "Notifications");
            if (themeSettings || preferenceSettings)
            {
                table.Visible = false;
                table.CanFocus = false;
                table.BottomLine.Visible = false;
                if (emptyLabel != null) emptyLabel.Visible = false;
            }
            if (themeSettings || preferenceSettings)
            {
                int rowIndex = 0;
                foreach (DataRow row in grid.Data.Rows)
                {
                    string action = Convert.ToString(row["Number"]);
                    string label = Convert.ToString(row[themeSettings ? "Theme" : "Preference"]);
                    string setting = Convert.ToString(row[themeSettings ? "Active" : "Value"]);
                    bool unavailable = setting == "Unavailable";
                    var checkBox = new PreferenceCheckBox(label + (unavailable ? " (Unavailable)" : ""), setting == (themeSettings ? "Yes" : "On"))
                    {
                        X = 1, Y = rowIndex++, Width = Dim.Fill(), Height = 1,
                        Enabled = !unavailable
                    }.WithScheme(ColorsFor(Color.White));
                    checkBox.ValueChanged += (sender, args) => Complete(action);
                    tableView.Add(checkBox);
                }
            }
            gridEmptyLabels.Add(emptyLabel);
            var gridTab = new TabView.Tab(" " + grid.Title + " ", tableView);
            gridTabs.Add(gridTab);
            tabs.AddTab(gridTab, tables.Count == 1 || (grid.ActivateNumber && value.View != "Settings"));
        }
    }
}
