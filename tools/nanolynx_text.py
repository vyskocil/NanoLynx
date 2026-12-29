"""French and English messages of the NanoLynx tools.

The language is NANOLYNX_LANG (fr or en, set by NanoLynx Assistant from its
own choice), otherwise the system's: macOS's first preferred language,
Windows's display language, or LANG.
SPDX-License-Identifier: GPL-3.0-or-later
"""

from __future__ import annotations

import locale
import os
import platform
import re
import subprocess


def system_is_french() -> bool:
    if platform.system() == "Darwin":
        # A Terminal often has LANG unset or English: the system's own choice wins.
        try:
            languages = subprocess.run(["defaults", "read", "-g", "AppleLanguages"],
                                       capture_output=True, text=True, timeout=2).stdout
            first = re.search(r"([A-Za-z]{2})[-_A-Za-z]*", languages)
            if first:
                return first.group(1).lower() == "fr"
        except (OSError, subprocess.SubprocessError):
            pass
    if os.name == "nt":
        try:
            import ctypes
            return (ctypes.windll.kernel32.GetUserDefaultUILanguage() & 0x3FF) == 0x0C
        except (AttributeError, OSError):
            pass
    try:
        language = locale.getlocale()[0] or os.environ.get("LANG", "")
    except ValueError:
        language = os.environ.get("LANG", "")
    return language.lower().startswith("fr")


_choice = os.environ.get("NANOLYNX_LANG", "").lower()
FRENCH_OUTPUT = _choice.startswith("fr") if _choice else system_is_french()

FR = {
    # nanolynx_link.py
    "No NanoQL Link port: connect the Tang Nano 20K's USB-C port to this computer "
    "(BL616 with the NanoQL firmware), or give --port.":
        "Aucun port NanoQL Link : branchez le port USB-C de la Tang Nano 20K sur cet ordinateur "
        "(BL616 avec le firmware NanoQL), ou indiquez --port.",
    "Several NanoQL Link ports were found: give --port.":
        "Plusieurs ports NanoQL Link trouvés : indiquez --port.",
    "A path inside NanoQL/Drive1 is required.": "Il faut un chemin dans NanoQL/Drive1.",
    "Paths cannot contain empty, '.' or '..' components.":
        "Un chemin ne peut pas contenir d'élément vide, « . » ou « .. ».",
    "Paths support printable ASCII characters only.":
        "Les chemins n'acceptent que des caractères ASCII imprimables.",
    "The path contains a character FAT does not accept.":
        "Le chemin contient un caractère refusé par FAT.",
    "The path cannot exceed 200 characters.": "Le chemin ne peut pas dépasser 200 caractères.",
    "NanoQL Link disconnected; waiting for the serial port...":
        "NanoQL Link déconnecté ; attente du port série...",
    "NanoQL Link reconnected.": "NanoQL Link reconnecté.",
    "NanoQL Link did not return on {port}.": "NanoQL Link n'est pas revenu sur {port}.",
    "Missing or invalid response from the BL616: is the NanoQL firmware installed "
    "(FPGA Companion alone has no link)?":
        "Réponse absente ou invalide du BL616 : le firmware NanoQL est-il installé "
        "(FPGA Companion seul n'a pas de liaison) ?",
    "Incomplete link response.": "Réponse incomplète de la liaison.",
    "Invalid link version or sequence.": "Version ou séquence de liaison invalide.",
    "Invalid link CRC.": "CRC de liaison invalide.",
    "The BL616 firmware rejected the request: {detail}.":
        "Le firmware du BL616 a refusé la demande : {detail}.",
    "This BL616 firmware has no microSD file access.":
        "Ce firmware du BL616 ne donne pas accès aux fichiers de la microSD.",
    "Sending {name} to {path} ({size} bytes)...":
        "Envoi de {name} vers {path} ({size} octets)...",
    "This BL616 firmware only writes inside NanoQL/Drive1: update it with "
    "NanoLynx Assistant, BL616 tab (NanoQL v0.3.10 or later).":
        "Ce firmware du BL616 n'écrit que dans NanoQL/Drive1 : mettez-le à jour avec "
        "l'Assistant NanoLynx, onglet BL616 (NanoQL v0.3.10 ou plus récent).",
    "Files can be sent to /Lynx on the card.": "Les fichiers peuvent être envoyés dans /Lynx sur la carte.",
    "Give either a NanoQL/Drive1 path or --card-folder.":
        "Donnez soit un chemin dans NanoQL/Drive1, soit --card-folder.",
    "microSD upload": "Envoi sur la microSD",
    "The microSD did not finish writing the file.": "La microSD n'a pas fini d'écrire le fichier.",
    "The file on the microSD has a different size or CRC32.":
        "Le fichier sur la microSD n'a pas la même taille ou le même CRC32.",
    "Size and CRC32 verified.": "Taille et CRC32 vérifiés.",
    "FPGA transfer": "Transfert vers le FPGA",
    "Programming and verifying FPGA Flash": "Écriture et vérification de la Flash du FPGA",
    "FPGA configuration Flash: JEDEC 0x{jedec:06x}.": "Flash de configuration du FPGA : JEDEC 0x{jedec:06x}.",
    "{error} Flash diagnostic: {detail}.": "{error} Diagnostic de la Flash : {detail}.",
    "{name} is a BL616 firmware, not an FPGA bitstream.":
        "{name} est un firmware du BL616, pas un bitstream du FPGA.",
    "{name} is not a Tang Nano 20K bitstream (size {size}).":
        "{name} n'est pas un bitstream de Tang Nano 20K (taille {size}).",
    "{name} is not a Gowin bitstream (no preamble).": "{name} n'est pas un bitstream Gowin (pas de préambule).",
    "{name} is not for the Tang Nano 20K's GW2AR-18.": "{name} n'est pas pour le GW2AR-18 de la Tang Nano 20K.",
    "{name} is not a Tang Nano 20K Gowin .fs file.": "{name} n'est pas un fichier .fs Gowin de Tang Nano 20K.",
    "No Gowin CheckSum in {name}.": "Pas de CheckSum Gowin dans {name}.",
    "The bitstream data in {name} is damaged.": "Les données du bitstream de {name} sont abîmées.",
    "File not found: {name}": "Fichier introuvable : {name}",
    "macOS did not give the keyboard layout.": "macOS n'a pas donné la disposition du clavier.",
    "NanoLynx keyboard active: F6 stops, F11 saves a screenshot, F12 opens the NanoLynx menu, "
    "F10 resets the Lynx.":
        "Clavier NanoLynx actif : F6 l'arrête, F11 enregistre une capture d'écran, F12 ouvre le menu de "
        "NanoLynx, F10 réinitialise le Lynx.",
    "Screenshot folder: {path}": "Dossier des captures : {path}",
    "F11: screenshot, the Lynx and the keyboard wait...":
        "F11 : capture d'écran, le Lynx et le clavier attendent...",
    "Screenshot transfer": "Transfert de la capture",
    "Screenshot saved: {path}": "Capture enregistrée : {path}",
    "Screenshot failed: {error}": "Échec de la capture : {error}",
    "This NanoLynx bitstream has no screenshots: write the latest NanoLynx.fs "
    "with NanoLynx Assistant, FPGA tab.":
        "Ce bitstream de NanoLynx ne fait pas de captures d'écran : écrivez le dernier NanoLynx.fs avec "
        "l'Assistant NanoLynx, onglet FPGA.",
    "The Lynx gives no picture: has it started?": "Le Lynx ne donne pas d'image : a-t-il démarré ?",
    "The Lynx started again during the screenshot: try again.":
        "Le Lynx est reparti pendant la capture : recommencez.",
    "The screenshot could not be read completely: try again.":
        "La capture n'a pas pu être lue en entier : recommencez.",
    "Number row: digits without Shift.": "Rangée du haut : chiffres sans Shift.",
    "Number row: as on this computer.": "Rangée du haut : comme sur cet ordinateur.",
    "Letters: capitals without Shift.": "Lettres : majuscules sans Shift.",
    "Letters: small letters without Shift.": "Lettres : minuscules sans Shift.",
    "Keys by position, no translation.": "Touches par position, sans traduction.",
    "Keys translated by this computer's layout.": "Touches traduites par la disposition de cet ordinateur.",
    "NanoLynx keyboard stopped.": "Clavier NanoLynx arrêté.",
    "macOS has not allowed keyboard monitoring. In System Settings > Privacy & Security, allow "
    "Terminal (or {python}) under Input Monitoring and Accessibility, then start again.":
        "macOS n'a pas autorisé la surveillance du clavier. Dans Réglages Système > Confidentialité "
        "et sécurité, autorisez Terminal (ou {python}) dans Surveillance de l'entrée et Accessibilité, "
        "puis recommencez.",
    "The remote keyboard supports macOS and Windows.": "Le clavier distant fonctionne sous macOS et Windows.",
    "The keyboard layout can be read on macOS and Windows.":
        "La disposition du clavier se lit sous macOS et Windows.",
    "key   alone  Shift  AltGr/Option  Shift+AltGr": "touche seule  Shift  AltGr/Option  Shift+AltGr",
    "space": "espace",
    "key 0x{usage:02x}": "touche 0x{usage:02x}",
    "Replace the bitstream in the FPGA Flash? [y/N] ": "Remplacer le bitstream de la Flash du FPGA ? [o/N] ",
    "NanoQL Link on {port}: the BL616 firmware answers (build {build}).":
        "NanoQL Link sur {port} : le firmware du BL616 répond (version {build}).",
    "microSD NanoQL/Drive1: {count} entries.": "microSD NanoQL/Drive1 : {count} éléments.",
    "Deleted NanoQL/Drive1/{path}.": "NanoQL/Drive1/{path} supprimé.",
    "Created NanoQL/Drive1/{path}.": "NanoQL/Drive1/{path} créé.",
    "Loading into the FPGA needs the .fs file (its Gowin checksum).":
        "Le chargement dans le FPGA demande le fichier .fs (pour son checksum Gowin).",
    "Sending {size} bytes to the FPGA...": "Envoi de {size} octets au FPGA...",
    "FPGA loaded: NanoLynx is starting (until power off).":
        "FPGA chargé : NanoLynx démarre (jusqu'à l'extinction).",
    "Writing the FPGA Flash: do not unplug the board.":
        "Écriture de la Flash du FPGA : ne débranchez pas la carte.",
    "FPGA Flash written and verified in {seconds:.0f} s. The board restarts; the serial port "
    "disappearing is normal.":
        "Flash du FPGA écrite et vérifiée en {seconds:.0f} s. La carte redémarre ; la disparition "
        "du port série est normale.",
    "Error: {error}": "Erreur : {error}",
    "The BL616 is not answering (busy with the microSD?): waiting...":
        "Le BL616 ne répond plus (occupé avec la microSD ?) : attente...",
    "The BL616 answers again.": "Le BL616 répond de nouveau.",
    "This Python's pyserial is hidden by the package \"serial\". Repair it with:\n"
    "{python} -m pip install --force-reinstall pyserial":
        "Le pyserial de ce Python est masqué par le paquet « serial ». Réparez-le avec :\n"
        "{python} -m pip install --force-reinstall pyserial",
    # nanolynx_bl616.py
    "Downloading {url}": "Téléchargement de {url}",
    "Download failed ({detail}). Check the Internet connection, or give a folder that "
    "already holds {name}.":
        "Échec du téléchargement ({detail}). Vérifiez la connexion à Internet, ou indiquez un dossier "
        "qui contient déjà {name}.",
    "{name}: the downloaded file is not the expected one (size or SHA-256). "
    "Nothing was written to the board.":
        "{name} : le fichier téléchargé n'est pas celui attendu (taille ou SHA-256). "
        "Rien n'a été écrit sur la carte.",
    "{folder} is not a folder.": "{folder} n'est pas un dossier.",
    "{name} is not in {folder} (searched by size and SHA-256, version {version}).":
        "{name} n'est pas dans {folder} (recherche par taille et SHA-256, version {version}).",
    "Verified: {name} ({size} bytes, SHA-256 {sha}...)": "Vérifié : {name} ({size} octets, SHA-256 {sha}...)",
    "The file for address 0x{address:x} is not a BL616 firmware.":
        "Le fichier pour l'adresse 0x{address:x} n'est pas un firmware du BL616.",
    "The firmware files overlap at address 0x{address:x}.":
        "Les fichiers du firmware se chevauchent à l'adresse 0x{address:x}.",
    "Image ready: {size} bytes from address 0 (SHA-256 {sha}...)":
        "Image prête : {size} octets à partir de l'adresse 0 (SHA-256 {sha}...)",
    "Installing {package}...": "Installation de {package}...",
    "{package} could not be installed. Try:\n{python} -m pip install {package}":
        "{package} n'a pas pu être installé. Essayez :\n{python} -m pip install {package}",
    "Bouffalo Lab's tool does not start in this Python: {detail}":
        "L'outil de Bouffalo Lab ne démarre pas dans ce Python : {detail}",
    "Bouffalo Lab's tool is ready ({tool}).": "L'outil de Bouffalo Lab est prêt ({tool}).",
    "NanoQL firmware running, not UPDATE mode": "le firmware NanoQL tourne, ce n'est pas le mode UPDATE",
    "Sipeed programmer running, not UPDATE mode": "le programmateur Sipeed tourne, ce n'est pas le mode UPDATE",
    "The port {port} is not there. {how}": "Le port {port} n'est pas là. {how}",
    "Unplug the board, hold its UPDATE button, plug the USB-C cable back in, release "
    "UPDATE, then choose the port that appears.":
        "Débranchez la carte, maintenez son bouton UPDATE, rebranchez le câble USB-C, relâchez "
        "UPDATE, puis choisissez le port qui apparaît.",
    "Writing the BL616": "Écriture du BL616",
    "The BL616 was not completely written: its firmware is probably unusable for now. UPDATE "
    "mode still works, it does not depend on it. {how} Then start the writing again.":
        "Le BL616 n'a pas été écrit en entier : son firmware est sans doute inutilisable pour l'instant. "
        "Le mode UPDATE marche toujours, il n'en dépend pas. {how} Relancez ensuite l'écriture.",
    "The port could not be opened: another program uses it, or the board was unplugged. "
    "Nothing was written. {how}":
        "Le port n'a pas pu être ouvert : un autre programme l'utilise, ou la carte a été débranchée. "
        "Rien n'a été écrit. {how}",
    "The BL616 does not answer in UPDATE mode. Nothing was written. {how}":
        "Le BL616 ne répond pas en mode UPDATE. Rien n'a été écrit. {how}",
    "Bouffalo Lab's tool stopped before writing. Nothing was written: see the lines above.":
        "L'outil de Bouffalo Lab s'est arrêté avant l'écriture. Rien n'a été écrit : voir les lignes ci-dessus.",
    "This erases the firmware now in the BL616 of the board on {port} (revision {revision}).":
        "Ceci efface le firmware actuel du BL616 de la carte sur {port} (révision {revision}).",
    "Write the {profile} firmware? [y/N] ": "Écrire le firmware {profile} ? [o/N] ",
    "Everything is ready. Nothing was written to the board.":
        "Tout est prêt. Rien n'a été écrit sur la carte.",
    "Writing the BL616: do not unplug the board.": "Écriture du BL616 : ne débranchez pas la carte.",
    "BL616 written and verified. The board restarts; the UPDATE port disappearing is normal.":
        "BL616 écrit et vérifié. La carte redémarre ; la disparition du port UPDATE est normale.",
    "Next: the FPGA tab, to write NanoLynx (press S1 briefly if no NanoQL Link port appears).":
        "Ensuite : l'onglet FPGA, pour écrire NanoLynx (appuyez brièvement sur S1 si aucun port "
        "NanoQL Link n'apparaît).",
    "Gowin Programmer and openFPGALoader see the board again. NanoQL Link is gone.":
        "Gowin Programmer et openFPGALoader voient de nouveau la carte. NanoQL Link n'est plus là.",
    # prepare_sd_card.py
    "{card} is not a mounted directory": "{card} n'est pas un dossier monté",
    "ROM not found: {rom}\nGive the 64 KiB boot.rom of Lynx48_MiSTer (python3 tools/make_roms.py "
    "there builds it from the MAME ROM files) with --rom.":
        "ROM introuvable : {rom}\nIndiquez avec --rom le boot.rom de 64 Kio de Lynx48_MiSTer "
        "(dans Lynx48_MiSTer, python3 tools/make_roms.py le construit à partir des ROM de MAME).",
    "{rom}: {size} bytes, NanoLynx accepts 1 to 65536": "{rom} : {size} octets, NanoLynx accepte 1 à 65536",
    "{rom}: {size} bytes, NanoLynx accepts 1 to 32768": "{rom} : {size} octets, NanoLynx accepte 1 à 32768",
    "ROM not found: {rom}": "ROM introuvable : {rom}",
    "No boot1.rom next to {rom}: the Lynx 128K will not start.":
        "Pas de boot1.rom à côté de {rom} : le Lynx 128K ne démarrera pas.",
    "{target} already exists and differs from {rom}; nothing written (use --force to replace it)":
        "{target} existe déjà et diffère de {rom} ; rien n'est écrit (--force pour le remplacer)",
    "lynx_boot.rom ({size} bytes) copied to {card}": "lynx_boot.rom ({size} octets) copié sur {card}",
    "blank disks: {names}": "disquettes vierges : {names}",
    "page {page} {name:15s} {state}": "page {page} {name:15s} {state}",
    "absent": "absente", "empty (FF)": "vide (FF)", "present": "présente",
    "Lynx/Tapes and Lynx/Disks are ready for .TAP / .WAV and .LDF images.":
        "Lynx/Tapes et Lynx/Disks sont prêts pour les images .TAP / .WAV et .LDF.",
    "First start: F12 > Machine > ROM: lynx_boot.rom (the choice is saved in nanolynx.ini).":
        "Premier démarrage : F12 > Machine > ROM : lynx_boot.rom (le choix est enregistré dans nanolynx.ini).",
    "The card still has the former boot.rom: choose lynx_boot.rom in F12 > Machine > ROM, "
    "then boot.rom can be deleted.":
        "La carte a encore l'ancien boot.rom : choisissez lynx_boot.rom dans F12 > Machine > ROM, "
        "puis boot.rom peut être supprimé.",
    # make_blank_ldf.py
    "no formatted {size} KiB layout known yet: writing an unformatted image":
        "pas encore de modèle formaté de {size} Kio : image non formatée",
    "{path} exists, not replaced (use --force)": "{path} existe, non remplacé (--force pour le remplacer)",
    "{path}: {size} bytes, formatted": "{path} : {size} octets, formatée",
    "{path}: {size} bytes, unformatted (EXT FO. first)": "{path} : {size} octets, non formatée (EXT FO. d'abord)",
}


def tr(text: str, **values) -> str:
    """The message in the chosen language, with its {fields} filled in."""
    template = FR.get(text, text) if FRENCH_OUTPUT else text
    return template.format(**values) if values else template
