#!/usr/bin/env python3
"""NanoLynx Link: the computer's keyboard, microSD and FPGA through the BL616.

NanoLynx runs the NanoQL BL616 firmware, whose USB serial link (NanoQL Link)
carries key events to the FPGA, files to the microSD and bitstreams to the
FPGA. This is the Lynx side of tools/nanoql_link.py of NanoQL, without what
only the QL has (68000 debugger, QDOS, Microdrives). Screenshots work as in
NanoQL (F11, PNG files), but the picture is read from the Lynx's video memory.

The remote keyboard reads the physical key and asks the computer's own layout
(macOS or Windows) which character it gives, then sends that character the way
the Lynx types it:
  - letters are the Lynx's: no Shift gives the capital, Shift the small letter;
  - the number row gives its digit without Shift and its sign with Shift, as
    on the Lynx (--shifted-digits gives the computer's own way instead);
  - every other sign is the one printed on the key (AZERTY or QWERTY, Mac or
    PC); NanoLynx presses the Lynx key giving it and sets the Lynx Shift;
    a character the Lynx lacks gives the other one of its key (é/2: 2);
  - Return, Backspace (DELETE), Escape, the arrows, Caps Lock (SHIFT LOCK),
    End, Tab, Ctrl and the function keys are passed as they are.
Each key goes as a raw USB usage (NanoQL Link's two-byte key request, HID
command 5 in the FPGA), a sign as the US QWERTY key and Shift that type it.

    python3 tools/nanolynx_link.py keyboard          F6 stops, F11 is a screenshot, F12 the menu
    python3 tools/nanolynx_link.py keymap            what each key will give
    python3 tools/nanolynx_link.py screenshot [FOLDER]   the Lynx screen as a PNG file
    python3 tools/nanolynx_link.py fpga impl/pnr/NanoLynx.fs
    python3 tools/nanolynx_link.py fpga-flash impl/pnr/NanoLynx.fs --yes
    python3 tools/nanolynx_link.py lynx-put GAME.TAP WORK.LDF  to /Lynx/Tapes, /Lynx/Disks
    python3 tools/nanolynx_link.py sd-put GAME.TAP --card-folder /Lynx/Tapes
    python3 tools/nanolynx_link.py sd-list Lynx

Listing, deleting and making folders only reach the folder NanoQL/Drive1 of the
card. Since NanoQL v0.3.10 the firmware also writes a file anywhere on the card
(capability bit 0x40): lynx-put and sd-put --card-folder use that.
SPDX-License-Identifier: GPL-3.0-or-later
"""

from __future__ import annotations

import argparse
import ctypes
import json
import os
import platform
import queue
import re
import struct
import subprocess
import sys
import time
import zlib
from pathlib import Path
from typing import NamedTuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
from nanolynx_text import tr  # noqa: E402


def install_python_packages(*packages: str) -> None:
    command = [sys.executable, "-m", "pip", "install", *packages]
    try:
        subprocess.check_call(command)
    except subprocess.CalledProcessError:
        if platform.system() != "Darwin":
            raise
        subprocess.check_call(command[:4] + ["--user", "--break-system-packages", *packages])


try:
    import serial
    from serial.tools import list_ports
except ImportError:
    install_python_packages("pyserial")
    import serial
    from serial.tools import list_ports
if not hasattr(serial, "Serial"):
    # The unrelated PyPI package "serial" installs over pyserial's own folder.
    raise SystemExit(tr("This Python's pyserial is hidden by the package \"serial\". Repair it with:\n"
                        "{python} -m pip install --force-reinstall pyserial", python=sys.executable))


# --- NanoQL Link protocol (BL616 firmware) ----------------------------------

REQUEST_MAGIC = b"NQ"
RESPONSE_MAGIC = b"QN"
PROTOCOL_VERSION = 1
MAX_LINK_PAYLOAD = 245
SD_COMMIT_STALL_TIMEOUT = 120.0

CMD_KEY = 0x05
CMD_FS_INFO = 0xE0
FS_CARD_UPLOAD = 0x40       # FS_INFO capability: PUT and GET take a path from the card root
LYNX_FOLDERS = {".tap": "Lynx/Tapes", ".wav": "Lynx/Tapes", ".tzx": "Lynx/Tapes", ".ldf": "Lynx/Disks"}
CMD_FS_LIST_BEGIN = 0xE1
CMD_FS_LIST_NEXT = 0xE2
CMD_FS_PUT_BEGIN = 0xE3
CMD_FS_PUT_DATA = 0xE4
CMD_FS_PUT_COMMIT = 0xE5
CMD_FS_GET_BEGIN = 0xE6
CMD_FS_GET_DATA = 0xE7
CMD_FS_GET_END = 0xE8
CMD_FS_DELETE = 0xE9
CMD_FS_MKDIR = 0xEA
CMD_FS_CANCEL = 0xEB
CMD_FPGA_BEGIN = 0xF0
CMD_FPGA_DATA = 0xF1
CMD_FPGA_PROGRAM = 0xF2
CMD_FPGA_FLASH_BEGIN = 0xF3
CMD_FPGA_FLASH_PROGRAM = 0xF4
CMD_FPGA_FLASH_DIAGNOSTIC = 0xF6
CMD_FPGA_JTAG_DIAGNOSTIC = 0xF7
# answered by the FPGA itself (src/lynx_screenshot.sv)
CMD_SHOT_INFO = 0x20
CMD_SHOT_HOLD = 0x21
CMD_SHOT_END = 0x22
CMD_SHOT_READ = 0x23
SHOT_BLOCK = 5              # characters read by one request
SCREENSHOT_FOLDER = Path.home() / "Pictures" / "NanoLynx"

GOWIN_BITSTREAM_MIN_SIZE = 256 * 1024
GOWIN_BITSTREAM_MAX_SIZE = 2 * 1024 * 1024
GOWIN_PREAMBLE = b"\xff" * 22 + b"\xa5\xc3"
GOWIN_GW2AR18_DEVICE_ID = b"\x08\x1b"

FIRMWARE_ERRORS = {
    1: "unsupported protocol version",
    2: "invalid request CRC",
    3: "invalid request length",
    4: "invalid FPGA bitstream size",
    5: "unable to initialize FPGA JTAG programming",
    6: "FPGA transfer is not initialized or has an inconsistent length",
    7: "direct FPGA transfer failed",
    8: "invalid FPGA bitstream size or CRC",
    9: "FPGA JTAG programming failed",
    10: "FPGA configuration Flash was not detected or is protected",
    11: "FPGA configuration Flash erase, write, or verification failed",
    12: "FPGA configuration Flash finalization failed",
    20: "microSD filesystem is not ready",
    21: "invalid path",
    22: "another microSD file operation is active",
    23: "microSD I/O error",
    24: "uploaded file failed size or CRC verification",
    25: "file or directory not found",
    26: "file or directory already exists",
    27: "filename is too long",
    28: "microSD is write-protected",
    29: "microSD operation was denied",
}

FATFS_ERRORS = {
    1: "FR_DISK_ERR", 2: "FR_INT_ERR", 3: "FR_NOT_READY", 4: "FR_NO_FILE",
    5: "FR_NO_PATH", 6: "FR_INVALID_NAME", 7: "FR_DENIED", 8: "FR_EXIST",
    9: "FR_INVALID_OBJECT", 10: "FR_WRITE_PROTECTED", 11: "FR_INVALID_DRIVE",
    12: "FR_NOT_ENABLED", 13: "FR_NO_FILESYSTEM", 14: "FR_MKFS_ABORTED",
    15: "FR_TIMEOUT", 16: "FR_LOCKED", 17: "FR_NOT_ENOUGH_CORE",
    18: "FR_TOO_MANY_OPEN_FILES", 19: "FR_INVALID_PARAMETER",
}


def crc8(data: bytes) -> int:
    value = 0
    for byte in data:
        value ^= byte
        for _ in range(8):
            value = ((value << 1) ^ 0x07) & 0xFF if value & 0x80 else (value << 1) & 0xFF
    return value


class LinkResponseError(RuntimeError):
    """The BL616 gave no answer, or a damaged one (its message may be translated)."""


def is_link_response_error(error: Exception) -> bool:
    if isinstance(error, LinkResponseError):
        return True
    return any(fragment in str(error) for fragment in (
        "Missing or invalid response", "Incomplete link response",
        "Invalid link version or sequence", "Invalid link CRC",
    ))


def is_link_port(port) -> bool:
    description = f"{port.description} {port.manufacturer or ''}".lower()
    return ((port.vid == 0xFFFF and port.pid == 0x4E51) or "nanoql" in description
            or "bouffalo" in description or "bl616" in description)


def find_port(explicit: str | None) -> str:
    if explicit:
        return explicit
    candidates = [port.device for port in list_ports.comports() if is_link_port(port)]
    if len(candidates) == 1:
        return candidates[0]
    if not candidates:
        raise RuntimeError(tr(
            "No NanoQL Link port: connect the Tang Nano 20K's USB-C port to this computer "
            "(BL616 with the NanoQL firmware), or give --port."
        ))
    raise RuntimeError(tr("Several NanoQL Link ports were found: give --port."))


def remote_path_bytes(value: str, *, allow_empty: bool = False) -> bytes:
    normalized = value.replace("\\", "/").strip("/")
    if not normalized:
        if allow_empty:
            return b""
        raise ValueError(tr("A path inside NanoQL/Drive1 is required."))
    if any(part in ("", ".", "..") for part in normalized.split("/")):
        raise ValueError(tr("Paths cannot contain empty, '.' or '..' components."))
    try:
        encoded = normalized.encode("ascii")
    except UnicodeEncodeError as error:
        raise ValueError(tr("Paths support printable ASCII characters only.")) from error
    forbidden = set(b'\\:*?"<>|')
    if any(byte < 0x20 or byte > 0x7E or byte in forbidden for byte in encoded):
        raise ValueError(tr("The path contains a character FAT does not accept."))
    if len(encoded) > 200:
        raise ValueError(tr("The path cannot exceed 200 characters."))
    return encoded


def file_crc32(path: Path) -> int:
    checksum = 0
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            checksum = zlib.crc32(block, checksum)
    return checksum & 0xFFFFFFFF


# --- screenshots -------------------------------------------------------------

class ScreenInfo(NamedTuple):
    """The 6845 as src/lynx_screenshot.sv gives it: { MA, R1, R6, R9 } of the frame on display."""
    held: bool              # the Lynx is paused for the screenshot
    settled: bool           # ... since two frame starts: the rest is of the picture on display
    m128: bool              # Lynx 128K: 512 pixels a line, otherwise 256
    r1: int                 # characters displayed on a line
    r6: int                 # character rows displayed
    r9: int                 # lines of a row, less one
    ma: int                 # address of the first character
    scan: int = 0           # menu, Display > Scanlines: 0 Off, 1 Light, 2 Medium, 3 Strong
    scan3: bool = False     # Display > Scanline size: x3 cropped, otherwise All lines
    smooth: bool = False    # Display > Smoothing
    wide: bool = False      # Display > Aspect: Wide, otherwise Original

    @property
    def columns(self) -> int:
        return 64 if self.m128 else 32

    @property
    def mask(self) -> int:
        """The 6845 address bits that reach the video memory."""
        return 0xFFF if self.m128 else 0x7FF

    def address(self, y: int, column: int) -> tuple[int, int] | None:
        """(RA, MA) of a character of line y, or None where the 6845 shows nothing
        (as src/lynx_video_hdmi.sv)."""
        row, line = divmod(y, self.r9 + 1)
        if row >= self.r6 or column >= self.r1:
            return None
        return line & 3, (self.ma + row * self.r1 + column) & self.mask

    def addresses(self) -> list[tuple[int, int]]:
        found = {self.address(y, column) for y in range(256) for column in range(self.columns)}
        return sorted(address for address in found if address is not None)


def scanline_weights(scan: int, phase: int) -> tuple[int, int]:
    """All lines: the light, out of 256, that an HDMI line takes from the Lynx line where it starts,
    phase elevenths down, and from the next one: the table lw of src/lynx_video_hdmi.sv. Across a
    Lynx line (-1 < v < 1) the light is 1 - s v^2, s = 3/8, 6/8 or 1; an HDMI line is 4/11 of it."""
    s = (0, 3 / 8, 6 / 8, 1)[scan]

    def light(start: int, end: int) -> int:
        v0, v1 = 2 * start / 11 - 1, 2 * end / 11 - 1
        return int(64 * 5.5 * (v1 - v0 - s * (v1 ** 3 - v0 ** 3) / 3) + 0.5)
    return light(phase, min(phase + 4, 11)), light(0, max(phase - 7, 0))


def screen_lines(info: ScreenInfo) -> list[tuple[int, int, int]]:
    """(Lynx line, its light, the next line's) for each line of the picture, the light out of 256."""
    if not info.scan:
        return [(y * 256 // 704, 256, 0) for y in range(704)]
    if info.scan3:                      # lines 5 to 244, three times each: top, middle, bottom
        light = (256 - 32 * info.scan, 256, 256 - 64 * info.scan)
        return [(5 + y // 3, light[y % 3], 0) for y in range(720)]
    return [(y * 4 // 11, *scanline_weights(info.scan, y * 4 % 11)) for y in range(704)]


def lynx_screen_png(info: ScreenInfo, characters: dict[tuple[int, int], bytes], *, native: bool = False) -> bytes:
    """The Lynx screen as PNG, the picture on HDMI: 864 x 704 (Aspect: Original) or 1024 x 704 (Wide),
    with the x3 scanlines 944 x 720 or 1024 x 720. With native, the Lynx's own pixels instead."""
    source_width = info.columns * 8
    lines = [(y, 256, 0) for y in range(256)] if native else screen_lines(info)
    height = len(lines)
    width = source_width if native else 1024 if info.wide else 944 if height == 720 else 864
    # For each point, the Lynx pixel where it starts and, with smoothing, the share of the next one,
    # in 1/32: always a whole number, as in src/lynx_video_hdmi.sv.
    columns = []
    for x in range(width):
        pixel = x * source_width // width
        over = (x + 1) * source_width - (pixel + 1) * width
        columns.append((pixel, 32 * over // source_width if info.smooth and not native and over > 0 else 0))
    rows = []
    for y in range(256):
        pixels = []
        for column in range(info.columns):
            address = info.address(y, column)
            red, green, blue = (0, 0, 0) if address is None else characters[address]
            for bit in range(7, -1, -1):
                pixels.append((red >> bit & 1, green >> bit & 1, blue >> bit & 1))
        pixels.append((0, 0, 0))
        # levels in 1/32
        rows.append(bytes(level for pixel, share in columns for level in (
            [32 * colour for colour in pixels[pixel]] if not share else
            [(32 - share) * a + share * b for a, b in zip(pixels[pixel], pixels[pixel + 1])])))
    rows.append(bytes(3 * width))                       # below the last line
    image = bytearray()
    for y, light, next_light in lines:
        image.append(0)                                 # PNG filter: none
        if next_light:
            image += bytes((a * light + b * next_light) // 32 for a, b in zip(rows[y], rows[y + 1]))
        else:
            image += rows[y].translate(bytes(min(255, level * light // 32) for level in range(33)) + bytes(223))

    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(image))) + chunk(b"IEND", b""))


def save_screenshot(link, destination: Path, *, native: bool = False, effects: bool = True) -> Path:
    """A PNG file in the folder, with the scanlines and smoothing of the NanoLynx menu unless told otherwise."""
    destination = destination.expanduser().resolve()
    destination.mkdir(parents=True, exist_ok=True)
    info, characters = link.screenshot()
    if not effects:
        info = info._replace(scan=0, smooth=False)
    png = lynx_screen_png(info, characters, native=native)
    name = time.strftime("NanoLynx-%Y%m%d-%H%M%S") + f"-{time.time_ns() % 1000000000:09d}.png"
    output = destination / name
    with output.open("xb") as stream:
        stream.write(png)
    print(tr("Screenshot saved: {path}", path=output), flush=True)
    return output


class NanoLynxLink:
    def __init__(self, port: str, timeout: float = 2.0):
        self.port = port
        self.timeout = timeout
        self.serial = serial.Serial(port, 115200, timeout=timeout, write_timeout=timeout)
        self.sequence = 0
        self.fs_capabilities = 0

    def close(self) -> None:
        try:
            self.serial.close()
        except (serial.SerialException, PermissionError, OSError):
            # FPGA programming restarts the BL616: the port may already be gone.
            pass

    def _reconnect(self, deadline: float) -> None:
        try:
            self.serial.close()
        except Exception:
            pass
        print("\n" + tr("NanoQL Link disconnected; waiting for the serial port..."), flush=True)
        last_error: Exception | None = None
        while time.monotonic() < deadline:
            try:
                self.serial = serial.Serial(self.port, 115200, timeout=self.timeout,
                                            write_timeout=self.timeout)
                time.sleep(0.15)
                self.serial.reset_input_buffer()
                print(tr("NanoQL Link reconnected."), flush=True)
                return
            except (serial.SerialException, PermissionError, OSError) as error:
                last_error = error
                time.sleep(0.25)
        raise RuntimeError(tr("NanoQL Link did not return on {port}.", port=self.port)) from last_error

    def transact(self, payload: bytes) -> bytes:
        if not 1 <= len(payload) <= MAX_LINK_PAYLOAD:
            raise ValueError("A link request holds 1 to 245 bytes.")
        self.sequence = (self.sequence + 1) & 0xFF
        body = bytes((PROTOCOL_VERSION, self.sequence, len(payload))) + payload
        frame = REQUEST_MAGIC + body + bytes((crc8(body),))
        deadline = time.monotonic() + 15.0
        attempts = 0
        while True:
            try:
                self.serial.reset_input_buffer()
                self.serial.write(frame)
                self.serial.flush()
                header = self.serial.read(5)
                if len(header) != 5 or header[:2] != RESPONSE_MAGIC:
                    raise LinkResponseError(tr(
                        "Missing or invalid response from the BL616: is the NanoQL firmware installed "
                        "(FPGA Companion alone has no link)?"
                    ))
                version, sequence, length = header[2], header[3], header[4]
                rest = self.serial.read(length + 1)
                if len(rest) != length + 1:
                    raise LinkResponseError(tr("Incomplete link response."))
                response_body = bytes((version, sequence, length)) + rest[:-1]
                if version != PROTOCOL_VERSION or sequence != self.sequence:
                    raise LinkResponseError(tr("Invalid link version or sequence."))
                if crc8(response_body) != rest[-1]:
                    raise LinkResponseError(tr("Invalid link CRC."))
                answer = rest[:-1]
                if len(answer) == 2 and answer[0] == 0xFF:
                    code = answer[1]
                    if code == 3 and len(payload) <= 17 and attempts < 3:
                        # Windows may drop a frame while the CDC port wakes up.
                        attempts += 1
                        time.sleep(0.05)
                        continue
                    if 0x40 <= code <= 0x5F:
                        detail = "FatFs " + FATFS_ERRORS.get(code & 0x1F, f"error {code & 0x1F}")
                    else:
                        detail = FIRMWARE_ERRORS.get(code, f"error {code}")
                    raise RuntimeError(tr("The BL616 firmware rejected the request: {detail}.", detail=detail))
                return answer
            except (serial.SerialException, PermissionError, OSError):
                attempts += 1
                if attempts > 3 or time.monotonic() >= deadline:
                    raise
                self._reconnect(deadline)

    # --- keys ---------------------------------------------------------------

    # The BL616 can stop answering for several seconds while it writes to a slow
    # microSD (a menu setting saved to the card, for example): key events wait
    # that long instead of ending the keyboard.
    KEY_PATIENCE = 30.0

    def key_event(self, usage: int, pressed: bool) -> None:
        if not 0 <= usage <= 0x7F:
            raise ValueError("USB usage out of range.")
        request = bytes((CMD_KEY, usage if pressed else usage | 0x80))
        deadline = time.monotonic() + self.KEY_PATIENCE
        waiting = False
        while True:
            try:
                self.transact(request)
                break
            except RuntimeError as error:
                if not is_link_response_error(error) or time.monotonic() >= deadline:
                    raise
                if not waiting:
                    print("\n" + tr("The BL616 is not answering (busy with the microSD?): waiting..."),
                          flush=True)
                    waiting = True
                time.sleep(0.02)      # key events set a state: a retry is harmless
        if waiting:
            print(tr("The BL616 answers again."), flush=True)

    # --- screenshots ---------------------------------------------------------

    def screen_info(self) -> ScreenInfo:
        response = self.transact(bytes((CMD_SHOT_INFO,)) + bytes(9))
        at = response.find(b"LX1")
        if at < 0 or at + 9 > len(response):
            raise RuntimeError(tr("This NanoLynx bitstream has no screenshots: write the latest NanoLynx.fs "
                                  "with NanoLynx Assistant, FPGA tab."))
        flags, r1, r6, r9, high, low = response[at + 3:at + 9]
        return ScreenInfo(bool(flags & 0x80), bool(flags & 0x40), bool(flags & 0x01), r1, r6, r9,
                          high << 8 | low, flags >> 1 & 3, bool(flags & 0x08), bool(flags & 0x10),
                          bool(flags & 0x20))

    def screenshot(self) -> tuple[ScreenInfo, dict[tuple[int, int], bytes]]:
        """The characters on the Lynx screen, { (RA, MA): red, green, blue }.

        The Lynx is paused meanwhile, so that the picture is of one moment. The
        FPGA lets it go by itself if this program disappears."""
        self.screen_info()                      # before touching anything: is it a new bitstream?
        try:
            self.transact(bytes((CMD_SHOT_HOLD,)))
            deadline = time.monotonic() + 5.0
            while True:
                info = self.screen_info()
                if info.held and info.settled:
                    break
                if time.monotonic() >= deadline:
                    raise TimeoutError(tr("The Lynx gives no picture: has it started?"))
                time.sleep(0.01)
            characters = self._read_characters(info)
            if not self.screen_info().held:
                raise RuntimeError(tr("The Lynx started again during the screenshot: try again."))
            return info, characters
        finally:
            try:
                self.transact(bytes((CMD_SHOT_END,)))
            except (RuntimeError, OSError):
                pass

    def _read_characters(self, info: ScreenInfo) -> dict[tuple[int, int], bytes]:
        wanted = info.addresses()
        characters: dict[tuple[int, int], bytes] = {}
        sequence = 0
        for _attempt in range(4):
            blocks: list[tuple[int, int]] = []
            covered = set(characters)
            for ra, ma in wanted:
                if (ra, ma) not in covered:
                    blocks.append((ra, ma))
                    covered.update((ra, (ma + i) & info.mask) for i in range(SHOT_BLOCK))
            if not blocks:
                break
            # Each answer is the block asked for just before, with its sequence number: one more
            # request brings the last one. A request sent twice (link error) loses a block, which
            # is asked for again in the next round.
            asked: dict[int, tuple[int, int]] = {}
            for number, (ra, ma) in enumerate(blocks + [blocks[-1]]):
                sequence = (sequence + 1) & 0xFF
                response = self.transact(bytes((CMD_SHOT_READ, sequence, ra << 6 | ma >> 8, ma & 0xFF)) + bytes(13))
                if len(response) != 18:
                    raise RuntimeError("Invalid screenshot answer from the FPGA.")
                block = asked.get(response[2])
                if block is not None:
                    for i in range(SHOT_BLOCK):
                        characters[block[0], (block[1] + i) & info.mask] = response[3 + 3 * i:6 + 3 * i]
                asked = {sequence: (ra, ma)}
                if number % 50 == 0 or number == len(blocks):
                    print(f"\r{tr('Screenshot transfer')}: {number * 100 // len(blocks):3d}%", end="", flush=True)
            print(flush=True)
        if any(address not in characters for address in wanted):
            raise RuntimeError(tr("The screenshot could not be read completely: try again."))
        return characters

    # --- microSD (NanoQL/Drive1) ---------------------------------------------

    def filesystem_info(self) -> str:
        response = self.transact(bytes((CMD_FS_INFO,)))
        if len(response) < 7 or response[:4] != b"NFS1":
            raise RuntimeError(tr("This BL616 firmware has no microSD file access."))
        self.fs_capabilities = response[5]
        return response[7:].decode("ascii", errors="replace") if len(response) > 7 else "legacy"

    def filesystem_cancel(self) -> None:
        self.transact(bytes((CMD_FS_CANCEL,)))

    def filesystem_list(self, remote_path: str = "") -> list[tuple[str, int, bool]]:
        path = remote_path_bytes(remote_path, allow_empty=True)
        self.filesystem_info()
        self.transact(bytes((CMD_FS_LIST_BEGIN,)) + path)
        entries: list[tuple[str, int, bool]] = []
        try:
            while True:
                response = self.transact(bytes((CMD_FS_LIST_NEXT,)))
                if response == b"\x00":
                    return entries
                if len(response) < 6 or response[0] not in (1, 2) or len(response) != 6 + response[5]:
                    raise RuntimeError("Invalid directory entry from the BL616.")
                entries.append((response[6:].decode("ascii"),
                                int.from_bytes(response[1:5], "big"), response[0] == 2))
        except Exception:
            try:
                self.filesystem_cancel()
            except Exception:
                pass
            raise

    def filesystem_mkdir(self, remote_path: str) -> None:
        path = remote_path_bytes(remote_path)
        self.filesystem_info()
        self.transact(bytes((CMD_FS_MKDIR,)) + path)

    def filesystem_delete(self, remote_path: str) -> None:
        path = remote_path_bytes(remote_path)
        self.filesystem_info()
        self.transact(bytes((CMD_FS_DELETE,)) + path)

    def filesystem_crc32(self, remote_path: str, card: bool = False) -> tuple[int, int]:
        path = (b"/" if card else b"") + remote_path_bytes(remote_path)
        response = self.transact(bytes((CMD_FS_GET_BEGIN,)) + path)
        if len(response) != 4:
            raise RuntimeError("Invalid file verification response.")
        size = int.from_bytes(response, "big")
        received = checksum = 0
        try:
            while received < size:
                wanted = min(240, size - received)
                response = self.transact(bytes((CMD_FS_GET_DATA,)) + received.to_bytes(4, "big")
                                         + bytes((wanted,)))
                if not response or response[0] != len(response) - 1 or not 0 < len(response) - 1 <= wanted:
                    raise RuntimeError("Invalid file verification data.")
                checksum = zlib.crc32(response[1:], checksum)
                received += len(response) - 1
            self.transact(bytes((CMD_FS_GET_END,)))
        except Exception:
            try:
                self.filesystem_cancel()
            except Exception:
                pass
            raise
        return size, checksum & 0xFFFFFFFF

    def filesystem_put(self, source: Path, remote_path: str, card: bool = False) -> None:
        """Copy a file to NanoQL/Drive1/remote_path, or with card to /remote_path
        (missing folders are made, a file of the same name is replaced)."""
        source = source.expanduser().resolve()
        if not source.is_file():
            raise FileNotFoundError(tr("File not found: {name}", name=source))
        path = remote_path_bytes(remote_path)
        size = source.stat().st_size
        checksum = file_crc32(source)
        self.filesystem_info()
        if card and not self.fs_capabilities & FS_CARD_UPLOAD:
            raise RuntimeError(tr("This BL616 firmware only writes inside NanoQL/Drive1: update it with "
                                  "NanoLynx Assistant, BL616 tab (NanoQL v0.3.10 or later)."))
        location = "/" + path.decode("ascii") if card else "NanoQL/Drive1/" + path.decode("ascii")
        if card:
            path = b"/" + path
        normal_timeout = self.serial.timeout
        # Some cards pause for seconds while they erase a flash block.
        self.serial.timeout = max(float(normal_timeout or 0), 15.0)
        try:
            print(tr("Sending {name} to {path} ({size} bytes)...", name=source.name, path=location, size=size),
                  flush=True)
            self.transact(bytes((CMD_FS_PUT_BEGIN,)) + size.to_bytes(4, "big")
                          + checksum.to_bytes(4, "big") + path)
            sent = 0
            verification = None
            try:
                with source.open("rb") as stream:
                    while True:
                        block = stream.read(240)
                        if not block:
                            break
                        response = self.transact(bytes((CMD_FS_PUT_DATA,)) + sent.to_bytes(4, "big") + block)
                        if len(response) not in (4, 12):
                            raise RuntimeError("Invalid data acknowledgement from the BL616.")
                        sent += len(block)
                        if int.from_bytes(response[:4], "big") != sent:
                            raise RuntimeError("The BL616 acknowledged a wrong offset.")
                        if len(response) == 12:
                            verification = response[4:]
                        print(f"\r{tr('microSD upload')}: {100 if size == 0 else sent * 100 // size:3d}%",
                              end="", flush=True)
                print(flush=True)
                self.serial.timeout = max(self.serial.timeout, 30.0)
                if verification is not None:
                    response = verification
                else:
                    try:
                        response = self.transact(bytes((CMD_FS_PUT_COMMIT,)))
                    except RuntimeError as first_error:
                        if not is_link_response_error(first_error):
                            raise
                        time.sleep(0.25)
                        try:
                            response = self.transact(bytes((CMD_FS_PUT_COMMIT,)))
                        except RuntimeError:
                            remote_size, remote_crc = self.filesystem_crc32(remote_path, card)
                            if (remote_size, remote_crc) != (size, checksum):
                                raise first_error
                            response = remote_size.to_bytes(4, "big") + remote_crc.to_bytes(4, "big")
                deadline = time.monotonic() + SD_COMMIT_STALL_TIMEOUT
                previous = None
                while len(response) == 2 and response[0] == 0xFE:
                    if response[1] != previous:
                        previous = response[1]
                        deadline = time.monotonic() + SD_COMMIT_STALL_TIMEOUT
                    elif time.monotonic() >= deadline:
                        raise TimeoutError(tr("The microSD did not finish writing the file."))
                    response = self.transact(bytes((CMD_FS_PUT_COMMIT,)))
                if len(response) != 8:
                    raise RuntimeError("Invalid upload verification response.")
                if (int.from_bytes(response[:4], "big"), int.from_bytes(response[4:], "big")) != (size, checksum):
                    raise RuntimeError(tr("The file on the microSD has a different size or CRC32."))
                print(tr("Size and CRC32 verified."), flush=True)
            except Exception:
                try:
                    self.filesystem_cancel()
                except Exception:
                    pass
                raise
        finally:
            self.serial.timeout = normal_timeout

    # --- FPGA -----------------------------------------------------------------

    def fpga_flash_diagnostic(self) -> str:
        response = self.transact(bytes((CMD_FPGA_FLASH_DIAGNOSTIC,)))
        if len(response) != 9 or response[0] != 0:
            return "diagnostic response is incomplete"
        return (f"stage {response[1]}, address 0x{int.from_bytes(response[5:9], 'big'):06x}, "
                f"status 0x{response[2]:02x}, expected 0x{response[3]:02x}, actual 0x{response[4]:02x}")

    def program_fpga(self, bitstream: bytes, gowin_checksum: int) -> None:
        checksum = zlib.crc32(bitstream) & 0xFFFFFFFF
        previous_timeout = self.serial.timeout
        try:
            self.transact(bytes((CMD_FPGA_BEGIN,)) + struct.pack(">III", len(bitstream), checksum, gowin_checksum))
            sent = 0
            for offset in range(0, len(bitstream), MAX_LINK_PAYLOAD - 1):
                block = bitstream[offset:offset + MAX_LINK_PAYLOAD - 1]
                self.transact(bytes((CMD_FPGA_DATA,)) + block)
                sent += len(block)
                print(f"\r{tr('FPGA transfer')}: {sent * 100 // len(bitstream):3d}%", end="", flush=True)
            print(flush=True)
            self.serial.timeout = 120
            try:
                self.transact(bytes((CMD_FPGA_PROGRAM,)))
            except RuntimeError as error:
                try:
                    response = self.transact(bytes((CMD_FPGA_JTAG_DIAGNOSTIC,)))
                except RuntimeError:
                    raise error
                if len(response) == 5 and response[0] == 0:
                    raise RuntimeError(
                        f"{error} Gowin status register: 0x{int.from_bytes(response[1:5], 'big'):08x}."
                    ) from error
                raise
        finally:
            try:
                self.serial.timeout = previous_timeout
            except (serial.SerialException, PermissionError, OSError):
                pass

    def program_fpga_flash(self, bitstream: bytes) -> None:
        checksum = zlib.crc32(bitstream) & 0xFFFFFFFF
        previous_timeout = self.serial.timeout
        try:
            self.serial.timeout = 15
            response = self.transact(bytes((CMD_FPGA_FLASH_BEGIN,)) + struct.pack(">II", len(bitstream), checksum))
            if len(response) != 5 or response[0] != 0:
                raise RuntimeError("Incomplete FPGA Flash initialization response.")
            print(tr("FPGA configuration Flash: JEDEC 0x{jedec:06x}.", jedec=int.from_bytes(response[1:4], "big")), flush=True)
            sent = 0
            for offset in range(0, len(bitstream), MAX_LINK_PAYLOAD - 1):
                block = bitstream[offset:offset + MAX_LINK_PAYLOAD - 1]
                try:
                    self.transact(bytes((CMD_FPGA_DATA,)) + block)
                except RuntimeError as error:
                    raise RuntimeError(tr("{error} Flash diagnostic: {detail}.", error=error,
                                          detail=self.fpga_flash_diagnostic())) from error
                sent += len(block)
                print(f"\r{tr('Programming and verifying FPGA Flash')}: {sent * 100 // len(bitstream):3d}%",
                      end="", flush=True)
            print(flush=True)
            self.serial.timeout = 30
            try:
                self.transact(bytes((CMD_FPGA_FLASH_PROGRAM,)))
            except RuntimeError as error:
                raise RuntimeError(tr("{error} Flash diagnostic: {detail}.", error=error,
                                          detail=self.fpga_flash_diagnostic())) from error
        finally:
            try:
                self.serial.timeout = previous_timeout
            except (serial.SerialException, PermissionError, OSError):
                pass


def _validate_gowin_binary(data: bytes, source: Path) -> None:
    if data.startswith(b"BFNP"):
        raise ValueError(tr("{name} is a BL616 firmware, not an FPGA bitstream.", name=source.name))
    if not GOWIN_BITSTREAM_MIN_SIZE <= len(data) <= GOWIN_BITSTREAM_MAX_SIZE:
        raise ValueError(tr("{name} is not a Tang Nano 20K bitstream (size {size}).", name=source.name, size=len(data)))
    if not data.startswith(GOWIN_PREAMBLE):
        raise ValueError(tr("{name} is not a Gowin bitstream (no preamble).", name=source.name))
    if data[30:32] != GOWIN_GW2AR18_DEVICE_ID:
        raise ValueError(tr("{name} is not for the Tang Nano 20K's GW2AR-18.", name=source.name))


def load_gowin_bitstream(source: Path) -> tuple[bytes, int | None]:
    """Data and Gowin checksum of a .fs (or of a .bin beside its .fs)."""
    source = source.expanduser().resolve()
    if not source.is_file():
        raise FileNotFoundError(tr("File not found: {name}", name=source))
    fs_path = source if source.suffix.lower() == ".fs" else source.with_suffix(".fs")
    checksum = None
    if fs_path.is_file():
        text = fs_path.read_text(encoding="ascii")
        if "//Device: GW2AR-18" not in text:
            raise ValueError(tr("{name} is not a Tang Nano 20K Gowin .fs file.", name=fs_path.name))
        match = re.search(r"^//CheckSum:\s*0x([0-9a-fA-F]+)\s*$", text, re.MULTILINE)
        if match is None:
            raise ValueError(tr("No Gowin CheckSum in {name}.", name=fs_path.name))
        checksum = int(match.group(1), 16)
    if source.suffix.lower() == ".fs":
        bits = "".join(line.strip() for line in text.splitlines()
                       if line.strip() and not line.strip().startswith("//"))
        if not bits or len(bits) % 8 or set(bits) - {"0", "1"}:
            raise ValueError(tr("The bitstream data in {name} is damaged.", name=source.name))
        data = int(bits, 2).to_bytes(len(bits) // 8, "big")
    else:
        data = source.read_bytes()
    _validate_gowin_binary(data, source)
    return data, checksum


# --- keyboard: host layout ----------------------------------------------------

MOD_LCTRL, MOD_LSHIFT, MOD_LALT, MOD_RCTRL, MOD_RSHIFT, MOD_RALT = 0x68, 0x69, 0x6A, 0x6C, 0x6D, 0x6E
MODIFIERS = {MOD_LCTRL, MOD_LSHIFT, MOD_LALT, MOD_RCTRL, MOD_RSHIFT, MOD_RALT}
CAPS_LOCK, F6, F11, F12 = 0x39, 0x3F, 0x44, 0x45
NUMBER_ROW = range(0x1E, 0x28)

# Keys passed as they are, never as a character: Return, Escape, Backspace,
# Tab, Caps Lock, F1-F12, Home/PgUp/Delete/End/PgDn, the arrows, keypad Enter.
SPECIAL_USAGES = {0x28, 0x29, 0x2A, 0x2B, 0x39, *range(0x3A, 0x46), *range(0x4A, 0x53), 0x58}

# The US QWERTY key and Shift typing each ASCII sign, as NanoQL Link sends
# them; NanoLynx decodes this pair into the Lynx key giving the character.
US_KEYS = {
    "1": (0x1E, False), "2": (0x1F, False), "3": (0x20, False), "4": (0x21, False),
    "5": (0x22, False), "6": (0x23, False), "7": (0x24, False), "8": (0x25, False),
    "9": (0x26, False), "0": (0x27, False), " ": (0x2C, False),
    "-": (0x2D, False), "_": (0x2D, True), "=": (0x2E, False), "+": (0x2E, True),
    "[": (0x2F, False), "]": (0x30, False), ";": (0x33, False), ":": (0x33, True),
    "'": (0x34, False), '"': (0x34, True), "`": (0x35, False), ",": (0x36, False),
    "<": (0x36, True), ".": (0x37, False), ">": (0x37, True), "/": (0x38, False),
    "?": (0x38, True), "!": (0x1E, True), "@": (0x1F, True), "#": (0x20, True),
    "$": (0x21, True), "%": (0x22, True), "^": (0x23, True), "&": (0x24, True),
    "*": (0x25, True), "(": (0x26, True), ")": (0x27, True),
}
LYNX_SIGNS = set("1234567890 -_=+[];:'\",<.>/?!@#$%^&*()`")

# Keys by position (--positional, for games): the Lynx key at the same place
# as each key of a US QWERTY keyboard (the position() table of
# src/companion/lynx_companion_hid.sv), and what it types alone and with the
# Lynx's Shift. NanoLynx decodes NanoQL Link's keys as characters, so each
# one is sent as the US key and Shift of that character (US_KEYS), which
# gives back exactly this Lynx key and Shift. The Lynx's ] has no Shift
# character in that decoding: Shift+] gives nothing. Letters, space and the
# other keys already go by position and are sent as they are.
LYNX_POSITIONS = {
    0x1E: "1!", 0x1F: "2\"", 0x20: "3#", 0x21: "4$", 0x22: "5%", 0x23: "6&",
    0x24: "7'", 0x25: "8(", 0x26: "9)", 0x27: "0_", 0x2D: "-=", 0x2E: "@`",
    0x2F: "[^", 0x30: "]", 0x33: ";+", 0x34: ":*", 0x36: ",<", 0x37: ".>", 0x38: "/?",
}
LETTERS = range(0x04, 0x1E)
KEYPAD = {*range(0x54, 0x58), *range(0x59, 0x64), 0x67}

# (Shift, AltGr/Option) -> character, for one physical key
CharTable = dict[int, dict[tuple[bool, bool], str]]

MAC_VK_TO_HID = {
    0: 0x04, 1: 0x16, 2: 0x07, 3: 0x09, 4: 0x0B, 5: 0x0A, 6: 0x1D, 7: 0x1B,
    8: 0x06, 9: 0x19, 10: 0x64, 11: 0x05, 12: 0x14, 13: 0x1A, 14: 0x08, 15: 0x15,
    16: 0x1C, 17: 0x17, 18: 0x1E, 19: 0x1F, 20: 0x20, 21: 0x21, 22: 0x23, 23: 0x22,
    24: 0x2E, 25: 0x26, 26: 0x24, 27: 0x2D, 28: 0x25, 29: 0x27, 30: 0x30, 31: 0x12,
    32: 0x18, 33: 0x2F, 34: 0x0C, 35: 0x13, 36: 0x28, 37: 0x0F, 38: 0x0D, 39: 0x34,
    40: 0x0E, 41: 0x33, 42: 0x31, 43: 0x36, 44: 0x38, 45: 0x11, 46: 0x10, 47: 0x37,
    48: 0x2B, 49: 0x2C, 50: 0x35, 51: 0x2A, 53: 0x29,
    56: MOD_LSHIFT, 57: CAPS_LOCK, 58: MOD_LALT, 59: MOD_LCTRL,
    60: MOD_RSHIFT, 61: MOD_RALT, 62: MOD_RCTRL,
    65: 0x63, 67: 0x55, 69: 0x57, 75: 0x54, 76: 0x58, 78: 0x56, 81: 0x67,
    82: 0x62, 83: 0x59, 84: 0x5A, 85: 0x5B, 86: 0x5C, 87: 0x5D, 88: 0x5E, 89: 0x5F,
    91: 0x60, 92: 0x61,
    96: 0x3E, 97: 0x3F, 98: 0x40, 99: 0x3C, 100: 0x41, 101: 0x42, 103: 0x44,
    109: 0x43, 111: 0x45, 115: 0x4A, 116: 0x4B, 117: 0x4C, 118: 0x3D, 119: 0x4D,
    120: 0x3B, 121: 0x4E, 122: 0x3A, 123: 0x50, 124: 0x4F, 125: 0x51, 126: 0x52,
}

SCAN_TO_HID = {
    0x01: 0x29, 0x02: 0x1E, 0x03: 0x1F, 0x04: 0x20, 0x05: 0x21, 0x06: 0x22,
    0x07: 0x23, 0x08: 0x24, 0x09: 0x25, 0x0A: 0x26, 0x0B: 0x27, 0x0C: 0x2D,
    0x0D: 0x2E, 0x0E: 0x2A, 0x0F: 0x2B, 0x10: 0x14, 0x11: 0x1A, 0x12: 0x08,
    0x13: 0x15, 0x14: 0x17, 0x15: 0x1C, 0x16: 0x18, 0x17: 0x0C, 0x18: 0x12,
    0x19: 0x13, 0x1A: 0x2F, 0x1B: 0x30, 0x1C: 0x28, 0x1E: 0x04, 0x1F: 0x16,
    0x20: 0x07, 0x21: 0x09, 0x22: 0x0A, 0x23: 0x0B, 0x24: 0x0D, 0x25: 0x0E,
    0x26: 0x0F, 0x27: 0x33, 0x28: 0x34, 0x29: 0x35, 0x2B: 0x31, 0x2C: 0x1D,
    0x2D: 0x1B, 0x2E: 0x06, 0x2F: 0x19, 0x30: 0x05, 0x31: 0x11, 0x32: 0x10,
    0x33: 0x36, 0x34: 0x37, 0x35: 0x38, 0x39: 0x2C, 0x56: 0x64,
}


def _printable(text: str) -> str:
    return text if len(text) == 1 and text.isprintable() else ""


def mac_char_table() -> CharTable:
    """Characters of every physical key in the current macOS layout."""
    carbon = ctypes.cdll.LoadLibrary("/System/Library/Frameworks/Carbon.framework/Carbon")
    core = ctypes.cdll.LoadLibrary("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
    carbon.TISCopyCurrentKeyboardLayoutInputSource.restype = ctypes.c_void_p
    carbon.TISCopyCurrentASCIICapableKeyboardLayoutInputSource.restype = ctypes.c_void_p
    carbon.TISGetInputSourceProperty.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    carbon.TISGetInputSourceProperty.restype = ctypes.c_void_p
    carbon.LMGetKbdType.restype = ctypes.c_uint8
    core.CFDataGetBytePtr.argtypes = [ctypes.c_void_p]
    core.CFDataGetBytePtr.restype = ctypes.c_void_p
    core.CFRelease.argtypes = [ctypes.c_void_p]
    carbon.UCKeyTranslate.argtypes = [
        ctypes.c_void_p, ctypes.c_uint16, ctypes.c_uint16, ctypes.c_uint32, ctypes.c_uint32,
        ctypes.c_uint32, ctypes.POINTER(ctypes.c_uint32), ctypes.c_ulong,
        ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_uint16),
    ]
    layout_key = ctypes.c_void_p.in_dll(carbon, "kTISPropertyUnicodeKeyLayoutData")
    source = carbon.TISCopyCurrentKeyboardLayoutInputSource()
    data = carbon.TISGetInputSourceProperty(source, layout_key) if source else None
    if not data:
        if source:
            core.CFRelease(source)
        source = carbon.TISCopyCurrentASCIICapableKeyboardLayoutInputSource()
        data = carbon.TISGetInputSourceProperty(source, layout_key)
    if not data:
        raise RuntimeError(tr("macOS did not give the keyboard layout."))
    layout = core.CFDataGetBytePtr(data)
    keyboard_type = carbon.LMGetKbdType()
    table: CharTable = {}
    try:
        for vk, usage in MAC_VK_TO_HID.items():
            chars = {}
            for shift in (False, True):
                for option in (False, True):
                    # Carbon modifier bits >> 8: Shift 0x02, Option 0x08.
                    state = (0x02 if shift else 0) | (0x08 if option else 0)
                    dead = ctypes.c_uint32(0)
                    length = ctypes.c_ulong(0)
                    buffer = (ctypes.c_uint16 * 4)()
                    status = carbon.UCKeyTranslate(layout, vk, 0, state, keyboard_type, 1,
                                                   ctypes.byref(dead), 4, ctypes.byref(length), buffer)
                    text = "" if status else "".join(chr(buffer[i]) for i in range(length.value))
                    chars[(shift, option)] = _printable(text)
            table[usage] = chars
    finally:
        core.CFRelease(source)
    return table


def _windows_user32():
    user32 = ctypes.windll.user32
    user32.GetForegroundWindow.restype = ctypes.c_void_p
    user32.GetWindowThreadProcessId.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    user32.GetWindowThreadProcessId.restype = ctypes.c_uint
    user32.GetKeyboardLayout.argtypes = [ctypes.c_uint]
    user32.GetKeyboardLayout.restype = ctypes.c_void_p
    user32.MapVirtualKeyExW.argtypes = [ctypes.c_uint, ctypes.c_uint, ctypes.c_void_p]
    user32.MapVirtualKeyExW.restype = ctypes.c_uint
    user32.ToUnicodeEx.argtypes = [
        ctypes.c_uint, ctypes.c_uint, ctypes.POINTER(ctypes.c_ubyte), ctypes.c_wchar_p,
        ctypes.c_int, ctypes.c_uint, ctypes.c_void_p,
    ]
    user32.ToUnicodeEx.restype = ctypes.c_int
    return user32


def windows_keymap() -> tuple[dict[int, int], CharTable]:
    """Windows virtual keys -> USB usages, and the characters of each key."""
    user32 = _windows_user32()
    window = user32.GetForegroundWindow()
    thread = user32.GetWindowThreadProcessId(window, None) if window else 0
    layout = user32.GetKeyboardLayout(thread)
    keymap = {0xA2: MOD_LCTRL, 0xA0: MOD_LSHIFT, 0xA4: MOD_LALT,
              0xA3: MOD_RCTRL, 0xA1: MOD_RSHIFT, 0xA5: MOD_RALT}
    printable_vks = (list(range(0x30, 0x3A)) + list(range(0x41, 0x5B)) +
                     [0x08, 0x09, 0x0D, 0x1B, 0x20, 0x14,
                      0xBA, 0xBB, 0xBC, 0xBD, 0xBE, 0xBF, 0xC0, 0xDB, 0xDC, 0xDD, 0xDE, 0xDF, 0xE2])
    table: CharTable = {}
    for vk in printable_vks:
        scan = user32.MapVirtualKeyExW(vk, 0, layout) & 0xFF
        usage = SCAN_TO_HID.get(scan)
        if usage is None:
            continue
        keymap[vk] = usage
        chars = {}
        for shift in (False, True):
            for altgr in (False, True):
                state = (ctypes.c_ubyte * 256)()
                if shift:
                    state[0x10] = state[0xA0] = 0x80
                if altgr:
                    state[0x11] = state[0x12] = state[0xA2] = state[0xA5] = 0x80
                output = ctypes.create_unicode_buffer(8)
                # Flag 4: leave the keyboard's dead-key state alone. A dead key
                # returns -1 with its own character, which is what is wanted.
                count = user32.ToUnicodeEx(vk, scan, state, output, len(output), 0x04, layout)
                chars[(shift, altgr)] = _printable(output[0]) if count != 0 else ""
        table[usage] = chars
    keymap[0x14] = CAPS_LOCK
    keymap.update({
        0x24: 0x4A, 0x21: 0x4B, 0x2E: 0x4C, 0x23: 0x4D, 0x22: 0x4E,
        0x27: 0x4F, 0x25: 0x50, 0x28: 0x51, 0x26: 0x52,
        0x60: 0x62, 0x61: 0x59, 0x62: 0x5A, 0x63: 0x5B, 0x64: 0x5C, 0x65: 0x5D,
        0x66: 0x5E, 0x67: 0x5F, 0x68: 0x60, 0x69: 0x61,
        0x6A: 0x55, 0x6B: 0x57, 0x6D: 0x56, 0x6E: 0x63, 0x6F: 0x54,
    })
    for vk in range(0x70, 0x7C):
        keymap[vk] = 0x3A + vk - 0x70
    keypad = {0x62: "0", 0x59: "1", 0x5A: "2", 0x5B: "3", 0x5C: "4", 0x5D: "5", 0x5E: "6",
              0x5F: "7", 0x60: "8", 0x61: "9", 0x55: "*", 0x57: "+", 0x56: "-", 0x63: ".", 0x54: "/"}
    for usage, char in keypad.items():
        table[usage] = {(s, a): char for s in (False, True) for a in (False, True)}
    return keymap, table


# --- keyboard: what each key sends ------------------------------------------------

class Binding:
    """USB usages to hold for one physical key. A translated binding carries
    its own Shift; the host's modifiers then stay away from the Lynx."""

    def __init__(self, usages: set[int], translated: bool, text: str):
        self.usages = usages
        self.translated = translated
        self.text = text


def bind_key(usage: int, chars: CharTable, shift: bool, altgr: bool, ctrl: bool,
             digits_first: bool = True, capitals_first: bool = True) -> Binding | None:
    if usage in SPECIAL_USAGES or usage not in chars:
        return Binding({usage}, False, tr("key 0x{usage:02x}", usage=usage))
    table = chars[usage]
    base = table.get((False, False), "")
    if not altgr and len(base) == 1 and "a" <= base.lower() <= "z":
        # A Lynx letter: no Shift is the capital, Shift the small letter. With
        # capitals_first off, the other way round, as on this computer.
        letter = 0x04 + ord(base.lower()) - ord("a")
        if ctrl:
            return Binding({letter}, False, f"Ctrl+{base.upper()}")
        small = shift == capitals_first
        return Binding({letter, MOD_LSHIFT} if small else {letter}, True,
                       base.lower() if small else base.upper())
    if altgr:
        char = table.get((shift, True), "")
    else:
        plain, shifted = base, table.get((True, False), "")
        if digits_first and usage in NUMBER_ROW and shifted.isdigit() and not plain.isdigit():
            plain, shifted = shifted, plain         # the digit without Shift, as on the Lynx
        char, other = (shifted, plain) if shift else (plain, shifted)
        if char not in LYNX_SIGNS and char != " ":
            # A character the Lynx lacks (é, è, ç, à, ù, §, £, ¨...) gives the
            # key's other one: é/2 always types 2, ù/% types %.
            char = other
    if char == " ":
        return Binding({0x2C}, False, tr("space"))
    if char not in LYNX_SIGNS:
        return None
    us_usage, us_shift = US_KEYS[char]
    return Binding({us_usage, MOD_LSHIFT} if us_shift else {us_usage}, True, char)


def bind_position(usage: int, shift: bool, ctrl: bool) -> Binding | None:
    """Keys by position: the Lynx key at the same place on a QWERTY keyboard,
    whatever this computer's layout; Shift and Ctrl pass as the Lynx's own."""
    if usage in LETTERS:
        letter = chr(ord("A") + usage - 0x04)
        return Binding({usage}, False, f"Ctrl+{letter}" if ctrl else letter.lower() if shift else letter)
    if usage in SPECIAL_USAGES or usage in KEYPAD or usage == 0x2C or (ctrl and usage in LYNX_POSITIONS):
        # Ctrl held: NanoLynx takes the key by position, with the Shift as it is.
        return Binding({usage}, False, tr("space") if usage == 0x2C else tr("key 0x{usage:02x}", usage=usage))
    signs = LYNX_POSITIONS.get(usage, "")
    char = signs[1:2] if shift else signs[:1]
    if not char:
        return None                     # no Lynx key there (` \ and the ISO key)
    us_usage, us_shift = US_KEYS[char]
    return Binding({us_usage, MOD_LSHIFT} if us_shift else {us_usage}, True, char)


class KeyboardEngine:
    """Physical key events -> Lynx key events, NanoQL Link's way: a modifier
    reaches the Lynx 12 ms before its key, and a key stays down at least
    85 ms (the ROM needs about 10 ms to see it)."""

    MINIMUM_HOLD = 0.085

    def __init__(self, link, chars: CharTable, digits_first: bool = True,
                 option_file: Path | None = None, capitals_first: bool = True,
                 positional: bool = False, screenshot_folder: Path | None = None,
                 effects: bool = True):
        self.link = link
        self.screenshot_folder = screenshot_folder or SCREENSHOT_FOLDER
        self.effects = effects                  # the menu's scanlines and smoothing in the screenshots
        self.chars = chars
        self.digits_first = digits_first
        self.capitals_first = capitals_first
        self.positional = positional
        # NanoLynx Assistant rewrites this file when an option changes: it is
        # read again while the keyboard runs, so the change applies at once.
        self.option_file = option_file
        self.option_stamp = None
        self.option_checked = float("-inf")
        self.read_options()
        self.modifiers: set[int] = set()
        self.active: dict[int, tuple[Binding, float]] = {}
        self.pending: dict[int, float] = {}
        self.remote: set[int] = set()

    def press(self, usage: int) -> None:
        if usage in MODIFIERS:
            self.modifiers.add(usage)
        else:
            self.pending.pop(usage, None)
            if usage in self.active:
                return                                  # auto-repeat
            shift = bool(self.modifiers & {MOD_LSHIFT, MOD_RSHIFT})
            altgr = MOD_RALT in self.modifiers or (
                sys.platform == "darwin" and MOD_LALT in self.modifiers)
            ctrl = bool(self.modifiers & {MOD_LCTRL, MOD_RCTRL}) and not (
                os.name == "nt" and MOD_RALT in self.modifiers)
            if self.positional:
                binding = bind_position(usage, shift, ctrl)
            else:
                binding = bind_key(usage, self.chars, shift, altgr, ctrl, self.digits_first,
                                   self.capitals_first)
            if binding is None:
                return
            self.active[usage] = (binding, time.monotonic())
        self.reconcile()

    def release(self, usage: int) -> None:
        if usage in MODIFIERS:
            self.modifiers.discard(usage)
        elif usage in self.active:
            deadline = self.active[usage][1] + self.MINIMUM_HOLD
            if deadline > time.monotonic():
                self.pending[usage] = deadline
                return
            del self.active[usage]
        self.reconcile()

    def tap(self, usage: int) -> None:
        """A key whose release the host does not report (macOS Caps Lock)."""
        self.active[usage] = (Binding({usage}, False, ""), time.monotonic())
        self.pending[usage] = time.monotonic() + self.MINIMUM_HOLD
        self.reconcile()

    def read_options(self) -> None:
        if self.option_file is None:
            return
        self.option_checked = time.monotonic()
        try:
            stamp = self.option_file.stat().st_mtime_ns
            if stamp == self.option_stamp:
                return
            options = json.loads(self.option_file.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return
        self.option_stamp = stamp
        digits_first = bool(options.get("digits_first", self.digits_first))
        if digits_first != self.digits_first:
            self.digits_first = digits_first
            print(tr("Number row: digits without Shift.") if digits_first
                  else tr("Number row: as on this computer."), flush=True)
        capitals_first = bool(options.get("capitals_first", self.capitals_first))
        if capitals_first != self.capitals_first:
            self.capitals_first = capitals_first
            print(tr("Letters: capitals without Shift.") if capitals_first
                  else tr("Letters: small letters without Shift."), flush=True)
        positional = bool(options.get("positional", self.positional))
        if positional != self.positional:
            self.positional = positional
            print(tr("Keys by position, no translation.") if positional
                  else tr("Keys translated by this computer's layout."), flush=True)

        folder = options.get("screenshot_folder")
        if isinstance(folder, str) and folder.strip():
            self.screenshot_folder = Path(folder.strip())
        self.effects = bool(options.get("screenshot_effects", self.effects))

    def screenshot(self) -> None:
        """F11, never sent to the Lynx: its screen in a PNG file. The keyboard waits meanwhile."""
        try:
            self.release_all()                  # no key stays down on the paused Lynx
            self.read_options()
            print(tr("F11: screenshot, the Lynx and the keyboard wait..."), flush=True)
            save_screenshot(self.link, self.screenshot_folder, effects=self.effects)
        except (OSError, RuntimeError, ValueError) as error:
            print("\n" + tr("Screenshot failed: {error}", error=error), flush=True)

    def service(self) -> None:
        if self.option_file is not None and time.monotonic() - self.option_checked > 0.2:
            self.read_options()
        now = time.monotonic()
        due = [usage for usage, deadline in self.pending.items() if deadline <= now]
        for usage in due:
            del self.pending[usage]
            self.active.pop(usage, None)
        if due:
            self.reconcile()

    def reconcile(self) -> None:
        desired: set[int] = set()
        translated = False
        for binding, _ in self.active.values():
            desired |= binding.usages
            translated |= binding.translated
        if not translated:
            desired |= self.modifiers
        releases, presses = self.remote - desired, desired - self.remote
        for usage in sorted(releases - MODIFIERS):
            self.link.key_event(usage, False)
        if releases - MODIFIERS and releases & MODIFIERS:
            time.sleep(0.005)
        for usage in sorted(releases & MODIFIERS):
            self.link.key_event(usage, False)
        # The Lynx must see Shift change before the key: the ROM reads them on
        # different rows of the matrix.
        if releases & MODIFIERS and presses - MODIFIERS:
            time.sleep(0.012)
        for usage in sorted(presses & MODIFIERS):
            self.link.key_event(usage, True)
        if presses & MODIFIERS and presses - MODIFIERS:
            time.sleep(0.012)
        for usage in sorted(presses - MODIFIERS):
            self.link.key_event(usage, True)
        self.remote = desired

    def release_all(self) -> None:
        self.active.clear()
        self.pending.clear()
        self.modifiers.clear()
        for usage in sorted(self.remote):
            self.link.key_event(usage, False)
        self.remote = set()


def stop_requested(stop_file: Path | None) -> bool:
    return stop_file is not None and stop_file.exists()


def keyboard_banner(engine: KeyboardEngine) -> None:
    print(tr("NanoLynx keyboard active: F6 stops, F11 saves a screenshot, F12 opens the NanoLynx menu, "
             "F10 resets the Lynx."), flush=True)
    print(tr("Screenshot folder: {path}", path=engine.screenshot_folder), flush=True)


def interactive_keyboard_mac(link: NanoLynxLink, digits_first: bool, stop_file: Path | None,
                             option_file: Path | None = None, capitals_first: bool = True,
                             positional: bool = False, screenshot_folder: Path | None = None,
                             effects: bool = True) -> None:
    try:
        from pynput import keyboard
    except ImportError:
        install_python_packages("pynput")
        from pynput import keyboard
    try:
        from Quartz import AXIsProcessTrusted
        if not AXIsProcessTrusted():
            raise RuntimeError(tr(
                "macOS has not allowed keyboard monitoring. In System Settings > Privacy & Security, allow "
                "Terminal (or {python}) under Input Monitoring and Accessibility, then start again.",
                python=sys.executable))
    except ImportError:
        pass
    engine = KeyboardEngine(link, mac_char_table(), digits_first, option_file, capitals_first, positional,
                            screenshot_folder, effects)
    f11_down = False
    events: queue.Queue[tuple[bool, int]] = queue.Queue()

    def usage_of(key) -> int | None:
        value = getattr(key, "value", key)
        vk = getattr(value, "vk", None)
        return MAC_VK_TO_HID.get(vk) if isinstance(vk, int) else None

    def on_press(key):
        nonlocal f11_down
        usage = usage_of(key)
        if usage == F6:
            events.put((True, -1))
            return False
        if usage == F11:
            if not f11_down:                    # not again on auto-repeat
                f11_down = True
                events.put((True, F11))
            return
        if usage is not None:
            events.put((True, usage))

    def on_release(key):
        nonlocal f11_down
        usage = usage_of(key)
        if usage == F11:
            f11_down = False
        elif usage is not None and usage != F6:
            events.put((False, usage))

    keyboard_banner(engine)
    # The Quartz event tap keeps the keys away from the other applications.
    listener = keyboard.Listener(on_press=on_press, on_release=on_release, suppress=True)
    listener.start()
    try:
        while listener.is_alive() or not events.empty():
            if stop_requested(stop_file):
                break
            engine.service()
            try:
                pressed, usage = events.get(timeout=0.005)
            except queue.Empty:
                continue
            if usage == -1:
                break
            if usage == F11:
                engine.screenshot()
                stop = False                    # what was typed meanwhile is lost, except F6
                while not events.empty():
                    stop |= events.get_nowait()[1] == -1
                if stop:
                    break
            elif usage == CAPS_LOCK:
                engine.tap(CAPS_LOCK)       # macOS reports the lock's state, not the key
            elif pressed:
                engine.press(usage)
            else:
                engine.release(usage)
    finally:
        listener.stop()
        engine.release_all()


def interactive_keyboard_windows(link: NanoLynxLink, digits_first: bool, stop_file: Path | None,
                                 option_file: Path | None = None, capitals_first: bool = True,
                                 positional: bool = False, screenshot_folder: Path | None = None,
                                 effects: bool = True) -> None:
    import msvcrt
    keymap, chars = windows_keymap()
    f11 = next(vk for vk, usage in keymap.items() if usage == F11)
    del keymap[f11]                             # a screenshot, not a key of the Lynx
    engine = KeyboardEngine(link, chars, digits_first, option_file, capitals_first, positional,
                            screenshot_folder, effects)
    get_state = ctypes.windll.user32.GetAsyncKeyState
    down = {vk for vk in keymap if get_state(vk) & 0x8000}
    f11_down = bool(get_state(f11) & 0x8000)
    keyboard_banner(engine)
    try:
        while not stop_requested(stop_file):
            if get_state(0x75) & 0x8000:            # F6
                break
            f11_before, f11_down = f11_down, bool(get_state(f11) & 0x8000)
            if f11_down and not f11_before:
                engine.screenshot()
                down = {vk for vk in keymap if get_state(vk) & 0x8000}    # typed meanwhile: lost
                continue
            now_down = {vk for vk in keymap if get_state(vk) & 0x8000}
            for vk in sorted(down - now_down, key=lambda v: keymap[v] in MODIFIERS):
                engine.release(keymap[vk])
            for vk in sorted(now_down - down, key=lambda v: keymap[v] not in MODIFIERS):
                engine.press(keymap[vk])
            down = now_down
            engine.service()
            while msvcrt.kbhit():
                msvcrt.getwch()
            time.sleep(0.002)
    finally:
        engine.release_all()


def interactive_keyboard(link: NanoLynxLink, digits_first: bool, stop_file: Path | None,
                         option_file: Path | None = None, capitals_first: bool = True,
                         positional: bool = False, screenshot_folder: Path | None = None,
                         effects: bool = True) -> None:
    if os.name == "nt":
        interactive_keyboard_windows(link, digits_first, stop_file, option_file, capitals_first, positional,
                                     screenshot_folder, effects)
    elif sys.platform == "darwin":
        interactive_keyboard_mac(link, digits_first, stop_file, option_file, capitals_first, positional,
                                 screenshot_folder, effects)
    else:
        raise RuntimeError(tr("The remote keyboard supports macOS and Windows."))


def host_char_table() -> CharTable:
    if os.name == "nt":
        return windows_keymap()[1]
    if sys.platform == "darwin":
        return mac_char_table()
    raise RuntimeError(tr("The keyboard layout can be read on macOS and Windows."))


def print_keymap(digits_first: bool, capitals_first: bool = True, positional: bool = False) -> None:
    chars = host_char_table()
    names = {usage: chars[usage][(False, False)] for usage in chars}
    print(tr("key   alone  Shift  AltGr/Option  Shift+AltGr"))
    for usage in sorted(set(chars) - MODIFIERS):
        cells = []
        for shift, altgr in ((False, False), (True, False), (False, True), (True, True)):
            binding = (bind_position(usage, shift, False) if positional else
                       bind_key(usage, chars, shift, altgr, False, digits_first, capitals_first))
            cells.append("-" if binding is None else binding.text)
        print(f"{names[usage] or hex(usage):5s} {cells[0]:6s} {cells[1]:6s} {cells[2]:13s} {cells[3]}")


# --- command line -----------------------------------------------------------------

def main() -> int:
    parser = argparse.ArgumentParser(description="NanoLynx Link (NanoQL BL616 firmware)")
    parser.add_argument("--port", help="serial port (found automatically)")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("status", help="check the BL616 and its microSD")
    keyboard = commands.add_parser("keyboard", help="this computer's keyboard on the Lynx")
    keymap = commands.add_parser("keymap", help="what each key gives on the Lynx")
    for sub in (keyboard, keymap):
        sub.add_argument("--shifted-digits", action="store_true",
                         help="the number row as on this computer (digits with Shift if AZERTY)")
        sub.add_argument("--small-letters", action="store_true",
                         help="letters give small letters without Shift, capitals with Shift")
        sub.add_argument("--positional", action="store_true",
                         help="keys by position, no translation: the Lynx key at the same place on a "
                              "QWERTY keyboard, Shift as it is (for games)")
    keyboard.add_argument("--stop-file", type=Path, help="stop when this file appears")
    keyboard.add_argument("--option-file", type=Path,
                          help='JSON options read again while running: '
                               '{"digits_first": true, "capitals_first": true, "positional": false, '
                               '"screenshot_folder": "...", "screenshot_effects": true}')
    keyboard.add_argument("--screenshot-folder", type=Path, default=SCREENSHOT_FOLDER,
                          help="folder of the F11 screenshots (default: Pictures/NanoLynx)")
    screenshot = commands.add_parser("screenshot", help="save the Lynx screen as a PNG file")
    screenshot.add_argument("destination", type=Path, nargs="?", default=SCREENSHOT_FOLDER,
                            help="folder (default: Pictures/NanoLynx)")
    screenshot.add_argument("--native", action="store_true",
                            help="the Lynx's own pixels, 256 x 256 or 512 x 256, instead of the picture on HDMI")
    for sub in (keyboard, screenshot):
        sub.add_argument("--plain", action="store_true",
                         help="screenshots without the scanlines and smoothing chosen in the NanoLynx menu")
    sd_list = commands.add_parser("sd-list", help="list a folder of NanoQL/Drive1")
    sd_list.add_argument("path", nargs="?", default="")
    sd_list.add_argument("--json", action="store_true")
    sd_list.add_argument("--create", action="store_true", help="create the folder if missing")
    lynx_put = commands.add_parser("lynx-put", help="copy tapes to /Lynx/Tapes and disks to /Lynx/Disks")
    lynx_put.add_argument("sources", type=Path, nargs="+")
    sd_put = commands.add_parser("sd-put", help="copy a file into NanoQL/Drive1 (or --card-folder)")
    sd_put.add_argument("source", type=Path)
    sd_put.add_argument("destination", nargs="?", help="path in NanoQL/Drive1")
    sd_put.add_argument("--card-folder", help="folder from the card root instead, e.g. /Lynx/Tapes")
    sd_delete = commands.add_parser("sd-delete", help="delete a file of NanoQL/Drive1")
    sd_delete.add_argument("path")
    sd_mkdir = commands.add_parser("sd-mkdir", help="create a folder in NanoQL/Drive1")
    sd_mkdir.add_argument("path")
    fpga = commands.add_parser("fpga", help="load a bitstream into the FPGA (until power off)")
    fpga.add_argument("bitstream", type=Path)
    flash = commands.add_parser("fpga-flash", help="write a bitstream to the FPGA Flash")
    flash.add_argument("bitstream", type=Path)
    flash.add_argument("--yes", action="store_true", help="no confirmation question")
    args = parser.parse_args()

    if args.command == "keymap":
        print_keymap(not args.shifted_digits, not args.small_letters, args.positional)
        return 0
    if args.command == "fpga-flash" and not args.yes:
        if input(tr("Replace the bitstream in the FPGA Flash? [y/N] ")).strip().lower() not in ("y", "o", "yes", "oui"):
            return 1
    bitstream = None
    if args.command in ("fpga", "fpga-flash"):
        bitstream = load_gowin_bitstream(args.bitstream)

    link = NanoLynxLink(find_port(args.port))
    try:
        if args.command == "status":
            build = link.filesystem_info()
            print(tr("NanoQL Link on {port}: the BL616 firmware answers (build {build}).", port=link.port, build=build))
            entries = link.filesystem_list("")
            print(tr("microSD NanoQL/Drive1: {count} entries.", count=len(entries)))
            print(tr("Files can be sent to /Lynx on the card.") if link.fs_capabilities & FS_CARD_UPLOAD
                  else tr("This BL616 firmware only writes inside NanoQL/Drive1: update it with "
                          "NanoLynx Assistant, BL616 tab (NanoQL v0.3.10 or later)."))
        elif args.command == "keyboard":
            interactive_keyboard(link, not args.shifted_digits, args.stop_file, args.option_file,
                                 not args.small_letters, args.positional, args.screenshot_folder,
                                 not args.plain)
            print(tr("NanoLynx keyboard stopped."), flush=True)
        elif args.command == "screenshot":
            save_screenshot(link, args.destination, native=args.native, effects=not args.plain)
        elif args.command == "sd-list":
            if args.create and args.path:
                parent, _, name = args.path.replace("\\", "/").strip("/").rpartition("/")
                if not any(n.lower() == name.lower() and d for n, _, d in link.filesystem_list(parent)):
                    link.filesystem_mkdir(args.path)
            entries = link.filesystem_list(args.path)
            if args.json:
                print(json.dumps([{"name": n, "size": s, "dir": d} for n, s, d in entries]))
            else:
                for name, size, is_dir in sorted(entries, key=lambda e: (not e[2], e[0].lower())):
                    print(f"{'<DIR>' if is_dir else size:>10}  {name}")
        elif args.command == "lynx-put":
            for source in args.sources:
                folder = LYNX_FOLDERS.get(source.suffix.lower(), "Lynx")
                link.filesystem_put(source, f"{folder}/{source.name}", card=True)
        elif args.command == "sd-put" and args.card_folder is not None:
            if args.destination is not None:
                raise ValueError(tr("Give either a NanoQL/Drive1 path or --card-folder."))
            folder = args.card_folder.replace("\\", "/").strip("/")
            link.filesystem_put(args.source, f"{folder}/{args.source.name}" if folder else args.source.name,
                                card=True)
        elif args.command == "sd-put":
            if args.destination is None:
                raise ValueError(tr("A path inside NanoQL/Drive1 is required."))
            parts = args.destination.replace("\\", "/").strip("/").split("/")
            for depth in range(1, len(parts)):
                folder = "/".join(parts[:depth])
                if not any(n.lower() == parts[depth - 1].lower() and d
                           for n, _, d in link.filesystem_list("/".join(parts[:depth - 1]))):
                    link.filesystem_mkdir(folder)
            link.filesystem_put(args.source, args.destination)
        elif args.command == "sd-delete":
            link.filesystem_delete(args.path)
            print(tr("Deleted NanoQL/Drive1/{path}.", path=args.path))
        elif args.command == "sd-mkdir":
            link.filesystem_mkdir(args.path)
        elif args.command == "fpga":
            data, checksum = bitstream
            if checksum is None:
                raise ValueError(tr("Loading into the FPGA needs the .fs file (its Gowin checksum)."))
            print(tr("Sending {size} bytes to the FPGA...", size=len(data)), flush=True)
            link.program_fpga(data, checksum)
            print(tr("FPGA loaded: NanoLynx is starting (until power off)."))
        elif args.command == "fpga-flash":
            data, _ = bitstream
            print(tr("Writing the FPGA Flash: do not unplug the board."), flush=True)
            started = time.monotonic()
            link.program_fpga_flash(data)
            print(tr("FPGA Flash written and verified in {seconds:.0f} s. The board restarts; the serial port "
                     "disappearing is normal.", seconds=time.monotonic() - started))
    finally:
        link.close()
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        raise SystemExit(130)
    except (OSError, RuntimeError, TimeoutError, ValueError) as error:
        print(tr("Error: {error}", error=error), file=sys.stderr)
        raise SystemExit(1)
