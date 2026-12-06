using System;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;
using Terminal.Gui;

namespace Intuner.TerminalGui.Tests
{
    public static class NativeSmoke
    {
        private static Type type;
        private static object session;
        private static FakeDriver driver;

        private static object Field(string name)
        {
            return type.GetField(name, BindingFlags.NonPublic | BindingFlags.Instance).GetValue(session);
        }

        private static void Dispatch(Action action)
        {
            type.GetMethod("Dispatch", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, new object[] { action });
        }

        private static string Read(object model, Action act)
        {
            var task = Task.Run(() => (string)type.GetMethod("Read").Invoke(session, new[] { model }));
            var deadline = DateTime.UtcNow.AddSeconds(5);
            while (DateTime.UtcNow < deadline)
            {
                bool waiting = false;
                Dispatch(() => { waiting = (bool)Field("waiting"); });
                if (waiting)
                {
                    Dispatch(act);
                    if (!task.Wait(5000)) throw new Exception("Native input did not complete.");
                    return task.Result;
                }
                Thread.Sleep(10);
            }
            throw new Exception("Native input never became ready.");
        }

        private static bool Painted(string text, int attribute)
        {
            var contents = driver.Contents;
            for (int y = 0; y < contents.GetLength(0); y++)
                for (int x = 0; x <= contents.GetLength(1) - text.Length; x++)
                {
                    bool match = true;
                    for (int i = 0; i < text.Length; i++)
                        if (contents[y, x + i, 0] != text[i] || contents[y, x + i, 1] != attribute) { match = false; break; }
                    if (match) return true;
                }
            return false;
        }

        private static bool PaintedAt(int x, int y, string text, int attribute)
        {
            var contents = driver.Contents;
            if (y < 0 || y >= contents.GetLength(0) || x < 0 || x + text.Length > contents.GetLength(1)) return false;
            for (int i = 0; i < text.Length; i++)
                if (contents[y, x + i, 0] != text[i] || contents[y, x + i, 1] != attribute) return false;
            return true;
        }

        private static Point ScreenOrigin(View view)
        {
            int x = 0, y = 0;
            while (view != null)
            {
                x += view.Frame.X;
                y += view.Frame.Y;
                view = view.SuperView;
            }
            return new Point(x, y);
        }

        private static void AssertInputBorder()
        {
            var input = (TextField)Field("input");
            var frame = input.SuperView.SuperView as FrameView;
            if (!input.Visible || frame == null || !frame.Visible) throw new Exception("Editable input must have a visible frame.");
            var window = (Window)Field("window");
            window.LayoutSubviews();
            window.Redraw(window.Bounds);
            var border = ScreenOrigin(frame);
            int magenta = driver.MakeAttribute(Color.BrightMagenta, Color.Black).Value;
            if (driver.Contents[border.Y, border.X, 1] != magenta ||
                driver.Contents[border.Y + frame.Frame.Height - 1, border.X, 1] != magenta)
                throw new Exception("Editable input must have a magenta border.");
        }

        private static void AssertNoInputBorder()
        {
            var input = (TextField)Field("input");
            if (input.Visible || input.SuperView.SuperView is FrameView)
                throw new Exception("Single-key and busy views must not show an input border.");
        }

        public static void Run(Type sessionType, object selection, object actions, object menu, object health)
        {
            type = sessionType;
            driver = new FakeDriver();
            var loopType = typeof(Application).Assembly.GetType("Terminal.Gui.FakeMainLoop", true);
            var loop = (IMainLoopDriver)Activator.CreateInstance(loopType, new object[] { driver });
            session = Activator.CreateInstance(type, new object[] { driver, loop });
            try
            {
                string result = Read(selection, () =>
                {
                    AssertInputBorder();
                    var tabs = (TabView)Field("tabs");
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    tabs.SelectedTab = tabs.Tabs.Single(t => t.View.Subviews.Contains(table));
                    table.SetFocus();
                    driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    var selected = driver.MakeAttribute(Color.Black, Color.White).Value;
                    int failed = driver.MakeAttribute(Color.BrightRed, Color.Black).Value;
                    if (!Painted("Test device 2", selected) || !Painted("compliant", selected) ||
                        !Painted("Test device 1", driver.MakeAttribute(Color.White, Color.Black).Value) ||
                        !Painted("failed", failed))
                        throw new Exception("The selected table row must be highlighted across its cells without highlighting other rows.");
                    driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    table.SetNeedsDisplay();
                    window.Redraw(window.Bounds);
                    if (!Painted("Test device 3", selected) ||
                        !Painted("Test device 2", driver.MakeAttribute(Color.White, Color.Black).Value) ||
                        !Painted("compliant", driver.MakeAttribute(Color.BrightGreen, Color.Black).Value))
                        throw new Exception("The row highlight must follow keyboard selection.");
                    driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    table.SetNeedsDisplay();
                    window.Redraw(window.Bounds);
                    if (!Painted("Test device 4", selected) ||
                        !Painted("pending", driver.MakeAttribute(Color.BrightYellow, Color.Black).Value))
                        throw new Exception("Table status colors must remain consistent when a row is no longer selected.");
                    driver.SendKeys('\0', ConsoleKey.UpArrow, false, false, false);
                    driver.SendKeys('\0', ConsoleKey.UpArrow, false, false, false);
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                });
                if (result != "2") throw new Exception("Native table Enter must select the highlighted source row.");

                result = Read(menu, () =>
                {
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    if (!Painted("[2]", driver.MakeAttribute(Color.BrightMagenta, Color.Black).Value) ||
                        !Painted("Device Lookup", driver.MakeAttribute(Color.White, Color.Black).Value) ||
                        !Painted(" to exit", driver.MakeAttribute(Color.White, Color.Black).Value) ||
                        Painted("[ESC]", driver.MakeAttribute(Color.BrightMagenta, Color.Black).Value))
                        throw new Exception("Main menu keys must retain their colors and have no return action.");
                    driver.SendKeys('2', ConsoleKey.D2, false, false, false);
                });
                if (result != "2") throw new Exception("Main menu keys must reach the workflow.");
                result = Read(selection, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    if (table.SelectedRow != 1) throw new Exception("Returning from another view must restore the selected table row.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Returning to the previous table must remain interactive.");

                var singleSelection = Activator.CreateInstance(selection.GetType());
                foreach (var field in selection.GetType().GetFields()) field.SetValue(singleSelection, field.GetValue(selection));
                singleSelection.GetType().GetField("SingleKey").SetValue(singleSelection, true);
                result = Read(singleSelection, () =>
                {
                    AssertNoInputBorder();
                    var tabs = (TabView)Field("tabs");
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    tabs.SelectedTab = tabs.Tabs.Single(t => t.View.Subviews.Contains(table));
                    table.SetFocus();
                    driver.SendKeys('2', ConsoleKey.D2, false, false, false);
                });
                if (result != "2") throw new Exception("Single-key device selection must accept a displayed row number.");

                result = Read(actions, () =>
                {
                    var window = (Window)Field("window");
                    var tabs = (TabView)Field("tabs");
                    window.LayoutSubviews();
                    tabs.TabScrollOffset = 0;
                    tabs.SetNeedsDisplay();
                    window.Redraw(window.Bounds);
                    if (!Painted("[2]", driver.MakeAttribute(Color.BrightMagenta, Color.Black).Value) ||
                        !Painted("Compliance", driver.MakeAttribute(Color.White, Color.Black).Value) ||
                        !Painted("policies", driver.MakeAttribute(Color.White, Color.Black).Value))
                        throw new Exception("Sidebar keys must be magenta and action descriptions white on black.");
                    var expectedTitle = "INTUNER | " + selection.GetType().GetField("Header").GetValue(selection);
                    if (window.Title.ToString() != expectedTitle ||
                        window.ColorScheme.Normal.Foreground != Color.Gray ||
                        window.ColorScheme.Focus.Foreground != Color.Gray ||
                        window.ColorScheme.Normal.Background != Color.Black)
                        throw new Exception("The native title and outer frame must use the requested styling.");
                    var origin = ScreenOrigin(window);
                    int titleX = origin.X + window.Bounds.Width - 2 - expectedTitle.Length;
                    if (!PaintedAt(titleX, origin.Y, "INTUNE", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value) ||
                        !PaintedAt(titleX + 6, origin.Y, "R", driver.MakeAttribute(Color.BrightMagenta, Color.Black).Value) ||
                        !PaintedAt(titleX + 7, origin.Y, " | Version:", driver.MakeAttribute(Color.White, Color.Black).Value) ||
                        driver.Contents[origin.Y, origin.X + 2, 0] != driver.HLine.Value)
                        throw new Exception("The window title must be right-aligned, retain its colors, and not leave a duplicate on the left.");
                    if (!Painted("Default View", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value) ||
                        !Painted("1: DEVICE DETAILS", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value))
                        throw new Exception("Selected and unselected tab names must be cyan.");
                    tabs.Subviews[0].SetFocus();
                    tabs.SetNeedsDisplay();
                    window.Redraw(window.Bounds);
                    if (!Painted("1: DEVICE DETAILS", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value))
                        throw new Exception("The selected tab must remain cyan when the tab bar has focus.");
                    if (!Painted("VIEW: ", driver.MakeAttribute(Color.White, Color.Black).Value) ||
                        !Painted((string)selection.GetType().GetField("View").GetValue(selection), driver.MakeAttribute(Color.BrightCyan, Color.Black).Value))
                        throw new Exception("The view label must be white and the breadcrumb cyan.");
                    if (((TextField)Field("input")).ColorScheme.Normal.Background != Color.White)
                        throw new Exception("The hostname input must have a light background.");
                    if (((Label)Field("activity")).ColorScheme.Normal.Foreground != Color.Gray)
                        throw new Exception("The completed-operation information must be gray.");
                    if (tabs.Tabs.Any(t => t.Text.ToString() == "Actions") || !((View)Field("actions")).Visible)
                        throw new Exception("Actions must remain in the sidebar without a separate tab.");
                    driver.SendKeys('S', ConsoleKey.S, false, false, false);
                    if (!(bool)Field("waiting")) throw new Exception("Replaced letter S must not trigger Sync.");
                    driver.SendKeys('1', ConsoleKey.D1, false, false, false);
                });
                if (result != "S") throw new Exception("Displayed action 1 must invoke Sync's existing S handler.");

                var menuScreen = Activator.CreateInstance(selection.GetType());
                foreach (var field in selection.GetType().GetFields()) field.SetValue(menuScreen, field.GetValue(selection));
                menuScreen.GetType().GetField("SingleKey").SetValue(menuScreen, true);
                menuScreen.GetType().GetField("Shortcuts").SetValue(menuScreen, Array.CreateInstance(selection.GetType().Assembly.GetType("Intuner.TerminalGui.Shortcut"), 0));
                result = Read(menuScreen, () => driver.SendKeys('A', ConsoleKey.A, false, false, false));
                if (result != "A") throw new Exception("Unmapped single keys must reach menu and confirmation handlers.");

                result = Read(health, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    tabs.SelectedTab = tabs.Tabs.Single(t => t.View.Subviews.Contains(table));
                    table.SetFocus();
                    for (int i = 0; i < 3; i++)
                        driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    bool investigating = Painted("investigating", driver.MakeAttribute(Color.BrightRed, Color.Black).Value);
                    bool restored = Painted("serviceRestored", driver.MakeAttribute(Color.BrightGreen, Color.Black).Value);
                    bool unknown = Painted("unknownFutureValue", driver.MakeAttribute(Color.BrightYellow, Color.Black).Value);
                    if (!investigating || !restored || !unknown)
                        throw new Exception(String.Format("Intune case statuses must retain health colors in the native table (active={0}, restored={1}, unknown={2}).", investigating, restored, unknown));
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("The native Intune case table must remain navigable.");

                foreach (string promptText in new[] {
                    "Connect to Microsoft Graph now? (Y/n): ",
                    "Disconnect Microsoft Graph before exiting? (y/N): "
                })
                {
                    var confirmation = Activator.CreateInstance(selection.GetType());
                    foreach (var field in selection.GetType().GetFields()) field.SetValue(confirmation, field.GetValue(selection));
                    selection.GetType().GetField("Prompt").SetValue(confirmation, promptText);
                    selection.GetType().GetField("SingleKey").SetValue(confirmation, true);
                    result = Read(confirmation, () =>
                    {
                        AssertNoInputBorder();
                        var window = (Window)Field("window");
                        window.LayoutSubviews();
                        window.Redraw(window.Bounds);
                        int magenta = driver.MakeAttribute(Color.BrightMagenta, Color.Black).Value;
                        bool highlighted = promptText.Contains("(Y/n)")
                            ? Painted("Y", magenta) && Painted("n", magenta)
                            : Painted("y", magenta) && Painted("N", magenta);
                        if (!highlighted)
                            throw new Exception("Both Graph confirmation keys, including default-case variants, must be magenta.");
                        driver.SendKeys('N', ConsoleKey.N, false, false, false);
                    });
                    if (result != "N") throw new Exception("Graph confirmation choices must reach their existing handlers.");
                }

                menuScreen.GetType().GetField("IdleTimeoutSeconds").SetValue(menuScreen, 1);
                result = Read(menuScreen, () => { });
                if (result != "IDLE") throw new Exception("Native idle timeout must reach the workflow.");

                foreach (string tabName in new[] { "Default View", "1: DEVICE DETAILS" })
                {
                    result = Read(actions, () =>
                    {
                        var tabs = (TabView)Field("tabs");
                        var tab = tabs.Tabs.Single(t => t.Text.ToString() == tabName);
                        tabs.SelectedTab = tab;
                        tab.View.SetFocus();
                        if (tabName == "Default View")
                        {
                            var window = (Window)Field("window");
                            window.LayoutSubviews();
                            window.Redraw(window.Bounds);
                            if (!Painted("DEVICE DETAILS", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value) ||
                                !Painted("Coverage warning", driver.MakeAttribute(Color.BrightYellow, Color.Black).Value))
                                throw new Exception("Details headings and warnings must retain their semantic colors.");
                        }
                        var table = tab.View.Subviews.OfType<TableView>().SingleOrDefault();
                        if (table != null)
                        {
                            var window = (Window)Field("window");
                            window.LayoutSubviews();
                            window.Redraw(window.Bounds);
                            if (!Painted("Number", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value))
                                throw new Exception("Table headings must be cyan on black.");
                            if (table.ColorScheme.Normal.Foreground != Color.Gray)
                                throw new Exception("Table rules must use gray rather than cyan.");
                            if (table.ColorScheme.Focus.Foreground != Color.Gray)
                                throw new Exception("Focused table rules must remain gray.");
                            if (!tab.View.Subviews.Any(view => view.GetType().Name == "GridBottomLine"))
                                throw new Exception("Tables must include a gray bottom rule.");
                        }
                        driver.SendKeys('2', ConsoleKey.D2, false, false, false);
                    });
                    if (result != "C") throw new Exception("Compliance shortcut must work from " + tabName + ".");
                }

                var inputScreen = Activator.CreateInstance(selection.GetType());
                foreach (var field in selection.GetType().GetFields()) field.SetValue(inputScreen, field.GetValue(selection));
                inputScreen.GetType().GetField("Grids").SetValue(inputScreen, Array.CreateInstance(selection.GetType().Assembly.GetType("Intuner.TerminalGui.Grid"), 0));
                inputScreen.GetType().GetField("Prompt").SetValue(inputScreen, "Enter hostname or part of hostname (* = wildcard): ");
                result = Read(inputScreen, () =>
                {
                    var input = (TextField)Field("input");
                    input.SetFocus();
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    if (!Painted("Enter hostname or part of hostname (", driver.MakeAttribute(Color.White, Color.Black).Value) ||
                        !Painted("*", driver.MakeAttribute(Color.BrightMagenta, Color.Black).Value) ||
                        !Painted(" = wildcard):", driver.MakeAttribute(Color.White, Color.Black).Value))
                        throw new Exception("The hostname prompt must be white except for the magenta wildcard.");
                    AssertInputBorder();
                    driver.SendKeys('P', ConsoleKey.P, false, false, false);
                    driver.SendKeys('C', ConsoleKey.C, false, false, false);
                    driver.SendKeys('X', ConsoleKey.X, false, false, false);
                    driver.SendKeys('\b', ConsoleKey.Backspace, false, false, false);
                    window.Frame = new Rect(0, 0, 56, 12);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    AssertInputBorder();
                    if (input.Text.ToString() != "PC") throw new Exception("Resizing must preserve editable input.");
                    window.Frame = new Rect(0, 0, 120, 35);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                });
                if (result != "PC") throw new Exception("Native text input must support editing and confirmation.");

                result = Read(selection, () =>
                {
                    var window = (Window)Field("window");
                    window.Frame = new Rect(0, 0, 64, 18);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    window.Redraw(window.Bounds);
                    var shortTitle = "INTUNER | Short";
                    window.Title = shortTitle;
                    window.Redraw(window.Bounds);
                    if (!PaintedAt(window.Bounds.Width - 2 - shortTitle.Length, 0, "INTUNE", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value) ||
                        driver.Contents[0, 2, 0] != driver.HLine.Value)
                        throw new Exception("The title must remain right-aligned without a left duplicate after resizing.");
                    window.Title = "INTUNER | \u4e2d";
                    window.Redraw(window.Bounds);
                    if (!PaintedAt(window.Bounds.Width - 14, 0, "INTUNE", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value))
                        throw new Exception("Right alignment must account for wide characters.");
                    window.Title = "INTUNER | " + new string('A', 100);
                    window.Redraw(window.Bounds);
                    if (driver.Contents[0, window.Bounds.Width - 3, 1] != driver.MakeAttribute(Color.White, Color.Black).Value ||
                        driver.Contents[0, window.Bounds.Width - 2, 0] != driver.HLine.Value)
                        throw new Exception("A truncated title must remain right-aligned within the frame.");
                    if (!((View)Field("actions")).Visible) throw new Exception("The actions sidebar must remain visible at supported widths.");
                    var tabs = (TabView)Field("tabs");
                    if (tabs.Tabs.Any(t => t.Text.ToString() == "Actions")) throw new Exception("The redundant Actions tab must stay removed.");
                    if (tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single().Table.Rows.Count != 200)
                        throw new Exception("Resize must not discard table rows.");
                    window.Frame = new Rect(0, 0, 120, 35);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    if (!((View)Field("actions")).Visible) throw new Exception("Wide terminals must keep the sidebar visible.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Escape must return to the workflow.");
                type.GetMethod("Busy").Invoke(session, new[] { selection });
                int firstFrame = 0;
                Dispatch(() => { AssertNoInputBorder(); firstFrame = (int)Field("frame"); });
                Thread.Sleep(350);
                Dispatch(() =>
                {
                    if ((int)Field("frame") <= firstFrame) throw new Exception("Native activity must animate while the Graph runspace is busy.");
                });
                type.GetMethod("EndBusy").Invoke(session, null);
            }
            finally { ((IDisposable)session).Dispose(); }
            if (Application.Driver != null) throw new Exception("Native shutdown must restore terminal ownership.");
            driver = new FakeDriver();
            loop = (IMainLoopDriver)Activator.CreateInstance(loopType, new object[] { driver });
            session = Activator.CreateInstance(type, new object[] { driver, loop });
            try
            {
                var result = Read(selection, () => driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false));
                if (result != "ESC") throw new Exception("Native input must work after terminal ownership is reacquired.");
            }
            finally { ((IDisposable)session).Dispose(); }
            if (Application.Driver != null) throw new Exception("Recreated native session must release terminal ownership.");
        }
    }
}
