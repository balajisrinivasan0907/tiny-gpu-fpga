# Records all three programs on the real board and compares them.
#   .\record.ps1                    plays each one for 30 seconds
#   .\record.ps1 -SummaryOnly       makes the comparison again from saved files
# Everything is saved in the results folder.
param(
    [ValidateSet('10', '07s')][string]$Board = '07s',
    [string[]]$Games = @('racer', 'space', 'storm'),
    [int]$Seconds = 30,
    [switch]$NoWait,
    [switch]$SummaryOnly,
    [string]$Out = "$PSScriptRoot\results"
)
$ErrorActionPreference = 'Stop'
$work = "$env:USERPROFILE\tiny_gpu_build\board"
$todo = @{
    racer = 'RACER: BTN0 = right, BTN1 = left. Avoid the cars.'
    space = 'SPACE: BTN0 = right, BTN1 = left. The ship fires by itself.'
    storm = 'CUBE STORM: hold BTN0 the whole time, to add cubes until it slows down.'
}
New-Item -ItemType Directory -Force $Out | Out-Null

if (-not $SummaryOnly) {
    foreach ($g in $Games) {
        ''; $todo[$g]
        if (-not $NoWait) { $null = Read-Host "Press Enter to start ($Seconds seconds)" }
        & powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\start.ps1" -Board $Board -Game $g -Seconds $Seconds -Shot "$Out\board_$g.png" |
            Where-Object { $_ -match '^(Building|BUILD|UPLOAD|Opening|CHIP|\d+ pictures|ERROR)' } | Tee-Object -Variable said
        if ($LASTEXITCODE) { "Stopped: $g did not run. Nothing was saved for it."; exit 1 }
        Copy-Item "$PSScriptRoot\board\performance_$g.csv" "$Out\board_$g.csv"
        ($said | Where-Object { $_ -match '^CHIP' }) -join "`n" | Out-File "$Out\board_$g.chip.txt" -Encoding utf8
    }
}

function Get-Report($file, $pattern) {
    if (Test-Path $file) { $m = Select-String -Path $file -Pattern $pattern | Select-Object -First 1; if ($m) { return $m.Matches[0].Groups[1].Value } }
    return ''
}
$table = foreach ($g in $Games) {
    if (-not (Test-Path "$Out\board_$g.csv")) { "No recording of $g yet." | Out-Host; continue }
    $r = @(Import-Csv "$Out\board_$g.csv"); $n = $r.Count
    if ($n -lt 2) { "The recording of $g is too short." | Out-Host; continue }
    $d = 0.0; $p = 0.0; $i = 0.0; $worst = 0.0; $most = 0
    foreach ($x in $r) {
        $d += [double]$x.draw_clocks; $p += [double]$x.pixels; $i += [double]$x.instructions
        $worst = [Math]::Max($worst, [double]$x.draw_clocks + [double]$x.clear_clocks)
        if ($g -eq 'storm') { $most = [Math]::Max($most, [Math]::Floor(([double]$x.instructions - 11) / 83)) }
    }
    $clear = [double]$r[0].clear_clocks; $avg = $d / $n + $clear
    # Lowest speed over any 30 pictures in a row, and the most cubes that still ran at 60 fps
    $low = 1e9; $limit = 0
    for ($k = 30; $k -lt $n; $k++) {
        $f = ([double]$r[$k].frame - [double]$r[$k - 30].frame) / ([double]$r[$k].seconds - [double]$r[$k - 30].seconds)
        $low = [Math]::Min($low, $f)
    }
    if ($g -eq 'storm') { foreach ($x in $r) { if ([double]$x.draw_clocks + [double]$x.clear_clocks -le 833333) { $limit = [Math]::Max($limit, [Math]::Floor(([double]$x.instructions - 11) / 83)) } } }
    $chip = if (Test-Path "$Out\board_$g.chip.txt") { Get-Content "$Out\board_$g.chip.txt" -Raw } else { '' }
    $u = "$work\utilization_${g}_$Board.txt"
    $lut = Get-Report $u '^\| board_top\s+\|\s+\(top\) \|\s+(\d+)'
    [pscustomobject][ordered]@{
        Program = $g; Pictures = $n
        'Seconds recorded' = [Math]::Round([double]$r[-1].seconds - [double]$r[0].seconds, 1)
        'Game fps (average)' = [Math]::Round(([double]$r[-1].frame - [double]$r[0].frame) / ([double]$r[-1].seconds - [double]$r[0].seconds), 1)
        'Game fps (lowest)' = if ($low -lt 1e9) { [Math]::Round($low, 1) } else { '' }
        'Fps possible (average)' = [Math]::Round(50e6 / $avg)
        'Fps possible (slowest frame)' = [Math]::Round(50e6 / $worst, 1)
        'USB pictures per second' = [Math]::Round(($n - 1) / ([double]$r[-1].seconds - [double]$r[0].seconds), 1)
        'Draw time us (average)' = [Math]::Round($d / $n / 50, 1)
        'Clear time us' = [Math]::Round($clear / 50, 1)
        'Pixels per frame' = [Math]::Round($p / $n)
        'Instructions per frame' = [Math]::Round($i / $n)
        'Drawing efficiency %' = [Math]::Round(100 * $p / $d, 1)
        'GPU busy % (average)' = [Math]::Round(100 * $avg / 833333, 1)
        'GPU busy % (highest)' = [Math]::Round(100 * $worst / 833333, 1)
        'Pixel rate million/s' = [Math]::Round($p / $d * 50, 1)
        'Most cubes' = if ($most) { $most } else { '' }
        'Most cubes inside 60 fps budget' = if ($limit) { $limit } else { '' }
        'Chip temperature C' = if ($chip -match 'temperature ([\d.]+)') { $Matches[1] } else { '' }
        'Core voltage V' = if ($chip -match 'VCCINT ([\d.]+)') { $Matches[1] } else { '' }
        'LUTs' = $lut
        'Power W (Vivado estimate)' = Get-Report "$work\power_${g}_$Board.txt" 'Total On-Chip Power \(W\)\s+\|\s+([\d.]+)'
    }
}
if (-not $table) { exit 1 }
$table | Export-Csv "$Out\board_comparison.csv" -NoTypeInformation -Encoding UTF8
''; 'REAL BOARD COMPARISON'
foreach ($c in ($table | Select-Object -First 1).PSObject.Properties.Name) {
    $line = $c.PadRight(34); foreach ($t in @($table)) { $line += "$($t.$c)".PadLeft(12) }; $line
}
"Saved in $Out"
