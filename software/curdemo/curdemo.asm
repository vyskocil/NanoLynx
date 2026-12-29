; CURDEMO - a demo of the cursor interrupt on the Camputers Lynx 48K / 96K / 128K.
;
; /INT comes from the 6845's CURSOR output, so the CPU can wait for any line of the picture: put the
; cursor there, HALT. This program does it five times a frame:
;
;   - line 251, the last one: the blanking starts, and gives the demo its 50 Hz clock. The next
;     picture of the big text is made first, in RAM, then copied to the video memory (red and green
;     banks in the same write): it moves 2 pixels a frame. The copy comes last because NanoLynx's
;     HDMI, in its 50 Hz lock mode, reads the text's lines a little after the beam, about 28 lines
;     into the blanking: a copy at that moment cut the letters in two;
;   - the first line of each of the four bars. A bar is one write a line to port 80h, which shows
;     the alternative green plane (full) in place of the normal one (black but for the big text):
;     black turns green, blue cyan, red yellow, magenta white. No video memory is written.
;
; Nothing else waits or counts frames. On SCART and on a real Lynx the bars are exactly where the
; cursor puts them; NanoLynx's HDMI draws the screen at its own pace, so there they are at another height.
;
; The interrupt handler is one RET at 6297h: the program goes on after its HALT. That HALT is at an
; address that selects no port, so the demo also works on a stock board (see README).
;
; Lynx 128K: found by the second byte of its ROM; a table then patches the few places that differ
; (patches, below). Its screen is 64 bytes wide with one 16 KiB plane per colour (red 0000h, blue
; 4000h, green 8000h, alt green C000h), written one at a time through port 82h, and its Z80 runs at
; 6 MHz. The big text is then written to the green plane alone, over a red band: yellow on red. The
; ROM's interrupt routine waits 540 us, too long here: the ROM is switched off and 0038h is a RET.
;
; Build: python3 software/build.py (z88dk's z80asm). Load: MLOAD "CURDEMO". X: back to BASIC.
; Timing assumes a Z80 without wait states, as in NanoLynx.
; SPDX-License-Identifier: GPL-3.0-or-later

        DEFC VIDEO   = $80              ; b4 alt green shown, b5 CPU access to the video memory
        DEFC BANKS   = $FF7F            ; b0 no write to the RAM, b1 write bank 2, b2 write bank 3
        DEFC BANK128 = $82              ; 128K: b3 ROM off, b5-b6 write the video memory, b7 not the RAM
        DEFC CRTREG  = $86
        DEFC CRTDAT  = $87

        DEFC PRINT   = $0008            ; ROM: character in A
        DEFC CLS     = 4                ; its control code (VDU 4): all planes PROTECT leaves, to PAPER
        DEFC CURSX   = $6254            ; text position: X in 2-pixel units, Y in lines
        DEFC INK     = $625B            ; b0 blue, b1 red, b2 green
        DEFC PAPER   = $625C
        DEFC PROTECT = $626B            ; planes the ROM must not write, same bits
                                        ; (on the 128K, b3 of these three is the alt green)
        DEFC GRNBNK  = $6292            ; address of the green plane: C000h, alt green 8000h
        DEFC VECTOR  = $6297            ; RST 38h jumps here

        DEFC RST38   = $0038            ; 128K, ROM off: the interrupt routine
        DEFC OUT80   = $61E4            ; 128K ROM's copies of ports 80h and 82h
        DEFC OUT82   = $61E5

        DEFC BLUE    = $A000            ; in bank 2
        DEFC RED     = $C000            ; in bank 2; the green plane is at C000h too, in bank 3

        DEFC BARS    = 4
        DEFC BARCOL  = 22               ; the write that follows the HALT then falls in the horizontal
                                        ; blanking: 80 T later, column 37 (32 are displayed)
        DEFC BARCOL2 = 56               ; the same on the 128K: 70 T later, column 73 (64 are displayed)
        DEFC TITLEY  = 16               ; the big LYNX: 7 dots of 12 lines, dots of 8 pixels
        DEFC TITLEX  = 4
        DEFC SCROLLY = 229              ; the big text: 7 dots of 2 lines

        ORG  $8000

start:  di
        ld   (oldsp),sp
        im   1
        ld   a,($0001)                  ; the 128K's ROM starts with DI, IM 1
        cp   $ED
        jr   nz,patched
        ld   hl,patches
        ld   b,PATCHES
patch:  ld   e,(hl)
        inc  hl
        ld   d,(hl)
        inc  hl
        ld   a,(hl)
        inc  hl
        ld   (de),a
        djnz patch
patched:
        ld   hl,work
        ld   de,work+1
        ld   bc,WORKLEN-1
        ld   (hl),0
        ldir

        ; black screen, alt green plane full
        ld   a,7
        ld   (INK),a
        ld   a,(is128)
        or   a
        jr   z,clear48
        ld   a,(PROTECT)
        ld   (oldprot),a
        xor  a
        ld   (PROTECT),a
        ld   a,8
        ld   (PAPER),a
        ld   a,CLS
        rst  PRINT
        xor  a
        ld   (PAPER),a
        ld   a,8                        ; the texts leave the alt green alone
        ld   (PROTECT),a
        jr   cleared
clear48:
        ld   a,$C9
        ld   (VECTOR),a
        xor  a
        ld   (PAPER),a
        ld   (PROTECT),a
        ld   a,CLS
        rst  PRINT
        ld   hl,$8000
        ld   (GRNBNK),hl
        ld   a,3                        ; green only
        ld   (PROTECT),a
        ld   a,4
        ld   (PAPER),a
        ld   a,CLS
        rst  PRINT
        xor  a
        ld   (PAPER),a
        ld   (PROTECT),a
        ld   hl,$C000
        ld   (GRNBNK),hl
cleared:
        ld   a,3                        ; magenta
        ld   (INK),a
        ld   hl,texts
        call message
        ld   a,5                        ; cyan
        ld   (INK),a
        call message
        ld   a,(is128)
        or   a
        call nz,romoff
        call title
        ld   hl,BLUE+(SCROLLY-4)*32     ; a blue line above and below the big text
        call rule
        ld   hl,BLUE+(SCROLLY+17)*32
        call rule
        ld   a,(is128)
        or   a
        call nz,band

;--- one frame --------------------------------------------------------------------------------------

frame:  ld   e,3                        ; line 251, column 31
        ld   hl,(last)
        call cursor
        call waitint
scrollc: call scroll                    ; the next picture of the big text: 8900 T, 35 lines
        call motion
copyjp: jp   copy48

        ; 62 lines of blanking: 7 rows of the big text, twice each. 8000 T, 32 lines
copy48: ld   a,$07                      ; writes go to banks 2 and 3 only: no PUSH, no CALL here
        ld   bc,BANKS
        out  (c),a
        ld   a,$20
        out  (VIDEO),a
        ld   hl,rows
        ld   de,RED+SCROLLY*32
        ld   a,7
copy:
        REPT 32
        ldi
        ENDR
        ld   bc,-32                     ; the same row again, next line
        add  hl,bc
        REPT 32
        ldi
        ENDR
        dec  a
        jp   nz,copy
        xor  a
        out  (VIDEO),a
        ld   bc,BANKS
        out  (c),a

copied:
        ; the bars, from top to bottom
        ld   ix,places
        ld   b,BARS
bar:    push bc
        ld   e,(ix+0)
        ld   l,(ix+1)
        ld   h,(ix+2)
        call cursor
        call waitint
        ld   b,17                       ; 7
        ld   hl,shade                   ; 10
bar1:   ld   a,(hl)                     ; 7   256 T a turn, one scan line
        out  (VIDEO),a                  ; 11
        inc  hl                         ; 6
barwait: ld  a,12                       ; 7     (128K: 20, 384 T a turn)
bar2:   dec  a                          ; 4
        jr   nz,bar2                    ; 12, 7 the last time
        ld   a,0                        ; 7
        inc  de                         ; 6
        jr   bar3                       ; 12
bar3:   djnz bar1                       ; 13
        ld   bc,3
        add  ix,bc
        pop  bc
        djnz bar

        ld   hl,(frames)
        inc  hl
        ld   (frames),hl
        ld   bc,$0180                   ; X (row 1 d3)
        in   a,(c)
        bit  3,a
        jp   nz,frame

        ; back to BASIC with the ROM's settings
        ld   a,(is128)
        or   a
        call nz,romon
        ld   a,7
        ld   (INK),a
        xor  a
        ld   (PROTECT),a
        ld   a,CLS
        rst  PRINT
        ld   a,(oldprot)
        ld   (PROTECT),a
        ld   e,3
        ld   hl,(last)
        call cursor
        ld   sp,(oldsp)
        ret

;--- the bars' places -------------------------------------------------------------------------------
; Top line = 16 + sine(angle1); each bar is 20 lines or more below the one before (16 lines high),
; so a bar is always over before the next one's interrupt. The last one ends at line 222 at most.

motion: ld   hl,angle1
        ld   a,(hl)
        add  a,2
        ld   (hl),a
        ld   d,sine/256
        ld   e,a
        ld   a,(de)
        add  a,16
        ld   c,a                        ; C = line
        inc  hl                         ; angle2
        ld   a,(hl)
        add  a,3
        ld   (hl),a
        ld   e,a
        ld   a,(de)
        srl  a
        srl  a
        ld   b,a
        srl  a
        add  a,b
        add  a,20
        ld   d,a                        ; D = distance
        ld   ix,places
        ld   b,BARS
motion1: ld  a,c
        and  3
        ld   (ix+0),a                   ; line in the cell
        ld   a,c
rowofs: add  a,0                        ; 128K: 4, its screen starts at cell 64
        and  $FC
        ld   l,a
        ld   h,0
        add  hl,hl
        add  hl,hl
        add  hl,hl                      ; line / 4 * 32
rowsize: nop                            ; 128K: add hl,hl
        ld   a,l
barcolp: or  BARCOL
        ld   (ix+1),a
        ld   (ix+2),h
        inc  ix
        inc  ix
        inc  ix
        ld   a,c
        add  a,d
        ld   c,a
        djnz motion1
        ret

;--- the big text -----------------------------------------------------------------------------------
; One column of the 5 x 7 font a frame, two pixels wide

scroll: call nextcol
        ld   hl,rows+31
        ld   b,7
scroll5: rr  c                          ; the dot of this row, top first
        push hl
        push af
        REPT 32
        rl   (hl)
        dec  l
        ENDR
        pop  af
        pop  hl
        push hl
        REPT 32
        rl   (hl)
        dec  l
        ENDR
        pop  hl
        ld   a,l
        add  a,32
        ld   l,a
        dec  b
        jp   nz,scroll5
        ret

nextcol: ld  hl,(glyph)                 ; C = the next column, b0 on top
        ld   a,(column)
        dec  a
        jr   nz,scroll2
        ld   hl,(textat)                ; next character
scroll1: ld  a,(hl)
        inc  hl
        or   a
        jr   nz,scroll3
        ld   hl,scrolltext
        jr   scroll1
scroll3: ld  (textat),hl
        call glyph_at
        ld   (glyph),hl
        ld   a,6
scroll2: ld  (column),a
        ld   c,0                        ; sixth column: empty
        cp   1
        ret  z
        ld   c,(hl)
        inc  hl
        ld   (glyph),hl
        ret

glyph_at:                               ; HL = columns of character A
        sub  ' '
        ld   e,a
        ld   d,0
        ld   l,a
        ld   h,d
        add  hl,hl
        add  hl,hl
        add  hl,de
        ld   de,font
        add  hl,de
        ret

;--- the title --------------------------------------------------------------------------------------
; LYNX in red, with a blue shadow 4 pixels right and 4 lines down

title:  ld   ix,dots                    ; 7 rows of 32 bytes, FF where there is a dot
        ld   c,1                        ; the row's bit in the font's columns
title1: ld   hl,name
        ld   d,ixh
        ld   a,ixl
        add  a,TITLEX
        ld   e,a
title2: ld   a,(hl)
        inc  hl
        or   a
        jr   z,title4
        push hl
        push de
        call glyph_at
        pop  de
        ld   b,5
title3: ld   a,(hl)
        inc  hl
        and  c
        jr   z,title5
        ld   a,$FF
title5: ld   (de),a
        inc  de
        djnz title3
        inc  de
        pop  hl
        jr   title2
title4: ld   de,32
        add  ix,de
        sla  c
        bit  7,c
        jr   z,title1

        ld   de,TITLEY*32
        ld   b,0                        ; line of the title
title6: push bc
        push de
        ld   a,b
        call dotrow
        push hl
        ld   a,b
        sub  4
        call dotrow
        ex   de,hl                      ; DE = shadow's row
        pop  hl                         ; HL = letters' row
        ld   ix,line
        ld   b,32
        ld   c,0                        ; the shadow's byte before
title7: ld   a,(de)
        push af
        rra                             ; F0h of the byte before, 0Fh of this one
        and  $0F
        push hl
        ld   l,a
        ld   a,c
        and  $F0
        or   l
        pop  hl
        ld   c,a
        ld   a,(hl)
        cpl
        and  c
        ld   (ix+32),a                  ; blue, not under the letters
        ld   a,(hl)
        ld   (ix+0),a                   ; red
        pop  af
        ld   c,a
        inc  ix
        inc  de
        inc  hl
        djnz title7
        pop  de
        push de
        ld   hl,RED
        add  hl,de
        ex   de,hl
        ld   hl,line
        call tobank2
        pop  de
        push de
        ld   hl,BLUE
        add  hl,de
        ex   de,hl
        ld   hl,line+32
        call tobank2
        pop  de
        ld   hl,32
        add  hl,de
        ex   de,hl
        pop  bc
        inc  b
        ld   a,b
        cp   7*12+4
        jr   nz,title6
        ret

dotrow: ld   hl,dots                    ; HL = row of dots of line A, an empty one outside
        cp   7*12
        jr   nc,dotrow2
dotrow1: sub 12
        ret  c
        ld   de,32
        add  hl,de
        jr   dotrow1
dotrow2: ld  hl,empty
        ret

rule:   ex   de,hl                      ; one full line at HL
        ld   hl,full
tobank2: jp  line48                     ; 32 bytes from HL to DE in bank 2 (blue, red)
line48: ld   a,$03
        ld   bc,BANKS
        out  (c),a
        ld   a,$20
        out  (VIDEO),a
        ld   bc,32
        ldir
        xor  a
        out  (VIDEO),a
        ld   bc,BANKS
        out  (c),a
        ret

;--- Lynx 128K --------------------------------------------------------------------------------------

        ; the big text: 64 bytes a line, green plane only. 14700 T, 38 lines
copy128: ld  a,$E8
        out  (BANK128),a
        ld   a,$20
        out  (VIDEO),a
        ld   hl,rows128
        ld   de,$8000+(SCROLLY+4)*64
        ld   a,7
copy2:
        REPT 64
        ldi
        ENDR
        ld   bc,-64
        add  hl,bc
        REPT 64
        ldi
        ENDR
        dec  a
        jp   nz,copy2
        xor  a
        out  (VIDEO),a
        ld   a,$08
        out  (BANK128),a
        jp   copied

        ; four pixels left, half as wide as on the 48K: 10300 T, 27 lines
scroll128: call nextcol
        ld   hl,rows128+63
        ld   de,64
        ld   b,7
scroll6: rr  c                          ; the dot of this row, top first
        sbc  a,a                        ; four pixels in the low half of A
        push hl
        REPT 64
        rld
        dec  l
        ENDR
        pop  hl
        add  hl,de
        dec  b
        jp   nz,scroll6
        ret

        ; tobank2 on the 128K: each pixel twice, 48K address (A000h blue, C000h red) turned into its own
line128: push hl
        ld   a,d
        and  $1F
        ld   h,a
        ld   l,e
        ld   bc,4*32                    ; the screen starts at line 4 of the planes
        add  hl,bc
        add  hl,hl
        bit  6,d
        jr   nz,line2
        set  6,h                        ; blue: 4000h
line2:  pop  de
        push hl
        ld   hl,wide
        ld   b,32
line3:  ld   a,(de)
        inc  de
        ld   c,a
        push bc
        call twice
        call twice
        pop  bc
        djnz line3
        pop  de
        ld   hl,wide
        ld   a,$E8
        out  (BANK128),a
        ld   a,$20
        out  (VIDEO),a
        ld   bc,64
        ldir
        xor  a
        out  (VIDEO),a
        ld   a,$08
        out  (BANK128),a
        ret

twice:  ld   b,4                        ; the four high bits of C, each one twice, to (HL)
twice1: rlc  c
        rla
        rrc  c
        rlc  c
        rla
        djnz twice1
        ld   (hl),a
        inc  hl
        ret

band:   ld   hl,RED+(SCROLLY-3)*32      ; red behind the big text, between the two blue lines
        ld   b,20
band1:  push bc
        push hl
        call rule
        pop  hl
        ld   bc,32
        add  hl,bc
        pop  bc
        djnz band1
        ret

romoff: di
        ld   a,$08
        out  (BANK128),a
        ld   a,(RST38)
        ld   (old38),a
        ld   a,$C9
        ld   (RST38),a
        ret

romon:  ld   a,(old38)
        ld   (RST38),a
        ld   a,(OUT82)
        out  (BANK128),a
        ld   a,(OUT80)
        out  (VIDEO),a
        ret

        ; address, byte
patches:
        DEFW copyjp+1
        DEFB copy128%256
        DEFW copyjp+2
        DEFB copy128/256
        DEFW scrollc+1
        DEFB scroll128%256
        DEFW scrollc+2
        DEFB scroll128/256
        DEFW tobank2+1
        DEFB line128%256
        DEFW tobank2+2
        DEFB line128/256
        DEFW barwait+1
        DEFB 20
        DEFW rowofs+1
        DEFB 4
        DEFW rowsize
        DEFB $29                        ; add hl,hl
        DEFW barcolp+1
        DEFB BARCOL2
        DEFW textofs+1
        DEFB 64
        DEFW last
        DEFB $FF
        DEFW last+1
        DEFB $0F
        DEFW is128
        DEFB 1
        DEFC PATCHES = 14

;--- subroutines ------------------------------------------------------------------------------------

        ; steady cursor on line E of cell HL, one scan line: 142 T
cursor: ld   a,10                       ; start line; b5-b6 = 0: steady
        out  (CRTREG),a
        ld   a,e
        out  (CRTDAT),a
        ld   a,11                       ; end line
        out  (CRTREG),a
        ld   a,e
        out  (CRTDAT),a
        ld   a,14
        out  (CRTREG),a
        ld   a,h
        out  (CRTDAT),a
        ld   a,15
        out  (CRTREG),a
        ld   a,l
        out  (CRTDAT),a
        ret

        ; list of X, Y, text, 0; ends with X = 0
message: ld  e,(hl)
        inc  hl
        ld   a,e
        or   a
        ret  z
        ld   d,(hl)
        inc  hl
        ld   a,e
textofs: add a,0                        ; 128K: 64, 128 pixels to the right
        ld   e,a
        ld   (CURSX),de
message1: ld a,(hl)
        inc  hl
        or   a
        jr   z,message
        rst  PRINT
        jr   message1

        ; the only place where interrupts are taken. PC on the bus is the address of the RET: its
        ; low byte must select no port on a stock board, 00h-7Eh does
        DEFS (256-((ASMPC-start)%256))%256
waitint: ei
        halt
        ret

;--- data -------------------------------------------------------------------------------------------

frames:  DEFW 0
oldsp:   DEFW 0
oldprot: DEFB 0
old38:   DEFB 0
is128:   DEFB 0
last:    DEFW 62*32+31                  ; last cell of the picture (128K: 0FFFh)
angle1:  DEFB 0
angle2:  DEFB 64
column:  DEFB 1
glyph:   DEFW 0
textat:  DEFW scrolltext
places:  DEFS BARS*3

shade:   DEFB $10,0,$10,$10,0,$10,$10,$10,$10,$10,$10,0,$10,$10,0,$10,0

name:    DEFM "LYNX",0
texts:   DEFB 32,120
         DEFM "Cursor interrupt demo",0
         DEFB 34,131
         DEFM "5 interrupts a frame",0
         DEFB 0
         DEFB 31,160
         DEFM "One HALT for each bar,",0
         DEFB 25,171
         DEFM "one for the scrolling text",0
         DEFB 50,200
         DEFM "X = BASIC",0
         DEFB 0

scrolltext:
         DEFM "  HELLO ! THE LYNX'S 6845 CAN INTERRUPT THE Z80 : JUST PUT THE CURSOR ON A LINE AND WAIT. "
         DEFM "THE CURSOR PLACES THE FOUR BARS, AND THIS TEXT MOVES IN THE VERTICAL BLANKING, "
         DEFM "50 TIMES A SECOND.      ***      NO VIDEO MEMORY IS WRITTEN FOR THE BARS : THEY SHOW "
         DEFM "THE ALTERNATIVE GREEN PLANE, ONE LINE AT A TIME.      ***    ",0

         ; 5 x 7 font, space to Z: 5 columns a character, b0 on top
font:
         DEFB $00,$00,$00,$00,$00      ;  
         DEFB $00,$00,$5F,$00,$00      ; !
         DEFB $00,$07,$00,$07,$00      ; "
         DEFB $14,$7F,$14,$7F,$14      ; #
         DEFB $24,$2A,$7F,$2A,$12      ; $
         DEFB $23,$13,$08,$64,$62      ; %
         DEFB $36,$49,$55,$22,$50      ; &
         DEFB $00,$05,$03,$00,$00      ; '
         DEFB $00,$1C,$22,$41,$00      ; (
         DEFB $00,$41,$22,$1C,$00      ; )
         DEFB $14,$08,$3E,$08,$14      ; *
         DEFB $08,$08,$3E,$08,$08      ; +
         DEFB $00,$50,$30,$00,$00      ; ,
         DEFB $08,$08,$08,$08,$08      ; -
         DEFB $00,$60,$60,$00,$00      ; .
         DEFB $20,$10,$08,$04,$02      ; /
         DEFB $3E,$51,$49,$45,$3E      ; 0
         DEFB $00,$42,$7F,$40,$00      ; 1
         DEFB $42,$61,$51,$49,$46      ; 2
         DEFB $21,$41,$45,$4B,$31      ; 3
         DEFB $18,$14,$12,$7F,$10      ; 4
         DEFB $27,$45,$45,$45,$39      ; 5
         DEFB $3C,$4A,$49,$49,$30      ; 6
         DEFB $01,$71,$09,$05,$03      ; 7
         DEFB $36,$49,$49,$49,$36      ; 8
         DEFB $06,$49,$49,$29,$1E      ; 9
         DEFB $00,$36,$36,$00,$00      ; :
         DEFB $00,$56,$36,$00,$00      ; ;
         DEFB $08,$14,$22,$41,$00      ; <
         DEFB $14,$14,$14,$14,$14      ; =
         DEFB $00,$41,$22,$14,$08      ; >
         DEFB $02,$01,$51,$09,$06      ; ?
         DEFB $32,$49,$79,$41,$3E      ; @
         DEFB $7E,$11,$11,$11,$7E      ; A
         DEFB $7F,$49,$49,$49,$36      ; B
         DEFB $3E,$41,$41,$41,$22      ; C
         DEFB $7F,$41,$41,$22,$1C      ; D
         DEFB $7F,$49,$49,$49,$41      ; E
         DEFB $7F,$09,$09,$09,$01      ; F
         DEFB $3E,$41,$49,$49,$7A      ; G
         DEFB $7F,$08,$08,$08,$7F      ; H
         DEFB $00,$41,$7F,$41,$00      ; I
         DEFB $20,$40,$41,$3F,$01      ; J
         DEFB $7F,$08,$14,$22,$41      ; K
         DEFB $7F,$40,$40,$40,$40      ; L
         DEFB $7F,$02,$0C,$02,$7F      ; M
         DEFB $7F,$04,$08,$10,$7F      ; N
         DEFB $3E,$41,$41,$41,$3E      ; O
         DEFB $7F,$09,$09,$09,$06      ; P
         DEFB $3E,$41,$51,$21,$5E      ; Q
         DEFB $7F,$09,$19,$29,$46      ; R
         DEFB $46,$49,$49,$49,$31      ; S
         DEFB $01,$01,$7F,$01,$01      ; T
         DEFB $3F,$40,$40,$40,$3F      ; U
         DEFB $1F,$20,$40,$20,$1F      ; V
         DEFB $3F,$40,$38,$40,$3F      ; W
         DEFB $63,$14,$08,$14,$63      ; X
         DEFB $07,$08,$70,$08,$07      ; Y
         DEFB $61,$51,$49,$45,$43      ; Z

         DEFS (256-((ASMPC-start)%256))%256
         ; round(31.5 - 31.5 * cos(2 * pi * n / 256))
sine:
         DEFB 0,0,0,0,0,0,0,0,1,1,1,1,1,2,2,2
         DEFB 2,3,3,3,4,4,4,5,5,6,6,7,7,8,8,9
         DEFB 9,10,10,11,12,12,13,13,14,15,15,16,17,17,18,19
         DEFB 19,20,21,22,22,23,24,25,25,26,27,28,28,29,30,31
         DEFB 31,32,33,34,35,35,36,37,38,38,39,40,41,41,42,43
         DEFB 44,44,45,46,46,47,48,48,49,50,50,51,51,52,53,53
         DEFB 54,54,55,55,56,56,57,57,58,58,59,59,59,60,60,60
         DEFB 61,61,61,61,62,62,62,62,62,63,63,63,63,63,63,63
         DEFB 63,63,63,63,63,63,63,63,62,62,62,62,62,61,61,61
         DEFB 61,60,60,60,59,59,59,58,58,57,57,56,56,55,55,54
         DEFB 54,53,53,52,51,51,50,50,49,48,48,47,46,46,45,44
         DEFB 44,43,42,41,41,40,39,38,38,37,36,35,35,34,33,32
         DEFB 32,31,30,29,28,28,27,26,25,25,24,23,22,22,21,20
         DEFB 19,19,18,17,17,16,15,15,14,13,13,12,12,11,10,10
         DEFB 9,9,8,8,7,7,6,6,5,5,4,4,4,3,3,3
         DEFB 2,2,2,2,1,1,1,1,1,0,0,0,0,0,0,0

full:    DEFS 32,$FF

;--- work memory, after the program (not in the file) -----------------------------------------------

         DEFC work  = (ASMPC+255)/256*256
         DEFC rows  = work               ; big text, 7 rows of 32 bytes in one page
         DEFC line  = work+256           ; one line, red then blue
         DEFC empty = work+320
         DEFC dots  = work+352
         DEFC wide  = work+640           ; 128K: one line
         DEFC rows128 = work+768         ; 128K: big text, 7 rows of 64 bytes
         DEFC WORKLEN = 768+7*64
