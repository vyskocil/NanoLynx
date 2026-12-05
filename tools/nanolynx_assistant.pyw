#!/usr/bin/env python3
"""NanoLynx Assistant: the remote keyboard, the microSD and the FPGA of NanoLynx.

A small window over tools/nanolynx_link.py, tools/prepare_sd_card.py and
tools/make_blank_ldf.py, after NanoQL Assistant, keeping what the Lynx uses.
The board's USB-C port goes to this computer and the BL616 runs the NanoQL
firmware (NanoQL Link). Python standard library only (pyserial and pynput are
installed by nanolynx_link.py when first needed).

    python3 tools/nanolynx_assistant.pyw
SPDX-License-Identifier: GPL-3.0-or-later
"""

from __future__ import annotations

import json
import os
import platform
import queue
import re
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

try:
    import tkinter as tk
    from tkinter import filedialog, messagebox, simpledialog, ttk
except ImportError as error:
    raise SystemExit("Tkinter is required (on Linux: the python3-tk package).") from error

TOOLS = Path(__file__).resolve().parent
REPOSITORY = TOOLS.parent
LINK = TOOLS / "nanolynx_link.py"
SETTINGS = Path(os.environ.get("APPDATA", Path.home())) / (
    "NanoLynx Assistant.json" if os.name == "nt" else ".nanolynx_assistant.json")
REMOTE_FOLDER = "Lynx"
CREATE_NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0)
OPTION_FILE = Path(tempfile.gettempdir()) / "nanolynx_keyboard_options.json"

sys.path.insert(0, str(TOOLS))
from nanolynx_text import system_is_french  # noqa: E402

FRENCH = {
    "NanoLynx Assistant": "Assistant NanoLynx",
    "Port:": "Port :",
    "Automatic": "Automatique",
    "Refresh": "Actualiser",
    "Check the link": "Vérifier la liaison",
    "Language:": "Langue :",
    "Keyboard": "Clavier",
    "microSD card": "Carte microSD",
    "Ready": "Prêt",
    "Log": "Journal",
    "keyboard_help": (
        "Le clavier de cet ordinateur tape sur le Lynx par NanoQL Link, comme un clavier USB branché "
        "sur la carte. Chaque touche donne le caractère inscrit dessus, dans la disposition de cet "
        "ordinateur (AZERTY ou QWERTY, Mac ou PC). Les lettres sont celles du Lynx : majuscules sans "
        "Shift, minuscules avec Shift (ou l'inverse, case décochée ci-dessous). Un caractère absent du Lynx donne l'autre caractère de sa "
        "touche : é/2 donne toujours 2, ù/% toujours %.\n\n"
        "F6 rend le clavier à l'ordinateur, F12 ouvre le menu de NanoLynx, F10 réinitialise le Lynx. "
        "Sur Mac, Terminal ou Python doit être autorisé dans Confidentialité et sécurité > "
        "Surveillance de l'entrée et Accessibilité."
    ),
    "Digits without Shift on the number row (as on the Lynx)":
        "Chiffres sans Shift sur la rangée du haut (comme sur le Lynx)",
    "Capital letters without Shift (as on the Lynx)":
        "Majuscules sans Shift pour les lettres (comme sur le Lynx)",
    "Start the keyboard": "Activer le clavier",
    "Stop the keyboard": "Arrêter le clavier",
    "Show what each key gives": "Afficher ce que donne chaque touche",
    "Card in this computer": "Carte dans l'ordinateur",
    "Card folder:": "Dossier de la carte :",
    "Lynx ROM (Lynx48_MiSTer's boot.rom):": "ROM du Lynx (boot.rom de Lynx48_MiSTer) :",
    "Blank disks:": "Disquettes vierges :",
    "Browse...": "Parcourir...",
    "Prepare the card": "Préparer la carte",
    "Create a blank disk file...": "Créer un fichier disquette vierge...",
    "Card in NanoLynx (through NanoQL Link)": "Carte dans NanoLynx (par NanoQL Link)",
    "remote_help": (
        "Le firmware NanoQL n'accède qu'au dossier NanoQL/Drive1 de la carte : les fichiers vont dans "
        "NanoQL/Drive1/Lynx. Dans le menu F12, Tape ou Disk, ouvrez ce dossier."
    ),
    "Name": "Nom",
    "Size": "Taille",
    "Send files...": "Envoyer des fichiers...",
    "New blank disk...": "Nouvelle disquette vierge...",
    "Delete": "Supprimer",
    "fpga_help": (
        "Charge un bitstream NanoLynx (.fs de Gowin) par NanoQL Link. « Charger » dure jusqu'à "
        "l'extinction de la carte ; « Écrire en Flash » remplace le bitstream avec lequel la carte démarre."
    ),
    "Bitstream:": "Bitstream :",
    "Load (until power off)": "Charger (jusqu'à l'extinction)",
    "Write to Flash (permanent)": "Écrire en Flash (permanent)",
    "Replace the bitstream in the FPGA Flash with {name}?":
        "Remplacer le bitstream de la Flash du FPGA par {name} ?",
    "Delete {name} from the card?": "Supprimer {name} de la carte ?",
    "Disk name (8 characters, .LDF added):": "Nom de la disquette (8 caractères, .LDF ajouté) :",
    "Choose the card folder first.": "Choisissez d'abord le dossier de la carte.",
    "Stop the keyboard first: it uses the link.": "Arrêtez d'abord le clavier : il occupe la liaison.",
    "Keyboard active: F6 or Stop gives it back": "Clavier actif : F6 ou Arrêter le rend à l'ordinateur",
    "Keyboard stopped": "Clavier arrêté",
    "Done": "Terminé",
    "Failed (see the log)": "Échec (voir le journal)",
    "Working": "En cours",
    "Tapes and disks": "Cassettes et disquettes",
    "Bitstreams": "Bitstreams",
    "All files": "Tous les fichiers",
    "No port found": "Aucun port trouvé",
    "Lynx disk": "Disquette Lynx",
    "Number row: digits without Shift": "Rangée du haut : chiffres sans Shift",
    "Number row: as on this computer": "Rangée du haut : comme sur cet ordinateur",
}

ENGLISH = {
    "keyboard_help": (
        "This computer's keyboard types on the Lynx through NanoQL Link, like a USB keyboard on the "
        "board. Each key gives the character printed on it, in this computer's layout (AZERTY or "
        "QWERTY, Mac or PC). Letters are the Lynx's: capitals without Shift, small letters with Shift "
        "(or the other way round, box unticked below). "
        "A character the Lynx does not have gives the other one of its key: é/2 always types 2, "
        "ù/% always %.\n\n"
        "F6 gives the keyboard back to the computer, F12 opens the NanoLynx menu, F10 resets the Lynx. "
        "On a Mac, Terminal or Python must be allowed under Privacy & Security > Input Monitoring "
        "and Accessibility."
    ),
    "remote_help": (
        "The NanoQL firmware only reaches the NanoQL/Drive1 folder of the card: the files go to "
        "NanoQL/Drive1/Lynx. In the F12 menu, Tape or Disk, open that folder."
    ),
    "fpga_help": (
        "Load a NanoLynx bitstream (.fs from Gowin) through NanoQL Link. \"Load\" lasts until the "
        "board is switched off; \"Write to Flash\" replaces the bitstream the board starts with."
    ),
}


class Assistant(tk.Tk):
    def __init__(self) -> None:
        super().__init__()
        self.settings = self._load_settings()
        self.language = tk.StringVar(value=self.settings.get(
            "language", "Français" if system_is_french() else "English"))
        self.port = tk.StringVar(value=self.settings.get("port", ""))
        self.digits_first = tk.BooleanVar(value=self.settings.get("digits_first", True))
        self.digits_first.trace_add("write", self._options_changed)
        self.capitals_first = tk.BooleanVar(value=self.settings.get("capitals_first", True))
        self.capitals_first.trace_add("write", self._options_changed)
        default_rom = REPOSITORY.parent / "Lynx48_MiSTer" / "roms" / "boot.rom"
        self.card = tk.StringVar(value=self.settings.get("card", ""))
        self.rom = tk.StringVar(value=self.settings.get(
            "rom", str(default_rom) if default_rom.is_file() else ""))
        self.blank_disks = tk.IntVar(value=self.settings.get("blank_disks", 2))
        self.bitstream = tk.StringVar(value=self.settings.get(
            "bitstream", str(REPOSITORY / "impl" / "pnr" / "NanoLynx.fs")))
        self.status = tk.StringVar()
        self.events: queue.Queue[tuple[str, object]] = queue.Queue()
        self.keyboard: subprocess.Popen | None = None
        self.stop_file = Path(tempfile.gettempdir()) / "nanolynx_keyboard.stop"
        self.busy = False
        self.pending: list[tuple[list[str], object]] = []
        self.texts: list[tuple[object, str, str]] = []     # widget, option, English text
        self.link_widgets: list[ttk.Widget] = []
        self._build()
        self._translate()
        self.refresh_ports()
        self.protocol("WM_DELETE_WINDOW", self._close)
        self.after(50, self._poll)

    # --- settings and language ----------------------------------------------

    def _load_settings(self) -> dict:
        try:
            return json.loads(SETTINGS.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return {}

    def _save_settings(self) -> None:
        values = {"language": self.language.get(), "port": self.port_value(),
                  "digits_first": self.digits_first.get(), "capitals_first": self.capitals_first.get(),
                  "card": self.card.get(),
                  "rom": self.rom.get(), "blank_disks": self.blank_disks.get(),
                  "bitstream": self.bitstream.get()}
        try:
            SETTINGS.write_text(json.dumps(values, indent=1), encoding="utf-8")
        except OSError:
            pass

    def t(self, text: str) -> str:
        if self.language.get() == "Français":
            return FRENCH.get(text, text)
        return ENGLISH.get(text, text)

    def _text(self, widget, text: str, option: str = "text"):
        self.texts.append((widget, option, text))
        return widget

    def _translate(self, _event=None) -> None:
        for widget, option, text in self.texts:
            if option == "tab":
                self.notebook.tab(widget, text=self.t(text))
            elif option == "heading":
                widget[0].heading(widget[1], text=self.t(text))
            else:
                widget.configure(**{option: self.t(text)})
        self.title(self.t("NanoLynx Assistant"))
        self._set_status(self.status_key, getattr(self, "status_suffix", ""))
        current = self.port_value()
        self.port_box.configure(values=[self.t("Automatic")] + list(self.port_box.cget("values"))[1:])
        if not current:
            self.port.set(self.t("Automatic"))

    # --- window ---------------------------------------------------------------

    def _build(self) -> None:
        self.geometry("900x680")
        self.minsize(720, 560)
        top = ttk.Frame(self, padding=(10, 8))
        top.pack(fill="x")
        self._text(ttk.Label(top), "Port:").pack(side="left")
        self.port_box = ttk.Combobox(top, textvariable=self.port, width=28)
        self.port_box.pack(side="left", padx=4)
        self._text(ttk.Button(top, command=self.refresh_ports), "Refresh").pack(side="left")
        check = self._text(ttk.Button(top, command=self.check_link), "Check the link")
        check.pack(side="left", padx=4)
        self.link_widgets.append(check)
        language = ttk.Combobox(top, textvariable=self.language, values=("Français", "English"),
                                width=9, state="readonly")
        language.pack(side="right")
        language.bind("<<ComboboxSelected>>", self._translate)
        self._text(ttk.Label(top), "Language:").pack(side="right", padx=4)

        panes = ttk.PanedWindow(self, orient="vertical")
        panes.pack(fill="both", expand=True, padx=10)
        self.notebook = ttk.Notebook(panes)
        panes.add(self.notebook, weight=3)
        keyboard, card, fpga = (ttk.Frame(self.notebook, padding=10) for _ in range(3))
        for frame, title in ((keyboard, "Keyboard"), (card, "microSD card"), (fpga, "FPGA")):
            self.notebook.add(frame, text=title)
            self.texts.append((frame, "tab", title))
        self._build_keyboard(keyboard)
        self._build_card(card)
        self._build_fpga(fpga)

        log_frame = ttk.Frame(panes)
        panes.add(log_frame, weight=2)
        self.log = tk.Text(log_frame, height=8, wrap="word", state="disabled",
                           font=("Menlo" if platform.system() == "Darwin" else "Consolas", 10))
        scroll = ttk.Scrollbar(log_frame, command=self.log.yview)
        self.log.configure(yscrollcommand=scroll.set)
        scroll.pack(side="right", fill="y")
        self.log.pack(fill="both", expand=True)

        bottom = ttk.Frame(self, padding=(10, 6))
        bottom.pack(fill="x")
        self.progress = ttk.Progressbar(bottom, length=180, maximum=100)
        self.progress.pack(side="right")
        ttk.Label(bottom, textvariable=self.status).pack(side="left")

    def _paragraph(self, parent, key: str) -> None:
        label = self._text(ttk.Label(parent, justify="left", wraplength=820), key)
        label.pack(fill="x", pady=(0, 8))

        def wrap(event) -> None:
            width = max(300, event.width - 20)
            if int(str(label.cget("wraplength")) or 0) != width:   # no resize loop
                label.configure(wraplength=width)
        parent.bind("<Configure>", wrap, add="+")

    def _build_keyboard(self, parent) -> None:
        self._paragraph(parent, "keyboard_help")
        self._text(ttk.Checkbutton(parent, variable=self.digits_first),
                   "Digits without Shift on the number row (as on the Lynx)").pack(anchor="w", pady=4)
        self._text(ttk.Checkbutton(parent, variable=self.capitals_first),
                   "Capital letters without Shift (as on the Lynx)").pack(anchor="w", pady=4)
        buttons = ttk.Frame(parent)
        buttons.pack(anchor="w", pady=6)
        self.start_button = self._text(ttk.Button(buttons, command=self.start_keyboard), "Start the keyboard")
        self.start_button.pack(side="left")
        self.stop_button = self._text(ttk.Button(buttons, command=self.stop_keyboard, state="disabled"),
                                      "Stop the keyboard")
        self.stop_button.pack(side="left", padx=6)
        self._text(ttk.Button(buttons, command=self.show_keymap), "Show what each key gives").pack(side="left")

    def _path_row(self, parent, row: int, label: str, variable, browse) -> None:
        self._text(ttk.Label(parent), label).grid(row=row, column=0, sticky="w", pady=2)
        ttk.Entry(parent, textvariable=variable).grid(row=row, column=1, sticky="ew", padx=4)
        self._text(ttk.Button(parent, command=browse), "Browse...").grid(row=row, column=2)

    def _build_card(self, parent) -> None:
        local = self._text(ttk.LabelFrame(parent, padding=8), "Card in this computer")
        local.pack(fill="x")
        local.columnconfigure(1, weight=1)
        self._path_row(local, 0, "Card folder:", self.card, self._browse_card)
        self._path_row(local, 1, "Lynx ROM (Lynx48_MiSTer's boot.rom):", self.rom, self._browse_rom)
        self._text(ttk.Label(local), "Blank disks:").grid(row=2, column=0, sticky="w", pady=2)
        ttk.Spinbox(local, from_=0, to=9, width=4, textvariable=self.blank_disks).grid(
            row=2, column=1, sticky="w", padx=4)
        actions = ttk.Frame(local)
        actions.grid(row=3, column=0, columnspan=3, sticky="w", pady=(6, 0))
        self._text(ttk.Button(actions, command=self.prepare_card), "Prepare the card").pack(side="left")
        self._text(ttk.Button(actions, command=self.create_blank_file),
                   "Create a blank disk file...").pack(side="left", padx=6)

        remote = self._text(ttk.LabelFrame(parent, padding=8), "Card in NanoLynx (through NanoQL Link)")
        remote.pack(fill="both", expand=True, pady=(10, 0))
        self._paragraph(remote, "remote_help")
        self.files = ttk.Treeview(remote, columns=("size",), height=5, selectmode="extended")
        self.files.column("#0", width=320)
        self.files.column("size", width=100, anchor="e")
        self.texts.append(((self.files, "#0"), "heading", "Name"))
        self.texts.append(((self.files, "size"), "heading", "Size"))
        self.files.pack(fill="both", expand=True)
        actions = ttk.Frame(remote)
        actions.pack(anchor="w", pady=(6, 0))
        for text, command in (("Refresh", self.list_remote), ("Send files...", self.send_files),
                              ("New blank disk...", self.remote_blank_disk), ("Delete", self.delete_remote)):
            button = self._text(ttk.Button(actions, command=command), text)
            button.pack(side="left", padx=(0, 6))
            self.link_widgets.append(button)

    def _build_fpga(self, parent) -> None:
        self._paragraph(parent, "fpga_help")
        row = ttk.Frame(parent)
        row.pack(fill="x")
        row.columnconfigure(1, weight=1)
        self._path_row(row, 0, "Bitstream:", self.bitstream, self._browse_bitstream)
        actions = ttk.Frame(parent)
        actions.pack(anchor="w", pady=8)
        for text, command in (("Load (until power off)", lambda: self.program_fpga(False)),
                              ("Write to Flash (permanent)", lambda: self.program_fpga(True))):
            button = self._text(ttk.Button(actions, command=command), text)
            button.pack(side="left", padx=(0, 6))
            self.link_widgets.append(button)

    # --- browsing ---------------------------------------------------------------

    def _browse_card(self) -> None:
        folder = filedialog.askdirectory(initialdir=self.card.get() or "/Volumes")
        if folder:
            self.card.set(folder)

    def _browse_rom(self) -> None:
        name = filedialog.askopenfilename(filetypes=[("ROM", "*.rom *.bin"), (self.t("All files"), "*")])
        if name:
            self.rom.set(name)

    def _browse_bitstream(self) -> None:
        name = filedialog.askopenfilename(
            initialdir=str(Path(self.bitstream.get()).parent),
            filetypes=[(self.t("Bitstreams"), "*.fs"), (self.t("All files"), "*")])
        if name:
            self.bitstream.set(name)

    # --- ports --------------------------------------------------------------------

    def refresh_ports(self) -> None:
        sys.path.insert(0, str(TOOLS))
        from nanolynx_link import is_link_port, list_ports   # installs pyserial if needed
        ports = sorted(list_ports.comports(), key=lambda p: not is_link_port(p))
        names = [self.t("Automatic")] + [f"{p.device} - {p.description}" for p in ports]
        self.port_box.configure(values=names)
        current = self.port_value()
        if not current or not any(p.device == current for p in ports):
            self.port.set(self.t("Automatic"))
        if not ports:
            self._set_status("No port found")

    def port_value(self) -> str:
        value = self.port.get().split(" - ")[0].strip()
        return "" if value in ("", "Automatic", "Automatique") else value

    def link_command(self, *arguments: str) -> list[str]:
        command = [sys.executable, str(LINK)]
        if self.port_value():
            command += ["--port", self.port_value()]
        return command + list(arguments)

    # --- running tools --------------------------------------------------------------

    def _append(self, text: str) -> None:
        self.log.configure(state="normal")
        self.log.insert("end", text)
        self.log.see("end")
        self.log.configure(state="disabled")

    status_key = "Ready"

    def _set_status(self, key: str, suffix: str = "") -> None:
        """Status line from its English key, translated again on a language change."""
        self.status_key, self.status_suffix = key, suffix
        self.status.set(self.t(key) + suffix)

    def _spawn(self, command: list[str]) -> subprocess.Popen:
        # Popen stays on Tk's thread (macOS warns about fork from other threads).
        self._append("> " + " ".join(Path(c).name if i < 2 else c for i, c in enumerate(command)) + "\n")
        return subprocess.Popen(command, cwd=REPOSITORY, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                stdin=subprocess.DEVNULL, text=True, encoding="utf-8", errors="replace",
                                creationflags=CREATE_NO_WINDOW, env={**os.environ, "PYTHONUNBUFFERED": "1",
                                     # The pipe is read as UTF-8: on Windows Python would write cp1252.
                                     "PYTHONIOENCODING": "utf-8",
                                     "NANOLYNX_LANG": "fr" if self.language.get() == "Français" else "en"})

    def _read(self, process: subprocess.Popen, tag: str) -> None:
        def reader() -> None:
            assert process.stdout is not None
            buffer = ""
            while True:
                char = process.stdout.read(1)
                if not char:
                    break
                if char in "\r\n":
                    if buffer:
                        self.events.put(("line", buffer + ("\n" if char == "\n" else "")))
                    elif char == "\n":
                        self.events.put(("line", "\n"))
                    buffer = ""
                else:
                    buffer += char
            if buffer:
                self.events.put(("line", buffer + "\n"))
            self.events.put((tag, process.wait()))
        threading.Thread(target=reader, daemon=True).start()

    def run(self, commands: list[list[str]], title: str, done=None, uses_link: bool = True) -> None:
        if self.busy:
            return
        if uses_link and self._keyboard_active():
            messagebox.showinfo(self.t("NanoLynx Assistant"), self.t("Stop the keyboard first: it uses the link."))
            return
        self._save_settings()
        self.busy = True
        self.pending = [(command, None) for command in commands]
        self.pending[-1] = (commands[-1], done)
        self.progress.configure(mode="indeterminate")
        self.progress.start(12)
        self._set_status(title, "" if title.endswith("...") else "...")
        self._refresh_buttons()
        self._next()

    def _next(self) -> None:
        command, _ = self.pending[0]
        try:
            self._read(self._spawn(command), "done")
        except OSError as error:
            self._append(f"{error}\n")
            self._finish(False)

    def _finish(self, ok: bool) -> None:
        done = self.pending[0][1] if self.pending else None
        self.pending = []
        self.busy = False
        self.progress.stop()
        self.progress.configure(mode="determinate", value=100 if ok else 0)
        self._set_status("Done" if ok else "Failed (see the log)")
        self._refresh_buttons()
        if ok and done:
            done()

    def _poll(self) -> None:
        try:
            while True:
                kind, value = self.events.get_nowait()
                if kind == "line":
                    self._line(str(value))
                elif kind == "done":
                    if value == 0 and len(self.pending) > 1:
                        self.pending.pop(0)
                        self._next()
                    else:
                        self._finish(value == 0)
                elif kind == "keyboard_done":
                    self.keyboard = None
                    self._set_status("Keyboard stopped")
                    self._refresh_buttons()
        except queue.Empty:
            pass
        self.after(50, self._poll)

    def _line(self, line: str) -> None:
        match = re.search(r"(\d{1,3})%\s*$", line.strip())
        if match:
            self.progress.stop()
            self.progress.configure(mode="determinate", value=int(match.group(1)))
            if not line.endswith("\n"):
                return                       # progress updates do not fill the log
        if self.capture is not None:
            self.capture.append(line)
        self._append(line)

    capture: list[str] | None = None

    def _refresh_buttons(self) -> None:
        keyboard = self._keyboard_active()
        for widget in self.link_widgets:
            widget.configure(state="disabled" if self.busy or keyboard else "normal")
        self.start_button.configure(state="disabled" if self.busy or keyboard else "normal")
        self.stop_button.configure(state="normal" if keyboard else "disabled")

    # --- link actions ------------------------------------------------------------

    def check_link(self) -> None:
        self.run([self.link_command("status")], "Check the link")

    def _keyboard_active(self) -> bool:
        return self.keyboard is not None and self.keyboard.poll() is None

    def start_keyboard(self) -> None:
        if self._keyboard_active() or self.busy:
            return
        self._save_settings()
        self.stop_file.unlink(missing_ok=True)
        self._write_options()
        command = self.link_command("keyboard", "--stop-file", str(self.stop_file),
                                    "--option-file", str(OPTION_FILE))
        if not self.digits_first.get():
            command.append("--shifted-digits")
        if not self.capitals_first.get():
            command.append("--small-letters")
        try:
            self.keyboard = self._spawn(command)
        except OSError as error:
            self._append(f"{error}\n")
            return
        self._read(self.keyboard, "keyboard_done")
        # Windows still delivers the keys to this window: keep them off the buttons and fields.
        self.log.focus_set()
        self._set_status("Keyboard active: F6 or Stop gives it back")
        self._refresh_buttons()

    def _write_options(self) -> None:
        try:
            OPTION_FILE.write_text(json.dumps({"digits_first": self.digits_first.get(),
                                               "capitals_first": self.capitals_first.get()}),
                                   encoding="utf-8")
        except OSError as error:
            self._append(f"{error}\n")

    def _options_changed(self, *_args) -> None:
        # A running keyboard reads the option file again within 0.2 s.
        self._write_options()
        self._save_settings()

    def stop_keyboard(self) -> None:
        if self._keyboard_active():
            self.stop_file.touch()

    def show_keymap(self) -> None:
        command = [sys.executable, str(LINK), "keymap"]
        if not self.digits_first.get():
            command.append("--shifted-digits")
        if not self.capitals_first.get():
            command.append("--small-letters")
        self.run([command], "Show what each key gives", uses_link=False)

    def list_remote(self) -> None:
        if self.busy or self._keyboard_active():
            return
        self.capture = []

        def show() -> None:
            lines, self.capture = self.capture or [], None
            self.files.delete(*self.files.get_children())
            for line in lines:
                if line.startswith("["):
                    for entry in sorted(json.loads(line), key=lambda e: (not e["dir"], e["name"].lower())):
                        name = entry["name"] + ("/" if entry["dir"] else "")
                        self.files.insert("", "end", iid=entry["name"], text=name,
                                          values=("" if entry["dir"] else f"{entry['size']:,}".replace(",", " "),))
        # NanoQL/Drive1/Lynx is created when it does not exist yet.
        self.run([self.link_command("sd-list", REMOTE_FOLDER, "--json", "--create")], "Refresh", show)

    def send_files(self) -> None:
        names = filedialog.askopenfilenames(filetypes=[
            (self.t("Tapes and disks"), "*.tap *.TAP *.wav *.WAV *.ldf *.LDF"), (self.t("All files"), "*")])
        if names:
            commands = [self.link_command("sd-put", name, f"{REMOTE_FOLDER}/{Path(name).name}") for name in names]
            self.run(commands, "Send files...", self.list_remote)

    def remote_blank_disk(self) -> None:
        name = simpledialog.askstring(self.t("New blank disk..."), self.t("Disk name (8 characters, .LDF added):"),
                                      parent=self)
        name = re.sub(r"[^A-Za-z0-9_-]", "", name or "").upper()[:8]
        if not name:
            return
        local = Path(tempfile.gettempdir()) / f"{name}.LDF"
        self.run([[sys.executable, str(TOOLS / "make_blank_ldf.py"), "--force", str(local)],
                  self.link_command("sd-put", str(local), f"{REMOTE_FOLDER}/{name}.LDF")],
                 "New blank disk...", self.list_remote)

    def delete_remote(self) -> None:
        selected = [name for name in self.files.selection() if not self.files.item(name, "text").endswith("/")]
        if not selected or not messagebox.askyesno(
                self.t("Delete"), self.t("Delete {name} from the card?").format(name=", ".join(selected))):
            return
        self.run([self.link_command("sd-delete", f"{REMOTE_FOLDER}/{name}") for name in selected],
                 "Delete", self.list_remote)

    def program_fpga(self, flash: bool) -> None:
        path = Path(self.bitstream.get())
        if flash:
            if not messagebox.askyesno(self.t("Write to Flash (permanent)"),
                                       self.t("Replace the bitstream in the FPGA Flash with {name}?").format(
                                           name=path.name)):
                return
            self.run([self.link_command("fpga-flash", str(path), "--yes")], "Write to Flash (permanent)")
        else:
            self.run([self.link_command("fpga", str(path))], "Load (until power off)")

    # --- card in this computer -------------------------------------------------

    def prepare_card(self) -> None:
        if not self.card.get():
            messagebox.showinfo(self.t("Prepare the card"), self.t("Choose the card folder first."))
            return
        command = [sys.executable, str(TOOLS / "prepare_sd_card.py"), self.card.get(),
                   "--blank-disks", str(self.blank_disks.get())]
        if self.rom.get():
            command += ["--rom", self.rom.get()]
        self.run([command], "Prepare the card", uses_link=False)

    def create_blank_file(self) -> None:
        initial = Path(self.card.get()) / "Lynx" / "Disks" if self.card.get() else Path.home()
        name = filedialog.asksaveasfilename(initialdir=str(initial if initial.is_dir() else Path.home()),
                                            defaultextension=".LDF", initialfile="DISK.LDF",
                                            filetypes=[(self.t("Lynx disk"), "*.LDF *.ldf")])
        if name:
            self.run([[sys.executable, str(TOOLS / "make_blank_ldf.py"), "--force", name]],
                     "Create a blank disk file...", uses_link=False)

    def _close(self) -> None:
        self._save_settings()
        if self._keyboard_active():
            self.stop_file.touch()
            try:
                self.keyboard.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self.keyboard.terminate()
        self.destroy()


def main() -> int:
    Assistant().mainloop()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
