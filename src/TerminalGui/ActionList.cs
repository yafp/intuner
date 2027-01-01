namespace Intuner.TerminalGui
{
    internal sealed class ActionList : View
    {
        public ActionList() { CanFocus = true; }

        protected override bool OnKeyDown(Key key)
        {
            if (key == Key.CursorUp) return ScrollVertical(-1) == true;
            if (key == Key.CursorDown) return ScrollVertical(1) == true;
            if (key == Key.PageUp) return ScrollVertical(-Math.Max(1, Viewport.Height)) == true;
            if (key == Key.PageDown) return ScrollVertical(Math.Max(1, Viewport.Height)) == true;
            return base.OnKeyDown(key);
        }

        protected override bool OnMouseEvent(Mouse mouseEvent)
        {
            if ((mouseEvent.Flags & MouseFlags.WheeledUp) != 0) return ScrollVertical(-3) == true;
            if ((mouseEvent.Flags & MouseFlags.WheeledDown) != 0) return ScrollVertical(3) == true;
            return base.OnMouseEvent(mouseEvent);
        }
    }
}
