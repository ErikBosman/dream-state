; DREAM STATE - speed benchmark for the Ultimate 64 (turbo CPU, REU DMA, MAC kernel)
; results: $C000.. 4 bytes per test (TB:TA countdown value, little endian TA lo,TA hi,TB lo,TB hi)
; $C0F0 = test counter, $C0FF = $A5 when finished

        * = $0801
        .word ss, 10
        .null $9e, format("%d", start)
ss      .word 0

RES     = $c000
plo     = $3000         ; product table lo (page aligned)
phi     = $3100
col     = $3200         ; column buffer
acclo   = $3400
acchi   = $3500
avlo    = $fb
avhi    = $fc
tlo     = $fd
thi     = $fe
ptr     = $f7
cnt     = $f9

start   sei
        lda #0
        sta $c0ff
        sta $c0f0
        lda #$0f        ; 48 MHz, badline timing as in menu bit7=0
        sta $d031
        ; settle wait: 300 frames (machine runs slow for a few seconds after reset)
        ldx #0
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
        ; a few more frames
        ldx #44
-       lda #$80
-       cmp $d012
        bne -
-       cmp $d012
        beq -
        dex
        bne ---

        ldx #0          ; result slot index
        stx slot

; T0: CPU loop 100 x 256 x 11 cycles + overhead
        jsr tstart
        ldy #100
-       ldx #0
-       nop
        nop
        nop
        dex
        bne -
        dey
        bne --
        jsr tstop

; T1: REU->C64 DMA, 16 x 32 KB
        jsr tstart
        lda #16
        sta cnt
-       lda #$00
        sta $df02
        lda #$40
        sta $df03
        lda #0
        sta $df04
        sta $df05
        sta $df06
        sta $df07
        lda #$80
        sta $df08
        lda #0
        sta $df0a
        lda #$91        ; execute, REU -> C64, no autoload, immediate
        sta $df01
        lda $df00
        dec cnt
        bne -
        jsr tstop

; T2: C64->REU DMA, 16 x 32 KB
        jsr tstart
        lda #16
        sta cnt
-       lda #$00
        sta $df02
        lda #$40
        sta $df03
        lda #0
        sta $df04
        sta $df05
        lda #1
        sta $df06
        lda #0
        sta $df07
        lda #$80
        sta $df08
        lda #$90        ; execute, C64 -> REU
        sta $df01
        lda $df00
        dec cnt
        bne -
        jsr tstop

; T3: 1024 small REU->C64 DMAs of 512 bytes (setup overhead)
        jsr tstart
        lda #0
        sta cnt
        lda #4
        sta cnt+1
-       lda #$00
        sta $df02
        lda #$40
        sta $df03
        lda #0
        sta $df04
        sta $df05
        sta $df06
        sta $df07
        lda #$02
        sta $df08
        lda #$91
        sta $df01
        dec cnt
        bne -
        dec cnt+1
        bne -
        jsr tstop

; T4: unrolled MAC kernel, 256 MACs x 100
        jsr tstart
        lda #100
        sta cnt
-       clc
        jsr mac256
        dec cnt
        bne -
        jsr tstop

; T5: looped MAC kernel, 256 MACs x 100
        jsr tstart
        lda #100
        sta cnt
-       jsr macloop
        dec cnt
        bne -
        jsr tstop

; T6: product table build (unrolled) x 100
        lda #$35
        sta avlo
        lda #0
        sta avhi
        jsr tstart
        lda #100
        sta cnt
-       jsr ptbuild
        dec cnt
        bne -
        jsr tstop

; T7: I/O reads: 100 x 256 x (lda $dd00 ; dex ; bne) = 2+... (4+2+3)=9 cycles
        jsr tstart
        ldy #100
-       ldx #0
-       lda $dd00
        dex
        bne -
        dey
        bne --
        jsr tstop

; T8: same CPU loop as T0 with $d031 bit 7 set
        lda #$8f
        sta $d031
        jsr tstart
        ldy #100
-       ldx #0
-       nop
        nop
        nop
        dex
        bne -
        dey
        bne --
        jsr tstop

; T9: MAC unrolled with bit 7 set
        jsr tstart
        lda #100
        sta cnt
-       clc
        jsr mac256
        dec cnt
        bne -
        jsr tstop

; T10: REU->C64 with bit 7 set
        jsr tstart
        lda #16
        sta cnt
-       lda #$00
        sta $df02
        lda #$40
        sta $df03
        lda #0
        sta $df04
        sta $df05
        sta $df06
        sta $df07
        lda #$80
        sta $df08
        lda #$91
        sta $df01
        lda $df00
        dec cnt
        bne -
        jsr tstop

; T11: CPU loop with screen blanked ($d011 bit4=0), $d031=$0f
        lda #$0f
        sta $d031
        lda $d011
        and #$ef
        sta $d011
        jsr tstart
        ldy #100
-       ldx #0
-       nop
        nop
        nop
        dex
        bne -
        dey
        bne --
        jsr tstop
        lda $d011
        ora #$10
        sta $d011

        lda slot
        sta $c0f0
        lda #$a5
        sta $c0ff
        lda #5
        sta $d020
        cli
done    jmp done

slot    .byte 0

tstart  lda #$ff
        sta $dd04
        sta $dd05
        sta $dd06
        sta $dd07
        lda #$51        ; TB counts TA underflows, force load, start
        sta $dd0f
        lda #$11        ; TA phi2, force load, start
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
        inc $d020
        rts

; 256 unrolled MACs: acc[k] += P[col[k]]
mac256
        .for k = 0, k < 256, k += 1
        ldy col+k
        lda plo,y
        clc
        adc acclo+k
        sta acclo+k
        lda phi,y
        adc acchi+k
        sta acchi+k
        .next
        rts

macloop ldx #0
-       ldy col,x
        lda plo,y
        clc
        adc acclo,x
        sta acclo,x
        lda phi,y
        adc acchi,x
        sta acchi,x
        inx
        bne -
        rts

; product table for w = 0..127 (positive) and 128..255 (negative), unrolled
ptbuild lda #0
        sta tlo
        sta thi
        .for k = 1, k < 128, k += 1
        clc
        lda tlo
        adc avlo
        sta tlo
        sta plo+k
        lda thi
        adc avhi
        sta thi
        sta phi+k
        .next
        rts
