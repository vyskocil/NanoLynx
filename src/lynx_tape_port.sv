// Tape image byte port shared by the players (lynx_tap / lynx_wav) and
// lynx_tape_info. The players keep priority; a read for the tape information
// line is granted only while they are not asking and the motor is off, and
// is followed by one idle cycle so lynx_tape_sd sees each request start.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_tape_port (
    input  wire        clk,
    input  wire        reset,
    input  wire        motor,

    input  wire        player_req,
    input  wire [24:0] player_addr,
    output wire        player_ack,

    input  wire        info_req,
    input  wire [24:0] info_addr,
    output wire        info_ack,

    output wire        rd_req,
    output wire [24:0] rd_addr,
    input  wire        rd_ack
);

    reg info_owns = 1'b0, gap = 1'b0;

    always @(posedge clk) begin
        gap <= 1'b0;
        if (reset)
            info_owns <= 1'b0;
        else if (info_owns) begin
            if (rd_ack) begin
                info_owns <= 1'b0;
                gap <= 1'b1;
            end
        end else if (!gap && info_req && !player_req && !motor)
            info_owns <= 1'b1;
    end

    assign rd_addr    = info_owns ? info_addr : player_addr;
    assign rd_req     = gap ? 1'b0 : info_owns ? info_req : player_req;
    assign player_ack = rd_ack && !info_owns;
    assign info_ack   = rd_ack && info_owns;

endmodule
