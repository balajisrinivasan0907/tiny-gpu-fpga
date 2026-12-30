# Tests the video-playing card in simulation. Needs Icarus Verilog.
# It also breaks the card on purpose: the test must notice every time.
$ErrorActionPreference = 'Stop'
if (-not (Get-Command iverilog -ErrorAction SilentlyContinue)) { $env:Path += ';C:\iverilog\bin' }
& "$PSScriptRoot\make_picture.ps1"
$b = "$PSScriptRoot\build"; New-Item -ItemType Directory -Force $b | Out-Null
Copy-Item "$PSScriptRoot\eeprom.hex" $b
$tests = [ordered]@{
    slow_usb = 60, 1, '', '', ''
    fast_usb = 16, 0, '', '', ''
    broken_page  = 30, 0, 'vga', '{load_page, load_addr}', '{!load_page, load_addr}'       # loads into the page on screen
    broken_time  = 60, 0, 'vga', 'last && v == 600', 'last && v == 300'                    # swaps in the middle of a picture
    broken_busy  = 30, 0, 'board_top', 'busy ? FINISHED : NUMBER', 'NUMBER'                # accepts a picture too early
    broken_hsync = 30, 0, 'vga', 'Q == 241', 'Q == 240'
    broken_button = 30, 0, 'board_top', 'else if (&hold)', 'else if (1)'                  # counts every bounce
}
$jobs = @{}
Push-Location $b
try {
    foreach ($t in $tests.Keys) {
        $half, $delay, $file, $from, $to = $tests[$t]
        $vga = [IO.File]::ReadAllText("$PSScriptRoot\vga.sv"); $top = [IO.File]::ReadAllText("$PSScriptRoot\board\board_top.sv")
        if ($file -eq 'vga') { if (-not $vga.Contains($from)) { "$t cannot be made"; exit 1 }; $vga = $vga.Replace($from, $to) }
        if ($file -eq 'board_top') { if (-not $top.Contains($from)) { "$t cannot be made"; exit 1 }; $top = $top.Replace($from, $to) }
        [IO.File]::WriteAllText("$b\${t}_vga.sv", $vga); [IO.File]::WriteAllText("$b\${t}_top.sv", $top)
        iverilog -g2012 -s tb_board "-Ptb_board.HALF=$half" "-Ptb_board.DELAY=$delay" -o "$t.vvp" "${t}_vga.sv" "${t}_top.sv" ../monitor.sv ../board/tb_board.sv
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
