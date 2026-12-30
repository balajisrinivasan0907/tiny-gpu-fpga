// Cora Z7 system: picture video card + test monitor + USB (JTAG) link to the laptop.
// The monitor's picture goes to the laptop, a new picture comes in the same transfers.
module board_top (
    input  wire clk,                       // 125 MHz board clock
    output reg  led0_g                     // blinks about once a second
);
    localparam LINES = 20, STRIPS = 24, DOTS = LINES * 640;

    // ---------------- 25 MHz pixel clock and reset ----------------
    wire clk25_raw, clk25, fb, locked;
    MMCME2_BASE #(.CLKIN1_PERIOD(8.0), .CLKFBOUT_MULT_F(8.0), .CLKOUT0_DIVIDE_F(40.0)) mmcm (
        .CLKIN1(clk), .CLKFBIN(fb), .CLKFBOUT(fb), .CLKOUT0(clk25_raw),
        .LOCKED(locked), .RST(1'b0), .PWRDWN(1'b0));
    BUFG buf25 (.I(clk25_raw), .O(clk25));

    (* ASYNC_REG = "TRUE" *) reg [2:0] rst_ff = 3'b111;
    always @(posedge clk25 or negedge locked)
        if (!locked) rst_ff <= 3'b111;
        else         rst_ff <= {rst_ff[1:0], 1'b0};
    wire rst = rst_ff[2];

    // ---------------- video card and monitor ----------------
    wire tck;
    reg         dot_we = 0, colour_we = 0;
    reg  [18:0] load_addr = 0;
    reg  [11:0] load_data = 0;
    wire hsync, vsync, full;
    wire [11:0] rgb, rdata;
    wire [15:0] line_len, line_count, hs_width, vs_width;
    wire [31:0] errors, frames;
    reg  again;
    reg  [4:0]  strip = 0;
    reg  [18:0] addr = 0;
    video_card card (.clk(clk25), .rst(rst), .load_clk(tck), .dot_we(dot_we), .colour_we(colour_we),
        .load_addr(load_addr), .load_data(load_data), .hsync(hsync), .vsync(vsync), .rgb(rgb));
    monitor #(.LINES(LINES)) mon (.clk(clk25), .rst(rst), .hsync(hsync), .vsync(vsync), .rgb(rgb),
        .strip(strip), .again(again), .full(full), .line_len(line_len), .line_count(line_count),
        .hs_width(hs_width), .vs_width(vs_width), .errors(errors), .frames(frames),
        .rclk(tck), .raddr(addr), .rdata(rdata));

    // The numbers sent with a strip are the ones from when it was complete
    reg [127:0] info;
    reg         full_old, again_old;
    reg         again_t = 0;               // changes when a new strip is wanted
    (* ASYNC_REG = "TRUE" *) reg [1:0] again_ff;
    reg [3:0]   dim;
    always @(posedge clk25)
        if (rst) begin
            full_old <= 0; again_ff <= 0; again_old <= 0; again <= 0; dim <= 0; led0_g <= 0; info <= 0;
        end else begin
            full_old  <= full;
            if (full && !full_old) info <= {frames, errors, vs_width, line_count, hs_width, line_len};
            again_ff  <= {again_ff[0], again_t};
            again_old <= again_ff[1];
            again     <= again_ff[1] != again_old;
            dim <= dim + 4'd1; led0_g <= frames[5] && (dim == 0);
        end

    // ---------------- JTAG (USER1) ----------------
    // Sent for each strip:  64 zeros, "VID2", {strip, full}, 4 x 32 bits of numbers,
    //                       12800 pixels of 12 bits
    // Received:             "LOAD", {colour table?, address}, how many, then the
    //                       dots (4 bits each) or colours (12 bits each)
    wire tck_raw, sel, capture, shift, update, jreset, tdi;
    reg  tdo;
    BSCANE2 #(.JTAG_CHAIN(1)) bscan (.TCK(tck_raw), .SEL(sel), .CAPTURE(capture), .SHIFT(shift),
        .UPDATE(update), .RESET(jreset), .TDO(tdo), .TDI(tdi), .TMS(), .DRCK(), .RUNTEST());
    BUFG buft (.I(tck_raw), .O(tck));

    (* ASYNC_REG = "TRUE" *) reg [1:0] full_ff = 0;
    always @(posedge tck) full_ff <= {full_ff[0], full};

    reg         sending = 0;                   // the monitor held a complete strip
    reg [8:0]   n = 0;                         // bits sent before the pixels, up to 256
    reg [191:0] head = 0;
    reg [13:0]  count = 0;                     // pixels taken so far
    reg [11:0]  pix = 0;
    reg [3:0]   phase = 0;
    always @* tdo = (n < 64) ? 1'b0 : (n < 256) ? head[0] : pix[0];

    always @(posedge tck)
        if (jreset) begin n <= 0; sending <= 0; count <= 0; end
        else if (sel && capture) begin
            n <= 0; phase <= 0; count <= 0; sending <= 0; addr <= 0;
        end else if (sel && shift) begin
            if (n != 256) n <= n + 9'd1;
            // The numbers have been steady for a long time when "full" gets here
            if (n == 63) begin
                sending <= full_ff[1];
                head <= {info, 26'd0, strip, full_ff[1], 32'h56494432};
            end else head <= head >> 1;
            if (n == 255 || (n == 256 && phase == 11)) begin
                pix <= rdata; phase <= 0;
                if (count != DOTS) count <= count + 14'd1;
                if (addr != DOTS - 1) addr <= addr + 19'd1;
            end else begin
                pix <= pix >> 1; phase <= phase + 4'd1;
            end
        end else if (sel && update) begin
            // Go on to the next strip only if this one was read to the end
            if (sending && count == DOTS) begin
                strip <= (strip == STRIPS - 1) ? 5'd0 : strip + 5'd1;
                again_t <= !again_t;
            end
            sending <= 0;
        end

    // ---------------- receiving a picture ----------------
    localparam HUNT = 0, WHERE = 1, MANY = 2, DATA = 3;
    reg [1:0]  state = HUNT;
    reg [30:0] word = 0;                       // the bits just before this one
    reg [4:0]  bits = 0;
    reg        table_mode = 0;
    reg [18:0] next = 0, left = 0;
    wire [31:0] now = {tdi, word};
    wire [4:0]  last_bit = (state != DATA) ? 5'd31 : table_mode ? 5'd11 : 5'd3;

    always @(posedge tck) begin
        dot_we <= 0; colour_we <= 0;
        if (jreset || (sel && capture)) begin state <= HUNT; bits <= 0; word <= 0; end
        else if (sel && shift) begin
            word <= now[31:1];
            if (state == HUNT) begin
                bits <= 0;
                if (now == 32'h4C4F4144) state <= WHERE;
            end else if (bits != last_bit) bits <= bits + 5'd1;
            else begin
                bits <= 0;
                case (state)
                    WHERE: begin table_mode <= now[31]; next <= now[18:0]; state <= MANY; end
                    MANY:  begin left <= now[18:0]; state <= DATA; end
                    default: if (left != 0) begin
                        dot_we <= !table_mode; colour_we <= table_mode;
                        load_data <= table_mode ? now[31:20] : {8'd0, now[31:28]};
                        load_addr <= next; next <= next + 19'd1; left <= left - 19'd1;
                    end
                endcase
            end
        end
    end
endmodule
