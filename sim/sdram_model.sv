// Behavioural model of the GW2AR-18's on-package 64 Mbit SDRAM (2M x 32,
// 4 banks, 2048 rows, 256 columns), CAS latency 2, burst length 1, as
// programmed by src/sdram/sdram.v. Simulation only.
//
// Commands are sampled on the rising edge of sd_clk (the controller's
// inverted clock). Read data is driven from one clock after the READ until
// three clocks after it, which covers the controller's capture point.
module sdram_model (
    input  wire        sd_clk,
    input  wire        sd_cke,
    input  wire        sd_cs_n,
    input  wire        sd_ras_n,
    input  wire        sd_cas_n,
    input  wire        sd_we_n,
    input  wire [10:0] sd_addr,
    input  wire [1:0]  sd_ba,
    input  wire [3:0]  sd_dqm,
    inout  wire [31:0] sd_dq
);

    reg [31:0] mem [0:2097151];
    reg [10:0] open_row [0:3];

    reg [31:0] read_data;
    reg [2:0]  read_pipe = 3'b000;      // [0] one edge after READ ...
    reg [31:0] read_word [0:2];

    assign sd_dq = (read_pipe[1] || read_pipe[2]) ? read_data : 32'bz;

    wire [3:0] cmd = {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n};
    wire [20:0] index = {sd_ba, open_row[sd_ba], sd_addr[7:0]};

    integer i;
    initial for (i = 0; i < 4; i = i + 1) open_row[i] = 11'd0;

    always @(posedge sd_clk) begin
        read_pipe <= {read_pipe[1:0], 1'b0};
        if (read_pipe[0])
            read_data <= read_word[0];

        case (cmd)
            4'b0011: open_row[sd_ba] <= sd_addr;                  // ACTIVE
            4'b0101: begin                                         // READ
                read_word[0] <= mem[index];
                read_pipe[0] <= 1'b1;
            end
            4'b0100: begin                                         // WRITE
                if (!sd_dqm[3]) mem[index][31:24] <= sd_dq[31:24];
                if (!sd_dqm[2]) mem[index][23:16] <= sd_dq[23:16];
                if (!sd_dqm[1]) mem[index][15:8]  <= sd_dq[15:8];
                if (!sd_dqm[0]) mem[index][7:0]   <= sd_dq[7:0];
            end
            default: ;
        endcase
    end

endmodule
