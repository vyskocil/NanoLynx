; Lynx 128K interrupt test, run by sim/run_int128.sh in place of the ROM (sim/tb_int128.sv).
; Each phase writes its number at PHASE (0 between two) and runs for about 10 frames; the bench
; counts the CURSOR pulses and the interrupts taken in each.
PHASE   equ 8000h
VECTOR  equ 8100h                       ; JP to the routine of the phase

        org 0
        di
        im 1
        ld sp,0C000h
        jp start

        defs 38h-$
        jp VECTOR

start:  ld hl,crtc                      ; the 6845 as the ROM leaves it (last character, line 251)
        ld b,0
regs:   ld a,b
        out (86h),a
        ld a,(hl)
        out (87h),a
        inc hl
        inc b
        ld a,b
        cp 16
        jr nz,regs
        ld a,0C3h
        ld (VECTOR),a
        ld ix,0

; 1: short instructions, a routine longer than /INT
        ld hl,long
        ld a,1
        call begin
        ld de,0
one:    nop
        dec de
        ld a,d
        or e
        jr nz,one
; 2: 23-cycle instructions
        ld hl,long
        ld a,2
        call begin
        ld de,8000
two:    ex (sp),ix
        ex (sp),ix
        ex (sp),ix
        ex (sp),ix
        ex (sp),ix
        ex (sp),ix
        dec de
        ld a,d
        or e
        jr nz,two
; 3: HALT
        ld hl,long
        ld a,3
        call begin
        ld b,10
three:  halt
        djnz three
; 4: a routine shorter than /INT that enables interrupts again: entered several times
        ld hl,short
        ld a,4
        call begin
        ld de,0
four:   nop
        dec de
        ld a,d
        or e
        jr nz,four
; 5: interrupts off for about 27 us at a time: none is lost
        ld hl,long
        ld a,5
        call begin
        ld de,6000
five:   di
        ld b,12
        djnz $
        ei
        nop
        dec de
        ld a,d
        or e
        jr nz,five
; 6: off for about 80 us at a time: some are lost
        ld hl,long
        ld a,6
        call begin
        ld de,2400
six:    di
        ld b,37
        djnz $
        ei
        nop
        dec de
        ld a,d
        or e
        jr nz,six
; 7: a cursor of 4 lines: 4 pulses a frame, 64 us apart
        ld a,10
        out (86h),a
        xor a
        out (87h),a
        ld hl,long
        ld a,7
        call begin
        ld de,8000
seven:  ex (sp),ix
        ex (sp),ix
        ex (sp),ix
        ex (sp),ix
        ex (sp),ix
        ex (sp),ix
        dec de
        ld a,d
        or e
        jr nz,seven
        ld hl,long
        ld a,0FFh
        call begin
        di
        halt

begin:  di
        ld b,a
        xor a
        ld (PHASE),a                    ; the previous phase ends here
        ld a,b
        ld (VECTOR+1),hl
        ld hl,0                         ; let an /INT that is already low go by
wait:   dec l
        jr nz,wait
        ld (PHASE),a
        ei
        ret

long:   push bc
        ld b,25                         ; about 55 us
        djnz $
        pop bc
        ei
        ret
short:  ei
        ret

crtc:   defb 95,64,76,37h,70,28,63,68,0,3,03h,3,00h,40h,0Fh,0FFh
