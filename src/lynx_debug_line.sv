// Hardware bring-up line at the bottom of the HDMI picture (OSD > Display >
// Debug: On):
//   M1 aaaa dd aaaa dd aaaa dd aaaa dd
//   PC xxxx  FL bbbbbbbb  VS xx  EV ssmmrrkk
// M1: the first four opcode fetches after the Lynx reset (address, byte
//     read); the 48K / 96K ROM gives 0000 F3 0001 3E 0003 D3 0005 C3
// PC: address of the last Z80 opcode fetch (sampled at each refresh of the
//     values, about 8 times a second)
// FL: 7 ESC held  6 6845 DE seen  5 HDMI locked to the Lynx  4 WAIT_n stuck
//     3 paused  2 /INT asserted  1-0 model
// VS: 6845 vertical syncs, modulo 256
// EV: event counters kept until the FPGA is configured again: internal
//     resets (PLL lock, 1 = the power-up one), ROM mounts by the BL616,
//     menu resets, F9/F10 resets
// 5x7 glyphs at 2x from NanoQL's ql_boot_status.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_debug_line (
    input  wire        clk,
    input  wire        enable,
    input  wire [10:0] x,
    input  wire [9:0]  y,
    input  wire [15:0] pc,
    input  wire [7:0]  flags,
    input  wire [7:0]  frames,
    input  wire [31:0] events,
    input  wire [95:0] trace,
    input  wire [23:0] rgb_in,
    output reg  [23:0] rgb_out
);

    localparam [10:0] LEFT = 11'd16;
    localparam [9:0]  TOP  = 10'd688;      // two lines of 16 pixels
    localparam integer CHARS = 37;

    function automatic [7:0] hex;
        input [3:0] n;
        hex = (n < 4'd10) ? (8'h30 + {4'd0, n}) : (8'h41 + {4'd0, n} - 8'd10);
    endfunction

    function automatic [7:0] trace_char;
        input [5:0] col;
        input [95:0] t;
        reg [1:0] entry;
        reg [2:0] pos;
        begin
            trace_char = " ";
            if (col == 6'd0) trace_char = "M";
            else if (col == 6'd1) trace_char = "1";
            else if (col >= 6'd3 && col < 6'd3 + 6'd32) begin
                entry = (col - 6'd3) >> 3;
                pos   = (col - 6'd3) & 6'd7;
                case (pos)
                    3'd0: trace_char = hex(t[95 - entry*24 -: 4]);
                    3'd1: trace_char = hex(t[91 - entry*24 -: 4]);
                    3'd2: trace_char = hex(t[87 - entry*24 -: 4]);
                    3'd3: trace_char = hex(t[83 - entry*24 -: 4]);
                    3'd5: trace_char = hex(t[79 - entry*24 -: 4]);
                    3'd6: trace_char = hex(t[75 - entry*24 -: 4]);
                    default: trace_char = " ";
                endcase
            end
        end
    endfunction

    function automatic [7:0] line_char;
        input [5:0] col;
        input [15:0] p;
        input [7:0] f;
        input [7:0] v;
        input [31:0] e;
        begin
            case (col)
                6'd0:  line_char = "P";
                6'd1:  line_char = "C";
                6'd3:  line_char = hex(p[15:12]);
                6'd4:  line_char = hex(p[11:8]);
                6'd5:  line_char = hex(p[7:4]);
                6'd6:  line_char = hex(p[3:0]);
                6'd8:  line_char = "F";
                6'd9:  line_char = "L";
                6'd11: line_char = f[7] ? "1" : "0";
                6'd12: line_char = f[6] ? "1" : "0";
                6'd13: line_char = f[5] ? "1" : "0";
                6'd14: line_char = f[4] ? "1" : "0";
                6'd15: line_char = f[3] ? "1" : "0";
                6'd16: line_char = f[2] ? "1" : "0";
                6'd17: line_char = f[1] ? "1" : "0";
                6'd18: line_char = f[0] ? "1" : "0";
                6'd20: line_char = "V";
                6'd21: line_char = "S";
                6'd23: line_char = hex(v[7:4]);
                6'd24: line_char = hex(v[3:0]);
                6'd26: line_char = "E";
                6'd27: line_char = "V";
                6'd29: line_char = hex(e[31:28]);
                6'd30: line_char = hex(e[27:24]);
                6'd31: line_char = hex(e[23:20]);
                6'd32: line_char = hex(e[19:16]);
                6'd33: line_char = hex(e[15:12]);
                6'd34: line_char = hex(e[11:8]);
                6'd35: line_char = hex(e[7:4]);
                6'd36: line_char = hex(e[3:0]);
                default: line_char = " ";
            endcase
        end
    endfunction

    function automatic [34:0] glyph;
        input [7:0] character;
        begin
            case (character)
                "A": glyph = {5'b01110,5'b10001,5'b10001,5'b11111,5'b10001,5'b10001,5'b10001};
                "B": glyph = {5'b11110,5'b10001,5'b10001,5'b11110,5'b10001,5'b10001,5'b11110};
                "C": glyph = {5'b01111,5'b10000,5'b10000,5'b10000,5'b10000,5'b10000,5'b01111};
                "D": glyph = {5'b11110,5'b10001,5'b10001,5'b10001,5'b10001,5'b10001,5'b11110};
                "E": glyph = {5'b11111,5'b10000,5'b10000,5'b11110,5'b10000,5'b10000,5'b11111};
                "F": glyph = {5'b11111,5'b10000,5'b10000,5'b11110,5'b10000,5'b10000,5'b10000};
                "M": glyph = {5'b10001,5'b11011,5'b10101,5'b10101,5'b10001,5'b10001,5'b10001};
                "L": glyph = {5'b10000,5'b10000,5'b10000,5'b10000,5'b10000,5'b10000,5'b11111};
                "P": glyph = {5'b11110,5'b10001,5'b10001,5'b11110,5'b10000,5'b10000,5'b10000};
                "S": glyph = {5'b01111,5'b10000,5'b10000,5'b01110,5'b00001,5'b00001,5'b11110};
                "V": glyph = {5'b10001,5'b10001,5'b10001,5'b10001,5'b10001,5'b01010,5'b00100};
                "0": glyph = {5'b01110,5'b10001,5'b10011,5'b10101,5'b11001,5'b10001,5'b01110};
                "1": glyph = {5'b00100,5'b01100,5'b00100,5'b00100,5'b00100,5'b00100,5'b01110};
                "2": glyph = {5'b01110,5'b10001,5'b00001,5'b00010,5'b00100,5'b01000,5'b11111};
                "3": glyph = {5'b11110,5'b00001,5'b00001,5'b01110,5'b00001,5'b00001,5'b11110};
                "4": glyph = {5'b00010,5'b00110,5'b01010,5'b10010,5'b11111,5'b00010,5'b00010};
                "5": glyph = {5'b11111,5'b10000,5'b10000,5'b11110,5'b00001,5'b00001,5'b11110};
                "6": glyph = {5'b01110,5'b10000,5'b10000,5'b11110,5'b10001,5'b10001,5'b01110};
                "7": glyph = {5'b11111,5'b00001,5'b00010,5'b00100,5'b01000,5'b01000,5'b01000};
                "8": glyph = {5'b01110,5'b10001,5'b10001,5'b01110,5'b10001,5'b10001,5'b01110};
                "9": glyph = {5'b01110,5'b10001,5'b10001,5'b01111,5'b00001,5'b00001,5'b01110};
                default: glyph = 35'd0;
            endcase
        end
    endfunction

    wire [10:0] dx = x - LEFT;
    wire [9:0]  dy = y - TOP;
    wire        area = enable && (x >= LEFT) && (x < LEFT + CHARS * 16) &&
                       (y >= TOP) && (y < TOP + 10'd32);

    // Short 74.25 MHz paths: the column is taken two pixels ahead (x + 2) and
    // registered, its character is looked up and registered, then registered
    // once more, so that it lines up with gx_d.
    wire [10:0] dx2 = x + 11'd2 - LEFT;
    reg  [5:0]  column_pre;
    reg  [7:0]  character_pre, character_d;
    reg  [2:0]  gx_d, gy_d;
    reg         area_d;
    reg  [23:0] rgb_d;

    always @(posedge clk) begin
        column_pre <= dx2[9:4];
        character_pre <= dy[4] ? line_char(column_pre, pc, flags, frames, events) :
                                 trace_char(column_pre, trace);
        character_d <= character_pre;
        gx_d <= dx[3:1];
        gy_d <= dy[3:1];
        area_d <= area;
        rgb_d <= rgb_in;
    end

    wire [34:0] bits = glyph(character_d);
    wire pixel = (gx_d < 3'd5) && (gy_d < 3'd7) && bits[34 - (gy_d * 5 + gx_d)];

    always @(posedge clk)
        rgb_out <= !area_d ? rgb_d : pixel ? 24'hffff40 : 24'h101040;

endmodule
