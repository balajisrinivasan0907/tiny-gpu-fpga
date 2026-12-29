# Films the open game window (only that window) and takes screenshots.
#   .\film.ps1 -Name space -Seconds 60
# Saves media\space.mp4 and media\space_1.png, space_2.png, ...
param([string]$Name = 'game', [int]$Seconds = 60, [int]$Every = 5, [string]$Out = "$PSScriptRoot\media")
$ErrorActionPreference = 'Stop'
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Collections.Generic; using System.Diagnostics; using System.Drawing;
using System.Drawing.Imaging; using System.IO; using System.Runtime.InteropServices; using System.Text; using System.Threading;
public static class Film {
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out Box r);
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
    struct Box { public int L, T, R, B; }
    const int W = 1280, H = 720, Fps = 25;
    static void Tag(BinaryWriter w, string s) { w.Write(Encoding.ASCII.GetBytes(s)); }

    // Writes a simple AVI file in which every picture is a JPEG
    public static string Run(IntPtr h, string avi, string shots, int seconds, int every) {
        ImageCodecInfo jpg = null; foreach (ImageCodecInfo c in ImageCodecInfo.GetImageEncoders()) if (c.MimeType == "image/jpeg") jpg = c;
        EncoderParameters q = new EncoderParameters(1); q.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 93L);
        List<int> at = new List<int>(), size = new List<int>(); int taken = 0, shot = 0; byte[] last = null;
        using (BinaryWriter w = new BinaryWriter(File.Create(avi)))
        using (Bitmap page = new Bitmap(W, H, PixelFormat.Format24bppRgb)) {
            w.Write(new byte[224]);                                  // header, filled in at the end
            Stopwatch t = Stopwatch.StartNew(); int total = seconds * Fps;
            for (int n = 0; n < total; ) {
                // A minimized window has no size: pause the film, for up to a minute, until it is back
                Box r; int idle = 0; t.Stop();
                while (IsWindow(h) && GetClientRect(h, out r) && r.R <= 0 && idle++ < 300) Thread.Sleep(200);
                t.Start();
                if (!IsWindow(h) || !GetClientRect(h, out r) || r.R <= 0) break;
                using (Bitmap b = new Bitmap(r.R, r.B, PixelFormat.Format32bppRgb)) {
                    using (Graphics g = Graphics.FromImage(b)) { IntPtr d = g.GetHdc(); PrintWindow(h, d, 3); g.ReleaseHdc(d); }
                    if (taken >= shot * every * Fps && n >= shot * every * Fps) { shot++; b.Save(shots + "_" + shot + ".png", ImageFormat.Png); }
                    using (Graphics g = Graphics.FromImage(page)) {
                        g.Clear(Color.FromArgb(18, 20, 24)); g.DrawImage(b, new Rectangle((W - r.R) / 2, (H - r.B) / 2, r.R, r.B));
                    }
                }
                using (MemoryStream m = new MemoryStream()) { page.Save(m, jpg, q); last = m.ToArray(); }
                taken++;
                // If the computer was late, repeat the picture so the film keeps real speed
                int due = Math.Min(total, Math.Max(n + 1, (int)(t.Elapsed.TotalSeconds * Fps)));
                for (; n < due; n++) {
                    at.Add((int)w.BaseStream.Position - 220); size.Add(last.Length);
                    Tag(w, "00dc"); w.Write(last.Length); w.Write(last); if (last.Length % 2 == 1) w.Write((byte)0);
                }
                int wait = (int)(n * 1000.0 / Fps - t.ElapsedMilliseconds); if (wait > 0) Thread.Sleep(wait);
            }
            int end = (int)w.BaseStream.Position, count = at.Count, big = 0;
            Tag(w, "idx1"); w.Write(count * 16);
            for (int i = 0; i < count; i++) { Tag(w, "00dc"); w.Write(16); w.Write(at[i]); w.Write(size[i]); big = Math.Max(big, size[i]); }
            int all = (int)w.BaseStream.Position; w.BaseStream.Position = 0;
            Tag(w, "RIFF"); w.Write(all - 8); Tag(w, "AVI LIST"); w.Write(192); Tag(w, "hdrlavih"); w.Write(56);
            foreach (int v in new int[] { 1000000 / Fps, big * Fps, 0, 0x10, count, 0, 1, big, W, H, 0, 0, 0, 0 }) w.Write(v);
            Tag(w, "LIST"); w.Write(116); Tag(w, "strlstrh"); w.Write(56); Tag(w, "vidsMJPG");
            foreach (int v in new int[] { 0, 0, 0, 1, Fps, 0, count, big, -1, 0, 0 }) w.Write(v);
            w.Write((short)W); w.Write((short)H);
            // strh is 56 bytes: 8 of tags, 11 numbers would be 44, and a 4-byte frame box
            Tag(w, "strf"); w.Write(40); w.Write(40); w.Write(W); w.Write(H); w.Write((short)1); w.Write((short)24); Tag(w, "MJPG");
            w.Write(W * H * 3); w.Write(0); w.Write(0); w.Write(0); w.Write(0);
            Tag(w, "LIST"); w.Write(end - 220); Tag(w, "movi");
            return string.Format("{0} pictures taken for {1:0.0} seconds of film, {2} screenshots, header ends at {3}", taken, count / (double)Fps, shot, w.BaseStream.Position);
        }
    }
}
'@
$p = Get-Process powershell -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -like 'Tiny GPU - *' } | Select-Object -First 1
if (-not $p) { 'The game window is not open.'; exit 1 }
New-Item -ItemType Directory -Force $Out | Out-Null
"Filming $Name for $Seconds seconds: play now!"
[Film]::Run($p.MainWindowHandle, "$Out\$Name.avi", "$Out\$Name", $Seconds, $Every)

# Windows' own converter turns the film into an MP4 (H.264)
'Converting to MP4...'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Storage.StorageFolder, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Media.Transcoding.MediaTranscoder, Windows.Media, ContentType = WindowsRuntime]
$null = [Windows.Media.MediaProperties.MediaEncodingProfile, Windows.Media, ContentType = WindowsRuntime]
$ways = [WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 }
function Wait-Result($work, $type) {
    $m = ($ways | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0].MakeGenericMethod($type)
    $task = $m.Invoke($null, @($work)); $task.Wait(); $task.Result
}
function Wait-Action($work) {
    $m = ($ways | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncActionWithProgress`1' })[0].MakeGenericMethod([double])
    $m.Invoke($null, @($work)).Wait()
}
$in = Wait-Result ([Windows.Storage.StorageFile]::GetFileFromPathAsync("$Out\$Name.avi")) ([Windows.Storage.StorageFile])
$dir = Wait-Result ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync($Out)) ([Windows.Storage.StorageFolder])
$file = Wait-Result ($dir.CreateFileAsync("$Name.mp4", [Windows.Storage.CreationCollisionOption]::ReplaceExisting)) ([Windows.Storage.StorageFile])
$as = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateMp4([Windows.Media.MediaProperties.VideoEncodingQuality]::HD720p)
$as.Audio = $null; $as.Video.Bitrate = 8000000; $as.Video.FrameRate.Numerator = 25; $as.Video.FrameRate.Denominator = 1
$plan = Wait-Result ((New-Object Windows.Media.Transcoding.MediaTranscoder).PrepareFileTranscodeAsync($in, $file, $as)) ([Windows.Media.Transcoding.PrepareTranscodeResult])
if (-not $plan.CanTranscode) { "CONVERT FAILED: $($plan.FailureReason). The film is still in $Name.avi"; exit 1 }
Wait-Action ($plan.TranscodeAsync())
Remove-Item "$Out\$Name.avi"
"VIDEO READY: $Out\$Name.mp4, $([math]::Round((Get-Item "$Out\$Name.mp4").Length / 1MB, 1)) MB"
