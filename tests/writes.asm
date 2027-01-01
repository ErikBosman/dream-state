; DREAM STATE - benchmark 2: write costs and the write-free row kernel
; results: $C000.. 4 bytes per test, $C0FF = $A5 when finished

        * = $0801
        .word ss, 10
        .null $9e, format("%d", start)
ss      .word 0

RES     = $c000
W       = $3000         ; row buffer (weights, one page)
T       = $4000         ; product table (one page used here)
cnt     = $f9

start   sei
        ldx #3
-       lda sig,x
        sta $cff0,x
        dex
        bpl -
        lda #0
        sta $c0ff
        lda #$0f
        sta $d031
        ldx #0          ; settle: 256+44 frames
        ldy #2
-       lda #$80
-       cmp $d012
        bne -
-       cmp $d012
        beq -
        inx
        bne --
        dey
        bne --
        ldx #44
-       lda #$80
-       cmp $d012
        bne -
-       cmp $d012
        beq -
        dex
        bne ---
        lda #$8f        ; no badline stalls for all tests
        sta $d031
        ldx #0
        stx slot

; T0: row kernel, 256 MACs x 100 rows (no writes inside)
        jsr tstart
        lda #100
        sta cnt
-       jsr row256
        dec cnt
        bne -
        jsr tstop

; T1: abs write loop: 100 x 256 x (sta abs,x ; dex ; bne)
        jsr tstart
        ldy #100
-       ldx #0
-       sta $3800,x
        dex
        bne -
        dey
        bne --
        jsr tstop

; T2: zp write loop
        jsr tstart
        ldy #100
-       ldx #0
-       sta $fe
        dex
        bne -
        dey
        bne --
        jsr tstop

; T3: 1 write + 16 nops
        jsr tstart
        ldy #100
-       ldx #0
-       sta $3800
        .rept 16
        nop
        .endrept
        dex
        bne -
        dey
        bne --
        jsr tstop

; T4: 1 write + 48 nops
        jsr tstart
        ldy #100
-       ldx #0
-       sta $3800
        .rept 48
        nop
        .endrept
        dex
        bne -
        dey
        bne --
        jsr tstop

; T5: 48 nops only (baseline for T4)
        jsr tstart
        ldy #100
-       ldx #0
-       .rept 48
        nop
        .endrept
        dex
        bne -
        dey
        bne --
        jsr tstop

; T6: write under KERNAL ROM ($e000) with $01=$37
        jsr tstart
        ldy #100
-       ldx #0
-       sta $e000,x
        dex
        bne -
        dey
        bne --
        jsr tstop

; T7: I/O write ($d020 style, use $d02f unused? use $dc0c CIA SDR harmless) -> use $d027 sprite colour
        jsr tstart
        ldy #100
-       ldx #0
-       sta $d027
        dex
        bne -
        dey
        bne --
        jsr tstop

; T8: stack writes: pha x 256 (wraps) x 100
        tsx
        stx savesp
        jsr tstart
        ldy #100
-       ldx #0
-       pha
        dex
        bne -
        dey
        bne --
        jsr tstop
        ldx savesp
        txs

; T9: REU->C64 with C64 address fixed, 16 x 32 KB into $3800
        jsr tstart
        lda #16
        sta cnt
-       lda #$00
        sta $df02
        lda #$38
        sta $df03
        lda #0
        sta $df04
        sta $df05
        sta $df06
        sta $df07
        lda #$80
        sta $df08
        lda #$80        ; fix C64 address
        sta $df0a
        lda #$91
        sta $df01
        lda $df00
        dec cnt
        bne -
        lda #0
        sta $df0a
        jsr tstop

; T10: REU->C64 into RAM under KERNAL ($e000-$efff, 4KB x 128 = 512K) with $01=$35
        lda #$35
        sta $01
        jsr tstart
        lda #128
        sta cnt
-       lda #$00
        sta $df02
        lda #$e0
        sta $df03
        lda #0
        sta $df04
        sta $df05
        sta $df06
        sta $df07
        lda #$10
        sta $df08
        lda #$91
        sta $df01
        lda $df00
        dec cnt
        bne -
        jsr tstop
        lda #$37
        sta $01

; T11: row kernel with $01=$35 (ROMs out), 100 rows
        lda #$35
        sta $01
        jsr tstart
        lda #100
        sta cnt
-       jsr row256
        dec cnt
        bne -
        jsr tstop
        lda #$37
        sta $01

        lda #$a5
        sta $c0ff
        lda #5
        sta $d020
done    jmp done

slot    .byte 0
sig     .byte $44,$52,$4d,$21
savesp  .byte 0

tstart  lda #$ff
        sta $dd04
        sta $dd05
        sta $dd06
        sta $dd07
        lda #$51
        sta $dd0f
        lda #$11
        sta $dd0e
        rts

tstop   lda #0
        sta $dd0e
        sta $dd0f
        ldx slot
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
        sta slot
        rts

; 256 unrolled MACs, accumulator in A (lo) and Y (carry count), no memory writes
row256  lda #0
        tay
        clc
        .for k = 0, k < 256, k += 1
        ldx W+k
        adc T,x
        bcc +
        iny
        clc
+
        .next
        rts
