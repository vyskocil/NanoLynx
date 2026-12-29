#!/usr/bin/env python3
"""Assemble the Lynx programs with z88dk's z80asm and wrap each one into a .TAP.

    python3 software/build.py [path of z88dk-z80asm]

A Lynx machine code file on tape, as the ROM's MLOAD reads it: "NAME", then 'M', length, load
address, the bytes, their sum, 'E', start address, one more byte. The TAP holds just that: the
tape player adds the leader and the sync bytes.
"""
import pathlib
import shutil
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
PROGRAMS = ("inttest", "curdemo")       # folder and source name; the tape name is in capitals
ORG = 0x8000


def m_file(name: str, load: int, start: int, code: bytes) -> bytes:
    word = lambda v: v.to_bytes(2, "little")
    return (b'"' + name.encode("ascii") + b'"M' + word(len(code)) + word(load) + code
            + bytes([sum(code) & 0xFF]) + b"E" + word(start) + b"\0")


def main() -> int:
    asm = sys.argv[1] if len(sys.argv) > 1 else shutil.which("z88dk-z80asm")
    if not asm:
        print("z88dk-z80asm not found: put z88dk's bin folder in PATH or give its path", file=sys.stderr)
        return 1
    for program in PROGRAMS:
        folder, name = HERE / program, program.upper()
        with tempfile.TemporaryDirectory() as tmp:
            out = pathlib.Path(tmp) / f"{program}.bin"
            subprocess.run([asm, "-b", f"-o{out}", f"-O{tmp}", f"{program}.asm"], cwd=folder, check=True)
            code = out.read_bytes()
        tap = folder / f"{name}.TAP"
        tap.write_bytes(m_file(name, ORG, ORG, code))
        print(f"{tap}: {len(code)} bytes of code at {ORG:04X}h")
    return 0


if __name__ == "__main__":
    sys.exit(main())
