# vivado -mode batch -source build.tcl      builds the upload file for the Cora Z7-07S
set here [file dirname [file normalize [info script]]]
set card [file dirname $here]
create_project -force video_card $here/vivado_07s -part xc7z007sclg400-1
add_files [list $card/video_card.sv $card/monitor.sv $here/board_top.sv $card/font.hex $card/sprites.hex $card/screen.hex]
set_property file_type {Memory Initialization Files} [get_files *.hex]
add_files -fileset constrs_1 $here/cora_z7.xdc
set_property top board_top [current_fileset]
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { puts "ERROR: build failed"; exit 1 }

open_run impl_1
report_utilization -hierarchical -file $here/utilization.txt
report_utilization -file $here/utilization_total.txt
report_timing_summary -file $here/timing.txt
report_power -file $here/power.txt
report_io -file $here/pins.txt
report_drc -file $here/drc.txt
report_cdc -file $here/cdc.txt
set wns [get_property SLACK [get_timing_paths -setup]]
set whs [get_property SLACK [get_timing_paths -hold]]
set slack [get_property SLACK [get_timing_paths -setup -to [get_clocks -of_objects [get_pins buf25/O]]]]
puts "Setup slack $wns ns, hold slack $whs ns"
puts "Pixel clock: 25 MHz used, about [format %.1f [expr {1000.0 / (40.0 - $slack)}]] MHz possible"
if {$wns < 0 || $whs < 0} { puts "ERROR: timing not met"; exit 1 }
puts "BUILD OK"
