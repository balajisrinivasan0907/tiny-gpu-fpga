# Runs all video card tests in simulation, at the same time. Needs Icarus Verilog.
$ErrorActionPreference = 'Stop'
if (-not (Get-Command iverilog -ErrorAction SilentlyContinue)) { $env:Path += ';C:\iverilog\bin' }
& "$PSScriptRoot\make_picture.ps1"
$b = "$PSScriptRoot\build"; New-Item -ItemType Directory -Force $b | Out-Null
Copy-Item "$PSScriptRoot\*.hex" $b
$card = '../video_card.sv', '../monitor.sv'; $board = $card + '../board/board_top.sv', '../board/tb_board.sv'
$tests = [ordered]@{
    card1 = @('-s', 'tb', '-Ptb.SEED=1') + $card + '../tb.sv'
    card2 = @('-s', 'tb', '-Ptb.SEED=2') + $card + '../tb.sv'
    usb0  = @('-s', 'tb_board', '-Ptb_board.FIRST=0') + $board
    usb11 = @('-s', 'tb_board', '-Ptb_board.FIRST=11') + $board
    usb23 = @('-s', 'tb_board', '-Ptb_board.FIRST=23') + $board      # last strip, then the first again
}
$jobs = @{}
Push-Location $b
try {
    foreach ($t in $tests.Keys) {
        $list = $tests[$t]
        iverilog -g2012 -o "$t.vvp" @list
        if ($LASTEXITCODE) { "$t does not compile"; exit 1 }
        $jobs[$t] = Start-Process vvp -ArgumentList "$t.vvp" -WorkingDirectory $b -NoNewWindow -PassThru -RedirectStandardOutput "$b\$t.log"
    }
    $jobs.Values | Wait-Process
} finally { Pop-Location }
$ok = $true
foreach ($t in $tests.Keys) {
    Get-Content "$b\$t.log" | Where-Object { $_ -notmatch '\$finish' } | ForEach-Object { "${t}: $_" }
    if (-not (Select-String -Path "$b\$t.log" -Pattern '^PASS' -Quiet)) { $ok = $false }
}
if ($ok) { 'ALL TESTS PASSED' } else { 'SOME TESTS FAILED'; exit 1 }
