#!/bin/sh
# Boot the Lynx ROM in simulation and write sim/out/frame_N.ppm.
#   sh sim/run_boot.sh [+model=0|1|2] [+turbo=1] [+frames=N]
# Needs Verilator 5 and ../Lynx48_MiSTer/roms/boot.rom next to this repository.
set -e
cd "$(dirname "$0")/.."
mkdir -p sim/out
verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN \
    --top-module tb_lynx_boot -Mdir sim/out/obj_boot -o tb_lynx_boot \
    sim/tb_lynx_boot.sv sim/sdram_model.sv src/lynx_video_hdmi.sv src/lynx_scart.sv src/lynx_screenshot.sv \
    src/companion/vendor/mcu_spi.v src/lynx_boot_status.sv src/lynx_text_line.sv \
    src/lynx_sdram.sv src/lynx_rom_loader.sv src/lynx_disk_bridge.sv src/sdram/sdram.v src/companion/lynx_companion_hid.sv \
    src/lynx/lynx_machine.sv src/lynx/lynx_48k.v src/lynx/lynx_128k.v src/lynx/vram.v \
    src/lynx/cpu.v src/lynx/t80sv/t80sv_all.sv src/lynx/UM6845R.v src/lynx/wd1793.sv src/lynx/lynx_tap.sv > sim/out/build_boot.log 2>&1 \
    || { tail -30 sim/out/build_boot.log; exit 1; }
./sim/out/obj_boot/tb_lynx_boot "$@"
