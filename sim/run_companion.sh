#!/bin/sh
# Unit test of the FPGA Companion HID and system control targets.
set -e
cd "$(dirname "$0")/.."
mkdir -p sim/out
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style --top-module tb_companion \
    -Mdir sim/out/obj_companion -o tb_companion sim/tb_companion.sv \
    src/companion/lynx_companion_hid.sv src/companion/lynx_companion_sysctrl.sv > sim/out/build_companion.log 2>&1 \
    || { tail -30 sim/out/build_companion.log; exit 1; }
./sim/out/obj_companion/tb_companion
