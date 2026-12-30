// Simulates the whole board design with a pretend USB (JTAG) link. It reads the
// whole picture back from the test monitor and compares every sample.
// LOAD = 0: the built-in picture.  LOAD = 1: a random one sent over USB first.
`timescale 1ns/1ps
module MMCME2_BASE #(parameter CLKIN1_PERIOD = 0, CLKFBOUT_MULT_F = 0, CLKOUT0_DIVIDE_F = 0)
    (input CLKIN1, CLKFBIN, RST, PWRDWN, output CLKFBOUT, output reg CLKOUT0, output reg LOCKED);
    assign CLKFBOUT = CLKIN1;
    initial begin CLKOUT0 = 0; LOCKED = 0; #500 LOCKED = 1; end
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
    parameter LOAD = 0;
    localparam WHOLE = 144320, SHORT = 320, DOTS = 24000;
    board_top dut (.clk(1'b0), .led0_g());     // the pretend MMCM makes the 10 MHz itself

    reg [7:0] chip [0:32767];                  // what the memory chip should hold
    reg in [0:WHOLE-1];
    reg out [0:WHOLE-1];
    integer i, k, s, q, x, y, at, full, part, bad = 0, seed = 7, place;
    reg [31:0]  w;
    reg [127:0] info;
    reg [5:0]   got;

    // hsync count, vsync count and pulses, checked against the numbers in the schematics
    integer wrong = 0;
    always @(negedge dut.clk10) if (!dut.rst) begin
        if (dut.card.h > 263 || dut.card.v > 627) wrong = wrong + 1;
        if (dut.card.HSYNC    !== !(dut.card.h >= 210 && dut.card.h < 242)) wrong = wrong + 1;
        if (dut.card.HBLANK_n !== (dut.card.h < 200)) wrong = wrong + 1;
        if (dut.card.VSYNC    !== !(dut.card.v >= 601 && dut.card.v < 605)) wrong = wrong + 1;
        if (dut.card.VBLANK_n !== (dut.card.v < 600)) wrong = wrong + 1;
    end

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
            if (at < 0 && w == 32'h56494433) at = s - 31;
        end
        if (at < 0) begin $display("FAIL: marker not found"); $finish; end
        full = out[at + 32]; part = out[at + 33] + 2 * out[at + 34] + 4 * out[at + 35];
        for (i = 0; i < 128; i = i + 1) info[i] = out[at + 64 + i];
    end endtask
    task put(input [31:0] value, input integer len);
        for (k = 0; k < len; k = k + 1) begin in[place] = value[k]; place = place + 1; end
    endtask

    initial begin
        for (i = 0; i < WHOLE; i = i + 1) in[i] = 0;
        $readmemh("eeprom.hex", chip);
        #5000;
        if (LOAD) begin
            place = 0; put(32'h4C4F4144, 32); put(0, 32); put(9600, 32);
            for (i = 0; i < 9600; i = i + 1) begin chip[i] = $random(seed); put(chip[i], 8); end
            scan(77056, 1);
        end
        for (q = 0; q < 6; q = q + 1) begin            // 5 parts, then the first of the next picture
            full = 0; while (!full) begin scan(SHORT, q % 2); #300000; end
            scan(WHOLE, q % 2);
            if (!full || part != q % 5) begin $display("FAIL: part %0d arrived instead of %0d", part, q % 5); $finish; end
            for (i = 0; i < DOTS; i = i + 1) begin
                y = (part * DOTS + i) / 200; x = i % 200;
                for (k = 0; k < 6; k = k + 1) got[k] = out[at + 192 + 6 * i + k];
                if (got !== chip[(y / 8) * 128 + x / 2][5:0]) bad = bad + 1;
            end
        end
        if (bad == 0 && wrong == 0 && info[63:0] == {16'd4, 16'd628, 16'd32, 16'd264} && info[95:64] == 0)
            $display("PASS: row 264 clocks, HSYNC 32, picture 628 rows, VSYNC 4, all 120000 samples correct");
        else $display("FAIL: %0d wrong samples, %0d wrong counts, signal %0d %0d %0d %0d, errors %0d", bad, wrong, info[15:0], info[31:16], info[47:32], info[63:48], info[95:64]);
        $finish;
    end
    initial begin #900000000; $display("FAIL: took too long"); $finish; end
endmodule
