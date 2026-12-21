; GG Shinobi (Japan) 60 Hz interpolation hook, v6
; ROM: GG Shinobi, The (Japan).gg  md5 21d2e4e7c508e6abbb12bb96c7aac868   -> patched image is 512 KB (header size nibble = 1)
;
; Layout
;   bank 1  $7AA0 (unused zero gap): H4S stub and UPL1 (called by the main thread only, so slot 1 is bank 1 there)
;   bank 16 $8000 (new bank, mapped into slot 2 by the stub): the hook itself (this file's second half), mid-step table at $9000
;   RAM $DAB0-$DAD8: copy of the line-interrupt routine (image LINEIMG in bank 16, copied by LCOPY every time the interrupt is armed)
;   $1879  call $04F7 -> call H4S ; header $7FFF $50 -> $51
;
; RAM: $DFF0-$DFFB (12 bytes above the initial stack pointer, never used by the game):
;   $DFF0-1 final scroll of the previous tick   $DFF2 scroll-restore pending
;   $DFF3   stripe upload pending (tag in bits 3-7, variant+1 in bits 0-2)
;   $DFF4   scroll value the line interrupt writes for the lower part of the screen
;   $DFF5-$DFFB matcher scratch; the 192-byte copy of $D800-$D8BF is kept on the stack while waiting for the 2nd VBlank.
;
; Features: sprite+scroll halfway frame; bottom stripe (VRAM $3000) halfway window from ROM table, true window uploaded by
; UPL1 right after the first VBlank; helicopter-scene clouds shifted -4 px on the halfway frame by a line interrupt at line 127.
; Stands aside when an unknown line hook / end-of-VBlank hook is installed or the stack is deep.
;
; ===== stub (assembled at $7AA0) =====
H4S:    ld a,($dfff)
        push af
        ld a,16
        ld ($ffff),a
        call $8000
        pop af
        ld ($ffff),a
        ret
UPL1:   ld a,($dfff)
        push af
        ld a,$0d
        ld ($ffff),a
        di
        xor a
        out ($bf),a
        ld a,$70
        out ($bf),a
        ld b,$80
        ld c,$be
        otir
        ei
        pop af
        ld ($ffff),a
        ret

; ===== hook (assembled at $8000 in bank 16; constants: LINE=$DAB0 (RAM copy), UPL1=$7AB1 (stub label), CLBOUND=127) =====
H4:     ld a,($DFF2)
        or a
        jr z,H4u
        ld a,($d106)
        cp $c9
        jr z,H4b
        ld a,($d2a4)
        or a
        jr nz,H4b
        xor a
        ld ($DFF2),a
        jr H4u
H4b:    in a,($7e)
        cp $18
        jr c,WR
        cp $c0
        jr c,H4u
WR:     xor a
        ld ($DFF2),a
        ld hl,($d112)
        ld de,($DFF0)
        ld a,l
        sub e
        call HALF
        jr c,H4u
        call DYMOD
        call HALF
        jr c,H4u
        ex de,hl
        ld a,l
        ld ($DFF4),a
        di
        ld a,l
        out ($bf),a
        ld a,$88
        out ($bf),a
        ld a,h
        out ($bf),a
        ld a,$89
        out ($bf),a
        ei
H4u:    ld a,($DFF3)
        or a
        jr z,H4a
        ld c,a
        xor a
        ld ($DFF3),a
        ld a,($d203)
        and $1f
        rlca
        rlca
        rlca
        ld b,a
        ld a,c
        and $f8
        cp b
        jr nz,H4a
        in a,($7e)
        cp $0c
        jr c,H4v
        cp $c0
        jr c,H4a
H4v:    ld a,c
        and 7
        dec a
        rrca
        rrca
        rrca
        add a,$92
        ld l,a
        ld h,$8c
        call UPL1
H4a:    ld hl,($DFF0)
        ex de,hl
        ld hl,($d112)
        ld ($DFF0),hl
        ld a,($d10a)
        cp $24
        jr z,LHOK
        cp LINE&255
        jp nz,SKIP
        ld a,($d10b)
        cp LINE>>8
        jp nz,SKIP
LHOK:
        ld a,($d106)
        cp $c9
        jr z,GOK
        ld a,($d107)
        cp $f1
        jp nz,SKIP
        ld a,($d108)
        cp $1c
        jp nz,SKIP
GOK:
        ld hl,0
        add hl,sp
        ld a,h
        cp $df
        jp nz,SKIP
        ld a,l
        cp $c0
        jp c,SKIP
        ld hl,($DFF0)
        in a,($7e)
        cp $30
        jr c,GO
        cp $c0
        jp c,SKIP
GO:     call DYMOD
        call HALF
        jr c,NOY
        add a,d
        cp 240
        jr nc,WNEG
        cp 224
        jr c,WOK
        sub 224
        jr WOK
WNEG:   add a,224
WOK:    ld h,a
NOY:    ld a,l
        sub e
        call HALF
        jr c,NOX
        add a,e
        ld l,a
NOX:    call CLOUD
        ld ($d112),hl
        ld a,1
        ld ($DFF2),a
        call L1MID
        ld hl,$ff40
        add hl,sp
        ld sp,hl
        ex de,hl
        ld hl,$d800
        ld bc,192
        ldir
        xor a
        ld ($DFF8),a
        ld ($DFFB),a
        ld hl,$d880
LOOP:   ld a,(hl)
        cp $c0
        jr nc,NEXT
        in a,($7e)
        cp $98
        jr c,OKT
        cp $c0
        jr c,FIN
OKT:    push hl
        call SPR
        pop hl
NEXT:   inc l
        ld a,l
        cp $c0
        jr nz,LOOP
FIN:    ld a,($d112)
        add a,4
        ld ($DFF4),a
        call $04f7
        ld hl,0
        add hl,sp
        ld de,$d800
        ld bc,192
        ldir
        ld hl,192
        add hl,sp
        ld sp,hl
        ld hl,($DFF0)
        ld ($d112),hl
        ld ($d11f),hl
        ret
SKIP:   jp $04f7
SPR:    ld a,l
        and $3f
        ld ($DFF7),a
        add a,a
        ld l,a
        ld a,(hl)
        ld ($DFF5),a
        inc l
        ld a,(hl)
        ld ($DFF6),a
        xor a
        ld ($DFF9),a
        ld a,($DFF8)
        ld ($DFFA),a
        call TRY
        jr c,GOT
        ld a,($DFFB)
        cp 3
        jr nc,RELAX
        ld de,TAB
S1:     in a,($7e)
        cp $98
        jr c,S2
        cp $c0
        jr nc,S2
        pop de
        pop de
        jp FIN
S2:     ld a,(de)
        cp $80
        jr z,MISS
        ld ($DFFA),a
        push de
        call TRY
        pop de
        jr c,GOT
        inc de
        jr S1
MISS:   ld hl,$DFFB
        inc (hl)
RELAX:  ld a,1
        ld ($DFF9),a
        ld a,($DFF8)
        ld ($DFFA),a
        call TRY
        ret c
        xor a
        ld ($DFFA),a
        jp TRY
GOT:    ld a,($DFFA)
        ld ($DFF8),a
        ret
TRY:    ld a,($DFF7)
        ld hl,$DFFA
        sub (hl)
        cp 64
        jr nc,TFAIL
        ld b,a
        or $80
        ld l,a
        ld h,$d9
        ld a,(hl)
        cp $c0
        jr nc,TFAIL
        ld c,a
        ld a,($DFF7)
        or $80
        ld e,a
        ld d,$d8
        ld a,(de)
        sub c
        ld d,a
        add a,12
        cp 24
        jr nc,TFAIL
        ld a,b
        add a,a
        ld l,a
        ld a,($DFF9)
        or a
        jr nz,TR3
        inc l
        ld a,($DFF6)
        cp (hl)
        jr nz,TFAIL
        dec l
TR3:    ld a,(hl)
        ld e,a
        ld a,($DFF5)
        sub e
        ld b,a
        ld a,($DFF9)
        or a
        ld a,b
        jr nz,TR4
        add a,24
        cp 48
        jr nc,TFAIL
        jr TR5
TR4:    add a,12
        cp 24
        jr nc,TFAIL
TR5:    ld a,b
        call HALFA
        add a,e
        ld e,a
        ld a,d
        call HALFA
        add a,c
        ld c,a
        ld a,($DFF7)
        ld b,a
        or $80
        ld l,a
        ld h,$d8
        ld (hl),c
        ld a,b
        add a,a
        ld l,a
        ld (hl),e
        scf
        ret
TFAIL:  or a
        ret
DYMOD:  ld a,h
        sub d
        jr c,DYN
        cp 113
        ret c
        sub 224
        ret
DYN:    neg
        cp 113
        jr nc,DYN2
        neg
        ret
DYN2:   ld c,a
        ld a,224
        sub c
        ret
HALFA:  or a
        jp p,HAP
        inc a
HAP:    sra a
        ret
HALF:   ld c,a
        add a,16
        cp 32
        jr nc,HFAIL
        ld a,c
        or a
        jp p,HPOS
        inc a
HPOS:   sra a
        or a
        ret
HFAIL:  scf
        ret
TAB:    db 0,1,255,2,254,3,253,4,252,5,251,6,250,7,249,8,248,128
L1MID:  ld a,($d1a7)
        or a
        ret z
        ld b,a
        ld e,0
L1A:    ld h,$c7
        ld l,e
        ld a,(hl)
        cp $0d
        jr nz,L1N
        inc l
        ld a,(hl)
        or a
        jr nz,L1N
        inc l
        ld a,(hl)
        cp $70
        jr nz,L1N
        inc l
        ld c,(hl)
        inc l
        ld a,(hl)
        cp $8c
        jr nz,L1N
        inc l
        ld a,(hl)
        cp $80
        jr nz,L1N
        inc l
        ld a,(hl)
        dec a
        jr nz,L1N
        ld a,c
        sub $92
        ret c
        ld c,a
        and $9f
        ret nz
        ld a,c
        rlca
        rlca
        rlca
        ld c,a
        inc c
        ld a,($d203)
        inc a
        and $1f
        rlca
        rlca
        rlca
        or c
        ld ($DFF3),a
        dec c
        ld l,e
        ld (hl),16
        ld a,c
        rrca
        and $80
        inc l
        inc l
        inc l
        ld (hl),a
        ld a,c
        srl a
        add a,$90
        inc l
        ld (hl),a
        ret
L1N:    ld a,e
        add a,8
        ld e,a
        djnz L1A
        ret
CLOUD:  ld a,l
        ld ($DFF4),a
        ld a,h
        or a
        jr nz,CLNO
        ld a,($d1a7)
        or a
        jr z,CLNO
        push hl
        ld b,a
        ld e,0
CLA:    ld h,$c7
        ld l,e
        ld a,(hl)
        cp $80
        jr nz,CLN
        inc l
        inc l
        inc l
        ld c,(hl)
        inc l
        ld h,(hl)
        ld l,c
        ld a,(hl)
        cp $a0
        jr z,CLYES
CLN:    ld a,e
        add a,8
        ld e,a
        djnz CLA
        pop hl
        jr CLNO
CLYES:  pop hl
        ld a,l
        sub 4
        ld l,a
CLINS:  push hl
        call LCOPY
        ld ($d10a),hl
        ld a,($d117)
        or $10
        di
        out ($bf),a
        ld a,$80
        out ($bf),a
        ld a,CLBOUND
        out ($bf),a
        ld a,$8a
        out ($bf),a
        ei
        pop hl
        ret
CLNO:   ld a,($d10a)
        cp LINE&255
        ret nz
        ld a,($d10b)
        cp LINE>>8
        ret nz
        push hl
        ld hl,$0224
        ld ($d10a),hl
        ld a,($d117)
        di
        out ($bf),a
        ld a,$80
        out ($bf),a
        ei
        pop hl
        ret

; The line-interrupt routine must not run from ROM: the game maps other banks into slot 1 ($FFFE) while the main thread works,
; and the interrupt can arrive then.  The routine is stored here and copied to RAM ($DAB0, never touched by the game) every
; time the interrupt is armed (re-copying identical bytes is safe even if the interrupt arrives meanwhile).
LCOPY:  push de
        push bc
        ld hl,LINEIMG
        ld de,LINE
        ld bc,LINELEN
        ldir
        pop bc
        pop de
        ld hl,LINE
        ret
LINEIMG:
        disp LINE
        ld a,($d200)
        cp 4
        jr nz,LNOFF
        ld a,($DFF4)
        out ($bf),a
        ld a,$88
        out ($bf),a
        pop af
        ei
        ret
LNOFF:  ld a,($d117)
        out ($bf),a
        ld a,$80
        out ($bf),a
        ld a,$24
        ld ($d10a),a
        ld a,2
        ld ($d10b),a
        pop af
        ei
        ret
LINEEND:
        ent
LINELEN equ LINEEND-LINE
