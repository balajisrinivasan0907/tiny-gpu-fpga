// Cora Z7 system: video card + test monitor + USB (JTAG) link to the laptop.
// One transfer brings a new picture in and takes the monitor's picture out.
module board_top #(parameter DEBOUNCE = 17) (
    input  wire clk,                       // 125 MHz board clock
    input  wire btn0,                      // next photo or video
    output reg  led0_g                     // blinks about once a second
);
    localparam DOTS = 7500;                // 100 x 75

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
    reg         load_we = 0, load_page = 1, load_done = 0;
    reg  [13:0] load_addr = 0;
    reg  [5:0]  load_data = 0;
    reg  [15:0] load_number = 0;
    reg         reading = 0;
    reg  [13:0] addr = 0;
    wire hsync, vsync, load_seen, have, page;
    wire [5:0]   rgb, rdata;
    wire [15:0]  number;
    wire [159:0] info;
    wire [31:0]  frames;
    vga card (.clk(clk10), .rst(rst), .load_clk(tck), .load_we(load_we), .load_page(load_page),
        .load_addr(load_addr), .load_data({2'b00, load_data}), .load_done(load_done), .load_number(load_number),
        .load_seen(load_seen), .number(number),
        .hs(hsync), .vs(vsync), .red(rgb[5:4]), .green(rgb[3:2]), .blue(rgb[1:0]));
    monitor mon (.clk(clk10), .rst(rst), .hs(hsync), .vs(vsync), .rgb(rgb), .number(number),
        .reading(reading), .have(have), .page(page), .info(info), .frames(frames),
        .line_len(), .line_count(), .hs_width(), .vs_width(), .errors(),
        .rclk(tck), .raddr(addr), .rdata(rdata));

    reg [3:0] dim;
    always @(posedge clk10)
        if (rst) begin dim <= 0; led0_g <= 0; end
        else begin dim <= dim + 4'd1; led0_g <= frames[5] && (dim == 0); end

    // ---------------- button BTN0 ----------------
    // A real button bounces: one press looks like many. It only counts after it
    // has stayed the same for 2^17 clocks (13 ms). The laptop reads the count.
    (* ASYNC_REG = "TRUE" *) reg [1:0] btn_ff = 0;
    reg                down = 0;
    reg [DEBOUNCE-1:0] hold = 0;
    reg [3:0]          presses = 0, gray = 0;
    always @(posedge clk10) begin
        btn_ff <= {btn_ff[0], btn0};
        gray   <= presses ^ (presses >> 1);    // only one bit changes per press, so it crosses safely
        if (rst) begin down <= 0; hold <= 0; presses <= 0; end
        else if (btn_ff[1] == down) hold <= 0;
        else if (&hold) begin
            down <= btn_ff[1]; hold <= 0;
            if (btn_ff[1]) presses <= presses + 4'd1;
        end else hold <= hold + 1'b1;
    end

    // ---------------- JTAG (USER1) ----------------
    // Sent:      64 zeros, "VID4", {presses, busy, have}, 5 x 32 bits of numbers, 32 zeros, 7500 dots of 6 bits
    // Received:  "LOAD", picture number (32 bits), 7500 dots of 6 bits
    // Busy means that the last picture is loaded but not on the screen yet.
    wire tck_raw, sel, capture, shift, update, jreset, tdi;
    reg  tdo;
    BSCANE2 #(.JTAG_CHAIN(1)) bscan (.TCK(tck_raw), .SEL(sel), .CAPTURE(capture), .SHIFT(shift),
        .UPDATE(update), .RESET(jreset), .TDO(tdo), .TDI(tdi), .TMS(), .DRCK(), .RUNTEST());
    BUFG buft (.I(tck_raw), .O(tck));

    (* ASYNC_REG = "TRUE" *) reg [1:0] have_ff = 0, seen_ff = 0;
    always @(posedge tck) begin have_ff <= {have_ff[0], have}; seen_ff <= {seen_ff[0], load_seen}; end
    wire busy = (load_done != seen_ff[1]);
    (* ASYNC_REG = "TRUE" *) reg [3:0] gray_1 = 0, gray_2 = 0;
    always @(posedge tck) begin gray_1 <= gray; gray_2 <= gray_1; end
    wire [3:0] pressed = {gray_2[3], ^gray_2[3:2], ^gray_2[3:1], ^gray_2};

    reg [8:0]   n = 0;                         // bits sent before the dots, up to 320
    reg [255:0] head = 0;
    reg [5:0]   pix = 0;
    reg [2:0]   phase = 0;
    always @* tdo = (n < 64) ? 1'b0 : (n < 320) ? head[0] : pix[0];

    always @(posedge tck)
        if (jreset) begin n <= 0; reading <= 0; end
        else if (sel && capture) begin n <= 0; phase <= 0; reading <= 1; end
        else if (sel && shift) begin
            if (n != 320) n <= n + 9'd1;
            // "reading" was set 64 bits ago, so the page and its numbers stand still
            if (n == 63) begin
                head <= {32'd0, info, 26'd0, pressed, busy, have_ff[1], 32'h56494434};
                addr <= {page, 13'd0};
            end else head <= head >> 1;
            if (n == 319 || (n == 320 && phase == 5)) begin
                pix <= rdata; phase <= 0; addr[12:0] <= addr[12:0] + 13'd1;
            end else begin pix <= pix >> 1; phase <= phase + 3'd1; end
        end else if (sel && update) reading <= 0;

    // ---------------- receiving a picture ----------------
    localparam HUNT = 0, NUMBER = 1, DATA = 2, FINISHED = 3;
    reg [1:0]  state = HUNT;
    reg [30:0] word = 0;                       // the bits just before this one
    reg [4:0]  bits = 0;
    reg [6:0]  col = 0, row = 0;
    wire [31:0] now = {tdi, word};

    always @(posedge tck) begin
        load_we <= 0;
        if (jreset || (sel && capture)) begin state <= HUNT; bits <= 0; word <= 0; end
        else if (sel && shift) begin
            word <= now[31:1];
            case (state)
                HUNT: begin
                    bits <= 0; col <= 0; row <= 0;
                    if (now == 32'h4C4F4144) state <= busy ? FINISHED : NUMBER;    // never write a page in use
                end
                NUMBER: begin
                    bits <= bits + 5'd1;
                    if (bits == 31) begin load_number <= now[15:0]; state <= DATA; end
                end
                DATA:
                    if (bits != 5) bits <= bits + 5'd1;
                    else begin
                        bits <= 0; load_we <= 1; load_data <= now[31:26]; load_addr <= {row, col};
                        col <= (col == 99) ? 7'd0 : col + 7'd1;
                        if (col == 99) row <= row + 7'd1;
                        if (col == 99 && row == 74) state <= FINISHED;
                    end
                default: ;
            endcase
        end
        // One clock after the last dot was written, ask the card to show it
        if (load_we && load_addr == {7'd74, 7'd99}) begin load_done <= !load_done; load_page <= !load_page; end
    end
endmodule
