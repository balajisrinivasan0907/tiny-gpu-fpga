// Test monitor. It sees only hsync, vsync and the colours, like a real screen,
// and works out from the two pulses where every pixel belongs.
// It keeps one picture until "again", and measures the signal all the time.
module monitor (
    input  wire clk, rst,
    input  wire hsync, vsync,
    input  wire [2:0] rgb,
    input  wire again,                         // 1 clock: catch a new picture
    output reg  full,                          // a complete picture is ready
    output reg  [15:0] line_len, line_count, hs_width, vs_width,
    output reg  [31:0] errors,                 // wrong lines, wrong pictures, colour in the black part
    output reg  [31:0] frames,
    input  wire rclk,
    input  wire [18:0] raddr,
    output reg  [2:0]  rdata
);
    // What a 640x480 monitor expects, counted from the start of each pulse
    localparam H_BLACK = 96 + 48, V_BLACK = 2 + 33;

    reg hs_old, vs_old;
    wire h_start = hs_old && !hsync, h_end = !hs_old && hsync;
    wire v_start = vs_old && !vsync, v_end = !vs_old && vsync;

    reg  [15:0] h, v;                          // clocks since hsync, lines since vsync
    wire [15:0] h_now = h_start ? 16'd0 : h;
    wire seen  = (h_now >= H_BLACK) && (h_now < H_BLACK + 640) && (v >= V_BLACK) && (v < V_BLACK + 480);
    wire [9:0] px = h_now - H_BLACK;
    wire [8:0] py = v - V_BLACK;

    localparam HOLD = 0, WAIT = 1, CATCH = 2;
    reg [1:0]  state;
    reg [2:0]  settled;                        // do not judge the first two pictures
    reg [31:0] vs_clocks;
    reg        we;
    reg [18:0] waddr;
    reg [2:0]  wdata;
    wire judge = (settled == 2);

    always @(posedge clk) begin
        hs_old <= hsync; vs_old <= vsync;
        we    <= (state == CATCH) && seen;
        waddr <= {1'b0, py, 9'd0} + {3'd0, py, 7'd0} + px;     // py*640 + px
        wdata <= rgb;
        if (rst) begin
            h <= 0; v <= 0; state <= WAIT; full <= 0; settled <= 0; errors <= 0; frames <= 0;
            line_len <= 0; line_count <= 0; hs_width <= 0; vs_width <= 0; vs_clocks <= 0;
            hs_old <= 1; vs_old <= 1; we <= 0;
        end else begin
            h <= h_now + 16'd1;
            if (h_end)   hs_width <= h;
            if (h_start) begin line_len <= h; v <= v + 16'd1; end
            vs_clocks <= v_start ? 32'd1 : vs_clocks + 32'd1;
            if (v_end)   vs_width <= (vs_clocks == 1600) ? 16'd2 : (vs_clocks == 800) ? 16'd1 : 16'hFFFF;
            if (v_start) begin
                line_count <= v; v <= 0; frames <= frames + 32'd1;
                if (!judge) settled <= settled + 3'd1;
            end
            if (judge && ((h_start && h != 800) || (h_end && h != 96) || (v_start && v != 525) ||
                          (v_end && vs_clocks != 1600) || (!seen && rgb != 0)))
                errors <= errors + 32'd1;

            case (state)
                HOLD: if (again) begin full <= 0; state <= WAIT; end
                WAIT: if (v_start && judge) state <= CATCH;
                default: if (we && waddr == 307199) begin full <= 1; state <= HOLD; end
            endcase
        end
    end

    (* ram_style = "block" *) reg [2:0] mem [0:307199];
    always @(posedge clk)  if (we) mem[waddr] <= wdata;
    always @(posedge rclk) rdata <= mem[raddr];
endmodule
