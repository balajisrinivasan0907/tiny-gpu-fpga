# Converts a picture for the video card and saves preview.png, which shows how it will look.
#   .\make_picture.ps1 my_photo.jpg
# Without a name it uses start_picture.jpg, the picture built into the card.
param([string]$Picture = "$PSScriptRoot\start_picture.jpg", [string]$Preview = "$PSScriptRoot\preview.png", [switch]$PreviewOnly)
$ErrorActionPreference = 'Stop'
Add-Type -ReferencedAssemblies System.Drawing, PresentationCore, WindowsBase, System.Xaml -Path "$PSScriptRoot\board\picture.cs"
$p = [CardPicture]::FromFile((Resolve-Path $Picture).Path)
if (-not $PreviewOnly) { $p.SaveHex("$PSScriptRoot\eeprom.hex") }
$p.SavePreview($Preview)
"Converted. See $Preview"
