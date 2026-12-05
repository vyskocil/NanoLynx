#!/usr/bin/env python3
"""Prepare a microSD card for NanoLynx.

Writes the Lynx ROM set to the root of the card as lynx_boot.rom: Lynx48_MiSTer's
64 KiB boot.rom (48K, 96K, Scorpion, LynxDOS) followed by its 32 KiB boot1.rom
(Lynx 128K), 96 KiB. Without boot1.rom the card runs every model but the 128K.
Also creates Lynx/Tapes and Lynx/Disks for .TAP / .WAV and .LDF images, and
with --blank-disks N some blank disks to write on.
The card must already be FAT32 (MBR) or exFAT. The same card can hold NanoQL:
nothing is deleted, and NanoQL's files (QL.rom, IPC.rom, QSound.rom,
nanoql.ini, NanoQL/...) are not touched. An existing, different lynx_boot.rom
is only replaced with --force.

    python3 tools/prepare_sd_card.py /Volumes/NANOLYNX
    python3 tools/prepare_sd_card.py /Volumes/NANOLYNX --rom path/to/boot.rom --rom128 path/to/boot1.rom
"""
import argparse
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import make_blank_ldf  # noqa: E402
from nanolynx_text import tr  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_ROM = ROOT.parent / "Lynx48_MiSTer" / "roms" / "boot.rom"
CARD_ROM = "lynx_boot.rom"           # its name on the card, apart from NanoQL's ROMs

PAGES = ["48K-1", "48K-2", "96K-1", "96K-2", "96K-3", "96K-3 Scorpion", "LynxDOS", "(empty)",
         "128K-1", "128K-2", "128K-3", "128K XDOS"]


def describe(rom: bytes) -> str:
    lines = []
    for page, name in enumerate(PAGES):
        chunk = rom[page * 8192:(page + 1) * 8192]
        if page >= 8 and len(rom) <= 65536:
            break
        state = "absent" if not chunk else ("empty (FF)" if chunk.count(0xFF) == len(chunk) else "present")
        lines.append("  " + tr("page {page} {name:15s} {state}", page=page, name=name, state=tr(state)))
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("card", type=pathlib.Path, help="mount point of the microSD card")
    parser.add_argument("--rom", type=pathlib.Path, default=DEFAULT_ROM,
                        help=f"ROM image (default: {DEFAULT_ROM})")
    parser.add_argument("--rom128", type=pathlib.Path, default=None,
                        help="Lynx 128K ROM, 32 KiB (default: boot1.rom next to --rom)")
    parser.add_argument("--force", action="store_true",
                        help=f"replace a different {CARD_ROM} already on the card")
    parser.add_argument("--blank-disks", type=int, default=0, metavar="N",
                        help="also create N blank 200 KiB disks Lynx/Disks/BLANK01.LDF... "
                             "(existing ones are kept)")
    args = parser.parse_args()

    if not args.card.is_dir():
        print(tr("{card} is not a mounted directory", card=args.card), file=sys.stderr)
        return 1
    if not args.rom.is_file():
        print(tr("ROM not found: {rom}\nGive the 64 KiB boot.rom of Lynx48_MiSTer (python3 tools/make_roms.py "
                 "there builds it from the MAME ROM files) with --rom.", rom=args.rom), file=sys.stderr)
        return 1

    rom = args.rom.read_bytes()
    if not 0 < len(rom) <= 65536:
        print(tr("{rom}: {size} bytes, NanoLynx accepts 1 to 65536", rom=args.rom, size=len(rom)), file=sys.stderr)
        return 1
    rom128_path = args.rom128 or args.rom.with_name("boot1.rom")
    if rom128_path.is_file():
        rom128 = rom128_path.read_bytes()
        if not 0 < len(rom128) <= 32768:
            print(tr("{rom}: {size} bytes, NanoLynx accepts 1 to 32768", rom=rom128_path, size=len(rom128)),
                  file=sys.stderr)
            return 1
        rom = rom.ljust(65536, b"\xff") + rom128
    elif args.rom128:
        print(tr("ROM not found: {rom}", rom=rom128_path), file=sys.stderr)
        return 1
    else:
        print(tr("No boot1.rom next to {rom}: the Lynx 128K will not start.", rom=args.rom))

    target = args.card / CARD_ROM
    # a former 64 KiB lynx_boot.rom (the start of this one) is simply completed
    existing = target.read_bytes() if target.exists() else None
    if existing is not None and existing != rom[:len(existing)] and not args.force:
        print(tr("{target} already exists and differs from {rom}; nothing written (use --force to replace it)",
                 target=target, rom=args.rom), file=sys.stderr)
        return 1
    target.write_bytes(rom)
    for folder in ("Lynx/Tapes", "Lynx/Disks"):
        (args.card / folder).mkdir(parents=True, exist_ok=True)

    blank = make_blank_ldf.formatted_image(200) if 200 in make_blank_ldf.FORMAT_LAYOUT \
        else bytes(make_blank_ldf.SIZES[200])
    created = []
    for index in range(1, args.blank_disks + 1):
        disk = args.card / "Lynx" / "Disks" / f"BLANK{index:02d}.LDF"
        if not disk.exists():
            disk.write_bytes(blank)
            created.append(disk.name)

    print(tr("lynx_boot.rom ({size} bytes) copied to {card}", size=len(rom), card=args.card))
    if created:
        print(tr("blank disks: {names}", names=", ".join(created)))
    print(describe(rom))
    print(tr("Lynx/Tapes and Lynx/Disks are ready for .TAP / .WAV and .LDF images."))
    print(tr("First start: F12 > Machine > ROM: lynx_boot.rom (the choice is saved in nanolynx.ini)."))
    old = args.card / "boot.rom"
    if old.is_file() and old.read_bytes() == rom:
        print(tr("The card still has the former boot.rom: choose lynx_boot.rom in F12 > Machine > ROM, "
                 "then boot.rom can be deleted."))
    return 0


if __name__ == "__main__":
    sys.exit(main())
