namespace Intuner.TerminalGui
{
    public sealed partial class Session
    {
        private sealed class ViewPosition
        {
            public string Tab;
            public int TabIndex;
            public string Filter;
            public readonly Dictionary<string, int[]> Tables = new Dictionary<string, int[]>();
        }
    }
}
