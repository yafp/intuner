namespace Intuner.TerminalGui
{
    internal sealed class DetailsView : TextView
    {
        private readonly HashSet<string> headings;
        private readonly Dictionary<string, List<Color>> colors = new Dictionary<string, List<Color>>();
        private readonly Dictionary<string, List<Color>> backgrounds = new Dictionary<string, List<Color>>();
        private List<Cell> lastLine;
        private int lastIndex = -1;
        private bool isHeading;
        private List<Color> lineColors;
        private List<Color> lineBackgrounds;
        private List<int> lineOffsets;

        public DetailsView(string[] headings, StyledLine[] styledLines)
        {
            this.headings = new HashSet<string>((headings ?? new string[0]).Select(heading => heading.Normalize()));
            foreach (var styled in styledLines ?? new StyledLine[0])
            {
                var values = new List<Color>();
                var backgroundValues = new List<Color>();
                for (int i = 0; i < styled.Segments.Length; i++)
                {
                    var color = TextColor(styled.Colors[i]);
                    var background = styled.Backgrounds != null && i < styled.Backgrounds.Length
                        ? StyledWindow.BackgroundColor(styled.Backgrounds[i])
                        : Color.Black;
                    for (int character = 0; character < styled.Segments[i].Length; character++)
                    {
                        values.Add(color);
                        backgroundValues.Add(background);
                    }
                }
                var normalizedColors = new List<Color>();
                var normalizedBackgrounds = new List<Color>();
                var elements = System.Globalization.StringInfo.GetTextElementEnumerator(styled.Text);
                while (elements.MoveNext())
                {
                    int sourceOffset = elements.ElementIndex;
                    int normalizedLength = elements.GetTextElement().Normalize().Length;
                    Color foreground = sourceOffset < values.Count ? values[sourceOffset] : Color.White;
                    Color background = sourceOffset < backgroundValues.Count ? backgroundValues[sourceOffset] : Color.Black;
                    for (int i = 0; i < normalizedLength; i++)
                    {
                        normalizedColors.Add(foreground);
                        normalizedBackgrounds.Add(background);
                    }
                }
                string text = styled.Text.Normalize();
                if (!colors.ContainsKey(text))
                {
                    colors.Add(text, normalizedColors);
                    backgrounds.Add(text, normalizedBackgrounds);
                }
            }
        }

        protected override void OnDrawReadOnlyColor(List<Cell> line, int index, int row)
        {
            if (!Object.ReferenceEquals(line, lastLine) || index <= lastIndex)
            {
                var text = new StringBuilder();
                lineOffsets = new List<int>(line.Count);
                foreach (var cell in line)
                {
                    lineOffsets.Add(text.Length);
                    text.Append(cell.Grapheme);
                }
                isHeading = headings.Contains(text.ToString().Trim());
                colors.TryGetValue(text.ToString(), out lineColors);
                backgrounds.TryGetValue(text.ToString(), out lineBackgrounds);
                lastLine = line;
            }
            lastIndex = index;
            int offset = lineOffsets[index];
            var color = lineColors != null && offset < lineColors.Count ? lineColors[offset] : isHeading ? Color.BrightCyan : Color.White;
            var background = lineBackgrounds != null && offset < lineBackgrounds.Count ? lineBackgrounds[offset] : Color.Black;
            SetAttribute(ThemePalette.Make(color, background));
        }

        private static Color TextColor(string color)
        {
            switch (color)
            {
                case "Cyan": return Color.BrightCyan;
                case "Magenta": return Color.BrightMagenta;
                case "Green": return Color.BrightGreen;
                case "Yellow": return Color.BrightYellow;
                case "Red": return Color.BrightRed;
                case "DarkGray": return Color.Gray;
                default: return Color.White;
            }
        }
    }
}
