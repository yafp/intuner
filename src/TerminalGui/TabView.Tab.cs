namespace Intuner.TerminalGui
{
    internal partial class TabView
    {
        internal sealed class Tab
        {
            public readonly View View;
            private TabView owner;

            public Tab(string text, View view)
            {
                View = view ?? throw new ArgumentNullException(nameof(view));
                Text = text;
            }

            public string Text
            {
                get { return View.Title; }
                set
                {
                    View.Title = value;
                    if (owner != null)
                    {
                        var border = View.Border.View as BorderView;
                        if (border != null) border.TabLength = (value ?? "").GetColumns() + 2;
                        if (updateTabOffsets == null)
                            throw new InvalidOperationException("The pinned Terminal.Gui tab layout API is unavailable.");
                        updateTabOffsets.Invoke(owner, null);
                        owner.SetNeedsLayout();
                    }
                }
            }

            internal void Attach(TabView value) { owner = value; }
        }
    }
}
