namespace Intuner.TerminalGui
{
    public sealed class Screen
    {
        public string Header;
        public bool TenantHasHealthIssues;
        public string View;
        public string Theme;
        public string SelectedTab;
        public string Text;
        public string[] Headings;
        public StyledLine[] StyledLines;
        public bool TextAboveTables;
        public bool TextBelowTables;
        public string Notice;
        public string Prompt;
        public string Timing;
        public bool ShowTimings;
        public bool ShowDataStatus;
        public bool SingleKey;
        public bool EditableReload;
        public bool LiveFilter;
        public bool SeparateLiveFilter;
        public string InitialInputText;
        public int IdleTimeoutSeconds;
        public Grid[] Grids;
        public Shortcut[] Shortcuts;
    }

    // The UI thread never runs PowerShell. Graph work remains on its original runspace.
}
