; t_turbo: how fast is the CPU for each $D031 value, with the screen (bad lines) on?
; For every mode: count 5-cycle loops (x256) during 32768 phi2 ticks of CIA2 timer A. Results at $C100:
; mode, readback, count lo, count hi.   done flag $C0FF = $AA
        * = $0801
        .word (+), 10
        .null $9e, format("%d", start)
+       .word 0
start   sei
        lda #$35
        sta $01
        ldx #3
-       lda sig,x
        sta $cff0,x
        dex
        bpl -
        ; how long after the start does the turbo engage? frames until 256 loops take < 300 ticks -> $C130
        lda #$8f
        sta $d031
        ldy #0
        sty frames
        sty frames+1
settle  jsr mhz256
        lda $dd05
        cmp #$fe                ; still >= 511 ticks used?
        bcs engaged
-       lda $d012
        cmp #$80
        bne -
-       lda $d012
        cmp #$80
        beq -
        inc frames
        bne settle
        inc frames+1
        lda frames+1
        cmp #3
        bne settle
engaged lda frames
        sta $c130
        lda frames+1
        sta $c131
        ldx #$32
        jsr mhz8
        ldy #0
next    sty yy
        lda modes,y
        sta $d031
        tya
        asl
        asl
        tax
        lda modes,y
        sta $c100,x
        lda $d031
        sta $c101,x
        lda #0
        sta n
        sta n+1
-       lda $d012               ; start at the top of the display
        cmp #$30
        bne -
        lda #$ff
        sta $dd04
        lda #$7f
        sta $dd05
        lda $dd0d
        lda #$19                ; one shot, load, start
        sta $dd0e
        ldy #0
loop    dey
        bne loop
        inc n
        bne +
        inc n+1
+       lda $dd0d
        and #1
        beq loop
        ldy yy
        lda n
        sta $c102,x
        lda n+1
        sta $c103,x
        iny
        cpy #6
        bne next
        ; the cost of I/O reads and writes at 48 MHz: 200 x each, CIA ticks at $C120
        lda #$8f
        sta $d031
        ldx #0
        jsr tstart
        .for i := 0, i < 200, i += 1
        lda $dd00
        .endfor
        jsr tstop
        ldx #2
        jsr tstart
        .for i := 0, i < 200, i += 1
        bit $d012
        .endfor
        jsr tstop
        ldx #4
        jsr tstart
        .for i := 0, i < 200, i += 1
        sta $c200
        .endfor
        jsr tstop
        lda #0
        sta $d031
        lda #$aa
        sta $c0ff
        lda #5
        sta $d020
-       jmp -
mhz256  ldx #0                  ; one inner loop of 256, timer left running down in $dd04/5
        jsr tstart
        ldy #0
-       dey
        bne -
        lda #0
        sta $dd0e
        rts
mhz8    stx yy                  ; 8 x 256 loops = 10272 cycles, ticks at $C100+X
        jsr tstart
        lda #8
        ldy #0
-       dey
        bne -
        sec
        sbc #1
        bne -
        ldx yy
        jmp tstop2
tstop2  lda #0
        sta $dd0e
        lda $dd04
        eor #$ff
        sta $c100,x
        lda $dd05
        eor #$ff
        sta $c101,x
        rts
frames  .word 0
tstart  lda #$ff
        sta $dd04
        sta $dd05
        lda #$19
        sta $dd0e
        rts
tstop   lda #0
        sta $dd0e
        lda $dd04
        eor #$ff
        sta $c120,x
        lda $dd05
        eor #$ff
        sta $c121,x
        rts
sig     .byte $44, $52, $4d, $21
modes   .byte $00, $80, $01, $81, $0f, $8f
yy      .byte 0
n       .word 0
