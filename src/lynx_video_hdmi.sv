// Lynx picture to 1280x720 HDMI, drawn line by line from the Lynx video RAM.
//
// No frame buffer: as NanoQL's ql_video_scanout fetches each QL line from
// memory, every HDMI line here reads its Lynx line from the video RAM itself
// (port 1 of the video block RAMs, clocked at 74.25 MHz) into a two-line
// buffer during the previous line's blanking, then scales it out.
//
// The addresses are the 6845's: at each Lynx frame start (first DE after a
// VSYNC) the Lynx side captures MA (the start address the 6845 has just
// latched from R12/R13) and R1/R6/R9; the HDMI frame then walks rows of R9+1
// lines and R1 characters from there.
//   48K / 96K, 32 characters of 8 pixels: A = { MA[10:5], RA[1:0], MA[4:0] },
//   blue at { 0, A } and red at { 1, A } in bank 2 (vram2), green at
//   { !altg, A } in bank 3 (vram3), as Kyp's video_48k; a bank reads 00 while
//   the CPU holds its /CASEN with CAS blanking on (vid_off).
//   128K, 64 characters of 8 pixels (512 per line): A = { MA[11:6], RA[1:0],
//   MA[5:0] }, red in vram2, blue in vram3, green at { altg, A } in vram4, as
//   Kyp's video_128k.
//
// Rate: the Lynx 48K / 96K frame is 48 x 314 characters of 0.75 MHz,
// 49.761 Hz, that is exactly 1 492 128 clocks of 74.25 MHz (both clocks come
// from the board's 27 MHz crystal); the 128K's is 96 x 312 characters of
// 1.5 MHz, 50.080 Hz, 1 482 624 clocks.
//
// The default 50 Hz mode, as NanoQL, keeps every line the same: 750 lines of
// 1989 clocks (49.774 Hz) on the 48K / 96K, of 1977 (50.076 Hz) on the 128K.
// The picture slips one Lynx frame against the HDMI one about every 79 s
// (128K: 4 min), where a CPU write may tear. HDMI capture cards need this:
// one sold for NanoQL drew the locked mode's picture slanted, its lines being
// of changing lengths.
//
// In the locked 50 Hz mode (menu value 3) every HDMI
// frame lasts exactly that: 750 lines of 1989 or 1990 clocks (378 long ones
// spread by a Bresenham count), 1976 or 1977 on the 128K (624 long ones), so
// the picture never slips against the Lynx. On top of
// that the HDMI frame is kept in phase with the Lynx frame: each Lynx frame
// start is timed on the HDMI raster, and the error is taken out over the next
// lines by lengthening or shortening up to 2 clocks each (at most 1400 clocks
// a frame, deadbeat: the whole error is gone one frame later). Locking from
// any phase takes at most about 11 s after the Lynx starts, while a screen
// may shake a little; meanwhile, and in the other modes, the picture is right
// but a CPU write can tear across it at a moving place. Lines differ only in
// their back porch (218-223): hsync starts 449 clocks after the active area
// (437 on the 128K), given to hdmi.sv by frame_m128.
//
// Phase: the HDMI picture starts 2 HDMI lines after the Lynx's first line,
// so each frame uses the start address the 6845 latched for it.
//
// Geometry: the whole 256 (128K: 512) x 256 the Lynx video RAM can hold (the
// ROM shows 252 lines, some programs the full 256); lines and characters the
// 6845 does not display are black.
//   Original: 256 x 256 -> 864 x 704 (x 27/8, x 11/4), the Lynx's picture
//             shape (PAL square pixels are 7.375 MHz: 236:189, Lynx48_MiSTer);
//             128K 512 x 256 in the same 864 x 704 (x 27/16)
//   Wide:     256 x 256 -> 1024 x 704 (x 4, x 11/4); 128K x 2
//   With scanlines, every Lynx line takes exactly 3 HDMI lines, so the dark
//   lines are even: Lynx lines 5-244 -> HDMI lines 0-719, exactly the ROM's
//   24 text rows of 10 lines (it leaves lines 0-4 and 245-251 blank; a
//   program drawing there loses them), and Original becomes
//   256 -> 944 (x 59/16, the same 1.23:1 pixel), 128K 512 -> 944. The three
//   lines of a Lynx line are dimmed to f / 8 of their level: top, middle,
//   bottom 7/8/6, 6/8/4 or 5/8/2 for Light, Medium, Strong.
// Phase accumulators, as in NanoQL's ql_hdmi_window: nearest neighbour, or
// with smoothing on, an HDMI pixel that straddles two Lynx pixels takes both
// in proportion (the overlap is an exact fraction: eighths at x 27/8,
// sixteenths at x 27/16 and x 59/16, 32nds at x 59/32). Wide (x 4, x 2)
// never straddles.
//
// x / y count exactly like hdmi.sv's cx / cy (same reset, same line_width),
// so they can also position the OSD.
//
// SCART (lynx_scart): the same video RAM port also reads, for each line the
// 6845 displays, that Lynx line into a second two-line buffer (crt_buf), in
// the free time of the HDMI line (the HDMI fetch only takes x 1200-1330).
// lynx_scart asks for the line at its DE rising edge (crt_t toggles, crt_ma
// / crt_ra / crt_r1 / crt_m128 / crt_bank held for the whole line) and reads
// it back at 48 MHz during the next Lynx line.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_video_hdmi (
    // Lynx side (48 MHz)
    input  wire        clk_sys,
    input  wire        lynx_de,      // 6845 display enable
    input  wire        lynx_vsync,
    input  wire [13:0] lynx_ma,
    input  wire [19:0] lynx_regs,    // { R9, R6, R1 }
    input  wire        lynx_altg,    // port 80h bits, synchronized here
    input  wire [1:0]  lynx_off,     // { bank 3, bank 2 } dark
    input  wire        lynx_m128,    // 128K video layout (quasi-static: taken with each frame)

    // HDMI side (74.25 MHz)
    input  wire        clk_hdmi,
    input  wire        reset,
    input  wire [1:0]  video_mode,   // 0 50 Hz fixed lines, 1 60 Hz, 2 50 Hz standard, 3 50 Hz locked
    input  wire        video_wide,   // synchronous to clk_hdmi
    input  wire        video_smooth, // horizontal smoothing (synchronous to clk_hdmi)
    input  wire [1:0]  video_scan,   // scanlines Off / Light / Medium / Strong (synchronous)
    output reg  [13:0] vram_a2,      // video RAM port 1, read one clock later
    input  wire [7:0]  vram_q2,
    output reg  [13:0] vram_a3,
    input  wire [7:0]  vram_q3,
    output reg  [14:0] vram_a4,      // 128K green / alt green
    input  wire [7:0]  vram_q4,
    output reg  [10:0] line_width,   // to hdmi.sv: clocks in the current line
    output reg         locked,       // locked mode, phase error within 2 clocks
    output wire        frame_m128,   // the raster follows the 128K (for hdmi.sv's hsync)
    output reg  [10:0] x,
    output reg  [9:0]  y,
    output reg  [23:0] rgb,

    // SCART line requests (clk_sys, held for a Lynx line after each crt_t toggle) and read port
    input  wire        crt_t,
    input  wire [13:0] crt_ma,
    input  wire [4:0]  crt_ra,
    input  wire [7:0]  crt_r1,
    input  wire        crt_m128,
    input  wire        crt_bank,
    input  wire [6:0]  crt_raddr,    // { bank, character }, read one clk_sys later
    output reg  [23:0] crt_q         // { red, green, blue } bytes
);

    //--- Lynx frame start ------------------------------------------------------------------------

    reg        de_d = 1'b0, armed = 1'b0, snap_t = 1'b0;
    reg [13:0] snap_ma = 14'd0;
    reg [19:0] snap_regs = 20'd0;
    reg        snap_m128 = 1'b0;

    always @(posedge clk_sys) begin
        de_d <= lynx_de;
        if (lynx_vsync)
            armed <= 1'b1;
        if (lynx_de && !de_d && armed) begin
            armed <= 1'b0;
            snap_ma <= lynx_ma;              // = { R12, R13 } latched for this frame
            snap_regs <= lynx_regs;
            snap_m128 <= lynx_m128;
            snap_t <= ~snap_t;
        end
    end

    // snap_* stay put for a whole Lynx frame after each toggle
    reg [2:0]  snap_s = 3'd0;
    reg [13:0] new_ma = 14'd0;
    reg [19:0] new_regs = 20'd0;
    reg        new_m128 = 1'b0;
    reg [1:0]  altg_s = 2'd0, off2_s = 2'd0, off3_s = 2'd0;
    wire       lynx_frame = snap_s[2] != snap_s[1];

    always @(posedge clk_hdmi) begin
        snap_s <= {snap_s[1:0], snap_t};
        if (lynx_frame) begin
            new_ma <= snap_ma;
            new_regs <= snap_regs;
            new_m128 <= snap_m128;
        end
        altg_s <= {altg_s[0], lynx_altg};
        off2_s <= {off2_s[0], lynx_off[0]};
        off3_s <= {off3_s[0], lynx_off[1]};
    end

    //--- HDMI raster -----------------------------------------------------------------------------

    localparam [9:0]  FRAME_H   = 10'd750;
    // 48K / 96K: 964 608 clocks of 48 MHz = 1 492 128 = 750 x 1989 + 378
    // 128K:      958 464 clocks of 48 MHz = 1 482 624 = 750 x 1976 + 624
    // TARGET: HDMI line 6 when the Lynx frame starts
    wire [20:0] LYNX_FRAME = new_m128 ? 21'd1482624 : 21'd1492128;
    wire [20:0] HALF_FRAME = new_m128 ? 21'd741312  : 21'd746064;
    wire [20:0] TARGET     = new_m128 ? 21'd11860   : 21'd11937;
    wire [9:0]  LONG_LINES = new_m128 ? 10'd624     : 10'd378;
    wire [10:0] BASE_WIDTH = new_m128 ? 11'd1976    : 11'd1989;
    assign frame_m128 = new_m128;

    wire        lock_mode = video_mode == 2'd3;
    // fixed lines: closest to the Lynx frame (1 492 128 / 750 = 1989.5; 1 482 624 / 750 = 1976.8)
    wire [10:0] std_w     = (video_mode == 2'd1) ? 11'd1650 :                  // VIC 4
                            (video_mode == 2'd2) ? 11'd1980 :                  // VIC 19
                            new_m128 ? 11'd1977 : 11'd1989;
    wire        last_px   = x >= line_width - 11'd1;
    wire [9:0]  next_y    = (y == FRAME_H - 10'd1) ? 10'd0 : y + 10'd1;

    reg  [20:0] fpos;                  // clocks since this HDMI frame started
    reg  [9:0]  bres;
    reg  signed [11:0] pending;        // clocks still to add (+) or remove (-)

    wire signed [2:0] step = (pending >= 12'sd2) ? 3'sd2 : (pending == 12'sd1) ? 3'sd1 :
                             (pending <= -12'sd2) ? -3'sd2 : (pending == -12'sd1) ? -3'sd1 : 3'sd0;
    wire [9:0]  acc_in   = (next_y == 10'd0) ? 10'd0 : bres;
    wire [10:0] acc_sum  = {1'b0, acc_in} + {1'b0, LONG_LINES};
    wire        long_ln  = acc_sum >= 11'd750;

    // phase error, wrapped to -1/2 .. +1/2 frame: > 0 when the HDMI raster is ahead.
    // Three register stages keep the 74.25 MHz paths short; the raster does not care.
    reg               ev1 = 1'b0, ev2 = 1'b0;
    reg signed [22:0] err0, err;
    always @(posedge clk_hdmi) begin
        ev1 <= lynx_frame;
        ev2 <= ev1;
        err0 <= $signed({2'b00, fpos}) - $signed({2'b00, TARGET});
        err <= (err0 > $signed({2'b00, HALF_FRAME})) ? err0 - $signed({2'b00, LYNX_FRAME}) :
               (err0 < -$signed({2'b00, HALF_FRAME})) ? err0 + $signed({2'b00, LYNX_FRAME}) : err0;
    end
    wire        in_band    = (err >= -23'sd2) && (err <= 23'sd2);
    wire signed [11:0] correction = (err > 23'sd1400) ? 12'sd1400 : (err < -23'sd1400) ? -12'sd1400 : err[11:0];

    always @(posedge clk_hdmi) begin
        if (reset) begin
            x <= 11'd0;
            y <= 10'd0;
            fpos <= 21'd0;
            bres <= 10'd0;
            pending <= 12'sd0;
            locked <= 1'b0;
            line_width <= std_w;
        end else begin
            if (last_px) begin
                x <= 11'd0;
                y <= next_y;
                fpos <= (next_y == 10'd0) ? 21'd0 : fpos + 21'd1;
                if (lock_mode) begin
                    bres <= long_ln ? acc_sum[9:0] - 10'd750 : acc_sum[9:0];
                    line_width <= BASE_WIDTH + {10'd0, long_ln} + {{8{step[2]}}, step};
                    pending <= pending - {{9{step[2]}}, step};
                end else begin
                    line_width <= std_w;
                    pending <= 12'sd0;
                end
            end else begin
                x <= x + 11'd1;
                fpos <= fpos + 21'd1;
            end

            if (!lock_mode)
                locked <= 1'b0;
            else if (ev2) begin
                locked <= in_band;
                pending <= in_band ? 12'sd0 : correction;
            end
        end
    end

    //--- line fetch ------------------------------------------------------------------------------
    // During line y the next line's Lynx line is read into the other half of the line buffer:
    // 64 characters (the 48K uses the first 32), two clocks each. 48K: blue + green, then red;
    // 128K: red + blue + green, then nothing.

    localparam [9:0]  WIN_TOP = 10'd8;
    localparam [9:0]  WIN_H   = 10'd704;      // 256 * 11 / 4
    localparam [10:0] FETCH_X = 11'd1200;     // after the window, before the shortest line ends

    // With scanlines the walk starts 15 HDMI lines (5 Lynx lines) before the picture, in the
    // vertical blanking, and steps 4 / 12 instead of 4 / 11.
    localparam [9:0]  SCAN_TOP = 10'd735;     // 750 - 15
    wire       scan      = video_scan != 2'd0;
    wire [9:0] walk_top  = scan ? SCAN_TOP : WIN_TOP;
    wire       next_in_v = scan ? (next_y >= SCAN_TOP) || (next_y < 10'd720)
                                : (next_y >= WIN_TOP) && (next_y < WIN_TOP + WIN_H);
    wire [4:0] v_den     = scan ? 5'd12 : 5'd11;

    reg  [3:0]  phase_y;
    reg  [8:0]  src_y;                        // Lynx line of the fetched HDMI line
    reg  [8:0]  row;                          // 6845 character row of src_y
    reg  [4:0]  ra;                           // line in the row
    reg  [13:0] row_ma;                       // MA of the row's first character
    reg  [7:0]  r1;
    reg  [6:0]  r6;
    reg  [4:0]  r9;
    reg         m128;                         // 128K layout for this frame
    wire [4:0]  sum_y = {1'b0, phase_y} + 5'd4;

    reg         fetch_go, fetching;
    reg  [6:0]  fcount;
    reg         fbank;
    reg  [1:0]  line_ok;                      // per buffer half: a displayed Lynx line
    reg  [1:0]  line_ph0, line_ph1;           // per buffer half: line within the Lynx line (scanlines)
    reg         fetch_ok;

    wire [5:0]  fcol  = fcount[6:1];
    wire [13:0] col_ma = row_ma + {8'd0, fcol};
    wire [12:0] col_a48  = {col_ma[10:5], ra[1:0], col_ma[4:0]};
    wire [13:0] col_a128 = {col_ma[11:6], ra[1:0], col_ma[5:0]};

    always @(posedge clk_hdmi) begin
        if (reset) begin
            phase_y <= 4'd0;
            src_y <= 9'd0;
            row <= 9'd0;
            ra <= 5'd0;
            row_ma <= 14'd0;
            r1 <= 8'd0;
            r6 <= 7'd0;
            r9 <= 5'd0;
            m128 <= 1'b0;
            fetch_go <= 1'b0;
            fetching <= 1'b0;
            fcount <= 7'd0;
            fbank <= 1'b0;
            line_ok <= 2'b00;
            line_ph0 <= 2'd0;
            line_ph1 <= 2'd0;
            fetch_ok <= 1'b0;
        end else begin
            fetch_go <= 1'b0;
            if (x == FETCH_X) begin
                fbank <= next_y[0];
                if (next_y == walk_top) begin
                    phase_y <= 4'd0;
                    src_y <= 9'd0;
                    row <= 9'd0;
                    ra <= 5'd0;
                    row_ma <= new_ma;
                    {r9, r6, r1} <= new_regs;
                    m128 <= new_m128;
                    fetch_go <= 1'b1;
                end else if (next_in_v) begin
                    if (sum_y >= v_den) begin
                        phase_y <= sum_y[3:0] - v_den[3:0];
                        src_y <= src_y + 9'd1;
                        if (ra >= r9) begin
                            ra <= 5'd0;
                            row <= row + 9'd1;
                            row_ma <= row_ma + {6'd0, r1};
                        end else
                            ra <= ra + 5'd1;
                    end else
                        phase_y <= sum_y[3:0];
                    fetch_go <= 1'b1;
                end else
                    line_ok[next_y[0]] <= 1'b0;
            end

            if (fetch_go) begin
                fetching <= 1'b1;
                fcount <= 7'd0;
                fetch_ok <= !src_y[8] && (row < {2'b00, r6});
                line_ok[fbank] <= !src_y[8] && (row < {2'b00, r6});
                if (fbank) line_ph1 <= phase_y[3:2];  // 0, 1, 2 with scanlines (phase 0, 4, 8)
                else       line_ph0 <= phase_y[3:2];
            end else if (fetching) begin
                fcount <= fcount + 7'd1;
                if (fcount == 7'd127)
                    fetching <= 1'b0;
            end
        end
    end

    //--- SCART line fetch --------------------------------------------------------------------
    // Started only where it ends before the HDMI fetch (x < 1060) or once that is over: the two
    // never share the video RAM port. A request waits at most about 4 us and the line is read in
    // 1.7 us, long before lynx_scart shows it (one Lynx line, 64 us, later).

    reg  [2:0]  crt_s = 3'd0;
    reg         crt_pend = 1'b0, crt_fetching = 1'b0;
    reg  [6:0]  ccount = 7'd0;
    reg  [13:0] c_ma = 14'd0;
    reg  [4:0]  c_ra = 5'd0;
    reg  [7:0]  c_r1 = 8'd0;
    reg         c_m128 = 1'b0, c_bank = 1'b0;
    wire        crt_req   = crt_s[2] != crt_s[1];
    wire        crt_start = crt_pend && !crt_fetching && !fetching && !fetch_go &&
                            ((x < FETCH_X - 11'd140) || (x > FETCH_X + 11'd2));

    always @(posedge clk_hdmi) begin
        crt_s <= {crt_s[1:0], crt_t};
        if (crt_req) begin                    // crt_* have been still for several clocks
            c_ma <= crt_ma;
            c_ra <= crt_ra;
            c_r1 <= crt_r1;
            c_m128 <= crt_m128;
            c_bank <= crt_bank;
        end
        crt_pend <= crt_req || (crt_pend && !crt_start);
        if (crt_start) begin
            crt_fetching <= 1'b1;
            ccount <= 7'd0;
        end else if (crt_fetching) begin
            ccount <= ccount + 7'd1;
            if (ccount == 7'd127)
                crt_fetching <= 1'b0;
        end
    end

    wire [5:0]  ccol      = ccount[6:1];
    wire [13:0] ccol_ma   = c_ma + {8'd0, ccol};
    wire [12:0] ccol_a48  = {ccol_ma[10:5], c_ra[1:0], ccol_ma[4:0]};
    wire [13:0] ccol_a128 = {ccol_ma[11:6], c_ra[1:0], ccol_ma[5:0]};

    //--- video RAM port ----------------------------------------------------------------------
    // address stage, then a tag pipeline matching the block RAM's one-clock read
    reg [1:0] t1_v = 2'b00, t2_v = 2'b00;     // { valid, phase }
    reg [5:0] t1_col, t2_col;
    reg       t1_in, t2_in;                   // character inside R1 (and the line buffer's width)
    reg       t1_c = 1'b0, t2_c = 1'b0;       // a SCART line
    reg       t1_m, t2_m;                     // 128K layout
    reg [7:0] red_t, blue_t, green_t;
    reg [23:0] line_buf [0:127];              // { red, green, blue } bytes, 2 x 64 characters
    reg [23:0] crt_buf [0:127];               // the same for the SCART lines
    reg       wr_bank;

    wire       p_m128 = crt_fetching ? c_m128 : m128;
    wire       p_odd  = crt_fetching ? ccount[0] : fcount[0];
    wire [12:0] p_a48  = crt_fetching ? ccol_a48 : col_a48;
    wire [13:0] p_a128 = crt_fetching ? ccol_a128 : col_a128;

    always @(posedge clk_hdmi) begin
        if (fetching || crt_fetching) begin
            if (p_m128) begin
                if (!p_odd) begin
                    vram_a2 <= p_a128;                       // red
                    vram_a3 <= p_a128;                       // blue
                    vram_a4 <= {altg_s[1], p_a128};          // green, or alt green
                end
            end else begin
                vram_a2 <= {p_odd, p_a48};                   // 0 blue, then 1 red
                if (!p_odd)
                    vram_a3 <= {~altg_s[1], p_a48};          // green, or alt green
            end
        end
        t1_v <= {fetching || crt_fetching, p_odd};
        t1_c <= crt_fetching;
        t1_m <= p_m128;
        t1_col <= crt_fetching ? ccol : fcol;
        t1_in <= crt_fetching ? ({2'd0, ccol} < c_r1) && (c_m128 || !ccol[5])
                              : fetch_ok && ({2'd0, fcol} < r1) && (m128 || !fcol[5]);
        t2_v <= t1_v;
        t2_c <= t1_c;
        t2_m <= t1_m;
        t2_col <= t1_col;
        t2_in <= t1_in;
        if (fetch_go)
            wr_bank <= fbank;

        if (t2_v == 2'b10) begin
            if (t2_m) begin
                red_t <= vram_q2;
                blue_t <= vram_q3;
                green_t <= vram_q4;
            end else begin
                blue_t <= off2_s[1] ? 8'h00 : vram_q2;
                green_t <= off3_s[1] ? 8'h00 : vram_q3;
            end
        end
        if (t2_v == 2'b11 && !t2_c)
            line_buf[{wr_bank, t2_col}] <= !t2_in ? 24'h000000 :
                                           t2_m ? {red_t, green_t, blue_t} :
                                           {off2_s[1] ? 8'h00 : vram_q2, green_t, blue_t};
        if (t2_v == 2'b11 && t2_c)
            crt_buf[{c_bank, t2_col}] <= !t2_in ? 24'h000000 :
                                         t2_m ? {red_t, green_t, blue_t} :
                                         {off2_s[1] ? 8'h00 : vram_q2, green_t, blue_t};
    end

    always @(posedge clk_sys)
        crt_q <= crt_buf[crt_raddr];

    //--- scaler ----------------------------------------------------------------------------------
    // Source x advances hstep / h_den per HDMI pixel: 8 / 27 (Original), 8 / 32 (Wide),
    // 16 / 59 (Original with scanlines); twice that on the 128K's 512-pixel lines.
    // Four stages, the first one a clock ahead (it works on x + 1), so rgb still comes three
    // clocks after x / y. The geometry is registered: it only changes with the menu.

    reg         orig3 = 1'b0;
    reg  [10:0] win_l1 = 11'd207, win_r1 = 11'd1071;   // window, one pixel early
    reg  [5:0]  h_den = 6'd27;
    reg  [6:0]  hstep = 7'd8;
    reg  [1:0]  hstep_k = 2'd2;                        // 8 - log2 hstep - 3
    always @(posedge clk_hdmi) begin
        orig3 <= scan && !video_wide;
        win_l1 <= video_wide ? 11'd127 : orig3 ? 11'd167 : 11'd207;
        win_r1 <= video_wide ? 11'd1151 : orig3 ? 11'd1111 : 11'd1071;
        h_den <= video_wide ? 6'd32 : orig3 ? 6'd59 : 6'd27;
        hstep <= {orig3 && m128, orig3 ^ m128, !orig3 && !m128, 3'd0};   // 32, 16 or 8
        hstep_k <= {!orig3 && !m128, orig3 ^ m128};                    // 0, 1 or 2
    end

    wire in_h = (x >= win_l1) && (x < win_r1);
    wire in_v = scan ? (y < 10'd720) : (y >= WIN_TOP) && (y < WIN_TOP + WIN_H);

    // stage 1: where the HDMI pixel starts in the Lynx line
    reg  [5:0] phase_x;
    reg  [8:0] src_x;
    reg        area;
    reg  [3:0] f_line;                        // this line's level in eighths (scanlines)
    wire [6:0] sum_x = {1'b0, phase_x} + hstep;          // right edge of this HDMI pixel
    wire [1:0] line_ph = y[0] ? line_ph1 : line_ph0;

    always @(posedge clk_hdmi) begin
        if (reset) begin
            phase_x <= 6'd0;
            src_x <= 9'd0;
            area <= 1'b0;
            f_line <= 4'd8;
        end else begin
            area <= in_h && in_v && line_ok[y[0]];
            if (x == win_l1) begin
                phase_x <= 6'd0;
                src_x <= 9'd0;
            end else if (in_h) begin
                if (sum_x >= {1'b0, h_den}) begin
                    phase_x <= sum_x[5:0] - h_den;
                    src_x <= src_x + 9'd1;
                end else
                    phase_x <= sum_x[5:0];
            end
            if (!scan || line_ph == 2'd1)
                f_line <= 4'd8;
            else if (line_ph == 2'd0)                // top: 7, 6, 5 eighths
                f_line <= 4'd8 - {2'd0, video_scan};
            else                                     // bottom: 6, 4, 2 eighths
                f_line <= 4'd8 - {1'b0, video_scan, 1'b0};
        end
    end

    // Stage 2 reads the word holding the next Lynx pixel (src_x + 1); the current one is in it
    // too, or in the word read before (word_prev) when src_x ends a character. src_x moves less
    // than one Lynx pixel per HDMI pixel, so word_prev is always the character before.
    // It also takes the part of the HDMI pixel in that next Lynx pixel (over, of hstep).
    wire [2:0]  sx_lo  = src_x[2:0];
    wire [2:0]  nx_lo  = sx_lo + 3'd1;
    wire [5:0]  n_word = src_x[8:3] + {5'd0, &sx_lo};
    wire [6:0]  over_w = sum_x - {1'b0, h_den};

    reg [23:0] word, word_prev;
    reg [5:0]  word_a;
    reg [2:0]  bit_c, bit_n;
    reg [4:0]  over;
    reg        use_prev, straddle, area_2;
    always @(posedge clk_hdmi) begin
        word <= line_buf[{y[0], n_word}];
        word_a <= n_word;
        if (n_word != word_a)
            word_prev <= word;
        bit_c <= ~sx_lo;                              // bit 7 first, as video_48k shifted out
        bit_n <= ~nx_lo;
        use_prev <= &sx_lo;
        straddle <= sum_x > {1'b0, h_den};
        over <= over_w[4:0];
        area_2 <= area;
    end

    // Stage 3: the two Lynx pixels, and the levels. The next pixel's share in 1/256 is
    // over << (8 - log2 hstep); times f_line / 8 that is over x f_line << hstep_k.
    wire [7:0]  prod    = over * f_line;                    // at most 31 x 8
    wire [7:0]  share_n = (hstep_k == 2'd2) ? {prod[5:0], 2'b00} : (hstep_k == 2'd1) ? {prod[6:0], 1'b0} : prod;
    wire [8:0]  share_c = {f_line, 5'd0} - {1'b0, share_n};
    wire [23:0] word_c  = use_prev ? word_prev : word;

    reg [2:0]  c_px, n_px;                    // { red, green, blue }
    reg        mix, area_3;
    reg [7:0]  lvl_full, lvl_n, lvl_c;
    always @(posedge clk_hdmi) begin
        c_px <= {word_c[5'd16 + {2'd0, bit_c}], word_c[5'd8 + {2'd0, bit_c}], word_c[{2'd0, bit_c}]};
        n_px <= {word[5'd16 + {2'd0, bit_n}], word[5'd8 + {2'd0, bit_n}], word[{2'd0, bit_n}]};
        mix <= video_smooth && straddle;
        lvl_full <= f_line[3] ? 8'd255 : {f_line[2:0], 5'd0};
        lvl_n <= share_n;
        lvl_c <= share_c[7:0];
        area_3 <= area_2;
    end

    // stage 4: rgb, three clocks after x / y as before
    wire [23:0] mixed;
    genvar ch;
    generate
        for (ch = 0; ch < 3; ch = ch + 1) begin : g_level
            assign mixed[8 * ch +: 8] = (mix && c_px[ch] != n_px[ch]) ? (n_px[ch] ? lvl_n : lvl_c)
                                                                      : (c_px[ch] ? lvl_full : 8'd0);
        end
    endgenerate
    always @(posedge clk_hdmi)
        rgb <= area_3 ? mixed : 24'h000000;

endmodule
