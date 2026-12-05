// NanoLynx timing constraints (Gowin EDA)
// Board clock and the SDRAM clock output
create_clock -name clk_27m -period 37.037 [get_ports {clk_27m}]
create_clock -name clk_sdram -period 20.833 -waveform {0 10.417} [get_ports {O_sdram_clk}] -add

// Lynx, SDRAM and Companion logic: 168 MHz / 3.5 = 48 MHz
create_clock -name clk_sys -period 20.833 -waveform {0 10.417} [get_nets {clk_sys}]
// HDMI pixel clock: 371.25 MHz / 5 = 74.25 MHz
create_clock -name clk_hdmi -period 13.468 -waveform {0 6.734} [get_nets {clk_hdmi}]
// BL616 SPI clock (FPGA Companion link), well under 50 MHz
create_clock -name spi_sclk -period 20.000 -waveform {0 10.000} [get_ports {spi_sclk}]
// 48 kHz HDMI audio clock, a flip-flop toggled in the HDMI domain (lynx_hdmi clk_audio)
create_clock -name clk_audio -period 10416.667 -waveform {0 5208.333} [get_nets {hdmi_out/audio_phase[4]}]

// Every crossing between these domains goes through synchronizers, toggles or values held
// for many clocks (lynx_video_hdmi, mcu_spi, lynx_hdmi audio): no timing relation to check.
set_clock_groups -asynchronous -group [get_clocks {clk_sys clk_sdram}] -group [get_clocks {clk_hdmi}] -group [get_clocks {spi_sclk}] -group [get_clocks {clk_audio}] -group [get_clocks {clk_27m}]

// Z80 core: its registers only move on the CPU clock enable, at most one clock in three
// (16 MHz turbo; one in twelve at 4 MHz), so paths between them have three clocks.
// Flip-flop pins only (Q to D / CE): get_cells would also take ALU cells, which Gowin refuses.
set_multicycle_path -from [get_pins {lynx/lynx48/cpu/Cpu/u/u0/*/Q}] -to [get_pins {lynx/lynx48/cpu/Cpu/u/u0/*/D}] -setup -end 3
set_multicycle_path -from [get_pins {lynx/lynx48/cpu/Cpu/u/u0/*/Q}] -to [get_pins {lynx/lynx48/cpu/Cpu/u/u0/*/D}] -hold -end 2
set_multicycle_path -from [get_pins {lynx/lynx48/cpu/Cpu/u/u0/*/Q}] -to [get_pins {lynx/lynx48/cpu/Cpu/u/u0/*/CE}] -setup -end 3
set_multicycle_path -from [get_pins {lynx/lynx48/cpu/Cpu/u/u0/*/Q}] -to [get_pins {lynx/lynx48/cpu/Cpu/u/u0/*/CE}] -hold -end 2
