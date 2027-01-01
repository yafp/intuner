namespace Intuner.TerminalGui
{
    internal sealed class StyledWindow : Window
    {
        public bool TenantHasHealthIssues;

        protected override void OnDrawComplete(DrawContext context)
        {
            base.OnDrawComplete(context);
            var driver = App == null ? null : App.Driver;
            if (driver == null) return;
            var frame = FrameToScreen();
            int width = frame.Width - 4;
            if (width <= 4) return;
            var title = Title;
            if (title == null || title.Length == 0) return;
            var graphemes = GraphemeHelper.GetGraphemes(title).ToArray();
            if (title.GetColumns() >= width)
            {
                int remaining = width - 2;
                graphemes = graphemes.TakeWhile(grapheme =>
                {
                    remaining -= Math.Max(grapheme.GetColumns(), 0);
                    return remaining >= 0;
                }).ToArray();
            }
            var titleText = String.Concat(graphemes);
            int titleWidth = titleText.GetColumns();
            if (frame.Y < 0 || frame.Y >= driver.Screen.Height) return;
            driver.SetAttribute(ThemePalette.Make(Color.Gray, Color.Black));
            for (int column = 1; column < frame.Width - 1; column++)
            {
                int x = frame.X + column;
                if (x < 0 || x >= driver.Screen.Width || !driver.Clip.Contains(x, frame.Y)) continue;
                driver.Move(x, frame.Y);
                driver.AddRune(Glyphs.HLine);
            }
            int titleX = frame.X + frame.Width - 2 - titleWidth;
            int appName = titleText.IndexOf("INTUNER", StringComparison.Ordinal);
            int version = titleText.IndexOf("Version: ", StringComparison.Ordinal);
            int tenant = titleText.IndexOf("Tenant: ", StringComparison.Ordinal);
            int tenantEnd = titleText.EndsWith(" | ", StringComparison.Ordinal) ? titleText.Length - 3 : titleText.Length;
            int index = 0;
            foreach (var grapheme in graphemes)
            {
                var color = Color.White;
                if (appName >= 0 && index >= appName && index < appName + 6) color = Color.BrightCyan;
                else if (appName >= 0 && index == appName + 6) color = Color.BrightMagenta;
                else if (version >= 0 && index >= version + 9 && (tenant < 0 || index < tenant - 3))
                    color = Color.BrightCyan;
                bool tenantValue = tenant >= 0 && index >= tenant + 8 && index < tenantEnd;
                if (tenantValue) color = Color.BrightCyan;
                driver.SetAttribute(tenantValue && TenantHasHealthIssues
                    ? new Terminal.Gui.Drawing.Attribute(Color.BrightRed, ThemePalette.Background)
                    : ThemePalette.Make(color, Color.Black));
                int graphemeWidth = Math.Max(grapheme.GetColumns(), 0);
                bool visible = titleX >= 0 && titleX + graphemeWidth <= driver.Screen.Width;
                for (int i = 0; visible && i < graphemeWidth; i++)
                    visible = driver.Clip.Contains(titleX + i, frame.Y);
                if (visible)
                {
                    driver.Move(titleX, frame.Y);
                    driver.AddStr(grapheme);
                }
                titleX += graphemeWidth;
                index += grapheme.Length;
            }
        }

        internal static Color BackgroundColor(string color)
        {
            switch (color)
            {
                case "Green": return Color.BrightGreen;
                case "Red": return Color.BrightRed;
                case "Yellow": return Color.BrightYellow;
                case "Blue": return Color.BrightBlue;
                case "Cyan": return Color.BrightCyan;
                case "Magenta": return Color.BrightMagenta;
                case "Gray": return Color.Gray;
                default: return Color.Black;
            }
        }
    }
}
