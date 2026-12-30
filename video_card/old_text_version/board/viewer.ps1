# Window that shows what the test monitor sees, and sends your typing to the card.
#   Real board: started by start.ps1
#   No board:   viewer.ps1 -Demo      (shows the pictures from the board simulation)
# Type normally. F1 clear, F2 sprites, F3 colour bars, F4 text colour.
# -Seconds closes the window by itself, -Shot saves it as a PNG, -Type types a text.
param([switch]$Demo, [int]$Port = 5051, [int]$Seconds = 0, [string]$Shot = '', [string]$Type = '',
      [string]$Csv = "$PSScriptRoot\signal.csv")
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System; using System.Collections.Generic; using System.Diagnostics; using System.Drawing;
using System.Drawing.Drawing2D; using System.Drawing.Imaging; using System.IO; using System.Net;
using System.Net.Sockets; using System.Text; using System.Threading; using System.Windows.Forms;

// A quarter of a picture: 120 lines
public class Part {
    public bool Full; public int Number; public uint[] Info = new uint[4]; public int[] Rgb = new int[76800];
    // The last hex digit holds the first bits that were sent
    public static Part Decode(string hex) {
        hex = hex.Trim(); int n = hex.Length * 4; byte[] b = new byte[n];
        for (int i = 0; i < hex.Length; i++) {
            int v = Convert.ToInt32(hex[hex.Length - 1 - i].ToString(), 16);
            for (int k = 0; k < 4; k++) b[4 * i + k] = (byte)((v >> k) & 1);
        }
        for (int s = 0; s < 128 && s + 192 + 230400 <= n; s++) {
            if (Word(b, s) != 0x56494431) continue;
            Part p = new Part(); uint w = Word(b, s + 32);
            p.Full = (w & 1) == 1; p.Number = (int)(w >> 1) & 3;
            for (int i = 0; i < 4; i++) p.Info[i] = Word(b, s + 64 + 32 * i);
            for (int i = 0; i < 76800; i++) {
                int q = s + 192 + 3 * i;
                p.Rgb[i] = unchecked((int)0xFF000000) | b[q + 2] * 0xFF0000 | b[q + 1] * 0xFF00 | b[q] * 0xFF;
            }
            return p;
        }
        return null;
    }
    static uint Word(byte[] b, int s) { uint w = 0; for (int i = 0; i < 32; i++) w |= (uint)b[s + i] << i; return w; }
}
public struct Stat { public double When; public uint LineLen, HsWidth, Lines, VsWidth, Errors, Frame; }

public class Viewer : Form {
    readonly object gate = new object(); readonly bool demo; TcpListener server; Bitmap shown; string state;
    volatile bool stop; volatile Stopwatch run; readonly List<Stat> all = new List<Stat>();
    readonly Queue<byte> typed = new Queue<byte>(); int ink = 7;
    int[] pixels = new int[307200]; int next;            // the picture being put together
    public int Bad, Sent; public string CsvPath, ShotPath, Summary = "no pictures received";

    public Viewer(int port, int seconds, string csv, string shot, string type, string demoFile) {
        demo = demoFile != ""; CsvPath = csv; ShotPath = shot;
        Text = demo ? "Tiny Video Card - simulation demo" : "Tiny Video Card - Cora Z7";
        state = demo ? "SIMULATION DEMO" : "WAITING FOR BOARD";
        ClientSize = new Size(1260, 720); DoubleBuffered = true; BackColor = Color.FromArgb(18, 20, 24);
        FormBorderStyle = FormBorderStyle.FixedSingle; MaximizeBox = false;
        foreach (char c in type) Press(c == '\n' ? 10 : (int)c);
        Thread t;
        if (demo) t = new Thread(delegate() { Replay(File.ReadAllLines(demoFile)); });
        else { server = new TcpListener(IPAddress.Loopback, port); server.Start(); t = new Thread(Receive); }
        t.IsBackground = true; t.Start();
        System.Windows.Forms.Timer r = new System.Windows.Forms.Timer(); r.Interval = 30;
        r.Tick += delegate { Invalidate(); if (seconds > 0 && run != null && run.Elapsed.TotalSeconds > seconds) Close(); };
        r.Start();
    }

    // ---------------- keyboard ----------------
    void Press(int code) { if (code > 0 && code < 127) lock (gate) typed.Enqueue((byte)code); }
    protected override void OnKeyPress(KeyPressEventArgs e) {
        int c = e.KeyChar;
        if (c == 13) Press(10); else if (c == 8 || (c >= 32 && c < 127)) Press(c);
        e.Handled = true;
    }
    protected override void OnKeyDown(KeyEventArgs e) {
        if (!e.Alt) {
            if (e.KeyCode == Keys.F1) Press(12);
            if (e.KeyCode == Keys.F2) Press(14);
            if (e.KeyCode == Keys.F3) Press(15);
            if (e.KeyCode == Keys.F4) { ink = ink == 7 ? 1 : ink + 1; Press(16 + ink); }
        }
        base.OnKeyDown(e);
    }
    // Up to 32 keys as 64 hex digits, first key at the end
    string TakeKeys() {
        lock (gate) {
            if (typed.Count == 0) return "";
            string s = "";
            for (int i = 0; i < 32; i++) {
                byte k = 0; if (typed.Count > 0) { k = typed.Dequeue(); Sent++; }
                s = k.ToString("X2") + s;
            }
            return s;
        }
    }

    // ---------------- pictures ----------------
    void Add(Part p, double when) {
        if (p == null || !p.Full || p.Number != next) { lock (gate) Bad++; next = 0; if (p == null || !p.Full || p.Number != 0) return; }
        Array.Copy(p.Rgb, 0, pixels, p.Number * 76800, 76800);
        next = (p.Number + 1) % 4;
        if (p.Number != 3) return;
        Bitmap m = new Bitmap(640, 480, PixelFormat.Format32bppArgb);
        BitmapData d = m.LockBits(new Rectangle(0, 0, 640, 480), ImageLockMode.WriteOnly, m.PixelFormat);
        System.Runtime.InteropServices.Marshal.Copy(pixels, 0, d.Scan0, 307200); m.UnlockBits(d);
        Stat s = new Stat(); s.When = when;
        s.LineLen = p.Info[0] & 0xFFFF; s.HsWidth = p.Info[0] >> 16; s.Lines = p.Info[1] & 0xFFFF; s.VsWidth = p.Info[1] >> 16;
        s.Errors = p.Info[2]; s.Frame = p.Info[3];
        lock (gate) { all.Add(s); if (shown != null) shown.Dispose(); shown = m; }
    }
    void Replay(string[] lines) {
        Stopwatch w = Stopwatch.StartNew(); run = w;
        for (int i = 0; !stop; i++) { Add(Part.Decode(lines[i % lines.Length]), w.Elapsed.TotalSeconds); Thread.Sleep(100); }
    }
    void Receive() {
        try {
            using (TcpClient c = server.AcceptTcpClient())
            using (NetworkStream net = c.GetStream())
            using (StreamReader rd = new StreamReader(net)) {
                c.NoDelay = true; Stopwatch w = Stopwatch.StartNew(); run = w; string line;
                lock (gate) state = "LIVE FROM CORA Z7";
                while (!stop && (line = rd.ReadLine()) != null) {
                    double when = w.Elapsed.TotalSeconds;
                    byte[] answer = Encoding.ASCII.GetBytes(TakeKeys() + "\n"); net.Write(answer, 0, answer.Length);
                    Part p = null; try { p = Part.Decode(line); } catch (FormatException) { }
                    Add(p, when);
                }
            }
        } catch (Exception) { }
        if (!stop) lock (gate) state = "BOARD DISCONNECTED";
    }

    // ---------------- drawing ----------------
    static readonly Color Green = Color.FromArgb(80, 220, 120), Orange = Color.FromArgb(255, 165, 60), Dim = Color.FromArgb(140, 148, 160);
    static void Put(Graphics g, string s, float size, bool bold, Color c, float x, float y) {
        using (Font f = new Font("Segoe UI", size, bold ? FontStyle.Bold : FontStyle.Regular))
        using (Brush b = new SolidBrush(c)) g.DrawString(s, f, b, x, y);
    }
    static void Row(Graphics g, string name, string value, float y) {
        Put(g, name, 10, false, Dim, 976, y); Put(g, value, 10, true, Color.White, 1120, y);
    }
    static void Check(Graphics g, string name, uint value, uint want, string unit, float y) {
        bool ok = value == want;
        Put(g, name, 10, false, Dim, 976, y);
        Put(g, value + " " + unit + (ok ? "  OK" : "  WRONG, needs " + want), 10, true, ok ? Green : Orange, 1100, y);
    }
    double Rate() {
        if (all.Count < 2) return 0;
        Stat a = all[Math.Max(0, all.Count - 30)], z = all[all.Count - 1];
        return z.When > a.When ? (z.Frame - (double)a.Frame) / (z.When - a.When) : 0;
    }
    void Render(Graphics g) {
        g.Clear(BackColor);
        g.InterpolationMode = InterpolationMode.HighQualityBilinear; g.PixelOffsetMode = PixelOffsetMode.Half;
        if (shown != null) g.DrawImage(shown, new Rectangle(0, 0, 960, 720));
        else using (Brush b = new SolidBrush(Color.Black)) g.FillRectangle(b, 0, 0, 960, 720);
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        Put(g, "VIDEO SIGNAL", 14, true, Color.White, 974, 10);
        Put(g, state, 9, true, state.StartsWith("LIVE") ? Green : Orange, 976, 38);
        if (all.Count > 0) {
            Stat s = all[all.Count - 1]; double hz = Rate();
            Put(g, demo || hz == 0 ? "-" : hz.ToString("0.0"), 34, true, Green, 970, 56);
            Put(g, "pictures per second", 10, false, Dim, 1090, 88);
            Put(g, "Measured by the test monitor", 10, true, Color.White, 976, 136);
            Check(g, "One line", s.LineLen, 800, "clocks", 164);
            Check(g, "HSYNC pulse", s.HsWidth, 96, "clocks", 188);
            Check(g, "One picture", s.Lines, 525, "lines", 212);
            Check(g, "VSYNC pulse", s.VsWidth, 2, "lines", 236);
            Check(g, "Signal errors", s.Errors, 0, "", 260);
            Row(g, "Picture size", "640 x 480", 300); Row(g, "Pixel clock", "25 MHz", 324);
            Row(g, "Picture number", s.Frame.ToString("N0"), 348);
            if (!demo) {
                Stat a = all[Math.Max(0, all.Count - 30)]; double dt = s.When - a.When;
                Row(g, "Shown here", dt > 0 ? (Math.Min(29, all.Count - 1) / dt).ToString("0.0") + " per second" : "-", 372);
                Row(g, "Damaged", Bad.ToString(), 396); Row(g, "Keys sent", Sent.ToString("N0"), 420);
            }
        }
        Put(g, "Just type!", 12, true, Color.White, 976, 480);
        string[] help = { "F1   clear the screen", "F2   sprites on or off", "F3   colour bars on or off", "F4   next text colour", "BTN0, BTN1 on the board   move the ship" };
        for (int i = 0; i < help.Length; i++) Put(g, help[i], 10, false, Dim, 976, 510 + 24 * i);
    }
    protected override void OnPaint(PaintEventArgs e) { lock (gate) Render(e.Graphics); }

    protected override void OnFormClosing(FormClosingEventArgs e) {
        stop = true; if (server != null) server.Stop();
        lock (gate) {
            if (ShotPath != "") using (Bitmap m = new Bitmap(1260, 720)) {
                using (Graphics g = Graphics.FromImage(m)) Render(g); m.Save(ShotPath, ImageFormat.Png);
                if (shown != null) shown.Save(Path.ChangeExtension(ShotPath, null) + "_screen.png", ImageFormat.Png);
            }
            if (all.Count > 1) {
                if (!demo) using (StreamWriter o = new StreamWriter(CsvPath)) {
                    o.WriteLine("seconds,picture,line_clocks,hsync_clocks,lines,vsync_lines,signal_errors");
                    foreach (Stat s in all) o.WriteLine("{0:0.000},{1},{2},{3},{4},{5},{6}", s.When, s.Frame, s.LineLen, s.HsWidth, s.Lines, s.VsWidth, s.Errors);
                }
                Stat z = all[all.Count - 1], f = all[0]; double dt = z.When - f.When;
                Summary = string.Format("{0}{1} pictures shown, {2} damaged, {3} keys sent. Signal: line {4}, hsync {5}, lines {6}, vsync {7}, errors {8}.{9}",
                    demo ? "SIMULATION: " : "", all.Count, Bad, Sent, z.LineLen, z.HsWidth, z.Lines, z.VsWidth, z.Errors,
                    demo ? "" : string.Format(" Measured: {0:0.00} pictures/s from the card, {1:0.0}/s shown.", (z.Frame - (double)f.Frame) / dt, (all.Count - 1) / dt));
            } else if (Bad > 0) Summary = Bad + " damaged parts, no whole picture";
        }
        base.OnFormClosing(e);
    }
}
'@
$file = ''
if ($Demo) {
    $file = Join-Path (Split-Path $PSScriptRoot -Parent) 'build\chunks.txt'
    if (-not (Test-Path $file)) { 'No simulation pictures yet. Run test.ps1 first.'; exit 1 }
}
$v = New-Object Viewer $Port, $Seconds, $Csv, $Shot, $Type, $file
[Windows.Forms.Application]::Run($v)
$v.Summary
