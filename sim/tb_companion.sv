// Unit test of the FPGA Companion targets: lynx_companion_hid (keyboard,
// AZERTY, joystick, F9) and lynx_companion_sysctrl (identity, menu values,
// gzipped menu XML).
`timescale 1ns/1ps
module tb_companion;
    reg clk = 0;
    always #10.4167 clk = ~clk;
    reg reset = 1;
    reg hid_strobe = 0, sys_strobe = 0, start = 0;
    reg [7:0] din = 0;
    reg azerty = 0;
    reg [3:0] row = 0;
    wire [7:0] col, hid_out, sys_out, joy0, joy1;
    wire esc, reset_key;

    // 2 ms minimum hold and Shift settle to keep the bench short (48 MHz clock)
    lynx_companion_hid #(.HOLD_MS(2), .SETTLE_MS(2)) hid (
        .clk(clk), .reset(reset), .data_strobe(hid_strobe), .data_start(start), .data_in(din),
        .data_out(hid_out), .azerty(azerty), .row(row), .col(col), .esc(esc), .reset_key(reset_key),
        .joystick0(joy0), .joystick1(joy1), .key_event()
    );

    wire [1:0] sys_reset, model;
    wire paused, cas_off, int_stock, tape_normal, tape_audio, rewind, wide, kb_fr, swap;
    wire [1:0] v60, scan;
    wire       scan3;
    wire smooth;
    lynx_companion_sysctrl sys (
        .clk(clk), .reset(reset), .data_strobe(sys_strobe), .data_start(start), .data_in(din),
        .data_out(sys_out), .sd_irq(1'b0), .sd_iack(), .int_out_n(), .buttons(2'b00),
        .system_reset(sys_reset), .paused(paused), .model(model), .cas_off(cas_off),
        .int_stock(int_stock), .tape_normal(tape_normal), .tape_audio(tape_audio), .tape_rewind(rewind), .video_mode(v60),
        .video_wide(wide), .video_smooth(smooth), .video_scan(scan), .video_scan3(scan3), .azerty(kb_fr), .swap_joy(swap), .status_seen(), .config_seen()
    );

    integer errors = 0;
    task send(input target, input [7:0] cmd, input [7:0] a, input [7:0] b, input integer n);
        begin
            @(posedge clk); din <= cmd; start <= 1; if (target) sys_strobe <= 1; else hid_strobe <= 1;
            @(posedge clk); start <= 0; hid_strobe <= 0; sys_strobe <= 0;
            // SPI bytes come microseconds apart; lynx_companion_hid takes 2 clocks per byte
            repeat (4) @(posedge clk);
            if (n > 0) begin
                @(posedge clk); din <= a; if (target) sys_strobe <= 1; else hid_strobe <= 1;
                @(posedge clk); hid_strobe <= 0; sys_strobe <= 0;
                repeat (4) @(posedge clk);
            end
            if (n > 1) begin
                @(posedge clk); din <= b; if (target) sys_strobe <= 1; else hid_strobe <= 1;
                @(posedge clk); hid_strobe <= 0; sys_strobe <= 0;
                repeat (4) @(posedge clk);
            end
            repeat (2) @(posedge clk);
        end
    endtask
    task expect_key(input [3:0] r, input [2:0] bitn, input pressed, input [8*24-1:0] what);
        begin
            if (!pressed) repeat (150000) @(posedge clk);   // past the minimum hold
            row = r; #1;
            if (col[bitn] !== !pressed) begin errors = errors + 1; $display("FAIL %0s: row %0d = %b", what, r, col); end
        end
    endtask
    reg [7:0] first, second;
    integer k, seen6, seenA, bad;

    task wait_ms(input integer n);
        repeat (n * 48000) @(posedge clk);
    endtask
    task all_up(input [8*24-1:0] what);
        integer r;
        begin
            for (r = 0; r < 10; r = r + 1) begin
                row = r; #1;
                if (col !== 8'hff) begin errors = errors + 1; $display("FAIL %0s: row %0d = %b", what, r, col); end
            end
        end
    endtask
    // NanoQL Link: Shift contact, key contact; expected Lynx key and Lynx Shift
    task link_char(input shifted, input [7:0] contact, input [3:0] r, input [2:0] b, input shift,
                   input [8*24-1:0] what);
        begin
            if (shifted) send(0, 8'd6, 8'd56, 0, 1);
            send(0, 8'd6, contact, 0, 1);
            wait_ms(6);
            row = r; #1;
            if (col[b] !== 1'b0) begin errors = errors + 1; $display("FAIL %0s: key row %0d = %b", what, r, col); end
            row = 0; #1;
            if (col[7] !== !shift) begin errors = errors + 1; $display("FAIL %0s: Shift %b", what, !col[7]); end
            send(0, 8'd6, contact | 8'h80, 0, 1);
            if (shifted) send(0, 8'd6, 8'd184, 0, 1);
            wait_ms(8);
            all_up(what);
        end
    endtask
    // AZERTY: modifier (0 none), key; expected Lynx key and Lynx Shift
    task fr_char(input [7:0] mod, input [7:0] usage, input [3:0] r, input [2:0] b, input shift,
                 input [8*24-1:0] what);
        begin
            if (mod != 0) send(0, 8'd1, mod, 0, 1);
            send(0, 8'd1, usage, 0, 1);
            wait_ms(6);
            row = r; #1;
            if (col[b] !== 1'b0) begin errors = errors + 1; $display("FAIL %0s: key row %0d = %b", what, r, col); end
            row = 0; #1;
            if (col[7] !== !shift) begin errors = errors + 1; $display("FAIL %0s: Shift %b", what, !col[7]); end
            send(0, 8'd1, usage | 8'h80, 0, 1);
            if (mod != 0) send(0, 8'd1, mod | 8'h80, 0, 1);
            wait_ms(8);
            all_up(what);
        end
    endtask

    initial begin
        repeat (4) @(posedge clk); reset = 0;
        send(0, 8'd1, 8'h13, 0, 1);            expect_key(7, 1, 1, "P pressed");
        send(0, 8'd1, 8'h93, 0, 1);            expect_key(7, 1, 0, "P released");
        send(0, 8'd1, 8'h69, 0, 1);            expect_key(0, 7, 1, "left shift");
        send(0, 8'd1, 8'h29, 0, 1);            if (!esc) begin errors = errors + 1; $display("FAIL esc"); end
        send(0, 8'd7, 8'h00, 0, 1);            expect_key(0, 7, 0, "snapshot clears shift");
                                               if (esc) begin errors = errors + 1; $display("FAIL esc clear"); end
        azerty = 1;
        send(0, 8'd1, 8'h14, 0, 1); wait_ms(4); expect_key(2, 5, 1, "AZERTY A -> Lynx A");
        send(0, 8'd1, 8'h94, 0, 1);            expect_key(2, 5, 0, "AZERTY A released");
        send(0, 8'd1, 8'h33, 0, 1); wait_ms(4); expect_key(5, 3, 1, "AZERTY M -> Lynx M");
        send(0, 8'd1, 8'hb3, 0, 1);            expect_key(5, 3, 0, "AZERTY M released");
        // characters: & = Lynx Shift+6, Shift+& = Lynx 1 without Shift
        fr_char(8'h00, 8'h1e, 0, 0, 0, "1 -> 1");
        fr_char(8'h69, 8'h1e, 4, 0, 1, "Shift+1 -> & (Shift+6)");
        fr_char(8'h69, 8'h20, 2, 0, 1, "Shift+3 -> \" (Shift+2)");
        fr_char(8'h69, 8'h23, 8, 0, 0, "Shift+6 -> -");
        fr_char(8'h69, 8'h25, 7, 0, 1, "Shift+8 -> _ (Shift+0)");
        fr_char(8'h00, 8'h2d, 6, 0, 1, ") -> Shift+9");
        fr_char(8'h00, 8'h2e, 8, 0, 1, "= -> Shift+-");
        fr_char(8'h69, 8'h2e, 7, 5, 1, "+ -> Shift+;");
        fr_char(8'h00, 8'h10, 6, 3, 0, ", -> ,");
        fr_char(8'h69, 8'h10, 8, 3, 1, "? -> Shift+/");
        fr_char(8'h00, 8'h36, 7, 5, 0, "; -> ;");
        fr_char(8'h69, 8'h36, 7, 3, 0, "Shift+; -> .");
        fr_char(8'h00, 8'h37, 8, 5, 0, ": -> :");
        fr_char(8'h69, 8'h37, 8, 3, 0, "Shift+: -> /");
        fr_char(8'h00, 8'h38, 0, 0, 1, "! -> Shift+1");
        fr_char(8'h00, 8'h31, 8, 5, 1, "* -> Shift+:");
        fr_char(8'h00, 8'h30, 1, 1, 1, "$ -> Shift+4");
        fr_char(8'h69, 8'h34, 3, 0, 1, "% -> Shift+5");
        fr_char(8'h00, 8'h64, 6, 3, 1, "< -> Shift+,");
        fr_char(8'h6e, 8'h27, 8, 1, 0, "AltGr+0 -> @");
        fr_char(8'h6e, 8'h22, 8, 2, 0, "AltGr+5 -> [");
        fr_char(8'h00, 8'h1f, 2, 0, 0, "2 -> 2");
        fr_char(8'h00, 8'h23, 4, 0, 0, "6 -> 6");
        fr_char(8'h69, 8'h1f, 2, 0, 0, "Shift+2 (e acute) -> 2");
        fr_char(8'h00, 8'h34, 3, 0, 1, "u grave -> % (Shift+5)");
        fr_char(8'h69, 8'h30, 1, 1, 1, "Shift+$ (pound) -> $");
        // numeric keypad (AZERTY): digits without Shift, * and + with the Lynx Shift
        fr_char(8'h00, 8'h59, 0, 0, 0, "AZERTY KP1 -> 1");
        fr_char(8'h00, 8'h62, 7, 0, 0, "AZERTY KP0 -> 0");
        fr_char(8'h69, 8'h5d, 3, 0, 0, "AZERTY Shift+KP5 -> 5");
        fr_char(8'h00, 8'h55, 8, 5, 1, "AZERTY KP* -> Shift+:");
        fr_char(8'h00, 8'h57, 7, 5, 1, "AZERTY KP+ -> Shift+;");
        fr_char(8'h00, 8'h63, 7, 3, 0, "AZERTY KP. -> .");
        fr_char(8'h00, 8'h58, 9, 3, 0, "AZERTY KP Enter -> Return");
        // a character the Lynx lacks: nothing
        send(0, 8'd1, 8'h35, 0, 1); wait_ms(6); all_up("superscript 2");
        send(0, 8'd1, 8'hb5, 0, 1);
        // a letter with Shift held keeps the Shift
        send(0, 8'd1, 8'h69, 0, 1); send(0, 8'd1, 8'h14, 0, 1); wait_ms(6);
        expect_key(2, 5, 1, "Shift+A: A"); expect_key(0, 7, 1, "Shift+A: Shift");
        send(0, 8'd1, 8'h94, 0, 1); send(0, 8'd1, 8'he9, 0, 1); wait_ms(8); all_up("Shift+A up");
        // ) then A typed fast (taps): never A with the Shift of )
        send(0, 8'd1, 8'h2d, 0, 1); send(0, 8'd1, 8'had, 0, 1);
        send(0, 8'd1, 8'h14, 0, 1); send(0, 8'd1, 8'h94, 0, 1);
        seen6 = 0; seenA = 0; bad = 0;
        for (k = 0; k < 20 * 960; k = k + 1) begin   // 20 ms in 50-clock steps
            repeat (50) @(posedge clk);
            row = 6; #1; if (!col[0]) seen6 = 1;
            row = 2; #1; if (!col[5]) begin seenA = 1; row = 0; #1; if (!col[7]) bad = 1; end
        end
        if (!seen6 || !seenA || bad) begin
            errors = errors + 1; $display("FAIL )A sequence: 9 %0d A %0d A+Shift %0d", seen6, seenA, bad);
        end
        all_up(")A up");
        // NanoQL Link contact of A (36 = usage 0x04) stays A with AZERTY on
        send(0, 8'd6, 8'd36, 0, 1); wait_ms(4); expect_key(2, 5, 1, "Link A with AZERTY on");
        send(0, 8'd6, 8'd164, 0, 1);           expect_key(2, 5, 0, "Link A up");
        azerty = 0;
        // numeric keypad (QWERTY): the same Lynx keys
        fr_char(8'h00, 8'h5f, 5, 0, 0, "QWERTY KP7 -> 7");
        fr_char(8'h69, 8'h61, 6, 0, 0, "QWERTY Shift+KP9 -> 9");
        fr_char(8'h00, 8'h56, 8, 0, 0, "QWERTY KP- -> -");
        fr_char(8'h00, 8'h54, 8, 3, 0, "QWERTY KP/ -> /");
        fr_char(8'h00, 8'h57, 7, 5, 1, "QWERTY KP+ -> Shift+;");
        fr_char(8'h00, 8'h55, 8, 5, 1, "QWERTY KP* -> Shift+:");
        fr_char(8'h00, 8'h58, 9, 3, 0, "QWERTY KP Enter -> Return");
        send(0, 8'd1, 8'h53, 0, 1); wait_ms(6); all_up("Num Lock: nothing");
        send(0, 8'd1, 8'hd3, 0, 1);
        // the keypad in QWERTY leaves the ordinary keys as they were
        send(0, 8'd1, 8'h13, 0, 1);            expect_key(7, 1, 1, "QWERTY P after keypad");
        send(0, 8'd1, 8'h93, 0, 1);            expect_key(7, 1, 0, "QWERTY P after keypad up");
        send(0, 8'd1, 8'h42, 0, 1);           if (!reset_key) begin errors = errors + 1; $display("FAIL F9"); end
        send(0, 8'd1, 8'hc2, 0, 1);            if (reset_key) begin errors = errors + 1; $display("FAIL F9 up"); end
        // NanoQL Link: command 6 with QL contact 37 (USB usage 0x13 = P), command 5 raw usage
        send(0, 8'd6, 8'd37, 0, 1); wait_ms(4); expect_key(7, 1, 1, "Link contact P");
        send(0, 8'd6, 8'd165, 0, 1);           expect_key(7, 1, 0, "Link contact P up");
        send(0, 8'd6, 8'd56, 0, 1);            expect_key(0, 7, 1, "Link contact shift");
        send(0, 8'd6, 8'd184, 0, 1);           expect_key(0, 7, 0, "Link contact shift up");
        send(0, 8'd5, 8'h28, 0, 1); wait_ms(4); expect_key(9, 3, 1, "Link raw Return");
        send(0, 8'd5, 8'ha8, 0, 1);            expect_key(9, 3, 0, "Link raw Return up");
        // NanoQL Link characters: a US QWERTY key and its Shift (QL contacts)
        link_char(1, 8'd49, 8, 1, 0, "Link @ -> @");
        link_char(1, 8'd7,  4, 0, 1, "Link & -> Shift+6");
        link_char(1, 8'd23, 2, 0, 1, "Link \" -> Shift+2");
        link_char(0, 8'd23, 5, 0, 1, "Link ' -> Shift+7");
        link_char(1, 8'd31, 8, 5, 0, "Link : -> :");
        link_char(0, 8'd29, 8, 0, 1, "Link = -> Shift+-");
        link_char(1, 8'd48, 8, 5, 1, "Link * -> Shift+:");
        link_char(1, 8'd35, 0, 0, 1, "Link ! -> Shift+1");
        link_char(0, 8'd35, 0, 0, 0, "Link 1 -> 1");
        send(0, 8'd3, 8'd1, 8'h18, 2);         if (joy1 !== 8'h18) begin errors = errors + 1; $display("FAIL joy1 %h", joy1); end

        send(1, 8'd4, "M", 8'd1, 2);           if (model !== 2'd1) begin errors = errors + 1; $display("FAIL model"); end
        send(1, 8'd4, "M", 8'd3, 2);           if (model !== 2'd3) begin errors = errors + 1; $display("FAIL model 128K"); end
        if (cas_off !== 1'b1) begin errors = errors + 1; $display("FAIL CAS blanking: default is not Off"); end
        send(1, 8'd4, "B", 8'd0, 2);           if (cas_off !== 1'b0) begin errors = errors + 1; $display("FAIL CAS blanking On"); end
        send(1, 8'd4, "B", 8'd1, 2);           if (cas_off !== 1'b1) begin errors = errors + 1; $display("FAIL CAS blanking Off"); end
        if (int_stock !== 1'b0) begin errors = errors + 1; $display("FAIL interrupts: default is not the fix"); end
        send(1, 8'd4, "N", 8'd1, 2);           if (int_stock !== 1'b1) begin errors = errors + 1; $display("FAIL interrupts Original"); end
        send(1, 8'd4, "N", 8'd0, 2);           if (int_stock !== 1'b0) begin errors = errors + 1; $display("FAIL interrupts SPlynx fix"); end
        send(1, 8'd4, "V", 8'd1, 2);           if (v60 != 2'd1) begin errors = errors + 1; $display("FAIL 60 Hz"); end
        send(1, 8'd4, "V", 8'd2, 2);           if (v60 != 2'd2) begin errors = errors + 1; $display("FAIL 50 Hz std"); end
        send(1, 8'd4, "V", 8'd3, 2);           if (v60 != 2'd3) begin errors = errors + 1; $display("FAIL 50 Hz locked"); end
        send(1, 8'd4, "S", 8'd1, 2);           if (!smooth) begin errors = errors + 1; $display("FAIL smoothing"); end
        send(1, 8'd4, "L", 8'd3, 2);           if (scan != 2'd3) begin errors = errors + 1; $display("FAIL scanlines"); end
        send(1, 8'd4, "H", 8'd1, 2);           if (scan3 != 1'b1) begin errors = errors + 1; $display("FAIL scanline size"); end
        send(1, 8'd4, "R", 8'd0, 2);           if (sys_reset !== 0) begin errors = errors + 1; $display("FAIL reset"); end
        // identity: 5c 42 00
        @(posedge clk); din <= 0; start <= 1; sys_strobe <= 1; @(posedge clk); start <= 0; sys_strobe <= 0;
        @(posedge clk); sys_strobe <= 1; @(posedge clk); sys_strobe <= 0; @(posedge clk); first = sys_out;
        @(posedge clk); sys_strobe <= 1; @(posedge clk); sys_strobe <= 0; @(posedge clk); second = sys_out;
        if (first !== 8'h5c || second !== 8'h42) begin errors = errors + 1; $display("FAIL id %h %h", first, second); end
        // menu XML: gzip magic 1f 8b
        @(posedge clk); din <= 8; start <= 1; sys_strobe <= 1; @(posedge clk); start <= 0; sys_strobe <= 0;
        @(posedge clk); sys_strobe <= 1; @(posedge clk); sys_strobe <= 0; @(posedge clk); first = sys_out;
        @(posedge clk); sys_strobe <= 1; @(posedge clk); sys_strobe <= 0; @(posedge clk); second = sys_out;
        if (first !== 8'h1f || second !== 8'h8b) begin errors = errors + 1; $display("FAIL xml %h %h", first, second); end

        // minimum hold: a 2 us tap stays down for the hold, then goes up
        send(0, 8'd1, 8'h13, 0, 1); send(0, 8'd1, 8'h93, 0, 1);
        row = 7; #1; if (col[1] !== 1'b0) begin errors = errors + 1; $display("FAIL short tap not held"); end
        repeat (60000) @(posedge clk); #1;
        if (col[1] !== 1'b0) begin errors = errors + 1; $display("FAIL short tap released too early"); end
        repeat (90000) @(posedge clk); #1;
        if (col[1] !== 1'b1) begin errors = errors + 1; $display("FAIL short tap stuck"); end
        // all-released snapshot inside the hold keeps the key until the hold ends
        send(0, 8'd1, 8'h13, 0, 1); send(0, 8'd7, 8'h00, 0, 1);
        row = 7; #1; if (col[1] !== 1'b0) begin errors = errors + 1; $display("FAIL snapshot cut the hold"); end
        repeat (150000) @(posedge clk); #1;
        if (col[1] !== 1'b1) begin errors = errors + 1; $display("FAIL snapshot left key stuck"); end
        // five quick taps (slot reuse): everything up once the holds are over
        send(0, 8'd1, 8'h04, 0, 1); send(0, 8'd1, 8'h84, 0, 1);
        send(0, 8'd1, 8'h05, 0, 1); send(0, 8'd1, 8'h85, 0, 1);
        send(0, 8'd1, 8'h06, 0, 1); send(0, 8'd1, 8'h86, 0, 1);
        send(0, 8'd1, 8'h07, 0, 1); send(0, 8'd1, 8'h87, 0, 1);
        send(0, 8'd1, 8'h08, 0, 1); send(0, 8'd1, 8'h88, 0, 1);
        row = 1; #1; if (col[2] !== 1'b0) begin errors = errors + 1; $display("FAIL fifth tap not held"); end
        repeat (150000) @(posedge clk);
        for (k = 0; k < 10; k = k + 1) begin
            row = k; #1;
            if (col !== 8'hff) begin errors = errors + 1; $display("FAIL row %0d stuck %b", k, col); end
        end
        // a held key stays down past the hold
        send(0, 8'd1, 8'h2c, 0, 1);
        repeat (300000) @(posedge clk); row = 4; #1;
        if (col[3] !== 1'b0) begin errors = errors + 1; $display("FAIL held key released"); end
        send(0, 8'd1, 8'hac, 0, 1); row = 4; #1;
        if (col[3] !== 1'b1) begin errors = errors + 1; $display("FAIL held key release delayed"); end

        $display("%s (%0d errors)", errors == 0 ? "PASS" : "FAIL", errors);
        $finish;
    end
endmodule
