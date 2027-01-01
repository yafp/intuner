namespace Intuner.TerminalGui
{
    internal sealed partial class StyledMenuBar : MenuBar
    {
        public string ActiveTitle;
        private MenuBarItem[] items;

        public new MenuBarItem[] Menus
        {
            get { return items; }
            set { items = value; base.Menus = value; }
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
}
