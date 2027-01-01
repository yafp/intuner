namespace Intuner.TerminalGui
{
    internal sealed class DimmedBackdrop : View
    {
        protected override bool OnClearingViewport()
        {
            return true;
        }

        protected override bool OnDrawingContent(DrawContext context)
        {
            var contents = (Cell[,])App.Driver.Contents.Clone();
            var origin = ScreenToViewport(new System.Drawing.Point(0, 0));
            int originX = -origin.X, originY = -origin.Y;
            var dimForeground = ThemePalette.Background == Color.DarkGray ? Color.Black : Color.DarkGray;
            var dim = new Terminal.Gui.Drawing.Attribute(dimForeground, ThemePalette.Background);
            for (int y = 0; y < Viewport.Height; y++)
                for (int x = 0; x < Viewport.Width; x++)
                {
                    int screenX = originX + x, screenY = originY + y;
                    if (screenX < 0 || screenY < 0 ||
                        screenY >= contents.GetLength(0) || screenX >= contents.GetLength(1)) continue;
                    var character = contents[screenY, screenX].Grapheme;
                    if (String.IsNullOrEmpty(character)) continue;
                    Move(x, y);
                    SetAttribute(dim);
                    AddStr(character);
                    x += Math.Max(0, character.GetColumns() - 1);
                }
            return true;
        }

        protected override bool OnMouseEvent(Mouse mouseEvent)
        {
            return true;
        }
    }
}
