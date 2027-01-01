namespace Intuner.TerminalGui
{
    internal sealed class GridBottomLine : View
    {
        private int position = -1;

        public void Place(int y)
        {
            if (position == y) return;
            position = y;
            Y = y;
            if (SuperView != null) SuperView.SetNeedsDraw();
        }

        protected override bool OnDrawingContent(DrawContext context)
        {
            Move(0, 0);
            SetAttribute(ThemePalette.Make(Color.Gray, Color.Black));
            for (var column = 0; column < Viewport.Width; column++)
                AddRune(Glyphs.HLine);
            return true;
        }
    }
}
