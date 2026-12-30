# Window that shows what the test monitor sees, and sends photos and videos to the card.
# Started by start.ps1. To change what is shown: click the screen and choose a
# file, or drag files onto the window. Space pauses a video.
# BTN0 on the board, or the right arrow key, shows the next file of the list.
# -Show takes one file, or several with | between them.
# -Seconds closes the window by itself, -Shot saves it as a PNG.
param([Parameter(Mandatory = $true)][string]$Show, [int]$Port = 5052, [int]$Seconds = 0, [string]$Shot = '',
      [string]$Csv = "$PSScriptRoot\signal.csv")
$viewer = @'
public struct Stat { public double When; public uint LineLen, HsWidth, Lines, VsWidth, Errors, Frame; public int Number, Presses; }

public class Viewer : Form {
    const int Dots = CardPicture.W * CardPicture.H;
    readonly object gate = new object(); TcpListener server; Bitmap shown; string state = "WAITING FOR BOARD", name = "", problem = "", folder;
    volatile bool stop; volatile Stopwatch run; readonly List<Stat> all = new List<Stat>();
    readonly List<string> list = new List<string>(); int at, lastPress = -1;
    byte[][] film; double rate; Stopwatch play = new Stopwatch(); int lastSent = -1, choice; volatile int converting = -1; Process converter;
    readonly byte[][] sent = new byte[65536][]; int number, lastBack = -1;
    readonly Queue<double> changes = new Queue<double>();
    public int Bad, Sent, Back, WrongPictures; public long WrongDots; public string CsvPath, ShotPath, Summary = "no picture received";

    public Viewer(int port, int seconds, string csv, string shot, string[] show, string cardFolder) {
        CsvPath = csv; ShotPath = shot; folder = cardFolder; Text = "Tiny Video Card - Video - Cora Z7";
        ClientSize = new Size(1260, 720); DoubleBuffered = true; BackColor = Color.FromArgb(18, 20, 24);
        FormBorderStyle = FormBorderStyle.FixedSingle; MaximizeBox = false; AllowDrop = true;
        server = new TcpListener(IPAddress.Loopback, port); server.Start();
        list.AddRange(show); Choose(list[0]);
        Thread t = new Thread(Receive); t.IsBackground = true; t.Start();
        System.Windows.Forms.Timer r = new System.Windows.Forms.Timer(); r.Interval = 15;
        r.Tick += delegate { Invalidate(); if (seconds > 0 && run != null && run.Elapsed.TotalSeconds > seconds) Close(); };
        r.Start();
    }

    // ---------------- choosing a photo or a video ----------------
    void Start(byte[][] pictures, double perSecond, string title) {
        lock (gate) { film = pictures; rate = perSecond; name = title; problem = ""; lastSent = -1; play = Stopwatch.StartNew(); }
    }
    void Step(int by) { at = ((at + by) % list.Count + list.Count) % list.Count; Choose(list[at]); }
    // Files chosen by hand join the list
    void AddFiles(string[] files) {
        int first = list.Count; foreach (string f in files) if (!list.Contains(f)) list.Add(f);
        at = first < list.Count ? first : list.IndexOf(files[0]); Choose(list[at]);
    }
    void Choose(string path) {
        int mine; lock (gate) { mine = ++choice; problem = ""; }
        StopConverter(); converting = -1;
        string end = Path.GetExtension(path).ToLower();
        if (Array.IndexOf(new string[] { ".jpg", ".jpeg", ".png", ".bmp", ".gif", ".webp" }, end) >= 0) {
            try { Start(new byte[][] { CardPicture.FromFile(path).Dots }, 0, Path.GetFileName(path)); }
            catch (Exception) { lock (gate) problem = "Cannot open " + Path.GetFileName(path); }
            return;
        }
        converting = 0; Thread t = new Thread(delegate() { LoadVideo(path, mine); }); t.IsBackground = true; t.Start();
    }
    void LoadVideo(string path, int mine) {
        try {
            string card = path;
            if (Path.GetExtension(path).ToLower() != ".card") {
                // The same video is converted only once
                FileInfo f = new FileInfo(path); string dir = Path.Combine(folder, "converted"); Directory.CreateDirectory(dir);
                card = Path.Combine(dir, Path.GetFileNameWithoutExtension(path) + "_" + f.Length + "_" + f.LastWriteTimeUtc.Ticks % 1000000007 + ".card");
                if (!File.Exists(card)) {
                    ProcessStartInfo i = new ProcessStartInfo("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -File \"" + Path.Combine(folder, "make_video.ps1") + "\" -Video \"" + path + "\" -Out \"" + card + "\"");
                    i.UseShellExecute = false; i.CreateNoWindow = true; i.RedirectStandardOutput = true;
                    using (Process p = Process.Start(i)) {
                        lock (gate) { if (mine == choice) converter = p; else p.Kill(); }
                        string line; while ((line = p.StandardOutput.ReadLine()) != null) if (line.StartsWith("PROGRESS ") && mine == choice) converting = int.Parse(line.Substring(9));
                        p.WaitForExit(); lock (gate) if (converter == p) converter = null;
                    }
                }
            }
            byte[][] pictures; int perSecond;
            using (BinaryReader r = new BinaryReader(File.OpenRead(card))) {
                if (Encoding.ASCII.GetString(r.ReadBytes(4)) != "CARD") throw new Exception();
                perSecond = r.ReadInt32(); pictures = new byte[r.ReadInt32()][];
                for (int k = 0; k < pictures.Length; k++) { pictures[k] = r.ReadBytes(Dots); if (pictures[k].Length != Dots) throw new Exception(); }
            }
            if (mine == choice) { Start(pictures, perSecond, Path.GetFileName(path)); converting = -1; }
        } catch (Exception) { if (mine == choice && !stop) { converting = -1; lock (gate) problem = "Cannot read " + Path.GetFileName(path) + ". Try an MP4 file."; } }
    }
    void StopConverter() { lock (gate) { if (converter != null) try { converter.Kill(); } catch (Exception) { } converter = null; } }
    protected override void OnDragEnter(DragEventArgs e) { if (e.Data.GetDataPresent(DataFormats.FileDrop)) e.Effect = DragDropEffects.Copy; }
    protected override void OnDragDrop(DragEventArgs e) { AddFiles((string[])e.Data.GetData(DataFormats.FileDrop)); }
    protected override void OnMouseClick(MouseEventArgs e) {
        if (e.Button != MouseButtons.Left) return;
        using (OpenFileDialog d = new OpenFileDialog()) {
            d.Title = "Choose photos or videos for the video card"; d.Multiselect = true;
            d.Filter = "Photos and videos|*.jpg;*.jpeg;*.png;*.bmp;*.gif;*.webp;*.mp4;*.mov;*.m4v;*.wmv;*.avi;*.mkv;*.card";
            if (d.ShowDialog(this) == DialogResult.OK) AddFiles(d.FileNames);
        }
    }
    protected override void OnKeyDown(KeyEventArgs e) {
        if (e.KeyCode == Keys.Space) lock (gate) { if (play.IsRunning) play.Stop(); else play.Start(); }
        if (e.KeyCode == Keys.Right) Step(1);
        if (e.KeyCode == Keys.Left) Step(-1);
        base.OnKeyDown(e);
    }

    // ---------------- the USB side ----------------
    // The picture that should be on the screen now. Late pictures are skipped, so the speed stays right
    string NextPicture() {
        lock (gate) {
            if (film == null) return "";
            int k = rate == 0 ? 0 : (int)(play.Elapsed.TotalSeconds * rate % film.Length);
            if (k == lastSent) return "";
            lastSent = k; number = number == 65535 ? 1 : number + 1; sent[number] = film[k]; Sent++;
            return CardPicture.Transfer(film[k], number);
        }
    }
    static uint Word(byte[] b, int s) { uint w = 0; for (int i = 0; i < 32; i++) w |= (uint)b[s + i] << i; return w; }
    bool Add(string hex, double when) {
        hex = hex.Trim(); int n = hex.Length * 4; byte[] b = new byte[n];
        for (int i = 0; i < hex.Length; i++) {           // the last hex digit holds the first bits that were sent
            char c = hex[hex.Length - 1 - i]; int v = c <= '9' ? c - '0' : (c | 32) - 'a' + 10; if (v < 0 || v > 15) return false;
            for (int k = 0; k < 4; k++) b[4 * i + k] = (byte)((v >> k) & 1);
        }
        for (int s = 0; s < 128 && s + 256 + 6 * Dots <= n; s++) {
            if (Word(b, s) != 0x56494434) continue;
            if ((Word(b, s + 32) & 1) == 0) return false;
            Stat t = new Stat(); t.When = when; uint a = Word(b, s + 64), l = Word(b, s + 96), m = Word(b, s + 192);
            t.LineLen = a & 0xFFFF; t.HsWidth = a >> 16; t.Lines = l & 0xFFFF; t.VsWidth = l >> 16;
            t.Errors = Word(b, s + 128) + (m >> 16); t.Frame = Word(b, s + 160); t.Number = (int)(m & 0xFFFF); t.Presses = (int)(Word(b, s + 32) >> 2 & 15);
            int moves = lastPress < 0 ? 0 : (t.Presses - lastPress) & 15; lastPress = t.Presses;
            if (moves > 0) BeginInvoke((MethodInvoker)delegate { Step(moves); });
            byte[] seen = new byte[Dots];
            for (int i = 0; i < Dots; i++) { int q = s + 256 + 6 * i; seen[i] = (byte)(b[q] | b[q + 1] << 1 | b[q + 2] << 2 | b[q + 3] << 3 | b[q + 4] << 4 | b[q + 5] << 5); }
            Bitmap picture = t.Number == lastBack ? null : CardPicture.DotsToBitmap(seen);
            lock (gate) {
                all.Add(t); byte[] want = sent[t.Number];
                if (want != null) {
                    int wrong = 0; for (int i = 0; i < Dots; i++) if (want[i] != seen[i]) wrong++;
                    WrongDots += wrong; if (wrong > 0) WrongPictures++;
                    if (t.Number != lastBack) { Back++; changes.Enqueue(when); }
                }
                while (changes.Count > 0 && changes.Peek() < when - 2) changes.Dequeue();
                if (picture != null) { if (shown != null) shown.Dispose(); shown = picture; }
                lastBack = t.Number;
            }
            return true;
        }
        return false;
    }
    void Receive() {
        try {
            using (TcpClient c = server.AcceptTcpClient()) using (NetworkStream net = c.GetStream()) using (StreamReader rd = new StreamReader(net)) {
                c.NoDelay = true; Stopwatch w = Stopwatch.StartNew(); run = w; string line;
                lock (gate) { state = "LIVE FROM CORA Z7"; if (play.IsRunning) play.Restart(); }
                while (!stop && (line = rd.ReadLine()) != null) {
                    double when = w.Elapsed.TotalSeconds; string next = NextPicture();
                    if (next == "" && rate == 0) Thread.Sleep(20);      // a photo does not need a busy cable
                    byte[] answer = Encoding.ASCII.GetBytes(next + "\n"); net.Write(answer, 0, answer.Length);
                    if (!Add(line, when)) lock (gate) Bad++;
                }
            }
        } catch (Exception) { }
        if (!stop) lock (gate) state = "BOARD DISCONNECTED";
    }

    // ---------------- drawing ----------------
    static readonly Color Green = Color.FromArgb(80, 220, 120), Orange = Color.FromArgb(255, 165, 60), Blue = Color.FromArgb(90, 170, 255), Dim = Color.FromArgb(140, 148, 160);
    static void Put(Graphics g, string s, float size, bool bold, Color c, float x, float y) {
        using (Font f = new Font("Segoe UI", size * 4 / 3, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel))
        using (Brush b = new SolidBrush(c)) g.DrawString(s, f, b, new RectangleF(x, y, 1256 - x, 60));
    }
    static void Row(Graphics g, string name, string value, float y) { Put(g, name, 10, false, Dim, 976, y); Put(g, value, 10, true, Color.White, 1100, y); }
    static void Check(Graphics g, string name, uint value, uint need, string unit, float y) {
        bool ok = value == need; Put(g, name, 10, false, Dim, 976, y);
        Put(g, value + " " + unit + (ok ? "  OK" : "  WRONG, needs " + need), 10, true, ok ? Green : Orange, 1100, y);
    }
    void Render(Graphics g) {
        g.Clear(BackColor);
        if (shown != null) CardPicture.Draw(g, shown, 960, 720);
        else using (Brush b = new SolidBrush(Color.Black)) g.FillRectangle(b, 0, 0, 960, 720);
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        Put(g, "VIDEO SIGNAL", 14, true, Color.White, 974, 10); Put(g, state, 9, true, state.StartsWith("LIVE") ? Green : Orange, 976, 38);
        if (all.Count > 0) {
            Stat s = all[all.Count - 1], a = all[Math.Max(0, all.Count - 120)]; double dt = s.When - a.When;
            Put(g, dt > 0 ? ((s.Frame - (double)a.Frame) / dt).ToString("0") : "-", 34, true, Green, 970, 56); Put(g, "times per second\nthe card draws the screen", 9, false, Dim, 1050, 76);
            if (rate > 0) { Put(g, (changes.Count / 2.0).ToString("0"), 34, true, Blue, 970, 116); Put(g, "new video pictures\nper second", 9, false, Dim, 1050, 136); }
            Put(g, "Measured by the test monitor", 10, true, Color.White, 976, 194);
            Check(g, "One line", s.LineLen, 264, "clocks", 220); Check(g, "HSYNC pulse", s.HsWidth, 32, "clocks", 242);
            Check(g, "One picture", s.Lines, 628, "lines", 264); Check(g, "VSYNC pulse", s.VsWidth, 4, "lines", 286); Check(g, "Signal errors", s.Errors, 0, "", 308);
            Row(g, "Picture size", "100 x 75, 64 colours", 342); Row(g, "Clock", "10 MHz", 364); Row(g, "Damaged parts", Bad.ToString(), 386);
        }
        Put(g, (rate > 0 ? "Your video" : "Your photo") + (list.Count > 1 ? "  (" + (at + 1) + " of " + list.Count + ")" : ""), 12, true, Color.White, 976, 424); Put(g, name, 10, false, Dim, 976, 448);
        if (Back > 0) {
            Put(g, WrongDots == 0 ? "every dot correct" : WrongDots.ToString("N0") + " wrong dots", 10, true, WrongDots == 0 ? Green : Orange, 976, 488);
            Put(g, Back.ToString("N0") + " pictures checked", 10, false, Dim, 976, 510);
        }
        if (converting >= 0) Put(g, "Preparing the video: " + converting + "%", 11, true, Orange, 976, 540);
        else if (rate > 0 && !play.IsRunning) Put(g, "PAUSED", 11, true, Orange, 976, 540);
        if (list.Count > 1) Put(g, "BTN0 on the Cora = next one", 11, true, Blue, 976, 572);
        Put(g, "Click the screen to choose a photo or video,\nor drag a file here. Space = pause.", 10, false, Dim, 976, 602);
        if (problem != "") Put(g, problem, 10, true, Orange, 976, 652);
    }
    protected override void OnPaint(PaintEventArgs e) { lock (gate) Render(e.Graphics); }

    protected override void OnFormClosing(FormClosingEventArgs e) {
        stop = true; server.Stop(); StopConverter();
        lock (gate) {
            if (ShotPath != "") using (Bitmap m = new Bitmap(1260, 720)) { using (Graphics g = Graphics.FromImage(m)) Render(g); m.Save(ShotPath, ImageFormat.Png); }
            if (all.Count > 1) {
                using (StreamWriter o = new StreamWriter(CsvPath)) {
                    o.WriteLine("seconds,screen,video_picture,line_clocks,hsync_clocks,lines,vsync_lines,signal_errors");
                    foreach (Stat s in all) o.WriteLine("{0:0.000},{1},{2},{3},{4},{5},{6},{7}", s.When, s.Frame, s.Number, s.LineLen, s.HsWidth, s.Lines, s.VsWidth, s.Errors);
                }
                Stat z = all[all.Count - 1], f = all[0]; double dt = z.When - f.When;
                Summary = string.Format("{0}: {1} pictures sent, {2} came back, {3} wrong dots, {4} damaged transfers. Signal: line {5}, hsync {6}, lines {7}, vsync {8}, errors {9}. Card draws {10:0.0} times/s, USB carries {11:0.0} transfers/s, {12:0.0} new pictures/s on average.",
                    name, Sent, Back, WrongDots, Bad, z.LineLen, z.HsWidth, z.Lines, z.VsWidth, z.Errors, (z.Frame - (double)f.Frame) / dt, (all.Count - 1) / dt, Back / dt);
            } else if (Bad > 0) Summary = Bad + " damaged transfers, none good";
        }
        base.OnFormClosing(e);
    }
}
'@
$head = "using System.Diagnostics; using System.Net; using System.Net.Sockets; using System.Threading; using System.Windows.Forms;`n"
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing, PresentationCore, WindowsBase, System.Xaml -TypeDefinition ($head + [IO.File]::ReadAllText("$PSScriptRoot\picture.cs") + $viewer)
$v = New-Object Viewer $Port, $Seconds, $Csv, $Shot, ([string[]]@($Show.Split('|') | ForEach-Object { (Resolve-Path -LiteralPath $_).Path })), (Split-Path $PSScriptRoot -Parent)
[Windows.Forms.Application]::Run($v)
$v.Summary
