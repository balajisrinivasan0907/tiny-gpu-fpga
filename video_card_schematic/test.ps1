# Tests the schematic video card in simulation. Needs Icarus Verilog.
# It also breaks the card on purpose four times: the test must notice every time.
$ErrorActionPreference = 'Stop'
if (-not (Get-Command iverilog -ErrorAction SilentlyContinue)) { $env:Path += ';C:\iverilog\bin' }
& "$PSScriptRoot\make_picture.ps1"
$b = "$PSScriptRoot\build"; New-Item -ItemType Directory -Force $b | Out-Null
Copy-Item "$PSScriptRoot\eeprom.hex" $b
$good = [IO.File]::ReadAllText("$PSScriptRoot\vga.sv")
$tests = [ordered]@{
    built_in = 0, '', ''; loaded = 1, '', ''
    broken_row = 0, '(Q == 263)', '(Q == 264)'; broken_hsync = 0, 'Q == 241', 'Q == 240'
    broken_vsync = 0, 'Q == 600', 'Q == 601'; broken_wiring = 0, 'v[9:3], h[7:1]', 'v[9:3], h[6:0]'
}
$jobs = @{}
Push-Location $b
try {
    foreach ($t in $tests.Keys) {
        $load, $from, $to = $tests[$t]
        if ($from -and -not $good.Contains($from)) { "$t cannot be made"; exit 1 }
        [IO.File]::WriteAllText("$b\$t.sv", $(if ($from) { $good.Replace($from, $to) } else { $good }))
        iverilog -g2012 -s tb_board "-Ptb_board.LOAD=$load" -o "$t.vvp" "$t.sv" ../monitor.sv ../board/board_top.sv ../board/tb_board.sv
        if ($LASTEXITCODE) { "$t does not compile"; exit 1 }
        $jobs[$t] = Start-Process vvp -ArgumentList "$t.vvp" -WorkingDirectory $b -NoNewWindow -PassThru -RedirectStandardOutput "$b\$t.log"
    }
    $jobs.Values | Wait-Process
} finally { Pop-Location }
$ok = $true
foreach ($t in $tests.Keys) {
    $line = (Get-Content "$b\$t.log" | Where-Object { $_ -match '^(PASS|FAIL)' } | Select-Object -First 1)
    $right = if ($t -like 'broken*') { $line -like 'FAIL*' } else { $line -like 'PASS*' }
    if (-not $right) { $ok = $false }
    "${t}: $line$(if ($t -like 'broken*' -and $right) { '   (noticed, as it should be)' })"
}
if ($ok) { 'ALL TESTS PASSED' } else { 'SOME TESTS FAILED'; exit 1 }
