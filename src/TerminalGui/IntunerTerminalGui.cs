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
using Terminal.Gui;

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

        public static Terminal.Gui.Attribute Selection
        {
            get
            {
                return Application.Driver.MakeAttribute(Active.SelectionForeground, Active.SelectionBackground);
            }
        }

        public static Color Foreground(Color color)
        {
            return Active.Foreground(color);
        }

        public static Terminal.Gui.Attribute Make(Color foreground, Color background)
        {
            return Application.Driver.MakeAttribute(Foreground(foreground), background == Color.Black ? Background : background);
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
                { Color.BrightYellow, Color.Brown }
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

    internal sealed class StyledMenuBar : MenuBar
    {
        public string ActiveTitle;

        public override void Redraw(Rect bounds)
        {
            base.Redraw(bounds);
            if (Menus == null) return;
            int x = 0;
            for (int i = 0; i < Menus.Length; i++)
            {
                string title = Menus[i].Title.ToString();
                string label = title.TrimEnd();
                if ((label == ActiveTitle || label == "Main Menu") && x + 1 + label.Length <= Bounds.Width)
                {
                    Move(x + 1, 0);
                    Driver.SetAttribute(label == ActiveTitle ? ThemePalette.Selection :
                        Driver.MakeAttribute(Color.Black, ThemePalette.Foreground(Color.BrightMagenta)));
                    Driver.AddStr(label);
                }
                x += title.Length + 2;
                if (i == Menus.Length - 1) break;
                if (x - 1 >= Bounds.Width) break;
                Move(x - 1, 0);
                Driver.SetAttribute(ThemePalette.Make(Color.Gray, Color.Black));
                Driver.AddRune('|');
            }
        }
    }

    internal sealed class PreferenceCheckBox : CheckBox
    {
        public PreferenceCheckBox(string text, bool isChecked) : base("  " + text, isChecked) { }

        public override void Redraw(Rect bounds)
        {
            base.Redraw(bounds);
            Move(0, 0);
            Driver.SetAttribute(HasFocus ? ColorScheme.Focus : ColorScheme.Normal);
            Driver.AddStr(Checked ? "[x] " : "[ ] ");
        }
    }

    internal sealed class StyledWindow : Window
    {
        public bool TenantHasHealthIssues;

        public override void Redraw(Rect bounds)
        {
            base.Redraw(bounds);
            int width = Bounds.Width - 4;
            if (width <= 4) return;
            var title = Title;
            if (title == null || title.Length == 0) return;
            var titleText = title.ToString();
            if (titleText.Sum(r => Math.Max(System.Rune.ColumnWidth(r), 1)) >= width)
                titleText = TextFormatter.Format(titleText, width - 2, false, false)[0].ToString();
            Move(1, 0);
            Driver.SetAttribute(ThemePalette.Make(Color.Gray, Color.Black));
            for (int column = 1; column < Bounds.Width - 1; column++)
                Driver.AddRune(Driver.HLine);
            int titleWidth = titleText.Sum(r => Math.Max(System.Rune.ColumnWidth(r), 1));
            Move(Bounds.Width - 2 - titleWidth, 0);
            int appName = titleText.IndexOf("INTUNER", StringComparison.Ordinal);
            int version = titleText.IndexOf("Version: ", StringComparison.Ordinal);
            int tenant = titleText.IndexOf("Tenant: ", StringComparison.Ordinal);
            int tenantEnd = titleText.EndsWith(" | ", StringComparison.Ordinal) ? titleText.Length - 3 : titleText.Length;
            int index = 0;
            foreach (var rune in titleText)
            {
                var color = Color.White;
                if (appName >= 0 && index >= appName && index < appName + 6) color = Color.BrightCyan;
                else if (appName >= 0 && index == appName + 6) color = Color.BrightMagenta;
                else if (version >= 0 && index >= version + 9 && (tenant < 0 || index < tenant - 3))
                    color = Color.BrightCyan;
                bool tenantValue = tenant >= 0 && index >= tenant + 8 && index < tenantEnd;
                if (tenantValue) color = Color.BrightCyan;
                Driver.SetAttribute(tenantValue && TenantHasHealthIssues
                    ? Driver.MakeAttribute(Color.BrightRed, ThemePalette.Background)
                    : ThemePalette.Make(color, Color.Black));
                Driver.AddRune(rune);
                index += rune.ToString().Length;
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
        private List<System.Rune> lastLine;
        private int lastIndex = -1;
        private bool isHeading;
        private List<Color> lineColors;
        private List<Color> lineBackgrounds;

        public DetailsView(string[] headings, StyledLine[] styledLines)
        {
            this.headings = new HashSet<string>(headings ?? new string[0]);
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
                    foreach (var rune in NStack.ustring.Make(styled.Segments[i]))
                    {
                        values.Add(color);
                        backgroundValues.Add(background);
                    }
                }
                if (!colors.ContainsKey(styled.Text))
                {
                    colors.Add(styled.Text, values);
                    backgrounds.Add(styled.Text, backgroundValues);
                }
            }
        }

        protected override void SetReadOnlyColor(List<System.Rune> line, int index)
        {
            if (!Object.ReferenceEquals(line, lastLine) || index <= lastIndex)
            {
                var text = new StringBuilder();
                foreach (var rune in line) text.Append(rune.ToString());
                isHeading = headings.Contains(text.ToString().Trim());
                colors.TryGetValue(text.ToString(), out lineColors);
                backgrounds.TryGetValue(text.ToString(), out lineBackgrounds);
                lastLine = line;
            }
            lastIndex = index;
            var color = lineColors != null && index < lineColors.Count ? lineColors[index] : isHeading ? Color.BrightCyan : Color.White;
            var background = lineBackgrounds != null && index < lineBackgrounds.Count ? lineBackgrounds[index] : Color.Black;
            Driver.SetAttribute(ThemePalette.Make(color, background));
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

        public ActionLabel(string text, Action activate) : base(text)
        {
            this.activate = activate;
        }

        public override bool MouseEvent(MouseEvent mouseEvent)
        {
            if ((mouseEvent.Flags & MouseFlags.Button1Clicked) != 0)
            {
                activate();
                return true;
            }
            return base.MouseEvent(mouseEvent);
        }
    }

    internal sealed class StyledTabView : TabView
    {
        private static readonly MethodInfo calculateViewport = typeof(TabView).GetMethod(
            "CalculateViewport", BindingFlags.Instance | BindingFlags.NonPublic, null, new[] { typeof(Rect) }, null);

        public static string NameOf(Tab tab)
        {
            var text = tab.Text.ToString();
            return text.Substring(1, text.Length - 2);
        }

        public override void Redraw(Rect bounds)
        {
            base.Redraw(bounds);
            if (calculateViewport == null)
                throw new InvalidOperationException("The pinned Terminal.Gui tab layout API is unavailable.");
            var viewport = calculateViewport.Invoke(this, new object[] { bounds }) as IEnumerable;
            if (viewport == null)
                throw new InvalidOperationException("Terminal.Gui did not return the tab layout.");

            var visible = viewport.Cast<object>().ToArray();
            foreach (var item in visible.OrderBy(value => (bool)value.GetType().GetProperty("IsSelected").GetValue(value, null)))
            {
                var type = item.GetType();
                var x = (int)type.GetProperty("X").GetValue(item, null);
                var width = (int)type.GetProperty("Width").GetValue(item, null);
                var selected = (bool)type.GetProperty("IsSelected").GetValue(item, null);
                var text = (string)type.GetProperty("TextToRender").GetValue(item, null);
                if (width < 1 || x < 1 || x + width >= bounds.Width) continue;

                Driver.SetAttribute(ThemePalette.Make(selected ? Color.BrightCyan : Color.White, Color.Black));
                Move(x - 1, 0);
                Driver.AddRune(Driver.ULCorner);
                for (int i = 0; i < width; i++) Driver.AddRune(Driver.HLine);
                Driver.AddRune(Driver.URCorner);
                Move(x - 1, 1);
                Driver.AddRune(Driver.VLine);
                Move(x + width, 1);
                Driver.AddRune(Driver.VLine);
                if (selected)
                {
                    Move(x - 1, 2);
                    Driver.AddRune(x == 1 ? Driver.VLine : Driver.LRCorner);
                    Move(x + width, 2);
                    Driver.AddRune(x + width == bounds.Width - 1 ? Driver.VLine : Driver.LLCorner);
                }

                Driver.SetAttribute(ThemePalette.Make(Color.BrightCyan, Color.Black));
                Move(x, 1);
                Driver.AddStr(text);
                if (!text.EndsWith(" ", StringComparison.Ordinal))
                {
                    Move(x + width - 1, 1);
                    Driver.AddRune(' ');
                }
            }
            for (int i = 1; i < visible.Length; i++)
            {
                var previous = visible[i - 1];
                var current = visible[i];
                var previousType = previous.GetType();
                var currentType = current.GetType();
                int x = (int)currentType.GetProperty("X").GetValue(current, null) - 1;
                bool selected = (bool)previousType.GetProperty("IsSelected").GetValue(previous, null) ||
                    (bool)currentType.GetProperty("IsSelected").GetValue(current, null);
                if (x < 0 || x >= bounds.Width) continue;
                Driver.SetAttribute(ThemePalette.Make(selected ? Color.BrightCyan : Color.White, Color.Black));
                Move(x, 0);
                Driver.AddRune(Driver.TopTee);
            }
        }
    }

    internal sealed class StyledTableView : TableView
    {
        private static readonly MethodInfo calculateViewport = typeof(TableView).GetMethod(
            "CalculateViewport", BindingFlags.Instance | BindingFlags.NonPublic, null, new[] { typeof(Rect), typeof(int) }, null);

        public StyledTableView(DataTable data) : base(data) { }

        public Action<int, int> CellClick;
        public bool IsMouseActivation { get; private set; }
        public GridBottomLine BottomLine;
        public Regex[] SearchPatterns;
        public string[] SearchColumns;

        public override bool MouseEvent(MouseEvent mouseEvent)
        {
            var rightMouse = MouseFlags.Button3Pressed | MouseFlags.Button3Released |
                MouseFlags.Button3Clicked | MouseFlags.Button3DoubleClicked | MouseFlags.Button3TripleClicked;
            if ((mouseEvent.Flags & rightMouse) != 0)
            {
                mouseEvent.Handled = true;
                return true;
            }

            var leftClick = MouseFlags.Button1Clicked | MouseFlags.Button1DoubleClicked | MouseFlags.Button1TripleClicked;
            if ((mouseEvent.Flags & leftClick) == 0) return base.MouseEvent(mouseEvent);

            IsMouseActivation = true;
            try
            {
                var hit = mouseEvent.X >= 0 && mouseEvent.X < Bounds.Width &&
                    mouseEvent.Y >= 0 && mouseEvent.Y < Bounds.Height
                    ? ScreenToCell(mouseEvent.X, mouseEvent.Y) : null;
                var handled = base.MouseEvent(mouseEvent);
                if (hit != null && CellClick != null)
                {
                    var origin = CellToScreen(hit.Value.X, hit.Value.Y);
                    var text = Convert.ToString(Table.Rows[hit.Value.Y][hit.Value.X]) ?? "";
                    int textWidth = text.Sum(r => Math.Max(System.Rune.ColumnWidth(r), 0));
                    if (origin != null && mouseEvent.X > origin.Value.X &&
                        mouseEvent.X <= origin.Value.X + textWidth)
                        CellClick(hit.Value.Y, hit.Value.X);
                }
                return handled;
            }
            finally { IsMouseActivation = false; }
        }

        public override void Redraw(Rect bounds)
        {
            base.Redraw(bounds);
            if (BottomLine != null)
            {
                int bottom = bounds.Height;
                if (Table != null && Table.Rows.Count == 0)
                    bottom = Math.Min(bottom, (Style.ShowHorizontalHeaderOverline ? 1 : 0) + 1 +
                        (Style.ShowHorizontalHeaderUnderline ? 1 : 0));
                else if (Table != null && Table.Columns.Count > 0)
                {
                    var last = CellToScreen(SelectedColumn, Table.Rows.Count - 1);
                    if (last != null && last.Value.Y >= 0 && last.Value.Y < bounds.Height)
                        bottom = Math.Min(bottom, last.Value.Y + 1);
                }
                BottomLine.Place(Frame.Y + bottom);
            }
            if (calculateViewport == null)
                throw new InvalidOperationException("The pinned Terminal.Gui table layout API is unavailable.");
            if (Table == null || Table.Columns.Count == 0) return;

            var headerRow = Style.ShowHorizontalHeaderOverline ? 1 : 0;
            var columns = calculateViewport.Invoke(this, new object[] { bounds, 1 }) as IEnumerable;
            if (columns == null)
                throw new InvalidOperationException("Terminal.Gui did not return the table column layout.");
            var separators = new List<int>();
            foreach (var item in columns)
            {
                var type = item.GetType();
                var column = (DataColumn)ReadMember(type, item, "Column");
                var x = (int)ReadMember(type, item, "X");
                var width = (int)ReadMember(type, item, "Width");
                if (column == null || width < 1 || x < 0 || x >= bounds.Width) continue;

                if (Style.ShowVerticalHeaderLines && x > 0) separators.Add(x - 1);
                var name = " " + column.ColumnName + " ";
                if (name.Length > width) name = name.Substring(0, width);
                Move(x, headerRow);
                Driver.SetAttribute(ThemePalette.Make(Color.BrightCyan, Color.Black));
                Driver.AddStr(name);
                if (ThemePalette.Current == "Old-School" && SearchPatterns != null && SearchPatterns.Length > 0 &&
                    (SearchColumns == null || SearchColumns.Contains(column.ColumnName)))
                {
                    for (int row = RowOffset; row < Math.Min(Table.Rows.Count, RowOffset + bounds.Height); row++)
                    {
                        var cell = CellToScreen(column.Ordinal, row);
                        if (cell == null || cell.Value.Y < 0 || cell.Value.Y >= bounds.Height) continue;
                        var text = Convert.ToString(Table.Rows[row][column]) ?? "";
                        var matches = SearchPatterns.SelectMany(pattern => pattern.Matches(text).Cast<Match>())
                            .Where(match => match.Length > 0).ToArray();
                        if (matches.Length == 0) continue;
                        int textWidth = NStack.ustring.Make(text).Sum(rune => Math.Max(System.Rune.ColumnWidth(rune), 0));
                        int available = Math.Min(width, bounds.Width - cell.Value.X) - (textWidth + 2 > width ? 2 : 1);
                        int offset = 0, cellX = 1;
                        foreach (var rune in NStack.ustring.Make(text))
                        {
                            int runeWidth = Math.Max(System.Rune.ColumnWidth(rune), 0);
                            if (cellX + runeWidth > available) break;
                            int length = rune > 0xffff ? 2 : 1;
                            if (matches.Any(match => offset < match.Index + match.Length && offset + length > match.Index))
                            {
                                Move(cell.Value.X + cellX, cell.Value.Y);
                                Driver.SetAttribute(Driver.MakeAttribute(Color.Black, Color.BrightYellow));
                                Driver.AddRune(rune);
                            }
                            cellX += runeWidth;
                            offset += length;
                        }
                    }
                }
            }
            if (Style.ShowVerticalHeaderLines)
            {
                if (bounds.Width > 0) separators.Add(bounds.Width - 1);
                foreach (var column in separators)
                {
                    Move(column, headerRow);
                    Driver.SetAttribute(ThemePalette.Make(Color.Gray, Color.Black));
                    Driver.AddRune(Driver.VLine);
                }
            }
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
            if (SuperView != null) SuperView.SetNeedsDisplay();
        }

        public override void Redraw(Rect bounds)
        {
            Move(0, 0);
            Driver.SetAttribute(ThemePalette.Make(Color.Gray, Color.Black));
            for (var column = 0; column < bounds.Width; column++)
                Driver.AddRune(Driver.HLine);
        }
    }

    internal sealed class DimmedBackdrop : View
    {
        public override void Redraw(Rect bounds)
        {
            var contents = (int[,,])Driver.Contents.Clone();
            var origin = ScreenToView(0, 0);
            int originX = -origin.X, originY = -origin.Y;
            var dimForeground = ThemePalette.Background == Color.DarkGray ? Color.Black : Color.DarkGray;
            var dim = Driver.MakeAttribute(dimForeground, ThemePalette.Background);
            for (int y = 0; y < bounds.Height; y++)
                for (int x = 0; x < bounds.Width; x++)
                {
                    int screenX = originX + x, screenY = originY + y;
                    if (screenX < 0 || screenY < 0 ||
                        screenY >= contents.GetLength(0) || screenX >= contents.GetLength(1)) continue;
                    int rune = contents[screenY, screenX, 0];
                    if (rune == 0) continue;
                    Move(x, y);
                    Driver.SetAttribute(dim);
                    var character = new System.Rune((uint)rune);
                    Driver.AddRune(character);
                    x += Math.Max(0, System.Rune.ColumnWidth(character) - 1);
                }
        }

        public override bool MouseEvent(MouseEvent mouseEvent)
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
        private readonly ConsoleDriver driver;
        private readonly IMainLoopDriver mainLoop;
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
        private MenuBar menuBar;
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
        private readonly List<TableView> tables = new List<TableView>();

        public Session() : this(null, null) { }

        public Session(ConsoleDriver driver, IMainLoopDriver mainLoop)
        {
            this.driver = driver;
            this.mainLoop = mainLoop;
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
                Application.Init(driver, mainLoop);
                window = new StyledWindow();
                window.ColorScheme = GrayColors();
                window.KeyPress += HandleKey;
                Application.MainLoop.AddTimeout(TimeSpan.FromMilliseconds(150), loop =>
                {
                    if (loading && activityProgress != null && activityProgress.Frame.Width >= 3)
                        activityProgress.Pulse();
                    if (pendingFilter != null && Stopwatch.GetTimestamp() >= filterDueTicks) FlushPendingFilter();
                    Resize();
                    if (waiting && menuHelpPopup == null && confirmationPopup == null &&
                        (menuBar == null || !menuBar.IsMenuOpen) && screen.IdleTimeoutSeconds > 0)
                    {
                        if (window.Bounds.Width < 54 || window.Bounds.Height < 10) lastInput = DateTime.UtcNow;
                        else if ((DateTime.UtcNow - lastInput).TotalSeconds >= screen.IdleTimeoutSeconds) Complete("IDLE");
                    }
                    return true;
                });
                Application.MainLoop.AddIdle(() => { ready.Set(); return false; });
                Application.Run(window);
            }
            catch (Exception ex) { failure = ex; }
            finally
            {
                try { Application.Shutdown(); }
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
                Application.MainLoop.Invoke(() =>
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
                confirmationPopup = new FrameView(title)
                {
                    X = Pos.Center(), Y = Pos.Center(), Width = Dim.Percent(90), Height = 7,
                    ColorScheme = ColorsFor(Color.White), CanFocus = true
                };
                confirmationPopup.Add(new Label(message ?? "") { X = 1, Y = 0, Width = Dim.Fill(2), Height = 1 });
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
                window.SetNeedsDisplay();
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
                window.SetNeedsDisplay();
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
            if (!waiting || window.Bounds.Width < 54 || window.Bounds.Height < 10) return;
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
                if (liveFilterLinks[i] != null) grid.LinkUrls = links.ToArray();
                if (liveFilterDetailLinks[i] != null) grid.DetailLinkUrls = detailLinks.ToArray();
                int retainedRow = matchingIndexes.IndexOf(selectedIndex);
                liveFilterIndexes[i] = matchingIndexes.ToArray();
                table.SelectedRow = data.Rows.Count == 0 ? 0 : retainedRow >= 0 ? retainedRow : Math.Min(Math.Max(0, selectedRow), data.Rows.Count - 1);
                if (data.Rows.Count > 0) table.EnsureSelectedCellIsVisible();
                table.SetNeedsDisplay();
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
            tabs.SetNeedsDisplay();
        }

        private void FlushPendingFilter()
        {
            if (pendingFilter == null) return;
            string filter = pendingFilter;
            pendingFilter = null;
            ApplyLiveFilter(filter);
        }

        private void HandleKey(View.KeyEventEventArgs args)
        {
            if (loading && cancellationEnabled && args.KeyEvent.Key == Key.Esc)
            {
                operationCancellation.Cancel();
                cancelHint.Text = "Cancelling...";
                args.Handled = true;
                return;
            }
            if (!waiting) { args.Handled = true; return; }
            if (confirmationPopup != null)
            {
                var confirmationKey = args.KeyEvent.Key;
                if (confirmationKey == Key.Enter) Complete("");
                else if (confirmationKey == Key.Esc) Complete("ESC");
                else
                {
                    var choice = ((char)(confirmationKey & Key.CharMask)).ToString().ToUpperInvariant();
                    if ((confirmationKey & ~Key.CharMask) == 0 && (choice == "Y" || choice == "N")) Complete(choice);
                }
                args.Handled = true;
                return;
            }
            if (menuHelpPopup != null) { args.Handled = true; return; }
            lastInput = DateTime.UtcNow;
            var key = args.KeyEvent.Key;
            if (key == Key.F1)
            {
                if (window.Bounds.Width < 54 || window.Bounds.Height < 10) { args.Handled = true; return; }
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
            if (screen.EditableReload && key == (Key.CtrlMask | Key.R))
            {
                Complete("\u0001RELOAD"); args.Handled = true; return;
            }
            if (!screen.SingleKey) return;
            var character = ((char)(key & Key.CharMask)).ToString().ToUpperInvariant();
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
                (key & ~Key.CharMask) == 0)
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
            return (char)(key & Key.CharMask) == ' ';
        }

        private MenuBarItem NavigationItem(string title, string route)
        {
            return new MenuBarItem(title, "", () => RequestNavigation(route));
        }

        private MenuBarItem ReportCategory(string title, string category, string[] reports)
        {
            var children = new List<MenuItem> { new MenuItem("Open " + title, "", () => RequestNavigation("2/" + category)) };
            for (int i = 0; i < reports.Length; i++)
            {
                string route = "2/" + category + "/" + (i + 1);
                children.Add(new MenuItem(reports[i], "", () => RequestNavigation(route)));
            }
            return new MenuBarItem(title, children.ToArray());
        }

        private MenuBarItem HygieneSection(string title, int firstId, string[] checks)
        {
            return new MenuBarItem(title, checks.Select((name, index) =>
            {
                string route = "2/5/" + (firstId + index);
                return new MenuItem(name, "", () => RequestNavigation(route));
            }).ToArray());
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
                    new MenuBarItem("Hygiene Scanner", new MenuItem[]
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
                    })
                }),
                NavigationItem("Settings Catalog", "3"),
                NavigationItem("Audit Log", "4")
            };
        }

        private void UpdateMenuBar()
        {
            if (menuBar == null) return;
            var items = NavigationItems();
            int available = Math.Max(1, window.Bounds.Width - 10);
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
            if (menuPage > 0) visible.Add(new MenuBarItem("<", "", () => ChangeMenuPage(-1)));
            visible.AddRange(pages[menuPage]);
            if (menuPage < pages.Count - 1) visible.Add(new MenuBarItem(">", "", () => ChangeMenuPage(1)));
            for (int i = 0; i < visible.Count - 1; i++)
                visible[i].Title = visible[i].Title.ToString() + " ";
            menuBar.Menus = visible.ToArray();
            menuBar.SetNeedsDisplay();
        }

        private void ChangeMenuPage(int direction)
        {
            menuPage += direction;
            lastInput = DateTime.UtcNow;
            var currentBar = menuBar;
            Application.MainLoop.AddIdle(() => { if (menuBar == currentBar) UpdateMenuBar(); return false; });
        }

        private void RequestNavigation(string route)
        {
            if (!waiting || window.Bounds.Width < 54 || window.Bounds.Height < 10 ||
                menuHelpPopup != null || recordDetailsPopup != null || confirmationPopup != null) return;
            lastInput = DateTime.UtcNow;
            Complete("\u0001NAV:" + route);
        }

        private void ShowMenuHelp(TableView table, string help)
        {
            var text = new TextView
            {
                X = 1, Y = 1, Width = Dim.Fill(2), Height = Dim.Fill(2),
                ReadOnly = true, WordWrap = true, Text = help, ColorScheme = ColorsFor(Color.White)
            };
            text.KeyPress += args =>
            {
                if (args.KeyEvent.Key != Key.Esc && args.KeyEvent.Key != Key.F1) return;
                CloseMenuHelp();
                args.Handled = true;
            };
            menuHelpPopup = new FrameView("Help | F1/ESC close")
            {
                X = Pos.Center(), Y = Pos.Center(), Width = Dim.Percent(90), Height = Dim.Percent(90),
                ColorScheme = ColorsFor(Color.White)
            };
            menuHelpPopup.Add(text);
            menuHelpTable = table;
            menuHelpBackdrop = new DimmedBackdrop { Width = Dim.Fill(), Height = Dim.Fill() };
            window.Add(menuHelpBackdrop, menuHelpPopup);
            RefreshMenuBarEnabled();
            text.SetFocus();
            window.SetNeedsDisplay();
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
            window.SetNeedsDisplay();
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
                ReadOnly = true, WordWrap = true, ColorScheme = ColorsFor(Color.White),
                Text = FormatRecordDetails(grid, rowIndex)
            };
            recordDetailsText.ColorScheme.Disabled = recordDetailsText.ColorScheme.Normal;
            recordDetailsText.KeyPress += HandleRecordDetailsKey;
            var detailsText = recordDetailsText;
            var copyHint = new Label("Drag to select | Right-click: copy")
            {
                X = 1, Y = Pos.AnchorEnd(1), Width = Dim.Fill(2), Height = 1,
                ColorScheme = ColorsFor(Color.Gray)
            };
            recordDetailsCopyHint = copyHint;
            detailsText.ContextMenu.MenuItems = new MenuBarItem(new[]
            {
                new MenuItem("_Copy", "", () =>
                {
                    copyHint.Text = Clipboard.TrySetClipboardData(detailsText.SelectedText.ToString())
                        ? "Copied selection." : "Copy failed: clipboard unavailable.";
                }, () => detailsText.SelectedLength > 0),
                new MenuItem("Select _all", "", () => detailsText.SelectAll())
            });
            recordDetailsPopup = new FrameView(RecordDetailsTitle(rowIndex, grid.Data.Rows.Count))
            {
                X = Pos.Center(), Y = Pos.Center(), Width = Dim.Percent(90), Height = Dim.Percent(90),
                ColorScheme = ColorsFor(Color.White)
            };
            if (!String.IsNullOrWhiteSpace(documentationUrl))
            {
                var openDocumentation = new Button("Open Microsoft documentation in browser")
                {
                    X = 1, Y = Pos.AnchorEnd(2), Width = Dim.Fill(2), Height = 1,
                    ColorScheme = ColorsFor(Color.BrightCyan)
                };
                openDocumentation.KeyPress += HandleRecordDetailsKey;
                openDocumentation.Clicked += () => OpenLink(documentationUrl);
                recordDetailsPopup.Add(recordDetailsText, openDocumentation);
            }
            else recordDetailsPopup.Add(recordDetailsText);
            recordDetailsPopup.Add(copyHint);
            recordDetailsTable = table;
            recordDetailsGrid = grid;
            recordDetailsBackdrop = new DimmedBackdrop { Width = Dim.Fill(), Height = Dim.Fill() };
            window.Add(recordDetailsBackdrop, recordDetailsPopup);
            RefreshMenuBarEnabled();
            recordDetailsPopup.SetFocus();
            window.SetNeedsDisplay();
        }

        private static string RecordDetailsTitle(int rowIndex, int rowCount)
        {
            return String.Format("Details {0}/{1} | SPACE/ESC close | PgUp/PgDn", rowIndex + 1, rowCount);
        }

        private void HandleRecordDetailsKey(View.KeyEventEventArgs args)
        {
            var key = args.KeyEvent.Key;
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
                window.SetNeedsDisplay();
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
            window.SetNeedsDisplay();
        }

        private void RefreshMenuBarEnabled()
        {
            if (menuBar != null)
                menuBar.Enabled = !busyView && window.Bounds.Width >= 54 && window.Bounds.Height >= 10 &&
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
            foreach (var old in new List<View>(window.Subviews)) { window.Remove(old); old.Dispose(); }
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
            window.ColorScheme = GrayColors();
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
            menuBar = new StyledMenuBar { X = 0, Y = 0, Width = Dim.Fill(), Height = 1, ColorScheme = ColorsFor(Color.BrightCyan), Enabled = !busy, UseSubMenusSingleFrame = false, ActiveTitle = activeTitle };
            showActiveMenuPage = true;
            menuBar.MenuOpening += args => lastInput = DateTime.UtcNow;
            menuBar.MenuAllClosed += () => lastInput = DateTime.UtcNow;
            var breadcrumb = new View { X = 0, Y = 2, Width = Dim.Fill(), Height = 1 };
            var crumbWhite = ColorsFor(Color.White);
            crumbWhite.Normal = ThemePalette.Make(Color.White, Color.Black);
            breadcrumb.Add(new Label("VIEW: ") { X = 0, Y = 0, Width = 6, Height = 1, ColorScheme = crumbWhite });
            int crumbOffset = 6;
            var crumbs = value.View.Split(new[] { " -> " }, StringSplitOptions.None);
            for (int i = 0; i < crumbs.Length; i++)
            {
                if (i > 0)
                {
                    breadcrumb.Add(new Label(" > ") { X = crumbOffset, Width = 3, Height = 1, ColorScheme = crumbWhite });
                    crumbOffset += 3;
                }
                breadcrumb.Add(new Label(crumbs[i]) { X = crumbOffset, Width = crumbs[i].Length, Height = 1, ColorScheme = ColorsFor(Color.BrightCyan) });
                crumbOffset += crumbs[i].Length;
            }
            notice = new Label(value.Notice) { X = 0, Y = 3, Width = Dim.Fill(), Height = 1, ColorScheme = ColorsFor(Color.White) };
            if (value.Notice != null && value.Notice.Contains("warning/error")) notice.ColorScheme = CellColors("unavailable");
            bool showInput = (!value.SingleKey || value.LiveFilter) && !busy;
            bool borderInput = showInput;
            bool compactSearchMenu = value.View == "Search" && String.IsNullOrWhiteSpace(value.Notice) &&
                value.Grids.Any(grid => grid.ActivateMenu);
            notice.Visible = !compactSearchMenu;
            int footerHeight = borderInput ? (value.SeparateLiveFilter ? 7 : 6) : compactSearchMenu ? 1 : 4;
            fullFooterHeight = compactSearchMenu ? 4 : footerHeight;
            hasInputBorder = borderInput;
            hasSeparateFilter = value.SeparateLiveFilter;
            body = new View { X = 0, Y = compactSearchMenu ? 3 : 4, Width = Dim.Fill(), Height = Dim.Fill(footerHeight), ColorScheme = ColorsFor(Color.White) };
            tabs = new StyledTabView { X = 0, Y = 0, Width = Dim.Fill(), Height = Dim.Fill(), ColorScheme = ColorsFor(Color.White) };
            tabs.ColorScheme.Focus = tabs.ColorScheme.Normal;
            var tabColors = ColorsFor(Color.White);
            tabColors.Focus = tabColors.Normal;
            tabColors.HotNormal = ThemePalette.Make(Color.BrightCyan, Color.Black);
            tabColors.HotFocus = tabColors.HotNormal;
            tabs.Subviews[0].ColorScheme = tabColors;
            bool textAboveTables = value.TextAboveTables && value.Grids.Length > 0 && !String.IsNullOrWhiteSpace(value.Text);
            bool textBelowTables = value.TextBelowTables && value.Grids.Length > 0 && !String.IsNullOrWhiteSpace(value.Text);
            View diagnostics = null;
            if (!String.IsNullOrWhiteSpace(value.Text) && !textAboveTables && !textBelowTables)
            {
                var text = new DetailsView(value.Headings, value.StyledLines) { Text = value.Text, ReadOnly = true, WordWrap = true, Width = Dim.Fill(), Height = Dim.Fill() };
                text.ColorScheme = ColorsFor(Color.White);
                text.ColorScheme.Focus = text.ColorScheme.Normal;
                text.KeyPress += HandleKey;
                text.KeyPress += args =>
                {
                    if (value.SingleKey && args.KeyEvent.Key == Key.Enter) { Complete(""); args.Handled = true; }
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
                var table = new StyledTableView(grid.Data)
                {
                    Id = Regex.Replace(grid.Title, @" \(\d+\)$", "") + "#" + tables.Count, Width = Dim.Fill(), Height = Dim.Fill(1), FullRowSelect = String.IsNullOrEmpty(grid.LinkColumn),
                    MultiSelect = false, ColorScheme = GrayColors(),
                    SearchColumns = grid.SearchColumns,
                    SearchPatterns = ThemePalette.Current != "Old-School" ? new Regex[0] : (grid.SearchTerms ?? new string[0])
                        .Where(term => !String.IsNullOrWhiteSpace(term) && (!grid.SearchWildcard || term.Any(character => character != '*')))
                        .Select(term => new Regex(grid.SearchWildcard ? Regex.Escape(term).Replace(@"\*", ".*?") : Regex.Escape(term),
                            RegexOptions.IgnoreCase, TimeSpan.FromSeconds(1))).ToArray()
                };
                table.KeyPress += HandleKey;
                table.KeyPress += args =>
                {
                    if (!grid.ActivateMenu && IsSpaceKey(args.KeyEvent.Key))
                    {
                        ShowRecordDetails(table, grid);
                        args.Handled = true;
                        return;
                    }
                    if (value.View == "About" && grid.LinkColumn != null &&
                        (args.KeyEvent.Key == Key.CursorLeft || args.KeyEvent.Key == Key.CursorRight))
                    {
                        args.Handled = true;
                        return;
                    }
                    if (!grid.ActivateMenu || grid.MenuKeys == null) return;
                    int first = Array.FindIndex(grid.MenuKeys, key => !String.IsNullOrWhiteSpace(key));
                    int last = Array.FindLastIndex(grid.MenuKeys, key => !String.IsNullOrWhiteSpace(key));
                    int target = args.KeyEvent.Key == Key.CursorUp && table.SelectedRow == first ? last :
                        args.KeyEvent.Key == Key.CursorDown && table.SelectedRow == last ? first : -1;
                    if (target < 0) return;
                    table.SetSelection(table.SelectedColumn, target, false);
                    table.EnsureSelectedCellIsVisible();
                    args.Handled = true;
                };
                table.Style.AlwaysShowHeaders = String.IsNullOrEmpty(grid.AlertColumn);
                table.Style.InvertSelectedCellFirstCharacter = false;
                table.ColorScheme.HotNormal = ThemePalette.Selection;
                table.ColorScheme.HotFocus = table.ColorScheme.HotNormal;
                foreach (DataColumn column in grid.Data.Columns)
                {
                    var style = table.Style.GetOrCreateColumnStyle(column);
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
                        var healthStatus = column.ColumnName == "Status" && value.View == "Intune Service Health";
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
                            colors.HotNormal = ThemePalette.Make(Color.BrightRed, selectedBackground);
                            colors.HotFocus = colors.HotNormal;
                        }
                        else
                        {
                            colors.HotNormal = table.ColorScheme.HotNormal;
                            colors.HotFocus = table.ColorScheme.HotFocus;
                        }
                        return colors;
                    };
                }
                if (grid.ActivateMenu)
                {
                    var selected = ThemePalette.Selection;
                    table.ColorScheme.Focus = selected;
                    table.ColorScheme.HotNormal = selected;
                    table.ColorScheme.HotFocus = selected;
                }
                if (grid.SkipMenuLabels)
                {
                    table.SelectedCellChanged += args =>
                    {
                        if (grid.MenuKeys == null || args.NewRow < 0 || args.NewRow >= grid.MenuKeys.Length ||
                            !String.IsNullOrWhiteSpace(grid.MenuKeys[args.NewRow])) return;
                        int direction = args.NewRow < args.OldRow ? -1 : 1;
                        int row = args.NewRow;
                        while (row >= 0 && row < grid.MenuKeys.Length && String.IsNullOrWhiteSpace(grid.MenuKeys[row]))
                            row += direction;
                        if (row < 0 || row >= grid.MenuKeys.Length) row = args.OldRow;
                        if (row >= 0 && row < grid.MenuKeys.Length && !String.IsNullOrWhiteSpace(grid.MenuKeys[row]))
                            table.SetSelection(args.NewCol, row, false);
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
                table.CellActivated += args =>
                {
                    if (args.Row >= 0 && args.Row < grid.Data.Rows.Count &&
                        grid.LinkColumn != null && args.Col == grid.Data.Columns.IndexOf(grid.LinkColumn))
                    {
                        if (!table.IsMouseActivation)
                        {
                            if (grid.LinkUrls != null && args.Row < grid.LinkUrls.Length)
                                OpenLink(grid.LinkUrls[args.Row]);
                            else
                                notice.Text = "Link unavailable: no target was provided.";
                        }
                    }
                    else if (grid.ActivateMenu && value.SingleKey && args.Row >= 0 && args.Row < grid.Data.Rows.Count &&
                        grid.MenuKeys != null && args.Row < grid.MenuKeys.Length &&
                        !String.IsNullOrWhiteSpace(grid.MenuKeys[args.Row]))
                        Complete(grid.MenuKeys[args.Row]);
                    else if (grid.ActivateNumber && table.SelectedRow >= 0 && table.SelectedRow < grid.Data.Rows.Count)
                        Complete(Convert.ToString(grid.Data.Rows[table.SelectedRow]["Number"]));
                    else if (!grid.ActivateMenu && !grid.ActivateNumber && value.SingleKey && !table.IsMouseActivation)
                        Complete("");
                };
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
                        table.SelectedCellChanged += args =>
                        {
                            if (args.NewCol != linkColumn)
                            {
                                table.SetSelection(linkColumn, args.NewRow, false);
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
                        Width = Dim.Fill(), Height = Dim.Fill(), ColorScheme = ColorsFor(Color.White)
                    };
                    table.BottomLine.Y = Pos.Bottom(table);
                    tableView = new View { Width = Dim.Fill(), Height = Dim.Fill() };
                    tableView.Add(table, table.BottomLine, details);
                }
                else if (textAboveTables && tables.Count == 1)
                {
                    int textHeight = value.Text.Split(new[] { "\r\n", "\n" }, StringSplitOptions.None).Length;
                    var details = new DetailsView(value.Headings, value.StyledLines)
                    {
                        Text = value.Text, ReadOnly = true, WordWrap = true, Width = Dim.Fill(), Height = textHeight,
                        ColorScheme = ColorsFor(Color.White)
                    };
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
                    emptyLabel = new Label(grid.EmptyMessage ?? "No results") { X = 1, Y = 2, Width = Dim.Fill(2), Height = 1, Visible = grid.Data.Rows.Count == 0, ColorScheme = ColorsFor(Color.Gray) };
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
                            X = 1, Y = rowIndex++, Width = Dim.Fill(), Height = 1, ColorScheme = ColorsFor(Color.White),
                            Enabled = !unavailable
                        };
                        checkBox.Toggled += previous => Complete(action);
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

            actions = new FrameView("Actions") { X = Pos.AnchorEnd(25), Y = compactSearchMenu ? 3 : 4, Width = 25, Height = Dim.Fill(footerHeight) };
            actions.Add(CreateActions(value.Shortcuts, value.View != "Main Menu"));
            var prompt = CreateKeyLegend(value.Prompt);
            promptView = prompt;
            prompt.Y = Pos.AnchorEnd(footerHeight);
            input = new TextField("") { X = 0, Y = borderInput ? (Pos)0 : Pos.AnchorEnd(3), Width = Dim.Fill(), Height = 1, Visible = showInput, ColorScheme = InputColors() };
            input.KeyPress += args =>
            {
                if (value.SingleKey && value.LiveFilter)
                {
                    if (args.KeyEvent.Key == Key.Esc) { Complete("ESC"); args.Handled = true; }
                    else if (args.KeyEvent.Key == (Key.CtrlMask | Key.U)) { input.Text = ""; args.Handled = true; }
                    else if (args.KeyEvent.Key == Key.Enter) { tabs.SetFocus(); args.Handled = true; }
                }
                else
                {
                    HandleKey(args);
                    if (args.KeyEvent.Key == Key.Enter) { Complete(input.Text.ToString()); args.Handled = true; }
                }
            };
            if (value.LiveFilter && !value.SeparateLiveFilter) filterInput = input;
            if (!String.IsNullOrEmpty(value.InitialInputText)) input.Text = value.InitialInputText;
            inputContainer = input;
            if (borderInput)
            {
                var inputBorder = new FrameView { X = 0, Y = Pos.AnchorEnd(value.SeparateLiveFilter ? 6 : 5), Width = Dim.Fill(), Height = value.SeparateLiveFilter ? 4 : 3, ColorScheme = ColorsFor(Color.BrightMagenta) };
                if (value.LiveFilter) { inputBorder.Title = "Filter loaded rows (Ctrl+U clears)"; filterBorder = inputBorder; }
                inputBorder.Border.BorderBrush = ThemePalette.Foreground(Color.BrightMagenta);
                inputBorder.Add(input);
                if (value.SeparateLiveFilter)
                {
                    inputBorder.Add(new Label("Filter: ") { X = 0, Y = 1, Width = 8, Height = 1 });
                    filterInput = new TextField("") { X = 8, Y = 1, Width = Dim.Fill(), Height = 1, ColorScheme = InputColors() };
                    filterInput.KeyPress += args =>
                    {
                        if (args.KeyEvent.Key == Key.Esc) { Complete("ESC"); args.Handled = true; }
                        else if (args.KeyEvent.Key == (Key.CtrlMask | Key.U)) { filterInput.Text = ""; args.Handled = true; }
                        else if (args.KeyEvent.Key == Key.Enter) { input.SetFocus(); args.Handled = true; }
                    };
                    inputBorder.Add(filterInput);
                }
                inputContainer = inputBorder;
            }
            if (filterInput != null)
            {
                filterInput.TextChanged += args =>
                {
                    pendingFilter = filterInput.Text.ToString();
                    filterDueTicks = Stopwatch.GetTimestamp() + Stopwatch.Frequency / 5;
                };
                filterInput.Leave += args => FlushPendingFilter();
                string initialFilter = value.SeparateLiveFilter || value.SingleKey ? (saved == null ? "" : saved.Filter) : value.InitialInputText;
                if (!String.IsNullOrEmpty(initialFilter)) filterInput.Text = initialFilter;
                pendingFilter = null;
                ApplyLiveFilter(initialFilter ?? "");
            }
            activity = new Label(busy ? "... fetching data ..." : "") { X = 0, Y = Pos.AnchorEnd(2), Width = busy ? (Dim)23 : Dim.Fill(), Height = 1, ColorScheme = ColorsFor(busy ? Color.BrightMagenta : Color.Gray) };
            activityProgress = new ProgressBar
            {
                X = 23, Y = Pos.AnchorEnd(2), Width = value.ShowDataStatus ? 3 : 12, Height = 1, Visible = busy,
                ColorScheme = ColorsFor(Color.BrightMagenta), ProgressBarStyle = ProgressBarStyle.MarqueeBlocks
            };
            cancelHint = new Label("ESC: cancel") { X = value.ShowDataStatus ? 27 : 36, Y = Pos.AnchorEnd(2), Width = Dim.Fill(), Height = 1, Visible = false, ColorScheme = ColorsFor(Color.BrightMagenta) };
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
            sizeWarning = new Label("Terminal too small. Resize to at least 56 columns x 12 rows.")
                { X = 0, Y = 0, Width = Dim.Fill(), Height = Dim.Fill(), Visible = false, ColorScheme = CellColors("unavailable") };
            window.Add(menuBar, breadcrumb, notice, body, actions, prompt, inputContainer, activity, activityProgress, cancelHint, footer, sizeWarning);
            UpdateMenuBar();
            lastWidth = -1;
            lastHeight = -1;
            Resize();
            window.LayoutSubviews();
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
                    var control = tabs.SelectedTab.View.Subviews.FirstOrDefault(view => view.Visible && (view is ComboBox || view is CheckBox || view is TableView));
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
                activity.ColorScheme = GrayColors();
            }
            window.SetNeedsDisplay();
        }

        private static bool IsHostnamePrompt(string text)
        {
            return text != null && text.IndexOf("(* = wildcard)", StringComparison.OrdinalIgnoreCase) >= 0;
        }

        private View CreateKeyLegend(string text)
        {
            var view = new View { X = 0, Width = Dim.Fill(), Height = 1, ColorScheme = ColorsFor(Color.White) };
            text = text ?? "";
            int offset = 0;
            var pattern = IsHostnamePrompt(text) ? @"\*" : @"\b(ENTER|ESC|SPACE|F1|F9|Tab|Arrows|PgUp|PgDn|[YN]|(?-i:[A-Z0-9])(?=\s+(?:to|for)\b))\b";
            foreach (Match match in Regex.Matches(text, pattern, RegexOptions.IgnoreCase))
            {
                if (match.Index > offset)
                    view.Add(new Label(text.Substring(offset, match.Index - offset)) { X = offset, Width = match.Index - offset, Height = 1 });
                view.Add(new Label(match.Value) { X = match.Index, Width = match.Length, Height = 1, ColorScheme = ColorsFor(Color.BrightMagenta) });
                offset = match.Index + match.Length;
            }
            if (offset < text.Length)
                view.Add(new Label(text.Substring(offset)) { X = offset, Width = text.Length - offset, Height = 1 });
            return view;
        }

        private View CreateActions(Shortcut[] shortcuts, bool showReturn)
        {
            var view = new ScrollView { Width = Dim.Fill(), Height = Dim.Fill(), ColorScheme = ColorsFor(Color.White) };
            view.KeyPress += HandleKey;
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
                view.Add(new ActionLabel(key, activate) { X = 0, Y = row, Width = 5, Height = 1, ColorScheme = ColorsFor(Color.BrightMagenta) });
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
            view.ContentSize = new Size(23, row);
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
            var colors = ColorsFor(Color.Gray);
            colors.Focus = ThemePalette.Current == "Gray-ish"
                ? ThemePalette.Make(Color.BrightCyan, Color.Black)
                : ThemePalette.Make(Color.Gray, Color.Black);
            return colors;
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
            int width = window.Bounds.Width;
            int height = window.Bounds.Height;
            bool tooSmall = width < 54 || height < 10;
            if (tooSmall) CloseMenuHelp();
            RefreshMenuBarEnabled();
            sizeWarning.Visible = tooSmall;
            sizeWarning.Text = String.Format("Terminal too small: {0} x {1}. Required: 56 x 12. Resize to resume.", width + 2, height + 2);
            if (lastWidth == width && lastHeight == height) return;
            if (lastWidth != width && menuBar != null)
            {
                if (menuBar.IsMenuOpen) menuBar.CloseMenu();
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
            window.LayoutSubviews();
            window.SetNeedsDisplay();
        }

        public void Dispose()
        {
            if (!stopped.WaitOne(0))
            {
                Dispatch(() => { waiting = false; Application.RequestStop(); });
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
