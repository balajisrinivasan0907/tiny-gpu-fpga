# vivado -mode batch -source build.tcl -tclargs 10 dodge      (Cora Z7-10)
# vivado -mode batch -source build.tcl -tclargs 07s dodge     (Cora Z7-07S)
# The second word is the program to run: racer, space, storm, dodge or cube
set board   [string tolower [lindex $argv 0]]
set program [lindex $argv 1]
if {$program eq ""} { set program dodge }
switch $board {
    10      { set part xc7z010clg400-1 }
    07s     { set part xc7z007sclg400-1 }
    default { puts "ERROR: give the board version, 10 or 07s"; exit 1 }
}
set here [file dirname [file normalize [info script]]]
set gpu  [file dirname $here]
if {![file exists $gpu/$program.hex]} { puts "ERROR: $program.hex not found, run test.ps1 first"; exit 1 }

create_project -force tiny_gpu $here/vivado_${program}_$board -part $part
add_files [list $gpu/tiny_gpu.sv $here/board_top.sv $gpu/$program.hex]
set_property file_type {Memory Initialization Files} [get_files $program.hex]
add_files -fileset constrs_1 $here/cora_z7.xdc
set_property top board_top [current_fileset]
set_property generic "PROGRAM=$program.hex" [current_fileset]
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { puts "ERROR: build failed"; exit 1 }

open_run impl_1
report_utilization -hierarchical -file $here/utilization_${program}_$board.txt
report_timing_summary -file $here/timing_${program}_$board.txt
report_power -file $here/power_${program}_$board.txt
set wns [get_property SLACK [get_timing_paths -setup]]
set whs [get_property SLACK [get_timing_paths -hold]]
set gpu_slack [get_property SLACK [get_timing_paths -setup -to [get_clocks -of_objects [get_pins buf50/O]]]]
puts "Setup slack $wns ns, hold slack $whs ns"
puts "GPU clock: 50 MHz used, about [format %.1f [expr {1000.0 / (20.0 - $gpu_slack)}]] MHz possible"
if {$wns < 0 || $whs < 0} { puts "ERROR: timing not met"; exit 1 }
puts "BUILD OK"
