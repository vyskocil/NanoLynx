#!/bin/sh
# LynxDOS on the simulated Lynx 96K, through lynx_disk_bridge and an emulated
# Companion slot 2 (about 30 minutes of simulation on a recent Mac):
#  1. XROM, EXT FO., Y on an empty 200 KiB image -> sim/out/disk_formatted.ldf
#  2. XROM, 10 PRINT 4242, EXT SAVE "T", NEW, EXT DIR, EXT LOAD "T", RUN
#     on that image -> sim/out/disk_saved.ldf, screens sim/out/fmt_*.ppm, save_*.ppm
# The Lynx has no keyboard buffer: the scripts pause (`) after each RETURN.
set -e
cd "$(dirname "$0")/.."
sh sim/run_boot.sh +frames=1 > /dev/null
B=./sim/out/obj_boot/tb_lynx_boot
$B +model=1 +frames=2000 +keystart=150 +holdms=40 +gapms=40 +blankdisk=200 \
   +diskout=sim/out/disk_formatted.ldf +tag=fmt '+keys=XROM~``EXT FO.~``Y~' | grep "disk written"
$B +model=1 +frames=1600 +keystart=150 +holdms=40 +gapms=40 +disk=sim/out/disk_formatted.ldf \
   +diskout=sim/out/disk_saved.ldf +tag=save \
   '+keys=XROM~``10 PRINT 4242~`EXT SAVE "T"~`````NEW~`EXT DIR~`````EXT LOAD "T"~`````RUN~``' | grep "disk written"
python3 tools/make_blank_ldf.py sim/out/disk_tool.ldf --force > /dev/null
cmp sim/out/disk_tool.ldf sim/out/disk_formatted.ldf && echo "make_blank_ldf.py image = LynxDOS EXT FORMAT result"
echo "screens: sim/out/fmt_2000.ppm (format), sim/out/save_1600.ppm (EXT DIR, RUN -> 4242)"
