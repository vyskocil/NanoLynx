// WD1793 (MiSTer sd_* interface) <-> FPGA Companion sd_card (slot 2).
//
// The WD1793 raises sd_rd / sd_wr with an LBA and expects MiSTer's sd_ack:
// high while the sector moves, then low; it samples the acknowledge on its
// own clock enable and drops its request once it has seen it. Companion's
// sd_card takes an edge-triggered request through lynx_sd_arbiter, reports
// busy while the sector moves (bytes to the WD1793 buffer with sd_buff_wr for
// a read, bytes taken from sd_buff_din at sd_buff_addr for a write) and
// pulses done. The acknowledge is raised as soon as the transfer starts and
// held until it is over and the WD1793 has withdrawn its request.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_disk_bridge (
    input  wire        clk,
    input  wire        reset,

    // WD1793 side
    input  wire [31:0] wd_lba,
    input  wire        wd_rd,
    input  wire        wd_wr,
    output wire        wd_ack,

    // arbiter / sd_card side (busy and done already qualified for this slot)
    output reg         read_pending,
    output reg         write_pending,
    output reg  [31:0] sector,
    input  wire        xfer_busy,
    input  wire        xfer_done
);

    reg wd_rd_d = 1'b0, wd_wr_d = 1'b0;
    reg ack = 1'b0, done = 1'b0;

    assign wd_ack = ack || xfer_busy;

    always @(posedge clk) begin
        wd_rd_d <= wd_rd;
        wd_wr_d <= wd_wr;
        if (reset) begin
            read_pending <= 1'b0;
            write_pending <= 1'b0;
            sector <= 32'd0;
            ack <= 1'b0;
            done <= 1'b0;
        end else begin
            if (wd_rd && !wd_rd_d) begin
                read_pending <= 1'b1;
                sector <= wd_lba;
            end
            if (wd_wr && !wd_wr_d) begin
                write_pending <= 1'b1;
                sector <= wd_lba;
            end
            if (xfer_busy) begin
                read_pending <= 1'b0;
                write_pending <= 1'b0;
                ack <= 1'b1;
            end
            if (xfer_done)
                done <= 1'b1;
            if (ack && done && !wd_rd && !wd_wr) begin
                ack <= 1'b0;
                done <= 1'b0;
            end
        end
    end

endmodule
