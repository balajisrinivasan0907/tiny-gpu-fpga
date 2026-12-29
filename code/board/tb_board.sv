// Simulates the whole board: reads pictures through a model of the JTAG port
// and compares them with what the GPU actually drew in that frame.
`timescale 1ns/1ps
module MMCME2_BASE #(parameter real CLKIN1_PERIOD = 8.0, parameter real CLKFBOUT_MULT_F = 8.0,
                     parameter real CLKOUT0_DIVIDE_F = 20.0)
    (input CLKIN1, CLKFBIN, RST, PWRDWN, output CLKFBOUT, output reg CLKOUT0, output reg LOCKED);
    assign CLKFBOUT = CLKIN1;
    initial begin CLKOUT0 = 0; LOCKED = 0; #200 LOCKED = 1; end
    always #10 CLKOUT0 = ~CLKOUT0;
endmodule

module BUFG (input I, output O);
    assign O = I;
endmodule

module BSCANE2 #(parameter JTAG_CHAIN = 1)
    (output reg TCK, SEL, CAPTURE, SHIFT, UPDATE, RESET, output TDI, TMS, DRCK, RUNTEST, input TDO);
    initial begin TCK = 0; SEL = 0; CAPTURE = 0; SHIFT = 0; UPDATE = 0; RESET = 0; end
endmodule

module tb_board;
    parameter real HALF = 33.3;            // half a JTAG clock, 33.3 ns = 15 MHz
    parameter READS = 4;
    parameter OUT   = "scan.txt";
    localparam BITS = 230400 + 256 + 64;   // same as live.tcl

    reg [1:0] btn = 0;
    wire led;
    board_top #(.TICK_DIV(20000)) dut (.clk(1'b0), .btn(btn), .led0_g(led));

    // Remember the last 32 frames as drawn
    reg [2:0] seen [0:32*76800-1];
    integer i, seen_px [0:31];
    initial for (i = 0; i < 32; i = i + 1) seen_px[i] = 0;
    integer k, slot;
    always @(negedge dut.clk50) if (!dut.rst) begin
        slot = dut.frame % 32;
        if (dut.state == 3) begin
            for (k = 0; k < 76800; k = k + 1) seen[slot*76800 + k] = 0;
            seen_px[slot] = 0;
        end
        if (dut.plot) begin
            seen[slot*76800 + dut.y*320 + dut.x] = dut.color;
            seen_px[slot] = seen_px[slot] + 1;
        end
    end

    reg [BITS+1:0] got;
    task tick(input c, s, u);              // one JTAG clock
        begin
            dut.bscan.CAPTURE = c; dut.bscan.SHIFT = s; dut.bscan.UPDATE = u;
            #(HALF) dut.bscan.TCK = 1;
            #(HALF) dut.bscan.TCK = 0;
        end
    endtask

    integer f, r, j, p, bad, errors = 0, last = 0;
    reg [31:0] fr, dc, px, ins, cc;
    initial begin
        f = $fopen(OUT, "w");
        #10000000;                         // let a few frames finish
        dut.bscan.SEL = 1;
        for (r = 0; r < READS; r = r + 1) begin
            btn = r;
            tick(1, 0, 0);
            for (j = 0; j < BITS; j = j + 1) begin
                got[j] = dut.tdo;
                tick(0, 1, 0);
            end
            tick(0, 0, 1);
            repeat (20) tick(0, 0, 0);
            // The 64 spare bits after the picture are unknown here, 0 or 1 on a real chip
            $fwrite(f, "%h\n", {64'd0, got[BITS-65:0]});

            bad = 0;
            if (got[95:64] !== 32'h47505531) bad = bad + 1;
            fr = got[127:96]; dc = got[159:128]; px = got[191:160]; ins = got[223:192]; cc = got[255:224];
            if (px !== seen_px[fr % 32]) bad = bad + 1;
            if (fr <= last || dut.frame - fr > 30) bad = bad + 1;
            last = fr;
            for (p = 0; p < 76800; p = p + 1)
                if (got[256 + 3*p +: 3] !== seen[(fr % 32)*76800 + p]) bad = bad + 1;
            if (bad) errors = errors + 1;
            $display("read %0d: frame %0d, draw %0d clocks, %0d pixels, %0d instructions, clear %0d clocks, GPU now at frame %0d, %0d differences",
                     r, fr, dc, px, ins, cc, dut.frame, bad);
        end
        $fclose(f);
        $display("%0s: %0d pictures read back", errors ? "FAIL" : "PASS", READS);
        $finish;
    end
endmodule
