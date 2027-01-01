namespace Intuner.TerminalGui
{
    internal partial class TabView : Terminal.Gui.Views.Tabs
    {
        private static readonly MethodInfo ensureTabVisible = typeof(Terminal.Gui.Views.Tabs).GetMethod(
            "EnsureTabVisible", BindingFlags.Instance | BindingFlags.NonPublic);
        private static readonly MethodInfo updateTabOffsets = typeof(Terminal.Gui.Views.Tabs).GetMethod(
            "UpdateTabOffsets", BindingFlags.Instance | BindingFlags.NonPublic);
        private readonly List<Tab> tabItems = new List<Tab>();

        public IEnumerable<Tab> Tabs { get { return tabItems; } }

        public Tab SelectedTab
        {
            get { return tabItems.FirstOrDefault(tab => tab.View == Value); }
            set
            {
                if (value != null && !tabItems.Contains(value))
                    throw new ArgumentException("The tab does not belong to this view.", nameof(value));
                Value = value == null ? null : value.View;
            }
        }

        public int TabScrollOffset { get { return ScrollOffset; } set { ScrollOffset = value; } }

        public void AddTab(Tab tab, bool select)
        {
            if (tab == null) throw new ArgumentNullException(nameof(tab));
            if (tabItems.Contains(tab)) throw new ArgumentException("The tab is already present.", nameof(tab));
            tab.Attach(this);
            tabItems.Add(tab);
            Add(tab.View);
            tab.Text = tab.Text;
            if (select) SelectedTab = tab;
        }

        public void EnsureSelectedTabIsVisible()
        {
            if (Value == null) return;
            if (ensureTabVisible == null)
                throw new InvalidOperationException("The pinned Terminal.Gui tab visibility API is unavailable.");
            ensureTabVisible.Invoke(this, new object[] { Value });
        }
    }
}
