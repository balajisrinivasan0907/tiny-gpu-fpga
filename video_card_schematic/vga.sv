// The video card from the three schematics: vga, vga-hsync and vga-vsync.
// The module, signal and chip names (U1, U2, ...) are the ones in the drawings.
// 100 x 75 dots, 64 colours, 60 pictures per second, 10 MHz clock.
//
// One difference: the breadboard resets its counters the moment they reach 264
// or 628. An FPGA wants everything on the clock, so here the counter goes from
// 263 (or 627) straight to 0. The numbers seen on the outputs are the same.

// ---------------- sheet "HSync" ----------------
module hsync (
    input  wire clk, rst,
    output reg  [8:0] Q,                       // U1, U2, U3: 74LS161 counters, 0 to 263
    output wire last,                          // "264": the row is finished
    output reg  HSYNC, HBLANK_n                // U10: two latches made of NAND gates
);
    assign last = (Q == 263);                  // U9
    always @(posedge clk)
        if (rst) begin Q <= 0; HSYNC <= 1; HBLANK_n <= 1; end
        else begin
            Q <= last ? 9'd0 : Q + 9'd1;
            if (Q == 199) HBLANK_n <= 0;       // U6 sees 200: black from here
            if (Q == 209) HSYNC    <= 0;       // U7 sees 210: pulse starts
            if (Q == 241) HSYNC    <= 1;       // U8 sees 242: pulse ends
            if (last)     HBLANK_n <= 1;       // U9 sees 264: next row
        end
endmodule

// ---------------- sheet "VSync" ----------------
module vsync (
    input  wire clk, rst, next_row,
    output reg  [9:0] Q,                       // U11, U12, U13: 74LS161 counters, 0 to 627
    output reg  VSYNC, VBLANK_n                // U20: two latches made of NAND gates
);
    always @(posedge clk)
        if (rst) begin Q <= 0; VSYNC <= 1; VBLANK_n <= 1; end
        else if (next_row) begin
            Q <= (Q == 627) ? 10'd0 : Q + 10'd1;
            if (Q == 599) VBLANK_n <= 0;       // U16 sees 600: black from here
            if (Q == 600) VSYNC    <= 0;       // U17 sees 601: pulse starts
            if (Q == 604) VSYNC    <= 1;       // U18 sees 605: pulse ends
            if (Q == 627) VBLANK_n <= 1;       // U19 sees 628: next picture
        end
endmodule

// ---------------- main sheet ----------------
module vga #(parameter PICTURE = "eeprom.hex") (
    input  wire clk, rst,                      // X1: 10 MHz
    // Writing a new picture into the memory chip
    input  wire load_clk, load_we,
    input  wire [13:0] load_addr,
    input  wire [7:0]  load_data,
    // J1: the VGA plug. Two bits each for red, green and blue (resistors R1 to R6)
    output reg  hs, vs,
    output wire [1:0] red, green, blue
);
    wire [8:0] h;
    wire [9:0] v;
    wire last, HSYNC, HBLANK_n, VSYNC, VBLANK_n;
    hsync sheet1 (.clk(clk), .rst(rst), .Q(h), .last(last), .HSYNC(HSYNC), .HBLANK_n(HBLANK_n));
    vsync sheet2 (.clk(clk), .rst(rst), .next_row(last), .Q(v), .VSYNC(VSYNC), .VBLANK_n(VBLANK_n));

    // U21: 28C256 memory chip, 32768 bytes
    //   A0-A6  = h Q1-Q7: every dot is 2 clocks wide
    //   A7-A13 = v Q3-Q9: every dot is 8 rows tall
    //   A14    = 0
    wire [14:0] A = {1'b0, v[9:3], h[7:1]};
    (* ram_style = "block" *) reg [7:0] U21 [0:32767];
    reg [7:0] D;
    initial $readmemh(PICTURE, U21);
    always @(posedge load_clk) if (load_we) U21[{1'b0, load_addr}] <= load_data;
    always @(posedge clk) D <= U21[A];

    // U22: the memory is switched off (black) when either BLANK signal is low.
    // FPGA memory answers one clock later, so the other signals wait one clock too.
    reg OE_n;
    always @(posedge clk)
        if (rst) begin hs <= 1; vs <= 1; OE_n <= 1; end
        else     begin hs <= HSYNC; vs <= VSYNC; OE_n <= !(HBLANK_n && VBLANK_n); end
    assign {red, green, blue} = OE_n ? 6'd0 : D[5:0];
endmodule
