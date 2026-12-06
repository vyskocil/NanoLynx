# NanoLynx bitstream build for Gowin EDA (GW2AR-18C, Tang Nano 20K).
#   gw_sh build.tcl
# Output: impl/pnr/NanoLynx.fs

# Clean & rerun all: a previous (failed) run can leave impl/ in a state where
# the next run stops with PJ2002 "Fail to generate device configuration file".
file delete -force impl

set_device GW2AR-LV18QN88C8/I7 -name GW2AR-18C

# board, clocks, HDMI, SDRAM
add_file src/nanolynx_top.sv
add_file src/lynx_sdram.sv
add_file src/lynx_rom_loader.sv
add_file src/lynx_tape_sd.sv
add_file src/lynx_tape_port.sv
add_file src/lynx_sd_arbiter.sv
add_file src/lynx_disk_bridge.sv
add_file src/lynx_video_hdmi.sv
add_file src/lynx_scart.sv
add_file src/lynx_boot_status.sv
add_file src/lynx_debug_line.sv
add_file src/lynx_tape_info.sv
add_file src/lynx_text_line.sv
add_file src/lynx_hdmi.sv
add_file src/ws2812_status.sv
add_file src/sdram/sdram.v
add_file src/gowin_rpll/pll_160m.v
add_file src/gowin_rpll/pll_371m.v
add_file src/gowin_clkdiv/gowin_clkdiv.v
add_file src/hdmi/audio_clock_regeneration_packet.sv
add_file src/hdmi/audio_info_frame.sv
add_file src/hdmi/audio_sample_packet.sv
add_file src/hdmi/auxiliary_video_information_info_frame.sv
add_file src/hdmi/hdmi.sv
add_file src/hdmi/packet_assembler.sv
add_file src/hdmi/packet_picker.sv
add_file src/hdmi/serializer.sv
add_file src/hdmi/source_product_description_info_frame.sv
add_file src/hdmi/tmds_channel.sv

# FPGA Companion (BL616)
add_file src/companion/lynx_companion_sysctrl.sv
add_file src/companion/lynx_companion_hid.sv
add_file src/companion/lynx_companion_osd.sv
add_file src/companion/nanolynx_xml.hex
add_file src/companion/vendor/mcu_spi.v
add_file src/companion/vendor/sd_card.v
add_file src/companion/vendor/sd_rw.v
add_file src/companion/vendor/sdcmd_ctrl.v
add_file src/companion/vendor/sector_dpram.v

# Camputers Lynx (Lynx48_MiSTer)
add_file src/lynx/lynx_machine.sv
add_file src/lynx/lynx_48k.v
add_file src/lynx/lynx_128k.v
add_file src/lynx/vram.v
add_file src/lynx/cpu.v
add_file src/lynx/t80sv/t80sv_all.sv
add_file src/lynx/UM6845R.v
add_file src/lynx/wd1793.sv
add_file src/lynx/lynx_tap.sv
add_file src/lynx/lynx_wav.sv

add_file src/NanoLynx.cst
add_file src/NanoLynx.sdc

set_option -synthesis_tool gowinsynthesis
set_option -output_base_name NanoLynx
set_option -verilog_std sysv2017
set_option -loading_rate 25.000
set_option -top_module nanolynx_top
set_option -use_mspi_as_gpio 1
set_option -use_sspi_as_gpio 1
# Keep the JTAG pins for the on-board programmer (FPGA Companion uses it).
set_option -use_jtag_as_gpio 0
set_option -bit_compress 1

run all
