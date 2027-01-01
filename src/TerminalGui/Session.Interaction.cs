namespace Intuner.TerminalGui
{
    public sealed partial class Session
    {
        public string Read(Screen value)
        {
            answered = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            Dispatch(() => { Build(value, false); lastInput = DateTime.UtcNow; waiting = true; });
            Task.WaitAny(answered.Task, stopped.Task);
            CheckFailure();
            return answer;
        }

        public string ReadConfirmation(Screen value, string title, string message)
        {
            answered = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            View previousFocus = null;
            Dispatch(() =>
            {
                if (screen == null) Build(value, false);
                previousFocus = window.MostFocused;
                waiting = true;
                lastInput = DateTime.UtcNow;
                confirmationBackdrop = new DimmedBackdrop { Width = Dim.Fill(), Height = Dim.Fill() };
                confirmationPopup = new FrameView
                {
                    Title = title,
                    X = Pos.Center(), Y = Pos.Center(), Width = Dim.Percent(90), Height = 7,
                    CanFocus = true
                }.WithScheme(ColorsFor(Color.White));
                confirmationPopup.Add(new Label { Text = message ?? "", X = 1, Y = 0, Width = Dim.Fill(2), Height = 1 });
                string text = value.Prompt ?? "";
                int choices = text.LastIndexOf(" (", StringComparison.Ordinal);
                var legend = CreateKeyLegend(choices < 0 ? text : text.Substring(0, choices));
                legend.X = 1;
                legend.Y = 2;
                confirmationPopup.Add(legend);
                if (choices >= 0)
                {
                    var choiceLegend = CreateKeyLegend(text.Substring(choices + 1));
                    choiceLegend.X = 1;
                    choiceLegend.Y = 3;
                    confirmationPopup.Add(choiceLegend);
                }
                window.Add(confirmationBackdrop, confirmationPopup);
                RefreshMenuBarEnabled();
                confirmationPopup.SetFocus();
                window.SetNeedsDraw();
            });
            Task.WaitAny(answered.Task, stopped.Task);
            CheckFailure();
            Dispatch(() =>
            {
                window.Remove(confirmationPopup);
                confirmationPopup.Dispose();
                confirmationPopup = null;
                window.Remove(confirmationBackdrop);
                confirmationBackdrop.Dispose();
                confirmationBackdrop = null;
                RefreshMenuBarEnabled();
                if (previousFocus != null) previousFocus.SetFocus();
                window.SetNeedsDraw();
            });
            return answer;
        }

        public void Busy(Screen value)
        {
            Dispatch(() =>
            {
                if (operationCancellation != null) operationCancellation.Dispose();
                operationCancellation = new CancellationTokenSource();
                cancellationEnabled = false;
                progressPages = 0;
                progressRecords = 0;
                waiting = false;
                Build(value, true);
            });
        }

        public CancellationToken EnableCancellation()
        {
            CancellationToken token = CancellationToken.None;
            Dispatch(() =>
            {
                if (!loading || operationCancellation == null) return;
                cancellationEnabled = true;
                cancelHint.Visible = true;
                UpdateProgressHint();
                token = operationCancellation.Token;
            });
            return token;
        }

        public bool CancellationRequested
        {
            get { return operationCancellation != null && operationCancellation.IsCancellationRequested; }
        }

        public void UpdateProgress(int pages, int records)
        {
            Dispatch(() =>
            {
                if (!loading || !screen.ShowDataStatus) return;
                progressPages = pages;
                progressRecords = records;
                UpdateProgressHint();
            });
        }

        public void UpdateRetryWait(int seconds)
        {
            if (seconds == 0 && Volatile.Read(ref abandoned) != 0) return;
            Dispatch(() =>
            {
                if (!loading || !cancellationEnabled || activity == null) return;
                activity.Text = seconds > 0 ? "Retry in " + seconds + " seconds" : "... fetching data ...";
                UpdateProgressHint();
            });
        }

        private void UpdateProgressHint()
        {
            if (cancelHint == null || !cancellationEnabled) return;
            cancelHint.Text = screen.ShowDataStatus && progressPages > 0
                ? progressPages + " pages " + progressRecords + " records | ESC: cancel"
                : "ESC: cancel";
        }

        public void EndBusy()
        {
            if (Volatile.Read(ref abandoned) != 0) return;
            Dispatch(() => { loading = false; cancellationEnabled = false; cancelHint.Visible = false; activityProgress.Visible = false; activity.Text = "Finished loading"; });
        }

        private void Complete(string value)
        {
            if (!waiting || window.Frame.Width < 54 || window.Frame.Height < 10) return;
            FlushPendingFilter();
            waiting = false;
            answer = value;
            answered.TrySetResult(true);
        }

        private void ApplyLiveFilter(string filter)
        {
            if (liveFilterRows == null) return;
            for (int i = 0; i < tables.Count && i < screen.Grids.Length; i++)
            {
                var table = tables[i];
                var grid = screen.Grids[i];
                var data = grid.Data;
                var links = new List<string>();
                var detailLinks = new List<string>();
                var matchingIndexes = new List<int>();
                int selectedRow = table.SelectedRow;
                int selectedIndex = selectedRow >= 0 && selectedRow < liveFilterIndexes[i].Length ? liveFilterIndexes[i][selectedRow] : -1;
                data.BeginLoadData();
                try
                {
                    data.Rows.Clear();
                    for (int row = 0; row < liveFilterRows[i].Length; row++)
                    {
                        var values = liveFilterRows[i][row];
                        if (!String.IsNullOrEmpty(filter) && !values.Any(value =>
                            (Convert.ToString(value) ?? "").IndexOf(filter, StringComparison.OrdinalIgnoreCase) >= 0)) continue;
                        data.Rows.Add((object[])values.Clone());
                        matchingIndexes.Add(row);
                        if (liveFilterLinks[i] != null) links.Add(row < liveFilterLinks[i].Length ? liveFilterLinks[i][row] : null);
                        if (liveFilterDetailLinks[i] != null) detailLinks.Add(row < liveFilterDetailLinks[i].Length ? liveFilterDetailLinks[i][row] : null);
                    }
                }
                finally { data.EndLoadData(); }
                table.RefreshContentSize();
                table.Update();
                if (liveFilterLinks[i] != null) grid.LinkUrls = links.ToArray();
                if (liveFilterDetailLinks[i] != null) grid.DetailLinkUrls = detailLinks.ToArray();
                int retainedRow = matchingIndexes.IndexOf(selectedIndex);
                liveFilterIndexes[i] = matchingIndexes.ToArray();
                table.SelectedRow = data.Rows.Count == 0 ? 0 : retainedRow >= 0 ? retainedRow : Math.Min(Math.Max(0, selectedRow), data.Rows.Count - 1);
                if (data.Rows.Count > 0) table.EnsureSelectedCellIsVisible();
                table.SetNeedsDraw();
                if (!grid.PreserveTabTitleOnFilter && i < gridTabs.Count && Regex.IsMatch(grid.Title, @"\(\d+\)$"))
                {
                    string count = String.IsNullOrEmpty(filter) ? data.Rows.Count.ToString() : data.Rows.Count + " of " + liveFilterRows[i].Length;
                    gridTabs[i].Text = " " + Regex.Replace(grid.Title, @"\(\d+\)$", "(" + count + ")") + " ";
                }
                if (i < gridEmptyLabels.Count && gridEmptyLabels[i] != null)
                {
                    gridEmptyLabels[i].Text = String.IsNullOrEmpty(filter) ? (grid.EmptyMessage ?? "No results") : "No matching rows";
                    gridEmptyLabels[i].Visible = data.Rows.Count == 0;
                }
            }
            if (filterBorder != null) filterBorder.Title = "Filter loaded rows (Ctrl+U clears)";
            tabs.SetNeedsDraw();
        }

        private void FlushPendingFilter()
        {
            if (pendingFilter == null) return;
            string filter = pendingFilter;
            pendingFilter = null;
            ApplyLiveFilter(filter);
        }
    }
}
