namespace Intuner.TerminalGui
{
    internal sealed partial class StyledMenuBar
    {
        internal sealed class MenuActionItem : MenuBarItem
        {
            private readonly Action action;

            public MenuActionItem(string title, Action action) : base(title)
            {
                this.action = action ?? throw new ArgumentNullException(nameof(action));
            }

            protected override bool OnMouseEvent(Mouse mouseEvent)
            {
                if ((mouseEvent.Flags & MouseFlags.LeftButtonClicked) != 0)
                {
                    action();
                    mouseEvent.Handled = true;
                    return true;
                }
                return base.OnMouseEvent(mouseEvent);
            }

            protected override bool OnKeyDown(Key key)
            {
                if (key == Key.Enter || key == Key.Space)
                {
                    action();
                    key.Handled = true;
                    return true;
                }
                return base.OnKeyDown(key);
            }
        }
    }
}
