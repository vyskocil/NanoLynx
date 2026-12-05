#!/usr/bin/env python3
"""Create blank Camputers Lynx disk images (.LDF) for NanoLynx.

An LDF is the plain dump of every sector, 10 sectors of 512 bytes per track:
200 KiB = 40 tracks single sided, 800 KiB = 80 tracks double sided (MAME
camplynx_dsk). LynxDOS 1.0 (the 96K's DOS) uses 200 KiB of any disk, so 200
is the useful size. By default the image is written already formatted by LynxDOS
(an empty directory): mount it, type XROM, then EXT SAVE "NAME" straight away.
With --unformatted it is all zeros; LynxDOS then needs EXT FORMAT "A:" (EXT FO.)
and a Y to "OK to format (Y/N)?" first.

    python3 tools/make_blank_ldf.py /Volumes/CARD/Lynx/Disks/WORK.LDF
    python3 tools/make_blank_ldf.py --size 800 /Volumes/CARD/Lynx/Disks/BIG.LDF
"""
import argparse
import base64
import pathlib
import sys
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from nanolynx_text import tr  # noqa: E402

SECTOR = 512
SIZES = {200: 40 * 1 * 10 * SECTOR, 800: 80 * 2 * 10 * SECTOR}


def formatted_image(size_kib: int) -> bytes:
    """An image as LynxDOS EXT FORMAT leaves it (see FORMAT_LAYOUT below)."""
    image = bytearray(SIZES[size_kib])
    for offset, data in FORMAT_LAYOUT.get(size_kib, ()):
        image[offset:offset + len(data)] = data
    return bytes(image)


# Sectors written by LynxDOS 1.0's EXT FORMAT on an empty disk, as
# (byte offset in the image, bytes). Filled from a simulation of the real
# DOS ROM formatting a zero-filled image (sim/tb_lynx_boot.sv, README).
_LYNXDOS_200K = (
    "eNpjZACCHgcHFiDVwMPA4K9sXONTmVehkJJZnF2so+CcX1BZlJmeUaLgmVeSmpOTmZ6aV6IQ"
    "nJ9WUp5YlMowCgYT8CZdy3/+0WAbyeA/jMGEEGMEicMAunp0gKYfRDFj08+CoFiBmA2I2UHq"
    "GlDlOYCYE4i5gJgb2X047GcYlR+VH5UnW15PATeAZ8pRMGwBAGXB7Kk="
)

FORMAT_LAYOUT: dict[int, tuple[tuple[int, bytes], ...]] = {
    200: ((0, zlib.decompress(base64.b64decode(_LYNXDOS_200K))),),
    # LynxDOS 1.0 (Lynx 96K ROM) formats any disk as 40 tracks, one side:
    # an 800 KiB image gets the same five sectors and 200 KiB of free space.
    800: ((0, zlib.decompress(base64.b64decode(_LYNXDOS_200K))),),
}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("output", type=pathlib.Path, nargs="+", help="image(s) to create")
    parser.add_argument("--size", type=int, choices=sorted(SIZES), default=200,
                        help="200 (40 tracks, single sided, default) or 800 KiB")
    parser.add_argument("--unformatted", action="store_true",
                        help="all zeros: format it from LynxDOS with EXT FO.")
    parser.add_argument("--force", action="store_true", help="replace an existing file")
    args = parser.parse_args()

    formatted = not args.unformatted and args.size in FORMAT_LAYOUT
    if not args.unformatted and not formatted:
        print(tr("no formatted {size} KiB layout known yet: writing an unformatted image", size=args.size),
              file=sys.stderr)
    data = formatted_image(args.size) if formatted else bytes(SIZES[args.size])

    for path in args.output:
        if path.exists() and not args.force:
            print(tr("{path} exists, not replaced (use --force)", path=path), file=sys.stderr)
            return 1
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        print(tr("{path}: {size} bytes, formatted" if formatted
                 else "{path}: {size} bytes, unformatted (EXT FO. first)", path=path, size=len(data)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
