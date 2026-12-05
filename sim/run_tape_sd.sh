#!/bin/sh
# Unit test of the tape microSD streamer (src/lynx_tape_sd.sv).
set -e
cd "$(dirname "$0")/.."
mkdir -p sim/out
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style --top-module tb_tape_sd \
    -Mdir sim/out/obj_tape -o tb_tape_sd sim/tb_tape_sd.sv src/lynx_tape_sd.sv > sim/out/build_tape.log 2>&1 \
    || { tail -30 sim/out/build_tape.log; exit 1; }
./sim/out/obj_tape/tb_tape_sd
