namespace Intuner.TerminalGui
{
    public sealed partial class Session
    {
        private void CreateProjectionInput(Screen value, bool showInput, bool borderInput, ViewPosition saved)
        {
            input = new TextField { Text = "", X = 0, Y = borderInput ? (Pos)0 : Pos.AnchorEnd(3), Width = Dim.Fill(), Height = 1, Visible = showInput }.WithScheme(InputColors());
            input.KeyDown += (sender, args) =>
            {
                if (value.SingleKey && value.LiveFilter)
                {
                    if (args == Key.Esc) { Complete("ESC"); args.Handled = true; }
                    else if (args == Key.U.WithCtrl) { input.Text = ""; args.Handled = true; }
                    else if (args == Key.Enter) { tabs.SetFocus(); args.Handled = true; }
                }
                else
                {
                    HandleKey(sender, args);
                    if (args == Key.Enter) { Complete(input.Text.ToString()); args.Handled = true; }
                }
            };
            if (value.LiveFilter && !value.SeparateLiveFilter) filterInput = input;
            if (!String.IsNullOrEmpty(value.InitialInputText)) input.Text = value.InitialInputText;
            inputContainer = input;
            if (borderInput)
            {
                var inputBorder = new FrameView { X = 0, Y = Pos.AnchorEnd(value.SeparateLiveFilter ? 6 : 5), Width = Dim.Fill(), Height = value.SeparateLiveFilter ? 4 : 3 }.WithScheme(ColorsFor(Color.BrightMagenta));
                if (value.LiveFilter) { inputBorder.Title = "Filter loaded rows (Ctrl+U clears)"; filterBorder = inputBorder; }
                inputBorder.Border.View.WithScheme(ColorsFor(Color.BrightMagenta));
                inputBorder.Add(input);
                if (value.SeparateLiveFilter)
                {
                    inputBorder.Add(new Label { Text = "Filter: ", X = 0, Y = 1, Width = 8, Height = 1 });
                    filterInput = new TextField { Text = "", X = 8, Y = 1, Width = Dim.Fill(), Height = 1 }.WithScheme(InputColors());
                    filterInput.KeyDown += (sender, args) =>
                    {
                        if (args == Key.Esc) { Complete("ESC"); args.Handled = true; }
                        else if (args == Key.U.WithCtrl) { filterInput.Text = ""; args.Handled = true; }
                        else if (args == Key.Enter) { input.SetFocus(); args.Handled = true; }
                    };
                    inputBorder.Add(filterInput);
                }
                inputContainer = inputBorder;
            }
            if (filterInput != null)
            {
                filterInput.TextChanged += (sender, args) =>
                {
                    pendingFilter = filterInput.Text.ToString();
                    filterDueTicks = Stopwatch.GetTimestamp() + Stopwatch.Frequency / 5;
                };
                filterInput.HasFocusChanged += (sender, args) =>
                {
                    if (!args.NewValue) FlushPendingFilter();
                };
                string initialFilter = value.SeparateLiveFilter || value.SingleKey ? (saved == null ? "" : saved.Filter) : value.InitialInputText;
                if (!String.IsNullOrEmpty(initialFilter)) filterInput.Text = initialFilter;
                pendingFilter = null;
                ApplyLiveFilter(initialFilter ?? "");
            }
        }

        private void CreateProjectionFooter(Screen value, bool busy, View breadcrumb, View prompt)
        {
            activity = new Label { Text = busy ? "... fetching data ..." : "", X = 0, Y = Pos.AnchorEnd(2), Width = busy ? (Dim)23 : Dim.Fill(), Height = 1 }.WithScheme(ColorsFor(busy ? Color.BrightMagenta : Color.Gray));
            activityProgress = new ProgressBar
            {
                X = 23, Y = Pos.AnchorEnd(2), Width = value.ShowDataStatus ? 3 : 12, Height = 1, Visible = busy,
                ProgressBarStyle = ProgressBarStyle.MarqueeBlocks
            }.WithScheme(ColorsFor(Color.BrightMagenta));
            cancelHint = new Label { Text = "ESC: cancel", X = value.ShowDataStatus ? 27 : 36, Y = Pos.AnchorEnd(2), Width = Dim.Fill(), Height = 1, Visible = false }.WithScheme(ColorsFor(Color.BrightMagenta));
            string footerText = value.View == "Main Menu"
                ? "F9: menu | E to exit | F1: help | Tab: focus / tabs | Arrows/PgUp/PgDn: scroll"
                : value.View == "Settings"
                    ? "F9: menu | Tab: focus / tabs | SPACE: toggle | ENTER: select | ESC: return"
                : value.View != "Settings" && value.Grids.Any(grid => !grid.ActivateMenu)
                    ? "F9: menu | Tab: focus / tabs | Arrows/PgUp/PgDn: scroll | SPACE: details | ESC: return"
                    : value.Grids.Any(grid => grid.ActivateMenu)
                        ? "F9: menu | F1: help | Tab: focus / tabs | Arrows/PgUp/PgDn: scroll | Enter: select | ESC: return"
                        : "F9: menu | Tab: focus / tabs | Arrows/PgUp/PgDn: scroll | Enter: select | ESC: return";
            var footer = CreateKeyLegend(footerText);
            footerView = footer;
            footer.Y = Pos.AnchorEnd(1);
            sizeWarning = new Label
                { Text = "Terminal too small. Resize to at least 56 columns x 12 rows.", X = 0, Y = 0, Width = Dim.Fill(), Height = Dim.Fill(), Visible = false }.WithScheme(CellColors("unavailable"));
            window.Add(menuBar, breadcrumb, notice, body, actions, prompt, inputContainer, activity, activityProgress, cancelHint, footer, sizeWarning);
        }

        private void FinishProjection(Screen value, bool busy, bool textAboveTables, Stopwatch timer)
        {
            UpdateMenuBar();
            lastWidth = -1;
            lastHeight = -1;
            Resize();
            window.Layout();
            if (value.View == "About" && tables.Count > 0) tables[0].EnsureSelectedCellIsVisible();
            tabs.TabScrollOffset = 0;
            tabs.EnsureSelectedTabIsVisible();
            body.Enabled = !busy;
            actions.Enabled = !busy;
            if (!busy)
            {
                if (input.Visible && !value.SingleKey) input.SetFocus();
                else if (value.View == "Settings" && tabs.SelectedTab != null)
                {
                    var control = tabs.SelectedTab.View.SubViews.FirstOrDefault(view => view.Visible && (view is CheckBox || view is TableView));
                    if (control != null) control.SetFocus();
                }
                else if ((textAboveTables || value.Grids.Any(grid => grid.ActivateMenu || grid.ActivateNumber)) && tables.Count > 0) tables[0].SetFocus();
                else tabs.SetFocus();
            }
            timer.Stop();
            if (!busy)
            {
                timingText = value.ShowTimings || value.ShowDataStatus ? (value.Timing ?? "") : "";
                if (value.ShowTimings)
                    timingText += (String.IsNullOrEmpty(timingText) ? "" : " | ") +
                        "Native view build: " + timer.Elapsed.TotalMilliseconds.ToString("N1") + " ms";
                activity.Text = timingText;
                activity.WithScheme(GrayColors());
            }
            window.SetNeedsDraw();
        }
    }
}
