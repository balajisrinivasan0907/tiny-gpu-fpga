# Game window with live GPU performance.
#   Real board: started by start.ps1, receives pictures from live.tcl and
#               saves the numbers in performance.csv
#   No board:   viewer.ps1 -Demo racer     (replays the simulation)
# -Seconds closes the window by itself. -Shot saves the window as a PNG.
param([string]$Demo = '', [int]$Port = 5050, [int]$Seconds = 0, [string]$Shot = '',
      [string]$Csv = "$PSScriptRoot\performance.csv", [string]$Game = $Demo)
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System; using System.Collections.Generic; using System.Diagnostics; using System.Drawing;
using System.Drawing.Drawing2D; using System.Drawing.Imaging; using System.IO; using System.Net;
using System.Net.Sockets; using System.Threading; using System.Windows.Forms;

public class Picture {
    public uint Frame, Draw, Pixels, Instrs, Clear; public int[] Rgb = new int[76800];
    // The last hex digit holds the first bits that were sent
    public static Picture Decode(string hex) {
        hex = hex.Trim();
        int n = hex.Length * 4; byte[] b = new byte[n];
        for (int i = 0; i < hex.Length; i++) {
            int v = Convert.ToInt32(hex[hex.Length - 1 - i].ToString(), 16);
            for (int k = 0; k < 4; k++) b[4 * i + k] = (byte)((v >> k) & 1);
        }
        for (int s = 0; s < 128 && s + 192 + 230400 <= n; s++) {
            if (Word(b, s) != 0x47505531) continue;
            Picture p = new Picture();
            p.Frame = Word(b, s + 32); p.Draw = Word(b, s + 64); p.Pixels = Word(b, s + 96);
            p.Instrs = Word(b, s + 128); p.Clear = Word(b, s + 160);
            for (int i = 0; i < 76800; i++) {
                int q = s + 192 + 3 * i;
                p.Rgb[i] = Colour(b[q + 2] * 4 + b[q + 1] * 2 + b[q]);
            }
            return p;
        }
        return null;
    }
    static int Colour(int c) {
        return unchecked((int)0xFF000000) | ((c >> 2) & 1) * 0xFF0000 | ((c >> 1) & 1) * 0xFF00 | (c & 1) * 0xFF;
    }
    static uint Word(byte[] b, int s) { uint w = 0; for (int i = 0; i < 32; i++) w |= (uint)b[s + i] << i; return w; }

    // Simulation recording: name.html has the pixels, name.html.csv the counters
    public static List<Picture> Load(string html) {
        string t = File.ReadAllText(html); int a = t.IndexOf("[[") + 2;
        string[] frames = t.Substring(a, t.IndexOf("]]") - a).Split(new string[] { "],[" }, StringSplitOptions.None);
        string[] stats = File.ReadAllLines(html + ".csv");
        List<Picture> list = new List<Picture>();
        for (int f = 0; f < frames.Length; f++) {
            Picture p = new Picture(); string[] c = stats[f + 1].Split(',');
            p.Draw = uint.Parse(c[0]); p.Pixels = uint.Parse(c[1]); p.Instrs = uint.Parse(c[2]); p.Clear = 76801;
            for (int i = 0; i < 76800; i++) p.Rgb[i] = Colour(0);
            string[] v = frames[f].Trim(',').Split(',');
            for (int i = 0; i + 2 < v.Length; i += 3) p.Rgb[int.Parse(v[i + 1]) * 320 + int.Parse(v[i])] = Colour(int.Parse(v[i + 2]));
            list.Add(p);
        }
        return list;
    }
    public Bitmap ToBitmap() {
        Bitmap m = new Bitmap(320, 240, PixelFormat.Format32bppArgb);
        BitmapData d = m.LockBits(new Rectangle(0, 0, 320, 240), ImageLockMode.WriteOnly, m.PixelFormat);
        System.Runtime.InteropServices.Marshal.Copy(Rgb, 0, d.Scan0, 76800); m.UnlockBits(d); return m;
    }
}

public struct Stat { public double When; public uint Frame, Draw, Pixels, Instrs, Clear; }

public class Viewer : Form {
    const double Clock = 50e6, Budget = 50e6 / 60;       // clocks per second, clocks per frame at 60 fps
    readonly object gate = new object(); Bitmap shown; string state; volatile bool stop; volatile Stopwatch run;
    readonly List<Stat> all = new List<Stat>(); readonly bool demo; TcpListener server; List<Picture> recording;
    public int Good, Bad; public bool CountCubes; public string CsvPath, ShotPath, Summary = "no pictures received";

    public Viewer(int port, int seconds, string csv, string shot, string html) {
        demo = html != ""; CsvPath = csv; ShotPath = shot;
        Text = demo ? "Tiny GPU - simulation demo" : "Tiny GPU - Cora Z7";
        state = demo ? "SIMULATION DEMO" : "WAITING FOR BOARD";
        ClientSize = new Size(1260, 720); DoubleBuffered = true; BackColor = Color.FromArgb(18, 20, 24);
        FormBorderStyle = FormBorderStyle.FixedSingle; MaximizeBox = false;
        if (demo) recording = Picture.Load(html);
        else { server = new TcpListener(IPAddress.Loopback, port); server.Start(); }
        Thread t = new Thread(demo ? (ThreadStart)Replay : Receive); t.IsBackground = true; t.Start();
        System.Windows.Forms.Timer r = new System.Windows.Forms.Timer(); r.Interval = 15;
        if (demo) run = Stopwatch.StartNew();
        r.Tick += delegate { Invalidate(); if (seconds > 0 && run != null && run.Elapsed.TotalSeconds > seconds) Close(); };
        r.Start();
    }
    void Add(Picture p, double when) {
        Bitmap m = p.ToBitmap(); Stat s = new Stat();
        s.When = when; s.Frame = p.Frame; s.Draw = p.Draw; s.Pixels = p.Pixels; s.Instrs = p.Instrs; s.Clear = p.Clear;
        lock (gate) { Good++; all.Add(s); if (shown != null) shown.Dispose(); shown = m; }
    }
    void Replay() {
        Stopwatch w = Stopwatch.StartNew();
        for (uint n = 0; !stop; n++) {
            Picture p = recording[(int)(n % (uint)recording.Count)]; p.Frame = n + 1;
            Add(p, w.Elapsed.TotalSeconds);
            double wait = (n + 1) / 60.0 - w.Elapsed.TotalSeconds; if (wait > 0) Thread.Sleep((int)(wait * 1000));
        }
    }
    void Receive() {
        try {
            using (TcpClient c = server.AcceptTcpClient())
            using (StreamReader rd = new StreamReader(c.GetStream())) {
                Stopwatch w = Stopwatch.StartNew(); run = w; string line;
                lock (gate) state = "LIVE FROM CORA Z7";
                while (!stop && (line = rd.ReadLine()) != null) {
                    Picture p = null; try { p = Picture.Decode(line); } catch (FormatException) { }
                    if (p == null) { lock (gate) Bad++; continue; }
                    Add(p, w.Elapsed.TotalSeconds);
                }
            }
            lock (gate) state = "BOARD DISCONNECTED";
        } catch (Exception) { if (!stop) lock (gate) state = "BOARD DISCONNECTED"; }
    }

    // ---------------- drawing ----------------
    static readonly Color Green = Color.FromArgb(80, 220, 120), Orange = Color.FromArgb(255, 165, 60),
        Blue = Color.FromArgb(90, 170, 255), Dim = Color.FromArgb(140, 148, 160), Track = Color.FromArgb(48, 52, 60);
    static void Put(Graphics g, string s, float size, bool bold, Color c, float x, float y) {
        using (Font f = new Font("Segoe UI", size, bold ? FontStyle.Bold : FontStyle.Regular))
        using (Brush b = new SolidBrush(c)) g.DrawString(s, f, b, x, y);
    }
    static void Box(Graphics g, Color c, double x, double y, double w, double h) {
        using (Brush b = new SolidBrush(c)) g.FillRectangle(b, (float)x, (float)y, (float)w, (float)h);
    }
    static void Meter(Graphics g, string name, string note, double part, Color c, float y) {
        part = Math.Max(0, Math.Min(1, part));
        Put(g, name, 10, false, Dim, 976, y); Put(g, (part * 100).ToString("0.0") + "%", 12, true, c, 1186, y - 2);
        Box(g, Track, 980, y + 24, 260, 10); Box(g, c, 980, y + 24, 260 * part, 10);
        Put(g, note, 8, false, Dim, 976, y + 37);
    }
    static void Row(Graphics g, string name, string value, float y) {
        Put(g, name, 10, false, Dim, 976, y); Put(g, value, 10, true, Color.White, 1120, y);
    }
    void Render(Graphics g) {
        g.Clear(BackColor);
        g.InterpolationMode = InterpolationMode.NearestNeighbor; g.PixelOffsetMode = PixelOffsetMode.Half;
        if (shown != null) g.DrawImage(shown, new Rectangle(0, 0, 960, 720));
        else Box(g, Color.Black, 0, 0, 960, 720);
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        Put(g, "GPU PERFORMANCE", 14, true, Color.White, 974, 10);
        Put(g, state, 9, true, state.StartsWith("LIVE") ? Green : Orange, 976, 38);
        if (all.Count == 0) return;

        int z = all.Count - 1, a = Math.Max(0, z - 30); Stat s = all[z];
        double dt = all[z].When - all[a].When, work = (double)s.Draw + s.Clear;
        string fps = demo ? "60" : dt > 0 ? ((all[z].Frame - (double)all[a].Frame) / dt).ToString("0") : "-";
        Put(g, fps, 34, true, Green, 970, 56); Put(g, demo ? "fps (set speed)" : "fps", 11, false, Dim, 1050, 88);
        Put(g, (Clock / work).ToString("0"), 20, true, Color.White, 1160, 64); Put(g, "fps possible", 9, false, Dim, 1160, 98);

        Meter(g, "Drawing efficiency", "pixels drawn per clock, 100% = 1 every clock", s.Pixels / (double)s.Draw, Green, 130);
        Meter(g, "GPU busy", "share of each 1/60 second spent working", work / Budget, Blue, 192);

        Put(g, "Where the time goes", 10, false, Dim, 976, 254);
        double d = 260 * s.Draw / work; Box(g, Orange, 980, 278, 260, 14); Box(g, Green, 980, 278, d, 14);
        Put(g, string.Format("drawing {0:0.0}%", 100 * s.Draw / work), 9, true, Green, 976, 296);
        Put(g, string.Format("clearing screen {0:0.0}%", 100 * s.Clear / work), 9, true, Orange, 1096, 296);

        Row(g, "Draw time", string.Format("{0:0.0} us", s.Draw / Clock * 1e6), 328);
        Row(g, "Pixels per frame", s.Pixels.ToString("N0"), 350);
        Row(g, "Instructions", s.Instrs.ToString("N0") + " per frame", 372);
        Row(g, "Pixel rate", string.Format("{0:0.0} million/s", s.Pixels / (s.Draw / Clock) / 1e6), 394);
        Row(g, "GPU clock", "50 MHz", 416);
        Row(g, "Frame", s.Frame.ToString("N0"), 438);
        if (!demo) Row(g, "USB", string.Format("{0:0.0} pictures/s, {1} bad", dt > 0 ? (z - a) / dt : 0, Bad), 460);

        // Cube Storm runs 83 instructions per cube and about 12 more per frame
        if (CountCubes) Row(g, "3D cubes", ((s.Instrs - 11) / 83).ToString("N0"), 482);

        int from = Math.Max(0, all.Count - 260); double top = 1;
        for (int i = from; i < all.Count; i++) top = Math.Max(top, all[i].Draw / Clock * 1e6);
        Put(g, string.Format("Draw time, last {0} pictures (top = {1:0} us)", all.Count - from, top), 9, false, Dim, 976, 500);
        Box(g, Color.FromArgb(28, 31, 37), 980, 524, 260, 170);
        for (int i = from; i < all.Count; i++) {
            double h = 165 * (all[i].Draw / Clock * 1e6) / top; Box(g, Green, 980 + i - from, 694 - h, 1, h);
        }
    }
    protected override void OnPaint(PaintEventArgs e) { lock (gate) Render(e.Graphics); }

    protected override void OnFormClosing(FormClosingEventArgs e) {
        stop = true; if (server != null) server.Stop();
        lock (gate) {
            if (ShotPath != "") using (Bitmap m = new Bitmap(1260, 720)) {
                using (Graphics g = Graphics.FromImage(m)) Render(g); m.Save(ShotPath, ImageFormat.Png);
            }
            if (all.Count > 0) {
                if (!demo) using (StreamWriter o = new StreamWriter(CsvPath)) {
                    o.WriteLine("seconds,frame,draw_clocks,pixels,instructions,clear_clocks");
                    foreach (Stat s in all) o.WriteLine("{0:0.000},{1},{2},{3},{4},{5}", s.When, s.Frame, s.Draw, s.Pixels, s.Instrs, s.Clear);
                }
                double draw = 0, px = 0, ins = 0, worst = 0, n = all.Count;
                foreach (Stat s in all) { draw += s.Draw; px += s.Pixels; ins += s.Instrs; worst = Math.Max(worst, (double)s.Draw + s.Clear); }
                double dt = all[all.Count - 1].When - all[0].When;
                Summary = string.Format("{0}{1} pictures, {2} damaged. Average per frame: draw {3:0.0} us, {4:0} pixels, {5:0} instructions, drawing efficiency {6:0.0}%. Slowest frame {7:0.0} us = {8:0} fps possible.{9}",
                    demo ? "SIMULATION: " : "", Good, Bad, draw / n / Clock * 1e6, px / n, ins / n, 100 * px / draw, worst / Clock * 1e6, Clock / worst,
                    !demo && dt > 0 ? string.Format(" Measured: game {0:0.0} fps, USB {1:0.0} pictures/s.", (all[all.Count - 1].Frame - (double)all[0].Frame) / dt, (n - 1) / dt) : "");
            } else if (Bad > 0) Summary = Bad + " damaged pictures, none good";
        }
        base.OnFormClosing(e);
    }
}
'@
$html = ''
if ($Demo) {
    $html = Join-Path (Split-Path $PSScriptRoot -Parent) "$Demo.html"
    if (-not (Test-Path "$html.csv")) { "No recording of '$Demo'. Run test.ps1 first."; exit 1 }
}
$v = New-Object Viewer $Port, $Seconds, $Csv, $Shot, $html
$v.CountCubes = $Game -eq 'storm'
[Windows.Forms.Application]::Run($v)
$v.Summary
