// Unit test of lynx_tape_sd: a player reads the image byte by byte at a
// steady rate (as lynx_tap does at the 4x turbo), the fake microSD answers
// each sector after a long Companion latency. Checks every byte, that the
// read-ahead hides the latency, rewind and a jump, and the RIFF detection.
`timescale 1ns/1ps
module tb_tape_sd;
    reg clk = 0;
    always #10.4167 clk = ~clk;

    localparam integer SIZE = 5000;          // not a multiple of 512
    localparam integer SD_LATENCY = 20000;   // clocks before the sector starts (~0.4 ms)
    localparam integer BYTE_PERIOD = 300;    // player asks a byte every 300 clocks

    reg [7:0] file [0:SIZE-1];
    integer i;
    reg riff = 0;
    initial for (i = 0; i < SIZE; i = i + 1) file[i] = (i * 37 + (i >> 9)) & 8'hff;

    reg reset = 1;
    reg mounted = 0;
    reg [63:0] size64 = SIZE;
    wire [24:0] size;
    wire is_wav, ready;
    reg  [24:0] rd_addr = 0;
    reg  rd_req = 0;
    wire rd_ack;
    wire [7:0] rd_data;
    wire sd_read_start;
    wire [31:0] sd_sector;
    reg sd_busy = 0, sd_done = 0, sd_byte_valid = 0;
    reg [8:0] sd_byte_addr = 0;
    reg [7:0] sd_byte = 0;

    lynx_tape_sd dut (
        .clk(clk), .reset(reset), .image_mounted(mounted), .image_size(size64),
        .size(size), .is_wav(is_wav), .ready_pulse(ready),
        .rd_addr(rd_addr), .rd_req(rd_req), .rd_ack(rd_ack), .rd_data(rd_data),
        .sd_read_start(sd_read_start), .sd_sector(sd_sector), .sd_busy(sd_busy), .sd_done(sd_done),
        .sd_byte_valid(sd_byte_valid), .sd_byte_addr(sd_byte_addr), .sd_byte(sd_byte)
    );

    // fake Companion: latency, then 512 bytes, one every 2 clocks
    integer lat = 0, cnt = 0, sectors_read = 0;
    always @(posedge clk) begin
        sd_done <= 0; sd_byte_valid <= 0;
        if (!sd_busy) begin
            if (sd_read_start) begin
                lat = lat + 1;
                if (lat >= SD_LATENCY) begin sd_busy <= 1; cnt = 0; lat = 0; end
            end
        end else begin
            cnt = cnt + 1;
            if (cnt[0] && cnt <= 1024) begin
                sd_byte_valid <= 1;
                sd_byte_addr <= (cnt - 1) / 2;
                sd_byte <= (riff && sd_sector == 0 && (cnt-1)/2 < 4) ? "RIFF" >> (8*(3-(cnt-1)/2)) :
                           ((sd_sector * 512 + (cnt - 1) / 2) < SIZE) ? file[sd_sector * 512 + (cnt - 1) / 2] : 8'h55;
            end
            if (cnt == 1030) begin sd_busy <= 0; sd_done <= 1; sectors_read = sectors_read + 1; end
        end
    end

    integer errors = 0, waited, max_wait_after_first = 0, pos;
    task read_byte(input integer a, input integer check_wait);
        begin
            rd_addr <= a; rd_req <= 1; waited = 0;
            @(posedge clk);
            while (!rd_ack) begin @(posedge clk); waited = waited + 1; end
            rd_req <= 0;
            if (rd_data !== file[a]) begin
                errors = errors + 1;
                if (errors < 5) $display("byte %0d: got %h expected %h", a, rd_data, file[a]);
            end
            if (check_wait && waited > max_wait_after_first) max_wait_after_first = waited;
            @(posedge clk);
        end
    endtask

    initial begin
        repeat (10) @(posedge clk);
        reset = 0;
        repeat (10) @(posedge clk);
        mounted = 1; @(posedge clk); mounted = 0;
        @(posedge ready);
        $display("ready: size %0d, wav %0d", size, is_wav);

        // sequential play
        for (pos = 0; pos < SIZE; pos = pos + 1) begin
            read_byte(pos, pos >= 1);
            repeat (BYTE_PERIOD) @(posedge clk);
        end
        $display("sequential: %0d errors, worst wait after the first byte %0d clocks, %0d sector reads",
                 errors, max_wait_after_first, sectors_read);
        if (max_wait_after_first > 4) begin $display("FAIL: the read-ahead did not hide the latency"); errors = errors + 1; end

        // rewind and a jump into the middle
        read_byte(0, 0); read_byte(1, 0); read_byte(3000, 0); read_byte(3001, 0); read_byte(4999, 0);

        // a WAV: RIFF at the start
        riff = 1;
        file[0] = "R"; file[1] = "I"; file[2] = "F"; file[3] = "F";
        mounted = 1; @(posedge clk); mounted = 0;
        @(posedge ready);
        $display("remount: wav %0d", is_wav);
        if (!is_wav) errors = errors + 1;
        read_byte(2, 0); read_byte(700, 0);

        $display("%s (%0d errors)", errors == 0 ? "PASS" : "FAIL", errors);
        $finish;
    end
endmodule
