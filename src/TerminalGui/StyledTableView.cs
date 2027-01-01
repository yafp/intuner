namespace Intuner.TerminalGui
{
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
}
