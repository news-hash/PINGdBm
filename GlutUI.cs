// PINGdBm "Glut" look: navigation bar, home view with speed gauge, start animation.
// C# 5 (compiled at runtime by Windows PowerShell 5.1 with Add-Type). Everything is drawn, nothing is installed.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using Thread = System.Threading.Thread;
using Monitor = System.Threading.Monitor;
using Interlocked = System.Threading.Interlocked;
using System.Windows.Forms;

namespace PINGdBmUI {

  // ---------------------------------------------------------------- colours (dark / light, four accent colours)
  public static class Glut {
    public static bool Dark = true;
    public static bool HighContrast = false;   // large view for people who see poorly: stronger grey text and lines
    public static int AccentIndex = 0;          // 0 orange, 1 blue, 2 violet, 3 green
    public static float Scale = 1f;             // screen DPI scale (1 = 96 dpi)
    public static Image WmPing, WmDbm;          // logo parts (assets\wm-ping.png, assets\wm-dbm.png)
    public static string FontFamilyName = "Segoe UI";
    public static string FontFamilyDisplay = "Segoe UI";

    static readonly Color[][] Acc = new Color[][] {
      new Color[] { C(249,115,22), C(194,65,12), C(255,178,92) },
      new Color[] { C(59,130,246), C(29,78,216), C(147,197,253) },
      new Color[] { C(139,92,246), C(109,40,217), C(196,181,253) },
      new Color[] { C(34,197,94), C(21,128,61), C(134,239,172) } };
    static Color C(int r, int g, int b) { return Color.FromArgb(r, g, b); }
    static Color[] A { get { return Acc[Math.Max(0, Math.Min(3, AccentIndex))]; } }

    public static Color Accent { get { return A[0]; } }
    public static Color AccentDeep { get { return A[1]; } }
    public static Color AccentLight { get { return A[2]; } }
    public static Color AccentText { get { return Dark ? A[2] : A[1]; } }
    // text on a coloured fill: white or a very dark brown, whichever reads better (WCAG contrast; white on orange is only about 2.8:1)
    static double Lum(Color c) { Func<double, double> f = v => { v /= 255.0; return v <= 0.03928 ? v / 12.92 : Math.Pow((v + 0.055) / 1.055, 2.4); }; return 0.2126 * f(c.R) + 0.7152 * f(c.G) + 0.0722 * f(c.B); }
    public static double Contrast(Color a, Color b) { double x = Lum(a), y = Lum(b); return (Math.Max(x, y) + 0.05) / (Math.Min(x, y) + 0.05); }
    public static Color OnColor(Color fill) { var dark = C(24,14,6); return Contrast(fill, Color.White) >= Contrast(fill, dark) ? Color.White : dark; }
    public static Color Bg1 { get { return Dark ? C(17,15,14) : C(255,251,247); } }
    public static Color Bg2 { get { return Dark ? C(11,10,10) : C(251,246,241); } }
    public static Color Bg { get { return Bg2; } }
    public static Color Card { get { return Dark ? C(27,24,23) : Color.White; } }
    public static Color Line { get { return HighContrast ? (Dark ? C(120,92,70) : C(150,128,108)) : Dark ? C(54,48,45) : C(236,228,220); } }
    public static Color Ink { get { return Dark ? C(245,242,239) : C(28,22,18); } }
    public static Color Muted { get { return HighContrast ? (Dark ? C(236,228,221) : C(48,36,27)) : Dark ? C(190,184,179) : C(100,90,82); } }
    public static Color Track { get { return Dark ? C(42,38,36) : C(240,232,224); } }
    public static Color Tick { get { return HighContrast ? (Dark ? C(190,165,145) : C(110,92,78)) : Dark ? C(112,104,98) : C(185,170,156); } }
    public static Color Ok { get { return Dark ? C(134,224,168) : C(15,122,61); } }
    public static Color OkBg { get { return Dark ? C(20,41,29) : C(227,245,234); } }
    public static Color Mid { get { return Dark ? C(255,197,107) : C(138,83,0); } }
    public static Color MidBg { get { return Dark ? C(51,36,14) : C(255,240,212); } }
    public static Color Bad { get { return Dark ? C(255,138,128) : C(185,28,28); } }
    public static Color BadBg { get { return Dark ? C(58,20,18) : C(254,226,226); } }
    public static Color Grey { get { return Dark ? C(70,64,60) : C(122,108,98); } }
    public static Color Mix(Color a, Color b, double t) {
      t = Math.Max(0, Math.Min(1, t));
      return Color.FromArgb((int)(a.A + (b.A - a.A) * t), (int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
    }
    public static Color Alpha(Color c, int a) { return Color.FromArgb(Math.Max(0, Math.Min(255, a)), c); }

    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
    // Windows 10 (2004+) / 11: dark title bar in dark mode, rounded corners on Windows 11
    public static void StyleWindow(Form f) {
      try { int on = Dark ? 1 : 0; DwmSetWindowAttribute(f.Handle, 20, ref on, 4); } catch { }
      try { int round = 2; DwmSetWindowAttribute(f.Handle, 33, ref round, 4); } catch { }
    }

    // borderless windows: all four edges and corners are real Windows size edges; locked windows can neither be resized nor moved
    static readonly Dictionary<Form, EdgeSizer> sizers = new Dictionary<Form, EdgeSizer>();
    public static void EdgeResize(Form f, int edge, int minW, int maxW, int minH, int maxH) { sizers[f] = new EdgeSizer(f, edge, minW, maxW, minH, maxH); f.Disposed += delegate { sizers.Remove(f); }; }
    public static void SetLocked(Form f, bool on) { EdgeSizer z; if (sizers.TryGetValue(f, out z)) z.Locked = on; }
    static bool IsLocked(Form f) { EdgeSizer z; return f != null && sizers.TryGetValue(f, out z) && z.Locked; }
    // "magnetic": near a screen edge or the task bar the window jumps to it (within SnapDist pixels)
    public static void SetSnap(Form f, bool on) { EdgeSizer z; if (sizers.TryGetValue(f, out z)) z.Snap = on; }
    class EdgeSizer : NativeWindow {
      readonly Form f; readonly int edge, minW, maxW, minH, maxH; public bool Locked, Snap;
      public EdgeSizer(Form f, int edge, int minW, int maxW, int minH, int maxH) {
        this.f = f; this.edge = edge; this.minW = minW; this.maxW = maxW; this.minH = minH; this.maxH = maxH;
        if (f.IsHandleCreated) AssignHandle(f.Handle);
        f.HandleCreated += delegate { AssignHandle(f.Handle); };
        f.HandleDestroyed += delegate { ReleaseHandle(); };
      }
      [StructLayout(LayoutKind.Sequential)] struct MINMAXINFO { public Point Reserved, MaxSize, MaxPosition, MinTrackSize, MaxTrackSize; }
      protected override void WndProc(ref Message m) {
        if (m.Msg == 0x84) {   // WM_NCHITTEST
          base.WndProc(ref m);
          if (Locked) return;
          int lp = unchecked((int)(long)m.LParam);
          var pt = f.PointToClient(new Point((short)(lp & 0xFFFF), (short)((lp >> 16) & 0xFFFF)));
          int W = f.ClientSize.Width, H = f.ClientSize.Height;
          bool l = pt.X < edge, r = pt.X >= W - edge, t = pt.Y < edge, b = pt.Y >= H - edge;
          if (t && l) m.Result = (IntPtr)13; else if (t && r) m.Result = (IntPtr)14; else if (b && l) m.Result = (IntPtr)16; else if (b && r) m.Result = (IntPtr)17;
          else if (l) m.Result = (IntPtr)10; else if (r) m.Result = (IntPtr)11; else if (t) m.Result = (IntPtr)12; else if (b) m.Result = (IntPtr)15;
          return;
        }
        if (m.Msg == 0x24) {   // WM_GETMINMAXINFO
          base.WndProc(ref m);
          var mm = (MINMAXINFO)Marshal.PtrToStructure(m.LParam, typeof(MINMAXINFO));
          mm.MinTrackSize = new Point(minW, minH); mm.MaxTrackSize = new Point(maxW, maxH);
          Marshal.StructureToPtr(mm, m.LParam, false);
          return;
        }
        if (m.Msg == 0x0216 && Locked) {   // WM_MOVING: a locked window stays where it is
          var rc = f.Bounds; Marshal.StructureToPtr(new RECT { L = rc.Left, T = rc.Top, R = rc.Right, B = rc.Bottom }, m.LParam, false); m.Result = (IntPtr)1; return;
        }
        if (m.Msg == 0x0216 && Snap) {     // WM_MOVING with "magnetic" on: stick to the edges of the screen and of the task bar
          var r = (RECT)Marshal.PtrToStructure(m.LParam, typeof(RECT));
          int w = r.R - r.L, h = r.B - r.T, d = (int)(16 * Scale);
          var scr = Screen.FromRectangle(new Rectangle(r.L, r.T, w, h));
          int nx = r.L, ny = r.T;
          foreach (var a in new[] { scr.WorkingArea, scr.Bounds }) {
            if (Math.Abs(r.L - a.Left) < d) nx = a.Left; else if (Math.Abs(r.R - a.Right) < d) nx = a.Right - w;
            if (Math.Abs(r.T - a.Top) < d) ny = a.Top; else if (Math.Abs(r.B - a.Bottom) < d) ny = a.Bottom - h;
            if (nx != r.L || ny != r.T) break;   // the working area (edge of the task bar) comes first
          }
          Marshal.StructureToPtr(new RECT { L = nx, T = ny, R = nx + w, B = ny + h }, m.LParam, false); m.Result = (IntPtr)1; return;
        }
        base.WndProc(ref m);
      }
      [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
    }

    // mouse wheel scrolls what is under the mouse pointer (not what has the focus): lists, text fields, pages that scroll.
    // A closed selection box is skipped (the wheel would change its choice by accident); at the end of an inner list the page scrolls on.
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(Point p);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern bool GetScrollInfo(IntPtr h, int bar, ref SCROLLINFO si);
    [StructLayout(LayoutKind.Sequential)] struct SCROLLINFO { public int cbSize, fMask, nMin, nMax, nPage, nPos, nTrackPos; }
    class WheelFilter : IMessageFilter {
      public bool PreFilterMessage(ref Message m) {
        if (m.Msg != 0x020A) return false;
        int delta = (short)(((long)m.WParam >> 16) & 0xFFFF);
        Control c = Control.FromChildHandle(WindowFromPoint(Cursor.Position));
        if (c == null) return false;
        for (Control x = c; x != null; x = x.Parent) {
          if (x is ComboBox && !((ComboBox)x).DroppedDown) continue;
          if (x is NumericUpDown || (x.Parent is NumericUpDown)) continue;
          if (!x.IsHandleCreated || !CanScroll(x.Handle, delta)) { if (x is Form) break; continue; }
          if (x.Handle == m.HWnd) return false;   // already the right window
          SendMessage(x.Handle, 0x020A, m.WParam, m.LParam); return true;
        }
        return false;
      }
      static bool CanScroll(IntPtr h, int delta) {
        if ((GetWindowLong(h, -16) & 0x00200000) == 0) return false;   // no vertical scroll bar
        var si = new SCROLLINFO(); si.cbSize = Marshal.SizeOf(typeof(SCROLLINFO)); si.fMask = 0x17;
        if (!GetScrollInfo(h, 1, ref si)) return true;
        if (si.nMax <= si.nMin || (si.nPage > 0 && si.nPage > si.nMax - si.nMin)) return false;
        return delta > 0 ? si.nPos > si.nMin : si.nPos + Math.Max(1, si.nPage) - 1 < si.nMax;
      }
    }
    static bool wheelOn;
    public static void InstallWheel() { if (wheelOn) return; wheelOn = true; Application.AddMessageFilter(new WheelFilter()); }

    // borderless windows: drag them by any calm area
    [DllImport("user32.dll")] static extern bool ReleaseCapture();
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
    public static void MakeDraggable(Control c, Form f) {
      c.MouseDown += delegate(object s, MouseEventArgs e) {
        if (e.Button != MouseButtons.Left || e.Clicks > 1 || IsLocked(f)) return;
        try { ReleaseCapture(); SendMessage(f.Handle, 0xA1, (IntPtr)2, IntPtr.Zero); } catch { }
      };
    }

    // ---- dark, calm tool tips (instead of the white Windows bubble); long texts wrap at a reasonable width
    static readonly Dictionary<ToolTip, string> tipText = new Dictionary<ToolTip, string>();
    public static void StyleTip(ToolTip tt) {
      if (tt.OwnerDraw) return;
      tt.OwnerDraw = true; tt.InitialDelay = 400; tt.AutoPopDelay = 20000;
      tt.Popup += delegate(object s, PopupEventArgs e) {
        string txt = TipTextOf(tt, e.AssociatedControl);
        using (var f = F(13 * Scale, false)) {
          var sz = TextRenderer.MeasureText(txt, f, new Size((int)(380 * Scale), 2000), TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix);
          e.ToolTipSize = new Size(sz.Width + (int)(22 * Scale), sz.Height + (int)(14 * Scale));
        }
      };
      tt.Draw += delegate(object s, DrawToolTipEventArgs e) {
        var g = e.Graphics; var r = e.Bounds;
        using (var b = new SolidBrush(Dark ? C(38, 28, 22) : C(255, 255, 255))) g.FillRectangle(b, r);
        using (var p = new Pen(Line)) g.DrawRectangle(p, 0, 0, r.Width - 1, r.Height - 1);
        using (var f = F(13 * Scale, false))
          TextRenderer.DrawText(g, e.ToolTipText, f, new Rectangle((int)(11 * Scale), (int)(7 * Scale), r.Width - (int)(22 * Scale), r.Height - (int)(12 * Scale)), Ink, TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix);
      };
    }
    static string TipTextOf(ToolTip tt, Control c) {
      string s = c != null ? tt.GetToolTip(c) : "";
      if (string.IsNullOrEmpty(s)) lock (tipText) tipText.TryGetValue(tt, out s);
      return s ?? "";
    }
    // shows a tip with any text at a point (help mode)
    public static void ShowTip(ToolTip tt, string text, IWin32Window win, Point p, int ms) {
      lock (tipText) tipText[tt] = text;
      tt.Show(text, win, p, ms);
    }
    // ---- menus in the PINGdBm look
    class MenuColors : ProfessionalColorTable {
      public override Color ToolStripDropDownBackground { get { return Card; } }
      public override Color ImageMarginGradientBegin { get { return Card; } }
      public override Color ImageMarginGradientMiddle { get { return Card; } }
      public override Color ImageMarginGradientEnd { get { return Card; } }
      public override Color MenuBorder { get { return Line; } }
      public override Color MenuItemBorder { get { return Alpha(Accent, 90); } }
      public override Color MenuItemSelected { get { return Mix(Card, Accent, Dark ? 0.28 : 0.14); } }
      public override Color MenuItemSelectedGradientBegin { get { return Mix(Card, Accent, Dark ? 0.28 : 0.14); } }
      public override Color MenuItemSelectedGradientEnd { get { return Mix(Card, Accent, Dark ? 0.28 : 0.14); } }
      public override Color MenuItemPressedGradientBegin { get { return Mix(Card, Accent, 0.35); } }
      public override Color MenuItemPressedGradientEnd { get { return Mix(Card, Accent, 0.35); } }
      public override Color SeparatorDark { get { return Line; } }
      public override Color SeparatorLight { get { return Card; } }
      public override Color CheckBackground { get { return Alpha(Accent, 60); } }
      public override Color CheckSelectedBackground { get { return Alpha(Accent, 90); } }
      public override Color CheckPressedBackground { get { return Alpha(Accent, 90); } }
    }
    // menus speak: whenever another entry is selected (keyboard or mouse) MenuFocus fires with its text (and "on" for ticked entries).
    // Screen readers read menus themselves; the program uses this for its own voice.
    public static event EventHandler MenuFocus;
    public static string OnWord = "on";
    public static string PressWord = "Drücken";   // default action of drawn buttons for screen readers (set from the language file)
    static readonly HashSet<ToolStrip> hooked = new HashSet<ToolStrip>();
    static void HookMenu(ToolStripDropDown dd) {
      if (dd == null || hooked.Contains(dd)) return; hooked.Add(dd);
      ToolStripItem last = null; var t = new Timer(); t.Interval = 90;
      t.Tick += delegate {
        if (!dd.Visible) return;
        ToolStripItem sel = null;
        foreach (ToolStripItem it in dd.Items) if (it.Selected && !(it is ToolStripSeparator)) { sel = it; break; }
        if (sel != null && sel != last) {
          last = sel;
          var mi = sel as ToolStripMenuItem;
          string txt = sel.Text + (mi != null && mi.Checked ? ", " + OnWord : "") + (mi != null && mi.HasDropDownItems ? " \u203A" : "");
          var ev = MenuFocus; if (ev != null) try { ev(txt, EventArgs.Empty); } catch { }
        }
      };
      dd.Opened += delegate { last = null; t.Start(); };
      dd.Closed += delegate { t.Stop(); };
      dd.Disposed += delegate { t.Dispose(); hooked.Remove(dd); };
      if (dd.Visible) t.Start();
    }
    // open selection lists: the entry moved to with the arrow keys is announced the same way as a menu entry
    static readonly HashSet<ComboBox> watched = new HashSet<ComboBox>();
    public static void WatchCombo(ComboBox cb) {
      if (cb == null || watched.Contains(cb)) return; watched.Add(cb);
      int last = -2; var t = new Timer(); t.Interval = 90;
      t.Tick += delegate {
        if (!cb.IsHandleCreated || !cb.DroppedDown) { t.Stop(); return; }
        int i = (int)SendMessage(cb.Handle, 0x147, IntPtr.Zero, IntPtr.Zero);   // CB_GETCURSEL
        if (i != last && i >= 0 && i < cb.Items.Count) { last = i; var ev = MenuFocus; if (ev != null) try { ev(cb.GetItemText(cb.Items[i]), EventArgs.Empty); } catch { } }
      };
      cb.DropDown += delegate { last = cb.SelectedIndex; t.Start(); };
      cb.DropDownClosed += delegate { t.Stop(); };
      cb.Disposed += delegate { t.Dispose(); watched.Remove(cb); };
    }
    public static void StyleMenu(ToolStrip ts) {
      HookMenu(ts as ToolStripDropDown);
      ts.Renderer = new ToolStripProfessionalRenderer(new MenuColors()) { RoundedEdges = false };
      ts.BackColor = Card; ts.ForeColor = Ink;
      ts.Padding = new Padding(2, 6, 2, 6);
      foreach (ToolStripItem it in ts.Items) StyleMenuItem(it);
    }
    static void StyleMenuItem(ToolStripItem it) {
      it.ForeColor = Ink; it.BackColor = Card;
      if (!(it is ToolStripSeparator)) it.Padding = new Padding(4, 5, 4, 5);
      var mi = it as ToolStripMenuItem;
      if (mi != null) { StyleMenu(mi.DropDown); }
    }

    // ---- standard Windows controls in the PINGdBm look: modern drop-down lists, flat check boxes, dark scroll bars
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr hwnd, string app, string idList);
    static void Theme(Control c, string name) {
      if (c.IsHandleCreated) { try { SetWindowTheme(c.Handle, name, null); } catch { } }
      else c.HandleCreated += delegate { try { SetWindowTheme(c.Handle, name, null); } catch { } };
    }
    // ---- one look for every button: rounded, flat, accent for the main action, quiet outline for the rest
    // panels that paint a card on themselves: under their children lies the card colour, not their BackColor
    static readonly HashSet<Control> cardSurfaces = new HashSet<Control>();
    public static void SetCardSurface(Control c) { if (c != null && cardSurfaces.Add(c)) c.Disposed += delegate { cardSurfaces.Remove(c); }; }
    public static Color BackOf(Control parent) {
      if (parent == null) return Card;
      if (cardSurfaces.Contains(parent)) return Card;
      return parent.BackColor.A == 255 ? parent.BackColor : Card;
    }
    static readonly Dictionary<ButtonBase, bool> btnPrimary = new Dictionary<ButtonBase, bool>();
    static readonly Dictionary<ButtonBase, int> btnState = new Dictionary<ButtonBase, int>();   // 0 normal, 1 hover, 2 pressed
    public static void RoundButton(ButtonBase b, bool primary) {
      if (b == null) return;
      bool known = btnPrimary.ContainsKey(b); btnPrimary[b] = primary; b.Invalidate();
      if (known) return;
      btnState[b] = 0;
      // a button can be gone right after its click (the window closed): then nothing more happens
      Action<int> set = st => { try { if (b.IsDisposed || b.Disposing) return; btnState[b] = st; b.Invalidate(); } catch { } };
      b.MouseEnter += delegate { set(1); };
      b.MouseLeave += delegate { set(0); };
      b.MouseDown += delegate { set(2); };
      b.MouseUp += delegate { try { if (b.IsDisposed || b.Disposing || !b.IsHandleCreated) return; set(b.ClientRectangle.Contains(b.PointToClient(Cursor.Position)) ? 1 : 0); } catch { } };
      b.GotFocus += delegate { lastKeyNav = (Control.MouseButtons == MouseButtons.None); set(btnState.ContainsKey(b) ? btnState[b] : 0); };
      b.LostFocus += delegate { set(btnState.ContainsKey(b) ? btnState[b] : 0); };
      b.EnabledChanged += delegate { set(0); };
      b.Paint += PaintButton;
      b.Disposed += delegate { btnPrimary.Remove(b); btnState.Remove(b); };
    }
    // focus ring only after keyboard use (Tab), not after a mouse click
    public static bool lastKeyNav;
    // Windows hides focus marks until the keyboard is used (Tab, arrows): we do the same - no ring after a mouse click
    static readonly System.Reflection.PropertyInfo focusCuesProp = typeof(Control).GetProperty("ShowFocusCues", System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.NonPublic);
    static bool FocusCues(Control c) { try { return focusCuesProp != null && (bool)focusCuesProp.GetValue(c, null); } catch { return false; } }
        static void PaintButton(object sender, PaintEventArgs e) {
      var b = (ButtonBase)sender; var g = e.Graphics; bool pri; if (!btnPrimary.TryGetValue(b, out pri)) return;
      int st; btnState.TryGetValue(b, out st);
      Color back = BackOf(b.Parent);
      g.Clear(back); Quality(g);
      var r = new RectangleF(0.5f, 0.5f, b.Width - 1.5f, b.Height - 1.5f);
      float rad = Math.Min(r.Height * 0.3f, 10 * Scale);
      Color fill, text, border = Color.Empty;
      if (!b.Enabled) { fill = Alpha(Ink, 12); text = Alpha(Muted, 150); }
      else if (pri) { fill = st == 2 ? AccentDeep : st == 1 ? Mix(Accent, AccentLight, 0.25) : Accent; text = OnColor(fill); }
      else { fill = st == 2 ? Alpha(Ink, 30) : st == 1 ? Alpha(Ink, 18) : Alpha(Ink, 7); text = Ink; border = Alpha(Line, 255); }
      using (var path = Round(r, rad)) {
        using (var br = new SolidBrush(fill)) g.FillPath(br, path);
        if (border != Color.Empty) using (var pen = new Pen(border, 1f)) g.DrawPath(pen, path);
        if (b.Focused && FocusCues(b)) using (var pen = new Pen(pri ? OnColor(Accent) : Accent, 2f * Scale)) { var fr = r; fr.Inflate(-2.5f * Scale, -2.5f * Scale); using (var fp = Round(fr, Math.Max(1, rad - 2 * Scale))) g.DrawPath(pen, fp); }
      }
      TextRenderer.DrawText(g, b.Text, b.Font, Rectangle.Round(r), text, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis | TextFormatFlags.SingleLine);
    }

    // ---- drop-down list painted completely by us (no light Windows frame): rounded field, text, chevron
    class ComboSkin : NativeWindow {
      readonly ComboBox cb; bool hot;
      public ComboSkin(ComboBox c) {
        cb = c;
        if (c.IsHandleCreated) AssignHandle(c.Handle);
        c.HandleCreated += delegate { AssignHandle(cb.Handle); };
        c.HandleDestroyed += delegate { ReleaseHandle(); };
        c.MouseEnter += delegate { hot = true; cb.Invalidate(); };
        c.MouseLeave += delegate { hot = false; cb.Invalidate(); };
        c.GotFocus += delegate { cb.Invalidate(); }; c.LostFocus += delegate { cb.Invalidate(); };
        c.SelectedIndexChanged += delegate { cb.Invalidate(); };
      }
      protected override void WndProc(ref Message m) {
        base.WndProc(ref m);
        if (m.Msg == 0x000F || m.Msg == 0x0085 || m.Msg == 0x0014) {   // WM_PAINT, WM_NCPAINT, WM_ERASEBKGND
          try { using (var g = Graphics.FromHwnd(cb.Handle)) Draw(g); } catch { }
        }
      }
      void Draw(Graphics g) {
        Quality(g);
        var r = new RectangleF(0, 0, cb.Width, cb.Height);
        Color back = BackOf(cb.Parent);
        using (var b = new SolidBrush(back)) g.FillRectangle(b, r);
        var fr = new RectangleF(0.5f, 0.5f, cb.Width - 1.5f, cb.Height - 1.5f);
        using (var p = Round(fr, Math.Min(8 * Scale, fr.Height * 0.3f))) {
          using (var b = new SolidBrush(FieldBack)) g.FillPath(b, p);
          using (var pen = new Pen(cb.Focused ? Accent : hot ? Mix(Line, Muted, 0.45) : Line, cb.Focused ? 1.6f : 1f)) g.DrawPath(pen, p);
        }
        float cx = cb.Width - 16 * Scale, cy = cb.Height / 2f, s = 4 * Scale;
        using (var pen = new Pen(cb.Enabled ? Muted : Alpha(Muted, 120), 1.6f * Scale)) { pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round; g.DrawLines(pen, new[] { new PointF(cx - s, cy - s * 0.5f), new PointF(cx, cy + s * 0.5f), new PointF(cx + s, cy - s * 0.5f) }); }
        string main = "", note; if (cb.SelectedIndex >= 0) SplitItem(cb.GetItemText(cb.SelectedItem), out main, out note);
        var tr = new Rectangle((int)(12 * Scale), 0, cb.Width - (int)(40 * Scale), cb.Height);
        TextRenderer.DrawText(g, main, cb.Font, tr, cb.Enabled ? Ink : Muted, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);
      }
    }
    static readonly HashSet<ComboBox> skinned = new HashSet<ComboBox>();
    public static Color FieldBack { get { return Dark ? Mix(Card, Color.White, 0.035) : Color.White; } }

    // ---- text and number fields: no white Windows frame; a rounded field is drawn around them by their parent
    static readonly HashSet<Control> fieldParents = new HashSet<Control>();
    static void Fieldify(Control c) {
      var tb = c as TextBox; var nud = c as NumericUpDown;
      if (tb != null) { if (tb.Multiline) return; tb.BorderStyle = BorderStyle.None; Inset(tb); }
      else if (nud != null) { nud.BorderStyle = BorderStyle.None; if (nud.Controls.Count > 1) Inset(nud.Controls[1]); }
      else return;
      c.BackColor = FieldBack; c.ForeColor = Ink;
      c.GotFocus += delegate { if (c.Parent != null) c.Parent.Invalidate(FieldRect(c)); };
      c.LostFocus += delegate { if (c.Parent != null) c.Parent.Invalidate(FieldRect(c)); };
      c.EnabledChanged += delegate { if (c.Parent != null) c.Parent.Invalidate(FieldRect(c)); };
      c.VisibleChanged += delegate { if (c.Parent != null) c.Parent.Invalidate(); };
      c.LocationChanged += delegate { if (c.Parent != null) c.Parent.Invalidate(); };
      var par = c.Parent; if (par == null || fieldParents.Contains(par)) return;
      fieldParents.Add(par);
      par.Paint += delegate(object s, PaintEventArgs e) {
        var g = e.Graphics; Quality(g);
        foreach (Control ch in ((Control)s).Controls) {
          if (!ch.Visible) continue;
          bool isField = (ch is TextBox && !((TextBox)ch).Multiline && ((TextBox)ch).BorderStyle == BorderStyle.None) || (ch is NumericUpDown && ((NumericUpDown)ch).BorderStyle == BorderStyle.None);
          if (!isField) continue;
          var fr0 = FieldRect(ch);
          foreach (Control sib in ((Control)s).Controls) {
            var lb = sib as Label;
            if (lb != null && lb.Visible && lb.BackColor != Color.Transparent && lb.Bounds.IntersectsWith(fr0)) { try { lb.BackColor = Color.Transparent; } catch { } }
          }
          var r = (RectangleF)fr0; r.Width -= 1; r.Height -= 1;
          using (var p = Round(r, Math.Min(8 * Scale, r.Height * 0.3f))) {
            using (var b = new SolidBrush(ch.Enabled ? FieldBack : Alpha(Ink, 8))) g.FillPath(b, p);
            using (var pen = new Pen(ch.Focused ? Accent : Line, ch.Focused ? 1.6f : 1f)) g.DrawPath(pen, p);
          }
        }
      };
      par.Invalidate();
    }
    // the field keeps the control's own width (lines up with the drop-down lists); height about 30 px at 100 %
    static Rectangle FieldRect(Control c) { int py = Math.Max((int)(3 * Scale), (int)((30 * Scale - c.Height) / 2)); return new Rectangle(c.Left - 1, c.Top - py, c.Width + 2, c.Height + py * 2); }
    static void Inset(Control edit) {
      int m = (int)(10 * Scale);
      EventHandler set = delegate { try { SendMessage(edit.Handle, 0xD3, (IntPtr)3, (IntPtr)((m & 0xFFFF) | (m << 16))); } catch { } };
      if (edit.IsHandleCreated) set(null, EventArgs.Empty); edit.HandleCreated += set;
    }

    // ---- lists: dark header row instead of the white Windows header, last column fills the width (no sideways scroll bar)
    static readonly HashSet<ListView> lists = new HashSet<ListView>();
    // a row in a list with check boxes that cannot be ticked shows no box at all
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct LVITEM { public int mask, iItem, iSubItem, state, stateMask; public IntPtr pszText; public int cchTextMax, iImage; public IntPtr lParam; public int iIndent, iGroupId, cColumns; public IntPtr puColumns; }
    [DllImport("user32.dll", EntryPoint = "SendMessageW")] static extern IntPtr SendItem(IntPtr h, int msg, IntPtr w, ref LVITEM l);
    // rows that cannot be ticked show no check box at all. The rows are remembered per list and the box is removed again
    // whenever Windows draws the row (it would otherwise come back after the window is shown or the list is redrawn)
    static readonly Dictionary<ListView, HashSet<int>> noCheck = new Dictionary<ListView, HashSet<int>>();
    public static void ClearHidden(ListView lv) { HashSet<int> h; if (noCheck.TryGetValue(lv, out h)) h.Clear(); }
    public static void HideCheck(ListView lv, int index) {
      HashSet<int> h;
      if (!noCheck.TryGetValue(lv, out h)) {
        h = new HashSet<int>(); noCheck[lv] = h; lv.Disposed += delegate { noCheck.Remove(lv); };
        lv.HandleCreated += delegate { foreach (int i in noCheck[lv]) RemoveBox(lv, i); };
        lv.DrawItem += delegate(object s, DrawListViewItemEventArgs e) { if (noCheck[lv].Contains(e.ItemIndex)) RemoveBox(lv, e.ItemIndex); };
      }
      h.Add(index); RemoveBox(lv, index);
    }
    static void RemoveBox(ListView lv, int index) {
      try { if (!lv.IsHandleCreated || index >= lv.Items.Count) return; var it = new LVITEM(); it.stateMask = 0xF000; it.state = 0; SendItem(lv.Handle, 0x102B, (IntPtr)index, ref it); } catch { }
    }
    public static void StyleList(ListView lv) {
      if (lv == null || lists.Contains(lv) || lv.View != View.Details) return;
      lists.Add(lv);
      lv.OwnerDraw = true;
      // the header row is wider than the columns (above the scroll bar): its empty rest is drawn by Windows - in the dark theme dark, not white
      EventHandler hdr = delegate { try { IntPtr h = SendMessage(lv.Handle, 0x101F, IntPtr.Zero, IntPtr.Zero); if (h != IntPtr.Zero) SetWindowTheme(h, Dark ? "DarkMode_ItemsView" : "ItemsView", null); } catch { } };
      if (lv.IsHandleCreated) hdr(null, EventArgs.Empty); lv.HandleCreated += hdr;
      lv.DrawColumnHeader += delegate(object s, DrawListViewColumnHeaderEventArgs e) {
        using (var b = new SolidBrush(Card)) e.Graphics.FillRectangle(b, e.Bounds);
        using (var pen = new Pen(Line)) e.Graphics.DrawLine(pen, e.Bounds.Left, e.Bounds.Bottom - 1, e.Bounds.Right, e.Bounds.Bottom - 1);
        var r = e.Bounds; r.Inflate(-(int)(6 * Scale), 0);
        TextRenderer.DrawText(e.Graphics, e.Header.Text.ToUpperInvariant(), new Font(lv.Font.FontFamily, lv.Font.Size * 0.82f, FontStyle.Bold), r, Muted, TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
      };
      lv.DrawItem += delegate(object s, DrawListViewItemEventArgs e) { e.DrawDefault = true; };
      lv.DrawSubItem += delegate(object s, DrawListViewSubItemEventArgs e) { e.DrawDefault = true; };
      EventHandler fit = delegate {
        try {
          if (lv.Columns.Count == 0) return;
          int used = 0; for (int i = 0; i < lv.Columns.Count - 1; i++) used += lv.Columns[i].Width;
          int w = lv.ClientSize.Width - used - 2; if (w > 40) lv.Columns[lv.Columns.Count - 1].Width = w;
        } catch { }
      };
      lv.Resize += fit; lv.ColumnWidthChanged += delegate { };
      lv.Layout += delegate { fit(null, EventArgs.Empty); };
    }

    // ---- tabs: a calm row of words with an accent line under the chosen one (no grey Windows tab frames)
    public static void StyleTabs(TabControl tc) {
      tc.DrawMode = TabDrawMode.OwnerDrawFixed; tc.SizeMode = TabSizeMode.Fixed;
      int w = (int)(150 * Scale);
      using (var g = tc.CreateGraphics()) foreach (TabPage tp in tc.TabPages) w = Math.Max(w, TextRenderer.MeasureText(g, tp.Text, tc.Font).Width + (int)(36 * Scale));
      tc.ItemSize = new Size(w, (int)(40 * Scale)); tc.Padding = new Point(0, 0);
      tc.DrawItem += delegate(object s, DrawItemEventArgs e) {
        var g = e.Graphics; var r = tc.GetTabRect(e.Index); bool sel = e.Index == tc.SelectedIndex;
        Color back = tc.Parent != null ? tc.Parent.BackColor : Bg2;
        using (var b = new SolidBrush(back)) g.FillRectangle(b, new Rectangle(r.X - 2, r.Y - 2, r.Width + 4, r.Height + 4));
        if (e.Index == tc.TabCount - 1) using (var b = new SolidBrush(back)) g.FillRectangle(b, new Rectangle(r.Right, 0, tc.Width - r.Right, r.Bottom + 2));
        TextRenderer.DrawText(g, tc.TabPages[e.Index].Text, sel ? new Font(tc.Font, FontStyle.Bold) : tc.Font, r, sel ? Ink : Muted, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
        if (sel) using (var b = new SolidBrush(Accent)) g.FillRectangle(b, r.X + r.Width * 0.2f, r.Bottom - 3 * Scale, r.Width * 0.6f, 3 * Scale);
      };
      tc.SelectedIndexChanged += delegate { tc.Invalidate(); };
    }

    public static void ModernizeOne(Control c) {
      try {
        var cb = c as ComboBox;
        if (cb != null) {
          StyleCombo(cb); Theme(cb, Dark ? "DarkMode_CFD" : "Explorer");
          if (cb.DropDownStyle == ComboBoxStyle.DropDownList && !skinned.Contains(cb)) { skinned.Add(cb); new ComboSkin(cb); cb.Disposed += delegate { skinned.Remove(cb); }; }
          return;
        }
        if (c is TextBox || c is NumericUpDown) Fieldify(c);
        var ck = c as CheckBox;
        if (ck != null && ck.Appearance == Appearance.Normal && ck.FlatStyle != FlatStyle.Flat) {
          ck.FlatStyle = FlatStyle.Flat; ck.FlatAppearance.BorderColor = Mix(Line, Muted, 0.5);
          ck.FlatAppearance.CheckedBackColor = Accent; ck.FlatAppearance.MouseOverBackColor = Alpha(Accent, 40);
          return;
        }
        var nud = c as NumericUpDown;
        if (nud != null) { if (nud.Controls.Count > 0) Theme(nud.Controls[0], Dark ? "DarkMode_Explorer" : "Explorer"); return; }
        var lv = c as ListView;
        if (lv != null) { lv.GridLines = false; lv.BorderStyle = BorderStyle.None; Theme(lv, Dark ? "DarkMode_ItemsView" : "Explorer"); StyleList(lv); return; }
        var bb = c as Button;
        if (bb != null && bb.FlatStyle == FlatStyle.Flat && !btnPrimary.ContainsKey(bb)) { RoundButton(bb, bb.FlatAppearance.BorderSize == 0); return; }
        var sc = c as ScrollableControl;
        if ((sc != null && sc.AutoScroll) || c is ListView || c is TreeView || c is RichTextBox || (c is TextBox && ((TextBox)c).Multiline))
          Theme(c, Dark ? "DarkMode_Explorer" : "Explorer");
      } catch { }
    }
    // light <-> dark without restarting: every control that uses an old colour gets the matching new one
    public static void Retheme(Control c, Dictionary<int, Color> map) {
      if (c == null) return;
      try {
        Color n;
        if (c.BackColor.A == 255 && map.TryGetValue(c.BackColor.ToArgb(), out n)) c.BackColor = n;
        if (map.TryGetValue(c.ForeColor.ToArgb(), out n)) c.ForeColor = n;
        var bb = c as ButtonBase;
        if (bb != null && bb.FlatStyle == FlatStyle.Flat) {
          var fa = bb.FlatAppearance;
          if (fa.BorderColor.A == 255 && map.TryGetValue(fa.BorderColor.ToArgb(), out n)) fa.BorderColor = n;
          if (fa.MouseOverBackColor.A == 255 && map.TryGetValue(fa.MouseOverBackColor.ToArgb(), out n)) fa.MouseOverBackColor = n;
          if (fa.MouseDownBackColor.A == 255 && map.TryGetValue(fa.MouseDownBackColor.ToArgb(), out n)) fa.MouseDownBackColor = n;
          if (fa.CheckedBackColor.A == 255 && map.TryGetValue(fa.CheckedBackColor.ToArgb(), out n)) fa.CheckedBackColor = n;
          if (c is CheckBox && ((CheckBox)c).Appearance == Appearance.Normal) { fa.BorderColor = Mix(Line, Muted, 0.5); fa.CheckedBackColor = Accent; fa.MouseOverBackColor = Alpha(Accent, 40); }
        }
        var lv = c as ListView;
        if (lv != null) {
          foreach (ListViewItem it in lv.Items) {
            if (map.TryGetValue(it.ForeColor.ToArgb(), out n)) it.ForeColor = n;
            if (map.TryGetValue(it.BackColor.ToArgb(), out n)) it.BackColor = n;
            foreach (ListViewItem.ListViewSubItem si in it.SubItems) {
              if (map.TryGetValue(si.ForeColor.ToArgb(), out n)) si.ForeColor = n;
              if (map.TryGetValue(si.BackColor.ToArgb(), out n)) si.BackColor = n;
            }
          }
          Theme(lv, Dark ? "DarkMode_ItemsView" : "Explorer");
        }
        else if (c is ComboBox) Theme(c, Dark ? "DarkMode_CFD" : "Explorer");
        else if (c is NumericUpDown) { if (c.Controls.Count > 0) Theme(c.Controls[0], Dark ? "DarkMode_Explorer" : "Explorer"); }
        else {
          var sc = c as ScrollableControl;
          if ((sc != null && sc.AutoScroll) || c is TreeView || c is RichTextBox || (c is TextBox && ((TextBox)c).Multiline)) Theme(c, Dark ? "DarkMode_Explorer" : "Explorer");
        }
        var f = c as Form; if (f != null && f.IsHandleCreated) StyleWindow(f);
        foreach (Control ch in c.Controls) Retheme(ch, map);
        c.Invalidate();
      } catch { }
    }
    // ---- speech for blind people
    [DllImport("user32.dll")] static extern bool SystemParametersInfo(int action, int param, ref bool value, int ini);
    // true while a screen reader (NVDA, JAWS, Narrator ...) is running: then our announcements go to it, not to a second voice
    public static bool ScreenReaderActive() { try { bool on = false; SystemParametersInfo(0x0046, 0, ref on, 0); return on; } catch { return false; } }
    // hands a sentence to the running screen reader (UI Automation notification, Windows 10/11, .NET 4.8); false if not possible
    public static bool Announce(Control c, string text) {
      try {
        if (c == null || c.IsDisposed || string.IsNullOrEmpty(text)) return false;
        var ao = c.AccessibilityObject;
        foreach (var m in ao.GetType().GetMethods()) {
          if (m.Name != "RaiseAutomationNotification") continue;
          var ps = m.GetParameters(); if (ps.Length != 3) continue;
          object kind = Enum.Parse(ps[0].ParameterType, "Other"), proc = Enum.Parse(ps[1].ParameterType, "ImportantMostRecent");
          object r = m.Invoke(ao, new object[] { kind, proc, text });
          return r is bool ? (bool)r : true;
        }
      } catch { }
      return false;
    }
    public static void StyleCombo(ComboBox cb) {
      if (cb.DropDownStyle != ComboBoxStyle.DropDownList || cb.DrawMode != DrawMode.Normal) return;
      cb.DrawMode = DrawMode.OwnerDrawFixed; cb.FlatStyle = FlatStyle.Standard;   // the Windows theme (dark or light) draws frame and arrow
      cb.ItemHeight = (int)Math.Round(22 * Scale); cb.BackColor = Card; cb.ForeColor = Ink;
      cb.DrawItem += DrawComboItem;
      try {
        int w = cb.Width;
        using (var g = cb.CreateGraphics()) foreach (object o in cb.Items) { string m, n; SplitItem(cb.GetItemText(o), out m, out n); w = Math.Max(w, TextRenderer.MeasureText(g, m + "      " + n, cb.Font).Width + (int)(40 * Scale)); }
        cb.DropDownWidth = Math.Min(w, (int)(760 * Scale));
      } catch { }
    }
    // "Category | Model · note" -> main text (model) and a quiet note (category, note)
    static void SplitItem(string s, out string main, out string note) {
      main = s; note = "";
      int bar = s.IndexOf(" | ");
      if (bar < 0) return;
      string cat = s.Substring(0, bar).Trim(), rest = s.Substring(bar + 3).Trim();
      if (rest.StartsWith("–") || rest.StartsWith("-")) { main = cat; note = rest.TrimStart('–', '-', ' '); return; }
      int dot = rest.IndexOf(" · ");
      if (dot >= 0) { main = rest.Substring(0, dot).Trim(); note = cat + " · " + rest.Substring(dot + 3).Trim(); }
      else { main = rest; note = cat; }
    }
    static void DrawComboItem(object sender, DrawItemEventArgs e) {
      var cb = (ComboBox)sender; var g = e.Graphics; var r = e.Bounds;
      bool edit = (e.State & DrawItemState.ComboBoxEdit) != 0, sel = (e.State & DrawItemState.Selected) != 0 && !edit;
      using (var b = new SolidBrush(sel ? Mix(Card, Accent, Dark ? 0.32 : 0.16) : Card)) g.FillRectangle(b, r);
      if (e.Index < 0) return;
      string main, note; SplitItem(cb.GetItemText(cb.Items[e.Index]), out main, out note);
      int pad = (int)(8 * Scale);
      var flags = TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine;
      int mw = TextRenderer.MeasureText(g, main, cb.Font, r.Size, flags).Width;
      int noteX = r.X + pad + mw + (int)(18 * Scale);
      var mr = new Rectangle(r.X + pad, r.Y, Math.Max(10, (edit || note.Length == 0 ? r.Width - pad * 2 : Math.Min(mw, r.Width - pad * 2))), r.Height);
      TextRenderer.DrawText(g, main, cb.Font, mr, Ink, flags);
      if (!edit && note.Length > 0 && noteX < r.Right - 40) {
        using (var nf = new Font(cb.Font.FontFamily, cb.Font.Size * 0.88f, FontStyle.Regular, cb.Font.Unit))
          TextRenderer.DrawText(g, note, nf, new Rectangle(noteX, r.Y, r.Right - pad - noteX, r.Height), Muted, (flags & ~TextFormatFlags.Left) | TextFormatFlags.Right);
      }
    }

    // "Line one|line two with *accent*": lines split at |, starred words in the accent colour
    public static float DrawRich(Graphics g, string text, float x, float y, float px, bool draw) {
      if (string.IsNullOrEmpty(text)) return y;
      using (var f = F(px, true)) using (var ink = new SolidBrush(Ink)) using (var acc = new SolidBrush(AccentText)) {
        var sf = StringFormat.GenericTypographic; sf.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces;
        foreach (string line in text.Split('|')) {
          float cx = x; string[] parts = line.Split('*');
          for (int i = 0; i < parts.Length; i++) {
            if (parts[i].Length == 0) continue;
            if (draw) g.DrawString(parts[i], f, i % 2 == 1 ? acc : ink, cx, y, sf);
            cx += g.MeasureString(parts[i], f, 10000, sf).Width;
          }
          y += px * 1.18f;
        }
      }
      return y;
    }

    public static Font F(float px, bool bold) {
      string fam = bold ? FontFamilyDisplay : FontFamilyName;
      try { return new Font(fam, Math.Max(6f, px), bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel); }
      catch (ArgumentException) { return new Font("Segoe UI", Math.Max(6f, px), bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel); }
    }

    // calmer weights for headlines and big numbers (fall back to the normal family)
    public static Font FS(float px) { return Fam("Segoe UI Semibold", px, true); }
    public static Font FL(float px) { return Fam("Segoe UI Light", px, false); }
    static Font Fam(string fam, float px, bool boldFallback) {
      try { var f = new Font(fam, Math.Max(6f, px), FontStyle.Regular, GraphicsUnit.Pixel); if (f.Name == fam) return f; f.Dispose(); } catch (ArgumentException) { }
      return F(px, boldFallback);
    }

    public static GraphicsPath Round(RectangleF r, float rad) {
      var p = new GraphicsPath(); float d = Math.Min(rad * 2, Math.Min(r.Width, r.Height));
      if (d < 1) { p.AddRectangle(r); return p; }
      p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
      p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90); p.CloseFigure(); return p;
    }

    public static void Quality(Graphics g) {
      g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
      g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
      g.CompositingQuality = CompositingQuality.HighQuality;
    }

    // background: soft vertical gradient plus a warm glow behind the gauge
    public static void PaintBackground(Graphics g, Rectangle r, PointF glow, float glowR) {
      // one solid colour: a gradient over a few dark shades shows visible steps on many screens
      using (var b = new SolidBrush(Bg)) g.FillRectangle(b, r);
      // no glow: faint radial gradients show visible rings ("banding") on dark screens
    }

    // logo: "PING" silver (dark text in light mode), "dBm" in the accent colour
    public static void DrawLogo(Graphics g, float x, float y, float h, float alpha) {
      if (WmPing == null || WmDbm == null) {
        using (var f = F(h * 0.9f, true)) using (var b = new SolidBrush(Alpha(Ink, (int)(255 * alpha)))) g.DrawString("PINGdBm", f, b, x, y);
        return;
      }
      float s = h / WmPing.Height, w1 = WmPing.Width * s, w2 = WmDbm.Width * s;
      using (var ia = new ImageAttributes()) {
        var m = new ColorMatrix(); m.Matrix33 = alpha;
        if (!Dark) { m.Matrix00 = 0.16f; m.Matrix11 = 0.12f; m.Matrix22 = 0.1f; }
        ia.SetColorMatrix(m);
        g.DrawImage(WmPing, new Rectangle((int)x, (int)y, (int)w1, (int)h), 0, 0, WmPing.Width, WmPing.Height, GraphicsUnit.Pixel, ia);
      }
      var cop = Copper(Dark);
      using (var ia = new ImageAttributes()) {
        var m = new ColorMatrix(); m.Matrix33 = alpha; ia.SetColorMatrix(m);
        g.DrawImage(cop, new Rectangle((int)(x + w1), (int)y, (int)w2, (int)h), 0, 0, cop.Width, cop.Height, GraphicsUnit.Pixel, ia);
      }
    }
    // the "dBm" part coloured once like brushed copper: light amber at the top, deep copper at the bottom, a faint highlight in the middle
    static Bitmap copperDark, copperLight;
    static Bitmap Copper(bool dark) {
      var cache = dark ? copperDark : copperLight; if (cache != null) return cache;
      var src = new Bitmap(WmDbm); var bmp = new Bitmap(src.Width, src.Height, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
      Color top = dark ? C(255, 186, 104) : C(214, 110, 32), mid = dark ? C(255, 214, 160) : C(232, 140, 60), bot = dark ? C(226, 112, 34) : C(160, 70, 18);
      for (int yy = 0; yy < src.Height; yy++) {
        double t = (double)yy / Math.Max(1, src.Height - 1);
        Color c = t < 0.42 ? Mix(top, mid, t / 0.42) : Mix(mid, bot, (t - 0.42) / 0.58);
        for (int xx = 0; xx < src.Width; xx++) {
          var p = src.GetPixel(xx, yy); int a = p.A * Math.Max(p.R, Math.Max(p.G, p.B)) / 255;
          bmp.SetPixel(xx, yy, Color.FromArgb(a, c));
        }
      }
      src.Dispose(); if (dark) copperDark = bmp; else copperLight = bmp; return bmp;
    }
    public static float LogoWidth(float h) { if (WmPing == null || WmDbm == null) return h * 4.6f; return (WmPing.Width + WmDbm.Width) * h / WmPing.Height; }

    // white mask image drawn in a colour; brightness < 1 darkens it ("still in the shadow")
    public static void DrawTinted(Graphics g, Image img, RectangleF dst, Color c, float alpha, float bright) {
      using (var ia = new ImageAttributes()) {
        var m = new ColorMatrix();
        m.Matrix00 = c.R / 255f * bright; m.Matrix11 = c.G / 255f * bright; m.Matrix22 = c.B / 255f * bright; m.Matrix33 = alpha;
        ia.SetColorMatrix(m);
        g.DrawImage(img, Rectangle.Round(dst), 0, 0, img.Width, img.Height, GraphicsUnit.Pixel, ia);
      }
    }

    // gauge: 240 degree arc from bottom left over the top to bottom right, logarithmic scale
    public static double ScaleMax = 3000;   // kept for compatibility; the scale is defined by ScaleLabels
    // scale marks at equal distances (like the well-known speed tests); between two marks the scale is linear
    public static double[] ScaleLabels = { 0, 5, 10, 25, 50, 100, 250, 500, 1000, 3000 };
    public static double Frac(double v) {
      if (double.IsNaN(v) || v <= 0) return 0;
      var L = ScaleLabels; int n = L.Length;
      if (v >= L[n - 1]) return 1;
      for (int i = 0; i < n - 1; i++) if (v <= L[i + 1]) return (i + (v - L[i]) / (L[i + 1] - L[i])) / (n - 1);
      return 1;
    }
    static string ScaleText(double l) {
      if (l < 1000) return l.ToString("0");
      return (l / 1000).ToString("0.#", CultureInfo.CurrentCulture) + "k";
    }
    public static void DrawGauge(Graphics g, PointF c, float r, double frac, bool needle, float alpha) {
      // calm instrument: thin track, thin value arc, fine ticks inside, labels outside, slim needle
      int a = (int)(255 * alpha); float th = Math.Max(2f, r * 0.028f);
      var rect = new RectangleF(c.X - r, c.Y - r, r * 2, r * 2);
      using (var p = new Pen(Alpha(Track, a), th)) { p.StartCap = LineCap.Round; p.EndCap = LineCap.Round; g.DrawArc(p, rect, 150, 240); }
      float sweep = (float)(240 * Math.Max(0, Math.Min(1, frac)));
      if (sweep > 0.3f) {
        using (var lb = new LinearGradientBrush(new PointF(c.X - r, c.Y + r), new PointF(c.X + r, c.Y - r), Alpha(AccentDeep, a), Alpha(Accent, a)))
        using (var pen = new Pen(lb, th)) { pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round; g.DrawArc(pen, rect, 150, sweep); }
      }
      float r1 = r - th * 2.6f;
      int segs = ScaleLabels.Length - 1;
      for (int i = 0; i <= segs * 5; i++) {
        double ang = (150 + 240.0 * i / (segs * 5)) * Math.PI / 180; bool major = i % 5 == 0;
        float r2 = r1 - (major ? r * 0.055f : r * 0.028f);
        using (var tp = new Pen(Alpha(Tick, major ? a : a * 6 / 10), major ? Math.Max(1.2f, r * 0.007f) : Math.Max(1f, r * 0.004f))) {
          g.DrawLine(tp, c.X + r1 * (float)Math.Cos(ang), c.Y + r1 * (float)Math.Sin(ang), c.X + r2 * (float)Math.Cos(ang), c.Y + r2 * (float)Math.Sin(ang));
        }
      }
      using (var f = F(r * 0.058f, false)) using (var tb = new SolidBrush(Alpha(Muted, a))) using (var sf = new StringFormat()) {
        sf.Alignment = StringAlignment.Center; sf.LineAlignment = StringAlignment.Center;
        for (int i = 0; i <= segs; i++) {
          double ang = (150 + 240.0 * i / segs) * Math.PI / 180; float rr = r + th + r * 0.09f;
          g.DrawString(ScaleText(ScaleLabels[i]), f, tb, c.X + rr * (float)Math.Cos(ang), c.Y + rr * (float)Math.Sin(ang), sf);
        }
      }
      if (!needle) return;
      double na = (150 + 240 * Math.Max(0, Math.Min(1, frac))) * Math.PI / 180;
      float len = r1 - r * 0.015f, tail = r * 0.09f, bw = Math.Max(1.2f, r * 0.011f);
      float dx = (float)Math.Cos(na), dy = (float)Math.Sin(na), nx = -dy, ny = dx;
      Color nc = Dark ? Color.FromArgb(a, 240, 234, 228) : Color.FromArgb(a, 36, 26, 18);
      using (var nb = new SolidBrush(nc)) g.FillPolygon(nb, new PointF[] {
        new PointF(c.X - dx * tail + nx * bw * 0.6f, c.Y - dy * tail + ny * bw * 0.6f), new PointF(c.X + nx * bw, c.Y + ny * bw),
        new PointF(c.X + dx * len, c.Y + dy * len),
        new PointF(c.X - nx * bw, c.Y - ny * bw), new PointF(c.X - dx * tail - nx * bw * 0.6f, c.Y - dy * tail - ny * bw * 0.6f) });
      float hr = r * 0.038f, hi = r * 0.016f;
      using (var hb = new SolidBrush(nc)) g.FillEllipse(hb, c.X - hr, c.Y - hr, hr * 2, hr * 2);
      using (var hb = new SolidBrush(Alpha(Bg2, a))) g.FillEllipse(hb, c.X - hi, c.Y - hi, hi * 2, hi * 2);
    }

    // program icon: small gauge on a dark rounded square
    public static Bitmap MakeIcon(int size) {
      var bmp = new Bitmap(size, size);
      using (var g = Graphics.FromImage(bmp)) {
        Quality(g); g.Clear(Color.Transparent);
        using (var p = Round(new RectangleF(0, 0, size - 1, size - 1), size * 0.22f))
        using (var lb = new LinearGradientBrush(new Rectangle(0, 0, size, size), C(46, 30, 20), C(12, 8, 6), 90f)) g.FillPath(lb, p);
        bool d = Dark; Dark = true;
        float r = size * 0.34f; var c = new PointF(size * 0.5f, size * 0.6f); float th = size * 0.1f;
        var rect = new RectangleF(c.X - r, c.Y - r, r * 2, r * 2);
        using (var pen = new Pen(Track, th)) { pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round; g.DrawArc(pen, rect, 150, 240); }
        using (var lb = new LinearGradientBrush(new PointF(c.X - r, c.Y + r), new PointF(c.X + r, c.Y - r), AccentDeep, AccentLight))
        using (var pen = new Pen(lb, th)) { pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round; g.DrawArc(pen, rect, 150, 175); }
        double na = (150 + 175) * Math.PI / 180;
        using (var np = new Pen(Color.FromArgb(255, 244, 234), Math.Max(1.5f, size * 0.07f))) {
          np.StartCap = LineCap.Round; np.EndCap = LineCap.Round;
          g.DrawLine(np, c.X, c.Y, c.X + r * 0.8f * (float)Math.Cos(na), c.Y + r * 0.8f * (float)Math.Sin(na));
        }
        using (var hb = new SolidBrush(Color.FromArgb(255, 244, 234))) g.FillEllipse(hb, c.X - size * 0.06f, c.Y - size * 0.06f, size * 0.12f, size * 0.12f);
        Dark = d;
      }
      return bmp;
    }
  }

  public class ActionEventArgs : EventArgs { public string Id; public ActionEventArgs(string id) { Id = id; } }

  // ---------------------------------------------------------------- base: clickable areas, hover, drawn controls
  public class DrawnControl : Control {
    protected readonly List<KeyValuePair<RectangleF, string>> Hits = new List<KeyValuePair<RectangleF, string>>();
    protected string Hover;
    public event EventHandler<ActionEventArgs> ActionClicked;
    public DrawnControl() {
      SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
    }
    protected void Hit(RectangleF r, string id) { Hits.Add(new KeyValuePair<RectangleF, string>(r, id)); }
    protected void Hit(RectangleF r, string id, string text) { Hit(r, id); HitText[id] = text; }

    // ---- accessibility: screen readers (NVDA, JAWS, Narrator) see every drawn button and text; arrow keys move between buttons
    protected readonly Dictionary<string, string> HitText = new Dictionary<string, string>();
    public readonly Dictionary<string, string> AccessNames = new Dictionary<string, string>();   // id -> name, set by the program (e.g. tiles with their values)
    public event EventHandler FocusItemChanged;
    protected int FocusIdx = -1;
    public string NameOf(string id) {
      string s;
      if (id == null) return "";
      if (AccessNames.TryGetValue(id, out s) && !string.IsNullOrEmpty(s)) return s;
      if (HitText.TryGetValue(id, out s) && !string.IsNullOrEmpty(s)) return s;
      return "";
    }
    // texts that are only drawn (headline, values, notes): read by screen readers before the buttons
    public virtual string[] AccessTexts() { return new string[0]; }
    public List<KeyValuePair<RectangleF, string>> Actionable() {
      var l = new List<KeyValuePair<RectangleF, string>>();
      foreach (var h in Hits) if (!h.Value.StartsWith("i:") && NameOf(h.Value).Length > 0) l.Add(h);
      return l;
    }
    public string FocusedId { get { var a = Actionable(); return Focused && FocusIdx >= 0 && FocusIdx < a.Count ? a[FocusIdx].Value : null; } }
    public string FocusedName { get { return NameOf(FocusedId); } }
    protected override bool IsInputKey(Keys k) {
      if (k == Keys.Left || k == Keys.Right || k == Keys.Up || k == Keys.Down || k == Keys.Home || k == Keys.End) return true;
      return base.IsInputKey(k);
    }
    public void MoveFocus(int idx) {
      var a = Actionable(); if (a.Count == 0) { FocusIdx = -1; return; }
      FocusIdx = ((idx % a.Count) + a.Count) % a.Count; Invalidate();
      try { AccessibilityNotifyClients(AccessibleEvents.Focus, AccessTexts().Length + FocusIdx); AccessibilityNotifyClients(AccessibleEvents.Selection, AccessTexts().Length + FocusIdx); } catch { }
      var ev = FocusItemChanged; if (ev != null) ev(this, EventArgs.Empty);
    }
    protected override void OnKeyDown(KeyEventArgs e) {
      base.OnKeyDown(e);
      if (e.KeyCode == Keys.Right || e.KeyCode == Keys.Down) { MoveFocus(FocusIdx + 1); e.Handled = true; }
      else if (e.KeyCode == Keys.Left || e.KeyCode == Keys.Up) { MoveFocus(FocusIdx < 0 ? -1 : FocusIdx - 1); e.Handled = true; }
      else if (e.KeyCode == Keys.Home) { MoveFocus(0); e.Handled = true; }
      else if (e.KeyCode == Keys.End) { MoveFocus(-1); e.Handled = true; }
      else if ((e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) && FocusedId != null) { string id = FocusedId; e.Handled = true; e.SuppressKeyPress = true; Raise(id); }
    }
    protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Invalidate(); }
    protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); FocusIdx = -1; Invalidate(); }
    // visible focus ring for keyboard users (only while the control has the keyboard focus)
    protected void PaintFocus(Graphics g) {
      var a = Actionable(); if (!Focused || FocusIdx < 0 || FocusIdx >= a.Count) return;
      var r = a[FocusIdx].Key; r.Inflate(3 * U, 3 * U);
      using (var p = Glut.Round(r, 8 * U)) using (var pen = new Pen(Glut.Accent, 2.2f * U)) g.DrawPath(pen, p);
    }
    protected override AccessibleObject CreateAccessibilityInstance() { return new DrawnAccessible(this); }
    // soft appearance after the start animation: the content comes up from the page background
    Stopwatch fadeClock; double fadeSecs; Timer fadeTimer;
    public void StartFadeIn(double secs) {
      fadeSecs = secs; fadeClock = Stopwatch.StartNew();
      if (fadeTimer == null) { fadeTimer = new Timer(); fadeTimer.Interval = 15; fadeTimer.Tick += delegate { Invalidate(); if (fadeClock == null || fadeClock.Elapsed.TotalSeconds > fadeSecs) { fadeTimer.Stop(); fadeClock = null; Invalidate(); } }; }
      fadeTimer.Start(); Invalidate();
    }
    protected void PaintFadeIn(Graphics g) {
      if (fadeClock == null) return;
      double q = Math.Min(1, fadeClock.Elapsed.TotalSeconds / fadeSecs), a = 1 - q * q * (3 - 2 * q);
      if (a <= 0.01) return;
      using (var b = new SolidBrush(Glut.Alpha(Glut.Bg, (int)(255 * a)))) g.FillRectangle(b, ClientRectangle);
    }

    class DrawnAccessible : ControlAccessibleObject {
      readonly DrawnControl o;
      public DrawnAccessible(DrawnControl owner) : base(owner) { o = owner; }
      public override AccessibleRole Role { get { return AccessibleRole.Grouping; } }
      public override string Name { get { return string.IsNullOrEmpty(o.AccessibleName) ? "PINGdBm" : o.AccessibleName; } set { } }
      public override int GetChildCount() { return o.AccessTexts().Length + o.Actionable().Count; }
      public override AccessibleObject GetChild(int i) {
        var t = o.AccessTexts(); var a = o.Actionable();
        if (i < 0) return null;
        if (i < t.Length) return new Item(this, o, i, Clean(t[i]), null, o.ClientRectangle);
        i -= t.Length; if (i >= a.Count) return null;
        return new Item(this, o, t.Length + i, Clean(o.NameOf(a[i].Value)), a[i].Value, Rectangle.Round(a[i].Key));
      }
      public override AccessibleObject GetFocused() { var a = o.Actionable(); if (o.Focused && o.FocusIdx >= 0 && o.FocusIdx < a.Count) return GetChild(o.AccessTexts().Length + o.FocusIdx); return base.GetFocused(); }
      public override AccessibleObject HitTest(int x, int y) {
        var pt = o.PointToClient(new Point(x, y)); var a = o.Actionable();
        for (int i = a.Count - 1; i >= 0; i--) if (a[i].Key.Contains(pt)) return GetChild(o.AccessTexts().Length + i);
        return base.HitTest(x, y);
      }
    }
    // symbols that only decorate (tick, arrows, dots) are not read aloud
    static string Clean(string t) {
      if (string.IsNullOrEmpty(t)) return "";
      var sb = new System.Text.StringBuilder();
      foreach (char ch in t) { if ("\u2713\u2197\u203A\u25BE\u25CF\u00B7\u2192".IndexOf(ch) >= 0) sb.Append(ch == '\u00B7' ? ',' : ' '); else sb.Append(ch); }
      return System.Text.RegularExpressions.Regex.Replace(sb.ToString(), @"\s+", " ").Trim();
    }
    class Item : AccessibleObject {
      readonly AccessibleObject parent; readonly DrawnControl o; readonly int index; readonly string name, id; readonly Rectangle rect;
      public Item(AccessibleObject p, DrawnControl owner, int i, string n, string hid, Rectangle r) { parent = p; o = owner; index = i; name = n; id = hid; rect = r; }
      public override string Name { get { return name; } set { } }
      public override AccessibleRole Role { get { return id == null ? AccessibleRole.StaticText : AccessibleRole.PushButton; } }
      public override Rectangle Bounds { get { try { return o.RectangleToScreen(rect); } catch { return Rectangle.Empty; } } }
      public override AccessibleObject Parent { get { return parent; } }
      public override string DefaultAction { get { return id == null ? null : Glut.PressWord; } }
      public override void DoDefaultAction() { if (id != null) o.BeginInvoke((MethodInvoker)delegate { o.Raise(id); }); }
      public override AccessibleStates State { get {
        var st = AccessibleStates.ReadOnly; if (id == null) return st;
        st = AccessibleStates.Focusable; if (o.Focused && o.FocusedId == id) st |= AccessibleStates.Focused;
        return st;
      } }
      public override AccessibleObject Navigate(AccessibleNavigation nav) {
        int n = parent.GetChildCount();
        if (nav == AccessibleNavigation.Next || nav == AccessibleNavigation.Down || nav == AccessibleNavigation.Right) return index + 1 < n ? parent.GetChild(index + 1) : null;
        if (nav == AccessibleNavigation.Previous || nav == AccessibleNavigation.Up || nav == AccessibleNavigation.Left) return index > 0 ? parent.GetChild(index - 1) : null;
        return base.Navigate(nav);
      }
    }
    protected string HitAt(Point p) { for (int i = Hits.Count - 1; i >= 0; i--) if (Hits[i].Key.Contains(p)) return Hits[i].Value; return null; }
    // ids starting with "i:" are areas that only carry an explanation (help mode): no hand cursor, no click
    public event EventHandler HoverChanged;
    public string HoverId { get { return Hover; } }
    public bool HelpMode;
    protected override void OnMouseMove(MouseEventArgs e) {
      base.OnMouseMove(e); string h = HitAt(e.Location);
      Cursor = h != null && !h.StartsWith("i:") ? Cursors.Hand : (HelpMode ? Cursors.Help : Cursors.Default);   // help mode: buttons still work
      if (h != Hover) { Hover = h; Invalidate(); var ev = HoverChanged; if (ev != null) ev(this, EventArgs.Empty); }
    }
    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); if (Hover != null) { Hover = null; Invalidate(); var ev = HoverChanged; if (ev != null) ev(this, EventArgs.Empty); } }
    protected override void OnMouseClick(MouseEventArgs e) {
      base.OnMouseClick(e); string h = HitAt(e.Location);
      if (h != null && !h.StartsWith("i:") && e.Button == MouseButtons.Left) Raise(h);
    }
    public void Raise(string id) { var ev = ActionClicked; if (ev != null) ev(this, new ActionEventArgs(id)); }
    protected float U { get { return Glut.Scale; } }

    protected void Button(Graphics g, RectangleF r, string text, string id, int kind, string icon) {
      // kind 0 primary (accent), 1 grey, 2 outline
      bool hov = Hover == id; Hit(r, id, text);
      using (var p = Glut.Round(r, r.Height * 0.22f)) {
        if (kind == 0) {
          using (var b = new SolidBrush(hov ? Glut.Mix(Glut.Accent, Glut.AccentLight, 0.25) : Glut.Accent)) g.FillPath(b, p);
        } else if (kind == 1) {
          using (var b = new SolidBrush(hov ? Glut.Mix(Glut.Grey, Glut.Ink, 0.15) : Glut.Grey)) g.FillPath(b, p);
        } else {
          using (var b = new SolidBrush(hov ? Glut.Alpha(Glut.Ink, 18) : Color.Transparent)) g.FillPath(b, p);
          using (var pen = new Pen(Glut.Line, 1.2f * U)) g.DrawPath(pen, p);
        }
      }
      Color tc = kind == 2 ? Glut.Ink : kind == 0 ? Glut.OnColor(hov ? Glut.Mix(Glut.Accent, Glut.AccentLight, 0.25) : Glut.Accent) : Color.White;
      using (var f = Glut.FS(r.Height * 0.33f)) {
        var sz = g.MeasureString(text, f); float iw = string.IsNullOrEmpty(icon) ? 0 : r.Height * 0.3f + 10 * U;
        float x = r.X + (r.Width - sz.Width - iw) / 2, cy = r.Y + r.Height / 2;
        if (icon == "play") using (var b = new SolidBrush(tc)) { float s = r.Height * 0.15f; g.FillPolygon(b, new PointF[] { new PointF(x, cy - s), new PointF(x + s * 1.7f, cy), new PointF(x, cy + s) }); }
        if (icon == "again") using (var pen = new Pen(tc, 2.2f * U)) { float s = r.Height * 0.15f; g.DrawArc(pen, x, cy - s, s * 2, s * 2, 300, 300); g.DrawLine(pen, x + s * 1.9f, cy - s * 1.2f, x + s * 1.9f, cy - s * 0.2f); }
        using (var b = new SolidBrush(tc)) g.DrawString(text, f, b, x + iw, cy - sz.Height / 2);
      }
    }
  }

  // ---------------------------------------------------------------- history file reader: one line of signal_*.csv, already converted
  public class SignalRow {
    public DateTime Time; public string Net = "", Band = "", Pos = "", Problem;
    public object Rsrp5, Sinr5, Rsrp4, Sinr4, Ping, Down, Up, Sc5, Sc4; public bool Loss;
    public bool RouterOk { get { return Net != ""; } }
    static object Num(string t) { double d; if (!string.IsNullOrEmpty(t) && double.TryParse(t.Trim().Replace(',', '.'), NumberStyles.Float, CultureInfo.InvariantCulture, out d)) return d; return null; }
    // same formula as Score in PINGdBm.ps1: 70 % signal quality (SINR), 30 % signal strength (RSRP)
    static object Score(object rsrp, object sinr) {
      double part = 0, w = 0;
      if (sinr != null) { part += 0.7 * Math.Max(0, Math.Min(1, ((double)sinr + 5) / 30.0)); w += 0.7; }
      if (rsrp != null) { part += 0.3 * Math.Max(0, Math.Min(1, ((double)rsrp + 120) / 45.0)); w += 0.3; }
      if (w == 0) return null; return (int)Math.Round(100 * part / w, MidpointRounding.ToEven);
    }
    public static SignalRow[] Read(string[] files, string timeFmt, DateTime cut) {
      var l = new List<SignalRow>();
      foreach (string f in files) {
        string[] lines; try { lines = File.ReadAllLines(f, System.Text.Encoding.UTF8); } catch { continue; }
        foreach (string line in lines) {
          var c = line.Split(';'); if (c.Length < 12) continue;
          DateTime t; if (!DateTime.TryParseExact(c[0], timeFmt, CultureInfo.InvariantCulture, DateTimeStyles.None, out t) || t < cut) continue;
          var r = new SignalRow(); r.Time = t; r.Net = c[1]; r.Band = c[2];
          r.Rsrp5 = Num(c[3]); r.Sinr5 = Num(c[4]); r.Rsrp4 = Num(c[5]); r.Sinr4 = Num(c[6]);
          r.Loss = c[7] == "LOSS"; r.Ping = r.Loss ? null : Num(c[7]); r.Down = Num(c[8]); r.Up = Num(c[9]); r.Pos = c[10];
          r.Problem = string.IsNullOrEmpty(c[11]) ? null : c[11];
          r.Sc5 = Score(r.Rsrp5, r.Sinr5); r.Sc4 = Score(r.Rsrp4, r.Sinr4);
          l.Add(r);
        }
      }
      return l.ToArray();
    }
  }

  // ---------------------------------------------------------------- continuous ping over a long period, read straight from the signal_*.csv files
  // (so a long-term report covers all days, also when PINGdBm was restarted in between)
  // ---------------------------------------------------------------- a key combination that works anywhere in Windows (e.g. Ctrl+Alt+R: "it just stuttered")
  public class HotKey : NativeWindow, IDisposable {
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, uint mod, uint vk);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);
    public event EventHandler Pressed; public bool Ok;
    public HotKey(uint mod, Keys key) { CreateHandle(new CreateParams()); Ok = RegisterHotKey(Handle, 1, mod | 0x4000, (uint)key); }
    protected override void WndProc(ref Message m) { if (m.Msg == 0x0312) { var ev = Pressed; if (ev != null) ev(this, EventArgs.Empty); } base.WndProc(ref m); }
    public void Dispose() { try { if (Handle != IntPtr.Zero) { UnregisterHotKey(Handle, 1); DestroyHandle(); } } catch { } }
  }

  public class LongStats {
    public long Rows, LossRows; public List<DateTime[]> Outages = new List<DateTime[]>();
    public double[] HourPingSum = new double[24]; public int[] HourPingN = new int[24], HourLoss = new int[24], HourN = new int[24];
    public SortedDictionary<DateTime, double[]> Slots = new SortedDictionary<DateTime, double[]>();   // hour -> {ping sum, ping n, loss, n}
    public DateTime First = DateTime.MaxValue, Last = DateTime.MinValue;
    public double Availability { get { return Rows > 0 ? 100.0 * (Rows - LossRows) / Rows : -1; } }
    public double HourPing(int h) { return HourPingN[h] > 0 ? HourPingSum[h] / HourPingN[h] : -1; }
    public double HourLossPct(int h) { return HourN[h] > 0 ? 100.0 * HourLoss[h] / HourN[h] : -1; }
    public double CoveredSeconds; public List<DateTime[]> Gaps = new List<DateTime[]>();   // gaps: no measurement (PC off, standby, app closed)
    public double CoveragePct(DateTime from, DateTime to) { double span = (to - from).TotalSeconds; return span > 0 ? Math.Min(100, 100.0 * CoveredSeconds / span) : -1; }
    public static LongStats Compute(string[] files, string timeFmt, DateTime from, DateTime to) {
      var st = new LongStats(); DateTime outStart = DateTime.MinValue, lastLoss = DateTime.MinValue, prev = DateTime.MinValue; int outN = 0;
      foreach (var r in SignalRow.Read(files, timeFmt, from)) {
        if (r.Time > to) continue;
        // coverage: a sample covers the time to the next one, as long as the gap is short (normal pace is 2 s)
        if (prev != DateTime.MinValue) {
          double gap = (r.Time - prev).TotalSeconds;
          if (gap > 0 && gap <= 15) st.CoveredSeconds += gap;
          else if (gap > 60) st.Gaps.Add(new[] { prev, r.Time });
        }
        prev = r.Time;
        st.Rows++; int h = r.Time.Hour; st.HourN[h]++;
        if (r.Time < st.First) st.First = r.Time; if (r.Time > st.Last) st.Last = r.Time;
        var slot = new DateTime(r.Time.Year, r.Time.Month, r.Time.Day, r.Time.Hour, 0, 0);
        double[] sv; if (!st.Slots.TryGetValue(slot, out sv)) { sv = new double[4]; st.Slots[slot] = sv; }
        sv[3]++;
        if (r.Loss) {
          st.LossRows++; st.HourLoss[h]++; sv[2]++;
          // consecutive losses (at most 6 s apart, no answer in between) form one outage; a single lost ping is packet loss, not an outage
          if (outStart == DateTime.MinValue || (r.Time - lastLoss).TotalSeconds > 6) { if (outStart != DateTime.MinValue && outN >= 2) st.Outages.Add(new[] { outStart, lastLoss }); outStart = r.Time; outN = 0; }
          lastLoss = r.Time; outN++;
        } else {
          // any answered sample ends a running outage
          if (outStart != DateTime.MinValue) { if (outN >= 2) st.Outages.Add(new[] { outStart, lastLoss }); outStart = DateTime.MinValue; outN = 0; }
          if (r.Ping != null) { double p = (double)r.Ping; st.HourPingSum[h] += p; st.HourPingN[h]++; sv[0] += p; sv[1]++; }
        }
      }
      if (outStart != DateTime.MinValue && outN >= 2) st.Outages.Add(new[] { outStart, lastLoss });
      return st;
    }
  }

  // ---------------------------------------------------------------- page switch for windows with several pages (like the bar at the top)
  public class TabStrip : DrawnControl {
    public string[] Items = new string[0];
    public int Selected;
    public TabControl Pages;
    public TabStrip() { Height = (int)(48 * Glut.Scale); }
    // the Windows tab headers and their grey frame disappear; this strip switches the pages
    public readonly List<Panel> PagePanels = new List<Panel>();
    public event EventHandler SelectedChanged;
    // the TabControl only delivers its pages: their content moves into plain panels, the TabControl itself is not shown (no light Windows frame)
    public static TabStrip For(TabControl tc) {
      var ts = new TabStrip(); ts.Pages = tc;
      var l = new List<string>(); foreach (TabPage tp in tc.TabPages) l.Add(tp.Text); ts.Items = l.ToArray();
      var par = tc.Parent;
      var host = new Panel(); host.Bounds = tc.Bounds; host.Anchor = tc.Anchor; host.BackColor = tc.TabCount > 0 ? tc.TabPages[0].BackColor : Glut.Card;
      foreach (TabPage tp in tc.TabPages) {
        var pp = new Panel(); pp.Dock = DockStyle.Fill; pp.BackColor = tp.BackColor; pp.Visible = false; pp.AccessibleName = tp.Text;
        if (tp.AutoScroll) { pp.AutoScroll = false; pp.HorizontalScroll.Maximum = 0; pp.HorizontalScroll.Enabled = false; pp.HorizontalScroll.Visible = false; pp.AutoScroll = true; }
        while (tp.Controls.Count > 0) pp.Controls.Add(tp.Controls[0]);
        host.Controls.Add(pp); ts.PagePanels.Add(pp);
      }
      if (par != null) { int idx = par.Controls.GetChildIndex(tc); par.Controls.Remove(tc); par.Controls.Add(host); par.Controls.SetChildIndex(host, idx); }
      tc.SelectedIndexChanged += delegate { if (tc.SelectedIndex != ts.Selected) ts.ShowPage(tc.SelectedIndex); };
      ts.ActionClicked += delegate(object s, ActionEventArgs e) { int i; if (e.Id.StartsWith("tab") && int.TryParse(e.Id.Substring(3), out i)) ts.ShowPage(i); };
      ts.ShowPage(Math.Max(0, tc.SelectedIndex));
      return ts;
    }
    public void ShowPage(int i) {
      if (i < 0 || i >= PagePanels.Count) return;
      Selected = i;
      for (int j = 0; j < PagePanels.Count; j++) PagePanels[j].Visible = j == i;
      PagePanels[i].BringToFront(); Invalidate();
      try { if (Pages != null && Pages.SelectedIndex != i) Pages.SelectedIndex = i; } catch { }
      var ev = SelectedChanged; if (ev != null) ev(this, EventArgs.Empty);
    }
    public override string[] AccessTexts() { return new string[0]; }
    protected override void OnPaint(PaintEventArgs e) {
      var g = e.Graphics; Glut.Quality(g); Hits.Clear();
      using (var b = new SolidBrush(Parent != null ? Parent.BackColor : Glut.Bg2)) g.FillRectangle(b, ClientRectangle);
      using (var pen = new Pen(Glut.Line, 1)) g.DrawLine(pen, 0, Height - 1, Width, Height - 1);
      float x = 8 * U, cy = Height / 2f;
      using (var f = Glut.F(15 * U, false)) using (var fb = Glut.F(15 * U, true)) {
        for (int i = 0; i < Items.Length; i++) {
          bool sel = i == Selected, hov = Hover == "tab" + i; var ff = sel ? fb : f;
          var sz = g.MeasureString(Items[i], ff);
          var r = new RectangleF(x - 10 * U, cy - 17 * U, sz.Width + 20 * U, 34 * U);
          if (hov && !sel) using (var b = new SolidBrush(Glut.Alpha(Glut.Ink, 12))) using (var p = Glut.Round(r, 9 * U)) g.FillPath(b, p);
          using (var b = new SolidBrush(sel || hov ? Glut.Ink : Glut.Muted)) g.DrawString(Items[i], ff, b, x, cy - sz.Height / 2);
          if (sel) using (var ab = new SolidBrush(Glut.Accent)) using (var p = Glut.Round(new RectangleF(x, Height - 4 * U, sz.Width, 3 * U), 1.5f * U)) g.FillPath(ab, p);
          Hit(r, "tab" + i, sel ? Items[i] + " (" + SelectedWord + ")" : Items[i]);
          x += sz.Width + 30 * U;
        }
      }
      PaintFocus(g);
    }
    public string SelectedWord = "ausgewählt";
  }

  // ---------------------------------------------------------------- navigation bar (logo, areas, status, settings, help)
  public class NavBar : DrawnControl {
    public string[] Items = new string[] { "Messen", "Platz finden", "Verlauf", "Diagnose", "System" };
    public bool[] Hidden = new bool[0];
    public int Selected = 0;
    public string Status = ""; public Color StatusColor = Color.FromArgb(34, 197, 94);
    public string SettingsTip = "Einstellungen", HelpTip = "Hilfe", CompactTip = "Miniansicht", ThemeTip = "Hell / Dunkel", AccessTip = "Barrierefrei";
    public bool AccessOn = false;
    public string SelectedWord = "ausgewählt";
    public override string[] AccessTexts() { return new string[0]; }
    readonly ToolTip tip = new ToolTip(); string tipFor;
    protected override void OnMouseMove(MouseEventArgs e) {
      base.OnMouseMove(e);
      if (Hover == tipFor) return; tipFor = Hover;
      string s = Hover == "settings" ? SettingsTip : Hover == "help" ? HelpTip : Hover == "compact" ? CompactTip : Hover == "theme" ? ThemeTip : Hover == "access" ? AccessTip : "";
      tip.SetToolTip(this, s);
    }
    public NavBar() { Height = 64; Glut.StyleTip(tip); }
    protected override void OnPaint(PaintEventArgs e) {
      var g = e.Graphics; Glut.Quality(g); Hits.Clear();
      Glut.PaintBackground(g, ClientRectangle, PointF.Empty, 0);
      using (var pen = new Pen(Glut.Alpha(Glut.Line, Glut.Dark ? 120 : 255), 1)) g.DrawLine(pen, 0, Height - 1, Width, Height - 1);
      float x = 40 * U, cy = Height / 2f, lh = 24 * U;
      Glut.DrawLogo(g, x, cy - lh / 2, lh, 1f); x += Glut.LogoWidth(lh) + 44 * U;
      using (var f = Glut.F(15 * U, false)) using (var fb = Glut.F(15 * U, true)) {
        for (int i = 0; i < Items.Length; i++) {
          if (i < Hidden.Length && Hidden[i]) continue;      // area not useful right now (e.g. reception with a LAN cable)
          bool sel = i == Selected, hov = Hover == "nav" + i; var ff = sel ? fb : f;
          var sz = g.MeasureString(Items[i], ff);
          using (var b = new SolidBrush(sel || hov ? Glut.Ink : Glut.Muted)) g.DrawString(Items[i], ff, b, x, cy - sz.Height / 2);
          if (sel) using (var ab = new SolidBrush(Glut.Accent)) using (var p = Glut.Round(new RectangleF(x + 2 * U, cy + sz.Height / 2 + 4 * U, sz.Width - 4 * U, 2.5f * U), 1.2f * U)) g.FillPath(ab, p);
          Hit(new RectangleF(x - 8 * U, 0, sz.Width + 16 * U, Height), "nav" + i, sel ? Items[i] + " (" + SelectedWord + ")" : Items[i]);
          x += sz.Width + 26 * U;
        }
      }
      float itemsEnd = x;
      // right side: help, settings, mini view, status pill
      float rx = Width - 40 * U, bs = 36 * U;
      string[] ids = { "help", "settings", "theme", "access", "compact" };
      foreach (string id in ids) {
        var r = new RectangleF(rx - bs, cy - bs / 2, bs, bs);
        Hit(r, id, id == "settings" ? SettingsTip : id == "help" ? HelpTip : id == "compact" ? CompactTip : id == "theme" ? ThemeTip : AccessTip);
        using (var p = Glut.Round(r, 10 * U)) {
          using (var b = new SolidBrush((id == "help" && HelpMode) || (id == "access" && AccessOn) ? Glut.Alpha(Glut.Accent, 120) : Hover == id ? Glut.Alpha(Glut.Ink, 22) : Glut.Alpha(Glut.Ink, 8))) g.FillPath(b, p);
          using (var pen = new Pen(Glut.Line, 1f * U)) g.DrawPath(pen, p);
        }
        using (var pen = new Pen(Glut.Muted, 1.8f * U)) {
          if (id == "help") using (var f = Glut.F(17 * U, true)) using (var b = new SolidBrush(Glut.Muted)) using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center }) g.DrawString("?", f, b, r, sf);
          else if (id == "compact") {
            // mini view: a small window in the corner of a big one
            float c0 = r.X + bs / 2, c1 = r.Y + bs / 2, w = bs * 0.46f, h = bs * 0.34f;
            using (var p = Glut.Round(new RectangleF(c0 - w / 2, c1 - h / 2, w, h), 2.5f * U)) g.DrawPath(pen, p);
            using (var b = new SolidBrush(Hover == id ? Glut.AccentText : Glut.Accent)) using (var p = Glut.Round(new RectangleF(c0 + w * 0.02f, c1 + h * 0.02f, w * 0.42f, h * 0.4f), 1.5f * U)) g.FillPath(b, p);
          }
          else if (id == "theme") {
            // light / dark: a circle, one half filled
            float c0 = r.X + bs / 2, c1 = r.Y + bs / 2, rr = bs * 0.24f;
            using (var b = new SolidBrush(Glut.Muted)) g.FillPie(b, c0 - rr, c1 - rr, rr * 2, rr * 2, 90, 180);
            g.DrawEllipse(pen, c0 - rr, c1 - rr, rr * 2, rr * 2);
          }
          else if (id == "access") {
            // accessibility: the familiar figure with open arms in a circle
            float c0 = r.X + bs / 2, c1 = r.Y + bs / 2, rr = bs * 0.30f;
            pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round;
            g.DrawEllipse(pen, c0 - rr, c1 - rr, rr * 2, rr * 2);
            float hd = rr * 0.30f;
            using (var b = new SolidBrush(Glut.Muted)) g.FillEllipse(b, c0 - hd / 2, c1 - rr * 0.68f, hd, hd);
            g.DrawLine(pen, c0 - rr * 0.55f, c1 - rr * 0.18f, c0 + rr * 0.55f, c1 - rr * 0.18f);
            g.DrawLine(pen, c0, c1 - rr * 0.18f, c0, c1 + rr * 0.18f);
            g.DrawLine(pen, c0, c1 + rr * 0.18f, c0 - rr * 0.30f, c1 + rr * 0.62f);
            g.DrawLine(pen, c0, c1 + rr * 0.18f, c0 + rr * 0.30f, c1 + rr * 0.62f);
          }
          else {
            // settings: a gear wheel with eight teeth and a hole (not a sun)
            float c0 = r.X + bs / 2, c1 = r.Y + bs / 2, ro = bs * 0.29f, ri = bs * 0.21f;
            var pts = new List<PointF>();
            for (int k = 0; k < 8; k++) {
              double a0 = k * Math.PI / 4;
              double[] an = { a0 - 0.30, a0 - 0.17, a0 + 0.17, a0 + 0.30 };
              float[] rad = { ri, ro, ro, ri };
              for (int q = 0; q < 4; q++) pts.Add(new PointF(c0 + rad[q] * (float)Math.Cos(an[q]), c1 + rad[q] * (float)Math.Sin(an[q])));
            }
            pen.LineJoin = LineJoin.Round;
            g.DrawPolygon(pen, pts.ToArray());
            float hr = bs * 0.085f; g.DrawEllipse(pen, c0 - hr, c1 - hr, hr * 2, hr * 2);
          }
        }
        rx -= bs + 10 * U;
      }
      if (!string.IsNullOrEmpty(Status)) {
        using (var f = Glut.F(13 * U, false)) {
          var sz = g.MeasureString(Status, f); float pw = sz.Width + 36 * U, ph = 32 * U;
          bool small = rx - pw - 6 * U < itemsEnd;          // narrow window: only the coloured dot
          if (small) pw = 28 * U;
          var r = new RectangleF(rx - pw - 6 * U, cy - ph / 2, pw, ph); Hit(r, "status", Status);
          using (var p = Glut.Round(r, ph / 2)) { using (var b = new SolidBrush(Glut.Alpha(Glut.Ink, 7))) g.FillPath(b, p); using (var pen = new Pen(Glut.Line, 1f * U)) g.DrawPath(pen, p); }
          float d = 8 * U;
          using (var gb = new SolidBrush(Glut.Alpha(StatusColor, 70))) g.FillEllipse(gb, r.X + 14 * U - d * 0.5f, cy - d, d * 2, d * 2);
          using (var b = new SolidBrush(StatusColor)) g.FillEllipse(b, r.X + 14 * U, cy - d / 2, d, d);
          if (!small) using (var b = new SolidBrush(Glut.Muted)) g.DrawString(Status, f, b, r.X + 28 * U, cy - sz.Height / 2);
        }
      }
      PaintFocus(g); PaintFadeIn(g);
    }
    protected override void OnMouseClick(MouseEventArgs e) {
      string h = HitAt(e.Location);
      int ni; if (h != null && h.StartsWith("nav") && !HelpMode && int.TryParse(h.Substring(3), out ni)) { Selected = ni; Invalidate(); }
      base.OnMouseClick(e);
    }
  }

  public class Chip { public string Text; public int Level; public Chip(string t, int l) { Text = t; Level = l; } }

  // ---------------------------------------------------------------- home view: headline, start button, gauge, three values
  public class HomeView : DrawnControl {
    public int Mode = 0;                 // 0 ready, 1 running, 2 done, 3 failed
    public string Kicker = "SPEEDTEST", Head = "Wie schnell ist dein|Internet *wirklich?*", Sub = "", ButtonText = "Test starten";
    public string Note1 = "", Note2 = "", SecondText = "Details ansehen", StatusLine = "", LongText = "", ExtraText = "";
    public string NoticeText = "";   // e.g. "Tipp: kurz einrichten" - drawn as a small accent pill above the headline, clickable ("notice")
    public string[] PhaseNames = new string[] { "Server", "Ping", "Download", "Upload" };
    public double[] PhaseProgress = new double[4];
    public int PhaseIndex = 0;
    public string TotalText = "";
    public Chip[] Chips = new Chip[0];
    public string[] TileTitle = new string[] { "Download", "Upload", "Ping" };
    public string[] TileValue = new string[] { "–", "–", "–" };
    public string[] TileUnit = new string[] { "Mbit/s", "Mbit/s", "ms" };
    public string[] TileSub = new string[] { "", "", "" };
    public string[] Trust = new string[0];
    public string GaugeUnit = "Mbit/s", GaugeCaption = "", FixedNumber = null;
    public string DecimalSep = ",";
    readonly Timer timer = new Timer(); readonly Stopwatch clock = Stopwatch.StartNew();
    double pos, vel, target, last, lastNumAt, finalAt = -1, finalValue = double.NaN;
    public double ReturnAfter = -1;      // seconds before the needle glides back to zero; -1 = it stays on the result (number and needle agree)
    RectangleF dirtyRect;
    readonly List<KeyValuePair<double, double>> samples = new List<KeyValuePair<double, double>>();
    string shownNumber = "–", shownUnit = "Mbit/s";
    RectangleF gaugeRect;

    public HomeView() {
      timer.Interval = 15;
      timer.Tick += delegate {
        if (!Visible) return;
        double now = clock.Elapsed.TotalSeconds, dt = Math.Min(0.05, now - last); last = now;
        // needle: critically damped spring on the scale position, so it never jumps or overshoots
        double k = 55, c = 2 * Math.Sqrt(k);
        double tf = Glut.Frac(target);
        vel += (k * (tf - pos) - c * vel) * dt; pos += vel * dt;
        if (pos < 0) { pos = 0; vel = 0; }
        // number: four times per second, mean of the last second
        if (Mode == 1 && now - lastNumAt >= 0.25) {
          lastNumAt = now; samples.RemoveAll(s => now - s.Key > 1.0);
          if (samples.Count > 0) { double sum = 0; foreach (var s in samples) sum += s.Value; SetNumber(sum / samples.Count); }
        }
        // after the result has been shown for a moment, the needle glides back to zero (the number stays)
        if (Mode == 2 && finalAt >= 0 && ReturnAfter >= 0 && now - finalAt > ReturnAfter) target = 0;
        if (Math.Abs(vel) > 0.0002 || Math.Abs(Glut.Frac(target) - pos) > 0.0005 || Mode == 1) Invalidate(Rectangle.Ceiling(dirtyRect.Width > 0 ? dirtyRect : gaugeRect));
      };
      timer.Start();
    }
    protected override void Dispose(bool disposing) { if (disposing) timer.Dispose(); base.Dispose(disposing); }

    // live value from the speed test (Mbit/s); NaN = no transfer at the moment
    public void PushLive(double mbit) {
      double now = clock.Elapsed.TotalSeconds;
      if (double.IsNaN(mbit)) { target = 0; samples.Clear(); shownNumber = "…"; return; }
      finalAt = -1; target = mbit; samples.Add(new KeyValuePair<double, double>(now, mbit));
    }
    public void ResetGauge() { samples.Clear(); target = 0; finalAt = -1; finalValue = double.NaN; shownNumber = ""; }
    public void ShowFinal(double mbit) {
      // called repeatedly while the result is on screen: only a new value moves the needle again
      samples.Clear(); SetNumber(mbit);
      if (finalAt >= 0 && mbit == finalValue) return;
      finalValue = mbit; finalAt = clock.Elapsed.TotalSeconds;
      target = double.IsNaN(mbit) ? 0 : mbit;
    }
    public void ShowIdle() { samples.Clear(); target = 0; finalAt = -1; finalValue = double.NaN; shownNumber = ""; shownUnit = GaugeUnit; }
    void SetNumber(double v) {
      if (double.IsNaN(v)) { shownNumber = "–"; return; }
      string fmt; double x = v; shownUnit = "Mbit/s";
      if (v < 1) { x = v * 1000; shownUnit = "kbit/s"; fmt = x >= 100 ? "0" : "0.0"; }
      else fmt = v >= 100 ? "0" : v >= 10 ? "0.0" : "0.00";
      shownNumber = x.ToString(fmt, CultureInfo.InvariantCulture).Replace(".", DecimalSep);
    }

    // "Line one|line two with *accent*" -> two lines, the starred word in the accent colour
    void DrawHead(Graphics g, string text, float x, float y, float px, float maxW, out float bottom) {
      bottom = y; if (string.IsNullOrEmpty(text)) return;
      using (var f = Glut.FS(px)) using (var ink = new SolidBrush(Glut.Ink)) using (var acc = new SolidBrush(Glut.AccentText)) {
        var sf = StringFormat.GenericTypographic; sf.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces;
        foreach (string line in text.Split('|')) {
          float cx = x; string[] parts = line.Split('*');
          for (int i = 0; i < parts.Length; i++) {
            if (parts[i].Length == 0) continue;
            g.DrawString(parts[i], f, i % 2 == 1 ? acc : ink, cx, y, sf);
            cx += g.MeasureString(parts[i], f, 10000, sf).Width;
          }
          y += px * 1.14f;
        }
      }
      bottom = y;
    }
    float DrawWrapped(Graphics g, string text, float x, float y, float w, float px, Color col) {
      if (string.IsNullOrEmpty(text)) return y;
      using (var f = Glut.F(px, false)) using (var b = new SolidBrush(col)) {
        var sz = g.MeasureString(text, f, (int)w); g.DrawString(text, f, b, new RectangleF(x, y, w, sz.Height + 4)); return y + sz.Height;
      }
    }

    protected override void OnPaint(PaintEventArgs e) {
      if (Controls.Count > 0 && Controls[0].Visible && Controls[0].Dock == DockStyle.Fill) return;   // start animation lies on top
      var g = e.Graphics; Glut.Quality(g);
      // layout: grows a little with the window (up to 1.3x) and stays centred on very wide screens
      float fit = Math.Max(1f, Math.Min(Width / (1280f * U), Height / (740f * U))); fit = Math.Min(fit, 1.3f);
      float u = U * fit, H = Height, pad = 48 * u;
      float gs = Math.Min(Math.Min(430 * u, H * 0.58f), (Math.Min(Width, 1280 * u) - pad * 2) * 0.40f); gs = Math.Max(gs, 230 * u);
      // text and gauge belong together: one centred block, so the eye finds both at once
      float W = Math.Min(Width, 560 * u + 40 * u + gs + pad * 2), ox = (Width - W) / 2;
      float tilesH = 96 * u, trustH = Trust.Length > 0 ? 36 * u : 0;
      float top = Math.Max(16 * u, (H - gs * 0.92f - tilesH - trustH - 10 * u) / 2 - 6 * u);
      var gc = new PointF(ox + W - pad - gs / 2, top + gs * 0.5f);
      float gr = gs * 0.39f;
      gaugeRect = new RectangleF(gc.X - gs / 2, top, gs, gs * 0.95f);
      // only the gauge needs repainting while the needle moves: skip the rest (much smoother)
      bool partial = dirtyRect.Width > 0 && dirtyRect.Contains(e.ClipRectangle);
      if (!partial) Hits.Clear();
      Glut.PaintBackground(g, partial ? Rectangle.Ceiling(dirtyRect) : ClientRectangle, gc, 0);

      // gauge with number below the hub
      Glut.DrawGauge(g, gc, gr, pos, true, 1f);
      string num = string.IsNullOrEmpty(FixedNumber) ? shownNumber : FixedNumber, unitLine = (Mode == 1 || Mode == 2) && num.Length > 0 ? shownUnit + (string.IsNullOrEmpty(GaugeCaption) ? "" : " · " + GaugeCaption) : GaugeCaption;
      using (var f = Glut.FL(gs * 0.13f)) using (var b = new SolidBrush(Glut.Ink)) using (var sf = new StringFormat { Alignment = StringAlignment.Center }) {
        if (num.Length > 0) g.DrawString(num, f, b, gc.X, gc.Y + gr * 0.30f, sf);
        using (var f2 = Glut.F(gs * 0.034f, false)) using (var b2 = new SolidBrush(Glut.Muted)) g.DrawString(unitLine, f2, b2, gc.X, gc.Y + gr * 0.30f + gs * 0.15f, sf);
      }
      if (partial) { PaintFadeIn(g); return; }

      // left column
      float lx = ox + pad, lw = gc.X - gs / 2 - lx - 20 * u, y = top + gs * 0.14f;
      Color kc = Mode == 2 ? Glut.Ok : Mode == 3 ? Glut.Bad : Glut.AccentText;
      if (!string.IsNullOrEmpty(NoticeText) && Mode != 1) {
        using (var f = Glut.F(13 * u, false)) {
          string t = NoticeText + "  \u203A"; var sz = g.MeasureString(t, f); var r = new RectangleF(lx - 2 * u, y - 46 * u, sz.Width + 26 * u, 32 * u);
          bool hov = Hover == "notice";
          using (var p = Glut.Round(r, 16 * u)) {
            using (var b = new SolidBrush(Glut.Alpha(Glut.Accent, hov ? 70 : 38))) g.FillPath(b, p);
            using (var pen = new Pen(Glut.Alpha(Glut.Accent, 150), 1f * u)) g.DrawPath(pen, p);
          }
          using (var b = new SolidBrush(Glut.Accent)) g.FillEllipse(b, r.X + 10 * u, r.Y + r.Height / 2 - 3.5f * u, 7 * u, 7 * u);
          using (var b = new SolidBrush(Glut.Ink)) g.DrawString(t, f, b, r.X + 22 * u, r.Y + (r.Height - sz.Height) / 2);
          Hit(r, "notice", NoticeText);
        }
      }
      using (var f = Glut.FS(12 * u)) using (var b = new SolidBrush(kc)) g.DrawString(Kicker.ToUpperInvariant(), f, b, lx, y);
      y += 28 * u; float bottom;
      float hp = Mode == 0 ? 40 * u : 34 * u;
      while (hp > 26 * u) {
        bool fits = true;
        using (var f = Glut.FS(hp)) foreach (string line in Head.Replace("*", "").Split('|')) if (g.MeasureString(line, f).Width > lw) fits = false;
        if (fits) break; hp -= 2 * u;
      }
      DrawHead(g, Head, lx, y, hp, lw, out bottom); y = bottom + 10 * u;
      if (Mode == 0 || Mode == 3 || (Mode == 1 && !string.IsNullOrEmpty(Sub))) y = DrawWrapped(g, Sub, lx, y, Math.Min(lw, 480 * u), 16 * u, Glut.Muted) + 22 * u;

      if (Mode == 1) {
        // four phase bars with real progress
        float bw = (Math.Min(lw, 480 * u) - 18 * u) / 4;
        for (int i = 0; i < 4; i++) {
          float bx = lx + i * (bw + 6 * u);
          var r = new RectangleF(bx, y, bw, 5 * u);
          using (var p = Glut.Round(r, 2.5f * u)) using (var b = new SolidBrush(Glut.Track)) g.FillPath(b, p);
          double pr = Math.Max(0, Math.Min(1, PhaseProgress[i]));
          if (pr > 0.01) using (var p = Glut.Round(new RectangleF(bx, y, Math.Max(5 * u, (float)(bw * pr)), 5 * u), 2.5f * u)) using (var b = new SolidBrush(Glut.Accent)) g.FillPath(b, p);
          bool done = pr >= 0.999, cur = i == PhaseIndex && !done;
          using (var f = Glut.F(13 * u, cur)) using (var b = new SolidBrush(cur || done ? Glut.Ink : Glut.Muted)) g.DrawString((done ? "✓ " : "") + PhaseNames[i], f, b, bx, y + 13 * u);
        }
        y += 44 * u;
        using (var f = Glut.F(14 * u, false)) using (var b = new SolidBrush(Glut.Muted)) g.DrawString(TotalText, f, b, lx, y);
        y += 40 * u;
        Button(g, new RectangleF(lx, y, 170 * u, 46 * u), ButtonText, "cancel", 1, null);
      } else if (Mode == 2) {
        float cx = lx;
        using (var f = Glut.FS(13 * u)) {
          foreach (var ch in Chips) {
            var sz = g.MeasureString(ch.Text, f); var r = new RectangleF(cx, y, sz.Width + 22 * u, 30 * u);
            if (cx + r.Width > lx + lw) { cx = lx; y += 38 * u; r.X = cx; r.Y = y; }
            Color bg = ch.Level == 0 ? Glut.OkBg : ch.Level == 1 ? Glut.MidBg : Glut.BadBg, fg = ch.Level == 0 ? Glut.Ok : ch.Level == 1 ? Glut.Mid : Glut.Bad;
            using (var p = Glut.Round(r, 15 * u)) using (var b = new SolidBrush(bg)) g.FillPath(b, p);
            using (var b = new SolidBrush(fg)) g.DrawString(ch.Text, f, b, r.X + 11 * u, r.Y + (r.Height - sz.Height) / 2);
            Hit(r, "i:chip" + ChipIndex(ch));
            cx += r.Width + 8 * u;
          }
        }
        y += 52 * u;
        Button(g, new RectangleF(lx, y, 210 * u, 46 * u), ButtonText, "again", 0, "again");
        if (!string.IsNullOrEmpty(SecondText)) Button(g, new RectangleF(lx + 222 * u, y, 180 * u, 46 * u), SecondText, "details", 2, null);
        if (!string.IsNullOrEmpty(LongText)) LinkText(g, LongText, "long", lx, y + 60 * u, u);
      } else {
        Button(g, new RectangleF(lx, y, 196 * u, 48 * u), ButtonText, Mode == 3 ? "again" : "start", 0, Mode == 3 ? "again" : "play");
        if (!string.IsNullOrEmpty(LongText)) LinkText(g, LongText, "long", lx, y + 62 * u, u);
        // second link right below: the extended speed test (load profile)
        if (!string.IsNullOrEmpty(ExtraText)) LinkText(g, ExtraText, "steps", lx, y + 88 * u, u);
        if (!string.IsNullOrEmpty(Note1)) {
          float nx = lx + 214 * u;
          using (var f = Glut.F(14 * u, false)) using (var fb = Glut.F(14 * u, true)) using (var b = new SolidBrush(Glut.Muted)) using (var ib = new SolidBrush(Hover == "profile" ? Glut.AccentText : Glut.Ink)) {
            g.DrawString(Note1, fb, ib, nx, y + 4 * u); g.DrawString(Note2, f, b, nx, y + 24 * u);
            var s1 = g.MeasureString(Note1, fb); var s2 = g.MeasureString(Note2, f);
            Hit(new RectangleF(nx, y + 8 * u, Math.Max(s1.Width, s2.Width), 46 * u), "profile", Note1 + ". " + Note2);
          }
        }
      }

      // three value tiles
      float ty = Math.Max(gaugeRect.Bottom - 6 * u, y + 80 * u), tw = (W - pad * 2 - 32 * u) / 3;
      dirtyRect = RectangleF.FromLTRB(gaugeRect.Left, gaugeRect.Top, Math.Min(Width, gaugeRect.Right), Math.Min(gaugeRect.Bottom, ty - 1));
      Hit(dirtyRect, "i:gauge");
      Color[] tc = { Glut.Accent, Color.FromArgb(244, 183, 64), Color.FromArgb(232, 121, 166) };
      string[] icons = { "down", "up", "ping" };
      for (int i = 0; i < 3; i++) {
        var r = new RectangleF(ox + pad + i * (tw + 16 * u), ty, tw, tilesH);
        using (var p = Glut.Round(r, 14 * u)) {
          using (var b = new SolidBrush(Glut.Card)) g.FillPath(b, p);
          using (var pen = new Pen(Glut.Line, 1f * u)) g.DrawPath(pen, p);
        }
        float ix = r.X + 20 * u, iy = r.Y + 18 * u, isz = 32 * u;
        using (var b = new SolidBrush(Glut.Alpha(tc[i], 28))) g.FillEllipse(b, ix, iy, isz, isz);
        using (var pen = new Pen(tc[i], 1.6f * u)) {
          pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round;
          float cx = ix + isz / 2, cy = iy + isz / 2, s = isz * 0.2f;
          if (icons[i] == "down") { g.DrawLine(pen, cx, cy - s, cx, cy + s * 0.6f); g.DrawLines(pen, new PointF[] { new PointF(cx - s * 0.7f, cy), new PointF(cx, cy + s * 0.7f), new PointF(cx + s * 0.7f, cy) }); g.DrawLine(pen, cx - s, cy + s * 1.2f, cx + s, cy + s * 1.2f); }
          else if (icons[i] == "up") { g.DrawLine(pen, cx, cy + s, cx, cy - s * 0.6f); g.DrawLines(pen, new PointF[] { new PointF(cx - s * 0.7f, cy), new PointF(cx, cy - s * 0.7f), new PointF(cx + s * 0.7f, cy) }); g.DrawLine(pen, cx - s, cy - s * 1.2f, cx + s, cy - s * 1.2f); }
          else g.DrawLines(pen, new PointF[] { new PointF(cx - s * 1.4f, cy), new PointF(cx - s * 0.6f, cy), new PointF(cx - s * 0.2f, cy - s), new PointF(cx + s * 0.4f, cy + s), new PointF(cx + s * 0.8f, cy), new PointF(cx + s * 1.4f, cy) });
        }
        float vx = ix + isz + 12 * u;
        using (var f = Glut.F(13 * u, false)) using (var b = new SolidBrush(Glut.Muted)) g.DrawString(TileTitle[i], f, b, vx, iy - 4 * u);
        using (var f = Glut.FS(26 * u)) using (var fu = Glut.F(13 * u, false)) using (var b = new SolidBrush(Glut.Ink)) using (var bm = new SolidBrush(Glut.Muted)) {
          var tsf = StringFormat.GenericTypographic;
          g.DrawString(TileValue[i], f, b, vx, iy + 12 * u, tsf);
          float vw = g.MeasureString(TileValue[i], f, 10000, tsf).Width;
          g.DrawString(TileUnit[i], fu, bm, vx + vw + 5 * u, iy + 12 * u + f.Height - fu.Height - 4 * u, tsf);
        }
        using (var f = Glut.F(12 * u, false)) using (var b = new SolidBrush(Glut.Muted)) g.DrawString(TileSub[i], f, b, new RectangleF(r.X + 20 * u, r.Bottom - 26 * u, r.Width - 28 * u, 18 * u));
        Hit(r, "tile" + i, TileTitle[i] + ": " + TileValue[i] + " " + TileUnit[i] + (string.IsNullOrEmpty(TileSub[i]) ? "" : ". " + TileSub[i]));
      }
      // trust line
      if (Trust.Length > 0) {
        using (var f = Glut.F(13 * u, false)) {
          float total = 0; foreach (string t in Trust) total += g.MeasureString(t, f).Width + 44 * u;
          float x = ox + (W - total) / 2, yy = ty + tilesH + 16 * u;
          for (int i = 0; i < Trust.Length; i++) {
            var sz = g.MeasureString(Trust[i], f); bool link = Trust[i].EndsWith("\u2197");   // items with ↗ open a web page
            using (var b = new SolidBrush(Glut.Alpha(Glut.Accent, 200))) g.FillEllipse(b, x, yy + sz.Height / 2 - 2.5f * u, 5 * u, 5 * u);
            using (var b = new SolidBrush(link && Hover == "trust" + i ? Glut.AccentText : Glut.Muted)) g.DrawString(Trust[i], f, b, x + 14 * u, yy);
            if (link) Hit(new RectangleF(x, yy, sz.Width + 14 * u, sz.Height), "trust" + i, Trust[i].TrimEnd('\u2197', ' '));
            x += sz.Width + 44 * u;
          }
        }
      }
      PaintFocus(g); PaintFadeIn(g);
    }
    int ChipIndex(Chip c) { return Array.IndexOf(Chips, c); }
    public string SpokenNumber { get { return string.IsNullOrEmpty(shownNumber) || shownNumber == "–" || shownNumber == "…" ? "" : shownNumber + " " + shownUnit; } }
    public override string[] AccessTexts() {
      var l = new List<string>();
      if (!string.IsNullOrEmpty(Kicker)) l.Add(Kicker);
      if (!string.IsNullOrEmpty(Head)) l.Add(Head.Replace("|", " ").Replace("*", ""));
      if (!string.IsNullOrEmpty(Sub)) l.Add(Sub);
      if (!string.IsNullOrEmpty(StatusLine)) l.Add(StatusLine);
      if (SpokenNumber.Length > 0) l.Add(SpokenNumber + (string.IsNullOrEmpty(GaugeCaption) ? "" : ", " + GaugeCaption));
      foreach (var c in Chips) if (c != null && !string.IsNullOrEmpty(c.Text)) l.Add(c.Text);
      foreach (string t in Trust) if (!t.EndsWith("\u2197")) l.Add(t);
      return l.ToArray();
    }
    // quiet text link with an arrow (e.g. long-term test)
    void LinkText(Graphics g, string text, string id, float x, float y, float u) {
      using (var f = Glut.F(14 * u, false)) using (var b = new SolidBrush(Hover == id ? Glut.AccentText : Glut.Muted)) {
        string s = text + "  \u203A"; var sz = g.MeasureString(s, f); g.DrawString(s, f, b, x, y); Hit(new RectangleF(x, y, sz.Width, sz.Height), id, text);
      }
    }
    protected override void OnKeyDown(KeyEventArgs e) {
      base.OnKeyDown(e); if (e.Handled) return;
      if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) Raise(Mode == 1 ? "cancel" : Mode == 0 ? "start" : "again");
    }
  }

  // ---------------------------------------------------------------- start animation inside the main window (no extra window)
  public class SplashOverlay : DrawnControl {
    public Bitmap Snapshot;              // picture of the prepared main view, for the cross-fade at the end
    public string Tagline = "MEASURE WHAT CONNECTS YOU", Version = "", LastError = "", LoadingText = "";
    public event EventHandler Finished;
    readonly Timer timer = new Timer(); readonly Stopwatch clock = new Stopwatch();
    double exitAt = -1; bool finished;
    public const double HoldUntil = 2.75, FadeTime = 0.4;   // logo is complete at 2.3 s: a short moment to see it, then into the program
    public SplashOverlay() {
      timer.Interval = 15;
      timer.Tick += delegate {
        double e = clock.Elapsed.TotalSeconds;
        if (exitAt < 0 && e >= HoldUntil) exitAt = e;
        Invalidate();
        if (exitAt >= 0 && e >= exitAt + FadeTime && !finished) {
          finished = true; timer.Stop();
          var ev = Finished; if (ev != null) ev(this, EventArgs.Empty);
        }
      };
    }
    public void Start() { clock.Restart(); timer.Start(); }
    public void Skip() { if (exitAt < 0) exitAt = clock.Elapsed.TotalSeconds; }
    protected override void OnMouseClick(MouseEventArgs e) { Skip(); }
    protected override void OnKeyDown(KeyEventArgs e) { Skip(); }
    protected override void Dispose(bool disposing) { if (disposing) { timer.Dispose(); if (Snapshot != null) Snapshot.Dispose(); } base.Dispose(disposing); }
    static double Clamp(double v) { return Math.Max(0, Math.Min(1, v)); }
    static double EaseOut(double q) { return 1 - Math.Pow(1 - q, 3); }

    public void PaintFrame(Graphics g, double e) {
      Glut.Quality(g);
      float W = Width, H = Height, u = U;
      float gs = Math.Min(380 * u, Math.Min(W * 0.42f, H * 0.5f));
      var c = new PointF(W / 2, H * 0.43f);
      float r = gs * 0.42f;
      Glut.PaintBackground(g, ClientRectangle, c, gs * (0.6f + 0.5f * (float)EaseOut(Clamp(e / 1.2))));
      double fade = EaseOut(Clamp(e / 0.4));
      double q = Clamp((e - 0.3) / 1.25), p = 0;
      if (q > 0) { double q1 = q - 1; p = q1 * q1 * (2.4 * q1 + 1.4) + 1; }     // needle swings out with a small overshoot
      p *= 0.78;
      // speed streaks from the left
      float[][] st = { new float[] { -0.78f, 1.0f, 0f, 2f }, new float[] { -0.58f, 0.7f, 0.06f, 1.3f }, new float[] { -0.38f, 1.12f, 0.12f, 2f }, new float[] { -0.18f, 0.6f, 0.18f, 1.3f }, new float[] { 0.02f, 0.9f, 0.24f, 1.6f } };
      for (int i = 0; i < st.Length; i++) {
        double sq = EaseOut(Clamp((e - 0.25 - st[i][2]) / 0.6)); if (sq <= 0) continue;
        float x2 = c.X - r - 18 * u + (i % 3) * 6 * u, x1 = x2 - r * st[i][1] * (float)sq, yy = c.Y + r * st[i][0];
        if (x2 - x1 < 2) continue;
        using (var lb = new LinearGradientBrush(new PointF(x1 - 1, 0), new PointF(x2 + 1, 0), Glut.Alpha(Glut.Ink, 0), Glut.Alpha(Glut.Ink, (int)(90 * sq * fade))))
        using (var pen = new Pen(lb, st[i][3] * u)) g.DrawLine(pen, x1, yy, x2, yy);
      }
      Glut.DrawGauge(g, c, r, p, true, (float)fade);

      // logo rises out of the shadow: a soft shadow front moves from left to right; behind it the letters brighten
      double rv = Clamp((e - 1.2) / 1.1);
      float lh = 44 * u, lw = Glut.LogoWidth(lh), lx = W / 2 - lw / 2, ly = c.Y + r * 0.78f;
      if (rv > 0 && Glut.WmPing != null && Glut.WmDbm != null) {
        float lift = (float)(1 - EaseOut(rv)) * 10 * u;
        float s = lh / Glut.WmPing.Height, w1 = Glut.WmPing.Width * s;
        DrawRevealed(g, Glut.WmPing, new RectangleF(lx, ly + lift, w1, lh), rv, 0, lw, lx, Glut.Dark ? Color.White : Color.FromArgb(40, 30, 22), true);
        DrawRevealed(g, Glut.WmDbm, new RectangleF(lx + w1, ly + lift, lw - w1, lh), rv, w1, lw, lx, Glut.Dark ? Glut.AccentLight : Glut.AccentDeep, false);
      } else if (rv > 0) Glut.DrawLogo(g, lx, ly, lh, (float)rv);
      // tagline
      double ta = EaseOut(Clamp((e - 2.15) / 0.6));
      if (ta > 0) using (var f = Glut.F(13 * u, false)) using (var b = new SolidBrush(Glut.Alpha(Glut.Muted, (int)(255 * ta)))) {
        string t = string.Join("  ", Tagline.ToCharArray().Select2());
        var sz = g.MeasureString(t, f); g.DrawString(t, f, b, W / 2 - sz.Width / 2, ly + lh + 18 * u);
      }
      if (!string.IsNullOrEmpty(Version)) {
        double va = Clamp((e - 1.8) / 0.4) * 0.6;
        using (var f = Glut.F(12 * u, false)) using (var b = new SolidBrush(Glut.Alpha(Glut.Muted, (int)(255 * va)))) { var sz = g.MeasureString(Version, f); g.DrawString(Version, f, b, W - sz.Width - 18 * u, H - sz.Height - 14 * u); }
      }
    }

    // draws an image in vertical strips: ahead of the shadow front invisible, inside it dark, behind it fully lit
    void DrawRevealed(Graphics g, Image img, RectangleF dst, double rv, float offset, float total, float x0, Color col, bool keepColour) {
      double front = -0.25 + rv * 1.5;         // position of the shadow front (0..1 of the whole logo, with soft edges)
      if (front - (offset + dst.Width) / total >= 0.3) {           // completely lit: one piece, no strips
        using (var ia = new ImageAttributes()) {
          var m = new ColorMatrix();
          if (keepColour && Glut.Dark) { } else if (keepColour) { m.Matrix00 = 0.16f; m.Matrix11 = 0.12f; m.Matrix22 = 0.1f; }
          else { m.Matrix00 = col.R / 255f; m.Matrix11 = col.G / 255f; m.Matrix22 = col.B / 255f; }
          ia.SetColorMatrix(m); g.DrawImage(img, Rectangle.Round(dst), 0, 0, img.Width, img.Height, GraphicsUnit.Pixel, ia);
        }
        return;
      }
      int strips = 36; float sw = dst.Width / strips;
      for (int i = 0; i < strips; i++) {
        double pos = (offset + (i + 0.5) * sw) / total;
        double alpha = Clamp((front - pos) / 0.18 + 1);           // appears just ahead of the front
        double bright = Clamp((front - pos) / 0.28);               // lit some way behind it
        if (alpha <= 0.01) continue;
        int dx0 = (int)Math.Round(dst.X + i * sw), dx1 = (int)Math.Round(dst.X + (i + 1) * sw);
        int sx0 = (int)Math.Round((double)img.Width * i / strips), sx1 = (int)Math.Round((double)img.Width * (i + 1) / strips);
        if (dx1 <= dx0 || sx1 <= sx0) continue;
        using (var ia = new ImageAttributes()) {
          var m = new ColorMatrix(); float b = (float)(0.12 + 0.88 * bright);
          if (keepColour) { float k = Glut.Dark ? b : 0.16f + 0.0f * b; m.Matrix00 = col.R / 255f * k; m.Matrix11 = col.G / 255f * k; m.Matrix22 = col.B / 255f * k; if (Glut.Dark) { m.Matrix00 = b; m.Matrix11 = b; m.Matrix22 = b; } }
          else { m.Matrix00 = col.R / 255f * b; m.Matrix11 = col.G / 255f * b; m.Matrix22 = col.B / 255f * b; }
          m.Matrix33 = (float)alpha; ia.SetColorMatrix(m);
          g.DrawImage(img, new Rectangle(dx0, (int)Math.Round(dst.Y), dx1 - dx0, (int)Math.Round(dst.Height)), sx0, 0, sx1 - sx0, img.Height, GraphicsUnit.Pixel, ia);
        }
      }
    }

    protected override void OnPaint(PaintEventArgs e) {
      try { PaintSafe(e); }
      catch (Exception ex) {
        // a drawing problem must never block the program: note it and go on to the start page
        LastError = ex.GetType().Name + ": " + ex.Message;
        if (!finished) { finished = true; timer.Stop(); BeginInvoke((MethodInvoker)delegate { var ev = Finished; if (ev != null) ev(this, EventArgs.Empty); }); }
      }
    }
    void PaintSafe(PaintEventArgs e) {
      if (!clock.IsRunning && !finished) {
        // before the animation starts (data is still being loaded): calm background with a short note
        Glut.Quality(e.Graphics); Glut.PaintBackground(e.Graphics, ClientRectangle, PointF.Empty, 0);
        if (!string.IsNullOrEmpty(LoadingText)) using (var f = Glut.F(13 * U, false)) using (var b = new SolidBrush(Glut.Muted)) using (var sf = new StringFormat { Alignment = StringAlignment.Center })
          e.Graphics.DrawString(LoadingText, f, b, Width / 2f, Height * 0.5f, sf);
        return;
      }
      double t = clock.Elapsed.TotalSeconds;
      if (exitAt >= 0 && Snapshot == null) {
        // fade into the plain page background, then the start page appears
        double q = Clamp((t - exitAt) / FadeTime), sm = q * q * (3 - 2 * q);
        PaintFrame(e.Graphics, Math.Min(t, HoldUntil + 2));
        using (var b = new SolidBrush(Glut.Alpha(Glut.Bg, (int)(255 * sm)))) e.Graphics.FillRectangle(b, ClientRectangle);
        return;
      }
      if (exitAt >= 0 && Snapshot != null) {
        // cross-fade into the already prepared main view
        double q = Clamp((t - exitAt) / FadeTime), sm = q * q * (3 - 2 * q);
        e.Graphics.DrawImageUnscaled(Snapshot, 0, 0);
        using (var frame = new Bitmap(Math.Max(1, Width), Math.Max(1, Height))) {
          using (var fg = Graphics.FromImage(frame)) PaintFrame(fg, Math.Min(t, HoldUntil + 2));
          using (var ia = new ImageAttributes()) { var m = new ColorMatrix(); m.Matrix33 = (float)(1 - sm); ia.SetColorMatrix(m); e.Graphics.DrawImage(frame, new Rectangle(0, 0, Width, Height), 0, 0, Width, Height, GraphicsUnit.Pixel, ia); }
        }
        return;
      }
      PaintFrame(e.Graphics, t);
    }
  }


  // ---------------------------------------------------------------- slim progress bar (replaces the grey Windows bar)
  public class SlimBar : Control {
    int val, max = 100;
    public int Value { get { return val; } set { val = Math.Max(0, Math.Min(max, value)); Invalidate(); } }
    public int Maximum { get { return max; } set { max = Math.Max(1, value); Invalidate(); } }
    bool marquee; public bool Marquee { get { return marquee; } set { marquee = value; Invalidate(); } }   // size unknown: a gliding segment shows that work goes on
    public SlimBar() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.SupportsTransparentBackColor, true); BackColor = Color.Transparent; }
    protected override void OnPaint(PaintEventArgs e) {
      var g = e.Graphics; Glut.Quality(g); float h = Math.Min(Height, 8 * Glut.Scale), y = (Height - h) / 2;
      using (var p = Glut.Round(new RectangleF(0, y, Width - 1, h), h / 2)) using (var b = new SolidBrush(Glut.Track)) g.FillPath(b, p);
      if (marquee) {
        float sw = (Width - 1) * 0.22f, t = (Environment.TickCount % 1800) / 1800f, x = -sw + (Width - 1 + sw) * t;
        var clip = new RectangleF(Math.Max(0, x), y, Math.Min(Width - 1, x + sw) - Math.Max(0, x), h);
        if (clip.Width >= 1) using (var p = Glut.Round(clip, Math.Min(h / 2, clip.Width / 2))) using (var b = new SolidBrush(Glut.Accent)) g.FillPath(b, p);
        return;
      }
      float w = (Width - 1) * (float)val / max;
      if (w >= h) using (var p = Glut.Round(new RectangleF(0, y, w, h), h / 2)) using (var lb = new LinearGradientBrush(new RectangleF(0, y, Math.Max(2, w), h), Glut.Accent, Glut.AccentDeep, 0f)) g.FillPath(lb, p);
    }
  }

  // ---------------------------------------------------------------- dialog in the PINGdBm look (messages, questions, ranking of places)
  public class RowItem {
    public string Name = "", Sub = ""; public string[] Cols = new string[0]; public double Bar; public bool Best;
    public string Icon = "";   // "ssd", "nvme", "hdd", "usb": small drive symbol in slim lists
    public int Level = -1;     // 0 good, 1 watch, 2 bad: colour of the first column
  }
  public class DialogView : DrawnControl {
    public string Kicker = "", Head = "", Body = "";
    public string[] ColHeads = new string[0];
    public RowItem[] Rows = new RowItem[0];
    public string[] Buttons = new string[] { "OK" }, ButtonIds = new string[] { "ok" };
    public int Primary = 0;
    public bool Slim;          // calm list: thin separators instead of filled cards
    static string Plain(string t) { return (t ?? "").Replace("|", " ").Replace("*", ""); }
    public override string[] AccessTexts() {
      var l = new List<string>();
      if (!string.IsNullOrEmpty(Kicker)) l.Add(Kicker);
      if (!string.IsNullOrEmpty(Head)) l.Add(Plain(Head));
      if (!string.IsNullOrEmpty(Body)) l.Add(Plain(Body));
      foreach (var r in Rows) {
        if (r == null) continue;
        var sb = new System.Text.StringBuilder(r.Name);
        if (!string.IsNullOrEmpty(r.Sub)) sb.Append(", ").Append(r.Sub);
        for (int c = 0; c < r.Cols.Length; c++) { sb.Append(", "); if (c < ColHeads.Length && !string.IsNullOrEmpty(ColHeads[c])) sb.Append(ColHeads[c]).Append(" "); sb.Append(r.Cols[c]); }
        l.Add(sb.ToString());
      }
      return l.ToArray();
    }
    public string SpokenText() { return string.Join(". ", AccessTexts()); }

    static void DrawDriveIcon(Graphics g, string kind, RectangleF r, Color c) {
      using (var pen = new Pen(c, Math.Max(1.2f, r.Width * 0.06f))) using (var b = new SolidBrush(c)) {
        if (kind == "hdd") {
          var o = new RectangleF(r.X + r.Width * 0.12f, r.Y + r.Height * 0.08f, r.Width * 0.76f, r.Height * 0.84f);
          using (var p = Glut.Round(o, r.Width * 0.1f)) g.DrawPath(pen, p);
          float cr = r.Width * 0.24f; g.DrawEllipse(pen, o.X + o.Width / 2 - cr, o.Y + o.Height * 0.42f - cr, cr * 2, cr * 2);
          g.FillEllipse(b, o.X + o.Width / 2 - 1.5f, o.Y + o.Height * 0.42f - 1.5f, 3, 3);
          g.DrawLine(pen, o.X + o.Width * 0.55f, o.Bottom - o.Height * 0.14f, o.Right - o.Width * 0.18f, o.Bottom - o.Height * 0.14f);
        } else if (kind == "usb") {
          var o = new RectangleF(r.X + r.Width * 0.3f, r.Y + r.Height * 0.3f, r.Width * 0.4f, r.Height * 0.62f);
          using (var p = Glut.Round(o, r.Width * 0.08f)) g.DrawPath(pen, p);
          g.DrawRectangle(pen, r.X + r.Width * 0.38f, r.Y + r.Height * 0.08f, r.Width * 0.24f, r.Height * 0.22f);
        } else {
          // SSD / NVMe: flat module with memory chips
          var o = new RectangleF(r.X + r.Width * 0.04f, r.Y + r.Height * 0.28f, r.Width * 0.92f, r.Height * 0.44f);
          using (var p = Glut.Round(o, r.Width * 0.06f)) g.DrawPath(pen, p);
          for (int i = 0; i < 3; i++) g.FillRectangle(b, o.X + o.Width * (0.12f + i * 0.26f), o.Y + o.Height * 0.25f, o.Width * 0.18f, o.Height * 0.5f);
        }
      }
    }

    float Lay(Graphics g, bool draw) {
      float u = U, pad = 28 * u, W = Width, x = pad, y = pad, cw = W - pad * 2;
      if (!string.IsNullOrEmpty(Kicker)) {
        using (var f = Glut.F(12.5f * u, true)) using (var b = new SolidBrush(Glut.AccentText)) { if (draw) g.DrawString(Kicker.ToUpperInvariant(), f, b, x, y); }
        y += 26 * u;
      }
      if (!string.IsNullOrEmpty(Head)) y = Glut.DrawRich(g, Head, x, y, 26 * u, draw) + 6 * u;
      if (!string.IsNullOrEmpty(Body)) {
        using (var f = Glut.F(15 * u, false)) using (var b = new SolidBrush(Glut.Muted)) {
          var sz = g.MeasureString(Body, f, (int)cw);
          if (draw) g.DrawString(Body, f, b, new RectangleF(x, y, cw, sz.Height + 4));
          y += sz.Height + 14 * u;
        }
      }
      if (Rows.Length > 0) {
        int nc = ColHeads.Length; float colW = 140 * u, colsX = x + cw - nc * colW;
        using (var fh = Glut.F(12 * u, true)) using (var bhd = new SolidBrush(Glut.Muted)) using (var sf = new StringFormat { Alignment = StringAlignment.Far }) {
          for (int c = 0; c < nc; c++) if (draw) g.DrawString(ColHeads[c].ToUpperInvariant(), fh, bhd, new RectangleF(colsX + c * colW, y, colW - 6 * u, 20 * u), sf);
        }
        y += 24 * u;
        for (int i = 0; i < Rows.Length; i++) {
          var r = Rows[i];
          if (Slim) {
            var rs = new RectangleF(x, y, cw, 60 * u);
            if (draw) {
              using (var pen = new Pen(Glut.Line, 1f)) g.DrawLine(pen, rs.X, rs.Bottom - 1, rs.Right, rs.Bottom - 1);
              DrawDriveIcon(g, r.Icon, new RectangleF(rs.X + 4 * u, rs.Y + 14 * u, 26 * u, 26 * u), Glut.Muted);
              float tx2 = rs.X + 44 * u, tw2 = colsX - tx2 - 8 * u;
              var nf = new StringFormat { Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap };
              using (var f = Glut.FS(15 * u)) using (var b = new SolidBrush(Glut.Ink)) g.DrawString(r.Name, f, b, new RectangleF(tx2, rs.Y + 9 * u, tw2, 22 * u), nf);
              using (var f = Glut.F(12.5f * u, false)) using (var b = new SolidBrush(Glut.Muted)) g.DrawString(r.Sub, f, b, new RectangleF(tx2, rs.Y + 32 * u, tw2, 18 * u), nf);
              using (var f = Glut.F(14 * u, false)) using (var sf = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap }) {
                for (int c = 0; c < Math.Min(nc, r.Cols.Length); c++) {
                  Color cc = Glut.Ink; if (c == 0 && r.Level >= 0) cc = r.Level == 0 ? Glut.Ok : r.Level == 1 ? Glut.Mid : Glut.Bad;
                  using (var b = new SolidBrush(cc)) g.DrawString(r.Cols[c], f, b, new RectangleF(colsX + c * colW, rs.Y, colW - 6 * u, rs.Height - 8 * u), sf);
                }
              }
              if (r.Bar > 0) {
                float bw2 = (float)Math.Min(1, r.Bar) * (colW - 16 * u); float bx2 = colsX + colW + 10 * u;
                using (var p = Glut.Round(new RectangleF(bx2, rs.Bottom - 14 * u, colW - 16 * u, 2.5f * u), 1.2f * u)) using (var b = new SolidBrush(Glut.Track)) g.FillPath(b, p);
                using (var p = Glut.Round(new RectangleF(bx2, rs.Bottom - 14 * u, Math.Max(2.5f * u, bw2), 2.5f * u), 1.2f * u)) using (var b = new SolidBrush(Glut.Accent)) g.FillPath(b, p);
              }
            }
            y += 62 * u; continue;
          }
          var rect = new RectangleF(x, y, cw, 70 * u);
          if (draw) {
            using (var p = Glut.Round(rect, 14 * u)) {
              using (var b = new SolidBrush(r.Best ? Glut.Alpha(Glut.Accent, Glut.Dark ? 30 : 22) : Glut.Alpha(Glut.Ink, Glut.Dark ? 8 : 6))) g.FillPath(b, p);
              using (var pen = new Pen(r.Best ? Glut.Alpha(Glut.Accent, 150) : Glut.Line, 1f * u)) g.DrawPath(pen, p);
            }
            float cs = 34 * u; var circ = new RectangleF(rect.X + 16 * u, rect.Y + (rect.Height - cs) / 2 - 4 * u, cs, cs);
            using (var b = new SolidBrush(r.Best ? Glut.Accent : Glut.Track)) g.FillEllipse(b, circ);
            using (var f = Glut.F(15 * u, true)) using (var b = new SolidBrush(r.Best ? Glut.OnColor(Glut.Accent) : Glut.Ink)) using (var sf = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
              g.DrawString(r.Best ? "★" : (i + 1).ToString(), f, b, circ, sf);
            float tx = circ.Right + 14 * u, tw = colsX - tx - 8 * u;
            using (var f = Glut.F(17 * u, true)) using (var b = new SolidBrush(Glut.Ink)) g.DrawString(r.Name, f, b, new RectangleF(tx, rect.Y + 12 * u, tw, 24 * u), new StringFormat { Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap });
            using (var f = Glut.F(13 * u, false)) using (var b = new SolidBrush(Glut.Muted)) g.DrawString(r.Sub, f, b, new RectangleF(tx, rect.Y + 37 * u, tw, 20 * u), new StringFormat { Trimming = StringTrimming.EllipsisCharacter, FormatFlags = StringFormatFlags.NoWrap });
            using (var f = Glut.F(17 * u, true)) using (var b = new SolidBrush(Glut.Ink)) using (var sf = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center, FormatFlags = StringFormatFlags.NoWrap }) {
              for (int c = 0; c < Math.Min(nc, r.Cols.Length); c++) g.DrawString(r.Cols[c], f, b, new RectangleF(colsX + c * colW, rect.Y, colW - 6 * u, rect.Height - 8 * u), sf);
            }
            // thin bar: share of the best value
            float bw = (float)Math.Max(0, Math.Min(1, r.Bar)) * (rect.Width - 32 * u);
            using (var p = Glut.Round(new RectangleF(rect.X + 16 * u, rect.Bottom - 9 * u, rect.Width - 32 * u, 3.5f * u), 2 * u)) using (var b = new SolidBrush(Glut.Track)) g.FillPath(b, p);
            if (bw > 4) using (var p = Glut.Round(new RectangleF(rect.X + 16 * u, rect.Bottom - 9 * u, bw, 3.5f * u), 2 * u)) using (var lb = new LinearGradientBrush(new RectangleF(rect.X, 0, rect.Width, 4), Glut.AccentLight, Glut.AccentDeep, 0f)) g.FillPath(lb, p);
          }
          y += 78 * u;
        }
        y += 4 * u;
      }
      // buttons, right aligned
      float bh = 44 * u, bx = x + cw; y += 8 * u;
      for (int i = Buttons.Length - 1; i >= 0; i--) {
        float w;
        using (var f = Glut.F(bh * 0.32f, true)) w = Math.Max(110 * u, g.MeasureString(Buttons[i], f).Width + 44 * u);
        if (bx - w < x - 1) { bx = x + cw; y += bh + 10 * u; }   // not enough room: the remaining buttons go into a second row
        bx -= w;
        if (draw) Button(g, new RectangleF(bx, y, w, bh), Buttons[i], ButtonIds[i], i == Primary ? 0 : 2, null);
        bx -= 10 * u;
      }
      return y + bh + pad;
    }
    public int MeasureHeight() { using (var bmp = new Bitmap(1, 1)) using (var g = Graphics.FromImage(bmp)) { Glut.Quality(g); return (int)Math.Ceiling(Lay(g, false)); } }
    protected override void OnPaint(PaintEventArgs e) {
      var g = e.Graphics; Glut.Quality(g); Hits.Clear();
      using (var b = new SolidBrush(Glut.Card)) g.FillRectangle(b, ClientRectangle);
      using (var lb = new LinearGradientBrush(new Rectangle(0, 0, Width, (int)(6 * U) + 1), Glut.AccentDeep, Glut.AccentLight, 0f)) g.FillRectangle(lb, 0, 0, Width, 3 * U);
      Lay(g, true);
      PaintFocus(g);
    }
  }
  public class GlutDialog : Form {
    public DialogView View = new DialogView();
    public string Result = "";
    public GlutDialog(string title, int width) {
      Text = title; FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false; ShowInTaskbar = false;
      StartPosition = FormStartPosition.CenterParent; BackColor = Glut.Card; KeyPreview = true;
      View.Dock = DockStyle.Fill; Controls.Add(View);
      View.ActionClicked += delegate(object s, ActionEventArgs e) { Result = e.Id; Close(); };
      ClientSize = new Size(width, 200);
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Glut.StyleWindow(this); }
    protected override void OnLoad(EventArgs e) {
      base.OnLoad(e); View.Width = ClientSize.Width;
      int h = View.MeasureHeight(), maxH = (int)(Screen.FromControl(this).WorkingArea.Height * 0.9);
      ClientSize = new Size(ClientSize.Width, Math.Min(h, maxH));
    }
    // the program hooks keys, help mode and read-aloud into every dialog of this kind
    public static event EventHandler AnyShown;
    protected override void OnShown(EventArgs e) {
      base.OnShown(e);
      try { var ev = AnyShown; if (ev != null) ev(this, EventArgs.Empty); } catch { }
      // screen readers read the whole message as soon as the window opens
      try { View.AccessibleName = Text; View.AccessibleDescription = View.SpokenText(); View.Focus(); } catch { }
    }
    protected override void OnKeyDown(KeyEventArgs e) {
      base.OnKeyDown(e);
      if (e.KeyCode == Keys.Enter && View.FocusedId != null) { Result = View.FocusedId; Close(); return; }
      if (e.KeyCode == Keys.Enter && View.ButtonIds.Length > 0) { Result = View.ButtonIds[Math.Max(0, Math.Min(View.ButtonIds.Length - 1, View.Primary))]; Close(); }
      if (e.KeyCode == Keys.Escape && View.ButtonIds.Length > 0) { Result = View.ButtonIds[View.ButtonIds.Length - 1]; Close(); }
    }
  }

  // ---------------------------------------------------------------- storage analysis (extra tool): reads names, sizes and dates only; changes nothing
  public class StorageScan {
    public static readonly string[] Cats = { "video", "image", "audio", "pdf", "doc", "archive", "install", "program", "game", "appdata", "system", "other" };
    public volatile bool Done, Cancel; public volatile string Phase = "scan";
    public long Files, Bytes, Dirs, Skipped, TotalHint, TempBytes, OldDlBytes, OldDlCount, DupWaste;
    public long DupTotal, DupDone;
    public double RecycleSize;   // bytes to read for the duplicate check, and bytes read so far
    // 0..1000 for the loading bar: the scan up to 800 (only when the size is known), the duplicate check from 800 to 1000; -1 = size unknown
    public int Progress { get {
      if (Done) return 1000;
      if (Phase == "dup") return 800 + (DupTotal > 0 ? (int)Math.Min(199, 200.0 * DupDone / DupTotal) : 0);
      if (TotalHint > 0) return (int)Math.Min(795, 800.0 * Interlocked.Read(ref Bytes) / TotalHint);
      return -1;
    } }
    public string Current = "", Error = "", TempRoot = "", DownloadsRoot = "";
    public int DupGroups;
    public readonly long[] CatBytes = new long[12], CatCount = new long[12];
    public readonly List<KeyValuePair<long, string>> Largest = new List<KeyValuePair<long, string>>();
    public readonly List<string[]> Duplicates = new List<string[]>();   // size, path1, path2, ...
    // statistics for the charts: age of the data, size classes, folders, file endings, old downloads
    public readonly long[] AgeBytes = new long[4], AgeCount = new long[4];     // < 30 days, < 1 year, < 3 years, older
    public readonly long[] SizeBytes = new long[4], SizeCount = new long[4];   // < 1 MB, < 100 MB, < 1 GB, 1 GB and more
    readonly Dictionary<string, long> folder1 = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase);
    readonly Dictionary<string, long> folder2 = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase);
    readonly Dictionary<string, long[]> exts = new Dictionary<string, long[]>(StringComparer.OrdinalIgnoreCase);
    readonly List<KeyValuePair<long, string>> oldDl = new List<KeyValuePair<long, string>>();
    string rootPath = "";
    readonly Dictionary<long, List<string>> bySize = new Dictionary<long, List<string>>();
    int bySizeCount;
    readonly Stack<string> work = new Stack<string>(); int busy;   // folders still to read; workers that are reading one
    static readonly Dictionary<string, int> Ext = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
    static StorageScan() {
      string[][] g = {
        new[] { "mp4","mkv","avi","mov","wmv","m4v","webm","mpg","mpeg","ts","m2ts","mts","3gp","flv","vob" },
        new[] { "jpg","jpeg","png","gif","bmp","tif","tiff","heic","heif","webp","raw","cr2","cr3","nef","arw","dng","orf","rw2","psd","svg","ico","avif" },
        new[] { "mp3","wav","flac","aac","m4a","ogg","wma","opus","aiff","aif","alac","mid","midi" },
        new[] { "pdf" },
        new[] { "doc","docx","odt","rtf","txt","md","xls","xlsx","xlsm","ods","csv","ppt","pptx","odp","pages","numbers","key","epub","one","msg","eml","vcf" },
        new[] { "zip","rar","7z","tar","gz","tgz","bz2","xz","cab","bak","bkf","tib","tibx","wim","esd","vhd","vhdx","vmdk","sav","old" },
        new[] { "iso","img","msi","msix","msixbundle","appx","appxbundle","dmg" },
        new[] { "exe","dll","sys","ocx","cpl","drv","mui","pyd","jar","com","scr","efi" } };
      for (int i = 0; i < g.Length; i++) foreach (string e in g[i]) Ext[e] = i;
    }
    public void Start(string[] roots) { var t = new Thread(Run); t.IsBackground = true; t.Start(roots); }
    int Classify(string path, string lower) {
      if (lower.Contains("\\windows\\") || lower.EndsWith("\\pagefile.sys") || lower.EndsWith("\\hiberfil.sys") || lower.EndsWith("\\swapfile.sys") || lower.Contains("\\system volume information\\")) return 10;
      if (lower.Contains("\\steamapps\\") || lower.Contains("\\epic games\\") || lower.Contains("\\xboxgames\\") || lower.Contains("\\gog galaxy\\games\\") || lower.Contains("\\riot games\\") || lower.Contains("\\battle.net\\") || lower.Contains("\\ea games\\") || lower.Contains("\\ubisoft game launcher\\games\\")) return 8;
      if (lower.Contains("\\program files\\") || lower.Contains("\\program files (x86)\\") || lower.Contains("\\programdata\\")) return 7;
      if (lower.Contains("\\appdata\\")) return 9;
      int dot = path.LastIndexOf('.'), sl = path.LastIndexOf('\\');
      if (dot > sl && dot < path.Length - 1) { int c; if (Ext.TryGetValue(path.Substring(dot + 1), out c)) return c; }
      return 11;
    }
    // several folders are read at the same time (much faster on SSDs); the window only reads the counters
    void Run(object o) {
      try {
        var rs = (string[])o; if (rs.Length > 0) rootPath = rs[0].TrimEnd('\\', '/');
        foreach (string r in rs) work.Push(r);
        int n = Math.Max(2, Math.Min(4, Environment.ProcessorCount));
        var ts = new Thread[n];
        for (int i = 0; i < n; i++) { ts[i] = new Thread(Worker); ts[i].IsBackground = true; ts[i].Priority = System.Threading.ThreadPriority.BelowNormal; ts[i].Start(); }
        foreach (var t in ts) t.Join();
        if (!Cancel) { try { BuildTree(); } catch { } }
        if (!Cancel) FindDuplicates();
        if (!Cancel) RecycleSize = RecycleBytes();   // here, not in the window: with a lost network drive Windows can take a while
      } catch (Exception ex) { Error = ex.Message; }
      Done = true;
    }
    // an error in a worker thread would end the whole program: so nothing may leave it
    void Worker() { try { WorkerLoop(); } catch (Exception ex) { Error = ex.Message; try { lock (work) Monitor.PulseAll(work); } catch { } } }
    void WorkerLoop() {
      string tr = TempRoot.ToLowerInvariant(), dr = DownloadsRoot.ToLowerInvariant();
      DateTime old = DateTime.UtcNow.AddDays(-90);
      while (!Cancel) {
        string dir = null;
        lock (work) {
          while (work.Count == 0 && busy > 0 && !Cancel) Monitor.Wait(work, 200);
          if (work.Count == 0 || Cancel) { Monitor.PulseAll(work); return; }
          dir = work.Pop(); busy++;
        }
        try {
          Current = dir; Interlocked.Increment(ref Dirs);
          FileSystemInfo[] items = null;
          try { items = new DirectoryInfo(dir).GetFileSystemInfos(); } catch { Interlocked.Increment(ref Skipped); }
          if (items != null) {
            var sub = new List<string>();
            long f = 0, by = 0, tb = 0, ob = 0, oc = 0; var cb = new long[12];
            var ab = new long[4]; var ac = new long[4]; var sb = new long[4]; var sc = new long[4];
            var le = new Dictionary<string, long[]>(StringComparer.OrdinalIgnoreCase); var lo = new List<KeyValuePair<long, string>>();
            DateTime nowU = DateTime.UtcNow;
            foreach (var it in items) {
              if (Cancel) break;
              try {
                if ((it.Attributes & FileAttributes.Directory) != 0) {
                  if ((it.Attributes & FileAttributes.ReparsePoint) == 0) sub.Add(it.FullName);   // no junctions: no loops, nothing counted twice
                  continue;
                }
                var fi = (FileInfo)it; long len = fi.Length; string p = fi.FullName, lower = p.ToLowerInvariant();
                f++; by += len;
                int c = Classify(p, lower); Interlocked.Add(ref CatBytes[c], len); Interlocked.Increment(ref CatCount[c]); cb[c] += len;
                if (tr.Length > 0 && lower.StartsWith(tr)) tb += len;
                DateTime lw = fi.LastWriteTimeUtc;
                if (dr.Length > 0 && lower.StartsWith(dr) && lw < old) { ob += len; oc++; lo.Add(new KeyValuePair<long, string>(len, p)); }
                double days = (nowU - lw).TotalDays; int ai = days < 30 ? 0 : days < 365 ? 1 : days < 1095 ? 2 : 3; ab[ai] += len; ac[ai]++;
                int si = len < 1048576 ? 0 : len < 104857600 ? 1 : len < 1073741824 ? 2 : 3; sb[si] += len; sc[si]++;
                string e = Path.GetExtension(p); e = string.IsNullOrEmpty(e) ? "–" : e.TrimStart('.').ToLowerInvariant();
                long[] ev; if (!le.TryGetValue(e, out ev)) { ev = new long[2]; le[e] = ev; } ev[0] += len; ev[1]++;
                lock (Largest) {
                  if (Largest.Count < 20 || len > Largest[Largest.Count - 1].Key) {
                    Largest.Add(new KeyValuePair<long, string>(len, p)); Largest.Sort((x, y) => y.Key.CompareTo(x.Key));
                    if (Largest.Count > 20) Largest.RemoveAt(20);
                  }
                }
                if (len >= 1048576 && c != 10) lock (bySize) {
                  if (bySizeCount < 300000) { List<string> l; if (!bySize.TryGetValue(len, out l)) { l = new List<string>(1); bySize[len] = l; } l.Add(p); bySizeCount++; }
                }
              } catch { Interlocked.Increment(ref Skipped); }
            }
            string dk = dir.TrimEnd('\\');
            lock (dirBytes) dirBytes[dk] = by;
            if (by > 0) lock (dirCat) dirCat[dk] = cb;
            Interlocked.Add(ref Files, f); Interlocked.Add(ref Bytes, by); Interlocked.Add(ref TempBytes, tb); Interlocked.Add(ref OldDlBytes, ob); Interlocked.Add(ref OldDlCount, oc);
            for (int q = 0; q < 4; q++) { Interlocked.Add(ref AgeBytes[q], ab[q]); Interlocked.Add(ref AgeCount[q], ac[q]); Interlocked.Add(ref SizeBytes[q], sb[q]); Interlocked.Add(ref SizeCount[q], sc[q]); }
            if (by > 0) {
              string rel = dir.Length > rootPath.Length ? dir.Substring(rootPath.Length).TrimStart('\\', '/') : "";
              string[] parts = rel.Length == 0 ? new string[0] : rel.Split('\\', '/');
              string k1 = parts.Length == 0 ? "." : parts[0], k2 = parts.Length < 2 ? k1 : parts[0] + "\\" + parts[1];
              lock (folder1) { long v; folder1.TryGetValue(k1, out v); folder1[k1] = v + by; folder2.TryGetValue(k2, out v); folder2[k2] = v + by; }
            }
            lock (exts) foreach (var kv in le) { long[] ev; if (!exts.TryGetValue(kv.Key, out ev)) { ev = new long[2]; exts[kv.Key] = ev; } ev[0] += kv.Value[0]; ev[1] += kv.Value[1]; }
            if (lo.Count > 0) lock (oldDl) oldDl.AddRange(lo);
            if (sub.Count > 0) lock (work) { foreach (string d in sub) work.Push(d); Monitor.PulseAll(work); }
          }
        } finally { lock (work) { busy--; Monitor.PulseAll(work); } }
      }
    }
    // same size first, then the same content (SHA-256 of the whole file; above 512 MB of three 4-MB samples)
    // step 1: a quick fingerprint (start, middle, end, 64 KB each) sorts out almost all different files;
    // step 2: only files with the same fingerprint are read completely (above 256 MB: three 4-MB samples)
    void FindDuplicates() {
      Phase = "dup";
      var groups = new List<KeyValuePair<long, List<string>>>();
      foreach (var kv in bySize) if (kv.Value.Count > 1) groups.Add(kv);
      groups.Sort((a, b) => b.Key.CompareTo(a.Key));
      if (groups.Count > 3000) groups.RemoveRange(3000, groups.Count - 3000);
      long quick = 0; foreach (var g in groups) quick += g.Value.Count * Math.Min(g.Key, 3L * 65536);
      DupTotal = quick * 2; DupDone = 0;   // the second half of the bar is for the full comparison
      var cand = new List<KeyValuePair<long, List<string>>>();
      foreach (var g in groups) {
        if (Cancel) return;
        var byQuick = new Dictionary<string, List<string>>();
        foreach (string p in g.Value) {
          if (Cancel) return;
          Current = p; string h = Sample(p, g.Key, 65536); DupDone += Math.Min(g.Key, 3L * 65536); if (h == null) continue;
          List<string> l; if (!byQuick.TryGetValue(h, out l)) { l = new List<string>(); byQuick[h] = l; } l.Add(p);
        }
        foreach (var l in byQuick.Values) if (l.Count > 1) cand.Add(new KeyValuePair<long, List<string>>(g.Key, l));
      }
      long full = 0; foreach (var g in cand) full += g.Value.Count * HashCost(g.Key);
      long done1 = DupDone; DupTotal = done1 + Math.Max(1, full);
      // the full comparison runs on several threads at once
      int next = -1, n = Math.Max(2, Math.Min(4, Environment.ProcessorCount));
      var ts = new Thread[n];
      for (int i = 0; i < n; i++) {
        ts[i] = new Thread(() => { try {
          int k;
          while (!Cancel && (k = Interlocked.Increment(ref next)) < cand.Count) {
            var g = cand[k]; var byHash = new Dictionary<string, List<string>>();
            foreach (string p in g.Value) {
              if (Cancel) return;
              Current = p; string h = Hash(p, g.Key); Interlocked.Add(ref DupDone, HashCost(g.Key)); if (h == null) continue;
              List<string> l; if (!byHash.TryGetValue(h, out l)) { l = new List<string>(); byHash[h] = l; } l.Add(p);
            }
            foreach (var hv in byHash.Values) if (hv.Count > 1) {
              var row = new List<string>(); row.Add(g.Key.ToString(CultureInfo.InvariantCulture)); row.AddRange(hv);
              lock (Duplicates) { Duplicates.Add(row.ToArray()); DupGroups++; DupWaste += g.Key * (hv.Count - 1); }
            }
          }
        } catch (Exception ex) { Error = ex.Message; } });
        ts[i].IsBackground = true; ts[i].Priority = System.Threading.ThreadPriority.BelowNormal; ts[i].Start();
      }
      foreach (var t in ts) t.Join();
    }
    const long FullLimit = 67108864L, Piece = 1048576L; const int Pieces = 16;
    static long HashCost(long len) { return len <= FullLimit ? len : Pieces * Piece; }
    // Windows' own fast SHA-256 (CryptoAPI); if that is not available, the built-in one
    static System.Security.Cryptography.HashAlgorithm NewSha() {
      try { return new System.Security.Cryptography.SHA256CryptoServiceProvider(); } catch { return System.Security.Cryptography.SHA256.Create(); }
    }
    static string Sample(string path, long len, int size) {
      try {
        using (var sha = NewSha())
        using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, size)) {
          var buf = new byte[size]; var all = new MemoryStream();
          long[] pos = len <= 3L * size ? new long[] { 0 } : new long[] { 0, len / 2, len - size };
          foreach (long ps in pos) { fs.Position = ps; int n = fs.Read(buf, 0, buf.Length); all.Write(buf, 0, n); if (len <= 3L * size) { int m; while ((m = fs.Read(buf, 0, buf.Length)) > 0) all.Write(buf, 0, m); } }
          return BitConverter.ToString(sha.ComputeHash(all.ToArray()));
        }
      } catch { return null; }
    }
    // biggest savings first; a copy so the window can read it safely
    // drives are asked on a separate thread: a sleeping disk or a lost network drive can take many seconds to answer
    public static volatile string[][] Drives;
    public static void LoadDrives() {
      Drives = null;
      var t = new Thread(() => {
        var l = new List<string[]>();
        try {
          foreach (var d in DriveInfo.GetDrives()) {
            try {
              if (d.DriveType != DriveType.Fixed || !d.IsReady) continue;
              l.Add(new[] { d.Name.TrimEnd('\\'), d.RootDirectory.FullName, (d.TotalSize - d.TotalFreeSpace).ToString(CultureInfo.InvariantCulture) });
            } catch { }
          }
        } catch { }
        Drives = l.ToArray();
      });
      t.IsBackground = true; t.Start();
    }
    public string[][] TopDuplicates(int max) {
      List<string[]> l; lock (Duplicates) l = new List<string[]>(Duplicates);
      l.Sort((a, b) => (long.Parse(b[0], CultureInfo.InvariantCulture) * (b.Length - 2)).CompareTo(long.Parse(a[0], CultureInfo.InvariantCulture) * (a.Length - 2)));
      if (l.Count > max) l.RemoveRange(max, l.Count - max);
      return l.ToArray();
    }
    public KeyValuePair<long, string>[] LargestCopy() { lock (Largest) return Largest.ToArray(); }
    // biggest folders: depth 1 = directly inside the analysed folder, depth 2 = one level deeper
    public KeyValuePair<string, long>[] TopFolders(int depth, int max) {
      List<KeyValuePair<string, long>> l; lock (folder1) l = new List<KeyValuePair<string, long>>(depth == 1 ? folder1 : folder2);
      l.Sort((a, b) => b.Value.CompareTo(a.Value)); if (l.Count > max) l.RemoveRange(max, l.Count - max); return l.ToArray();
    }
    // most space by file ending: ending, bytes, number of files
    public string[][] TopExtensions(int max) {
      var l = new List<KeyValuePair<string, long[]>>(); lock (exts) foreach (var kv in exts) l.Add(new KeyValuePair<string, long[]>(kv.Key, new[] { kv.Value[0], kv.Value[1] }));
      l.Sort((a, b) => b.Value[0].CompareTo(a.Value[0])); if (l.Count > max) l.RemoveRange(max, l.Count - max);
      var r = new string[l.Count][]; for (int i = 0; i < l.Count; i++) r[i] = new[] { l[i].Key, l[i].Value[0].ToString(CultureInfo.InvariantCulture), l[i].Value[1].ToString(CultureInfo.InvariantCulture) };
      return r;
    }
    public KeyValuePair<long, string>[] OldDownloads(int max) {
      List<KeyValuePair<long, string>> l; lock (oldDl) l = new List<KeyValuePair<long, string>>(oldDl);
      l.Sort((a, b) => b.Key.CompareTo(a.Key)); if (l.Count > max) l.RemoveRange(max, l.Count - max); return l.ToArray();
    }

    // ---- may this file go to the recycle bin? Very strict - when in doubt it stays.
    // "" = yes; otherwise the reason why not (shown to the user).
    static readonly HashSet<string> keepExt = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
      "dll","sys","drv","ocx","ini","inf","cat","db","sqlite","sqlite3","dat","cfg","config","reg","ps1","psm1","bat","cmd","vbs","js","pst","ost","nst","lnk","url","kdbx","key","pem","pfx","p12","wallet" };
    static string[] safeRootsCache;
    public static string[] SafeRoots() {
      if (safeRootsCache != null) return safeRootsCache;
      var l = new List<string>(); string prof = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
      foreach (string d in new[] { Path.Combine(prof, "Downloads"), Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
                                   Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), Environment.GetFolderPath(Environment.SpecialFolder.MyVideos), Environment.GetFolderPath(Environment.SpecialFolder.MyMusic) }) {
        if (string.IsNullOrEmpty(d) || d.IndexOf("OneDrive", StringComparison.OrdinalIgnoreCase) >= 0) continue;   // cloud folders: deleting would delete in the cloud too
        try { l.Add(Path.GetFullPath(d).TrimEnd('\\') + "\\"); } catch { }
      }
      safeRootsCache = l.ToArray(); return safeRootsCache;
    }
    // many files at once (duplicate list): "" = may go to the recycle bin, otherwise the reason
    public static string[] SafeBatch(string[] paths) { var r = new string[paths.Length]; for (int i = 0; i < paths.Length; i++) r[i] = SafeToRemove(paths[i]); return r; }
    // which copy of identical files stays: one outside Downloads, without "(1)"/"copy" in the name, the oldest
    public static string Keeper(string[] paths) {
      string best = null; int bk = int.MaxValue; DateTime bt = DateTime.MaxValue;
      foreach (string p in paths) {
        int k = 0;
        if (p.IndexOf("\\Downloads\\", StringComparison.OrdinalIgnoreCase) >= 0) k += 100;
        string n = Path.GetFileNameWithoutExtension(p) ?? "";
        if (System.Text.RegularExpressions.Regex.IsMatch(n, @"\(\d+\)$|[-_ ](copy|kopie)$", System.Text.RegularExpressions.RegexOptions.IgnoreCase)) k += 10;
        DateTime t = DateTime.MaxValue; try { t = File.GetLastWriteTime(p); } catch { }
        if (best == null || k < bk || (k == bk && t < bt)) { best = p; bk = k; bt = t; }
      }
      return best;
    }

    // ---- folder sizes for the folder view (like Explorer, but with the sizes)
    public string RootPath { get { return rootPath; } }
    Dictionary<string, long> treeTotal; Dictionary<string, List<string>> treeKids;
    void BuildTree() {
      var tot = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase); var kids = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);
      List<KeyValuePair<string, long>> all; lock (dirBytes) all = new List<KeyValuePair<string, long>>(dirBytes);
      var known = new HashSet<string>(StringComparer.OrdinalIgnoreCase); foreach (var kv in all) known.Add(kv.Key);
      foreach (var kv in all) {
        string par = null; try { par = Path.GetDirectoryName(kv.Key); } catch { }
        if (par != null) { par = par.TrimEnd('\\'); if (known.Contains(par)) { List<string> l; if (!kids.TryGetValue(par, out l)) { l = new List<string>(); kids[par] = l; } l.Add(kv.Key); } }
        // the size of a folder counts everything below it
        string d = kv.Key; int guard = 0;
        while (d != null && known.Contains(d) && guard++ < 200) {
          long t; tot.TryGetValue(d, out t); tot[d] = t + kv.Value;
          string up = null; try { up = Path.GetDirectoryName(d); } catch { }
          d = up == null ? null : up.TrimEnd('\\');
        }
      }
      treeTotal = tot; treeKids = kids;
    }
    public long FolderSize(string dir) { long v = 0; if (treeTotal != null) treeTotal.TryGetValue(dir.TrimEnd('\\'), out v); return v; }
    public long FolderOwnFiles(string dir) { long v = 0; lock (dirBytes) dirBytes.TryGetValue(dir.TrimEnd('\\'), out v); return v; }
    // sub-folders of a folder, biggest first: path, size
    public KeyValuePair<string, long>[] Children(string dir) {
      var r = new List<KeyValuePair<string, long>>(); List<string> l;
      if (treeKids != null && treeKids.TryGetValue(dir.TrimEnd('\\'), out l)) foreach (string k in l) r.Add(new KeyValuePair<string, long>(k, FolderSize(k)));
      r.Sort((a, b) => b.Value.CompareTo(a.Value)); return r.ToArray();
    }
    // folders that hold the most of one kind of file (e.g. where the pictures are)
    public KeyValuePair<string, long>[] CategoryFolders(int cat, int max) {
      var r = new List<KeyValuePair<string, long>>();
      lock (dirCat) foreach (var kv in dirCat) if (kv.Value[cat] > 0) r.Add(new KeyValuePair<string, long>(kv.Key, kv.Value[cat]));
      r.Sort((a, b) => b.Value.CompareTo(a.Value)); if (r.Count > max) r.RemoveRange(max, r.Count - max); return r.ToArray();
    }
    readonly Dictionary<string, long> dirBytes = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase);
    readonly Dictionary<string, long[]> dirCat = new Dictionary<string, long[]>(StringComparer.OrdinalIgnoreCase);
    public static string SafeToRemove(string path) {
      try {
        string full = Path.GetFullPath(path);
        bool inRoot = false; foreach (string r in SafeRoots()) if (full.StartsWith(r, StringComparison.OrdinalIgnoreCase)) { inRoot = true; break; }
        if (!inRoot) return "outside";
        foreach (string part in full.Split('\\')) if (part.StartsWith(".") || part.Equals("AppData", StringComparison.OrdinalIgnoreCase) || part.Equals("My Games", StringComparison.OrdinalIgnoreCase) || part.Equals("WindowsPowerShell", StringComparison.OrdinalIgnoreCase) || part.StartsWith("Visual Studio", StringComparison.OrdinalIgnoreCase) || part.StartsWith("Outlook", StringComparison.OrdinalIgnoreCase)) return "appfolder";
        var fi = new FileInfo(full);
        if (!fi.Exists) return "missing";
        var at = fi.Attributes;
        if ((at & (FileAttributes.System | FileAttributes.Hidden)) != 0) return "system";
        if ((at & FileAttributes.ReadOnly) != 0) return "readonly";
        if ((at & FileAttributes.ReparsePoint) != 0) return "link";
        string e = fi.Extension.TrimStart('.'); if (keepExt.Contains(e)) return "type";
        if ((DateTime.Now - fi.LastWriteTime).TotalHours < 24) return "recent";
        return "";
      } catch { return "error"; }
    }
    [StructLayout(LayoutKind.Sequential, Pack = 4)] struct RBInfo32 { public int cbSize; public long i64Size; public long i64NumItems; }
    [StructLayout(LayoutKind.Sequential)] struct RBInfo64 { public int cbSize; public long i64Size; public long i64NumItems; }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, EntryPoint = "SHQueryRecycleBinW")] static extern int RB32(string root, ref RBInfo32 info);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, EntryPoint = "SHQueryRecycleBinW")] static extern int RB64(string root, ref RBInfo64 info);
    // size of the recycle bin on all drives, in one quick call (no list of every item)
    public static double RecycleBytes() {
      try {
        if (IntPtr.Size == 8) { var i = new RBInfo64(); i.cbSize = Marshal.SizeOf(typeof(RBInfo64)); if (RB64(null, ref i) == 0) return i.i64Size; }
        else { var i = new RBInfo32(); i.cbSize = Marshal.SizeOf(typeof(RBInfo32)); if (RB32(null, ref i) == 0) return i.i64Size; }
      } catch { }
      return 0;
    }
    // up to 64 MB the whole file; bigger files: 16 pieces of 1 MB spread evenly (same size + 16 equal pieces = practically certain)
    static string Hash(string path, long len) {
      try {
        using (var sha = NewSha())
        using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 1 << 16)) {
          if (len <= FullLimit) return BitConverter.ToString(sha.ComputeHash(fs));
          var buf = new byte[Piece];
          for (int i = 0; i < Pieces; i++) {
            fs.Position = (len - Piece) * i / (Pieces - 1);
            int got = 0, m; while (got < buf.Length && (m = fs.Read(buf, got, buf.Length - got)) > 0) got += m;
            sha.TransformBlock(buf, 0, got, null, 0);
          }
          sha.TransformFinalBlock(new byte[0], 0, 0);
          return "S" + BitConverter.ToString(sha.Hash);
        }
      } catch { return null; }
    }
  }

  static class Ext {
    public static string[] Select2(this char[] cs) { var l = new string[cs.Length]; for (int i = 0; i < cs.Length; i++) l[i] = cs[i] == ' ' ? " " : cs[i].ToString(); return l; }
  }

  // ================================================================== tools for professionals (all measuring runs on background threads)
  // ---- route analysis (like MTR / WinMTR): every hop on the way to the target is pinged again and again
  public class MtrHop {
    public int Ttl; public string Address = "", Host = ""; public int Sent, Recv; public double Last = -1, Best = -1, Worst = -1, Sum;
    public readonly Dictionary<string, int> Seen = new Dictionary<string, int>();   // a hop can answer from several addresses: the most frequent one is shown
    public double Avg { get { return Recv > 0 ? Sum / Recv : -1; } }
    public double LossPct { get { return Sent > 0 ? 100.0 * (Sent - Recv) / Sent : 0; } }
  }
  public class Mtr {
    public string Target, TargetIp = "", Error = "";
    public int MaxHops = 30, Rounds = 20, Round, LastHop = 30;
    public volatile bool Done, Cancel;
    public readonly MtrHop[] Hops = new MtrHop[31];
    readonly object gate = new object();
    public Mtr(string target, int rounds) { Target = target; Rounds = rounds; for (int i = 1; i <= 30; i++) Hops[i] = new MtrHop { Ttl = i }; }
    public void Start() { var t = new Thread(Run); t.IsBackground = true; t.Start(); }
    void Run() {
      try {
        System.Net.IPAddress ip;
        if (!System.Net.IPAddress.TryParse(Target, out ip)) {
          ip = null; foreach (var a in System.Net.Dns.GetHostAddresses(Target)) if (a.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork) { ip = a; break; }
          if (ip == null) throw new Exception("no IPv4 address for " + Target);
        }
        TargetIp = ip.ToString();
        var buf = new byte[32];
        for (Round = 1; Round <= Rounds && !Cancel; Round++) {
          var sw0 = Stopwatch.StartNew();
          int hops = LastHop; var threads = new List<Thread>();
          for (int ttl = 1; ttl <= hops; ttl++) {
            int t0 = ttl;
            var th = new Thread(() => {
              var h = Hops[t0];
              try {
                using (var p = new System.Net.NetworkInformation.Ping()) {
                  var sw = Stopwatch.StartNew();
                  var r = p.Send(ip, 1500, buf, new System.Net.NetworkInformation.PingOptions(t0, true));
                  double ms = sw.Elapsed.TotalMilliseconds;
                  lock (gate) {
                    h.Sent++;
                    if (r.Status == System.Net.NetworkInformation.IPStatus.Success || r.Status == System.Net.NetworkInformation.IPStatus.TtlExpired) {
                      h.Recv++; h.Last = ms; h.Sum += ms; if (h.Best < 0 || ms < h.Best) h.Best = ms; if (ms > h.Worst) h.Worst = ms;
                      if (r.Address != null) {
                        string a0 = r.Address.ToString(); int c0; h.Seen.TryGetValue(a0, out c0); h.Seen[a0] = c0 + 1;
                        string best = h.Address; int bc = 0; if (best != "") h.Seen.TryGetValue(best, out bc);
                        if (c0 + 1 > bc && a0 != best) { h.Address = a0; h.Host = ""; ResolveLater(h); }
                      }
                      if (r.Status == System.Net.NetworkInformation.IPStatus.Success && t0 < LastHop) LastHop = t0;
                    }
                  }
                }
              } catch { lock (gate) h.Sent++; }
            });
            th.IsBackground = true; th.Start(); threads.Add(th);
            Thread.Sleep(8);   // small gap between the stations: the answers do not arrive all at the same moment
          }
          foreach (var th in threads) th.Join();
          int rest = 1000 - (int)sw0.ElapsedMilliseconds; if (rest > 0 && !Cancel) Thread.Sleep(rest);
        }
      } catch (Exception ex) { Error = ex.Message; }
      Done = true;
    }
    static void ResolveLater(MtrHop h) {
      var t = new Thread(() => { try { h.Host = System.Net.Dns.GetHostEntry(h.Address).HostName; } catch { } }); t.IsBackground = true; t.Start();
    }
    // a copy of the hops that answered (or lie before the last one), for display
    public List<MtrHop> Snapshot() {
      var l = new List<MtrHop>();
      lock (gate) { for (int i = 1; i <= Math.Min(LastHop, 30); i++) { var h = Hops[i]; if (h.Sent == 0) continue; l.Add(new MtrHop { Ttl = h.Ttl, Address = h.Address, Host = h.Host, Sent = h.Sent, Recv = h.Recv, Last = h.Last, Best = h.Best, Worst = h.Worst, Sum = h.Sum }); } }
      return l;
    }
  }

  // ---- DNS comparison: how fast different DNS servers answer (UDP, record type A, popular names)
  public class DnsServerResult { public string Name = "", Ip = ""; public List<double> Times = new List<double>(); public int Fail; public double Median { get { if (Times.Count == 0) return -1; var t = new List<double>(Times); t.Sort(); return t[t.Count / 2]; } } }
  public class DnsBench {
    public readonly List<DnsServerResult> Servers = new List<DnsServerResult>();
    public string[] Names = { "google.com", "wikipedia.org", "amazon.de", "youtube.com", "netflix.com", "microsoft.com", "web.de", "spiegel.de" };
    public int Rounds = 3; public volatile bool Done, Cancel; public volatile int Progress;
    public void Add(string name, string ip) { if (string.IsNullOrEmpty(ip)) return; foreach (var s in Servers) if (s.Ip == ip) return; Servers.Add(new DnsServerResult { Name = name, Ip = ip }); }
    public void Start() { var t = new Thread(Run); t.IsBackground = true; t.Start(); }
    void Run() {
      int total = Rounds * Names.Length * Math.Max(1, Servers.Count), n = 0; var rnd = new Random();
      for (int r = 0; r < Rounds && !Cancel; r++)
        foreach (var name in Names)
          foreach (var s in Servers) {
            if (Cancel) break;
            double ms = Query(s.Ip, name, (ushort)rnd.Next(1, 65535));
            lock (s) { if (ms >= 0) s.Times.Add(ms); else s.Fail++; }
            Progress = (int)(100.0 * ++n / total);
          }
      Done = true;
    }
    static double Query(string server, string name, ushort id) {
      try {
        var q = new List<byte> { (byte)(id >> 8), (byte)id, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0 };
        foreach (var part in name.Split(new[] { '.' })) { q.Add((byte)part.Length); q.AddRange(System.Text.Encoding.ASCII.GetBytes(part)); }
        q.AddRange(new byte[] { 0, 0, 1, 0, 1 });
        using (var u = new System.Net.Sockets.UdpClient(System.Net.IPAddress.Parse(server).AddressFamily)) {
          u.Client.ReceiveTimeout = 2000;
          var ep = new System.Net.IPEndPoint(System.Net.IPAddress.Parse(server), 53);
          var sw = Stopwatch.StartNew();
          u.Send(q.ToArray(), q.Count, ep);
          var from = new System.Net.IPEndPoint(System.Net.IPAddress.Any, 0);
          var a = u.Receive(ref from);
          double ms = sw.Elapsed.TotalMilliseconds;
          if (a.Length < 12 || a[0] != (byte)(id >> 8) || a[1] != (byte)id || (a[3] & 0x0F) != 0) return -1;   // wrong answer or error code
          return ms;
        }
      } catch { return -1; }
    }
    // the DNS servers Windows uses right now (from the active network adapters)
    public static string[] SystemDns() {
      var l = new List<string>();
      try {
        foreach (var ni in System.Net.NetworkInformation.NetworkInterface.GetAllNetworkInterfaces()) {
          if (ni.OperationalStatus != System.Net.NetworkInformation.OperationalStatus.Up || ni.NetworkInterfaceType == System.Net.NetworkInformation.NetworkInterfaceType.Loopback) continue;
          var p = ni.GetIPProperties(); bool gw = false; foreach (var g in p.GatewayAddresses) if (g.Address != null && !g.Address.Equals(System.Net.IPAddress.Any)) gw = true;
          if (!gw) continue;
          foreach (var d in p.DnsAddresses) if (d.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork && !l.Contains(d.ToString())) l.Add(d.ToString());
        }
      } catch { }
      return l.ToArray();
    }
  }

  // ---- IPv4 / IPv6: the same target over both protocols (DS-Lite and similar tunnels show up as an extra delay on IPv4)
  public class IpCompare {
    public string V4Target = "1.1.1.1", V6Target = "2606:4700:4700::1111";
    public List<double> V4 = new List<double>(), V6 = new List<double>(); public int V4Lost, V6Lost, Count = 20;
    public bool V6Address; public volatile bool Done, Cancel; public volatile int Progress;
    public void Start() { var t = new Thread(Run); t.IsBackground = true; t.Start(); }
    void Run() {
      try {
        foreach (var ni in System.Net.NetworkInformation.NetworkInterface.GetAllNetworkInterfaces()) {
          if (ni.OperationalStatus != System.Net.NetworkInformation.OperationalStatus.Up) continue;
          foreach (var ua in ni.GetIPProperties().UnicastAddresses)
            if (ua.Address.AddressFamily == System.Net.Sockets.AddressFamily.InterNetworkV6 && !ua.Address.IsIPv6LinkLocal && !ua.Address.IsIPv6SiteLocal && !System.Net.IPAddress.IsLoopback(ua.Address)) {
              var b = ua.Address.GetAddressBytes(); if ((b[0] & 0xE0) == 0x20) V6Address = true;   // global unicast 2000::/3
            }
        }
      } catch { }
      using (var p = new System.Net.NetworkInformation.Ping()) {
        for (int i = 0; i < Count && !Cancel; i++) {
          Probe(p, V4Target, V4, ref V4Lost);
          if (V6Address) Probe(p, V6Target, V6, ref V6Lost); else V6Lost++;
          Progress = 100 * (i + 1) / Count; Thread.Sleep(200);
        }
      }
      Done = true;
    }
    void Probe(System.Net.NetworkInformation.Ping p, string target, List<double> list, ref int lost) {
      try { var r = p.Send(target, 1500); if (r.Status == System.Net.NetworkInformation.IPStatus.Success) { lock (list) list.Add(r.RoundtripTime); } else lost++; } catch { lost++; }
    }
    public static double Median(List<double> l) { lock (l) { if (l.Count == 0) return -1; var t = new List<double>(l); t.Sort(); return t[t.Count / 2]; } }
  }
}
