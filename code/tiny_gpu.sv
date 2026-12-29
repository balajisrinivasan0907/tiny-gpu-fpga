// Tiny programmable GPU
// Instruction: op[31:28] rd[27:24] ra[23:20] rb[19:16] imm[15:0]
// 16 registers of 16 bits (r0 is always 0), 256 instructions, 320x240 screen
module tiny_gpu #(parameter PROGRAM = "cube.hex") (
    input  wire clk, rst,
    input  wire frame_go,          // FRAME waits until this is 1
    input  wire [1:0] btn,         // must already be synchronised to clk
    output wire plot,              // write this pixel
    output wire [8:0] x,
    output wire [7:0] y,
    output reg  [2:0] color,       // {r,g,b}
    output wire frame_done,        // picture finished, start a blank one
    output wire frame_wait,        // at FRAME, waiting for frame_go
    output wire fetching           // 1 clock per instruction, for counting
);
    localparam [3:0] FRAME = 0, LDI = 1, ADD = 2, SUB = 3, MUL = 4, ADDI = 5,
                     SIN = 6, BTN = 7, COLOR = 8, MOVE = 9, LINE = 10, RECT = 11,
                     JMP = 12, BEQ = 13, BNE = 14, BLT = 15;
    localparam [2:0] S_FETCH = 0, S_READ = 1, S_EXEC = 2, S_WRITE = 3, S_DRAW = 4;

    reg [31:0] imem [0:255];
    initial $readmemh(PROGRAM, imem);

    reg [2:0]  state;
    reg [7:0]  pc;
    reg [31:0] ir;
    reg signed [15:0] r [0:15];
    reg signed [15:0] a, b;
    reg signed [31:0] prod;
    reg signed [11:0] cx, cy;      // drawing cursor

    wire [3:0] op = ir[31:28];
    wire [3:0] rd = ir[27:24];
    wire signed [15:0] imm = ir[15:0];

    // Sine x 256, 64 steps per full turn
    function signed [15:0] sine(input [5:0] t);
        reg [4:0] i;
        reg signed [15:0] m;
        begin
            i = t[4] ? 5'd16 - t[3:0] : t[3:0];
            case (i)
                0: m = 0;    1: m = 25;   2: m = 50;   3: m = 74;
                4: m = 98;   5: m = 121;  6: m = 142;  7: m = 162;
                8: m = 181;  9: m = 198; 10: m = 213; 11: m = 226;
               12: m = 237; 13: m = 245; 14: m = 251; 15: m = 255;
               default: m = 256;
            endcase
            sine = t[5] ? -m : m;
        end
    endfunction

    reg signed [15:0] result;
    reg writes, taken;
    always @* begin
        writes = 1;
        case (op)
            LDI:     result = imm;
            ADD:     result = a + b;
            SUB:     result = a - b;
            MUL:     result = prod[23:8];          // (a*b)/256
            ADDI:    result = a + imm;
            SIN:     result = sine(a[5:0]);
            BTN:     result = {14'd0, btn & imm[1:0]};
            default: begin result = 0; writes = 0; end
        endcase
        case (op)
            JMP:     taken = 1;
            BEQ:     taken = (a == b);
            BNE:     taken = (a != b);
            BLT:     taken = (a <  b);
            default: taken = 0;
        endcase
    end

    // Drawing units: from the cursor to (ra, rb)
    wire line_busy, line_done, rect_busy, rect_done;
    wire signed [11:0] lx, ly, qx, qy;
    line_drawer line_unit (.clk(clk), .rst(rst), .start(state == S_WRITE && op == LINE),
        .x0(cx), .y0(cy), .x1(a[11:0]), .y1(b[11:0]),
        .busy(line_busy), .x(lx), .y(ly), .done(line_done));
    rect_filler rect_unit (.clk(clk), .rst(rst), .start(state == S_WRITE && op == RECT),
        .x0(cx), .y0(cy), .x1(a[11:0]), .y1(b[11:0]),
        .busy(rect_busy), .x(qx), .y(qy), .done(rect_done));

    wire signed [11:0] dx = rect_busy ? qx : lx;
    wire signed [11:0] dy = rect_busy ? qy : ly;
    assign plot = (line_busy || rect_busy) && dx >= 0 && dx < 320 && dy >= 0 && dy < 240;
    assign x = dx[8:0];
    assign y = dy[7:0];
    assign frame_wait = (state == S_WRITE) && (op == FRAME);
    assign frame_done = frame_wait && frame_go;
    assign fetching   = (state == S_FETCH);

    integer i;
    always @(posedge clk)
        if (rst) begin
            state <= S_FETCH; pc <= 0; color <= 3'b111; cx <= 0; cy <= 0;
            for (i = 0; i < 16; i = i + 1) r[i] <= 0;
        end else case (state)
            S_FETCH: begin ir <= imem[pc]; state <= S_READ; end
            S_READ:  begin a <= r[ir[23:20]]; b <= r[ir[19:16]]; state <= S_EXEC; end
            S_EXEC:  begin prod <= a * b; state <= S_WRITE; end
            S_WRITE: if (op != FRAME || frame_go) begin
                if (writes && rd != 0) r[rd] <= result;
                if (op == COLOR) color <= imm[2:0];
                if (op == MOVE || op == LINE) begin cx <= a[11:0]; cy <= b[11:0]; end
                pc    <= taken ? imm[7:0] : pc + 8'd1;
                state <= (op == LINE || op == RECT) ? S_DRAW : S_FETCH;
            end
            default: if (line_done || rect_done) state <= S_FETCH;
        endcase
endmodule

// Draws one line, one pixel per clock (Bresenham)
module line_drawer (
    input  wire clk, rst, start,
    input  wire signed [11:0] x0, y0, x1, y1,
    output reg  busy,
    output reg  signed [11:0] x, y,
    output wire done
);
    wire signed [12:0] ddx = x1 - x0;
    wire signed [12:0] ddy = y1 - y0;
    wire signed [12:0] adx = (ddx < 0) ? -ddx : ddx;
    wire signed [12:0] ady = (ddy < 0) ? -ddy : ddy;
    reg  signed [12:0] rdx, rdy;
    reg  signed [13:0] err;
    reg  signed [11:0] xe, ye;
    reg  right, down;
    wire signed [14:0] e2 = err <<< 1;
    wire move_x = (e2 > -rdy);
    wire move_y = (e2 <  rdx);
    assign done = busy && (x == xe) && (y == ye);

    always @(posedge clk)
        if (rst) busy <= 0;
        else if (start) begin
            busy <= 1; x <= x0; y <= y0; xe <= x1; ye <= y1;
            rdx <= adx; rdy <= ady; err <= adx - ady;
            right <= (ddx >= 0); down <= (ddy >= 0);
        end else if (done) busy <= 0;
        else if (busy) begin
            err <= err - (move_x ? rdy : 13'sd0) + (move_y ? rdx : 13'sd0);
            if (move_x) x <= right ? x + 12'sd1 : x - 12'sd1;
            if (move_y) y <= down  ? y + 12'sd1 : y - 12'sd1;
        end
endmodule

// Fills the rectangle between two opposite corners, one pixel per clock
module rect_filler (
    input  wire clk, rst, start,
    input  wire signed [11:0] x0, y0, x1, y1,
    output reg  busy,
    output reg  signed [11:0] x, y,
    output wire done
);
    reg signed [11:0] xs, xe, ye;
    assign done = busy && (x == xe) && (y == ye);

    always @(posedge clk)
        if (rst) busy <= 0;
        else if (start) begin
            busy <= 1;
            x  <= (x0 < x1) ? x0 : x1;
            xs <= (x0 < x1) ? x0 : x1;
            xe <= (x0 < x1) ? x1 : x0;
            y  <= (y0 < y1) ? y0 : y1;
            ye <= (y0 < y1) ? y1 : y0;
        end else if (done) busy <= 0;
        else if (busy) begin
            if (x == xe) begin x <= xs; y <= y + 12'sd1; end
            else x <= x + 12'sd1;
        end
endmodule
