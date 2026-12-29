# Assembles all programs, then runs all the tests at the same time
Set-Location $PSScriptRoot
if (-not (Get-Command iverilog -ErrorAction SilentlyContinue)) { $env:Path += ';C:\iverilog\bin' }
foreach ($p in 'cube', 'dodge', 'racer', 'space', 'storm') { & "$PSScriptRoot\asm.ps1" "$PSScriptRoot\$p.asm" }
New-Item -ItemType Directory -Force build | Out-Null
$tests = [ordered]@{
    cube   = @('-Ptb.PROGRAM="cube.hex"', '-Ptb.HTML="cube.html"', '-Ptb.FRAMES=64')
    dodge  = @('-Ptb.PROGRAM="dodge.hex"', '-Ptb.HTML="dodge.html"', '-Ptb.FRAMES=310', '-Ptb.PLAYER=1')
    crash  = @('-Ptb.PROGRAM="dodge.hex"', '-Ptb.HTML="crash.html"', '-Ptb.FRAMES=150', '-Ptb.PLAYER=2')
    racer  = @('-Ptb.PROGRAM="racer.hex"', '-Ptb.HTML="racer.html"', '-Ptb.FRAMES=350', '-Ptb.PLAYER=3')
    wreck  = @('-Ptb.PROGRAM="racer.hex"', '-Ptb.HTML="wreck.html"', '-Ptb.FRAMES=170', '-Ptb.PLAYER=4')
    space  = @('-Ptb.PROGRAM="space.hex"', '-Ptb.HTML="space.html"', '-Ptb.FRAMES=350', '-Ptb.PLAYER=5')
    boom   = @('-Ptb.PROGRAM="space.hex"', '-Ptb.HTML="boom.html"', '-Ptb.FRAMES=180', '-Ptb.PLAYER=6')
    storm  = @('-Ptb.PROGRAM="storm.hex"', '-Ptb.HTML="storm.html"', '-Ptb.FRAMES=80', '-Ptb.PLAYER=7')
    random1 = @('-Ptb.RANDOM=1', '-Ptb.FRAMES=20', '-Ptb.SEED=1')
    random2 = @('-Ptb.RANDOM=1', '-Ptb.FRAMES=20', '-Ptb.SEED=2')
}
$jobs = @()
foreach ($t in $tests.Keys) {
    # Settings go in a command file, so the quotes reach iverilog unchanged
    $defs = $tests[$t] | ForEach-Object { $_ -replace '^-Ptb\.', '+parameter+tb.' }
    [IO.File]::WriteAllLines("$PSScriptRoot\build\$t.f", [string[]]($defs + 'tiny_gpu.sv' + 'tb.sv'))
    iverilog -g2012 -s tb -o "build\$t.vvp" -c "build\$t.f"
    if ($LASTEXITCODE) { "FAIL: $t did not compile"; exit 1 }
    $jobs += Start-Process vvp -ArgumentList "build\$t.vvp" -NoNewWindow -PassThru -RedirectStandardOutput "build\$t.log"
}
$jobs | Wait-Process
$fail = 0
foreach ($t in $tests.Keys) {
    $log = Get-Content "build\$t.log"
    $log | Where-Object { $_ -notmatch 'finish called' } | ForEach-Object { "${t}: $_" }
    if (-not ($log -match '^PASS')) { $fail = 1 }
}
if ($fail) { 'SOMETHING FAILED' } else { 'ALL TESTS PASSED' }
exit $fail
