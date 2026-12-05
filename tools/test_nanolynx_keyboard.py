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


if __name__ == "__main__":
    unittest.main(verbosity=1)
