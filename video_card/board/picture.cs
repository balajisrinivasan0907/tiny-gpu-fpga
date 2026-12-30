// Turns any picture file into what the card needs: 640x480 dots numbered 0-15,
// and a table with 16 colours (from 4096) for every 8 rows.
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Drawing2D;
using System.Drawing.Imaging; using System.IO; using System.Runtime.InteropServices; using System.Text;

public class CardPicture {
    public const int W = 640, H = 480, Bands = 60;
    public byte[] Dots = new byte[W * H]; public int[] Table = new int[Bands * 16];

    public static CardPicture FromFile(string path) {
        using (MemoryStream copy = new MemoryStream(File.ReadAllBytes(path)))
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
                int[] px = new int[W * H]; BitmapData d = b.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, b.PixelFormat);
                Marshal.Copy(d.Scan0, px, 0, px.Length); b.UnlockBits(d);
                return Convert(px);
            }
        }
    }

    static CardPicture Convert(int[] px) {
        CardPicture c = new CardPicture();
        // First with all 4096 colours, to see which ones each band really needs
        int[] ideal = Spread(px, null, null);
        for (int band = 0; band < Bands; band++) c.MakeTable(ideal, band);
        Spread(px, c.Table, c.Dots);
        return c;
    }
    // Gives every dot the nearest colour, and passes the small mistake on to the dots around it
    static int[] Spread(int[] px, int[] table, byte[] dots) {
        int[] result = new int[W * H]; double[,] err = new double[W + 2, 3], down = new double[W + 2, 3]; double[] v = new double[3], m = new double[3];
        for (int y = 0; y < H; y++) {
            int dir = y % 2 == 0 ? 1 : -1;
            for (int n = 0; n < W; n++) {
                int x = dir > 0 ? n : W - 1 - n, p = px[y * W + x], q = 0;
                for (int i = 0; i < 3; i++) v[i] = Clamp(((p >> (16 - 8 * i)) & 255) + err[x + 1, i]);
                if (table == null) for (int i = 0; i < 3; i++) q = q << 4 | (int)Math.Round(v[i] / 17);
                else {
                    int best = 0; double least = 1e9;
                    for (int k = 0; k < 16; k++) {
                        int o = table[y / 8 * 16 + k]; double dr = v[0] - (o >> 8) * 17, dg = v[1] - ((o >> 4) & 15) * 17, db = v[2] - (o & 15) * 17;
                        double e = 3 * dr * dr + 6 * dg * dg + db * db; if (e < least) { least = e; best = k; }
                    }
                    dots[y * W + x] = (byte)best; q = table[y / 8 * 16 + best];
                }
                result[y * W + x] = q;
                for (int i = 0; i < 3; i++) {
                    // A mistake that can never be repaired must not pile up
                    m[i] = Math.Max(-24, Math.Min(24, v[i] - ((q >> (8 - 4 * i)) & 15) * 17));
                    err[x + 1 + dir, i] += m[i] * 7 / 16; down[x + 1 - dir, i] += m[i] * 3 / 16;
                    down[x + 1, i] += m[i] * 5 / 16; down[x + 1 + dir, i] += m[i] / 16;
                }
            }
            err = down; down = new double[W + 2, 3];
        }
        return result;
    }
    static double Clamp(double v) { return v < 0 ? 0 : v > 255 ? 255 : v; }

    // Chooses the 16 most useful of the colours that these 8 rows need
    void MakeTable(int[] ideal, int band) {
        Dictionary<int, int> seen = new Dictionary<int, int>(); int n;
        for (int i = band * 8 * W; i < (band + 1) * 8 * W; i++) { seen.TryGetValue(ideal[i], out n); seen[ideal[i]] = n + 1; }
        int count = seen.Count, at = 0; double[,] col = new double[count, 3]; double[] weight = new double[count]; int[] code = new int[count];
        foreach (KeyValuePair<int, int> s in seen) {
            code[at] = s.Key; for (int j = 0; j < 3; j++) col[at, j] = ((s.Key >> (8 - 4 * j)) & 15) * 17; weight[at++] = s.Value;
        }
        if (count <= 16) { for (int k = 0; k < 16; k++) Table[band * 16 + k] = code[Math.Min(k, count - 1)]; return; }

        // Always add the colour that repairs the most, then try to swap each one for a better one
        double[,] far = new double[count, count];
        for (int i = 0; i < count; i++) for (int j = 0; j < count; j++) far[i, j] = Far(col, i, col, j);
        int[] pick = new int[16]; double[] near = new double[count]; for (int i = 0; i < count; i++) near[i] = 1e7;
        for (int k = 0; k < 16; k++) { pick[k] = BestToAdd(far, near, weight); for (int i = 0; i < count; i++) near[i] = Math.Min(near[i], far[i, pick[k]]); }
        for (int round = 0; round < 2; round++) for (int k = 0; k < 16; k++) {
            for (int i = 0; i < count; i++) { near[i] = 1e7; for (int j = 0; j < 16; j++) if (j != k) near[i] = Math.Min(near[i], far[i, pick[j]]); }
            pick[k] = BestToAdd(far, near, weight);
        }
        for (int k = 0; k < 16; k++) Table[band * 16 + k] = code[pick[k]];
    }
    static int BestToAdd(double[,] far, double[] near, double[] weight) {
        int count = near.Length, best = 0; double most = -1;
        for (int c = 0; c < count; c++) {
            double gain = 0; for (int i = 0; i < count; i++) if (far[i, c] < near[i]) gain += (near[i] - far[i, c]) * weight[i];
            if (gain > most) { most = gain; best = c; }
        }
        return best;
    }    static double Far(double[,] a, int i, double[,] b, int k) {
        double r = a[i, 0] - b[k, 0], g = a[i, 1] - b[k, 1], c = a[i, 2] - b[k, 2]; return 3 * r * r + 6 * g * g + c * c;
    }

    // The 12-bit colour that must come out of the card for every dot
    public int[] Expected() {
        int[] e = new int[W * H]; for (int i = 0; i < e.Length; i++) e[i] = Table[i / W / 8 * 16 + Dots[i]]; return e;
    }
    public static int ToScreen(int c) { return unchecked((int)0xFF000000) | (c >> 8) * 17 << 16 | ((c >> 4) & 15) * 17 << 8 | (c & 15) * 17; }
    public static Bitmap ToBitmap(int[] colours) {
        int[] px = new int[W * H]; for (int i = 0; i < px.Length; i++) px[i] = ToScreen(colours[i]);
        Bitmap b = new Bitmap(W, H, PixelFormat.Format32bppArgb); BitmapData d = b.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.WriteOnly, b.PixelFormat);
        Marshal.Copy(px, 0, d.Scan0, px.Length); b.UnlockBits(d); return b;
    }

    // For the FPGA build
    public void SaveHex(string dots, string table) {
        StringBuilder a = new StringBuilder(), b = new StringBuilder();
        foreach (byte d in Dots) a.Append(d.ToString("x")).Append('\n');
        for (int i = 0; i < 1024; i++) b.Append((i < Table.Length ? Table[i] : 0).ToString("x3")).Append('\n');
        File.WriteAllText(dots, a.ToString()); File.WriteAllText(table, b.ToString());
    }
    // For the USB cable: 1 transfer with the colour table, then 8 with dots.
    // Hex text, and the last digit is sent first.
    public List<string> Transfers() {
        List<string> list = new List<string>(); StringBuilder s = new StringBuilder();
        for (int i = Table.Length - 1; i >= 0; i--) s.Append(Table[i].ToString("X3"));
        list.Add(s + Table.Length.ToString("X8") + "80000000" + "4C4F4144");
        for (int from = 0; from < Dots.Length; from += 38400) {
            s = new StringBuilder(); for (int i = from + 38399; i >= from; i--) s.Append(Dots[i].ToString("X"));
            list.Add(s + 38400.ToString("X8") + from.ToString("X8") + "4C4F4144");
        }
        return list;
    }
}
