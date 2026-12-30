// Test monitor. It sees only hs, vs and the colours, like a real screen, and
// works out from the two pulses where everything belongs.
// Every dot arrives 16 times (2 clocks x 8 rows). The monitor keeps it once and
// counts samples that differ from the first one. It catches every picture: one
// memory page is filled while the other can be read.
module monitor (
    input  wire clk, rst,
    input  wire hs, vs,
    input  wire [5:0]  rgb,
    input  wire [15:0] number,                 // label of the picture now on the screen
    input  wire reading,                       // the reader needs its page to stay still
    output reg  have,                          // at least one complete picture
    output reg  page,                          // the page to read
    output reg  [15:0] line_len, line_count, hs_width, vs_width,
    output reg  [31:0] errors,                 // wrong rows, wrong pictures, colour in the black part
    output reg  [159:0] info,                  // the numbers that belong to the page to read
    output reg  [31:0] frames,
    input  wire rclk,
    input  wire [13:0] raddr,                  // {page, dot}
    output reg  [5:0]  rdata
);
    // From the start of each pulse to the first dot: the pulse, then black
    localparam H_BLACK = 32 + 22, V_BLACK = 4 + 23;

    reg hs_old, vs_old;
    wire h_start = hs_old && !hs, h_end = !hs_old && hs;
    wire v_start = vs_old && !vs, v_end = !vs_old && vs;

    reg  [15:0] h, v;                          // clocks since hs, rows since vs
    reg  [31:0] vs_clocks;
    reg  [1:0]  settled;                       // do not judge the first two pictures
    wire judge = (settled == 2);
    wire [15:0] h_now = h_start ? 16'd0 : h;
    wire seen = (h_now >= H_BLACK) && (h_now < H_BLACK + 200) && (v >= V_BLACK) && (v < V_BLACK + 600);
    wire [7:0]  sx = h_now - H_BLACK;          // 0-199
    wire [9:0]  sy = v - V_BLACK;              // 0-599
    wire        first = (sy[2:0] == 0) && !sx[0];

    reg  [5:0]  row [0:127];                   // the dots of this row, for comparing
    reg  [15:0] uneven;                        // samples that differ from their dot
    reg         we;
    reg  [12:0] waddr;
    reg  [5:0]  wdata;
    reg         complete;
    (* ASYNC_REG = "TRUE" *) reg [1:0] reading_ff;

    always @(posedge clk) begin
        hs_old <= hs; vs_old <= vs;
        if (seen && first) row[sx[7:1]] <= rgb;
        we    <= seen && first;
        waddr <= sy[9:3] * 7'd100 + sx[7:1];
        wdata <= rgb;
        complete <= judge && seen && (sx == 199) && (sy == 599);
        reading_ff <= {reading_ff[0], reading};
        if (rst) begin
            h <= 0; v <= 0; settled <= 0; errors <= 0; frames <= 0; uneven <= 0; have <= 0; page <= 0; info <= 0;
            line_len <= 0; line_count <= 0; hs_width <= 0; vs_width <= 0; vs_clocks <= 0;
            hs_old <= 1; vs_old <= 1; we <= 0; complete <= 0; reading_ff <= 0;
        end else begin
            h <= h_now + 16'd1;
            if (h_end)   hs_width <= h;
            if (h_start) begin line_len <= h; v <= v + 16'd1; end
            vs_clocks <= v_start ? 32'd1 : vs_clocks + 32'd1;
            if (v_end)   vs_width <= (vs_clocks == 4 * 264) ? 16'd4 : 16'hFFFF;
            if (v_start) begin
                line_count <= v; v <= 0; frames <= frames + 32'd1; uneven <= 0;
                if (!judge) settled <= settled + 2'd1;
            end else if (seen && !first && rgb != row[sx[7:1]] && uneven != 16'hFFFF) uneven <= uneven + 16'd1;
            if (judge && ((h_start && h != 264) || (h_end && h != 32) || (v_start && v != 628) ||
                          (v_end && vs_clocks != 4 * 264) || (!seen && rgb != 0)))
                errors <= errors + 32'd1;
            // Show the reader the new page, unless it is busy with the old one
            if (complete && !reading_ff[1]) begin
                have <= 1; page <= !page;
                info <= {uneven, number, frames, errors, vs_width, line_count, hs_width, line_len};
            end
        end
    end

    (* ram_style = "block" *) reg [5:0] mem [0:16383];
    always @(posedge clk)  if (we) mem[{!page, waddr}] <= wdata;
    always @(posedge rclk) rdata <= mem[raddr];
endmodule
