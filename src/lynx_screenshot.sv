// Screenshots for NanoLynx Assistant (F11), over NanoQL Link.
//
// NanoLynx has no frame buffer: the computer reads the characters the 6845 shows from the video
// RAM and draws the picture itself. The BL616 (NanoQL firmware) passes a NanoQL Link request of up
// to 17 bytes to SPI target 4 as it is, and returns what the FPGA answers. The first byte is the
// command, the answer comes with the bytes after it:
//   20h  information: "LX1", { held, settled, menu[4:0], 128K }, R1, R6, R9, MA high, MA low (MA
//        and R1 / R6 / R9 as the 6845 had them at the last frame start; menu: the Display settings,
//        for the computer to draw the picture with them)
//   21h  hold: the Lynx is paused, so that the whole picture is of one moment
//   22h  end: the Lynx goes on
//   23h  sequence, { RA[1:0], MA[13:8] }, MA[7:0], then 13 bytes: asks for the 5 characters from
//        that address. The answer is the block asked for by the request before: its sequence
//        number, then 5 x { red, green, blue }. The block is read when the 17 bytes are over.
// These commands and the signature are not NanoQL's (11h-13h, "SC1"): its tools must not take a
// Lynx for a QL.
//
// Held, the Lynx is released HOLD_CLOCKS after the last byte of the link, so that a computer that
// disappears cannot leave it stopped. "Settled" comes two frame starts after the hold: the
// information is then that of the picture on display.
//
// CAS blanking (48K / 96K): the ROM darkens a bank for a moment each time it writes to it. The
// pause could fall there and take the bank's colours from the whole picture, when the screen only
// shows a few dark marks. While the Lynx is held, a bank is dark only if it was on most of the last
// lines (a counter up or down at each line); the HDMI picture follows the same choice.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_screenshot #(
    parameter integer HOLD_CLOCKS = 96_000_000        // 2 s
) (
    input  wire        clk,            // 48 MHz
    input  wire        reset,

    // NanoQL Link (mcu_spi target 4)
    input  wire        data_strobe,
    input  wire        data_start,
    input  wire [7:0]  data_in,
    output reg  [7:0]  data_out,

    // Lynx
    output reg         hold,           // pause the Lynx
    input  wire        lynx_de,        // 6845 display enable
    input  wire [1:0]  lynx_off,       // { bank 3, bank 2 } dark (lynx_48k)
    input  wire [4:0]  menu,           // { Wide, Smoothing, x3 cropped, Scanlines[1:0] }
    output wire [1:0]  video_off,      // the same for lynx_video_hdmi, steadied while held

    // lynx_video_hdmi: 6845 state at the last frame start (frame_t toggles then)
    input  wire        frame_t,
    input  wire [13:0] frame_ma,
    input  wire [19:0] frame_regs,     // { R9, R6, R1 }
    input  wire        frame_m128,
    // and the block of 5 characters: shot_t toggles to ask, shot_done takes its value once read
    output reg         shot_t,
    output reg  [13:0] shot_ma,
    output reg  [1:0]  shot_ra,
    input  wire        shot_done,
    output reg  [2:0]  shot_raddr,
    input  wire [23:0] shot_q          // { red, green, blue } bytes
);

    localparam [7:0] CMD_INFO = 8'h20, CMD_HOLD = 8'h21, CMD_END = 8'h22, CMD_READ = 8'h23;

    //--- frames since the hold, steady CAS blanking ----------------------------------------------

    reg        frame_d = 1'b0, de_d = 1'b0;
    reg [1:0]  frames;
    wire       settled = frames[1];
    reg [7:0]  dark2 = 8'd0, dark3 = 8'd0;
    assign video_off = hold ? {dark3[7], dark2[7]} : lynx_off;

    function automatic [7:0] count;           // up to 255 or down to 0
        input [7:0] value;
        input       up;
        count = up ? (&value ? value : value + 8'd1) : (|value ? value - 8'd1 : value);
    endfunction

    always @(posedge clk) begin
        de_d <= lynx_de;
        if (lynx_de && !de_d && !hold) begin
            dark2 <= count(dark2, lynx_off[0]);
            dark3 <= count(dark3, lynx_off[1]);
        end
    end

    //--- link --------------------------------------------------------------------------------------

    reg [7:0]  command, sequence_in, tag;
    reg [4:0]  index;                          // of the byte that comes now
    reg [1:0]  plane;
    reg [1:0]  done_s;
    reg        asked;
    reg [26:0] idle;

    reg [7:0]  info;
    always @(*)
        case (index)
            5'd1: info = 8'h58;                // X
            5'd2: info = 8'h31;                // 1
            5'd3: info = {hold, settled, menu, frame_m128};
            5'd4: info = frame_regs[7:0];
            5'd5: info = {1'b0, frame_regs[14:8]};
            5'd6: info = {3'd0, frame_regs[19:15]};
            5'd7: info = {2'd0, frame_ma[13:8]};
            5'd8: info = frame_ma[7:0];
            default: info = 8'h00;
        endcase

    always @(posedge clk) begin
        frame_d <= frame_t;                    // frame_t is a clk register
        done_s <= {done_s[0], shot_done};
        if (reset) begin
            data_out <= 8'h00;
            hold <= 1'b0;
            frames <= 2'd0;
            shot_t <= 1'b0;
            shot_ma <= 14'd0;
            shot_ra <= 2'd0;
            shot_raddr <= 3'd0;
            command <= 8'h00;
            sequence_in <= 8'h00;
            tag <= 8'h00;
            index <= 5'd0;
            plane <= 2'd0;
            asked <= 1'b0;
            idle <= 27'd0;
        end else begin
            if (frame_d != frame_t && !settled)
                frames <= frames + 2'd1;
            if (asked && done_s[1] == shot_t) begin
                asked <= 1'b0;
                tag <= sequence_in;
            end

            if (data_strobe)
                idle <= 27'd0;
            else if (idle == HOLD_CLOCKS - 1)
                hold <= 1'b0;
            else
                idle <= idle + 27'd1;

            if (data_strobe && data_start) begin
                command <= data_in;
                index <= 5'd1;
                plane <= 2'd0;
                shot_raddr <= 3'd0;
                data_out <= (data_in == CMD_INFO) ? 8'h4c /* L */ : (data_in == CMD_READ) ? tag : 8'h00;
                if (data_in == CMD_HOLD) begin
                    hold <= 1'b1;
                    frames <= 2'd0;
                end
                if (data_in == CMD_END)
                    hold <= 1'b0;
            end else if (data_strobe) begin
                if (!(&index))
                    index <= index + 5'd1;
                if (command == CMD_INFO)
                    data_out <= info;
                else if (command == CMD_READ) begin
                    data_out <= plane == 2'd0 ? shot_q[23:16] : plane == 2'd1 ? shot_q[15:8] : shot_q[7:0];
                    plane <= (plane == 2'd2) ? 2'd0 : plane + 2'd1;
                    if (plane == 2'd2)
                        shot_raddr <= shot_raddr + 3'd1;
                    case (index)
                        5'd1: sequence_in <= data_in;
                        5'd2: {shot_ra, shot_ma[13:8]} <= data_in;
                        5'd3: shot_ma[7:0] <= data_in;
                        5'd16: begin           // the former block has been sent
                            shot_t <= ~shot_t;
                            asked <= 1'b1;
                        end
                        default: ;
                    endcase
                end else
                    data_out <= 8'h00;
            end
        end
    end

endmodule
