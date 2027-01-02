# 查找和操作其他程序的窗口、切换输入法、测量候选窗出现的时间。在 desktop.ps1 之后引入。
Add-Type @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
[ComImport, Guid("71C6E74C-0F28-11D8-A82A-00065B84435C"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IProfileManager { [PreserveSig] int ActivateProfile(uint type, ushort language, ref Guid clsid, ref Guid profile, IntPtr layout, uint flags); }
[ComImport, Guid("33C53A50-F456-4884-B049-85FD643ECFED")] class ProfileManager { }
public static class Desktop {
  delegate bool Callback(IntPtr window, IntPtr value);
  [DllImport("user32.dll")] static extern bool EnumWindows(Callback callback, IntPtr value);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr window, StringBuilder text, int size);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder text, int size);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string name, string text);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr window, uint message, IntPtr size, StringBuilder text);
  [DllImport("user32.dll")] static extern void keybd_event(byte key, byte scan, uint flags, IntPtr extra);
  public static string Title(IntPtr window) { var text = new StringBuilder(512); GetWindowText(window, text, 512); return text.ToString(); }
  public static int ProcessOf(IntPtr window) { uint id; GetWindowThreadProcessId(window, out id); return (int)id; }
  public static IntPtr FindTitle(string part) {
    var found = IntPtr.Zero;
    EnumWindows((window, value) => { if (IsWindowVisible(window) && Title(window).Contains(part)) { found = window; return false; } return true; }, IntPtr.Zero);
    return found;
  }
  // 放到固定的位置并置顶，才能点到它的输入区域。
  public static void Place(IntPtr window) { SetWindowPos(window, new IntPtr(-1), 200, 150, 800, 450, 0x40); }
  public static string EditText(IntPtr window) { var edit = FindWindowEx(window, IntPtr.Zero, "Edit", null); var text = new StringBuilder(4096); SendMessage(edit, 0xD, (IntPtr)4096, text); return text.ToString(); }
  // 对整个会话切换输入法，不改默认的。
  public static int Activate(Guid clsid, Guid profile) { return ((IProfileManager)new ProfileManager()).ActivateProfile(1, 0x0804, ref clsid, ref profile, IntPtr.Zero, 0x20000000); }
  // 候选窗由输入的程序创建，按进程和窗口类查找。
  public static IntPtr FindPanel(uint process, string name) {
    var found = IntPtr.Zero;
    EnumWindows((window, value) => {
      var text = new StringBuilder(128); GetClassName(window, text, 128);
      if (text.ToString().Contains(name) && ProcessOf(window) == (int)process && IsWindowVisible(window)) { found = window; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  // 按下一个键，返回候选窗出现用的毫秒数，没有出现时为 -1。
  public static double Measure(uint process, string name, ushort key) {
    var timer = Stopwatch.StartNew();
    keybd_event((byte)key, 0, 0, IntPtr.Zero);
    var result = -1.0;
    while (timer.ElapsedMilliseconds < 3000) { if (FindPanel(process, name) != IntPtr.Zero) { result = timer.Elapsed.TotalMilliseconds; break; } }
    keybd_event((byte)key, 0, 2, IntPtr.Zero);
    return result;
  }
}
'@
