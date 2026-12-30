# Runs all video card tests in simulation, at the same time. Needs Icarus Verilog.
$ErrorActionPreference = 'Stop'
if (-not (Get-Command iverilog -ErrorAction SilentlyContinue)) { $env:Path += ';C:\iverilog\bin' }
& "$PSScriptRoot\make_data.ps1"
$b = "$PSScriptRoot\build"; New-Item -ItemType Directory -Force $b | Out-Null
Copy-Item "$PSScriptRoot\*.hex" $b
$tests = @{ typing = 'typing', 1; editing = 'editing', 1; scroll = 'scroll', 1; modes = 'modes', 1
            random1 = 'random', 11; random2 = 'random', 22; random3 = 'random', 33 }
$jobs = @{}
Push-Location $b
try {
    foreach ($t in $tests.Keys) {
        # A command file avoids losing the quotes around text parameters
        [IO.File]::WriteAllLines("$b\$t.f", [string[]]@("+parameter+tb.TEST=`"$($tests[$t][0])`"", "+parameter+tb.PICTURE=`"$t.ppm`"",
            "+parameter+tb.SEED=$($tests[$t][1])", '../video_card.sv', '../monitor.sv', '../tb.sv'))
        iverilog -g2012 -s tb -o "$t.vvp" -c "$t.f"
        if ($LASTEXITCODE) { "$t does not compile"; exit 1 }
        $jobs[$t] = Start-Process vvp -ArgumentList "$t.vvp" -WorkingDirectory $b -NoNewWindow -PassThru -RedirectStandardOutput "$b\$t.log"
    }
    iverilog -g2012 -s tb_sprites -o bounce.vvp ../video_card.sv ../tb_sprites.sv
    if ($LASTEXITCODE) { 'bounce does not compile'; exit 1 }
    $jobs['bounce'] = Start-Process vvp -ArgumentList 'bounce.vvp' -WorkingDirectory $b -NoNewWindow -PassThru -RedirectStandardOutput "$b\bounce.log"
    # The whole board design with a pretend USB link; also makes chunks.txt for viewer.ps1 -Demo
    iverilog -g2012 -s tb_board -o usb.vvp ../video_card.sv ../monitor.sv ../board/board_top.sv ../board/tb_board.sv
    if ($LASTEXITCODE) { 'usb does not compile'; exit 1 }
    $jobs['usb'] = Start-Process vvp -ArgumentList 'usb.vvp' -WorkingDirectory $b -NoNewWindow -PassThru -RedirectStandardOutput "$b\usb.log"
    $jobs.Values | Wait-Process
} finally { Pop-Location }
$ok = $true
foreach ($t in $jobs.Keys | Sort-Object) {
    Get-Content "$b\$t.log" | Where-Object { $_ -notmatch '\$finish' } | ForEach-Object { "${t}: $_" }
    if (-not (Select-String -Path "$b\$t.log" -Pattern '^PASS' -Quiet)) { $ok = $false }
}
if ($ok) { 'ALL TESTS PASSED' } else { 'SOME TESTS FAILED'; exit 1 }
