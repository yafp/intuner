namespace Intuner.TerminalGui
{
    public sealed partial class Session
    {
        private static bool IsHostnamePrompt(string text)
        {
            return text != null && text.IndexOf("(* = wildcard)", StringComparison.OrdinalIgnoreCase) >= 0;
        }

        private View CreateKeyLegend(string text)
        {
            var view = new View { X = 0, Width = Dim.Fill(), Height = 1 }.WithScheme(ColorsFor(Color.White));
            text = text ?? "";
            int offset = 0;
            var pattern = IsHostnamePrompt(text) ? @"\*" : @"\b(ENTER|ESC|SPACE|F1|F9|Tab|Arrows|PgUp|PgDn|[YN]|(?-i:[A-Z0-9])(?=\s+(?:to|for)\b))\b";
            foreach (Match match in Regex.Matches(text, pattern, RegexOptions.IgnoreCase))
            {
                if (match.Index > offset)
                    view.Add(new Label { Text = text.Substring(offset, match.Index - offset), X = offset, Width = match.Index - offset, Height = 1 });
                view.Add(new Label { Text = match.Value, X = match.Index, Width = match.Length, Height = 1 }.WithScheme(ColorsFor(Color.BrightMagenta)));
                offset = match.Index + match.Length;
            }
            if (offset < text.Length)
                view.Add(new Label { Text = text.Substring(offset), X = offset, Width = text.Length - offset, Height = 1 });
            return view;
        }

        private View CreateActions(Shortcut[] shortcuts, bool showReturn)
        {
            var view = new ActionList { Width = Dim.Fill(), Height = Dim.Fill() }.WithScheme(ColorsFor(Color.White));
            view.KeyDown += HandleKey;
            int row = 0;
            var all = new List<Shortcut>();
            if (showReturn) all.Add(new Shortcut { Key = "ESC", Text = "Return" });
            all.AddRange(shortcuts);
            string previousGroup = null;
            foreach (var shortcut in all)
            {
                if (showReturn && row == 1) row++;
                else if (row > 0 && previousGroup != null && shortcut.Group != previousGroup) row++;
                var key = "[" + shortcut.Key + "]";
                Action activate = () =>
                {
                    if (screen.EditableReload && shortcut.Key == "R")
                        Complete("\u0001RELOAD");
                    else if (screen.SingleKey || shortcut.Key == "ESC")
                        Complete(shortcut.Action ?? shortcut.Key);
                };
                view.Add(new ActionLabel(key, activate) { X = 0, Y = row, Width = 5, Height = 1 }.WithScheme(ColorsFor(Color.BrightMagenta)));
                string remaining = screen.EditableReload && shortcut.Key == "R" ? "Reload (Ctrl+R)" : shortcut.Text;
                do
                {
                    int length = Math.Min(17, remaining.Length);
                    if (remaining.Length > length)
                    {
                        int space = remaining.LastIndexOf(' ', length - 1, length);
                        if (space > 0) length = space;
                    }
                    view.Add(new ActionLabel(remaining.Substring(0, length), activate) { X = 6, Y = row++, Width = 17, Height = 1 });
                    remaining = remaining.Substring(length).TrimStart();
                } while (remaining.Length > 0);
                previousGroup = shortcut.Group;
            }
            view.SetContentSize(new System.Drawing.Size(23, row));
            return view;
        }

        private static ColorScheme ColorsFor(Color color)
        {
            return new ColorScheme
            {
                Normal = ThemePalette.Make(color, Color.Black),
                Focus = ThemePalette.Make(Color.BrightCyan, Color.Black),
                HotNormal = ThemePalette.Make(Color.BrightMagenta, Color.Black),
                HotFocus = ThemePalette.Make(Color.BrightMagenta, Color.Black),
                Disabled = ThemePalette.Make(Color.Gray, Color.Black)
            };
        }

        private static ColorScheme GrayColors()
        {
            return ColorsFor(Color.Gray) with
            {
                Focus = ThemePalette.Current == "Gray-ish"
                    ? ThemePalette.Make(Color.BrightCyan, Color.Black)
                    : ThemePalette.Make(Color.Gray, Color.Black)
            };
        }

        private static ColorScheme InputColors()
        {
            return new ColorScheme
            {
                Normal = ThemePalette.Make(Color.Black, Color.White),
                Focus = ThemePalette.Make(
                    Color.Black,
                    ThemePalette.Current == "Gray-ish" ? Color.BrightYellow : Color.BrightCyan),
                HotNormal = ThemePalette.Make(Color.BrightMagenta, Color.White),
                HotFocus = ThemePalette.Make(Color.BrightMagenta, Color.White),
                Disabled = ThemePalette.Make(Color.Gray, Color.White)
            };
        }

        private static bool IsApprovedLink(string value)
        {
            Uri uri;
            return Uri.TryCreate(value, UriKind.Absolute, out uri) &&
                uri.Scheme == Uri.UriSchemeHttps && uri.Port == 443 &&
                (uri.Host == "learn.microsoft.com" || uri.Host == "admin.microsoft.com" ||
                 (uri.Host == "github.com" && uri.AbsolutePath.TrimEnd('/') == "/yafp/intuner" &&
                   String.IsNullOrEmpty(uri.Query) && String.IsNullOrEmpty(uri.Fragment) && String.IsNullOrEmpty(uri.UserInfo)));
        }

        private void OpenLink(string value)
        {
            if (!IsApprovedLink(value))
            {
                notice.Text = "Link unavailable: only approved links can be opened.";
                return;
            }
            try
            {
                Process.Start(new ProcessStartInfo { FileName = new Uri(value).AbsoluteUri, UseShellExecute = true });
            }
            catch (Exception ex)
            {
                notice.Text = "Could not open the link: " + ex.Message;
            }
        }

        private static ColorScheme CellColors(string value)
        {
            var color = Color.White;
            switch ((value ?? "").Trim().ToLowerInvariant())
            {
                case "compliant": case "success": case "installed": case "true": case "in session":
                case "serviceoperational": case "servicerestored": case "resolved": case "resolvedexternal":
                case "falsepositive": case "postincidentreviewpublished": color = Color.BrightGreen; break;
                case "noncompliant": case "failed": case "failure": case "error":
                case "installfailed": case "uninstallfailed": case "denied": case "blocked":
                case "cancelled": case "false": case "reported": case "confirmed": case "investigating":
                case "servicedegradation": case "serviceinterruption": case "restoringservice":
                case "verifyingservice": case "extendedrecovery": case "investigationsuspended":
                case "mitigated": case "mitigatedexternal": color = Color.BrightRed; break;
                case "unknown": case "unavailable": case "conflict": case "pending":
                case "not reported": case "not applicable": case "not installed":
                case "in progress": case "disabled": case "entra association only": case "missing session":
                case "unknownfuturevalue": color = Color.BrightYellow; break;
            }
            return ColorsFor(color);
        }

        private static ColorScheme ServiceHealthColors(string value)
        {
            var colors = CellColors(value);
            if (value != null && colors.Normal.Foreground == ThemePalette.Foreground(Color.White))
                return ColorsFor(Color.BrightYellow);
            return colors;
        }

        private void Resize()
        {
            if (screen == null || body == null) return;
            int width = window.Frame.Width;
            int height = window.Frame.Height;
            bool tooSmall = width < 54 || height < 10;
            if (tooSmall) CloseMenuHelp();
            RefreshMenuBarEnabled();
            sizeWarning.Visible = tooSmall;
            sizeWarning.Text = String.Format("Terminal too small: {0} x {1}. Required: 56 x 12. Resize to resume.", width + 2, height + 2);
            if (lastWidth == width && lastHeight == height) return;
            if (lastWidth != width && menuBar != null)
            {
                if (menuBar.IsOpen()) menuBar.HideActiveItem();
                showActiveMenuPage = true;
                UpdateMenuBar();
            }
            lastWidth = width;
            lastHeight = height;
            bool compactSettings = !tooSmall && !busyView && height <= 12 && screen.View == "Settings";
            bool compactSearchMenu = !tooSmall && !busyView && screen.View == "Search" && String.IsNullOrWhiteSpace(screen.Notice) &&
                screen.Grids.Any(grid => grid.ActivateMenu);
            bool compactFooter = !tooSmall && height <= 12 && (hasInputBorder || compactSettings);
            int footerHeight = compactSearchMenu ? 1 : fullFooterHeight - (compactFooter ? 2 : 0) - (compactSettings ? 1 : 0);
            promptView.Visible = !compactSettings && !compactSearchMenu;
            promptView.Y = Pos.AnchorEnd(footerHeight);
            if (hasInputBorder) inputContainer.Y = Pos.AnchorEnd((hasSeparateFilter ? 6 : 5) - (compactFooter ? 2 : 0));
            notice.Visible = !compactSearchMenu;
            activity.Visible = !compactFooter && !compactSearchMenu;
            activityProgress.Visible = loading && !compactFooter && !compactSearchMenu;
            footerView.Visible = !compactFooter;
            body.Y = compactSearchMenu ? 3 : 4;
            actions.Y = compactSearchMenu ? 3 : 4;
            body.Height = Dim.Fill(footerHeight);
            actions.Height = Dim.Fill(footerHeight);
            bool sidebar = width >= 54 && screen.View != "Main Menu";
            actions.Visible = sidebar;
            body.Width = sidebar ? Dim.Fill(25) : Dim.Fill();
            if (!loading && activity != null)
            {
                activity.Text = timingText;
            }
            window.Layout();
            window.SetNeedsDraw();
        }
    }
}
