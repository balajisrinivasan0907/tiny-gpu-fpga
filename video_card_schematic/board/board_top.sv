// Cora Z7 system: video card from the schematics + test monitor + USB (JTAG) link to the laptop.
// The monitor's picture goes to the laptop, a new picture comes in the same transfers.
module board_top (
    input  wire clk,                       // 125 MHz board clock
    output reg  led0_g                     // blinks about once a second
);
    localparam PARTS = 5, DOTS = 24000;      // a picture is sent in 5 parts of 120 rows

    // ---------------- 10 MHz clock and reset ----------------
    wire clk10_raw, clk10, fb, locked;
    MMCME2_BASE #(.CLKIN1_PERIOD(8.0), .CLKFBOUT_MULT_F(8.0), .CLKOUT0_DIVIDE_F(100.0)) mmcm (
        .CLKIN1(clk), .CLKFBIN(fb), .CLKFBOUT(fb), .CLKOUT0(clk10_raw),
        .LOCKED(locked), .RST(1'b0), .PWRDWN(1'b0));
    BUFG buf10 (.I(clk10_raw), .O(clk10));

    (* ASYNC_REG = "TRUE" *) reg [2:0] rst_ff = 3'b111;
    always @(posedge clk10 or negedge locked)
        if (!locked) rst_ff <= 3'b111;
        else         rst_ff <= {rst_ff[1:0], 1'b0};
    wire rst = rst_ff[2];

    // ---------------- video card and monitor ----------------
    wire tck;
    reg         load_we = 0;
    reg  [13:0] load_addr = 0;
    reg  [7:0]  load_data = 0;
    wire hsync, vsync, full;
    wire [5:0]  rgb, rdata;
    wire [15:0] line_len, line_count, hs_width, vs_width;
    wire [31:0] errors, frames;
    reg  again;
    reg  [2:0]  part = 0;
    reg  [16:0] addr = 0;
    vga card (.clk(clk10), .rst(rst), .load_clk(tck), .load_we(load_we), .load_addr(load_addr), .load_data(load_data),
        .hs(hsync), .vs(vsync), .red(rgb[5:4]), .green(rgb[3:2]), .blue(rgb[1:0]));
    monitor mon (.clk(clk10), .rst(rst), .hs(hsync), .vs(vsync), .rgb(rgb),
        .again(again), .full(full), .line_len(line_len), .line_count(line_count),
        .hs_width(hs_width), .vs_width(vs_width), .errors(errors), .frames(frames),
        .rclk(tck), .raddr(addr), .rdata(rdata));

    // The numbers sent with a picture are the ones from when it was complete
    reg [127:0] info;
    reg         full_old, again_old;
    reg         again_t = 0;               // changes when a new picture is wanted
    (* ASYNC_REG = "TRUE" *) reg [1:0] again_ff;
    reg [3:0]   dim;
    always @(posedge clk10)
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
    // Sent for each part:  64 zeros, "VID3", {part, full}, 4 x 32 bits of numbers,
    //                      24000 samples of 6 bits
    // Received:            "LOAD", address, how many, then the bytes for the memory chip
    wire tck_raw, sel, capture, shift, update, jreset, tdi;
    reg  tdo;
    BSCANE2 #(.JTAG_CHAIN(1)) bscan (.TCK(tck_raw), .SEL(sel), .CAPTURE(capture), .SHIFT(shift),
        .UPDATE(update), .RESET(jreset), .TDO(tdo), .TDI(tdi), .TMS(), .DRCK(), .RUNTEST());
    BUFG buft (.I(tck_raw), .O(tck));

    (* ASYNC_REG = "TRUE" *) reg [1:0] full_ff = 0;
    always @(posedge tck) full_ff <= {full_ff[0], full};

    reg         sending = 0;                   // the monitor holds a complete picture
    reg [8:0]   n = 0;                         // bits sent before the pixels, up to 256
    reg [191:0] head = 0;
    reg [14:0]  count = 0;                     // pixels taken so far
    reg [5:0]   pix = 0;
    reg [2:0]   phase = 0;
    always @* tdo = (n < 64) ? 1'b0 : (n < 256) ? head[0] : pix[0];

    always @(posedge tck)
        if (jreset) begin n <= 0; sending <= 0; count <= 0; end
        else if (sel && capture) begin
            n <= 0; phase <= 0; count <= 0; sending <= 0; addr <= part * 17'd24000;
        end else if (sel && shift) begin
            if (n != 256) n <= n + 9'd1;
            // The numbers have been steady for a long time when "full" gets here
            if (n == 63) begin
                sending <= full_ff[1];
                head <= {info, 28'd0, part, full_ff[1], 32'h56494433};
            end else head <= head >> 1;
            if (n == 255 || (n == 256 && phase == 5)) begin
                pix <= rdata; phase <= 0;
                if (count != DOTS) count <= count + 15'd1;
                if (addr != PARTS * DOTS - 1) addr <= addr + 17'd1;
            end else begin
                pix <= pix >> 1; phase <= phase + 3'd1;
            end
        end else if (sel && update) begin
            // Go on only if the whole part was read. After the last part, catch a new picture
            if (sending && count == DOTS) begin
                part <= (part == PARTS - 1) ? 3'd0 : part + 3'd1;
                if (part == PARTS - 1) again_t <= !again_t;
            end
            sending <= 0;
        end

    // ---------------- receiving a picture ----------------
    localparam HUNT = 0, WHERE = 1, MANY = 2, DATA = 3;
    reg [1:0]  state = HUNT;
    reg [30:0] word = 0;                       // the bits just before this one
    reg [4:0]  bits = 0;
    reg [13:0] next = 0, left = 0;
    wire [31:0] now = {tdi, word};
    wire [4:0]  last_bit = (state != DATA) ? 5'd31 : 5'd7;

    always @(posedge tck) begin
        load_we <= 0;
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
                    WHERE: begin next <= now[13:0]; state <= MANY; end
                    MANY:  begin left <= now[13:0]; state <= DATA; end
                    default: if (left != 0) begin
                        load_we <= 1; load_data <= now[31:24];
                        load_addr <= next; next <= next + 14'd1; left <= left - 14'd1;
                    end
                endcase
            end
        end
    end
endmodule
