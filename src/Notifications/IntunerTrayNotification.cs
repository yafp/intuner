using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace Intuner.Notifications
{
    public sealed class TrayNotification : IDisposable
    {
        private const uint NimAdd = 0, NimModify = 1, NimDelete = 2;
        private const uint NifIcon = 0x02, NifTip = 0x04, NifInfo = 0x10;
        private const uint NiifUser = 0x04, NiifLargeIcon = 0x20;

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct NotifyIconData
        {
            public uint Size;
            public IntPtr Window;
            public uint Id;
            public uint Flags;
            public uint CallbackMessage;
            public IntPtr Icon;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Tip;
            public uint State;
            public uint StateMask;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string Info;
            public uint Timeout;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string Title;
            public uint InfoFlags;
            public Guid Guid;
            public IntPtr BalloonIcon;
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr CreateWindowEx(uint exStyle, string className, string name, uint style,
            int x, int y, int width, int height, IntPtr parent, IntPtr menu, IntPtr instance, IntPtr parameter);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool DestroyWindow(IntPtr window);

        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        private static extern bool Shell_NotifyIcon(uint message, ref NotifyIconData data);

        private IntPtr window;
        private readonly IntPtr icon;
        private readonly string tip;

        public TrayNotification(IntPtr icon, string tip)
        {
            if (icon == IntPtr.Zero) throw new ArgumentException("The Intuner notification icon is invalid.", "icon");
            this.icon = icon;
            this.tip = tip;
            window = CreateWindowEx(0, "STATIC", "", 0, 0, 0, 0, 0, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero);
            if (window == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error(), "Could not create the notification window.");
            if (!AddIcon())
            {
                DestroyWindow(window);
                window = IntPtr.Zero;
                throw new InvalidOperationException("Could not add the Intuner notification-area icon.");
            }
        }

        private bool AddIcon()
        {
            var data = CreateData();
            data.Flags = NifIcon | NifTip;
            data.Icon = icon;
            data.Tip = tip;
            return Shell_NotifyIcon(NimAdd, ref data);
        }

        private NotifyIconData CreateData()
        {
            return new NotifyIconData { Size = (uint)Marshal.SizeOf(typeof(NotifyIconData)), Window = window, Id = 1 };
        }

        public void Show(string title, string message)
        {
            if (window == IntPtr.Zero) throw new ObjectDisposedException("TrayNotification");
            var data = CreateData();
            if (String.IsNullOrEmpty(message)) throw new ArgumentException("Notification text must not be empty.", "message");
            data.Flags = NifInfo;
            data.Info = message;
            data.Title = title;
            data.Timeout = 10000;
            data.InfoFlags = NiifUser | NiifLargeIcon;
            data.BalloonIcon = icon;
            if (!Shell_NotifyIcon(NimModify, ref data) && (!AddIcon() || !Shell_NotifyIcon(NimModify, ref data)))
                throw new InvalidOperationException("Could not show the Intuner desktop notification or restore its notification-area icon.");
        }

        public void Dispose()
        {
            if (window == IntPtr.Zero) return;
            var data = CreateData();
            bool removed = Shell_NotifyIcon(NimDelete, ref data);
            bool destroyed = DestroyWindow(window);
            int error = destroyed ? 0 : Marshal.GetLastWin32Error();
            window = IntPtr.Zero;
            if (!destroyed) throw new Win32Exception(error, "Could not destroy the notification window.");
            if (!removed) throw new InvalidOperationException("Could not remove the Intuner notification-area icon.");
        }
    }
}
