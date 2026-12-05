// Behavioural stand-ins for the Gowin primitives, for Verilator lint and
// simulation only (never added to the Gowin project).
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off UNUSEDPARAM */
module rPLL #(
    parameter FCLKIN = "27", parameter DYN_IDIV_SEL = "false", parameter IDIV_SEL = 0,
    parameter DYN_FBDIV_SEL = "false", parameter FBDIV_SEL = 0, parameter DYN_ODIV_SEL = "false",
    parameter ODIV_SEL = 8, parameter PSDA_SEL = "0000", parameter DYN_DA_EN = "false",
    parameter DUTYDA_SEL = "1000", parameter CLKOUT_FT_DIR = 1'b1, parameter CLKOUTP_FT_DIR = 1'b1,
    parameter CLKOUT_DLY_STEP = 0, parameter CLKOUTP_DLY_STEP = 0, parameter CLKFB_SEL = "internal",
    parameter CLKOUT_BYPASS = "false", parameter CLKOUTP_BYPASS = "false",
    parameter CLKOUTD_BYPASS = "false", parameter DYN_SDIV_SEL = 2, parameter CLKOUTD_SRC = "CLKOUT",
    parameter CLKOUTD3_SRC = "CLKOUT", parameter DEVICE = "GW2AR-18C"
) (
    output CLKOUT, output LOCK, output CLKOUTP, output CLKOUTD, output CLKOUTD3,
    input RESET, input RESET_P, input CLKIN, input CLKFB,
    input [5:0] FBDSEL, input [5:0] IDSEL, input [5:0] ODSEL,
    input [3:0] PSDA, input [3:0] DUTYDA, input [3:0] FDLY
);
    assign CLKOUT = CLKIN; assign CLKOUTP = CLKIN; assign CLKOUTD = CLKIN; assign CLKOUTD3 = CLKIN;
    assign LOCK = 1'b1;
endmodule

module CLKDIV #(parameter DIV_MODE = "2", parameter GSREN = "false") (
    output CLKOUT, input HCLKIN, input RESETN, input CALIB
);
    assign CLKOUT = HCLKIN;
endmodule

module ELVDS_OBUF (output O, output OB, input I);
    assign O = I; assign OB = ~I;
endmodule

module OSER10 #(parameter GSREN = "false", parameter LSREN = "true") (
    output Q, input D0, input D1, input D2, input D3, input D4, input D5, input D6,
    input D7, input D8, input D9, input PCLK, input FCLK, input RESET
);
    assign Q = D0;
endmodule

module DPB #(
    parameter READ_MODE0 = 1'b0, parameter READ_MODE1 = 1'b0, parameter WRITE_MODE0 = 2'b00,
    parameter WRITE_MODE1 = 2'b00, parameter BIT_WIDTH_0 = 8, parameter BIT_WIDTH_1 = 8,
    parameter BLK_SEL_0 = 3'b000, parameter BLK_SEL_1 = 3'b000, parameter RESET_MODE = "SYNC"
) (
    output reg [15:0] DOA, output reg [15:0] DOB,
    input CLKA, input OCEA, input CEA, input RESETA, input WREA,
    input CLKB, input OCEB, input CEB, input RESETB, input WREB,
    input [2:0] BLKSELA, input [2:0] BLKSELB,
    input [13:0] ADA, input [15:0] DIA, input [13:0] ADB, input [15:0] DIB
);
    reg [7:0] mem [0:511];
    always @(posedge CLKA) begin
        if (WREA) mem[ADA[11:3]] <= DIA[7:0];
        DOA <= {8'd0, mem[ADA[11:3]]};
    end
    always @(posedge CLKB) begin
        if (WREB) mem[ADB[11:3]] <= DIB[7:0];
        DOB <= {8'd0, mem[ADB[11:3]]};
    end
endmodule
