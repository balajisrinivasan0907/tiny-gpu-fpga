// Runs a program on the GPU and on a simple software model, and compares
// every picture, pixel count and register at each FRAME instruction.
`timescale 1ns/1ps
module tb;
    parameter PROGRAM = "cube.hex";
    parameter HTML    = "cube.html";
    parameter FRAMES  = 64;
    parameter RANDOM  = 0;         // 1 = random programs instead of PROGRAM
    parameter PLAYER  = 0;         // dodge: 1 = avoid, 2 = crash. racer: 3 = avoid, 4 = crash. space: 5 = shoot, 6 = crash. storm: 7
    parameter SEED    = 1;         // for random programs

    reg clk = 0, rst = 1;
    reg [1:0] btn = 0;
    wire plot, frame_done;
    wire [8:0] x;
    wire [7:0] y;
    wire [2:0] color;
    tiny_gpu #(.PROGRAM(PROGRAM)) dut (.clk(clk), .rst(rst), .frame_go(1'b1), .btn(btn),
        .plot(plot), .x(x), .y(y), .color(color), .frame_done(frame_done),
        .frame_wait(), .fetching());
    always #4 clk = ~clk;

    // ---------------- software model ----------------
    reg [31:0] prog [0:255];
    reg [2:0] want [0:76799], got [0:76799];
    integer m [0:15];
    integer mpc, mx, my, mcol, mcount;

    function integer s16(input integer v);
        s16 = ((v & 65535) ^ 32768) - 32768;
    endfunction
    function integer iabs(input integer v);
        iabs = (v < 0) ? -v : v;
    endfunction
    function integer msin(input integer t);
        msin = $rtoi($floor(256.0 * $sin((t & 63) * 3.14159265358979 / 32.0) + 0.5));
    endfunction
    task mplot(input integer px, input integer py);
        if (px >= 0 && px < 320 && py >= 0 && py < 240) begin
            want[py*320 + px] = mcol; mcount = mcount + 1;
        end
    endtask

    task model_frame;
        integer op, d, a, b, im, res, go, px, py, ex, ey, er, e2, i, j, steps;
        reg [31:0] w;
        begin
            go = 1; steps = 0;
            for (i = 0; i < 76800; i = i + 1) want[i] = 0;
            mcount = 0;
            while (go) begin
                w = prog[mpc];
                op = w[31:28]; d = w[27:24]; a = m[w[23:20]]; b = m[w[19:16]]; im = s16(w[15:0]);
                mpc = (mpc + 1) & 255;
                res = 0;
                case (op)
                    0:  go = 0;
                    1:  res = im;
                    2:  res = a + b;
                    3:  res = a - b;
                    4:  res = $rtoi($floor(a * 1.0 * b / 256.0));
                    5:  res = a + im;
                    6:  res = msin(a);
                    7:  res = btn & im & 3;
                    8:  mcol = im & 7;
                    9:  begin mx = a; my = b; end
                    10: begin
                        px = mx; py = my; ex = iabs(a - mx); ey = iabs(b - my); er = ex - ey;
                        mplot(px, py);
                        while (px != a || py != b) begin
                            e2 = 2 * er;
                            if (e2 > -ey) begin er = er - ey; px = px + ((a > mx) ? 1 : -1); end
                            if (e2 <  ex) begin er = er + ex; py = py + ((b > my) ? 1 : -1); end
                            mplot(px, py);
                        end
                        mx = a; my = b;
                    end
                    11: for (j = (b < my ? b : my); j <= (b < my ? my : b); j = j + 1)
                            for (i = (a < mx ? a : mx); i <= (a < mx ? mx : a); i = i + 1)
                                mplot(i, j);
                    12: mpc = im & 255;
                    13: if (a == b) mpc = im & 255;
                    14: if (a != b) mpc = im & 255;
                    15: if (a <  b) mpc = im & 255;
                endcase
                if (op >= 1 && op <= 7 && d != 0) m[d] = s16(res);
                steps = steps + 1;
                if (steps > 200000) begin $display("FAIL: program never reaches FRAME"); $finish; end
            end
        end
    endtask

    // ---------------- random programs ----------------
    integer seed = SEED;
    function integer rnd(input integer lo, input integer hi);
        rnd = lo + ($unsigned($random(seed)) % (hi - lo + 1));
    endfunction
    task random_program;
        integer n, k, t;
        begin
            n = 0;
            while (n < 246) begin
                k = rnd(1, 20);
                t = n + rnd(1, 4); if (t > 250) t = 250;
                // Results go to r0-r13. r14 and r15 only hold drawing positions.
                if (k <= 7)
                    prog[n] = {k[3:0], 4'(rnd(0,13)), 4'(rnd(0,15)), 4'(rnd(0,15)), 16'(rnd(0,65535))};
                else if (k == 8)  prog[n] = {4'd8, 12'd0, 16'(rnd(0,7))};
                else if (k <= 12) prog[n] = {4'(k + 3), 4'd0, 4'(rnd(0,3)), 4'(rnd(0,3)), 16'(t)};
                else if (k <= 15) begin
                    prog[n]     = {4'd1, 4'd14, 8'd0, 16'(rnd(-40, 360))};
                    prog[n + 1] = {4'd1, 4'd15, 8'd0, 16'(rnd(-40, 280))};
                    prog[n + 2] = {4'(k - 4), 4'd0, 4'd14, 4'd15, 16'd0};
                    n = n + 2;
                end else prog[n] = {4'd1, 4'(rnd(1,13)), 8'd0, 16'(rnd(-300, 300))};
                n = n + 1;
            end
            while (n < 250) begin prog[n] = 32'h20000000; n = n + 1; end
            prog[250] = 32'h00000000;              // FRAME
            prog[251] = 32'hC0000000;              // JMP 0
            for (n = 252; n < 256; n = n + 1) prog[n] = 0;
            for (n = 0; n < 256; n = n + 1) dut.imem[n] = prog[n];
        end
    endtask

    // ---------------- main test ----------------
    integer f, fs, instrs = 0, i, k, bad, frames = 0, errors = 0, count = 0, total = 0;
    integer best = 0, hits = 0, clocks = 0, worst = 0;
    task restart_model;
        begin
            for (i = 0; i < 16; i = i + 1) m[i] = 0;
            mpc = 0; mx = 0; my = 0; mcol = 7;
        end
    endtask

    initial begin
        for (i = 0; i < 76800; i = i + 1) got[i] = 0;
        if (!RANDOM) begin
            $readmemh(PROGRAM, prog);
            f = $fopen(HTML, "w");
            fs = $fopen({HTML, ".csv"}, "w");      // performance of each frame
            $fwrite(fs, "draw_clocks,pixels,instructions\n");
            $fwrite(f, "<canvas id=c width=320 height=240 style=width:640px;background:#000></canvas><script>let F=[[");
        end
        restart_model;
        #1 if (RANDOM) random_program;
        repeat (5) @(negedge clk);
        rst = 0;
    end

    always @(negedge clk) if (!rst) begin
        clocks = clocks + 1;
        if (dut.fetching) instrs = instrs + 1;
        if (clocks > 3000000) begin $display("FAIL: timeout"); $finish; end
        if (plot) begin
            got[y*320 + x] = color; count = count + 1;
            if (!RANDOM) $fwrite(f, "%0d,%0d,%0d,", x, y, color);
        end
        if (frame_done) begin
            model_frame;
            bad = (count != mcount);
            for (i = 0; i < 76800; i = i + 1) begin
                if (got[i] !== want[i]) bad = bad + 1;
                got[i] = 0;
            end
            for (i = 0; i < 16; i = i + 1) if (dut.r[i] !== 16'(m[i])) bad = bad + 1;
            if (bad) begin
                errors = errors + 1;
                $display("frame %0d: %0d differences", frames, bad);
            end
            if (!RANDOM) $fwrite(fs, "%0d,%0d,%0d\n", clocks, count, instrs);
            instrs = 0;
            total = total + count; count = 0; frames = frames + 1;
            if (clocks > worst) worst = clocks;
            clocks = 0;
            if (PLAYER) begin
                if (m[5] > best) best = m[5];
                if (PLAYER >= 3 ? m[15] == 45 : (m[14] == 30 && mcol == 4)) hits = hits + 1;
                btn = 0;
                if (PLAYER == 7) btn = (frames < 40) ? 1 : 2;
                else if (PLAYER >= 5) begin         // space: aim at the enemy, or just beside it
                    k = 160 + m[2] * 150 / 256 + ((PLAYER == 6) ? 33 : 0);
                    btn = (m[1] < k - 2) ? 1 : (m[1] > k + 2) ? 2 : 0;
                end else if (PLAYER >= 3) begin     // racer: pick a lane, m[2] is the other car's
                    if (PLAYER == 3) k = (m[2] == 0) ? 240 : 160;
                    else             k = (m[2] == 0) ? 160 : (m[2] > 0) ? 248 : 72;
                    btn = (m[1] < k) ? 1 : (m[1] > k) ? 2 : 0;
                end else if (PLAYER == 2) begin     // steer under the block
                    if (m[2] + 12 < m[1] + 16)      btn = 2;
                    else if (m[2] + 12 > m[1] + 24) btn = 1;
                end else if (m[2] + 30 > m[1] && m[2] < m[1] + 46) begin
                    if (m[2] < 60)                    btn = 1;
                    else if (m[2] > 236)              btn = 2;
                    else if (m[2] + 12 < m[1] + 20)   btn = 1;
                    else                              btn = 2;
                end
            end
            if (RANDOM) begin
                btn = rnd(0, 3);
                if (frames % 2 == 0) begin          // new program every 2 frames
                    rst = 1; random_program; restart_model;
                    repeat (3) @(negedge clk);
                    rst = 0;
                end
            end else if (frames < FRAMES) $fwrite(f, "],[");
            if (frames == FRAMES) begin
                if (!RANDOM) begin
                    $fwrite(f, "]];let t=c.getContext('2d'),n=0;setInterval(()=>{t.clearRect(0,0,320,240);let a=F[n];");
                    $fwrite(f, "for(let i=0;i<a.length;i+=3){let k=a[i+2];t.fillStyle='rgb('+(k&4?255:0)+','+(k&2?255:0)+','+(k&1?255:0)+')';");
                    $fwrite(f, "t.fillRect(a[i],a[i+1],1,1)}if(++n==F.length)n=0},40)</script>");
                    $fclose(f); $fclose(fs);
                end
                if (PLAYER) $display("best score %0d, hits %0d", best, hits);
                $display("%0s: %0d frames, %0d pixels, longest frame %0d clocks",
                         errors ? "FAIL" : "PASS", frames, total, worst);
                $finish;
            end
        end
    end
endmodule
