// Lint-only stand-in for src/hdmi/hdmi.sv (Verilator cannot elaborate its
// real-valued audio clock regeneration parameters; Gowin can).
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off UNUSEDPARAM */
module hdmi #(
    parameter bit IT_CONTENT = 1'b1,
    parameter bit [1:0] PICTURE_ASPECT_RATIO = 2'b00,
    parameter real VIDEO_RATE = 32E6,
    parameter int AUDIO_RATE = 44100,
    parameter int AUDIO_BIT_WIDTH = 16,
    parameter bit [8*8-1:0] VENDOR_NAME = 0,
    parameter bit [8*16-1:0] PRODUCT_DESCRIPTION = 0,
    parameter bit [7:0] SOURCE_DEVICE_INFORMATION = 8'h00
) (
    input  logic clk_pixel_x5, input logic clk_pixel, input logic clk_audio, input logic reset,
    input  logic [1:0] stmode, input logic rate_60, input logic rate_lynx, input logic rate_lynx128,
    input  logic [10:0] frame_width_override, input logic [1:0] screen,
    input  logic [10:0] screen_width_override, input logic [23:0] rgb,
    input  logic [AUDIO_BIT_WIDTH-1:0] audio_sample_word [1:0],
    output logic [2:0] tmds, output logic tmds_clock
);
    assign tmds = rgb[2:0] ^ {3{clk_audio}} ^ audio_sample_word[0][2:0];
    assign tmds_clock = clk_pixel;
endmodule
