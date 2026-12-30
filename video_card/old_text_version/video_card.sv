// Text and sprite video card: 640x480, about 60 pictures per second
// Clock: 25 MHz, one pixel per clock. Colours: 3 bits {r,g,b}
module video_card #(
    parameter FONT = "font.hex", SPRITES = "sprites.hex", SCREEN = "screen.hex"
) (
    input  wire clk, rst,
    input  wire [1:0] btn,         // 0 = right, 1 = left (already synchronised)
    input  wire [7:0] key,         // typed characters and commands
    input  wire key_valid,
    output wire key_ready,
    output reg  hsync, vsync,      // to the monitor, low during the pulse
    output reg  [2:0] rgb
);
    // ---------------- the two counters ----------------
    reg [9:0] x, y;                // 0-799 and 0-524
    always @(posedge clk)
        if (rst) begin x <= 0; y <= 0; end
        else if (x == 799) begin x <= 0; y <= (y == 524) ? 10'd0 : y + 10'd1; end
        else x <= x + 10'd1;

    wire hsync0   = !(x >= 656 && x < 752);
    wire vsync0   = !(y >= 490 && y < 492);
    wire visible0 = (x < 640) && (y < 480);
    wire tick     = (x == 0) && (y == 480);    // once per picture, while nothing is shown

    // ---------------- text: 80 columns, 30 rows ----------------
    wire        we;
    wire [11:0] waddr;
    wire [9:0]  wdata;
    wire [6:0]  cur_col;
    wire [4:0]  cur_row, top;
    wire        sprites_on, bars_on;
    terminal term (.clk(clk), .rst(rst), .key(key), .key_valid(key_valid), .key_ready(key_ready),
        .we(we), .waddr(waddr), .wdata(wdata), .col(cur_col), .row(cur_row), .top(top),
        .sprites_on(sprites_on), .bars_on(bars_on));

    reg [9:0] text [0:2399];       // {colour, character}
    reg [7:0] font [0:2047];       // 128 characters, 16 rows of 8 dots
    initial begin $readmemh(SCREEN, text); $readmemh(FONT, font); end

    // "top" is the memory row shown first. Scrolling only changes this number.
    wire [5:0]  row_sum  = y[8:4] + top;
    wire [4:0]  mem_row  = (row_sum >= 30) ? row_sum - 6'd30 : row_sum[4:0];
    wire [11:0] raddr    = {1'b0, mem_row, 6'd0} + {3'd0, mem_row, 4'd0} + x[9:3];  // row*80 + column

    reg [4:0] frames;              // for the blinking cursor
    always @(posedge clk) if (rst) frames <= 0; else if (tick) frames <= frames + 5'd1;
    wire cursor0 = (x[9:3] == cur_col) && (y[8:4] == cur_row) && frames[4];

    // Two memories are read one after the other, so everything else waits 2 clocks too
    reg [9:0] cell1, x1, y1, x2, y2;
    reg [7:0] dots2;
    reg [2:0] ink2;
    reg       h1, v1, vis1, cur1, h2, v2, vis2, cur2;
    always @(posedge clk) begin
        if (we) text[waddr] <= wdata;
        cell1 <= text[raddr];
        dots2 <= font[{cell1[6:0], y1[3:0]}];
        ink2  <= cell1[9:7];
        {x1, y1, h1, v1, vis1, cur1} <= {x, y, hsync0, vsync0, visible0, cursor0};
        {x2, y2, h2, v2, vis2, cur2} <= {x1, y1, h1, v1, vis1, cur1};
    end
    wire text_dot = dots2[3'd7 - x2[2:0]] ^ cur2;

    // ---------------- 8 sprites ----------------
    wire [2:0] sprite;
    sprites #(.SPRITES(SPRITES)) spr (.clk(clk), .rst(rst), .tick(tick), .btn(btn),
        .x(x2), .y(y2), .color(sprite));

    // ---------------- choose the colour of this pixel ----------------
    wire [3:0] bar = x2 / 80;
    always @(posedge clk)
        if (rst) begin hsync <= 1; vsync <= 1; rgb <= 0; end
        else begin
            hsync <= h2;
            vsync <= v2;
            if (!vis2)                             rgb <= 0;            // must be black here
            else if (bars_on)                      rgb <= 3'd7 - bar[2:0];
            else if (sprites_on && sprite != 0)    rgb <= sprite;
            else if (text_dot)                     rgb <= ink2;
            else                                   rgb <= 0;
        end
endmodule

// Turns typed keys into writes to the text memory
//   32-126 letter    8 backspace    10 new line    12 clear the screen
//   14 sprites on/off    15 colour bars on/off    17-23 text colour 1-7
module terminal (
    input  wire clk, rst,
    input  wire [7:0] key,
    input  wire key_valid,
    output wire key_ready,
    output reg  we,
    output reg  [11:0] waddr,
    output reg  [9:0]  wdata,
    output reg  [6:0]  col,
    output reg  [4:0]  row, top,
    output reg  sprites_on, bars_on
);
    localparam IDLE = 0, CLEAR = 1;
    localparam FIRST_ROW = 6;                  // the start screen has its text above this
    reg        state;
    reg [11:0] left;                           // cells still to clear
    reg [2:0]  ink;
    reg        clear_row, clear_all;
    reg [4:0]  old_top;
    assign key_ready = (state == IDLE) && !clear_row && !clear_all;

    function [11:0] cell_at(input [4:0] r, input [6:0] c);
        cell_at = {1'b0, r, 6'd0} + {3'd0, r, 4'd0} + c;
    endfunction
    wire [5:0] sum     = row + top;
    wire [4:0] mem_row = (sum >= 30) ? sum - 6'd30 : sum[4:0];
    wire       letter  = (key >= 32) && (key < 127);
    wire       newline = (key == 10) || (letter && col == 79);

    always @(posedge clk)
        if (rst) begin
            state <= IDLE; we <= 0; waddr <= 0; wdata <= 0; left <= 0;
            col <= 0; row <= FIRST_ROW; top <= 0; ink <= 7; sprites_on <= 1; bars_on <= 0;
            clear_row <= 0; clear_all <= 0; old_top <= 0;
        end else if (state == CLEAR) begin
            we <= (left != 0); wdata <= {ink, 7'd32};
            if (we) waddr <= waddr + 12'd1;
            if (left != 0) left <= left - 12'd1;
            else state <= IDLE;
        end else begin
            we <= 0;
            if (key_valid) begin
                if (letter) begin
                    we <= 1; waddr <= cell_at(mem_row, col); wdata <= {ink, key[6:0]};
                    if (col != 79) col <= col + 7'd1;
                end
                if (key == 8 && col != 0) begin
                    we <= 1; waddr <= cell_at(mem_row, col - 7'd1); wdata <= {ink, 7'd32};
                    col <= col - 7'd1;
                end
                if (newline) begin
                    col <= 0;
                    if (row != 29) row <= row + 5'd1;
                    else top <= (top == 29) ? 5'd0 : top + 5'd1;      // scroll; the old top row
                end                                                   // is cleared just below
                if (key == 14) sprites_on <= !sprites_on;
                if (key == 15) bars_on <= !bars_on;
                if (key >= 17 && key <= 23) ink <= key[2:0];
            end
            // Clearing starts one clock later, after the letter itself has been written
            clear_row <= key_valid && newline && row == 29;
            clear_all <= key_valid && key == 12;
            old_top   <= top;
            if (clear_row) begin state <= CLEAR; left <= 80; waddr <= cell_at(old_top, 0); end
            if (clear_all) begin
                state <= CLEAR; left <= 2400; waddr <= 0; top <= 0; row <= 0; col <= 0;
            end
        end
endmodule

// 8 pictures of 16x16 dots, shown at double size. Number 0 follows the buttons,
// the others bounce around by themselves. Lower numbers are in front.
module sprites #(parameter SPRITES = "sprites.hex") (
    input  wire clk, rst, tick,
    input  wire [1:0] btn,
    input  wire [9:0] x, y,
    output reg  [2:0] color                    // 0 = nothing here
);
    (* rom_style = "distributed" *) reg [2:0] rom [0:1023];    // 4 pictures
    initial $readmemh(SPRITES, rom);

    wire [2:0] dot [0:7];
    genvar i;
    generate for (i = 0; i < 8; i = i + 1) begin : s
        localparam [9:0] DX = (i == 0) ? 4 : 1 + i % 3, DY = (i == 0) ? 0 : 1 + i % 2;
        reg [9:0] px, py;
        reg right, down;
        wire go_right = (i == 0) ? btn[0] && !btn[1] : right;
        wire go_left  = (i == 0) ? btn[1] && !btn[0] : !right;
        always @(posedge clk)
            if (rst) begin
                px <= (i == 0) ? 304 : 40 + i * 70; py <= (i == 0) ? 440 : 60 + i * 45;
                right <= i % 2; down <= (i / 2) % 2;
            end else if (tick) begin
                if (go_right) begin
                    if (px + DX > 608) begin px <= 608; right <= 0; end else px <= px + DX;
                end else if (go_left) begin
                    if (px < DX) begin px <= 0; right <= 1; end else px <= px - DX;
                end
                if (down) begin
                    if (py + DY > 448) begin py <= 448; down <= 0; end else py <= py + DY;
                end else begin
                    if (py < DY) begin py <= 0; down <= 1; end else py <= py - DY;
                end
            end
        wire hit = (x >= px) && (x < px + 32) && (y >= py) && (y < py + 32);
        wire [9:0] u = x - px, v = y - py;
        localparam [1:0] PICTURE = i % 4;
        assign dot[i] = hit ? rom[{PICTURE, v[4:1], u[4:1]}] : 3'd0;
    end endgenerate

    integer k;
    always @* begin
        color = 0;
        for (k = 7; k >= 0; k = k - 1) if (dot[k] != 0) color = dot[k];
    end
endmodule
