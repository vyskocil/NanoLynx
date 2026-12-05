// NanoLynx SDRAM front end.
//
// The Tang Nano 20K has too little block RAM for the Lynx ROM set and user
// RAM next to the video RAM and the HDMI frame buffer, so both live in the
// on-package SDRAM (Till Harbaum's sdram.v, as used by MiSTeryNano / NanoQL).
//
// Z80 port: byte addresses. A read starts on the clock cpu_rd rises (MREQ and
// RD low on a ROM or RAM read) and the Z80 is held in T2 with WAIT_n until the
// byte is back. The byte is taken the clock sdram.v has it (five clocks after
// the command starts), so WAIT_n is high again seven clocks after MREQ: before
// the Z80 samples it in T2 at 4 MHz (12 clocks) and at the 128K's 6 MHz
// (8 clocks), and the original timing is kept; only a collision with a
// refresh or a write, or the tape turbo, inserts wait states. A write is latched when cpu_wr
// rises and posted; it is served before any later read, so a read never sees
// stale data. The Lynx 128K can write one byte to bank 1 and bank 4 at once:
// cpu_wr then has both lanes set, served one after the other, the second at
// cpu_wr_addr + 64 KiB.
//
// System port: 16-bit words with NanoQL's request / ready handshake, used by
// the ROM loader. ds is the active-low byte enable of sdram.v (ds[1] masks
// bits 15:8). Byte lanes are little endian: an even byte is bits 7:0.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_sdram (
    input  wire        clk,            // 48 MHz
    input  wire        reset,

    input  wire        cpu_rd,
    input  wire [22:0] cpu_rd_addr,
    input  wire [1:0]  cpu_wr,         // lane 0: cpu_wr_addr, lane 1: cpu_wr_addr + 64 KiB
    input  wire [22:0] cpu_wr_addr,
    input  wire [7:0]  cpu_wdata,
    output reg  [7:0]  cpu_q,
    output wire        cpu_wait_n,

    input  wire        sys_req,
    input  wire        sys_we,
    input  wire [21:0] sys_addr,
    input  wire [1:0]  sys_ds,
    input  wire [15:0] sys_wdata,
    output wire        sys_ready,
    output reg         sys_data_valid,
    output reg  [15:0] sys_data,
    output reg         sys_write_done,

    output wire        sdram_clk,
    output wire        sdram_cke,
    output wire        sdram_cs_n,
    output wire        sdram_cas_n,
    output wire        sdram_ras_n,
    output wire        sdram_wen_n,
    inout  wire [31:0] sdram_dq,
    output wire [10:0] sdram_addr,
    output wire [1:0]  sdram_ba,
    output wire [3:0]  sdram_dqm,

    output wire        init_done
);

    // sdram.v returns read data five clocks after the request; the request
    // is dropped after the seventh so the next one starts on a clean edge
    // (same transaction length as NanoQL's ql_sdram_memory).
    localparam [3:0] TRANSACTION_WAIT = 4'd6;

    localparam [1:0] K_READ    = 2'd0;
    localparam [1:0] K_WRITE   = 2'd1;
    localparam [1:0] K_SYSTEM  = 2'd2;
    localparam [1:0] K_REFRESH = 2'd3;

    reg  [21:0] ram_addr;
    reg  [15:0] ram_din;
    wire [15:0] ram_dout;
    reg         ram_cs;
    reg         ram_we;
    reg  [1:0]  ram_ds;
    reg         ram_refresh;
    wire        ram_ready;
    wire [12:0] controller_addr;
    assign sdram_addr = controller_addr[10:0];

    sdram controller (
        .sd_clk(sdram_clk),
        .sd_cke(sdram_cke),
        .sd_data(sdram_dq),
        .sd_addr(controller_addr),
        .sd_dqm(sdram_dqm),
        .sd_ba(sdram_ba),
        .sd_cs(sdram_cs_n),
        .sd_we(sdram_wen_n),
        .sd_ras(sdram_ras_n),
        .sd_cas(sdram_cas_n),
        .clk(clk),
        .reset_n(!reset),
        .ready(ram_ready),
        .refresh(ram_refresh),
        .din(ram_din),
        .dout(ram_dout),
        .addr(ram_addr),
        .ds(ram_ds),
        .cs(ram_cs),
        .we(ram_we)
    );

    assign init_done = ram_ready;

    reg        busy;
    reg [1:0]  kind;
    reg [3:0]  wait_count;
    reg        read_lane;

    reg        cpu_rd_d;
    reg        cpu_wr_d;
    reg        rd_pending;
    reg        rd_valid;
    reg [1:0]  wr_pending;
    wire       wr_any = |wr_pending;
    wire       wr_lane = !wr_pending[0];      // lane 0 first
    reg [22:0] wr_addr;
    reg [7:0]  wr_data;

    // 64 ms / 4096 rows = 15.6 us = 750 clocks. Ask every 256 clocks. The
    // refresh is slotted in within 8 clocks after a Z80 read has been
    // answered: the next memory access of the Z80 is then at least two
    // T-states away, so at 4 MHz the refresh never makes it wait. If no read
    // comes (reset, I/O, HALT) the refresh goes ahead after 256 more clocks.
    reg [7:0]  refresh_counter;
    reg        refresh_pending;
    reg [8:0]  refresh_age;
    reg [3:0]  answer_window;
    wire       refresh_urgent = refresh_pending && refresh_age[8];

    assign cpu_wait_n = !(cpu_rd && !rd_valid);

    wire idle      = ram_ready && !busy;
    wire rd_start  = cpu_rd && !cpu_rd_d;
    wire grant_ref = idle && refresh_pending && !rd_start && (refresh_urgent ||
                     ((answer_window != 4'd0) && !wr_any && !rd_pending));
    wire grant_wr  = idle && !grant_ref && wr_any;
    wire grant_rd  = idle && !grant_ref && !wr_any && (rd_pending || rd_start);
    wire grant_sys = idle && !refresh_pending && !wr_any &&
                     !rd_pending && sys_req;
    assign sys_ready = grant_sys;

    always @(posedge clk) begin
        if (reset) begin
            busy <= 1'b0;
            kind <= K_READ;
            wait_count <= 4'd0;
            read_lane <= 1'b0;
            cpu_rd_d <= 1'b0;
            cpu_wr_d <= 1'b0;
            rd_pending <= 1'b0;
            rd_valid <= 1'b0;
            wr_pending <= 2'b00;
            wr_addr <= 23'd0;
            wr_data <= 8'd0;
            cpu_q <= 8'hff;
            refresh_counter <= 8'd0;
            refresh_pending <= 1'b0;
            refresh_age <= 9'd0;
            answer_window <= 4'd0;
            ram_addr <= 22'd0;
            ram_din <= 16'd0;
            ram_cs <= 1'b0;
            ram_we <= 1'b0;
            ram_ds <= 2'b00;
            ram_refresh <= 1'b0;
            sys_data_valid <= 1'b0;
            sys_data <= 16'd0;
            sys_write_done <= 1'b0;
        end else begin
            sys_data_valid <= 1'b0;
            sys_write_done <= 1'b0;

            cpu_rd_d <= cpu_rd;
            cpu_wr_d <= |cpu_wr;
            if (!cpu_rd)
                rd_valid <= 1'b0;
            if (rd_start)
                rd_pending <= 1'b1;
            if ((|cpu_wr) && !cpu_wr_d) begin
                wr_pending <= cpu_wr;
                wr_addr <= cpu_wr_addr;
                wr_data <= cpu_wdata;
            end

            if (ram_ready) begin
                refresh_counter <= refresh_counter + 8'd1;
                if (refresh_counter == 8'hff)
                    refresh_pending <= 1'b1;
            end
            if (!refresh_pending)
                refresh_age <= 9'd0;
            else if (!refresh_age[8])
                refresh_age <= refresh_age + 9'd1;

            if (rd_start)
                answer_window <= 4'd0;
            else if (answer_window != 4'd0)
                answer_window <= answer_window - 4'd1;

            if (busy) begin
                // sdram.v's dout holds the word from the fifth clock: answer the Z80 then
                if ((kind == K_READ) && (wait_count == TRANSACTION_WAIT - 4'd1)) begin
                    cpu_q <= read_lane ? ram_dout[15:8] : ram_dout[7:0];
                    if (cpu_rd)
                        rd_valid <= 1'b1;
                end
                if (wait_count == TRANSACTION_WAIT) begin
                    ram_cs <= 1'b0;
                    ram_refresh <= 1'b0;
                    busy <= 1'b0;
                    case (kind)
                        K_READ: answer_window <= 4'd8;
                        K_SYSTEM: begin
                            if (ram_we)
                                sys_write_done <= 1'b1;
                            else begin
                                sys_data <= ram_dout;
                                sys_data_valid <= 1'b1;
                            end
                        end
                        K_REFRESH: refresh_pending <= 1'b0;
                        default: ;
                    endcase
                end else begin
                    wait_count <= wait_count + 4'd1;
                end
            end else if (grant_ref) begin
                ram_we <= 1'b0;
                ram_refresh <= 1'b1;
                ram_cs <= 1'b1;
                kind <= K_REFRESH;
                busy <= 1'b1;
                wait_count <= 4'd0;
            end else if (grant_wr) begin
                ram_addr <= {wr_addr[22:17], wr_addr[16] | wr_lane, wr_addr[15:1]};
                ram_din <= {wr_data, wr_data};
                ram_ds <= wr_addr[0] ? 2'b01 : 2'b10;
                ram_we <= 1'b1;
                ram_refresh <= 1'b0;
                ram_cs <= 1'b1;
                wr_pending[wr_lane] <= 1'b0;
                kind <= K_WRITE;
                busy <= 1'b1;
                wait_count <= 4'd0;
            end else if (grant_rd) begin
                ram_addr <= cpu_rd_addr[22:1];
                ram_ds <= 2'b00;
                ram_we <= 1'b0;
                ram_refresh <= 1'b0;
                ram_cs <= 1'b1;
                read_lane <= cpu_rd_addr[0];
                rd_pending <= 1'b0;
                kind <= K_READ;
                busy <= 1'b1;
                wait_count <= 4'd0;
            end else if (grant_sys) begin
                ram_addr <= sys_addr;
                ram_din <= sys_wdata;
                ram_ds <= sys_we ? sys_ds : 2'b00;
                ram_we <= sys_we;
                ram_refresh <= 1'b0;
                ram_cs <= 1'b1;
                kind <= K_SYSTEM;
                busy <= 1'b1;
                wait_count <= 4'd0;
            end
        end
    end

endmodule
