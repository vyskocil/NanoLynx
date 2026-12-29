# NanoLynx

Camputers Lynx 48K / 96K / 128K sur Sipeed Tang Nano 20K.

<p>
  <img src="images/lynx-screenshot.png" width="49%" alt="Lynx BASIC, EXT CIRCLE">
  <img src="images/pengo-screenshot.png" width="49%" alt="Pengo, Gary Howland">
</p>

## Français

NanoLynx transforme une Tang Nano 20K en Camputers Lynx, l'ordinateur britannique à Z80 de 1983.

> **NanoLynx est un projet dérivé de [NanoQL](https://github.com/pR-0000/NanoQL).** Il reprend de
> NanoQL tout ce qui entoure la machine sur la carte : sortie HDMI 720p, SDRAM, menu à l'écran,
> clavier USB, et le firmware NanoQL du BL616 (FPGA Companion et NanoQL Link).
>
> **Un grand merci à [pR-0000](https://github.com/pR-0000), l'auteur de NanoQL**, pour ce travail et pour
> son accord : NanoLynx Assistant installe directement son firmware sur le BL616
> ([docs/BL616.md](docs/BL616.md#français)).
>
> - **NanoLynx s'installe sur la même microSD que NanoQL, sans conflit** : ses fichiers portent
>   d'autres noms (`lynx_boot.rom`, `nanolynx.ini`, dossier `Lynx/`), et chacun garde ses propres
>   réglages. Pour passer de l'un à l'autre, il suffit de charger l'autre bitstream.

La machine elle-même vient de [Lynx48_MiSTer](https://github.com/MiSTer-devel/Lynx48_MiSTer) (le Lynx de Kyp, fusionné par
Shaeon, maintenu par alanswx).

### Matériel

- Sipeed Tang Nano 20K (révision 3921 ou 3923) ;
- carte microSD FAT32 (MBR) ou exFAT ;
- écran HDMI, ou télé Péritel RVB avec le petit circuit décrit plus bas ;
- clavier USB (par un hub ou adaptateur OTG sur le port USB-C), joysticks USB facultatifs.

### Installation initiale

À faire une fois, sur une carte neuve. NanoLynx Assistant s'en charge ; ses onglets sont dans l'ordre des
étapes. Il faut Python 3 avec Tkinter, un câble USB-C qui transmet les données, une connexion à Internet, ce
dépôt, et `NanoLynx.fs`, à prendre dans la dernière version de la page
[Releases](https://github.com/vyskocil/NanoLynx/releases) (ou à [compiler](#compiler-le-bitstream)).

```bash
python3 tools/nanolynx_assistant.pyw
```

**1. Onglet *BL616* : le firmware NanoQL.** Si NanoQL est déjà installé sur la carte, passez à l'étape 2.

1. Carte débranchée, choisissez sa révision, imprimée dessous (`V3921` ou `V3923`).
2. Cliquez sur *Vérifier les fichiers* : le firmware et l'outil d'écriture sont téléchargés, rien n'est écrit
   sur la carte. Le journal finit par « Tout est prêt ».
3. Maintenez le bouton **UPDATE** (près de la prise HDMI), branchez le câble USB-C directement sur
   l'ordinateur, puis relâchez UPDATE. Le port qui apparaît est choisi tout seul.
4. Cliquez sur *Installer le firmware NanoQL*, confirmez, et ne débranchez rien avant « BL616 écrit et
   vérifié ».

Ce firmware remplace celui de Sipeed : Gowin Programmer et openFPGALoader ne voient plus la carte. Détails,
dépannage et retour en arrière : [docs/BL616.md](docs/BL616.md#français).

**2. Onglet *FPGA* : NanoLynx.**

1. Le port NanoQL Link s'ouvre tout seul sur une carte neuve ; cliquez sur *Actualiser*. S'il n'apparaît
   pas, débranchez et rebranchez la carte sans toucher aux boutons ; si NanoQL ou NanoLynx y tourne déjà,
   appuyez brièvement sur **S1**.
2. Choisissez `NanoLynx.fs`, puis cliquez sur *Écrire en Flash*.

**3. Onglet *Carte microSD* : la ROM du Lynx.**

1. Mettez dans l'ordinateur une microSD FAT32 (table MBR) ou exFAT, vierge ou déjà celle de NanoQL.
2. Choisissez son dossier et le `boot.rom` de Lynx48_MiSTer, puis cliquez sur *Préparer la carte*.
   `lynx_boot.rom` (96 Kio) réunit ce `boot.rom` (64 Kio : 48K, 96K, Scorpion, LynxDOS) et le `boot1.rom`
   voisin (32 Kio : 128K).
3. Remettez la microSD dans la Tang Nano 20K, branchez l'écran et le clavier USB, puis alimentez la carte.
   L'écran indique `SELECT THE LYNX ROM` : `F12` → *Machine* → *ROM* → `lynx_boot.rom`. Le choix est
   enregistré dans `nanolynx.ini` et rechargé ensuite automatiquement.

L'onglet *Clavier* sert ensuite à taper sur le Lynx avec le clavier de l'ordinateur.

Une carte préparée par une version précédente porte encore `boot.rom` : choisissez `lynx_boot.rom`, puis
`boot.rom` peut être supprimé. Un `lynx_boot.rom` de 64 Kio fait tourner tous les modèles sauf le 128K
(l'écran indique alors `THIS ROM HAS NO LYNX 128K`) : préparez de nouveau la carte, ce qui le complète.

### Mise à jour du FPGA

C'est la mise à jour la plus fréquente : une nouvelle version de NanoLynx ne change d'habitude que le
bitstream. Le BL616, la microSD et les réglages ne bougent pas.

1. Téléchargez le nouveau `NanoLynx.fs` ([Releases](https://github.com/vyskocil/NanoLynx/releases)).
2. Branchez la carte à l'ordinateur, attendez que NanoLynx démarre, puis appuyez brièvement sur **S1** : le
   port NanoQL Link apparaît (le clavier USB est déconnecté jusqu'au prochain démarrage). Ne maintenez pas
   S1 à la mise sous tension.
3. Dans NanoLynx Assistant, onglet *FPGA*, cliquez sur *Actualiser*, choisissez le fichier, puis *Écrire en
   Flash*. *Charger* permet de l'essayer d'abord : la Flash garde alors la version précédente.

### Mise à jour du BL616

Elle devrait être rare : le firmware NanoQL ne change pas à chaque version de NanoLynx. Ne la faites que si
les notes d'une version la demandent.

1. Mettez à jour ce dépôt : la version du firmware est fixée dans l'Assistant.
2. Refaites l'étape 1 de l'[installation initiale](#installation-initiale), carte en mode UPDATE. Le FPGA et
   la microSD ne changent pas.

### En ligne de commande

Les mêmes opérations sans l'Assistant (`PORT` est le port du mode UPDATE) :

```bash
python3 tools/nanolynx_bl616.py flash --revision 3923 --port PORT
```

```bash
python3 tools/nanolynx_link.py fpga-flash NanoLynx.fs
```

```bash
python3 tools/prepare_sd_card.py /Volumes/NOM_DE_LA_CARTE
```

`fpga` au lieu de `fpga-flash` charge NanoLynx seulement jusqu'à l'extinction. Avec le firmware Sipeed du
BL616, `openFPGALoader -b tangnano20k -f NanoLynx.fs` écrit aussi la Flash. Le firmware FPGA Companion standard
de MiSTle-Dev fonctionne aussi, mais sans NanoQL Link, donc sans NanoLynx Assistant.

### Compiler le bitstream

Avec Gowin EDA (version éducation suffisante) :

```bash
gw_sh build.tcl
```

Le résultat est `impl/pnr/NanoLynx.fs`. Sous Windows, placez le projet dans un dossier local court (par
exemple `C:\NanoLynx`) : depuis le Bureau (souvent synchronisé par OneDrive), Gowin s'arrête avec
`PJ2002 Fail to generate device configuration file`. Le script efface `impl/` à chaque compilation.

### Une microSD pour NanoQL et NanoLynx

| | NanoQL | NanoLynx |
|---|---|---|
| ROM (racine de la carte) | `QL.rom`, `IPC.rom`, `QSound.rom` | `lynx_boot.rom` |
| Réglages du menu F12 | `nanoql.ini` | `nanolynx.ini` |
| Images | `NanoQL/` (Microdrives…) | `Lynx/Tapes`, `Lynx/Disks` |
| Envoi par NanoQL Link | `NanoQL/Drive1` | `Lynx/Tapes`, `Lynx/Disks` |

`prepare_sd_card.py` ne supprime rien et ne touche à aucun fichier de NanoQL. Le BL616 garde le même
firmware : seul le bitstream du FPGA change d'une machine à l'autre. L'envoi dans `Lynx/` demande le
firmware BL616 de NanoQL v0.3.10 ou plus récent (onglet *BL616* de NanoLynx Assistant) ; les fichiers
envoyés avant dans `NanoQL/Drive1/Lynx` peuvent être déplacés dans `Lynx/Tapes` et `Lynx/Disks` avec
la carte dans l'ordinateur.

### État

| | |
|---|---|
| Lynx 48K, 96K, 96K Scorpion, 128K | démarrent jusqu'au prompt BASIC en simulation, `PRINT 7-2` répond `5` |
| Timing CPU | Z80 à 4 MHz (48K, 96K) ou 6 MHz (128K) sans état d'attente (vérifié en simulation) malgré la ROM et la RAM en SDRAM |
| Vidéo | jusqu'à 256 x 256 (128K : 512 x 256 ; 252 lignes pour la ROM, 256 pour certains jeux) → HDMI 1280 x 720 à 50 ou 60 Hz, dessiné ligne par ligne depuis la mémoire vidéo ; en 50 Hz, des lignes fixes au plus près du rythme du Lynx (49,77 Hz, 128K : 50,08 Hz), ou en option l'image verrouillée exactement sur la sienne |
| Son | DAC 6 bits du Lynx (+ signal cassette en option) sur l'audio HDMI |
| Péritel | RVB 15 kHz du 6845, 8 couleurs, synchro composite et son, sur 5 broches avec quelques résistances (identique au HDMI en simulation, compilé, pas encore essayé sur une télé) |
| Cassette | `.TAP` et `.WAV` lus directement depuis la microSD, moteur piloté par le Lynx, turbo 4x |
| Disquette | `.LDF` (WD1793, 96K et 128K) |
| Clavier / joysticks | USB via le BL616, QWERTY ou AZERTY ; clavier de l'ordinateur par NanoLynx Assistant ; deux joysticks USB |
| Compilation | Gowin EDA 1.9.12.04 : bitstream généré, timing respecté dans tous les domaines (voir ci-dessous) |
| Matériel | fonctionne sur la carte depuis le 4 décembre 2026 : Lynx 48K, 96K et 96K Scorpion, menu F12, clavier USB, joystick USB sur le hub (Pengo), jeux `.TAP`, disquettes, vidéo ligne par ligne et Lynx 128K (5 décembre) ; `.WAV` et cassettes / disquettes du 128K pas encore essayés sur carte |

Le Lynx 128K (ajouté le 5 décembre 2026) vient du `lynx128` de Kyp, comme dans Lynx48_MiSTer : Z80 à
6 MHz, 6845 à 1,5 MHz, 512 points par ligne, 64 Kio de mémoire vidéo (plans rouge, bleu, vert et vert
alternatif), 64 Kio de RAM en banc 1 et 64 Kio en banc 4. Il partage avec le 48K / 96K le même Z80, le
même 6845 et le contrôleur de disquette, ce qui le fait tenir dans la carte : sa mémoire vidéo occupe
la place libérée par le rendu ligne par ligne.

### Sortie Péritel (RVB 15 kHz)

En plus du HDMI, NanoLynx sort l'image du Lynx telle que le Lynx la donnait à une télé : 15,6 kHz,
312 ou 314 lignes, 50 Hz, 8 couleurs (1 bit par couleur), avec le son. Il n'y a aucune conversion :
`lynx_scart` suit les synchros du 6845 et affiche chaque ligne une ligne plus tard, lue dans la mémoire
vidéo par `lynx_video_hdmi` pendant le temps libre de la ligne HDMI. Le menu F12 s'affiche en blanc sur
bleu dans un cadre cyan ; l'écran de démarrage et la ligne cassette restent
propres au HDMI. Les deux sorties marchent en même temps.

Le circuit tient en quelques résistances, sur les broches 8 à 12 du connecteur de gauche (en partant
du haut, côté USB-C ; elles vont aussi au connecteur d'écran LCD de 40 broches, à laisser vide). Le
dessous de la carte porte le numéro de chaque broche :
[photo du dessous](images/Tang%20Nano%2020K%20back.jpg), [du dessus](images/Tang%20Nano%2020K%20front.jpg).

| Tang Nano 20K | Montage | Péritel |
|---|---|---|
| 27 | 270 Ω | 15 (rouge) |
| 28 | 270 Ω | 11 (vert) |
| 25 | 270 Ω | 7 (bleu) |
| 26 | 680 Ω | 20 (synchro composite) |
| 3V3 | 100 Ω | 16 (commutation RVB) |
| 29 | 2,2 kΩ, puis 1 kΩ et 10 nF vers la masse, puis 10 µF (+ côté carte) | 2 et 6 (son) |
| GND | | 4, 5, 9, 13, 17, 18, 21 |
| 12 V (facultatif) | 1 kΩ | 8 (commutation AV 4:3) |

```
broche 27 ──[ 270 Ω ]────────────────────► 15  rouge
broche 28 ──[ 270 Ω ]────────────────────► 11  vert
broche 25 ──[ 270 Ω ]────────────────────►  7  bleu
broche 26 ──[ 680 Ω ]────────────────────► 20  synchro
      3V3 ──[ 100 Ω ]────────────────────► 16  RVB
broche 29 ──[ 2,2 kΩ ]──┬──[ 10 µF + ]──┬─►  2  son droit
                  [1 kΩ] ║ [10 nF]      └─►  6  son gauche
                        GND
      GND ───────────────────────────────► 4, 5, 9, 13, 17, 18, 21
```

- Dans la télé, chaque entrée vidéo fait 75 Ω : 270 Ω donnent 0,7 V par couleur, 680 Ω donnent les
  0,3 V de la synchro (active à 0, HSYNC et VSYNC du 6845 combinées), 100 Ω donnent 1,4 V sur la broche
  16, qui fait prendre le RVB à la télé (sans elle, image noir et blanc).
- Le son sort en sigma-delta à 48 MHz : le filtre 2,2 kΩ / 1 kΩ / 10 nF (environ 23 kHz) le lisse et
  le ramène à environ 1 V crête à crête ; le 10 µF enlève le continu.
- La broche 8 demande 9,5 à 12 V pour que la télé bascule seule sur la prise (un petit élévateur
  5 → 12 V suffit) ; sans elle, choisir l'entrée AV à la télécommande. Ne jamais relier ce 12 V à une
  broche de la carte.
- La télé doit accepter le RVB sur sa prise Péritel (souvent seulement la première, AV1).

### Menu (F12)

| Entrée | |
|---|---|
| Execution | Running / Paused (F9 avec le firmware NanoQL) |
| Tape | image `.TAP` ou `.WAV` ; elle est rembobinée à chaque montage |
| Rewind tape | retour au début de la bande |
| Disk | image `.LDF` (Lynx 96K : `XROM` puis `EXT DIR`, `EXT LOAD "NOM"`) |
| Machine › ROM | jeu de ROM (`lynx_boot.rom`) |
| Machine › Model | Lynx 48K, Lynx 96K, 96K Scorpion, Lynx 128K (appliqué avec une réinitialisation) |
| Machine › CAS blanking | Off (défaut) / On (nécessaire aux aventures Level 9 ; le texte blanc montre alors des franges colorées pendant que la ROM écrit à l'écran). Appliqué tout de suite, sans effet sur le 128K |
| Machine › Interrupts | SPlynx fix (défaut) / Original : ce que fait un acquittement d'interruption sur un 48K ou un 96K, voir [Interruptions du curseur](#interruptions-du-curseur). Appliqué tout de suite, sans effet sur le 128K |
| Machine › Tape speed | 4x (défaut : CPU et bande 4 fois plus vite tant que le moteur tourne) / Normal |
| Machine › Reset Lynx | |
| Display › HDMI (toujours 720p) | 50 Hz (défaut : lignes fixes au plus près du rythme du Lynx, comme NanoQL ; marche avec les cartes de capture) / 60 Hz / 50 Hz std (720p 50 Hz standard) / 50 Hz lock (verrouillé exactement sur le Lynx, sans glissement ; lignes de longueur variable, que certains écrans et cartes de capture refusent) |
| Display › Aspect | Original (forme d'image du Lynx, 864 x 704) / Wide (1024 x 704) |
| Display › Smoothing | Off (défaut) / On : lissage horizontal ; un pixel HDMI à cheval sur deux pixels du Lynx prend un peu des deux, et tous les traits ont la même épaisseur (sans effet en Wide, dont l'échelle est entière) |
| Display › Scanlines | Off (défaut) / Light / Medium / Strong : lignes sombres d'un écran cathodique, plus ou moins marquées |
| Display › Scanline size | *All lines* (défaut) : la taille de l'image ne change pas et les 256 lignes du Lynx restent visibles, comme sur NanoQL ; une ligne du Lynx fait 2,75 lignes HDMI, les lignes sombres battent donc légèrement (toutes les 11 lignes HDMI). *x3 cropped* : chaque ligne du Lynx occupe exactement 3 lignes HDMI, lignes sombres parfaitement régulières, mais seules les lignes 5 à 244 tiennent dans les 720 (exactement les 24 rangées de texte de 10 lignes de la ROM ; un programme qui dessine sur les lignes 0 à 4 ou 245 à 255 les perd), Original passe à 944 x 720 |
| Display › Tape info | On (défaut) / Off : nom du fichier suivant sur la cassette et commande à taper ; la ligne s'efface 10 s après son dernier changement et revient pendant la lecture |
| Input › USB keyboard | QWERTY (touches à la place du Lynx) / AZERTY (caractères inscrits) |
| Input › Swap joysticks | Off (défaut) / On : échange les deux joysticks du Lynx. Avec un seul joystick USB, il faut parfois l'activer pour que le jeu le voie : c'est le cas de Pengo |
| Audio › Tape audio | entendre la bande pendant le chargement |

F9 ou F10 réinitialisent le Lynx (avec le firmware NanoQL, F9 met en pause ; utilisez F10).

### Charger un programme

Le Lynx charge par nom, sans joker : il faut taper le nom inscrit sur la bande, qui n'est souvent pas
celui du fichier. NanoLynx le lit dans le `.TAP` et l'affiche en bas à gauche de l'image
(*Display › Tape info*) :

    TYPE LOAD "NOM"        bande arrêtée devant un programme BASIC : taper LOAD "NOM", puis RUN
    TYPE MLOAD "NOM"       bande arrêtée devant du code machine
    TAPE > NOM   42%       pendant la lecture
    TAPE: DATA FILE        fichier de données sans nom (aventures Level 9), lu par le programme
    TAPE: LOADER DATA      données d'un chargeur personnalisé
    TAPE: END - REWIND IN MENU

Sur une cassette à plusieurs fichiers, la ligne donne le fichier suivant à chaque arrêt du moteur.

`TAPE 1` à `TAPE 5` (900 à 2100 bauds, avant LOAD) sont suivis par le lecteur `.TAP` ; avec le turbo 4x,
`TAPE 5` charge très vite. ESC interrompt un LOAD qui attend. Un `.WAV` (PCM 8 ou 16 bits) est joué
tel qu'enregistré : tapez le `TAPE n` utilisé à l'enregistrement. Pour le turbo, préférez un WAV
8 bits mono : le BL616 doit fournir les secteurs au rythme du signal.

### Interruptions du curseur

*Machine › Interrupts* choisit entre la carte 48K / 96K d'origine, dont l'acquittement d'interruption écrit
par erreur dans un port, et la correction SPlynx (défaut). Le fonctionnement, le programme de test
`INTTEST.TAP` et la démo `CURDEMO.TAP` (48K, 96K et 128K) sont décrits dans
[docs/INTERRUPTS.md](docs/INTERRUPTS.md#français).

### Disquettes

Il faut un **Lynx 96K ou 128K** (Machine › Model) : le 48K n'a pas d'interface disque. Choisissez l'image avec
*Disk* dans le menu, puis tapez `XROM` (LynxDOS 1.0 se charge) et utilisez les commandes `EXT` :

    EXT DIR                 contenu de la disquette
    EXT SAVE "NOM"          sauvegarde du programme BASIC     EXT LOAD "NOM"
    EXT MSAVE / EXT MLOAD   code machine                      EXT ERASE "NOM", EXT RENAME, EXT INFO
    EXT FO.                 formatage (EXT FORMAT "A:") : répondre Y à « OK to format (Y/N)? »
    EXT BOOT                disquette CP/M

Le menu du BL616 ne peut qu'ouvrir des fichiers existants : les disquettes vierges se créent sur la carte.

```bash
python3 tools/make_blank_ldf.py /Volumes/NOM_DE_LA_CARTE/Lynx/Disks/TRAVAIL.LDF
```

```bash
python3 tools/prepare_sd_card.py /Volumes/NOM_DE_LA_CARTE --blank-disks 4
```

Ces images sont déjà formatées : ce sont, octet pour octet, celles que laisse `EXT FO.` de LynxDOS 1.0
(vérifié en simulation), on peut donc faire `EXT SAVE` directement après `XROM`. `--unformatted` donne
une image vide, à formater avec `EXT FO.`. LynxDOS 1.0 utilise 200 Ko de n'importe quelle disquette
(40 pistes, une face) : 200 Ko est la bonne taille. Les écritures vont directement dans le fichier
`.LDF` de la microSD.

Le Lynx n'a pas de tampon clavier : une touche frappée pendant qu'il exécute une commande est perdue.

### Clavier

Les lettres donnent des majuscules sans Shift, comme sur le Lynx. Backspace est DELETE, Caps Lock est
SHIFT LOCK, Fin est la touche End du Lynx.

- **QWERTY** : les touches du PC sont aux places de celles du Lynx (`"` est Shift+2, `:` est la touche
  à droite de `;`).
- **AZERTY** : les lettres suivent leurs étiquettes AZERTY. La rangée du haut donne son chiffre sans
  Shift, comme sur le Lynx, et le signe inscrit à côté avec Shift : Shift+`1` donne `&`, Shift+`3`
  donne `"`, Shift+`8` donne `_`. Les autres touches donnent le caractère inscrit dessus, et AltGr
  donne `@`, `#`, `[`, `]`, `^` et `` ` ``. NanoLynx appuie lui-même, ou relâche, le Shift du Lynx
  que demande le caractère. Un caractère absent du Lynx donne l'autre caractère de sa touche :
  `é`/`2` donne toujours `2`, `ù`/`%` toujours `%`, Shift+`$` donne `$`. Seuls `²` et les signes
  d'AltGr absents du Lynx (`~ { | \ }`…) ne donnent rien. Les appuis très rapprochés passent un par
  un, dans l'ordre, environ 60 ms chacun.

Le pavé numérique tape, en QWERTY comme en AZERTY, les mêmes caractères que la rangée principale :
ses chiffres sans Shift, `.`, `+`, `-`, `*` et `/` (NanoLynx règle le Shift du Lynx pour `+` et `*`),
et sa touche Entrée fait RETURN. Verr Num ne change rien : le pavé donne toujours ses chiffres, comme
dans NanoQL (le voyant reste éteint, le firmware du BL616 ne l'allume pas).

Comme dans NanoQL, une touche reste enfoncée au moins 40 ms côté Lynx, même si le relâchement arrive plus
tôt (la ROM ne voit pas un appui de moins de 10 ms environ), et un rapport USB « tout relâché » remet la
matrice à zéro si un relâchement s'est perdu.

### NanoLynx Assistant

`tools/nanolynx_assistant.pyw` reprend, de NanoQL Assistant, ce qui sert au Lynx. La carte est branchée
à l'ordinateur par son port USB-C, avec le firmware NanoQL sur le BL616 (NanoQL Link) :

```bash
python3 tools/nanolynx_assistant.pyw
```

- **BL616** : installer le firmware NanoQL, ou remettre le programmateur Sipeed, la carte en mode UPDATE.
  Seulement à la première installation, ou si ce firmware est mis à jour. Voir
  [docs/BL616.md](docs/BL616.md#français).
- **FPGA** : charger un bitstream `.fs` jusqu'à l'extinction, ou l'écrire dans la Flash ; c'est l'onglet des
  mises à jour de NanoLynx.
- **Carte microSD** : préparer une carte branchée sur l'ordinateur (ROM, dossiers, disquettes
  vierges), créer un fichier disquette vierge, ou envoyer des cassettes et disquettes sur la carte
  restée dans NanoLynx. Les cassettes (`.TAP`, `.WAV`) vont dans `Lynx/Tapes`, les disquettes
  (`.LDF`) dans `Lynx/Disks`, à part des fichiers du QL, à ouvrir depuis *Tape* ou *Disk* dans le menu
  F12. Un fichier du même nom est remplacé. Il faut le firmware BL616 de NanoQL v0.3.10 ou plus
  récent ; il ne permet ni de lister ni de supprimer ces fichiers par la liaison (seul
  `NanoQL/Drive1` le permet).
- **Clavier** : le clavier de l'ordinateur tape sur le Lynx, comme un clavier USB branché sur la
  carte. L'Assistant lit la touche physique et demande à la disposition de l'ordinateur (Mac ou PC,
  AZERTY ou QWERTY) le caractère qu'elle donne. Les lettres sont celles du Lynx (majuscule sans Shift,
  ou minuscule sans Shift si l'on décoche l'option), la rangée du haut donne ses chiffres sans Shift (option), et les autres signes arrivent tels
  qu'inscrits. Comme pour le clavier USB, un caractère absent du Lynx donne l'autre caractère de sa
  touche (`é`/`2` donne toujours `2`). Pour les jeux qui se servent de la place des touches, l'option
  *Touches par position, sans traduction* ne demande plus rien à la disposition de l'ordinateur :
  chaque touche appuie sur la touche du Lynx qui est au même endroit sur un clavier QWERTY (la touche
  `A` d'un clavier AZERTY donne le `Q` du Lynx, la touche `é`/`2` son `2`), et Shift et Ctrl passent
  tels quels, comme des touches du Lynx ; les deux autres options sont alors grisées. La rangée du
  haut et les signes y passent encore par le décodage des caractères de NanoLynx : tant qu'une de ces
  touches est enfoncée, les autres attendent qu'elle soit relâchée, et Shift+`]` ne donne rien. Les
  lettres, l'espace, les flèches, Return et Shift n'ont pas cette limite. Le réglage *USB keyboard* du menu ne compte pas ici. F6 rend
  le clavier à l'ordinateur, F12 ouvre le menu, F10 réinitialise le Lynx. Sur Mac, il faut autoriser
  Terminal ou Python dans *Confidentialité et sécurité › Surveillance de l'entrée* et *Accessibilité*.
  Quand le BL616 écrit sur une microSD lente (un réglage du menu enregistré, par exemple), il peut ne
  plus répondre pendant quelques secondes : le clavier attend jusqu'à 30 s au lieu de s'arrêter, et
  les touches arrivent ensuite, comme celles du clavier USB.
- **Capture d'écran** : clavier actif, F11 enregistre l'écran du Lynx en PNG, comme sur NanoQL : un
  fichier par appui, `NanoLynx-date-heure-….png`, dans `Images/NanoLynx` (`Pictures/NanoLynx`) ou le
  dossier choisi dans l'onglet *Clavier*. F11 n'arrive jamais au Lynx. L'image vient de la mémoire vidéo du
  Lynx, en 48K, 96K et 128K, telle que le HDMI l'affiche, sans le menu F12 ni la ligne
  cassette : 864 x 704, ou 1024 x 704 en *Aspect: Wide* (944 x 720 et 1024 x 720 avec les scanlines
  *x3 cropped*). Elle porte les scanlines et le lissage (*Smoothing*) choisis dans le menu F12, sauf si l'on
  décoche *Scanlines et lissage du menu F12 dans les captures*. Le
  Lynx et son clavier sont en pause pendant le transfert, pour que l'image soit d'un seul instant ; il
  repart seul après 2 s si l'ordinateur disparaît. Il faut un bitstream NanoLynx qui contient
  `src/lynx_screenshot.sv` : avec un plus ancien, l'Assistant le dit et le Lynx continue. Sur Mac, si F11
  montre le bureau, retirez ce raccourci dans *Réglages Système › Clavier › Raccourcis clavier › Mission
  Control*.

En ligne de commande, `tools/nanolynx_link.py` fait la même chose (`keyboard`, `keymap`, `lynx-put`,
`sd-put --card-folder`, `sd-list`, `fpga`, `fpga-flash`, `screenshot`) ; `python3 tools/nanolynx_link.py keymap` affiche ce que donne
chaque touche, et `--positional` (avec `keyboard` ou `keymap`) choisit les touches par position. `tools/test_nanolynx_keyboard.py` vérifie la traduction sans carte. Pour le BL616 : `tools/nanolynx_bl616.py`
(`check`, `flash`), vérifié sans carte par `tools/test_nanolynx_bl616.py`. `screenshot [dossier]` enregistre une capture
sans activer le clavier : `--native` donne les pixels du Lynx (256 x 256, ou 512 x 256 en 128K) et
`--plain` une image sans scanlines ni lissage ; `tools/test_nanolynx_screenshot.py` vérifie les captures sans
carte.

Le clavier distant de NanoQL Assistant marche aussi, mais il envoie des caractères préparés pour le QL :
NanoLynx les retrouve (signes `!"#$%&'()*+,-./:;<=>?@[]^_`), mais la rangée du haut y garde les
habitudes de l'ordinateur. Sous Windows avec un clavier français, il faut lui imposer
`--ql-layout uk`.

### Architecture

```
            microSD (images)                     clavier/joysticks USB
                  │                                       │
           ┌──────┴──────── BL616 : FPGA Companion ───────┴──────┐
           │ SPI : système (menu XML, réglages), HID, OSD, SD    │
           └──────┬──────────────────────────────────────────────┘
                  │ secteurs 512 o (slot 0 ROM, 1 cassette, 2 disque)
   lynx_sd_arbiter ├─ lynx_rom_loader ─→ SDRAM (ROM 96 Kio + RAM 2 x 64 Kio)
                   ├─ lynx_tape_sd ────→ lynx_tap / lynx_wav ─→ entrée cassette
                   └─ pont WD1793
                                          lynx_sdram (WAIT_n)
                                                 │
   lynx_machine : Z80 (t80sv) + 6845 + WD1793 partagés, lynx_48k / lynx_128k (E/S, décodage),
                  VRAM BSRAM 16 + 16 + 32 Kio
                  │ état du 6845 ; port de lecture de la VRAM à 74,25 MHz
   lynx_video_hdmi : chaque ligne HDMI lue dans la VRAM → 720p mis à l'échelle, au rythme du Lynx
                  │  (et chaque ligne du 6845 pour lynx_scart → Péritel RVB 15 kHz + son sigma-delta)
                  │
   OSD companion → lynx_hdmi (TMDS + audio 48 kHz)
```

- **Modèles** : un seul Z80 et un seul 6845 servent les deux machines de Kyp. `lynx_48k` et
  `lynx_128k` ne font que décoder le bus ; celle qui n'est pas choisie reste en réinitialisation. Le Z80
  avance à 4 MHz (48K, 96K) ou 6 MHz (128K), le 6845 à 0,75 ou 1,5 MHz. La mémoire vidéo est faite de
  trois BSRAM : deux de 16 Kio (bancs 2 et 3 du 48K, plans rouge et bleu du 128K) et une de 32 Kio
  (plans vert et vert alternatif du 128K).
- **Mémoire** : la ROM (`lynx_boot.rom` : 8 pages de 8 Kio pour le 48K / 96K, puis 4 pour le 128K) et
  la RAM utilisateur (banc 1, et banc 4 du 128K) sont en SDRAM. Une lecture du Z80 démarre dès que MREQ
  et RD passent à 0, et l'octet est pris dès que la SDRAM le rend : WAIT_n remonte 7 horloges après
  MREQ, avant que le Z80 ne l'échantillonne en T2 (8 horloges à 6 MHz, 12 à 4 MHz). Le 128K peut écrire
  le même octet dans les bancs 1 et 4 à la fois : les deux écritures sont faites l'une après l'autre.
  Le rafraîchissement est placé juste après une lecture servie : aucun cycle n'est allongé. En turbo, les états
  d'attente sont réels et la base de temps de la bande ne compte que les T-states effectivement
  exécutés, pour que les boucles de la ROM mesurent toujours les bonnes durées.
- **Vidéo** : comme NanoQL, qui lit chaque ligne du QL en mémoire, NanoLynx n'a plus de tampon
  d'image. Pendant le retour de ligne, le côté HDMI lit dans la mémoire vidéo du Lynx (port de lecture
  des BSRAM, à 74,25 MHz) la ligne suivante, soit 32 octets de chaque couleur (64 sur le 128K), dans
  un tampon de deux lignes, puis l'agrandit. Les adresses sont celles du 6845 : au début de chaque image du Lynx, le
  côté Lynx relève l'adresse de départ que le 6845 vient de prendre dans R12/R13, ainsi que R1, R6 et
  R9 ; l'image HDMI parcourt ensuite les rangées de R9+1 lignes à partir de là.
- **Mise à l'échelle** : en *Original*, un pixel du Lynx devient 3,375 x 2,75 pixels HDMI (rapport
  1,23:1, celui d'un vrai Lynx sur une télé PAL : 7,375 MHz / 6 MHz). Au plus proche voisin, il fait
  donc 3 ou 4 pixels de large et 2 ou 3 lignes de haut. Avec *Smoothing*, la part d'un pixel HDMI
  dans le pixel suivant du Lynx est une fraction exacte (huitièmes ici, seizièmes sur le 128K) : sa
  couleur est le mélange des deux. Avec *Scanlines* en *All lines*, comme sur NanoQL, chaque ligne du
  Lynx a un profil de luminosité 1 - s v² (v de -1 à 1 à travers la ligne, s = 3/8, 6/8, 1 : bords à
  5/8, 2/8 ou 0 de la luminosité pour Light, Medium, Strong), et chaque ligne HDMI prend la lumière
  exacte des parties des une ou deux lignes du Lynx qu'elle couvre. Une ligne HDMI commence toujours à
  l'un des 11 quarts d'une ligne du Lynx : les poids des deux lignes sont une petite table calculée
  d'avance. La ligne suivante du Lynx est lue aussi, dans un second tampon, et chaque canal vaut
  (h_a x g_a + h_b x g_b) / 256 (h : niveau le long de la ligne, lissage compris ; g : poids des
  deux lignes), avec six multiplieurs 9 x 9. En *x3 cropped*, l'échelle verticale passe à 3 pour
  que les lignes sombres soient régulières, et la largeur à 944 (x 59/16, même rapport 1,23:1) ; les
  trois lignes HDMI d'une ligne du Lynx sont à 7/8, 8/8, 6/8 de leur niveau (Light), 6/8, 8/8, 4/8
  (Medium) ou 5/8, 8/8, 2/8 (Strong).
- **Fréquence** : NanoQL a corrigé les saccades en 50 Hz en rapprochant sa sortie (50,076 Hz) de la
  fréquence du QL (50,080 Hz). Le Lynx tourne à 49,761 Hz (48 x 314 caractères à 0,75 MHz), soit
  exactement 1 492 128 périodes de 74,25 MHz, car les deux horloges viennent du quartz 27 MHz de la
  carte. En *50 Hz* (défaut), comme NanoQL, toutes les lignes ont la même longueur, la plus
  proche du Lynx : 750 lignes de 1989 périodes (49,774 Hz ; 128K : 1977, 50,076 Hz, comme NanoQL)
  au lieu de 1980. L'image ne glisse que d'une image toutes les 79 s environ (128K : 4 min), contre
  4 s avec 1980. Le 6 décembre 2026, une carte de capture HDMI conseillée pour NanoQL a montré une
  image penchée avec le mode verrouillé ci-dessous, dont les lignes changent de longueur, et un écran
  tremblait pendant l'accrochage : ce mode est passé en option. En *50 Hz lock*, chaque image
  HDMI dure exactement une image du Lynx : 750 lignes de 1989 ou 1990 périodes. L'image ne glisse
  jamais par rapport au Lynx. En plus, l'image HDMI est mise en phase
  avec celle du Lynx : chaque début d'image du Lynx est repéré sur le balayage HDMI, et l'écart est
  rattrapé sur les lignes suivantes, en les allongeant ou raccourcissant d'au plus 2 périodes (1400 par
  image au plus). L'écart est nul une image plus tard. Au démarrage, l'accrochage prend au plus
  11 secondes. Une fois accroché, l'image HDMI commence 2 lignes après celle du Lynx, avec l'adresse de
  départ que le 6845 a prise pour cette image : un programme qui écrit l'écran au rythme du Lynx ne
  déchire plus l'image. Seul le palier avant des lignes varie (synchro 449 périodes après l'image,
  palier arrière de 218 à 223 périodes au lieu de 220 ; 128K : synchro 437 périodes après l'image).
  *50 Hz std* donne le 720p 50 Hz standard (1980 périodes).
- **Ressources** (Gowin EDA 1.9.12.04, GW2AR-LV18QN88C8/I7) :

  | Ressource | Utilisation |
  |---|---:|
  | Logique | 15 105 / 20 736 (73 %) |
  | Registres | 6 362 / 15 915 (40 %) |
  | BSRAM | 45 / 46 (98 %) |
  | rPLL | 2 / 2 |

  Compilation du 5 décembre 2026, avec la vidéo ligne par ligne. Le rendu HDMI n'utilise que 342 LUT,
  127 ALU et 1 bloc BSRAM ; la BSRAM passe de 35 à 24 blocs. La logique a augmenté depuis la première
  compilation (47 %) surtout avec la ligne d'information cassette (`lynx_tape_info`, 1 393 LUT) et le
  clavier (`lynx_companion_hid`, 1 751 LUT). Fmax : 47,52 MHz pour le domaine système à 48 MHz
  (−0,21 ns sur 5 chemins, 25 niveaux de logique ; il était à 48,15 MHz), 75,1 MHz pour le domaine HDMI
  à 74,25 MHz. Les autres chemins négatifs de ce rapport partaient tous de `hdmi_out/audio_phase[4]`,
  l'horloge audio 48 kHz que Gowin prenait pour une horloge à 100 MHz, et remplissaient la liste des
  pires chemins. Depuis, `src/NanoLynx.sdc` déclare chaque horloge (48 MHz, 74,25 MHz, SPI du BL616,
  audio 48 kHz, 27 MHz) et les déclare asynchrones entre elles : le rapport ne montre plus que les
  vrais chemins de chaque domaine. La compilation suivante a montré 10 chemins trop longs à 48 MHz
  et 5 à 74,25 MHz ; ils sont raccourcis : le SDC donne 3 horloges aux chemins internes du Z80 (il
  n'avance qu'une horloge sur 3 en turbo, une sur 12 sinon), `lynx_companion_hid` met l'octet SPI et
  sa recherche de touche en registre avant de les traiter, `lynx_tape_info` met son texte en registre
  avant de le comparer, et l'encodeur TMDS (`src/hdmi/tmds_channel.sv`) travaille en deux étages
  (tout le flux HDMI a un pixel de retard, vérifié identique sur 200 000 pixels aléatoires). Avec ces
  corrections (compilation du 5 décembre, 16 h 25), le domaine 48 MHz passe à 48,32 MHz (20 niveaux
  de logique) ; la logique reste à 71 % et la BSRAM à 25 / 46. Seule la ligne de diagnostic manquait
  encore 1,36 ns à 74,25 MHz : elle prend maintenant sa colonne deux pixels à l'avance et en registre
  avant de chercher le caractère (image identique en simulation). Compilation du 5 décembre, 17 h 21 :
  aucun chemin en échec ; 49,83 MHz pour le domaine à 48 MHz (19 niveaux de logique), 77,0 MHz pour
  le domaine HDMI à 74,25 MHz, pire marge +0,49 ns. Avec le Lynx 128K (compilation du 5 décembre,
  18 h 53) : aucun chemin en échec ; 51,13 MHz pour le domaine à 48 MHz, 74,71 MHz pour le domaine
  HDMI (pire marge +0,08 ns, de la longueur de ligne variable vers les paquets audio de `hdmi.sv`).
  Sa mémoire vidéo ajoute 16 blocs BSRAM. Avec la sortie Péritel (compilation du 6 décembre,
  12 h 34) : aucun chemin en échec, 49,65 MHz pour le domaine à 48 MHz, 78,03 MHz pour le domaine HDMI
  (pire marge +0,65 ns) ; elle ajoute environ 450 cellules logiques et 2 blocs BSRAM (le tampon de
  ligne Péritel et la seconde copie du menu F12). Avec le 50 Hz à lignes fixes par défaut
  (compilation du 6 décembre, 17 h 49) : aucun chemin en échec, 51,13 MHz pour
  le domaine à 48 MHz, 75,68 MHz pour le domaine HDMI (pire marge +0,26 ns, de la ligne cassette vers
  la ligne de diagnostic). Avec le lissage et les scanlines (14 décembre) : la première compilation
  manquait 0,45 ns à 74,25 MHz (71,87 MHz), du réglage Scanlines à travers le calcul du mélange
  jusqu'aux niveaux ; la géométrie est maintenant en registre et le calcul en quatre étages au lieu
  de trois, le premier travaillant un pixel à l'avance (image identique en simulation). Compilation
  suivante : aucun chemin en échec, 51,43 MHz pour le domaine à 48 MHz, 77,21 MHz pour le domaine
  HDMI (pire marge +0,52 ns). Après le recalage de la fenêtre des scanlines sur les lignes 5 à 244
  (compilation du 14 décembre, 15 h 58) : aucun chemin en échec, mais de peu ;
  48,22 MHz pour le domaine à 48 MHz, 74,28 MHz pour le domaine HDMI (pire marge +0,006 ns, dans la
  ligne cassette). Seule une constante a changé : l'écart vient du placement, qui varie d'une
  compilation à l'autre. Sans la ligne de diagnostic (compilation du 17 décembre, 23 h 06) : 1 143 cellules de logique et 296 registres de moins, aucun chemin en échec ;
  80,79 MHz pour le domaine HDMI (pire marge +1,09 ns), 48,22 MHz pour le domaine à 48 MHz (pire
  marge +0,10 ns, sur un chemin du Z80 à trois cycles). Avec les minuscules de la ligne cassette
  (compilation du 17 décembre, 23 h 43) : aucun chemin en échec ; 76,77 MHz pour le domaine HDMI
  (pire marge +0,44 ns, dans `lynx_video_hdmi`), 48,96 MHz pour le domaine à 48 MHz. Avec les
  scanlines *All lines* (compilation du 21 décembre, 18 h 48, chiffres du tableau) : 2 blocs BSRAM
  et 5 multiplieurs 9 x 9 de plus (8 en tout), aucun chemin en échec ; 77,41 MHz pour le domaine HDMI
  (pire marge +0,55 ns), 48,70 MHz pour le domaine à 48 MHz (pire chemin dans le Z80).

| Fichier | Origine |
|---|---|
| `src/lynx/lynx_48k.v`, `cpu.v`, `vram.v`, `UM6845R.v`, `wd1793.sv`, `lynx_tap.sv`, `lynx_wav.sv`, `t80sv/` | Lynx48_MiSTer (`cpu.v` et `lynx_48k.v` : entrée WAIT_n ajoutée ; `lynx_48k.v`, `vram.v`, `UM6845R.v` : `video_48k` remplacé par le rendu HDMI, qui a sa propre horloge de lecture et reçoit l'état du 6845 ; `UM6845R.v` : curseur sur les lignes R10 à R11 incluses, comme un vrai 6845 ; `lynx_48k.v` : acquittement d'interruption de la carte d'origine, en option) |
| `src/lynx/lynx_128k.v` | `lynx_128k.v` de Lynx48_MiSTer (lynx128 de Kyp) : Z80 et 6845 sortis, interruption du curseur synchrone et longue de 40 µs |
| `src/lynx/lynx_machine.sv` | dérivé de `lynx_core.sv` de Lynx48_MiSTer (Z80 et 6845 partagés, mémoire externe, pause) |
| `src/hdmi/`, `src/sdram/sdram.v`, `src/gowin_*`, `src/companion/vendor/`, `src/ws2812_status.sv`, `src/NanoLynx.cst` | NanoQL (MiSTeryNano, hdl-util/hdmi ; `hdmi.sv` : longueur de ligne variable, `tmds_channel.sv` : deux étages) |
| `src/companion/lynx_companion_sysctrl.sv`, `lynx_companion_osd.sv`, `src/lynx_boot_status.sv`, `src/lynx_rom_loader.sv`, `src/lynx_sd_arbiter.sv`, `src/lynx_hdmi.sv` | adaptés de NanoQL |
| `src/lynx_sdram.sv`, `src/lynx_tape_sd.sv`, `src/lynx_video_hdmi.sv`, `src/lynx_screenshot.sv`, `src/companion/lynx_companion_hid.sv`, `src/nanolynx_top.sv` | nouveaux |

### Simulation

Verilator 5 suffit (`brew install verilator`). Lynx48_MiSTer doit être cloné à côté de NanoLynx pour
la ROM.

```bash
sh sim/lint.sh
```

```bash
sh sim/run_boot.sh +frames=200 "+keys=PRINT 7-2~" +hdmi=1
```

```bash
sh sim/run_tape_sd.sh
```

```bash
sh sim/run_companion.sh
```

```bash
sh sim/run_tape_info.sh
```

```bash
sh sim/run_disk.sh
```

```bash
PYTHON=~/venv/bin/python sh sim/run_screenshot.sh
```

`run_screenshot.sh` fait lire l'écran du Lynx simulé par le vrai code de `tools/nanolynx_link.py`, à
travers le SPI du BL616, en 48K, 96K et 128K, avec et sans scanlines et lissage, et compare chaque image au HDMI
point par point (`PYTHON` : un Python qui a pyserial).

Les simulations des interruptions (`sim/run_int.sh`, `sim/run_int128.sh`) sont décrites dans
[docs/INTERRUPTS.md](docs/INTERRUPTS.md#simulation).

`run_boot.sh` fait tout le chemin : fausse microSD → chargeur ROM → contrôleur SDRAM → modèle de SDRAM
→ Lynx → rendu HDMI ligne par ligne → images `sim/out/*.ppm` (les lignes du Lynx telles que le rendu
les lit, `*_scart.ppm` pour la sortie Péritel telle que ses broches la donnent, comparée au HDMI à
chaque image, et `hdmi_720p.ppm` avec `+hdmi=1`). Options : `+model=0|1|2|3`, `+turbo=1`, `+frames=N`,
`+keys=texte` (`~` = RETURN, `!` = ESC), `+keystart=N`, `+wide=1`, `+smooth=1`, `+scan=0|1|2|3`, `+scan3=1` (scanlines x3), `+vmode=0|1|2|3` (50 Hz,
60 Hz, 50 Hz std, 50 Hz verrouillé), `+locklog=N` (erreur de phase HDMI des N premières images du Lynx), `+tap=fichier.tap` (cassette lue
par `lynx_tap`, avec `+tapturbo=1` pour le 4x ; la position s'affiche toutes les 20 images).
`+usb=texte` tape le texte sur un clavier USB AZERTY simulé, à travers `lynx_companion_hid`
(`|` = pause d'une seconde, `{` = Verr Num, `+usbfast=1` : appui et relâchement envoyés ensemble comme le BL616).

Après un build Gowin, ce script relit dans `impl/gwsynthesis/NanoLynx.vg` la table des touches du
clavier USB que Gowin a mise en ROM, et la compare à celle du code :

```bash
python3 sim/check_hid_rom.py
```

Une ancienne synthèse remplissait les cases vides de cette ROM avec la touche `1` du Lynx : toute touche
du PC sans équivalent (Verr Num, F1, Tab…) tapait « 1 » sur la carte, jamais en simulation.

Après une modification du menu `src/companion/nanolynx.xml` :

```bash
python3 tools/build_companion_config.py
```

### Feuille de route

- essai sur carte de la sortie Péritel ;
- essai sur carte des cassettes `.WAV` ;
- images `.TZX` (tzxplayer) ;
- essai sur carte des cassettes et disquettes du Lynx 128K ;
- entrée cassette réelle sur une broche de la carte.

### Crédits

- **Kyp** : le Lynx FPGA ([lynx](https://github.com/Kyp069/lynx), [lynx128](https://github.com/Kyp069/lynx128)) ;
- **Shaeon** (Carlos Palmero) : la fusion MiSTer, le jeu de ROM et `make_roms.py` ;
- **alanswx** et les contributeurs de Lynx48_MiSTer (rampa069, Yo_Me, JasonA, JimmyStones, Fernando
  Mosquera…) : le cœur Lynx48_MiSTer, `lynx_tap`, `lynx_wav` ;
- **Rodimus** et les auteurs de T80 : t80sv ; **Sorgelig** : UM6845R et WD1793 ;
- **Jonathan Markland** (Jynx), **MAME** (camplynx) : la référence matérielle ;
- **pR-0000** ([NanoQL](https://github.com/pR-0000/NanoQL)) : l'infrastructure Tang Nano 20K, le firmware
  du BL616 et NanoQL Link, installés ici avec son accord ;
- **Till Harbaum** (MiSTeryNano, FPGA Companion),
  **Sameer Puri** (hdl-util/hdmi).

### Licence

GPL v3 (`LICENSE`), comme Lynx48_MiSTer et NanoQL. `src/lynx/t80sv` garde la licence de type BSD de T80.
Aucune ROM n'est distribuée avec NanoLynx.

## English

NanoLynx turns a Tang Nano 20K into a Camputers Lynx, the British Z80 computer of 1983.

> **NanoLynx is a project derived from [NanoQL](https://github.com/pR-0000/NanoQL).** It takes from
> NanoQL everything around the machine on the board: 720p HDMI output, SDRAM, on-screen menu, USB
> keyboard, and NanoQL's BL616 firmware (FPGA Companion and NanoQL Link).
>
> **Many thanks to [pR-0000](https://github.com/pR-0000), the author of NanoQL**, for this work and for
> their consent: NanoLynx Assistant installs their firmware on the BL616 directly
> ([docs/BL616.md](docs/BL616.md#english)).
>
> - **NanoLynx installs on the same microSD as NanoQL, without conflict**: its files have other
>   names (`lynx_boot.rom`, `nanolynx.ini`, `Lynx/` folder), and each keeps its own settings. To go
>   from one to the other, just load the other bitstream.

The machine itself comes from [Lynx48_MiSTer](https://github.com/MiSTer-devel/Lynx48_MiSTer) (Kyp's Lynx, merged by Shaeon,
maintained by alanswx).

### Hardware

- Sipeed Tang Nano 20K (revision 3921 or 3923);
- FAT32 (MBR) or exFAT microSD card;
- HDMI display, or an RGB SCART TV with the small circuit described below;
- USB keyboard (through a hub or OTG adapter on the USB-C port), optional USB joysticks.

### First installation

To be done once, on a new board. NanoLynx Assistant takes care of it; its tabs are in the order of the steps.
This needs Python 3 with Tkinter, a USB-C cable that carries data, an Internet connection, this repository,
and `NanoLynx.fs`, from the latest version on the [Releases](https://github.com/vyskocil/NanoLynx/releases)
page (or [built](#building-the-bitstream) yourself).

```bash
python3 tools/nanolynx_assistant.pyw
```

**1. *BL616* tab: the NanoQL firmware.** If NanoQL is already installed on the board, go to step 2.

1. With the board unplugged, choose its revision, printed underneath (`V3921` or `V3923`).
2. Click *Check the files*: the firmware and the writing tool are downloaded, nothing is written to the
   board. The log ends with "Everything is ready".
3. Hold the **UPDATE** button (near the HDMI socket), plug the USB-C cable straight into the computer, then
   release UPDATE. The port that appears is chosen by itself.
4. Click *Install the NanoQL firmware*, confirm, and unplug nothing before "BL616 written and verified".

This firmware replaces Sipeed's: Gowin Programmer and openFPGALoader no longer see the board. Details,
troubleshooting and going back: [docs/BL616.md](docs/BL616.md#english).

**2. *FPGA* tab: NanoLynx.**

1. The NanoQL Link port opens by itself on a new board; click *Refresh*. If it does not appear, unplug the
   board and plug it back without touching the buttons; if NanoQL or NanoLynx already runs on it, press
   **S1** briefly.
2. Choose `NanoLynx.fs`, then click *Write to Flash*.

**3. *microSD card* tab: the Lynx ROM.**

1. Put a FAT32 (MBR table) or exFAT microSD in the computer, blank or already NanoQL's.
2. Choose its folder and Lynx48_MiSTer's `boot.rom`, then click *Prepare the card*. `lynx_boot.rom` (96 KiB)
   joins that `boot.rom` (64 KiB: 48K, 96K, Scorpion, LynxDOS) and the `boot1.rom` next to it (32 KiB: 128K).
3. Put the microSD back in the Tang Nano 20K, connect the display and the USB keyboard, then power the board.
   The screen shows `SELECT THE LYNX ROM`: `F12` → *Machine* → *ROM* → `lynx_boot.rom`. The choice is saved
   in `nanolynx.ini` and loaded again automatically afterwards.

The *Keyboard* tab then lets you type on the Lynx with the computer's keyboard.

A card prepared by an earlier version still has `boot.rom`: choose `lynx_boot.rom`, then `boot.rom` can be
deleted. A 64 KiB `lynx_boot.rom` runs every model but the 128K (the screen then shows
`THIS ROM HAS NO LYNX 128K`): prepare the card again, which completes it.

### Updating the FPGA

This is the most frequent update: a new version of NanoLynx usually changes only the bitstream. The BL616, the
microSD and the settings stay as they are.

1. Download the new `NanoLynx.fs` ([Releases](https://github.com/vyskocil/NanoLynx/releases)).
2. Connect the board to the computer, wait for NanoLynx to start, then press **S1** briefly: the NanoQL Link
   port appears (the USB keyboard is disconnected until the next start). Do not hold S1 at power-on.
3. In NanoLynx Assistant, *FPGA* tab, click *Refresh*, choose the file, then *Write to Flash*. *Load* tries it
   first: the Flash then keeps the previous version.

### Updating the BL616

This should be rare: the NanoQL firmware does not change with every version of NanoLynx. Do it only if a
version's notes ask for it.

1. Update this repository: the firmware version is fixed in the Assistant.
2. Do step 1 of the [first installation](#first-installation) again, with the board in UPDATE mode. The FPGA
   and the microSD do not change.

### On the command line

The same operations without the Assistant (`PORT` is the UPDATE mode port):

```bash
python3 tools/nanolynx_bl616.py flash --revision 3923 --port PORT
```

```bash
python3 tools/nanolynx_link.py fpga-flash NanoLynx.fs
```

```bash
python3 tools/prepare_sd_card.py /Volumes/CARD_NAME
```

`fpga` instead of `fpga-flash` loads NanoLynx only until power off. With the BL616's Sipeed firmware,
`openFPGALoader -b tangnano20k -f NanoLynx.fs` also writes the Flash. MiSTle-Dev's standard FPGA Companion
firmware works too, but without NanoQL Link, so without NanoLynx Assistant.

### Building the bitstream

With Gowin EDA (the education edition is enough):

```bash
gw_sh build.tcl
```

The result is `impl/pnr/NanoLynx.fs`. On Windows, put the project in a short local folder (for example
`C:\NanoLynx`): from the Desktop (often synchronised by OneDrive), Gowin stops with
`PJ2002 Fail to generate device configuration file`. The script erases `impl/` on every build.

### One microSD for NanoQL and NanoLynx

| | NanoQL | NanoLynx |
|---|---|---|
| ROM (card root) | `QL.rom`, `IPC.rom`, `QSound.rom` | `lynx_boot.rom` |
| F12 menu settings | `nanoql.ini` | `nanolynx.ini` |
| Images | `NanoQL/` (Microdrives…) | `Lynx/Tapes`, `Lynx/Disks` |
| Sent through NanoQL Link | `NanoQL/Drive1` | `Lynx/Tapes`, `Lynx/Disks` |

`prepare_sd_card.py` deletes nothing and touches none of NanoQL's files. The BL616 keeps the same
firmware: only the FPGA bitstream changes from one machine to the other. Sending to `Lynx/` needs the
BL616 firmware of NanoQL v0.3.10 or later (NanoLynx Assistant's *BL616* tab); files sent earlier to
`NanoQL/Drive1/Lynx` can be moved to `Lynx/Tapes` and `Lynx/Disks` with the card in the computer.

### Status

| | |
|---|---|
| Lynx 48K, 96K, 96K Scorpion, 128K | boot to the BASIC prompt in simulation, `PRINT 7-2` answers `5` |
| CPU timing | Z80 at 4 MHz (48K, 96K) or 6 MHz (128K) without wait states (verified in simulation) despite ROM and RAM in SDRAM |
| Video | up to 256 x 256 (128K: 512 x 256; 252 lines for the ROM, 256 for some games) → HDMI 1280 x 720 at 50 or 60 Hz, drawn line by line from the video memory; at 50 Hz, fixed lines as close as possible to the Lynx's rate (49.77 Hz, 128K: 50.08 Hz), or as an option the picture locked exactly on the Lynx's |
| Sound | the Lynx's 6-bit DAC (+ tape signal as an option) on HDMI audio |
| SCART | the 6845's 15 kHz RGB, 8 colours, composite sync and sound, on 5 pins with a few resistors (same as HDMI in simulation, built, not yet tried on a TV) |
| Tape | `.TAP` and `.WAV` read straight from the microSD, motor driven by the Lynx, 4x turbo |
| Disk | `.LDF` (WD1793, 96K and 128K) |
| Keyboard / joysticks | USB through the BL616, QWERTY or AZERTY; the computer's keyboard through NanoLynx Assistant; two USB joysticks |
| Build | Gowin EDA 1.9.12.04: bitstream generated, timing met in every domain (see below) |
| Hardware | runs on the board since 4 December 2026: Lynx 48K, 96K and 96K Scorpion, F12 menu, USB keyboard, USB joystick on the hub (Pengo), `.TAP` games, disks, line-by-line video and Lynx 128K (5 December); `.WAV` and 128K tapes / disks not yet tried on the board |

The Lynx 128K (added on 5 December 2026) comes from Kyp's `lynx128`, as in Lynx48_MiSTer: Z80 at
6 MHz, 6845 at 1.5 MHz, 512 pixels per line, 64 KiB of video memory (red, blue, green and alt green
planes), 64 KiB of RAM in bank 1 and 64 KiB in bank 4. It shares the same Z80, 6845 and disk
controller with the 48K / 96K, which makes it fit on the board: its video memory takes the room the
line-by-line renderer freed.

### SCART output (15 kHz RGB)

Besides HDMI, NanoLynx outputs the Lynx picture as the Lynx gave it to a TV: 15.6 kHz, 312 or 314
lines, 50 Hz, 8 colours (1 bit a colour), with the sound. There is no conversion: `lynx_scart` follows
the 6845's syncs and shows each line one line later, read from the video RAM by `lynx_video_hdmi` in
the free time of the HDMI line. The F12 menu shows white on blue in a cyan frame; the start screen and
the tape line stay HDMI only. Both outputs work at the same time.

The circuit is a few resistors, on pins 8 to 12 of the left header (counting from the top, USB-C
end; they also go to the 40-pin LCD connector, to be left empty). The underside of the board shows
each pin's number: [back photo](images/Tang%20Nano%2020K%20back.jpg),
[front](images/Tang%20Nano%2020K%20front.jpg).

| Tang Nano 20K | Through | SCART |
|---|---|---|
| 27 | 270 Ω | 15 (red) |
| 28 | 270 Ω | 11 (green) |
| 25 | 270 Ω | 7 (blue) |
| 26 | 680 Ω | 20 (composite sync) |
| 3V3 | 100 Ω | 16 (RGB switching) |
| 29 | 2.2 kΩ, then 1 kΩ and 10 nF to ground, then 10 µF (+ on the board side) | 2 and 6 (sound) |
| GND | | 4, 5, 9, 13, 17, 18, 21 |
| 12 V (optional) | 1 kΩ | 8 (AV switching, 4:3) |

```
pin 27 ──[ 270 Ω ]──────────────────────► 15  red
pin 28 ──[ 270 Ω ]──────────────────────► 11  green
pin 25 ──[ 270 Ω ]──────────────────────►  7  blue
pin 26 ──[ 680 Ω ]──────────────────────► 20  sync
   3V3 ──[ 100 Ω ]──────────────────────► 16  RGB
pin 29 ──[ 2.2 kΩ ]──┬──[ 10 µF + ]──┬──►  2  sound right
               [1 kΩ] ║ [10 nF]      └──►  6  sound left
                     GND
   GND ─────────────────────────────────► 4, 5, 9, 13, 17, 18, 21
```

- Each TV video input is 75 Ω: 270 Ω give 0.7 V a colour, 680 Ω the 0.3 V of the sync (active low,
  the 6845's HSYNC and VSYNC combined), 100 Ω give 1.4 V on pin 16, which makes the TV take the RGB
  (without it, a black and white picture).
- The sound is a 48 MHz sigma-delta: the 2.2 kΩ / 1 kΩ / 10 nF filter (about 23 kHz) smooths it and
  brings it to about 1 V peak to peak; the 10 µF removes the DC.
- Pin 8 needs 9.5 to 12 V for the TV to switch to the socket by itself (a small 5 → 12 V boost module
  does it); without it, choose the AV input on the remote. Never connect that 12 V to a board pin.
- The TV must take RGB on its SCART socket (often only the first one, AV1).

### Menu (F12)

| Entry | |
|---|---|
| Execution | Running / Paused (F9 with the NanoQL firmware) |
| Tape | `.TAP` or `.WAV` image; it is rewound each time it is mounted |
| Rewind tape | back to the start of the tape |
| Disk | `.LDF` image (Lynx 96K: `XROM` then `EXT DIR`, `EXT LOAD "NAME"`) |
| Machine › ROM | ROM set (`lynx_boot.rom`) |
| Machine › Model | Lynx 48K, Lynx 96K, 96K Scorpion, Lynx 128K (applied with a reset) |
| Machine › CAS blanking | Off (default) / On (needed by the Level 9 adventures; white text then shows coloured fringes while the ROM writes to the screen). Applied at once, no effect on the 128K |
| Machine › Interrupts | SPlynx fix (default) / Original: what an interrupt acknowledge does on a 48K or a 96K, see [Cursor interrupts](#cursor-interrupts). Applied at once, no effect on the 128K |
| Machine › Tape speed | 4x (default: CPU and tape 4 times faster while the motor runs) / Normal |
| Machine › Reset Lynx | |
| Display › HDMI (always 720p) | 50 Hz (default: fixed lines as close as possible to the Lynx's rate, as NanoQL; works with capture cards) / 60 Hz / 50 Hz std (standard 720p 50 Hz) / 50 Hz lock (locked exactly on the Lynx, no slipping; lines of changing length, which some screens and capture cards refuse) |
| Display › Aspect | Original (the Lynx's picture shape, 864 x 704) / Wide (1024 x 704) |
| Display › Smoothing | Off (default) / On: horizontal smoothing; an HDMI pixel straddling two Lynx pixels takes some of both, and all strokes get the same width (no effect in Wide, whose scale is whole) |
| Display › Scanlines | Off (default) / Light / Medium / Strong: the dark lines of a CRT, more or less marked |
| Display › Scanline size | *All lines* (default): the picture keeps its size and all 256 Lynx lines stay visible, as on NanoQL; a Lynx line is 2.75 HDMI lines tall, so the dark lines beat slightly (every 11 HDMI lines). *x3 cropped*: each Lynx line takes exactly 3 HDMI lines, perfectly even dark lines, but only lines 5 to 244 fit in the 720 (exactly the ROM's 24 text rows of 10 lines; a program drawing on lines 0 to 4 or 245 to 255 loses them), Original becomes 944 x 720 |
| Display › Tape info | On (default) / Off: name of the next file on the tape and the command to type; the line clears 10 s after its last change and comes back during loading |
| Input › USB keyboard | QWERTY (keys in the Lynx's places) / AZERTY (printed characters) |
| Input › Swap joysticks | Off (default) / On: swaps the Lynx's two joysticks. With a single USB joystick, it sometimes has to be on for the game to see it: Pengo needs it |
| Audio › Tape audio | hear the tape while loading |

F9 or F10 reset the Lynx (with the NanoQL firmware, F9 pauses; use F10).

### Loading a program

The Lynx loads by name, without wildcards: you must type the name written on the tape, which is often
not the file's name. NanoLynx reads it in the `.TAP` and shows it at the bottom left of the picture
(*Display › Tape info*):

    TYPE LOAD "NAME"       tape stopped before a BASIC program: type LOAD "NAME", then RUN
    TYPE MLOAD "NAME"      tape stopped before machine code
    TAPE > NAME  42%       while loading
    TAPE: DATA FILE        unnamed data file (Level 9 adventures), read by the program
    TAPE: LOADER DATA      data of a custom loader
    TAPE: END - REWIND IN MENU

On a tape with several files, the line gives the next file each time the motor stops.

`TAPE 1` to `TAPE 5` (900 to 2100 baud, before LOAD) are followed by the `.TAP` player; with the 4x
turbo, `TAPE 5` loads very fast. ESC interrupts a waiting LOAD. A `.WAV` (8 or 16-bit PCM) is played as
recorded: type the `TAPE n` used when it was recorded. For the turbo, prefer an 8-bit mono WAV: the
BL616 must deliver the sectors at the pace of the signal.

### Cursor interrupts

*Machine › Interrupts* chooses between the stock 48K / 96K board, whose interrupt acknowledge writes to a port
by mistake, and the SPlynx fix (default). How it works, the test program `INTTEST.TAP` and the demo
`CURDEMO.TAP` (48K, 96K and 128K) are described in [docs/INTERRUPTS.md](docs/INTERRUPTS.md#english).

### Disks

A **Lynx 96K or 128K** is needed (Machine › Model): the 48K has no disk interface. Choose the image with *Disk*
in the menu, then type `XROM` (LynxDOS 1.0 loads) and use the `EXT` commands:

    EXT DIR                 contents of the disk
    EXT SAVE "NAME"         save the BASIC program        EXT LOAD "NAME"
    EXT MSAVE / EXT MLOAD   machine code                  EXT ERASE "NAME", EXT RENAME, EXT INFO
    EXT FO.                 format (EXT FORMAT "A:"): answer Y to "OK to format (Y/N)?"
    EXT BOOT                CP/M disk

The BL616's menu can only open existing files: blank disks are created on the card.

```bash
python3 tools/make_blank_ldf.py /Volumes/CARD_NAME/Lynx/Disks/WORK.LDF
```

```bash
python3 tools/prepare_sd_card.py /Volumes/CARD_NAME --blank-disks 4
```

These images are already formatted: byte for byte, they are what LynxDOS 1.0's `EXT FO.` leaves
(verified in simulation), so `EXT SAVE` works right after `XROM`. `--unformatted` gives an empty image,
to be formatted with `EXT FO.`. LynxDOS 1.0 uses 200 KB of any disk (40 tracks, one side): 200 KB is
the right size. Writes go straight into the `.LDF` file on the microSD.

The Lynx has no keyboard buffer: a key typed while it runs a command is lost.

### Keyboard

Letters give capitals without Shift, as on the Lynx. Backspace is DELETE, Caps Lock is SHIFT LOCK,
End is the Lynx's End key.

- **QWERTY**: the PC keys are in the places of the Lynx's (`"` is Shift+2, `:` is the key right of
  `;`).
- **AZERTY**: letters follow their AZERTY labels. The number row gives its digit without Shift, as on
  the Lynx, and the sign printed beside it with Shift: Shift+`1` gives `&`, Shift+`3` gives `"`,
  Shift+`8` gives `_`. The other keys give the character printed on them, and AltGr gives `@`, `#`,
  `[`, `]`, `^` and `` ` ``. NanoLynx itself presses, or releases, the Lynx Shift the character
  needs. A character the Lynx lacks gives the other character of its key: `é`/`2` always gives `2`,
  `ù`/`%` always `%`, Shift+`$` gives `$`. Only `²` and the AltGr signs the Lynx lacks (`~ { | \ }`…)
  give nothing. Presses very close together go one at a time, in order, about 60 ms each.

The numeric keypad types, in QWERTY and in AZERTY, the same characters as the main keys: its digits
without Shift, `.`, `+`, `-`, `*` and `/` (NanoLynx sets the Lynx Shift for `+` and `*`), and its
Enter key is RETURN. Num Lock changes nothing: the keypad always gives its digits, as in NanoQL (its
light stays off, the BL616 firmware does not turn it on).

As in NanoQL, a key stays down at least 40 ms on the Lynx side, even if its release comes sooner (the
ROM does not see a press shorter than about 10 ms), and an "all released" USB report clears the matrix
if a release was lost.

### NanoLynx Assistant

`tools/nanolynx_assistant.pyw` takes from NanoQL Assistant what the Lynx uses. The board is connected
to the computer by its USB-C port, with the NanoQL firmware on the BL616 (NanoQL Link):

```bash
python3 tools/nanolynx_assistant.pyw
```

- **BL616**: install the NanoQL firmware, or put the Sipeed programmer back, with the board in UPDATE mode.
  Only for the first installation, or when this firmware is updated. See
  [docs/BL616.md](docs/BL616.md#english).
- **FPGA**: load a `.fs` bitstream until power off, or write it to the Flash; this is the tab for NanoLynx
  updates.
- **microSD card**: prepare a card plugged into the computer (ROM, folders, blank disks), create a
  blank disk file, or send tapes and disks to the card left in NanoLynx. Tapes (`.TAP`, `.WAV`) go
  to `Lynx/Tapes`, disks (`.LDF`) to `Lynx/Disks`, apart from the QL's files, to be opened from
  *Tape* or *Disk* in the F12 menu. A file of the same name is replaced. This needs the BL616
  firmware of NanoQL v0.3.10 or later; it can neither list nor delete these files over the link
  (only `NanoQL/Drive1` allows that).
- **Keyboard**: the computer's keyboard types on the Lynx, like a USB keyboard plugged into the
  board. The Assistant reads the physical key and asks the computer's layout (Mac or PC, AZERTY or
  QWERTY) which character it gives. Letters are the Lynx's (capital without Shift, or small letter
  without Shift if the option is unticked), the number row
  gives its digits without Shift (an option), and the other signs arrive as printed. As for the USB
  keyboard, a character the Lynx lacks gives the other character of its key (`é`/`2` always gives
  `2`). For games that use where the keys are, the option *Keys by position, no translation* no
  longer asks the computer's layout anything: each key presses the Lynx key at the same place on a
  QWERTY keyboard (the `A` key of an AZERTY keyboard gives the Lynx's `Q`, the `é`/`2` key its `2`),
  and Shift and Ctrl pass as they are, as Lynx keys; the two other options are then greyed out. The
  number row and the signs still go through NanoLynx's character decoding there: while one of those
  keys is held, the others wait until it is released, and Shift+`]` gives nothing. Letters, space,
  the arrows, Return and Shift do not have this limit. The menu's *USB keyboard* setting does not count here. F6 gives the keyboard back to the
  computer, F12 opens the menu, F10 resets the Lynx. On a Mac, Terminal or Python must be allowed in
  *Privacy & Security › Input Monitoring* and *Accessibility*. When the BL616 writes to a slow
  microSD (a menu setting being saved, for example), it may stop answering for a few seconds: the
  keyboard waits up to 30 s instead of stopping, and the keys arrive afterwards, as the USB
  keyboard's do.
- **Screenshot**: with the keyboard started, F11 saves the Lynx screen as PNG, as on NanoQL: one file per
  press, `NanoLynx-date-time-….png`, in `Pictures/NanoLynx` or the folder chosen in the *Keyboard* tab.
  F11 never reaches the Lynx. The picture comes from the Lynx's video memory, on 48K, 96K and 128K, as
  HDMI shows it, without the F12 menu or the tape line: 864 x 704, or 1024 x 704 with *Aspect: Wide*
  (944 x 720 and 1024 x 720 with the *x3 cropped* scanlines). It has the scanlines and the *Smoothing*
  chosen in the F12 menu, unless *Scanlines and smoothing of the F12 menu in the screenshots* is unticked. The Lynx and its keyboard are paused
  during the transfer, so that the picture is of one moment; the Lynx goes on by itself after 2 s if the
  computer disappears. This needs a NanoLynx bitstream with `src/lynx_screenshot.sv`: with an older one,
  the Assistant says so and the Lynx goes on. On a Mac, if F11 shows the desktop, remove that shortcut in
  *System Settings › Keyboard › Keyboard Shortcuts › Mission Control*.

On the command line, `tools/nanolynx_link.py` does the same (`keyboard`, `keymap`, `lynx-put`,
`sd-put --card-folder`, `sd-list`, `fpga`, `fpga-flash`, `screenshot`); `python3 tools/nanolynx_link.py keymap` shows what each key gives,
and `--positional` (with `keyboard` or `keymap`) chooses keys by position.
`tools/test_nanolynx_keyboard.py` checks the translation without a board. For the BL616:
`tools/nanolynx_bl616.py` (`check`, `flash`), checked without a board by `tools/test_nanolynx_bl616.py`.
`screenshot [folder]` saves a screenshot without starting the keyboard: `--native` gives the Lynx's own
pixels (256 x 256, or 512 x 256 on the 128K) and `--plain` a picture without scanlines or smoothing;
`tools/test_nanolynx_screenshot.py` checks the screenshots without a board.

NanoQL Assistant's remote keyboard works too, but it sends characters prepared for the QL: NanoLynx
recovers them (signs `!"#$%&'()*+,-./:;<=>?@[]^_`), but the number row keeps the computer's habits
there. On Windows with a French keyboard, it must be forced to `--ql-layout uk`.

### Architecture

```
            microSD (images)                     USB keyboard/joysticks
                  │                                       │
           ┌──────┴──────── BL616: FPGA Companion ────────┴──────┐
           │ SPI: system (XML menu, settings), HID, OSD, SD      │
           └──────┬──────────────────────────────────────────────┘
                  │ 512-byte sectors (slot 0 ROM, 1 tape, 2 disk)
   lynx_sd_arbiter ├─ lynx_rom_loader ─→ SDRAM (96 KiB ROM + 2 x 64 KiB RAM)
                   ├─ lynx_tape_sd ────→ lynx_tap / lynx_wav ─→ tape input
                   └─ WD1793 bridge
                                          lynx_sdram (WAIT_n)
                                                 │
   lynx_machine: shared Z80 (t80sv) + 6845 + WD1793, lynx_48k / lynx_128k (I/O, decoding),
                 BSRAM VRAM 16 + 16 + 32 KiB
                  │ 6845 state; VRAM read port at 74.25 MHz
   lynx_video_hdmi: each HDMI line read from the VRAM → scaled 720p, at the Lynx's rate
                  │  (and each 6845 line for lynx_scart → 15 kHz RGB SCART + sigma-delta sound)
                  │
   companion OSD → lynx_hdmi (TMDS + 48 kHz audio)
```

- **Models**: one Z80 and one 6845 serve both of Kyp's machines. `lynx_48k` and `lynx_128k` only
  decode the bus; the one not selected stays in reset. The Z80 runs at 4 MHz (48K, 96K) or 6 MHz
  (128K), the 6845 at 0.75 or 1.5 MHz. The video memory is three BSRAMs: two of 16 KiB (the 48K's
  banks 2 and 3, the 128K's red and blue planes) and one of 32 KiB (the 128K's green and alt green
  planes).
- **Memory**: the ROM (`lynx_boot.rom`: 8 pages of 8 KiB for the 48K / 96K, then 4 for the 128K) and
  the user RAM (bank 1, and the 128K's bank 4) are in SDRAM. A Z80 read starts as soon as MREQ and RD
  go low, and the byte is taken as soon as the SDRAM gives it: WAIT_n is high again 7 clocks after
  MREQ, before the Z80 samples it in T2 (8 clocks at 6 MHz, 12 at 4 MHz). The 128K can write one byte
  to banks 1 and 4 at once: the two writes are done one after the other. The refresh is placed just
  after an answered read: no cycle is stretched. In turbo, the wait states are real and the tape's time base only counts the T-states
  actually executed, so that the ROM's loops always measure the right durations.
- **Video**: like NanoQL, which reads each QL line from memory, NanoLynx no longer has a frame buffer.
  During the line retrace, the HDMI side reads the next line from the Lynx's video memory (the BSRAM
  read port, at 74.25 MHz), 32 bytes of each colour (64 on the 128K), into a two-line buffer, then
  scales it up. The
  addresses are the 6845's: at the start of each Lynx frame, the Lynx side records the start address
  the 6845 has just taken from R12/R13, and R1, R6 and R9; the HDMI frame then walks rows of R9+1
  lines from there.
- **Scaling**: in *Original*, a Lynx pixel becomes 3.375 x 2.75 HDMI pixels (ratio 1.23:1, a real
  Lynx's on a PAL TV: 7.375 MHz / 6 MHz). With nearest neighbour it is therefore 3 or 4 pixels wide
  and 2 or 3 lines tall. With *Smoothing*, the part of an HDMI pixel in the next Lynx pixel is an
  exact fraction (eighths here, sixteenths on the 128K): its colour is the mix of both. With
  *Scanlines* in *All lines*, as on NanoQL, each Lynx line has the brightness profile 1 - s v² (v from
  -1 to 1 across the line, s = 3/8, 6/8, 1: edges at 5/8, 2/8 or 0 of the brightness for Light,
  Medium, Strong), and each HDMI line takes the exact light of the parts of the one or two Lynx
  lines it covers. An HDMI line always starts at one of 11 quarters of a Lynx line: the two lines'
  weights are a small table worked out beforehand. The next Lynx line is read too, into a second
  buffer, and each channel is (h_a x g_a + h_b x g_b) / 256 (h: level along the line, smoothing
  included; g: the two lines' weights), with six 9 x 9 multipliers. In *x3 cropped*, the vertical
  scale becomes 3 so the dark lines are even, and the width 944 (x 59/16, the same 1.23:1 ratio);
  the three HDMI lines of a Lynx line are at 7/8, 8/8, 6/8 of their level (Light), 6/8, 8/8, 4/8
  (Medium) or 5/8, 8/8, 2/8 (Strong).
- **Rate**: NanoQL fixed the judder at 50 Hz by bringing its output (50.076 Hz) close to the QL's rate
  (50.080 Hz). The Lynx runs at 49.761 Hz (48 x 314 characters at 0.75 MHz), which is exactly
  1,492,128 periods of 74.25 MHz, because both clocks come from the board's 27 MHz crystal. In
  *50 Hz* (default), as NanoQL, every line has the same length, the closest to the Lynx: 750
  lines of 1989 periods (49.774 Hz; 128K: 1977, 50.076 Hz, as NanoQL) instead of 1980. The picture
  only slips one frame about every 79 s (128K: 4 min), against 4 s with 1980. On 6 December 2026, an
  HDMI capture card advised for NanoQL showed a slanted picture with the locked mode below, whose
  lines change length, and a screen shook while it locked: that mode became an option. In
  *50 Hz lock*, each HDMI frame lasts exactly one Lynx frame: 750 lines of 1989 or 1990
  periods. The picture never slips against the Lynx. On top of that, the HDMI frame is put in phase
  with the Lynx's:
  each Lynx frame start is timed on the HDMI raster, and the gap is made up over the next lines by
  lengthening or shortening them by at most 2 periods (at most 1400 per frame). The gap is zero one
  frame later. At start-up, locking takes at most 11 seconds. Once locked, the HDMI picture starts
  2 lines after the Lynx's, with the start address the 6845 took for that frame: a program that
  writes the screen in step with the Lynx no longer tears the picture. Only the lines' front porch
  varies (sync 449 periods after the picture, back porch 218 to 223 periods instead of 220; 128K: sync
  437 periods after the picture). *50 Hz std* gives the standard 720p 50 Hz (1980 periods).
- **Resources** (Gowin EDA 1.9.12.04, GW2AR-LV18QN88C8/I7):

  | Resource | Use |
  |---|---:|
  | Logic | 15,105 / 20,736 (73 %) |
  | Registers | 6,362 / 15,915 (40 %) |
  | BSRAM | 45 / 46 (98 %) |
  | rPLL | 2 / 2 |

  Build of 5 December 2026, with the line-by-line video. The HDMI renderer uses only 342 LUTs,
  127 ALUs and 1 BSRAM block; BSRAM goes from 35 to 24 blocks. Logic has grown since the first build
  (47 %) mostly with the tape information line (`lynx_tape_info`, 1,393 LUTs) and the keyboard
  (`lynx_companion_hid`, 1,751 LUTs). Fmax: 47.52 MHz for the 48 MHz system domain (−0.21 ns on
  5 paths, 25 logic levels; it was 48.15 MHz), 75.1 MHz for the 74.25 MHz HDMI domain. The report's
  other negative paths all started from `hdmi_out/audio_phase[4]`, the 48 kHz audio clock that Gowin
  took for a 100 MHz clock, and filled the list of worst paths. Since then, `src/NanoLynx.sdc` declares
  each clock (48 MHz, 74.25 MHz, the BL616's SPI, 48 kHz audio, 27 MHz) and declares them asynchronous
  to each other: the report only shows each domain's real paths. The next build showed 10 paths too
  long at 48 MHz and 5 at 74.25 MHz; they are shortened: the SDC gives the Z80's internal paths
  3 clocks (it only moves one clock in 3 in turbo, one in 12 otherwise), `lynx_companion_hid`
  registers the SPI byte and its key lookup before handling them, `lynx_tape_info` registers its text
  before comparing it, and the TMDS encoder (`src/hdmi/tmds_channel.sv`) works in two stages (the
  whole HDMI stream is one pixel later, checked identical over 200,000 random pixels). With these
  fixes (build of 5 December, 16:25), the 48 MHz domain reaches 48.32 MHz (20 logic levels); logic
  stays at 71 % and BSRAM at 25 / 46. Only the debug line still missed by 1.36 ns at 74.25 MHz: it
  now takes its column two pixels ahead and registers it before looking up the character (same
  picture in simulation). Build of 5 December, 17:21: no failing path; 49.83 MHz for the 48 MHz
  domain (19 logic levels), 77.0 MHz for the 74.25 MHz HDMI domain, worst slack +0.49 ns. With the
  Lynx 128K (build of 5 December, 18:53): no failing path; 51.13 MHz for the 48 MHz domain,
  74.71 MHz for the HDMI domain (worst slack +0.08 ns, from the variable line length to `hdmi.sv`'s
  audio packets). Its video memory adds 16 BSRAM blocks. With the SCART output (build of 6 December,
  12:34): no failing path, 49.65 MHz for the 48 MHz domain, 78.03 MHz for the HDMI domain (worst slack
  +0.65 ns); it adds about 450 logic cells and 2 BSRAM blocks (the SCART line buffer and the F12
  menu's second copy). With fixed lines as the 50 Hz default (build of 6 December, 17:49): no
  failing path, 51.13 MHz for the 48 MHz domain, 75.68 MHz for the HDMI domain (worst
  slack +0.26 ns, from the tape line to the debug line). With smoothing and scanlines (14 December):
  the first build missed 74.25 MHz by 0.45 ns (71.87 MHz), from the Scanlines setting through the mix
  computation to the levels; the geometry is now registered and the computation takes four stages
  instead of three, the first working one pixel ahead (same picture in simulation). Next build: no
  failing path, 51.43 MHz for the 48 MHz domain, 77.21 MHz for the HDMI domain (worst slack
  +0.52 ns). After moving the scanline window to lines 5 to 244 (build of 14 December, 15:58): no failing path, but only just; 48.22 MHz for the 48 MHz domain, 74.28 MHz for the
  HDMI domain (worst slack +0.006 ns, in the tape line). Only a constant changed: the gap comes from
  placement, which varies from one build to the next. Without the debug line (build of 17 December,
  23:06): 1,143 logic cells and 296 registers fewer, no failing path;
  80.79 MHz for the HDMI domain (worst slack +1.09 ns), 48.22 MHz for the 48 MHz domain (worst
  slack +0.10 ns, on a three-cycle Z80 path). With the tape line's small letters (build of
  17 December, 23:43): no failing path; 76.77 MHz for the HDMI domain (worst slack +0.44 ns, in
  `lynx_video_hdmi`), 48.96 MHz for the 48 MHz domain. With *All lines* scanlines (build of
  21 December, 18:48, figures in the table): 2 more BSRAM blocks and 5 more 9 x 9 multipliers (8 in
  all), no failing path; 77.41 MHz for the HDMI domain (worst slack +0.55 ns), 48.70 MHz for the
  48 MHz domain (worst path in the Z80).

| File | Origin |
|---|---|
| `src/lynx/lynx_48k.v`, `cpu.v`, `vram.v`, `UM6845R.v`, `wd1793.sv`, `lynx_tap.sv`, `lynx_wav.sv`, `t80sv/` | Lynx48_MiSTer (`cpu.v` and `lynx_48k.v`: WAIT_n input added; `lynx_48k.v`, `vram.v`, `UM6845R.v`: `video_48k` replaced by the HDMI renderer, which has its own read clock and gets the 6845 state; `UM6845R.v`: cursor on lines R10 to R11 included, as a real 6845; `lynx_48k.v`: the stock board's interrupt acknowledge, as an option) |
| `src/lynx/lynx_128k.v` | Lynx48_MiSTer's `lynx_128k.v` (Kyp's lynx128): Z80 and 6845 taken out, cursor interrupt synchronous and 40 µs long |
| `src/lynx/lynx_machine.sv` | derived from Lynx48_MiSTer's `lynx_core.sv` (shared Z80 and 6845, external memory, pause) |
| `src/hdmi/`, `src/sdram/sdram.v`, `src/gowin_*`, `src/companion/vendor/`, `src/ws2812_status.sv`, `src/NanoLynx.cst` | NanoQL (MiSTeryNano, hdl-util/hdmi; `hdmi.sv`: variable line length, `tmds_channel.sv`: two stages) |
| `src/companion/lynx_companion_sysctrl.sv`, `lynx_companion_osd.sv`, `src/lynx_boot_status.sv`, `src/lynx_rom_loader.sv`, `src/lynx_sd_arbiter.sv`, `src/lynx_hdmi.sv` | adapted from NanoQL |
| `src/lynx_sdram.sv`, `src/lynx_tape_sd.sv`, `src/lynx_video_hdmi.sv`, `src/lynx_screenshot.sv`, `src/companion/lynx_companion_hid.sv`, `src/nanolynx_top.sv` | new |

### Simulation

Verilator 5 is enough (`brew install verilator`). Lynx48_MiSTer must be cloned next to NanoLynx for the
ROM.

```bash
sh sim/lint.sh
```

```bash
sh sim/run_boot.sh +frames=200 "+keys=PRINT 7-2~" +hdmi=1
```

```bash
sh sim/run_tape_sd.sh
```

```bash
sh sim/run_companion.sh
```

```bash
sh sim/run_tape_info.sh
```

```bash
sh sim/run_disk.sh
```

```bash
PYTHON=~/venv/bin/python sh sim/run_screenshot.sh
```

`run_screenshot.sh` has the real code of `tools/nanolynx_link.py` read the simulated Lynx's screen through
the BL616's SPI, on 48K, 96K and 128K, with and without scanlines and smoothing, and compares each picture with HDMI
point by point (`PYTHON`: a Python with pyserial).

The interrupt simulations (`sim/run_int.sh`, `sim/run_int128.sh`) are described in
[docs/INTERRUPTS.md](docs/INTERRUPTS.md#simulation-1).

`run_boot.sh` goes the whole way: fake microSD → ROM loader → SDRAM controller → SDRAM model → Lynx →
line-by-line HDMI renderer → pictures `sim/out/*.ppm` (the Lynx lines as the renderer reads them, and
`*_scart.ppm` for the SCART output as its pins give it, compared with HDMI at each frame, and
`hdmi_720p.ppm` with `+hdmi=1`). Options: `+model=0|1|2|3`, `+turbo=1`, `+frames=N`, `+keys=text`
(`~` = RETURN, `!` = ESC), `+keystart=N`, `+wide=1`, `+smooth=1`, `+scan=0|1|2|3`, `+scan3=1` (scanlines x3), `+vmode=0|1|2|3` (50 Hz, 60 Hz, 50 Hz std, 50 Hz locked),
`+locklog=N` (HDMI phase error of the first N Lynx frames), `+tap=file.tap` (tape played by
`lynx_tap`, with `+tapturbo=1` for 4x; the position is shown every 20 frames). `+usb=text` types the text on a
simulated AZERTY USB keyboard, through `lynx_companion_hid` (`|` = one-second pause, `{` = Num Lock,
`+usbfast=1`: press and release sent together as the BL616 does).

After a Gowin build, this script reads, in `impl/gwsynthesis/NanoLynx.vg`, the USB keyboard's key table
that Gowin put in a ROM, and compares it with the one in the code:

```bash
python3 sim/check_hid_rom.py
```

An earlier synthesis filled the empty entries of that ROM with the Lynx's `1` key: every PC key without
a Lynx equivalent (Num Lock, F1, Tab…) typed "1" on the board, never in simulation.

After a change to the menu `src/companion/nanolynx.xml`:

```bash
python3 tools/build_companion_config.py
```

### Roadmap

- try the SCART output on the board;
- test `.WAV` tapes on the board;
- `.TZX` images (tzxplayer);
- try the Lynx 128K's tapes and disks on the board;
- real tape input on a pin of the board.

### Credits

- **Kyp**: the FPGA Lynx ([lynx](https://github.com/Kyp069/lynx), [lynx128](https://github.com/Kyp069/lynx128));
- **Shaeon** (Carlos Palmero): the MiSTer merge, the ROM set and `make_roms.py`;
- **alanswx** and the Lynx48_MiSTer contributors (rampa069, Yo_Me, JasonA, JimmyStones, Fernando
  Mosquera…): the Lynx48_MiSTer core, `lynx_tap`, `lynx_wav`;
- **Rodimus** and the T80 authors: t80sv; **Sorgelig**: UM6845R and WD1793;
- **Jonathan Markland** (Jynx), **MAME** (camplynx): the hardware reference;
- **pR-0000** ([NanoQL](https://github.com/pR-0000/NanoQL)): the Tang Nano 20K infrastructure, the BL616
  firmware and NanoQL Link, installed here with their consent;
- **Till Harbaum** (MiSTeryNano, FPGA Companion),
  **Sameer Puri** (hdl-util/hdmi).

### Licence

GPL v3 (`LICENSE`), like Lynx48_MiSTer and NanoQL. `src/lynx/t80sv` keeps T80's BSD-style licence.
No ROM is distributed with NanoLynx.
