// USB keyboard and joysticks from FPGA Companion to the Camputers Lynx.
//
// HID target protocol (MiSTeryNano hid.v / NanoQL): command 0 returns the
// version, command 1 carries one raw USB event (bit 7 release, bits 6:0 the
// usage; modifiers are 0x68-0x6f), command 3 a joystick (device, bitmap
// { .., fire, up, down, left, right }). Command 7 is NanoQL's all-released
// snapshot, honoured so that a lost release can never leave a key held.
// Minimum hold (as NanoQL's ql_companion_hid): a Lynx key stays down for at
// least HOLD_MS even if its release arrives sooner. The ROM needs about 10 ms
// to see a key; a press and release that the BL616 delivers close together
// (it is busy with USB, SPI and the microSD) would otherwise be lost. Four
// slots follow the latest presses; a release inside the hold is deferred.
// NanoQL Link's remote keyboard (NanoQL BL616 firmware) sends command 5, a
// raw USB usage like command 1, and command 6, a contact of the Sinclair QL
// key matrix: that one is turned back into the PC key it came from
// (QL_USAGE_TO_MATRIX of tools/nanoql_link.py), then into the Lynx key.
// NanoQL Link sends characters (a US QWERTY key and its Shift, whatever the
// host's layout): they get the same character treatment (us_symbol).
//
// The Lynx matrix is ten rows of eight active-low keys, row = A11-A8 of an
// IN from port 80h. The table is Kyp's matrix.v as extended in Lynx48_MiSTer
// (MAME's End, right Ctrl, keypad Enter): the PC keys sit where the Lynx keys
// are, so " is Shift+2 and : is the key right of ;.
// With "AZERTY", the letters follow their AZERTY labels, the number row gives
// its digit without Shift (as on the Lynx) and the sign beside it with Shift
// (Shift+& is the Lynx's Shift+6), and every other printable key gives the
// character printed on it. The Lynx's own Shift line is then forced to what the
// character needs while its key is down (fr_symbol). The ROM reads Shift and
// the key on different rows, so a key that needs Shift changed waits
// SETTLE_MS after the change, and the forced Shift stays SETTLE_MS after the
// key is up. Queued presses also go one at a time when the BL616 delivers a
// press and its release together (each tap held HOLD_MS, then SETTLE_MS up),
// so that the ROM, which has no keyboard buffer, sees each one in order.
// A character the Lynx lacks gives the other one of its key (e acute and the
// digit 2: always 2; u grave and %: always %); superscript 2 and AltGr's
// ~ { | \ } give nothing.
// The numeric keypad is a character key in QWERTY too (kp_symbol): its digits
// without Shift, . - / as on the Lynx, * and + with the Lynx's Shift, keypad
// Enter as Return; Num Lock changes nothing.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_companion_hid #(
    parameter integer CLOCK_HZ = 48_000_000,
    parameter integer HOLD_MS  = 40,
    parameter integer SETTLE_MS = 20
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        data_strobe,
    input  wire        data_start,
    input  wire [7:0]  data_in,
    output reg  [7:0]  data_out,

    input  wire        azerty,

    input  wire [3:0]  row,
    output wire [7:0]  col,          // active low
    output wire        esc,          // ESC held: BREAK
    output wire        reset_key,    // F9 / F10 held: reset the Lynx
    output reg  [7:0]  joystick0,    // FPGA Companion bitmap, active high
    output reg  [7:0]  joystick1,
    output reg         key_event
);

    reg [3:0] state;
    reg [7:0] command;
    reg [7:0] device;
    // One flat register, not an array: GowinSynthesis maps a reg array to
    // distributed RAM, which the all-released reset loop cannot clear (it
    // started as every key held, ESC included, and the Lynx never booted).
    reg [79:0] keys;
    reg        ev_key_valid, ev_release, ev_clear;
    reg [6:0]  ev_key;
    wire [6:0] row_base = {row[3:0], 3'b000};
    reg       f9, f10;

    localparam integer TICK = CLOCK_HZ / 1000;    // 1 ms
    reg [15:0] tick_count;
    wire       tick = tick_count == TICK - 1;

    // Lynx Shift: forced by an AZERTY character key, else the Shift keys
    wire       lynx_shift;
    assign col = (row == 4'd0) ? {!lynx_shift, keys[6:0]} :
                 (row <= 4'd9) ? keys[row_base +: 8] : 8'hff;
    assign esc = !keys[6];
    assign reset_key = f9 || f10;

    // AZERTY letters on the physical keys (HID usages are positional)
    function [6:0] layout;
        input [6:0] usage;
        input       fr;
        begin
            layout = usage;
            if (fr)
                case (usage)
                    7'h14: layout = 7'h04;   // key labelled A  -> Lynx A
                    7'h04: layout = 7'h14;   // key labelled Q  -> Lynx Q
                    7'h1a: layout = 7'h1d;   // key labelled Z  -> Lynx Z
                    7'h1d: layout = 7'h1a;   // key labelled W  -> Lynx W
                    7'h33: layout = 7'h10;   // key labelled M  -> Lynx M
                    default: ;
                endcase
        end
    endfunction

    // AZERTY printable keys: { handled, has_key, Lynx Shift, Lynx key }.
    // Not handled: letters and the other keys, by position (layout()).
    localparam [6:0] L1 = 7'd0,  L3 = 7'd8,  L4 = 7'd9,  L2 = 7'd16, L5 = 7'd24,
                     L6 = 7'd32, L7 = 7'd40, L8 = 7'd41, L9 = 7'd48, LCOMMA = 7'd51,
                     L0 = 7'd56, LDOT = 7'd59, LSEMI = 7'd61, LMINUS = 7'd64,
                     LAT = 7'd65, LLBRK = 7'd66, LSLASH = 7'd67, LCOLON = 7'd69,
                     LRBRK = 7'd73;
    localparam [9:0] FR_NONE = 10'b10_0_0000000;         // a character the Lynx lacks
    function [9:0] fr_symbol;
        input [6:0] usage;
        input       shift;
        input       altgr;
        begin
            fr_symbol = 10'd0;
            if (altgr)
                case (usage)
                    7'h20: fr_symbol = {2'b11, 1'b1, L3};      // #
                    7'h22: fr_symbol = {2'b11, 1'b0, LLBRK};   // [
                    7'h24: fr_symbol = {2'b11, 1'b1, LAT};     // `
                    7'h26: fr_symbol = {2'b11, 1'b1, LLBRK};   // ^
                    7'h27: fr_symbol = {2'b11, 1'b0, LAT};     // @
                    7'h2d: fr_symbol = {2'b11, 1'b0, LRBRK};   // ]
                    7'h1e, 7'h1f, 7'h21, 7'h23, 7'h25, 7'h2e, 7'h2f, 7'h30, 7'h31, 7'h32,
                    7'h34, 7'h35, 7'h10, 7'h36, 7'h37, 7'h38, 7'h64:
                           fr_symbol = FR_NONE;                // ~ { | \ } ...
                    default: ;
                endcase
            else
                case (usage)
                    // The number row gives its digit without Shift, as on the Lynx,
                    // and the sign printed beside it with Shift.
                    7'h1e: fr_symbol = shift ? {2'b11, 1'b1, L6}     : {2'b11, 1'b0, L1};   // & 1
                    7'h1f: fr_symbol = {2'b11, 1'b0, L2};                                   // e acute 2
                    7'h20: fr_symbol = shift ? {2'b11, 1'b1, L2}     : {2'b11, 1'b0, L3};   // " 3
                    7'h21: fr_symbol = shift ? {2'b11, 1'b1, L7}     : {2'b11, 1'b0, L4};   // ' 4
                    7'h22: fr_symbol = shift ? {2'b11, 1'b1, L8}     : {2'b11, 1'b0, L5};   // ( 5
                    7'h23: fr_symbol = shift ? {2'b11, 1'b0, LMINUS} : {2'b11, 1'b0, L6};   // - 6
                    7'h24: fr_symbol = {2'b11, 1'b0, L7};                                   // e grave 7
                    7'h25: fr_symbol = shift ? {2'b11, 1'b1, L0}     : {2'b11, 1'b0, L8};   // _ 8
                    7'h26: fr_symbol = {2'b11, 1'b0, L9};                                   // c cedilla 9
                    7'h27: fr_symbol = {2'b11, 1'b0, L0};                                   // a grave 0
                    7'h2d: fr_symbol = {2'b11, 1'b1, L9};                                   // degree )
                    7'h2e: fr_symbol = shift ? {2'b11, 1'b1, LSEMI} : {2'b11, 1'b1, LMINUS};// + =
                    7'h2f: fr_symbol = {2'b11, 1'b1, LLBRK};                                // dieresis ^
                    7'h30: fr_symbol = {2'b11, 1'b1, L4};                                   // pound $
                    7'h31, 7'h32:
                           fr_symbol = {2'b11, 1'b1, LCOLON};                                // mu *
                    7'h34: fr_symbol = {2'b11, 1'b1, L5};                                   // % u grave
                    7'h35: fr_symbol = FR_NONE;                                             // superscript 2
                    7'h10: fr_symbol = shift ? {2'b11, 1'b1, LSLASH} : {2'b11, 1'b0, LCOMMA}; // ? ,
                    7'h36: fr_symbol = shift ? {2'b11, 1'b0, LDOT} : {2'b11, 1'b0, LSEMI};  // . ;
                    7'h37: fr_symbol = shift ? {2'b11, 1'b0, LSLASH} : {2'b11, 1'b0, LCOLON}; // / :
                    7'h38: fr_symbol = {2'b11, 1'b1, L1};                                   // section !
                    7'h64: fr_symbol = shift ? {2'b11, 1'b1, LDOT} : {2'b11, 1'b1, LCOMMA}; // > <
                    default: ;
                endcase
        end
    endfunction

    // NanoQL Link characters (its "uk" profile, the one macOS gets): the host
    // sends each character as a US QWERTY key and Shift (ASCII_KEYS of
    // tools/nanoql_link.py). Same result layout as fr_symbol.
    function [9:0] us_symbol;
        input [6:0] usage;
        input       shift;
        begin
            case (usage)
                7'h1e: us_symbol = shift ? {2'b11, 1'b1, L1}     : {2'b11, 1'b0, L1};     // ! 1
                7'h1f: us_symbol = shift ? {2'b11, 1'b0, LAT}    : {2'b11, 1'b0, L2};     // @ 2
                7'h20: us_symbol = shift ? {2'b11, 1'b1, L3}     : {2'b11, 1'b0, L3};     // # 3
                7'h21: us_symbol = shift ? {2'b11, 1'b1, L4}     : {2'b11, 1'b0, L4};     // $ 4
                7'h22: us_symbol = shift ? {2'b11, 1'b1, L5}     : {2'b11, 1'b0, L5};     // % 5
                7'h23: us_symbol = shift ? {2'b11, 1'b1, LLBRK}  : {2'b11, 1'b0, L6};     // ^ 6
                7'h24: us_symbol = shift ? {2'b11, 1'b1, L6}     : {2'b11, 1'b0, L7};     // & 7
                7'h25: us_symbol = shift ? {2'b11, 1'b1, LCOLON} : {2'b11, 1'b0, L8};     // * 8
                7'h26: us_symbol = shift ? {2'b11, 1'b1, L8}     : {2'b11, 1'b0, L9};     // ( 9
                7'h27: us_symbol = shift ? {2'b11, 1'b1, L9}     : {2'b11, 1'b0, L0};     // ) 0
                7'h2d: us_symbol = shift ? {2'b11, 1'b1, L0}     : {2'b11, 1'b0, LMINUS}; // _ -
                7'h2e: us_symbol = shift ? {2'b11, 1'b1, LSEMI}  : {2'b11, 1'b1, LMINUS}; // + =
                7'h2f: us_symbol = shift ? FR_NONE               : {2'b11, 1'b0, LLBRK};  // { [
                7'h30: us_symbol = shift ? FR_NONE               : {2'b11, 1'b0, LRBRK};  // } ]
                7'h31, 7'h32:
                       us_symbol = FR_NONE;                                                // | \ pound
                7'h33: us_symbol = shift ? {2'b11, 1'b0, LCOLON} : {2'b11, 1'b0, LSEMI};  // : ;
                7'h34: us_symbol = shift ? {2'b11, 1'b1, L2}     : {2'b11, 1'b1, L7};     // " '
                7'h35: us_symbol = shift ? FR_NONE               : {2'b11, 1'b1, LAT};    // ~ `
                7'h36: us_symbol = shift ? {2'b11, 1'b1, LCOMMA} : {2'b11, 1'b0, LCOMMA}; // < ,
                7'h37: us_symbol = shift ? {2'b11, 1'b1, LDOT}   : {2'b11, 1'b0, LDOT};   // > .
                7'h38: us_symbol = shift ? {2'b11, 1'b1, LSLASH} : {2'b11, 1'b0, LSLASH}; // ? /
                default: us_symbol = 10'd0;
            endcase
        end
    endfunction

    // Numeric keypad: the same Lynx keys as the main keys' characters, in
    // QWERTY and AZERTY, Shift or not. The BL616 sends the keypad usages
    // whatever the Num Lock state (it never sets the Num Lock LED), so the
    // keypad always types digits, as in NanoQL. Keypad Enter is Return,
    // by position. Same result layout as fr_symbol.
    function [9:0] kp_symbol;
        input [6:0] usage;
        begin
            case (usage)
                7'h54: kp_symbol = {2'b11, 1'b0, LSLASH};   // /
                7'h55: kp_symbol = {2'b11, 1'b1, LCOLON};   // * (Shift+:)
                7'h56: kp_symbol = {2'b11, 1'b0, LMINUS};   // -
                7'h57: kp_symbol = {2'b11, 1'b1, LSEMI};    // + (Shift+;)
                7'h59: kp_symbol = {2'b11, 1'b0, L1};
                7'h5a: kp_symbol = {2'b11, 1'b0, L2};
                7'h5b: kp_symbol = {2'b11, 1'b0, L3};
                7'h5c: kp_symbol = {2'b11, 1'b0, L4};
                7'h5d: kp_symbol = {2'b11, 1'b0, L5};
                7'h5e: kp_symbol = {2'b11, 1'b0, L6};
                7'h5f: kp_symbol = {2'b11, 1'b0, L7};
                7'h60: kp_symbol = {2'b11, 1'b0, L8};
                7'h61: kp_symbol = {2'b11, 1'b0, L9};
                7'h62: kp_symbol = {2'b11, 1'b0, L0};
                7'h63: kp_symbol = {2'b11, 1'b0, LDOT};     // .
                7'h67: kp_symbol = {2'b11, 1'b1, LMINUS};   // = (Shift+-), Mac keypads
                default: kp_symbol = 10'd0;
            endcase
        end
    endfunction

    // { valid, row[3:0], bit[2:0] }
    function [7:0] position;
        input [6:0] usage;
        begin
            case (usage)
                7'h1e: position = {1'b1, 4'd0, 3'd0}; // 1
                7'h39: position = {1'b1, 4'd0, 3'd3}; // Caps Lock: SHIFT LOCK
                7'h52: position = {1'b1, 4'd0, 3'd4}; // up
                7'h51: position = {1'b1, 4'd0, 3'd5}; // down
                7'h29: position = {1'b1, 4'd0, 3'd6}; // ESC
                7'h69: position = {1'b1, 4'd0, 3'd7}; // left Shift
                7'h6d: position = {1'b1, 4'd0, 3'd7}; // right Shift

                7'h20: position = {1'b1, 4'd1, 3'd0}; // 3
                7'h21: position = {1'b1, 4'd1, 3'd1}; // 4
                7'h08: position = {1'b1, 4'd1, 3'd2}; // E
                7'h1b: position = {1'b1, 4'd1, 3'd3}; // X
                7'h07: position = {1'b1, 4'd1, 3'd4}; // D
                7'h06: position = {1'b1, 4'd1, 3'd5}; // C

                7'h1f: position = {1'b1, 4'd2, 3'd0}; // 2
                7'h14: position = {1'b1, 4'd2, 3'd1}; // Q
                7'h1a: position = {1'b1, 4'd2, 3'd2}; // W
                7'h1d: position = {1'b1, 4'd2, 3'd3}; // Z
                7'h16: position = {1'b1, 4'd2, 3'd4}; // S
                7'h04: position = {1'b1, 4'd2, 3'd5}; // A
                7'h68: position = {1'b1, 4'd2, 3'd6}; // left Ctrl: CONTROL
                7'h6c: position = {1'b1, 4'd2, 3'd6}; // right Ctrl

                7'h22: position = {1'b1, 4'd3, 3'd0}; // 5
                7'h15: position = {1'b1, 4'd3, 3'd1}; // R
                7'h17: position = {1'b1, 4'd3, 3'd2}; // T
                7'h19: position = {1'b1, 4'd3, 3'd3}; // V
                7'h0a: position = {1'b1, 4'd3, 3'd4}; // G
                7'h09: position = {1'b1, 4'd3, 3'd5}; // F

                7'h23: position = {1'b1, 4'd4, 3'd0}; // 6
                7'h1c: position = {1'b1, 4'd4, 3'd1}; // Y
                7'h0b: position = {1'b1, 4'd4, 3'd2}; // H
                7'h2c: position = {1'b1, 4'd4, 3'd3}; // space
                7'h11: position = {1'b1, 4'd4, 3'd4}; // N
                7'h05: position = {1'b1, 4'd4, 3'd5}; // B

                7'h24: position = {1'b1, 4'd5, 3'd0}; // 7
                7'h25: position = {1'b1, 4'd5, 3'd1}; // 8
                7'h18: position = {1'b1, 4'd5, 3'd2}; // U
                7'h10: position = {1'b1, 4'd5, 3'd3}; // M
                7'h0d: position = {1'b1, 4'd5, 3'd5}; // J

                7'h26: position = {1'b1, 4'd6, 3'd0}; // 9
                7'h0c: position = {1'b1, 4'd6, 3'd1}; // I
                7'h12: position = {1'b1, 4'd6, 3'd2}; // O
                7'h36: position = {1'b1, 4'd6, 3'd3}; // ,
                7'h0e: position = {1'b1, 4'd6, 3'd5}; // K

                7'h27: position = {1'b1, 4'd7, 3'd0}; // 0
                7'h13: position = {1'b1, 4'd7, 3'd1}; // P
                7'h0f: position = {1'b1, 4'd7, 3'd2}; // L
                7'h37: position = {1'b1, 4'd7, 3'd3}; // .
                7'h33: position = {1'b1, 4'd7, 3'd5}; // ;

                7'h2d: position = {1'b1, 4'd8, 3'd0}; // -
                7'h2e: position = {1'b1, 4'd8, 3'd1}; // @ (PC =)
                7'h2f: position = {1'b1, 4'd8, 3'd2}; // [
                7'h38: position = {1'b1, 4'd8, 3'd3}; // /
                7'h34: position = {1'b1, 4'd8, 3'd5}; // : (PC ')

                7'h2a: position = {1'b1, 4'd9, 3'd0}; // Backspace: DELETE
                7'h30: position = {1'b1, 4'd9, 3'd1}; // ]
                7'h50: position = {1'b1, 4'd9, 3'd2}; // left
                7'h28: position = {1'b1, 4'd9, 3'd3}; // Return
                7'h58: position = {1'b1, 4'd9, 3'd3}; // keypad Enter
                7'h4d: position = {1'b1, 4'd9, 3'd4}; // End (MAME)
                7'h4f: position = {1'b1, 4'd9, 3'd5}; // right
                default: position = 8'h00;
            endcase
        end
    endfunction

    // contact of the QL matrix (NanoQL Link command 6) -> USB usage
    function [6:0] ql_contact_usage;
        input [5:0] contact;
        begin
            case (contact)
                6'd0: ql_contact_usage = 7'h3d;
                6'd1: ql_contact_usage = 7'h3a;
                6'd2: ql_contact_usage = 7'h22;
                6'd3: ql_contact_usage = 7'h3b;
                6'd4: ql_contact_usage = 7'h3c;
                6'd5: ql_contact_usage = 7'h3e;
                6'd6: ql_contact_usage = 7'h21;
                6'd7: ql_contact_usage = 7'h24;
                6'd8: ql_contact_usage = 7'h28;
                6'd9: ql_contact_usage = 7'h50;
                6'd10: ql_contact_usage = 7'h52;
                6'd11: ql_contact_usage = 7'h29;
                6'd12: ql_contact_usage = 7'h4f;
                6'd13: ql_contact_usage = 7'h31;
                6'd14: ql_contact_usage = 7'h2c;
                6'd15: ql_contact_usage = 7'h51;
                6'd16: ql_contact_usage = 7'h30;
                6'd17: ql_contact_usage = 7'h1d;
                6'd18: ql_contact_usage = 7'h37;
                6'd19: ql_contact_usage = 7'h06;
                6'd20: ql_contact_usage = 7'h05;
                6'd21: ql_contact_usage = 7'h32;
                6'd22: ql_contact_usage = 7'h10;
                6'd23: ql_contact_usage = 7'h34;
                6'd24: ql_contact_usage = 7'h2f;
                6'd25: ql_contact_usage = 7'h39;
                6'd26: ql_contact_usage = 7'h0e;
                6'd27: ql_contact_usage = 7'h16;
                6'd28: ql_contact_usage = 7'h09;
                6'd29: ql_contact_usage = 7'h2e;
                6'd30: ql_contact_usage = 7'h0a;
                6'd31: ql_contact_usage = 7'h33;
                6'd32: ql_contact_usage = 7'h0f;
                6'd33: ql_contact_usage = 7'h20;
                6'd34: ql_contact_usage = 7'h0b;
                6'd35: ql_contact_usage = 7'h1e;
                6'd36: ql_contact_usage = 7'h04;
                6'd37: ql_contact_usage = 7'h13;
                6'd38: ql_contact_usage = 7'h07;
                6'd39: ql_contact_usage = 7'h0d;
                6'd40: ql_contact_usage = 7'h26;
                6'd41: ql_contact_usage = 7'h1a;
                6'd42: ql_contact_usage = 7'h0c;
                6'd43: ql_contact_usage = 7'h2b;
                6'd44: ql_contact_usage = 7'h15;
                6'd45: ql_contact_usage = 7'h2d;
                6'd46: ql_contact_usage = 7'h1c;
                6'd47: ql_contact_usage = 7'h12;
                6'd48: ql_contact_usage = 7'h25;
                6'd49: ql_contact_usage = 7'h1f;
                6'd50: ql_contact_usage = 7'h23;
                6'd51: ql_contact_usage = 7'h14;
                6'd52: ql_contact_usage = 7'h08;
                6'd53: ql_contact_usage = 7'h27;
                6'd54: ql_contact_usage = 7'h17;
                6'd55: ql_contact_usage = 7'h18;
                6'd56: ql_contact_usage = 7'h69;
                6'd57: ql_contact_usage = 7'h68;
                6'd58: ql_contact_usage = 7'h6a;
                6'd59: ql_contact_usage = 7'h1b;
                6'd60: ql_contact_usage = 7'h19;
                6'd61: ql_contact_usage = 7'h38;
                6'd62: ql_contact_usage = 7'h11;
                6'd63: ql_contact_usage = 7'h36;
                default: ql_contact_usage = 7'h00;
            endcase
        end
    endfunction

    // position() in a block ROM whose 128 entries are written one by one
    // when the design is elaborated. GowinSynthesis had turned the registered
    // case itself into that ROM and filled its default entries with 8'h80
    // (valid, Lynx key 0, the "1"): every PC key without a Lynx key (Num Lock,
    // F1, Tab, the keypad before kp_symbol) typed "1" on the board, never in
    // simulation. In LUTs the table cost the timing of the whole design; as a
    // ROM it costs none. sim/check_hid_rom.py compares the netlist's ROM with
    // position() after a Gowin build.
    reg [7:0] position_rom [0:127];
    integer   pr;
    reg [6:0] pr7;
    initial
        for (pr = 0; pr < 128; pr = pr + 1) begin
            pr7 = pr;
            position_rom[pr] = position(pr7);
        end

    // Two input stages keep the 48 MHz paths short: the byte from mcu_spi is
    // registered (a), its key lookups are registered with it (b), and the
    // event logic below works on the b copies. SPI bytes come microseconds
    // apart, so the two clocks of delay change nothing.
    reg        strobe_a = 1'b0, start_a = 1'b0, strobe_b = 1'b0, start_b = 1'b0;
    reg  [7:0] data_a = 8'd0, data_b = 8'd0;
    wire [6:0] usage_a = (command == 8'd6) ? ql_contact_usage(data_a[5:0]) : data_a[6:0];
    // The AZERTY option is for the physical USB keyboard (command 1), whose
    // usages are key positions. NanoQL Link sends the key of the character
    // typed, already translated by the host's own layout: no second pass.
    // Characters: the AZERTY USB keyboard, and NanoQL Link, which sends the
    // character typed on the host (with Ctrl held, the QL's accented-letter
    // chords: left by position).
    wire       link_cmd = (command == 8'd5) || (command == 8'd6);
    wire       fr_mode = (azerty && (command == 8'd1)) || link_cmd;
    wire [6:0] layout_a = layout(usage_a, azerty && (command == 8'd1));

    // modifiers of the USB keyboard and of NanoQL Link, for the characters
    reg        pc_lshift, pc_rshift, pc_altgr, link_shift, link_ctrl;
    // The keypad is a character key in both layouts (kp_symbol).
    wire [9:0] kp_a = kp_symbol(usage_a);
    wire [9:0] fr_a = kp_a[9]   ? kp_a :
                      !link_cmd ? fr_symbol(usage_a, pc_lshift || pc_rshift, pc_altgr) :
                      link_ctrl ? 10'd0 : us_symbol(usage_a, link_shift);
    reg  [6:0] usage = 7'd0;
    reg  [7:0] pos = 8'd0;
    reg  [9:0] fr = 10'd0;
    reg        kp = 1'b0;
    always @(posedge clk) begin
        strobe_a <= data_strobe;
        start_a <= data_start;
        data_a <= data_in;
        strobe_b <= strobe_a;
        start_b <= start_a;
        data_b <= data_a;
        usage <= usage_a;
        pos <= position_rom[layout_a];
        fr <= fr_a;
        kp <= kp_a[9];
    end
    // this event goes by character: AZERTY, NanoQL Link, or a keypad key
    wire       char_mode = fr_mode || kp;
    wire       is_modifier = (usage == 7'h69) || (usage == 7'h6d) ||   // Shift
                             (usage == 7'h68) || (usage == 7'h6c);     // Ctrl
    wire       release_in = data_b[7];

    // AZERTY key presses wait in a small queue until the Lynx Shift they
    // need is settled; releases go straight to the matrix (or mark a press
    // still queued as a tap).
    localparam integer QD = 8;
    localparam [5:0]   SETTLE6 = SETTLE_MS;
    reg [QD*7-1:0] q_key;           // QD x 7 bits, head in 6:0
    reg [QD*2-1:0] q_req;           // QD x { forced, Shift }
    reg [QD-1:0]   q_tap;
    reg [3:0]      q_n;
    reg [1:0]      guard;           // a few clocks after a press, for the matrix to show it
    reg            tap_d;
    wire           holding_tap;     // a released key kept down by its minimum hold
    reg        tap_pending;
    reg [6:0]  tap_key;
    // the AZERTY key that decides the Lynx Shift
    reg        dec_active, dec_v, dec_down, dec_trailing;
    reg [6:0]  dec_key;
    reg [5:0]  trail;
    reg [5:0]  settle;
    reg        shift_d;
    // usage -> Lynx key of the AZERTY character keys held (their release
    // must free the key chosen at the press, whatever Shift is now)
    reg [3:0]  t_valid;
    reg [27:0] t_usage;
    reg [27:0] t_key;
    reg [1:0]  t_next;

    assign lynx_shift = dec_active ? dec_v : !keys[7];

    always @(posedge clk) begin : events
        reg [6:0] k, rk;
        reg       found, queued;
        reg [1:0] fi;
        reg [2:0] qi;
        integer   i;

        if (reset) begin
            state <= 4'd0;
            command <= 8'd0;
            device <= 8'd0;
            data_out <= 8'd0;
            joystick0 <= 8'd0;
            joystick1 <= 8'd0;
            key_event <= 1'b0;
            f9 <= 1'b0;
            f10 <= 1'b0;
            ev_key_valid <= 1'b0;
            ev_release <= 1'b0;
            ev_key <= 7'd0;
            ev_clear <= 1'b0;
            pc_lshift <= 1'b0;
            pc_rshift <= 1'b0;
            pc_altgr <= 1'b0;
            link_shift <= 1'b0;
            link_ctrl <= 1'b0;
            q_key <= {QD*7{1'b0}};
            q_req <= {QD*2{1'b0}};
            q_tap <= {QD{1'b0}};
            q_n <= 4'd0;
            guard <= 2'd0;
            tap_d <= 1'b0;
            tap_pending <= 1'b0;
            tap_key <= 7'd0;
            dec_active <= 1'b0;
            dec_v <= 1'b0;
            dec_down <= 1'b0;
            dec_trailing <= 1'b0;
            dec_key <= 7'd0;
            trail <= 6'd0;
            settle <= 6'd0;
            shift_d <= 1'b0;
            t_valid <= 4'd0;
            t_usage <= 28'd0;
            t_key <= 28'd0;
            t_next <= 2'd0;
        end else begin
            key_event <= 1'b0;
            ev_key_valid <= 1'b0;
            ev_clear <= 1'b0;

            // a change of the Lynx Shift, or the end of a tap: presses wait
            // SETTLE_MS (one key at a time, so that the ROM sees each one, in order)
            shift_d <= lynx_shift;
            tap_d <= holding_tap;
            if (guard != 2'd0)
                guard <= guard - 2'd1;
            if ((lynx_shift != shift_d) || (tap_d && !holding_tap))
                settle <= SETTLE6 + 6'd1;
            else if (tick && (settle != 6'd0))
                settle <= settle - 6'd1;

            // the deciding key is up: keep its Shift SETTLE_MS more
            if (dec_active && !keys[dec_key])
                dec_down <= 1'b1;
            if (dec_active && dec_down && keys[dec_key] && !dec_trailing) begin
                dec_trailing <= 1'b1;
                trail <= SETTLE6 + 6'd1;
            end else if (dec_trailing) begin
                if (trail == 6'd0) begin
                    dec_active <= 1'b0;
                    dec_trailing <= 1'b0;
                end else if (tick)
                    trail <= trail - 6'd1;
            end

            if (strobe_b) begin
                if (start_b) begin
                    state <= 4'd0;
                    command <= data_b;
                end else begin
                    if (state != 4'd15)
                        state <= state + 4'd1;

                    // command 0: protocol version 1.0
                    if (command == 8'd0) begin
                        if (state == 4'd0) data_out <= 8'h01;
                        if (state == 4'd1) data_out <= 8'h00;
                    end

                    // command 1: one keyboard event (USB keyboard);
                    // 5 and 6: NanoQL Link remote keyboard
                    if (((command == 8'd1) || (command == 8'd5) || (command == 8'd6)) &&
                        (state == 4'd0)) begin
                        key_event <= 1'b1;
                        if (command == 8'd1) begin
                            if (usage == 7'h69) pc_lshift <= !release_in;
                            if (usage == 7'h6d) pc_rshift <= !release_in;
                            if (usage == 7'h6e) pc_altgr <= !release_in;
                        end else begin
                            if ((usage == 7'h69) || (usage == 7'h6d)) link_shift <= !release_in;
                            if ((usage == 7'h68) || (usage == 7'h6c)) link_ctrl <= !release_in;
                        end

                        // the Lynx key of this event, and whether it is queued
                        k = pos[6:0];
                        queued = char_mode && !is_modifier && (fr[9] || pos[7]);
                        if (char_mode && fr[9] && release_in) begin
                            // a character key: the key its press chose
                            found = 1'b0; fi = 2'd0;
                            for (i = 0; i < 4; i = i + 1)
                                if (t_valid[i] && (t_usage[i*7 +: 7] == usage)) begin
                                    found = 1'b1; fi = i[1:0];
                                end
                            k = t_key[fi*7 +: 7];
                            queued = found;
                            if (found) t_valid[fi] <= 1'b0;
                        end else if (char_mode && fr[9])
                            k = fr[6:0];

                        if (queued && !release_in) begin
                            if ((fr[9] ? fr[8] : 1'b1) && (q_n != QD)) begin
                                q_key[q_n*7 +: 7] <= k;
                                q_req[q_n*2 +: 2] <= fr[9] ? {1'b1, fr[7]} : 2'b00;
                                q_tap[q_n] <= 1'b0;
                                q_n <= q_n + 4'd1;
                                if (fr[9]) begin
                                    t_valid[t_next] <= 1'b1;
                                    t_usage[t_next*7 +: 7] <= usage;
                                    t_key[t_next*7 +: 7] <= k;
                                    t_next <= t_next + 2'd1;
                                end
                            end
                        end else if (queued) begin
                            // release: a press still queued becomes a tap
                            found = 1'b0; qi = 3'd0;
                            for (i = 0; i < QD; i = i + 1)
                                if ((i < q_n) && (q_key[i*7 +: 7] == k)) begin
                                    found = 1'b1; qi = i[2:0];
                                end
                            if (found)
                                q_tap[qi] <= 1'b1;
                            else begin
                                ev_key_valid <= 1'b1;
                                ev_release <= 1'b1;
                                ev_key <= k;
                            end
                        end else if (pos[7] && !(char_mode && fr[9])) begin
                            ev_key_valid <= 1'b1;
                            ev_release <= release_in;
                            ev_key <= k;
                        end
                        if (usage == 7'h42) f9 <= !release_in;
                        if (usage == 7'h43) f10 <= !release_in;
                    end

                    // command 3: digital joystick
                    if (command == 8'd3) begin
                        if (state == 4'd0) device <= data_b;
                        if (state == 4'd1) begin
                            if (device == 8'd0) joystick0 <= data_b;
                            if (device == 8'd1) joystick1 <= data_b;
                        end
                    end

                    // command 7 (NanoQL firmware): every USB key released
                    if ((command == 8'd7) && (state == 4'd0)) begin
                        ev_clear <= 1'b1;
                        f9 <= 1'b0;
                        f10 <= 1'b0;
                        pc_lshift <= 1'b0;
                        pc_rshift <= 1'b0;
                        pc_altgr <= 1'b0;
                        link_shift <= 1'b0;
                        link_ctrl <= 1'b0;
                        q_n <= 4'd0;
                        tap_pending <= 1'b0;
                        t_valid <= 4'd0;
                    end
                end
            end else if (tap_pending) begin
                // the release of a tap, right after its press (held by the minimum hold)
                tap_pending <= 1'b0;
                ev_key_valid <= 1'b1;
                ev_release <= 1'b1;
                ev_key <= tap_key;
            end else if ((q_n != 4'd0) && (guard == 2'd0) && !holding_tap) begin
                // the queue head goes to the matrix once the Lynx Shift suits it
                rk = q_key[6:0];
                if (!q_req[1] ? (!dec_active && (settle == 6'd0) && (lynx_shift == shift_d)) :
                    (dec_active && (dec_v == q_req[0]) && (dec_key == rk) && !dec_trailing &&
                     (settle == 6'd0) && (lynx_shift == shift_d))) begin
                    ev_key_valid <= 1'b1;
                    ev_release <= 1'b0;
                    ev_key <= rk;
                    tap_pending <= q_tap[0];
                    tap_key <= rk;
                    q_key <= {7'd0, q_key[QD*7-1:7]};
                    q_req <= {2'd0, q_req[QD*2-1:2]};
                    q_tap <= {1'b0, q_tap[QD-1:1]};
                    q_n <= q_n - 4'd1;
                    guard <= 2'd3;
                end else if (q_req[1] && (!dec_active || (dec_v == q_req[0])) &&
                             !(dec_active && (dec_key == rk) && !dec_trailing)) begin
                    // a character key takes the Lynx Shift
                    dec_active <= 1'b1;
                    dec_v <= q_req[0];
                    dec_key <= rk;
                    dec_down <= 1'b0;
                    dec_trailing <= 1'b0;
                end
            end
        end
    end

    //--- key matrix with minimum hold ----------------------------------------------------------

    reg [3:0]  slot_valid;
    reg [3:0]  slot_pending;
    reg [6:0]  slot_key [0:3];
    reg [5:0]  slot_age [0:3];
    reg [1:0]  slot_next;
    assign holding_tap = |(slot_valid & slot_pending);

    always @(posedge clk) begin : matrix
        reg [79:0] k;
        reg [3:0]  holding;
        reg [3:0]  valid_n, pending_n;
        reg        hit, free;
        reg [1:0]  hit_slot, free_slot, use_slot;
        integer    i;

        if (reset) begin
            keys <= {80{1'b1}};
            tick_count <= 16'd0;
            slot_valid <= 4'd0;
            slot_pending <= 4'd0;
            slot_next <= 2'd0;
            for (i = 0; i < 4; i = i + 1) begin
                slot_key[i] <= 7'd0;
                slot_age[i] <= 6'd0;
            end
        end else begin
            k = keys;
            valid_n = slot_valid;
            pending_n = slot_pending;
            tick_count <= tick ? 16'd0 : tick_count + 16'd1;

            // a slot holds its key until it has been down for HOLD_MS
            for (i = 0; i < 4; i = i + 1) begin
                holding[i] = slot_valid[i] && !(tick && (slot_age[i] == HOLD_MS));
                if (tick && slot_valid[i]) begin
                    if (slot_age[i] == HOLD_MS) begin
                        valid_n[i] = 1'b0;
                        if (slot_pending[i]) k[slot_key[i]] = 1'b1;
                        pending_n[i] = 1'b0;
                    end else
                        slot_age[i] <= slot_age[i] + 6'd1;
                end
            end

            hit = 1'b0; hit_slot = 2'd0; free = 1'b0; free_slot = 2'd0;
            for (i = 3; i >= 0; i = i - 1) begin
                if (holding[i] && (slot_key[i] == ev_key)) begin hit = 1'b1; hit_slot = i[1:0]; end
                if (!valid_n[i]) begin free = 1'b1; free_slot = i[1:0]; end
            end

            if (ev_clear) begin
                // every USB key released: keep only the keys still inside their hold
                k = {80{1'b1}};
                for (i = 0; i < 4; i = i + 1)
                    if (holding[i]) begin
                        k[slot_key[i]] = 1'b0;
                        pending_n[i] = 1'b1;
                    end
            end else if (ev_key_valid && ev_release) begin
                if (hit)
                    pending_n[hit_slot] = 1'b1;          // released later, at the end of its hold
                else
                    k[ev_key] = 1'b1;
            end else if (ev_key_valid) begin
                use_slot = hit ? hit_slot : free ? free_slot : slot_next;
                if (!hit && !free) begin
                    // reuse the oldest slot: apply its deferred release now
                    if (slot_pending[slot_next]) k[slot_key[slot_next]] = 1'b1;
                    slot_next <= slot_next + 2'd1;
                end
                k[ev_key] = 1'b0;
                valid_n[use_slot] = 1'b1;
                pending_n[use_slot] = 1'b0;
                slot_key[use_slot] <= ev_key;
                slot_age[use_slot] <= 6'd0;
            end

            keys <= k;
            slot_valid <= valid_n;
            slot_pending <= pending_n;
        end
    end

endmodule
