#!/bin/sh
# End-to-end test of the tape information line (name of the next file).
set -e
cd "$(dirname "$0")/.."
mkdir -p sim/out
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style --top-module tb_tape_info \
    -Mdir sim/out/obj_tinfo -o tb_tape_info sim/tb_tape_info.sv src/lynx_tape_sd.sv src/lynx_tape_port.sv \
    src/lynx/lynx_tap.sv src/lynx_tape_info.sv > sim/out/build_tinfo.log 2>&1 \
    || { tail -30 sim/out/build_tinfo.log; exit 1; }
./sim/out/obj_tinfo/tb_tape_info
