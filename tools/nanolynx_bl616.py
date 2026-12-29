#!/usr/bin/env python3
"""Installs the NanoQL firmware on the Tang Nano 20K's BL616, or puts Sipeed's back.

The BL616 is the board's second chip: with the firmware of NanoQL, by pR-0000
(https://github.com/pR-0000/NanoQL), it gives NanoLynx its USB keyboard, its
microSD, its F12 menu and NanoQL Link. This does what NanoQL's
tools/prepare_bl616_firmware.py does, from the same files at the same addresses:
nothing is distributed with NanoLynx, each file is downloaded from the project
that publishes it (or taken from a local folder) and only used if its SHA-256 is
the expected one. Bouffalo Lab's own tool then writes and verifies the Flash.

    python3 tools/nanolynx_bl616.py check --revision 3923
    python3 tools/nanolynx_bl616.py flash --revision 3923 --port COM7
    python3 tools/nanolynx_bl616.py flash --revision 3923 --port COM7 --profile sipeed

The board must be in UPDATE mode: unplug it, hold UPDATE, plug it, release.
SPDX-License-Identifier: GPL-3.0-or-later
"""

from __future__ import annotations

import argparse
import hashlib
import importlib
import importlib.metadata
import importlib.util
import os
import platform
import re
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path
from typing import NamedTuple

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
from nanolynx_text import tr  # noqa: E402

RUNNER = TOOLS / "bl616_flash_runner.py"
CREATE_NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0)

# To follow a newer NanoQL firmware: change the version, the sizes and the SHA-256.
NANOQL_VERSION = "v0.3.12"
COMPANION_VERSION = "v1.4.22"
NANOQL_FILES = f"https://raw.githubusercontent.com/pR-0000/NanoQL/{NANOQL_VERSION}/firmware/bl616/package/"
COMPANION_FILES = f"https://github.com/MiSTle-Dev/FPGA-Companion/releases/download/{COMPANION_VERSION}/"

FLASH_TOOL = "bflb-mcu-tool-uart"
FLASH_TOOL_VERSION = "1.10.1"
TELNETLIB_BACKPORT = "standard-telnetlib==3.13.0"    # telnetlib left Python in 3.13

FIRMWARE_MAGIC = b"BFNP"            # boot header of every BL616 image
NANOQL_LINK_USB = (0xFFFF, 0x4E51)  # the NanoQL firmware running
SIPEED_USB = (0x0403, 0x6010)       # Sipeed's programmer running


class Part(NamedTuple):
    address: int
    name: str
    base: str
    size: int
    sha256: str


BOOTLOADER = Part(0x0, "bl616_bootloader_0x20000_nano20k_signed.bin", COMPANION_FILES, 68976,
                  "1b5d0ed698a3f2bf0b9d4f72d242868da993e737bbea0c8288267b69b73fbc12")
SIPEED_PARTNER_SHA256 = "bc5b1f733a13562c898ff66b540038c116c3d77ca202d0afebd1e7af1c3b3203"

PARTS = {
    ("nanoql", "3921"): (BOOTLOADER, Part(
        0x20000, "nanoql_companion_nano20k.bin", NANOQL_FILES, 627440,
        "2cd927ed0b647e3f2ed43025a1adeb26b3845669b944ce1632abfc85d6cbe513")),
    ("nanoql", "3923"): (BOOTLOADER, Part(
        0x20000, "nanoql_companion_nano20k_v3923.bin", NANOQL_FILES, 627440,
        "4e2b444ea88e8ad2dea9439928724173d22cada76e6ad01cc257c8a235bc9bec")),
    ("sipeed", "3921"): (
        Part(0x0, "bl616_fpga_partner_nano20k.bin", COMPANION_FILES, 90672, SIPEED_PARTNER_SHA256),
        Part(0x40000, "fpga_companion_nano20k.bin", COMPANION_FILES, 598016,
             "d8debb481f611c599aae2877e1b92a3611250f23d0a0acf36bb692a55fa89741")),
    ("sipeed", "3923"): (
        Part(0x0, "bl616_fpga_partner_nano20k_v3923.bin", COMPANION_FILES, 90672, SIPEED_PARTNER_SHA256),
        Part(0x40000, "fpga_companion_nano20k_v3923.bin", COMPANION_FILES, 589824,
             "07ad01e6260ba6387f2215edb7e20d630d50a32a03436cef45a61a1dd1ab308a")),
}


# --- files --------------------------------------------------------------------

def cache_folder() -> Path:
    if os.name == "nt":
        base = Path(os.environ.get("LOCALAPPDATA") or Path.home())
    elif platform.system() == "Darwin":
        base = Path.home() / "Library" / "Caches"
    else:
        base = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    return base / "NanoLynx" / "bl616"


def is_part(data: bytes, part: Part) -> bool:
    return len(data) == part.size and hashlib.sha256(data).hexdigest() == part.sha256


def find_in_folder(folder: Path, part: Part) -> bytes | None:
    """The part from a local folder, three levels deep, whatever its file name."""
    for pattern in ("*.bin", "*/*.bin", "*/*/*.bin", "*/*/*/*.bin"):
        for path in sorted(folder.glob(pattern)):
            try:
                if path.is_file() and path.stat().st_size == part.size:
                    data = path.read_bytes()
                    if is_part(data, part):
                        return data
            except OSError:
                continue
    return None


def download(part: Part) -> bytes:
    url = part.base + part.name
    print(tr("Downloading {url}", url=url), flush=True)
    request = urllib.request.Request(url, headers={"User-Agent": "NanoLynx"})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            data = response.read(part.size + 1)
    except (urllib.error.URLError, OSError) as error:
        raise RuntimeError(tr(
            "Download failed ({detail}). Check the Internet connection, or give a folder that "
            "already holds {name}.", detail=getattr(error, "reason", None) or error, name=part.name)) from error
    if not is_part(data, part):
        raise RuntimeError(tr("{name}: the downloaded file is not the expected one (size or SHA-256). "
                              "Nothing was written to the board.", name=part.name))
    return data


def fetch(part: Part, folder: Path | None) -> bytes:
    cached = cache_folder() / part.name
    if folder is not None:
        if not folder.is_dir():
            raise RuntimeError(tr("{folder} is not a folder.", folder=folder))
        data = find_in_folder(folder, part)
        if data is None:
            raise RuntimeError(tr("{name} is not in {folder} (searched by size and SHA-256, version {version}).",
                                  name=part.name, folder=folder, version=version_of(part)))
    else:
        try:
            data = cached.read_bytes()
        except OSError:
            data = b""
        if not is_part(data, part):
            data = download(part)
            cached.parent.mkdir(parents=True, exist_ok=True)
            temporary = cached.with_suffix(".download")
            temporary.write_bytes(data)
            os.replace(temporary, cached)
    print(tr("Verified: {name} ({size} bytes, SHA-256 {sha}...)", name=part.name, size=part.size,
             sha=part.sha256[:12]), flush=True)
    return data


def version_of(part: Part) -> str:
    return f"NanoQL {NANOQL_VERSION}" if part.base == NANOQL_FILES else f"FPGA Companion {COMPANION_VERSION}"


def build_image(segments: list[tuple[int, bytes]]) -> bytes:
    """One image from address 0, the gaps left erased (FFh), as NanoQL builds it."""
    image = bytearray()
    for address, data in sorted(segments):
        if data[:4] != FIRMWARE_MAGIC:
            raise RuntimeError(tr("The file for address 0x{address:x} is not a BL616 firmware.", address=address))
        if address < len(image):
            raise RuntimeError(tr("The firmware files overlap at address 0x{address:x}.", address=address))
        image += b"\xff" * (address - len(image)) + data
    return bytes(image)


def prepare(profile: str, revision: str, folder: Path | None) -> Path:
    parts = PARTS[profile, revision]
    image = build_image([(part.address, fetch(part, folder)) for part in parts])
    path = cache_folder() / f"{profile}_{revision}_full.bin"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(image)
    print(tr("Image ready: {size} bytes from address 0 (SHA-256 {sha}...)", size=len(image),
             sha=hashlib.sha256(image).hexdigest()[:12]), flush=True)
    return path


# --- Bouffalo Lab's tool --------------------------------------------------------

def child_environment() -> dict[str, str]:
    # The tool prints Chinese: a Windows pipe in cp1252 would stop it.
    return {**os.environ, "PYTHONUNBUFFERED": "1", "PYTHONIOENCODING": "utf-8"}


def install(package: str) -> None:
    from nanolynx_link import install_python_packages
    print(tr("Installing {package}...", package=package), flush=True)
    try:
        install_python_packages(package)
    except (subprocess.CalledProcessError, OSError) as error:
        raise RuntimeError(tr("{package} could not be installed. Try:\n{python} -m pip install {package}",
                              package=package, python=sys.executable)) from error
    importlib.invalidate_caches()


def ensure_flash_tool() -> None:
    try:
        installed = importlib.metadata.version(FLASH_TOOL)
    except importlib.metadata.PackageNotFoundError:
        installed = None
    if installed != FLASH_TOOL_VERSION:
        install(f"{FLASH_TOOL}=={FLASH_TOOL_VERSION}")
    if importlib.util.find_spec("telnetlib") is None:
        install(TELNETLIB_BACKPORT)
    test = subprocess.run([sys.executable, "-W", "ignore", str(RUNNER), "--self-test"], capture_output=True,
                          text=True, encoding="utf-8", errors="replace", env=child_environment(),
                          stdin=subprocess.DEVNULL, creationflags=CREATE_NO_WINDOW)
    if test.returncode:
        detail = (test.stderr.strip() or test.stdout.strip()).splitlines()
        raise RuntimeError(tr("Bouffalo Lab's tool does not start in this Python: {detail}",
                              detail=detail[-1] if detail else test.returncode))
    print(tr("Bouffalo Lab's tool is ready ({tool}).", tool=f"{FLASH_TOOL} {FLASH_TOOL_VERSION}"), flush=True)


def default_baudrate() -> int:
    return 230_400 if platform.system() == "Darwin" else 2_000_000     # NanoQL's choice


def flash_command(image: Path, port: str, baudrate: int) -> list[str]:
    return [sys.executable, "-W", "ignore::RuntimeWarning", str(RUNNER), "--chipname=bl616",
            "--interface=uart", "--write", "--flash", f"--port={port}", f"--baudrate={baudrate}",
            f"--file={image}", "--addr=0x0"]


# --- port -----------------------------------------------------------------------

def not_update_mode(port) -> str | None:
    """Why this serial port cannot be the BL616 in UPDATE mode, or None."""
    usb = (getattr(port, "vid", None), getattr(port, "pid", None))
    if usb == NANOQL_LINK_USB:
        return "NanoQL firmware running, not UPDATE mode"
    if usb == SIPEED_USB:
        return "Sipeed programmer running, not UPDATE mode"
    return None


def check_port(device: str, ports) -> None:
    def key(name: str) -> str:
        return name.upper() if os.name == "nt" else name.replace("/dev/tty.", "/dev/cu.")
    port = next((p for p in ports if key(p.device) == key(device)), None)
    if port is None:
        raise RuntimeError(tr("The port {port} is not there. {how}", port=device, how=how_to_update_mode()))
    reason = not_update_mode(port)
    if reason:
        raise RuntimeError(f"{device}: {tr(reason)}. {how_to_update_mode()}")


def how_to_update_mode() -> str:
    return tr("Unplug the board, hold its UPDATE button, plug the USB-C cable back in, release "
              "UPDATE, then choose the port that appears.")


# --- writing --------------------------------------------------------------------

PROGRESS = re.compile(r"load\s*\d+\s*/\s*\d+\s*\[(\d+)%\]")


class Transcript:
    """Follows the tool's output: shows it with one progress line, and judges it."""

    def __init__(self) -> None:
        self.text = ""
        self.started = False        # the Flash is being erased or written
        self.percent = -1
        self.advice = False         # its wiring advice, in Chinese and for bare modules

    def line(self, line: str) -> None:
        self.text += line
        progress = PROGRESS.search(line)
        if "flash load ====" in line or progress:
            self.started = True
        if progress:
            percent = int(progress.group(1))
            if percent != self.percent:
                self.percent = percent
                print(f"{tr('Writing the BL616')}: {percent:3d}%", end="\n" if percent == 100 else "\r", flush=True)
            return
        if "##########" in line:
            self.advice = not self.advice
        elif not self.advice:
            print(line, end="", flush=True)

    def failure(self) -> str:
        if self.started:
            return tr("The BL616 was not completely written: its firmware is probably unusable for now. UPDATE "
                      "mode still works, it does not depend on it. {how} Then start the writing again.",
                      how=how_to_update_mode())
        lowered = self.text.lower()
        if any(sign in lowered for sign in ("could not open port", "permissionerror", "access is denied",
                                            "resource busy")):
            return tr("The port could not be opened: another program uses it, or the board was unplugged. "
                      "Nothing was written. {how}", how=how_to_update_mode())
        if "handshake" in lowered or "shake hand" in lowered:
            return tr("The BL616 does not answer in UPDATE mode. Nothing was written. {how}",
                      how=how_to_update_mode())
        return tr("Bouffalo Lab's tool stopped before writing. Nothing was written: see the lines above.")


def write_flash(image: Path, port: str, baudrate: int) -> None:
    transcript = Transcript()
    with subprocess.Popen(flash_command(image, port, baudrate), stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, text=True, encoding="utf-8",
                          errors="replace", env=child_environment(), creationflags=CREATE_NO_WINDOW) as process:
        assert process.stdout is not None
        for line in process.stdout:
            transcript.line(line)
    # The tool ends with code 0 even when it failed: only its last word counts.
    if process.returncode != 0 or "[All Successful]" not in transcript.text:
        raise RuntimeError(transcript.failure())


def confirmed(profile: str, revision: str, port: str) -> bool:
    print(tr("This erases the firmware now in the BL616 of the board on {port} (revision {revision}).",
             port=port, revision=revision))
    return input(tr("Write the {profile} firmware? [y/N] ", profile=profile)).strip().lower() in (
        "y", "yes", "o", "oui")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="NanoQL firmware for the Tang Nano 20K's BL616")
    commands = parser.add_subparsers(dest="command", required=True)
    check = commands.add_parser("check", help="get and verify the files and the tool; writes nothing to the board")
    flash = commands.add_parser("flash", help="write the BL616 of a board in UPDATE mode")
    for sub in (check, flash):
        sub.add_argument("--revision", choices=("3921", "3923"), required=True,
                         help="printed under the board (V3921 or V3923)")
        sub.add_argument("--profile", choices=("nanoql", "sipeed"), default="nanoql",
                         help="nanoql: for NanoLynx and NanoQL (default); sipeed: Sipeed's programmer back")
        sub.add_argument("--folder", type=Path, help="take the files from this folder instead of the Internet")
    flash.add_argument("--port", required=True, help="serial port that appears in UPDATE mode")
    flash.add_argument("--baudrate", type=int, default=default_baudrate())
    flash.add_argument("--yes", action="store_true", help="no confirmation question")
    args = parser.parse_args(argv)

    if args.command == "check":
        prepare(args.profile, args.revision, args.folder)
        ensure_flash_tool()
        print(tr("Everything is ready. Nothing was written to the board."), flush=True)
        return 0

    from nanolynx_link import list_ports      # installs pyserial if needed
    check_port(args.port, list_ports.comports())
    if not args.yes and not confirmed(args.profile, args.revision, args.port):
        return 1
    image = prepare(args.profile, args.revision, args.folder)
    ensure_flash_tool()
    check_port(args.port, list_ports.comports())     # still there after the downloads
    print(tr("Writing the BL616: do not unplug the board."), flush=True)
    write_flash(image, args.port, args.baudrate)
    print(tr("BL616 written and verified. The board restarts; the UPDATE port disappearing is normal."))
    print(tr("Next: the FPGA tab, to write NanoLynx (press S1 briefly if no NanoQL Link port appears).")
          if args.profile == "nanoql" else
          tr("Gowin Programmer and openFPGALoader see the board again. NanoQL Link is gone."), flush=True)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        raise SystemExit(130)
    except (OSError, RuntimeError, ValueError) as error:
        print(tr("Error: {error}", error=error), file=sys.stderr)
        raise SystemExit(1)
