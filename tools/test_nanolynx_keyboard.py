#!/usr/bin/env python3
"""Checks the remote keyboard of nanolynx_link.py on a French Mac and a French
PC layout, without a board: python3 tools/test_nanolynx_keyboard.py"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nanolynx_link as nl  # noqa: E402

SHIFT = nl.MOD_LSHIFT


def table(rows):
    """{usage: "alone shift option shift+option"} -> CharTable (∅ nothing, ␣ space)"""
    result = {}
    for usage, text in rows.items():
        cells = [{"∅": "", "␣": " "}.get(c, c) for c in text.split(" ")]
        result[usage] = {(False, False): cells[0], (True, False): cells[1],
                         (False, True): cells[2], (True, True): cells[3]}
    return result


# Part of macOS "French" (as UCKeyTranslate gives it) and Windows "French".
MAC_FR = table({
    0x14: "a A æ Æ", 0x04: "q Q ‡ Ω", 0x33: "m M µ Ó", 0x10: ", ? ∞ ¿",
    0x1E: "& 1  ´", 0x1F: "é 2 ë „", 0x20: "\" 3 “ ”", 0x21: "' 4 ‘ ’",
    0x22: "( 5 { [", 0x23: "§ 6 ¶ å", 0x24: "è 7 « »", 0x25: "! 8 ¡ Û",
    0x26: "ç 9 Ç Á", 0x27: "à 0 ø Ø", 0x2D: ") ° } ]", 0x2E: "- _ — –",
    0x2F: "^ ¨ ô Ô", 0x30: "$ * € ¥", 0x34: "ù % Ù ‰", 0x31: "` £ @ #",
    0x35: "< > ≤ ≥", 0x64: "@ # • Ÿ", 0x36: "; . … •", 0x37: ": / ÷ \\",
    0x38: "= + ≠ ±", 0x2C: "␣ ␣ ␣ ␣",
})
PC_FR = table({
    0x14: "a A ∅ ∅", 0x1E: "& 1 ∅ ∅", 0x1F: "é 2 ~ ∅", 0x20: "\" 3 # ∅",
    0x21: "' 4 { ∅", 0x22: "( 5 [ ∅", 0x23: "- 6 | ∅", 0x24: "è 7 ` ∅",
    0x25: "_ 8 \\ ∅", 0x26: "ç 9 ^ ∅", 0x27: "à 0 @ ∅", 0x2D: ") ° ] ∅",
    0x2E: "= + } ∅", 0x38: "! § ∅ ∅", 0x64: "< > ∅ ∅",
})
US = table({0x04: "a A ∅ ∅", 0x1E: "1 ! ∅ ∅", 0x1F: "2 @ ∅ ∅", 0x34: "' \" ∅ ∅"})


def typed(chars, shift=False, altgr=False, ctrl=False, digits_first=True, usage=None):
    binding = nl.bind_key(usage, chars, shift, altgr, ctrl, digits_first)
    return None if binding is None else binding.text


class FakeLink:
    def __init__(self):
        self.events = []

    def key_event(self, usage, pressed):
        self.events.append(("+" if pressed else "-", usage))


class Bindings(unittest.TestCase):
    def test_letters_are_the_lynx_ones(self):
        self.assertEqual(typed(MAC_FR, usage=0x14), "A")
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x14), "a")
        b = nl.bind_key(0x14, MAC_FR, True, False, False)
        self.assertEqual(b.usages, {0x04, SHIFT})        # the US A key with the Lynx Shift
        self.assertEqual(typed(MAC_FR, usage=0x04), "Q")
        self.assertEqual(typed(MAC_FR, usage=0x33), "M")
        self.assertEqual(nl.bind_key(0x14, MAC_FR, True, False, True).usages, {0x04})   # Ctrl

    def test_small_letters_first(self):
        small = nl.bind_key(0x14, MAC_FR, False, False, False, True, False)
        self.assertEqual((small.text, small.usages), ("a", {0x04, SHIFT}))
        capital = nl.bind_key(0x14, MAC_FR, True, False, False, True, False)
        self.assertEqual((capital.text, capital.usages), ("A", {0x04}))
        self.assertEqual(nl.bind_key(0x14, MAC_FR, False, False, True, True, False).usages, {0x04})
        self.assertEqual(nl.bind_key(0x1E, MAC_FR, False, False, False, True, False).text, "1")

    def test_number_row_digits_first(self):
        self.assertEqual(typed(MAC_FR, usage=0x1E), "1")
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x1E), "&")
        self.assertEqual(nl.bind_key(0x1E, MAC_FR, True, False, False).usages, {0x24, SHIFT})
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x20), '"')
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x25), "!")
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x1F), "2")     # é: its digit
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x23), "6")     # §
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x24), "7")     # è
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x27), "0")     # à
        self.assertEqual(typed(PC_FR, shift=True, usage=0x23), "-")
        self.assertEqual(typed(PC_FR, shift=True, usage=0x25), "_")

    def test_number_row_as_the_computer(self):
        self.assertEqual(typed(MAC_FR, usage=0x1E, digits_first=False), "&")
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x1E, digits_first=False), "1")

    def test_qwerty_keeps_its_digits(self):
        self.assertEqual(typed(US, usage=0x1E), "1")
        self.assertEqual(typed(US, shift=True, usage=0x1E), "!")
        self.assertEqual(typed(US, shift=True, usage=0x1F), "@")
        self.assertEqual(typed(US, shift=True, usage=0x34), '"')

    def test_signs(self):
        self.assertEqual(typed(MAC_FR, usage=0x64), "@")
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x64), "#")
        self.assertEqual(typed(MAC_FR, shift=True, altgr=True, usage=0x22), "[")
        self.assertEqual(typed(MAC_FR, shift=True, altgr=True, usage=0x2D), "]")
        self.assertEqual(typed(MAC_FR, usage=0x2F), "^")
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x30), "*")
        self.assertEqual(typed(MAC_FR, usage=0x38), "=")
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x38), "+")
        self.assertEqual(typed(MAC_FR, usage=0x37), ":")
        self.assertEqual(nl.bind_key(0x37, MAC_FR, False, False, False).usages, {0x33, SHIFT})
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x36), ".")
        self.assertEqual(typed(PC_FR, altgr=True, usage=0x27), "@")
        self.assertEqual(typed(PC_FR, altgr=True, usage=0x20), "#")
        self.assertEqual(typed(PC_FR, usage=0x38), "!")
        self.assertEqual(typed(PC_FR, usage=0x2E), "=")

    def test_missing_characters_give_the_other_one(self):
        self.assertEqual(typed(MAC_FR, usage=0x34), "%")                 # ù
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x31), "`")     # £
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x2F), "^")     # ¨
        self.assertEqual(typed(MAC_FR, shift=True, usage=0x2D), ")")     # °
        self.assertEqual(typed(MAC_FR, usage=0x1F, digits_first=False), "2")   # é
        self.assertEqual(typed(PC_FR, shift=True, usage=0x38), "!")      # §

    def test_missing_characters_with_altgr(self):
        for usage, shift in ((0x22, False), (0x37, True)):
            self.assertIsNone(typed(MAC_FR, shift=shift, altgr=True, usage=usage), hex(usage))

    def test_special_keys_pass(self):
        for usage in (0x28, 0x29, 0x2A, 0x39, 0x45, 0x4D, 0x50):
            b = nl.bind_key(usage, MAC_FR, True, False, False)
            self.assertEqual((b.usages, b.translated), ({usage}, False))
        self.assertEqual(nl.bind_key(0x2C, MAC_FR, False, False, False).usages, {0x2C})


class Positional(unittest.TestCase):
    """Keys by position: the Lynx key at the QWERTY place, whatever the layout."""

    def check(self, usage, shift, usages, translated, text=None, ctrl=False):
        b = nl.bind_position(usage, shift, ctrl)
        self.assertEqual((b.usages, b.translated), (usages, translated), hex(usage))
        if text is not None:
            self.assertEqual(b.text, text)

    def test_letters_by_position(self):
        self.check(0x14, False, {0x14}, False, "Q")      # AZERTY A key: the Lynx Q
        self.check(0x14, True, {0x14}, False, "q")       # Shift passes as it is
        self.check(0x04, False, {0x04}, False, "A")

    def test_number_row_by_position(self):
        self.check(0x1E, False, {0x1E}, True, "1")
        self.check(0x1E, True, {0x1E, SHIFT}, True, "!")
        self.check(0x1F, True, {0x34, SHIFT}, True, '"')     # Lynx Shift+2
        self.check(0x24, True, {0x34}, True, "'")            # Lynx Shift+7
        self.check(0x27, True, {0x2D, SHIFT}, True, "_")     # Lynx Shift+0

    def test_signs_by_position(self):
        self.check(0x2E, False, {0x1F, SHIFT}, True, "@")    # the Lynx @ where PC = is
        self.check(0x2E, True, {0x35}, True, "`")
        self.check(0x33, False, {0x33}, True, ";")
        self.check(0x34, False, {0x33, SHIFT}, True, ":")    # Lynx : right of ;
        self.check(0x34, True, {0x25, SHIFT}, True, "*")
        self.check(0x2F, True, {0x23, SHIFT}, True, "^")
        self.check(0x36, True, {0x36, SHIFT}, True, "<")

    def test_every_position_is_decoded_back(self):
        # What is sent, decoded by us_symbol() of the FPGA, is the Lynx key that
        # position() puts at that place, with the host's Shift.
        import re
        hid = (Path(__file__).resolve().parent.parent / "src" / "companion" /
               "lynx_companion_hid.sv").read_text(encoding="utf-8")
        names = {n: int(v) for n, v in re.findall(r"\b(L\w+) = 7'd(\d+)", hid)}
        place = {int(u, 16): int(r) * 8 + int(b) for u, r, b in
                 re.findall(r"7'h(\w\w): position = \{1'b1, 4'd(\d), 3'd(\d)\}", hid)}
        start = hid.index("function [9:0] us_symbol")
        body = hid[start:hid.index("endfunction", start)]
        key = r"(?:\{2'b11, 1'b(\d), (\w+)\}|FR_NONE)"
        decoded = {}
        for usage, s1, k1, s0, k0 in re.findall(
                rf"7'h(\w\w): us_symbol = shift \? {key}\s*: {key};", body):
            decoded[(int(usage, 16), True)] = (s1 == "1", names[k1]) if k1 else None
            decoded[(int(usage, 16), False)] = (s0 == "1", names[k0]) if k0 else None
        self.assertGreater(len(decoded), 30)
        for usage, signs in nl.LYNX_POSITIONS.items():
            for shift in (False, True):
                b = nl.bind_position(usage, shift, False)
                if b is None:
                    continue
                (us,) = b.usages - {SHIFT}
                self.assertEqual(decoded[(us, SHIFT in b.usages)], (shift, place[usage]),
                                 (hex(usage), shift, b.text))

    def test_no_lynx_key(self):
        for usage in (0x31, 0x35, 0x64):
            self.assertIsNone(nl.bind_position(usage, False, False), hex(usage))
        self.assertIsNone(nl.bind_position(0x30, True, False))   # Shift+]

    def test_passed_as_they_are(self):
        for usage in (0x28, 0x29, 0x2A, 0x2C, 0x39, 0x45, 0x50, 0x59, 0x55):
            self.check(usage, True, {usage}, False)
        self.check(0x1E, True, {0x1E}, False, ctrl=True)     # Ctrl: by position in NanoLynx

    def test_engine_keeps_the_host_shift(self):
        link = FakeLink()
        engine = nl.KeyboardEngine(link, MAC_FR, positional=True)
        engine.MINIMUM_HOLD = 0
        sleep = nl.time.sleep
        nl.time.sleep = lambda s: link.events.append(("wait", s))
        try:
            engine.press(SHIFT)
            engine.press(0x14)           # Shift + AZERTY A key: Lynx Shift+Q
            engine.release(0x14)
            engine.release(SHIFT)
        finally:
            nl.time.sleep = sleep
        self.assertEqual(link.events, [("+", SHIFT), ("+", 0x14), ("-", 0x14), ("-", SHIFT)])


class Engine(unittest.TestCase):
    def setUp(self):
        self.link = FakeLink()
        self.engine = nl.KeyboardEngine(self.link, MAC_FR)
        self.engine.MINIMUM_HOLD = 0
        self.sleeps = []
        self._sleep = nl.time.sleep
        nl.time.sleep = lambda s: (self.sleeps.append(s), self.link.events.append(("wait", s)))

    def tearDown(self):
        nl.time.sleep = self._sleep

    def test_digit_releases_the_host_shift(self):
        self.engine.press(SHIFT)
        self.engine.press(0x1E)          # Shift + &1 key: & (US Shift+7)
        self.engine.release(0x1E)
        self.engine.press(0x14)          # Shift + A: a
        self.engine.release(0x14)
        self.engine.release(SHIFT)
        self.engine.press(0x1E)          # &1 key alone: 1
        self.engine.release(0x1E)
        self.assertEqual(self.link.events, [
            ("+", SHIFT), ("+", 0x24), ("-", 0x24),
            ("+", 0x04), ("-", 0x04), ("-", SHIFT),
            ("+", 0x1E), ("-", 0x1E),
        ])

    def test_unshifted_sign_while_shift_is_held(self):
        self.engine.press(SHIFT)
        self.engine.press(0x2E)          # Shift + - key: _ (US Shift+-)
        self.engine.release(0x2E)
        self.engine.press(0x36)          # Shift + ; key: . (no Shift on the US key)
        self.assertEqual(self.link.events, [
            ("+", SHIFT), ("+", 0x2D), ("-", 0x2D),
            ("-", SHIFT), ("wait", 0.012), ("+", 0x37),
        ])

    def test_shift_goes_before_the_key(self):
        self.engine.press(0x37)          # : is US Shift+;
        self.assertEqual(self.link.events, [("+", SHIFT), ("wait", 0.012), ("+", 0x33)])

    def test_option_file_applies_while_running(self):
        import json
        import os
        import tempfile
        with tempfile.TemporaryDirectory() as folder:
            options = Path(folder) / "options.json"
            options.write_text(json.dumps({"digits_first": True}))
            engine = nl.KeyboardEngine(self.link, MAC_FR, True, options)
            engine.MINIMUM_HOLD = 0
            engine.press(0x1E)
            engine.release(0x1E)
            options.write_text(json.dumps({"digits_first": False}))
            os.utime(options, ns=(1, 1))             # a new date, even on a coarse clock
            engine.option_checked = float("-inf")
            engine.service()
            self.assertFalse(engine.digits_first)
            engine.press(0x1E)                       # now & (US Shift+7), as on the Mac
            self.assertEqual(self.link.events[-3:], [("+", SHIFT), ("wait", 0.012), ("+", 0x24)])
            engine.release(0x1E)
            options.write_text(json.dumps({"digits_first": False, "capitals_first": False}))
            os.utime(options, ns=(2, 2))
            engine.option_checked = float("-inf")
            engine.service()
            self.assertFalse(engine.capitals_first)
            engine.press(0x14)                       # A key alone: small a (US Shift+A)
            self.assertEqual(self.link.events[-3:], [("+", SHIFT), ("wait", 0.012), ("+", 0x04)])

    def test_minimum_hold(self):
        self.engine.MINIMUM_HOLD = 10
        self.engine.press(0x14)
        self.engine.release(0x14)
        self.assertEqual(self.link.events, [("+", 0x04)])
        self.engine.pending[0x14] = 0
        self.engine.service()
        self.assertEqual(self.link.events, [("+", 0x04), ("-", 0x04)])


class LinkPatience(unittest.TestCase):
    """A busy BL616 (slow microSD write) must not end the keyboard."""

    def setUp(self):
        self.link = object.__new__(nl.NanoLynxLink)      # no serial port
        self.calls = 0
        self._sleep = nl.time.sleep
        nl.time.sleep = lambda s: None

    def tearDown(self):
        nl.time.sleep = self._sleep

    def fake(self, failures, error=nl.LinkResponseError):
        def transact(payload):
            self.calls += 1
            if self.calls <= failures:
                raise error("no answer")
            return b""
        self.link.transact = transact

    def test_waits_for_a_busy_bl616(self):
        self.fake(3)
        self.link.key_event(0x04, True)
        self.assertEqual(self.calls, 4)

    def test_translated_messages_still_count(self):
        self.assertTrue(nl.is_link_response_error(nl.LinkResponseError("Réponse incomplète")))

    def test_firmware_refusal_is_not_retried(self):
        self.fake(1, RuntimeError)
        with self.assertRaises(RuntimeError):
            self.link.key_event(0x04, True)
        self.assertEqual(self.calls, 1)

    def test_gives_up_after_the_patience(self):
        self.link.KEY_PATIENCE = 0.0
        self.fake(5)
        with self.assertRaises(nl.LinkResponseError):
            self.link.key_event(0x04, True)


class CardUpload(unittest.TestCase):
    """lynx-put and --card-folder: a path from the card root when the firmware allows it."""

    class Link(nl.NanoLynxLink):
        def __init__(self, capabilities=0x7F):
            self.port, self.sequence, self.fs_capabilities = "test", 0, 0
            self.serial = type("Serial", (), {"timeout": 2.0})()
            self.capabilities, self.requests, self.received = capabilities, [], b""

        def transact(self, request):
            self.requests.append(request)
            if request[0] == nl.CMD_FS_INFO:
                return b"NFS1" + bytes((1, self.capabilities, 200)) + b"MD10"
            if request[0] == nl.CMD_FS_PUT_BEGIN:
                self.size = int.from_bytes(request[1:5], "big")
                self.crc = int.from_bytes(request[5:9], "big")
                return b""
            if request[0] == nl.CMD_FS_PUT_DATA:
                self.received += request[5:]
                answer = len(self.received).to_bytes(4, "big")
                if len(self.received) == self.size:
                    answer += self.size.to_bytes(4, "big") + self.crc.to_bytes(4, "big")
                return answer
            raise AssertionError(hex(request[0]))

        def close(self):
            pass

    def put_paths(self, link):
        return [r[9:] for r in link.requests if r[0] == nl.CMD_FS_PUT_BEGIN]

    def test_card_path(self):
        import tempfile
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "GAME.TAP"
            source.write_bytes(bytes(range(256)) * 3)
            link = self.Link()
            link.filesystem_put(source, "Lynx/Tapes/GAME.TAP", card=True)
            self.assertEqual(self.put_paths(link), [b"/Lynx/Tapes/GAME.TAP"])
            self.assertEqual(link.received, source.read_bytes())
            link = self.Link()
            link.filesystem_put(source, "Lynx/GAME.TAP")
            self.assertEqual(self.put_paths(link), [b"Lynx/GAME.TAP"])

    def test_old_firmware_refuses(self):
        import tempfile
        with tempfile.TemporaryDirectory() as folder:
            source = Path(folder) / "GAME.TAP"
            source.write_bytes(b"x")
            link = self.Link(0x3F)
            with self.assertRaises(RuntimeError):
                link.filesystem_put(source, "Lynx/Tapes/GAME.TAP", card=True)
            self.assertEqual(self.put_paths(link), [])

    def test_lynx_put_folders(self):
        import io
        import tempfile
        from contextlib import redirect_stdout
        from unittest import mock
        with tempfile.TemporaryDirectory() as folder:
            names = ["GAME.TAP", "song.wav", "WORK.LDF", "notes.txt"]
            for name in names:
                (Path(folder) / name).write_bytes(b"data")
            link = self.Link()
            argv = ["nanolynx_link.py", "lynx-put", *(str(Path(folder) / n) for n in names)]
            with mock.patch.object(sys, "argv", argv), mock.patch.object(nl, "find_port", lambda p: "test"), \
                    mock.patch.object(nl, "NanoLynxLink", lambda port: link), redirect_stdout(io.StringIO()):
                link.received = b""
                original = link.transact

                def transact(request):
                    if request[0] == nl.CMD_FS_PUT_BEGIN:
                        link.received = b""
                    return original(request)
                link.transact = transact
                self.assertEqual(nl.main(), 0)
            self.assertEqual(self.put_paths(link), [b"/Lynx/Tapes/GAME.TAP", b"/Lynx/Tapes/song.wav",
                                                    b"/Lynx/Disks/WORK.LDF", b"/Lynx/notes.txt"])


if __name__ == "__main__":
    unittest.main(verbosity=1)
