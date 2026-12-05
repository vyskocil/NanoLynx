// Tape information line (Display > Tape info), after Lynx48_MiSTer's
// lynx_tape_status / lynx_tape_overlay:
//   stopped:  TYPE LOAD "NAME"   (B file)      TYPE MLOAD "NAME"   (M file)
//             TAPE: DATA FILE    (A file, e.g. Level 9 data, loaded by a program)
//             TAPE: LOADER DATA  (bytes outside the TAP grammar: custom loader)
//             TAPE: END - REWIND IN MENU      TAPE: WAV FILE
//   playing:  TAPE > NAME  42%
// The name is read from the .TAP itself at the tape's position while the
// motor is off (the name on the tape is often not the file name), through the
// tape byte port, only when lynx_tap / lynx_wav are not using it.
// The line shows while the tape plays and for SHOW_S seconds after its text
// last changed (mount, next file, end), so it does not stay over a game.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_tape_info #(
    parameter integer CLOCK_HZ = 48_000_000,
    parameter integer SHOW_S   = 10
) (
    input  wire         clk,
    input  wire         reset,

    input  wire [24:0]  size,          // 0: no tape
    input  wire         is_wav,
    input  wire         motor,
    input  wire [24:0]  tape_pos,      // lynx_tap: next byte of the image to play
    input  wire         tape_end,      // lynx_tap: played past the last file

    // byte port, granted by the top while the players are idle
    output reg  [24:0]  rd_addr,
    output reg          rd_req,
    input  wire         rd_ack,
    input  wire [7:0]   rd_data,

    output reg  [255:0] text,          // 32 characters, first one in bits 255:248
    output wire         visible
);

    localparam [2:0] K_NONE = 3'd0, K_BASIC = 3'd1, K_MCODE = 3'd2, K_DATA = 3'd3,
                     K_RAW  = 3'd4, K_END   = 3'd5;

    // scanner
    localparam [2:0] S_IDLE = 3'd0, S_SKIP = 3'd1, S_NAME = 3'd2, S_TYPE = 3'd3,
                     S_DONE = 3'd4;
    reg  [2:0]   st;
    reg  [24:0]  scan_pos;          // tape position the result belongs to
    reg          scan_valid;
    reg  [24:0]  p;
    reg  [127:0] name;              // up to 16 characters, first in 127:120
    reg  [4:0]   name_len;
    reg  [2:0]   kind;
    reg  [127:0] work_name;
    reg  [4:0]   work_len;
    reg          waiting;
    reg  [11:0]  skipped;

    wire at_end = p >= size;

    function automatic [7:0] upper;
        input [7:0] c;
        upper = ((c >= "a") && (c <= "z")) ? c - 8'd32 : c;
    endfunction

    always @(posedge clk) begin
        if (reset) begin
            st <= S_IDLE;
            scan_valid <= 1'b0;
            scan_pos <= 25'd0;
            rd_req <= 1'b0;
            rd_addr <= 25'd0;
            waiting <= 1'b0;
            kind <= K_NONE;
            name <= 128'd0;
            name_len <= 5'd0;
            work_name <= 128'd0;
            work_len <= 5'd0;
            skipped <= 12'd0;
            p <= 25'd0;
        end else begin
            if (size == 25'd0 || is_wav) begin
                st <= S_IDLE;
                scan_valid <= 1'b0;
                rd_req <= 1'b0;
                waiting <= 1'b0;
            end else if (rd_req) begin
                if (rd_ack) begin
                    rd_req <= 1'b0;
                    waiting <= 1'b0;
                end
            end else begin
                case (st)
                    S_IDLE:
                        // a new position to describe: mount, rewind, a file played
                        if (!motor && (!scan_valid || scan_pos != tape_pos)) begin
                            p <= tape_pos;
                            scan_pos <= tape_pos;
                            work_len <= 5'd0;
                            work_name <= {16{8'h20}};
                            skipped <= 12'd0;
                            st <= S_SKIP;
                        end
                    default: ;
                endcase

                if (st == S_SKIP || st == S_NAME || st == S_TYPE) begin
                    if (motor) begin
                        st <= S_IDLE;                       // the tape started: try later
                    end else if (!waiting && at_end) begin
                        kind <= (st == S_SKIP) ? K_END : K_RAW;
                        name <= work_name;
                        name_len <= work_len;
                        scan_valid <= 1'b1;
                        st <= S_IDLE;
                    end else if (!waiting) begin
                        rd_addr <= p;
                        rd_req <= 1'b1;
                        waiting <= 1'b1;
                    end
                end
            end

            // a byte has arrived
            if (rd_req && rd_ack) begin
                p <= p + 25'd1;
                case (st)
                    S_SKIP:
                        if (rd_data == 8'h00 || rd_data == 8'hA5) begin
                            skipped <= skipped + 12'd1;
                            if (&skipped) begin kind <= K_RAW; scan_valid <= 1'b1; st <= S_IDLE; end
                        end else if (rd_data == 8'h22)
                            st <= S_NAME;
                        else begin
                            kind <= (rd_data == "A") ? K_DATA : K_RAW;
                            name <= {16{8'h20}};
                            name_len <= 5'd0;
                            scan_valid <= 1'b1;
                            st <= S_IDLE;
                        end
                    S_NAME:
                        if (rd_data == 8'h22)
                            st <= S_TYPE;
                        else if (work_len < 5'd16) begin        // longer names: the first 16
                            work_name[127 - work_len * 8 -: 8] <= upper(rd_data);
                            work_len <= work_len + 5'd1;
                        end
                    S_TYPE:
                        if (rd_data != 8'hA5) begin          // an A5 may sit before the type letter
                            kind <= (rd_data == "M") ? K_MCODE : (rd_data == "B") ? K_BASIC : K_DATA;
                            name <= work_name;
                            name_len <= work_len;
                            scan_valid <= 1'b1;
                            st <= S_IDLE;
                        end
                    default: ;
                endcase
            end
        end
    end

    // progress: position * 100 / size, recomputed continuously (restoring division)
    reg [31:0] num;
    reg [24:0] den;
    reg [6:0]  quotient, percent;
    reg [31:0] rem;
    reg [5:0]  bitn;
    always @(posedge clk) begin
        if (reset) begin
            bitn <= 6'd0;
            percent <= 7'd0;
            quotient <= 7'd0;
            rem <= 32'd0;
        end else if (bitn == 6'd0) begin
            num <= {tape_pos, 7'd0} - {2'd0, tape_pos, 5'd0} + {4'd0, tape_pos, 2'd0};   // * 100
            den <= (size == 25'd0) ? 25'd1 : size;
            rem <= 32'd0;
            quotient <= 7'd0;
            bitn <= 6'd32;
        end else begin
            // shift one bit of num into rem
            rem <= ({rem[30:0], num[31]} >= {7'd0, den}) ? {rem[30:0], num[31]} - {7'd0, den}
                                                        : {rem[30:0], num[31]};
            quotient <= {quotient[5:0], ({rem[30:0], num[31]} >= {7'd0, den})};
            num <= {num[30:0], 1'b0};
            bitn <= bitn - 6'd1;
            if (bitn == 6'd1)
                percent <= ({quotient[5:0], ({rem[30:0], num[31]} >= {7'd0, den})} > 7'd99) ? 7'd99 :
                           {quotient[5:0], ({rem[30:0], num[31]} >= {7'd0, den})};
        end
    end

    // the line
    function automatic [7:0] digit;
        input [3:0] d;
        digit = 8'h30 + {4'd0, d};
    endfunction

    wire [3:0] tens = percent / 7'd10;
    wire [3:0] units = percent % 7'd10;

    integer i;
    reg [255:0] t;
    reg [5:0]   c;
    localparam integer SHOW_TICKS = CLOCK_HZ * SHOW_S;
    reg [31:0] show_timer;
    reg [255:0] t_q;
    reg         changed;
    always @(posedge clk) begin
        t_q <= t;                     // registered before the 256-bit compare: short 48 MHz paths
        text <= t_q;
        changed <= t_q != text;
        if (reset)
            show_timer <= 32'd0;
        else if (motor || changed)
            show_timer <= SHOW_TICKS;
        else if (show_timer != 32'd0)
            show_timer <= show_timer - 32'd1;
    end
    always @* begin
        t = {32{8'h20}};
        c = 6'd0;
        if (size != 25'd0) begin
            if (is_wav) begin
                t[255 -: 120] = motor ? "TAPE > WAV FILE" : "TAPE: WAV FILE ";
            end else if (motor) begin
                t[255 -: 56] = "TAPE > ";
                for (i = 0; i < 16; i = i + 1)
                    if (i < name_len) t[255 - (7 + i) * 8 -: 8] = name[127 - i * 8 -: 8];
                t[255 - 25 * 8 -: 8] = (tens == 4'd0) ? 8'h20 : digit(tens);
                t[255 - 26 * 8 -: 8] = digit(units);
                t[255 - 27 * 8 -: 8] = "%";
            end else if (scan_valid) begin
                case (kind)
                    K_BASIC, K_MCODE: begin
                        if (kind == K_BASIC) begin t[255 -: 48] = "TYPE L"; c = 6'd6; end
                        else begin t[255 -: 56] = "TYPE ML"; c = 6'd7; end
                        t[255 - c * 8 -: 40] = {"OAD ", 8'h22};
                        c = c + 6'd5;
                        for (i = 0; i < 16; i = i + 1)
                            if (i < name_len) t[255 - (c + i) * 8 -: 8] = name[127 - i * 8 -: 8];
                        t[255 - (c + name_len) * 8 -: 8] = 8'h22;
                    end
                    K_DATA:  t[255 -: 120] = "TAPE: DATA FILE";
                    K_RAW:   t[255 -: 136] = "TAPE: LOADER DATA";
                    K_END:   t[255 -: 208] = "TAPE: END - REWIND IN MENU";
                    default: ;
                endcase
            end
        end
    end

    assign visible = (size != 25'd0) && (show_timer != 32'd0);

endmodule
