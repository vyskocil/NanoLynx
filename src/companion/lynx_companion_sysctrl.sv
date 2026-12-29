// FPGA Companion system control target for NanoLynx.
//
// Adapted from NanoQL's ql_companion_sysctrl (itself following MiSTeryNano's
// sysctrl.v): command 0 identifies a generic core, 3 reads the buttons, 4 sets
// a menu value, 5/6 handle interrupts and cold boot, 8 streams the gzipped
// menu XML (nanolynx_xml.hex). The menu ids are listed in nanolynx.xml.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_companion_sysctrl (
    input  wire       clk,
    input  wire       reset,
    input  wire       data_strobe,
    input  wire       data_start,
    input  wire [7:0] data_in,
    output reg  [7:0] data_out,
    input  wire       sd_irq,
    output reg        sd_iack,
    output wire       int_out_n,
    input  wire [1:0] buttons,

    output reg  [1:0] system_reset,   // R
    output reg        paused,         // P  Execution: Running / Paused
    output reg  [1:0] model,          // M  48K / 96K / 96K Scorpion / 128K
    output reg        cas_off,        // B  CAS blanking On / Off (default Off)
    output reg        int_stock,      // N  Interrupts SPlynx fix / Original (48K, 96K)
    output reg        tape_normal,    // T  Tape speed 4x / Normal
    output reg        tape_audio,     // A  Tape audio Off / On
    output reg        tape_rewind,    // W  Rewind tape (button)
    output reg  [1:0] video_mode,     // V  HDMI 50 Hz / 60 Hz / 50 Hz standard / 50 Hz locked
    output reg        video_wide,     // G  Aspect Original / Wide
    output reg        video_smooth,   // S  Smoothing Off / On
    output reg  [1:0] video_scan,     // L  Scanlines Off / Light / Medium / Strong
    output reg        video_scan3,    // H  Scanline size All lines / x3 cropped
    output reg        azerty,         // K  USB keyboard QWERTY / AZERTY
    output reg        swap_joy,       // J  Swap joysticks
    output reg        tape_info,      // I  Tape info line Off / On (default On)
    output reg        status_seen,
    output reg        config_seen
);

    reg [7:0] command;
    reg [7:0] config_id;
    reg [3:0] state;
    reg coldboot;
    reg [10:0] config_addr;
    reg [7:0] config_data;
    reg [7:0] config_rom [0:2047];

    initial $readmemh("src/companion/nanolynx_xml.hex", config_rom);

    assign int_out_n = (coldboot || sd_irq) ? 1'b0 : 1'b1;

    always @(posedge clk) begin
        config_data <= config_rom[config_addr];

        if (reset) begin
            command <= 8'hff;
            config_id <= 8'd0;
            state <= 4'd0;
            coldboot <= 1'b1;
            config_addr <= 11'd0;
            data_out <= 8'd0;
            sd_iack <= 1'b0;
            system_reset <= 2'd1;
            paused <= 1'b0;
            model <= 2'd0;
            cas_off <= 1'b1;      // Off: On shows colour fringes on white text while the ROM writes
            int_stock <= 1'b0;
            tape_normal <= 1'b0;
            tape_audio <= 1'b0;
            tape_rewind <= 1'b0;
            video_mode <= 2'd0;
            video_wide <= 1'b0;
            video_smooth <= 1'b0;
            video_scan <= 2'd0;
            video_scan3 <= 1'b0;
            azerty <= 1'b0;
            swap_joy <= 1'b0;
            tape_info <= 1'b1;
            status_seen <= 1'b0;
            config_seen <= 1'b0;
        end else begin
            sd_iack <= 1'b0;

            if (data_strobe) begin
                if (data_start) begin
                    command <= data_in;
                    state <= 4'd0;
                    config_addr <= 11'd0;
                    data_out <= 8'd0;
                    if (data_in == 8'd0)
                        status_seen <= 1'b1;
                    if (data_in == 8'd8)
                        config_seen <= 1'b1;
                end else begin
                    if (state != 4'd15)
                        state <= state + 4'd1;

                    case (command)
                        8'd0: begin
                            if (state == 4'd0) data_out <= 8'h5c;
                            if (state == 4'd1) data_out <= 8'h42;
                            // core id 0: generic core
                            if (state == 4'd2) data_out <= 8'h00;
                        end

                        8'd3: data_out <= {6'b000000, buttons};

                        8'd4: begin
                            if (state == 4'd0)
                                config_id <= data_in;
                            else if (state == 4'd1) begin
                                case (config_id)
                                    "R": system_reset <= data_in[1:0];
                                    "P": paused <= data_in[0];
                                    "M": model <= data_in[1:0];
                                    "B": cas_off <= data_in[0];
                                    "N": int_stock <= data_in[0];
                                    "T": tape_normal <= data_in[0];
                                    "A": tape_audio <= data_in[0];
                                    "W": tape_rewind <= data_in[0];
                                    "V": video_mode <= data_in[1:0];
                                    "G": video_wide <= data_in[0];
                                    "S": video_smooth <= data_in[0];
                                    "L": video_scan <= data_in[1:0];
                                    "H": video_scan3 <= data_in[0];
                                    "K": azerty <= data_in[0];
                                    "J": swap_joy <= data_in[0];
                                    "I": tape_info <= data_in[0];
                                    default: ;
                                endcase
                            end
                        end

                        8'd5: begin
                            if (state == 4'd0) begin
                                if (data_in[3])
                                    sd_iack <= 1'b1;
                                if (data_in[0])
                                    coldboot <= 1'b0;
                            end
                            data_out <= {4'b0000, sd_irq, 2'b00, coldboot};
                        end

                        8'd6: begin
                            data_out <= {4'b0000, sd_irq, 2'b00, coldboot};
                            if (state == 4'd0)
                                coldboot <= 1'b0;
                        end

                        8'd8: begin
                            data_out <= config_data;
                            config_addr <= config_addr + 11'd1;
                        end

                        default: data_out <= 8'd0;
                    endcase
                end
            end
        end
    end

endmodule
