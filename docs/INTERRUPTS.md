# NanoLynx : interruptions du curseur / cursor interrupts

[Français](#français) · [English](#english) · [README](../README.md)

## Français

Sur le Lynx, `/INT` vient de la sortie CURSOR du 6845 : R14/R15 et R10/R11 placent l'interruption n'importe où
sur l'écran, et le vecteur `RST 38h` de la ROM (48K et 96K) passe par 6297h, en RAM. La ROM laisse d'ailleurs
le curseur fixe, d'une seule ligne, sur le dernier caractère de l'image : une interruption par image, en bas
de l'écran. Mais elle ne fait jamais `EI`.

### Le défaut de la carte 48K / 96K

La carte du 48K et du 96K a un défaut : quand le Z80 acquitte une interruption (`/M1` et `/IORQ` à 0, ni `/RD`
ni `/WR`), les décodeurs de ports y voient une écriture, au port que donne l'octet bas de PC. La conversion
SPlynx de Phoenixx Software ajoute le `/M1` manquant. *Machine › Interrupts* choisit :

- **SPlynx fix** (défaut) : l'acquittement n'écrit nulle part. C'est ce que NanoLynx a toujours fait.
- **Original** : la carte d'origine. Selon l'octet bas de PC, l'acquittement écrit FFh dans :

| Octet bas de PC | Port | Effet |
|---|---|---|
| 7Fh, FFh | 7Fh, bancs mémoire | ROM et RAM disparaissent : le programme se plante |
| 80h, 81h, 88h, 89h… B8h, B9h | 80h | vert alternatif affiché, moteur en marche |
| 84h, 85h, 8Ch, 8Dh… BCh, BDh | 84h, son | niveau maximal du DAC : un clic |

Si PC est quelconque, une interruption sur 128 touche les bancs : à 50 Hz, un plantage au bout de 2 à 3
secondes en moyenne. Un programme dont le `HALT` et les boucles évitent ces adresses marche en revanche sur la
carte d'origine.

Ce qui est établi, sur le schéma 48K/96K de Camputers et sur le relevé de la carte v3 par Andy Lewis, qui
concordent : IC74 (horloge des bancs) ne reçoit que `/IORQ` et la sortie d'IC63, qui réunit A0 à A6 ; IC47
(les autres ports) reçoit `/RD` et jamais `/WR`. Ce qui est supposé : l'octet FFh, parce que personne ne
pilote alors le bus et qu'une entrée LS en l'air se lit 1. Rien n'a été vérifié sur un vrai Lynx. Ne sont pas
simulés : le port 82h (UART, absent de NanoLynx) et le bit 7 du port 84h (pas à pas par NMI). Le 128K n'a pas
ce défaut : son schéma qualifie les écritures par `/WR` et les lectures par `/RD`, l'option n'y change donc
rien.

### Durée de `/INT` sur le 128K

Le schéma du 128K (feuille 5) fait passer CURSOR par un monostable 4538 (39 kΩ, 1 nF, annoté 40 µs ± 8 µs) avant
`/INT`, que la touche BREAK tire aussi directement. NanoLynx tient donc `/INT` 240 cycles du Z80 à partir du
début du curseur, soit 40 µs à 6 MHz (15 µs en turbo cassette, donc autant de cycles pour le programme). Une
instruction longue ou un court `DI` ne font plus perdre d'interruption ; en contrepartie, comme sur le schéma,
une routine plus courte que 40 µs qui refait `EI` est appelée plusieurs fois de suite. Celle de la ROM n'est
pas concernée : elle attend environ 540 µs, puis prend un `/INT` encore bas pour BREAK. Sur le 48K et le 96K,
`/INT` reste la sortie CURSOR elle-même (1,33 µs).

### Programme de test : INTTEST

`software/inttest/INTTEST.TAP` (48K, 96K et 128K). Copiez-le dans `Lynx/Tapes` sur la microSD, montez-le
(*Tape*), puis :

    MLOAD "INTTEST"

| Touche | |
|---|---|
| flèches | déplacent le curseur du 6845 ; la ligne rouge suit l'interruption, avec un trou à sa colonne |
| T | compte les interruptions prises en 50 images (2 s), avec des instructions courtes puis longues |
| P | change l'adresse du `HALT` : SAFE, PORT80, PORT84, PORT7F |
| B | bande verte affichée en direct pendant 16 lignes après l'interruption |
| X | retour au BASIC |

*Interrupt at line* est mesurée, pas recopiée : le programme compte les lignes entre deux interruptions de la
même image, et doit retrouver *Cursor line*. Avec *Original*, PORT80 fait clignoter l'écran en vert, PORT84
fait bourdonner le son et PORT7F plante la machine (*Reset Lynx*) ; avec *SPlynx fix*, les quatre adresses
marchent. En simulation, *T* donne 048 et environ 015 pour 50 demandes, dans les deux réglages : `/INT` ne
dure que 1,33 µs (5,3 cycles), et le Z80 ne le regarde qu'à la fin de chaque instruction ; dans `HALT`, aucune
n'est perdue. La bande de *B* n'est à la bonne hauteur que sur la sortie Péritel : l'image HDMI est relue dans
la mémoire vidéo à son propre rythme. Sur le 128K, *T* donne 050 et 050, grâce au `/INT` de 40 µs, et les
quatre adresses marchent dans les deux réglages : sa carte n'a pas le défaut.

### Démo : CURDEMO

`software/curdemo/CURDEMO.TAP` (48K, 96K et 128K), à charger de même par `MLOAD "CURDEMO"` ; X revient au
BASIC. Tout y est cadencé par le curseur, cinq fois par image : sur la dernière ligne, pour préparer puis
recopier le grand texte défilant (il avance de 2 pixels par image, sans coupure en Péritel et en *50 Hz
lock* ; dans les autres modes HDMI, une coupure peut traverser les lettres de temps en temps), et sur la première
ligne de chacune des quatre barres. Une barre n'écrit rien en mémoire vidéo : elle montre le vert alternatif,
plein, à la place du vert normal, ligne par ligne ; le noir devient vert, le bleu cyan, le rouge jaune et le
magenta blanc. Son `HALT` est à une adresse sans port : elle marche dans les deux réglages. En HDMI, les
barres sont entières et régulières mais à une autre hauteur que sur la Péritel, qui glisse lentement hors du
mode *50 Hz lock*. Le programme reconnaît le 128K à sa ROM et adapte ses ports, sa largeur d'écran (512
points) et ses durées (Z80 à 6 MHz). Le grand texte y est jaune sur un bandeau rouge, et non sur fond noir :
le 128K n'écrit qu'une couleur à la fois, sur des lignes deux fois plus longues. La ROM y est coupée, parce
que sa routine d'interruption attend 540 µs.

### Reconstruire les programmes

Les deux programmes sont écrits en assembleur (`software/inttest/inttest.asm`, `software/curdemo/curdemo.asm`) ; pour les reconstruire avec z88dk :

```bash
python3 software/build.py
```

### Simulation

```bash
sh sim/run_int.sh +ackio=1 +keys=PPP
```

`run_int.sh` lance le programme de test des interruptions sur la machine seule (sans SDRAM ni HDMI, donc bien
plus vite), ou la démo avec `PROG=curdemo` devant : `+ackio=1` pour *Original*, `+model=0|1|3` (48K, 96K,
128K), `+keys=` (`^ v < >` pour les flèches), `+intlog=N` (ligne, colonne et PC des N premiers acquittements),
`+line=N`, `+column=N`, `+shots=N` (une image toutes les N, telle que le faisceau la dessine). Il lui faut
`z88dk-z80asm`. `sh sim/run_int128.sh` contrôle la durée de `/INT` sur le 128K et les interruptions prises
(`sim/int128.asm` à la place de la ROM, `+turbo=1` pour le Z80 à 16 MHz).

## English

On the Lynx, `/INT` comes from the 6845's CURSOR output: R14/R15 and R10/R11 put the interrupt anywhere on the
screen, and the ROM's `RST 38h` vector (48K and 96K) goes through 6297h, in RAM. The ROM even leaves the
cursor steady, one line high, on the last character of the picture: one interrupt a frame, at the bottom of
the screen. But it never does `EI`.

### The 48K / 96K board's fault

The 48K and 96K board has a fault: when the Z80 acknowledges an interrupt (`/M1` and `/IORQ` low, neither
`/RD` nor `/WR`), the port decoders see a write, to the port that the low byte of PC gives. Phoenixx
Software's SPlynx conversion adds the missing `/M1`. *Machine › Interrupts* chooses:

- **SPlynx fix** (default): the acknowledge writes nowhere. This is what NanoLynx has always done.
- **Original**: the stock board. Depending on the low byte of PC, the acknowledge writes FFh to:

| Low byte of PC | Port | Effect |
|---|---|---|
| 7Fh, FFh | 7Fh, memory banks | ROM and RAM go away: the program crashes |
| 80h, 81h, 88h, 89h… B8h, B9h | 80h | alt green shown, motor on |
| 84h, 85h, 8Ch, 8Dh… BCh, BDh | 84h, sound | DAC at full level: a click |

If PC can be anything, one interrupt in 128 hits the banks: at 50 Hz, a crash after 2 to 3 seconds on average.
A program whose `HALT` and loops avoid these addresses does work on the stock board.

What is established, from Camputers' 48K/96K circuit diagram and Andy Lewis's one of the v3 board, which
agree: IC74 (the banks' clock) only gets `/IORQ` and the output of IC63, which gathers A0 to A6; IC47 (the
other ports) gets `/RD` and never `/WR`. What is assumed: the byte FFh, because nothing drives the bus at that
moment and an open LS input reads 1. Nothing was checked on a real Lynx. Not simulated: port 82h (the UART,
which NanoLynx does not have) and bit 7 of port 84h (single step by NMI). The 128K does not have this fault:
its diagram qualifies writes with `/WR` and reads with `/RD`, so the option changes nothing there.

### Length of `/INT` on the 128K

The 128K's diagram (sheet 5) takes CURSOR through a 4538 monostable (39 kΩ, 1 nF, marked 40 µs ± 8 µs) before `/INT`,
which the BREAK key also pulls directly. NanoLynx therefore holds `/INT` for 240 Z80 cycles from the start of
the cursor, 40 µs at 6 MHz (15 µs with the tape turbo, so as many cycles for the program). A long instruction
or a short `DI` no longer loses an interrupt; in return, as on the diagram, a routine shorter than 40 µs that
does `EI` again is called several times in a row. The ROM's own is not concerned: it waits about 540 µs, then
takes an `/INT` still low for BREAK. On the 48K and the 96K, `/INT` remains the CURSOR output itself (1.33
µs).

### Test program: INTTEST

`software/inttest/INTTEST.TAP` (48K, 96K and 128K). Copy it to `Lynx/Tapes` on the microSD, mount it (*Tape*),
then:

    MLOAD "INTTEST"

| Key | |
|---|---|
| arrows | move the 6845's cursor; the red line follows the interrupt, with a gap at its column |
| T | counts the interrupts taken in 50 frames (2 s), with short instructions, then long ones |
| P | changes the address of the `HALT`: SAFE, PORT80, PORT84, PORT7F |
| B | green band shown live for 16 lines after the interrupt |
| X | back to BASIC |

*Interrupt at line* is measured, not copied: the program counts the lines between two interrupts of the same
frame, and must find *Cursor line* again. With *Original*, PORT80 makes the screen flash green, PORT84 makes
the sound buzz and PORT7F crashes the machine (*Reset Lynx*); with *SPlynx fix*, all four addresses work. In
simulation, *T* gives 048 and about 015 for 50 requests, in both settings: `/INT` only lasts 1.33 µs (5.3
cycles), and the Z80 only looks at it at the end of each instruction; in `HALT`, none is lost. The band of *B*
is at the right height only on the SCART output: the HDMI picture is read back from the video memory at its
own pace. On the 128K, *T* gives 050 and 050, thanks to its 40 µs `/INT`, and all four addresses work in both
settings: its board does not have the fault.

### Demo: CURDEMO

`software/curdemo/CURDEMO.TAP` (48K, 96K and 128K), loaded the same way with `MLOAD "CURDEMO"`; X goes back to
BASIC. The cursor paces everything, five times a frame: on the last line, to make then copy the big scrolling
text (it moves 2 pixels a frame, without tearing on SCART and in *50 Hz lock*; in the other HDMI modes a tear
can cross the letters now and then), and on the first line of each of the four bars. A bar writes nothing to
the video memory: it shows the alternative green plane, full, in place of the normal one, line by line; black
turns green, blue cyan, red yellow and magenta white. Its `HALT` is at an address that selects no port, so it
works in both settings. On HDMI the bars are whole and even, but not at the same height as on SCART, and slip
slowly outside the *50 Hz lock* mode. The program knows the 128K by its ROM and adapts its ports, its screen
width (512 dots) and its timing (6 MHz Z80). The big text is yellow on a red band there, not on black: the
128K writes one colour at a time, on lines twice as long. Its ROM is switched off, because its interrupt
routine waits 540 µs.

### Rebuilding the programs

Both programs are in assembly (`software/inttest/inttest.asm`, `software/curdemo/curdemo.asm`); to rebuild
them with z88dk:

```bash
python3 software/build.py
```

### Simulation

```bash
sh sim/run_int.sh +ackio=1 +keys=PPP
```

`run_int.sh` runs the interrupt test program on the machine alone (no SDRAM, no HDMI, so much faster), or the
demo with `PROG=curdemo` in front: `+ackio=1` for *Original*, `+model=0|1|3` (48K, 96K, 128K), `+keys=` (`^ v
< >` for the arrows), `+intlog=N` (line, column and PC of the first N acknowledges), `+line=N`, `+column=N`,
`+shots=N` (a picture every N frames, as the beam draws it). It needs `z88dk-z80asm`. `sh sim/run_int128.sh`
checks how long `/INT` lasts on the 128K and the interrupts taken (`sim/int128.asm` in place of the ROM,
`+turbo=1` for the Z80 at 16 MHz).
