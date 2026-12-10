// PINGdBm.exe - single-file start for PINGdBm (MIT licence, see LICENSE)
//
// What this small program does, and nothing more:
//  1. It carries the complete PINGdBm program folder inside itself (resource "payload.bin":
//     gzip of "PDBM1", file count, then for every file its path and bytes; the first file is VERSION).
//  2. On start it unpacks it into the folder "PINGdBm-App" right next to the .exe
//     (on a USB stick: on the stick). Nothing is written to Windows, the registry or the user profile.
//     Measurements, settings and the cache already in that folder are never overwritten.
//  3. It starts PINGdBm.ps1 with the PowerShell 5.1 that is part of Windows, without a console window.
// Unpacking happens only once per version (file VERSION in the folder).
// Build: build\Build-Exe.ps1 (uses the C# compiler that ships with Windows' .NET Framework 4.x).
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;   // GZipStream (System.dll)
using System.Reflection;
using System.Text;
using System.Windows.Forms;

[assembly: AssemblyTitle("PINGdBm")]
[assembly: AssemblyProduct("PINGdBm")]
[assembly: AssemblyDescription("Internet speed, outages and reception - portable, open source")]
[assembly: AssemblyCopyright("Copyright (c) 2026 Jan Kiaulehn - MIT License")]

static class Launcher {
  const string FolderName = "PINGdBm-App";

  [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] static extern IntPtr FindWindow(string cls, string title);
  [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);

  static long launchTicks;
  [STAThread]
  static int Main(string[] args) {
    launchTicks = DateTime.UtcNow.Ticks;
    try { SetProcessDPIAware(); } catch { }
    Application.EnableVisualStyles();
    string exeDir = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
    string dir = Path.Combine(exeDir, FolderName);
    bool de = System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de";
    // a small start window right away: PowerShell needs a few seconds (the first start of a new version a little longer),
    // so you see at once that PINGdBm is coming. It closes by itself as soon as the program window is there.
    var f = new Form { FormBorderStyle = FormBorderStyle.None, StartPosition = FormStartPosition.CenterScreen, ShowInTaskbar = true, Text = "PINGdBm …",
                       BackColor = System.Drawing.Color.FromArgb(13, 12, 11), AutoScaleMode = AutoScaleMode.Dpi, AutoScaleDimensions = new System.Drawing.SizeF(96f, 96f),
                       ClientSize = new System.Drawing.Size(380, 128), TopMost = true };
    try { f.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location); } catch { }
    var pic = new PictureBox { Left = 22, Top = 24, Width = 64, Height = 64, SizeMode = PictureBoxSizeMode.Zoom };
    try { pic.Image = new System.Drawing.Icon(f.Icon, 64, 64).ToBitmap(); } catch { }
    var t1 = new Label { Text = "PINGdBm", Left = 102, Top = 26, Width = 260, Height = 30, ForeColor = System.Drawing.Color.FromArgb(246, 239, 233), Font = new System.Drawing.Font("Segoe UI Semibold", 15f) };
    var t2 = new Label { Text = de ? "wird gestartet …" : "starting …", Left = 104, Top = 58, Width = 260, Height = 22, ForeColor = System.Drawing.Color.FromArgb(176, 160, 148), Font = new System.Drawing.Font("Segoe UI", 10f) };
    var track = new Panel { Left = 104, Top = 92, Width = 250, Height = 4, BackColor = System.Drawing.Color.FromArgb(54, 48, 45) };
    var run = new Panel { Left = 0, Top = 0, Width = 70, Height = 4, BackColor = System.Drawing.Color.FromArgb(249, 115, 22) }; track.Controls.Add(run);
    f.Controls.AddRange(new Control[] { pic, t1, t2, track });
    int result = 0; DateTime started = DateTime.MinValue; int pos = 0;
    var tm = new Timer { Interval = 30 };
    tm.Tick += delegate {
      pos = (pos + 6) % (track.Width + run.Width); run.Left = pos - run.Width;   // a light running along the bar
      if (started == DateTime.MinValue) return;
      IntPtr h = FindWindow(null, "PINGdBm");
      if ((h != IntPtr.Zero && IsWindowVisible(h)) || (DateTime.Now - started).TotalSeconds > 40) { tm.Stop(); f.Close(); }
    };
    f.Shown += delegate {
      tm.Start(); Application.DoEvents();
      try {
        if (NeedsUnpack(dir)) { t2.Text = de ? "wird vorbereitet (einmalig) …" : "preparing (once) …"; Application.DoEvents(); }
        Unpack(dir);
      } catch (Exception ex) {
        tm.Stop(); f.Hide();
        MessageBox.Show("PINGdBm konnte seine Dateien nicht neben der .exe ablegen:\n" + dir + "\n\n" + ex.Message +
          "\n\nBitte die .exe in einen Ordner legen, in den du schreiben darfst (z. B. auf den USB-Stick oder in \"Dokumente\").",
          "PINGdBm", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        result = 1; f.Close(); return;
      }
      t2.Text = de ? "wird gestartet …" : "starting …";
      PrecompileUi(dir);   // first start of a new version: build the display library while PowerShell starts (saves seconds)
      if (!StartApp(dir, args)) { tm.Stop(); result = 2; f.Close(); return; }
      started = DateTime.Now;
    };
    Application.Run(f);
    return result;
  }

  static bool StartApp(string dir, string[] args) {
    string script = Path.Combine(dir, "PINGdBm.ps1");
    var sb = new StringBuilder("-NoProfile -NoLogo -NonInteractive -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\" -LaunchTicks " + launchTicks);
    foreach (string a in args) if (a.StartsWith("-") && a.IndexOfAny(new[] { '"', '&', '|', '<', '>', '^' }) < 0) sb.Append(' ').Append(a);   // only switches such as -Speak, -Big, -Demo
    string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
    string conhost = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "conhost.exe");
    try {
      // conhost --headless: no black console window at all (Windows 10 1903 or newer)
      var psi = new ProcessStartInfo(conhost, "--headless \"" + ps + "\" " + sb) { UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = dir };
      if (!File.Exists(conhost) || Environment.OSVersion.Version.Build < 18362) psi = new ProcessStartInfo(ps, sb.ToString()) { UseShellExecute = false, CreateNoWindow = true, WorkingDirectory = dir };
      Process.Start(psi);
      return true;
    } catch (Exception ex) {
      MessageBox.Show("Windows PowerShell konnte nicht gestartet werden:\n" + ex.Message, "PINGdBm", MessageBoxButtons.OK, MessageBoxIcon.Warning);
      return false;
    }
  }

  // The display library (GlutUI.cs) is compiled once per version. PINGdBm.ps1 would do it itself after PowerShell has started;
  // doing it here at the same time saves that waiting. File name and check sum are the same as in PINGdBm.ps1 (Import-CSharp),
  // a flag file tells PINGdBm.ps1 to wait for it. If anything goes wrong, PINGdBm.ps1 simply compiles it itself as before.
  static void PrecompileUi(string dir) {
    try {
      string src = Path.Combine(dir, "GlutUI.cs"); if (!File.Exists(src)) return;
      string text = File.ReadAllText(src, Encoding.UTF8), hash;
      using (var sha = System.Security.Cryptography.SHA256.Create()) {
        byte[] b = sha.ComputeHash(Encoding.UTF8.GetBytes(text + "|" + Environment.Version.ToString()));
        var hs = new StringBuilder(); for (int i = 0; i < 6; i++) hs.Append(b[i].ToString("x2")); hash = hs.ToString();
      }
      string cache = Path.Combine(dir, "cache"); Directory.CreateDirectory(cache);
      string dll = Path.Combine(cache, "glutui-" + hash + ".dll"); if (File.Exists(dll)) return;
      string flag = Path.Combine(cache, "glutui.compiling"); File.WriteAllText(flag, DateTime.Now.ToString("s"));
      var th = new System.Threading.Thread(delegate() {
        try {
          foreach (var old in Directory.GetFiles(cache, "glutui-*.dll")) { try { File.Delete(old); } catch { } }
          string tmp = Path.Combine(cache, "glutui-" + hash + ".tmp");
          var cp = new System.CodeDom.Compiler.CompilerParameters(new[] { "System.dll", "System.Drawing.dll", "System.Windows.Forms.dll", "Accessibility.dll" });
          cp.GenerateInMemory = false; cp.GenerateExecutable = false; cp.OutputAssembly = tmp; cp.CompilerOptions = "/optimize+";
          using (var prov = new Microsoft.CSharp.CSharpCodeProvider()) {
            var r = prov.CompileAssemblyFromSource(cp, text);
            if (!r.Errors.HasErrors && File.Exists(tmp)) File.Move(tmp, dll); else { try { File.Delete(tmp); } catch { } }
          }
        } catch { }
        finally { try { File.Delete(flag); } catch { } }
      });
      th.IsBackground = false; th.Start();
    } catch { }
  }

  // true when this version has not been unpacked yet
  static bool NeedsUnpack(string dir) {
    try {
      var asm = Assembly.GetExecutingAssembly();
      using (var res = asm.GetManifestResourceStream("payload.bin"))
      using (var gz = new GZipStream(res, CompressionMode.Decompress))
      using (var r = new BinaryReader(gz, Encoding.UTF8)) {
        r.ReadString(); r.ReadInt32(); string rel = r.ReadString(); long len = r.ReadInt64(); byte[] data = r.ReadBytes((int)len);
        string want = Encoding.UTF8.GetString(data).Trim(), verFile = Path.Combine(dir, "VERSION");
        return !(File.Exists(verFile) && File.ReadAllText(verFile).Trim() == want);
      }
    } catch { return true; }
  }

  // files that belong to the user and are never replaced
  static bool Keep(string rel) {
    rel = rel.Replace('/', '\\').ToLowerInvariant();
    return rel == "settings.ini" || rel.StartsWith("measurements\\") || rel.StartsWith("cache\\");
  }

  static void Unpack(string dir) {
    var asm = Assembly.GetExecutingAssembly();
    using (var res = asm.GetManifestResourceStream("payload.bin")) {
      if (res == null) throw new InvalidOperationException("payload.bin fehlt in der .exe");
      using (var gz = new GZipStream(res, CompressionMode.Decompress))
      using (var r = new BinaryReader(gz, Encoding.UTF8)) {
        if (r.ReadString() != "PDBM1") throw new InvalidDataException("unbekanntes Format");
        int count = r.ReadInt32();
        string verFile = Path.Combine(dir, "VERSION"), want = null;
        string root = Path.GetFullPath(dir + Path.DirectorySeparatorChar);
        for (int i = 0; i < count; i++) {
          string rel = r.ReadString(); long len = r.ReadInt64(); byte[] data = r.ReadBytes((int)len);
          if (rel == "VERSION") {
            want = Encoding.UTF8.GetString(data).Trim();
            // same version already unpacked: start right away
            if (File.Exists(verFile) && File.ReadAllText(verFile).Trim() == want && File.Exists(Path.Combine(dir, "PINGdBm.ps1"))) return;
            Directory.CreateDirectory(dir);
            continue;
          }
          string target = Path.GetFullPath(Path.Combine(dir, rel.Replace('\\', Path.DirectorySeparatorChar).Replace('/', Path.DirectorySeparatorChar)));
          if (!target.StartsWith(root, StringComparison.OrdinalIgnoreCase)) continue;   // never outside the folder
          if (Keep(rel) && File.Exists(target)) continue;
          Directory.CreateDirectory(Path.GetDirectoryName(target));
          File.WriteAllBytes(target, data);
        }
        if (want != null) File.WriteAllText(verFile, want);   // only now: an interrupted unpack is repeated next time
      }
    }
  }
}
