#!/usr/bin/env python3
"""Compress the FPGA Companion menu (nanolynx.xml) into the $readmemh image
served by lynx_companion_sysctrl (SPI system target, command 8).

Usage (from the repository root):
    python3 tools/build_companion_config.py
"""
import argparse
import gzip
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--input", default=ROOT / "src/companion/nanolynx.xml", type=pathlib.Path)
    parser.add_argument("--output", default=ROOT / "src/companion/nanolynx_xml.hex", type=pathlib.Path)
    parser.add_argument("--capacity", default=2048, type=int)
    args = parser.parse_args()

    xml = args.input.read_bytes()
    packed = gzip.compress(xml, compresslevel=9, mtime=0)
    if len(packed) > args.capacity:
        print(f"compressed menu is {len(packed)} bytes, capacity {args.capacity}", file=sys.stderr)
        return 1

    data = packed + bytes(args.capacity - len(packed))
    args.output.write_text("".join(f"{b:02x}\n" for b in data), encoding="ascii")
    print(f"{args.output}: XML {len(xml)} bytes, gzip {len(packed)} / {args.capacity} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
