#!/bin/sh
# Verilator lint of the complete NanoLynx design (Gowin primitives stubbed).
#   sh sim/lint.sh
set -e
cd "$(dirname "$0")/.."
OUT=sim/out/lint
mkdir -p "$OUT"
# The vendor SD modules switch to a simulation-only port list under
# `ifdef VERILATOR; lint the synthesis variant instead.
for f in sd_card sd_rw sdcmd_ctrl; do
    sed 's/`ifdef VERILATOR/`ifdef VERILATOR_SD_MODEL/' src/companion/vendor/$f.v > "$OUT/$f.v"
done
FILES=$(sed -n 's/^add_file \(.*\.s\{0,1\}v\)$/\1/p' build.tcl | grep -v 'companion/vendor/sd_card.v\|companion/vendor/sd_rw.v\|companion/vendor/sdcmd_ctrl.v\|src/hdmi/')
verilator --lint-only -Wall -Wno-fatal --top-module nanolynx_top \
    -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM \
    -Wno-MULTIDRIVEN -Wno-SYNCASYNCNET -Wno-TIMESCALEMOD -Wno-DEFPARAM -Wno-GENUNNAMED \
    -Wno-EOFNEWLINE -Wno-PROCASSINIT -Wno-CASEX -Wno-SIMILARNAME -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
    sim/gowin_stubs.v sim/hdmi_stub.sv $FILES "$OUT/sd_card.v" "$OUT/sd_rw.v" "$OUT/sdcmd_ctrl.v" "$@"
