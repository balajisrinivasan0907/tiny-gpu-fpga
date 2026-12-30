// Turns any picture file into bytes for the memory chip: 100x75 dots, 64 colours.
// Each byte is 00RRGGBB, as the resistors in the schematic expect.
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Drawing2D;
using System.Drawing.Imaging; using System.IO; using System.Runtime.InteropServices; using System.Text;

public class CardPicture {
    public const int W = 100, H = 75;
    public byte[] Dots = new byte[W * H];

    public static CardPicture FromFile(string path) {
        byte[] file = File.ReadAllBytes(path);
        if (Path.GetExtension(path).ToLower() == ".webp") file = ToPng(file);
        using (MemoryStream copy = new MemoryStream(file))
        using (Image source = Image.FromStream(copy)) {
            // Phones store "this side up" as a note next to the picture
            foreach (PropertyItem p in source.PropertyItems) if (p.Id == 0x112) {
                int o = BitConverter.ToUInt16(p.Value, 0);
                if (o == 3) source.RotateFlip(RotateFlipType.Rotate180FlipNone);
                if (o == 6) source.RotateFlip(RotateFlipType.Rotate90FlipNone);
                if (o == 8) source.RotateFlip(RotateFlipType.Rotate270FlipNone);
            }
            using (Bitmap b = new Bitmap(W, H, PixelFormat.Format32bppArgb)) {
                using (Graphics g = Graphics.FromImage(b)) using (ImageAttributes edge = new ImageAttributes()) {
                    g.Clear(Color.Black); g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.PixelOffsetMode = PixelOffsetMode.HighQuality; edge.SetWrapMode(WrapMode.TileFlipXY);
                    double k = Math.Min(W / (double)source.Width, H / (double)source.Height);
                    int w = Math.Max(1, (int)Math.Round(source.Width * k)), h = Math.Max(1, (int)Math.Round(source.Height * k));
                    g.DrawImage(source, new Rectangle((W - w) / 2, (H - h) / 2, w, h), 0, 0, source.Width, source.Height, GraphicsUnit.Pixel, edge);
                }
                return Convert(b);
            }
        }
    }
    // .NET's own reader does not know WebP, but Windows does
    static byte[] ToPng(byte[] file) {
        using (MemoryStream from = new MemoryStream(file)) using (MemoryStream to = new MemoryStream()) {
            System.Windows.Media.Imaging.BitmapDecoder d = System.Windows.Media.Imaging.BitmapDecoder.Create(from, System.Windows.Media.Imaging.BitmapCreateOptions.None, System.Windows.Media.Imaging.BitmapCacheOption.OnLoad);
            System.Windows.Media.Imaging.PngBitmapEncoder e = new System.Windows.Media.Imaging.PngBitmapEncoder(); e.Frames.Add(d.Frames[0]); e.Save(to); return to.ToArray();
        }
    }
    // Nearest of the 64 colours; half of the small mistake is passed on to the dots around it
    static CardPicture Convert(Bitmap b) {
        CardPicture c = new CardPicture(); double[,,] err = new double[H + 1, W + 2, 3];
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
            Color p = b.GetPixel(x, y); int[] v = { p.R, p.G, p.B }; int code = 0;
            for (int i = 0; i < 3; i++) {
                double want = Math.Max(0, Math.Min(255, v[i] + err[y, x + 1, i])); int level = (int)Math.Round(want / 85); code = code << 2 | level;
                double e = 0.5 * (want - level * 85); err[y, x + 2, i] += e * 7 / 16; err[y + 1, x, i] += e * 3 / 16; err[y + 1, x + 1, i] += e * 5 / 16; err[y + 1, x + 2, i] += e / 16;
            }
            c.Dots[y * W + x] = (byte)code;
        }
        return c;
    }

    // What the monitor must see: 600 rows of 200 samples (each dot is 2 wide and 8 tall)
    public int[] Expected() { int[] e = new int[120000]; for (int i = 0; i < e.Length; i++) e[i] = Dots[i / 200 / 8 * W + i % 200 / 2]; return e; }
    public static Bitmap ToBitmap(int[] seen) {
        int[] px = new int[120000];
        for (int i = 0; i < px.Length; i++) { int c = Math.Max(0, seen[i]); px[i] = unchecked((int)0xFF000000) | (c >> 4) * 85 << 16 | ((c >> 2) & 3) * 85 << 8 | (c & 3) * 85; }
        Bitmap b = new Bitmap(200, 600, PixelFormat.Format32bppArgb); BitmapData d = b.LockBits(new Rectangle(0, 0, 200, 600), ImageLockMode.WriteOnly, b.PixelFormat);
        Marshal.Copy(px, 0, d.Scan0, px.Length); b.UnlockBits(d); return b;
    }
    // A monitor stretches the samples to fill a 4:3 screen
    public static void Draw(Graphics g, Bitmap b, int w, int h) {
        g.InterpolationMode = InterpolationMode.NearestNeighbor; g.PixelOffsetMode = PixelOffsetMode.Half; g.DrawImage(b, new Rectangle(0, 0, w, h));
    }
    public void SavePreview(string path) {
        using (Bitmap s = ToBitmap(Expected())) using (Bitmap b = new Bitmap(800, 600)) { using (Graphics g = Graphics.FromImage(b)) Draw(g, s, 800, 600); b.Save(path, ImageFormat.Png); }
    }

    // The memory chip's contents. Address = row x 128 + column, as it is wired
    byte[] Chip() { byte[] m = new byte[32768]; for (int i = 0; i < Dots.Length; i++) m[i / W * 128 + i % W] = Dots[i]; return m; }
    public void SaveHex(string path) { StringBuilder s = new StringBuilder(); foreach (byte v in Chip()) s.Append(v.ToString("x2")).Append('\n'); File.WriteAllText(path, s.ToString()); }
    // For the USB cable: one picture as hex text. The last digit is sent first
    public static string Transfer(byte[] dots, int number) {
        const string Hex = "0123456789ABCDEF"; StringBuilder s = new StringBuilder(11300);
        for (int i = W * H - 2; i >= 0; i -= 2) { int v = dots[i + 1] << 6 | dots[i]; s.Append(Hex[v >> 8]).Append(Hex[(v >> 4) & 15]).Append(Hex[v & 15]); }
        return s.Append(number.ToString("X8")).Append("4C4F4144").ToString();
    }
    // One picture of a video. The dot pattern is the same every time, so it does not flicker
    static readonly int[] Pattern = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 };
    public static byte[] FromVideo(Stream jpeg) {
        byte[] dots = new byte[W * H];
        using (Image source = Image.FromStream(jpeg)) using (Bitmap b = new Bitmap(W, H, PixelFormat.Format32bppArgb)) {
            using (Graphics g = Graphics.FromImage(b)) using (ImageAttributes edge = new ImageAttributes()) {
                g.Clear(Color.Black); g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality; edge.SetWrapMode(WrapMode.TileFlipXY);
                double k = Math.Min(W / (double)source.Width, H / (double)source.Height); int w = (int)Math.Round(source.Width * k), h = (int)Math.Round(source.Height * k);
                g.DrawImage(source, new Rectangle((W - w) / 2, (H - h) / 2, w, h), 0, 0, source.Width, source.Height, GraphicsUnit.Pixel, edge);
            }
            int[] px = new int[W * H]; BitmapData d = b.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, b.PixelFormat); Marshal.Copy(d.Scan0, px, 0, px.Length); b.UnlockBits(d);
            for (int i = 0; i < px.Length; i++) {
                double push = (Pattern[i / W % 4 * 4 + i % W % 4] / 15.0 - 0.5) * 42; int code = 0;
                for (int c = 16; c >= 0; c -= 8) code = code << 2 | (int)Math.Max(0, Math.Min(3, Math.Round((((px[i] >> c) & 255) + push) / 85)));
                dots[i] = (byte)code;
            }
        }
        return dots;
    }
    public static Bitmap DotsToBitmap(byte[] dots) {
        int[] px = new int[W * H]; for (int i = 0; i < px.Length; i++) { int c = dots[i]; px[i] = unchecked((int)0xFF000000) | (c >> 4) * 85 << 16 | ((c >> 2) & 3) * 85 << 8 | (c & 3) * 85; }
        Bitmap b = new Bitmap(W, H, PixelFormat.Format32bppArgb); BitmapData d = b.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.WriteOnly, b.PixelFormat); Marshal.Copy(px, 0, d.Scan0, px.Length); b.UnlockBits(d); return b;
    }
}