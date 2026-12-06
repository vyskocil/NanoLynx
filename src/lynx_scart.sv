// SCART RGB output: the Lynx picture at its own rate, as the Lynx gave it to a TV.
//
// The 6845 already makes a 15.6 kHz / 50 Hz picture: 48K / 96K lines of 48
// characters at 0.75 MHz, 128K lines of 96 at 1.5 MHz, both 64 us (3072
// clocks of 48 MHz); 314 lines (49.76 Hz) or 312 (50.08 Hz), progressive.
// This module only follows it: its HSYNC and VSYNC make the composite sync,
// and each line the 6845 displays is shown one line later, read back from
// lynx_video_hdmi's crt_buf.
//
// Line n: at its DE rising edge the line's MA, RA, R1 and layout go to
// lynx_video_hdmi (crt_t toggles), which reads it from the video RAM into
// the bank crt_bank within a few microseconds. The DE start and length are
// measured from HSYNC. Line n+1 shows them at the same place: pixels of 8
// clocks (6 MHz, 256 a line) on the 48K, 4 clocks (12 MHz, 512) on the 128K.
// The picture is one line lower than on the Lynx, which nobody sees.
//
// The Lynx has 8 colours, one bit per gun: the pins drive the SCART inputs
// through 270 ohm (0.7 V into the TV's 75 ohm). Composite sync, active low,
// is HSYNC XNOR VSYNC, through 680 ohm to pin 20 (0.3 V).
//
// The F12 menu (the FPGA Companion's 128 x 64 display) is drawn in the
// middle of the picture: pixels of 8 clocks, one line per row, white on blue
// with a cyan frame (there are only 8 colours here: the picture around it is
// not dimmed as on HDMI). The start screen, the tape line and the debug line
// are HDMI only.
//
// Sound: the Lynx DAC (and the tape when it is heard), as on HDMI, through a
// first-order sigma-delta at 48 MHz on one pin; an RC filter outside makes
// it analog.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_scart (
    input  wire        clk,          // clk_sys, 48 MHz
    input  wire        hs,           // 6845 HSYNC and VSYNC (lynx_machine HSync / VSync)
    input  wire        vs,
    input  wire        de,           // 6845 display enable
    input  wire [13:0] ma,
    input  wire [4:0]  ra,
    input  wire [7:0]  r1,
    input  wire        m128,         // 128K video layout

    // line requests to lynx_video_hdmi, held until the next DE rising edge
    output reg         crt_t = 1'b0,
    output reg  [13:0] crt_ma = 14'd0,
    output reg  [4:0]  crt_ra = 5'd0,
    output reg  [7:0]  crt_r1 = 8'd0,
    output reg         crt_m128 = 1'b0,
    output reg         crt_bank = 1'b0,
    output reg  [6:0]  crt_raddr = 7'd0,
    input  wire [23:0] crt_q,        // one clock after crt_raddr

    // F12 menu (lynx_companion_osd)
    input  wire        osd_on,
    output reg  [9:0]  osd_addr = 10'd0,
    input  wire [7:0]  osd_byte,     // one clock after osd_addr

    input  wire [5:0]  sound,        // Lynx DAC, port 84h
    input  wire        tape_sound,

    output reg         scart_r = 1'b0,
    output reg         scart_g = 1'b0,
    output reg         scart_b = 1'b0,
    output reg         scart_csync_n = 1'b1,
    output reg         scart_audio = 1'b0
);

    //--- 6845 timing -----------------------------------------------------------------------------

    localparam [11:0] OSD_W  = 12'd1024;      // 128 pixels of 8 clocks
    localparam [9:0]  OSD_H  = 10'd64;
    localparam [11:0] FRAME_X = 12'd16;       // cyan frame: 2 menu pixels
    localparam [9:0]  FRAME_Y = 10'd2;        // and 2 lines

    reg        hs_d = 1'b0, vs_d = 1'b0, de_d = 1'b0;
    reg [11:0] cnt = 12'd0;                   // clocks since HSYNC
    reg [9:0]  vline = 10'd0;                 // lines since VSYNC

    reg        cur_de = 1'b0;                 // the line the 6845 draws now
    reg [11:0] cur_start = 12'd0, cur_len = 12'd0;
    reg        disp_de = 1'b0;                // the line shown now (the previous one)
    reg [11:0] disp_start = 12'd0, disp_len = 12'd0;
    reg        disp_bank = 1'b0, disp_m128 = 1'b0;

    // menu place: the middle of the last line with a picture, and of last frame's picture lines
    reg [11:0] osd_left = 12'd960;
    reg [9:0]  osd_top = 10'd120;
    reg [9:0]  cur_first = 10'd0, cur_last = 10'd0;
    reg        got_first = 1'b0;
    wire [9:0]  next_line = (vline == 10'h3FF) ? vline : vline + 10'd1;
    wire [10:0] mid_twice = {1'b0, cur_first} + {1'b0, cur_last};

    always @(posedge clk) begin
        hs_d <= hs;
        vs_d <= vs;
        de_d <= de;
        if (cnt != 12'hFFF)
            cnt <= cnt + 12'd1;

        if (de && !de_d) begin
            crt_ma <= ma;
            crt_ra <= ra;
            crt_r1 <= r1;
            crt_m128 <= m128;
            crt_bank <= ~crt_bank;
            crt_t <= ~crt_t;
            cur_de <= 1'b1;
            cur_start <= cnt;
            cur_len <= 12'd1;
        end else if (de && cur_len != 12'hFFF)
            cur_len <= cur_len + 12'd1;

        if (hs && !hs_d) begin
            cnt <= 12'd0;
            vline <= next_line;
            disp_de <= cur_de;
            disp_start <= cur_start;
            disp_len <= cur_len;
            disp_bank <= crt_bank;
            disp_m128 <= crt_m128;
            cur_de <= 1'b0;
            if (cur_de) begin
                osd_left <= cur_start + {1'b0, cur_len[11:1]} - (OSD_W >> 1);
                if (!got_first)
                    cur_first <= next_line;
                got_first <= 1'b1;
                cur_last <= next_line;
            end
        end

        if (vs && !vs_d) begin
            vline <= 10'd0;
            got_first <= 1'b0;
            osd_top <= got_first ? mid_twice[10:1] - (OSD_H >> 1) : 10'd120;
        end
    end

    //--- pixels ----------------------------------------------------------------------------------
    // stage 0: buffer addresses; stage 2: crt_q and osd_byte

    wire [11:0] pc    = cnt - disp_start;
    wire        act0  = disp_de && (cnt >= disp_start) && (pc < disp_len);
    wire [5:0]  char0 = disp_m128 ? pc[10:5] : pc[11:6];
    wire [2:0]  bit0  = disp_m128 ? pc[4:2] : pc[5:3];

    wire [11:0] ox = cnt - osd_left;
    wire [9:0]  oy = vline - osd_top;
    wire        text0  = osd_on && (cnt >= osd_left) && (ox < OSD_W) && (vline >= osd_top) && (oy < OSD_H);
    wire        frame0 = osd_on && ({1'b0, cnt} + {1'b0, FRAME_X} >= {1'b0, osd_left}) &&
                         ({1'b0, cnt} < {1'b0, osd_left} + {1'b0, OSD_W + FRAME_X}) &&
                         ({1'b0, vline} + {1'b0, FRAME_Y} >= {1'b0, osd_top}) &&
                         ({1'b0, vline} < {1'b0, osd_top} + {1'b0, OSD_H + FRAME_Y});

    reg       act1 = 1'b0, act2 = 1'b0, text1 = 1'b0, text2 = 1'b0, frame1 = 1'b0, frame2 = 1'b0;
    reg [2:0] bit1 = 3'd0, bit2 = 3'd0, oyb1 = 3'd0, oyb2 = 3'd0;
    reg       hs1 = 1'b0, hs2 = 1'b0, vs1 = 1'b0, vs2 = 1'b0;

    // the bit of each byte, 7 first as on HDMI; inverted here, at 3 bits: inside an index sum
    // ~bit2 would be widened to 32 bits first and land a whole byte lower
    wire [2:0] px_bit = ~bit2;

    always @(posedge clk) begin
        crt_raddr <= {disp_bank, char0};
        osd_addr <= {oy[5:3], ox[9:3]};       // u8g2 pages of 8 rows, one byte a column

        act1 <= act0;     act2 <= act1;
        bit1 <= bit0;     bit2 <= bit1;
        text1 <= text0;   text2 <= text1;
        frame1 <= frame0; frame2 <= frame1;
        oyb1 <= oy[2:0];  oyb2 <= oyb1;
        hs1 <= hs;        hs2 <= hs1;
        vs1 <= vs;        vs2 <= vs1;

        if (text2)
            {scart_r, scart_g, scart_b} <= osd_byte[oyb2] ? 3'b111 : 3'b001;
        else if (frame2)
            {scart_r, scart_g, scart_b} <= 3'b011;
        else if (act2)
            {scart_r, scart_g, scart_b} <= {crt_q[5'd16 + px_bit], crt_q[5'd8 + px_bit], crt_q[px_bit]};
        else
            {scart_r, scart_g, scart_b} <= 3'b000;
        scart_csync_n <= ~(hs2 ^ vs2);
    end

    //--- sound -----------------------------------------------------------------------------------
    // The HDMI mix moved to unsigned: 16384 + DAC x 512 +/- 3072 for the tape, 13312 to 51712.

    wire [15:0] level = (tape_sound ? 16'd19456 : 16'd13312) + {1'b0, sound, 9'd0};
    reg  [15:0] sd_acc = 16'd0;
    wire [16:0] sd_sum = {1'b0, sd_acc} + {1'b0, level};

    always @(posedge clk) begin
        sd_acc <= sd_sum[15:0];
        scart_audio <= sd_sum[16];
    end

endmodule
