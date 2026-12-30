// Checks the video card through its real outputs only: hsync, vsync, colours.
// First the built-in picture, then a random one loaded while the card is running.
// Every one of the 307,200 pixels is compared.
`timescale 1ns/1ps
module tb;
    parameter SEED = 1;
    reg clk = 0, load_clk = 0, rst = 1, again = 0, dot_we = 0, colour_we = 0;
    reg [18:0] load_addr = 0;
    reg [11:0] load_data = 0;
    wire hsync, vsync, full;
    wire [11:0] rgb;
    wire [15:0] line_len, line_count, hs_width, vs_width;
    wire [31:0] errors, frames;
    always #20 clk = !clk;
    always #7 load_clk = !load_clk;

    video_card dut (.clk(clk), .rst(rst), .load_clk(load_clk), .dot_we(dot_we), .colour_we(colour_we),
        .load_addr(load_addr), .load_data(load_data), .hsync(hsync), .vsync(vsync), .rgb(rgb));
    monitor #(.LINES(480)) mon (.clk(clk), .rst(rst), .hsync(hsync), .vsync(vsync), .rgb(rgb),
        .strip(5'd0), .again(again), .full(full), .line_len(line_len), .line_count(line_count),
        .hs_width(hs_width), .vs_width(vs_width), .errors(errors), .frames(frames),
        .rclk(clk), .raddr(19'd0), .rdata());

    reg [3:0]  dots [0:307199];
    reg [11:0] colours [0:1023];
    integer i, x, y, bad, total_bad = 0, seed;
    reg [11:0] want;

    task compare; begin
        @(posedge full); #1; bad = 0;
        for (y = 0; y < 480; y = y + 1) for (x = 0; x < 640; x = x + 1) begin
            want = colours[(y / 8) * 16 + dots[y * 640 + x]];
            if (mon.mem[y * 640 + x] !== want) begin
                if (bad == 0) $display("  first wrong pixel at %0d,%0d is %h, should be %h", x, y, mon.mem[y * 640 + x], want);
                bad = bad + 1;
            end
        end
        total_bad = total_bad + bad;
    end endtask

    initial begin
        seed = SEED;
        $readmemh("picture.hex", dots); $readmemh("palette.hex", colours);
        repeat (5) @(negedge clk); rst = 0;
        compare;
        for (i = 0; i < 960; i = i + 1) begin
            colours[i] = $random(seed);
            @(negedge load_clk); colour_we = 1; load_addr = i; load_data = colours[i];
        end
        for (i = 0; i < 307200; i = i + 1) begin
            dots[i] = $random(seed);
            @(negedge load_clk); colour_we = 0; dot_we = 1; load_addr = i; load_data = dots[i];
        end
        @(negedge load_clk); dot_we = 0;
        @(negedge clk); again = 1; @(negedge clk); again = 0;
        compare;
        $display("signal: line %0d clocks, hsync %0d, picture %0d lines, vsync %0d lines, errors %0d",
            line_len, hs_width, line_count, vs_width, errors);
        if (total_bad == 0 && errors == 0 && line_len == 800 && hs_width == 96 && line_count == 525 && vs_width == 2)
            $display("PASS: 2 pictures, every pixel correct");
        else $display("FAIL: %0d wrong pixels, %0d signal errors", total_bad, errors);
        $finish;
    end
endmodule
