namespace Intuner.TerminalGui
{
    public sealed partial class Session
    {
        private void ShowMenuHelp(TableView table, string help)
        {
            var text = new TextView
            {
                X = 1, Y = 1, Width = Dim.Fill(2), Height = Dim.Fill(2),
                ReadOnly = true, WordWrap = true, Text = help
            }.WithScheme(ColorsFor(Color.White));
            text.KeyDown += (sender, args) =>
            {
                if (args != Key.Esc && args != Key.F1) return;
                CloseMenuHelp();
                args.Handled = true;
            };
            menuHelpPopup = new FrameView
            {
                Title = "Help | F1/ESC close",
                X = Pos.Center(), Y = Pos.Center(), Width = Dim.Percent(90), Height = Dim.Percent(90),
            }.WithScheme(ColorsFor(Color.White));
            menuHelpPopup.Add(text);
            menuHelpTable = table;
            menuHelpBackdrop = new DimmedBackdrop { Width = Dim.Fill(), Height = Dim.Fill() };
            window.Add(menuHelpBackdrop, menuHelpPopup);
            RefreshMenuBarEnabled();
            text.SetFocus();
            window.SetNeedsDraw();
        }

        private void CloseMenuHelp()
        {
            if (menuHelpPopup == null) return;
            window.Remove(menuHelpPopup);
            menuHelpPopup.Dispose();
            menuHelpPopup = null;
            window.Remove(menuHelpBackdrop);
            menuHelpBackdrop.Dispose();
            menuHelpBackdrop = null;
            menuHelpTable.SetFocus();
            menuHelpTable = null;
            RefreshMenuBarEnabled();
            lastInput = DateTime.UtcNow;
            window.SetNeedsDraw();
        }

        private static string GetRecordDocumentationUrl(Grid grid, int rowIndex)
        {
            return grid.DetailLinkUrls != null && rowIndex >= 0 && rowIndex < grid.DetailLinkUrls.Length
                ? grid.DetailLinkUrls[rowIndex] : null;
        }

        private static string FormatRecordDetails(Grid grid, int rowIndex)
        {
            var detailData = grid.DetailData ?? grid.Data;
            var row = detailData.Rows[rowIndex];
            var details = new StringBuilder();
            foreach (DataColumn column in detailData.Columns)
            {
                if (details.Length > 0) details.AppendLine().AppendLine();
                details.Append(column.ColumnName).AppendLine(":");
                details.Append(Convert.ToString(row[column]) ?? "");
            }

            var documentationUrl = GetRecordDocumentationUrl(grid, rowIndex);
            if (!String.IsNullOrWhiteSpace(documentationUrl))
                details.AppendLine().AppendLine().Append("Microsoft documentation:").AppendLine().Append(documentationUrl);
            return details.ToString();
        }

        private void ShowRecordDetails(StyledTableView table, Grid grid)
        {
            int rowIndex = table.SelectedRow;
            if (rowIndex < 0 || rowIndex >= grid.Data.Rows.Count) return;

            string documentationUrl = GetRecordDocumentationUrl(grid, rowIndex);
            recordDetailsText = new TextView
            {
                X = 1, Y = 1, Width = Dim.Fill(2), Height = Dim.Fill(String.IsNullOrWhiteSpace(documentationUrl) ? 2 : 4),
                ReadOnly = true, WordWrap = true,
                Text = FormatRecordDetails(grid, rowIndex)
            }.WithScheme(ColorsFor(Color.White));
            recordDetailsText.WithScheme(recordDetailsText.GetScheme() with { Disabled = recordDetailsText.GetScheme().Normal });
            recordDetailsText.KeyDown += HandleRecordDetailsKey;
            var detailsText = recordDetailsText;
            var copyHint = new Label
            {
                Text = "Drag to select | Right-click: copy",
                X = 1, Y = Pos.AnchorEnd(1), Width = Dim.Fill(2), Height = 1
            }.WithScheme(ColorsFor(Color.Gray));
            recordDetailsCopyHint = copyHint;
            var copyItem = new MenuItem { Title = "_Copy", Action = () =>
            {
                copyHint.Text = app.Clipboard.TrySetClipboardData(detailsText.SelectedText.ToString())
                    ? "Copied selection." : "Copy failed: clipboard unavailable.";
            } };
            recordDetailsPopup = new FrameView
            {
                Title = RecordDetailsTitle(rowIndex, grid.Data.Rows.Count),
                X = Pos.Center(), Y = Pos.Center(), Width = Dim.Percent(90), Height = Dim.Percent(90),
            }.WithScheme(ColorsFor(Color.White));
            if (!String.IsNullOrWhiteSpace(documentationUrl))
            {
                var openDocumentation = new Button
                {
                    Text = "Open Microsoft documentation in browser",
                    X = 1, Y = Pos.AnchorEnd(2), Width = Dim.Fill(2), Height = 1
                }.WithScheme(ColorsFor(Color.BrightCyan));
                openDocumentation.KeyDown += HandleRecordDetailsKey;
                openDocumentation.Accepted += (sender, args) => OpenLink(documentationUrl);
                recordDetailsPopup.Add(recordDetailsText, openDocumentation);
            }
            else recordDetailsPopup.Add(recordDetailsText);
            recordDetailsPopup.Add(copyHint);
            recordDetailsTable = table;
            recordDetailsGrid = grid;
            recordDetailsBackdrop = new DimmedBackdrop { Width = Dim.Fill(), Height = Dim.Fill() };
            window.Add(recordDetailsBackdrop, recordDetailsPopup);
            var contextMenu = detailsText.ContextMenu;
            if (contextMenu == null) throw new InvalidOperationException("The details context menu was not initialized.");
            contextMenu.Root = new Menu(new[]
            {
                copyItem,
                new MenuItem { Title = "Select _all", Action = () => detailsText.SelectAll() }
            });
            contextMenu.VisibleChanged += (sender, args) =>
            {
                if (contextMenu.Visible) copyItem.Enabled = detailsText.SelectedLength > 0;
            };
            RefreshMenuBarEnabled();
            recordDetailsPopup.SetFocus();
            window.SetNeedsDraw();
        }

        private static string RecordDetailsTitle(int rowIndex, int rowCount)
        {
            return String.Format("Details {0}/{1} | SPACE/ESC close | PgUp/PgDn", rowIndex + 1, rowCount);
        }

        private void HandleRecordDetailsKey(object sender, Key args)
        {
            var key = args;
            if (key == Key.Esc || IsSpaceKey(key))
            {
                CloseRecordDetails();
                args.Handled = true;
                return;
            }
            if (key != Key.PageUp && key != Key.PageDown) return;

            int direction = key == Key.PageDown ? 1 : -1;
            int nextRow = Math.Max(0, Math.Min(recordDetailsTable.SelectedRow + direction, recordDetailsGrid.Data.Rows.Count - 1));
            if (nextRow != recordDetailsTable.SelectedRow)
            {
                recordDetailsTable.SetSelection(recordDetailsTable.SelectedColumn, nextRow, false);
                recordDetailsTable.EnsureSelectedCellIsVisible();
                recordDetailsText.Text = FormatRecordDetails(recordDetailsGrid, nextRow);
                recordDetailsCopyHint.Text = "Drag to select | Right-click: copy";
                recordDetailsPopup.Title = RecordDetailsTitle(nextRow, recordDetailsGrid.Data.Rows.Count);
                window.SetNeedsDraw();
            }
            args.Handled = true;
        }

        private void CloseRecordDetails()
        {
            if (recordDetailsPopup == null) return;
            window.Remove(recordDetailsPopup);
            recordDetailsPopup.Dispose();
            recordDetailsPopup = null;
            window.Remove(recordDetailsBackdrop);
            recordDetailsBackdrop.Dispose();
            recordDetailsBackdrop = null;
            recordDetailsText = null;
            recordDetailsCopyHint = null;
            recordDetailsGrid = null;
            if (recordDetailsTable != null) recordDetailsTable.SetFocus();
            recordDetailsTable = null;
            RefreshMenuBarEnabled();
            window.SetNeedsDraw();
        }

        private void RefreshMenuBarEnabled()
        {
            if (menuBar != null)
                menuBar.Enabled = !busyView && window.Frame.Width >= 54 && window.Frame.Height >= 10 &&
                    menuHelpPopup == null && recordDetailsPopup == null && confirmationPopup == null;
        }

        private void SavePosition()
        {
            if (screen == null || busyView || tabs == null) return;
            FlushPendingFilter();
            var position = new ViewPosition();
            position.Tab = tabs.SelectedTab == null ? null : StyledTabView.NameOf(tabs.SelectedTab);
            position.TabIndex = tabs.Tabs.ToList().IndexOf(tabs.SelectedTab);
            position.Filter = filterInput == null ? null : filterInput.Text.ToString();
            for (int i = 0; i < tables.Count; i++)
            {
                var table = tables[i];
                int sourceRow = liveFilterIndexes != null && i < liveFilterIndexes.Length &&
                    table.SelectedRow >= 0 && table.SelectedRow < liveFilterIndexes[i].Length
                    ? liveFilterIndexes[i][table.SelectedRow] : table.SelectedRow;
                position.Tables[table.Id.ToString()] = new[] { table.SelectedRow, table.SelectedColumn, sourceRow };
            }
            positions[screen.View] = position;
            if (liveFilterRows != null) ApplyLiveFilter("");
        }
    }
}
