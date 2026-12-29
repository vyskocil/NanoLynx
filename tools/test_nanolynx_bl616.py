#!/usr/bin/env python3
"""Checks the BL616 installer (nanolynx_bl616.py and its tab) without a board, without
the Internet and without Bouffalo Lab's tool, which a small script stands for:
python3 tools/test_nanolynx_bl616.py"""

import hashlib
import importlib.machinery
import importlib.util
import io
import re
import sys
import tempfile
import unittest
import urllib.error
from contextlib import redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nanolynx_bl616 as bl  # noqa: E402
import nanolynx_link  # noqa: E402
import nanolynx_text  # noqa: E402

BOOTROM = SimpleNamespace(device="COM7", vid=0x1234, pid=0x5678, description="USB Serial (COM7)")
LINK = SimpleNamespace(device="COM5", vid=0xFFFF, pid=0x4E51, description="NanoQL Link")
SIPEED = SimpleNamespace(device="COM3", vid=0x0403, pid=0x6010, description="USB Serial Converter A")
NOT_USB = SimpleNamespace(device="COM1", vid=None, pid=None, description="Communications Port")

# What Bouffalo Lab's tool 1.10.1 prints; it ends with code 0 in every case.
FAKE_TOOL = '''
import json, sys
from pathlib import Path
Path(sys.argv[0]).with_suffix(".json").write_text(json.dumps(sys.argv[1:]))
if "--self-test" in sys.argv:
    raise SystemExit(SELF_TEST)
case = CASE
print("[20:53:31.804] - chipname: bl616")
if case == "port":
    print("[..] - error: could not open port 'COM7': PermissionError(13, 'Access is denied.', None, 5)")
if case in ("port", "handshake"):
    print("[..] - handshake failed")
    print("[..] - " + "#" * 72)
    print("[..] - \\u8bf7\\u6309\\u7167")
    print("[..] - " + "#" * 72)
    print("[..] - ErrorCode: 0050, ErrorMsg: BFLB IMG LOAD HANDSHAKE FAIL")
elif case == "odd":
    print("[..] - something else")
else:
    print("[..] - ========= flash load =========")
    for done in range(0, 1001 if case == "good" else 400, 5):
        print("[..] - load   %d/1000 [%d%%]" % (done, done // 10))
    if case == "good":
        print("[..] - verification succeeded")
        print("[..] - [All Successful]")
    else:
        print("[..] - ErrorCode: 0036, ErrorMsg: BFLB FLASH WRITE FAIL")
'''


def firmware(size: int, fill: int) -> bytes:
    return bl.FIRMWARE_MAGIC + bytes([fill]) * (size - 4)


class Base(unittest.TestCase):
    """Small firmware files in place of the real ones, in a temporary cache."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.cache = self.folder / "cache"
        self.boot, self.app = firmware(0x100, 1), firmware(0x200, 2)
        self.parts = tuple(bl.Part(address, name, "https://example.invalid/", len(data),
                                   hashlib.sha256(data).hexdigest())
                           for address, name, data in ((0, "boot.bin", self.boot), (0x400, "app.bin", self.app)))
        for target, name, value in ((bl, "cache_folder", lambda: self.cache),
                                    (bl, "PARTS", {("nanoql", "3923"): self.parts}),
                                    (bl, "ensure_flash_tool", lambda: None),
                                    (nanolynx_text, "FRENCH_OUTPUT", False)):
            patcher = mock.patch.object(target, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def local_files(self) -> Path:
        deep = self.folder / "NanoQL" / "firmware" / "bl616" / "package"
        deep.mkdir(parents=True)
        (deep / "renamed.bin").write_bytes(self.boot)
        (deep / "app.bin").write_bytes(self.app)
        return self.folder / "NanoQL"

    def fake_tool(self, case: str = "good", self_test: int = 0) -> Path:
        script = self.folder / "fake_tool.py"
        script.write_text(FAKE_TOOL.replace("CASE", repr(case)).replace("SELF_TEST", str(self_test)),
                          encoding="utf-8")
        patcher = mock.patch.object(bl, "RUNNER", script)
        patcher.start()
        self.addCleanup(patcher.stop)
        return script

    def quiet(self, function, *arguments):
        output = io.StringIO()
        with redirect_stdout(output):
            result = function(*arguments)
        self.output = output.getvalue()
        return result

    def fails(self, text: str, function, *arguments) -> str:
        output = io.StringIO()
        with redirect_stdout(output), self.assertRaises(RuntimeError) as caught:
            function(*arguments)
        self.output = output.getvalue()
        self.assertIn(text, str(caught.exception))
        return str(caught.exception)


class RealParts(unittest.TestCase):
    def test_addresses(self):
        # NanoQL's firmware/bl616/flash_nano20k_*.ini
        for (profile, _), (first, second) in bl.PARTS.items():
            self.assertEqual(first.address, 0)
            self.assertEqual(second.address, 0x20000 if profile == "nanoql" else 0x40000)
            self.assertLessEqual(first.size, second.address)

    def test_each_revision_has_its_firmware(self):
        for (_, revision), (_, second) in bl.PARTS.items():
            self.assertEqual("_v3923" in second.name, revision == "3923")
        self.assertEqual(len({parts[1].sha256 for parts in bl.PARTS.values()}), 4)

    def test_pinned_sources(self):
        for part in {part for parts in bl.PARTS.values() for part in parts}:
            self.assertRegex(part.sha256, r"^[0-9a-f]{64}$")
            self.assertRegex(part.base, r"^https://\S+/v\d+\.\d+\.\d+/")


class Files(Base):
    def test_image(self):
        image = bl.build_image([(0x400, self.app), (0, self.boot)])
        self.assertEqual(image, self.boot + b"\xff" * 0x300 + self.app)

    def test_image_refuses_overlap_and_other_files(self):
        self.fails("overlap", bl.build_image, [(0, self.boot), (0x80, self.app)])
        self.fails("not a BL616 firmware", bl.build_image, [(0, b"\xff" * 64)])

    def test_local_folder(self):
        with mock.patch("urllib.request.urlopen", side_effect=AssertionError("no download")):
            image = self.quiet(bl.prepare, "nanoql", "3923", self.local_files())
        self.assertEqual(image.read_bytes(), self.boot + b"\xff" * 0x300 + self.app)

    def test_local_folder_with_another_version(self):
        folder = self.local_files()
        (folder / "firmware" / "bl616" / "package" / "app.bin").write_bytes(firmware(0x200, 3))
        self.fails("app.bin is not in", bl.prepare, "nanoql", "3923", folder)
        self.fails("is not a folder", bl.prepare, "nanoql", "3923", folder / "absent")

    def test_download_then_cache(self):
        files = {part.base + part.name: data for part, data in zip(self.parts, (self.boot, self.app))}
        asked = []

        def urlopen(request, timeout):
            asked.append(request.full_url)
            return io.BytesIO(files[request.full_url])
        with mock.patch("urllib.request.urlopen", urlopen):
            self.quiet(bl.prepare, "nanoql", "3923", None)
            self.quiet(bl.prepare, "nanoql", "3923", None)
            self.assertEqual(asked, list(files))
            (self.cache / "app.bin").write_bytes(b"damaged")
            self.quiet(bl.prepare, "nanoql", "3923", None)
        self.assertEqual(len(asked), 3)

    def test_bad_download(self):
        with mock.patch("urllib.request.urlopen", lambda r, timeout: io.BytesIO(firmware(0x100, 9))):
            self.fails("not the expected one", bl.prepare, "nanoql", "3923", None)
        self.assertFalse((self.cache / "boot.bin").exists())
        with mock.patch("urllib.request.urlopen", side_effect=urllib.error.URLError("no network")):
            self.fails("no network", bl.prepare, "nanoql", "3923", None)


class Port(Base):
    def test_only_update_mode(self):
        ports = [NOT_USB, BOOTROM, LINK, SIPEED]
        bl.check_port("COM7", ports)
        self.fails("NanoQL firmware running", bl.check_port, "COM5", ports)
        self.fails("Sipeed programmer running", bl.check_port, "COM3", ports)
        self.fails("is not there", bl.check_port, "COM9", ports)

    def test_mac_tty_name(self):
        port = SimpleNamespace(device="/dev/cu.usbmodem11", vid=1, pid=2)
        with mock.patch.object(bl.os, "name", "posix"):
            bl.check_port("/dev/tty.usbmodem11", [port])


class Writing(Base):
    def test_command(self):
        command = bl.flash_command(Path("image.bin"), "COM7", 2_000_000)
        self.assertEqual(command[0], sys.executable)
        for argument in ("--chipname=bl616", "--interface=uart", "--write", "--flash", "--port=COM7",
                         "--baudrate=2000000", "--file=image.bin", "--addr=0x0"):
            self.assertIn(argument, command)

    def test_baudrate(self):
        for system, rate in (("Darwin", 230_400), ("Windows", 2_000_000)):
            with mock.patch.object(bl.platform, "system", lambda: system):
                self.assertEqual(bl.default_baudrate(), rate)

    def test_success(self):
        self.fake_tool()
        self.quiet(bl.write_flash, Path("image.bin"), "COM7", 230_400)
        self.assertIn("Writing the BL616:  50%\r", self.output)
        self.assertEqual(self.output.count("100%\n"), 1)
        self.assertEqual(self.output.count("Writing the BL616"), 101)

    def test_failures(self):
        for case, text, written in (("handshake", "does not answer in UPDATE mode", False),
                                    ("port", "could not be opened", False),
                                    ("odd", "stopped before writing", False),
                                    ("write", "not completely written", True)):
            with self.subTest(case):
                self.fake_tool(case)
                message = self.fails(text, bl.write_flash, Path("image.bin"), "COM7", 230_400)
                self.assertEqual("Nothing was written" in message, not written)
                self.assertNotIn("\u8bf7", self.output)

    def flash(self, *arguments, ports=(BOOTROM,), case="good"):
        script = self.fake_tool(case)
        with mock.patch.object(nanolynx_link.list_ports, "comports", lambda: list(ports)):
            code = self.quiet(bl.main, ["flash", "--revision", "3923", "--port", "COM7",
                                        "--folder", str(self.local_files()), *arguments])
        return code, script.with_suffix(".json").exists()

    def test_flash(self):
        self.assertEqual(self.flash("--yes"), (0, True))
        self.assertIn("written and verified", self.output)

    def test_flash_needs_a_yes(self):
        for answer, result in (("", (1, False)), ("n", (1, False))):
            with self.subTest(answer), mock.patch("builtins.input", lambda prompt: answer):
                with mock.patch.object(self, "local_files", lambda: self.folder):
                    self.assertEqual(self.flash(), result)
        with mock.patch("builtins.input", lambda prompt: "o"):
            self.assertEqual(self.flash(), (0, True))

    def test_flash_refuses_the_link_port(self):
        with self.assertRaises(RuntimeError):
            self.flash("--yes", ports=[SimpleNamespace(**{**vars(LINK), "device": "COM7"})])
        self.assertFalse((self.folder / "fake_tool.json").exists())

    def test_check_does_not_write(self):
        script = self.fake_tool()
        self.assertEqual(self.quiet(bl.main, ["check", "--revision", "3923", "--folder",
                                              str(self.local_files())]), 0)
        self.assertFalse(script.with_suffix(".json").exists())
        self.assertIn("Nothing was written", self.output)


class FlashTool(Base):
    def setUp(self):
        super().setUp()
        self.installed = []

    def ensure(self, version, telnetlib=True, self_test=0):
        spec = importlib.util.spec_from_file_location("fresh_bl616", bl.__file__)
        fresh = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(fresh)
        fresh.RUNNER = self.fake_tool(self_test=self_test)
        fresh.install = self.installed.append

        def metadata(name):
            if version is None:
                raise fresh.importlib.metadata.PackageNotFoundError(name)
            return version
        with mock.patch.object(fresh.importlib.metadata, "version", metadata), \
                mock.patch.object(fresh.importlib.util, "find_spec", lambda name: telnetlib or None):
            fresh.ensure_flash_tool()

    def test_installs_what_is_missing(self):
        self.quiet(self.ensure, bl.FLASH_TOOL_VERSION)
        self.assertEqual(self.installed, [])
        self.quiet(self.ensure, None)
        self.quiet(self.ensure, "1.8.0", False)
        tool = f"{bl.FLASH_TOOL}=={bl.FLASH_TOOL_VERSION}"
        self.assertEqual(self.installed, [tool, tool, bl.TELNETLIB_BACKPORT])

    def test_broken_tool(self):
        self.fails("does not start", lambda: self.ensure(bl.FLASH_TOOL_VERSION, self_test=1))


class French(unittest.TestCase):
    def test_every_message_is_translated(self):
        import ast
        tree = ast.parse(Path(bl.__file__).read_text(encoding="utf-8"))
        messages = {node.args[0].value for node in ast.walk(tree)
                    if isinstance(node, ast.Call) and getattr(node.func, "id", "") == "tr"
                    and isinstance(node.args[0], ast.Constant)}
        messages |= {bl.not_update_mode(LINK), bl.not_update_mode(SIPEED)}
        self.assertGreater(len(messages), 20)
        for message in messages:
            self.assertIn(message, nanolynx_text.FR)
            self.assertEqual(set(re.findall(r"{(\w+)", message)),
                             set(re.findall(r"{(\w+)", nanolynx_text.FR[message])), message)


class Tab(unittest.TestCase):
    """The BL616 tab, with the ports and the dialogs replaced."""

    def setUp(self):
        import tkinter
        loader = importlib.machinery.SourceFileLoader(
            "nanolynx_assistant", str(Path(__file__).with_name("nanolynx_assistant.pyw")))
        spec = importlib.util.spec_from_loader(loader.name, loader)
        self.module = importlib.util.module_from_spec(spec)
        loader.exec_module(self.module)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.module.SETTINGS = Path(folder.name) / "settings.json"
        self.module.OPTION_FILE = Path(folder.name) / "options.json"
        self.box = self.module.messagebox = mock.Mock()
        patcher = mock.patch.object(nanolynx_link.list_ports, "comports", lambda: [])
        patcher.start()
        self.addCleanup(patcher.stop)
        try:
            self.window = self.module.Assistant()
        except tkinter.TclError as error:
            self.skipTest(f"no display: {error}")
        self.addCleanup(self.window.destroy)
        self.window.withdraw()
        self.commands = []
        self.read = self.window._read
        self.window._spawn = lambda command: self.commands.append(command) or mock.Mock()
        self.window._read = lambda process, tag: None

    def test_texts(self):
        texts = {text for _, _, text in self.window.texts} | {
            self.window.update_state_key, "bl616_confirm_nanoql", "bl616_confirm_sipeed"}
        for text in texts - {"FPGA", "BL616"}:
            self.assertIn(text, self.module.FRENCH)
        for key in (text for text in texts if text.endswith("_help") or text.startswith("bl616_")):
            self.assertIn(key, self.module.ENGLISH)

    def test_language_follows_the_system(self):
        for french, own, other in ((True, "Français", "English"), (False, "English", "Français")):
            self.module.SETTINGS.unlink(missing_ok=True)
            with mock.patch.object(self.module, "system_is_french", lambda: french):
                for chosen in (None, own, other, own):
                    window = self.module.Assistant()
                    if chosen:
                        window.language.set(chosen)
                    window._save_settings()
                    window.destroy()
                    window = self.module.Assistant()
                    self.assertEqual(window.language.get(), chosen or own)
                    window.destroy()
            with mock.patch.object(self.module, "system_is_french", lambda: not french):
                window = self.module.Assistant()             # nothing chosen: the new system language
                self.assertEqual(window.language.get(), other)
                window.destroy()

    def test_new_port_is_chosen(self):
        window = self.window
        window._update_ports([NOT_USB, LINK])
        self.assertEqual(window.update_port_value(), "")
        self.assertEqual(window.update_state_key, "NanoQL firmware running, not UPDATE mode")
        window._update_ports([NOT_USB])
        self.assertEqual(window.update_state_key, "Waiting for the board in UPDATE mode")
        window._update_ports([NOT_USB, BOOTROM])
        self.assertEqual(window.update_port_value(), "COM7")
        self.assertEqual(window.update_state_key, "New port chosen")
        window._update_ports([NOT_USB, BOOTROM])
        self.assertEqual(window.update_state_key, "New port chosen")
        window._update_ports([NOT_USB])
        self.assertEqual(window.update_port_value(), "")

    def test_a_port_already_there_is_not_chosen(self):
        self.window.known_ports = None
        self.window._update_ports([BOOTROM])
        self.assertEqual(self.window.update_port_value(), "")

    def test_write(self):
        window = self.window
        window.write_bl616("nanoql")                       # no revision
        window.revision.set("3923")
        window.write_bl616("nanoql")                       # no port
        self.assertEqual(self.box.showinfo.call_count, 2)
        window.update_port.set("COM7 - USB Serial (COM7)")
        self.box.askyesno.return_value = False
        window.write_bl616("nanoql")
        self.assertEqual(self.commands, [])
        self.assertFalse(window.writing_bl616)
        self.box.askyesno.return_value = True
        window.write_bl616("sipeed")
        self.assertEqual(self.commands, [[sys.executable, str(self.module.BL616), "flash", "--revision", "3923",
                                          "--profile", "sipeed", "--port", "COM7", "--yes"]])
        self.assertIn("COM7", self.box.askyesno.call_args.args[1])
        window._close()                                    # refused while writing
        self.box.showwarning.assert_called_once()
        self.assertTrue(window.winfo_exists())
        window._finish(True)
        self.assertFalse(window.writing_bl616)

    def test_progress_does_not_fill_the_log(self):
        for end in ("\n", "\r\n"):
            output = io.TextIOWrapper(io.BytesIO(f"start{end}a:  1%\ra:  2%\ra: 100%{end}{end}end".encode()))
            self.read(mock.Mock(stdout=output, wait=lambda: 0), "done")
            events = [self.window.events.get(timeout=5)]
            while events[-1][0] != "done":
                events.append(self.window.events.get(timeout=5))
            self.assertEqual([text for _, text in events[:-1]],
                             ["start\n", "a:  1%", "a:  2%", "a: 100%\n", "\n", "end\n"])

    def test_check(self):
        self.window.revision.set("3921")
        self.window.firmware_folder.set("/files")
        self.window.check_bl616()
        self.assertEqual(self.commands[0][2:], ["check", "--revision", "3921", "--folder", "/files"])
        self.assertFalse(self.window.writing_bl616)


if __name__ == "__main__":
    unittest.main(verbosity=1)
