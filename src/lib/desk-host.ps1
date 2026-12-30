# desk-host: the long-lived helper of the Woorung desk hand. One JSON command per
# line on stdin, one JSON answer per line on stdout, so a task pays PowerShell's start once, not on every step.
# It reads windows through Windows UI Automation and acts only as told. Every rule (an approved task, which program,
# stop words, secret fields, the user's own hand) is checked in desk.js before a command comes here; this side keeps
# what was read (so a ref still names the same thing) and says when the user touched the mouse or keyboard.
# ASCII only in this file: Windows PowerShell reads a script without a BOM in the ANSI code page.
#   arm                         remember where the count of real input stands (the user's hand is any real input after it)
#   input                       { owner: true when a real mouse or keyboard event came since arm; by: device | clock }
#                               Real events are told from put-in ones by Windows' own injected mark (low-level hooks on a
#                               thread of their own, counting only). Without the hooks: the input clock, moved past our own.
#   windows                     the top-level windows: hwnd, pid, proc, title, shown;  front -> the window in front
#                               (a program's own dialog, like Save as, comes to the front)
#   read   hwnd max ms values   what can be pressed or filled: ref, kind, name, value (fields; never a password)
#   act    hwnd ref how text    press (invoke / toggle / select / expand) | type (set the value) | focus
#   keys   hwnd keys            the window to the front, then SendKeys (desk.js allows a short list only)
#   text   hwnd text            the window to the front, then the letters as unicode key presses
#   open   exe arg              start a program; find   proc ms -> its window
#   shot   hwnd out             a picture of the window;  close hwnd -> WindowPattern.Close
#   clickAt hwnd x y double button   a real click (left, right or middle) at a screen point of that window
#   drag   hwnd x1 y1 x2 y2     press at one point, move there with real moves, let go (a whole mouse)
#          hwnd pts             or through every point of pts ([[x, y], ...], screen pixels): a curve drawn by hand
#   win    hwnd key             the Windows key with one key (desk-hand.js refuses Run, the power menu, lock)
#   url    hwnd                 a browser window's address bar, read only (Woorung's rules check the site)
#   screen out max              a picture of the screen the front window is on (JPEG), for Radar's head
#   sheet  file what ...        Excel through COM: read (cells as text, formulas in {}, bold as [b]) | set cells {A1: v}
#                               (= starts a formula) | bold range on | save
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class DeskW {
  [StructLayout(LayoutKind.Sequential)] public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
  [DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LASTINPUTINFO p);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint code, uint mapType);
  [StructLayout(LayoutKind.Sequential)] public struct PT { public int X; public int Y; }
  [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(PT p);
  public static IntPtr At(int x, int y) { PT p; p.X = x; p.Y = y; return WindowFromPoint(p); }
  [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint flags);
  [DllImport("user32.dll")] public static extern bool IsHungAppWindow(IntPtr h);
  [DllImport("user32.dll", SetLastError = true)] public static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
  [DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr h, int id);
  // is this key combination taken for the whole computer (a program's hotkey)? Asked of the window system alone: taking it
  // ourselves fails with 1409 when it is held (ours is given back at once; mods: 1 Alt, 2 Ctrl, 4 Shift)
  public static Array HeldOf(int[] p) { var o = new System.Collections.Generic.List<int>(); for (int i = 0; i + 1 < p.Length; i += 2) if (Held((uint)p[i], (uint)p[i + 1])) { o.Add(p[i]); o.Add(p[i + 1]); } return o.ToArray(); }
  public static bool Held(uint mods, uint vk) { if (RegisterHotKey(IntPtr.Zero, 0x5552, mods | 0x4000, vk)) { UnregisterHotKey(IntPtr.Zero, 0x5552); return false; } return Marshal.GetLastWin32Error() == 1409; }
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int idx);
  public delegate bool EnumChildProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumChildProc f, IntPtr l);
  // the process of the first child window of a frame that is not the frame's own (0 when there is none): asked of the window system alone
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, System.Text.StringBuilder sb, int max);
  // how many of a window's visible child windows are Windows' own buttons, boxes and lists (or the WinForms, Delphi and VB ones): the sign of
  // a program made the old way. 0 where the file explorer's own view sits inside (an Open or Save as window is read the usual way).
  public static int ClassicKids(IntPtr top) {
    int n = 0, seen = 0; bool shell = false; var sb = new System.Text.StringBuilder(260);
    EnumChildWindows(top, (h, x) => {
      if (++seen > 4000) return false; if (!IsWindowVisible(h)) return true;
      sb.Length = 0; GetClassName(h, sb, 256); string c = sb.ToString().ToUpperInvariant();
      if (c == "DIRECTUIHWND" || c == "SHELLDLL_DEFVIEW") { shell = true; return false; }
      if (c.StartsWith("WINDOWSFORMS10.")) c = c.Substring(15);
      if (c == "BUTTON" || c == "EDIT" || c == "COMBOBOX" || c == "LISTBOX" || c.StartsWith("BUTTON.") || c.StartsWith("EDIT.") || c.StartsWith("COMBOBOX.") || c.StartsWith("LISTBOX.") || c.StartsWith("SYSLISTVIEW32") || c.StartsWith("SYSTABCONTROL32") || c.StartsWith("SYSTREEVIEW32") || c.StartsWith("RICHEDIT") || c.StartsWith("THUNDERRT6") || c == "TBUTTON" || c == "TEDIT" || c == "TCOMBOBOX" || c == "TLISTBOX" || c == "TCHECKBOX" || c == "TRADIOBUTTON" || c == "TMEMO" || c == "TBITBTN" || c == "TLISTVIEW" || c == "TTREEVIEW" || c == "TPAGECONTROL") n++;
      return true; }, IntPtr.Zero);
    return shell ? 0 : n;
  }
  public static uint HostedPid(IntPtr frame, uint own) { uint got = 0; EnumChildWindows(frame, (h, x) => { uint pid; GetWindowThreadProcessId(h, out pid); if (pid != 0 && pid != own) { got = pid; return false; } return true; }, IntPtr.Zero); return got; }
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  // the glance's grey cells from a 24-bit picture's bytes (B, G, R a pixel, rows of stride bytes): one byte a cell, as base64.
  // Here and not in the script: a fine glance has 20,000 cells, and the script's own loop over them took longer than the picture
  public static string Grey(byte[] raw, int stride, int c, int r) { byte[] g = new byte[c * r]; int i = 0; for (int y = 0; y < r; y++) { int o = y * stride; for (int x = 0; x < c; x++) { g[i++] = (byte)((raw[o] + 2 * raw[o + 1] + raw[o + 2]) >> 2); o += 3; } } return Convert.ToBase64String(g); }
  [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Explicit)] public struct INPUT { [FieldOffset(0)] public uint type; [FieldOffset(8)] public MOUSEINPUT mi; [FieldOffset(8)] public KEYBDINPUT ki; }
  [DllImport("user32.dll")] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
  public static uint LastInput() { var p = new LASTINPUTINFO(); p.cbSize = (uint)Marshal.SizeOf(p); GetLastInputInfo(ref p); return p.dwTime; }
  public static uint Unicode(string s) {
    uint sent = 0;
    foreach (char ch in s) {
      var a = new INPUT[2];
      a[0].type = 1; a[0].ki.wScan = ch; a[0].ki.dwFlags = 4;
      a[1].type = 1; a[1].ki.wScan = ch; a[1].ki.dwFlags = 4 | 2;
      sent += SendInput(2, a, Marshal.SizeOf(typeof(INPUT)));
      System.Threading.Thread.Sleep(8);
    }
    return sent;
  }
}
"@
Add-Type @"
using System; using System.Runtime.InteropServices; using System.Threading;
public static class DeskReal {
  // Counts mouse and keyboard events that came from a real device: Windows marks every event a program put in
  // (SendInput, SendKeys, mouse_event, another program's injection) as injected. Only a count is kept; no key, no place.
  public static long Real = 0; public static bool Ok = false;
  public delegate IntPtr LLProc(int n, IntPtr w, IntPtr l);
  static LLProc mp, kp; static IntPtr mh, kh;
  [DllImport("user32.dll")] static extern IntPtr SetWindowsHookEx(int id, LLProc f, IntPtr mod, uint tid);
  [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h, int n, IntPtr w, IntPtr l);
  [DllImport("kernel32.dll")] static extern IntPtr GetModuleHandle(string n);
  [StructLayout(LayoutKind.Sequential)] struct MSG { public IntPtr h; public uint msg; public IntPtr w; public IntPtr l; public uint t; public int x; public int y; }
  [DllImport("user32.dll")] static extern int GetMessage(out MSG m, IntPtr h, uint a, uint b);
  public static void Start() {
    var th = new Thread(() => {
      mp = (n, w, l) => { if (n >= 0 && (Marshal.ReadInt32(l, 12) & 1) == 0) Interlocked.Increment(ref Real); return CallNextHookEx(mh, n, w, l); };
      kp = (n, w, l) => { if (n >= 0 && (Marshal.ReadInt32(l, 8) & 0x10) == 0) Interlocked.Increment(ref Real); return CallNextHookEx(kh, n, w, l); };
      IntPtr mod = GetModuleHandle(null);
      mh = SetWindowsHookEx(14, mp, mod, 0); kh = SetWindowsHookEx(13, kp, mod, 0);
      Ok = mh != IntPtr.Zero && kh != IntPtr.Zero;
      MSG m; while (GetMessage(out m, IntPtr.Zero, 0, 0) > 0) { }
    });
    th.IsBackground = true; th.Start();
  }
}
"@
[DeskW]::SetProcessDPIAware() | Out-Null
[DeskReal]::Start(); Start-Sleep -Milliseconds 200
$script:realMark = [DeskReal]::Real
[Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$AE = [System.Windows.Automation.AutomationElement]
$TS = [System.Windows.Automation.TreeScope]
$CT = [System.Windows.Automation.ControlType]
$kinds = @{ $CT::Button = 'button'; $CT::SplitButton = 'button'; $CT::Hyperlink = 'link'; $CT::MenuItem = 'menu'; $CT::TabItem = 'tab'; $CT::CheckBox = 'check'; $CT::RadioButton = 'radio'; $CT::ListItem = 'item'; $CT::TreeItem = 'tree'; $CT::DataItem = 'cell'; $CT::ComboBox = 'select'; $CT::Edit = 'field'; $CT::Document = 'field' }
$conds = @(); foreach ($kk in $kinds.Keys) { $conds += New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $kk) }
$anyKind = New-Object System.Windows.Automation.OrCondition($conds)
$script:cache = @{}      # "hwnd" -> @{ ref -> @{ el; sig } }
$script:hadDialog = @{}  # "hwnd" -> a dialog was open in it at its last read
# What a read needs of every control comes back with the search itself, in one trip to the program (a cache request),
# and only controls on the screen are asked for. One call per property per control took 1.6-1.8 s for a window of 250
# controls (measured). crVal also brings the values of boxes.
$onScreen = New-Object System.Windows.Automation.PropertyCondition($AE::IsOffscreenProperty, $false)
$shownKind = New-Object System.Windows.Automation.AndCondition($anyKind, $onScreen)
function New-ReadCache($values) {
  $cr = New-Object System.Windows.Automation.CacheRequest
  foreach ($p in @($AE::ControlTypeProperty, $AE::NameProperty, $AE::IsOffscreenProperty, $AE::BoundingRectangleProperty, $AE::IsEnabledProperty, $AE::IsPasswordProperty, $AE::AutomationIdProperty, $AE::ClassNameProperty, [System.Windows.Automation.TogglePattern]::ToggleStateProperty)) { $cr.Add($p) }
  $cr.Add([System.Windows.Automation.TogglePattern]::Pattern)
  if ($values) { $cr.Add([System.Windows.Automation.ValuePattern]::Pattern); $cr.Add([System.Windows.Automation.ValuePattern]::ValueProperty) }
  return $cr
}
$script:crPlain = New-ReadCache $false; $script:crVal = New-ReadCache $true
# The list of windows: asked before every read, by Radar with
# every sentence, and it took 60-130 ms: one question per property per window, and Get-Process once per window (42-51
# of 59-68 ms for 14 windows). Now the five properties come back with the search (one trip) and the names come from one
# snapshot of the processes taken for this list (2-3 ms; exact at that moment, nothing is remembered between lists: a
# process id is given to another program once its program has ended). Measured: 13-16 ms + 3 ms, the same list.
$script:crWin = New-Object System.Windows.Automation.CacheRequest
foreach ($p in @($AE::NativeWindowHandleProperty, $AE::ProcessIdProperty, $AE::NameProperty, $AE::ClassNameProperty, $AE::IsOffscreenProperty)) { $script:crWin.Add($p) }
function Find-Cached($root, $cond, $cr) { $scope = $cr.Activate(); try { return @($root.FindAll($TS::Descendants, $cond)) } finally { $scope.Dispose() } }
$script:base = [DeskW]::LastInput()

# ---- classic programs. A program built from
# Windows' own buttons, boxes and lists (WinForms, MFC, Delphi, a classic dialog) comes back from the search above as
# untyped panes: the piece of Windows that would type them for this kind of client does not load here (measured: a WinForms
# window and winver gave 0 controls). Such a window is read the older way instead, by what the program itself tells screen
# readers (MSAA): the same kinds, names and places, so the list reads the same to the hand. Used only when the window has
# more of Windows' own control windows than the search could type ([DeskW]::ClassicKids, a question Windows answers by
# itself), and only when it gives more: the character map has one box the search types and eight controls it does not;
# Excel has a box or two of the old kind among hundreds the search types, and stays as it was.
# Pressing is a real click in the middle, as for anything with nothing to call: asking the program to "do its default
# action" runs the button's code inside our call, and a button that opens a question window would hold the helper until
# someone answers it. A password box is listed without name or value and takes no typing.
# The code is compiled the first time such a window is met, so a helper that never meets one pays nothing.
$script:accReady = $false
$accKinds = @{ 43 = 'button'; 56 = 'button'; 57 = 'button'; 62 = 'button'; 44 = 'check'; 45 = 'radio'; 42 = 'field'; 46 = 'select'; 34 = 'item'; 36 = 'tree'; 37 = 'tab'; 12 = 'menu'; 30 = 'link'; 29 = 'cell' }
$script:accCode = @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using Accessibility;
public class DeskAccItem { public IAccessible Acc; public int Child; public int Role; public int State; public string Name; public string Value; public int X; public int Y; public int W; public int H; }
public static class DeskAcc {
  [StructLayout(LayoutKind.Sequential)] struct POINT { public int X; public int Y; }
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr hwnd, uint id, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out object acc);
  [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible box, int start, int count, [Out] object[] kids, out int got);
  [DllImport("oleacc.dll")] static extern int AccessibleObjectFromPoint(POINT pt, [MarshalAs(UnmanagedType.Interface)] out IAccessible acc, [MarshalAs(UnmanagedType.Struct)] out object child);
  [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(POINT pt);
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint flags);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, System.Text.StringBuilder sb, int max);
  [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint ms, out IntPtr res);
  static Guid IID = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");
  // push button, check box, radio button, text box, drop-down, list row, tree row, tab, menu item, link, cell, and the three buttons with a menu
  static bool Wanted(int r) { return r == 43 || r == 44 || r == 45 || r == 42 || r == 46 || r == 34 || r == 36 || r == 37 || r == 12 || r == 30 || r == 29 || r == 56 || r == 57 || r == 62; }
  static int Ask(IntPtr h, uint msg) { IntPtr r; return SendMessageTimeout(h, msg, IntPtr.Zero, IntPtr.Zero, 2, 200, out r) == IntPtr.Zero ? -1 : r.ToInt32(); }   // a plain question to a control, given up after 0.2 s or if its program hangs
  // The window's things, one trip per thing instead of a walk of the whole tree (measured on a small WinForms window: the
  // walk asked every title bar, scroll bar and label and took 190-220 ms; this takes the child windows from Windows itself, which costs
  // nothing, and asks only those that can be a control). Rows and tabs have no window of their own: they are asked of their list.
  public static List<DeskAccItem> Walk(IntPtr top, int max, int budgetMs, bool values) {
    var list = new List<DeskAccItem>(); var sw = System.Diagnostics.Stopwatch.StartNew();
    var kids = new List<IntPtr>(); EnumChildWindows(top, delegate(IntPtr h, IntPtr l) { kids.Add(h); return kids.Count < 3000; }, IntPtr.Zero);
    var parents = new HashSet<IntPtr>(); foreach (var h in kids) parents.Add(GetAncestor(h, 1));
    if (kids.Count == 0) { object o; if (AccessibleObjectFromWindow(top, 0xFFFFFFFC, ref IID, out o) == 0 && o != null) Visit((IAccessible)o, 0, list, max, budgetMs, sw, values, false); }
    var sb = new System.Text.StringBuilder(260);
    foreach (var h in kids) {
      if (list.Count >= max || sw.ElapsedMilliseconds > budgetMs) break;
      if (!IsWindowVisible(h)) continue;
      sb.Length = 0; GetClassName(h, sb, 256); string cls = sb.ToString().ToUpperInvariant();
      if (cls.Contains("STATIC") || cls.Contains("SCROLLBAR") || cls.Contains("SYSHEADER32") || cls.Contains("TOOLTIPS") || cls.Contains("MSCTLS_PROGRESS") || cls == "COMBOLBOX") continue;
      object o; try { if (AccessibleObjectFromWindow(h, 0xFFFFFFFC, ref IID, out o) != 0 || o == null) continue; } catch { continue; }
      var acc = (IAccessible)o; bool shown;
      int role = Add(acc, 0, list, values, false, 0, out shown);
      if (role == 33 || role == 35) Rows(acc, h, cls, role == 33 ? 34 : 36, list, max, budgetMs, sw, values);   // a list or a tree: the rows that show
      else if (role == 60) Rows(acc, h, cls, 37, list, max, budgetMs, sw, values);                                  // tabs
      else if (role == 46) Visit(acc, 1, list, max, budgetMs, sw, values, true);                                   // a drop-down: its rows while they show
      else if (role == 22 || role == 2 || role == 11 || role == 24 || role == 23) Visit(acc, 1, list, max, budgetMs, sw, values, false);   // a tool bar, a menu, a table, a status bar: what is on it
      else if ((role == 10 || role == 16 || role == 0) && !parents.Contains(h)) Visit(acc, 1, list, max, budgetMs, sw, values, false);       // drawn by the program itself, with no windows inside: it may still name its parts
    }
    list.Sort(delegate(DeskAccItem a, DeskAccItem b) { int ya = a.Y / 10, yb = b.Y / 10; return ya != yb ? ya.CompareTo(yb) : a.X.CompareTo(b.X); });   // top to bottom, left to right
    return list;
  }
  // the rows (or tabs) of one list: from the first one that shows, until one no longer does
  static void Rows(IAccessible acc, IntPtr h, string cls, int known, List<DeskAccItem> list, int max, int budget, System.Diagnostics.Stopwatch sw, bool values) {
    int n = 0; try { n = acc.accChildCount; } catch { return; }
    if (n <= 0) return;
    int from = 1, to = n;
    if (cls.Contains("SYSLISTVIEW32")) { int topRow = Ask(h, 0x1027), per = Ask(h, 0x1028); if (topRow >= 0 && per > 0) { from = topRow + 1; to = Math.Min(n, topRow + per + 2); } }   // the first row drawn, and how many fit
    else if (cls.Contains("LISTBOX")) { int topRow = Ask(h, 0x018E); if (topRow >= 0) from = topRow + 1; }
    bool seen = false; int missed = 0;
    for (int id = from; id <= to; id++) {
      if (list.Count >= max || sw.ElapsedMilliseconds > budget) return;
      bool shown; Add(acc, id, list, values, false, known, out shown);
      if (shown) seen = true; else if (seen) return; else if (++missed > 300) return;
    }
  }
  static void Visit(IAccessible acc, int depth, List<DeskAccItem> list, int max, int budget, System.Diagnostics.Stopwatch sw, bool values, bool inCombo) {
    if (depth > 12 || list.Count >= max || sw.ElapsedMilliseconds > budget) return;
    int n = 0; try { n = acc.accChildCount; } catch { return; }
    if (n <= 0) return; if (n > 400) n = 400;
    var kids = new object[n]; int got = 0;
    try { AccessibleChildren(acc, 0, n, kids, out got); } catch { return; }
    for (int i = 0; i < got; i++) {
      if (list.Count >= max || sw.ElapsedMilliseconds > budget) return;
      object k = kids[i]; if (k == null) continue;
      var child = k as IAccessible; bool shown;
      if (child != null) {
        int role = Add(child, 0, list, values, inCombo, 0, out shown);
        if (inCombo) { if (role == 9 || role == 33) Visit(child, depth + 1, list, max, budget, sw, values, true); continue; }   // a drop-down keeps its rows in a window of its own: only that window and its list are gone into
        if (role == 9 || role == 41 || role == 42 || role == 43 || role == 44 || role == 45 || role == 3 || role == 21) continue;   // a window of its own (asked on its own turn), a label, a box, a button, a scroll bar, a line: nothing inside is listed
        Visit(child, depth + 1, list, max, budget, sw, values, inCombo || role == 46);
      } else if (k is int) Add(acc, (int)k, list, values, inCombo, 0, out shown);
    }
  }
  // -> its role (0 when it gives none); added when it is of a wanted kind, visible and on the screen. known: the role, where the list has told it
  static int Add(IAccessible acc, int id, List<DeskAccItem> list, bool values, bool inCombo, int known, out bool shown) {
    shown = false;
    try {
      object vc = id; int role = known;
      if (role == 0) { object r = acc.get_accRole(vc); if (!(r is int)) return 0; role = (int)r; }
      if (!Wanted(role)) return role;
      if (inCombo && role != 34) return role;   // of a drop-down only its rows, and only while they show
      int state = 0; object s = acc.get_accState(vc); if (s is int) state = (int)s;
      if ((state & 0x8000) != 0 || (state & 0x10000) != 0) return role;   // invisible, or scrolled off the screen
      int x, y, w, h; acc.accLocation(out x, out y, out w, out h, vc); if (w <= 0 || h <= 0) return role;
      string name = null; try { name = acc.get_accName(vc); } catch { }
      string val = null; if (values && (state & 0x20000000) == 0 && (role == 42 || role == 46 || role == 29)) { try { val = acc.get_accValue(vc); } catch { } }   // never a password's
      list.Add(new DeskAccItem { Acc = acc, Child = id, Role = role, State = state, Name = name ?? "", Value = val, X = x, Y = y, W = w, H = h });
      shown = true; return role;
    } catch { return 0; }
  }
  public static string Sig(DeskAccItem it) { object vc = it.Child; object r = it.Acc.get_accRole(vc); string n = null; try { n = it.Acc.get_accName(vc); } catch { } return "acc|" + (r is int ? (int)r : 0) + "|" + (n ?? ""); }
  public static int StateOf(DeskAccItem it) { object s = it.Acc.get_accState((object)it.Child); return s is int ? (int)s : 0; }
  public static int[] RectOf(DeskAccItem it) { int x, y, w, h; it.Acc.accLocation(out x, out y, out w, out h, (object)it.Child); return new int[] { x, y, w, h }; }
  public static string ValueOf(DeskAccItem it) { try { return it.Acc.get_accValue((object)it.Child); } catch { return null; } }
  public static void SetValue(DeskAccItem it, string v) { it.Acc.set_accValue((object)it.Child, v); }
  public static void Focus(DeskAccItem it) { it.Acc.accSelect(1, (object)it.Child); }
  // the program whose window is drawn at that point
  public static uint PidAt(int x, int y) { POINT p; p.X = x; p.Y = y; IntPtr h = WindowFromPoint(p); if (h == IntPtr.Zero) return 0; IntPtr root = GetAncestor(h, 2); uint pid; GetWindowThreadProcessId(root == IntPtr.Zero ? h : root, out pid); return pid; }
  // the name of what is drawn at that point, as its program gives it ("" when it gives none)
  public static string NameAt(int x, int y) { try { POINT p; p.X = x; p.Y = y; IAccessible a; object c; if (AccessibleObjectFromPoint(p, out a, out c) != 0 || a == null) return ""; object vc = c is int ? c : (object)0; string n = null; try { n = a.get_accName(vc); } catch { } return n ?? ""; } catch { return ""; } }
}
'@
function Use-Acc { if (-not $script:accReady) { Add-Type -ReferencedAssemblies 'Accessibility' -TypeDefinition $script:accCode; $script:accReady = $true } }
# -> the list as pairs { one = what the hand is told; acc = the thing itself; sig }, boxes and drop-downs first
function Read-AccPairs($m, $budget, $max) {
  Use-Acc
  $first = @(); $rest = @()
  foreach ($it in [DeskAcc]::Walk([IntPtr][int64]$m.hwnd, $max, [Math]::Max(200, [int]$budget), [bool]$m.values)) {
    $kind = $accKinds[[int]$it.Role]; if (-not $kind) { continue }
    $one = [ordered]@{ ref = ''; kind = $kind; name = ([string]$it.Name).Trim(); on = (($it.State -band 1) -eq 0) }
    if ($kind -eq 'field' -and ($it.State -band 0x20000000)) { $one.kind = 'password'; $one.name = '' }
    elseif ($kind -eq 'check' -or $kind -eq 'radio') { $one.state = if ($it.State -band 0x10) { 'on' } else { 'off' } }
    elseif ($m.values -and $null -ne $it.Value -and ($kind -eq 'field' -or $kind -eq 'select' -or $kind -eq 'cell')) { $v = [string]$it.Value; if ($v.Length -gt 120) { $v = $v.Substring(0, 120) }; $one.value = $v }
    $pair = @{ one = $one; acc = $it; sig = ('acc|' + $it.Role + '|' + $it.Name) }
    if ($one.kind -eq 'field' -or $one.kind -eq 'select' -or $one.kind -eq 'password') { $first += $pair } else { $rest += $pair }
  }
  return ,@($first + $rest)
}
function Invoke-ActAcc($m, $item) {
  $it = $item.acc
  try { $now = [DeskAcc]::Sig($it) } catch { return @{ error = 'the control is gone; read again'; code = 'stale' } }
  if ($now -ne $item.sig) { return @{ error = 'the control changed since the read; read again'; code = 'changed' } }
  $state = 0; try { $state = [DeskAcc]::StateOf($it) } catch { }
  if ($m.how -eq 'type') {
    if ($state -band 0x20000000) { return @{ error = 'password field'; code = 'secret' } }
    if ([int]$it.Role -ne 42 -or ($state -band 0x41)) { return @{ error = 'this control takes no typed value; press it, then use text'; code = 'not-field' } }   # not a box, switched off or read-only
    try { [DeskAcc]::SetValue($it, [string]$m.text) } catch { return @{ error = 'this control takes no typed value; press it, then use text'; code = 'not-field' } }
    Start-Sleep -Milliseconds 60
    return @{ done = $true; via = 'value'; landed = (([string][DeskAcc]::ValueOf($it)) -eq [string]$m.text) }
  }
  if ($m.how -eq 'focus') { try { [DeskAcc]::Focus($it) } catch { return @{ error = 'it takes no focus'; code = 'no-place' } }; return @{ done = $true; via = 'focus' } }
  if ($m.how -eq 'enter') { return @{ error = 'not a text box'; code = 'not-field' } }
  if ($state -band 1) { return @{ error = 'it is switched off'; code = 'off' } }
  Set-Front $m.hwnd
  $r = $null; try { $r = [DeskAcc]::RectOf($it) } catch { }
  if (-not $r -or $r[2] -le 0 -or $r[3] -le 0) { return @{ error = 'nowhere to click'; code = 'no-place' } }
  # a row is pressed near its left end, where its words are (a row is picked by its words, not by the empty part of its line)
  $cx = if ([int]$it.Role -eq 34 -or [int]$it.Role -eq 36) { [int]($r[0] + [Math]::Min($r[2] / 2, 30)) } else { [int]($r[0] + $r[2] / 2) }
  $cy = [int]($r[1] + $r[3] / 2)
  # the middle must still be this program's, and read as this thing: another window on top would take the click
  $wpid = [uint32]0; [void][DeskW]::GetWindowThreadProcessId([IntPtr][int64]$m.hwnd, [ref]$wpid)
  if ([DeskAcc]::PidAt($cx, $cy) -ne $wpid) { return @{ error = 'something else is on top of it'; code = 'covered' } }
  $name = ([string]$it.Name).Trim()
  if ($name -and [int]$it.Role -ne 46) { $an = ([string][DeskAcc]::NameAt($cx, $cy)).Trim(); if ($an -and $an -ne $name) { return @{ error = 'something else is on top of it'; code = 'covered' } } }
  $was = [System.Windows.Forms.Cursor]::Position
  [DeskW]::SetCursorPos($cx, $cy) | Out-Null; Start-Sleep -Milliseconds 30
  [DeskW]::mouse_event(0x2, 0, 0, 0, [UIntPtr]::Zero); [DeskW]::mouse_event(0x4, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 30; [DeskW]::SetCursorPos($was.X, $was.Y) | Out-Null
  Set-Ours
  return @{ done = $true; via = 'click' }
}

function Send-Answer($obj) { [Console]::Out.WriteLine(($obj | ConvertTo-Json -Compress -Depth 6)); [Console]::Out.Flush() }
# the words drawn around a screen point (Windows built-in OCR, nothing leaves this computer): the hand checks that what
# is about to be pressed reads as what it was asked to press, where the window gives no name
function Get-Ocr($lang) {
  if (-not $script:ocrInit) {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $script:asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
    $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
    $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
    $null = [Windows.Globalization.Language, Windows.Globalization, ContentType = WindowsRuntime]
    $script:ocrEngines = @{}; $script:ocrInit = $true
  }
  if (-not $script:ocrEngines.ContainsKey($lang)) { $script:ocrEngines[$lang] = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage([Windows.Globalization.Language]::new($lang)) }
  return $script:ocrEngines[$lang]
}
function Wait-Rt($op, $type) { $t = $script:asTask.MakeGenericMethod($type).Invoke($null, @($op)); $t.Wait(-1) | Out-Null; $t.Result }
function Read-TextAt($m) {
  $lang = if ($m.lang) { [string]$m.lang } else { 'ko' }
  $eng = Get-Ocr $lang; if (-not $eng) { return @{ error = 'no OCR language'; code = 'no-ocr' } }
  $w = [Math]::Min([Math]::Max([int]$m.w, 40), 1600); $h = [Math]::Min([Math]::Max([int]$m.h, 20), 1200)
  $x = [int]$m.x - [int]($w / 2); $y = [int]$m.y - [int]($h / 2)
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($x, $y, 0, 0, $bmp.Size); $g.Dispose()
  $sc = [Math]::Min([Math]::Max([double]$m.scale, 1), 3)  # small words read better larger (KakaoTalk's list: 2)
  if ($sc -gt 1) {
    $big = New-Object System.Drawing.Bitmap ([int]($w * $sc)), ([int]($h * $sc))
    $gb = [System.Drawing.Graphics]::FromImage($big); $gb.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic; $gb.DrawImage($bmp, 0, 0, $big.Width, $big.Height); $gb.Dispose(); $bmp.Dispose(); $bmp = $big
  }
  $ms = New-Object System.IO.MemoryStream; $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); $ms.Position = 0
  $ras = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($ms)
  $dec = Wait-Rt ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($ras)) ([Windows.Graphics.Imaging.BitmapDecoder])
  $sb = Wait-Rt ($dec.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
  $r = Wait-Rt ($eng.RecognizeAsync($sb)) ([Windows.Media.Ocr.OcrResult])
  $words = @(); $li = 0
  foreach ($line in $r.Lines) { foreach ($wd in $line.Words) { $b = $wd.BoundingRect; $words += @{ t = [string]$wd.Text; x = [int]($x + $b.X / $sc); y = [int]($y + $b.Y / $sc); w = [int]($b.Width / $sc); h = [int]($b.Height / $sc); line = $li } }; $li++ }
  $ms.Dispose()
  return @{ words = $words; lang = $lang }
}
function Get-Rect($el) { $r = $el.Current.BoundingRectangle; if ($r.IsEmpty -or [double]::IsInfinity($r.X)) { return $null }; @([int]$r.X, [int]$r.Y, [int]$r.Width, [int]$r.Height) }
function Get-Sig($el) { $x = $el.Current; return ($x.ControlType.ProgrammaticName + '|' + $x.Name + '|' + $x.AutomationId) }
function Get-ProcName($procId) { try { return (Get-Process -Id $procId -ErrorAction Stop).ProcessName } catch { return '' } }
function Get-Window($hwnd) { return $AE::FromHandle([IntPtr][int64]$hwnd) }
# is that window in front, or a window it owns (its dialog)? Without `strict` a window of the same program counts (a menu, a
# popup). Keys and words go to whatever is in front, so this is asked right before they are sent
function Test-Front($hwnd, $strict) {
  $hp = [IntPtr][int64]$hwnd; $fg = [DeskW]::GetForegroundWindow()
  if ($fg -eq $hp -or [DeskW]::GetWindow($fg, 4) -eq $hp) { return $true }
  if ($strict) { return $false }
  $a = [uint32]0; $b = [uint32]0
  [void][DeskW]::GetWindowThreadProcessId($hp, [ref]$a); [void][DeskW]::GetWindowThreadProcessId($fg, [ref]$b)
  return ($a -ne 0 -and $a -eq $b)
}
function Set-Front($hwnd) {
  $hp = [IntPtr][int64]$hwnd
  # already in front, or its own dialog is (Save as): leave the focus where the program put it
  $fg = [DeskW]::GetForegroundWindow()
  if ($fg -eq $hp -or [DeskW]::GetWindow($fg, 4) -eq $hp) { return }
  if ([DeskW]::IsIconic($hp)) { [DeskW]::ShowWindow($hp, 9) | Out-Null }
  [DeskW]::SetForegroundWindow($hp) | Out-Null
  Start-Sleep -Milliseconds 120
  if ([DeskW]::GetForegroundWindow() -ne $hp) {
    # Windows lets a program that is not in front raise another window only right after a key: one Alt press and
    # release (marked as put in by a program, so never counted as the user's hand), then raise it again
    [DeskW]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [DeskW]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
    [DeskW]::BringWindowToTop($hp) | Out-Null; [DeskW]::SetForegroundWindow($hp) | Out-Null
    Start-Sleep -Milliseconds 150
  }
}
# our own input moves the input clock a little later than the call returns, and a click is several moves: wait until
# the clock has moved and then stayed still for 150 ms (at most a second), then take it as the new mark
function Set-Ours { if ([DeskReal]::Ok) { $script:base = [DeskW]::LastInput(); return }; $last = $script:base; $calm = 0; for ($i = 0; $i -lt 40; $i++) { Start-Sleep -Milliseconds 25; $now = [DeskW]::LastInput(); if ($now -ne $last) { $last = $now; $calm = 0 } else { $calm++ }; if ($calm -ge 6 -and $now -ne $script:base) { break } }; $script:base = [DeskW]::LastInput() }
# a Windows store app (Calculator) shows its window through ApplicationFrameHost: the app is the child from another process
# Which program a Store app's frame holds. Asked of the window system alone first (the frame's child windows and their
# processes), and remembered for that frame: asked through UI Automation, a program that was not answering held every
# list of the windows for 15 s (measured: the card and number games' program behind other windows,
# 15,058 ms against 34 ms for the same answer; Radar reads that list with every word the user says).
$script:frameProc = @{}
function Get-WinProc($w) {
  $c = $w.Current; $name = Get-ProcName $c.ProcessId
  if ($name -ne 'ApplicationFrameHost') { return $name }
  $key = [string][int64]$c.NativeWindowHandle
  if ($script:frameProc.ContainsKey($key)) { return $script:frameProc[$key] }
  $got = ''
  try { $hp = [DeskW]::HostedPid([IntPtr][int64]$c.NativeWindowHandle, [uint32]$c.ProcessId); if ($hp) { $got = Get-ProcName ([int]$hp) } } catch { $got = '' }
  if (-not $got) { foreach ($k in $w.FindAll($TS::Children, [System.Windows.Automation.Condition]::TrueCondition)) { try { if ($k.Current.ProcessId -ne $c.ProcessId) { $got = (Get-ProcName $k.Current.ProcessId); break } } catch { } } }
  if ($got -and $got -ne 'ApplicationFrameHost') { if ($script:frameProc.Count -gt 200) { $script:frameProc = @{} }; $script:frameProc[$key] = $got; return $got }
  return $name
}
function Get-ValueOf($el) { $vp = $null; if ($el.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$vp)) { return [string]$vp.Current.Value }; return $null }

function Read-Window($m) {
  $win = Get-Window $m.hwnd
  $max = if ($m.max) { [int]$m.max } else { 250 }
  $budget = if ($m.ms) { [int]$m.ms } else { 2500 }
  $clock = [Diagnostics.Stopwatch]::StartNew()
  $wc = $win.Current
  # a dialog the program opened inside its window (Save as): read only that, it is where the work is now
  $root = $win; $dialog = ''
  $modalCond = New-Object System.Windows.Automation.AndCondition((New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Window)), (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.WindowPattern]::IsModalProperty, $true)))
  # One walk of the program's tree where there is no dialog. The dialog used to be looked for first,
  # in a walk of its own that goes through the whole tree when there is none, and then the list was read in a second
  # walk; in a program that builds its tree as it is asked each walk costs the same (Notepad, 28 things: 498 ms a read,
  # 267 ms in one walk; the same list, 7 of 7). With a dialog open the old order is the fast one (its search stops at
  # the dialog: 196 ms against 559 ms), so it is kept whenever a dialog is likely: a look at the window's own children
  # finds one (a save or message window is such a child), or its last read found one deeper in. Otherwise the list and
  # any dialog deeper in the tree come back from one search, and only then is the list read again inside that dialog.
  # Either way: the first dialog in the tree's order counts, and only if it is on the screen.
  $cr = if ($m.values) { $script:crVal } else { $script:crPlain }
  # how the dialog was found is remembered ('near': among the window's own children, 'deep': further in): a near one
  # that the quick look no longer finds is gone, and the window is read in one walk again at once
  $wkey = "$($m.hwnd)"; $near = $null; $how = ''
  try { $near = $win.FindFirst($TS::Children, $modalCond) } catch { }
  if ($near -or [string]$script:hadDialog[$wkey] -eq 'deep') {
    $how = if ($near) { 'near' } else { 'deep' }
    try { $dlg = $win.FindFirst($TS::Descendants, $modalCond); if ($dlg -and -not $dlg.Current.IsOffscreen) { $root = $dlg; $dialog = [string]$dlg.Current.Name } } catch { }
    $tModal = $clock.ElapsedMilliseconds
    $found = Find-Cached $root $shownKind $cr
  } else {
    $both = Find-Cached $win (New-Object System.Windows.Automation.OrCondition($shownKind, $modalCond)) $cr
    $tModal = $clock.ElapsedMilliseconds
    $dlg = $null; $found = @()
    foreach ($el in $both) { $isWin = $false; try { $isWin = ($el.Cached.ControlType -eq $CT::Window) } catch { }; if ($isWin) { if (-not $dlg) { $dlg = $el } } else { $found += $el } }
    $dlgOn = $false; if ($dlg) { try { $dlgOn = -not $dlg.Cached.IsOffscreen } catch { } }
    if ($dlgOn) {
      $root = $dlg; $dialog = [string]$dlg.Cached.Name; $found = Find-Cached $root $shownKind $cr
      $how = 'deep'; try { if ($win.FindFirst($TS::Children, $modalCond)) { $how = 'near' } } catch { }   # it came up while the window was being walked
    }
  }
  if ($script:hadDialog.Count -gt 300) { $script:hadDialog = @{} }
  $script:hadDialog[$wkey] = if ($dialog) { $how } else { '' }
  $tFind = $clock.ElapsedMilliseconds
  # a classic program: the search above types few or none of its controls (see "classic programs" near the top)
  $classic = 0; if (-not $dialog) { try { $classic = [DeskW]::ClassicKids([IntPtr][int64]$m.hwnd) } catch { $classic = 0 } }
  if ($classic -ge 1 -and $classic -gt $found.Count -and -not [DeskW]::IsHungAppWindow([IntPtr][int64]$m.hwnd)) {
    $accPairs = @(); try { $accPairs = Read-AccPairs $m ($budget - $clock.ElapsedMilliseconds) $max } catch { $accPairs = @() }
    if ($accPairs.Count -gt $found.Count) {
      $refs = @{}; $list = @()
      foreach ($pair in $accPairs) { $pair.one.ref = 'd' + ($list.Count + 1); $refs[$pair.one.ref] = @{ acc = $pair.acc; sig = $pair.sig }; $list += $pair.one }
      $script:cache["$($m.hwnd)"] = $refs
      return @{ title = [string]$wc.Name; dialog = ''; pid = $wc.ProcessId; proc = (Get-WinProc $win); found = $list.Count; cut = ($list.Count -ge $max); controls = $list; ms = $clock.ElapsedMilliseconds; modal = $tModal; find = ($tFind - $tModal); by = 'msaa' }
    }
  }
  # inside a dialog some boxes and buttons show only as named panes (the Save as file name, Save): take those too
  $areas = @()
  if ($dialog) { $pc = New-Object System.Windows.Automation.AndCondition((New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Pane)), $onScreen); foreach ($pn in (Find-Cached $root $pc $cr)) { if ($areas.Count -ge 30) { break }; try { if (([string]$pn.Cached.Name).Trim()) { $areas += $pn } } catch { } } }
  # the rows of a file list (and of a table): the name, date and size boxes drawn inside a row are not listed, the row
  # itself is enough to pick it. Told by where they are drawn (inside a row's rectangle), with no further call
  $rows = @()
  foreach ($el in $found) { try { $ct = $el.Cached.ControlType; if ($ct -eq $CT::ListItem -or $ct -eq $CT::DataItem) { $rr = $el.Cached.BoundingRectangle; if (-not $rr.IsEmpty) { $rows += ,@($rr.X, $rr.Y, $rr.Right, $rr.Bottom) } } } catch { } }
  $first = @(); $rest = @(); $cut = $false
  foreach ($el in ($found + $areas)) {
    if (($first.Count + $rest.Count) -ge $max -or $clock.ElapsedMilliseconds -gt $budget) { $cut = $true; break }
    try {
      $x = $el.Cached
      if ($x.IsOffscreen) { continue }
      $kind = $kinds[$x.ControlType]; if (-not $kind) { $kind = 'area' }
      $br = $x.BoundingRectangle
      if ($br.IsEmpty -or [double]::IsInfinity($br.X)) { continue }
      if ($kind -eq 'field') { $mx = $br.X + $br.Width / 2; $my = $br.Y + $br.Height / 2; $inRow = $false; foreach ($rw in $rows) { if ($my -ge $rw[1] -and $my -le $rw[3] -and $br.Y -ge $rw[1] - 2 -and $br.Bottom -le $rw[3] + 2 -and $br.Right -gt $rw[0] -and $br.X -lt $rw[2] + 400) { $inRow = $true; break } }; if ($inRow) { continue } }
      $one = [ordered]@{ ref = ''; kind = $kind; name = ([string]$x.Name).Trim(); on = [bool]$x.IsEnabled }
      if ($kind -eq 'field' -and $x.IsPassword) { $one.kind = 'password'; $one.name = '' }
      elseif ($kind -eq 'button' -or $kind -eq 'check' -or $kind -eq 'radio') { $tp = $null; if ($el.TryGetCachedPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$tp)) { $one.state = if ([string]$tp.Cached.ToggleState -eq 'On') { 'on' } else { 'off' } } }
      elseif ($m.values -and ($kind -eq 'field' -or $kind -eq 'cell' -or $kind -eq 'select')) { $vp = $null; if ($el.TryGetCachedPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$vp)) { $v = [string]$vp.Cached.Value; if ($v.Length -gt 120) { $v = $v.Substring(0, 120) }; $one.value = $v } }
      $pair = @{ one = $one; el = $el; sig = ($x.ControlType.ProgrammaticName + '|' + $x.Name + '|' + $x.AutomationId) }
      # fields and drop-downs first, so a long list cannot push them out
      if ($one.kind -eq 'field' -or $one.kind -eq 'select' -or $one.kind -eq 'password') { $first += $pair } else { $rest += $pair }
    } catch { }
  }
  $refs = @{}; $list = @()
  foreach ($pair in ($first + $rest)) { $pair.one.ref = 'd' + ($list.Count + 1); $refs[$pair.one.ref] = @{ el = $pair.el; sig = $pair.sig }; $list += $pair.one }
  $script:cache["$($m.hwnd)"] = $refs
  return @{ title = [string]$wc.Name; dialog = $dialog; pid = $wc.ProcessId; proc = (Get-WinProc $win); found = ($found.Count + $areas.Count); cut = $cut; controls = $list; ms = $clock.ElapsedMilliseconds; modal = $tModal; find = ($tFind - $tModal) }
}

# ---- sheet: Excel's own automation (COM), much faster and exacter than pressing its screen. A workbook already open in
# the user's Excel is worked there (on screen); otherwise in a hidden Excel of our own, closed when the helper ends.
$script:xl = $null; $script:xlOwn = $false; $script:books = @{}; $script:xlPid = 0
function Get-Book($file) {
  $full = [System.IO.Path]::GetFullPath([string]$file)
  if ($script:books.ContainsKey($full)) { return $script:books[$full] }
  try { $app = [Runtime.InteropServices.Marshal]::GetActiveObject('Excel.Application'); foreach ($b in $app.Workbooks) { if ($b.FullName -eq $full) { $script:books[$full] = $b; return $b } } } catch { }
  if (-not $script:xl) {
    $script:xl = New-Object -ComObject Excel.Application; $script:xl.Visible = $false; $script:xl.DisplayAlerts = $false; $script:xlOwn = $true
    try { $p = [uint32]0; [void][DeskW]::GetWindowThreadProcessId([IntPtr][int64]$script:xl.Hwnd, [ref]$p); $script:xlPid = [int]$p } catch { $script:xlPid = 0 }
  }
  $b = $script:xl.Workbooks.Open($full)
  $script:books[$full] = $b
  return $b
}
function Close-Books {
  foreach ($b in $script:books.Values) { try { if ($script:xlOwn -and $b.Application -eq $script:xl) { $b.Close($false) } } catch { } }
  $script:books = @{}
  if ($script:xl) { try { $script:xl.Quit() } catch { }; try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($script:xl) } catch { }; $script:xl = $null }
  # PowerShell keeps COM pieces (books, sheets, ranges) alive until collected, and then our hidden Excel stays and holds
  # the file: collect, and if our own Excel (only the one we started, found by its window) is still there, end it
  [GC]::Collect(); [GC]::WaitForPendingFinalizers(); [GC]::Collect()
  if ($script:xlPid) { $p = Get-Process -Id $script:xlPid -ErrorAction SilentlyContinue; if ($p -and $p.ProcessName -eq 'EXCEL') { if (-not $p.WaitForExit(3000)) { try { $p.Kill() } catch { } } }; $script:xlPid = 0 }
}
function Read-Sheet($ws) {
  $ur = $ws.UsedRange; $rows = [Math]::Min(60, $ur.Rows.Count); $cols = [Math]::Min(15, $ur.Columns.Count)
  $out = @()
  for ($r = 1; $r -le $rows; $r++) {
    $line = @()
    for ($c = 1; $c -le $cols; $c++) {
      $cell = $ur.Cells.Item($r, $c); $v = [string]$cell.Text
      if ($cell.HasFormula) { $v = $v + ' {' + [string]$cell.Formula + '}' }
      if ($cell.Font.Bold) { $v = $v + ' [b]' }
      $line += $v
    }
    $out += ,@($line)
  }
  return @{ sheet = [string]$ws.Name; range = [string]$ur.Address(0, 0); first = [string]$ur.Cells.Item(1, 1).Address(0, 0); rows = $out; more = ($ur.Rows.Count -gt $rows -or $ur.Columns.Count -gt $cols) }
}
function Invoke-Sheet($m) {
  $b = Get-Book $m.file
  $ws = if ($m.sheet) { $b.Worksheets.Item([string]$m.sheet) } else { $b.ActiveSheet }
  switch ([string]$m.what) {
    'read' { return (Read-Sheet $ws) }
    'set' {
      $n = 0
      foreach ($p in $m.cells.PSObject.Properties) {
        $v = [string]$p.Value; $rg = $ws.Range([string]$p.Name)
        if ($v.StartsWith('=')) { $rg.Formula = $v } elseif ($v -match '^0[0-9]+$|^[0-9]{16,}$') { $rg.NumberFormat = '@'; $rg.Value2 = [string]$v } elseif ($v -match '^-?[0-9]+(\.[0-9]+)?$') { $rg.Value2 = [double]::Parse($v, [Globalization.CultureInfo]::InvariantCulture) } else { $rg.Value2 = [string]$v }
        $n++
      }
      $back = @{}; foreach ($p in $m.cells.PSObject.Properties) { $back[[string]$p.Name] = [string]$ws.Range([string]$p.Name).Text }
      return @{ done = $true; set = $n; now = $back }
    }
    'bold' { $ws.Range([string]$m.range).Font.Bold = [bool]$m.on; return @{ done = $true } }
    'save' { $b.Save(); return @{ done = $true; saved = [bool]$b.Saved } }
    default { return @{ error = 'unknown sheet op'; code = 'unknown' } }
  }
}

function Invoke-Act($m) {
  $refs = $script:cache["$($m.hwnd)"]
  if (-not $refs -or -not $refs.ContainsKey([string]$m.ref)) { return @{ error = 'no such ref; read again'; code = 'stale' } }
  $item = $refs[[string]$m.ref]
  if ($item.acc) { return (Invoke-ActAcc $m $item) }   # read the classic way
  $el = $item.el
  try { $now = Get-Sig $el } catch { return @{ error = 'the control is gone; read again'; code = 'stale' } }
  if ($now -ne $item.sig) { return @{ error = 'the control changed since the read; read again'; code = 'changed' } }
  $pat = $null
  if ($m.how -eq 'type') {
    if ($el.Current.IsPassword) { return @{ error = 'password field'; code = 'secret' } }
    if ($el.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$pat) -and -not $pat.Current.IsReadOnly) {
      $pat.SetValue([string]$m.text); Start-Sleep -Milliseconds 60
      $back = Get-ValueOf $el
      return @{ done = $true; via = 'value'; landed = ($back -eq [string]$m.text) }
    }
    return @{ error = 'this control takes no typed value; press it, then use text'; code = 'not-field' }
  }
  if ($m.how -eq 'focus') { $el.SetFocus(); return @{ done = $true; via = 'focus' } }
  # Enter posted to the text box's own window (a field with a window of its own only): keys sent to the program went
  # elsewhere in KakaoTalk, so the key goes to exactly the box that was read and checked
  if ($m.how -eq 'enter') {
    if ($el.Current.ControlType -ne [System.Windows.Automation.ControlType]::Edit -and $el.Current.ControlType -ne [System.Windows.Automation.ControlType]::Document) { return @{ error = 'not a text box'; code = 'not-field' } }
    $hw = [IntPtr][int64]$el.Current.NativeWindowHandle
    if ($hw -eq [IntPtr]::Zero) { return @{ error = 'the box has no window of its own'; code = 'no-window' } }
    [void][DeskW]::PostMessage($hw, 0x100, [IntPtr]0x0D, [IntPtr]0x001C0001); Start-Sleep -Milliseconds 30
    [void][DeskW]::PostMessage($hw, 0x101, [IntPtr]0x0D, [IntPtr]([int64]0xC01C0001)); Set-Ours
    return @{ done = $true; via = 'enter' }
  }
  # a file or folder row of a shell view (the file explorer, an Open or Save as window): pressing it picks it. Its "invoke"
  # is what a double click does (the file opens in its program, a program runs): only when the step asks to open it.
  # Asked to pick a text file, the hand opened it in Notepad.
  if (-not $m.open -and $el.Current.ControlType -eq $CT::ListItem -and [string]$el.Current.ClassName -eq 'UIItem' -and $el.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$pat)) { $pat.Select(); return @{ done = $true; via = 'select' } }
  if ($el.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$pat)) { $pat.Invoke(); return @{ done = $true; via = 'invoke' } }
  if ($el.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$pat)) { $pat.Select(); return @{ done = $true; via = 'select' } }
  if ($el.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$pat)) { $pat.Toggle(); return @{ done = $true; via = 'toggle' } }
  if ($el.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$pat)) { $pat.Expand(); return @{ done = $true; via = 'expand' } }
  # nothing to call: a real click in the middle of it, with the window in front
  $rect = Get-Rect $el
  if (-not $rect) { return @{ error = 'nowhere to click'; code = 'no-place' } }
  Set-Front $m.hwnd
  $cx = [int]($rect[0] + $rect[2] / 2); $cy = [int]($rect[1] + $rect[3] / 2)
  # the middle must still be this control (or a part of it): another window on top would take the click
  $at = $AE::FromPoint((New-Object System.Windows.Point $cx, $cy)); $mine = $false; $raw = [System.Windows.Automation.TreeWalker]::RawViewWalker
  $hit = $at
  for ($n = 0; $n -lt 12 -and $at; $n++) { if ([System.Windows.Automation.Automation]::Compare($at, $el)) { $mine = $true; break }; $at = $raw.GetParent($at) }
  # some programs answer with the pane that holds the control (XAML islands): then the control must sit inside that pane
  $up = $el; for ($n = 0; $n -lt 40 -and -not $mine -and $hit -and $up; $n++) { if ([System.Windows.Automation.Automation]::Compare($up, $hit)) { $mine = $true; break }; $up = $raw.GetParent($up) }
  if (-not $mine) { return @{ error = 'something else is on top of it'; code = 'covered' } }
  $was = [System.Windows.Forms.Cursor]::Position
  [DeskW]::SetCursorPos($cx, $cy) | Out-Null; Start-Sleep -Milliseconds 30
  [DeskW]::mouse_event(0x2, 0, 0, 0, [UIntPtr]::Zero); [DeskW]::mouse_event(0x4, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 30; [DeskW]::SetCursorPos($was.X, $was.Y) | Out-Null
  Set-Ours
  return @{ done = $true; via = 'click' }
}

while ($true) {
  $line = [Console]::In.ReadLine()
  if ($null -eq $line) { Close-Books; break }
  $m = $null
  try {
    $m = $line | ConvertFrom-Json
    $res = $null
    switch ([string]$m.op) {
      'arm' { $script:base = [DeskW]::LastInput(); $script:realMark = [DeskReal]::Real; $res = @{ ok = $true; real = [DeskReal]::Ok } }
      'input' { if ([DeskReal]::Ok) { $res = @{ owner = ([DeskReal]::Real -gt $script:realMark); by = 'device' } } else { $li = [DeskW]::LastInput(); $res = @{ owner = ($li -ne $script:base); by = 'clock' } } }
      'rect' { $r = Get-Rect (Get-Window $m.hwnd); $res = @{ x = $r[0]; y = $r[1]; w = $r[2]; h = $r[3] } }
      'textAt' { $res = Read-TextAt $m }
      # the user's clipboard kept whole while the hand copies a window's words, then put back (another program: its window
      # shows nothing to UI Automation, so its answer is copied). Kept only in this helper, for the few seconds of one copy
      'clipKeep' {
        $kept = New-Object System.Windows.Forms.DataObject; $n = 0; $lost = 0
        $d = [System.Windows.Forms.Clipboard]::GetDataObject()
        if ($d) { foreach ($f in $d.GetFormats($false)) { try { $v = $d.GetData($f, $false); if ($null -ne $v) { $kept.SetData($f, $false, $v); $n++ } } catch { $lost++ } } }
        $script:clipKept = $kept; $script:clipHad = $n
        [System.Windows.Forms.Clipboard]::Clear()
        $res = @{ kept = $n; lost = $lost }
      }
      'clipText' { $res = @{ text = [string][System.Windows.Forms.Clipboard]::GetText() } }
      'clipSet' { [System.Windows.Forms.Clipboard]::SetText([string]$m.text); $res = @{ set = $true; n = ([string]$m.text).Length } }
      # files put on the clipboard as File Explorer's copy does, to be pasted into a program's message box (a film
      # handed to another program and a chat program). Real files only; the caller keeps and puts back the user's clipboard
      'clipFiles' {
        $fl = New-Object System.Collections.Specialized.StringCollection
        foreach ($p in @($m.files)) { if ([System.IO.File]::Exists([string]$p)) { [void]$fl.Add([string]$p) } }
        if ($fl.Count -ne @($m.files).Count -or $fl.Count -eq 0) { $res = @{ error = 'a file is not there' }; break }
        [System.Windows.Forms.Clipboard]::SetFileDropList($fl); $res = @{ set = $true; n = $fl.Count }
      }
      'clipBack' {
        # nothing kept here (this helper was started again meanwhile): the clipboard is left as it is, never emptied
        if ($null -eq $script:clipKept) { $res = @{ back = $false }; break }
        if ($script:clipHad -gt 0) { [System.Windows.Forms.Clipboard]::SetDataObject($script:clipKept, $true) } else { [System.Windows.Forms.Clipboard]::Clear() }
        $script:clipKept = $null; $script:clipHad = 0
        $res = @{ back = $true }
      }
      'wheel' {
        # turn the mouse wheel over the middle of the window (a list shows Windows only what is on screen: a
        # video posted below a chat program's view was never read); put in by a program, so not the user's hand
        Set-Front $m.hwnd
        $r = Get-Rect ($AE::FromHandle([IntPtr][int64]$m.hwnd))
        if (-not $r) { $res = @{ error = 'no window'; code = 'no-place' } }
        else {
          $was = [System.Windows.Forms.Cursor]::Position
          [DeskW]::SetCursorPos([int]($r[0] + $r[2] / 2), [int]($r[1] + $r[3] / 2)) | Out-Null; Start-Sleep -Milliseconds 40
          $n = [Math]::Min([Math]::Max([int]$m.times, 1), 10); $d = if ($m.dir -eq 'up') { 120 } else { -120 }
          for ($k = 0; $k -lt $n; $k++) { [DeskW]::mouse_event(0x800, 0, 0, [uint32]([int32]$d -band 0xFFFFFFFF), [UIntPtr]::Zero); Start-Sleep -Milliseconds 60 }
          [DeskW]::SetCursorPos($was.X, $was.Y) | Out-Null
          Set-Ours; $res = @{ done = $true }
        }
      }
      'clickAt' {
        # a real click at a screen point, only when that point belongs to the given window (or a window it owns):
        # the caller has already checked that what is drawn there is the thing asked for (KakaoTalk)
        Set-Front $m.hwnd
        $px = [int]$m.x; $py = [int]$m.y
        $el = $AE::FromPoint((New-Object System.Windows.Point $px, $py)); $top = $el; $raw = [System.Windows.Automation.TreeWalker]::RawViewWalker
        for ($n = 0; $n -lt 40; $n++) { $p = $raw.GetParent($top); if (-not $p -or $p -eq $AE::RootElement) { break }; $top = $p }
        $th = [IntPtr][int64]$top.Current.NativeWindowHandle; $want = [IntPtr][int64]$m.hwnd
        # some programs (KakaoTalk) do not tell Windows about their small windows, so the point reads as the window below;
        # the window in front, holding the point, takes the click as well (nothing can be over the front window)
        $front = $false
        if ([DeskW]::GetForegroundWindow() -eq $want) { $wr = Get-Rect ($AE::FromHandle($want)); if ($wr -and $px -ge $wr[0] -and $px -lt ($wr[0] + $wr[2]) -and $py -ge $wr[1] -and $py -lt ($wr[1] + $wr[3])) { $front = $true } }
        if (-not $front -and $th -ne $want -and [DeskW]::GetWindow($th, 4) -ne $want) { $res = @{ error = 'something else is on top of that point'; code = 'covered' } }
        else {
          $was = [System.Windows.Forms.Cursor]::Position  # the user's cursor is borrowed for the click and put back (as Opensky does)
          [DeskW]::SetCursorPos($px, $py) | Out-Null; Start-Sleep -Milliseconds 40
          $times = if ($m.double) { 2 } else { 1 }
          $dn = 0x2; $up = 0x4; if ($m.button -eq 'right') { $dn = 0x8; $up = 0x10 } elseif ($m.button -eq 'middle') { $dn = 0x20; $up = 0x40 }
          for ($k = 0; $k -lt $times; $k++) { [DeskW]::mouse_event($dn, 0, 0, 0, [UIntPtr]::Zero); [DeskW]::mouse_event($up, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 60 }
          [DeskW]::SetCursorPos($was.X, $was.Y) | Out-Null
          Set-Ours; $res = @{ done = $true }
        }
      }
      'hung' { $res = @{ hung = [bool][DeskW]::IsHungAppWindow([IntPtr][int64]$m.hwnd) } }   # asked of the window system alone: has this window stopped answering
      'clickRaw' {
        # a real click at a screen point of a window Windows cannot read (UI Automation never answers for it): the point
        # is checked with the window system alone. The window under the point must be the given one (or one it owns),
        # and the given one must be in front. The caller pressed only what the model named.
        Set-Front $m.hwnd
        $px = [int]$m.x; $py = [int]$m.y; $want = [IntPtr][int64]$m.hwnd
        $under = [DeskW]::GetAncestor([DeskW]::At($px, $py), 2)
        $fgw = [DeskW]::GetForegroundWindow()
        if (($under -ne $want -and [DeskW]::GetWindow($under, 4) -ne $want) -or ($fgw -ne $want -and [DeskW]::GetWindow($fgw, 4) -ne $want)) { $res = @{ error = 'something else is on top of that point'; code = 'covered' } }
        else {
          $was = [System.Windows.Forms.Cursor]::Position
          [DeskW]::SetCursorPos($px, $py) | Out-Null; Start-Sleep -Milliseconds 40
          $times = if ($m.double) { 2 } else { 1 }
          $dn = 0x2; $up = 0x4; if ($m.button -eq 'right') { $dn = 0x8; $up = 0x10 } elseif ($m.button -eq 'middle') { $dn = 0x20; $up = 0x40 }
          for ($k = 0; $k -lt $times; $k++) { [DeskW]::mouse_event($dn, 0, 0, 0, [UIntPtr]::Zero); [DeskW]::mouse_event($up, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 60 }
          [DeskW]::SetCursorPos($was.X, $was.Y) | Out-Null
          Set-Ours; $res = @{ done = $true }
        }
      }
      'point' {
        # what is under a screen point, and up to three of its parents: the motor asks before every press
        $el = $AE::FromPoint((New-Object System.Windows.Point ([double]$m.x), ([double]$m.y)))
        # some programs (XAML islands such as Paint's toolbar) answer with a nameless pane: look inside it for the smallest
        # element that holds the point, so the stop words see the real button (Paint's share button passed as a pane)
        $c0 = $el.Current
        if (-not ([string]$c0.Name).Trim() -and @('ControlType.Pane', 'ControlType.Window', 'ControlType.Group', 'ControlType.Custom') -contains $c0.ControlType.ProgrammaticName) {
          $best = $null; $bestA = [double]::MaxValue; $n = 0
          foreach ($d in $el.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
            if (++$n -gt 800) { break }
            $r = $d.Current.BoundingRectangle
            if ($r.IsEmpty -or $m.x -lt $r.X -or $m.x -ge ($r.X + $r.Width) -or $m.y -lt $r.Y -or $m.y -ge ($r.Y + $r.Height)) { continue }
            $ar = $r.Width * $r.Height; if ($ar -lt $bestA) { $best = $d; $bestA = $ar }
          }
          if ($best) { $el = $best }
        }
        $names = @(); $pw = $false; $kind = ''; $k = $el; $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
        for ($n = 0; $n -lt 4 -and $k; $n++) { $kc = $k.Current; $names += ([string]$kc.Name).Trim(); if ($kc.IsPassword) { $pw = $true }; if ($n -eq 0) { $kind = $kc.ControlType.ProgrammaticName.Replace('ControlType.', '') }; $k = $walker.GetParent($k) }
        $top = $el; $root = $AE::RootElement; $raw = [System.Windows.Automation.TreeWalker]::RawViewWalker
        for ($n = 0; $n -lt 40; $n++) { $p = $raw.GetParent($top); if (-not $p -or $p -eq $root) { break }; $top = $p }
        $res = @{ names = $names; name = $names[0]; kind = $kind; password = $pw; proc = (Get-ProcName $el.Current.ProcessId); top = [int64]$top.Current.NativeWindowHandle; title = ([string]$top.Current.Name).Trim() }
      }
      # proc: the program that holds the front (a security window of Windows in front, which lets no input of the
      # hand reach any window, is known by it; such a window is not in the list of windows)
      'front' { $fgw = [DeskW]::GetForegroundWindow(); $fgp = [uint32]0; [void][DeskW]::GetWindowThreadProcessId($fgw, [ref]$fgp); $res = @{ hwnd = [int64]$fgw; owner = [int64][DeskW]::GetWindow($fgw, 4); proc = [string](Get-ProcName ([int]$fgp)) } }
      'windows' {
        $list = @(); $names = @{}
        try { foreach ($pr in [System.Diagnostics.Process]::GetProcesses()) { try { $names[[int]$pr.Id] = [string]$pr.ProcessName } catch { }; $pr.Dispose() } } catch { }
        $scope = $script:crWin.Activate(); try { $all = $AE::RootElement.FindAll($TS::Children, [System.Windows.Automation.Condition]::TrueCondition) } finally { $scope.Dispose() }
        foreach ($w in $all) {
          try {
            $c = $w.Cached; $wp = [int]$c.ProcessId; $pn = [string]$names[$wp]
            if (-not $pn -or $pn -eq 'ApplicationFrameHost') { $pn = (Get-WinProc $w) }   # not in the snapshot, or a frame around an app: asked as before
            # pop: a tool window or one that never takes the front (a notifier's toast, a tray helper): never a program's own window
            $ex = 0; try { $ex = [DeskW]::GetWindowLong([IntPtr][int64]$c.NativeWindowHandle, -20) } catch { }
            $list += [ordered]@{ hwnd = [int64]$c.NativeWindowHandle; pid = $wp; proc = $pn; title = [string]$c.Name; cls = [string]$c.ClassName; shown = -not $c.IsOffscreen; pop = ((($ex -band 0x80) -ne 0) -or (($ex -band 0x08000000) -ne 0)) }
          } catch { }
        }
        $res = @{ windows = $list }
      }
      'read' { $res = Read-Window $m }
      'act' { $res = Invoke-Act $m }
      'sheet' { $res = Invoke-Sheet $m }
      'selected' {
        # the file rows picked now in a shell view (names only, twenty at most): the hand asks before Enter in the file explorer
        $win = Get-Window $m.hwnd; $names = @()
        $sc = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.SelectionItemPattern]::IsSelectedProperty, $true)
        foreach ($el in $win.FindAll($TS::Descendants, $sc)) { if ($names.Count -ge 20) { break }; try { if ([string]$el.Current.ClassName -eq 'UIItem') { $names += ([string]$el.Current.Name).Trim() } } catch { } }
        $res = @{ names = $names }
      }
      'booksDone' { Close-Books; $res = @{ done = $true } }   # a run that used the sheet step ended: its workbooks are closed and our hidden Excel goes, so the files are free at once
      'held' { $res = @{ held = [DeskW]::HeldOf([int[]]@($m.chords | Where-Object { $null -ne $_ })) } }   # which of these combinations are held for the whole computer (asked of the window system, nothing sent)
      'keys' {
        Set-Front $m.hwnd
        # a combination held for the whole computer (a capture tool's hotkey) starts its holder and never reaches this window as its own shortcut: not sent
        $cs = @($m.chords | Where-Object { $null -ne $_ }); $held = @()
        for ($ci = 0; $ci + 1 -lt $cs.Count; $ci += 2) { try { if ([DeskW]::Held([uint32]$cs[$ci], [uint32]$cs[$ci + 1])) { $held += [int]$cs[$ci]; $held += [int]$cs[$ci + 1] } } catch { } }
        if ([string]$m.keys -and -not (Test-Front $m.hwnd $m.strict)) { $res = @{ error = 'the window did not come to the front'; code = 'not-front' } }
        elseif ([string]$m.keys -and $held.Count) { $res = @{ error = 'this shortcut is held for the whole computer'; code = 'held'; held = $held } }
        else { [System.Windows.Forms.SendKeys]::SendWait([string]$m.keys); Set-Ours; $res = @{ done = $true } }
      }
      'text' {
        Set-Front $m.hwnd
        $fe = $null; try { $fe = $AE::FocusedElement } catch { }
        if ($fe -and $fe.Current.IsPassword) { $res = @{ error = 'a password field has the cursor'; code = 'password' } }
        elseif (-not (Test-Front $m.hwnd $m.strict)) { $res = @{ error = 'the window did not come to the front'; code = 'not-front' } }
        else { $n = [DeskW]::Unicode([string]$m.text); Set-Ours; $res = @{ done = ($n -gt 0); sent = $n } }
      }
      'holds' {
        # whether the field the letters would go to already holds writing (the hand typed at the end of a tab
        # the user had left open): yes or no and a count of at most 64, never a word of it. With a ref: that field of the
        # last read. Without: the field of this window that has the cursor.
        $el = $null
        if ($m.ref) { $refs = $script:cache["$($m.hwnd)"]; if ($refs -and $refs.ContainsKey([string]$m.ref)) { $it = $refs[[string]$m.ref]; if (-not $it.acc) { $el = $it.el } } }
        else { Set-Front $m.hwnd; try { $el = $AE::FocusedElement } catch { }; try { if ($el -and $el.Current.ProcessId -ne (Get-Window $m.hwnd).Current.ProcessId) { $el = $null } } catch { $el = $null } }
        $n = 0
        if ($el) {
          try {
            $ct = $el.Current.ControlType
            if (($ct -eq $CT::Edit -or $ct -eq $CT::Document) -and -not $el.Current.IsPassword) {
              $v = $null; $tp = $null
              if ($el.TryGetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern, [ref]$tp)) { $v = $tp.DocumentRange.GetText(64) }
              if ($null -eq $v) { $v = Get-ValueOf $el; if ($v -and $v.Length -gt 64) { $v = $v.Substring(0, 64) } }
              if ($v) { $n = ([string]$v).Trim().Length }
            }
          } catch { }
        }
        $res = @{ holds = ($n -gt 0); n = $n }
      }
      'drag' {
        # press at one point, real absolute moves to the other (some programs take only real moves: Paint), let go
        Set-Front $m.hwnd
        $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen; $was = [System.Windows.Forms.Cursor]::Position
        $abs = { param($x, $y) [DeskW]::mouse_event(0xC001, [uint32](($x - $vs.X) * 65535 / [Math]::Max(1, $vs.Width - 1)), [uint32](($y - $vs.Y) * 65535 / [Math]::Max(1, $vs.Height - 1)), 0, [UIntPtr]::Zero) }
        $pts = @()
        if ($m.pts) { foreach ($q in $m.pts) { $pts += ,@([int]$q[0], [int]$q[1]) } }
        else { $x1 = [int]$m.x1; $y1 = [int]$m.y1; $x2 = [int]$m.x2; $y2 = [int]$m.y2; for ($i = 0; $i -le 20; $i++) { $pts += ,@([int]($x1 + ($x2 - $x1) * $i / 20), [int]($y1 + ($y2 - $y1) * $i / 20)) } }
        # which button is held: left, or the middle or right one (turning a 3D view is a middle-button drag)
        $dn = 0x2; $up = 0x4; if ($m.button -eq 'right') { $dn = 0x8; $up = 0x10 } elseif ($m.button -eq 'middle') { $dn = 0x20; $up = 0x40 }
        & $abs $pts[0][0] $pts[0][1]; Start-Sleep -Milliseconds 60
        [DeskW]::mouse_event($dn, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 80
        $pause = if ($pts.Count -gt 60) { 2 } else { 15 }
        for ($i = 1; $i -lt $pts.Count; $i++) { & $abs $pts[$i][0] $pts[$i][1]; Start-Sleep -Milliseconds $pause }
        Start-Sleep -Milliseconds 80; [DeskW]::mouse_event($up, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 60
        [DeskW]::SetCursorPos($was.X, $was.Y) | Out-Null
        Set-Ours; $res = @{ done = $true }
      }
      'numpad' {
        # one key of the number pad, with Ctrl, Shift or Alt when asked (SendKeys has no way to say "number pad"; programs
        # such as Blender turn the view with these keys). Only when the window is in front, as for any key.
        Set-Front $m.hwnd
        if ([DeskW]::GetForegroundWindow() -ne [IntPtr][int64]$m.hwnd) { $res = @{ error = 'the window is not in front'; code = 'not-front' } }
        else {
          $map = @{ '0' = 0x60; '1' = 0x61; '2' = 0x62; '3' = 0x63; '4' = 0x64; '5' = 0x65; '6' = 0x66; '7' = 0x67; '8' = 0x68; '9' = 0x69; '*' = 0x6A; '+' = 0x6B; '-' = 0x6D; '.' = 0x6E; '/' = 0x6F }
          $key = [string]$m.key
          if (-not $map.ContainsKey($key)) { $res = @{ error = 'no such number pad key'; code = 'bad-key' } }
          else {
            $mods = @(); foreach ($w in @($m.with)) { if ($w -eq 'ctrl') { $mods += 0x11 } elseif ($w -eq 'shift') { $mods += 0x10 } elseif ($w -eq 'alt') { $mods += 0x12 } }
            $vk = [byte]$map[$key]; $sc = [byte]([DeskW]::MapVirtualKey([uint32]$vk, 0) -band 0xFF); $ext = if ($key -eq '/') { 1 } else { 0 }
            foreach ($mk in $mods) { [DeskW]::keybd_event([byte]$mk, 0, 0, [UIntPtr]::Zero) }
            [DeskW]::keybd_event($vk, $sc, [uint32]$ext, [UIntPtr]::Zero); Start-Sleep -Milliseconds 40
            [DeskW]::keybd_event($vk, $sc, [uint32]($ext -bor 2), [UIntPtr]::Zero)
            [array]::Reverse($mods); foreach ($mk in $mods) { [DeskW]::keybd_event([byte]$mk, 0, 2, [UIntPtr]::Zero) }
            Set-Ours; $res = @{ done = $true }
          }
        }
      }
      'win' {
        # the Windows key with one key: letters, digits, the arrows, Tab
        Set-Front $m.hwnd
        $k = ([string]$m.key).ToUpper(); $vk = 0
        if ($k -match '^[A-Z0-9]$') { $vk = [int][char]$k } elseif ($k -eq 'UP') { $vk = 0x26 } elseif ($k -eq 'DOWN') { $vk = 0x28 } elseif ($k -eq 'LEFT') { $vk = 0x25 } elseif ($k -eq 'RIGHT') { $vk = 0x27 } elseif ($k -eq 'TAB') { $vk = 0x09 }
        if (-not $vk) { $res = @{ error = 'unknown key'; code = 'bad-key' } }
        else {
          [DeskW]::keybd_event(0x5B, 0, 0, [UIntPtr]::Zero); [DeskW]::keybd_event([byte]$vk, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 30
          [DeskW]::keybd_event([byte]$vk, 0, 2, [UIntPtr]::Zero); [DeskW]::keybd_event(0x5B, 0, 2, [UIntPtr]::Zero)
          Set-Ours; $res = @{ done = $true }
        }
      }
      'url' {
        # the address bar of a browser window, read only: the first edit box (Chrome, Edge, Whale put the address bar first)
        $win = Get-Window $m.hwnd; $v = ''
        try {
          $ed = $win.FindFirst($TS::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Edit)))
          $vp = $null; if ($ed -and $ed.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$vp)) { $v = [string]$vp.Current.Value }
        } catch { }
        # the page's own address: Woorung's window has no address bar, and the first edit box there is a box of the page
        $dv = ''
        try {
          $doc = $win.FindFirst($TS::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Document)))
          $dp = $null; if ($doc -and $doc.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$dp)) { $du = [Uri][string]$dp.Current.Value; if ($du.Scheme -match '^https?$') { $dv = $du.GetLeftPart([UriPartial]::Path) } }
        } catch { }
        $res = @{ value = $v; page = $dv }
      }
      'screen' {
        # the screen the front window is on, as the user sees it (Radar's own windows leave themselves out of pictures)
        $sc = [System.Windows.Forms.Screen]::FromHandle([DeskW]::GetForegroundWindow()); $b = $sc.Bounds
        $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height; $gr = [System.Drawing.Graphics]::FromImage($bmp); $gr.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size); $gr.Dispose()
        $mx = if ($m.max) { [int]$m.max } else { 1280 }
        $k = [Math]::Min(1.0, $mx / $b.Width); $sw = [Math]::Max(1, [int]($b.Width * $k)); $sh = [Math]::Max(1, [int]($b.Height * $k))
        $small = New-Object System.Drawing.Bitmap $sw, $sh; $gs = [System.Drawing.Graphics]::FromImage($small); $gs.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic; $gs.DrawImage($bmp, 0, 0, $sw, $sh); $gs.Dispose(); $bmp.Dispose()
        $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
        $ep = New-Object System.Drawing.Imaging.EncoderParameters 1; $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality), ([long]65)
        $small.Save([string]$m.out, $codec, $ep); $small.Dispose()
        $res = @{ done = $true; x = $b.X; y = $b.Y; w = $b.Width; h = $b.Height; sw = $sw; sh = $sh }
      }
      'glance' {
        # a small grey picture (48 x 27 cells) of the screen the front window is on, for Radar to see whether the screen
        # changed while it watches with the user: never written to a file, never sent anywhere
        $gsc = [System.Windows.Forms.Screen]::FromHandle([DeskW]::GetForegroundWindow()); $gb = $gsc.Bounds
        $gbmp = New-Object System.Drawing.Bitmap $gb.Width, $gb.Height; $ggr = [System.Drawing.Graphics]::FromImage($gbmp); $ggr.CopyFromScreen($gb.X, $gb.Y, 0, 0, $gbmp.Size); $ggr.Dispose()
        # the cells: 48 x 27 when no size is asked; asked a fine one (m.fine pixels a cell at 100 % scaling,
        # between m.min and m.max cells across), the screen is divided by its own scaling, so a thing of the screen
        # covers about as many cells on any screen (192 x 108 on 2560 x 1440 at 100 %)
        $gc = 48; $gr = 27
        if ($m.fine) {
          $gsl = 1.0; try { $gdp = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero); $gsl = [double]$gdp.DpiX / 96.0; $gdp.Dispose() } catch { }
          if ($gsl -lt 1) { $gsl = 1.0 }
          $gc = [int][Math]::Round($gb.Width / ([double]$m.fine * $gsl)); if ($m.min -and $gc -lt [int]$m.min) { $gc = [int]$m.min }; if ($m.max -and $gc -gt [int]$m.max) { $gc = [int]$m.max }; if ($gc -lt 8) { $gc = 8 }
          $gr = [int][Math]::Round($gc * $gb.Height / [double]$gb.Width); if ($gr -lt 1) { $gr = 1 }
        }
        $gsm = New-Object System.Drawing.Bitmap $gc, $gr, ([System.Drawing.Imaging.PixelFormat]::Format24bppRgb); $ggs = [System.Drawing.Graphics]::FromImage($gsm); $ggs.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBilinear; $ggs.DrawImage($gbmp, 0, 0, $gc, $gr); $ggs.Dispose(); $gbmp.Dispose()
        $gbd = $gsm.LockBits((New-Object System.Drawing.Rectangle 0, 0, $gc, $gr), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb); $gst = $gbd.Stride
        $graw = New-Object byte[] ($gst * $gr); [System.Runtime.InteropServices.Marshal]::Copy($gbd.Scan0, $graw, 0, $graw.Length); $gsm.UnlockBits($gbd); $gsm.Dispose()
        $res = @{ g = [DeskW]::Grey($graw, $gst, $gc, $gr); c = $gc; r = $gr; x = $gb.X; y = $gb.Y; w = $gb.Width; h = $gb.Height }
      }
      'open' {
        if ($m.arg) { $pr = Start-Process -FilePath ([string]$m.exe) -ArgumentList ('"' + [string]$m.arg + '"') -PassThru } else { $pr = Start-Process -FilePath ([string]$m.exe) -PassThru }
        $res = @{ started = $true; pid = $pr.Id }
      }
      'find' {
        $until = [DateTime]::Now.AddMilliseconds([int]$m.ms); $hit = $null
        while (-not $hit -and [DateTime]::Now -lt $until) {
          foreach ($w in $AE::RootElement.FindAll($TS::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
            try { $c = $w.Current; if ((Get-WinProc $w) -eq [string]$m.proc -and -not $c.IsOffscreen) { $hit = [ordered]@{ hwnd = [int64]$c.NativeWindowHandle; title = [string]$c.Name }; break } } catch { }
          }
          if (-not $hit) { Start-Sleep -Milliseconds 300 }
        }
        $res = if ($hit) { $hit } else { @{ error = 'no window'; code = 'no-window' } }
      }
      'see' {
        # the window as the user sees it, small (at most 1024 wide, JPEG) for the model's eye, with a 64-bit average
        # hash so a picture that did not change is not sent again (the hand saw only the text list)
        $win = Get-Window $m.hwnd; $r = Get-Rect $win
        if (-not $r -or $r[2] -lt 20 -or $r[3] -lt 20) { $res = @{ error = 'no window'; code = 'no-place' } }
        else {
          $bmp = New-Object System.Drawing.Bitmap $r[2], $r[3]; $gr = [System.Drawing.Graphics]::FromImage($bmp); $gr.CopyFromScreen($r[0], $r[1], 0, 0, $bmp.Size); $gr.Dispose()
          $k = [Math]::Min(1.0, 1024.0 / $r[2]); $sw = [Math]::Max(1, [int]($r[2] * $k)); $sh = [Math]::Max(1, [int]($r[3] * $k))
          $small = New-Object System.Drawing.Bitmap $sw, $sh; $gs = [System.Drawing.Graphics]::FromImage($small); $gs.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic; $gs.DrawImage($bmp, 0, 0, $sw, $sh); $gs.Dispose(); $bmp.Dispose()
          $tiny = New-Object System.Drawing.Bitmap 8, 8; $gt = [System.Drawing.Graphics]::FromImage($tiny); $gt.DrawImage($small, 0, 0, 8, 8); $gt.Dispose()
          $vals = @(); for ($yy = 0; $yy -lt 8; $yy++) { for ($xx = 0; $xx -lt 8; $xx++) { $c = $tiny.GetPixel($xx, $yy); $vals += ($c.R + $c.G + $c.B) } }; $tiny.Dispose()
          $avg = ($vals | Measure-Object -Average).Average; $hash = ''; foreach ($v in $vals) { $hash += $(if ($v -ge $avg) { '1' } else { '0' }) }
          $mid = New-Object System.Drawing.Bitmap 32, 32; $gm = [System.Drawing.Graphics]::FromImage($mid); $gm.DrawImage($small, 0, 0, 32, 32); $gm.Dispose()
          $fine = New-Object System.Text.StringBuilder; for ($yy = 0; $yy -lt 32; $yy++) { for ($xx = 0; $xx -lt 32; $xx++) { $c = $mid.GetPixel($xx, $yy); [void]$fine.Append([char](65 + [int](($c.R + $c.G + $c.B) / 48))) } }; $mid.Dispose()
          # the picture pixel for pixel: "fine" does not move for a thin line or one letter, and the run's
          # own look after "done" then called a window unchanged that had been drawn on
          $exact = ''
          try {
            $bd = $small.LockBits((New-Object System.Drawing.Rectangle 0, 0, $sw, $sh), [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
            $bytes = New-Object byte[] ($bd.Stride * $sh); [System.Runtime.InteropServices.Marshal]::Copy($bd.Scan0, $bytes, 0, $bytes.Length); $small.UnlockBits($bd)
            $md = [System.Security.Cryptography.MD5]::Create(); $exact = [BitConverter]::ToString($md.ComputeHash($bytes)).Replace('-', ''); $md.Dispose()
          } catch { $exact = '' }
          $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
          $ep = New-Object System.Drawing.Imaging.EncoderParameters 1; $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality), ([long]70)
          $small.Save([string]$m.out, $codec, $ep); $small.Dispose()
          $res = @{ done = $true; w = $r[2]; h = $r[3]; sw = $sw; sh = $sh; hash = $hash; fine = $fine.ToString(); exact = $exact }
        }
      }
      'patch' {
        # one part of the screen as 24 x 16 grey cells (whether a file pasted into a box shows there); never written, never sent
        $pw = [Math]::Max(8, [Math]::Min(1200, [int]$m.w)); $ph = [Math]::Max(8, [Math]::Min(800, [int]$m.h))
        $pb = New-Object System.Drawing.Bitmap $pw, $ph; $pg = [System.Drawing.Graphics]::FromImage($pb); $pg.CopyFromScreen([int]$m.x, [int]$m.y, 0, 0, $pb.Size); $pg.Dispose()
        $ps = New-Object System.Drawing.Bitmap 24, 16; $pq = [System.Drawing.Graphics]::FromImage($ps); $pq.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBilinear; $pq.DrawImage($pb, 0, 0, 24, 16); $pq.Dispose(); $pb.Dispose()
        $cells = @(); for ($yy = 0; $yy -lt 16; $yy++) { for ($xx = 0; $xx -lt 24; $xx++) { $c = $ps.GetPixel($xx, $yy); $cells += [int](([int]$c.R + 2 * [int]$c.G + [int]$c.B) / 4) } }; $ps.Dispose()
        $res = @{ g = $cells }
      }
      'zoom' {
        # a close-up around one point of the window at the screen's own pixels, k times bigger with hard edges, for the
        # model's eye (the 1024-wide picture made small icons and tight buttons hard to aim at); only this
        # window's part of the screen, nothing pressed
        $win = Get-Window $m.hwnd; $r = Get-Rect $win
        if (-not $r -or $r[2] -lt 20 -or $r[3] -lt 20) { $res = @{ error = 'no window'; code = 'no-place' } }
        else {
          $cw = [Math]::Min([int]$m.w, [int]$r[2]); $ch = [Math]::Min([int]$m.h, [int]$r[3])
          $x0 = [Math]::Max([int]$r[0], [Math]::Min([int]$m.x - [int][Math]::Floor($cw / 2), [int]$r[0] + [int]$r[2] - $cw))
          $y0 = [Math]::Max([int]$r[1], [Math]::Min([int]$m.y - [int][Math]::Floor($ch / 2), [int]$r[1] + [int]$r[3] - $ch))
          $bmp = New-Object System.Drawing.Bitmap $cw, $ch; $gr = [System.Drawing.Graphics]::FromImage($bmp); $gr.CopyFromScreen($x0, $y0, 0, 0, $bmp.Size); $gr.Dispose()
          $k = [Math]::Max(1, [Math]::Min(4, [int]$m.k)); $sw = $cw * $k; $sh = $ch * $k
          $big = New-Object System.Drawing.Bitmap $sw, $sh; $gb = [System.Drawing.Graphics]::FromImage($big)
          $gb.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor; $gb.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
          $gb.DrawImage($bmp, 0, 0, $sw, $sh); $gb.Dispose(); $bmp.Dispose()
          $big.Save([string]$m.out, [System.Drawing.Imaging.ImageFormat]::Png); $big.Dispose()
          $res = @{ done = $true; x0 = $x0; y0 = $y0; cw = $cw; ch = $ch; sw = $sw; sh = $sh }
        }
      }
      'shot' {
        $win = Get-Window $m.hwnd; $r = Get-Rect $win
        $bmp = New-Object System.Drawing.Bitmap $r[2], $r[3]; $gr = [System.Drawing.Graphics]::FromImage($bmp)
        $gr.CopyFromScreen($r[0], $r[1], 0, 0, $bmp.Size); $bmp.Save([string]$m.out, [System.Drawing.Imaging.ImageFormat]::Png); $gr.Dispose(); $bmp.Dispose()
        $res = @{ done = $true }
      }
      # ---- a lesson: where a control is drawn, the pointer shown on it, the part of the screen to film.
      # None of the three presses or reads anything.
      'where' {
        $refs = $script:cache["$($m.hwnd)"]
        if (-not $refs -or -not $refs.ContainsKey([string]$m.ref)) { $res = @{ error = 'no such ref; read again'; code = 'stale' } }
        else {
          $item = $refs[[string]$m.ref]; $r = $null
          try { if ($item.acc) { if ([DeskAcc]::Sig($item.acc) -eq $item.sig) { $rr = [DeskAcc]::RectOf($item.acc); if ($rr[2] -gt 0 -and $rr[3] -gt 0) { $r = @($rr[0], $rr[1], $rr[2], $rr[3]) } } } elseif ((Get-Sig $item.el) -eq $item.sig) { $r = Get-Rect $item.el } } catch { $r = $null }
          if ($r) { $res = @{ x = $r[0]; y = $r[1]; w = $r[2]; h = $r[3] } } else { $res = @{ error = 'the control is gone; read again'; code = 'stale' } }
        }
      }
      'glide' {
        # the pointer moved to a point and left there, so the viewer of a lesson sees where the next press goes; put in
        # by a program (never counted as the user's hand)
        $was = [System.Windows.Forms.Cursor]::Position; $tx = [int]$m.x; $ty = [int]$m.y
        $ms = [Math]::Min([Math]::Max([int]$m.ms, 0), 1200); $n = [Math]::Max(1, [int]($ms / 16))
        for ($k = 1; $k -le $n; $k++) { $u = $k / $n; $e = $u * $u * (3 - 2 * $u); [DeskW]::SetCursorPos([int]($was.X + ($tx - $was.X) * $e), [int]($was.Y + ($ty - $was.Y) * $e)) | Out-Null; if ($k -lt $n) { Start-Sleep -Milliseconds 16 } }
        Set-Ours; $res = @{ done = $true; from = @($was.X, $was.Y) }
      }
      'cursor' { $cp = [System.Windows.Forms.Cursor]::Position; $res = @{ x = $cp.X; y = $cp.Y } }
      'area' {
        # the screen a window is on, without the taskbar (whole: with it), and the window's own rectangle
        $sc = [System.Windows.Forms.Screen]::FromHandle([IntPtr][int64]$m.hwnd); $b = if ($m.whole) { $sc.Bounds } else { $sc.WorkingArea }
        $wr = Get-Rect (Get-Window $m.hwnd)
        $res = @{ x = $b.X; y = $b.Y; w = $b.Width; h = $b.Height; win = $wr }
      }
      'close' { $win = Get-Window $m.hwnd; $wp = $null; if ($win.TryGetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern, [ref]$wp)) { $wp.Close(); $res = @{ done = $true } } else { $res = @{ error = 'cannot close'; code = 'no-close' } } }
      'size' {
        # only the window's size (maximize, minimize, back to its size) or its place in front: nothing read, nothing typed
        $hp = [IntPtr][int64]$m.hwnd; $how = [string]$m.how
        $c = if ($how -eq 'max') { 3 } elseif ($how -eq 'min') { 6 } else { 9 }
        if ($how -ne 'front') { [DeskW]::ShowWindow($hp, $c) | Out-Null }
        if ($c -ne 6) { Set-Front $m.hwnd }
        $res = @{ done = $true }
      }
      default { $res = @{ error = 'unknown op'; code = 'unknown' } }
    }
    $res.id = $m.id
    Send-Answer $res
  } catch {
    $rid = if ($m) { $m.id } else { $null }
    Send-Answer @{ id = $rid; error = [string]$_.Exception.Message; code = 'error' }
  }
}
