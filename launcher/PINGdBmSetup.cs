// PINGdBm-Setup.exe - installs PINGdBm firmly on this PC (MIT licence, see LICENSE)
//
// The portable PINGdBm.exe needs no installation (it works from a USB stick). This setup is for people who want
// PINGdBm like a normal program:
//  - copies PINGdBm.exe to %LOCALAPPDATA%\Programs\PINGdBm (no administrator rights needed, only for this Windows user)
//  - start menu entry, optional desktop shortcut
//  - entry under Windows "Apps" (Settings -> Apps -> Installed apps) for uninstalling
// Measurements and settings then live in %LOCALAPPDATA%\Programs\PINGdBm\PINGdBm-App.
// "PINGdBm-Setup.exe /uninstall" removes everything again (asks whether the measurements should stay).
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Text;
using System.Collections.Generic;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("PINGdBm Setup")]
[assembly: AssemblyProduct("PINGdBm")]
[assembly: AssemblyDescription("Installs PINGdBm for the current Windows user")]
[assembly: AssemblyCopyright("Copyright (c) 2026 Jan Kiaulehn - MIT License")]

static class Setup {
  const string App = "PINGdBm";
  const string UninstKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\PINGdBm";
  static bool De = System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de";
  static string L(string de, string en) { return De ? de : en; }
  static string Dir { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", App); } }
  static string StartLnk { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), App + ".lnk"); } }
  static string UninstLnk { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), App + " deinstallieren.lnk"); } }
  static string DeskLnk { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), App + ".lnk"); } }

  [STAThread]
  static int Main(string[] args) {
    Application.EnableVisualStyles();
    try {
      foreach (var a in args) if (a.Equals("/uninstall", StringComparison.OrdinalIgnoreCase) || a.Equals("-uninstall", StringComparison.OrdinalIgnoreCase)) return Uninstall();
      // the copy in the program folder ("PINGdBm-Deinstallieren.exe") removes PINGdBm also when it is simply double-clicked
      if (Path.GetFileNameWithoutExtension(Assembly.GetExecutingAssembly().Location).IndexOf("deinstall", StringComparison.OrdinalIgnoreCase) >= 0) return Uninstall();
      return Install();
    } catch (Exception ex) {
      MessageBox.Show(L("Das hat leider nicht geklappt:\n", "That did not work:\n") + ex.Message, App, MessageBoxButtons.OK, MessageBoxIcon.Warning);
      return 1;
    }
  }

  static string Version() {
    using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("version")) {
      if (s == null) return "";
      using (var r = new StreamReader(s)) return r.ReadToEnd().Trim();
    }
  }

  // ---------------------------------------------------------------- install
  // sharp on high-resolution screens (otherwise Windows stretches the window and it looks blurred / pixelated)
  [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  static readonly Color Bg = Color.FromArgb(13, 12, 11), Card = Color.FromArgb(28, 25, 24), Ink = Color.FromArgb(246, 239, 233),
                        Muted = Color.FromArgb(176, 160, 148), Accent = Color.FromArgb(249, 115, 22), Line = Color.FromArgb(54, 48, 45);
  static Button MakeButton(string text, bool primary) {
    var b = new Button { Text = text, FlatStyle = FlatStyle.Flat, BackColor = primary ? Accent : Card, ForeColor = primary ? Color.White : Ink, Cursor = Cursors.Hand };
    b.FlatAppearance.BorderSize = primary ? 0 : 1; b.FlatAppearance.BorderColor = Line;
    b.FlatAppearance.MouseOverBackColor = primary ? Color.FromArgb(234, 98, 10) : Color.FromArgb(44, 40, 38);
    return b;
  }
  static int Install() {
    try { SetProcessDPIAware(); } catch { }
    string ver = Version();
    bool update = File.Exists(Path.Combine(Dir, "PINGdBm.exe"));
    var f = new Form { Text = App + " " + ver + " – Setup", FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false,
                       StartPosition = FormStartPosition.CenterScreen, AutoScaleMode = AutoScaleMode.None,
                       ClientSize = new Size(580, 390), Font = new Font("Segoe UI", 10f), BackColor = Bg, ForeColor = Ink };
    try { f.Icon = Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location); } catch { }
    var logo = new PictureBox { Left = 24, Top = 22, Width = 56, Height = 56, SizeMode = PictureBoxSizeMode.Zoom };
    try { logo.Image = new Icon(f.Icon, 64, 64).ToBitmap(); } catch { }
    var head = new Label { Text = update ? L("PINGdBm aktualisieren", "Update PINGdBm") : L("PINGdBm installieren", "Install PINGdBm"),
                           Font = new Font("Segoe UI Semibold", 16f), Left = 92, Top = 22, Width = 440, Height = 34 };
    var sub = new Label { Text = L("Version ", "Version ") + ver + L("  ·  fest auf diesem PC", "  ·  firmly on this PC"), ForeColor = Muted, Left = 94, Top = 56, Width = 440, Height = 22 };
    var text = new Label { Left = 24, Top = 96, Width = 532, Height = 86, ForeColor = Muted,
      Text = L("Für dich als Windows-Benutzer, ohne Administrator-Rechte. Deinstallieren geht später unter Einstellungen → Apps.\nOrdner: ", "For you as Windows user, no administrator rights needed. Uninstall later under Settings → Apps.\nFolder: ") + Dir +
             (update ? L("\nDeine Messungen und Einstellungen bleiben erhalten.", "\nYour measurements and settings are kept.") : "") };
    var ckStart = new CheckBox { Text = L("Eintrag im Startmenü", "Start menu entry"), Checked = true, Left = 24, Top = 190, Width = 500, ForeColor = Ink };
    var ckDesk = new CheckBox { Text = L("Verknüpfung auf dem Desktop", "Desktop shortcut"), Checked = !update || File.Exists(DeskLnk), Left = 24, Top = 220, Width = 500, ForeColor = Ink };
    var ckRun = new CheckBox { Text = L("PINGdBm danach starten", "Start PINGdBm afterwards"), Checked = true, Left = 24, Top = 250, Width = 500, ForeColor = Ink };
    // progress: a slim bar in the accent colour and a line saying what is happening
    var bar = new Panel { Left = 24, Top = 292, Width = 532, Height = 6, BackColor = Line, Visible = false };
    var fill = new Panel { Left = 0, Top = 0, Width = 0, Height = 6, BackColor = Accent }; bar.Controls.Add(fill);
    var step = new Label { Left = 24, Top = 302, Width = 532, Height = 22, ForeColor = Muted, Visible = false };
    var ok = MakeButton(update ? L("Aktualisieren", "Update") : L("Installieren", "Install"), true); ok.SetBounds(316, 328, 130, 36);
    var ca = MakeButton(L("Abbrechen", "Cancel"), false); ca.SetBounds(454, 328, 82, 36); ca.DialogResult = DialogResult.Cancel;
    f.Controls.AddRange(new Control[] { logo, head, sub, text, ckStart, ckDesk, ckRun, bar, step, ok, ca });
    bool wantRemove = false;
    if (update) {
      // already installed: the setup can also remove it again
      var rm = MakeButton(L("Entfernen …", "Remove …"), false); rm.SetBounds(24, 328, 130, 36);
      rm.Click += delegate { wantRemove = true; f.DialogResult = DialogResult.Abort; f.Close(); };
      f.Controls.Add(rm);
    }
    f.AcceptButton = ok; f.CancelButton = ca;
    Polish(f, new[] { ok, ca }, update ? (Button)f.Controls[f.Controls.Count - 1] : null);
    string exe = Path.Combine(Dir, "PINGdBm.exe");
    bool done = false;
    ok.Click += delegate {
      if (done) { f.DialogResult = DialogResult.OK; f.Close(); return; }
      ok.Enabled = false; ca.Enabled = false; ckStart.Enabled = ckDesk.Enabled = ckRun.Enabled = false;
      bar.Visible = true; step.Visible = true;
      // the steps are quick; each is shown briefly so you can see that something happens
      var steps = new List<KeyValuePair<string, Action>>();
      steps.Add(new KeyValuePair<string, Action>(L("Ordner anlegen …", "Creating folder …"), () => Directory.CreateDirectory(Dir)));
      steps.Add(new KeyValuePair<string, Action>(L("Programm kopieren …", "Copying program …"), () => {
        using (var s0 = Assembly.GetExecutingAssembly().GetManifestResourceStream("app.exe")) {
          if (s0 == null) throw new InvalidOperationException("app.exe fehlt im Setup");
          using (var o = File.Create(exe)) s0.CopyTo(o);
        }
        string uninst = Path.Combine(Dir, "PINGdBm-Deinstallieren.exe"), self = Assembly.GetExecutingAssembly().Location;
        if (!string.Equals(Path.GetFullPath(self), Path.GetFullPath(uninst), StringComparison.OrdinalIgnoreCase)) File.Copy(self, uninst, true);
        File.WriteAllText(Path.Combine(Dir, "INSTALLED.txt"), "PINGdBm " + ver + " - installed " + DateTime.Now.ToString("s") + "\r\n", Encoding.UTF8);
      }));
      steps.Add(new KeyValuePair<string, Action>(L("Bei Windows anmelden (Apps-Liste) …", "Registering with Windows (apps list) …"), () => Register(ver, exe)));
      steps.Add(new KeyValuePair<string, Action>(L("Verknüpfungen anlegen …", "Creating shortcuts …"), () => {
        try { if (ckStart.Checked) { MakeLink(StartLnk, exe); MakeLink(UninstLnk, Path.Combine(Dir, "PINGdBm-Deinstallieren.exe")); } else { TryDelete(StartLnk); TryDelete(UninstLnk); } } catch { }
        try { if (ckDesk.Checked) MakeLink(DeskLnk, exe); else TryDelete(DeskLnk); } catch { }
      }));
      int k = 0; var tm = new Timer { Interval = 380 };
      tm.Tick += delegate {
        try {
          if (k < steps.Count) {
            step.Text = steps[k].Key; steps[k].Value(); k++;
            fill.Width = bar.Width * k / steps.Count;
            return;
          }
          tm.Stop(); done = true;
          step.Text = "✓  " + (update ? L("PINGdBm wurde aktualisiert.", "PINGdBm has been updated.") : L("PINGdBm ist installiert.", "PINGdBm is installed."));
          step.ForeColor = Color.FromArgb(74, 222, 128);
          ok.Text = ckRun.Checked ? L("Starten", "Start") : L("Fertig", "Done"); ok.Enabled = true; ok.Focus();
        } catch (Exception ex) {
          tm.Stop(); step.ForeColor = Color.FromArgb(248, 113, 113); step.Text = L("Fehler: ", "Error: ") + ex.Message; ca.Enabled = true; ca.Text = L("Schließen", "Close");
        }
      };
      tm.Start();
    };
    var dr = f.ShowDialog();
    if (wantRemove) return Uninstall();
    if (dr != DialogResult.OK || !done) return 0;
    if (ckRun.Checked) Process.Start(new ProcessStartInfo(exe) { WorkingDirectory = Dir, UseShellExecute = true });
    return 0;
  }
  // everything above is laid out for 96 dpi: scale positions and sizes to the real screen (fonts in points scale by themselves),
  // then size the buttons to their text so nothing is cut off, dark title bar like the program
  [System.Runtime.InteropServices.DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int val, int size);
  static void Polish(Form f, Button[] right, Button left) {
    float k = 1f; using (var g = f.CreateGraphics()) k = g.DpiX / 96f;
    if (Math.Abs(k - 1f) > 0.01f) f.Scale(new SizeF(k, k));
    int pad = (int)(24 * k), gap = (int)(10 * k), h = (int)(38 * k), y = f.ClientSize.Height - pad - h, x = f.ClientSize.Width - pad;
    foreach (var b in right) { int w = Math.Max((int)(96 * k), TextRenderer.MeasureText(b.Text, b.Font).Width + (int)(36 * k)); x -= w; b.SetBounds(x, y, w, h); x -= gap; }
    if (left != null) { int w = Math.Max((int)(96 * k), TextRenderer.MeasureText(left.Text, left.Font).Width + (int)(36 * k)); left.SetBounds(pad, y, w, h); }
    f.HandleCreated += delegate { try { int on = 1; DwmSetWindowAttribute(f.Handle, 20, ref on, 4); } catch { } };
  }
  static void Register(string ver, string exe) {
    using (var k = Registry.CurrentUser.CreateSubKey(UninstKey)) {
      k.SetValue("DisplayName", App);
      k.SetValue("DisplayVersion", ver);
      k.SetValue("Publisher", "Jan Kiaulehn");
      k.SetValue("DisplayIcon", exe);
      k.SetValue("InstallLocation", Dir);
      k.SetValue("UninstallString", "\"" + Path.Combine(Dir, "PINGdBm-Deinstallieren.exe") + "\" /uninstall");
      k.SetValue("NoModify", 1, RegistryValueKind.DWord);
      k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
      k.SetValue("EstimatedSize", (int)(new FileInfo(exe).Length / 1024 + 4096), RegistryValueKind.DWord);
    }
  }

  // shortcut via the Windows Script Host (part of Windows), called by reflection - no extra library needed
  static void MakeLink(string lnk, string target) {
    Type t = Type.GetTypeFromProgID("WScript.Shell");
    object sh = Activator.CreateInstance(t);
    object sc = t.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, sh, new object[] { lnk });
    Type st = sc.GetType();
    st.InvokeMember("TargetPath", BindingFlags.SetProperty, null, sc, new object[] { target });
    st.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, sc, new object[] { Path.GetDirectoryName(target) });
    st.InvokeMember("IconLocation", BindingFlags.SetProperty, null, sc, new object[] { target + ",0" });
    st.InvokeMember("Description", BindingFlags.SetProperty, null, sc, new object[] { "PINGdBm – Internet, Ausfälle und Empfang messen" });
    st.InvokeMember("Save", BindingFlags.InvokeMethod, null, sc, null);
  }
  static void TryDelete(string p) { try { if (File.Exists(p)) File.Delete(p); } catch { } }

  // ---------------------------------------------------------------- uninstall
  static int Uninstall() {
    try { SetProcessDPIAware(); } catch { }
    bool fromApp = Array.Exists(Environment.GetCommandLineArgs(), a => a.Equals("/fromapp", StringComparison.OrdinalIgnoreCase));
    // started from PINGdBm itself: the question was already asked there, PINGdBm is closing right now
    if (!fromApp && MessageBox.Show(L("PINGdBm von diesem PC entfernen?\n\nBitte PINGdBm vorher schließen.", "Remove PINGdBm from this PC?\n\nPlease close PINGdBm first."),
                        App, MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return 0;
    // clear question: delete everything, or keep the measurements for a later installation
    var ans = MessageBox.Show(L("Sollen auch deine Messungen, Einstellungen (z. B. Farben) und der Grundriss gelöscht werden?\n\nJa = alles löschen\nNein = behalten (für eine spätere Installation)\n\nGespeichert sind sie in:\n" + Dir + "\\PINGdBm-App",
                                "Delete your measurements, settings (e.g. colours) and floor plan as well?\n\nYes = delete everything\nNo = keep them (for a later installation)\n\nThey are stored in:\n" + Dir + "\\PINGdBm-App"),
                              App, MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question, MessageBoxDefaultButton.Button1);
    var keep = ans == DialogResult.Yes ? DialogResult.No : ans == DialogResult.No ? DialogResult.Yes : DialogResult.Cancel;
    if (keep == DialogResult.Cancel) return 0;
    TryDelete(StartLnk); TryDelete(DeskLnk); TryDelete(UninstLnk);
    try { Registry.CurrentUser.DeleteSubKeyTree(UninstKey, false); } catch { }
    string appDir = Path.Combine(Dir, "PINGdBm-App");
    if (keep == DialogResult.Yes) {
      // remove the program, keep measurements\ and settings.ini
      TryDelete(Path.Combine(Dir, "PINGdBm.exe")); TryDelete(Path.Combine(Dir, "INSTALLED.txt"));
      if (Directory.Exists(appDir)) {
        foreach (var d in Directory.GetDirectories(appDir)) { string n = Path.GetFileName(d).ToLowerInvariant(); if (n != "measurements") try { Directory.Delete(d, true); } catch { } }
        foreach (var fl in Directory.GetFiles(appDir)) { if (!Path.GetFileName(fl).Equals("settings.ini", StringComparison.OrdinalIgnoreCase)) TryDelete(fl); }
      }
      SelfDelete("del /f /q \"" + Path.Combine(Dir, "PINGdBm-Deinstallieren.exe") + "\"");
    } else {
      SelfDelete("rmdir /s /q \"" + Dir + "\"");
    }
    MessageBox.Show(L("PINGdBm wurde entfernt.", "PINGdBm has been removed."), App, MessageBoxButtons.OK, MessageBoxIcon.Information);
    return 0;
  }
  // the uninstaller cannot delete itself while it runs: a hidden command line does it two seconds later
  // retried for up to 30 seconds, because PINGdBm itself may still be closing (its files are in use until then)
  static void SelfDelete(string cmd) {
    string f = Path.Combine(Path.GetTempPath(), "pingdbm-uninstall-" + Guid.NewGuid().ToString("N").Substring(0, 8) + ".cmd");
    string target = cmd.StartsWith("rmdir") ? Dir : Path.Combine(Dir, "PINGdBm-Deinstallieren.exe");
    File.WriteAllText(f, "@echo off\r\nset n=0\r\n:loop\r\ntimeout /t 1 /nobreak >nul\r\n" + cmd + " 2>nul\r\nif not exist \"" + target + "\" goto done\r\nset /a n+=1\r\nif %n% lss 30 goto loop\r\n:done\r\n(goto) 2>nul & del \"%~f0\"\r\n", Encoding.Default);
    var psi = new ProcessStartInfo("cmd.exe", "/c \"" + f + "\"") { CreateNoWindow = true, UseShellExecute = false, WindowStyle = ProcessWindowStyle.Hidden, WorkingDirectory = Path.GetTempPath() };
    Process.Start(psi);
  }
}
