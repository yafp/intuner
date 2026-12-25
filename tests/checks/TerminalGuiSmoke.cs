using System;
using System.Collections.Generic;
using System.Data;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;
using Terminal.Gui;

namespace Intuner.TerminalGui.Tests
{
    public static class NativeSmoke
    {
        private sealed class MemoryClipboard : IClipboard
        {
            public bool IsSupported { get; set; }
            public MemoryClipboard() { IsSupported = true; }
            public string Value;
            public string GetClipboardData() { return Value; }
            public bool TryGetClipboardData(out string text) { text = Value; return IsSupported; }
            public void SetClipboardData(string text) { Value = text; }
            public bool TrySetClipboardData(string text)
            {
                if (!IsSupported) return false;
                Value = text;
                return true;
            }
        }

        private sealed class SmokeDriver : FakeDriver
        {
            private readonly IClipboard clipboard = new MemoryClipboard();
            public override IClipboard Clipboard { get { return clipboard; } }
        }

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

        private static void FlushFilter()
        {
            type.GetMethod("FlushPendingFilter", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
        }

        private static string Read(object model, Action act, bool confirmation = false)
        {
            var task = Task.Run(() => confirmation
                ? (string)type.GetMethod("ReadConfirmation").Invoke(session, new object[] { model, "Microsoft Graph", "Graph connection" })
                : (string)type.GetMethod("Read").Invoke(session, new[] { model }));
            var deadline = DateTime.UtcNow.AddSeconds(5);
            while (DateTime.UtcNow < deadline)
            {
                bool waiting = false;
                Dispatch(() => { waiting = (bool)Field("waiting"); });
                if (waiting)
                {
                    Dispatch(act);
                    if (!task.Wait(5000)) throw new Exception("Native input did not complete (confirmation=" + confirmation + ").");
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

        private static bool PaintedWithForeground(string text, Color foreground)
        {
            return new[] { Color.Black, Color.White, Color.DarkGray, Color.Blue, Color.Gray }
                .Any(background => Painted(text, driver.MakeAttribute(foreground, background).Value));
        }

        private static bool Displayed(string text)
        {
            var contents = driver.Contents;
            for (int y = 0; y < contents.GetLength(0); y++)
                for (int x = 0; x <= contents.GetLength(1) - text.Length; x++)
                {
                    bool match = true;
                    for (int i = 0; i < text.Length; i++)
                        if (contents[y, x + i, 0] != text[i]) { match = false; break; }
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

        private static void AssertTabBorders(TabView tabs)
        {
            var origin = ScreenOrigin(tabs);
            int x = 1;
            int cyan = driver.MakeAttribute(Color.BrightCyan, Color.Black).Value;
            int white = driver.MakeAttribute(Color.White, Color.Black).Value;
            var visible = tabs.Tabs.Take(2).ToArray();
            foreach (var tab in visible)
            {
                string text = tab.Text.ToString();
                int color = tab == tabs.SelectedTab ? cyan : white;
                if (!text.StartsWith(" ") || !text.EndsWith(" ") ||
                    !PaintedAt(origin.X + x, origin.Y + 1, text, cyan))
                    throw new Exception("Tab labels must have visible padding on both sides.");
                for (int i = 0; i < text.Length; i++)
                    if (driver.Contents[origin.Y, origin.X + x + i, 0] != driver.HLine.Value ||
                        driver.Contents[origin.Y, origin.X + x + i, 1] != color)
                        throw new Exception("Every tab must have a white outline, with the selected outline cyan.");
                x += text.Length + 1;
            }
            int firstColor = visible[0] == tabs.SelectedTab ? cyan : white;
            int lastColor = visible[1] == tabs.SelectedTab ? cyan : white;
            int sharedX = origin.X + 1 + visible[0].Text.ToString().Length;
            if (driver.Contents[origin.Y, sharedX, 0] != driver.TopTee.Value ||
                driver.Contents[origin.Y, sharedX, 1] != cyan ||
                driver.Contents[origin.Y + 1, origin.X, 0] != driver.VLine.Value ||
                driver.Contents[origin.Y + 1, origin.X, 1] != firstColor ||
                driver.Contents[origin.Y + 1, sharedX, 0] != driver.VLine.Value ||
                driver.Contents[origin.Y + 1, sharedX, 1] != cyan ||
                driver.Contents[origin.Y + 1, origin.X + x - 1, 0] != driver.VLine.Value ||
                driver.Contents[origin.Y + 1, origin.X + x - 1, 1] != lastColor)
                throw new Exception("Tab side borders must remain visible and indicate the active tab.");
        }

        private static IEnumerable<View> Descendants(View view)
        {
            foreach (var child in view.Subviews)
            {
                yield return child;
                foreach (var descendant in Descendants(child)) yield return descendant;
            }
        }

        private static void AssertInputBorder()
        {
            var input = (TextField)Field("input");
            var frame = input.SuperView.SuperView as FrameView;
            if (!input.Visible || frame == null || !frame.Visible) throw new Exception("Editable input must have a visible frame.");
            if (input.ColorScheme.Normal.Foreground != Color.Black || input.ColorScheme.Normal.Background != Color.White ||
                input.ColorScheme.Focus.Foreground != Color.Black || input.ColorScheme.Focus.Background != Color.BrightCyan)
                throw new Exception("Focused input must remain visibly distinct from unfocused input.");
            var window = (Window)Field("window");
            window.LayoutSubviews();
            window.Redraw(window.Bounds);
            var border = ScreenOrigin(frame);
            var paletteType = session.GetType().Assembly.GetType(session.GetType().Namespace + ".ThemePalette", true);
            var foregroundMethod = paletteType.GetMethod("Foreground", BindingFlags.Public | BindingFlags.Static);
            var actionForeground = (Color)foregroundMethod.Invoke(null, new object[] { Color.BrightMagenta });
            int magenta = driver.MakeAttribute(actionForeground, Color.Black).Value;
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

        public static void Run(Type sessionType, object selection, object actions, object menu, object healthAlertMenu, object health, object userActions, object userClean, object about, object[] navigationScreens, object settings, object report, object catalog, string[] reportMenuNames, object[] fixedCountScreens)
        {
            type = sessionType;
            driver = new SmokeDriver();
            var loopType = typeof(Application).Assembly.GetType("Terminal.Gui.FakeMainLoop", true);
            var loop = (IMainLoopDriver)Activator.CreateInstance(loopType, new object[] { driver });
            session = Activator.CreateInstance(type, new object[] { driver, loop });
            try
            {
                var approved = type.GetMethod("IsApprovedLink", BindingFlags.NonPublic | BindingFlags.Static);
                foreach (var url in new[] { "https://github.com/yafp/intuner", "https://github.com/yafp/intuner/", "https://learn.microsoft.com/test" })
                    if (!(bool)approved.Invoke(null, new object[] { url })) throw new Exception("Approved links must remain usable.");
                var insecureRepository = new UriBuilder("https://github.com/yafp/intuner") { Scheme = Uri.UriSchemeHttp, Port = 80 }.Uri.AbsoluteUri;
                foreach (var url in new[] { insecureRepository, "https://github.com/yafp/intuner/issues", "https://github.com/yafp/other", "https://github.com/yafp/intuner?test=1", "https://example.com/" })
                    if ((bool)approved.Invoke(null, new object[] { url })) throw new Exception("Unapproved links must remain blocked.");
                string result = Read(menu, () =>
                {
                    var window = (Window)Field("window");
                    var bar = (MenuBar)Field("menuBar");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    var breadcrumb = Descendants(window).OfType<Label>().Single(label => label.Text.ToString() == "VIEW: ").SuperView;
                    var barOrigin = ScreenOrigin(bar);
                    if (bar.Frame.Y != 0 || breadcrumb.Frame.Y != 2 || ((View)Field("notice")).Frame.Y != 3 ||
                        ((View)Field("body")).Frame.Y != 4 || ((View)Field("actions")).Frame.Y != 4 ||
                        Enumerable.Range(barOrigin.X, bar.Frame.Width).Any(x => driver.Contents[barOrigin.Y + 1, x, 0] != ' '))
                        throw new Exception("A blank row must separate the menu bar from breadcrumbs, notices, and content.");
                    var expected = new[] { "Main Menu", "Search", "Reports", "Settings Catalog", "Audit Log" };
                    var originalFrame = window.Frame;
                    var pageField = type.GetField("menuPage", BindingFlags.NonPublic | BindingFlags.Instance);
                    var update = type.GetMethod("UpdateMenuBar", BindingFlags.NonPublic | BindingFlags.Instance);
                    foreach (int width in new[] { 56, 64, originalFrame.Width })
                    {
                        window.Frame = new Rect(0, 0, width, originalFrame.Height);
                        window.LayoutSubviews();
                        type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                        var actual = new List<string>();
                        for (int page = 0; page < expected.Length; page++)
                        {
                            pageField.SetValue(session, page);
                            update.Invoke(session, null);
                            var titles = bar.Menus.Select(item => item.Title.ToString().TrimEnd()).ToArray();
                            if (bar.Menus.Sum(item => item.Title.ToString().Length + 2) > bar.Frame.Width)
                                throw new Exception("Every menu page, including its paging controls, must fit the terminal width.");
                            window.Redraw(window.Bounds);
                            var separatorOrigin = ScreenOrigin(bar);
                            int offset = 0;
                            for (int i = 0; i < bar.Menus.Length - 1; i++)
                            {
                                offset += bar.Menus[i].Title.ToString().Length + 2;
                                if (driver.Contents[separatorOrigin.Y, separatorOrigin.X + offset - 2, 0] != ' ' ||
                                    driver.Contents[separatorOrigin.Y, separatorOrigin.X + offset - 1, 0] != '|' ||
                                    driver.Contents[separatorOrigin.Y, separatorOrigin.X + offset, 0] != ' ')
                                    throw new Exception("Menu items and paging controls must be separated by space, pipe, space.");
                            }
                            actual.AddRange(titles.Where(title => title != "<" && title != ">"));
                            if (!titles.Contains(">")) break;
                        }
                        if (!actual.SequenceEqual(expected)) throw new Exception("Menu paging must expose exactly the requested destinations in order.");
                    }
                    window.Frame = originalFrame;
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    pageField.SetValue(session, 0);
                    update.Invoke(session, null);
                    driver.SendKeys('\0', ConsoleKey.F9, false, false, false);
                    if (!(bool)Field("waiting")) throw new Exception("F9 must not activate a workflow by itself.");
                    if (!bar.IsMenuOpen) throw new Exception("F9 must open the native menu bar.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                    if (!(bool)Field("waiting")) throw new Exception("Closing the menu bar must not leave the current view.");
                    var origin = ScreenOrigin(bar);
                    var processMouse = typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X + 2, Y = origin.Y, Flags = MouseFlags.Button1Pressed } });
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X + 2, Y = origin.Y, Flags = MouseFlags.Button1Clicked } });
                });
                if (result != "\u0001NAV:MAIN") throw new Exception("The Main Menu bar item must return the Main Menu route.");

                var activeViews = new[]
                {
                    new[] { "Main Menu", "Main Menu", "Transylvania" },
                    new[] { "Search -> Results", "Search", "Dracula" },
                    new[] { "Devices -> Device", "Search", "Old-School" },
                    new[] { "Users -> User", "Search", "Dracula" },
                    new[] { "Settings Catalog -> Results", "Settings Catalog", "Monokai" },
                    new[] { "Reports -> Devices -> Hardware Models", "Reports", "Redmondish" },
                    new[] { "Audit Log -> Events", "Audit Log", "Transylvania" },
                    new[] { "Reports -> Hygiene Scanner -> Results", "Reports", "Transylvania" },
                    new[] { "Settings", "", "Transylvania" }
                };
                foreach (var activeView in activeViews)
                {
                    var model = Activator.CreateInstance(menu.GetType());
                    foreach (var field in menu.GetType().GetFields()) field.SetValue(model, field.GetValue(menu));
                    model.GetType().GetField("View").SetValue(model, activeView[0]);
                    model.GetType().GetField("Theme").SetValue(model, activeView[2]);
                    result = Read(model, () =>
                    {
                        var window = (Window)Field("window");
                        var originalFrame = window.Frame;
                        window.Frame = new Rect(0, 0, 64, originalFrame.Height);
                        window.LayoutSubviews();
                        type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                        window.Redraw(window.Bounds);
                        var bar = (MenuBar)Field("menuBar");
                        var origin = ScreenOrigin(bar);
                        var palette = type.Assembly.GetType(type.Namespace + ".ThemePalette", true);
                        int selectionColor = ((Terminal.Gui.Attribute)palette.GetProperty("Selection").GetValue(null, null)).Value;
                        int x = 0;
                        bool found = false;
                        foreach (var item in bar.Menus)
                        {
                            string label = item.Title.ToString().TrimEnd();
                            bool highlighted = PaintedAt(origin.X + x + 1, origin.Y, label, selectionColor);
                            if (label == activeView[1]) { found = true; if (!highlighted) throw new Exception("The current menu destination must use the table selection colors."); }
                            else if (highlighted) throw new Exception("Unrelated menu items must not use the current-view highlight.");
                            if (label == "Main Menu" && label != activeView[1])
                            {
                                var action = (Color)palette.GetMethod("Foreground").Invoke(null, new object[] { Color.BrightMagenta });
                                if (!PaintedAt(origin.X + x + 1, origin.Y, label, driver.MakeAttribute(Color.Black, action).Value))
                                    throw new Exception("Inactive Main Menu must use the theme action accent background.");
                            }
                            x += item.Title.ToString().Length + 2;
                        }
                        if (activeView[1] != "" && !found)
                            throw new Exception("The current destination must be visible after opening or resizing its view.");
                        if (activeView[0] == "Main Menu")
                        {
                            driver.SendKeys('\0', ConsoleKey.F9, false, false, false);
                            window.Redraw(window.Bounds);
                            if (!bar.IsMenuOpen || !PaintedAt(origin.X + 1, origin.Y, "Main Menu", selectionColor))
                                throw new Exception("Opening the menu must retain the current-view highlight.");
                            driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                        }
                        window.Frame = originalFrame;
                        window.LayoutSubviews();
                        type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                        driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                    });
                    if (result != "ESC") throw new Exception("Active-view highlighting must preserve normal navigation.");
                }

                var routes = new Dictionary<string, string>
                {
                    { "Search", "1" }, { "Reports", "2" }, { "Settings Catalog", "3" }, { "Audit Log", "4" }
                };
                foreach (var route in routes)
                {
                    result = Read(menu, () =>
                    {
                        var items = (MenuBarItem[])type.GetMethod("NavigationItems", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                        var item = items.Single(candidate => candidate.Title.ToString() == route.Key);
                        if (route.Key == "Reports") item.Children.Single(child => child.Title.ToString() == "Open Reports").Action();
                        else item.Action();
                    });
                    if (result != "\u0001NAV:" + route.Value)
                        throw new Exception("The menu item must open its corresponding workflow: " + route.Key);
                }
                var idleMenu = Activator.CreateInstance(menu.GetType());
                foreach (var field in menu.GetType().GetFields()) field.SetValue(idleMenu, field.GetValue(menu));
                idleMenu.GetType().GetField("IdleTimeoutSeconds").SetValue(idleMenu, 1);
                result = Read(idleMenu, () =>
                {
                    var bar = (MenuBar)Field("menuBar");
                    driver.SendKeys('\0', ConsoleKey.F9, false, false, false);
                    Application.MainLoop.AddTimeout(TimeSpan.FromMilliseconds(1500), timeout =>
                    {
                        if (!(bool)Field("waiting") || !bar.IsMenuOpen)
                            throw new Exception("The idle connection timer must pause while the menu is open.");
                        driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                        driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                        return false;
                    });
                });
                if (result != "ESC") throw new Exception("Closing the menu must restore normal navigation.");

                Rect originalMenuFrame = new Rect();
                result = Read(menu, () =>
                {
                    var window = (Window)Field("window");
                    originalMenuFrame = window.Frame;
                    window.Frame = new Rect(0, 0, 64, 18);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    var bar = (MenuBar)Field("menuBar");
                    int x = bar.Menus.Take(bar.Menus.Length - 1).Sum(item => item.Title.ToString().Length + 2) + 1;
                    if (bar.Menus.Last().Title.ToString() != ">") throw new Exception("The first menu page must expose its next-page control.");
                    var origin = ScreenOrigin(bar);
                    var processMouse = typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X + x, Y = origin.Y, Flags = MouseFlags.Button1Pressed } });
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X + x, Y = origin.Y, Flags = MouseFlags.Button1Clicked } });
                    Application.MainLoop.AddTimeout(TimeSpan.FromMilliseconds(300), timeout =>
                    {
                        if ((int)Field("menuPage") != 1 || bar.Menus[0].Title.ToString().TrimEnd() != "<")
                            throw new Exception("Clicking next must display the next page and its previous-page control.");
                        var action = bar.Menus[1].Action;
                        type.GetField("menuPage", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(session, 0);
                        window.Frame = originalMenuFrame;
                        window.LayoutSubviews();
                        type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                        action();
                        return false;
                    });
                });
                if (!result.StartsWith("\u0001NAV:")) throw new Exception("Paged menu entries must remain actionable.");

                result = Read(menu, () =>
                {
                    var window = (Window)Field("window");
                    var frame = window.Frame;
                    window.Frame = new Rect(0, 0, 64, 18);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    var bar = (MenuBar)Field("menuBar");
                    driver.SendKeys('\0', ConsoleKey.F9, false, false, false);
                    for (int i = 1; i < bar.Menus.Length; i++)
                        driver.SendKeys('\0', ConsoleKey.RightArrow, false, false, false);
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                    Application.MainLoop.AddTimeout(TimeSpan.FromMilliseconds(300), timeout =>
                    {
                        if ((int)Field("menuPage") != 1) throw new Exception("Keyboard navigation must reach the next menu page.");
                        var action = bar.Menus[1].Action;
                        type.GetField("menuPage", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(session, 0);
                        window.Frame = frame;
                        window.LayoutSubviews();
                        type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                        action();
                        return false;
                    });
                });
                if (!result.StartsWith("\u0001NAV:")) throw new Exception("Keyboard-paged entries must remain actionable.");

                result = Read(menu, () =>
                {
                    var items = (MenuBarItem[])type.GetMethod("NavigationItems", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    var reports = items.Single(item => item.Title.ToString() == "Reports");
                    var devices = reports.Children.OfType<MenuBarItem>().Single(item => item.Title.ToString() == "Devices");
                    var categories = reports.Children.OfType<MenuBarItem>().ToArray();
                    if (!categories.Select(item => item.Title.ToString()).SequenceEqual(new[] { "Applications", "Devices", "Policies", "Scripts", "Hygiene Scanner" }) ||
                        !categories.Take(4).Select(item => String.Join("\n", item.Children.Skip(1).Select(child => child.Title.ToString()))).SequenceEqual(reportMenuNames.Take(4)) ||
                        !categories[4].Children.OfType<MenuBarItem>().Select(item => item.Title.ToString()).SequenceEqual(new[] { "Unused objects", "Suspicious configurations" }) ||
                        !categories[4].Children.OfType<MenuBarItem>().Select(section => String.Join("\n", section.Children.Select(child => child.Title.ToString()))).SequenceEqual(reportMenuNames.Skip(4)))
                        throw new Exception("Report dropdowns must match the existing report menus.");
                    devices.Children.Single(item => item.Title.ToString() == "Hardware Models").Action();
                });
                if (result != "\u0001NAV:2/2/3") throw new Exception("Report submenus must target their existing report workflow.");

                result = Read(menu, () =>
                {
                    var items = (MenuBarItem[])type.GetMethod("NavigationItems", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    var reports = items.Single(item => item.Title.ToString() == "Reports");
                    var hygiene = reports.Children.OfType<MenuBarItem>().Single(item => item.Title.ToString() == "Hygiene Scanner");
                    hygiene.Children.Single(item => item.Title.ToString() == "Open Hygiene Scanner").Action();
                });
                if (result != "\u0001NAV:2/5") throw new Exception("The Reports menu must open the Hygiene Scanner category.");

                var hygieneChecks = String.Join("\n", reportMenuNames.Skip(4)).Split('\n');
                for (int i = 0; i < hygieneChecks.Length; i++)
                {
                    string name = hygieneChecks[i];
                    string route = "2/5/" + (i + 1);
                    result = Read(menu, () =>
                    {
                        var items = (MenuBarItem[])type.GetMethod("NavigationItems", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                        var reports = items.Single(item => item.Title.ToString() == "Reports");
                        var hygiene = reports.Children.OfType<MenuBarItem>().Single(item => item.Title.ToString() == "Hygiene Scanner");
                        hygiene.Children.OfType<MenuBarItem>().SelectMany(section => section.Children).Single(item => item.Title.ToString() == name).Action();
                    });
                    if (result != "\u0001NAV:" + route) throw new Exception("Hygiene check must route to its existing workflow: " + name);
                }

                result = Read(menu, () =>
                {
                    var bar = (MenuBar)Field("menuBar");
                    var window = (Window)Field("window");
                    var pageField = type.GetField("menuPage", BindingFlags.NonPublic | BindingFlags.Instance);
                    var update = type.GetMethod("UpdateMenuBar", BindingFlags.NonPublic | BindingFlags.Instance);
                    int page = 0;
                    while (!bar.Menus.Any(item => item.Title.ToString().TrimEnd() == "Reports"))
                    {
                        pageField.SetValue(session, ++page);
                        update.Invoke(session, null);
                    }
                    window.LayoutSubviews();
                    int index = Array.FindIndex(bar.Menus, item => item.Title.ToString().TrimEnd() == "Reports");
                    int x = bar.Menus.Take(index).Sum(item => item.Title.ToString().Length + 2) + 1;
                    var origin = ScreenOrigin(bar);
                    var processMouse = typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X + x, Y = origin.Y, Flags = MouseFlags.Button1Pressed } });
                    if (!bar.IsMenuOpen) throw new Exception("Clicking Reports must open its native submenu.");
                    driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    driver.SendKeys('\0', ConsoleKey.RightArrow, false, false, false);
                    Application.Refresh();
                    if (!Displayed("Applications") || !Displayed("Hardware Models"))
                        throw new Exception("Report categories and the selected category's reports must remain visible together.");
                    for (int i = 0; i < 3; i++) driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                });
                if (result != "\u0001NAV:2/2/3") throw new Exception("Nested report navigation must work through the native dropdown: " + result);

                result = Read(menu, () =>
                {
                    var bar = (MenuBar)Field("menuBar");
                    var pageField = type.GetField("menuPage", BindingFlags.NonPublic | BindingFlags.Instance);
                    var update = type.GetMethod("UpdateMenuBar", BindingFlags.NonPublic | BindingFlags.Instance);
                    int page = 0;
                    while (!bar.Menus.Any(item => item.Title.ToString().TrimEnd() == "Reports"))
                    {
                        pageField.SetValue(session, ++page);
                        update.Invoke(session, null);
                    }
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    int index = Array.FindIndex(bar.Menus, item => item.Title.ToString().TrimEnd() == "Reports");
                    int x = bar.Menus.Take(index).Sum(item => item.Title.ToString().Length + 2) + 1;
                    var origin = ScreenOrigin(bar);
                    var processMouse = typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X + x, Y = origin.Y, Flags = MouseFlags.Button1Pressed } });
                    var parent = Descendants(Application.Top).Single(view => view.GetType().Name == "Menu");
                    var parentOrigin = ScreenOrigin(parent);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = parentOrigin.X + 2, Y = parentOrigin.Y + 3, Flags = MouseFlags.Button1Pressed } });
                    Application.Refresh();
                    if (!Displayed("Applications") || !Displayed("Hardware Models"))
                        throw new Exception("Clicking a report category must keep its parent and child menus visible.");
                    for (int i = 0; i < 3; i++) driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                });
                if (result != "\u0001NAV:2/2/3") throw new Exception("A clicked category's reports must remain navigable: " + result);

                result = Read(menu, () =>
                {
                    var bar = (MenuBar)Field("menuBar");
                    var pageField = type.GetField("menuPage", BindingFlags.NonPublic | BindingFlags.Instance);
                    var update = type.GetMethod("UpdateMenuBar", BindingFlags.NonPublic | BindingFlags.Instance);
                    int page = 0;
                    while (!bar.Menus.Any(item => item.Title.ToString().TrimEnd() == "Reports"))
                    {
                        pageField.SetValue(session, ++page);
                        update.Invoke(session, null);
                    }
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    int index = Array.FindIndex(bar.Menus, item => item.Title.ToString().TrimEnd() == "Reports");
                    int x = bar.Menus.Take(index).Sum(item => item.Title.ToString().Length + 2) + 1;
                    var origin = ScreenOrigin(bar);
                    var processMouse = typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X + x, Y = origin.Y, Flags = MouseFlags.Button1Pressed } });
                    if (!bar.IsMenuOpen) throw new Exception("Clicking Reports must open its native submenu.");
                    for (int i = 0; i < 5; i++) driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    driver.SendKeys('\0', ConsoleKey.RightArrow, false, false, false);
                    Application.Refresh();
                    if (!Displayed("Hygiene Scanner") || !Displayed("Unused objects") || !Displayed("Suspicious configurations"))
                        throw new Exception("The Hygiene Scanner sections must appear alongside the report categories.");
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                });
                if (result != "\u0001NAV:2/5") throw new Exception("Hygiene Scanner must be reachable through the native Reports dropdown: " + result);

                result = Read(menu, () =>
                {
                    var bar = (MenuBar)Field("menuBar");
                    var pageField = type.GetField("menuPage", BindingFlags.NonPublic | BindingFlags.Instance);
                    var update = type.GetMethod("UpdateMenuBar", BindingFlags.NonPublic | BindingFlags.Instance);
                    int page = 0;
                    while (!bar.Menus.Any(item => item.Title.ToString().TrimEnd() == "Reports"))
                    {
                        pageField.SetValue(session, ++page);
                        update.Invoke(session, null);
                    }
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    int index = Array.FindIndex(bar.Menus, item => item.Title.ToString().TrimEnd() == "Reports");
                    int x = bar.Menus.Take(index).Sum(item => item.Title.ToString().Length + 2) + 1;
                    var origin = ScreenOrigin(bar);
                    var processMouse = typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X + x, Y = origin.Y, Flags = MouseFlags.Button1Pressed } });
                    var parent = Descendants(Application.Top).Single(view => view.GetType().Name == "Menu");
                    var parentOrigin = ScreenOrigin(parent);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = parentOrigin.X + 2, Y = parentOrigin.Y + 6, Flags = MouseFlags.Button1Pressed } });
                    Application.Refresh();
                    if (!Displayed("Unused objects")) throw new Exception("Clicking Hygiene Scanner must open its sections.");
                    var section = Descendants(Application.Top).Where(view => view.GetType().Name == "Menu").Last();
                    var sectionOrigin = ScreenOrigin(section);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = sectionOrigin.X + 2, Y = sectionOrigin.Y + 3, Flags = MouseFlags.Button1Pressed } });
                    Application.Refresh();
                    if (!Displayed("App assignment overlap")) throw new Exception("Clicking a Hygiene Scanner section must open its checks.");
                    var checkMenu = Descendants(Application.Top).Where(view => view.GetType().Name == "Menu").Last();
                    var checkOrigin = ScreenOrigin(checkMenu);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = checkOrigin.X + 2, Y = checkOrigin.Y + 1, Flags = MouseFlags.Button1Pressed } });
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = checkOrigin.X + 2, Y = checkOrigin.Y + 1, Flags = MouseFlags.Button1Clicked } });
                });
                if (result != "\u0001NAV:2/5/7") throw new Exception("A Hygiene Scanner check must be clickable through the cascading menus.");

                result = Read(selection, () =>
                {
                    var input = (TextField)Field("input");
                    input.Text = "preserved";
                    type.GetMethod("RequestNavigation", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, new object[] { "2/2/3" });
                    if ((bool)Field("waiting")) throw new Exception("Menu navigation must leave the active view immediately.");
                });
                if (result != "\u0001NAV:2/2/3") throw new Exception("Direct navigation must return the selected report route.");

                result = Read(selection, () =>
                {
                    var bar = (MenuBar)Field("menuBar");
                    type.GetField("menuPage", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(session, 0);
                    type.GetMethod("UpdateMenuBar", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    var origin = ScreenOrigin(bar);
                    var processMouse = typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X + 2, Y = origin.Y, Flags = MouseFlags.Button1Pressed } });
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X + 2, Y = origin.Y, Flags = MouseFlags.Button1Clicked } });
                });
                if (result != "\u0001NAV:MAIN") throw new Exception("A menu click must immediately reach the Main Menu.");

                result = Read(selection, () =>
                {
                    var bar = (MenuBar)Field("menuBar");
                    type.GetField("menuPage", BindingFlags.NonPublic | BindingFlags.Instance).SetValue(session, 0);
                    type.GetMethod("UpdateMenuBar", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    var items = (MenuBarItem[])type.GetMethod("NavigationItems", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    var search = items.Single(item => item.Title.ToString() == "Search");
                    if (search.Children != null && search.Children.Length > 0)
                        throw new Exception("Search must not open a submenu.");
                    search.Action();
                });
                if (result != "\u0001NAV:1") throw new Exception("The Search menu-bar item must immediately open the category view.");

                result = Read(selection, () =>
                {
                    var bar = (MenuBar)Field("menuBar");
                    var pageField = type.GetField("menuPage", BindingFlags.NonPublic | BindingFlags.Instance);
                    var update = type.GetMethod("UpdateMenuBar", BindingFlags.NonPublic | BindingFlags.Instance);
                    int page = 0;
                    while (!bar.Menus.Any(item => item.Title.ToString().TrimEnd() == "Reports"))
                    {
                        pageField.SetValue(session, ++page);
                        update.Invoke(session, null);
                    }
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    int index = Array.FindIndex(bar.Menus, item => item.Title.ToString().TrimEnd() == "Reports");
                    int x = bar.Menus.Take(index).Sum(item => item.Title.ToString().Length + 2) + 1;
                    var origin = ScreenOrigin(bar);
                    var processMouse = typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X + x, Y = origin.Y, Flags = MouseFlags.Button1Pressed } });
                    if (!bar.IsMenuOpen) throw new Exception("Reports must open its submenu from an active workflow.");
                    for (int i = 0; i < 5; i++) driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    driver.SendKeys('\0', ConsoleKey.RightArrow, false, false, false);
                    for (int i = 0; i < 2; i++) driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    driver.SendKeys('\0', ConsoleKey.RightArrow, false, false, false);
                    for (int i = 0; i < 9; i++) driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    Application.Refresh();
                    if (!Displayed("Policies without descriptions"))
                        throw new Exception("The last Hygiene Scanner check must remain visible and reachable.");
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                });
                if (result != "\u0001NAV:2/5/16") throw new Exception("A Hygiene Scanner check must navigate immediately.");

                result = Read(selection, () =>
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
                    if (!Painted(" Number ", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value))
                        throw new Exception("Native table headers must include readable horizontal padding.");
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
                    driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                    var popup = (FrameView)Field("recordDetailsPopup");
                    if (popup == null)
                        throw new Exception("SPACE must open details for a selected record in any native data table.");
                    type.GetMethod("RequestNavigation", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, new object[] { "MAIN" });
                    if (!(bool)Field("waiting") || ((MenuBar)Field("menuBar")).Enabled)
                        throw new Exception("Record details must continue to block menu navigation while open.");
                    var detailsView = Descendants(popup).OfType<TextView>().Single();
                    var details = detailsView.Text.ToString().Replace("\r\n", "\n").Replace("\r", "\n");
                    if (!details.Contains("Number:\n2") || !details.Contains("Name:\nTest device 2") ||
                        !details.Contains("State:\ncompliant") ||
                        !Descendants((Window)Field("window")).OfType<Label>().Any(label => label.Text.ToString().Contains("SPACE")))
                        throw new Exception("Record details must include all selected-row fields and SPACE must be shown in the footer tips.");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    var copy = detailsView.ContextMenu.MenuItems.Children[0];
                    if (copy.CanExecute()) throw new Exception("Copy must be disabled when no popup text is selected.");
                    var textOrigin = ScreenOrigin(detailsView);
                    var processMouse = typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = textOrigin.X, Y = textOrigin.Y, Flags = MouseFlags.Button1Pressed } });
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = textOrigin.X + 6, Y = textOrigin.Y, Flags = MouseFlags.Button1Pressed | MouseFlags.ReportMousePosition } });
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = textOrigin.X + 6, Y = textOrigin.Y, Flags = MouseFlags.Button1Released } });
                    if (detailsView.SelectedText.ToString() != "Number")
                        throw new Exception("Mouse drag must select popup text; selected: " + detailsView.SelectedText.ToString());
                    window.Redraw(window.Bounds);
                    if (driver.Contents[textOrigin.Y, textOrigin.X, 1] == detailsView.ColorScheme.Normal.Value)
                        throw new Exception("Selected popup text must be visibly highlighted.");
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = textOrigin.X + 6, Y = textOrigin.Y, Flags = MouseFlags.Button3Clicked } });
                    if (!ContextMenu.IsShow) throw new Exception("Right-click must open the text context menu.");
                    if (!copy.CanExecute()) throw new Exception("Copy must be enabled for selected popup text.");
                    var clipboard = (MemoryClipboard)driver.Clipboard;
                    var clipboardMenu = Descendants(Application.Top).Single(view => view.GetType().Name == "Menu");
                    var menuOrigin = ScreenOrigin(clipboardMenu);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = menuOrigin.X + 2, Y = menuOrigin.Y + 1, Flags = MouseFlags.Button1Pressed } });
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = menuOrigin.X + 2, Y = menuOrigin.Y + 1, Flags = MouseFlags.Button1Clicked } });
                    Application.MainLoop.MainIteration();
                    if (clipboard.Value != "Number" ||
                        ContextMenu.IsShow || !Descendants(popup).OfType<Label>().Any(label => label.Text.ToString() == "Copied selection."))
                        throw new Exception(String.Format("Copy must put the selected popup text on the clipboard and report success: value={0}, menu={1}, hint={2}.",
                            clipboard.Value, ContextMenu.IsShow, ((Label)Field("recordDetailsCopyHint")).Text));
                    clipboard.IsSupported = false;
                    copy.Action();
                    if (clipboard.Value != "Number" ||
                        !Descendants(popup).OfType<Label>().Any(label => label.Text.ToString() == "Copy failed: clipboard unavailable."))
                        throw new Exception("Clipboard failures must be reported without claiming success.");
                    clipboard.IsSupported = true;
                    detailsView.ContextMenu.MenuItems.Children[1].Action();
                    if (detailsView.SelectedText.ToString().Replace("\r\n", "\n") != details)
                        throw new Exception("Select all must select the complete popup text.");
                    driver.SendKeys('\0', ConsoleKey.PageDown, false, false, false);
                    details = detailsView.Text.ToString().Replace("\r\n", "\n").Replace("\r", "\n");
                    if (table.SelectedRow != 2 || !details.Contains("Name:\nTest device 3") ||
                        !details.Contains("State:\npending") ||
                        copy.CanExecute() ||
                        !Descendants(popup).OfType<Label>().Any(label => label.Text.ToString() == "Drag to select | Right-click: copy"))
                        throw new Exception("Page Down must browse to the next record without closing the details overlay.");
                    driver.SendKeys('\0', ConsoleKey.PageUp, false, false, false);
                    details = detailsView.Text.ToString().Replace("\r\n", "\n").Replace("\r", "\n");
                    if (table.SelectedRow != 1 || !details.Contains("Name:\nTest device 2"))
                        throw new Exception("Page Up must browse to the previous record without closing the details overlay.");
                    driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                    if (Field("recordDetailsPopup") != null || !table.HasFocus)
                        throw new Exception("SPACE must close record details and restore table focus.");
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                });
                if (result != "2") throw new Exception("Native table Enter must select the highlighted source row.");

                var rowActivationScreen = Activator.CreateInstance(selection.GetType());
                foreach (var field in selection.GetType().GetFields()) field.SetValue(rowActivationScreen, field.GetValue(selection));
                rowActivationScreen.GetType().GetField("View").SetValue(rowActivationScreen, "Reports -> Devices -> OS Versions -> Windows");
                rowActivationScreen.GetType().GetField("SingleKey").SetValue(rowActivationScreen, true);
                var rowGridType = type.Assembly.GetType(type.Namespace + ".Grid", true);
                var rowGrid = Activator.CreateInstance(rowGridType);
                rowGridType.GetField("Title").SetValue(rowGrid, "Windows (2)");
                rowGridType.GetField("ActivateEnter").SetValue(rowGrid, true);
                var rowData = new DataTable();
                rowData.Columns.Add("Version", typeof(string));
                rowData.Columns.Add("Devices", typeof(string));
                rowData.Rows.Add("Windows 10", "2");
                rowData.Rows.Add("Windows 11", "3");
                rowGridType.GetField("Data").SetValue(rowGrid, rowData);
                var rowGrids = Array.CreateInstance(rowGridType, 1);
                rowGrids.SetValue(rowGrid, 0);
                rowActivationScreen.GetType().GetField("Grids").SetValue(rowActivationScreen, rowGrids);
                result = Read(rowActivationScreen, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    table.SetFocus();
                    table.SelectedRow = 1;
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                });
                var encodedVersion = Convert.ToBase64String(System.Text.Encoding.UTF8.GetBytes("Windows 11"));
                if (result != "\u0002ROW:0:" + encodedVersion)
                    throw new Exception("ENTER on an opted-in report row must return its selected label and table index.");

                var originalSelectionTheme = selection.GetType().GetField("Theme").GetValue(selection);
                foreach (var theme in new[] { "Transylvania", "Old-School", "Dracula", "Gray-ish", "Monokai", "Redmondish" })
                {
                    selection.GetType().GetField("Theme").SetValue(selection, theme);
                    result = Read(selection, () =>
                    {
                        var window = (Window)Field("window");
                        var tabs = (TabView)Field("tabs");
                        var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                        table.SetFocus();
                        window.LayoutSubviews();
                        window.Redraw(window.Bounds);
                        var before = (int[,,])driver.Contents.Clone();

                        driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                        var popup = (FrameView)Field("recordDetailsPopup");
                        var backdrop = (View)Field("recordDetailsBackdrop");
                        if (popup == null || backdrop == null) throw new Exception("Record details must have a dimmed backdrop.");
                        window.LayoutSubviews();
                        window.Redraw(window.Bounds);
                        var popupOrigin = ScreenOrigin(popup);
                        var backdropOrigin = ScreenOrigin(backdrop);
                        var background = theme == "Old-School" ? Color.Blue :
                            theme == "Redmondish" ? Color.White : theme == "Gray-ish" ? Color.DarkGray : Color.Black;
                        var dimForeground = theme == "Gray-ish" ? Color.Black : Color.DarkGray;
                        int dim = driver.MakeAttribute(dimForeground, background).Value;
                        int sampleX = -1, sampleY = -1;
                        for (int y = backdropOrigin.Y; y < backdropOrigin.Y + backdrop.Bounds.Height && sampleX < 0; y++)
                            for (int x = backdropOrigin.X; x < backdropOrigin.X + backdrop.Bounds.Width; x++)
                            {
                                bool covered = x >= popupOrigin.X && x < popupOrigin.X + popup.Frame.Width &&
                                    y >= popupOrigin.Y && y < popupOrigin.Y + popup.Frame.Height;
                                if (!covered && y >= 0 && y < before.GetLength(0) && x >= 0 && x < before.GetLength(1) &&
                                    before[y, x, 0] > ' ' && before[y, x, 1] != dim &&
                                    driver.Contents[y, x, 0] == before[y, x, 0] && driver.Contents[y, x, 1] == dim)
                                {
                                    sampleX = x;
                                    sampleY = y;
                                    break;
                                }
                            }
                        if (sampleX < 0) throw new Exception("The visible background must be dimmed without hiding its text in " + theme + ".");
                        var text = Descendants(popup).OfType<TextView>().Single();
                        if (text.ColorScheme.Normal.Foreground == Color.DarkGray ||
                            !Painted("Name:", text.ColorScheme.Normal.Value))
                            throw new Exception("The details popup must retain its normal foreground in " + theme + ".");
                        driver.SendKeys('\0', ConsoleKey.PageDown, false, false, false);
                        window.Redraw(window.Bounds);
                        if (driver.Contents[sampleY, sampleX, 1] != dim)
                            throw new Exception("The background must remain dimmed while browsing details in " + theme + ".");
                        if (theme == "Redmondish") driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                        else driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                        window.Redraw(window.Bounds);
                        if (Field("recordDetailsBackdrop") != null || !table.HasFocus ||
                            driver.Contents[sampleY, sampleX, 0] != before[sampleY, sampleX, 0] ||
                            driver.Contents[sampleY, sampleX, 1] != before[sampleY, sampleX, 1])
                            throw new Exception("Closing details must restore the background and table focus in " + theme + ".");
                        table.SetSelection(table.SelectedColumn, 1, false);
                        driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                    });
                    if (result != "ESC") throw new Exception("Closing details must preserve normal navigation.");
                }
                selection.GetType().GetField("Theme").SetValue(selection, originalSelectionTheme);

                foreach (int rowCount in new[] { 0, 1, 80 })
                {
                    var model = Activator.CreateInstance(selection.GetType());
                    foreach (var field in selection.GetType().GetFields()) field.SetValue(model, field.GetValue(selection));
                    model.GetType().GetField("View").SetValue(model, "Table bottom test " + rowCount);
                    var fixtureGrids = (Array)selection.GetType().GetField("Grids").GetValue(selection);
                    var originalGrid = fixtureGrids.GetValue(0);
                    var grid = Activator.CreateInstance(originalGrid.GetType());
                    foreach (var field in originalGrid.GetType().GetFields()) field.SetValue(grid, field.GetValue(originalGrid));
                    var data = ((System.Data.DataTable)originalGrid.GetType().GetField("Data").GetValue(originalGrid)).Clone();
                    for (int i = 0; i < rowCount; i++) data.Rows.Add(data.NewRow());
                    grid.GetType().GetField("Data").SetValue(grid, data);
                    var grids = Array.CreateInstance(grid.GetType(), 1);
                    grids.SetValue(grid, 0);
                    model.GetType().GetField("Grids").SetValue(model, grids);
                    result = Read(model, () =>
                    {
                        var tabs = (TabView)Field("tabs");
                        var tab = tabs.Tabs.Single(t => t.View.Subviews.OfType<TableView>().Any());
                        tabs.SelectedTab = tab;
                        var table = tab.View.Subviews.OfType<TableView>().Single();
                        var line = tab.View.Subviews.Single(view => view.GetType().Name == "GridBottomLine");
                        var window = (Window)Field("window");
                        window.LayoutSubviews();
                        window.Redraw(window.Bounds);
                        window.LayoutSubviews();
                        window.Redraw(window.Bounds);
                        int expected = table.Frame.Y + table.Bounds.Height;
                        if (rowCount == 0)
                            expected = table.Frame.Y + (table.Style.ShowHorizontalHeaderOverline ? 1 : 0) + 1 +
                                (table.Style.ShowHorizontalHeaderUnderline ? 1 : 0);
                        else if (rowCount == 1)
                            expected = table.Frame.Y + table.CellToScreen(0, 0).Value.Y + 1;
                        var origin = ScreenOrigin(line);
                        if (line.Frame.Y != expected ||
                            driver.Contents[origin.Y, origin.X + 1, 0] != driver.HLine.Value ||
                            driver.Contents[origin.Y, origin.X + 1, 1] != driver.MakeAttribute(Color.Gray, Color.Black).Value)
                            throw new Exception("Tables must render a gray bottom rule immediately after visible rows or at the viewport edge.");
                        if (rowCount == 80)
                        {
                            table.SetSelection(0, rowCount - 1, false);
                            table.EnsureSelectedCellIsVisible();
                            window.LayoutSubviews();
                            window.Redraw(window.Bounds);
                            window.LayoutSubviews();
                            window.Redraw(window.Bounds);
                            var last = table.CellToScreen(0, rowCount - 1);
                            if (last == null || line.Frame.Y != table.Frame.Y + last.Value.Y + 1)
                                throw new Exception("The bottom rule must follow the final row after scrolling.");
                            var originalFrame = window.Frame;
                            window.Frame = new Rect(0, 0, 64, 18);
                            window.LayoutSubviews();
                            type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                            table.EnsureSelectedCellIsVisible();
                            window.LayoutSubviews();
                            window.Redraw(window.Bounds);
                            window.LayoutSubviews();
                            window.Redraw(window.Bounds);
                            last = table.CellToScreen(0, rowCount - 1);
                            if (last == null || line.Frame.Y != table.Frame.Y + last.Value.Y + 1)
                                throw new Exception("The bottom rule must follow the final row after resizing.");
                            window.Frame = originalFrame;
                            window.LayoutSubviews();
                            type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                        }
                        driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                    });
                    if (result != "ESC") throw new Exception("Table bottom rule must not affect navigation.");
                }

                result = Read(menu, () =>
                {
                    var window = (Window)Field("window");
                    var tabs = (TabView)Field("tabs");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    if (((View)Field("actions")).Visible || ((View)Field("body")).Frame.Width < window.Bounds.Width - 2)
                        throw new Exception(String.Format("Main menu must hide the sidebar and use the full content width: visible={0}, body={1}, window={2}.", ((View)Field("actions")).Visible, ((View)Field("body")).Frame.Width, window.Bounds.Width));
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    table.SetFocus();
                    var selected = driver.MakeAttribute(Color.Black, Color.White).Value;
                    if (!Painted("[1]", selected) || !Painted("Search", selected) ||
                        Painted("[2]", selected) ||
                        !Painted("[2]", driver.MakeAttribute(Color.BrightMagenta, Color.Black).Value) ||
                        !Painted(" to exit", driver.MakeAttribute(Color.White, Color.Black).Value) ||
                        Painted("[ESC]", driver.MakeAttribute(Color.BrightMagenta, Color.Black).Value))
                        throw new Exception("The main menu must highlight the entire selected row and omit a return action.");
                    driver.SendKeys('\0', ConsoleKey.F1, false, false, false);
                    var help = (FrameView)Field("menuHelpPopup");
                    if (help == null || !Descendants(help).OfType<TextView>().Single().Text.ToString().Contains("selected workflow"))
                        throw new Exception("F1 must show local help for the selected menu action.");
                    driver.SendKeys('2', ConsoleKey.D2, false, false, false);
                    if (!(bool)Field("waiting") || Field("menuHelpPopup") == null)
                        throw new Exception("Menu shortcuts must not activate actions while help is open.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                    if (Field("menuHelpPopup") != null || !table.HasFocus || table.SelectedRow != 0)
                        throw new Exception("Closing help must restore menu focus and selection without invoking the action.");
                    if (Field("menuBar") == null || !((MenuBar)Field("menuBar")).Enabled)
                        throw new Exception("Closing help must restore the menu bar.");
                    driver.SendKeys('\0', ConsoleKey.F1, false, false, false);
                    var originalFrame = window.Frame;
                    window.Frame = new Rect(0, 0, originalFrame.Width, 9);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    if (Field("menuHelpPopup") != null || !((View)Field("sizeWarning")).Visible)
                        throw new Exception("An undersized terminal must replace menu help with the size warning.");
                    window.Frame = originalFrame;
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    if (((View)Field("sizeWarning")).Visible || table.SelectedRow != 0 ||
                        Field("menuBar") == null || !((MenuBar)Field("menuBar")).Enabled)
                        throw new Exception("Restoring the terminal must retain the menu selection.");
                    driver.SendKeys('\0', ConsoleKey.UpArrow, false, false, false);
                    if (table.SelectedRow != 4) throw new Exception("Main menu Up must wrap to the last visible action.");
                    driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    if (table.SelectedRow != 0) throw new Exception("Main menu Down must wrap to the first action.");
                    driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                    window.Redraw(window.Bounds);
                    if (table.SelectedRow != 2 || !Painted("[2]", selected) || Painted("[1]", selected))
                        throw new Exception(String.Format("Main-menu navigation must skip spacers and highlight the next action (row={0}, second={1}, first={2}).",
                            table.SelectedRow, Painted("[2]", selected), Painted("[1]", selected)));
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                });
                if (result != "2") throw new Exception("Main menu keys must reach the workflow.");

                result = Read(healthAlertMenu, () =>
                {
                    var window = (Window)Field("window");
                    var tabs = (TabView)Field("tabs");
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    table.SetFocus();
                    table.SetSelection(0, 0, false);
                    driver.SendKeys('\0', ConsoleKey.F1, false, false, false);
                    var localHelp = Descendants((FrameView)Field("menuHelpPopup")).OfType<TextView>().Single().Text.ToString();
                    if (!localHelp.Contains("No authentication") || localHelp.Contains("Graph scopes:"))
                        throw new Exception("Help for a local action must omit Graph scope details.");
                    driver.SendKeys('\0', ConsoleKey.F1, false, false, false);
                    if (Field("menuHelpPopup") != null) throw new Exception("F1 must close menu help.");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    if (!PaintedWithForeground("Contoso", Color.BrightRed))
                        throw new Exception("The affected tenant must be rendered in red.");
                    table.SetSelection(0, 1, false);
                    table.SetNeedsDisplay();
                    window.Redraw(window.Bounds);
                    if (!PaintedWithForeground("Contoso", Color.BrightRed))
                        throw new Exception("The tenant health indicator must remain red when a menu option is selected.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("The health-alert menu must retain normal menu navigation.");
                foreach (var healthTheme in new[] { "Transylvania", "Old-School", "Dracula", "Gray-ish", "Monokai", "Redmondish" })
                {
                    healthAlertMenu.GetType().GetField("Theme").SetValue(healthAlertMenu, healthTheme);
                    result = Read(healthAlertMenu, () =>
                    {
                        var window = (Window)Field("window");
                        window.Redraw(window.Bounds);
                        if (!PaintedWithForeground("Contoso", Color.BrightRed))
                            throw new Exception("Tenant health must remain red in " + healthTheme + ".");
                        driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                    });
                    if (result != "ESC") throw new Exception("Health screen must remain navigable in every theme.");
                    healthAlertMenu.GetType().GetField("TenantHasHealthIssues").SetValue(healthAlertMenu, false);
                    result = Read(healthAlertMenu, () =>
                    {
                        var window = (Window)Field("window");
                        window.Redraw(window.Bounds);
                        var identity = healthTheme == "Dracula" || healthTheme == "Monokai" ? Color.Cyan :
                            healthTheme == "Gray-ish" ? Color.BrightYellow :
                            healthTheme == "Redmondish" ? Color.BrightBlue : Color.BrightCyan;
                        if (!PaintedWithForeground("Contoso", identity))
                            throw new Exception("A tenant without known health issues must use the identity color in " + healthTheme + ".");
                        driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                    });
                    if (result != "ESC") throw new Exception("Healthy tenant screen must remain navigable in every theme.");
                    healthAlertMenu.GetType().GetField("TenantHasHealthIssues").SetValue(healthAlertMenu, true);
                }

                foreach (var fixedCountScreen in fixedCountScreens)
                {
                    var grids = (Array)fixedCountScreen.GetType().GetField("Grids").GetValue(fixedCountScreen);
                    var expectedTitles = grids.Cast<object>().Select(grid => (string)grid.GetType().GetField("Title").GetValue(grid)).ToArray();
                    result = Read(fixedCountScreen, () =>
                    {
                        var tabs = (TabView)Field("tabs");
                        var filter = (TextField)Field("filterInput");
                        foreach (var text in new[] { "", "no matching rows", "" })
                        {
                            filter.Text = text;
                            FlushFilter();
                            var titles = tabs.Tabs.Select(tab => tab.Text.ToString().Trim()).ToArray();
                            if (!expectedTitles.SequenceEqual(titles))
                                throw new Exception("Platform totals must remain unchanged when summary rows are filtered or restored.");
                        }
                        driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                    });
                    if (result != "ESC") throw new Exception("Filtered platform reports must remain navigable.");
                }

                var settingsGrids = (Array)settings.GetType().GetField("Grids").GetValue(settings);
                var themeData = (System.Data.DataTable)settingsGrids.GetValue(0).GetType().GetField("Data").GetValue(settingsGrids.GetValue(0));
                var preferenceData = (System.Data.DataTable)settingsGrids.GetValue(1).GetType().GetField("Data").GetValue(settingsGrids.GetValue(1));
                foreach (var theme in new[] { "Transylvania", "Old-School", "Dracula", "Gray-ish", "Monokai", "Redmondish" })
                {
                    settings.GetType().GetField("Theme").SetValue(settings, theme);
                    foreach (System.Data.DataRow row in themeData.Rows) row["Active"] = (string)row["Theme"] == theme ? "Yes" : "";
                    result = Read(settings, () =>
                    {
                        var window = (Window)Field("window");
                        var tabs = (TabView)Field("tabs");
                        var themeChecks = tabs.Tabs.First().View.Subviews.OfType<CheckBox>().ToArray();
                        window.LayoutSubviews();
                        window.Redraw(window.Bounds);
                        var background = theme == "Old-School" ? Color.Blue :
                            theme == "Redmondish" ? Color.White : theme == "Gray-ish" ? Color.DarkGray : Color.Black;
                        var darkTheme = theme == "Dracula" || theme == "Monokai";
                        var redmondish = theme == "Redmondish";
                        var foreground = theme == "Gray-ish" ? Color.Black : darkTheme || redmondish ? Color.DarkGray : Color.Gray;
                        if (window.ColorScheme.Normal.Background != background ||
                            window.ColorScheme.Normal.Foreground != foreground ||
                            themeChecks.Length != themeData.Rows.Count ||
                            themeChecks.Count(check => check.Checked) != 1 ||
                            !themeChecks[Array.FindIndex(themeData.Rows.Cast<System.Data.DataRow>().ToArray(), row => (string)row["Theme"] == theme)].Checked)
                            throw new Exception("Theme checkboxes must display exactly the active theme using its palette.");
                        var paletteType = sessionType.Assembly.GetType(sessionType.Namespace + ".ThemePalette", true);
                        var foregroundMethod = paletteType.GetMethod("Foreground", BindingFlags.Public | BindingFlags.Static);
                        if (theme == "Gray-ish")
                        {
                            var paletteBackground = (Color)paletteType.GetProperty("Background").GetValue(null, null);
                            var themeSelection = (Terminal.Gui.Attribute)paletteType.GetProperty("Selection").GetValue(null, null);
                            var inputColors = (ColorScheme)sessionType.GetMethod("InputColors", BindingFlags.NonPublic | BindingFlags.Static)
                                .Invoke(null, null);
                            var standardColors = (ColorScheme)sessionType.GetMethod("ColorsFor", BindingFlags.NonPublic | BindingFlags.Static)
                                .Invoke(null, new object[] { Color.White });
                            var grayColors = (ColorScheme)sessionType.GetMethod("GrayColors", BindingFlags.NonPublic | BindingFlags.Static)
                                .Invoke(null, null);
                            if (paletteBackground != Color.DarkGray ||
                                themeSelection.Value != driver.MakeAttribute(Color.Black, Color.Gray).Value ||
                                inputColors.Focus.Background != Color.BrightYellow ||
                                standardColors.Focus.Foreground != Color.BrightYellow ||
                                grayColors.Focus.Foreground != Color.BrightYellow ||
                                (Color)foregroundMethod.Invoke(null, new object[] { Color.White }) != Color.Black ||
                                (Color)foregroundMethod.Invoke(null, new object[] { Color.Gray }) != Color.Black ||
                                (Color)foregroundMethod.Invoke(null, new object[] { Color.BrightCyan }) != Color.BrightYellow ||
                                (Color)foregroundMethod.Invoke(null, new object[] { Color.BrightMagenta }) != Color.BrightYellow ||
                                (Color)foregroundMethod.Invoke(null, new object[] { Color.BrightRed }) != Color.White)
                                throw new Exception("Gray-ish must use its requested canvas, text, focus, selection, and missing-color palette.");
                        }
                        var bar = (MenuBar)Field("menuBar");
                        var barOrigin = ScreenOrigin(bar);
                        int separatorColor = driver.MakeAttribute((Color)foregroundMethod.Invoke(null, new object[] { Color.Gray }), background).Value;
                        int navigationColor = driver.MakeAttribute((Color)foregroundMethod.Invoke(null, new object[] { Color.BrightCyan }), background).Value;
                        int offset = 0;
                        for (int i = 0; i < bar.Menus.Length - 1; i++)
                        {
                            offset += bar.Menus[i].Title.ToString().Length + 2;
                            if (!PaintedAt(barOrigin.X + offset - 1, barOrigin.Y, "|", separatorColor))
                                throw new Exception("Menu items must have theme-colored separators in " + theme + ".");
                        }
                        int firstNavigationOffset = bar.Menus[0].Title.ToString().Length + 2;
                        if (!PaintedAt(barOrigin.X + firstNavigationOffset + 1, barOrigin.Y, bar.Menus[1].Title.ToString().TrimEnd(), navigationColor))
                            throw new Exception("Menu labels must use the theme's navigation color in " + theme + ".");
                        if (theme == "Monokai" &&
                            ((Color)foregroundMethod.Invoke(null, new object[] { Color.BrightMagenta }) != Color.Blue ||
                                (Color)foregroundMethod.Invoke(null, new object[] { Color.BrightBlue }) != Color.Magenta))
                            throw new Exception("Monokai action and purple accents must use its orange and purple ANSI slots.");
                        if (redmondish &&
                            ((Color)foregroundMethod.Invoke(null, new object[] { Color.White }) != Color.Black ||
                                (Color)foregroundMethod.Invoke(null, new object[] { Color.BrightCyan }) != Color.BrightBlue ||
                                (Color)foregroundMethod.Invoke(null, new object[] { Color.BrightMagenta }) != Color.Blue))
                            throw new Exception("Redmondish must use black text and blue variants for UI highlights.");
                        themeChecks[0].SetFocus();
                        driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                    });
                    if (result != "1") throw new Exception("Selecting a theme must return its existing action number.");
                }
                result = Read(settings, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    tabs.SelectedTab = tabs.Tabs.ElementAt(1);
                    var checkBox = tabs.SelectedTab.View.Subviews.OfType<CheckBox>().Single();
                    if (checkBox.Checked) throw new Exception("The preference checkbox must reflect its saved off state.");
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    var origin = ScreenOrigin(checkBox);
                    if (checkBox.Frame.X != 1 || driver.Contents[origin.Y, origin.X - 1, 0] != ' ' ||
                        driver.Contents[origin.Y, origin.X, 0] != '[' || driver.Contents[origin.Y, origin.X + 2, 0] != ']' ||
                        !Displayed(Convert.ToString(preferenceData.Rows[0]["Preference"])))
                        throw new Exception("Preferences must have a leading space and an outlined checkbox.");
                    checkBox.SetFocus();
                    driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                });
                if (result != "7") throw new Exception("Toggling the preference must return its existing action number.");
                preferenceData.Rows[0]["Value"] = "On";
                result = Read(settings, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    if (tabs.SelectedTab != tabs.Tabs.ElementAt(1)) throw new Exception("Settings must restore the active tab.");
                    var checkBox = tabs.SelectedTab.View.Subviews.OfType<CheckBox>().Single();
                    if (!checkBox.Checked) throw new Exception("The rebuilt preference checkbox must reflect its saved on state.");
                    ((Window)Field("window")).Redraw(((Window)Field("window")).Bounds);
                    var origin = ScreenOrigin(checkBox);
                    if (driver.Contents[origin.Y, origin.X, 0] != '[' || driver.Contents[origin.Y, origin.X + 1, 0] != 'x' ||
                        driver.Contents[origin.Y, origin.X + 2, 0] != ']')
                        throw new Exception("Enabled preferences must retain their checkbox outline.");
                    typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic)
                        .Invoke(null, new object[] { new MouseEvent { X = origin.X, Y = origin.Y, Flags = MouseFlags.Button1Clicked } });
                });
                if (result != "7") throw new Exception("Clicking the preference must return its existing action number.");
                settings.GetType().GetField("SelectedTab").SetValue(settings, "Notifications");
                result = Read(settings, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var notificationChecks = tabs.SelectedTab.View.Subviews.OfType<CheckBox>().ToArray();
                    if (notificationChecks.Length != 4 || !notificationChecks[0].Checked || notificationChecks[1].Checked ||
                        !notificationChecks[2].Checked || notificationChecks[3].Enabled)
                        throw new Exception("Notification checkboxes must reflect saved states and disable unavailable options.");
                    var checkBox = notificationChecks[0];
                    checkBox.SetFocus();
                    driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                });
                if (result != "8") throw new Exception("Toggling notifications must return its existing action number.");
                settings.GetType().GetField("SelectedTab").SetValue(settings, "Themes");
                result = Read(settings, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var checkBox = tabs.SelectedTab.View.Subviews.OfType<CheckBox>().ElementAt(2);
                    var origin = ScreenOrigin(checkBox);
                    var processMouse = typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic);
                    processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X, Y = origin.Y, Flags = MouseFlags.Button1Clicked } });
                });
                if (result != "3") throw new Exception("Clicking a theme must return the selected theme's action number.");
                result = Read(settings, () =>
                {
                    var window = (Window)Field("window");
                    var tabs = (TabView)Field("tabs");
                    var originalFrame = window.Frame;
                    window.Frame = new Rect(0, 0, 56, 12);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    var themeCheck = tabs.SelectedTab.View.Subviews.OfType<CheckBox>().First();
                    if (themeCheck.Frame.Height < 1 || !themeCheck.Visible)
                        throw new Exception("Theme checkboxes must remain usable at the minimum terminal size.");
                    var lastTheme = tabs.SelectedTab.View.Subviews.OfType<CheckBox>().Last();
                    lastTheme.SetFocus();
                    window.Redraw(window.Bounds);
                    var lastThemeOrigin = ScreenOrigin(lastTheme);
                    var bodyOrigin = ScreenOrigin((View)Field("body"));
                    if (!lastTheme.HasFocus || lastThemeOrigin.Y >= bodyOrigin.Y + ((View)Field("body")).Bounds.Height)
                        throw new Exception("All theme checkboxes must remain reachable and visible at the minimum terminal size.");
                    tabs.Subviews[0].SetFocus();
                    driver.SendKeys('\0', ConsoleKey.RightArrow, false, false, false);
                    if (tabs.SelectedTab != tabs.Tabs.ElementAt(1))
                        throw new Exception("The Settings tabs must remain keyboard navigable.");
                    driver.SendKeys('\t', ConsoleKey.Tab, false, false, false);
                    var checkBox = tabs.SelectedTab.View.Subviews.OfType<CheckBox>().Single();
                    if (!checkBox.HasFocus || checkBox.Frame.Height < 1)
                        throw new Exception("Tab must focus the visible preference checkbox at the minimum terminal size.");
                    window.Frame = originalFrame;
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                });
                if (result != "7") throw new Exception("Keyboard tab navigation must reach the preference action.");
                settings.GetType().GetField("SelectedTab").SetValue(settings, null);
                var selectionGrid = ((Array)selection.GetType().GetField("Grids").GetValue(selection)).GetValue(0);
                var searchTermsField = selectionGrid.GetType().GetField("SearchTerms");
                var searchWildcardField = selectionGrid.GetType().GetField("SearchWildcard");
                var selectionViewField = selection.GetType().GetField("View");
                var originalSelectionView = selectionViewField.GetValue(selection);
                var highlightData = (System.Data.DataTable)selectionGrid.GetType().GetField("Data").GetValue(selectionGrid);
                var originalName = highlightData.Rows[2]["Name"];
                highlightData.Rows[2]["Name"] = "\ud83d\ude00device and device";
                selectionViewField.SetValue(selection, "Devices -> Search highlighting");
                searchTermsField.SetValue(selectionGrid, new[] { "de*ce", "TEST" });
                searchWildcardField.SetValue(selectionGrid, true);
                foreach (string theme in new[] { "Old-School", "Transylvania" })
                {
                    selection.GetType().GetField("Theme").SetValue(selection, theme);
                    result = Read(selection, () =>
                    {
                        var window = (Window)Field("window");
                        var tabs = (TabView)Field("tabs");
                        var table = tabs.Tabs.SelectMany(tab => tab.View.Subviews).OfType<TableView>().Single();
                        table.SetSelection(1, 0, false);
                        table.SetFocus();
                        table.RowOffset = 0;
                        table.ColumnOffset = 0;
                        window.LayoutSubviews();
                        table.Redraw(table.Bounds);
                        var origin = ScreenOrigin(table);
                        var firstCell = table.CellToScreen(1, 0);
                        var secondCell = table.CellToScreen(1, 1);
                        var thirdCell = table.CellToScreen(1, 2);
                        if (!firstCell.HasValue || !secondCell.HasValue || !thirdCell.HasValue)
                            throw new Exception(String.Format("Search test rows must be visible: window {0}, table {1}, offset {2}.", window.Frame, table.Frame, table.RowOffset));
                        var first = firstCell.Value;
                        var second = secondCell.Value;
                        int highlight = driver.MakeAttribute(Color.Black, Color.BrightYellow).Value;
                        bool firstMatch = PaintedAt(origin.X + first.X + 6, origin.Y + first.Y, "device", highlight);
                        bool secondMatch = PaintedAt(origin.X + second.X + 6, origin.Y + second.Y, "device", highlight);
                        bool otherTerm = PaintedAt(origin.X + second.X + 1, origin.Y + second.Y, "Test", highlight);
                        bool unicodeMatch = PaintedAt(origin.X + thirdCell.Value.X + 3, origin.Y + thirdCell.Value.Y, "device", highlight);
                        if (theme == "Old-School" ? !(firstMatch && secondMatch && otherTerm && unicodeMatch) : firstMatch || secondMatch || otherTerm || unicodeMatch)
                            throw new Exception("Search terms must use the Old-School highlight, including selected rows, without changing other themes.");
                        driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                    });
                    if (result != "ESC") throw new Exception("Search highlighting must preserve navigation.");
                }
                result = Read(menu, () => driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false));
                if (result != "ESC") throw new Exception("Search highlighting must leave other views navigable.");
                searchTermsField.SetValue(selectionGrid, null);
                searchWildcardField.SetValue(selectionGrid, false);
                highlightData.Rows[2]["Name"] = originalName;
                selectionViewField.SetValue(selection, originalSelectionView);
                selection.GetType().GetField("Theme").SetValue(selection, "Transylvania");
                menu.GetType().GetField("Theme").SetValue(menu, "Dracula");
                result = Read(menu, () =>
                {
                    var window = (Window)Field("window");
                    var tabs = (TabView)Field("tabs");
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    table.SetSelection(0, 0, false);
                    window.LayoutSubviews();
                    table.SetNeedsDisplay();
                    table.Redraw(table.Bounds);
                    window.Redraw(window.Bounds);
                    int selected = driver.MakeAttribute(Color.White, Color.DarkGray).Value;
                    if (!Painted("[1]", selected) || !Painted("Search", selected))
                        throw new Exception("Dracula must highlight the entire selected menu row with a dark background.");
                    var cell = table.CellToScreen(0, table.SelectedRow).Value;
                    var origin = ScreenOrigin(table);
                    for (int x = 1; x < table.Bounds.Width - 1; x++)
                        if (driver.Contents[origin.Y + cell.Y, origin.X + x, 1] != selected)
                            throw new Exception("Dracula must extend the dark selection across the full menu row.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("The light-themed menu must retain navigation.");
                menu.GetType().GetField("Theme").SetValue(menu, "Default");
                result = Read(report, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var tab = tabs.Tabs.First();
                    if (tab.Text.ToString().Trim() != "Example report - Counts (1)" ||
                        !tab.View.Subviews.OfType<TableView>().Any() ||
                        !tab.View.Subviews.OfType<TextView>().Any(text => text.Text.ToString().Contains("Report warning")))
                        throw new Exception("Report notices must appear below their named table rather than in a separate tab.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Inline report details must retain navigation.");

                result = Read(catalog, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var window = (Window)Field("window");
                    var tab = tabs.Tabs.Last();
                    tabs.SelectedTab = tab;
                    var table = tab.View.Subviews.OfType<TableView>().Single();
                    table.SetFocus();
                    table.SetSelection(0, 0, false);
                    driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                    var popup = (FrameView)Field("recordDetailsPopup");
                    if (popup == null || !Descendants(window).Contains(popup))
                        throw new Exception("SPACE must open catalog row details as an overlay within the current terminal window.");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    var parent = popup.SuperView;
                    if (popup.Frame.Width < parent.Bounds.Width * 0.8 ||
                        popup.Frame.Height < parent.Bounds.Height * 0.8 ||
                        Math.Abs(popup.Frame.X - (parent.Bounds.Width - popup.Frame.Width) / 2) > 1 ||
                        Math.Abs(popup.Frame.Y - (parent.Bounds.Height - popup.Frame.Height) / 2) > 1)
                        throw new Exception("Catalog details must use most of the terminal and remain centered.");
                    var details = Descendants(popup).OfType<TextView>().Single().Text.ToString()
                        .Replace("\r\n", "\n").Replace("\r", "\n");
                    int documentationActions = Descendants(popup).OfType<Button>().Count();
                    if (!details.Contains("Name:\nSetting") || !details.Contains("Type:\nPolicy") ||
                        !details.Contains("Description:\nDetails") || !details.Contains("Id:\nsetting-id") ||
                        !details.Contains("https://learn.microsoft.com/") || documentationActions == 0)
                        throw new Exception("Catalog row details must display all fields and a clickable documentation action.");
                    driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                    if (Field("recordDetailsPopup") != null || !table.HasFocus)
                        throw new Exception("SPACE must close catalog row details and restore table focus.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Catalog row details must preserve normal view navigation.");

                foreach (var navigation in navigationScreens)
                {
                    var grids = (Array)navigation.GetType().GetField("Grids").GetValue(navigation);
                    var grid = grids.GetValue(0);
                    var keys = (string[])grid.GetType().GetField("MenuKeys").GetValue(grid);
                    int first = Array.FindIndex(keys, key => !String.IsNullOrWhiteSpace(key));
                    int second = Array.FindIndex(keys, first + 1, key => !String.IsNullOrWhiteSpace(key));
                    int last = Array.FindLastIndex(keys, key => !String.IsNullOrWhiteSpace(key));
                    result = Read(navigation, () =>
                    {
                        var tabs = (TabView)Field("tabs");
                        var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                        var window = (Window)Field("window");
                        var data = (DataTable)grid.GetType().GetField("Data").GetValue(grid);
                        string firstLabel = Convert.ToString(data.Rows[first]["Option"]);
                        string secondLabel = Convert.ToString(data.Rows[second]["Option"]);
                        string secondVisibleLabel = keys[second] == "A" ? "Second option" : secondLabel;
                        window.LayoutSubviews();
                        window.Redraw(window.Bounds);
                        int selected = driver.MakeAttribute(Color.Black, Color.White).Value;
                        if (!table.HasFocus || !table.FullRowSelect || table.SelectedRow != first ||
                            !Painted(firstLabel, selected))
                            throw new Exception("Menu selection must initially highlight the first action as a full row.");
                        if (data.Rows.Count == 12 && firstLabel == "Apps")
                        {
                            var lastMenuCell = table.CellToScreen(1, data.Rows.Count - 1);
                            if (lastMenuCell == null)
                                throw new Exception(String.Format("Every Global Search option must be visible without scrolling (rows={0}, table height={1}).",
                                    data.Rows.Count, table.Frame.Height));
                        }
                        if (keys[second] == "A" && !Painted("# Unused objects", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value))
                            throw new Exception("Hygiene section headings must remain visible and cyan.");
                        var cell = table.CellToScreen(0, first).Value;
                        var origin = ScreenOrigin(table);
                        int row = origin.Y + cell.Y;
                        for (int x = 1; x < table.Bounds.Width - 1; x++)
                            if (driver.Contents[row, origin.X + x, 1] != selected)
                                throw new Exception("The entire selected menu row must have a white background.");
                        driver.SendKeys('\0', ConsoleKey.UpArrow, false, false, false);
                        if (table.SelectedRow != last)
                            throw new Exception("Up must wrap to the last action, skipping headings and blank rows.");
                        driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                        if (table.SelectedRow != first)
                            throw new Exception("Down must wrap to the first action, skipping headings and blank rows.");
                        driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
                        window.Redraw(window.Bounds);
                        if (table.SelectedRow != second || !Painted(secondVisibleLabel, selected))
                            throw new Exception(String.Format("Menu navigation must skip headings and highlight the next action (selected={0}, expected={1}, label={2}, highlighted={3}).",
                                table.SelectedRow, second, secondVisibleLabel, Painted(secondVisibleLabel, selected)));
                        if (keys[second] == "A" &&
                            table.Style.GetOrCreateColumnStyle(table.Table.Columns["Option"]).MaxWidth <= 55)
                            throw new Exception("Long hygiene choices must remain available through horizontal scrolling.");
                        driver.SendKeys('\0', ConsoleKey.F1, false, false, false);
                        var help = (FrameView)Field("menuHelpPopup");
                        if (help == null || !Descendants(help).OfType<TextView>().Single().Text.ToString().Contains(secondLabel))
                            throw new Exception("Submenu help must follow the selected action.");
                        driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                        if (Field("menuHelpPopup") != null || table.SelectedRow != second)
                            throw new Exception("Closing submenu help must preserve the selected action.");
                        driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                    });
                    if (result != keys[second]) throw new Exception("Menu Enter must invoke the highlighted action.");
                }

                result = Read(navigationScreens.Last(), () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    var window = (Window)Field("window");
                    var originalFrame = window.Frame;
                    window.Frame = new Rect(0, 0, 64, 18);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    window.LayoutSubviews();
                    table.SetSelection(0, table.Table.Rows.Count - 1, false);
                    table.EnsureSelectedCellIsVisible();
                    window.Redraw(window.Bounds);
                    var cell = table.CellToScreen(0, table.SelectedRow);
                    if (cell == null) throw new Exception("The selected menu row must remain visible after resizing.");
                    var origin = ScreenOrigin(table);
                    int selected = driver.MakeAttribute(Color.Black, Color.White).Value;
                    for (int x = 1; x < table.Bounds.Width - 1; x++)
                        if (driver.Contents[origin.Y + cell.Value.Y, origin.X + x, 1] != selected)
                            throw new Exception("The full menu row must remain highlighted after resizing and scrolling.");
                    window.Frame = originalFrame;
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Resized menu navigation must remain available.");

                var hygieneGrids = (Array)navigationScreens.Last().GetType().GetField("Grids").GetValue(navigationScreens.Last());
                var hygieneKeys = (string[])hygieneGrids.GetValue(0).GetType().GetField("MenuKeys").GetValue(hygieneGrids.GetValue(0));
                if (Array.IndexOf(hygieneKeys, "M") >= 0)
                    throw new Exception("Hygiene must not expose a multiple-query action.");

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
                singleSelection.GetType().GetField("LiveFilter").SetValue(singleSelection, false);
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
                    var expectedTitle = " | INTUNER | " + selection.GetType().GetField("Header").GetValue(selection) + " | ";
                    if (window.Title.ToString() != expectedTitle ||
                        window.ColorScheme.Normal.Foreground != Color.Gray ||
                        window.ColorScheme.Focus.Foreground != Color.Gray ||
                        window.ColorScheme.Normal.Background != Color.Black)
                        throw new Exception("The native title and outer frame must use the requested styling.");
                    var origin = ScreenOrigin(window);
                    int titleX = origin.X + window.Bounds.Width - 2 - expectedTitle.Length;
                    int versionLabel = expectedTitle.IndexOf("Version: ", StringComparison.Ordinal);
                    int tenantLabel = expectedTitle.IndexOf("Tenant: ", StringComparison.Ordinal);
                    string versionValue = expectedTitle.Substring(versionLabel + 9, tenantLabel - versionLabel - 12);
                    string tenantValue = expectedTitle.Substring(tenantLabel + 8, expectedTitle.Length - tenantLabel - 11);
                    bool prefix = PaintedAt(titleX, origin.Y, " | ", driver.MakeAttribute(Color.White, Color.Black).Value);
                    bool app = PaintedAt(titleX + 3, origin.Y, "INTUNE", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value) &&
                        PaintedAt(titleX + 9, origin.Y, "R", driver.MakeAttribute(Color.BrightMagenta, Color.Black).Value);
                    bool versionLabelWhite = PaintedAt(titleX + versionLabel, origin.Y, "Version: ", driver.MakeAttribute(Color.White, Color.Black).Value);
                    bool versionValueCyan = PaintedAt(titleX + versionLabel + 9, origin.Y, versionValue, driver.MakeAttribute(Color.BrightCyan, Color.Black).Value);
                    bool tenantLabelWhite = PaintedAt(titleX + tenantLabel, origin.Y, "Tenant: ", driver.MakeAttribute(Color.White, Color.Black).Value);
                    bool tenantValueCyan = PaintedAt(titleX + tenantLabel + 8, origin.Y, tenantValue, driver.MakeAttribute(Color.BrightCyan, Color.Black).Value);
                    bool suffix = PaintedAt(titleX + expectedTitle.Length - 3, origin.Y, " | ", driver.MakeAttribute(Color.White, Color.Black).Value);
                    bool noDuplicate = driver.Contents[origin.Y, origin.X + 2, 0] == driver.HLine.Value;
                    if (!prefix || !app || !versionLabelWhite || !versionValueCyan || !tenantLabelWhite || !tenantValueCyan || !suffix || !noDuplicate)
                        throw new Exception(String.Format("The window header styling failed (prefix={0}, app={1}, versionLabel={2}, version={3}, tenantLabel={4}, tenant={5}, suffix={6}, noDuplicate={7}, title={8}).",
                            prefix, app, versionLabelWhite, versionValueCyan, tenantLabelWhite, tenantValueCyan, suffix, noDuplicate, expectedTitle));
                    if (!Painted("Results", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value) ||
                        !Painted("DEVICE DETAILS", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value))
                        throw new Exception("Selected and unselected tab names must be cyan.");
                    tabs.SelectedTab = tabs.Tabs.First();
                    tabs.SetNeedsDisplay();
                    window.Redraw(window.Bounds);
                    AssertTabBorders(tabs);
                    tabs.Subviews[0].SetFocus();
                    tabs.SelectedTab = tabs.Tabs.Skip(1).First();
                    tabs.SetNeedsDisplay();
                    window.Redraw(window.Bounds);
                    AssertTabBorders(tabs);
                    if (!Painted("DEVICE DETAILS", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value))
                        throw new Exception("The selected tab must remain cyan when the tab bar has focus.");
                    if (!Painted("VIEW: ", driver.MakeAttribute(Color.White, Color.Black).Value) ||
                        !Painted("Devices", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value) ||
                        !Painted(" > ", driver.MakeAttribute(Color.White, Color.Black).Value) ||
                        !Painted("Native test", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value))
                        throw new Exception("Breadcrumb labels must be cyan and separators white.");
                    if (((TextField)Field("input")).ColorScheme.Normal.Background != Color.White)
                        throw new Exception("The hostname input must have a light background.");
                    if (((Label)Field("activity")).ColorScheme.Normal.Foreground != Color.Gray)
                        throw new Exception("The completed-operation information must be gray.");
                    if (tabs.Tabs.Any(t => t.Text.ToString().Trim() == "Actions") || !((View)Field("actions")).Visible)
                        throw new Exception("Actions must remain in the sidebar without a separate tab.");
                    driver.SendKeys('S', ConsoleKey.S, false, false, false);
                    if (!(bool)Field("waiting")) throw new Exception("Replaced letter S must not trigger Sync.");
                    driver.SendKeys('1', ConsoleKey.D1, false, false, false);
                });
                if (result != "S") throw new Exception("Displayed action 1 must invoke Sync's existing S handler.");

                Exception tabRepaintFailure = null;
                result = Read(actions, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var window = (Window)Field("window");
                    tabs.SelectedTab = tabs.Tabs.First();
                    tabs.TabScrollOffset = 0;
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    var bar = tabs.Subviews[0];
                    int secondTabX = 2 + tabs.Tabs.First().Text.ToString().Length;
                    bar.MouseEvent(new MouseEvent { X = secondTabX, Y = 1, View = bar, Flags = MouseFlags.Button1Clicked });
                    Application.MainLoop.AddTimeout(TimeSpan.FromMilliseconds(150), timeoutLoop =>
                    {
                        try
                        {
                            if (tabs.SelectedTab != tabs.Tabs.Skip(1).First())
                                throw new Exception("Clicking a padded tab must select it.");
                            AssertTabBorders(tabs);
                        }
                        catch (Exception ex) { tabRepaintFailure = ex; }
                        driver.SendKeys('1', ConsoleKey.D1, false, false, false);
                        return false;
                    });
                });
                if (tabRepaintFailure != null) throw new Exception("Tab clicks must repaint the styled outlines.", tabRepaintFailure);
                if (result != "S") throw new Exception("Actions must remain usable after clicking tabs.");

                result = Read(actions, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    tabs.SelectedTab = tabs.Tabs.First();
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Tab selection must not change navigation.");
                result = Read(menu, () => driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false));
                if (result != "ESC") throw new Exception("The menu must remain navigable.");
                result = Read(actions, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    if (tabs.SelectedTab.Text.ToString().Trim() != "Results")
                        throw new Exception("Returning to a view must restore the selected padded tab.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Returning to a padded tab must remain navigable.");

                var longTabScreen = Activator.CreateInstance(selection.GetType());
                foreach (var field in selection.GetType().GetFields()) field.SetValue(longTabScreen, field.GetValue(selection));
                var gridsField = selection.GetType().GetField("Grids");
                var originalGrids = (Array)gridsField.GetValue(selection);
                var gridType = gridsField.FieldType.GetElementType();
                var longGrid = Activator.CreateInstance(gridType);
                foreach (var field in gridType.GetFields()) field.SetValue(longGrid, field.GetValue(originalGrids.GetValue(0)));
                gridType.GetField("Title").SetValue(longGrid, new string('A', 50));
                var longGrids = Array.CreateInstance(gridType, 1);
                longGrids.SetValue(longGrid, 0);
                gridsField.SetValue(longTabScreen, longGrids);
                selection.GetType().GetField("Text").SetValue(longTabScreen, "");
                result = Read(longTabScreen, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    var origin = ScreenOrigin(tabs);
                    int width = (int)tabs.MaxTabTextWidth;
                    int cyan = driver.MakeAttribute(Color.BrightCyan, Color.Black).Value;
                    if (driver.Contents[origin.Y + 1, origin.X + 1, 0] != ' ' ||
                        driver.Contents[origin.Y + 1, origin.X + width, 0] != ' ' ||
                        driver.Contents[origin.Y + 1, origin.X + width + 1, 0] != driver.VLine.Value ||
                        driver.Contents[origin.Y + 1, origin.X + width + 1, 1] != cyan)
                        throw new Exception("Truncated tab labels must retain padding and the active outline.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Long tab labels must remain navigable.");

                var menuScreen = Activator.CreateInstance(selection.GetType());
                foreach (var field in selection.GetType().GetFields()) field.SetValue(menuScreen, field.GetValue(selection));
                menuScreen.GetType().GetField("SingleKey").SetValue(menuScreen, true);
                menuScreen.GetType().GetField("Shortcuts").SetValue(menuScreen, Array.CreateInstance(selection.GetType().GetField("Shortcuts").FieldType.GetElementType(), 0));
                result = Read(menuScreen, () => driver.SendKeys('A', ConsoleKey.A, false, false, false));
                if (result != "A") throw new Exception("Unmapped single keys must reach menu and confirmation handlers.");

                result = Read(health, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    var details = tabs.Tabs.Single(t => t.Text.ToString().Trim() == "Overall Status");
                    if (!tabs.Tabs.Any(t => t.Text.ToString().Trim() == "Recent issues (4)"))
                        throw new Exception("Intune service health must name the issue tab Recent issues.");
                    tabs.SelectedTab = details;
                    details.View.SetFocus();
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    if (!Painted(" compliant ", driver.MakeAttribute(Color.White, Color.BrightGreen).Value) ||
                        !Painted(" noncompliant ", driver.MakeAttribute(Color.White, Color.BrightRed).Value))
                        throw new Exception("Device compliance details must retain their green and red padded badges.");
                    tabs.SelectedTab = tabs.Tabs.Single(t => t.View.Subviews.Contains(table));
                    table.SetFocus();
                    var title = table.Table.Columns["Title"];
                    var titleStyle = table.Style.GetOrCreateColumnStyle(title);
                    var titleText = Convert.ToString(table.Table.Rows[0]["Title"]);
                    if (titleStyle.MaxWidth < titleText.Length + 2 ||
                        Convert.ToString(titleStyle.GetRepresentation(table.Table.Rows[0]["Title"])) != " " + titleText + " ")
                        throw new Exception("Long Intune titles and all table cells must have padded display representations.");
                    if (table.FullRowSelect) throw new Exception("Link tables must highlight the selected cell, not the entire row.");
                    table.SelectedRow = 0;
                    table.SelectedColumn = 0;
                    var linkCell = table.CellToScreen(0, 0).Value;
                    var otherCell = table.CellToScreen(1, 0).Value;
                    var notice = (Label)Field("notice");
                    var mouse = new MouseEvent
                    {
                        X = linkCell.X + 1, Y = 1, View = table, Flags = MouseFlags.Button1Clicked
                    };
                    table.MouseEvent(mouse);
                    if (notice.Text.ToString().Contains("only approved links"))
                        throw new Exception("Clicking a header must not open the selected link.");
                    mouse.X = otherCell.X + 1; mouse.Y = otherCell.Y;
                    table.MouseEvent(mouse);
                    if (notice.Text.ToString().Contains("only approved links"))
                        throw new Exception("Clicking another column must not open the selected link.");
                    table.SelectedColumn = 0;
                    mouse.X = linkCell.X + 1; mouse.Y = linkCell.Y + 4;
                    table.MouseEvent(mouse);
                    if (notice.Text.ToString().Contains("only approved links"))
                        throw new Exception("Clicking below the rows must not open the selected link.");
                    mouse.X = linkCell.X; mouse.Y = linkCell.Y;
                    table.MouseEvent(mouse);
                    if (notice.Text.ToString().Contains("only approved links"))
                        throw new Exception("Clicking the link cell border must not open a link.");
                    mouse.X = linkCell.X + 1; mouse.Y = linkCell.Y;
                    table.MouseEvent(mouse);
                    if (!notice.Text.ToString().Contains("only approved links") || !(bool)Field("waiting"))
                        throw new Exception("A left-click on a link cell must attempt to open it without closing the view.");
                    notice.Text = "Reset";
                    var secondLink = table.CellToScreen(0, 1).Value;
                    mouse.X = secondLink.X + 1; mouse.Y = secondLink.Y;
                    table.MouseEvent(mouse);
                    if (table.SelectedRow != 1 || !notice.Text.ToString().Contains("only approved links"))
                        throw new Exception("Clicking a different link must target its row.");
                    notice.Text = "Reset";
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                    if (!notice.Text.ToString().Contains("only approved links") || !(bool)Field("waiting"))
                        throw new Exception("Enter on a link cell must open it without closing the view.");
                    var rightClick = new MouseEvent
                    {
                        X = linkCell.X + 1, Y = linkCell.Y,
                        View = table, Flags = MouseFlags.Button3Clicked
                    };
                    if (!table.MouseEvent(rightClick) || !(bool)Field("waiting"))
                        throw new Exception("Right-clicking a table cell must not close the application.");
                    for (int i = 0; i < 3; i++)
                        driver.SendKeys('\0', ConsoleKey.DownArrow, false, false, false);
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

                result = Read(about, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    var window = (Window)Field("window");
                    if (tabs.Tabs.Single().Text.ToString().Trim() != "Overview" || table.SelectedColumn != 2)
                        throw new Exception("About must open Overview with the URL column selected.");
                    table.SetFocus();
                    driver.SendKeys('\0', ConsoleKey.LeftArrow, false, false, false);
                    if (table.SelectedColumn != 2 || table.CellToScreen(2, 0) == null)
                        throw new Exception("About navigation must stay in the visible URL column.");
                    table.SetSelection(0, 0, false);
                    if (table.SelectedColumn != 2)
                        throw new Exception("Selecting another About column must retain URL selection.");
                    table.EnsureSelectedCellIsVisible();
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    var notice = (Label)Field("notice");
                    if (!notice.Text.ToString().Contains("press ENTER, or left-click"))
                        throw new Exception("About must explain how to open links.");
                    var link = table.CellToScreen(2, 0).Value;
                    var click = new MouseEvent { X = link.X + 1, Y = link.Y, View = table, Flags = MouseFlags.Button1Clicked };
                    table.MouseEvent(click);
                    if (!notice.Text.ToString().Contains("only approved links"))
                        throw new Exception("Clicking the visible About URL must activate its target.");
                    notice.Text = "Reset";
                    var second = table.CellToScreen(2, 1).Value;
                    click.X = second.X + 1; click.Y = second.Y;
                    table.MouseEvent(click);
                    if (!notice.Text.ToString().Contains("no target") || table.SelectedRow != 1)
                        throw new Exception("Clicking another About URL must use that row's target.");
                    notice.Text = "Reset";
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                    if (!notice.Text.ToString().Contains("no target") || !(bool)Field("waiting"))
                        throw new Exception("Enter must activate only the highlighted About URL.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("About links must leave the view open.");

                Rect userWindowFrame = default(Rect);
                result = Read(userClean, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    var names = tabs.Tabs.Select(tab => tab.Text.ToString().Trim()).ToArray();
                    if (!names.SequenceEqual(new[] { "Profile", "Devices (1)", "Licenses (1)" }) ||
                        tabs.TabScrollOffset != 0 || tabs.SelectedTab.Text.ToString().Trim() != "Licenses (1)" ||
                        !Painted("Profile", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value) ||
                        !Painted("Devices", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value) ||
                        !Painted("Licenses", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value))
                        throw new Exception("User tabs must be visible in order to the right of Profile without empty Diagnostics.");
                    userWindowFrame = window.Frame;
                    window.Frame = new Rect(0, 0, 56, 12);
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("User tabs without warnings must remain navigable.");

                result = Read(userClean, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    window.Redraw(window.Bounds);
                    if (tabs.SelectedTab.Text.ToString().Trim() != "Licenses (1)" ||
                        !Painted("Licenses", driver.MakeAttribute(Color.BrightCyan, Color.Black).Value))
                        throw new Exception(String.Format("The selected action tab must remain visible when the tab bar overflows: selected={0}, tabs={1}, offset={2}, body={3}, bounds={4}, lastHeight={5}, footer={6}, border={7}.", tabs.SelectedTab.Text, tabs.Frame, tabs.TabScrollOffset, ((View)Field("body")).Frame, window.Bounds, Field("lastHeight"), Field("fullFooterHeight"), Field("hasInputBorder")));
                    if (((View)Field("body")).Frame.Height < 2 || ((View)Field("footerView")).Visible)
                        throw new Exception("Compact editable views must retain their content viewport by hiding footer hints.");
                    tabs.SelectedTab = tabs.Tabs.First();
                    tabs.EnsureSelectedTabIsVisible();
                    if (tabs.TabScrollOffset != 0) throw new Exception("The default tab must remain reachable when the tab bar overflows.");
                    window.Frame = userWindowFrame;
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    if (!((View)Field("footerView")).Visible) throw new Exception("Footer hints must return when the terminal is enlarged.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Overflowing user tabs must remain navigable.");

                result = Read(userActions, () =>
                {
                    var tabs = (TabView)Field("tabs");
                    var names = tabs.Tabs.Select(tab => tab.Text.ToString().Trim()).ToArray();
                    if (!names.SequenceEqual(new[] { "Profile", "Devices (1)", "Licenses (1)", "Diagnostics" }) ||
                        tabs.SelectedTab.Text.ToString().Trim() != "Licenses (1)" ||
                        !tabs.Tabs.Single(tab => tab.Text.ToString().Trim() == "Profile").View.Subviews
                            .OfType<TableView>().Any(table => Convert.ToString(table.Table.Rows[0]["Value"]) == "Person"))
                        throw new Exception("User actions must keep one tab each and select the latest action.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("User action tabs must remain navigable.");

                foreach (string labelText in new[] { "[1]", "Devices", "[2]", "Licenses" })
                {
                    result = Read(userActions, () =>
                    {
                        var window = (Window)Field("window");
                        window.LayoutSubviews();
                        var label = Descendants((View)Field("actions")).OfType<Label>().Single(item => item.Text.ToString() == labelText);
                        var origin = ScreenOrigin(label);
                        var processMouse = typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic);
                        processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X, Y = origin.Y, Flags = MouseFlags.Button3Clicked } });
                        if (!(bool)Field("waiting")) throw new Exception("Right-click must not activate a sidebar action.");
                        processMouse.Invoke(null, new object[] { new MouseEvent { X = origin.X, Y = origin.Y, Flags = MouseFlags.Button1Clicked } });
                    });
                    string expected = labelText == "[1]" || labelText == "Devices" ? "D" : "L";
                    if (result != expected) throw new Exception("Clicking a sidebar action must invoke its existing handler.");
                }

                result = Read(userActions, () =>
                {
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    var label = Descendants((View)Field("actions")).OfType<Label>().Single(item => item.Text.ToString() == "Return");
                    var origin = ScreenOrigin(label);
                    typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic)
                        .Invoke(null, new object[] { new MouseEvent { X = origin.X, Y = origin.Y, Flags = MouseFlags.Button1Clicked } });
                });
                if (result != "ESC") throw new Exception("Clicking Return must invoke ESC.");

                var textInputActions = Activator.CreateInstance(userActions.GetType());
                foreach (var field in userActions.GetType().GetFields()) field.SetValue(textInputActions, field.GetValue(userActions));
                textInputActions.GetType().GetField("SingleKey").SetValue(textInputActions, false);
                result = Read(textInputActions, () =>
                {
                    var window = (Window)Field("window");
                    window.LayoutSubviews();
                    var label = Descendants((View)Field("actions")).OfType<Label>().Single(item => item.Text.ToString() == "Devices");
                    var origin = ScreenOrigin(label);
                    typeof(Application).GetMethod("ProcessMouseEvent", BindingFlags.Static | BindingFlags.NonPublic)
                        .Invoke(null, new object[] { new MouseEvent { X = origin.X, Y = origin.Y, Flags = MouseFlags.Button1Clicked } });
                    if (!(bool)Field("waiting")) throw new Exception("Clicking an action must not submit an editable prompt.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Editable prompts must still accept ESC.");

                foreach (string promptText in new[] {
                    "Connect to Microsoft Graph now? (Y/n): ",
                    "Disconnect Microsoft Graph before exiting? (y/N): "
                })
                {
                    var confirmation = Activator.CreateInstance(selection.GetType());
                    foreach (var field in selection.GetType().GetFields()) field.SetValue(confirmation, field.GetValue(selection));
                    var underlyingScreen = Field("screen");
                    selection.GetType().GetField("Prompt").SetValue(confirmation, promptText);
                    selection.GetType().GetField("SingleKey").SetValue(confirmation, true);
                    selection.GetType().GetField("LiveFilter").SetValue(confirmation, false);
                    result = Read(confirmation, () =>
                    {
                        var window = (Window)Field("window");
                        var originalFrame = window.Frame;
                        window.Frame = new Rect(0, 0, 56, originalFrame.Height);
                        window.LayoutSubviews();
                        type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                        window.LayoutSubviews();
                        window.Redraw(window.Bounds);
                        if (Field("confirmationPopup") == null || Field("confirmationBackdrop") == null || ((MenuBar)Field("menuBar")).Enabled)
                            throw new Exception("Graph confirmations must be modal overlays with a dimmed backdrop.");
                        if (!Object.ReferenceEquals(underlyingScreen, Field("screen")) ||
                            !Painted("VIEW:", driver.MakeAttribute(Color.DarkGray, Color.Black).Value))
                            throw new Exception("Graph confirmations must dim and preserve the underlying view.");
                        int magenta = driver.MakeAttribute(Color.BrightMagenta, Color.Black).Value;
                        bool highlighted = promptText.Contains("(Y/n)")
                            ? Painted("Y", magenta) && Painted("n", magenta)
                            : Painted("y", magenta) && Painted("N", magenta);
                        if (!highlighted)
                            throw new Exception("Both Graph confirmation keys, including default-case variants, must be magenta.");
                        driver.SendKeys('X', ConsoleKey.X, false, false, false);
                        if (!(bool)Field("waiting")) throw new Exception("Unrelated keys must not answer Graph confirmations.");
                        window.Frame = originalFrame;
                        window.LayoutSubviews();
                        type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                        driver.SendKeys('N', ConsoleKey.N, false, false, false);
                    }, true);
                    if (result != "N") throw new Exception("Graph confirmation choices must reach their existing handlers.");
                    if (Field("confirmationPopup") != null || Field("confirmationBackdrop") != null)
                        throw new Exception("Graph confirmation overlays must be removed after answering.");
                }
                foreach (var choice in new[] { new { Key = ConsoleKey.Enter, Character = '\r', Result = "" }, new { Key = ConsoleKey.Escape, Character = '\x1b', Result = "ESC" } })
                {
                    result = Read(selection, () => driver.SendKeys(choice.Character, choice.Key, false, false, false), true);
                    if (result != choice.Result) throw new Exception("Graph confirmations must preserve Enter and Escape behavior.");
                }

                menuScreen.GetType().GetField("IdleTimeoutSeconds").SetValue(menuScreen, 1);
                result = Read(menuScreen, () => { });
                if (result != "IDLE") throw new Exception("Native idle timeout must reach the workflow.");

                foreach (string tabName in new[] { "Results", "DEVICE DETAILS (200)" })
                {
                    result = Read(actions, () =>
                    {
                        var tabs = (TabView)Field("tabs");
                        var tab = tabs.Tabs.Single(t => t.Text.ToString().Trim() == tabName);
                        tabs.SelectedTab = tab;
                        tab.View.SetFocus();
                        if (tabName == "Results")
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
                inputScreen.GetType().GetField("Grids").SetValue(inputScreen, Array.CreateInstance(selection.GetType().GetField("Grids").FieldType.GetElementType(), 0));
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

                var filterScreen = Activator.CreateInstance(selection.GetType());
                foreach (var field in selection.GetType().GetFields()) field.SetValue(filterScreen, field.GetValue(selection));
                var filterGridsField = selection.GetType().GetField("Grids");
                var sourceGrids = (Array)filterGridsField.GetValue(selection);
                var copiedGrids = Array.CreateInstance(sourceGrids.GetType().GetElementType(), sourceGrids.Length);
                for (int i = 0; i < sourceGrids.Length; i++)
                {
                    var sourceGrid = sourceGrids.GetValue(i);
                    var copiedGrid = Activator.CreateInstance(sourceGrid.GetType());
                    foreach (var field in sourceGrid.GetType().GetFields()) field.SetValue(copiedGrid, field.GetValue(sourceGrid));
                    var data = (System.Data.DataTable)sourceGrid.GetType().GetField("Data").GetValue(sourceGrid);
                    sourceGrid.GetType().GetField("Data").SetValue(copiedGrid, data.Copy());
                    copiedGrids.SetValue(copiedGrid, i);
                }
                filterGridsField.SetValue(filterScreen, copiedGrids);
                filterScreen.GetType().GetField("LiveFilter").SetValue(filterScreen, true);
                filterScreen.GetType().GetField("SeparateLiveFilter").SetValue(filterScreen, false);
                filterScreen.GetType().GetField("InitialInputText").SetValue(filterScreen, "Test device 200");
                result = Read(filterScreen, () =>
                {
                    var input = (TextField)Field("input");
                    var table = ((TabView)Field("tabs")).Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    if (table.Table.Rows.Count != 1 || Convert.ToString(table.Table.Rows[0]["Name"]) != "Test device 200")
                        throw new Exception("The initial filter must immediately narrow the full loaded table.");
                    input.Text = "";
                    FlushFilter();
                    if (table.Table.Rows.Count != 200) throw new Exception("Clearing the filter must restore every loaded row.");
                    input.Text = "Test device 200";
                    FlushFilter();
                    if (table.Table.Rows.Count != 1 || Convert.ToString(table.Table.Rows[0]["Name"]) != "Test device 200")
                        throw new Exception("Editing the filter must narrow rows immediately.");
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                });
                if (result != "Test device 200") throw new Exception("Live-filter input must return its confirmed text.");

                filterScreen.GetType().GetField("View").SetValue(filterScreen, "Devices -> Debounce smoke");
                filterScreen.GetType().GetField("InitialInputText").SetValue(filterScreen, "");
                Exception debounceFailure = null;
                Task debounceCheck = null;
                result = Read(filterScreen, () =>
                {
                    var input = (TextField)Field("input");
                    var table = ((TabView)Field("tabs")).Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    table.SetSelection(0, 198, false);
                    input.Text = "Test device 1";
                    input.Text = "Test device 19";
                    if (table.Table.Rows.Count != 200) throw new Exception("Rapid filter edits must not rebuild the table synchronously.");
                    debounceCheck = Task.Run(() =>
                    {
                        Thread.Sleep(700);
                        Dispatch(() =>
                        {
                            try
                            {
                                if (table.Table.Rows.Count != 11 || table.SelectedRow != 10 ||
                                    Convert.ToString(table.Table.Rows[table.SelectedRow]["Name"]) != "Test device 199")
                                    throw new Exception("Debounced filtering must apply the latest input and retain the selected record.");
                                if (!((TabView)Field("tabs")).Tabs.Any(t => t.Text.ToString().Contains("11 of 200")))
                                    throw new Exception("Debounced filtering must update the visible count.");
                            }
                            catch (Exception ex) { debounceFailure = ex; }
                            driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                        });
                    });
                });
                if (debounceCheck == null || !debounceCheck.Wait(5000) || debounceFailure != null || result != "Test device 19")
                    throw new Exception("Debounced filter did not complete correctly.", debounceFailure);

                var selectionFilter = Activator.CreateInstance(selection.GetType());
                foreach (var field in selection.GetType().GetFields()) field.SetValue(selectionFilter, field.GetValue(selection));
                selectionFilter.GetType().GetField("View").SetValue(selectionFilter, "Devices -> Filter smoke");
                selectionFilter.GetType().GetField("Grids").SetValue(selectionFilter, copiedGrids);
                selectionFilter.GetType().GetField("LiveFilter").SetValue(selectionFilter, true);
                selectionFilter.GetType().GetField("SeparateLiveFilter").SetValue(selectionFilter, true);
                selectionFilter.GetType().GetField("InitialInputText").SetValue(selectionFilter, "");
                result = Read(selectionFilter, () =>
                {
                    var input = (TextField)Field("input");
                    var filter = (TextField)Field("filterInput");
                    var tabs = (TabView)Field("tabs");
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    filter.SetFocus();
                    filter.Text = "not found";
                    FlushFilter();
                    if (table.Table.Rows.Count != 0 || !Descendants(tabs).OfType<Label>().Any(l => l.Visible && l.Text.ToString() == "No matching rows"))
                        throw new Exception("A filter with no matches must show the matching-empty state.");
                    driver.SendKeys('u', ConsoleKey.U, false, false, true);
                    FlushFilter();
                    if (filter.Text.ToString() != "" || table.Table.Rows.Count != 200)
                        throw new Exception("Ctrl+U must clear the separate filter and restore all rows.");
                    filter.Text = "Test device 19";
                    table.SetFocus();
                    if (table.Table.Rows.Count != 11 || !tabs.Tabs.Any(t => t.Text.ToString().Contains("11 of 200")))
                        throw new Exception("Leaving the filter must apply pending input before table actions.");
                    table.SetSelection(0, 10, false);
                    driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                    if (Field("recordDetailsPopup") == null) throw new Exception("Filtered selections must retain record details.");
                    driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                    if (filter.Text.ToString() != "Test device 19" || table.SelectedRow != 10)
                        throw new Exception("Closing details must preserve the filter and selected row.");
                    var window = (Window)Field("window");
                    var original = window.Frame;
                    window.Frame = new Rect(0, 0, 56, 12);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    if (!input.Visible || !filter.Visible) throw new Exception("Both selection inputs must remain visible at minimum size.");
                    var compactBody = (View)Field("body");
                    var compactPrompt = (View)Field("promptView");
                    if (compactBody.Frame.Height < 2 || compactBody.Frame.Y + compactBody.Frame.Height > compactPrompt.Frame.Y)
                        throw new Exception("The compact filter layout must preserve content without overlapping its prompt.");
                    window.Frame = original;
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    driver.SendKeys('\r', ConsoleKey.Enter, false, false, false);
                });
                if (result != "199") throw new Exception("Filtering must select the original displayed row number.");
                result = Read(selectionFilter, () =>
                {
                    var filter = (TextField)Field("filterInput");
                    var table = ((TabView)Field("tabs")).Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    if (filter.Text.ToString() != "Test device 19" || table.Table.Rows.Count != 11 || table.SelectedRow != 10)
                        throw new Exception("Rebuilding a view must retain its filter and selected row without losing source rows.");
                    filter.Text = "";
                    FlushFilter();
                    if (table.Table.Rows.Count != 200) throw new Exception("Clearing a restored filter must recover the full source.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Filtered selections must retain Escape navigation.");

                var technicalScreen = Activator.CreateInstance(selection.GetType());
                foreach (var field in selection.GetType().GetFields()) field.SetValue(technicalScreen, field.GetValue(selection));
                technicalScreen.GetType().GetField("View").SetValue(technicalScreen, "Reports -> Technical field smoke");
                technicalScreen.GetType().GetField("SingleKey").SetValue(technicalScreen, true);
                technicalScreen.GetType().GetField("LiveFilter").SetValue(technicalScreen, true);
                technicalScreen.GetType().GetField("SeparateLiveFilter").SetValue(technicalScreen, false);
                var technicalGrid = Activator.CreateInstance(sourceGrids.GetType().GetElementType());
                foreach (var field in technicalGrid.GetType().GetFields()) field.SetValue(technicalGrid, field.GetValue(sourceGrids.GetValue(0)));
                technicalGrid.GetType().GetField("ActivateNumber").SetValue(technicalGrid, false);
                var technicalData = ((System.Data.DataTable)technicalGrid.GetType().GetField("Data").GetValue(technicalGrid)).Copy();
                technicalData.Columns.Add("Id", typeof(string));
                technicalData.Rows[0]["Id"] = "technical-id";
                technicalGrid.GetType().GetField("Data").SetValue(technicalGrid, technicalData);
                var technicalGrids = Array.CreateInstance(technicalGrid.GetType(), 1);
                technicalGrids.SetValue(technicalGrid, 0);
                technicalScreen.GetType().GetField("Grids").SetValue(technicalScreen, technicalGrids);
                result = Read(technicalScreen, () =>
                {
                    var table = ((TabView)Field("tabs")).Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    if (table.Style.GetOrCreateColumnStyle(table.Table.Columns["Id"]).Visible)
                        throw new Exception("Technical IDs should be hidden in ordinary data tables.");
                    table.SetSelection(0, 0, false);
                    table.SetFocus();
                    driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                    var popup = (FrameView)Field("recordDetailsPopup");
                    if (popup == null || !Descendants(popup).OfType<TextView>().Single().Text.ToString().Contains("technical-id"))
                        throw new Exception("Hidden technical IDs must remain available in record details.");
                    driver.SendKeys(' ', ConsoleKey.Spacebar, false, false, false);
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Technical field details must preserve navigation.");

                var editableReload = Activator.CreateInstance(selection.GetType());
                foreach (var field in selection.GetType().GetFields()) field.SetValue(editableReload, field.GetValue(selection));
                editableReload.GetType().GetField("View").SetValue(editableReload, "Users");
                editableReload.GetType().GetField("LiveFilter").SetValue(editableReload, false);
                editableReload.GetType().GetField("SeparateLiveFilter").SetValue(editableReload, false);
                editableReload.GetType().GetField("EditableReload").SetValue(editableReload, true);
                result = Read(editableReload, () =>
                {
                    var input = (TextField)Field("input");
                    input.SetFocus();
                    driver.SendKeys('r', ConsoleKey.R, false, false, false);
                    if (input.Text.ToString() != "r" || !(bool)Field("waiting"))
                        throw new Exception("Typing r in a user search must not reload.");
                    driver.SendKeys('r', ConsoleKey.R, false, false, true);
                });
                if (result != "\u0001RELOAD") throw new Exception("Ctrl+R must invoke editable lookup reload.");
                var shortcutsField = editableReload.GetType().GetField("Shortcuts");
                var shortcutType = shortcutsField.FieldType.GetElementType();
                var reloadShortcut = Activator.CreateInstance(shortcutType);
                shortcutType.GetField("Key").SetValue(reloadShortcut, "R");
                shortcutType.GetField("Text").SetValue(reloadShortcut, "Reload");
                shortcutType.GetField("Action").SetValue(reloadShortcut, "R");
                var reloadShortcuts = Array.CreateInstance(shortcutType, 1);
                reloadShortcuts.SetValue(reloadShortcut, 0);
                shortcutsField.SetValue(editableReload, reloadShortcuts);
                result = Read(editableReload, () =>
                {
                    var reload = Descendants((View)Field("actions")).OfType<Label>().Single(label => label.Text.ToString() == "[R]");
                    reload.MouseEvent(new MouseEvent { X = 0, Y = 0, View = reload, Flags = MouseFlags.Button1Clicked });
                });
                if (result != "\u0001RELOAD") throw new Exception("The editable lookup Reload sidebar action must be clickable.");

                var healthFilter = Activator.CreateInstance(health.GetType());
                foreach (var field in health.GetType().GetFields()) field.SetValue(healthFilter, field.GetValue(health));
                var healthGrids = (Array)health.GetType().GetField("Grids").GetValue(health);
                var healthGrid = Activator.CreateInstance(healthGrids.GetType().GetElementType());
                foreach (var field in healthGrid.GetType().GetFields()) field.SetValue(healthGrid, field.GetValue(healthGrids.GetValue(0)));
                var healthData = (System.Data.DataTable)healthGrid.GetType().GetField("Data").GetValue(healthGrid);
                healthGrid.GetType().GetField("Data").SetValue(healthGrid, healthData.Copy());
                var healthGridCopy = Array.CreateInstance(healthGrid.GetType(), 1);
                healthGridCopy.SetValue(healthGrid, 0);
                health.GetType().GetField("Grids").SetValue(healthFilter, healthGridCopy);
                result = Read(healthFilter, () =>
                {
                    var input = (TextField)Field("input");
                    var tabs = (TabView)Field("tabs");
                    var table = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    input.SetFocus();
                    driver.SendKeys('R', ConsoleKey.R, false, false, false);
                    if (!(bool)Field("waiting") || input.Text.ToString() != "R")
                        throw new Exception("Typing a shortcut into the local filter must not invoke that shortcut.");
                    input.Text = "IT2";
                    FlushFilter();
                    var links = (string[])healthGrid.GetType().GetField("LinkUrls").GetValue(healthGrid);
                    if (table.Table.Rows.Count != 1 || Convert.ToString(table.Table.Rows[0]["ID"]) != "IT2" ||
                        links.Length != 1 || links[0] != "https://example.com/IT2" ||
                        !tabs.Tabs.Any(t => t.Text.ToString().Trim() == "Recent issues (1 of 4)"))
                        throw new Exception("Filtering must update the visible count and retain the correct record link.");
                    input.Text = "";
                    FlushFilter();
                    links = (string[])healthGrid.GetType().GetField("LinkUrls").GetValue(healthGrid);
                    if (table.Table.Rows.Count != 4 || links.Length != 4)
                        throw new Exception("Clearing the local filter must restore all records and links.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("The local filter must retain Escape navigation.");

                var timingScreen = Activator.CreateInstance(selection.GetType());
                foreach (var field in selection.GetType().GetFields()) field.SetValue(timingScreen, field.GetValue(selection));
                timingScreen.GetType().GetField("Timing").SetValue(timingScreen, "Last data operation: 12.0 ms");
                foreach (bool enabled in new[] { false, true })
                {
                    timingScreen.GetType().GetField("ShowTimings").SetValue(timingScreen, enabled);
                    result = Read(timingScreen, () =>
                    {
                        var timing = ((Label)Field("activity")).Text.ToString();
                        if (enabled ? !timing.Contains("Last data operation: 12.0 ms | Native view build:") : timing != "")
                            throw new Exception("Operation timings must be shown only when the preference is enabled.");
                        driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                    });
                    if (result != "ESC") throw new Exception("Timing preference must not affect navigation.");
                }

                var legendScreen = Activator.CreateInstance(selection.GetType());
                foreach (var field in selection.GetType().GetFields()) field.SetValue(legendScreen, field.GetValue(selection));
                legendScreen.GetType().GetField("Prompt").SetValue(legendScreen, "Press R to reload, or ENTER to return, C to export CSV");
                legendScreen.GetType().GetField("SingleKey").SetValue(legendScreen, true);
                legendScreen.GetType().GetField("LiveFilter").SetValue(legendScreen, false);
                result = Read(legendScreen, () =>
                {
                    var labels = Descendants((Window)Field("window")).OfType<Label>().ToArray();
                    foreach (string key in new[] { "R", "ENTER", "C" })
                        if (!labels.Any(label => label.Text.ToString() == key && label.ColorScheme.Normal.Foreground == Color.BrightMagenta))
                            throw new Exception("Each shortcut in the footer prompt must use action emphasis: " + key);
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Prompt styling must not affect navigation.");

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
                    window.Title = " | INTUNER | Version: 1 | Tenant: " + new string('A', 100);
                    var healthIssues = window.GetType().GetField("TenantHasHealthIssues");
                    foreach (bool hasIssues in new[] { false, true })
                    {
                        healthIssues.SetValue(window, hasIssues);
                        window.Redraw(window.Bounds);
                        var foreground = hasIssues ? Color.BrightRed : Color.BrightCyan;
                        if (driver.Contents[0, window.Bounds.Width - 3, 0] != 'A' ||
                            driver.Contents[0, window.Bounds.Width - 3, 1] != driver.MakeAttribute(foreground, Color.Black).Value)
                            throw new Exception("A truncated tenant name must retain its color through the last visible character.");
                    }
                    healthIssues.SetValue(window, false);
                    if (!((View)Field("actions")).Visible) throw new Exception("The actions sidebar must remain visible at supported widths.");
                    var tabs = (TabView)Field("tabs");
                    if (tabs.Tabs.Any(t => t.Text.ToString().Trim() == "Actions")) throw new Exception("The redundant Actions tab must stay removed.");
                    if (tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single().Table.Rows.Count != 200)
                        throw new Exception("Resize must not discard table rows.");
                    var resizedTable = tabs.Tabs.SelectMany(t => t.View.Subviews).OfType<TableView>().Single();
                    resizedTable.SetSelection(0, 7, false);
                    int oldBodyHeight = ((View)Field("body")).Frame.Height;
                    window.Frame = new Rect(0, 0, 64, 24);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    if ((int)Field("lastHeight") != window.Bounds.Height || ((View)Field("body")).Frame.Height <= oldBodyHeight)
                        throw new Exception("Height-only resize must recalculate the content viewport.");
                    if (resizedTable.Table.Rows.Count != 200 || resizedTable.SelectedRow != 7)
                        throw new Exception("Height-only resize must preserve table rows and selection.");
                    window.Frame = new Rect(0, 0, 64, 9);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    if (!((View)Field("sizeWarning")).Visible)
                        throw new Exception("A height-only reduction below the minimum must show the warning.");
                    window.Frame = new Rect(0, 0, 64, 24);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    if (((View)Field("sizeWarning")).Visible || resizedTable.SelectedRow != 7)
                        throw new Exception("Restoring height must dismiss the warning and retain the selection.");
                    window.Frame = new Rect(0, 0, 120, 35);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    if (!((View)Field("actions")).Visible) throw new Exception("Wide terminals must keep the sidebar visible.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (result != "ESC") throw new Exception("Escape must return to the workflow.");
                type.GetMethod("Busy").Invoke(session, new[] { selection });
                int[] firstFrame = null;
                Dispatch(() =>
                {
                    AssertNoInputBorder();
                    if (((MenuBar)Field("menuBar")).Enabled) throw new Exception("The menu bar must be disabled while data is loading.");
                    var answerBefore = Field("answer");
                    type.GetMethod("RequestNavigation", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, new object[] { "MAIN" });
                    if (!Object.Equals(answerBefore, Field("answer"))) throw new Exception("Busy views must not navigate.");
                    var progress = (ProgressBar)Field("activityProgress");
                    if (!progress.Visible || progress.ProgressBarStyle != ProgressBarStyle.MarqueeBlocks)
                        throw new Exception("Busy views must show an indeterminate native progress indicator.");
                });
                Thread.Sleep(350);
                Dispatch(() =>
                {
                    var progress = (ProgressBar)Field("activityProgress");
                    firstFrame = ((int[])typeof(ProgressBar).GetField("activityPos", BindingFlags.NonPublic | BindingFlags.Instance).GetValue(progress)).ToArray();
                });
                Thread.Sleep(350);
                Dispatch(() =>
                {
                    var progress = (ProgressBar)Field("activityProgress");
                    var current = (int[])typeof(ProgressBar).GetField("activityPos", BindingFlags.NonPublic | BindingFlags.Instance).GetValue(progress);
                    if (firstFrame.SequenceEqual(current)) throw new Exception("Native activity must animate while the Graph runspace is busy.");
                });
                type.GetMethod("EndBusy").Invoke(session, null);
                Dispatch(() =>
                {
                    if (((ProgressBar)Field("activityProgress")).Visible || (bool)Field("loading"))
                        throw new Exception("The native activity indicator must stop and disappear after loading.");
                });
                type.GetMethod("Busy").Invoke(session, new[] { selection });
                Dispatch(() => driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false));
                if ((bool)type.GetProperty("CancellationRequested").GetValue(session, null))
                    throw new Exception("Non-cancellable busy operations must ignore Escape.");
                var cancellation = (CancellationToken)type.GetMethod("EnableCancellation").Invoke(session, null);
                Dispatch(() =>
                {
                    if (!((View)Field("cancelHint")).Visible) throw new Exception("Cancellable reads must show the Escape hint.");
                    driver.SendKeys('\x1b', ConsoleKey.Escape, false, false, false);
                });
                if (!cancellation.IsCancellationRequested || !(bool)type.GetProperty("CancellationRequested").GetValue(session, null))
                    throw new Exception("Escape must cancel the active read.");
                type.GetMethod("EndBusy").Invoke(session, null);
                selection.GetType().GetField("ShowDataStatus").SetValue(selection, true);
                type.GetMethod("Busy").Invoke(session, new[] { selection });
                type.GetMethod("EnableCancellation").Invoke(session, null);
                type.GetMethod("UpdateProgress").Invoke(session, new object[] { 2, 35 });
                Dispatch(() =>
                {
                    var hint = (Label)Field("cancelHint");
                    var progress = (ProgressBar)Field("activityProgress");
                    if (!hint.Visible || !hint.Text.ToString().Contains("2 pages 35 records") ||
                        progress.ProgressBarStyle != ProgressBarStyle.MarqueeBlocks)
                        throw new Exception("Enabled data status must show page/record counts while progress remains indeterminate.");
                });
                type.GetMethod("EndBusy").Invoke(session, null);
                selection.GetType().GetField("ShowDataStatus").SetValue(selection, false);
                type.GetMethod("Busy").Invoke(session, new[] { settings });
                if ((bool)type.GetProperty("CancellationRequested").GetValue(session, null))
                    throw new Exception("A new busy operation must reset cancellation.");
                Dispatch(() =>
                {
                    var window = (Window)Field("window");
                    var originalFrame = window.Frame;
                    window.Frame = new Rect(0, 0, 56, 12);
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
                    if (!((ProgressBar)Field("activityProgress")).Visible)
                        throw new Exception("Busy Settings must retain the activity indicator at minimum size.");
                    window.Frame = originalFrame;
                    window.LayoutSubviews();
                    type.GetMethod("Resize", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(session, null);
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
