// Checks the video card through its real outputs only: hsync, vsync, colours.
// The test monitor catches pictures, and every pixel is compared with a
// picture drawn by ordinary software. TEST picks the keys and buttons used.
`timescale 1ns/1ps
module tb;
    parameter TEST = "typing";
    parameter PICTURE = "typing.ppm";
    parameter SEED = 1;

    reg clk = 0, rst = 1, key_valid = 0, again = 0;
    reg [1:0] btn = 0;
    reg [7:0] key = 0;
    wire key_ready, hsync, vsync, full;
    wire [2:0] rgb;
    wire [15:0] line_len, line_count, hs_width, vs_width;
    wire [31:0] errors, frames;
    always #20 clk = !clk;

    video_card dut (.clk(clk), .rst(rst), .btn(btn), .key(key), .key_valid(key_valid),
        .key_ready(key_ready), .hsync(hsync), .vsync(vsync), .rgb(rgb));
    monitor mon (.clk(clk), .rst(rst), .hsync(hsync), .vsync(vsync), .rgb(rgb), .again(again),
        .full(full), .line_len(line_len), .line_count(line_count), .hs_width(hs_width),
        .vs_width(vs_width), .errors(errors), .frames(frames), .rclk(clk), .raddr(19'd0), .rdata());

    // ---------------- software model ----------------
    reg [7:0] font [0:2047];
    reg [2:0] art [0:1023];
    reg [9:0] start_screen [0:2399];
    integer ch [0:29][0:79], ink [0:29][0:79];
    integer col, row, colour, sprites_on, bars_on, blink;
    integer sx [0:7], sy [0:7], sr [0:7], sd [0:7];
    integer i, j, k, bad, total_bad, pictures, f, seed, w;

    task scroll; begin
        for (i = 0; i < 29; i = i + 1) for (j = 0; j < 80; j = j + 1) begin
            ch[i][j] = ch[i+1][j]; ink[i][j] = ink[i+1][j];
        end
        for (j = 0; j < 80; j = j + 1) begin ch[29][j] = 32; ink[29][j] = colour; end
    end endtask
    task newline; begin col = 0; if (row < 29) row = row + 1; else scroll; end endtask

    task model_key(input integer c);
        if (c >= 32 && c < 127) begin
            ch[row][col] = c; ink[row][col] = colour;
            col = col + 1; if (col == 80) newline;
        end else case (c)
            8:  if (col > 0) begin col = col - 1; ch[row][col] = 32; ink[row][col] = colour; end
            10: newline;
            12: begin
                for (i = 0; i < 30; i = i + 1) for (j = 0; j < 80; j = j + 1) begin
                    ch[i][j] = 32; ink[i][j] = colour;
                end
                row = 0; col = 0;
            end
            14: sprites_on = !sprites_on;
            15: bars_on = !bars_on;
            17, 18, 19, 20, 21, 22, 23: colour = c - 16;
            default: ;
        endcase
    endtask

    // Moves p by step between 0 and max, and turns round at the ends
    task bounce(inout integer p, inout integer up, input integer step, input integer max); begin
        p = up ? p + step : p - step;
        if (p > max) begin p = max; up = 0; end
        if (p < 0)   begin p = 0;   up = 1; end
    end endtask

    task model_frame; begin
        blink = (blink + 1) % 32;
        if (btn == 1) sx[0] = (sx[0] + 4 > 608) ? 608 : sx[0] + 4;
        if (btn == 2) sx[0] = (sx[0] < 4) ? 0 : sx[0] - 4;
        for (k = 1; k < 8; k = k + 1) begin
            bounce(sx[k], sr[k], 1 + k % 3, 608);
            bounce(sy[k], sd[k], 1 + k % 2, 448);
        end
    end endtask

    function [2:0] model_pixel(input integer x, input integer y);
        integer n, on, c;
        begin
            c = ch[y / 16][x / 8];
            on = (font[c * 16 + y % 16] >> (7 - x % 8)) & 1;
            if (y / 16 == row && x / 8 == col && blink >= 16) on = !on;
            model_pixel = on ? ink[y / 16][x / 8] : 0;
            if (sprites_on) for (n = 7; n >= 0; n = n - 1)
                if (x >= sx[n] && x < sx[n] + 32 && y >= sy[n] && y < sy[n] + 32)
                    if (art[(n % 4) * 256 + ((y - sy[n]) / 2) * 16 + (x - sx[n]) / 2] != 0)
                        model_pixel = art[(n % 4) * 256 + ((y - sy[n]) / 2) * 16 + (x - sx[n]) / 2];
            if (bars_on) model_pixel = 7 - x / 80;
        end
    endfunction

    // The card moves its sprites just before every vsync pulse
    always @(negedge vsync) if (!rst) model_frame;

    // ---------------- typing ----------------
    task press(input integer c); begin
        @(negedge clk); while (!key_ready) @(negedge clk);
        key = c; key_valid = 1; @(negedge clk); key_valid = 0;
        repeat (3) @(negedge clk);
        model_key(c);
    end endtask
    task say(input [8*60-1:0] s);
        for (w = 59; w >= 0; w = w - 1) if (s[8*w +: 8] != 0) press(s[8*w +: 8]);
    endtask

    // Keys are pressed while the monitor holds a picture, then it catches a new one
    task check; begin
        @(negedge clk); while (!key_ready) @(negedge clk);
        repeat (4) @(negedge clk);
        again = 1; @(negedge clk); again = 0;
        compare;
    end endtask
    task compare; begin
        @(posedge full); #1; bad = 0;
        for (i = 0; i < 480; i = i + 1) for (j = 0; j < 640; j = j + 1)
            if (mon.mem[i * 640 + j] !== model_pixel(j, i)) begin
                if (bad == 0) $display("  picture %0d: first wrong pixel at %0d,%0d is %0d, should be %0d",
                    pictures, j, i, mon.mem[i * 640 + j], model_pixel(j, i));
                bad = bad + 1;
            end
        total_bad = total_bad + bad; pictures = pictures + 1;
    end endtask

    initial begin
        $readmemh("font.hex", font); $readmemh("sprites.hex", art); $readmemh("screen.hex", start_screen);
        for (i = 0; i < 30; i = i + 1) for (j = 0; j < 80; j = j + 1) begin
            ch[i][j] = start_screen[i * 80 + j] % 128; ink[i][j] = start_screen[i * 80 + j] / 128;
        end
        col = 0; row = 6; colour = 7; sprites_on = 1; bars_on = 0; blink = 0; seed = SEED;
        for (k = 0; k < 8; k = k + 1) begin
            sx[k] = 40 + k * 70; sy[k] = 60 + k * 45; sr[k] = k % 2; sd[k] = (k / 2) % 2;
        end
        sx[0] = 304; sy[0] = 440; total_bad = 0; pictures = 0;
        repeat (5) @(negedge clk); rst = 0;
        compare;                                             // the start screen

        // Buttons change only just after a picture, before the card moves its sprites
        if (TEST == "typing") begin
            btn = 1; say("Hello! My FPGA is a video card.");
            press(10); press(19); say("ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz"); check;
            btn = 2; press(10); press(22); say("0123456789 !\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"); check;
        end else if (TEST == "editing") begin
            say("mistake"); repeat (5) press(8); check;
            press(10); repeat (9) press(8); repeat (85) press("x"); check;       // longer than one row
        end else if (TEST == "scroll") begin
            for (f = 0; f < 45; f = f + 1) begin
                press(17 + f % 7); say("line "); press(48 + f / 10); press(48 + f % 10); press(10);
                if (f == 30 || f == 44) check;
            end
            repeat (85) press("y"); press(12); say("clean"); check;
        end else if (TEST == "modes") begin
            press(14); check; press(15); check; press(15); press(14); btn = 3; check;
        end else begin                                       // random keys and buttons
            for (f = 0; f < 3; f = f + 1) begin
                btn = $random(seed);
                repeat (250) case ($unsigned($random(seed)) % 12)
                    0, 1:    press(10);
                    2:       press(8);
                    3:       press(17 + $unsigned($random(seed)) % 7);
                    4:       if ($unsigned($random(seed)) % 40 == 0) press(12);
                    5:       press($unsigned($random(seed)) % 8 == 0 ? 14 : 200);
                    default: press(32 + $unsigned($random(seed)) % 95);
                endcase
                check;
            end
        end
        f = $fopen(PICTURE, "w"); $fwrite(f, "P3\n640 480\n1\n");
        for (i = 0; i < 307200; i = i + 1)
            $fwrite(f, "%0d %0d %0d\n", mon.mem[i][2], mon.mem[i][1], mon.mem[i][0]);
        $fclose(f);
        $display("signal: line %0d clocks, hsync %0d, picture %0d lines, vsync %0d lines, errors %0d",
            line_len, hs_width, line_count, vs_width, errors);
        if (total_bad == 0 && errors == 0 && line_len == 800 && hs_width == 96 && line_count == 525 && vs_width == 2)
            $display("PASS: %0d pictures, every pixel correct", pictures);
        else $display("FAIL: %0d wrong pixels, %0d signal errors", total_bad, errors);
        $finish;
    end
    initial begin #2000000000; $display("FAIL: took too long"); $finish; end
endmodule
