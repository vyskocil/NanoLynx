// Lynx ROM image loader: microSD (FPGA Companion slot 0) -> SDRAM.
//
// Adapted from NanoQL's ql_sd_rom_loader. The image (lynx_boot.rom) is
// Lynx48_MiSTer's boot.rom, eight 8 KiB pages (64 KiB), then its boot1.rom,
// four more (32 KiB):
//   0 48K-1   1 48K-2   2 96K-1   3 96K-2   4 96K-3   5 96K-3 Scorpion
//   6 LynxDOS 7 empty (FF)  8 128K-1  9 128K-2  10 128K-3  11 128K XDOS
// Any image from 1 byte to 96 KiB is accepted; what the file does not cover
// reads FF (a 64 KiB boot.rom alone runs every model but the 128K, which
// has_128k then reports). Every word is
// read back and compared after its write, then the whole image is read again
// in a second pass whose checksum must match the one of the writes: a read
// that follows a write could see the value still floating on the data bus,
// the second pass reads after reads only. The Z80 is released after both. The 128 KiB of user RAM
// (bank 1, then the 128K's bank 4) at RAM_WORD_BASE is then cleared, as the block RAM of the
// MiSTer core starts cleared.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_rom_loader #(
    parameter [21:0] ROM_WORD_BASE = 22'h000000,
    parameter [21:0] RAM_WORD_BASE = 22'h010000
) (
    input  wire        clk,
    input  wire        reset,
    input  wire        enable,
    input  wire        image_mounted,
    input  wire [63:0] image_size,

    output reg         sd_read_start,
    output reg  [31:0] sd_sector,
    input  wire        sd_busy,
    input  wire        sd_done,
    input  wire        sd_byte_valid,
    input  wire [8:0]  sd_byte_addr,
    input  wire [7:0]  sd_byte,

    output reg         mem_req,
    output reg         mem_we,
    output reg  [21:0] mem_addr,
    output reg  [1:0]  mem_ds,
    output reg  [15:0] mem_wdata,
    input  wire        mem_ready,
    input  wire        mem_data_valid,
    input  wire [15:0] mem_data,
    input  wire        mem_write_done,

    output reg         loading,
    output reg         loaded,
    output reg         failed,
    output reg         missing,
    output reg  [7:0]  sector_progress,   // 0 .. 128
    output reg         has_128k           // the image goes past 64 KiB
);

    localparam [3:0] ST_IDLE       = 4'd0;
    localparam [3:0] ST_VALIDATE   = 4'd1;
    localparam [3:0] ST_SD_REQUEST = 4'd2;
    localparam [3:0] ST_SD_WAIT    = 4'd3;
    localparam [3:0] ST_PREFETCH   = 4'd4;
    localparam [3:0] ST_WRITE_REQ  = 4'd5;
    localparam [3:0] ST_WRITE_WAIT = 4'd6;
    localparam [3:0] ST_READ_REQ   = 4'd7;
    localparam [3:0] ST_READ_WAIT  = 4'd8;
    localparam [3:0] ST_NEXT_WORD  = 4'd9;
    localparam [3:0] ST_CLEAR_REQ  = 4'd10;
    localparam [3:0] ST_CLEAR_WAIT = 4'd11;
    localparam [3:0] ST_DONE       = 4'd12;
    localparam [3:0] ST_FAILED     = 4'd13;
    localparam [3:0] ST_SUM_REQ    = 4'd14;
    localparam [3:0] ST_SUM_WAIT   = 4'd15;

    reg [3:0]  state;
    localparam [7:0]  LAST_SECTOR = 8'd191;          // 192 sectors of 512 bytes
    localparam [15:0] LAST_WORD   = 16'd49151;       // 96 KiB of ROM
    reg [7:0]  sector_index;
    reg [7:0]  word_index;         // 256 words per sector
    reg [17:0] file_size;          // 1 .. 98304
    reg [15:0] clear_index;
    reg [31:0] write_sum;
    reg [31:0] read_sum;
    reg [7:0]  even_byte;
    reg        mount_pending;
    reg        buffer_we;
    reg [7:0]  buffer_waddr;
    reg [15:0] buffer_wdata;
    wire [15:0] buffer_rdata;

    reg [15:0] word_memory [0:255];
    reg [15:0] word_q;
    always @(posedge clk) begin
        if (buffer_we)
            word_memory[buffer_waddr] <= buffer_wdata;
        word_q <= word_memory[word_index];
    end
    assign buffer_rdata = word_q;

    // byte address of the low byte of the current word
    wire [17:0] byte_addr = {1'b0, sector_index, word_index, 1'b0};
    wire        low_in_file  = byte_addr < file_size;
    wire        high_in_file = (byte_addr + 18'd1) < file_size;
    wire [15:0] progress_mul = {8'd0, sector_index + 8'd1} * 16'd171;   // x 2/3: 192 sectors -> 128
    wire [15:0] padded_word = {high_in_file ? buffer_rdata[15:8] : 8'hff,
                               low_in_file  ? buffer_rdata[7:0]  : 8'hff};

    always @(posedge clk) begin
        if (reset) begin
            state <= ST_IDLE;
            sector_index <= 8'd0;
            word_index <= 8'd0;
            file_size <= 18'd0;
            clear_index <= 16'd0;
            write_sum <= 32'd0;
            read_sum <= 32'd0;
            even_byte <= 8'd0;
            mount_pending <= 1'b0;
            buffer_we <= 1'b0;
            buffer_waddr <= 8'd0;
            buffer_wdata <= 16'd0;
            sd_read_start <= 1'b0;
            sd_sector <= 32'd0;
            mem_req <= 1'b0;
            mem_we <= 1'b0;
            mem_addr <= ROM_WORD_BASE;
            mem_ds <= 2'b00;
            mem_wdata <= 16'hffff;
            loading <= 1'b0;
            loaded <= 1'b0;
            failed <= 1'b0;
            missing <= 1'b1;
            sector_progress <= 8'd0;
            has_128k <= 1'b0;
        end else begin
            buffer_we <= 1'b0;
            // image_mounted is one clock wide and may arrive while the SDRAM
            // is still starting; keep it until the loader can act on it.
            if (image_mounted)
                mount_pending <= 1'b1;

            if (sd_byte_valid) begin
                if (!sd_byte_addr[0]) begin
                    even_byte <= sd_byte;
                end else begin
                    buffer_we <= 1'b1;
                    buffer_waddr <= sd_byte_addr[8:1];
                    buffer_wdata <= {sd_byte, even_byte};
                end
            end

            if (!enable) begin
                state <= ST_IDLE;
                mem_req <= 1'b0;
                sd_read_start <= 1'b0;
                loading <= 1'b0;
            end else begin
                case (state)
                    ST_IDLE: begin
                        mem_req <= 1'b0;
                        sd_read_start <= 1'b0;
                        if (mount_pending) begin
                            mount_pending <= 1'b0;
                            loaded <= 1'b0;
                            failed <= 1'b0;
                            // sd_card completes image_size on the edge that
                            // raises image_mounted: check it a cycle later.
                            state <= ST_VALIDATE;
                        end
                    end

                    ST_VALIDATE: begin
                        if (image_size == 64'd0) begin
                            missing <= 1'b1;
                            state <= ST_IDLE;
                        end else if (image_size > 64'd98304) begin
                            missing <= 1'b0;
                            failed <= 1'b1;
                            state <= ST_FAILED;
                        end else begin
                            missing <= 1'b0;
                            loading <= 1'b1;
                            file_size <= image_size[17:0];
                            has_128k <= image_size > 64'd65536;
                            sector_index <= 8'd0;
                            word_index <= 8'd0;
                            sector_progress <= 8'd0;
                            sd_sector <= 32'd0;
                            write_sum <= 32'd0;
                            read_sum <= 32'd0;
                            state <= ST_SD_REQUEST;
                        end
                    end

                    ST_SD_REQUEST: begin
                        sd_read_start <= 1'b1;
                        state <= ST_SD_WAIT;
                    end

                    ST_SD_WAIT: begin
                        // Hold the request while the Companion translates
                        // the file sector; drop it once the transfer runs.
                        if (sd_busy)
                            sd_read_start <= 1'b0;
                        if (sd_done) begin
                            sd_read_start <= 1'b0;
                            word_index <= 8'd0;
                            state <= ST_PREFETCH;
                        end
                    end

                    ST_PREFETCH: state <= ST_WRITE_REQ;

                    ST_WRITE_REQ: begin
                        mem_req <= 1'b1;
                        mem_we <= 1'b1;
                        mem_addr <= ROM_WORD_BASE +
                                    {6'd0, sector_index, word_index};
                        mem_ds <= 2'b00;
                        mem_wdata <= padded_word;
                        if (mem_req && mem_ready) begin
                            mem_req <= 1'b0;
                            state <= ST_WRITE_WAIT;
                        end
                    end

                    ST_WRITE_WAIT:
                        if (mem_write_done)
                            state <= ST_READ_REQ;

                    ST_READ_REQ: begin
                        mem_req <= 1'b1;
                        mem_we <= 1'b0;
                        if (mem_req && mem_ready) begin
                            mem_req <= 1'b0;
                            state <= ST_READ_WAIT;
                        end
                    end

                    ST_READ_WAIT:
                        if (mem_data_valid) begin
                            if (mem_data != mem_wdata) begin
                                failed <= 1'b1;
                                loading <= 1'b0;
                                state <= ST_FAILED;
                            end else begin
                                write_sum <= write_sum + {16'd0, mem_wdata};
                                state <= ST_NEXT_WORD;
                            end
                        end

                    ST_NEXT_WORD: begin
                        if (word_index != 8'hff) begin
                            word_index <= word_index + 8'd1;
                            state <= ST_PREFETCH;
                        end else if (sector_index == LAST_SECTOR) begin
                            clear_index <= 16'd0;
                            state <= ST_SUM_REQ;
                        end else begin
                            sector_index <= sector_index + 8'd1;
                            sector_progress <= progress_mul[15:8];
                            word_index <= 8'd0;
                            sd_sector <= sd_sector + 32'd1;
                            // past the end of the file: pad without reading
                            if ({1'b0, sector_index + 8'd1, 9'd0} < file_size)
                                state <= ST_SD_REQUEST;
                            else
                                state <= ST_PREFETCH;
                        end
                    end

                    // second pass: the 49152 ROM words read back to back
                    ST_SUM_REQ: begin
                        mem_req <= 1'b1;
                        mem_we <= 1'b0;
                        mem_addr <= ROM_WORD_BASE + {6'd0, clear_index};
                        if (mem_req && mem_ready) begin
                            mem_req <= 1'b0;
                            state <= ST_SUM_WAIT;
                        end
                    end

                    ST_SUM_WAIT:
                        if (mem_data_valid) begin
                            read_sum <= read_sum + {16'd0, mem_data};
                            if (clear_index == LAST_WORD) begin
                                clear_index <= 16'd0;
                                state <= ST_CLEAR_REQ;
                            end else begin
                                clear_index <= clear_index + 16'd1;
                                state <= ST_SUM_REQ;
                            end
                        end

                    ST_CLEAR_REQ:
                        if (read_sum != write_sum) begin
                            failed <= 1'b1;
                            loading <= 1'b0;
                            mem_req <= 1'b0;
                            state <= ST_FAILED;
                        end else begin
                            mem_req <= 1'b1;
                            mem_we <= 1'b1;
                            mem_addr <= RAM_WORD_BASE + {6'd0, clear_index};
                            mem_ds <= 2'b00;
                            mem_wdata <= 16'h0000;
                            if (mem_req && mem_ready) begin
                                mem_req <= 1'b0;
                                state <= ST_CLEAR_WAIT;
                            end
                        end

                    ST_CLEAR_WAIT:
                        if (mem_write_done) begin
                            if (&clear_index)
                                state <= ST_DONE;
                            else begin
                                clear_index <= clear_index + 16'd1;
                                state <= ST_CLEAR_REQ;
                            end
                        end

                    ST_DONE: begin
                        loading <= 1'b0;
                        loaded <= 1'b1;
                        sector_progress <= 8'd128;
                        // a new mount (another ROM chosen in the menu) reloads
                        if (mount_pending)
                            state <= ST_IDLE;
                    end

                    ST_FAILED: begin
                        mem_req <= 1'b0;
                        sd_read_start <= 1'b0;
                        loading <= 1'b0;
                        loaded <= 1'b0;
                        if (mount_pending)
                            state <= ST_IDLE;
                    end

                    default: state <= ST_IDLE;
                endcase
            end
        end
    end

endmodule
