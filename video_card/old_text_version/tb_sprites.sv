// Fast test of the sprite movement: 20,000 pictures' worth of steps, walls included
`timescale 1ns/1ps
module tb_sprites;
    reg clk = 0, rst = 1;
    reg [1:0] btn = 0;
    always #20 clk = !clk;
    sprites dut (.clk(clk), .rst(rst), .tick(1'b1), .btn(btn), .x(10'd0), .y(10'd0), .color());

    wire [9:0] px [0:7], py [0:7];
    genvar g;
    generate for (g = 0; g < 8; g = g + 1) begin : see
        assign px[g] = dut.s[g].px; assign py[g] = dut.s[g].py;
    end endgenerate

    integer sx [0:7], sy [0:7], sr [0:7], sd [0:7];
    integer n, k, bad = 0, walls = 0, seed = 5;
    task bounce(inout integer p, inout integer up, input integer step, input integer max); begin
        p = up ? p + step : p - step;
        if (p > max) begin p = max; up = 0; walls = walls + 1; end
        if (p < 0)   begin p = 0;   up = 1; walls = walls + 1; end
    end endtask

    initial begin
        for (k = 0; k < 8; k = k + 1) begin
            sx[k] = 40 + k * 70; sy[k] = 60 + k * 45; sr[k] = k % 2; sd[k] = (k / 2) % 2;
        end
        sx[0] = 304; sy[0] = 440;
        repeat (3) @(negedge clk); rst = 0;
        for (n = 0; n < 20000; n = n + 1) begin
            if (n % 100 == 0) btn = $random(seed);
            @(negedge clk);
            if (btn == 1) sx[0] = (sx[0] + 4 > 608) ? 608 : sx[0] + 4;
            if (btn == 2) sx[0] = (sx[0] < 4) ? 0 : sx[0] - 4;
            for (k = 1; k < 8; k = k + 1) begin
                bounce(sx[k], sr[k], 1 + k % 3, 608); bounce(sy[k], sd[k], 1 + k % 2, 448);
            end
            for (k = 0; k < 8; k = k + 1) if (px[k] !== sx[k] || py[k] !== sy[k]) begin
                if (bad == 0) $display("  step %0d, sprite %0d is at %0d,%0d, should be %0d,%0d", n, k, px[k], py[k], sx[k], sy[k]);
                bad = bad + 1;
            end
        end
        if (bad == 0 && walls > 100) $display("PASS: 20000 steps, %0d bounces, every position correct", walls);
        else $display("FAIL: %0d wrong positions, %0d bounces", bad, walls);
        $finish;
    end
endmodule
