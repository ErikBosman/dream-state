; rbench.asm: read-only speed test for the Ultimate 64 at 48 MHz.
; Reads from the REU, never writes to it (the DREAM STATE image and diary stay as they are).
; Writes only C64 RAM ($4000-$BFFF, the cassette buffer) and the screen.
; Results at $0340: four tests x (timer A lo, hi, timer B lo, hi) of CIA 2, counting PAL phi2
; cycles down from $FFFFFFFF. $033C = $A5 when done.

        * = $0801
        .word (+), 2027
        .null $9e, format("%d", start)
+       .word 0

RES     = $0340
MARK    = $033c
cnt     = $fb
cnt2    = $fc

start   sei
        lda #0
        sta MARK
        sta ri
        sta $d020
        sta $d021
        ldx #0
-       lda #$20
        sta $0400,x
        sta $0500,x
        sta $0600,x
        sta $06e8,x
        lda #5
        sta $d800,x
        sta $d900,x
        sta $da00,x
        sta $dae8,x
        inx
        bne -
        ldx #msglen-1
-       lda msg,x
        sta $0400+40*11,x
        dex
        bpl -

        lda #250                ; about 5 s: after a reset the U64 stays at 1 MHz for a while
        sta cnt
w1      lda #$8f                ; 48 MHz, no badline stalls (U64 turbo registers)
        sta $d031
w2      lda $d011
        bpl w2
w3      lda $d011
        bmi w3
        dec cnt
        bne w1

; 1: CPU loop, 5,267,599 cycles
        jsr tstart
        lda #16
        sta cnt
        .align 32, $ea          ; NOPs: keeps the timed loop on one page
        .page
t1a     ldy #0
t1b     ldx #0
t1c     dex
        bne t1c
        dey
        bne t1b
        dec cnt
        bne t1a
        .endp
        jsr tstop

; 2: 64 x 32 KB from REU $100000 to C64 $4000 (2 MB)
        jsr tstart
        lda #64
        sta cnt
t2a     lda #<$4000
        sta $df02
        lda #>$4000
        sta $df03
        lda #0
        sta $df04
        sta $df05
        lda #$10
        sta $df06
        lda #<$8000
        sta $df07
        lda #>$8000
        sta $df08
        lda #0
        sta $df0a
        lda #$91                ; execute, immediate, REU -> C64
        sta $df01
        dec cnt
        bne t2a
        jsr tstop

; 3: 8192 rows of 256 bytes, each its own transfer (2 MB)
        jsr tstart
        lda #32
        sta cnt2
t3a     ldy #0
t3b     lda #<$4000
        sta $df02
        lda #>$4000
        sta $df03
        lda #0
        sta $df04
        sty $df05
        lda #$10
        sta $df06
        lda #0
        sta $df07
        lda #1
        sta $df08
        lda #$91
        sta $df01
        iny
        bne t3b
        dec cnt2
        bne t3a
        jsr tstop

; 4: 262,144 writes to C64 RAM, 2,627,619 cycles
        jsr tstart
        lda #4
        sta cnt
        .align 32, $ea          ; NOPs: keeps the timed loop on one page
        .page
t4a     ldy #0
t4b     ldx #0
t4c     sta $4000,x
        dex
        bne t4c
        dey
        bne t4b
        dec cnt
        bne t4a
        .endp
        jsr tstop

        lda #$a5
        sta MARK
        ldx #msg2len-1
-       lda msg2,x
        sta $0400+40*13,x
        dex
        bpl -
hang    jmp hang

tstart  lda #$ff
        sta $dd04
        sta $dd05
        sta $dd06
        sta $dd07
        lda #$51                ; timer B: counts underflows of timer A, load, start
        sta $dd0f
        lda #$11                ; timer A: phi2, continuous, load, start
        sta $dd0e
        rts

tstop   lda #0
        sta $dd0e
        sta $dd0f
        ldx ri
        lda $dd04
        sta RES,x
        lda $dd05
        sta RES+1,x
        lda $dd06
        sta RES+2,x
        lda $dd07
        sta RES+3,x
        txa
        clc
        adc #4
        sta ri
        rts
ri      .byte 0

        .enc "screen"
msg     .text "reu speed test: reading only.          "
        .text "dream state comes back in a minute."
msglen  = * - msg
msg2    .text "done."
msg2len = * - msg2
        .enc "none"
