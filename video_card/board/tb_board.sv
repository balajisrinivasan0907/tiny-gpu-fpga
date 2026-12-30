// Simulates the whole board design with a pretend USB (JTAG) link: loads colours
// and dots, then reads two strips of the picture and compares every pixel.
// FIRST picks the strips, so several copies can share the work.
`timescale 1ns/1ps
module MMCME2_BASE #(parameter CLKIN1_PERIOD = 0, CLKFBOUT_MULT_F = 0, CLKOUT0_DIVIDE_F = 0)
    (input CLKIN1, CLKFBIN, RST, PWRDWN, output CLKFBOUT, output reg CLKOUT0, output reg LOCKED);
    assign CLKFBOUT = CLKIN1;
    initial begin CLKOUT0 = 0; LOCKED = 0; #200 LOCKED = 1; end
    always #(CLKIN1_PERIOD * CLKOUT0_DIVIDE_F / CLKFBOUT_MULT_F / 2) CLKOUT0 = !CLKOUT0;
endmodule
module BUFG (input I, output O); assign O = I; endmodule
module BSCANE2 #(parameter JTAG_CHAIN = 1)
    (output TCK, SEL, CAPTURE, SHIFT, UPDATE, RESET, TDI, TMS, DRCK, RUNTEST, input TDO);
    reg tck = 0, sel = 0, capture = 0, shift = 0, update = 0, tdi = 0;
    assign TCK = tck; assign SEL = sel; assign CAPTURE = capture; assign SHIFT = shift;
    assign UPDATE = update; assign RESET = 1'b0; assign TDI = tdi;
endmodule

module tb_board;
    parameter FIRST = 0;
    localparam WHOLE = 153920, SHORT = 320, DOTS = 12800, SECOND = (FIRST + 1) % 24;
    board_top dut (.clk(1'b0), .led0_g());     // the pretend MMCM makes the 25 MHz itself

    reg [3:0]  dots [0:307199];
    reg [11:0] colours [0:1023];
    reg in [0:WHOLE-1];
    reg out [0:WHOLE-1];
    integer i, k, s, at, full, strip, bad = 0, seed = FIRST + 1, place;
    reg [31:0]  w;
    reg [127:0] info;
    reg [11:0]  got, want;

    task pulse; begin #7 dut.bscan.tck = 1; #7 dut.bscan.tck = 0; end endtask
    // The ARM part of the chain can delay everything by one bit
    task scan(input integer len, input integer delay); begin
        dut.bscan.sel = 1; dut.bscan.capture = 1; pulse; dut.bscan.capture = 0; dut.bscan.shift = 1;
        for (i = 0; i < len; i = i + 1) begin
            dut.bscan.tdi = (i < delay) ? 1'b0 : in[i - delay];
            #1 out[i] = dut.tdo; pulse;
        end
        dut.bscan.shift = 0; dut.bscan.update = 1; pulse; dut.bscan.update = 0;
        for (i = 0; i < WHOLE; i = i + 1) in[i] = 0;
        w = 0; at = -1;
        for (s = 0; s < 128; s = s + 1) begin
            w = {out[s], w[31:1]};
            if (at < 0 && w == 32'h56494432) at = s - 31;
        end
        if (at < 0) begin $display("FAIL: marker not found"); $finish; end
        full = out[at + 32]; strip = 0;
        for (i = 0; i < 5; i = i + 1) strip = strip + (out[at + 33 + i] << i);
        for (i = 0; i < 128; i = i + 1) info[i] = out[at + 64 + i];
    end endtask

    task put(input [31:0] value, input integer len);
        for (k = 0; k < len; k = k + 1) begin in[place] = value[k]; place = place + 1; end
    endtask
    task put_dots(input integer number); begin
        place = 0; put(32'h4C4F4144, 32); put(number * DOTS, 32); put(DOTS, 32);
        for (i = 0; i < DOTS; i = i + 1) begin
            dots[number * DOTS + i] = $random(seed); put(dots[number * DOTS + i], 4);
        end
    end endtask

    task read_strip(input integer number, input integer delay); begin
        full = 0;
        while (!full) begin scan(SHORT, delay); #500000; end
        if (number == FIRST) put_dots(SECOND);     // new dots travel with the picture
        scan(WHOLE, delay);
        if (!full || strip != number) begin $display("FAIL: strip %0d arrived instead of %0d", strip, number); $finish; end
        for (i = 0; i < DOTS; i = i + 1) begin
            for (k = 0; k < 12; k = k + 1) got[k] = out[at + 192 + 12 * i + k];
            want = colours[((number * DOTS + i) / 5120) * 16 + dots[number * DOTS + i]];
            if (got !== want) bad = bad + 1;
        end
    end endtask

    initial begin
        for (i = 0; i < WHOLE; i = i + 1) in[i] = 0;
        dut.strip = FIRST;
        #2000;
        place = 0; put(32'h4C4F4144, 32); put(32'h80000000, 32); put(960, 32);
        for (i = 0; i < 960; i = i + 1) begin colours[i] = $random(seed); put(colours[i], 12); end
        scan(11776, 1);
        put_dots(FIRST); scan(51520, 0);
        read_strip(FIRST, 1); read_strip(SECOND, 0);
        if (bad == 0 && info[63:0] == {16'd2, 16'd525, 16'd96, 16'd800} && info[95:64] == 0)
            $display("PASS: strips %0d and %0d loaded and read over USB, every pixel correct", FIRST, SECOND);
        else $display("FAIL: %0d wrong pixels, signal %0d %0d %0d %0d, errors %0d", bad, info[15:0], info[31:16], info[47:32], info[63:48], info[95:64]);
        $finish;
    end
    initial begin #400000000; $display("FAIL: took too long"); $finish; end
endmodule
