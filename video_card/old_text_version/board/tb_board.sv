// Simulates the whole board design with a pretend USB (JTAG) link: types keys,
// reads pictures in 4 parts, and compares them with what the monitor holds.
// The pretend link is faster than the real one, to keep the test short.
// It also writes chunks.txt, which viewer.ps1 -Demo can show.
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
    localparam WHOLE = 230720, SHORT = 320;
    reg clk = 0;
    reg [1:0] btn = 0;
    always #4 clk = !clk;
    board_top dut (.clk(clk), .btn(btn), .led0_g());

    reg [WHOLE-1:0] in, out;
    integer i, s, at, part, full, bad, total_bad, f, pictures, polls, parts;
    reg [2:0] copy [0:307199];
    reg [127:0] info;

    task pulse; begin #7 dut.bscan.tck = 1; #7 dut.bscan.tck = 0; end endtask
    // The ARM part of the chain delays everything by one bit
    task scan(input integer len, input delay); begin
        dut.bscan.sel = 1; dut.bscan.capture = 1; pulse; dut.bscan.capture = 0; dut.bscan.shift = 1;
        out = 0;
        for (i = 0; i < len; i = i + 1) begin
            dut.bscan.tdi = delay ? (i == 0 ? 1'b0 : in[i-1]) : in[i];
            #1 out[i] = dut.tdo; pulse;
        end
        dut.bscan.shift = 0; dut.bscan.update = 1; pulse; dut.bscan.update = 0;
        in = 0; at = -1;
        for (s = 0; s < 128; s = s + 1) if (at < 0 && out[s +: 32] == 32'h56494431) at = s;
        if (at < 0) begin $display("FAIL: marker not found"); $finish; end
        full = out[at + 32]; part = out[at + 33 +: 2]; info = out[at + 64 +: 128];
    end endtask

    task type_text(input [8*32-1:0] text); begin
        in = 0; in[31:0] = 32'h4B455953;
        for (i = 0; i < 32; i = i + 1) in[32 + 8*i +: 8] = text[8*(31-i) +: 8];
    end endtask

    task picture; begin
        parts = 0;
        while (parts < 4) begin
            polls = 0; full = 0;
            if (parts == 0) while (!full) begin scan(SHORT, 1); polls = polls + 1; #1000000; end
            if (parts == 0) for (i = 0; i < 307200; i = i + 1) copy[i] = dut.mon.mem[i];
            scan(WHOLE, parts[0]);
            if (!full || part != parts) begin $display("FAIL: part %0d arrived instead of %0d", part, parts); $finish; end
            bad = 0;
            for (i = 0; i < 76800; i = i + 1)
                if (out[at + 192 + 3*i +: 3] !== copy[part * 76800 + i]) bad = bad + 1;
            total_bad = total_bad + bad;
            // Spare bits after the last pixel are unknown in simulation
            for (i = at + 192 + 230400; i < WHOLE; i = i + 1) out[i] = 0;
            $fwrite(f, "%h\n", out);
            parts = parts + 1;
        end
        pictures = pictures + 1;
        $display("picture %0d: line %0d, hsync %0d, lines %0d, vsync %0d, signal errors %0d, frame %0d, wrong pixels %0d",
            pictures, info[15:0], info[31:16], info[47:32], info[63:48], info[95:64], info[127:96], total_bad);
    end endtask

    // Is this text on the screen, starting at this memory cell?
    function on_screen(input [8*32-1:0] text, input integer len, input integer cell0);
        integer q;
        begin
            on_screen = 1;
            for (q = 0; q < len; q = q + 1)
                if (dut.card.text[cell0 + q][6:0] != text[8*(31-q) +: 7]) on_screen = 0;
        end
    endfunction

    reg [8*32-1:0] first, second;
    reg typed;
    initial begin
        in = 0; total_bad = 0; pictures = 0; f = $fopen("chunks.txt", "w");
        first  = {"Typed on the laptop!", 8'd10, 88'd0};
        second = {8'd22, "second line", 160'd0};
        #2000;
        type_text(first);  scan(SHORT, 0);
        #200000 type_text(second); scan(SHORT, 1);
        #200000 typed = on_screen(first, 20, 480) && on_screen({"second line", 168'd0}, 11, 560);
        picture; picture;
        $fclose(f);
        if (total_bad == 0 && typed && info[63:0] == {16'd2, 16'd525, 16'd96, 16'd800} && info[95:64] == 0)
            $display("PASS: %0d pictures over USB, typed text arrived", pictures);
        else $display("FAIL: %0d wrong pixels, typed text ok = %0d", total_bad, typed);
        $finish;
    end
endmodule
