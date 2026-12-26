using System;
using System.Collections;
using System.Collections.Generic;
using System.Data;
using System.Diagnostics;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using Terminal.Gui.App;
using Terminal.Gui.Drawing;
using Terminal.Gui.Drivers;
using Terminal.Gui.Input;
using Terminal.Gui.Text;
using Terminal.Gui.ViewBase;
using Terminal.Gui.Views;
using Color = Terminal.Gui.Drawing.ColorName16;
using ColorScheme = Terminal.Gui.Drawing.Scheme;
using Point = System.Drawing.Point;
using Rect = System.Drawing.Rectangle;

namespace Intuner.TerminalGui
{
    internal static class ThemePalette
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

    public sealed class Shortcut
    {
        public string Key;
        public string Action;
        public string Text;
        public string Group;
    }

    public sealed class StyledLine
    {
        public string Text;
        public string[] Segments;
        public string[] Colors;
        public string[] Backgrounds;
    }

    internal static class ViewStyling
    {
        public static T WithScheme<T>(this T view, ColorScheme scheme) where T : View
        {
            if (!view.SetScheme(scheme) && !Equals(view.GetScheme(), scheme))
                throw new InvalidOperationException("The view rejected its color scheme.");
            return view;
        }
    }

    internal sealed class StyledMenuBar : MenuBar
    {
        public string ActiveTitle;
        private MenuBarItem[] items;

        public new MenuBarItem[] Menus
        {
            get { return items; }
            set { items = value; base.Menus = value; }
        }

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

        protected override void OnDrawComplete(DrawContext context)
        {
            base.OnDrawComplete(context);
            if (Menus == null) return;
            int x = 0;
            for (int i = 0; i < Menus.Length; i++)
            {
                string title = Menus[i].Title.ToString();
                string label = title.TrimEnd();
                if ((label == ActiveTitle || label == "Main Menu") && x + 1 + label.Length <= Viewport.Width)
                {
                    Move(x + 1, 0);
                    SetAttribute(label == ActiveTitle ? ThemePalette.Selection :
                        new Terminal.Gui.Drawing.Attribute(Color.Black, ThemePalette.Foreground(Color.BrightMagenta)));
                    AddStr(label);
                }
                x += title.Length + 2;
                if (i == Menus.Length - 1) break;
                if (x - 1 >= Viewport.Width) break;
                Move(x - 1, 0);
                SetAttribute(ThemePalette.Make(Color.Gray, Color.Black));
                AddRune('|');
            }
        }
    }

    internal sealed class PreferenceCheckBox : CheckBox
    {
        public PreferenceCheckBox(string text, bool isChecked)
        {
            Text = "  " + text;
            Value = isChecked ? CheckState.Checked : CheckState.UnChecked;
        }

        protected override void OnDrawComplete(DrawContext context)
        {
            base.OnDrawComplete(context);
            Move(0, 0);
            SetAttribute(GetAttributeForRole(HasFocus ? VisualRole.Focus : VisualRole.Normal));
            AddStr(Value == CheckState.Checked ? "[x] " : "[ ] ");
        }
    }

    internal sealed class StyledWindow : Window
    {
        public bool TenantHasHealthIssues;

        protected override void OnDrawComplete(DrawContext context)
        {
            base.OnDrawComplete(context);
            var driver = App == null ? null : App.Driver;
            if (driver == null) return;
            var frame = FrameToScreen();
            int width = frame.Width - 4;
            if (width <= 4) return;
            var title = Title;
            if (title == null || title.Length == 0) return;
            var graphemes = GraphemeHelper.GetGraphemes(title).ToArray();
            if (title.GetColumns() >= width)
            {
                int remaining = width - 2;
                graphemes = graphemes.TakeWhile(grapheme =>
                {
                    remaining -= Math.Max(grapheme.GetColumns(), 0);
                    return remaining >= 0;
                }).ToArray();
            }
            var titleText = String.Concat(graphemes);
            int titleWidth = titleText.GetColumns();
            if (frame.Y < 0 || frame.Y >= driver.Screen.Height) return;
            driver.SetAttribute(ThemePalette.Make(Color.Gray, Color.Black));
            for (int column = 1; column < frame.Width - 1; column++)
            {
                int x = frame.X + column;
                if (x < 0 || x >= driver.Screen.Width || !driver.Clip.Contains(x, frame.Y)) continue;
                driver.Move(x, frame.Y);
                driver.AddRune(Glyphs.HLine);
            }
            int titleX = frame.X + frame.Width - 2 - titleWidth;
            int appName = titleText.IndexOf("INTUNER", StringComparison.Ordinal);
            int version = titleText.IndexOf("Version: ", StringComparison.Ordinal);
            int tenant = titleText.IndexOf("Tenant: ", StringComparison.Ordinal);
            int tenantEnd = titleText.EndsWith(" | ", StringComparison.Ordinal) ? titleText.Length - 3 : titleText.Length;
            int index = 0;
            foreach (var grapheme in graphemes)
            {
                var color = Color.White;
                if (appName >= 0 && index >= appName && index < appName + 6) color = Color.BrightCyan;
                else if (appName >= 0 && index == appName + 6) color = Color.BrightMagenta;
                else if (version >= 0 && index >= version + 9 && (tenant < 0 || index < tenant - 3))
                    color = Color.BrightCyan;
                bool tenantValue = tenant >= 0 && index >= tenant + 8 && index < tenantEnd;
                if (tenantValue) color = Color.BrightCyan;
                driver.SetAttribute(tenantValue && TenantHasHealthIssues
                    ? new Terminal.Gui.Drawing.Attribute(Color.BrightRed, ThemePalette.Background)
                    : ThemePalette.Make(color, Color.Black));
                int graphemeWidth = Math.Max(grapheme.GetColumns(), 0);
                bool visible = titleX >= 0 && titleX + graphemeWidth <= driver.Screen.Width;
                for (int i = 0; visible && i < graphemeWidth; i++)
                    visible = driver.Clip.Contains(titleX + i, frame.Y);
                if (visible)
                {
                    driver.Move(titleX, frame.Y);
                    driver.AddStr(grapheme);
                }
                titleX += graphemeWidth;
                index += grapheme.Length;
            }
        }

        internal static Color BackgroundColor(string color)
        {
            switch (color)
            {
                case "Green": return Color.BrightGreen;
                case "Red": return Color.BrightRed;
                case "Yellow": return Color.BrightYellow;
                case "Blue": return Color.BrightBlue;
                case "Cyan": return Color.BrightCyan;
                case "Magenta": return Color.BrightMagenta;
                case "Gray": return Color.Gray;
                default: return Color.Black;
            }
        }
    }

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

    internal sealed class ActionList : View
    {
        public ActionList() { CanFocus = true; }

        protected override bool OnKeyDown(Key key)
        {
            if (key == Key.CursorUp) return ScrollVertical(-1) == true;
            if (key == Key.CursorDown) return ScrollVertical(1) == true;
            if (key == Key.PageUp) return ScrollVertical(-Math.Max(1, Viewport.Height)) == true;
            if (key == Key.PageDown) return ScrollVertical(Math.Max(1, Viewport.Height)) == true;
            return base.OnKeyDown(key);
        }

        protected override bool OnMouseEvent(Mouse mouseEvent)
        {
            if ((mouseEvent.Flags & MouseFlags.WheeledUp) != 0) return ScrollVertical(-3) == true;
            if ((mouseEvent.Flags & MouseFlags.WheeledDown) != 0) return ScrollVertical(3) == true;
            return base.OnMouseEvent(mouseEvent);
        }
    }

    internal class TabView : Terminal.Gui.Views.Tabs
    {
        private static readonly MethodInfo ensureTabVisible = typeof(Terminal.Gui.Views.Tabs).GetMethod(
            "EnsureTabVisible", BindingFlags.Instance | BindingFlags.NonPublic);
        private static readonly MethodInfo updateTabOffsets = typeof(Terminal.Gui.Views.Tabs).GetMethod(
            "UpdateTabOffsets", BindingFlags.Instance | BindingFlags.NonPublic);
        private readonly List<Tab> tabItems = new List<Tab>();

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

    internal sealed class StyledTabView : TabView
    {
        public static string NameOf(Tab tab)
        {
            var text = tab.Text;
            return text.Length >= 2 ? text.Substring(1, text.Length - 2) : text;
        }

        protected override void OnDrawComplete(DrawContext context)
        {
            base.OnDrawComplete(context);
            if (Viewport.Width == 0 || Viewport.Height == 0) return;
            var visible = Tabs.Select(tab => new { Tab = tab, Border = tab.View.Border.View as BorderView })
                .Where(item => item.Border != null && item.Border.EffectiveTabLength > 1).ToArray();
            foreach (var item in visible.OrderBy(value => value.Tab == SelectedTab))
            {
                var start = item.Border.TabOffset;
                var width = item.Border.EffectiveTabLength - 2;
                var end = start + width + 1;
                var selected = item.Tab == SelectedTab;
                var text = item.Tab.Text;
                if (width < 1 || end < 0 || start >= Viewport.Width) continue;

                SetAttribute(ThemePalette.Make(selected ? Color.BrightCyan : Color.White, Color.Black));
                for (int x = Math.Max(0, start); x <= Math.Min(end, Viewport.Width - 1); x++)
                {
                    Move(x, 0);
                    AddRune(x == start ? Glyphs.ULCorner : x == end ? Glyphs.URCorner : Glyphs.HLine);
                }
                if (Viewport.Height > 1 && start >= 0) { Move(start, 1); AddRune(Glyphs.VLine); }
                if (Viewport.Height > 1 && end < Viewport.Width) { Move(end, 1); AddRune(Glyphs.VLine); }
                if (selected && Viewport.Height > 2)
                {
                    if (start >= 0) { Move(start, 2); AddRune(start == 0 ? Glyphs.VLine : Glyphs.LRCorner); }
                    if (end < Viewport.Width) { Move(end, 2); AddRune(end == Viewport.Width - 1 ? Glyphs.VLine : Glyphs.LLCorner); }
                }

                if (Viewport.Height < 2) continue;
                SetAttribute(ThemePalette.Make(Color.BrightCyan, Color.Black));
                int textX = 0;
                foreach (var grapheme in GraphemeHelper.GetGraphemes(text))
                {
                    int cells = Math.Max(grapheme.GetColumns(), 0);
                    if (textX + cells > width) break;
                    int screenX = start + 1 + textX;
                    if (screenX >= 0 && screenX + cells <= Viewport.Width)
                    {
                        Move(screenX, 1);
                        AddStr(grapheme);
                    }
                    textX += cells;
                }
            }
            for (int i = 1; i < visible.Length; i++)
            {
                var previous = visible[i - 1];
                var current = visible[i];
                int x = current.Border.TabOffset;
                bool selected = previous.Tab == SelectedTab || current.Tab == SelectedTab;
                if (x < 0 || x >= Viewport.Width) continue;
                SetAttribute(ThemePalette.Make(selected ? Color.BrightCyan : Color.White, Color.Black));
                Move(x, 0);
                AddRune(Glyphs.TopTee);
            }
        }
    }

    internal sealed class StyledTableView : TableView
    {
        private static readonly MethodInfo columnLayout = typeof(TableView).GetMethod(
            "NonHiddenCellInfos", BindingFlags.Instance | BindingFlags.NonPublic);

        public StyledTableView(DataTable data) : base(new DataTableSource(data))
        {
            AddCommand(Command.Activate, context => RunActivation(context, DefaultActivateHandler));
            AddCommand(Command.Accept, context => RunActivation(context, DefaultAcceptHandler));
        }

        private DataTable SourceData
        {
            get { return ((DataTableSource)Table).DataTable; }
        }

        public Action<int, int> CellClick;
        public bool IsMouseActivation { get; private set; }
        public GridBottomLine BottomLine;
        public Regex[] SearchPatterns;
        public string[] SearchColumns;

        public int SelectedRow
        {
            get { return Table == null || Table.Rows == 0 || Value == null ? 0 : Value.SelectedCell.Y; }
            set
            {
                if (Table == null || Table.Rows == 0 || Table.Columns == 0) Value = null;
                else SetSelection(SelectedColumn, value, false);
            }
        }

        public int SelectedColumn
        {
            get { return Table == null || Table.Rows == 0 || Value == null ? 0 : Value.SelectedCell.X; }
            set
            {
                if (Table == null || Table.Rows == 0 || Table.Columns == 0) Value = null;
                else SetSelection(value, SelectedRow, false);
            }
        }

        public void EnsureSelectedCellIsVisible() { EnsureCursorIsVisible(); }

        private bool? RunActivation(ICommandContext context, Func<ICommandContext, bool?> action)
        {
            IsMouseActivation = context != null && context.Binding is MouseBinding;
            try { return action(context); }
            finally { IsMouseActivation = false; }
        }

        protected override bool OnMouseEvent(Mouse mouseEvent)
        {
            var rightMouse = MouseFlags.RightButtonPressed | MouseFlags.RightButtonReleased |
                MouseFlags.RightButtonClicked | MouseFlags.RightButtonDoubleClicked | MouseFlags.RightButtonTripleClicked;
            if ((mouseEvent.Flags & rightMouse) != 0)
            {
                mouseEvent.Handled = true;
                return true;
            }

            var leftClick = MouseFlags.LeftButtonClicked | MouseFlags.LeftButtonDoubleClicked | MouseFlags.LeftButtonTripleClicked;
            if ((mouseEvent.Flags & leftClick) == 0) return base.OnMouseEvent(mouseEvent);

            IsMouseActivation = true;
            try
            {
                var point = mouseEvent.Position;
                var hit = point != null && point.Value.X >= 0 && point.Value.X < Viewport.Width &&
                    point.Value.Y >= 0 && point.Value.Y < Viewport.Height
                    ? ScreenToCell(point.Value.X, point.Value.Y) : null;
                var handled = base.OnMouseEvent(mouseEvent);
                if (hit != null && CellClick != null)
                {
                    var origin = CellToScreen(hit.Value.X, hit.Value.Y);
                    var text = Convert.ToString(SourceData.Rows[hit.Value.Y][hit.Value.X]) ?? "";
                    int textWidth = VisibleTextWidth(text, ColumnWidthAt(hit.Value.X) - 1);
                    if (origin != null && point.Value.X >= origin.Value.X &&
                        point.Value.X < origin.Value.X + textWidth)
                        CellClick(hit.Value.Y, hit.Value.X);
                }
                return handled;
            }
            finally { IsMouseActivation = false; }
        }

        protected override void OnDrawComplete(DrawContext context)
        {
            base.OnDrawComplete(context);
            var bounds = Viewport;
            if (BottomLine != null)
            {
                int bottom = bounds.Height;
                if (Table != null && SourceData.Rows.Count == 0)
                    bottom = Math.Min(bottom, (Style.ShowHorizontalHeaderOverline ? 1 : 0) + 1 +
                        (Style.ShowHorizontalHeaderUnderline ? 1 : 0));
                else if (Table != null && SourceData.Columns.Count > 0)
                {
                    var last = CellToScreen(Value == null ? 0 : Value.SelectedCell.X, SourceData.Rows.Count - 1);
                    if (last != null && last.Value.Y >= 0 && last.Value.Y < bounds.Height)
                        bottom = Math.Min(bottom, last.Value.Y + 1);
                }
                BottomLine.Place(Frame.Y + bottom);
            }
            if (columnLayout == null)
                throw new InvalidOperationException("The pinned Terminal.Gui table layout API is unavailable.");
            if (Table == null || SourceData.Columns.Count == 0) return;

            var headerRow = (Style.ShowHorizontalHeaderOverline ? 1 : 0) -
                (Style.AlwaysShowHeaders ? 0 : Viewport.Y);
            if (!Style.ShowHeaders || headerRow < 0 || headerRow >= bounds.Height) return;
            var columns = Columns();
            var separators = new List<int>();
            foreach (var item in columns)
            {
                var type = item.GetType();
                var column = SourceData.Columns[(int)ReadMember(type, item, "Column")];
                var x = (int)ReadMember(type, item, "X") - Viewport.X;
                var width = (int)ReadMember(type, item, "Width");
                if (column == null || width < 1 || x + width <= 0 || x >= bounds.Width) continue;

                if (Style.ShowVerticalHeaderLines && x - 1 >= 0) separators.Add(x - 1);
                var name = " " + column.ColumnName + " ";
                SetAttribute(ThemePalette.Make(Color.BrightCyan, Color.Black));
                for (int headerX = Math.Max(0, x); headerX < Math.Min(bounds.Width, x + width); headerX++)
                {
                    Move(headerX, headerRow);
                    AddRune(' ');
                }
                int nameX = 0;
                foreach (var rune in name.EnumerateRunes())
                {
                    int runeWidth = Math.Max(rune.GetColumns(), 0);
                    if (nameX + runeWidth > width) break;
                    if (x + nameX >= 0 && x + nameX + runeWidth <= bounds.Width)
                    {
                        Move(x + nameX, headerRow);
                        AddRune(rune);
                    }
                    nameX += runeWidth;
                }
                if (ThemePalette.Current == "Old-School" && SearchPatterns != null && SearchPatterns.Length > 0 &&
                    (SearchColumns == null || SearchColumns.Contains(column.ColumnName)))
                {
                    for (int row = RowOffset; row < Math.Min(SourceData.Rows.Count, RowOffset + bounds.Height); row++)
                    {
                        var cell = CellToScreen(column.Ordinal, row);
                        if (cell == null || cell.Value.Y < 0 || cell.Value.Y >= bounds.Height) continue;
                        var text = Convert.ToString(SourceData.Rows[row][column]) ?? "";
                        var matches = SearchPatterns.SelectMany(pattern => pattern.Matches(text).Cast<Match>())
                            .Where(match => match.Length > 0).ToArray();
                        if (matches.Length == 0) continue;
                        int available = width - 1;
                        int offset = 0, cellX = 0;
                        foreach (var grapheme in GraphemeHelper.GetGraphemes(text))
                        {
                            int graphemeWidth = Math.Max(grapheme.GetColumns(), 0);
                            if (cellX + graphemeWidth > available) break;
                            int length = grapheme.Length;
                            if (cell.Value.X + cellX >= 0 && cell.Value.X + cellX + graphemeWidth <= bounds.Width &&
                                matches.Any(match => offset < match.Index + match.Length && offset + length > match.Index))
                            {
                                Move(cell.Value.X + cellX, cell.Value.Y);
                                SetAttribute(new Terminal.Gui.Drawing.Attribute(Color.Black, Color.BrightYellow));
                                AddStr(grapheme);
                            }
                            cellX += graphemeWidth;
                            offset += length;
                        }
                    }
                }
            }
            if (Style.ShowVerticalHeaderLines)
            {
                if (Style.ShowVerticalCellLineForLastColumn && GetContentSize().Width - Viewport.X - 1 < bounds.Width &&
                    GetContentSize().Width - Viewport.X - 1 >= 0)
                    separators.Add(GetContentSize().Width - Viewport.X - 1);
                foreach (var column in separators)
                {
                    Move(column, headerRow);
                    SetAttribute(ThemePalette.Make(Color.Gray, Color.Black));
                    AddRune(Glyphs.VLine);
                }
            }
        }

        private IEnumerable<object> Columns()
        {
            if (columnLayout == null)
                throw new InvalidOperationException("The pinned Terminal.Gui table layout API is unavailable.");
            var columns = columnLayout.Invoke(this, null) as IEnumerable;
            if (columns == null)
                throw new InvalidOperationException("Terminal.Gui did not return the table column layout.");
            return columns.Cast<object>();
        }

        private Point? CellToScreen(int column, int row)
        {
            if (Table == null || row < 0 || row >= Table.Rows) return null;
            foreach (var item in Columns())
            {
                var type = item.GetType();
                if ((int)ReadMember(type, item, "Column") != column) continue;
                int x = (int)ReadMember(type, item, "X") - Viewport.X;
                int width = (int)ReadMember(type, item, "Width");
                if (x + width <= 0 || x >= Viewport.Width) return null;
                return new Point(x, CurrentHeaderHeightVisible() + row - RowOffset);
            }
            return null;
        }

        private int ColumnWidthAt(int column)
        {
            foreach (var item in Columns())
            {
                var type = item.GetType();
                if ((int)ReadMember(type, item, "Column") == column)
                    return (int)ReadMember(type, item, "Width");
            }
            return 0;
        }

        private static int VisibleTextWidth(string text, int available)
        {
            int width = 0;
            foreach (var grapheme in GraphemeHelper.GetGraphemes(text))
            {
                int next = Math.Max(grapheme.GetColumns(), 0);
                if (width + next > available) break;
                width += next;
            }
            return width;
        }

        private static object ReadMember(Type type, object instance, string name)
        {
            const BindingFlags flags = BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic;
            var field = type.GetField(name, flags);
            if (field != null) return field.GetValue(instance);
            var property = type.GetProperty(name, flags);
            return property == null ? null : property.GetValue(instance, null);
        }
    }

    internal sealed class GridBottomLine : View
    {
        private int position = -1;

        public void Place(int y)
        {
            if (position == y) return;
            position = y;
            Y = y;
            if (SuperView != null) SuperView.SetNeedsDraw();
        }

        protected override bool OnDrawingContent(DrawContext context)
        {
            Move(0, 0);
            SetAttribute(ThemePalette.Make(Color.Gray, Color.Black));
            for (var column = 0; column < Viewport.Width; column++)
                AddRune(Glyphs.HLine);
            return true;
        }
    }

    internal sealed class DimmedBackdrop : View
    {
        protected override bool OnClearingViewport()
        {
            return true;
        }

        protected override bool OnDrawingContent(DrawContext context)
        {
            var contents = (Cell[,])App.Driver.Contents.Clone();
            var origin = ScreenToViewport(new System.Drawing.Point(0, 0));
            int originX = -origin.X, originY = -origin.Y;
            var dimForeground = ThemePalette.Background == Color.DarkGray ? Color.Black : Color.DarkGray;
            var dim = new Terminal.Gui.Drawing.Attribute(dimForeground, ThemePalette.Background);
            for (int y = 0; y < Viewport.Height; y++)
                for (int x = 0; x < Viewport.Width; x++)
                {
                    int screenX = originX + x, screenY = originY + y;
                    if (screenX < 0 || screenY < 0 ||
                        screenY >= contents.GetLength(0) || screenX >= contents.GetLength(1)) continue;
                    var character = contents[screenY, screenX].Grapheme;
                    if (String.IsNullOrEmpty(character)) continue;
                    Move(x, y);
                    SetAttribute(dim);
                    AddStr(character);
                    x += Math.Max(0, character.GetColumns() - 1);
                }
            return true;
        }

        protected override bool OnMouseEvent(Mouse mouseEvent)
        {
            return true;
        }
    }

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
    public sealed class Session : IDisposable
    {
        private readonly ManualResetEvent ready = new ManualResetEvent(false);
        private readonly ManualResetEvent stopped = new ManualResetEvent(false);
        private readonly AutoResetEvent answered = new AutoResetEvent(false);
        private readonly Thread thread;
        private readonly Func<IApplication> applicationFactory;
        private IApplication app;
        private Exception failure;
        private Window window;
        private TabView tabs;
        private TextField input;
        private TextField filterInput;
        private FrameView filterBorder;
        private Label activity;
        private ProgressBar activityProgress;
        private Label cancelHint;
        private CancellationTokenSource operationCancellation;
        private bool cancellationEnabled;
        private View actions;
        private View body;
        private View promptView;
        private View footerView;
        private View inputContainer;
        private int fullFooterHeight;
        private bool hasInputBorder;
        private bool hasSeparateFilter;
        private Label sizeWarning;
        private Label notice;
        private FrameView recordDetailsPopup;
        private View recordDetailsBackdrop;
        private StyledTableView recordDetailsTable;
        private Grid recordDetailsGrid;
        private TextView recordDetailsText;
        private Label recordDetailsCopyHint;
        private FrameView menuHelpPopup;
        private View menuHelpBackdrop;
        private TableView menuHelpTable;
        private StyledMenuBar menuBar;
        private FrameView confirmationPopup;
        private View confirmationBackdrop;
        private int menuPage;
        private bool showActiveMenuPage;
        private Screen screen;
        private bool waiting;
        private bool loading;
        private bool busyView;
        private DateTime lastInput;
        private string answer;
        private string timingText;
        private int lastWidth = -1;
        private int lastHeight = -1;
        private object[][][] liveFilterRows;
        private string[][] liveFilterLinks;
        private string[][] liveFilterDetailLinks;
        private int[][] liveFilterIndexes;
        private string pendingFilter;
        private long filterDueTicks;
        private int progressPages;
        private int progressRecords;
        private readonly List<TabView.Tab> gridTabs = new List<TabView.Tab>();
        private readonly List<Label> gridEmptyLabels = new List<Label>();
        private sealed class ViewPosition
        {
            public string Tab;
            public int TabIndex;
            public string Filter;
            public readonly Dictionary<string, int[]> Tables = new Dictionary<string, int[]>();
        }
        private readonly Dictionary<string, ViewPosition> positions = new Dictionary<string, ViewPosition>();
        private readonly List<StyledTableView> tables = new List<StyledTableView>();

        public Session() : this(() => Application.Create()) { }

        internal Session(Func<IApplication> applicationFactory)
        {
            this.applicationFactory = applicationFactory ?? throw new ArgumentNullException(nameof(applicationFactory));
            thread = new Thread(Run) { IsBackground = true, Name = "INTUNER Terminal.Gui" };
            thread.SetApartmentState(ApartmentState.STA);
            thread.Start();
            ready.WaitOne();
            try { CheckFailure(); }
            catch
            {
                thread.Join();
                ready.Dispose();
                stopped.Dispose();
                answered.Dispose();
                throw;
            }
        }

        private void Run()
        {
            try
            {
                app = applicationFactory();
                if (app == null) throw new InvalidOperationException("The Terminal.Gui application factory returned null.");
                app.Init();
                window = new StyledWindow { App = app };
                window.SetScheme(GrayColors());
                window.KeyDown += HandleKey;
                app.AddTimeout(TimeSpan.FromMilliseconds(150), () =>
                {
                    if (loading && activityProgress != null && activityProgress.Frame.Width >= 3)
                        activityProgress.Pulse();
                    if (pendingFilter != null && Stopwatch.GetTimestamp() >= filterDueTicks) FlushPendingFilter();
                    Resize();
                    if (waiting && menuHelpPopup == null && confirmationPopup == null &&
                        (menuBar == null || !menuBar.IsOpen()) && screen.IdleTimeoutSeconds > 0)
                    {
                        if (window.Frame.Width < 54 || window.Frame.Height < 10) lastInput = DateTime.UtcNow;
                        else if ((DateTime.UtcNow - lastInput).TotalSeconds >= screen.IdleTimeoutSeconds) Complete("IDLE");
                    }
                    return true;
                });
                app.Invoke(() => ready.Set());
                app.Run(window);
            }
            catch (Exception ex) { failure = ex; }
            finally
            {
                try { if (window != null) window.Dispose(); }
                catch (Exception ex) { if (failure == null) failure = ex; }
                try { if (app != null) app.Dispose(); }
                catch (Exception ex) { if (failure == null) failure = ex; }
                ready.Set();
                stopped.Set();
            }
        }

        private void CheckFailure()
        {
            if (failure != null) throw new InvalidOperationException("Terminal.Gui failed.", failure);
            if (stopped.WaitOne(0)) throw new InvalidOperationException("Terminal.Gui closed unexpectedly.");
        }

        private void Dispatch(Action action)
        {
            CheckFailure();
            using (var done = new ManualResetEvent(false))
            {
                Exception error = null;
                app.Invoke(() =>
                {
                    try { action(); }
                    catch (Exception ex) { error = ex; }
                    finally { done.Set(); }
                });
                WaitHandle.WaitAny(new WaitHandle[] { done, stopped });
                if (!done.WaitOne(0)) CheckFailure();
                if (failure != null) throw new InvalidOperationException("Terminal.Gui failed.", failure);
                if (error != null) throw new InvalidOperationException("Cannot update Terminal.Gui.", error);
            }
        }

        public string Read(Screen value)
        {
            answered.Reset();
            Dispatch(() => { Build(value, false); lastInput = DateTime.UtcNow; waiting = true; });
            WaitHandle.WaitAny(new WaitHandle[] { answered, stopped });
            CheckFailure();
            return answer;
        }

        public string ReadConfirmation(Screen value, string title, string message)
        {
            answered.Reset();
            View previousFocus = null;
            Dispatch(() =>
            {
                if (screen == null) Build(value, false);
                previousFocus = window.MostFocused;
                waiting = true;
                lastInput = DateTime.UtcNow;
                confirmationBackdrop = new DimmedBackdrop { Width = Dim.Fill(), Height = Dim.Fill() };
                confirmationPopup = new FrameView
                {
                    Title = title,
                    X = Pos.Center(), Y = Pos.Center(), Width = Dim.Percent(90), Height = 7,
                    CanFocus = true
                }.WithScheme(ColorsFor(Color.White));
                confirmationPopup.Add(new Label { Text = message ?? "", X = 1, Y = 0, Width = Dim.Fill(2), Height = 1 });
                string text = value.Prompt ?? "";
                int choices = text.LastIndexOf(" (", StringComparison.Ordinal);
                var legend = CreateKeyLegend(choices < 0 ? text : text.Substring(0, choices));
                legend.X = 1;
                legend.Y = 2;
                confirmationPopup.Add(legend);
                if (choices >= 0)
                {
                    var choiceLegend = CreateKeyLegend(text.Substring(choices + 1));
                    choiceLegend.X = 1;
                    choiceLegend.Y = 3;
                    confirmationPopup.Add(choiceLegend);
                }
                window.Add(confirmationBackdrop, confirmationPopup);
                RefreshMenuBarEnabled();
                confirmationPopup.SetFocus();
                window.SetNeedsDraw();
            });
            WaitHandle.WaitAny(new WaitHandle[] { answered, stopped });
            CheckFailure();
            Dispatch(() =>
            {
                window.Remove(confirmationPopup);
                confirmationPopup.Dispose();
                confirmationPopup = null;
                window.Remove(confirmationBackdrop);
                confirmationBackdrop.Dispose();
                confirmationBackdrop = null;
                RefreshMenuBarEnabled();
                if (previousFocus != null) previousFocus.SetFocus();
                window.SetNeedsDraw();
            });
            return answer;
        }

        public void Busy(Screen value)
        {
            Dispatch(() =>
            {
                if (operationCancellation != null) operationCancellation.Dispose();
                operationCancellation = new CancellationTokenSource();
                cancellationEnabled = false;
                progressPages = 0;
                progressRecords = 0;
                waiting = false;
                Build(value, true);
            });
        }

        public CancellationToken EnableCancellation()
        {
            CancellationToken token = CancellationToken.None;
            Dispatch(() =>
            {
                if (!loading || operationCancellation == null) return;
                cancellationEnabled = true;
                cancelHint.Visible = true;
                UpdateProgressHint();
                token = operationCancellation.Token;
            });
            return token;
        }

        public bool CancellationRequested
        {
            get { return operationCancellation != null && operationCancellation.IsCancellationRequested; }
        }

        public void UpdateProgress(int pages, int records)
        {
            Dispatch(() =>
            {
                if (!loading || !screen.ShowDataStatus) return;
                progressPages = pages;
                progressRecords = records;
                UpdateProgressHint();
            });
        }

        private void UpdateProgressHint()
        {
            if (cancelHint == null || !cancellationEnabled) return;
            cancelHint.Text = screen.ShowDataStatus && progressPages > 0
                ? progressPages + " pages " + progressRecords + " records | ESC: cancel"
                : "ESC: cancel";
        }

        public void EndBusy()
        {
            Dispatch(() => { loading = false; cancellationEnabled = false; cancelHint.Visible = false; activityProgress.Visible = false; activity.Text = "Finished loading"; });
        }

        private void Complete(string value)
        {
            if (!waiting || window.Frame.Width < 54 || window.Frame.Height < 10) return;
            FlushPendingFilter();
            waiting = false;
            answer = value;
            answered.Set();
        }

        private void ApplyLiveFilter(string filter)
        {
            if (liveFilterRows == null) return;
            for (int i = 0; i < tables.Count && i < screen.Grids.Length; i++)
            {
                var table = tables[i];
                var grid = screen.Grids[i];
                var data = grid.Data;
                var links = new List<string>();
                var detailLinks = new List<string>();
                var matchingIndexes = new List<int>();
                int selectedRow = table.SelectedRow;
                int selectedIndex = selectedRow >= 0 && selectedRow < liveFilterIndexes[i].Length ? liveFilterIndexes[i][selectedRow] : -1;
                data.BeginLoadData();
                try
                {
                    data.Rows.Clear();
                    for (int row = 0; row < liveFilterRows[i].Length; row++)
                    {
                        var values = liveFilterRows[i][row];
                        if (!String.IsNullOrEmpty(filter) && !values.Any(value =>
                            (Convert.ToString(value) ?? "").IndexOf(filter, StringComparison.OrdinalIgnoreCase) >= 0)) continue;
                        data.Rows.Add((object[])values.Clone());
                        matchingIndexes.Add(row);
                        if (liveFilterLinks[i] != null) links.Add(row < liveFilterLinks[i].Length ? liveFilterLinks[i][row] : null);
                        if (liveFilterDetailLinks[i] != null) detailLinks.Add(row < liveFilterDetailLinks[i].Length ? liveFilterDetailLinks[i][row] : null);
                    }
                }
                finally { data.EndLoadData(); }
                table.RefreshContentSize();
                table.Update();
                if (liveFilterLinks[i] != null) grid.LinkUrls = links.ToArray();
                if (liveFilterDetailLinks[i] != null) grid.DetailLinkUrls = detailLinks.ToArray();
                int retainedRow = matchingIndexes.IndexOf(selectedIndex);
                liveFilterIndexes[i] = matchingIndexes.ToArray();
                table.SelectedRow = data.Rows.Count == 0 ? 0 : retainedRow >= 0 ? retainedRow : Math.Min(Math.Max(0, selectedRow), data.Rows.Count - 1);
                if (data.Rows.Count > 0) table.EnsureSelectedCellIsVisible();
                table.SetNeedsDraw();
                if (!grid.PreserveTabTitleOnFilter && i < gridTabs.Count && Regex.IsMatch(grid.Title, @"\(\d+\)$"))
                {
                    string count = String.IsNullOrEmpty(filter) ? data.Rows.Count.ToString() : data.Rows.Count + " of " + liveFilterRows[i].Length;
                    gridTabs[i].Text = " " + Regex.Replace(grid.Title, @"\(\d+\)$", "(" + count + ")") + " ";
                }
                if (i < gridEmptyLabels.Count && gridEmptyLabels[i] != null)
                {
                    gridEmptyLabels[i].Text = String.IsNullOrEmpty(filter) ? (grid.EmptyMessage ?? "No results") : "No matching rows";
                    gridEmptyLabels[i].Visible = data.Rows.Count == 0;
                }
            }
            if (filterBorder != null) filterBorder.Title = "Filter loaded rows (Ctrl+U clears)";
            tabs.SetNeedsDraw();
        }

        private void FlushPendingFilter()
        {
            if (pendingFilter == null) return;
            string filter = pendingFilter;
            pendingFilter = null;
            ApplyLiveFilter(filter);
        }

        private void HandleKey(object sender, Key args)
        {
            if (loading && cancellationEnabled && args == Key.Esc)
            {
                operationCancellation.Cancel();
                cancelHint.Text = "Cancelling...";
                args.Handled = true;
                return;
            }
            if (!waiting) { args.Handled = true; return; }
            if (confirmationPopup != null)
            {
                var confirmationKey = args;
                if (confirmationKey == Key.Enter) Complete("");
                else if (confirmationKey == Key.Esc) Complete("ESC");
                else
                {
                    var choice = KeyCharacter(confirmationKey);
                    if (IsUnmodified(confirmationKey) && (choice == "Y" || choice == "N")) Complete(choice);
                }
                args.Handled = true;
                return;
            }
            if (menuHelpPopup != null) { args.Handled = true; return; }
            lastInput = DateTime.UtcNow;
            var key = args;
            if (key == Key.F1)
            {
                if (window.Frame.Width < 54 || window.Frame.Height < 10) { args.Handled = true; return; }
                for (int i = 0; i < tables.Count && i < screen.Grids.Length; i++)
                {
                    var grid = screen.Grids[i];
                    var table = tables[i];
                    if (!table.HasFocus || !grid.ActivateMenu || grid.MenuHelp == null ||
                        table.SelectedRow < 0 || table.SelectedRow >= grid.MenuHelp.Length ||
                        String.IsNullOrWhiteSpace(grid.MenuHelp[table.SelectedRow])) continue;
                    ShowMenuHelp(table, grid.MenuHelp[table.SelectedRow]);
                    args.Handled = true;
                    return;
                }
            }
            if (key == Key.Esc)
            {
                Complete("ESC");
                args.Handled = true;
                return;
            }
            if (screen.EditableReload && key == Key.R.WithCtrl)
            {
                Complete("\u0001RELOAD"); args.Handled = true; return;
            }
            if (!screen.SingleKey) return;
            var character = KeyCharacter(key);
            foreach (var shortcut in screen.Shortcuts)
            {
                if (character != shortcut.Key) continue;
                Complete(shortcut.Action);
                args.Handled = true;
                return;
            }
            foreach (var shortcut in screen.Shortcuts)
                if (character == shortcut.Action && shortcut.Key != shortcut.Action)
                {
                    args.Handled = true;
                    return;
                }
            foreach (var grid in screen.Grids)
            {
                if (!grid.ActivateNumber) continue;
                foreach (DataRow row in grid.Data.Rows)
                    if (Convert.ToString(row["Number"]) == character)
                    {
                        Complete(character);
                        args.Handled = true;
                        return;
                    }
            }
            if (character.Length == 1 && Char.IsLetterOrDigit(character[0]) &&
                IsUnmodified(key))
            {
                Complete(character);
                args.Handled = true;
                return;
            }
            if (key == Key.Enter)
            {
                for (int i = 0; i < tables.Count && i < screen.Grids.Length; i++)
                {
                    if (!tables[i].HasFocus || !screen.Grids[i].ActivateEnter) continue;
                    var row = tables[i].SelectedRow;
                    var value = row >= 0 && row < screen.Grids[i].Data.Rows.Count
                        ? Convert.ToString(screen.Grids[i].Data.Rows[row][0])
                        : "";
                    var encoded = Convert.ToBase64String(System.Text.Encoding.UTF8.GetBytes(value ?? ""));
                    Complete(String.Format("\u0002ROW:{0}:{1}", i, encoded));
                    args.Handled = true;
                    return;
                }
                if (tables.TrueForAll(t => !t.HasFocus))
                {
                    Complete("");
                    args.Handled = true;
                }
            }
        }

        private static bool IsSpaceKey(Key key)
        {
            return key.NoCtrl.NoAlt.NoShift.AsGrapheme == " ";
        }

        private static string KeyCharacter(Key key)
        {
            return (key.NoCtrl.NoAlt.NoShift.AsGrapheme ?? "").ToUpperInvariant();
        }

        private static bool IsUnmodified(Key key)
        {
            return !key.IsCtrl && !key.IsAlt && !key.IsShift;
        }

        private MenuBarItem NavigationItem(string title, string route)
        {
            return new StyledMenuBar.MenuActionItem(title, () => RequestNavigation(route));
        }

        private MenuItem ReportCategory(string title, string category, string[] reports)
        {
            var children = new List<MenuItem> { new MenuItem("Open " + title, "", () => RequestNavigation("2/" + category)) };
            for (int i = 0; i < reports.Length; i++)
            {
                string route = "2/" + category + "/" + (i + 1);
                children.Add(new MenuItem(reports[i], "", () => RequestNavigation(route)));
            }
            return new MenuItem { Title = title, SubMenu = new Menu(children) };
        }

        private MenuItem HygieneSection(string title, int firstId, string[] checks)
        {
            return new MenuItem { Title = title, SubMenu = new Menu(checks.Select((name, index) =>
            {
                string route = "2/5/" + (firstId + index);
                return new MenuItem(name, "", () => RequestNavigation(route));
            })) };
        }

        private MenuBarItem[] NavigationItems()
        {
            return new[]
            {
                NavigationItem("Main Menu", "MAIN"),
                NavigationItem("Search", "1"),
                new MenuBarItem("Reports", new MenuItem[]
                {
                    new MenuItem("Open Reports", "", () => RequestNavigation("2")),
                    ReportCategory("Applications", "1", new[] { "Deployment Health", "App overview and assignment audit", "App updates - Windows only" }),
                    ReportCategory("Devices", "2", new[] { "Device Compliance", "OS Versions", "Hardware Models", "Device Sync Age", "Enrollment-Age", "Duplicated devices", "Battery Capacity", "Primary user - none", "Primary user - mismatches" }),
                    ReportCategory("Policies", "3", new[] { "Compliance policies" }),
                    ReportCategory("Scripts", "4", new[] { "Remediations", "Remediation failures", "Platform scripts" }),
                    new MenuItem { Title = "Hygiene Scanner", SubMenu = new Menu(new MenuItem[]
                    {
                        new MenuItem("Open Hygiene Scanner", "", () => RequestNavigation("2/5")),
                        HygieneSection("Unused objects", 1, new[]
                        {
                            "Applications", "Policies", "Scripts", "Assignment filters", "Empty groups targeted",
                            "Policies with no successful device status"
                        }),
                        HygieneSection("Suspicious configurations", 7, new[]
                        {
                            "App assignment overlap", "Group included and excluded overlap",
                            "All user assignments for device-settings", "All devices assignments for user-settings",
                            "Configurations using /beta capabilities", "Scripts containing possible secrets", "Missing script metadata",
                            "Assignments missing intended filters", "Policies with zero applicable devices", "Policies without descriptions"
                        })
                    }) }
                }),
                NavigationItem("Settings Catalog", "3"),
                NavigationItem("Audit Log", "4")
            };
        }

        private void UpdateMenuBar()
        {
            if (menuBar == null) return;
            var items = NavigationItems();
            int available = Math.Max(1, window.Frame.Width - 10);
            var pages = new List<List<MenuBarItem>>();
            var page = new List<MenuBarItem>();
            int used = 0;
            foreach (var item in items)
            {
                int width = item.Title.ToString().Length + 3;
                if (page.Count > 0 && used + width > available)
                {
                    pages.Add(page);
                    page = new List<MenuBarItem>();
                    used = 0;
                }
                page.Add(item);
                used += width;
            }
            if (page.Count > 0) pages.Add(page);
            if (showActiveMenuPage)
            {
                string activeTitle = ((StyledMenuBar)menuBar).ActiveTitle;
                int activePage = pages.FindIndex(itemsOnPage => itemsOnPage.Any(item => item.Title.ToString() == activeTitle));
                if (activePage >= 0) menuPage = activePage;
                showActiveMenuPage = false;
            }
            menuPage = Math.Min(menuPage, pages.Count - 1);
            var visible = new List<MenuBarItem>();
            if (menuPage > 0) visible.Add(new StyledMenuBar.MenuActionItem("<", () => ChangeMenuPage(-1)));
            visible.AddRange(pages[menuPage]);
            if (menuPage < pages.Count - 1) visible.Add(new StyledMenuBar.MenuActionItem(">", () => ChangeMenuPage(1)));
            for (int i = 0; i < visible.Count - 1; i++)
                visible[i].Title = visible[i].Title.ToString() + " ";
            foreach (var item in visible) item.MenuOpenChanged += (sender, args) => lastInput = DateTime.UtcNow;
            menuBar.Menus = visible.ToArray();
            menuBar.SetNeedsDraw();
        }

        private void ChangeMenuPage(int direction)
        {
            menuPage += direction;
            lastInput = DateTime.UtcNow;
            var currentBar = menuBar;
            app.AddTimeout(TimeSpan.Zero, () => { if (menuBar == currentBar) UpdateMenuBar(); return false; });
        }

        private void RequestNavigation(string route)
        {
            if (!waiting || window.Frame.Width < 54 || window.Frame.Height < 10 ||
                menuHelpPopup != null || recordDetailsPopup != null || confirmationPopup != null) return;
            lastInput = DateTime.UtcNow;
            Complete("\u0001NAV:" + route);
        }

        private void ShowMenuHelp(TableView table, string help)
        {
            var text = new TextView
            {
                X = 1, Y = 1, Width = Dim.Fill(2), Height = Dim.Fill(2),
                ReadOnly = true, WordWrap = true, Text = help
            }.WithScheme(ColorsFor(Color.White));
            text.KeyDown += (sender, args) =>
            {
                if (args != Key.Esc && args != Key.F1) return;
                CloseMenuHelp();
                args.Handled = true;
            };
            menuHelpPopup = new FrameView
            {
                Title = "Help | F1/ESC close",
                X = Pos.Center(), Y = Pos.Center(), Width = Dim.Percent(90), Height = Dim.Percent(90),
            }.WithScheme(ColorsFor(Color.White));
            menuHelpPopup.Add(text);
            menuHelpTable = table;
            menuHelpBackdrop = new DimmedBackdrop { Width = Dim.Fill(), Height = Dim.Fill() };
            window.Add(menuHelpBackdrop, menuHelpPopup);
            RefreshMenuBarEnabled();
            text.SetFocus();
            window.SetNeedsDraw();
        }

        private void CloseMenuHelp()
        {
            if (menuHelpPopup == null) return;
            window.Remove(menuHelpPopup);
            menuHelpPopup.Dispose();
            menuHelpPopup = null;
            window.Remove(menuHelpBackdrop);
            menuHelpBackdrop.Dispose();
            menuHelpBackdrop = null;
            menuHelpTable.SetFocus();
            menuHelpTable = null;
            RefreshMenuBarEnabled();
            lastInput = DateTime.UtcNow;
            window.SetNeedsDraw();
        }

        private static string GetRecordDocumentationUrl(Grid grid, int rowIndex)
        {
            return grid.DetailLinkUrls != null && rowIndex >= 0 && rowIndex < grid.DetailLinkUrls.Length
                ? grid.DetailLinkUrls[rowIndex] : null;
        }

        private static string FormatRecordDetails(Grid grid, int rowIndex)
        {
            var detailData = grid.DetailData ?? grid.Data;
            var row = detailData.Rows[rowIndex];
            var details = new StringBuilder();
            foreach (DataColumn column in detailData.Columns)
            {
                if (details.Length > 0) details.AppendLine().AppendLine();
                details.Append(column.ColumnName).AppendLine(":");
                details.Append(Convert.ToString(row[column]) ?? "");
            }

            var documentationUrl = GetRecordDocumentationUrl(grid, rowIndex);
            if (!String.IsNullOrWhiteSpace(documentationUrl))
                details.AppendLine().AppendLine().Append("Microsoft documentation:").AppendLine().Append(documentationUrl);
            return details.ToString();
        }

        private void ShowRecordDetails(StyledTableView table, Grid grid)
        {
            int rowIndex = table.SelectedRow;
            if (rowIndex < 0 || rowIndex >= grid.Data.Rows.Count) return;

            string documentationUrl = GetRecordDocumentationUrl(grid, rowIndex);
            recordDetailsText = new TextView
            {
                X = 1, Y = 1, Width = Dim.Fill(2), Height = Dim.Fill(String.IsNullOrWhiteSpace(documentationUrl) ? 2 : 4),
                ReadOnly = true, WordWrap = true,
                Text = FormatRecordDetails(grid, rowIndex)
            }.WithScheme(ColorsFor(Color.White));
            recordDetailsText.WithScheme(recordDetailsText.GetScheme() with { Disabled = recordDetailsText.GetScheme().Normal });
            recordDetailsText.KeyDown += HandleRecordDetailsKey;
            var detailsText = recordDetailsText;
            var copyHint = new Label
            {
                Text = "Drag to select | Right-click: copy",
                X = 1, Y = Pos.AnchorEnd(1), Width = Dim.Fill(2), Height = 1
            }.WithScheme(ColorsFor(Color.Gray));
            recordDetailsCopyHint = copyHint;
            var copyItem = new MenuItem { Title = "_Copy", Action = () =>
            {
                copyHint.Text = app.Clipboard.TrySetClipboardData(detailsText.SelectedText.ToString())
                    ? "Copied selection." : "Copy failed: clipboard unavailable.";
            } };
            recordDetailsPopup = new FrameView
            {
                Title = RecordDetailsTitle(rowIndex, grid.Data.Rows.Count),
                X = Pos.Center(), Y = Pos.Center(), Width = Dim.Percent(90), Height = Dim.Percent(90),
            }.WithScheme(ColorsFor(Color.White));
            if (!String.IsNullOrWhiteSpace(documentationUrl))
            {
                var openDocumentation = new Button
                {
                    Text = "Open Microsoft documentation in browser",
                    X = 1, Y = Pos.AnchorEnd(2), Width = Dim.Fill(2), Height = 1
                }.WithScheme(ColorsFor(Color.BrightCyan));
                openDocumentation.KeyDown += HandleRecordDetailsKey;
                openDocumentation.Accepted += (sender, args) => OpenLink(documentationUrl);
                recordDetailsPopup.Add(recordDetailsText, openDocumentation);
            }
            else recordDetailsPopup.Add(recordDetailsText);
            recordDetailsPopup.Add(copyHint);
            recordDetailsTable = table;
            recordDetailsGrid = grid;
            recordDetailsBackdrop = new DimmedBackdrop { Width = Dim.Fill(), Height = Dim.Fill() };
            window.Add(recordDetailsBackdrop, recordDetailsPopup);
            var contextMenu = detailsText.ContextMenu;
            if (contextMenu == null) throw new InvalidOperationException("The details context menu was not initialized.");
            contextMenu.Root = new Menu(new[]
            {
                copyItem,
                new MenuItem { Title = "Select _all", Action = () => detailsText.SelectAll() }
            });
            contextMenu.VisibleChanged += (sender, args) =>
            {
                if (contextMenu.Visible) copyItem.Enabled = detailsText.SelectedLength > 0;
            };
            RefreshMenuBarEnabled();
            recordDetailsPopup.SetFocus();
            window.SetNeedsDraw();
        }

        private static string RecordDetailsTitle(int rowIndex, int rowCount)
        {
            return String.Format("Details {0}/{1} | SPACE/ESC close | PgUp/PgDn", rowIndex + 1, rowCount);
        }

        private void HandleRecordDetailsKey(object sender, Key args)
        {
            var key = args;
            if (key == Key.Esc || IsSpaceKey(key))
            {
                CloseRecordDetails();
                args.Handled = true;
                return;
            }
            if (key != Key.PageUp && key != Key.PageDown) return;

            int direction = key == Key.PageDown ? 1 : -1;
            int nextRow = Math.Max(0, Math.Min(recordDetailsTable.SelectedRow + direction, recordDetailsGrid.Data.Rows.Count - 1));
            if (nextRow != recordDetailsTable.SelectedRow)
            {
                recordDetailsTable.SetSelection(recordDetailsTable.SelectedColumn, nextRow, false);
                recordDetailsTable.EnsureSelectedCellIsVisible();
                recordDetailsText.Text = FormatRecordDetails(recordDetailsGrid, nextRow);
                recordDetailsCopyHint.Text = "Drag to select | Right-click: copy";
                recordDetailsPopup.Title = RecordDetailsTitle(nextRow, recordDetailsGrid.Data.Rows.Count);
                window.SetNeedsDraw();
            }
            args.Handled = true;
        }

        private void CloseRecordDetails()
        {
            if (recordDetailsPopup == null) return;
            window.Remove(recordDetailsPopup);
            recordDetailsPopup.Dispose();
            recordDetailsPopup = null;
            window.Remove(recordDetailsBackdrop);
            recordDetailsBackdrop.Dispose();
            recordDetailsBackdrop = null;
            recordDetailsText = null;
            recordDetailsCopyHint = null;
            recordDetailsGrid = null;
            if (recordDetailsTable != null) recordDetailsTable.SetFocus();
            recordDetailsTable = null;
            RefreshMenuBarEnabled();
            window.SetNeedsDraw();
        }

        private void RefreshMenuBarEnabled()
        {
            if (menuBar != null)
                menuBar.Enabled = !busyView && window.Frame.Width >= 54 && window.Frame.Height >= 10 &&
                    menuHelpPopup == null && recordDetailsPopup == null && confirmationPopup == null;
        }

        private void SavePosition()
        {
            if (screen == null || busyView || tabs == null) return;
            FlushPendingFilter();
            var position = new ViewPosition();
            position.Tab = tabs.SelectedTab == null ? null : StyledTabView.NameOf(tabs.SelectedTab);
            position.TabIndex = tabs.Tabs.ToList().IndexOf(tabs.SelectedTab);
            position.Filter = filterInput == null ? null : filterInput.Text.ToString();
            for (int i = 0; i < tables.Count; i++)
            {
                var table = tables[i];
                int sourceRow = liveFilterIndexes != null && i < liveFilterIndexes.Length &&
                    table.SelectedRow >= 0 && table.SelectedRow < liveFilterIndexes[i].Length
                    ? liveFilterIndexes[i][table.SelectedRow] : table.SelectedRow;
                position.Tables[table.Id.ToString()] = new[] { table.SelectedRow, table.SelectedColumn, sourceRow };
            }
            positions[screen.View] = position;
            if (liveFilterRows != null) ApplyLiveFilter("");
        }

        private void Build(Screen value, bool busy)
        {
            SavePosition();
            var timer = Stopwatch.StartNew();
            foreach (var old in new List<View>(window.SubViews)) { window.Remove(old); old.Dispose(); }
            recordDetailsPopup = null;
            recordDetailsBackdrop = null;
            recordDetailsTable = null;
            recordDetailsGrid = null;
            recordDetailsText = null;
            recordDetailsCopyHint = null;
            menuHelpPopup = null;
            menuHelpBackdrop = null;
            menuHelpTable = null;
            screen = value;
            filterInput = null;
            filterBorder = null;
            pendingFilter = null;
            liveFilterRows = value.LiveFilter && value.Grids != null && value.Grids.Length > 0
                ? value.Grids.Select(grid => grid.Data.Rows.Cast<DataRow>().Select(row => row.ItemArray.ToArray()).ToArray()).ToArray()
                : null;
            liveFilterLinks = liveFilterRows == null ? null : value.Grids.Select(grid => grid.LinkUrls == null ? null : grid.LinkUrls.ToArray()).ToArray();
            liveFilterDetailLinks = liveFilterRows == null ? null : value.Grids.Select(grid => grid.DetailLinkUrls == null ? null : grid.DetailLinkUrls.ToArray()).ToArray();
            liveFilterIndexes = liveFilterRows == null ? null : liveFilterRows.Select(rows => Enumerable.Range(0, rows.Length).ToArray()).ToArray();
            ThemePalette.Current = value.Theme ?? "Dracula";
            window.WithScheme(GrayColors());
            ViewPosition saved;
            positions.TryGetValue(value.View, out saved);
            loading = busy;
            busyView = busy;
            tables.Clear();
            gridTabs.Clear();
            gridEmptyLabels.Clear();
            window.Title = " | INTUNER | " + value.Header + " | ";
            ((StyledWindow)window).TenantHasHealthIssues = value.TenantHasHealthIssues;

            string activeTitle = value.View.Split(new[] { " -> " }, StringSplitOptions.None)[0];
            if (activeTitle == "Devices" || activeTitle == "Users") activeTitle = "Search";
            menuBar = new StyledMenuBar { X = 0, Y = 0, Width = Dim.Fill(), Height = 1, Enabled = !busy, ActiveTitle = activeTitle }.WithScheme(ColorsFor(Color.BrightCyan));
            menuBar.HotKeyBindings.Remove(menuBar.Key);
            menuBar.KeyBindings.Remove(menuBar.Key);
            menuBar.Key = Key.F9;
            menuBar.HotKeyBindings.Add(menuBar.Key, Command.HotKey);
            menuBar.KeyBindings.Add(menuBar.Key, Command.Quit);
            showActiveMenuPage = true;
            var breadcrumb = new View { X = 0, Y = 2, Width = Dim.Fill(), Height = 1 };
            var crumbWhite = ColorsFor(Color.White) with { Normal = ThemePalette.Make(Color.White, Color.Black) };
            breadcrumb.Add(new Label { Text = "VIEW: ", X = 0, Y = 0, Width = 6, Height = 1 }.WithScheme(crumbWhite));
            int crumbOffset = 6;
            var crumbs = value.View.Split(new[] { " -> " }, StringSplitOptions.None);
            for (int i = 0; i < crumbs.Length; i++)
            {
                if (i > 0)
                {
                    breadcrumb.Add(new Label { Text = " > ", X = crumbOffset, Width = 3, Height = 1 }.WithScheme(crumbWhite));
                    crumbOffset += 3;
                }
                breadcrumb.Add(new Label { Text = crumbs[i], X = crumbOffset, Width = crumbs[i].Length, Height = 1 }.WithScheme(ColorsFor(Color.BrightCyan)));
                crumbOffset += crumbs[i].Length;
            }
            notice = new Label { Text = value.Notice, X = 0, Y = 3, Width = Dim.Fill(), Height = 1 }.WithScheme(ColorsFor(Color.White));
            if (value.Notice != null && value.Notice.Contains("warning/error")) notice.WithScheme(CellColors("unavailable"));
            bool showInput = (!value.SingleKey || value.LiveFilter) && !busy;
            bool borderInput = showInput;
            bool compactSearchMenu = value.View == "Search" && String.IsNullOrWhiteSpace(value.Notice) &&
                value.Grids.Any(grid => grid.ActivateMenu);
            notice.Visible = !compactSearchMenu;
            int footerHeight = borderInput ? (value.SeparateLiveFilter ? 7 : 6) : compactSearchMenu ? 1 : 4;
            fullFooterHeight = compactSearchMenu ? 4 : footerHeight;
            hasInputBorder = borderInput;
            hasSeparateFilter = value.SeparateLiveFilter;
            body = new View { X = 0, Y = compactSearchMenu ? 3 : 4, Width = Dim.Fill(), Height = Dim.Fill(footerHeight), CanFocus = true }.WithScheme(ColorsFor(Color.White));
            tabs = new StyledTabView { X = 0, Y = 0, Width = Dim.Fill(), Height = Dim.Fill() }.WithScheme(ColorsFor(Color.White));
            var tabBaseColors = ColorsFor(Color.White);
            var tabHighlight = ThemePalette.Make(Color.BrightCyan, Color.Black);
            var tabColors = tabBaseColors with { Focus = tabBaseColors.Normal, HotNormal = tabHighlight, HotFocus = tabHighlight };
            tabs.WithScheme(tabColors);
            bool textAboveTables = value.TextAboveTables && value.Grids.Length > 0 && !String.IsNullOrWhiteSpace(value.Text);
            bool textBelowTables = value.TextBelowTables && value.Grids.Length > 0 && !String.IsNullOrWhiteSpace(value.Text);
            View diagnostics = null;
            if (!String.IsNullOrWhiteSpace(value.Text) && !textAboveTables && !textBelowTables)
            {
                var text = new DetailsView(value.Headings, value.StyledLines) { Text = value.Text, ReadOnly = true, WordWrap = true, Width = Dim.Fill(), Height = Dim.Fill() };
                text.WithScheme(ColorsFor(Color.White));
                text.WithScheme(text.GetScheme() with { Focus = text.GetScheme().Normal });
                text.KeyDown += HandleKey;
                text.KeyDown += (sender, args) =>
                {
                    if (value.SingleKey && args == Key.Enter) { Complete(""); args.Handled = true; }
                };
                if (value.Grids.Any(grid => grid.Title == "Profile" || grid.Title == "Default View" || grid.Title.StartsWith("Default View ("))) diagnostics = text;
                else
                {
                    var parts = value.View.Split(new[] { " -> " }, StringSplitOptions.None);
                    var title = value.View == "Intune Service Health" ? "Overall Status" :
                        parts.Length >= 3 && parts[0] == "Reports" && parts[1].EndsWith(" Reports")
                            ? parts[2] + " (0)" : "Results";
                    tabs.AddTab(new TabView.Tab(" " + title + " ", text), true);
                }
            }
            foreach (var grid in value.Grids)
            {
                bool serviceHealthTable = value.View == "Intune Service Health";
                var table = new StyledTableView(grid.Data)
                {
                    Id = Regex.Replace(grid.Title, @" \(\d+\)$", "") + "#" + tables.Count, Width = Dim.Fill(), Height = Dim.Fill(1), FullRowSelect = serviceHealthTable || String.IsNullOrEmpty(grid.LinkColumn),
                    MultiSelect = false,
                    SearchColumns = grid.SearchColumns,
                    SearchPatterns = ThemePalette.Current != "Old-School" ? new Regex[0] : (grid.SearchTerms ?? new string[0])
                        .Where(term => !String.IsNullOrWhiteSpace(term) && (!grid.SearchWildcard || term.Any(character => character != '*')))
                        .Select(term => new Regex(grid.SearchWildcard ? Regex.Escape(term).Replace(@"\*", ".*?") : Regex.Escape(term),
                            RegexOptions.IgnoreCase, TimeSpan.FromSeconds(1))).ToArray()
                }.WithScheme(GrayColors());
                table.KeyDown += HandleKey;
                table.KeyDown += (sender, args) =>
                {
                    if (!grid.ActivateMenu && IsSpaceKey(args))
                    {
                        ShowRecordDetails(table, grid);
                        args.Handled = true;
                        return;
                    }
                    if (value.View == "About" && grid.LinkColumn != null &&
                        (args == Key.CursorLeft || args == Key.CursorRight))
                    {
                        args.Handled = true;
                        return;
                    }
                    if (!grid.ActivateMenu || grid.MenuKeys == null) return;
                    int first = Array.FindIndex(grid.MenuKeys, key => !String.IsNullOrWhiteSpace(key));
                    int last = Array.FindLastIndex(grid.MenuKeys, key => !String.IsNullOrWhiteSpace(key));
                    int target = args == Key.CursorUp && table.SelectedRow == first ? last :
                        args == Key.CursorDown && table.SelectedRow == last ? first : -1;
                    if (target < 0) return;
                    table.SetSelection(table.SelectedColumn, target, false);
                    table.EnsureSelectedCellIsVisible();
                    args.Handled = true;
                };
                table.Style.AlwaysShowHeaders = String.IsNullOrEmpty(grid.AlertColumn);
                table.Style.InvertSelectedCellFirstCharacter = false;
                table.WithScheme(table.GetScheme() with { HotNormal = ThemePalette.Selection, HotFocus = ThemePalette.Selection });
                foreach (DataColumn column in grid.Data.Columns)
                {
                    var style = table.Style.GetOrCreateColumnStyle(column.Ordinal);
                    if (!grid.ActivateMenu && !grid.ActivateNumber && grid.Data.Columns.Count > 1 &&
                        column.ColumnName != grid.LinkColumn &&
                        (column.ColumnName.Equals("Id", StringComparison.OrdinalIgnoreCase) || column.ColumnName.Equals("EventId", StringComparison.OrdinalIgnoreCase)))
                        style.Visible = false;
                    bool alertColumn = column.ColumnName == grid.AlertColumn;
                    style.MaxWidth = alertColumn
                        ? Math.Max(6, grid.Data.Rows.Cast<DataRow>().Select(row => (Convert.ToString(row[column]) ?? "").Length + 2).DefaultIfEmpty(6).Max())
                        : column.ColumnName == "Title" || column.ColumnName == "URL" ||
                        (grid.SkipMenuLabels && column.ColumnName == "Option")
                        ? Math.Max(55, grid.Data.Rows.Cast<DataRow>().Select(row => (Convert.ToString(row[column]) ?? "").Length + 2).DefaultIfEmpty(55).Max())
                        : 55;
                    style.MinWidth = Math.Max(6, column.ColumnName.Length + 2);
                    style.MinAcceptableWidth = 6;
                    style.RepresentationGetter = cell => " " + (Convert.ToString(cell) ?? "") + " ";
                    style.ColorGetter = cell =>
                    {
                        var cellValue = Convert.ToString(cell.CellValue);
                        var healthStatus = column.ColumnName == "Status" && serviceHealthTable;
                        var menuAlert = column.ColumnName == grid.AlertColumn;
                        var colors = menuAlert
                            ? ColorsFor(Color.BrightRed)
                            : column.ColumnName == grid.LinkColumn
                            ? ColorsFor(Color.BrightCyan)
                            : grid.ActivateMenu && column.ColumnName == "Key"
                                ? ColorsFor(Color.BrightMagenta)
                                : grid.SkipMenuLabels && column.ColumnName == "Option" &&
                                    grid.MenuTextColors != null && cell.RowIndex < grid.MenuTextColors.Length &&
                                    grid.MenuTextColors[cell.RowIndex] == "Cyan"
                                    ? ColorsFor(Color.BrightCyan)
                                : grid.SkipMenuLabels && column.ColumnName == "Option" &&
                                    grid.MenuTextColors != null && cell.RowIndex < grid.MenuTextColors.Length &&
                                    grid.MenuTextColors[cell.RowIndex] == "Yellow"
                                    ? ColorsFor(Color.BrightYellow)
                                : grid.SkipMenuLabels && column.ColumnName == "Option" &&
                                    grid.MenuTextColors != null && cell.RowIndex < grid.MenuTextColors.Length &&
                                    grid.MenuTextColors[cell.RowIndex] == "Red"
                                    ? ColorsFor(Color.BrightRed)
                                : healthStatus ? ServiceHealthColors(cellValue) : CellColors(cellValue);
                        if (menuAlert && cell.RowIndex == table.SelectedRow)
                        {
                            var selectedBackground = ThemePalette.Current == "Gray-ish"
                                ? Color.Gray
                                : ThemePalette.UsesDarkSelection ? Color.DarkGray : Color.White;
                            var alertHighlight = ThemePalette.Make(Color.BrightRed, selectedBackground);
                            colors = colors with { HotNormal = alertHighlight, HotFocus = alertHighlight };
                        }
                        else
                        {
                            colors = colors with { HotNormal = table.GetScheme().HotNormal, HotFocus = table.GetScheme().HotFocus };
                        }
                        if (grid.ActivateMenu || serviceHealthTable)
                            colors = colors with { Focus = menuAlert && cell.RowIndex == table.SelectedRow
                                ? colors.HotFocus : ThemePalette.Selection };
                        return colors;
                    };
                }
                if (grid.ActivateMenu)
                {
                    var selected = ThemePalette.Selection;
                    table.WithScheme(table.GetScheme() with { Focus = selected, HotNormal = selected, HotFocus = selected });
                }
                if (grid.SkipMenuLabels)
                {
                    table.ValueChanged += (sender, args) =>
                    {
                        if (args.NewValue == null || args.OldValue == null) return;
                        var next = args.NewValue.SelectedCell;
                        var previous = args.OldValue.SelectedCell;
                        if (grid.MenuKeys == null || next.Y < 0 || next.Y >= grid.MenuKeys.Length ||
                            !String.IsNullOrWhiteSpace(grid.MenuKeys[next.Y])) return;
                        int direction = next.Y < previous.Y ? -1 : 1;
                        int row = next.Y;
                        while (row >= 0 && row < grid.MenuKeys.Length && String.IsNullOrWhiteSpace(grid.MenuKeys[row]))
                            row += direction;
                        if (row < 0 || row >= grid.MenuKeys.Length) row = previous.Y;
                        if (row >= 0 && row < grid.MenuKeys.Length && !String.IsNullOrWhiteSpace(grid.MenuKeys[row]))
                            table.SetSelection(next.X, row, false);
                    };
                }
                table.CellClick = (row, column) =>
                {
                    if (row < 0 || row >= grid.Data.Rows.Count || grid.LinkColumn == null ||
                        column != grid.Data.Columns.IndexOf(grid.LinkColumn)) return;
                    if (grid.LinkUrls != null && row < grid.LinkUrls.Length)
                        OpenLink(grid.LinkUrls[row]);
                    else
                        notice.Text = "Link unavailable: no target was provided.";
                };
                Action activateCell = () =>
                {
                    int row = table.SelectedRow;
                    int column = table.SelectedColumn;
                    if (row >= 0 && row < grid.Data.Rows.Count &&
                        grid.LinkColumn != null && column == grid.Data.Columns.IndexOf(grid.LinkColumn))
                    {
                        if (!table.IsMouseActivation)
                        {
                            if (grid.LinkUrls != null && row < grid.LinkUrls.Length)
                                OpenLink(grid.LinkUrls[row]);
                            else
                                notice.Text = "Link unavailable: no target was provided.";
                        }
                    }
                    else if (grid.ActivateMenu && value.SingleKey && row >= 0 && row < grid.Data.Rows.Count &&
                        grid.MenuKeys != null && row < grid.MenuKeys.Length &&
                        !String.IsNullOrWhiteSpace(grid.MenuKeys[row]))
                        Complete(grid.MenuKeys[row]);
                    else if (grid.ActivateNumber && table.SelectedRow >= 0 && table.SelectedRow < grid.Data.Rows.Count)
                        Complete(Convert.ToString(grid.Data.Rows[table.SelectedRow]["Number"]));
                    else if (!grid.ActivateMenu && !grid.ActivateNumber && value.SingleKey && !table.IsMouseActivation)
                        Complete("");
                };
                table.Activated += (sender, args) => activateCell();
                table.Accepted += (sender, args) => activateCell();
                int[] position;
                if (saved != null && saved.Tables.TryGetValue(table.Id.ToString(), out position) && grid.Data.Rows.Count > 0)
                {
                    table.SelectedRow = Math.Min(position.Length > 2 ? position[2] : position[0], grid.Data.Rows.Count - 1);
                    table.SelectedColumn = Math.Min(position[1], grid.Data.Columns.Count - 1);
                }
                if (value.View == "About" && grid.LinkColumn != null)
                {
                    int linkColumn = grid.Data.Columns.IndexOf(grid.LinkColumn);
                    if (linkColumn >= 0)
                    {
                        table.ValueChanged += (sender, args) =>
                        {
                            if (args.NewValue != null && args.NewValue.SelectedCell.X != linkColumn)
                            {
                                table.SetSelection(linkColumn, args.NewValue.SelectedCell.Y, false);
                                table.EnsureSelectedCellIsVisible();
                            }
                        };
                        table.SelectedColumn = linkColumn;
                    }
                }
                if (grid.SkipMenuLabels && grid.MenuKeys != null &&
                    (table.SelectedRow >= grid.MenuKeys.Length || String.IsNullOrWhiteSpace(grid.MenuKeys[table.SelectedRow])))
                {
                    var first = Array.FindIndex(grid.MenuKeys, key => !String.IsNullOrWhiteSpace(key));
                    if (first >= 0) table.SetSelection(0, first, false);
                }
                tables.Add(table);
                View tableView;
                table.BottomLine = new GridBottomLine { Y = Pos.AnchorEnd(1), Width = Dim.Fill(), Height = 1 };
                if (textBelowTables && tables.Count == 1)
                {
                    table.Height = Dim.Percent(70);
                    var details = new DetailsView(value.Headings, value.StyledLines)
                    {
                        Text = value.Text, ReadOnly = true, WordWrap = true, Y = Pos.Bottom(table) + 1,
                        Width = Dim.Fill(), Height = Dim.Fill()
                    }.WithScheme(ColorsFor(Color.White));
                    table.BottomLine.Y = Pos.Bottom(table);
                    tableView = new View { Width = Dim.Fill(), Height = Dim.Fill() };
                    tableView.Add(table, table.BottomLine, details);
                }
                else if (textAboveTables && tables.Count == 1)
                {
                    int textHeight = value.Text.Split(new[] { "\r\n", "\n" }, StringSplitOptions.None).Length;
                    var details = new DetailsView(value.Headings, value.StyledLines)
                    {
                        Text = value.Text, ReadOnly = true, WordWrap = true, Width = Dim.Fill(), Height = textHeight
                    }.WithScheme(ColorsFor(Color.White));
                    table.Y = textHeight;
                    tableView = new View { Width = Dim.Fill(), Height = Dim.Fill() };
                    tableView.Add(details, table, table.BottomLine);
                }
                else
                {
                    tableView = new View { Width = Dim.Fill(), Height = Dim.Fill() };
                    tableView.Add(table, table.BottomLine);
                }
                Label emptyLabel = null;
                if (!grid.ActivateMenu)
                {
                    emptyLabel = new Label { Text = grid.EmptyMessage ?? "No results", X = 1, Y = 2, Width = Dim.Fill(2), Height = 1, Visible = grid.Data.Rows.Count == 0 }.WithScheme(ColorsFor(Color.Gray));
                    tableView.Add(emptyLabel);
                }
                bool themeSettings = value.View == "Settings" && grid.Title == "Themes";
                bool preferenceSettings = value.View == "Settings" && (grid.Title == "Preferences" || grid.Title == "Notifications");
                if (themeSettings || preferenceSettings)
                {
                    table.Visible = false;
                    table.CanFocus = false;
                    table.BottomLine.Visible = false;
                    if (emptyLabel != null) emptyLabel.Visible = false;
                }
                if (themeSettings || preferenceSettings)
                {
                    int rowIndex = 0;
                    foreach (DataRow row in grid.Data.Rows)
                    {
                        string action = Convert.ToString(row["Number"]);
                        string label = Convert.ToString(row[themeSettings ? "Theme" : "Preference"]);
                        string setting = Convert.ToString(row[themeSettings ? "Active" : "Value"]);
                        bool unavailable = setting == "Unavailable";
                        var checkBox = new PreferenceCheckBox(label + (unavailable ? " (Unavailable)" : ""), setting == (themeSettings ? "Yes" : "On"))
                        {
                            X = 1, Y = rowIndex++, Width = Dim.Fill(), Height = 1,
                            Enabled = !unavailable
                        }.WithScheme(ColorsFor(Color.White));
                        checkBox.ValueChanged += (sender, args) => Complete(action);
                        tableView.Add(checkBox);
                    }
                }
                gridEmptyLabels.Add(emptyLabel);
                var gridTab = new TabView.Tab(" " + grid.Title + " ", tableView);
                gridTabs.Add(gridTab);
                tabs.AddTab(gridTab, tables.Count == 1 || (grid.ActivateNumber && value.View != "Settings"));
            }
            if (diagnostics != null) tabs.AddTab(new TabView.Tab(" Diagnostics ", diagnostics), false);
            if (saved != null && saved.Tab != null)
            {
                var savedTabs = tabs.Tabs.ToList();
                if (saved.TabIndex >= 0 && saved.TabIndex < savedTabs.Count && StyledTabView.NameOf(savedTabs[saved.TabIndex]) == saved.Tab)
                    tabs.SelectedTab = savedTabs[saved.TabIndex];
                else
                    foreach (var tab in savedTabs)
                        if (Regex.Replace(StyledTabView.NameOf(tab), @" \(\d+(?: of \d+)?\)$", "") ==
                            Regex.Replace(saved.Tab, @" \(\d+(?: of \d+)?\)$", "")) { tabs.SelectedTab = tab; break; }
            }
            if (!String.IsNullOrWhiteSpace(value.SelectedTab))
                foreach (var tab in tabs.Tabs)
                    if (Regex.Replace(StyledTabView.NameOf(tab), @" \(\d+(?: of \d+)?\)$", "") == value.SelectedTab) { tabs.SelectedTab = tab; break; }
            body.Add(tabs);

            actions = new FrameView { Title = "Actions", X = Pos.AnchorEnd(25), Y = compactSearchMenu ? 3 : 4, Width = 25, Height = Dim.Fill(footerHeight) };
            actions.Add(CreateActions(value.Shortcuts, value.View != "Main Menu"));
            var prompt = CreateKeyLegend(value.Prompt);
            promptView = prompt;
            prompt.Y = Pos.AnchorEnd(footerHeight);
            input = new TextField { Text = "", X = 0, Y = borderInput ? (Pos)0 : Pos.AnchorEnd(3), Width = Dim.Fill(), Height = 1, Visible = showInput }.WithScheme(InputColors());
            input.KeyDown += (sender, args) =>
            {
                if (value.SingleKey && value.LiveFilter)
                {
                    if (args == Key.Esc) { Complete("ESC"); args.Handled = true; }
                    else if (args == Key.U.WithCtrl) { input.Text = ""; args.Handled = true; }
                    else if (args == Key.Enter) { tabs.SetFocus(); args.Handled = true; }
                }
                else
                {
                    HandleKey(sender, args);
                    if (args == Key.Enter) { Complete(input.Text.ToString()); args.Handled = true; }
                }
            };
            if (value.LiveFilter && !value.SeparateLiveFilter) filterInput = input;
            if (!String.IsNullOrEmpty(value.InitialInputText)) input.Text = value.InitialInputText;
            inputContainer = input;
            if (borderInput)
            {
                var inputBorder = new FrameView { X = 0, Y = Pos.AnchorEnd(value.SeparateLiveFilter ? 6 : 5), Width = Dim.Fill(), Height = value.SeparateLiveFilter ? 4 : 3 }.WithScheme(ColorsFor(Color.BrightMagenta));
                if (value.LiveFilter) { inputBorder.Title = "Filter loaded rows (Ctrl+U clears)"; filterBorder = inputBorder; }
                inputBorder.Border.View.WithScheme(ColorsFor(Color.BrightMagenta));
                inputBorder.Add(input);
                if (value.SeparateLiveFilter)
                {
                    inputBorder.Add(new Label { Text = "Filter: ", X = 0, Y = 1, Width = 8, Height = 1 });
                    filterInput = new TextField { Text = "", X = 8, Y = 1, Width = Dim.Fill(), Height = 1 }.WithScheme(InputColors());
                    filterInput.KeyDown += (sender, args) =>
                    {
                        if (args == Key.Esc) { Complete("ESC"); args.Handled = true; }
                        else if (args == Key.U.WithCtrl) { filterInput.Text = ""; args.Handled = true; }
                        else if (args == Key.Enter) { input.SetFocus(); args.Handled = true; }
                    };
                    inputBorder.Add(filterInput);
                }
                inputContainer = inputBorder;
            }
            if (filterInput != null)
            {
                filterInput.TextChanged += (sender, args) =>
                {
                    pendingFilter = filterInput.Text.ToString();
                    filterDueTicks = Stopwatch.GetTimestamp() + Stopwatch.Frequency / 5;
                };
                filterInput.HasFocusChanged += (sender, args) =>
                {
                    if (!args.NewValue) FlushPendingFilter();
                };
                string initialFilter = value.SeparateLiveFilter || value.SingleKey ? (saved == null ? "" : saved.Filter) : value.InitialInputText;
                if (!String.IsNullOrEmpty(initialFilter)) filterInput.Text = initialFilter;
                pendingFilter = null;
                ApplyLiveFilter(initialFilter ?? "");
            }
            activity = new Label { Text = busy ? "... fetching data ..." : "", X = 0, Y = Pos.AnchorEnd(2), Width = busy ? (Dim)23 : Dim.Fill(), Height = 1 }.WithScheme(ColorsFor(busy ? Color.BrightMagenta : Color.Gray));
            activityProgress = new ProgressBar
            {
                X = 23, Y = Pos.AnchorEnd(2), Width = value.ShowDataStatus ? 3 : 12, Height = 1, Visible = busy,
                ProgressBarStyle = ProgressBarStyle.MarqueeBlocks
            }.WithScheme(ColorsFor(Color.BrightMagenta));
            cancelHint = new Label { Text = "ESC: cancel", X = value.ShowDataStatus ? 27 : 36, Y = Pos.AnchorEnd(2), Width = Dim.Fill(), Height = 1, Visible = false }.WithScheme(ColorsFor(Color.BrightMagenta));
            string footerText = value.View == "Main Menu"
                ? "F9: menu | E to exit | F1: help | Tab: focus / tabs | Arrows/PgUp/PgDn: scroll"
                : value.View == "Settings"
                    ? "F9: menu | Tab: focus / tabs | SPACE: toggle | ENTER: select | ESC: return"
                : value.View != "Settings" && value.Grids.Any(grid => !grid.ActivateMenu)
                    ? "F9: menu | Tab: focus / tabs | Arrows/PgUp/PgDn: scroll | SPACE: details | ESC: return"
                    : value.Grids.Any(grid => grid.ActivateMenu)
                        ? "F9: menu | F1: help | Tab: focus / tabs | Arrows/PgUp/PgDn: scroll | Enter: select | ESC: return"
                        : "F9: menu | Tab: focus / tabs | Arrows/PgUp/PgDn: scroll | Enter: select | ESC: return";
            var footer = CreateKeyLegend(footerText);
            footerView = footer;
            footer.Y = Pos.AnchorEnd(1);
            sizeWarning = new Label
                { Text = "Terminal too small. Resize to at least 56 columns x 12 rows.", X = 0, Y = 0, Width = Dim.Fill(), Height = Dim.Fill(), Visible = false }.WithScheme(CellColors("unavailable"));
            window.Add(menuBar, breadcrumb, notice, body, actions, prompt, inputContainer, activity, activityProgress, cancelHint, footer, sizeWarning);
            UpdateMenuBar();
            lastWidth = -1;
            lastHeight = -1;
            Resize();
            window.Layout();
            if (value.View == "About" && tables.Count > 0) tables[0].EnsureSelectedCellIsVisible();
            tabs.TabScrollOffset = 0;
            tabs.EnsureSelectedTabIsVisible();
            body.Enabled = !busy;
            actions.Enabled = !busy;
            if (!busy)
            {
                if (input.Visible && !value.SingleKey) input.SetFocus();
                else if (value.View == "Settings" && tabs.SelectedTab != null)
                {
                    var control = tabs.SelectedTab.View.SubViews.FirstOrDefault(view => view.Visible && (view is CheckBox || view is TableView));
                    if (control != null) control.SetFocus();
                }
                else if ((textAboveTables || value.Grids.Any(grid => grid.ActivateMenu || grid.ActivateNumber)) && tables.Count > 0) tables[0].SetFocus();
                else tabs.SetFocus();
            }
            timer.Stop();
            if (!busy)
            {
                timingText = value.ShowTimings || value.ShowDataStatus ? (value.Timing ?? "") : "";
                if (value.ShowTimings)
                    timingText += (String.IsNullOrEmpty(timingText) ? "" : " | ") +
                        "Native view build: " + timer.Elapsed.TotalMilliseconds.ToString("N1") + " ms";
                activity.Text = timingText;
                activity.WithScheme(GrayColors());
            }
            window.SetNeedsDraw();
        }

        private static bool IsHostnamePrompt(string text)
        {
            return text != null && text.IndexOf("(* = wildcard)", StringComparison.OrdinalIgnoreCase) >= 0;
        }

        private View CreateKeyLegend(string text)
        {
            var view = new View { X = 0, Width = Dim.Fill(), Height = 1 }.WithScheme(ColorsFor(Color.White));
            text = text ?? "";
            int offset = 0;
            var pattern = IsHostnamePrompt(text) ? @"\*" : @"\b(ENTER|ESC|SPACE|F1|F9|Tab|Arrows|PgUp|PgDn|[YN]|(?-i:[A-Z0-9])(?=\s+(?:to|for)\b))\b";
            foreach (Match match in Regex.Matches(text, pattern, RegexOptions.IgnoreCase))
            {
                if (match.Index > offset)
                    view.Add(new Label { Text = text.Substring(offset, match.Index - offset), X = offset, Width = match.Index - offset, Height = 1 });
                view.Add(new Label { Text = match.Value, X = match.Index, Width = match.Length, Height = 1 }.WithScheme(ColorsFor(Color.BrightMagenta)));
                offset = match.Index + match.Length;
            }
            if (offset < text.Length)
                view.Add(new Label { Text = text.Substring(offset), X = offset, Width = text.Length - offset, Height = 1 });
            return view;
        }

        private View CreateActions(Shortcut[] shortcuts, bool showReturn)
        {
            var view = new ActionList { Width = Dim.Fill(), Height = Dim.Fill() }.WithScheme(ColorsFor(Color.White));
            view.KeyDown += HandleKey;
            int row = 0;
            var all = new List<Shortcut>();
            if (showReturn) all.Add(new Shortcut { Key = "ESC", Text = "Return" });
            all.AddRange(shortcuts);
            string previousGroup = null;
            foreach (var shortcut in all)
            {
                if (showReturn && row == 1) row++;
                else if (row > 0 && previousGroup != null && shortcut.Group != previousGroup) row++;
                var key = "[" + shortcut.Key + "]";
                Action activate = () =>
                {
                    if (screen.EditableReload && shortcut.Key == "R")
                        Complete("\u0001RELOAD");
                    else if (screen.SingleKey || shortcut.Key == "ESC")
                        Complete(shortcut.Action ?? shortcut.Key);
                };
                view.Add(new ActionLabel(key, activate) { X = 0, Y = row, Width = 5, Height = 1 }.WithScheme(ColorsFor(Color.BrightMagenta)));
                string remaining = screen.EditableReload && shortcut.Key == "R" ? "Reload (Ctrl+R)" : shortcut.Text;
                do
                {
                    int length = Math.Min(17, remaining.Length);
                    if (remaining.Length > length)
                    {
                        int space = remaining.LastIndexOf(' ', length - 1, length);
                        if (space > 0) length = space;
                    }
                    view.Add(new ActionLabel(remaining.Substring(0, length), activate) { X = 6, Y = row++, Width = 17, Height = 1 });
                    remaining = remaining.Substring(length).TrimStart();
                } while (remaining.Length > 0);
                previousGroup = shortcut.Group;
            }
            view.SetContentSize(new System.Drawing.Size(23, row));
            return view;
        }

        private static ColorScheme ColorsFor(Color color)
        {
            return new ColorScheme
            {
                Normal = ThemePalette.Make(color, Color.Black),
                Focus = ThemePalette.Make(Color.BrightCyan, Color.Black),
                HotNormal = ThemePalette.Make(Color.BrightMagenta, Color.Black),
                HotFocus = ThemePalette.Make(Color.BrightMagenta, Color.Black),
                Disabled = ThemePalette.Make(Color.Gray, Color.Black)
            };
        }

        private static ColorScheme GrayColors()
        {
            return ColorsFor(Color.Gray) with
            {
                Focus = ThemePalette.Current == "Gray-ish"
                    ? ThemePalette.Make(Color.BrightCyan, Color.Black)
                    : ThemePalette.Make(Color.Gray, Color.Black)
            };
        }

        private static ColorScheme InputColors()
        {
            return new ColorScheme
            {
                Normal = ThemePalette.Make(Color.Black, Color.White),
                Focus = ThemePalette.Make(
                    Color.Black,
                    ThemePalette.Current == "Gray-ish" ? Color.BrightYellow : Color.BrightCyan),
                HotNormal = ThemePalette.Make(Color.BrightMagenta, Color.White),
                HotFocus = ThemePalette.Make(Color.BrightMagenta, Color.White),
                Disabled = ThemePalette.Make(Color.Gray, Color.White)
            };
        }

        private static bool IsApprovedLink(string value)
        {
            Uri uri;
            return Uri.TryCreate(value, UriKind.Absolute, out uri) &&
                uri.Scheme == Uri.UriSchemeHttps && uri.Port == 443 &&
                (uri.Host == "learn.microsoft.com" || uri.Host == "admin.microsoft.com" ||
                 (uri.Host == "github.com" && uri.AbsolutePath.TrimEnd('/') == "/yafp/intuner" &&
                   String.IsNullOrEmpty(uri.Query) && String.IsNullOrEmpty(uri.Fragment) && String.IsNullOrEmpty(uri.UserInfo)));
        }

        private void OpenLink(string value)
        {
            if (!IsApprovedLink(value))
            {
                notice.Text = "Link unavailable: only approved links can be opened.";
                return;
            }
            try
            {
                Process.Start(new ProcessStartInfo { FileName = new Uri(value).AbsoluteUri, UseShellExecute = true });
            }
            catch (Exception ex)
            {
                notice.Text = "Could not open the link: " + ex.Message;
            }
        }

        private static ColorScheme CellColors(string value)
        {
            var color = Color.White;
            switch ((value ?? "").Trim().ToLowerInvariant())
            {
                case "compliant": case "success": case "installed": case "true": case "in session":
                case "serviceoperational": case "servicerestored": case "resolved": case "resolvedexternal":
                case "falsepositive": case "postincidentreviewpublished": color = Color.BrightGreen; break;
                case "noncompliant": case "failed": case "failure": case "error":
                case "installfailed": case "uninstallfailed": case "denied": case "blocked":
                case "cancelled": case "false": case "reported": case "confirmed": case "investigating":
                case "servicedegradation": case "serviceinterruption": case "restoringservice":
                case "verifyingservice": case "extendedrecovery": case "investigationsuspended":
                case "mitigated": case "mitigatedexternal": color = Color.BrightRed; break;
                case "unknown": case "unavailable": case "conflict": case "pending":
                case "not reported": case "not applicable": case "not installed":
                case "in progress": case "disabled": case "entra association only": case "missing session":
                case "unknownfuturevalue": color = Color.BrightYellow; break;
            }
            return ColorsFor(color);
        }

        private static ColorScheme ServiceHealthColors(string value)
        {
            var colors = CellColors(value);
            if (value != null && colors.Normal.Foreground == ThemePalette.Foreground(Color.White))
                return ColorsFor(Color.BrightYellow);
            return colors;
        }

        private void Resize()
        {
            if (screen == null || body == null) return;
            int width = window.Frame.Width;
            int height = window.Frame.Height;
            bool tooSmall = width < 54 || height < 10;
            if (tooSmall) CloseMenuHelp();
            RefreshMenuBarEnabled();
            sizeWarning.Visible = tooSmall;
            sizeWarning.Text = String.Format("Terminal too small: {0} x {1}. Required: 56 x 12. Resize to resume.", width + 2, height + 2);
            if (lastWidth == width && lastHeight == height) return;
            if (lastWidth != width && menuBar != null)
            {
                if (menuBar.IsOpen()) menuBar.HideActiveItem();
                showActiveMenuPage = true;
                UpdateMenuBar();
            }
            lastWidth = width;
            lastHeight = height;
            bool compactSettings = !tooSmall && !busyView && height <= 12 && screen.View == "Settings";
            bool compactSearchMenu = !tooSmall && !busyView && screen.View == "Search" && String.IsNullOrWhiteSpace(screen.Notice) &&
                screen.Grids.Any(grid => grid.ActivateMenu);
            bool compactFooter = !tooSmall && height <= 12 && (hasInputBorder || compactSettings);
            int footerHeight = compactSearchMenu ? 1 : fullFooterHeight - (compactFooter ? 2 : 0) - (compactSettings ? 1 : 0);
            promptView.Visible = !compactSettings && !compactSearchMenu;
            promptView.Y = Pos.AnchorEnd(footerHeight);
            if (hasInputBorder) inputContainer.Y = Pos.AnchorEnd((hasSeparateFilter ? 6 : 5) - (compactFooter ? 2 : 0));
            notice.Visible = !compactSearchMenu;
            activity.Visible = !compactFooter && !compactSearchMenu;
            activityProgress.Visible = loading && !compactFooter && !compactSearchMenu;
            footerView.Visible = !compactFooter;
            body.Y = compactSearchMenu ? 3 : 4;
            actions.Y = compactSearchMenu ? 3 : 4;
            body.Height = Dim.Fill(footerHeight);
            actions.Height = Dim.Fill(footerHeight);
            bool sidebar = width >= 54 && screen.View != "Main Menu";
            actions.Visible = sidebar;
            body.Width = sidebar ? Dim.Fill(25) : Dim.Fill();
            if (!loading && activity != null)
            {
                activity.Text = timingText;
            }
            window.Layout();
            window.SetNeedsDraw();
        }

        public void Dispose()
        {
            if (!stopped.WaitOne(0))
            {
                Dispatch(() => { waiting = false; app.RequestStop(); });
                thread.Join();
            }
            if (failure != null) throw new InvalidOperationException("Terminal.Gui shutdown failed.", failure);
            ready.Dispose();
            stopped.Dispose();
            answered.Dispose();
            if (operationCancellation != null) operationCancellation.Dispose();
        }
    }
}
