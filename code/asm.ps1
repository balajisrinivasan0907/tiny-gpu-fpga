# Assembler: turns name.asm into name.hex for the tiny GPU
param([Parameter(Mandatory = $true)][string]$File)
$ErrorActionPreference = 'Stop'
# d = rd, a = ra, b = rb, i = number or label
$ops = @{
    FRAME = 0, '';    LDI   = 1, 'di';  ADD  = 2, 'dab';  SUB  = 3, 'dab'
    MUL   = 4, 'dab'; ADDI  = 5, 'dai'; SIN  = 6, 'da';   BTN  = 7, 'di'
    COLOR = 8, 'i';   MOVE  = 9, 'ab';  LINE = 10, 'ab';  RECT = 11, 'ab'
    JMP   = 12, 'i';  BEQ   = 13, 'abi'; BNE = 14, 'abi'; BLT  = 15, 'abi'
}
$labels = @{}; $code = @(); $n = 0
foreach ($line in Get-Content $File) {
    $n++
    $s = ($line -replace ';.*$', '').Trim()
    if ($s -match '^(\w+):\s*(.*)$') {
        if ($labels.ContainsKey($matches[1])) { throw "line ${n}: label '$($matches[1])' used twice" }
        $labels[$matches[1]] = $code.Count; $s = $matches[2]
    }
    if ($s) { $code += , @($n, $s) }
}
if ($code.Count -gt 256) { throw "program has $($code.Count) instructions, the limit is 256" }
$hex = foreach ($c in $code) {
    $n, $s = $c
    $w = @($s -split '[\s,]+')
    if (-not $ops.ContainsKey($w[0])) { throw "line ${n}: unknown instruction '$($w[0])'" }
    $op, $form = $ops[$w[0]]
    if ($w.Count - 1 -ne $form.Length) { throw "line ${n}: $($w[0]) needs $($form.Length) operands" }
    $v = @{ d = 0; a = 0; b = 0; i = 0 }
    for ($k = 0; $k -lt $form.Length; $k++) {
        $t = $w[$k + 1]; $kind = [string]$form[$k]
        if ($kind -ne 'i') {
            if ($t -notmatch '^r(\d|1[0-5])$') { throw "line ${n}: '$t' is not a register r0-r15" }
            $v[$kind] = [int]$matches[1]
        } elseif ($t -match '^-?\d+$') {
            $num = [int]$t
            if ($num -lt -32768 -or $num -gt 32767) { throw "line ${n}: $t does not fit in 16 bits" }
            $v.i = $num -band 0xFFFF
        } elseif ($labels.ContainsKey($t)) { $v.i = $labels[$t] }
        else { throw "line ${n}: unknown label '$t'" }
    }
    '{0:x1}{1:x1}{2:x1}{3:x1}{4:x4}' -f $op, $v.d, $v.a, $v.b, $v.i
}
$all = @($hex) + @('00000000') * (256 - $code.Count)
$out = [IO.Path]::ChangeExtension((Resolve-Path $File).Path, 'hex')
[IO.File]::WriteAllLines($out, [string[]]$all)
"$([IO.Path]::GetFileName($out)): $($code.Count) instructions"
