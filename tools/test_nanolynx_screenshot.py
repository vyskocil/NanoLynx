#!/usr/bin/env python3
"""Checks the F11 screenshots of nanolynx_link.py without a board:
python3 tools/test_nanolynx_screenshot.py. sim/run_screenshot.sh checks them against the FPGA code."""

import contextlib
import ctypes
import io
import json
import re
import struct
import sys
import tempfile
import types
import unittest
import zlib
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nanolynx_link as nl  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
A, F6, F10, F11 = 0x04, nl.F6, 0x43, nl.F11
LYNX48 = nl.ScreenInfo(True, True, False, 32, 63, 3, 0)
LYNX128 = nl.ScreenInfo(True, True, True, 64, 63, 3, 0)


def colours(ra, ma):
    """Some { red, green, blue } bytes that depend on the address."""
    value = zlib.crc32(bytes((ra, ma >> 8, ma & 0xFF)))
    return bytes((value & 0xFF, value >> 8 & 0xFF, value >> 16 & 0xFF))


class FakeBoard(nl.NanoLynxLink):
    """NanoLynxLink with lynx_screenshot.sv at the other end, instead of a serial port."""

    def __init__(self, info=LYNX48, old=False, lose=(), stuck=False, broken=False):
        self.info, self.old, self.lose, self.stuck, self.broken = info, old, set(lose), stuck, broken
        self.held, self.block, self.reads = False, (0, 0, 0), 0
        self.log = []               # keys and commands, in order

    def key_event(self, usage, pressed):
        self.log.append(("+" if pressed else "-", usage))

    def transact(self, payload):
        if payload[0] == nl.CMD_SHOT_READ:
            self.reads += 1
            if self.broken and self.reads == 40:
                raise RuntimeError("no answer")
            if self.reads in self.lose:         # the request goes twice, the first answer is lost
                self.answer(payload)
        return self.answer(payload)

    def answer(self, payload):
        if self.old:
            return bytes(len(payload) + 1)
        command, i = payload[0], self.info
        if command == nl.CMD_SHOT_INFO:
            flags = self.held << 7 | (self.held and not self.stuck) << 6 | i.wide << 5 | i.smooth << 4 | i.scan3 << 3 | i.scan << 1 | i.m128
            return bytes((0, 0)) + b"LX1" + bytes((flags, i.r1, i.r6, i.r9, i.ma >> 8, i.ma & 0xFF))
        if command == nl.CMD_SHOT_READ:
            tag, ra, ma = self.block
            self.block = (payload[1], payload[2] >> 6, (payload[2] & 0x3F) << 8 | payload[3])
            return bytes((0, 0, tag)) + b"".join(colours(ra, (ma + n) & i.mask) for n in range(5))
        self.held = command == nl.CMD_SHOT_HOLD
        self.log.append("hold" if self.held else "end")
        return bytes(2)


def read_png(data):
    """(width, height), rows of RGB bytes; every CRC is checked."""
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    at, chunks = 8, {}
    while at < len(data):
        length, = struct.unpack_from(">I", data, at)
        kind, body = data[at + 4:at + 8], data[at + 8:at + 8 + length]
        assert struct.unpack_from(">I", data, at + 8 + length)[0] == zlib.crc32(kind + body)
        chunks[kind] = body
        at += length + 12
    width, height, *form = struct.unpack(">IIBBBBB", chunks[b"IHDR"])
    assert form == [8, 2, 0, 0, 0] and b"IEND" in chunks
    raw, stride = zlib.decompress(chunks[b"IDAT"]), width * 3 + 1
    assert len(raw) == stride * height and not any(raw[::stride])
    return (width, height), [raw[y * stride + 1:(y + 1) * stride] for y in range(height)]


def pixel(info, x, y):
    """The Lynx pixel, straight from the 6845 rules."""
    row, line = divmod(y, info.r9 + 1)
    if row >= info.r6 or x // 8 >= info.r1:
        return b"\0\0\0"
    red, green, blue = colours(line & 3, (info.ma + row * info.r1 + x // 8) & info.mask)
    return bytes(255 * (plane >> (7 - x % 8) & 1) for plane in (red, green, blue))


class Quiet(unittest.TestCase):
    def setUp(self):
        self.out = io.StringIO()
        self.enterContext(contextlib.redirect_stdout(self.out))
        self.enterContext(mock.patch.object(nl.time, "sleep", lambda seconds: None))
        self.folder = Path(self.enterContext(tempfile.TemporaryDirectory()))

    def picture(self, board, **options):
        return read_png(nl.save_screenshot(board, self.folder, **options).read_bytes())


class Picture(Quiet):
    def test_native_pixels(self):
        for info in (LYNX48, LYNX48._replace(ma=0x7D5), LYNX128, LYNX128._replace(ma=0xFC3, r6=50)):
            with self.subTest(info=info):
                size, rows = self.picture(FakeBoard(info), native=True)
                self.assertEqual(size, (info.columns * 8, 256))
                for y in range(256):
                    self.assertEqual(rows[y], b"".join(pixel(info, x, y) for x in range(size[0])))

    def test_as_on_hdmi_without_scanlines(self):
        for info in (LYNX48, LYNX128):
            size, rows = self.picture(FakeBoard(info))
            self.assertEqual(size, (864, 704))
            for x, y in ((0, 0), (3, 2), (4, 3), (431, 351), (863, 692), (863, 703)):
                self.assertEqual(rows[y][x * 3:x * 3 + 3], pixel(info, x * info.columns * 8 // 864, y * 256 // 704))

    def test_scanline_weights_are_those_of_the_fpga(self):
        source = (ROOT / "src" / "lynx_video_hdmi.sv").read_text(encoding="utf-8")
        table = re.findall(r"6'd(\d+): lw = \{9'd(\d+), 9'd(\d+)\}", source)
        self.assertEqual(len(table), 33)
        for index, *weights in table:
            scan, phase = divmod(int(index), 16)
            self.assertEqual(nl.scanline_weights(scan, phase), tuple(map(int, weights)), index)

    def test_scanlines_of_the_menu(self):
        white = {address: b"\xff\xff\xff" for address in LYNX48.addresses()}

        def column(**menu):
            size, rows = read_png(nl.lynx_screen_png(LYNX48._replace(**menu), white))
            return size, [row[0] for row in rows]
        self.assertEqual(column(scan3=True), column())                      # Off: the size does not count
        size, light = column(scan=3)
        self.assertEqual((size, light[:4]), ((864, 704), [141, 243, 97, 192]))    # phases 0, 4, 8, 1
        size, light = column(scan=2, scan3=True)
        self.assertEqual((size, light[:4]), ((944, 720), [192, 255, 128, 192]))
        self.assertEqual(min(light), 128)       # Lynx lines 5 to 244: not the last four, never lit

    def test_smoothing_of_the_menu(self):
        # one white character at the top left on 48K: a pixel is 3 3/8 points wide
        lit = dict.fromkeys(LYNX48.addresses(), bytes(3)) | {(0, 0): b"\xaa\xaa\xaa"}

        def line(info, characters):
            return read_png(nl.lynx_screen_png(info, characters))[1][0][::3]
        self.assertEqual(list(line(LYNX48, lit)[:12]), [255] * 4 + [0] * 3 + [255] * 4 + [0])
        # x 27/8, shares in eighths: 3/8 of the 4th point, 2/8 of the 7th is the next pixel...
        self.assertEqual(list(line(LYNX48._replace(smooth=True), lit)[:12]),
                         [255, 255, 255, 96, 0, 0, 64, 255, 255, 255, 32, 0])
        for info in (LYNX48, LYNX128):          # a plain area stays plain, up to the last point
            white = dict.fromkeys(info.addresses(), b"\xff\xff\xff")
            self.assertEqual(set(line(info._replace(smooth=True), white)), {255})

    def test_wide_of_the_menu(self):
        for info in (LYNX48, LYNX128):
            info = info._replace(wide=True)
            size, rows = self.picture(FakeBoard(info))
            self.assertEqual(size, (1024, 704))
            self.assertEqual(rows[0], b"".join(pixel(info, x * info.columns // 128, 0) for x in range(1024)))
            # a whole scale: nothing to smooth; still wide without the effects
            self.assertEqual(self.picture(FakeBoard(info._replace(smooth=True))), (size, rows))
            self.assertEqual(self.picture(FakeBoard(info._replace(scan=2, smooth=True)), effects=False), (size, rows))
            self.assertEqual(self.picture(FakeBoard(info._replace(scan=2, scan3=True)))[0], (1024, 720))
            self.assertEqual(self.picture(FakeBoard(info), native=True)[0], (info.columns * 8, 256))

    def test_effects_can_be_left_out(self):
        board = FakeBoard(LYNX48._replace(scan=3, scan3=True, smooth=True))
        self.assertEqual(self.picture(board)[0], (944, 720))
        self.assertEqual(self.picture(board, effects=False), self.picture(FakeBoard()))
        self.assertEqual(self.picture(board, native=True), self.picture(FakeBoard(), native=True))

    def test_files(self):
        folder = self.folder / "new" / "folder"
        first = nl.save_screenshot(FakeBoard(), folder)
        second = nl.save_screenshot(FakeBoard(), folder)
        self.assertNotEqual(first, second)
        self.assertRegex(first.name, r"^NanoLynx-\d{8}-\d{6}-\d{9}\.png$")
        self.assertIn(str(first), self.out.getvalue())


class Transfer(Quiet):
    def test_the_lynx_is_held_then_goes_on(self):
        board = FakeBoard()
        board.screenshot()
        self.assertEqual(board.log, ["hold", "end"])

    def test_lost_answers_are_read_again(self):
        self.assertEqual(self.picture(FakeBoard(lose=(1, 2, 300, 1616)), native=True),
                         self.picture(FakeBoard(), native=True))

    def test_old_bitstream(self):
        board = FakeBoard(old=True)
        with self.assertRaisesRegex(RuntimeError, "bitstream"):
            nl.save_screenshot(board, self.folder)
        self.assertEqual((board.log, list(self.folder.iterdir())), ([], []))    # nothing touched

    def test_the_lynx_goes_on_after_an_error(self):
        board = FakeBoard(broken=True)
        with self.assertRaises(RuntimeError):
            board.screenshot()
        self.assertEqual(board.log, ["hold", "end"])
        board = FakeBoard(stuck=True)
        clock = iter(range(1000))
        with mock.patch.object(nl.time, "monotonic", lambda: next(clock)), self.assertRaises(TimeoutError):
            board.screenshot()
        self.assertEqual(board.log, ["hold", "end"])


class Engine(Quiet):
    def test_keys_are_released_first(self):
        for positional in (False, True):
            board = FakeBoard()
            engine = nl.KeyboardEngine(board, {A: {(False, False): "a"}}, positional=positional,
                                       screenshot_folder=self.folder / str(positional))
            engine.press(A)
            engine.screenshot()
            self.assertEqual((board.log[0][0], board.log[-3:]), ("+", [("-", A), "hold", "end"]))
            self.assertEqual(len(list(engine.screenshot_folder.iterdir())), 1)

    def test_an_error_does_not_stop_the_keyboard(self):
        engine = nl.KeyboardEngine(FakeBoard(old=True), {}, screenshot_folder=self.folder)
        engine.screenshot()
        self.assertIn("bitstream", self.out.getvalue())

    def test_options_of_the_assistant(self):
        options = self.folder / "options.json"
        board = FakeBoard(LYNX48._replace(scan=1, scan3=True))
        engine = nl.KeyboardEngine(board, {}, option_file=options)
        self.assertEqual((engine.screenshot_folder, engine.effects), (nl.SCREENSHOT_FOLDER, True))
        options.write_text(json.dumps({"screenshot_folder": str(self.folder / "x"), "screenshot_effects": False}))
        engine.screenshot()                     # reads the file again by itself
        file, = (self.folder / "x").iterdir()
        self.assertEqual(read_png(file.read_bytes())[0], (864, 704))


class Loops(Quiet):
    """F11 in the two keyboard loops: once per press, never a key of the Lynx."""

    def check(self, board, keys):
        self.assertEqual([entry for entry in board.log if entry != "end"], keys)
        self.assertEqual(len(list(self.folder.iterdir())), keys.count("hold"))
        self.assertNotIn(F11, [entry[1] for entry in board.log if isinstance(entry, tuple)])

    def test_mac(self):
        code = {usage: vk for vk, usage in nl.MAC_VK_TO_HID.items()}

        class Listener:
            def __init__(self, on_press, on_release, suppress):
                assert suppress
                for pressed, usage in script:
                    key = types.SimpleNamespace(vk=code[usage])
                    (on_press if pressed else on_release)(key)

            start = stop = lambda self: None

            def is_alive(self):
                return False
        pynput = types.ModuleType("pynput")
        pynput.keyboard = types.SimpleNamespace(Listener=Listener)
        quartz = types.ModuleType("Quartz")
        quartz.AXIsProcessTrusted = lambda: True
        chars = {A: {state: "a" for state in ((False, False), (True, False), (False, True), (True, True))}}
        for positional in (False, True):
            with self.subTest(positional=positional), mock.patch.dict(sys.modules, pynput=pynput, Quartz=quartz), \
                    mock.patch.object(nl, "mac_char_table", lambda: chars), \
                    tempfile.TemporaryDirectory() as folder:
                self.folder = Path(folder)
                # held F11: macOS repeats the press; what is typed during the transfer is lost
                script = [(True, F11), (True, F11), (True, F11), (False, F11), (True, A), (False, A)]
                board = FakeBoard()
                nl.interactive_keyboard_mac(board, True, None, positional=positional, screenshot_folder=self.folder)
                self.check(board, ["hold"])
                script = [(True, F10), (False, F10), (True, F6)]        # the others still pass
                board = FakeBoard()
                nl.interactive_keyboard_mac(board, True, None, positional=positional, screenshot_folder=self.folder)
                self.assertEqual(board.log, [("+", F10), ("-", F10)])

    def test_windows(self):
        vk_f6, vk_f10, vk_f11 = 0x75, 0x79, 0x7A
        for positional in (False, True):
            with self.subTest(positional=positional), tempfile.TemporaryDirectory() as folder:
                self.folder = Path(folder)
                board = FakeBoard()
                # the keys down at each turn of the loop; F6 is asked for once a turn
                turns = iter([set(), {vk_f11}, {vk_f11}, {vk_f11}, set(), {vk_f10}, set(), {vk_f11}, set(), {vk_f6}])
                down = set()

                def state(vk):
                    nonlocal down
                    if vk == vk_f6:
                        down = next(turns)
                    return 0x8000 if vk in down else 0
                windll = types.SimpleNamespace(user32=types.SimpleNamespace(GetAsyncKeyState=state))
                msvcrt = types.ModuleType("msvcrt")
                msvcrt.kbhit = lambda: False
                with mock.patch.dict(sys.modules, msvcrt=msvcrt), \
                        mock.patch.object(ctypes, "windll", windll, create=True), \
                        mock.patch.object(nl.KeyboardEngine, "MINIMUM_HOLD", 0), \
                        mock.patch.object(nl, "windows_keymap", lambda: ({vk_f10: F10, vk_f11: F11}, {})):
                    nl.interactive_keyboard_windows(board, True, None, positional=positional,
                                                    screenshot_folder=self.folder)
                self.check(board, ["hold", ("+", F10), ("-", F10), "hold"])


if __name__ == "__main__":
    unittest.main()
