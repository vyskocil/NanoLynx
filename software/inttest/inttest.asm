; INTTEST - cursor interrupts on the Camputers Lynx 48K / 96K / 128K.
;
; /INT comes from the 6845's CURSOR output: with a steady cursor of one scan line the Z80 gets one
; request a frame, 1.33 us long (5.3 T-states), at the place R14 / R15 (cell) and R10 / R11 (line
; in the cell) give. This program puts it on a line the arrow keys move, takes it in IM 1 through
; the ROM's vector at 6297h, and shows where it lands and how many are taken.
;
;   - The landing line is measured, not assumed. Each round waits in HALT for a first interrupt,
;     on the last cell of the picture (line 251, column 31: where the ROM leaves the cursor), moves
;     the cursor to the line under test, and counts whole scan lines (256 T-states of NOPs a turn)
;     until the second one. The red line is drawn at the measured line, with a gap at the column.
;   - "Taken in 50 frames" runs 50 frames of code made of short (4 T) then long (19 and 23 T)
;     instructions. The Z80 looks at /INT at the end of each instruction only, so a request that
;     starts and ends inside a long one is missed.
;   - "HALT at" chooses the address of the HALT that waits for the first interrupt. On a stock
;     board the acknowledge writes FFh to the port that the low byte of PC (the address after the
;     HALT) gives; with the SPlynx fix it writes nothing.
;       8812h SAFE     no port
;       8891h PORT 80  alt green shown (the screen flashes green), motor bit set
;       889Dh PORT 84  DAC at full level (a buzz)
;       887Fh PORT 7F  bank latch: ROM and RAM go away, the machine crashes
;
; Lynx 128K: found by the second byte of its ROM; a table then patches what differs (patches, at the
; end). Its /INT lasts 40 us, so no request is missed between instructions; its Z80 runs at 6 MHz
; (384 T a line) and its picture is 64 cells wide, from cell 64 on, 312 lines a frame. Its ROM waits
; 540 us in its interrupt routine: it is switched off while interrupts are taken, and 0038h in RAM is
; the vector. Its board has no acknowledge fault: the four HALT addresses do the same.
;
; Build: python3 software/build.py (z88dk's z80asm). Load: MLOAD "INTTEST".
; Timing assumes a Z80 without wait states, as in NanoLynx. T-states in the comments: 48K / 96K.
; SPDX-License-Identifier: GPL-3.0-or-later

        DEFC VIDEO   = $80              ; b1 motor, b2 / b3 bank off, b4 alt green, b5 CPU access
        DEFC BANK128 = $82              ; 128K: b3 ROM off, b5-b6 write the video memory, b7 not the RAM
        DEFC DAC     = $84
        DEFC CRTREG  = $86
        DEFC CRTDAT  = $87

        DEFC PRINT   = $0008            ; ROM: character in A
        DEFC CLS     = 4                ; its control code (VDU 4): all planes PROTECT leaves, to PAPER
        DEFC CURSX   = $6254            ; text position: X in 2-pixel units, Y in lines
        DEFC INK     = $625B            ; b0 blue, b1 red, b2 green
        DEFC PAPER   = $625C
        DEFC PROTECT = $626B            ; planes the ROM must not write, same bits
        DEFC OUTB    = $626C            ; ROM: byte A at screen offset HL, C = bits to keep
        DEFC GRNBNK  = $6292            ; address of the green plane: C000h, alt green 8000h
        DEFC VECTOR  = $6297            ; RST 38h jumps here

        DEFC RST38   = $0038            ; 128K, ROM off: the vector
        DEFC OUT80   = $61E4            ; 128K ROM's copies of ports 80h and 82h
        DEFC OUT82   = $61E5

        DEFC LINES   = 252              ; the ROM's picture
        DEFC REFCELL = 62*32+31         ; its last cell: ROM values R14 / R15 = 07h / DFh ...
        DEFC REFLINE = 3                ; ... and R10 = R11 = 3: line 251
        DEFC TIMEOUT = 512              ; lines without the second interrupt
        DEFC MAXLINE = 247              ; the line under test stays clear of line 251

        ORG  $8000

start:  di
        ld   (oldsp),sp
        im   1
        ld   a,($0001)                  ; the 128K's ROM starts with DI, IM 1
        cp   $ED
        jp   z,start128
        ld   a,$C9
        ld   (VECTOR),a                 ; RET until a wait installs its own handler

        ; black screen, alt green plane full
        ld   a,7
        ld   (INK),a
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
        ld   hl,$C000
        ld   (GRNBNK),hl
        ld   a,2                        ; text: cyan, the red plane is for the marker
        ld   (PROTECT),a

started: ld  hl,texts
        call message
        call show_asked
        call show_halt

;--- one round --------------------------------------------------------------------------------------

round:  call romoff                     ; 128K only
        ld   ix,(haltat)
        ld   hl,first
        call install
        ld   e,REFLINE
        ld   hl,(refcell)
        call cursor
        call settle                     ; 128K only
        jp   (ix)                       ; EI, HALT at the chosen address

        ; First interrupt: 35 T after the request (up to 3 less, HALT looks every 4 T).
        ; From here to "sled" the path must last 533 T (2 lines + 21), so that the turn of
        ; the sled loop falls in the horizontal blanking, away from every possible request.
first:  pop  af                         ; 10  the return address: not needed
        ld   hl,second                  ; 10
vec1:   ld   (VECTOR+1),hl              ; 16
        ld   a,(line)                   ; 13
        and  3                          ; 7
        ld   e,a                        ; 4   line in the cell
        ld   hl,(cell)                  ; 16
        call cursor                     ; 17 + 142
wait1:  ld   b,20                       ; 7
first1: djnz first1                     ; 19 * 13 + 8
        nop                             ; 4
        nop                             ; 4
        nop                             ; 4
        ld   hl,0                       ; 10
        ei                              ; 4
tosled: jp   sled                       ; 10

        ; Second interrupt: HL = lines counted
second: pop  af
        xor  a
        out  (DAC),a
        ld   a,(band)                   ; alt green for 16 lines, live: right on SCART and on a
        out  (VIDEO),a                  ; Lynx; HDMI draws the screen at its own rhythm
wait2:  ld   bc,157
second1: dec bc
        ld   a,b
        or   c
        jr   nz,second1
        out  (VIDEO),a
lineofs: ld  de,-60                     ; the count starts in line 253 of 314
        add  hl,de
        jr   measured
nothing: di                             ; TIMEOUT lines without an interrupt
        ld   hl,$FFFF
measured:
        ld   a,$C9
vec2:   ld   (VECTOR),a
        call romon                      ; 128K only

        ; the marker and the number, when they change
        ld   de,(shown)
        or   a
        push hl
        sbc  hl,de
        pop  hl
        jr   z,same
        push hl
        ex   de,hl
        ld   d,0
        call marker                     ; the old one off
        pop  hl
        ld   (shown),hl
        ld   d,$FF
        call marker
        ld   de,at_measured
        call position
        ld   hl,(shown)
        call print3
same:   ld   hl,(rounds)
        inc  hl
        ld   (rounds),hl
        ld   de,at_rounds
        call position
        call print5
        call keys
        jp   round

;--- keys -------------------------------------------------------------------------------------------

keys:   ld   a,(line)
        ld   e,a                        ; E line, D column
        ld   a,(column)
        ld   d,a
        ld   bc,$0080
        in   a,(c)
        bit  4,a                        ; up
        jr   nz,keys1
        dec  e
keys1:  bit  5,a                        ; down
        jr   nz,keys2
        inc  e
keys2:  ld   b,9
        in   a,(c)
        bit  2,a                        ; left
        jr   nz,keys3
        dec  d
keys3:  bit  5,a                        ; right
        jr   nz,keys4
        inc  d
keys4:  ld   a,d
colmask: and 31
        ld   d,a
        ld   a,e
        cp   MAXLINE+1
        jr   c,keys5
        ld   a,(line)                   ; stop at both ends
        ld   e,a
keys5:  ld   a,(line)
        cp   e
        jr   nz,moved
        ld   a,(column)
        cp   d
        jr   z,pressed
moved:  ld   hl,(shown)                 ; its gap may move
        push de
        ld   d,0
        call marker
        pop  de
        ld   hl,$FFFF
        ld   (shown),hl
        ld   a,e
        ld   (line),a
        ld   a,d
        ld   (column),a
        jp   show_asked

        ; one action per press
pressed: ld  b,7
        in   a,(c)
        cpl
        and  $02                        ; P (row 7 d1)
        ld   e,a
        ld   b,3
        in   a,(c)
        cpl
        and  $04                        ; T (row 3 d2)
        or   e
        ld   e,a
        ld   b,4
        in   a,(c)
        cpl
        and  $20                        ; B (row 4 d5)
        or   e
        ld   e,a
        ld   b,1
        in   a,(c)
        cpl
        and  $08                        ; X (row 1 d3)
        or   e
        ld   hl,oldkeys
        ld   e,(hl)
        ld   (hl),a
        cp   e
        ret  z
        bit  1,a
        jr   nz,key_p
        bit  2,a
        jp   nz,rates
        bit  5,a
        jr   nz,key_b
        bit  3,a
        ret  z

        ; X: back to BASIC with the ROM's settings
        xor  a
        out  (VIDEO),a
        out  (DAC),a
        ld   (PROTECT),a
        ld   a,7
        ld   (INK),a
        ld   a,CLS
        rst  PRINT
        ld   a,(is128)
        or   a
        call nz,leave128
        ld   e,REFLINE
        ld   hl,(refcell)
        call cursor
        ld   sp,(oldsp)
        ret

key_b:  ld   a,(band)
        xor  $10
        ld   (band),a
        ret

key_p:  ld   a,(haltno)
        inc  a
        and  3
        ld   (haltno),a

show_halt:
        ld   a,(haltno)                 ; 8 bytes an entry: address, text
        add  a,a
        add  a,a
        add  a,a
        ld   e,a
        ld   d,0
        ld   hl,halts
        add  hl,de
        ld   e,(hl)
        inc  hl
        ld   d,(hl)
        inc  hl
        ld   (haltat),de
        push hl
        ld   de,at_halt
        call position
        ld   hl,(haltat)
        inc  hl                         ; EI, HALT: PC is 2 further
        inc  hl
        ld   a,h
        call hex
        ld   a,l
        call hex
        ld   a,' '
        rst  PRINT
        pop  hl
        ld   b,6
halt1:  ld   a,(hl)
        rst  PRINT
        inc  hl
        djnz halt1
        ret

;--- interrupts taken in 50 frames ------------------------------------------------------------------

rates:  call rate_cursor
        ld   ix,0
        ld   bc,(turns)
        ei
        call short
        call romon                      ; 128K only
        ld   de,at_short
        call position
        push ix
        pop  hl
        call print3
        call rate_cursor
        ld   ix,0
        ld   iy,scratch
        ld   bc,(turns)
        ei
        call long
        ld   a,$C9
vec3:   ld   (VECTOR),a
        call romon                      ; 128K only
        ld   de,at_long
        call position
        push ix
        pop  hl
        jp   print3

rate_cursor:
        call romoff                     ; 128K only
        ld   hl,(counter)
        call install
        ld   a,(line)
        and  3
        ld   e,a
        ld   hl,(cell)
        call cursor
        jp   settle                     ; 128K only

        ; 251 T with the acknowledge (13) and the two jumps (20): one turn of the loops, taken
        ; off their count, so that the time does not depend on the interrupts
count:  inc  ix                         ; 10
        dec  bc                         ; 6
        inc  hl                         ; 6
        ld   a,11                       ; 7
count1: dec  a                          ; 4
        jr   nz,count1                  ; 12, 7 the last time: 11 turns are 171
        nop                             ; 4
        ei                              ; 4
        ret                             ; 10

;--- subroutines ------------------------------------------------------------------------------------

install:                                ; interrupt handler HL
        ld   a,$C3
vec4:   ld   (VECTOR+1),hl
vec5:   ld   (VECTOR),a
        ret

        ; steady cursor on line E of cell HL, one scan line: 142 T
cursor: ld   a,10                       ; 7   start line; b5-b6 = 0: steady
        out  (CRTREG),a                 ; 11
        ld   a,e                        ; 4
        out  (CRTDAT),a                 ; 11
        ld   a,11                       ; 7   end line
        out  (CRTREG),a                 ; 11
        ld   a,e                        ; 4
        out  (CRTDAT),a                 ; 11
        ld   a,14                       ; 7
        out  (CRTREG),a                 ; 11
        ld   a,h                        ; 4
        out  (CRTDAT),a                 ; 11
        ld   a,15                       ; 7
        out  (CRTREG),a                 ; 11
        ld   a,l                        ; 4
        out  (CRTDAT),a                 ; 11
        ret                             ; 10

        ; red plane of line HL to D, but for the column under test (nothing off the picture)
marker: ld   a,h
        or   a
        ret  nz
        ld   a,l
        cp   LINES
        ret  nc
tomark: jp   marker48
marker48: add hl,hl
        add  hl,hl
        add  hl,hl
        add  hl,hl
        add  hl,hl
        ld   a,2
        ld   (INK),a
        ld   a,5
        ld   (PROTECT),a
        ld   b,0
marker1: ld  a,(column)
        cp   b
        ld   a,d
        jr   nz,marker2
        xor  a
marker2: ld  c,0
        push bc
        push de
        push hl
        call OUTB
        pop  hl
        pop  de
        pop  bc
        inc  hl
        inc  b
        bit  5,b
        jr   z,marker1
        ld   a,7
        ld   (INK),a
        ld   a,2
        ld   (PROTECT),a
        ret

show_asked:
        ld   a,(line)                   ; cell = line / 4 * 32 + column
rowofs: add  a,0                        ; 128K: 4, its screen starts at cell 64
        and  $FC
        ld   l,a
        ld   h,0
        add  hl,hl
        add  hl,hl
        add  hl,hl
rowsize: nop                            ; 128K: add hl,hl
        ld   a,(column)
        add  a,l
        ld   l,a
        ld   (cell),hl
        ld   de,at_line
        call position
        ld   a,(line)
        ld   l,a
        ld   h,0
        call print3
        ld   de,at_column
        call position
        ld   a,(column)
        ld   l,a
        ld   h,0
        ; fall through

        ; HL in 3 or 5 digits; --- for a negative one
print3: bit  7,h
        jr   nz,dashes
        ld   b,3
        ld   de,powers+4
        jr   print
print5: ld   b,5
        ld   de,powers
print:  push bc
        ex   de,hl
        ld   c,(hl)
        inc  hl
        ld   b,(hl)
        inc  hl
        ex   de,hl
        ld   a,'0'-1
        or   a
print1: inc  a
        sbc  hl,bc
        jr   nc,print1
        add  hl,bc
        rst  PRINT
        pop  bc
        djnz print
        ret
dashes: ld   b,3
dashes1: ld  a,'-'
        rst  PRINT
        djnz dashes1
        ret
powers: DEFW 10000,1000,100,10,1

hex:    push af
        rrca
        rrca
        rrca
        rrca
        call hex1
        pop  af
hex1:   and  15
        add  a,$90
        daa
        adc  a,$40
        daa
        rst  PRINT
        ret

position:                               ; E = X, D = Y; HL kept
        ld   a,e
textofs: add a,0                        ; 128K: 64, 128 pixels to the right
        ld   e,a
        ld   (CURSX),de
        ret

        ; list of X, Y, text, 0; ends with X = 0
message: ld  e,(hl)
        inc  hl
        ld   a,e
        or   a
        ret  z
        ld   d,(hl)
        inc  hl
        call position
message1: ld a,(hl)
        inc  hl
        or   a
        jr   z,message
        rst  PRINT
        jr   message1

;--- data -------------------------------------------------------------------------------------------

line:    DEFB 100                       ; under test
column:  DEFB 16
cell:    DEFW 0
refcell: DEFW REFCELL                   ; 128K: 0FFFh
turns:   DEFW TURNS
counter: DEFW count
is128:   DEFB 0
oldprot: DEFB 0
old38:   DEFS 3
shown:   DEFW $FFFF                     ; measured line on the screen, FFFF none
rounds:  DEFW 0
band:    DEFB 0                         ; port 80h after the second interrupt
haltno:  DEFB 0
haltat:  DEFW 0
oldkeys: DEFB 0
oldsp:   DEFW 0
scratch: DEFW 0

halts:   DEFW halt_safe
         DEFM "SAFE  "
         DEFW halt_80
         DEFM "PORT80"
         DEFW halt_84
         DEFM "PORT84"
         DEFW halt_7f
         DEFM "PORT7F"

         ; X = 3 * (column + 1), Y = 5 + 10 * row
         DEFC at_line     = (5+10*2)*256 + 3*21
         DEFC at_column   = (5+10*3)*256 + 3*21
         DEFC at_measured = (5+10*4)*256 + 3*21
         DEFC at_rounds   = (5+10*5)*256 + 3*21
         DEFC at_halt     = (5+10*7)*256 + 3*21
         DEFC at_short    = (5+10*10)*256 + 3*21
         DEFC at_long     = (5+10*11)*256 + 3*21

texts:   DEFB 3,5
         DEFM "LYNX CURSOR INTERRUPT TEST",0
         DEFB 3,5+10*2
         DEFM "Cursor line",0
         DEFB 3,5+10*3
         DEFM "Cursor column",0
         DEFB 3,5+10*4
         DEFM "Interrupt at line",0
         DEFB 3,5+10*5
         DEFM "Rounds",0
         DEFB 3,5+10*7
         DEFM "HALT at (PC)",0
         DEFB 3,5+10*9
         DEFM "Taken in 50 frames:",0
         DEFB 3,5+10*10
         DEFM "  short code",0
         DEFB 3,5+10*11
         DEFM "  long code",0
         DEFB 3,5+10*14
         DEFM "Arrows  move the cursor",0
         DEFB 3,5+10*15
         DEFM "T       count over 50 frames",0
         DEFB 3,5+10*16
         DEFM "P       HALT address",0
         DEFB 3,5+10*17
         DEFM "B       live band (SCART)",0
         DEFB 3,5+10*18
         DEFM "X       back to BASIC",0
         DEFB 0

;--- code at chosen addresses -----------------------------------------------------------------------
; An interrupt can be acknowledged anywhere in the loops below: their addresses end in 00h-7Eh,
; which selects no port on a stock board.

         DEFS $600-(ASMPC-start)
         ; one turn: 58 * 4 + 6 + 8 + 10 = 256 T, one scan line
sled:    DEFS 58,0
         inc  hl
         bit  1,h
         jp   z,sled
         jp   nothing

         DEFC TURNS = 16013             ; 50 frames of 48 * 314 characters (80384 T) / 251 T

         DEFS $700-(ASMPC-start)
         ; 251 T: 55 * 4 + 7, and 24 for the end of the loop
short:   DEFS 55,0
         ld   a,0
         dec  bc
         bit  7,b
         jp   z,short
         di
         ret

         ; 251 T: 8 * 19 + 3 * 23 + 6, and 24
long:    ld   a,(iy+0)
         ld   a,(iy+0)
         ld   a,(iy+0)
         inc  (iy+0)
         ld   a,(iy+0)
         ld   a,(iy+0)
         ld   a,(iy+0)
         inc  (iy+0)
         ld   a,(iy+0)
         ld   a,(iy+0)
         inc  (iy+0)
         inc  hl
         dec  bc
         bit  7,b
         jp   z,long
         di
         ret

         DEFS $810-(ASMPC-start)
halt_safe: ei                           ; PC 8812h
         halt
         DEFS $87D-(ASMPC-start)
halt_7f: ei                             ; PC 887Fh: x1111111
         halt
         DEFS $88F-(ASMPC-start)
halt_80: ei                             ; PC 8891h: 10xxx00x
         halt
         DEFS $89B-(ASMPC-start)
halt_84: ei                             ; PC 889Dh: 10xxx10x
         halt

;--- Lynx 128K --------------------------------------------------------------------------------------

start128: ld hl,patches
        ld   b,PATCHES
patch:  ld   e,(hl)
        inc  hl
        ld   d,(hl)
        inc  hl
        ldi                             ; a word at each address
        ldi
        inc  bc
        inc  bc
        djnz patch
        ld   a,4                        ; and single bytes
        ld   (rowofs+1),a
        ld   a,$29                      ; add hl,hl
        ld   (rowsize),a
        ld   a,64
        ld   (textofs+1),a
        ld   a,63
        ld   (colmask+1),a
        ld   a,41                       ; 811 T instead of 533: 2 lines + 43
        ld   (wait1+1),a
        ld   hl,column                  ; still the middle
        sla  (hl)
        ld   a,1
        ld   (is128),a
        call romoff
        ld   hl,RST38
        ld   de,old38
        ld   bc,3
        ldir
        call romon

        ; black screen, alt green plane full (b3 of INK, PAPER and PROTECT)
        ld   a,(PROTECT)
        ld   (oldprot),a
        ld   a,7
        ld   (INK),a
        ld   a,8
        ld   (PAPER),a
        xor  a
        ld   (PROTECT),a
        ld   a,CLS
        rst  PRINT
        xor  a
        ld   (PAPER),a
        ld   a,10                       ; text: cyan, the red plane is for the marker
        ld   (PROTECT),a
        jp   started

leave128: call romoff
        ld   hl,old38
        ld   de,RST38
        ld   bc,3
        ldir
        ld   a,(oldprot)
        ld   (PROTECT),a
        jp   romon

        ; the ROM's routines may enable the interrupts: DI first
romoff: ld   a,(is128)
        or   a
        ret  z
        di
        ld   a,$08
        out  (BANK128),a
        ret

romon:  ld   a,(is128)
        or   a
        ret  z
        ld   a,(OUT80)
        out  (VIDEO),a
        ld   a,(OUT82)
        out  (BANK128),a
        ret

        ; the cursor has just moved: let a request of the old place end (40 us)
settle: ld   a,(is128)
        or   a
        ret  z
        ld   b,30
        djnz $
        ret

        ; red line HL to D, but for the column under test
marker128: ld a,l
        add  a,4                        ; the screen starts at line 4 of the planes
        ld   l,a
        add  hl,hl
        add  hl,hl
        add  hl,hl
        add  hl,hl
        add  hl,hl
        add  hl,hl
        di
        ld   a,$E0
        out  (BANK128),a
        ld   a,$20
        out  (VIDEO),a
        ld   b,0
marker3: ld  a,(column)
        cp   b
        ld   a,d
        jr   nz,marker4
        xor  a
marker4: ld  (hl),a
        inc  hl
        inc  b
        bit  6,b
        jr   z,marker3
        jr   romon

        ; one turn: 90 * 4 + 24 = 384 T, one scan line
sled128: DEFS 90,0
        inc  hl
        bit  1,h
        jp   z,sled128
        jp   nothing

        ; 502 T with the acknowledge (13) and the jump (10): two turns, longer than /INT
count128: inc ix                        ; 10
        dec  bc                         ; 6
        dec  bc                         ; 6
        inc  hl                         ; 6
        ld   a,(ix+0)                   ; 19
        ld   a,26                       ; 7
count2: dec  a                          ; 4
        jr   nz,count2                  ; 12, 7 the last time: 26 turns are 411
        ei                              ; 4
        ret                             ; 10

        DEFC TURNS128 = 23866           ; 50 frames of 312 lines (119808 T) / 251 T

        ; address, word
patches:
        DEFW vec1+1,RST38+1
        DEFW vec2+1,RST38
        DEFW vec3+1,RST38
        DEFW vec4+1,RST38+1
        DEFW vec5+1,RST38
        DEFW tosled+1,sled128
        DEFW wait2+1,236                ; 16 lines
        DEFW lineofs+1,-58              ; the count starts in line 253 of 312
        DEFW tomark+1,marker128
        DEFW refcell,63*64+63
        DEFW turns,TURNS128
        DEFW counter,count128
        DEFC PATCHES = 12
