// Tape image byte source for lynx_tap / lynx_wav, streamed from the microSD.
//
// On MiSTer the tape image is downloaded to DDR3 (Shaeon's tape_ddr). Here
// the players read it straight from the image file through FPGA Companion
// (slot 1): sector N of the file is kept in buffer N[0], and while the player
// reads sector N the next one is fetched into the other buffer, so the tape
// signal never waits for the card. The byte port is the players' own:
// rd_addr is held while rd_req is high and answered with a one-clock rd_ack.
//
// After a mount, sector 0 is read first; "RIFF" at its start selects the WAV
// player. ready then pulses so the players rewind with the new size.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_tape_sd (
    input  wire        clk,
    input  wire        reset,
    input  wire        image_mounted,
    input  wire [63:0] image_size,

    output reg  [24:0] size,            // 0: no tape
    output reg         is_wav,
    output reg         ready_pulse,     // header known: rewind the players

    input  wire [24:0] rd_addr,
    input  wire        rd_req,
    output reg         rd_ack,
    output reg  [7:0]  rd_data,

    output reg         sd_read_start,
    output reg  [31:0] sd_sector,
    input  wire        sd_busy,
    input  wire        sd_done,
    input  wire        sd_byte_valid,
    input  wire [8:0]  sd_byte_addr,
    input  wire [7:0]  sd_byte
);

    reg [7:0]  buffer [0:1023];
    reg [7:0]  buffer_q;
    reg        write_slot;

    reg [15:0] tag [0:1];
    reg [1:0]  valid;

    reg        mount_pending;
    reg [63:0] pending_size;
    reg        fetching;
    reg [15:0] fetch_sector;
    reg        header_wait;
    reg [31:0] magic;

    wire [15:0] want = rd_addr[24:9];
    wire        want_slot = rd_addr[9];
    wire        hit = valid[want_slot] && (tag[want_slot] == want);
    wire [15:0] next_sector = want + 16'd1;
    wire        next_slot = next_sector[0];
    wire [15:0] last_sector = size[24:9] - ((size[8:0] == 9'd0) ? 16'd1 : 16'd0);
    wire        need_next = (size != 25'd0) && (next_sector <= last_sector) &&
                            !(valid[next_slot] && (tag[next_slot] == next_sector));

    reg [1:0]  serve;   // 0 idle, 1 reading buffer, 2 wait for rd_req low

    always @(posedge clk) begin
        if (sd_byte_valid && fetching)
            buffer[{write_slot, sd_byte_addr}] <= sd_byte;
        buffer_q <= buffer[{want_slot, rd_addr[8:0]}];
    end

    always @(posedge clk) begin
        if (reset) begin
            size <= 25'd0;
            is_wav <= 1'b0;
            ready_pulse <= 1'b0;
            rd_ack <= 1'b0;
            rd_data <= 8'h00;
            sd_read_start <= 1'b0;
            sd_sector <= 32'd0;
            valid <= 2'b00;
            tag[0] <= 16'd0;
            tag[1] <= 16'd0;
            mount_pending <= 1'b0;
            pending_size <= 64'd0;
            fetching <= 1'b0;
            fetch_sector <= 16'd0;
            write_slot <= 1'b0;
            header_wait <= 1'b0;
            magic <= 32'd0;
            serve <= 2'd0;
        end else begin
            ready_pulse <= 1'b0;
            rd_ack <= 1'b0;

            if (image_mounted) begin
                mount_pending <= 1'b1;
                pending_size <= image_size;
            end

            // byte port
            case (serve)
                2'd0: if (rd_req && hit && !header_wait) serve <= 2'd1;
                2'd1: begin
                    // buffer_q now holds the byte at rd_addr
                    rd_data <= buffer_q;
                    rd_ack <= 1'b1;
                    serve <= 2'd2;
                end
                default: if (!rd_req) serve <= 2'd0;
            endcase

            // sector fetches
            if (fetching) begin
                if (sd_busy)
                    sd_read_start <= 1'b0;
                if (sd_byte_valid && (fetch_sector == 16'd0) &&
                    (sd_byte_addr < 9'd4))
                    magic <= {magic[23:0], sd_byte};
                if (sd_done) begin
                    sd_read_start <= 1'b0;
                    fetching <= 1'b0;
                    valid[write_slot] <= 1'b1;
                    tag[write_slot] <= fetch_sector;
                    if (header_wait) begin
                        header_wait <= 1'b0;
                        ready_pulse <= 1'b1;
                        is_wav <= (magic == "RIFF");
                    end
                end
            end else if (mount_pending) begin
                mount_pending <= 1'b0;
                valid <= 2'b00;
                is_wav <= 1'b0;
                magic <= 32'd0;
                serve <= 2'd0;
                if (pending_size == 64'd0) begin
                    size <= 25'd0;
                    ready_pulse <= 1'b1;
                end else begin
                    size <= (pending_size > 64'h1ffffff) ? 25'h1ffffff :
                                                          pending_size[24:0];
                    header_wait <= 1'b1;
                    fetching <= 1'b1;
                    fetch_sector <= 16'd0;
                    write_slot <= 1'b0;
                    sd_sector <= 32'd0;
                    sd_read_start <= 1'b1;
                end
            end else if (!header_wait && (size != 25'd0)) begin
                if (rd_req && !hit && (want <= last_sector)) begin
                    // miss (start, rewind or a jump): fetch the wanted sector
                    valid[want_slot] <= 1'b0;
                    fetching <= 1'b1;
                    fetch_sector <= want;
                    write_slot <= want_slot;
                    sd_sector <= {16'd0, want};
                    sd_read_start <= 1'b1;
                end else if (hit && need_next) begin
                    // read ahead while the player works on this sector
                    valid[next_slot] <= 1'b0;
                    fetching <= 1'b1;
                    fetch_sector <= next_sector;
                    write_slot <= next_slot;
                    sd_sector <= {16'd0, next_sector};
                    sd_read_start <= 1'b1;
                end
            end
        end
    end

endmodule
