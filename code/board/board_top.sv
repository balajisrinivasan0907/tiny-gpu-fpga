// Cora Z7 system: programmable GPU + 3 picture memories + performance
// counters + picture readout through the USB (JTAG) cable.
module board_top #(
    parameter PROGRAM  = "dodge.hex",
    parameter TICK_DIV = 833333            // 50 MHz / 833333 = 60 frames per second
) (
    input  wire clk,                       // 125 MHz board clock
    input  wire [1:0] btn,                 // 0 = right, 1 = left
    output reg  led0_g                     // blinks about once a second
);
    // ---------------- 50 MHz clock and reset ----------------
    wire clk50_raw, clk50, fb, locked;
    MMCME2_BASE #(.CLKIN1_PERIOD(8.0), .CLKFBOUT_MULT_F(8.0), .CLKOUT0_DIVIDE_F(20.0)) mmcm (
        .CLKIN1(clk), .CLKFBIN(fb), .CLKFBOUT(fb), .CLKOUT0(clk50_raw),
        .LOCKED(locked), .RST(1'b0), .PWRDWN(1'b0));
    BUFG buf50 (.I(clk50_raw), .O(clk50));

    (* ASYNC_REG = "TRUE" *) reg [2:0] rst_ff = 3'b111;
    always @(posedge clk50 or negedge locked)
        if (!locked) rst_ff <= 3'b111;
        else         rst_ff <= {rst_ff[1:0], 1'b0};
    wire rst = rst_ff[2];

    (* ASYNC_REG = "TRUE" *) reg [1:0] btn_a, btn_b;
    always @(posedge clk50) begin btn_a <= btn; btn_b <= btn_a; end

    // ---------------- GPU ----------------
    wire plot, frame_done, frame_wait, fetching;
    wire [8:0] x;
    wire [7:0] y;
    wire [2:0] color;
    reg  frame_go;
    tiny_gpu #(.PROGRAM(PROGRAM)) gpu (.clk(clk50), .rst(rst), .frame_go(frame_go), .btn(btn_b),
        .plot(plot), .x(x), .y(y), .color(color), .frame_done(frame_done),
        .frame_wait(frame_wait), .fetching(fetching));

    // ---------------- three picture memories ----------------
    // The GPU draws in "back". "latest" is the newest finished picture.
    // "held" is the one being sent to the laptop, and is never drawn over.
    // So the game keeps running at 60 frames per second however slow USB is.
    reg [1:0] back, latest, held;
    reg       reading_t = 0;               // from the JTAG clock
    (* ASYNC_REG = "TRUE" *) reg [1:0] reading_ff;
    reg       reading_old;
    always @(posedge clk50) begin reading_ff <= {reading_ff[0], reading_t}; reading_old <= reading_ff[1]; end
    wire       read_start = reading_ff[1] && !reading_old;
    wire [1:0] keep = read_start ? latest : held;

    reg        clearing, we;
    reg [16:0] clear_addr, waddr;
    reg [2:0]  wdata;
    always @(posedge clk50) begin
        we    <= clearing || plot;
        waddr <= clearing ? clear_addr : {1'b0, y, 8'd0} + {3'd0, y, 6'd0} + x;   // y*320 + x
        wdata <= clearing ? 3'd0 : color;
    end

    wire tck;
    reg  [16:0] raddr;
    wire [2:0]  rdata [0:2];
    genvar g;
    generate for (g = 0; g < 3; g = g + 1) begin : pic
        picture_ram ram (.wclk(clk50), .we(we && back == g), .waddr(waddr), .wdata(wdata),
                         .rclk(tck), .raddr(raddr), .rdata(rdata[g]));
    end endgenerate

    // ---------------- frame control and performance counters ----------------
    localparam RUN = 0, SHOW = 1, CLEAR = 2, GO = 3;
    reg [1:0]  state;
    reg [19:0] tick;
    reg        tick_due;
    reg [31:0] frame, draw_clocks, pixels, instrs, clear_clocks;
    reg [159:0] info, info_held;           // counters for "latest" and "held"

    always @(posedge clk50)
        if (rst) begin
            state <= RUN; frame_go <= 0; clearing <= 0; clear_addr <= 0;
            back <= 0; latest <= 1; held <= 1; info <= 0; info_held <= 0;
            tick <= 0; tick_due <= 0;
            frame <= 1; draw_clocks <= 0; pixels <= 0; instrs <= 0; clear_clocks <= 0;
        end else begin
            if (tick == TICK_DIV - 1) begin tick <= 0; tick_due <= 1; end
            else tick <= tick + 1;
            if (read_start) begin held <= latest; info_held <= info; end

            case (state)
                RUN: begin
                    draw_clocks <= draw_clocks + 1;
                    if (plot)     pixels <= pixels + 1;
                    if (fetching) instrs <= instrs + 1;
                    if (frame_wait) state <= SHOW;
                end
                SHOW: if (tick_due) begin
                    tick_due <= 0;
                    info   <= {clear_clocks, instrs, pixels, draw_clocks, frame};
                    latest <= back;
                    // Draw next in a memory that is not on show and not being sent
                    back   <= (back != 0 && keep != 0) ? 2'd0 :
                              (back != 1 && keep != 1) ? 2'd1 : 2'd2;
                    frame  <= frame + 1;
                    draw_clocks <= 0; pixels <= 0; instrs <= 0; clear_clocks <= 0;
                    clear_addr <= 0;
                    state <= CLEAR;
                end
                CLEAR: begin
                    clearing     <= (clear_clocks < 76800);
                    clear_addr   <= clearing ? clear_addr + 17'd1 : 17'd0;
                    clear_clocks <= clear_clocks + 1;
                    if (clear_clocks == 76800) begin frame_go <= 1; state <= GO; end
                end
                default: begin frame_go <= 0; state <= RUN; end
            endcase
        end

    reg [3:0] dim;
    always @(posedge clk50)
        if (rst) begin dim <= 0; led0_g <= 0; end
        else begin dim <= dim + 1; led0_g <= frame[5] && (dim == 0); end

    // ---------------- readout over JTAG (USER1) ----------------
    // Bits sent: 64 zeros, "GPU1", 5 counters of 32 bits, 76800 pixels of 3 bits
    wire tck_raw, sel, capture, shift, update, jreset;
    reg  tdo;
    BSCANE2 #(.JTAG_CHAIN(1)) bscan (.TCK(tck_raw), .SEL(sel), .CAPTURE(capture), .SHIFT(shift),
        .UPDATE(update), .RESET(jreset), .TDO(tdo), .TDI(), .TMS(), .DRCK(), .RUNTEST());
    BUFG buft (.I(tck_raw), .O(tck));

    reg [8:0]   n;                         // bits sent before the pixels, up to 256
    reg [191:0] head;
    reg [2:0]   pix;
    reg [1:0]   phase;
    wire [2:0]  rnow = (held == 0) ? rdata[0] : (held == 1) ? rdata[1] : rdata[2];
    always @* tdo = (n < 64) ? 1'b0 : (n < 256) ? head[0] : pix[0];

    always @(posedge tck)
        if (jreset || (sel && update)) reading_t <= 0;
        else if (sel && capture) begin
            reading_t <= 1; n <= 0; raddr <= 0; phase <= 0;
        end else if (sel && shift) begin
            if (n != 256) n <= n + 1;
            // "held" and its counters have been steady for a long time by now
            if (n == 63) head <= {info_held, 32'h47505531};
            else         head <= head >> 1;
            if (n == 255 || (n == 256 && phase == 2)) begin
                pix <= rnow; raddr <= raddr + 17'd1; phase <= 0;
            end else begin
                pix <= pix >> 1; phase <= phase + 2'd1;
            end
        end
endmodule

module picture_ram (
    input  wire wclk, we,
    input  wire [16:0] waddr,
    input  wire [2:0]  wdata,
    input  wire rclk,
    input  wire [16:0] raddr,
    output reg  [2:0]  rdata
);
    (* ram_style = "block" *) reg [2:0] mem [0:76799];
    always @(posedge wclk) if (we) mem[waddr] <= wdata;
    always @(posedge rclk) rdata <= mem[raddr];
endmodule
