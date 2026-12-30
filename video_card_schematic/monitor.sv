// Test monitor. It sees only hs, vs and the colours, like a real screen, and
// works out from the two pulses where everything belongs. It keeps one whole
// picture (600 rows of 200 samples) until "again", and measures the signal.
module monitor (
    input  wire clk, rst,
    input  wire hs, vs,
    input  wire [5:0] rgb,
    input  wire again,                         // 1 clock: catch a new picture
    output reg  full,
    output reg  [15:0] line_len, line_count, hs_width, vs_width,
    output reg  [31:0] errors,                 // wrong rows, wrong pictures, colour in the black part
    output reg  [31:0] frames,
    input  wire rclk,
    input  wire [16:0] raddr,
    output reg  [5:0]  rdata
);
    // From the start of each pulse to the first dot: the pulse, then black
    localparam H_BLACK = 32 + 22, V_BLACK = 4 + 23;

    reg hs_old, vs_old;
    wire h_start = hs_old && !hs, h_end = !hs_old && hs;
    wire v_start = vs_old && !vs, v_end = !vs_old && vs;

    reg  [15:0] h, v;                          // clocks since hs, rows since vs
    reg  [31:0] vs_clocks;
    wire [15:0] h_now = h_start ? 16'd0 : h;
    wire seen = (h_now >= H_BLACK) && (h_now < H_BLACK + 200) && (v >= V_BLACK) && (v < V_BLACK + 600);

    localparam HOLD = 0, WAIT = 1, CATCH = 2;
    reg [1:0]  state, settled;                 // do not judge the first two pictures
    reg        we;
    reg [16:0] waddr;
    reg [5:0]  wdata;
    wire judge = (settled == 2);

    always @(posedge clk) begin
        hs_old <= hs; vs_old <= vs;
        we    <= (state == CATCH) && seen;
        waddr <= (v - V_BLACK) * 200 + (h_now - H_BLACK);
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
            if (v_end)   vs_width <= (vs_clocks == 4 * 264) ? 16'd4 : 16'hFFFF;
            if (v_start) begin
                line_count <= v; v <= 0; frames <= frames + 32'd1;
                if (!judge) settled <= settled + 2'd1;
            end
            if (judge && ((h_start && h != 264) || (h_end && h != 32) || (v_start && v != 628) ||
                          (v_end && vs_clocks != 4 * 264) || (!seen && rgb != 0)))
                errors <= errors + 32'd1;
            case (state)
                HOLD: if (again) begin full <= 0; state <= WAIT; end
                WAIT: if (v_start && judge) state <= CATCH;
                default: if (we && waddr == 119999) begin full <= 1; state <= HOLD; end
            endcase
        end
    end

    (* ram_style = "block" *) reg [5:0] mem [0:119999];
    always @(posedge clk)  if (we) mem[waddr] <= wdata;
    always @(posedge rclk) rdata <= mem[raddr];
endmodule
