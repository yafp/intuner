namespace Intuner.TerminalGui
{
    internal static partial class ThemePalette
    {
        public static string Current = "Dracula";
        private static readonly IDictionary<string, ThemeDefinition> Definitions = CreateDefinitions();

        private static ThemeDefinition Active
        {
            get
            {
                ThemeDefinition definition;
                return Definitions.TryGetValue(Current ?? "", out definition) ? definition : Definitions["Transylvania"];
            }
        }

        public static bool UsesDarkSelection
        {
            get { return Active.SelectionBackground == Color.DarkGray; }
        }

        public static Color Background
        {
            get { return Active.Background; }
        }

        public static Terminal.Gui.Drawing.Attribute Selection
        {
            get
            {
                return new Terminal.Gui.Drawing.Attribute(Active.SelectionForeground, Active.SelectionBackground);
            }
        }

        public static Color Foreground(Color color)
        {
            return Active.Foreground(color);
        }

        public static Terminal.Gui.Drawing.Attribute Make(Color foreground, Color background)
        {
            return new Terminal.Gui.Drawing.Attribute(Foreground(foreground), background == Color.Black ? Background : background);
        }

        private static IDictionary<string, ThemeDefinition> CreateDefinitions()
        {
            return new Dictionary<string, ThemeDefinition>(StringComparer.Ordinal)
            {
                {
                    "Dracula",
                    new ThemeDefinition(Color.Black, Color.White, Color.DarkGray, CreateDarkForegroundOverrides())
                },
                {
                    "Gray-ish",
                    new ThemeDefinition(Color.DarkGray, Color.Black, Color.Gray, new Dictionary<Color, Color>
                    {
                        { Color.Black, Color.Black },
                        { Color.White, Color.Black },
                        { Color.Gray, Color.Black },
                        { Color.BrightCyan, Color.BrightYellow },
                        { Color.BrightMagenta, Color.BrightYellow }
                    }, Color.White)
                },
                {
                    "Monokai",
                    new ThemeDefinition(Color.Black, Color.White, Color.DarkGray, CreateMonokaiForegroundOverrides())
                },
                {
                    "Old-School",
                    new ThemeDefinition(Color.Blue, Color.Black, Color.White, new Dictionary<Color, Color>
                    {
                        { Color.White, Color.Gray }
                    })
                },
                {
                    "Redmondish",
                    new ThemeDefinition(Color.White, Color.Black, Color.BrightBlue, new Dictionary<Color, Color>
                    {
                        { Color.White, Color.Black },
                        { Color.Gray, Color.DarkGray },
                        { Color.BrightCyan, Color.BrightBlue },
                        { Color.BrightMagenta, Color.Blue }
                    })
                },
                {
                    "Transylvania",
                    new ThemeDefinition(Color.Black, Color.Black, Color.White, new Dictionary<Color, Color>())
                }
            };
        }

        private static Dictionary<Color, Color> CreateDarkForegroundOverrides()
        {
            return new Dictionary<Color, Color>
            {
                { Color.White, Color.Gray },
                { Color.Gray, Color.DarkGray },
                { Color.BrightBlue, Color.Blue },
                { Color.BrightCyan, Color.Cyan },
                { Color.BrightGreen, Color.Green },
                { Color.BrightMagenta, Color.Magenta },
                { Color.BrightRed, Color.Red },
                { Color.BrightYellow, Color.Yellow }
            };
        }

        private static Dictionary<Color, Color> CreateMonokaiForegroundOverrides()
        {
            var overrides = CreateDarkForegroundOverrides();
            overrides[Color.BrightMagenta] = Color.Blue;
            overrides[Color.BrightBlue] = Color.Magenta;
            return overrides;
        }

    }
}
