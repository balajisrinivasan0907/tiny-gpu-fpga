// Simulates the whole board design with a pretend USB (JTAG) link, playing a
// video of random pictures. Every picture that comes back must be exactly the
// picture its number says: old and new dots may never be mixed.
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
    parameter HALF = 30, DELAY = 0;            // half a USB clock in ns, and the ARM's extra bit
    localparam WHOLE = 45376, SHORT = 192, DOTS = 7500, PICTURES = 8;
    reg button = 0;
    board_top #(.DEBOUNCE(10)) dut (.clk(1'b0), .btn0(button), .led0_g());     // the pretend MMCM makes the 10 MHz itself

    reg [7:0] chip [0:32767];
    reg [5:0] sent [0:PICTURES][0:DOTS-1];     // number 0 is the built-in picture
    reg in [0:WHOLE-1];
    reg out [0:WHOLE-1];
    integer i, k, s, q, at, have, busy, bad = 0, seed = HALF, place, back = 0, last_number = -1, order = 0, wrong = 0, polls, presses, clicks = 0;
    reg [31:0]  w;
    reg [159:0] info;
    reg [5:0]   got;

    // Counts and pulses, checked against the numbers in the schematics
    always @(negedge dut.clk10) if (!dut.rst) begin
        if (dut.card.h > 263 || dut.card.v > 627) wrong = wrong + 1;
        if (dut.card.HSYNC    !== !(dut.card.h >= 210 && dut.card.h < 242)) wrong = wrong + 1;
        if (dut.card.HBLANK_n !== (dut.card.h < 200)) wrong = wrong + 1;
        if (dut.card.VSYNC    !== !(dut.card.v >= 601 && dut.card.v < 605)) wrong = wrong + 1;
        if (dut.card.VBLANK_n !== (dut.card.v < 600)) wrong = wrong + 1;
    end

    task pulse; begin #(HALF) dut.bscan.tck = 1; #(HALF) dut.bscan.tck = 0; end endtask
    task scan(input integer len); begin
        dut.bscan.sel = 1; dut.bscan.capture = 1; pulse; dut.bscan.capture = 0; dut.bscan.shift = 1;
        for (i = 0; i < len; i = i + 1) begin
            dut.bscan.tdi = (i < DELAY) ? 1'b0 : in[i - DELAY];
            #1 out[i] = dut.tdo; pulse;
        end
        dut.bscan.shift = 0; dut.bscan.update = 1; pulse; dut.bscan.update = 0;
        for (i = 0; i < WHOLE; i = i + 1) in[i] = 0;
        w = 0; at = -1;
        for (s = 0; s < 128; s = s + 1) begin
            w = {out[s], w[31:1]};
            if (at < 0 && w == 32'h56494434) at = s - 31;
        end
        if (at < 0) begin $display("FAIL: marker not found"); $finish; end
        have = out[at + 32]; busy = out[at + 33];
        presses = {out[at + 37], out[at + 36], out[at + 35], out[at + 34]};
    end endtask
    task put(input [31:0] value, input integer len);
        for (k = 0; k < len; k = k + 1) begin in[place] = value[k]; place = place + 1; end
    endtask
    task prepare(input integer number, input integer keep); begin
        place = 0; put(32'h4C4F4144, 32); put(number, 32);
        for (i = 0; i < DOTS; i = i + 1) begin
            got = $random(seed); if (keep) sent[number][i] = got; put(got, 6);
        end
    end endtask
    // A whole transfer; the picture that comes back is checked
    task swap; begin
        scan(WHOLE);
        if (have) begin
            for (i = 0; i < 160; i = i + 1) info[i] = out[at + 64 + i];
            if (info[143:128] > PICTURES) begin $display("FAIL: picture number %0d", info[143:128]); $finish; end
            for (i = 0; i < DOTS; i = i + 1) begin
                for (k = 0; k < 6; k = k + 1) got[k] = out[at + 256 + 6 * i + k];
                if (got !== sent[info[143:128]][i]) bad = bad + 1;
            end
            if ($signed({16'd0, info[143:128]}) < last_number) order = order + 1;
            if (info[143:128] != last_number) back = back + 1;
            last_number = info[143:128];
            if (info[159:144] != 0) wrong = wrong + 1;                  // uneven dots
            if (info[63:0] != {16'd4, 16'd628, 16'd32, 16'd264} || info[95:64] != 0) wrong = wrong + 1;
        end
    end endtask
    task wait_ready; begin
        busy = 1; polls = 0;
        while (busy) begin scan(SHORT); polls = polls + 1; if (polls > 1000) begin $display("FAIL: stays busy"); $finish; end #200000; end
    end endtask

    // One press of a bouncing button, 20 times so that the 4-bit count also wraps
    task press; begin
        for (k = 0; k < 5; k = k + 1) begin button = 1; #7000; button = 0; #5000; end
        button = 1; #300000; scan(SHORT); if (presses != (q + 1) % 16) clicks = clicks + 1;
        for (k = 0; k < 5; k = k + 1) begin button = 0; #7000; button = 1; #5000; end
        button = 0; #300000; scan(SHORT); if (presses != (q + 1) % 16) clicks = clicks + 1;
    end endtask

    initial begin
        for (i = 0; i < WHOLE; i = i + 1) in[i] = 0;
        $readmemh("eeprom.hex", chip);
        for (i = 0; i < DOTS; i = i + 1) sent[0][i] = chip[(i / 100) * 128 + i % 100][5:0];
        #5000;
        have = 0; while (!have) begin scan(SHORT); #1000000; end
        swap;                                                           // the built-in picture
        for (q = 0; q < 20; q = q + 1) press;
        for (q = 1; q <= PICTURES; q = q + 1) begin
            wait_ready; prepare(q, 1); swap;
            // A picture sent too early must be ignored, not mixed in
            if (q == 3) begin prepare(q, 0); swap; end
        end
        wait_ready; #34000000; swap;                                    // the last one is on the screen now
        if (clicks != 0) $display("FAIL: button counted wrongly %0d times", clicks);
        else if (bad == 0 && wrong == 0 && order == 0 && last_number == PICTURES && back >= PICTURES / 2)
            $display("PASS: %0d different pictures came back, every dot correct, none mixed, button OK", back);
        else $display("FAIL: %0d wrong dots, %0d signal faults, %0d out of order, last picture %0d, %0d came back", bad, wrong, order, last_number, back);
        $finish;
    end
    initial begin #900000000; $display("FAIL: took too long"); $finish; end
endmodule
