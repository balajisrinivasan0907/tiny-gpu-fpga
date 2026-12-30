# Programs the board, then carries pictures to viewer.ps1 and new pictures back.
# Start viewer.ps1 first.
set here [file dirname [file normalize [info script]]]
open_hw_manager
connect_hw_server
open_hw_target
set dev [lindex [get_hw_devices xc7z007s*] 0]
if {$dev eq ""} { puts "ERROR: no Cora Z7-07S chip found on USB"; exit 1 }
current_hw_device $dev
set_property PROGRAM.FILE $here/vivado_07s/video_card.runs/impl_1/board_top.bit $dev
program_hw_devices $dev
close_hw_target
open_hw_target -jtag_mode on

# The chain has two parts: the ARM (4-bit instruction, 1111 = skip) and the
# FPGA (6-bit instruction, 000010 = USER1). Their order is never guessed:
# after a reset both parts send their ID, which only reads from the chip.
run_state_hw_jtag RESET
run_state_hw_jtag IDLE
set ids [string tolower [string trim [scan_dr_hw_jtag 64 -tdi [string repeat 0 16]]]]
if {[regexp {^4ba00477.37..093$} $ids]} {
    set ir 3c2
} elseif {[regexp {^.37..0934ba00477$} $ids]} {
    set ir 02f
} else {
    puts "ERROR: unexpected chip IDs '$ids'. Stopped without sending any command."
    exit 1
}
scan_ir_hw_jtag 10 -tdi $ir

# One transfer. "load" is a new picture as hex digits, or nothing.
proc transfer {bits load} {
    return [string trim [scan_dr_hw_jtag $bits -tdi [string repeat 0 [expr {$bits / 4 - [string length $load]}]]$load]]
}
# Can a new picture be sent? -1 = no video card found, 0 = not yet, 1 = yes
proc card_ready {hex} {
    set bits ""
    foreach c [split $hex ""] { append bits [format %04b 0x$c] }
    set at [string first 01010110010010010100010000110100 $bits]
    if {$at < 2} { return -1 }
    # The two bits after the marker: busy, and a complete picture is there
    return [expr {[string range $bits [expr {$at - 2}] [expr {$at - 1}]] eq "01"}]
}
set short 192
set whole 45376
if {[card_ready [transfer $short ""]] < 0} { puts "ERROR: video card not found on JTAG. IDs $ids"; exit 1 }
puts "VIDEO CARD FOUND"

set s [socket 127.0.0.1 5052]
fconfigure $s -buffering full -buffersize 100000 -translation lf
set load ""
while {1} {
    set tries 0
    # If the board is unplugged, stop here. The window stays open and keeps its results
    if {[catch {
        while {[card_ready [transfer $short ""]] != 1} { if {[incr tries] > 2000} { error "no answer" } }
        set data [transfer $whole $load]
    } why]} { puts "BOARD DISCONNECTED: $why"; close $s; break }
    # The window answers every picture with the next one to show, or an empty
    # line. Closing the window ends the loop.
    if {[catch { puts $s $data; flush $s; set n [gets $s load] }] || $n < 0} { break }
}
puts "STOPPED"

# The card is still running and warm: read the chip's own temperature and
# voltage sensor. A problem here must not spoil the recording.
proc read_chip {} {
    close_hw_target
    open_hw_target
    set dev [lindex [get_hw_devices xc7z007s*] 0]
    current_hw_device $dev
    refresh_hw_device -quiet -update_hw_probes false $dev
    set m [lindex [get_hw_sysmons -of_objects $dev] 0]
    refresh_hw_sysmon $m
    if {[get_property VCCINT $m] < 0.5} { error "no answer from the sensor" }
    puts "CHIP temperature [get_property TEMPERATURE $m] C, VCCINT [get_property VCCINT $m] V, VCCAUX [get_property VCCAUX $m] V"
}
if {[catch read_chip why]} { puts "CHIP sensor not read: $why" }
