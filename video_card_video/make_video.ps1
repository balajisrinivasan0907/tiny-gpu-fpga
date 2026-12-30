# Cuts a video file into 100x75 pictures with 64 colours for the video card.
#   .\make_video.ps1 my_video.mp4
# Windows' own video reader is used, so MP4 files work best. Sound is left out.
param([Parameter(Mandatory = $true)][string]$Video, [string]$Out = '', [int]$Rate = 30, [int]$MaxSeconds = 180, [string]$Preview = '')
$ErrorActionPreference = 'Stop'
$Video = (Resolve-Path $Video).Path
if (-not $Out) { New-Item -ItemType Directory -Force "$PSScriptRoot\converted" | Out-Null; $Out = "$PSScriptRoot\converted\$([IO.Path]::GetFileNameWithoutExtension($Video)).card" }
Add-Type -ReferencedAssemblies System.Drawing, PresentationCore, WindowsBase, System.Xaml -Path "$PSScriptRoot\board\picture.cs"
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Media.Editing.MediaComposition, Windows.Media, ContentType = WindowsRuntime]
$clipType = [Windows.Media.Editing.MediaClip, Windows.Media, ContentType = WindowsRuntime]
$streams = [Collections.Generic.IReadOnlyList``1].MakeGenericType([Windows.Graphics.Imaging.ImageStream, Windows.Graphics, ContentType = WindowsRuntime])
$asTask = [WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
function Wait-Result($work, $type) { $t = $asTask.MakeGenericMethod($type).Invoke($null, @($work)); try { $t.Wait() } catch { throw $_.Exception.GetBaseException().Message }; $t.Result }

$file = Wait-Result ([Windows.Storage.StorageFile]::GetFileFromPathAsync($Video)) ([Windows.Storage.StorageFile])
$fixed = ''
try { $clip = Wait-Result ($clipType::CreateFromFileAsync($file)) $clipType }
catch {
    # Some downloads are stored in pieces, without a length. Windows can rewrite them as a normal video
    'REPAIR This video is stored in an unusual way, making a normal copy first'
    $null = [Windows.Media.Transcoding.MediaTranscoder, Windows.Media, ContentType = WindowsRuntime]
    $null = [Windows.Media.MediaProperties.MediaEncodingProfile, Windows.Media, ContentType = WindowsRuntime]
    $null = [Windows.Storage.StorageFolder, Windows.Storage, ContentType = WindowsRuntime]
    $tmp = Wait-Result ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($Out)))) ([Windows.Storage.StorageFolder])
    $copy = Wait-Result ($tmp.CreateFileAsync("repair_$PID.mp4", [Windows.Storage.CreationCollisionOption]::ReplaceExisting)) ([Windows.Storage.StorageFile])
    $fixed = $copy.Path
    $as = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateMp4([Windows.Media.MediaProperties.VideoEncodingQuality]::Wvga); $as.Audio = $null
    $plan = Wait-Result ((New-Object Windows.Media.Transcoding.MediaTranscoder).PrepareFileTranscodeAsync($file, $copy, $as)) ([Windows.Media.Transcoding.PrepareTranscodeResult])
    if (-not $plan.CanTranscode) { Remove-Item $fixed; throw "Windows cannot read this video: $($plan.FailureReason)" }
    $way = [WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncActionWithProgress`1' } | Select-Object -First 1
    try { $way.MakeGenericMethod([double]).Invoke($null, @($plan.TranscodeAsync())).Wait() } catch { Remove-Item $fixed; throw $_.Exception.GetBaseException().Message }
    $clip = Wait-Result ($clipType::CreateFromFileAsync($copy)) $clipType
}
$film = New-Object Windows.Media.Editing.MediaComposition
$null = [Collections.Generic.ICollection``1].MakeGenericType($clipType).GetMethod('Add').Invoke($film.Clips, @($clip))
$count = [int][Math]::Floor([Math]::Min($film.Duration.TotalSeconds, $MaxSeconds) * $Rate)
if ($count -lt 1) { throw 'This video is empty or cannot be read' }

# File: "CARD", pictures per second, how many, then 7500 bytes for each picture
$part = "$Out.part"; $w = New-Object IO.BinaryWriter ([IO.File]::Create($part))
try {
    $w.Write([Text.Encoding]::ASCII.GetBytes('CARD')); $w.Write([int]$Rate); $w.Write([int]$count)
    for ($from = 0; $from -lt $count; $from += 60) {
        $times = New-Object 'System.Collections.Generic.List[TimeSpan]'
        for ($i = $from; $i -lt [Math]::Min($count, $from + 60); $i++) { $times.Add([TimeSpan]::FromSeconds($i / $Rate)) }
        $n = $from
        foreach ($p in (Wait-Result ($film.GetThumbnailsAsync($times, 400, 0, [Windows.Media.Editing.VideoFramePrecision]::NearestFrame)) $streams)) {
            $s = [IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($p); $dots = [CardPicture]::FromVideo($s); $s.Dispose()
            $w.Write($dots)
            if ($Preview -and $n -eq [int]($count / 2)) { $b = [CardPicture]::DotsToBitmap($dots); $b.Save($Preview); $b.Dispose() }
            $n++
        }
        if ($n -ne $from + $times.Count) { throw 'Windows returned too few pictures' }
        "PROGRESS $([int](100 * $n / $count))"
    }
} finally {
    $w.Close()
    if ($fixed) { $film = $null; $clip = $null; $plan = $null; $copy = $null
        for ($i = 0; $i -lt 20 -and (Test-Path $fixed); $i++) { [GC]::Collect(); [GC]::WaitForPendingFinalizers(); try { Remove-Item $fixed -ErrorAction Stop } catch { Start-Sleep -Milliseconds 200 } }
    }
}
Move-Item -Force $part $Out
"DONE $count pictures, $Rate per second: $Out"
