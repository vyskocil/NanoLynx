#!/bin/sh
# The cursor interrupt programs on the machine alone: software/inttest (48K, 96K), or software/curdemo.
#   [PROG=curdemo] sh sim/run_int.sh [+ackio=0|1] [+model=0|1|3] [+keys=TEXT] [+frames=N] [+intlog=N]
#                                    [+tag=NAME] [+shots=N]
# Needs Verilator 5, ../Lynx48_MiSTer/roms/boot.rom, and z88dk-z80asm (PATH or ASM=) for the
# addresses of the program's variables.
set -e
cd "$(dirname "$0")/.."
OUT=sim/out/int
mkdir -p "$OUT"
PROG="${PROG:-inttest}"
MAP="$OUT/$PROG.map"
if [ software/$PROG/$PROG.asm -nt "$MAP" ]; then
    ABS="$PWD/$OUT"
    (cd software/$PROG && "${ASM:-z88dk-z80asm}" -b -m -o"$ABS/$PROG.bin" -O"$ABS" $PROG.asm)
fi
sym() { sed -n "s/^$1  *= \\\$\([0-9A-F]*\) .*/\1/p" "$MAP"; }
if [ ! -x "$OUT/obj/tb_int" ] || [ -n "$(find sim/tb_int.sv src/lynx -newer "$OUT/obj/tb_int" -type f)" ]; then
    verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN \
        --top-module tb_int -Mdir "$OUT/obj" -o tb_int sim/tb_int.sv \
        src/lynx/lynx_machine.sv src/lynx/lynx_48k.v src/lynx/lynx_128k.v src/lynx/vram.v src/lynx/cpu.v \
        src/lynx/t80sv/t80sv_all.sv src/lynx/UM6845R.v src/lynx/wd1793.sv > "$OUT/build.log" 2>&1 \
        || { tail -30 "$OUT/build.log"; exit 1; }
fi
TAP="software/$PROG/$(echo "$PROG" | tr a-z A-Z).TAP"
if [ "$PROG" = curdemo ]; then
    "$OUT/obj/tb_int" +tap="$TAP" +s_round=$(sym frame) +s_rounds=$(sym frames) "$@"
else
    "$OUT/obj/tb_int" +tap="$TAP" +s_round=$(sym round) +s_line=$(sym line) +s_column=$(sym column) \
        +s_shown=$(sym shown) +s_rounds=$(sym rounds) +s_short=$(sym short) +s_long=$(sym long) "$@"
fi
