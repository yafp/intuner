namespace Intuner.TerminalGui
{
    internal sealed class StyledTabView : TabView
    {
        public static string NameOf(Tab tab)
        {
            var text = tab.Text;
            return text.Length >= 2 ? text.Substring(1, text.Length - 2) : text;
        }

        protected override void OnDrawComplete(DrawContext context)
        {
            base.OnDrawComplete(context);
            if (Viewport.Width == 0 || Viewport.Height == 0) return;
            var visible = Tabs.Select(tab => new { Tab = tab, Border = tab.View.Border.View as BorderView })
                .Where(item => item.Border != null && item.Border.EffectiveTabLength > 1).ToArray();
            foreach (var item in visible.OrderBy(value => value.Tab == SelectedTab))
            {
                var start = item.Border.TabOffset;
                var width = item.Border.EffectiveTabLength - 2;
                var end = start + width + 1;
                var selected = item.Tab == SelectedTab;
                var text = item.Tab.Text;
                if (width < 1 || end < 0 || start >= Viewport.Width) continue;

                SetAttribute(ThemePalette.Make(selected ? Color.BrightCyan : Color.White, Color.Black));
                for (int x = Math.Max(0, start); x <= Math.Min(end, Viewport.Width - 1); x++)
                {
                    Move(x, 0);
                    AddRune(x == start ? Glyphs.ULCorner : x == end ? Glyphs.URCorner : Glyphs.HLine);
                }
                if (Viewport.Height > 1 && start >= 0) { Move(start, 1); AddRune(Glyphs.VLine); }
                if (Viewport.Height > 1 && end < Viewport.Width) { Move(end, 1); AddRune(Glyphs.VLine); }
                if (selected && Viewport.Height > 2)
                {
                    if (start >= 0) { Move(start, 2); AddRune(start == 0 ? Glyphs.VLine : Glyphs.LRCorner); }
                    if (end < Viewport.Width) { Move(end, 2); AddRune(end == Viewport.Width - 1 ? Glyphs.VLine : Glyphs.LLCorner); }
                }

                if (Viewport.Height < 2) continue;
                SetAttribute(ThemePalette.Make(Color.BrightCyan, Color.Black));
                int textX = 0;
                foreach (var grapheme in GraphemeHelper.GetGraphemes(text))
                {
                    int cells = Math.Max(grapheme.GetColumns(), 0);
                    if (textX + cells > width) break;
                    int screenX = start + 1 + textX;
                    if (screenX >= 0 && screenX + cells <= Viewport.Width)
                    {
                        Move(screenX, 1);
                        AddStr(grapheme);
                    }
                    textX += cells;
                }
            }
            for (int i = 1; i < visible.Length; i++)
            {
                var previous = visible[i - 1];
                var current = visible[i];
                int x = current.Border.TabOffset;
                bool selected = previous.Tab == SelectedTab || current.Tab == SelectedTab;
                if (x < 0 || x >= Viewport.Width) continue;
                SetAttribute(ThemePalette.Make(selected ? Color.BrightCyan : Color.White, Color.Black));
                Move(x, 0);
                AddRune(Glyphs.TopTee);
            }
        }
    }
}
