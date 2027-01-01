namespace Intuner.TerminalGui
{
    internal static partial class ThemePalette
    {
        private sealed class ThemeDefinition
        {
            private readonly IDictionary<Color, Color> foregroundOverrides;

            public readonly Color Background;
            public readonly Color SelectionForeground;
            public readonly Color SelectionBackground;
            private readonly Color? foregroundFallback;

            public ThemeDefinition(
                Color background,
                Color selectionForeground,
                Color selectionBackground,
                IDictionary<Color, Color> foregroundOverrides,
                Color? foregroundFallback = null)
            {
                Background = background;
                SelectionForeground = selectionForeground;
                SelectionBackground = selectionBackground;
                this.foregroundOverrides = foregroundOverrides;
                this.foregroundFallback = foregroundFallback;
            }

            public Color Foreground(Color color)
            {
                Color mapped;
                return foregroundOverrides.TryGetValue(color, out mapped) ? mapped : foregroundFallback ?? color;
            }
        }
    }
}
