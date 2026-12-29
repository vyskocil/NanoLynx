#!/usr/bin/env python3
"""NanoLynx Assistant: the remote keyboard, the microSD, the FPGA and the BL616 of NanoLynx.

A small window over tools/nanolynx_link.py, tools/prepare_sd_card.py,
tools/make_blank_ldf.py and tools/nanolynx_bl616.py, after NanoQL Assistant,
keeping what the Lynx uses. The board's USB-C port goes to this computer and the
BL616 runs the NanoQL firmware (NanoQL Link), which the BL616 tab installs. The
tabs follow the order of a first installation. Python standard library only
(pyserial and pynput are installed by nanolynx_link.py when first needed).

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
BL616 = TOOLS / "nanolynx_bl616.py"
SETTINGS = Path(os.environ.get("APPDATA", Path.home())) / (
    "NanoLynx Assistant.json" if os.name == "nt" else ".nanolynx_assistant.json")
SCREENSHOT_FOLDER = Path.home() / "Pictures" / "NanoLynx"       # as nanolynx_link.py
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
        "Pour les jeux, « Touches par position » ne traduit plus rien : chaque touche appuie sur la "
        "touche du Lynx placée au même endroit sur un clavier QWERTY, et Shift passe tel quel.\n\n"
        "F6 rend le clavier à l'ordinateur, F12 ouvre le menu de NanoLynx, F10 réinitialise le Lynx. "
        "F11 enregistre l'écran du Lynx en PNG dans le dossier ci-dessous ; le Lynx est en pause pendant "
        "le transfert. "
        "Sur Mac, Terminal ou Python doit être autorisé dans Confidentialité et sécurité > "
        "Surveillance de l'entrée et Accessibilité."
    ),
    "Digits without Shift on the number row (as on the Lynx)":
        "Chiffres sans Shift sur la rangée du haut (comme sur le Lynx)",
    "Capital letters without Shift (as on the Lynx)":
        "Majuscules sans Shift pour les lettres (comme sur le Lynx)",
    "Keys by position, no translation (for games)":
        "Touches par position, sans traduction (pour les jeux)",
    "Start the keyboard": "Activer le clavier",
    "Stop the keyboard": "Arrêter le clavier",
    "Show what each key gives": "Afficher ce que donne chaque touche",
    "Screenshot folder (F11):": "Dossier des captures (F11) :",
    "Scanlines and smoothing of the F12 menu in the screenshots":
        "Scanlines et lissage du menu F12 dans les captures",
    "Card in this computer": "Carte dans l'ordinateur",
    "card_help": (
        "À faire à la première installation : sans la ROM du Lynx sur la microSD, NanoLynx ne démarre pas.\n"
        "1. Mettez la microSD (FAT32 ou exFAT) dans cet ordinateur et choisissez son dossier. Une carte de "
        "NanoQL convient, ses fichiers sont gardés.\n"
        "2. Choisissez le boot.rom de Lynx48_MiSTer ; le boot1.rom placé à côté est ajouté pour le Lynx 128K.\n"
        "3. « Préparer la carte », puis éjectez-la et remettez-la dans la Tang Nano 20K.\n"
        "4. Au premier démarrage : F12 > Machine > ROM > lynx_boot.rom."
    ),
    "Card folder:": "Dossier de la carte :",
    "Lynx ROM (Lynx48_MiSTer's boot.rom):": "ROM du Lynx (boot.rom de Lynx48_MiSTer) :",
    "Blank disks:": "Disquettes vierges :",
    "Browse...": "Parcourir...",
    "Prepare the card": "Préparer la carte",
    "Create a blank disk file...": "Créer un fichier disquette vierge...",
    "Card in NanoLynx (through NanoQL Link)": "Carte dans NanoLynx (par NanoQL Link)",
    "remote_help": (
        "Les fichiers vont dans le dossier Lynx de la carte, à part de ceux du QL : les cassettes "
        "(.TAP, .WAV) dans Lynx/Tapes, les disquettes (.LDF) dans Lynx/Disks. Un fichier du même nom "
        "est remplacé : ne remplacez pas la disquette dont le Lynx se sert. Il faut le firmware BL616 "
        "de NanoQL v0.3.10 ou plus récent. Il ne permet ni de lister ni de supprimer ces fichiers par "
        "la liaison : faites-le avec la carte dans l'ordinateur. Dans le menu F12, Tape ou Disk, "
        "ouvrez ces dossiers."
    ),
    "Send files...": "Envoyer des fichiers...",
    "New blank disk...": "Nouvelle disquette vierge...",
    "fpga_help": (
        "Charge un bitstream NanoLynx (.fs de Gowin) par NanoQL Link : à la première installation, puis à "
        "chaque nouvelle version de NanoLynx. « Charger » dure jusqu'à l'extinction de la carte ; « Écrire en "
        "Flash » remplace le bitstream avec lequel la carte démarre.\n\n"
        "Si NanoLynx tourne déjà et qu'aucun port NanoQL Link n'apparaît, appuyez brièvement sur S1."
    ),
    "Bitstream:": "Bitstream :",
    "Load (until power off)": "Charger (jusqu'à l'extinction)",
    "Write to Flash (permanent)": "Écrire en Flash (permanent)",
    "Replace the bitstream in the FPGA Flash with {name}?":
        "Remplacer le bitstream de la Flash du FPGA par {name} ?",
    "bl616_help": (
        "À faire seulement à la première installation, ou si une mise à jour de ce firmware est annoncée. "
        "Une nouvelle version de NanoLynx s'installe d'habitude par l'onglet FPGA seul. À la première "
        "installation, il faudra aussi écrire le FPGA, puis préparer la carte microSD dans cet ordinateur : "
        "voir les onglets FPGA et Carte microSD.\n\n"
        "Le BL616 est la deuxième puce de la carte. Avec le firmware de NanoQL (de pR-0000, avec son "
        "accord), il donne à NanoLynx le clavier USB, la microSD, le menu F12 et NanoQL Link. "
        "Ce firmware remplace celui de Sipeed : Gowin Programmer et "
        "openFPGALoader ne verront plus la carte, le FPGA se programme alors par l'onglet FPGA. "
        "« Remettre le programmateur Sipeed » fait le chemin inverse."
    ),
    "bl616_steps": (
        "1. Choisissez la révision, imprimée sous la carte (V3921 ou V3923).\n"
        "2. « Vérifier les fichiers » télécharge le firmware et l'outil d'écriture, sans rien écrire sur la carte.\n"
        "3. Débranchez la carte. Maintenez UPDATE (le bouton près de la prise HDMI), rebranchez le câble "
        "USB-C sur cet ordinateur, puis relâchez UPDATE.\n"
        "4. Le port qui apparaît est choisi ci-dessous ; sinon, choisissez-le.\n"
        "5. « Installer le firmware NanoQL », puis ne débranchez rien jusqu'à la fin."
    ),
    "Board revision:": "Révision de la carte :",
    "UPDATE mode port:": "Port du mode UPDATE :",
    "Local folder (optional):": "Dossier local (facultatif) :",
    "Check the files": "Vérifier les fichiers",
    "Install the NanoQL firmware": "Installer le firmware NanoQL",
    "Put the Sipeed programmer back": "Remettre le programmateur Sipeed",
    "Waiting for the board in UPDATE mode": "En attente du mode UPDATE",
    "New port chosen": "Nouveau port choisi",
    "NanoQL firmware running, not UPDATE mode": "Pas en mode UPDATE (NanoQL tourne)",
    "Sipeed programmer running, not UPDATE mode": "Pas en mode UPDATE (Sipeed tourne)",
    "Choose the board revision first: V3921 or V3923, printed under the board.":
        "Choisissez d'abord la révision de la carte : V3921 ou V3923, imprimée sous la carte.",
    "Choose the UPDATE mode port first.": "Choisissez d'abord le port du mode UPDATE.",
    "bl616_confirm_nanoql": (
        "Écrire le firmware NanoQL dans le BL616 ?\n\nCarte : révision {revision}, port {port}.\n\n"
        "Le firmware actuel du BL616 est effacé, sans copie. Gowin Programmer et openFPGALoader ne verront "
        "plus la carte. Le FPGA et la microSD ne changent pas.\n\nNe débranchez pas la carte avant la fin."
    ),
    "bl616_confirm_sipeed": (
        "Remettre le programmateur Sipeed dans le BL616 ?\n\nCarte : révision {revision}, port {port}.\n\n"
        "Le firmware NanoQL est effacé : NanoQL Link, donc cet Assistant, ne marchera plus avec la carte. "
        "Le FPGA et la microSD ne changent pas.\n\nNe débranchez pas la carte avant la fin."
    ),
    "The BL616 is being written: wait for the end before closing.":
        "Le BL616 est en cours d'écriture : attendez la fin avant de fermer.",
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
    "Waiting for the board in UPDATE mode": "Waiting for UPDATE mode",
    "NanoQL firmware running, not UPDATE mode": "Not in UPDATE mode (NanoQL runs)",
    "Sipeed programmer running, not UPDATE mode": "Not in UPDATE mode (Sipeed runs)",
    "keyboard_help": (
        "This computer's keyboard types on the Lynx through NanoQL Link, like a USB keyboard on the "
        "board. Each key gives the character printed on it, in this computer's layout (AZERTY or "
        "QWERTY, Mac or PC). Letters are the Lynx's: capitals without Shift, small letters with Shift "
        "(or the other way round, box unticked below). "
        "A character the Lynx does not have gives the other one of its key: é/2 always types 2, "
        "ù/% always %.\n\n"
        "For games, \"Keys by position\" translates nothing: each key presses the Lynx key at the "
        "same place on a QWERTY keyboard, and Shift passes as it is.\n\n"
        "F6 gives the keyboard back to the computer, F12 opens the NanoLynx menu, F10 resets the Lynx. "
        "F11 saves the Lynx screen as PNG in the folder below; the Lynx is paused during the transfer. "
        "On a Mac, Terminal or Python must be allowed under Privacy & Security > Input Monitoring "
        "and Accessibility."
    ),
    "card_help": (
        "For the first installation: without the Lynx ROM on the microSD, NanoLynx does not start.\n"
        "1. Put the microSD (FAT32 or exFAT) in this computer and choose its folder. A NanoQL card will do, "
        "its files are kept.\n"
        "2. Choose Lynx48_MiSTer's boot.rom; the boot1.rom next to it is added for the Lynx 128K.\n"
        "3. \"Prepare the card\", then eject it and put it back in the Tang Nano 20K.\n"
        "4. On the first start: F12 > Machine > ROM > lynx_boot.rom."
    ),
    "remote_help": (
        "The files go to the Lynx folder of the card, apart from the QL's: tapes (.TAP, .WAV) to "
        "Lynx/Tapes, disks (.LDF) to Lynx/Disks. A file of the same name is replaced: do not replace "
        "the disk the Lynx is using. This needs the BL616 firmware of NanoQL v0.3.10 or later. It "
        "can neither list nor delete these files over the link: do that with the card in the "
        "computer. In the F12 menu, Tape or Disk, open these folders."
    ),
    "fpga_help": (
        "Load a NanoLynx bitstream (.fs from Gowin) through NanoQL Link: at the first installation, then "
        "for each new version of NanoLynx. \"Load\" lasts until the board is switched off; \"Write to "
        "Flash\" replaces the bitstream the board starts with.\n\n"
        "If NanoLynx already runs and no NanoQL Link port appears, press S1 briefly."
    ),
    "bl616_help": (
        "Only for the first installation, or when an update of this firmware is announced. A new version of "
        "NanoLynx is usually installed from the FPGA tab alone. The first installation also needs the FPGA "
        "written, then the microSD card prepared in this computer: see the FPGA and microSD card tabs.\n\n"
        "The BL616 is the board's second chip. With NanoQL's firmware (by pR-0000, with their consent) it "
        "gives NanoLynx the USB keyboard, the microSD, the F12 menu and NanoQL Link. This firmware replaces Sipeed's: Gowin Programmer and openFPGALoader will no "
        "longer see the board, and the FPGA is then programmed from the FPGA tab. \"Put the Sipeed "
        "programmer back\" goes the other way."
    ),
    "bl616_steps": (
        "1. Choose the revision, printed under the board (V3921 or V3923).\n"
        "2. \"Check the files\" downloads the firmware and the writing tool, and writes nothing to the board.\n"
        "3. Unplug the board. Hold UPDATE (the button near the HDMI socket), plug the USB-C cable back into "
        "this computer, then release UPDATE.\n"
        "4. The port that appears is chosen below; otherwise, choose it.\n"
        "5. \"Install the NanoQL firmware\", then unplug nothing until the end."
    ),
    "bl616_confirm_nanoql": (
        "Write the NanoQL firmware to the BL616?\n\nBoard: revision {revision}, port {port}.\n\n"
        "The BL616's present firmware is erased, without a copy. Gowin Programmer and openFPGALoader will no "
        "longer see the board. The FPGA and the microSD do not change.\n\nDo not unplug the board before the end."
    ),
    "bl616_confirm_sipeed": (
        "Put the Sipeed programmer back in the BL616?\n\nBoard: revision {revision}, port {port}.\n\n"
        "The NanoQL firmware is erased: NanoQL Link, and so this Assistant, will no longer work with the "
        "board. The FPGA and the microSD do not change.\n\nDo not unplug the board before the end."
    ),
}


class Assistant(tk.Tk):
    def __init__(self) -> None:
        super().__init__()
        self.settings = self._load_settings()
        self.system_language = "Français" if system_is_french() else "English"
        self.language = tk.StringVar(value=self.settings.get("language") or self.system_language)
        self.port = tk.StringVar(value=self.settings.get("port", ""))
        self.digits_first = tk.BooleanVar(value=self.settings.get("digits_first", True))
        self.digits_first.trace_add("write", self._options_changed)
        self.capitals_first = tk.BooleanVar(value=self.settings.get("capitals_first", True))
        self.capitals_first.trace_add("write", self._options_changed)
        self.positional = tk.BooleanVar(value=self.settings.get("positional", False))
        self.positional.trace_add("write", self._options_changed)
        self.screenshot_folder = tk.StringVar(
            value=self.settings.get("screenshot_folder") or str(SCREENSHOT_FOLDER))
        self.screenshot_folder.trace_add("write", self._options_changed)
        self.screenshot_effects = tk.BooleanVar(value=self.settings.get("screenshot_effects", True))
        self.screenshot_effects.trace_add("write", self._options_changed)
        default_rom = REPOSITORY.parent / "Lynx48_MiSTer" / "roms" / "boot.rom"
        self.card = tk.StringVar(value=self.settings.get("card", ""))
        self.rom = tk.StringVar(value=self.settings.get(
            "rom", str(default_rom) if default_rom.is_file() else ""))
        self.blank_disks = tk.IntVar(value=self.settings.get("blank_disks", 2))
        self.bitstream = tk.StringVar(value=self.settings.get(
            "bitstream", str(REPOSITORY / "impl" / "pnr" / "NanoLynx.fs")))
        self.revision = tk.StringVar(value=self.settings.get("revision", ""))
        self.firmware_folder = tk.StringVar(value=self.settings.get("firmware_folder", ""))
        self.update_port = tk.StringVar()
        self.update_state = tk.StringVar()
        self.update_state_key = "Waiting for the board in UPDATE mode"
        self.known_ports: set[tuple] | None = None      # USB serial ports at the last look
        self.new_port = ""                              # the one that appeared since
        self.writing_bl616 = False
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
        self.after(500, self._watch_update_port)

    # --- settings and language ----------------------------------------------

    def _load_settings(self) -> dict:
        try:
            return json.loads(SETTINGS.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return {}

    def _save_settings(self) -> None:
        # Only a choice that differs is kept: otherwise the window follows the system's language.
        language = "" if self.language.get() == self.system_language else self.language.get()
        values = {"language": language, "port": self.port_value(),
                  "digits_first": self.digits_first.get(), "capitals_first": self.capitals_first.get(),
                  "positional": self.positional.get(),
                  "screenshot_folder": self.screenshot_folder.get().strip(),
                  "screenshot_effects": self.screenshot_effects.get(),
                  "card": self.card.get(),
                  "rom": self.rom.get(), "blank_disks": self.blank_disks.get(),
                  "bitstream": self.bitstream.get(),
                  "revision": self.revision.get(), "firmware_folder": self.firmware_folder.get()}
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
        self.update_state.set(self.t(self.update_state_key))
        current = self.port_value()
        self.port_box.configure(values=[self.t("Automatic")] + list(self.port_box.cget("values"))[1:])
        if not current:
            self.port.set(self.t("Automatic"))

    # --- window ---------------------------------------------------------------

    def _build(self) -> None:
        self.geometry(f"900x{max(640, min(820, self.winfo_screenheight() - 120))}")
        self.minsize(820, 640)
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

        bottom = ttk.Frame(self, padding=(10, 6))
        bottom.pack(side="bottom", fill="x")          # before the panes, which take the rest
        self.progress = ttk.Progressbar(bottom, length=180, maximum=100)
        self.progress.pack(side="right")
        ttk.Label(bottom, textvariable=self.status).pack(side="left")

        panes = ttk.PanedWindow(self, orient="vertical")
        panes.pack(fill="both", expand=True, padx=10)
        self.notebook = ttk.Notebook(panes)
        panes.add(self.notebook, weight=3)
        bl616, fpga, card, keyboard = (ttk.Frame(self.notebook, padding=10) for _ in range(4))
        # The order of a first installation.
        for frame, title in ((bl616, "BL616"), (fpga, "FPGA"), (card, "microSD card"), (keyboard, "Keyboard")):
            self.notebook.add(frame, text=title)
            self.texts.append((frame, "tab", title))
        self._build_bl616(bl616)
        self._build_fpga(fpga)
        self._build_card(card)
        self._build_keyboard(keyboard)

        log_frame = ttk.Frame(panes)
        panes.add(log_frame, weight=2)
        self.log = tk.Text(log_frame, height=8, wrap="word", state="disabled",
                           font=("Menlo" if platform.system() == "Darwin" else "Consolas", 10))
        scroll = ttk.Scrollbar(log_frame, command=self.log.yview)
        self.log.configure(yscrollcommand=scroll.set)
        scroll.pack(side="right", fill="y")
        self.log.pack(fill="both", expand=True)

    def _paragraph(self, parent, key: str) -> None:
        label = self._text(ttk.Label(parent, justify="left", wraplength=820), key)
        label.pack(fill="x", pady=(0, 8))

        def wrap(event) -> None:
            width = max(300, event.width - 40)
            if int(str(label.cget("wraplength")) or 0) != width:   # no resize loop
                label.configure(wraplength=width)
        parent.bind("<Configure>", wrap, add="+")

    def _build_keyboard(self, parent) -> None:
        self._paragraph(parent, "keyboard_help")
        self.translation_boxes = [
            self._text(ttk.Checkbutton(parent, variable=self.digits_first),
                       "Digits without Shift on the number row (as on the Lynx)"),
            self._text(ttk.Checkbutton(parent, variable=self.capitals_first),
                       "Capital letters without Shift (as on the Lynx)"),
        ]
        for box in self.translation_boxes:
            box.pack(anchor="w", pady=4)
        self._text(ttk.Checkbutton(parent, variable=self.positional),
                   "Keys by position, no translation (for games)").pack(anchor="w", pady=4)
        self._grey_translation()
        folder = ttk.Frame(parent)
        folder.pack(fill="x", pady=4)
        folder.columnconfigure(1, weight=1)
        self._path_row(folder, 0, "Screenshot folder (F11):", self.screenshot_folder, self._browse_screenshots)
        self._text(ttk.Checkbutton(parent, variable=self.screenshot_effects),
                   "Scanlines and smoothing of the F12 menu in the screenshots").pack(anchor="w", pady=4)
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
        self._paragraph(local, "card_help")
        rows = ttk.Frame(local)
        rows.pack(fill="x")
        rows.columnconfigure(1, weight=1)
        self._path_row(rows, 0, "Card folder:", self.card, self._browse_card)
        self._path_row(rows, 1, "Lynx ROM (Lynx48_MiSTer's boot.rom):", self.rom, self._browse_rom)
        self._text(ttk.Label(rows), "Blank disks:").grid(row=2, column=0, sticky="w", pady=2)
        ttk.Spinbox(rows, from_=0, to=9, width=4, textvariable=self.blank_disks).grid(
            row=2, column=1, sticky="w", padx=4)
        actions = ttk.Frame(local)
        actions.pack(anchor="w", pady=(6, 0))
        self._text(ttk.Button(actions, command=self.prepare_card), "Prepare the card").pack(side="left")
        self._text(ttk.Button(actions, command=self.create_blank_file),
                   "Create a blank disk file...").pack(side="left", padx=6)

        remote = self._text(ttk.LabelFrame(parent, padding=8), "Card in NanoLynx (through NanoQL Link)")
        remote.pack(fill="both", expand=True, pady=(10, 0))
        self._paragraph(remote, "remote_help")
        actions = ttk.Frame(remote)
        actions.pack(anchor="w", pady=(6, 0))
        for text, command in (("Send files...", self.send_files),
                              ("New blank disk...", self.remote_blank_disk)):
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

    def _build_bl616(self, parent) -> None:
        self.bl616_tab = parent
        self._paragraph(parent, "bl616_help")
        self._paragraph(parent, "bl616_steps")
        rows = ttk.Frame(parent)
        rows.pack(fill="x")
        rows.columnconfigure(1, weight=1)
        self._text(ttk.Label(rows), "Board revision:").grid(row=0, column=0, sticky="w", pady=2)
        choice = ttk.Frame(rows)
        choice.grid(row=0, column=1, sticky="w", padx=4)
        for revision in ("3921", "3923"):
            ttk.Radiobutton(choice, text=f"V{revision}", value=revision, variable=self.revision).pack(
                side="left", padx=(0, 12))
        self._text(ttk.Label(rows), "UPDATE mode port:").grid(row=1, column=0, sticky="w", pady=2)
        port = ttk.Frame(rows)
        port.grid(row=1, column=1, columnspan=2, sticky="ew", padx=4)
        self.update_port_box = ttk.Combobox(port, textvariable=self.update_port, width=26)
        self.update_port_box.pack(side="left")
        ttk.Label(port, textvariable=self.update_state).pack(side="left", padx=8)
        self._path_row(rows, 2, "Local folder (optional):", self.firmware_folder, self._browse_firmware)
        actions = ttk.Frame(parent)
        actions.pack(anchor="w", pady=8)
        for text, command in (("Check the files", self.check_bl616),
                              ("Install the NanoQL firmware", lambda: self.write_bl616("nanoql")),
                              ("Put the Sipeed programmer back", lambda: self.write_bl616("sipeed"))):
            button = self._text(ttk.Button(actions, command=command), text)
            button.pack(side="left", padx=(0, 6))
            self.link_widgets.append(button)

    # --- browsing ---------------------------------------------------------------

    def _browse_card(self) -> None:
        folder = filedialog.askdirectory(initialdir=self.card.get() or "/Volumes")
        if folder:
            self.card.set(folder)

    def _browse_screenshots(self) -> None:
        folder = filedialog.askdirectory(initialdir=self._screenshot_folder())
        if folder:
            self.screenshot_folder.set(folder)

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

    def _browse_firmware(self) -> None:
        folder = filedialog.askdirectory(initialdir=self.firmware_folder.get() or str(Path.home()))
        if folder:
            self.firmware_folder.set(folder)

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
            process.stdout.reconfigure(newline="")     # keep \r, which marks progress updates
            buffer, carriage = "", False
            while True:
                char = process.stdout.read(1)
                if not char:
                    break
                if carriage and char != "\n" and buffer:
                    self.events.put(("line", buffer))
                    buffer = ""
                carriage = char == "\r"
                if char == "\n":                        # also after \r, on Windows
                    self.events.put(("line", buffer + "\n"))
                    buffer = ""
                elif not carriage:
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
        self.writing_bl616 = False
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
        self._append(line)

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
                                    "--option-file", str(OPTION_FILE),
                                    *self._screenshot_options(), *self._keyboard_options())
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

    def _keyboard_options(self) -> list[str]:
        options = []
        if not self.digits_first.get():
            options.append("--shifted-digits")
        if not self.capitals_first.get():
            options.append("--small-letters")
        if self.positional.get():
            options.append("--positional")
        return options

    def _screenshot_options(self) -> list[str]:
        return ["--screenshot-folder", self._screenshot_folder(),
                *([] if self.screenshot_effects.get() else ["--plain"])]

    def _screenshot_folder(self) -> str:
        return self.screenshot_folder.get().strip() or str(SCREENSHOT_FOLDER)

    def _write_options(self) -> None:
        try:
            OPTION_FILE.write_text(json.dumps({"digits_first": self.digits_first.get(),
                                               "capitals_first": self.capitals_first.get(),
                                               "positional": self.positional.get(),
                                               "screenshot_folder": self._screenshot_folder(),
                                               "screenshot_effects": self.screenshot_effects.get()}),
                                   encoding="utf-8")
        except OSError as error:
            self._append(f"{error}\n")

    def _grey_translation(self) -> None:
        # By position, nothing is translated: the two translation options do not apply.
        state = "disabled" if self.positional.get() else "!disabled"
        for box in getattr(self, "translation_boxes", ()):
            box.state([state])

    def _options_changed(self, *_args) -> None:
        # A running keyboard reads the option file again within 0.2 s.
        self._grey_translation()
        self._write_options()
        self._save_settings()

    def stop_keyboard(self) -> None:
        if self._keyboard_active():
            self.stop_file.touch()

    def show_keymap(self) -> None:
        command = [sys.executable, str(LINK), "keymap", *self._keyboard_options()]
        self.run([command], "Show what each key gives", uses_link=False)

    def send_files(self) -> None:
        names = filedialog.askopenfilenames(filetypes=[
            (self.t("Tapes and disks"), "*.tap *.TAP *.wav *.WAV *.ldf *.LDF"), (self.t("All files"), "*")])
        if names:
            # Tapes to /Lynx/Tapes, disks to /Lynx/Disks: one link session for all of them.
            self.run([self.link_command("lynx-put", *names)], "Send files...")

    def remote_blank_disk(self) -> None:
        name = simpledialog.askstring(self.t("New blank disk..."), self.t("Disk name (8 characters, .LDF added):"),
                                      parent=self)
        name = re.sub(r"[^A-Za-z0-9_-]", "", name or "").upper()[:8]
        if not name:
            return
        local = Path(tempfile.gettempdir()) / f"{name}.LDF"
        self.run([[sys.executable, str(TOOLS / "make_blank_ldf.py"), "--force", str(local)],
                  self.link_command("lynx-put", str(local))],
                 "New blank disk...")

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

    # --- BL616 firmware ----------------------------------------------------------

    def _watch_update_port(self) -> None:
        """While its tab is open, sees the port of UPDATE mode appear and chooses it."""
        if self.known_ports is None or (not self.busy and self.notebook.select() == str(self.bl616_tab)):
            from nanolynx_link import list_ports
            try:
                self._update_ports(list(list_ports.comports()))
            except OSError:
                pass                                 # a port going away while it is read
        self.after(1000, self._watch_update_port)

    def _update_ports(self, ports: list) -> None:
        from nanolynx_bl616 import not_update_mode
        ports = [port for port in ports if port.vid is not None]            # USB ports only
        labels = {(port.device, port.vid, port.pid): f"{port.device} - {port.description}"
                  for port in ports if not_update_mode(port) is None}
        self.update_port_box.configure(values=list(labels.values()))
        present = {(port.device, port.vid, port.pid) for port in ports}
        before = present if self.known_ports is None else self.known_ports
        self.known_ports = present
        if self.update_port_value() in {key[0] for key in before - present}:
            self.update_port.set("")
        new = [key for key in labels if key not in before]
        if len(new) == 1:
            self.update_port.set(labels[new[0]])
            self.new_port = new[0][0]
        if self.update_port_value():
            self.update_state_key = "New port chosen" if self.update_port_value() == self.new_port else ""
        else:
            running = [reason for reason in map(not_update_mode, ports) if reason]
            self.update_state_key = running[0] if running else "Waiting for the board in UPDATE mode"
        self.update_state.set(self.t(self.update_state_key))

    def update_port_value(self) -> str:
        return self.update_port.get().split(" - ")[0].strip()

    def _bl616_command(self, action: str, *arguments: str) -> list[str] | None:
        if self.revision.get() not in ("3921", "3923"):
            messagebox.showinfo("BL616", self.t(
                "Choose the board revision first: V3921 or V3923, printed under the board."))
            return None
        command = [sys.executable, str(BL616), action, "--revision", self.revision.get(), *arguments]
        if self.firmware_folder.get().strip():
            command += ["--folder", self.firmware_folder.get().strip()]
        return command

    def check_bl616(self) -> None:
        command = self._bl616_command("check")
        if command:
            self.run([command], "Check the files", uses_link=False)

    def write_bl616(self, profile: str) -> None:
        port = self.update_port_value()
        command = self._bl616_command("flash", "--profile", profile, "--port", port, "--yes")
        if not command:
            return
        if not port:
            messagebox.showinfo("BL616", self.t("Choose the UPDATE mode port first."))
            return
        if not messagebox.askyesno("BL616", self.t(f"bl616_confirm_{profile}").format(
                revision=self.revision.get(), port=port), icon="warning", default="no"):
            return
        self.run([command], "Install the NanoQL firmware" if profile == "nanoql"
                 else "Put the Sipeed programmer back")
        self.writing_bl616 = self.busy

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
        if self.writing_bl616:
            messagebox.showwarning("BL616", self.t("The BL616 is being written: wait for the end before closing."))
            return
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
