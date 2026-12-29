// Lynx picture to 1280x720 HDMI, drawn line by line from the Lynx video RAM.
//
// No frame buffer: as NanoQL's ql_video_scanout fetches each QL line from
// memory, every HDMI line here reads its Lynx line from the video RAM itself
// (port 1 of the video block RAMs, clocked at 74.25 MHz) into a two-line
// buffer during the previous line's blanking (with all-lines scanlines, the
// next Lynx line too), then scales it out.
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
//   Scanlines, all lines (default, as NanoQL): the same geometry, all 256
//   lines shown. Each Lynx line has a brightness profile, full in the middle
//   and dark at its edges, and each HDMI line takes the exact light of the
//   parts of the one or two Lynx lines it covers (a Lynx line is 2.75 HDMI
//   lines, so the dark lines beat slightly, every 11 HDMI lines). The next
//   Lynx line is read too, into line_buf2.
//   Scanlines x 3: every Lynx line takes exactly 3 HDMI lines, so the dark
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
// Screenshots (lynx_screenshot): between two SCART lines, the same reader takes 5 characters from
// any 6845 address into shot_buf, with the colours, the alt green and the dark banks of the picture.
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
    input  wire        video_scan3,  // scanlines x 3 (even, cropped) instead of all lines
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
    output reg  [23:0] crt_q,        // { red, green, blue } bytes

    // screenshots (clk_sys): 6845 state at the last Lynx frame start, blocks of 5 characters
    output wire        frame_t,      // toggles at each frame start
    output wire [13:0] frame_ma,
    output wire [19:0] frame_regs,
    output wire        frame_128k,
    input  wire        shot_t,       // toggles to ask for the block at shot_ma / shot_ra
    input  wire [13:0] shot_ma,
    input  wire [1:0]  shot_ra,
    output reg         shot_done,    // = shot_t once the block is in the buffer
    input  wire [2:0]  shot_raddr,   // character of the block
    output wire [23:0] shot_q        // { red, green, blue } bytes, no clock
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

    assign frame_t = snap_t;
    assign frame_ma = snap_ma;
    assign frame_regs = snap_regs;
    assign frame_128k = snap_m128;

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

    // With x 3 scanlines the walk starts 15 HDMI lines (5 Lynx lines) before the picture, in
    // the vertical blanking, and steps 4 / 12 instead of 4 / 11. With all-lines scanlines it
    // walks as without, and also reads the next Lynx line into line_buf2.
    localparam [9:0]  SCAN_TOP = 10'd735;     // 750 - 15
    wire       scan      = video_scan != 2'd0;
    wire       scan3     = scan && video_scan3;
    wire       scanf     = scan && !video_scan3;
    wire [9:0] walk_top  = scan3 ? SCAN_TOP : WIN_TOP;
    wire       next_in_v = scan3 ? (next_y >= SCAN_TOP) || (next_y < 10'd720)
                                 : (next_y >= WIN_TOP) && (next_y < WIN_TOP + WIN_H);
    wire [4:0] v_den     = scan3 ? 5'd12 : 5'd11;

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
    reg  [7:0]  fcount;                       // bit 7: the second Lynx line (all-lines scanlines)
    reg         fbank, ftwo;
    reg  [1:0]  line_ok;                      // per buffer half: a displayed Lynx line
    reg  [3:0]  line_p0, line_p1;             // per buffer half: phase_y, where the HDMI line starts
    reg         fetch_ok, fetch_ok2;

    // the Lynx line after src_y
    wire        n_wrap   = ra >= r9;
    wire [4:0]  ra_n     = n_wrap ? 5'd0 : ra + 5'd1;
    wire [8:0]  row_n    = n_wrap ? row + 9'd1 : row;
    wire [13:0] row_ma_n = n_wrap ? row_ma + {6'd0, r1} : row_ma;
    wire [8:0]  src_y_n  = src_y + 9'd1;

    wire        fsec  = fcount[7];
    wire [5:0]  fcol  = fcount[6:1];
    wire [13:0] col_ma = (fsec ? row_ma_n : row_ma) + {8'd0, fcol};
    wire [1:0]  col_ra = fsec ? ra_n[1:0] : ra[1:0];
    wire [12:0] col_a48  = {col_ma[10:5], col_ra, col_ma[4:0]};
    wire [13:0] col_a128 = {col_ma[11:6], col_ra, col_ma[5:0]};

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
            fcount <= 8'd0;
            fbank <= 1'b0;
            ftwo <= 1'b0;
            line_ok <= 2'b00;
            line_p0 <= 4'd0;
            line_p1 <= 4'd0;
            fetch_ok <= 1'b0;
            fetch_ok2 <= 1'b0;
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
                fcount <= 8'd0;
                ftwo <= scanf;
                fetch_ok <= !src_y[8] && (row < {2'b00, r6});
                fetch_ok2 <= !src_y_n[8] && (row_n < {2'b00, r6});
                line_ok[fbank] <= !src_y[8] && (row < {2'b00, r6});
                if (fbank) line_p1 <= phase_y;
                else       line_p0 <= phase_y;
            end else if (fetching) begin
                fcount <= fcount + 8'd1;
                if (fcount[6:0] == 7'd127 && (fsec || !ftwo))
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
    wire        port_free = !crt_fetching && !fetching && !fetch_go &&
                            ((x < FETCH_X - 11'd140) || (x > FETCH_X + 11'd2));
    wire        crt_start = crt_pend && port_free;

    // A screenshot block goes when no SCART line waits. A SCART request during its 10 clocks takes
    // c_* over: the block is then read again after the SCART line.
    localparam [2:0] SHOT_LAST = 3'd4;        // 5 characters
    reg  [2:0]  shot_s = 3'd0;
    reg         shot_pend = 1'b0, shot_run = 1'b0, shot_bad = 1'b0;
    wire        shot_start = shot_pend && !crt_pend && !crt_req && port_free;
    wire        shot_end;                     // its last character is in shot_buf
    wire        fetch_last = shot_run ? (ccount[3:0] == {SHOT_LAST, 1'b1}) : (ccount == 7'd127);
    initial     shot_done = 1'b0;

    always @(posedge clk_hdmi) begin
        crt_s <= {crt_s[1:0], crt_t};
        if (crt_req) begin                    // crt_* have been still for several clocks
            c_ma <= crt_ma;
            c_ra <= crt_ra;
            c_r1 <= crt_r1;
            c_m128 <= crt_m128;
            c_bank <= crt_bank;
        end else if (shot_start) begin        // shot_ma / shot_ra: likewise
            c_ma <= shot_ma;
            c_ra <= {3'd0, shot_ra};
            c_r1 <= 8'hff;
            c_m128 <= new_m128;
        end
        crt_pend <= crt_req || (crt_pend && !crt_start);
        if (crt_start || shot_start) begin
            crt_fetching <= 1'b1;
            ccount <= 7'd0;
            shot_run <= shot_start;
        end else if (crt_fetching) begin
            ccount <= ccount + 7'd1;
            if (fetch_last)
                crt_fetching <= 1'b0;
        end

        shot_s <= {shot_s[1:0], shot_t};
        shot_pend <= (shot_s[2] != shot_s[1]) || (shot_end && shot_bad) || (shot_pend && !shot_start);
        shot_bad <= !shot_start && (shot_bad || (crt_req && crt_fetching));
        if (shot_end && !shot_bad)
            shot_done <= shot_s[2];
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
    reg       t1_h = 1'b0, t2_h = 1'b0;       // a screenshot block, not a SCART line
    reg       t1_m, t2_m;                     // 128K layout
    reg       t1_s = 1'b0, t2_s = 1'b0;       // the second Lynx line (line_buf2)
    reg [7:0] red_t, blue_t, green_t;
    reg [23:0] line_buf [0:127];              // { red, green, blue } bytes, 2 x 64 characters
    reg [23:0] line_buf2 [0:127];             // the next Lynx line (all-lines scanlines)
    reg [23:0] crt_buf [0:127];               // the same for the SCART lines
    // 5 of 8 words, read without a clock: distributed RAM, never a block RAM (none is left)
    reg [23:0] shot_buf [0:7] /* synthesis syn_ramstyle = "distributed_ram" */;
    assign     shot_q = shot_buf[shot_raddr];
    assign     shot_end = (t2_v == 2'b11) && t2_h && (t2_col[2:0] == SHOT_LAST);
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
        t1_h <= crt_fetching && shot_run;
        t1_m <= p_m128;
        t1_col <= crt_fetching ? ccol : fcol;
        t1_s <= !crt_fetching && fsec;
        t1_in <= crt_fetching ? ({2'd0, ccol} < c_r1) && (c_m128 || !ccol[5])
                              : (fsec ? fetch_ok2 : fetch_ok) && ({2'd0, fcol} < r1) && (m128 || !fcol[5]);
        t2_v <= t1_v;
        t2_c <= t1_c;
        t2_h <= t1_h;
        t2_m <= t1_m;
        t2_col <= t1_col;
        t2_in <= t1_in;
        t2_s <= t1_s;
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
        if (t2_v == 2'b11 && !t2_c && !t2_s)
            line_buf[{wr_bank, t2_col}] <= !t2_in ? 24'h000000 :
                                           t2_m ? {red_t, green_t, blue_t} :
                                           {off2_s[1] ? 8'h00 : vram_q2, green_t, blue_t};
        if (t2_v == 2'b11 && !t2_c && t2_s)
            line_buf2[{wr_bank, t2_col}] <= !t2_in ? 24'h000000 :
                                            t2_m ? {red_t, green_t, blue_t} :
                                            {off2_s[1] ? 8'h00 : vram_q2, green_t, blue_t};
        if (t2_v == 2'b11 && t2_h)
            shot_buf[t2_col[2:0]] <= t2_m ? {red_t, green_t, blue_t} :
                                     {off2_s[1] ? 8'h00 : vram_q2, green_t, blue_t};
        if (t2_v == 2'b11 && t2_c && !t2_h)
            crt_buf[{c_bank, t2_col}] <= !t2_in ? 24'h000000 :
                                         t2_m ? {red_t, green_t, blue_t} :
                                         {off2_s[1] ? 8'h00 : vram_q2, green_t, blue_t};
    end

    always @(posedge clk_sys)
        crt_q <= crt_buf[crt_raddr];

    //--- scaler ----------------------------------------------------------------------------------
    // Source x advances hstep / h_den per HDMI pixel: 8 / 27 (Original), 8 / 32 (Wide),
    // 16 / 59 (Original with x 3 scanlines); twice that on the 128K's 512-pixel lines.
    // Each channel is (h_a x g_a + h_b x g_b) / 256, saturated at 255: h is the level of the
    // HDMI pixel along a Lynx line (256, or with smoothing the two pixels' shares), g the
    // weight of the line (line_buf) and of the next one (line_buf2) in 1/256.
    // Six stages, the first one three clocks ahead (it works on x + 3), so rgb still comes
    // three clocks after x / y. The geometry is registered: it only changes with the menu.

    reg         orig3 = 1'b0;
    reg  [10:0] win_l3 = 11'd205, win_r3 = 11'd1069;   // window, three pixels early
    reg  [5:0]  h_den = 6'd27;
    reg  [6:0]  hstep = 7'd8;
    reg  [1:0]  hstep_k = 2'd2;                        // 8 - log2 hstep - 3
    always @(posedge clk_hdmi) begin
        orig3 <= scan3 && !video_wide;
        win_l3 <= video_wide ? 11'd125 : orig3 ? 11'd165 : 11'd205;
        win_r3 <= video_wide ? 11'd1149 : orig3 ? 11'd1109 : 11'd1069;
        h_den <= video_wide ? 6'd32 : orig3 ? 6'd59 : 6'd27;
        hstep <= {orig3 && m128, orig3 ^ m128, !orig3 && !m128, 3'd0};   // 32, 16 or 8
        hstep_k <= {!orig3 && !m128, orig3 ^ m128};                    // 0, 1 or 2
    end

    wire in_h = (x >= win_l3) && (x < win_r3);
    wire in_v = scan3 ? (y < 10'd720) : (y >= WIN_TOP) && (y < WIN_TOP + WIN_H);

    // Line weights. x 3 scanlines: the three HDMI lines of a Lynx line at 7/8/6, 6/8/4 or
    // 5/8/2 eighths. All lines: each Lynx line (11 quarters of an HDMI line) has the profile
    // f(v) = 1 - s v^2, v = 2u / 11 - 1 across the line, s = 3/8, 6/8, 1 (dark edges at 5/8,
    // 2/8, 0, as NanoQL); an HDMI line covers quarters [p, p + 4) from the line's phase p and
    // gets 64 x the integral of f over its part of each line.
    function automatic [17:0] lw;
        input [5:0] scan_phase;               // { strength, phase }
        begin
            case (scan_phase)
            6'd16: lw = {9'd213, 9'd0};
            6'd17: lw = {9'd232, 9'd0};
            6'd18: lw = {9'd245, 9'd0};
            6'd19: lw = {9'd251, 9'd0};
            6'd20: lw = {9'd251, 9'd0};
            6'd21: lw = {9'd245, 9'd0};
            6'd22: lw = {9'd232, 9'd0};
            6'd23: lw = {9'd213, 9'd0};
            6'd24: lw = {9'd152, 9'd44};
            6'd25: lw = {9'd95, 9'd95};
            6'd26: lw = {9'd44, 9'd152};
            6'd32: lw = {9'd170, 9'd0};
            6'd33: lw = {9'd208, 9'd0};
            6'd34: lw = {9'd233, 9'd0};
            6'd35: lw = {9'd246, 9'd0};
            6'd36: lw = {9'd246, 9'd0};
            6'd37: lw = {9'd233, 9'd0};
            6'd38: lw = {9'd208, 9'd0};
            6'd39: lw = {9'd170, 9'd0};
            6'd40: lw = {9'd112, 9'd24};
            6'd41: lw = {9'd63, 9'd63};
            6'd42: lw = {9'd24, 9'd112};
            6'd48: lw = {9'd141, 9'd0};
            6'd49: lw = {9'd192, 9'd0};
            6'd50: lw = {9'd226, 9'd0};
            6'd51: lw = {9'd243, 9'd0};
            6'd52: lw = {9'd243, 9'd0};
            6'd53: lw = {9'd226, 9'd0};
            6'd54: lw = {9'd192, 9'd0};
            6'd55: lw = {9'd141, 9'd0};
            6'd56: lw = {9'd86, 9'd11};
            6'd57: lw = {9'd41, 9'd41};
            6'd58: lw = {9'd11, 9'd86};
            default: lw = {9'd256, 9'd0};
            endcase
        end
    endfunction

    // stage 1: where the HDMI pixel starts in the Lynx line
    reg  [5:0] phase_x;
    reg  [8:0] src_x;
    reg        area;
    reg  [8:0] g_a, g_b;
    wire [6:0] sum_x = {1'b0, phase_x} + hstep;          // right edge of this HDMI pixel
    wire [3:0] line_p = y[0] ? line_p1 : line_p0;

    always @(posedge clk_hdmi) begin
        if (reset) begin
            phase_x <= 6'd0;
            src_x <= 9'd0;
            area <= 1'b0;
            g_a <= 9'd256;
            g_b <= 9'd0;
        end else begin
            area <= in_h && in_v && line_ok[y[0]];
            if (x == win_l3) begin
                phase_x <= 6'd0;
                src_x <= 9'd0;
            end else if (in_h) begin
                if (sum_x >= {1'b0, h_den}) begin
                    phase_x <= sum_x[5:0] - h_den;
                    src_x <= src_x + 9'd1;
                end else
                    phase_x <= sum_x[5:0];
            end
            if (scanf)
                {g_a, g_b} <= lw({video_scan, line_p});
            else begin
                g_b <= 9'd0;
                if (!scan || line_p[3:2] == 2'd1)    // x 3: phase 0, 4, 8 = top, middle, bottom
                    g_a <= 9'd256;
                else if (line_p[3:2] == 2'd0)        // top: 7, 6, 5 eighths
                    g_a <= {4'd8 - {2'd0, video_scan}, 5'd0};
                else                                 // bottom: 6, 4, 2 eighths
                    g_a <= {4'd8 - {1'b0, video_scan, 1'b0}, 5'd0};
            end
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

    reg [23:0] word, word_prev, word2, word2_prev;
    reg [5:0]  word_a;
    reg [2:0]  bit_c, bit_n;
    reg [4:0]  over;
    reg        use_prev, straddle, area_2;
    reg [8:0]  g_a2, g_b2;
    always @(posedge clk_hdmi) begin
        word <= line_buf[{y[0], n_word}];
        word2 <= line_buf2[{y[0], n_word}];
        word_a <= n_word;
        if (n_word != word_a) begin
            word_prev <= word;
            word2_prev <= word2;
        end
        bit_c <= ~sx_lo;                              // bit 7 first, as video_48k shifted out
        bit_n <= ~nx_lo;
        use_prev <= &sx_lo;
        straddle <= sum_x > {1'b0, h_den};
        over <= over_w[4:0];
        area_2 <= area;
        g_a2 <= g_a;
        g_b2 <= g_b;
    end

    // Stage 3: the two Lynx pixels of each line, and the shares in 1/256: the next pixel's
    // is over << (8 - log2 hstep) = over << (hstep_k + 3).
    wire [8:0]  share_n = {1'b0, over, 3'b000} << hstep_k;
    wire [23:0] word_c  = use_prev ? word_prev : word;
    wire [23:0] word2_c = use_prev ? word2_prev : word2;

    reg [2:0]  c_px, n_px, c2_px, n2_px;      // { red, green, blue }
    reg        mix, area_3;
    reg [8:0]  lvl_n, lvl_c, g_a3, g_b3;
    always @(posedge clk_hdmi) begin
        c_px  <= {word_c[5'd16 + {2'd0, bit_c}], word_c[5'd8 + {2'd0, bit_c}], word_c[{2'd0, bit_c}]};
        n_px  <= {word[5'd16 + {2'd0, bit_n}], word[5'd8 + {2'd0, bit_n}], word[{2'd0, bit_n}]};
        c2_px <= {word2_c[5'd16 + {2'd0, bit_c}], word2_c[5'd8 + {2'd0, bit_c}], word2_c[{2'd0, bit_c}]};
        n2_px <= {word2[5'd16 + {2'd0, bit_n}], word2[5'd8 + {2'd0, bit_n}], word2[{2'd0, bit_n}]};
        mix <= video_smooth && straddle;
        lvl_n <= share_n;
        lvl_c <= 9'd256 - share_n;
        area_3 <= area_2;
        g_a3 <= g_a2;
        g_b3 <= g_b2;
    end

    // stage 4: the level of each line, stage 5: weighted, stage 6: rgb
    reg        area_4, area_5;
    reg [8:0]  g_a4, g_b4;
    reg [8:0]  h_a [0:2];
    reg [8:0]  h_b [0:2];
    reg [16:0] p_a [0:2];
    reg [16:0] p_b [0:2];
    genvar ch;
    generate
        for (ch = 0; ch < 3; ch = ch + 1) begin : g_level
            wire [17:0] sum = {1'b0, p_a[ch]} + {1'b0, p_b[ch]};
            always @(posedge clk_hdmi) begin
                h_a[ch] <= (mix && c_px[ch] != n_px[ch]) ? (n_px[ch] ? lvl_n : lvl_c)
                                                         : (c_px[ch] ? 9'd256 : 9'd0);
                h_b[ch] <= (mix && c2_px[ch] != n2_px[ch]) ? (n2_px[ch] ? lvl_n : lvl_c)
                                                           : (c2_px[ch] ? 9'd256 : 9'd0);
                p_a[ch] <= h_a[ch] * g_a4;
                p_b[ch] <= h_b[ch] * g_b4;
                rgb[8 * ch +: 8] <= !area_5 ? 8'd0 : (sum[17:16] != 2'b00) ? 8'd255 : sum[15:8];
            end
        end
    endgenerate
    always @(posedge clk_hdmi) begin
        area_4 <= area_3;
        area_5 <= area_4;
        g_a4 <= g_a3;
        g_b4 <= g_b3;
    end

endmodule
