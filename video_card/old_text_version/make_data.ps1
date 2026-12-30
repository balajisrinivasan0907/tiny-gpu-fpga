# Makes the three memory files: the letters, the sprite pictures and the start screen
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot

# Letters 32 to 126: five columns of seven dots each, lowest bit at the top
$letters = @'
0000000000 00005F0000 0007000700 147F147F14 242A7F2A12 2313086462 3649562050 0005030000
001C224100 0041221C00 14083E0814 08083E0808 0050300000 0808080808 0060600000 2010080402
3E5149453E 00427F4000 4261514946 2141454B31 1814127F10 2745454539 3C4A494930 0171090503
3649494936 064949291E 0036360000 0056360000 0814224100 1414141414 0041221408 0201510906
324979413E 7E1111117E 7F49494936 3E41414122 7F4141221C 7F49494941 7F09090901 3E4149497A
7F0808087F 00417F4100 2040413F01 7F08142241 7F40404040 7F020C027F 7F0408107F 3E4141413E
7F09090906 3E4151215E 7F09192946 4649494931 01017F0101 3F4040403F 1F2040201F 3F4038403F
6314081463 0708700807 6151494543 007F414100 0204081020 0041417F00 0402010204 4040404040
0001020400 2054545478 7F48444438 3844444420 384444487F 3854545418 087E090102 0C5252523E
7F08040478 00447D4000 2040443D00 7F10284400 00417F4000 7C04180478 7C08040478 3844444438
7C14141408 081414187C 7C08040408 4854545420 043F444020 3C4040207C 1C2040201C 3C4030403C
4428102844 0C5050503C 4464544C44 0008364100 00007F0000 0041360800 1008081008
'@ -split '\s+' | Where-Object { $_ }
if ($letters.Count -ne 95) { throw "expected 95 letters, found $($letters.Count)" }
$font = New-Object string[] 2048
for ($i = 0; $i -lt 2048; $i++) { $font[$i] = '00' }
for ($c = 0; $c -lt 95; $c++) {
    for ($row = 0; $row -lt 7; $row++) {
        $dots = 0
        for ($k = 0; $k -lt 5; $k++) {
            if ([Convert]::ToInt32($letters[$c].Substring(2 * $k, 2), 16) -band (1 -shl $row)) { $dots = $dots -bor (0x40 -shr $k) }
        }
        # every row of dots is used twice, so a letter is 14 lines tall
        foreach ($line in (1 + 2 * $row), (2 + 2 * $row)) { $font[(32 + $c) * 16 + $line] = '{0:x2}' -f $dots }
    }
}
[IO.File]::WriteAllLines("$here\font.hex", $font)

# Sprite pictures. r g b y(ellow) m(agenta) c(yan) w(hite), dot = see-through
$pictures = @'
.......ww.......
.......ww.......
......wccw......
......wccw......
.....gwccwg.....
.....gwwwwg.....
....ggwwwwgg....
....ggwwwwgg....
...gggwwwwggg...
..ggggwwwwgggg..
.gggggwwwwggggg.
ggg.ggwwwwgg.ggg
gg...gwwwwg...gg
.....rr..rr.....
.....ry..yr.....
......y..y......

.....rrrrrr.....
...rrrrrrrrrr...
..rrrrrrrrrrrr..
.rrrwwrrrrrrrrr.
.rrwwwrrrrrrrrr.
rrrwwrrrrrrrrrrr
rrrrrrrrrrrrrrrr
wwwwwwwwwwwwwwww
wwwwwwwwwwwwwwww
rrrrrrrrrrrrrrrr
rrrrrrrrrrrrrrrr
.rrrrrrrrrrrrrr.
.rrrrrrrrrrrrrr.
..rrrrrrrrrrrr..
...rrrrrrrrrr...
.....rrrrrr.....

................
..mmmm....mmmm..
.mmmmmm..mmmmmm.
mmwwmmmmmmmmmmmm
mwwmmmmmmmmmmmmm
mwwmmmmmmmmmmmmm
mmmmmmmmmmmmmmmm
mmmmmmmmmmmmmmmm
.mmmmmmmmmmmmmm.
..mmmmmmmmmmmm..
...mmmmmmmmmm...
....mmmmmmmm....
.....mmmmmm.....
......mmmm......
.......mm.......
................

...y........y...
....y......y....
...yyyyyyyyyy...
..yyyyyyyyyyyy..
.yyyrryyyyrryyy.
.yyyrryyyyrryyy.
yyyyyyyyyyyyyyyy
yyyyyyyyyyyyyyyy
y.yyyyyyyyyyyy.y
y.yyyyyyyyyyyy.y
y.yy........yy.y
...yy......yy...
....yyy..yyy....
...yy......yy...
..yy........yy..
................
'@ -split '\r?\n' | Where-Object { $_ }
if ($pictures.Count -ne 64) { throw "expected 64 picture lines, found $($pictures.Count)" }
$code = @{ '.' = 0; 'b' = 1; 'g' = 2; 'c' = 3; 'r' = 4; 'm' = 5; 'y' = 6; 'w' = 7 }
$dots = foreach ($line in $pictures) {
    if ($line.Length -ne 16) { throw "not 16 dots: $line" }
    foreach ($ch in $line.ToCharArray()) { "$($code["$ch"])" }
}
[IO.File]::WriteAllLines("$here\sprites.hex", [string[]]$dots)

# Start screen: 30 rows of 80. Each cell is colour x 128 + character
$rows = @{ 0 = @(3, 'TINY VIDEO CARD   640 x 480   60 Hz'); 1 = @(3, ('=' * 80))
    2 = @(6, 'Made of two counters, two sync pulses and a few small memories.')
    3 = @(2, 'Type on the laptop. F1 clear  F2 sprites  F3 colour bars  F4 text colour')
    4 = @(5, 'BTN0 and BTN1 move the ship.') }
$screen = for ($r = 0; $r -lt 30; $r++) {
    $ink = 7; $line = ''; if ($rows.ContainsKey($r)) { $ink = $rows[$r][0]; $line = $rows[$r][1] }
    $line = $line.PadRight(80); if ($line.Length -ne 80) { throw "row $r is too long" }
    foreach ($ch in $line.ToCharArray()) { '{0:x3}' -f ($ink * 128 + [int]$ch) }
}
[IO.File]::WriteAllLines("$here\screen.hex", [string[]]$screen)
"font.hex, sprites.hex and screen.hex made"
