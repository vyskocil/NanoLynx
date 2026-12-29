#!/bin/sh
# How long the Lynx 128K's cursor interrupt lasts and what a program takes of it.
#   sh sim/run_int128.sh [+turbo=1]          sim/int128.asm in place of the ROM, each phase checked
#   ROM=1 sh sim/run_int128.sh [+frames=N] [+esc=N] [+turbo=1]    the real ROM, ESC held at frame N
# Needs Verilator 5, z88dk-z80asm (PATH or ASM=), and ../Lynx48_MiSTer/roms/boot1.rom for ROM=1.
set -e
cd "$(dirname "$0")/.."
OUT=sim/out/int128
mkdir -p "$OUT"
B="$OUT/obj/tb_int128"
if [ ! -x "$B" ] || [ -n "$(find sim/tb_int128.sv src/lynx -newer "$B" -type f)" ]; then
    verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN \
        --top-module tb_int128 -Mdir "$OUT/obj" -o tb_int128 sim/tb_int128.sv \
        src/lynx/lynx_machine.sv src/lynx/lynx_48k.v src/lynx/lynx_128k.v src/lynx/vram.v src/lynx/cpu.v \
        src/lynx/t80sv/t80sv_all.sv src/lynx/UM6845R.v src/lynx/wd1793.sv > "$OUT/build.log" 2>&1 \
        || { tail -30 "$OUT/build.log"; exit 1; }
fi
[ -n "$ROM" ] && exec "$B" "$@"
"${ASM:-z88dk-z80asm}" -b -o"$OUT/int128.bin" -O"$OUT" sim/int128.asm
"$B" +test="$OUT/int128.bin" "$@"
