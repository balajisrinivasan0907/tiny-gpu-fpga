// Cora Z7 system: video card + test monitor + USB (JTAG) link to the laptop.
// Pictures go to the laptop, typed keys come back in the same transfers.
module board_top (
    input  wire clk,                       // 125 MHz board clock
    input  wire [1:0] btn,                 // 0 = right, 1 = left
    output reg  led0_g                     // blinks about once a second
);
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

    (* ASYNC_REG = "TRUE" *) reg [1:0] btn_a, btn_b;
    always @(posedge clk25) begin btn_a <= btn; btn_b <= btn_a; end

    // ---------------- video card and monitor ----------------
    wire hsync, vsync, key_ready, full;
    wire [2:0]  rgb;
    wire [15:0] line_len, line_count, hs_width, vs_width;
    wire [31:0] errors, frames;
    reg  again;
    reg  [7:0] key;
    reg  key_valid;
    video_card card (.clk(clk25), .rst(rst), .btn(btn_b), .key(key), .key_valid(key_valid),
        .key_ready(key_ready), .hsync(hsync), .vsync(vsync), .rgb(rgb));

    wire tck;
    wire [18:0] raddr;
    wire [2:0]  rdata;
    monitor mon (.clk(clk25), .rst(rst), .hsync(hsync), .vsync(vsync), .rgb(rgb), .again(again),
        .full(full), .line_len(line_len), .line_count(line_count), .hs_width(hs_width),
        .vs_width(vs_width), .errors(errors), .frames(frames),
        .rclk(tck), .raddr(raddr), .rdata(rdata));

    // The numbers sent with a picture are the ones from when it was complete
    reg [127:0] info;
    reg         full_old;
    always @(posedge clk25) begin
        full_old <= full;
        if (full && !full_old) info <= {frames, errors, vs_width, line_count, hs_width, line_len};
    end

    reg [3:0] dim;
    always @(posedge clk25)
        if (rst) begin dim <= 0; led0_g <= 0; end
        else begin dim <= dim + 1; led0_g <= frames[5] && (dim == 0); end

    // ---------------- keys and "again", coming from the JTAG clock ----------------
    reg         keys_t = 0, again_t = 0;       // change when something new is ready
    reg [255:0] keys_in = 0;                   // up to 32 keys, 0 = none
    (* ASYNC_REG = "TRUE" *) reg [1:0] keys_ff, again_ff;
    reg         keys_old, again_old;
    reg [255:0] keys;
    reg [5:0]   left;
    always @(posedge clk25)
        if (rst) begin
            keys_ff <= 0; again_ff <= 0; keys_old <= 0; again_old <= 0;
            keys <= 0; left <= 0; key_valid <= 0; key <= 0; again <= 0;
        end else begin
            keys_ff  <= {keys_ff[0], keys_t};
            again_ff <= {again_ff[0], again_t};
            keys_old <= keys_ff[1]; again_old <= again_ff[1];
            again    <= again_ff[1] != again_old;

            key_valid <= 0;
            if (keys_ff[1] != keys_old) begin keys <= keys_in; left <= 32; end
            else if (left != 0 && key_ready && !key_valid) begin
                key <= keys[7:0]; key_valid <= (keys[7:0] != 0);
                keys <= keys >> 8; left <= left - 6'd1;
            end
        end

    // ---------------- JTAG (USER1) ----------------
    // A picture is sent in 4 parts of 120 lines. Bits sent for each part:
    //   64 zeros, "VID1", {part, full}, 4 x 32 bits of numbers, 76800 pixels of 3 bits
    // Bits received: "KEYS", then 32 characters of 8 bits
    wire tck_raw, sel, capture, shift, update, jreset, tdi;
    reg  tdo;
    BSCANE2 #(.JTAG_CHAIN(1)) bscan (.TCK(tck_raw), .SEL(sel), .CAPTURE(capture), .SHIFT(shift),
        .UPDATE(update), .RESET(jreset), .TDO(tdo), .TDI(tdi), .TMS(), .DRCK(), .RUNTEST());
    BUFG buft (.I(tck_raw), .O(tck));

    (* ASYNC_REG = "TRUE" *) reg [1:0] full_ff = 0;
    always @(posedge tck) full_ff <= {full_ff[0], full};

    reg [1:0]   part = 0;
    reg         sending = 0;                   // the monitor held a complete picture
    reg [8:0]   n = 0;                         // bits sent before the pixels, up to 256
    reg [191:0] head = 0;
    reg [16:0]  count = 0;                     // pixels of this part taken so far
    reg [18:0]  addr = 0;
    reg [2:0]   pix = 0;
    reg [1:0]   phase = 0;
    assign raddr = addr;
    always @* tdo = (n < 64) ? 1'b0 : (n < 256) ? head[0] : pix[0];

    reg [31:0] word = 0;
    reg        found = 0;
    reg [8:0]  got = 0;

    always @(posedge tck)
        if (jreset) begin n <= 0; found <= 0; sending <= 0; count <= 0; end
        else if (sel && capture) begin
            n <= 0; phase <= 0; count <= 0; sending <= 0; word <= 0; found <= 0; got <= 0;
            addr <= part * 19'd76800;
        end else if (sel && shift) begin
            if (n != 256) n <= n + 9'd1;
            // The numbers have been steady for a long time when "full" gets here
            if (n == 63) begin
                sending <= full_ff[1];
                head <= {info, 29'd0, part, full_ff[1], 32'h56494431};
            end else head <= head >> 1;
            if (n == 255 || (n == 256 && phase == 2)) begin
                pix <= rdata; addr <= addr + 19'd1; phase <= 0;
                if (count != 76800) count <= count + 17'd1;
            end else begin
                pix <= pix >> 1; phase <= phase + 2'd1;
            end

            word <= {tdi, word[31:1]};
            if (!found) found <= ({tdi, word[31:1]} == 32'h4B455953);
            else if (got != 256) begin
                keys_in <= {tdi, keys_in[255:1]}; got <= got + 9'd1;
                if (got == 255) keys_t <= !keys_t;
            end
        end else if (sel && update) begin
            // Go on only if the whole part was read. After part 3, catch a new picture
            if (sending && count == 76800) begin
                part <= part + 2'd1;
                if (part == 3) again_t <= !again_t;
            end
            sending <= 0;
        end
endmodule
