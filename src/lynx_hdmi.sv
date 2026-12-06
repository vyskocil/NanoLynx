// HDMI 720p50 / 720p60 output with 48 kHz audio for NanoLynx.
// Adapted from NanoQL's nanoql_hdmi / ql_hdmi_audio; video and audio go
// through Sameer Puri's hdmi core (src/hdmi) and Gowin ELVDS_OBUF.
//
// Audio: the Lynx's 6-bit DAC (port 84h) is unipolar; it is centred on zero
// and scaled to +-16384. The tape signal can be added at a lower level
// (Tape audio in the menu), as in Lynx48_MiSTer.
//
// SPDX-License-Identifier: GPL-3.0-or-later
module lynx_hdmi #(
    parameter integer PIXEL_CLOCK = 74_250_000
) (
    input  wire        clk_pixel_x5,
    input  wire        clk_pixel,
    input  wire        reset,
    input  wire        video_60hz,
    input  wire        video_lynx,     // 50 Hz at the Lynx's rate (line_width from lynx_video_hdmi)
    input  wire        video_lynx128,  // ... to the Lynx 128K (shorter lines)
    input  wire [10:0] line_width,
    input  wire [23:0] rgb,
    input  wire [5:0]  sound,          // clk_sys domain
    input  wire        tape_sound,     // clk_sys domain

    output wire        tmds_clk_n,
    output wire        tmds_clk_p,
    output wire [2:0]  tmds_d_n,
    output wire [2:0]  tmds_d_p
);

    localparam integer AUDIO_RATE = 48_000;
    localparam integer AUDIO_TOGGLE_RATE = AUDIO_RATE * 2;
    localparam integer PHASE_LIMIT = PIXEL_CLOCK - AUDIO_TOGGLE_RATE;

    reg [31:0] audio_phase = 32'd0;
    reg        clk_audio = 1'b0;

    // The DAC changes far more slowly than this clock: take a value once it
    // has been the same on two consecutive samples of the synchronizer.
    reg [6:0] sync_1 = 7'd0, sync_2 = 7'd0, sync_3 = 7'd0, stable = 7'd0;

    always @(posedge clk_pixel) begin
        sync_1 <= {tape_sound, sound};
        sync_2 <= sync_1;
        sync_3 <= sync_2;
        if (sync_2 == sync_3)
            stable <= sync_3;

        if (reset) begin
            audio_phase <= 32'd0;
            clk_audio <= 1'b0;
        end else if (audio_phase >= PHASE_LIMIT) begin
            audio_phase <= audio_phase - PHASE_LIMIT;
            clk_audio <= ~clk_audio;
        end else
            audio_phase <= audio_phase + AUDIO_TOGGLE_RATE;
    end

    wire signed [15:0] dac_sample  = $signed({1'b0, stable[5:0], 9'd0}) - 16'sd16384;
    wire signed [15:0] tape_sample = stable[6] ? 16'sd3072 : -16'sd3072;
    wire signed [15:0] mono = reset ? 16'sd0 : dac_sample + tape_sample;

    wire [15:0] audio_sample_word [1:0];
    assign audio_sample_word[0] = mono;
    assign audio_sample_word[1] = mono;

    wire [2:0] tmds;
    wire tmds_clock;

    hdmi #(
        .PICTURE_ASPECT_RATIO(2'b10),
        .VIDEO_RATE(PIXEL_CLOCK),
        .AUDIO_RATE(AUDIO_RATE),
        .AUDIO_BIT_WIDTH(16),
        .VENDOR_NAME({"NanoLynx"}),
        .PRODUCT_DESCRIPTION({"Camputers Lynx", 16'd0})
    ) hdmi_core (
        .clk_pixel_x5(clk_pixel_x5),
        .clk_pixel(clk_pixel),
        .clk_audio(clk_audio),
        .reset(reset),
        .stmode(2'd3),
        .rate_60(video_60hz),
        .rate_lynx(video_lynx),
        .rate_lynx128(video_lynx128),
        .frame_width_override(line_width),
        .screen(2'd0),
        .screen_width_override(11'd1280),
        .rgb(rgb),
        .audio_sample_word(audio_sample_word),
        .tmds(tmds),
        .tmds_clock(tmds_clock)
    );

    ELVDS_OBUF tmds_bufds [3:0] (
        .I({tmds_clock, tmds}),
        .O({tmds_clk_p, tmds_d_p}),
        .OB({tmds_clk_n, tmds_d_n})
    );

endmodule
