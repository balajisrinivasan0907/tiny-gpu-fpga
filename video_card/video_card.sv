// Picture video card: 640x480, 59.5 pictures per second, 12-bit colour (4096 colours)
// Clock: 25 MHz, one pixel per clock.
// Every dot is a number 0-15. A colour table with 16 colours for every 8 rows
// turns the number into a real colour, so a good picture fits in a small memory.
module video_card #(parameter PICTURE = "picture.hex", COLOURS = "palette.hex") (
    input  wire clk, rst,
    // Loading a new picture, on its own clock
    input  wire load_clk, dot_we, colour_we,
    input  wire [18:0] load_addr,
    input  wire [11:0] load_data,
    // To the monitor. The sync pulses are low
    output reg  hsync, vsync,
    output reg  [11:0] rgb                     // {red, green, blue}, 4 bits each
);
    // ---------------- the two counters ----------------
    reg [9:0] x, y;                            // 0-799 and 0-524
    always @(posedge clk)
        if (rst) begin x <= 0; y <= 0; end
        else if (x == 799) begin x <= 0; y <= (y == 524) ? 10'd0 : y + 10'd1; end
        else x <= x + 10'd1;

    wire h0 = !(x >= 656 && x < 752);          // "go back to the left"
    wire v0 = !(y >= 490 && y < 492);          // "go back to the top"
    wire visible0 = (x < 640) && (y < 480);

    // ---------------- the picture ----------------
    (* ram_style = "block" *)       reg [3:0]  dots [0:307199];
    (* ram_style = "distributed" *) reg [11:0] colours [0:1023];
    initial begin $readmemh(PICTURE, dots); $readmemh(COLOURS, colours); end
    always @(posedge load_clk) begin
        if (dot_we)    dots[load_addr] <= load_data[3:0];
        if (colour_we) colours[load_addr[9:0]] <= load_data;
    end

    // Two memories are read one after the other, so the sync pulses wait too
    wire [18:0] addr = {y, 9'd0} + {y, 7'd0} + x;      // y*640 + x
    reg [3:0]  dot;
    reg [11:0] colour;
    reg [5:0]  band1;
    reg        h1, v1, visible1, h2, v2, visible2;
    always @(posedge clk) begin
        dot    <= dots[addr];
        colour <= colours[{band1, dot}];
        band1  <= y[8:3];
        {h1, v1, visible1} <= {h0, v0, visible0};
        {h2, v2, visible2} <= {h1, v1, visible1};
    end

    always @(posedge clk)
        if (rst) begin hsync <= 1; vsync <= 1; rgb <= 0; end
        else begin
            hsync <= h2; vsync <= v2;
            rgb   <= visible2 ? colour : 12'd0;        // must be black outside the picture
        end
endmodule
