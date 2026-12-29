# Programs the board, then keeps sending pictures to viewer.ps1.
# Start viewer.ps1 first.
set here [file dirname [file normalize [info script]]]
open_hw_manager
connect_hw_server
open_hw_target
set dev [lindex [get_hw_devices xc7z*] 0]
if {$dev eq ""} { puts "ERROR: no Zynq-7000 chip found on USB"; exit 1 }
current_hw_device $dev
set_property PROGRAM.FILE $here/vivado_[lindex $argv 0]/tiny_gpu.runs/impl_1/board_top.bit $dev
program_hw_devices $dev
close_hw_target
open_hw_target -jtag_mode on

# The chain has two parts: the ARM (4-bit instruction, 1111 = skip) and the
# FPGA (6-bit instruction, 000010 = USER1). Their order is never guessed:
# after a reset both parts send their ID, which only reads from the chip.
proc find_magic {hex} {
    set bits ""
    foreach c [split [string trim $hex] ""] { append bits [format %04b 0x$c] }
    return [string first 01000111010100000101010100110001 $bits]
}
run_state_hw_jtag RESET
run_state_hw_jtag IDLE
set ids [string tolower [string trim [scan_dr_hw_jtag 64 -tdi [string repeat 0 16]]]]
# The last 8 digits come from the part that sends first. 4ba00477 is the ARM,
# and a Zynq-7000 FPGA ID looks like ?37??093.
if {[regexp {^4ba00477.37..093$} $ids]} {
    set ir 3c2
} elseif {[regexp {^.37..0934ba00477$} $ids]} {
    set ir 02f
} else {
    puts "ERROR: unexpected chip IDs '$ids'. Stopped without sending any command."
    exit 1
}
scan_ir_hw_jtag 10 -tdi $ir
set head [scan_dr_hw_jtag 400 -tdi [string repeat 0 100]]
if {[find_magic $head] < 0} { puts "ERROR: GPU not found on JTAG. IDs $ids, data: $head"; exit 1 }
puts "GPU FOUND"

set bits  [expr {230400 + 256 + 64}]
set zeros [string repeat 0 [expr {$bits / 4}]]
set s [socket 127.0.0.1 5050]
fconfigure $s -buffering full -buffersize 100000 -translation lf
while {1} {
    set data [scan_dr_hw_jtag $bits -tdi $zeros]
    # Closing the game window ends the loop
    if {[catch { puts $s $data; flush $s }]} { break }
}
puts "STOPPED"

# The GPU is still running and warm: read the chip's own temperature and
# voltage sensor. A problem here must not spoil the recording.
proc read_chip {} {
    close_hw_target
    open_hw_target
    set dev [lindex [get_hw_devices xc7z*] 0]
    current_hw_device $dev
    refresh_hw_device -quiet -update_hw_probes false $dev
    set m [lindex [get_hw_sysmons -of_objects $dev] 0]
    refresh_hw_sysmon $m
    # All zeros means the sensor gave no answer, so never report that
    if {[get_property VCCINT $m] < 0.5} { error "no answer from the sensor" }
    puts "CHIP temperature [get_property TEMPERATURE $m] C, VCCINT [get_property VCCINT $m] V, VCCAUX [get_property VCCAUX $m] V"
}
if {[catch read_chip why]} { puts "CHIP sensor not read: $why" }
