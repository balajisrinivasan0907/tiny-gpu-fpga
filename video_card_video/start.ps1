# One command for the real Cora Z7-07S: builds the design if needed, uploads it
# and opens the window. Close the window to stop.
#   .\start.ps1
#   .\start.ps1 -Show my_photo.jpg        or a video: my_video.mp4
#   .\start.ps1 -Show one.mp4, two.jpg    BTN0 on the board changes between them
#   .\start.ps1 -BuildOnly      (no board needed)
param([string[]]$Show = "$PSScriptRoot\start_picture.jpg", [switch]$BuildOnly, [int]$Seconds = 0, [string]$Shot = '')
$ErrorActionPreference = 'Stop'
$b = "$PSScriptRoot\board"
$files = ($Show | ForEach-Object { $_.Split('|') } | ForEach-Object { (Resolve-Path -LiteralPath $_).Path }) -join '|'
# Vivado fails when folder paths are long, so it works on a copy in a short folder
$work = "$env:USERPROFILE\video_player_build"

$vivado = (Get-Command vivado.bat -ErrorAction SilentlyContinue).Source
if (-not $vivado) {
    $vivado = Get-ChildItem 'C:\AMDDesignTools\*\Vivado\bin\vivado.bat', 'C:\AMDDesignTools\Vivado\*\bin\vivado.bat',
        'C:\Xilinx\*\Vivado\bin\vivado.bat', 'C:\Xilinx\Vivado\*\bin\vivado.bat' -ErrorAction SilentlyContinue |
        Select-Object -Last 1 -ExpandProperty FullName
}
if (-not $vivado) { 'Vivado is not installed.'; exit 1 }

$bit = "$work\board\vivado_07s\video_card.runs\impl_1\board_top.bit"
$inputs = "$PSScriptRoot\vga.sv", "$PSScriptRoot\monitor.sv", "$PSScriptRoot\start_picture.jpg", "$b\picture.cs", "$b\board_top.sv", "$b\cora_z7.xdc", "$b\build.tcl"
$newest = (Get-Item $inputs | Sort-Object LastWriteTime | Select-Object -Last 1).LastWriteTime
& "$PSScriptRoot\make_picture.ps1"
New-Item -ItemType Directory -Force "$work\board" | Out-Null
Copy-Item "$PSScriptRoot\vga.sv", "$PSScriptRoot\monitor.sv", "$PSScriptRoot\*.hex" $work
Copy-Item "$b\board_top.sv", "$b\cora_z7.xdc", "$b\build.tcl", "$b\live.tcl" "$work\board"
Push-Location "$work\board"
try {
    if (-not (Test-Path $bit) -or (Get-Item $bit).LastWriteTime -lt $newest) {
        'Building the video card for the Cora Z7-07S. This can take several minutes...'
        & $vivado -mode batch -source build.tcl -log build.log -nojournal
        if ($LASTEXITCODE) { "BUILD FAILED. See $work\board\build.log"; exit 1 }
    }
    "Upload file ready: $bit"
    if ($BuildOnly) { exit 0 }

    'Opening the window and uploading to the board...'
    $list = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$b\viewer.ps1`"", '-Show', "`"$files`"")
    if ($Seconds) { $list += '-Seconds', $Seconds }
    if ($Shot) { $list += '-Shot', "`"$Shot`"" }
    $view = Start-Process powershell -PassThru -NoNewWindow -ArgumentList $list
    Start-Sleep -Seconds 3
    & $vivado -mode batch -source live.tcl -log live.log -nojournal
    if ($LASTEXITCODE) {
        "UPLOAD FAILED. Is the Cora connected with a USB data cable? See $work\board\live.log"
        if (-not $view.HasExited) { Stop-Process -Id $view.Id }
        exit 1
    }
    $view | Wait-Process
    'Signal measurements saved in board\signal.csv'
} finally { Pop-Location }
