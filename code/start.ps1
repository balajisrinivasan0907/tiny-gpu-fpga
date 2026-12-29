# One command for the real board: builds the design if needed, uploads it to
# the Cora Z7 and opens the game window. Close the window to stop.
#   .\start.ps1 -Board 10            Cora Z7-10, 3D racer
#   .\start.ps1 -Board 07s -Game dodge
#   .\start.ps1 -Board 10 -BuildOnly (no board needed)
param(
    [Parameter(Mandatory = $true)][ValidateSet('10', '07s')][string]$Board,
    [ValidateSet('racer', 'space', 'storm', 'dodge', 'cube')][string]$Game = 'racer',
    [switch]$BuildOnly,
    [int]$Seconds = 0,        # close the window by itself after this long
    [string]$Shot = ''        # save the last picture as a PNG
)
$ErrorActionPreference = 'Stop'
$b = "$PSScriptRoot\board"
# Vivado fails when folder paths are long, so it works on a copy in a short folder
$work = "$env:USERPROFILE\tiny_gpu_build"

$vivado = (Get-Command vivado.bat -ErrorAction SilentlyContinue).Source
if (-not $vivado) {
    $vivado = Get-ChildItem 'C:\AMDDesignTools\*\Vivado\bin\vivado.bat', 'C:\AMDDesignTools\Vivado\*\bin\vivado.bat',
        'C:\Xilinx\*\Vivado\bin\vivado.bat', 'C:\Xilinx\Vivado\*\bin\vivado.bat' -ErrorAction SilentlyContinue |
        Select-Object -Last 1 -ExpandProperty FullName
}
if (-not $vivado) { 'Vivado is not installed yet. Finish the installation, then run this again.'; exit 1 }

& "$PSScriptRoot\asm.ps1" "$PSScriptRoot\$Game.asm"
$name = "${Game}_$Board"
$bit = "$work\board\vivado_$name\tiny_gpu.runs\impl_1\board_top.bit"
$inputs = "$PSScriptRoot\$Game.asm", "$PSScriptRoot\tiny_gpu.sv", "$b\board_top.sv", "$b\cora_z7.xdc", "$b\build.tcl"
$newest = (Get-Item $inputs | Sort-Object LastWriteTime | Select-Object -Last 1).LastWriteTime
New-Item -ItemType Directory -Force "$work\board" | Out-Null
Copy-Item "$PSScriptRoot\tiny_gpu.sv", "$PSScriptRoot\$Game.hex" $work
Copy-Item "$b\board_top.sv", "$b\cora_z7.xdc", "$b\build.tcl", "$b\live.tcl" "$work\board"
Push-Location "$work\board"
try {
    if (-not (Test-Path $bit) -or (Get-Item $bit).LastWriteTime -lt $newest) {
        "Building $Game for the Cora Z7-$Board. This can take several minutes..."
        & $vivado -mode batch -source build.tcl -log "build_$name.log" -nojournal -tclargs $Board $Game
        if ($LASTEXITCODE) { "BUILD FAILED. See $work\board\build_$name.log"; exit 1 }
    }
    "Upload file ready: $bit"
    if ($BuildOnly) { exit 0 }

    'Opening the game window and uploading to the board...'
    $more = @(); if ($Seconds) { $more += '-Seconds', $Seconds }; if ($Shot) { $more += '-Shot', "`"$Shot`"" }
    $view = Start-Process powershell -PassThru -NoNewWindow -ArgumentList (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$b\viewer.ps1`"", '-Game', $Game, '-Csv', "`"$b\performance_$Game.csv`""), $more | ForEach-Object { $_ })
    Start-Sleep -Seconds 3
    & $vivado -mode batch -source live.tcl -log live.log -nojournal -tclargs $name
    if ($LASTEXITCODE) {
        'UPLOAD FAILED. Is the Cora connected with a USB data cable? See tiny_gpu_build\board\live.log'
        if (-not $view.HasExited) { Stop-Process -Id $view.Id }
        exit 1
    }
    $view | Wait-Process
    "Performance numbers saved in board\performance_$Game.csv"
} finally { Pop-Location }
