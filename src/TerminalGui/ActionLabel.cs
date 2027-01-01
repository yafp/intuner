namespace Intuner.TerminalGui
{
    internal sealed class ActionLabel : Label
    {
        private readonly Action activate;

        public ActionLabel(string text, Action activate)
        {
            Text = text;
            this.activate = activate;
        }

        protected override bool OnMouseEvent(Mouse mouseEvent)
        {
            if ((mouseEvent.Flags & MouseFlags.LeftButtonClicked) != 0)
            {
                activate();
                return true;
            }
            return base.OnMouseEvent(mouseEvent);
        }
    }
}
