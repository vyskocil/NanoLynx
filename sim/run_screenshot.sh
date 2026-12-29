#!/bin/sh
# Screenshots: tools/nanolynx_link.py against the simulated Lynx, 48K, 96K and 128K (sim/screenshot.py).
#   PYTHON=~/venv/bin/python sh sim/run_screenshot.sh       (a Python with pyserial)
set -e
cd "$(dirname "$0")/.."
sh sim/run_boot.sh +frames=1 > /dev/null       # builds the bench
"${PYTHON:-python3}" sim/screenshot.py
