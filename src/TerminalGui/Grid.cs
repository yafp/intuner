namespace Intuner.TerminalGui
{
    public sealed class Grid
    {
        public string Title;
        public string EmptyMessage;
        public DataTable Data;
        public DataTable DetailData;
        public bool ActivateNumber;
        public bool ActivateMenu;
        public bool ActivateEnter;
        public bool PreserveTabTitleOnFilter;
        public bool SkipMenuLabels;
        public string[] MenuKeys;
        public string[] MenuTextColors;
        public string[] MenuHelp;
        public string AlertColumn;
        public string LinkColumn;
        public string[] LinkUrls;
        public string[] DetailLinkUrls;
        public string[] SearchTerms;
        public string[] SearchColumns;
        public bool SearchWildcard;
    }
}
