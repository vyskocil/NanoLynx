#!/usr/bin/env python3
"""Check the key table of lynx_companion_hid in the Gowin netlist.

GowinSynthesis once turned position() (USB usage -> Lynx key) into a block ROM
whose default entries held 8'h80, "valid, Lynx key 0": every PC key without a
Lynx key typed "1" on the board, never in simulation. After a Gowin build,
this compares the ROM in impl/gwsynthesis/NanoLynx.vg with position() in the
source, entry by entry.
    python sim/check_hid_rom.py [netlist.vg]
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def expected_table() -> list[int]:
    src = (ROOT / "src/companion/lynx_companion_hid.sv").read_text()
    start = src.index("function [7:0] position")
    body = src[start:src.index("endfunction", start)]
    table = [0] * 128
    for m in re.finditer(r"7'h([0-9a-f]{2}): position = \{1'b1, 4'd(\d+), 3'd(\d)\}", body):
        table[int(m.group(1), 16)] = 0x80 | int(m.group(2)) << 3 | int(m.group(3))
    return table


def main() -> int:
    vg = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "impl/gwsynthesis/NanoLynx.vg"
    text = vg.read_text(errors="ignore")
    start = text.index("module lynx_companion_hid")
    module = text[start:text.index("endmodule", start)]
    roms = [name for name, do in re.findall(r"pROM (\S+) \(\s*\.DO\(([^)]*)\)", module)
            if "pos[" in do or "position_rom" in name]
    if not roms:
        print("position(): no block ROM in the netlist (it is in LUTs): nothing to compare")
        return 1
    name = roms[0]
    data = []
    for i in range(4):
        m = re.search(re.escape(name) + r"\.INIT_RAM_%02X=256'h([0-9A-F]+)" % i, module)
        data += list(bytes.fromhex(m.group(1))[::-1]) if m else [0] * 32
    want = expected_table()
    bad = [u for u in range(128) if data[u] != want[u]]
    for u in bad:
        print(f"usage 0x{u:02x}: ROM 0x{data[u]:02x}, position() 0x{want[u]:02x}")
    print(f"position() ROM {name}: {128 - len(bad)}/128 entries right")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
