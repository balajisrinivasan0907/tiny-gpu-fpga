# Pins from Digilent's Cora-Z7-10 and Cora-Z7-07S master XDC files
set_property -dict { PACKAGE_PIN H16 IOSTANDARD LVCMOS33 } [get_ports { clk }]
create_clock -name sys_clk_pin -period 8.00 -waveform {0 4} [get_ports { clk }]
set_property -dict { PACKAGE_PIN D20 IOSTANDARD LVCMOS33 } [get_ports { btn[0] }]
set_property -dict { PACKAGE_PIN D19 IOSTANDARD LVCMOS33 } [get_ports { btn[1] }]
set_property -dict { PACKAGE_PIN G17 IOSTANDARD LVCMOS33 } [get_ports { led0_g }]

# JTAG clock, up to 33 MHz. It is unrelated to the board clock.
create_clock -name jtag_clk -period 30.0 [get_pins bscan/TCK]
set_clock_groups -asynchronous -group [get_clocks jtag_clk] -group [get_clocks -include_generated_clocks sys_clk_pin]

set_false_path -from [get_ports { btn[*] }]
set_false_path -to [get_ports { led0_g }]
