# Window that shows what the test monitor sees, and sends your picture to the card.
# Started by start.ps1. To change the picture: click the screen and choose a
# file, or drag a file onto the window.
# -Seconds closes the window by itself, -Shot saves it as a PNG.
param([Parameter(Mandatory = $true)][string]$Picture, [int]$Port = 5051, [int]$Seconds = 0, [string]$Shot = '',
      [string]$Csv = "$PSScriptRoot\signal.csv")
$viewer = @'
public struct Stat { public double When; public uint LineLen, HsWidth, Lines, VsWidth, Errors, Frame; }

public class Viewer : Form {
    const int Strips = 24, Dots = 12800;
    readonly object gate = new object(); TcpListener server; Bitmap shown; string state = "WAITING FOR BOARD", name = "", problem = "";
    volatile bool stop; volatile Stopwatch run; readonly List<Stat> all = new List<Stat>();
    readonly Queue<string> sending = new Queue<string>(); int[] want; int[] seen = new int[307200]; int right, fresh, parts;
    public int Bad, Loaded; public string CsvPath, ShotPath, Summary = "no picture received";

    public Viewer(int port, int seconds, string csv, string shot, string picture) {
        CsvPath = csv; ShotPath = shot; Text = "Tiny Video Card - Cora Z7";
        ClientSize = new Size(1260, 720); DoubleBuffered = true; BackColor = Color.FromArgb(18, 20, 24);
        FormBorderStyle = FormBorderStyle.FixedSingle; MaximizeBox = false; AllowDrop = true;
        for (int i = 0; i < seen.Length; i++) seen[i] = -1;
        Choose(picture);
        server = new TcpListener(IPAddress.Loopback, port); server.Start();
        Thread t = new Thread(Receive); t.IsBackground = true; t.Start();
        System.Windows.Forms.Timer r = new System.Windows.Forms.Timer(); r.Interval = 100;
        r.Tick += delegate { Invalidate(); if (seconds > 0 && run != null && run.Elapsed.TotalSeconds > seconds) Close(); };
        r.Start();
    }

    // ---------------- choosing a picture ----------------
    void Choose(string path) {
        try {
            CardPicture p = CardPicture.FromFile(path); int[] e = p.Expected(); List<string> t = p.Transfers();
            lock (gate) {
                want = e; name = Path.GetFileName(path); problem = ""; sending.Clear(); foreach (string s in t) sending.Enqueue(s);
                parts = t.Count; fresh = 0; right = Count();
            }
        } catch (Exception) { lock (gate) problem = "Cannot open " + Path.GetFileName(path) + ". Use a JPG or PNG."; }
        Invalidate();
    }
    protected override void OnDragEnter(DragEventArgs e) { if (e.Data.GetDataPresent(DataFormats.FileDrop)) e.Effect = DragDropEffects.Copy; }
    protected override void OnDragDrop(DragEventArgs e) { Choose(((string[])e.Data.GetData(DataFormats.FileDrop))[0]); }
    protected override void OnMouseClick(MouseEventArgs e) {
        if (e.Button != MouseButtons.Left) return;
        using (OpenFileDialog d = new OpenFileDialog()) {
            d.Title = "Choose a picture for the video card"; d.Filter = "Pictures|*.jpg;*.jpeg;*.png;*.bmp;*.gif";
            if (d.ShowDialog(this) == DialogResult.OK) Choose(d.FileName);
        }
    }
    int Count() { int n = 0; for (int i = 0; i < seen.Length; i++) if (seen[i] == want[i]) n++; return n; }

    // ---------------- the USB side ----------------
    static uint Word(byte[] b, int s) { uint w = 0; for (int i = 0; i < 32; i++) w |= (uint)b[s + i] << i; return w; }
    bool Add(string hex, double when) {
        hex = hex.Trim(); int n = hex.Length * 4; byte[] b = new byte[n];
        for (int i = 0; i < hex.Length; i++) {           // the last hex digit holds the first bits that were sent
            int v = Convert.ToInt32(hex[hex.Length - 1 - i].ToString(), 16);
            for (int k = 0; k < 4; k++) b[4 * i + k] = (byte)((v >> k) & 1);
        }
        for (int s = 0; s < 128 && s + 192 + 12 * Dots <= n; s++) {
            if (Word(b, s) != 0x56494432) continue;
            uint w = Word(b, s + 32); int strip = (int)(w >> 1) & 31; if ((w & 1) == 0 || strip >= Strips) return false;
            Stat t = new Stat(); t.When = when; uint a = Word(b, s + 64), c = Word(b, s + 96);
            t.LineLen = a & 0xFFFF; t.HsWidth = a >> 16; t.Lines = c & 0xFFFF; t.VsWidth = c >> 16;
            t.Errors = Word(b, s + 128); t.Frame = Word(b, s + 160);
            lock (gate) {
                for (int i = 0; i < Dots; i++) { int p = 0; for (int k = 11; k >= 0; k--) p = p << 1 | b[s + 192 + 12 * i + k]; seen[strip * Dots + i] = p; }
                all.Add(t); right = Count(); if (sending.Count == 0) fresh++;
                Bitmap m = CardPicture.ToBitmap(Array.ConvertAll(seen, delegate(int q) { return q < 0 ? 0 : q; }));
                if (shown != null) shown.Dispose(); shown = m;
            }
            return true;
        }
        return false;
    }
    void Receive() {
        try {
            using (TcpClient c = server.AcceptTcpClient()) using (NetworkStream net = c.GetStream()) using (StreamReader rd = new StreamReader(net)) {
                c.NoDelay = true; Stopwatch w = Stopwatch.StartNew(); run = w; string line;
                lock (gate) state = "LIVE FROM CORA Z7";
                while (!stop && (line = rd.ReadLine()) != null) {
                    double when = w.Elapsed.TotalSeconds; string next = "";
                    lock (gate) if (sending.Count > 0) { next = sending.Dequeue(); if (sending.Count == 0) Loaded++; }
                    byte[] answer = Encoding.ASCII.GetBytes(next + "\n"); net.Write(answer, 0, answer.Length);
                    bool ok = false; try { ok = Add(line, when); } catch (FormatException) { }
                    if (!ok) lock (gate) Bad++;
                }
            }
        } catch (Exception) { }
        if (!stop) lock (gate) state = "BOARD DISCONNECTED";
    }

    // ---------------- drawing ----------------
    static readonly Color Green = Color.FromArgb(80, 220, 120), Orange = Color.FromArgb(255, 165, 60), Dim = Color.FromArgb(140, 148, 160);
    static void Put(Graphics g, string s, float size, bool bold, Color c, float x, float y) {
        using (Font f = new Font("Segoe UI", size, bold ? FontStyle.Bold : FontStyle.Regular))
        using (Brush b = new SolidBrush(c)) g.DrawString(s, f, b, new RectangleF(x, y, 1256 - x, 60));
    }
    static void Row(Graphics g, string name, string value, float y) { Put(g, name, 10, false, Dim, 976, y); Put(g, value, 10, true, Color.White, 1100, y); }
    static void Check(Graphics g, string name, uint value, uint need, string unit, float y) {
        bool ok = value == need; Put(g, name, 10, false, Dim, 976, y);
        Put(g, value + " " + unit + (ok ? "  OK" : "  WRONG, needs " + need), 10, true, ok ? Green : Orange, 1100, y);
    }
    void Render(Graphics g) {
        g.Clear(BackColor); g.InterpolationMode = InterpolationMode.HighQualityBilinear; g.PixelOffsetMode = PixelOffsetMode.Half;
        if (shown != null) g.DrawImage(shown, new Rectangle(0, 0, 960, 720));
        else using (Brush b = new SolidBrush(Color.Black)) g.FillRectangle(b, 0, 0, 960, 720);
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        Put(g, "VIDEO SIGNAL", 14, true, Color.White, 974, 10); Put(g, state, 9, true, state.StartsWith("LIVE") ? Green : Orange, 976, 38);
        if (all.Count > 0) {
            Stat s = all[all.Count - 1], a = all[Math.Max(0, all.Count - 60)]; double dt = s.When - a.When;
            Put(g, dt > 0 ? ((s.Frame - (double)a.Frame) / dt).ToString("0.0") : "-", 34, true, Green, 970, 56);
            Put(g, "pictures per second", 10, false, Dim, 1090, 88);
            Put(g, "Measured by the test monitor", 10, true, Color.White, 976, 136);
            Check(g, "One line", s.LineLen, 800, "clocks", 164); Check(g, "HSYNC pulse", s.HsWidth, 96, "clocks", 188);
            Check(g, "One picture", s.Lines, 525, "lines", 212); Check(g, "VSYNC pulse", s.VsWidth, 2, "lines", 236);
            Check(g, "Signal errors", s.Errors, 0, "", 260);
            Row(g, "Picture size", "640 x 480", 300); Row(g, "Pixel clock", "25 MHz", 324); Row(g, "Picture number", s.Frame.ToString("N0"), 348);
            Row(g, "Damaged parts", Bad.ToString(), 372);
        }
        Put(g, "Your picture", 12, true, Color.White, 976, 420); Put(g, name, 10, false, Dim, 976, 446);
        if (all.Count > 0) {
            string how; Color c = Orange;
            if (sending.Count > 0) how = "sending to the card, part " + (parts - sending.Count) + " of " + parts;
            else if (fresh <= Strips) how = "reading it back from the video signal...";
            else if (right == want.Length) { how = "all 307,200 dots correct"; c = Green; }
            else how = (want.Length - right).ToString("N0") + " dots are wrong";
            Put(g, how, 10, true, c, 976, 470);
        }
        Put(g, "Click the screen to choose another picture,", 10, false, Dim, 976, 530); Put(g, "or drag a file here.", 10, false, Dim, 976, 552);
        if (problem != "") Put(g, problem, 10, true, Orange, 976, 590);
    }
    protected override void OnPaint(PaintEventArgs e) { lock (gate) Render(e.Graphics); }

    protected override void OnFormClosing(FormClosingEventArgs e) {
        stop = true; server.Stop();
        lock (gate) {
            if (ShotPath != "") using (Bitmap m = new Bitmap(1260, 720)) {
                using (Graphics g = Graphics.FromImage(m)) Render(g); m.Save(ShotPath, ImageFormat.Png);
                if (shown != null) shown.Save(Path.ChangeExtension(ShotPath, null) + "_screen.png", ImageFormat.Png);
            }
            if (all.Count > 1) {
                using (StreamWriter o = new StreamWriter(CsvPath)) {
                    o.WriteLine("seconds,picture,line_clocks,hsync_clocks,lines,vsync_lines,signal_errors");
                    foreach (Stat s in all) o.WriteLine("{0:0.000},{1},{2},{3},{4},{5},{6}", s.When, s.Frame, s.LineLen, s.HsWidth, s.Lines, s.VsWidth, s.Errors);
                }
                Stat z = all[all.Count - 1], f = all[0]; double dt = z.When - f.When;
                Summary = string.Format("{0}: {1} of 307200 dots correct. {2} pictures loaded, {3} parts read, {4} damaged. Signal: line {5}, hsync {6}, lines {7}, vsync {8}, errors {9}, {10:0.00} pictures/s. Whole picture read every {11:0.0} s.",
                    name, right, Loaded, all.Count, Bad, z.LineLen, z.HsWidth, z.Lines, z.VsWidth, z.Errors, (z.Frame - (double)f.Frame) / dt, Strips * dt / (all.Count - 1));
            } else if (Bad > 0) Summary = Bad + " damaged parts, none good";
        }
        base.OnFormClosing(e);
    }
}
'@
$head = "using System.Diagnostics; using System.Net; using System.Net.Sockets; using System.Threading; using System.Windows.Forms;`n"
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition ($head + [IO.File]::ReadAllText("$PSScriptRoot\picture.cs") + $viewer)
$v = New-Object Viewer $Port, $Seconds, $Csv, $Shot, (Resolve-Path $Picture).Path
[Windows.Forms.Application]::Run($v)
$v.Summary
