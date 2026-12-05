// Serialize the ROM loader (slot 0), the tape (slot 1) and the floppy
// (slot 2) on FPGA Companion's edge-triggered SD image interface.
// Same scheme as NanoQL's ql_sd_request_arbiter.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_sd_arbiter (
    input  wire        clk,
    input  wire        reset,

    input  wire        rom_read_start,
    input  wire [31:0] rom_sector,
    input  wire        tape_read_start,
    input  wire [31:0] tape_sector,
    input  wire        disk_read_start,
    input  wire        disk_write_start,
    input  wire [31:0] disk_sector,

    input  wire        sd_busy,
    input  wire        sd_done,
    output reg  [7:0]  sd_read_start,
    output reg  [7:0]  sd_write_start,
    output reg  [31:0] sd_sector
);

    localparam [1:0] ST_IDLE   = 2'd0;
    localparam [1:0] ST_ASSERT = 2'd1;
    localparam [1:0] ST_WAIT   = 2'd2;
    localparam [1:0] ST_GUARD  = 2'd3;

    reg [1:0] state;
    reg [2:0] owner;
    reg       owner_write;

    always @(posedge clk) begin
        if (reset) begin
            state <= ST_IDLE;
            owner <= 3'd0;
            owner_write <= 1'b0;
            sd_read_start <= 8'd0;
            sd_write_start <= 8'd0;
            sd_sector <= 32'd0;
        end else begin
            sd_read_start <= 8'd0;
            sd_write_start <= 8'd0;

            case (state)
                ST_IDLE: begin
                    if (rom_read_start) begin
                        owner <= 3'd0;
                        owner_write <= 1'b0;
                        sd_sector <= rom_sector;
                        state <= ST_ASSERT;
                    end else if (tape_read_start) begin
                        owner <= 3'd1;
                        owner_write <= 1'b0;
                        sd_sector <= tape_sector;
                        state <= ST_ASSERT;
                    end else if (disk_read_start || disk_write_start) begin
                        owner <= 3'd2;
                        owner_write <= disk_write_start;
                        sd_sector <= disk_sector;
                        state <= ST_ASSERT;
                    end
                end

                ST_ASSERT: begin
                    if (owner_write)
                        sd_write_start[owner] <= 1'b1;
                    else
                        sd_read_start[owner] <= 1'b1;
                    if (sd_busy) begin
                        sd_read_start <= 8'd0;
                        sd_write_start <= 8'd0;
                        state <= ST_WAIT;
                    end
                end

                ST_WAIT:
                    if (sd_done)
                        state <= ST_GUARD;

                // a full cycle with every start low, so sd_card.v sees a new
                // edge for a client that waited through this transfer
                ST_GUARD: state <= ST_IDLE;

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
