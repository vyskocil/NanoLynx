// Tape information line, end to end on the board's modules:
// fake microSD -> lynx_tape_sd -> lynx_tape_port -> lynx_tap + lynx_tape_info.
// A synthetic .TAP: "HELLO" (M), "Second" (B), then an A (data) file.
`timescale 1ns/1ps
module tb_tape_info;
    reg clk = 0;
    always #10.4167 clk = ~clk;

    reg [7:0] file [0:4095];
    integer size = 0, i, errors = 0;
    task put(input [7:0] b); begin file[size] = b; size = size + 1; end endtask
    task put_str(input [8*16-1:0] str, input integer n);
        integer j; begin for (j = n - 1; j >= 0; j = j - 1) put(str[j*8 +: 8]); end endtask

    initial begin
        // "HELLO" M: 'M' len16 data[len] + 7 bytes
        put(8'hA5); put(8'h22); put_str("HELLO", 5); put(8'h22);
        put("M"); put(8'd4); put(8'd0); for (i = 0; i < 4 + 7; i = i + 1) put(8'h11);
        for (i = 0; i < 6; i = i + 1) put(8'h00);
        // "Second" B: 'B' len16 data[len] + 3 bytes (shown with its small letters)
        put(8'h22); put_str("Second", 6); put(8'h22);
        put("B"); put(8'd3); put(8'd0); for (i = 0; i < 3 + 3; i = i + 1) put(8'h22);
        for (i = 0; i < 4; i = i + 1) put(8'h00);
        // A file: 'A' load16 len16 + data + 12
        put("A"); put(8'd0); put(8'd0); put(8'd2); put(8'd0); for (i = 0; i < 2 + 12; i = i + 1) put(8'h33);
    end

    reg reset = 1, mounted = 0, motor = 0, cpu_ce = 0;
    always @(posedge clk) cpu_ce <= ~cpu_ce;

    wire [24:0] size25;
    wire is_wav, ready;
    wire [24:0] rd_addr, tap_addr, info_addr, tap_pos;
    wire rd_req, rd_ack, tap_req, info_req, player_ack, info_ack, tap_tape, tap_running, tap_eot;
    wire [7:0] rd_data;
    wire sd_read_start;
    wire [31:0] sd_sector;
    reg  sd_busy = 0, sd_done = 0, sd_valid = 0;
    reg  [8:0] sd_addr = 0;
    reg  [7:0] sd_byte = 0;
    wire [255:0] text;
    wire visible;

    lynx_tape_sd tsd (.clk(clk), .reset(reset), .image_mounted(mounted), .image_size(size),
        .size(size25), .is_wav(is_wav), .ready_pulse(ready), .rd_addr(rd_addr), .rd_req(rd_req),
        .rd_ack(rd_ack), .rd_data(rd_data), .sd_read_start(sd_read_start), .sd_sector(sd_sector),
        .sd_busy(sd_busy), .sd_done(sd_done), .sd_byte_valid(sd_valid), .sd_byte_addr(sd_addr), .sd_byte(sd_byte));
    lynx_tape_port port (.clk(clk), .reset(reset), .motor(motor), .player_req(tap_req), .player_addr(tap_addr),
        .player_ack(player_ack), .info_req(info_req), .info_addr(info_addr), .info_ack(info_ack),
        .rd_req(rd_req), .rd_addr(rd_addr), .rd_ack(rd_ack));
    lynx_tap tap (.clock(clk), .rewind(ready), .cpu_ce(cpu_ce), .m128(1'b0), .play(motor), .speed(3'd5),
        .size(size25), .rd_addr(tap_addr), .rd_req(tap_req), .rd_ack(player_ack), .rd_data(rd_data),
        .tape(tap_tape), .running(tap_running), .eot(tap_eot), .pos(tap_pos), .file_type(), .in_file(), .speed_used());
    // 1 ms instead of 10 s for the auto-hide, to keep the bench short
    lynx_tape_info #(.CLOCK_HZ(48_000), .SHOW_S(1)) info (.clk(clk), .reset(reset), .size(size25), .is_wav(is_wav), .motor(motor),
        .tape_pos(tap_pos), .tape_end(tap_eot), .rd_addr(info_addr), .rd_req(info_req), .rd_ack(info_ack),
        .rd_data(rd_data), .text(text), .visible(visible));

    integer lat = 0, cnt = 0;
    always @(posedge clk) begin
        sd_done <= 0; sd_valid <= 0;
        if (!sd_busy) begin
            if (sd_read_start) begin lat = lat + 1; if (lat == 500) begin sd_busy <= 1; cnt = 0; lat = 0; end end
        end else begin
            cnt = cnt + 1;
            if (cnt[0] && cnt <= 1024) begin
                sd_valid <= 1; sd_addr <= (cnt - 1) / 2;
                sd_byte <= (sd_sector * 512 + (cnt - 1) / 2 < size) ? file[sd_sector * 512 + (cnt - 1) / 2] : 8'h00;
            end
            if (cnt == 1030) begin sd_busy <= 0; sd_done <= 1; end
        end
    end

    function [8*32-1:0] trimmed(input [255:0] t); trimmed = t; endfunction
    task expect_text(input [8*32-1:0] want, input [8*24-1:0] what);
        reg [255:0] w;
        integer n, j;
        begin
            // pad the expected string with spaces to 32 characters
            w = {32{8'h20}}; n = 0;
            while (n < 32 && want[(31-n)*8 +: 8] == 8'h00) n = n + 1;      // leading zero bytes of the literal
            for (j = 0; j < 32 - n; j = j + 1) w[255 - j*8 -: 8] = want[(31-n-j)*8 +: 8];
            if (text !== w) begin errors = errors + 1; $display("FAIL %0s: [%0s]", what, text); end
            else $display("ok   %0s: [%0s]", what, text);
        end
    endtask

    initial begin
        repeat (10) @(posedge clk); reset = 0;
        repeat (10) @(posedge clk); mounted = 1; @(posedge clk); mounted = 0;
        repeat (20000) @(posedge clk);
        expect_text("TYPE MLOAD \"HELLO\"", "first file, stopped");
        motor = 1;
        repeat (200000) @(posedge clk);
        if (text[255 -: 96] !== "TAPE > HELLO" || text[255 - 27*8 -: 8] !== "%") begin
            errors = errors + 1; $display("FAIL playing: [%0s]", text);
        end else $display("ok   playing: [%0s]", text);
        // the ROM stops the motor once the body is in: lynx_tap is then skipping the zeros
        wait (tap.st == 4'd5);
        repeat (2000) @(posedge clk);
        motor = 0;
        repeat (20000) @(posedge clk);
        expect_text("TYPE LOAD \"Second\"", "second file, stopped");
        motor = 1;
        wait (tap_eot);
        motor = 0;
        repeat (20000) @(posedge clk);
        expect_text("TAPE: END - REWIND IN MENU", "end of tape");
        if (!visible) begin errors = errors + 1; $display("FAIL line hidden too early"); end
        repeat (60000) @(posedge clk);
        if (visible) begin errors = errors + 1; $display("FAIL line still shown after the delay"); end
        else $display("ok   line hidden after the delay");
        $display("%s (%0d errors)", errors == 0 ? "PASS" : "FAIL", errors);
        $finish;
    end
endmodule
