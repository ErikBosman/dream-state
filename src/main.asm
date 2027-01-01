; =============================================================================================
;  DREAM STATE - a small 8-bit language model that lives in the REU of a C64 Ultimate,
;  chats while you are there and talks in its sleep when you are not.
;
;  Needs: REU >= 1 MB holding dream.reu at address 0 (the boot loader puts it there), a 6510 in
;  turbo mode (U64: "U64 Turbo Registers", 48 MHz; $D031 is set here).
;  Memory: code $0801-$3fff, product tables $4000-$7eff, row buffer $7f00, model tables
;  $8000-$afff, work arrays $b000-$bfff, screen $c000, charset $e000, log $e800 (test builds).
; =============================================================================================
        .include "model.inc"
        .include "version.inc"          ; VERSION = "2027.0.0.x", written by build.py
        .weak
SCRIPT  = 0                     ; automated tests (VICE): 1 = scripted session, 2 = all 512 tokens once
CAPTURE = 0                     ; 1 = mirror colour RAM and $d020/$d021 into RAM for screen capture
        .endweak
CAPMIR  = $c400                 ; CAPTURE: colour RAM mirror (1000), $c7f0/$c7f1 border/background

SCREEN  = $c000
COLRAM  = $d800
CHARSET = $e000
TXT_TOP = 2
TXT_BOT = 22
INROW   = 24
OKCOL   = 35
C_BRIGHT = 13
C_DIM   = 5
K_CHAT  = 40                    ; sampling temperature factor (32 = T 1.0)
K_DREAM = 30
TURBO_WAIT = SCRIPT ? 1 : 200   ; frames to wait for the turbo (it engages ~3 s after a reset)
IDLE_FRAMES = 50*45             ; doze off after 45 s without a key
MAX_REPLY = 60
MAX_DREAM = 90
LOG     = $e800
SUMLOG  = $f000                 ; SCRIPT: one 16-bit hidden state checksum per fed token
SEEDLOG = $f480                 ; SCRIPT: the 4 bytes of the xorshift state after every sample

; ---------------------------------------------------------------- zero page (UI $50-$7f)
col     = $50
wstart  = $51
pcol    = $52
sp      = $53                   ; 2
tmp     = $55                   ; 2
ntok    = $57
mode    = $58                   ; 0 = reply, 1 = dream
inlen   = $59
sleepf  = $5a
tlen    = $5b
tpos    = $5c
best    = $5d
bestid  = $5e                   ; 2
ntoks   = $60
capt    = $61                   ; capturing dream text
dlen    = $62
candlen = $63
namelen = $64
sptr    = $65                   ; 2
tptr    = $67                   ; 2
pg      = $69
vlen    = $6a
reusz   = $6b
dreamlen = $6c
maxtok  = $6d
logp    = $6e                   ; 2
ucnt     = $70
sdone   = $71                   ; script: dreams finished while asleep
scrp    = $72                   ; 2 script pointer
sum     = $74                   ; 2 script: state checksum
sump    = $76                   ; 2 script: checksum log pointer
seedp   = $78                   ; 2 script: seed log pointer
okp     = $7a                   ; 2 status word at the end of a boot line
mhz     = $7c                   ; measured CPU speed
mhzw    = $7d
; IRQ zero page ($a0-$bf)
frame   = $a0                   ; 2
idle    = $a2                   ; 2
curp    = $a4                   ; 2
curon   = $a6
curvis  = $a7
khead   = $a8
ktail   = $a9
lastkey = $aa
krep    = $ab
scmode  = $ac
scph    = $ad
scprev  = $ae
flashc  = $af
beepc   = $b0
tunep   = $b1
tunec   = $b2
bassp   = $b3
bassc   = $b4
breathc = $b6
rng8    = $b7
ncol    = $b8
itmp    = $b9
burst   = $ba
shiftf  = $bb
joym    = $bd
mutef   = $bc                   ; 1 = no breathing sound while asleep (F3)
capb    = $b5
; buffers
INBUF   = $0200                 ; 40
TXT     = $0228                 ; 48
TOKS    = $0260                 ; 2 x 48 (lo at TOKS, hi at TOKS+48)
DREAMW  = $02c0                 ; 64 working dream capture
DREAMB  = $0300                 ; 64 last dream fragment
NAME    = $0340                 ; 16
CAND    = $0350                 ; 16
KBUF    = $0360                 ; 16
TIMEB   = $0370                 ; 32

        * = $0801
        .word (+), 10
        .null $9e, format("%d", start)
+       .word 0

; =============================================================================================
start   sei
        cld
        ldx #$ff
        txs
        lda #$35
        sta $01
        lda #$8f                ; 48 MHz, no badline stalls (U64 turbo registers)
        sta $d031
        lda #0
        sta $d020
        sta $d021
        sta $d011               ; blank while setting up
        ldx #3
-       lda sigbytes,x
        sta $cff0,x
        dex
        bpl -
        jsr init_font           ; font lives above $4000 in the file: copy it before the model
        jsr init_vars
        jsr init_screen
        jsr init_sid
        jsr init_irq
        lda #$1b
        sta $d011
        cli
        jsr boot
        .if SCRIPT == 2
        lda #0                  ; test: feed every one of the 512 tokens, then stop
        sta scrp
        sta scrp+1
-       lda scrp
        ldx scrp+1
        jsr feed
        inc scrp
        bne -
        inc scrp+1
        lda scrp+1
        cmp #2
        bne -
        jmp script_end
        .endif
mainloop
        jsr input_line
        bcs _sleep
        jsr chat
        lda sleepf
        beq mainloop
_sleep  jsr dream_mode
        jmp mainloop

sigbytes .byte $44, $52, $4d, $21          ; "DRM!" at $CFF0: the dev tools know it is us

; =============================================================================================
; cpu_speed: 8 x 256 loops (10272 cycles) against CIA2 timer A -> mhz = speed factor, 1 or 48.
; After a reset the U64 runs at 1 MHz for a few seconds, whatever $D031 says: wait until two
; measurements in a row agree on more than 1 (the switch can fall in the middle of one).
cpu_speed
        lda #TURBO_WAIT
        sta mhzw
        lda #0
        sta mhz
_try    sei
        lda #$ff
        sta $dd04
        sta $dd05
        lda #$19                ; load, one shot, start
        sta $dd0e
        lda #8
        ldy #0
-       dey
        bne -
        sec
        sbc #1
        bne -
        sta $dd0e               ; A = 0: stop
        lda $dd04
        eor #$ff
        sec
        sbc #6                  ; cost of starting and stopping the timer
        sta tmp
        lda $dd05
        eor #$ff
        sbc #0
        sta tmp+1
        cli
        lsr                     ; (10272 + t/2) / t
        tax
        lda tmp
        ror
        clc
        adc #<10272
        tay
        txa
        adc #>10272
        ldx #0
-       sta okp                 ; okp:Y = what is left
        tya
        sec
        sbc tmp
        tay
        lda okp
        sbc tmp+1
        bcc +
        inx
        bne -
+       cpx #2
        bcc +
        cpx mhz
        beq _agree
+       stx mhz
        lda frame
-       cmp frame
        beq -
        dec mhzw
        bne _try
_agree  rts

; boot: check the REU, load the model tables, tell the world
boot    lda #C_DIM
        sta pcol
        #pstr s_boot1
        jsr newline
        #pstr s_boot2
        jsr newline
        lda #C_BRIGHT
        sta pcol
        #pstr s_ai
        lda #C_DIM
        sta pcol
        jsr newline
        jsr newline
        jsr reu_size
        jsr cpu_speed
        #pstr s_cpu
        lda mhz
        jsr print_dec
        #pstr s_mhz
        lda #<s_ok
        ldx #>s_ok
        ldy mhz
        cpy #8
        bcs +
        lda #<s_slow
        ldx #>s_slow
+       jsr st_line
        #pstr s_reu
        lda reusz
        jsr print_dec
        #pstr s_mb
        lda reusz
        bne +
        jsr newline
        #pstr s_noreu
        jmp halt
+       jsr ok_line
        ; the model: header "DRMSTATE" at REU $000000
        lda #<W
        sta rg_c64
        lda #>W
        sta rg_c64+1
        lda #0
        sta rg_reu
        sta rg_reu+1
        sta rg_reu+2
        sta rg_len
        lda #1
        sta rg_len+1
        jsr reu_get
        ldx #7
-       lda W,x
        cmp s_magic,x
        bne _nomodel
        dex
        bpl -
        jsr load_blobs
        #pstr s_weights
        jsr ok_line
        #pstr s_cortex
        jsr ok_line
        jsr engine_init
        jsr uci_time
        jsr seed_rng
        #pstr s_vocab
        jsr ok_line
        #pstr s_keys
        jsr newline
        lda mhz
        cmp #8
        bcs +
        jsr newline
        #pstr s_noturbo
        jsr newline
+
        jsr newline
        #pstr s_wake
        jsr newline
        jsr wait_frames40
        jmp wake_up
_nomodel
        #pstr s_nomodel
halt    jsr newline
-       jmp -

ok_line lda #<s_ok
        ldx #>s_ok
st_line sta okp                 ; fill with dots so that every status word sits in the same column
        stx okp+1
-       lda col
        cmp #OKCOL
        bcs +
        lda #'.'
        jsr print_char
        jmp -
+       lda #C_BRIGHT
        sta pcol
        lda okp
        ldx okp+1
        jsr print_str
        lda #C_DIM
        sta pcol
        jsr newline
        ; fall through
wait_frames20
        ldx #20
        .byte $2c
wait_frames40
        ldx #40
wait_frames
-       lda frame
-       cmp frame
        beq -
        dex
        bne --
        rts

load_blobs
        lda W+8
        sta ucnt
        lda #9
        sta tmp
-       ldy tmp
        ldx #0
_cp     lda W,y
        sta rg_reu,x
        iny
        inx
        cpx #7
        bne _cp
        sty tmp
        jsr reu_get
        dec ucnt
        bne -
        rts

; reu_size: probe banks 255,127,...,15 against the next lower 2^k-1 bank (saving and restoring
; both bytes) -> reusz = size in MB (0 if less than 1 MB)
reu_size
        lda #255
        sta tmp
        lda #16
        sta reusz
_rs     lda tmp                 ; save (B) and (B>>1)
        sta rg_reu+2
        lda #<(TIMEB)
        jsr rs_get
        lda tmp
        lsr
        sta rg_reu+2
        lda #<(TIMEB+1)
        jsr rs_get
        lda #$a5                ; (B>>1) := $a5, (B) := $5a
        sta TIMEB+2
        lda #$5a
        sta TIMEB+3
        lda tmp
        lsr
        sta rg_reu+2
        lda #<(TIMEB+2)
        jsr rs_put
        lda tmp
        sta rg_reu+2
        lda #<(TIMEB+3)
        jsr rs_put
        lda tmp                 ; read back (B>>1)
        lsr
        sta rg_reu+2
        lda #<(TIMEB+4)
        jsr rs_get
        lda tmp                 ; restore (B) then (B>>1)
        sta rg_reu+2
        lda #<(TIMEB)
        jsr rs_put
        lda tmp
        lsr
        sta rg_reu+2
        lda #<(TIMEB+1)
        jsr rs_put
        lda TIMEB+4
        cmp #$a5
        beq _rsok               ; not aliased: B exists
        lsr reusz
        lsr tmp
        lda tmp
        cmp #7
        bne _rs
_rsok   rts
rs_get  ldx #$91
        .byte $2c
rs_put  ldx #$90
        sta rg_c64
        lda #>TIMEB
        sta rg_c64+1
        lda #$ff
        sta rg_reu
        sta rg_reu+1
        lda #1
        sta rg_len
        lda #0
        sta rg_len+1
        stx _cmd+1
        jsr reu_setregs
_cmd    lda #$91
        sta REU_CMD
-       bit REU_STATUS
        bvc -
        rts

; =============================================================================================
; chat: echo the user's line, feed it, print the reply
chat    jsr cur_off
        lda #C_DIM
        sta pcol
        jsr newline
        lda #4                  ; prompt glyph
        jsr print_char
        lda #' '
        jsr print_char
        ldx #0
-       cpx inlen
        beq +
        lda INBUF,x
        stx ucnt
        jsr print_char
        ldx ucnt
        inx
        bne -
+       jsr newline
        jsr tokenize
        jsr find_name
        ldx #st_think-st_base
        jsr set_state
        lda #1
        sta scmode
        lda #<TOK_U
        ldx #>TOK_U
        jsr feed
        lda #0
        sta ucnt
-       ldy ucnt
        cpy ntoks
        beq +
        lda TOKS+48,y
        tax
        lda TOKS,y
        jsr feed
        inc ucnt
        bne -
+       lda #<TOK_C
        ldx #>TOK_C
        jsr feed
        lda #C_BRIGHT
        sta pcol
        lda #K_CHAT
        sta kT
        lda #0
        sta mode
        lda #MAX_REPLY
        sta maxtok
        jsr gen_text
        ldx #st_awake-st_base
        jsr set_state
        lda #0
        sta scmode
        rts


; feed: A = token lo, X = token hi -> step
feed    sta tok
        stx tok+1
        .if SCRIPT
        jsr log_feed
        jsr step
        jmp log_sum             ; checksum of the new hidden state for tools/checklog.py
        .endif
        jmp step

; =============================================================================================
; dream_mode: talk in the sleep until a key is pressed, then wake up
dream_mode
        jsr cur_off
        ldx #st_dream-st_base
        jsr set_state
        lda #2
        sta scmode
        jsr snd_dream
        jsr dim_text
        lda #0
        sta sdone
_dl     lda #C_DIM
        sta pcol
        jsr newline             ; a dream line starts with its first word, nothing before it
        lda #<TOK_D
        ldx #>TOK_D
        jsr feed
        lda #K_DREAM
        sta kT
        lda #1
        sta mode
        sta capt
        lda #0
        sta dlen
        lda #MAX_DREAM
        sta maxtok
        jsr gen_text
        php
        lda #0
        sta capt
        jsr commit_dream
        plp
        bcs _woke_mid
        inc sdone
        ldx #200                ; pause between dreams, a key wakes
-       jsr key_waiting
        bne _woke
        lda frame
-       cmp frame
        beq -
        dex
        bne --
        jmp _dl
_woke_mid
        lda #<TOK_E
        ldx #>TOK_E
        jsr feed
_woke   jsr flush_keys
        jsr snd_awake
        ; fall through
wake_up ldx #st_waking-st_base
        jsr set_state
        lda #1
        sta scmode
        lda #C_BRIGHT
        sta pcol
        jsr newline
        lda #<TOK_W
        ldx #>TOK_W
        jsr feed
        lda #<TOK_C
        ldx #>TOK_C
        jsr feed
        lda #K_CHAT
        sta kT
        lda #0
        sta mode
        lda #MAX_REPLY
        sta maxtok
        jsr gen_text
        ldx #st_awake-st_base
        jsr set_state
        lda #0
        sta scmode
        rts

commit_dream
        lda dlen
        cmp #12
        bcc +
        sta dreamlen
        tax
-       lda DREAMW-1,x
        sta DREAMB-1,x
        dex
        bne -
+       rts

; =============================================================================================
; gen_text: sample and print until <e>. mode 0 = reply, 1 = dream (a key interrupts: C=1)
gen_text
        lda #0
        sta ntok
        sta sleepf
gt_gl     jsr cur_text
        jsr next_token
        .if SCRIPT
        jsr log_sample
        .endif
        lda res+1
        bne gt_word               ; all specials have ids < 256? not guaranteed: compare fully
        lda res
        cmp #<TOK_E
        beq gt_end
gt_word   #istok TOK_E, gt_end
        #istok TOK_U, gt_stop
        #istok TOK_C, gt_stop
        #istok TOK_D, gt_stop
        #istok TOK_W, gt_stop
        jsr cur_off
        #istok TOK_NAME, gt_name
        #istok TOK_TIME, gt_time
        #istok TOK_MHZ, gt_mhz
        #istok TOK_REU, gt_reu
        #istok TOK_DREAMT, gt_dreamt
        #istok TOK_BEEP, gt_beep
        #istok TOK_SING, gt_sing
        #istok TOK_FLASH, gt_flash
        #istok TOK_SLEEP, gt_sleepf
        jsr print_tok
        jmp gt_fed
gt_name   jsr print_name
        jmp gt_fed
gt_time   jsr print_time
        jmp gt_fed
gt_mhz    lda #' '
        jsr print_char
        lda mhz
        jsr print_dec
        jmp gt_fed
gt_reu    lda #' '
        jsr print_char
        lda reusz
        jsr print_dec
        #pstr s_mbl
        jmp gt_fed
gt_dreamt jsr print_dreamt
        jmp gt_fed
gt_beep   lda #12
        sta beepc
        jmp gt_fed
gt_sing   lda #0
        sta tunep
        sta bassp
        lda #1
        sta tunec
        sta bassc
        jmp gt_fed
gt_flash  lda #14
        sta flashc
        jmp gt_fed
gt_sleepf lda #1
        sta sleepf
gt_fed    lda res
        ldx res+1
        jsr feed
        lda mode
        beq +
        lda #12                 ; a burst on the brainwave for every dreamt word
        sta burst
        jsr key_waiting
        beq +
        sec
        rts
+       inc ntok
        lda ntok
        cmp maxtok
        bcc gt_gl
gt_stop   lda #<TOK_E             ; end the turn properly
        ldx #>TOK_E
        jsr feed
        clc
        rts
gt_end    lda #<TOK_E
        ldx #>TOK_E
        jsr feed
        clc
        rts

istok   .macro tokid, target
        lda res
        cmp #<\tokid
        bne +
        lda res+1
        cmp #>\tokid
        beq \target
+
        .endm

; =============================================================================================
; printing into the text window (rows TXT_TOP..TXT_BOT, text enters at the bottom and scrolls)
pstr    .macro label
        lda #<\label
        ldx #>\label
        jsr print_str
        .endm

print_str
        sta sp
        stx sp+1
        ldy #0
-       lda (sp),y
        beq +
        sty ucnt
        jsr print_char
        ldy ucnt
        iny
        bne -
+       rts

; print_tok: token 'res' from the vocabulary; " ." style pieces lose their space
print_tok
        lda res
        ldx res+1
        jsr tok_ptr             ; sptr, vlen
        ldy #0
        lda vlen
        cmp #2
        bcc _pt
        lda (sptr),y
        cmp #' '
        bne _pt
        iny
        lda (sptr),y
        dey
        cmp #'.'
        beq _skip
        cmp #','
        beq _skip
        cmp #'?'
        beq _skip
        cmp #'!'
        beq _skip
        cmp #':'
        bne _pt
_skip   iny
_pt     cpy vlen
        beq +
        lda (sptr),y
        sty ucnt
        jsr print_char
        ldy ucnt
        iny
        bne _pt
+       rts

; tok_ptr: A/X = token id -> sptr = string, vlen = length
tok_ptr sta tmp
        txa
        bne _hi
        ldx tmp
        lda VOFL,x
        sta sptr
        lda VOFH,x
        sta sptr+1
        lda VLEN,x
        sta vlen
        rts
_hi     ldx tmp
        lda VOFL+256,x
        sta sptr
        lda VOFH+256,x
        sta sptr+1
        lda VLEN+256,x
        sta vlen
        rts

; print_char: A = glyph (ASCII). Word wrap at 40 columns, the current word moves down whole.
print_char
        cmp #' '
        bne _ns
        jsr _capt               ; the dream capture keeps every space
        ldx col
        beq _rts                ; no space at the start of a line
        cpx #40
        bcs _full
        lda #' '
        sta SCREEN+TXT_BOT*40,x
        inx
        stx col
        stx wstart
        rts
_full   lda #40
        sta wstart
_rts    rts
_ns     ldx col
        cpx #40
        bcc _put
        pha
        jsr wrap
        pla
_put    ldx col
        sta SCREEN+TXT_BOT*40,x
        pha
        lda pcol
        sta COLRAM+TXT_BOT*40,x
        pla
        inc col
_capt   ldx capt
        beq _rts2
        ldx dlen
        cpx #60
        bcs _rts2
        cmp #' '
        bne +
        cpx #0
        beq _rts2
        cmp DREAMW-1,x          ; no double spaces
        beq _rts2
+       sta DREAMW,x
        inc dlen
_rts2   rts

wrap    lda wstart
        beq _plain
        cmp #40
        bcs _plain
        jsr scroll_up
        ldx wstart
        ldy #0
-       lda SCREEN+(TXT_BOT-1)*40,x
        sta SCREEN+TXT_BOT*40,y
        lda COLRAM+(TXT_BOT-1)*40,x
        sta COLRAM+TXT_BOT*40,y
        lda #' '
        sta SCREEN+(TXT_BOT-1)*40,x
        iny
        inx
        cpx #40
        bne -
        sty col
        lda #0
        sta wstart
        rts
_plain  jsr scroll_up
        lda #0
        sta col
        sta wstart
        rts

newline lda col
        beq +
        jsr scroll_up
        lda #0
        sta col
        sta wstart
+       rts

scroll_up
        jsr cur_off
        ldx #0
_sl
        .for r := TXT_TOP, r < TXT_BOT, r += 1
        lda SCREEN+(r+1)*40,x
        sta SCREEN+r*40,x
        lda COLRAM+(r+1)*40,x
        sta COLRAM+r*40,x
        .endfor
        inx
        cpx #40
        beq +
        jmp _sl
+       ldx #39
        lda #' '
-       sta SCREEN+TXT_BOT*40,x
        dex
        bpl -
        rts

; dim_text: everything already on screen turns dim green (falling asleep)
dim_text
        ldx #0
        lda #C_DIM
-       sta COLRAM+TXT_TOP*40,x
        sta COLRAM+TXT_TOP*40+256,x
        sta COLRAM+TXT_TOP*40+512,x
        inx
        bne -
        ldx #(TXT_BOT-TXT_TOP+1)*40-768-1
-       sta COLRAM+TXT_TOP*40+768,x
        dex
        bpl -
        rts

; print_dec: A = 0..255 in decimal
print_dec
        ldx #0
-       cmp #100
        bcc +
        sbc #100
        inx
        bne -
+       stx tmp+1
        sta tmp
        txa
        beq +
        ora #'0'
        jsr print_char
+       lda tmp
        ldx #0
-       cmp #10
        bcc +
        sbc #10
        inx
        bne -
+       sta tmp
        txa
        bne +
        ldy tmp+1
        beq ++
+       ora #'0'
        jsr print_char
+       lda tmp
        ora #'0'
        jmp print_char

print_name
        lda #' '
        jsr print_char
        lda candlen             ; a name given in the last line wins
        beq +
        sta namelen
        tax
-       lda CAND-1,x
        sta NAME-1,x
        dex
        bne -
        stx candlen
+       lda namelen
        bne +
        #pstr s_stranger
        rts
+       ldx #0
-       lda NAME,x
        stx ucnt
        jsr print_char
        ldx ucnt
        inx
        cpx namelen
        bne -
        rts

print_dreamt
        lda dreamlen
        bne +
        #pstr s_sheep
        rts
+       ldx dreamlen            ; cut at the last space
-       dex
        beq +
        lda DREAMB,x
        cmp #' '
        bne -
        stx tmp
        jmp ++
+       lda dreamlen
        sta tmp
+       lda #' '
        jsr print_char
        ldx #0
-       lda DREAMB,x
        stx ucnt
        jsr print_char
        ldx ucnt
        inx
        cpx tmp
        bne -
        #pstr s_dots
        rts

print_time
        jsr uci_time            ; ask the Ultimate now: the time of this moment, not of the start
        lda TIMEB+19            ; uci_time leaves a flag here: 1 = valid
        cmp #1
        beq +
        #pstr s_unknown
        rts
+       lda #' '
        jsr print_char
        ldx #11
-       lda TIMEB,x
        stx ucnt
        jsr print_char
        ldx ucnt
        inx
        cpx #16
        bne -
        rts

; =============================================================================================
; screen furniture
init_screen
        lda $dd02               ; VIC bank 3 ($c000-$ffff)
        ora #3
        sta $dd02
        lda $dd00
        and #$fc
        sta $dd00
        lda #$08                ; screen $c000, charset $e000
        sta $d018
        lda #$c8
        sta $d016
        ldx #0
-       lda #' '
        sta SCREEN,x
        sta SCREEN+$100,x
        sta SCREEN+$200,x
        sta SCREEN+$2e8,x
        lda #C_DIM
        sta COLRAM,x
        sta COLRAM+$100,x
        sta COLRAM+$200,x
        sta COLRAM+$2e8,x
        inx
        bne -
        ldx #39                 ; header bar (reverse video)
-       lda s_header,x
        ora #$80
        sta SCREEN,x
        lda #C_BRIGHT
        sta COLRAM,x
        lda scope_codes,x       ; brainwave strip
        sta SCREEN+40,x
        lda #C_DIM
        sta COLRAM+40,x
        lda #2                  ; dotted divider
        sta SCREEN+23*40,x
        dex
        bpl -
        lda #4
        sta SCREEN+INROW*40
        lda #C_BRIGHT
        sta COLRAM+INROW*40
        ldx #st_boot-st_base
        ; fall through
; set_state: X = offset of an 8-char label in st_base
set_state
        ldy #0
-       lda st_base,x
        ora #$80
        sta SCREEN+31,y
        inx
        iny
        cpy #8
        bne -
        rts

scope_codes
        .for i := 0, i < 40, i += 1
        .byte (i < 32) ? 224 + i : 128 + i - 32
        .endfor

init_vars
        ldx #$6f
        lda #0
-       sta $50,x
        dex
        bpl -
        ldx #$1f
-       sta $a0,x
        dex
        bpl -
        lda #$ff
        sta lastkey
        lda #$5b
        sta rng8
        lda #4
        sta scprev
        lda #C_DIM
        sta pcol
        lda #<LOG
        sta logp
        lda #>LOG
        sta logp+1
        .if SCRIPT
        lda #<SUMLOG
        sta sump
        lda #>SUMLOG
        sta sump+1
        lda #<SEEDLOG
        sta seedp
        lda #>SEEDLOG
        sta seedp+1
        .endif
        lda #<script
        sta scrp
        lda #>script
        sta scrp+1
        lda #0
        sta TIMEB+19
        rts

; cursor: blinking block at curp (the IRQ blinks it)
cur_off sei
        lda curvis
        beq +
        ldy #0
        lda (curp),y
        eor #$80
        sta (curp),y
+       lda #0
        sta curvis
        sta curon
        cli
        rts
; cur_text: cursor at the text insertion point
cur_text
        jsr cur_off
        lda col
        cmp #40
        bcc +
        lda #39
+       clc
        adc #<(SCREEN+TXT_BOT*40)
        sta curp
        lda #>(SCREEN+TXT_BOT*40)
        adc #0
        sta curp+1
        lda #1
        sta curon
        rts
; cur_in: cursor on the input line after the typed text
cur_in  jsr cur_off
        lda inlen
        clc
        adc #<(SCREEN+INROW*40+2)
        sta curp
        lda #>(SCREEN+INROW*40+2)
        adc #0
        sta curp+1
        lda #1
        sta curon
        rts

; =============================================================================================
; input_line: edit a line on the bottom row. C=0: line in INBUF/inlen. C=1: time to sleep.
input_line
        .if SCRIPT
        jmp script_line
        .endif
        ldx #37
        lda #' '
-       sta SCREEN+INROW*40+2,x
        dex
        bpl -
        lda #0
        sta inlen
        jsr flush_keys
        jsr cur_in
_il     sei
        lda idle
        ldx idle+1
        cli
        cmp #<IDLE_FRAMES
        txa
        sbc #>IDLE_FRAMES
        bcs _doze
        jsr getkey
        beq _il
        cmp #13
        beq _ret
        cmp #8
        beq _del
        cmp #$85                ; F1: sleep now
        beq _doze
        cmp #$88                ; F7: forget everything
        beq _forget
        cmp #32
        bcc _il
        ldx inlen
        cpx #37
        bcs _il
        sta INBUF,x
        pha
        jsr cur_off
        pla
        ldx inlen
        sta SCREEN+INROW*40+2,x
        lda #C_BRIGHT
        sta COLRAM+INROW*40+2,x
        inc inlen
        jsr cur_in
        jmp _il
_del    ldx inlen
        beq _il
        jsr cur_off
        dec inlen
        ldx inlen
        lda #' '
        sta SCREEN+INROW*40+2,x
        jsr cur_in
        jmp _il
_ret    lda inlen
        beq _il
        jsr cur_off
        ldx #37
        lda #' '
-       sta SCREEN+INROW*40+2,x
        dex
        bpl -
        clc
        rts
_doze   jsr cur_off
        sec
        rts
_forget jsr cur_off
        jsr engine_init
        lda #0
        sta namelen
        sta candlen
        sta dreamlen
        lda #C_DIM
        sta pcol
        jsr newline
        #pstr s_forget
        jsr newline
        jmp input_line

; =============================================================================================
; tokenizer: ' ' + the typed line, greedy longest match over the vocabulary (as tools/tok.py)
tokenize
        lda #' '
        sta TXT
        ldy #1
        ldx #0
-       cpx inlen
        beq _tx
        lda INBUF,x
        inx
        cmp #' '
        bne +
        cmp TXT-1,y             ; collapse runs of spaces
        beq -
+       sta TXT,y
        iny
        bne -
_tx     lda TXT-1,y             ; no trailing space
        cmp #' '
        bne +
        cpy #2
        bcc +
        dey
+       sty tlen
        lda #0
        sta tpos
        sta ntoks
_next   lda tpos
        cmp tlen
        bcs _done
        clc
        adc #<TXT
        sta tptr
        lda #>TXT
        adc #0
        sta tptr+1
        lda #0
        sta best
        sta pg
_page   ldx #0
_id     lda pg
        bne _p1
        lda VLEN,x
        sta vlen
        lda VOFL,x
        sta sptr
        lda VOFH,x
        sta sptr+1
        jmp _have
_p1     lda VLEN+256,x
        sta vlen
        lda VOFL+256,x
        sta sptr
        lda VOFH+256,x
        sta sptr+1
_have   lda vlen
        cmp best
        beq _skip
        bcc _skip
        lda tlen                ; room left?
        sec
        sbc tpos
        cmp vlen
        bcc _skip
        ldy #0
        lda vlen                ; specials (<xyz>) never come from typed text
        cmp #3
        bcc +
        lda (sptr),y
        cmp #'<'
        beq _skip
+
-       lda (sptr),y
        cmp (tptr),y
        bne _skip
        iny
        cpy vlen
        bne -
        lda vlen
        sta best
        stx bestid
        lda pg
        sta bestid+1
_skip   inx
        bne _id
        lda pg
        bne +
        inc pg
        jmp _page
+       lda best
        bne +
        inc tpos                ; not in the alphabet: dropped
        jmp _next
+       ldx ntoks
        lda bestid
        sta TOKS,x
        lda bestid+1
        sta TOKS+48,x
        inc ntoks
        lda tpos
        clc
        adc best
        sta tpos
        lda ntoks
        cmp #40
        bcc _next
_done   rts

; find_name: "my name is X", "call me X", "i'm X", "i am X" -> CAND (used once the reply says <name>)
find_name
        lda #0
        sta candlen
        ldx #0                  ; pattern index
_pat    lda pats,x
        beq _none
        stx ucnt
        ldy #0                  ; start position in TXT
_pos    sty tpos
        ldx ucnt
-       lda pats,x
        beq _found
        cmp TXT,y
        bne _nomat
        inx
        iny
        cpy tlen
        bcc -
        lda pats,x              ; ran out of text
        beq _found
_nomat  ldy tpos
        iny
        cpy tlen
        bcc _pos
        ldx ucnt                 ; next pattern
-       lda pats,x
        beq +
        inx
        bne -
+       inx
        jmp _pat
_found  ldx #0                  ; copy the word after the pattern
-       cpy tlen
        beq _fend
        lda TXT,y
        cmp #'a'
        bcc _fend
        cmp #'z'+1
        bcs _fend
        sta CAND,x
        iny
        inx
        cpx #12
        bne -
_fend    stx candlen
_none   rts

pats    .null " my name is "
        .null " call me "
        .null " i'm "
        .null " i am "
        .byte 0

; =============================================================================================
; keyboard buffer (filled by the IRQ)
getkey  ldx ktail
        cpx khead
        beq +
        lda KBUF,x
        inx
        txa
        and #15
        sta ktail
        lda KBUF-1,x            ; (x was incremented) reload the key
        ora #0
        rts
+       lda #0
        rts
key_waiting
        .if SCRIPT
        lda sdone               ; scripted wake-up after the first dream
        rts
        .endif
        lda khead
        cmp ktail
        rts
flush_keys
        sei
        lda khead
        sta ktail
        lda #0
        sta idle
        sta idle+1
        cli
        rts

; =============================================================================================
; UCI (Ultimate command interface): DOS GET_TIME -> TIMEB "yyyy/mm/dd hh:mm:ss", TIMEB+19 = 1
uci_time
        lda #0
        sta TIMEB+19
        lda $df1d
        cmp #$c9
        bne _no
        lda #2
        sta $df1c
        lda #8
        sta $df1c
        lda #$01                ; target: DOS 1
        sta $df1d
        lda #$26                ; DOS_CMD_GET_TIME
        sta $df1d
        lda #1
        sta $df1c
        ldx #0
        ldy #0
-       lda $df1c
        and #$30
        cmp #$20
        bcs _rd
        inx
        bne -
        iny
        bne -
        rts
_rd     ldy #0
-       lda $df1c
        bpl _st
        lda $df1e
        cpy #19
        bcs -
        sta TIMEB,y
        iny
        bne -
_st     lda $df1c
        and #$40
        beq +
        lda $df1f
        jmp _st
+       lda #2
        sta $df1c
        cpy #19
        bne _no
        lda #1
        sta TIMEB+19
_no     rts

; seed_rng: mix the clock, the raster and the frame counter into the xorshift state
seed_rng
        .if SCRIPT
        lda #<12345
        sta seed
        lda #>12345
        sta seed+1
        lda #0
        sta seed+2
        sta seed+3
        rts
        .endif
        lda $d012
        eor frame
        sta seed
        lda $dc04
        eor frame+1
        sta seed+1
        lda #$a5
        sta seed+2
        lda #$3c
        sta seed+3
        ldx #18
-       lda TIMEB,x
        eor seed+2
        asl
        adc seed+3
        sta seed+3
        lda seed+2
        rol
        eor TIMEB,x
        sta seed+2
        dex
        bpl -
        lda seed
        ora seed+1
        ora seed+2
        ora seed+3
        bne +
        inc seed
+       rts

; =============================================================================================
; IRQ: 50 Hz at raster line 250 - keyboard, cursor, brainwave, sound, flash
init_irq
        lda #$7f
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #<irq
        sta $fffe
        lda #>irq
        sta $ffff
        lda #<nmi
        sta $fffa
        lda #>nmi
        sta $fffb
        lda #250
        sta $d012
        lda $d011
        and #$7f
        sta $d011
        lda #1
        sta $d01a
        lda #$ff
        sta $d019
        rts
nmi     rti

irq     pha
        txa
        pha
        tya
        pha
        lda #$ff
        sta $d019
        inc frame
        bne +
        inc frame+1
+       inc idle
        bne +
        inc idle+1
+       lda rng8                ; galois lfsr
        asl
        bcc +
        eor #$1d
+       sta rng8
        jsr keyscan
        jsr blink
        jsr scope
        jsr sound
        jsr flash
.if CAPTURE
        jsr capmir
.endif
        pla
        tay
        pla
        tax
        pla
        rti

.if CAPTURE
; capmir: copy one eighth of colour RAM per frame into RAM, where the REST API can read it
capmir  lda capb
        and #7                  ; capb is never initialised: keep it in range
        tax
        lda cap_lo,x
        sta _s+1
        sta _d+1
        lda cap_hs,x
        sta _s+2
        lda cap_hd,x
        sta _d+2
        ldy #124
_s      lda COLRAM,y
_d      sta CAPMIR,y
        dey
        bpl _s
        inx
        txa
        and #7
        sta capb
        lda $d020
        sta CAPMIR+$3f0
        lda $d021
        sta CAPMIR+$3f1
        rts
cap_lo  .byte <(range(8)*125)
cap_hs  .byte >(COLRAM+range(8)*125)
cap_hd  .byte >(CAPMIR+range(8)*125)
.endif

blink   lda curon
        beq +
        lda frame
        and #15
        bne +
        ldy #0
        lda (curp),y
        eor #$80
        sta (curp),y
        lda curvis
        eor #1
        sta curvis
+       rts

flash   lda flashc
        beq +
        dec flashc
        ldx flashc
        lda flash_tab,x
        sta $d020
        sta $d021
+       rts
flash_tab .byte 0, 0, 5, 0, 5, 13, 5, 13, 13, 5, 13, 13, 13, 13

; keyscan: first pressed key (not shift) with repeat -> KBUF
; rdkeys: select columns (A) and read the rows. Every CIA read waits for the 1 MHz bus, so the
; dummy reads give the lines 5 us to settle; without them a key of the previous column can ghost
; into this one at 48 MHz (right shift would read as F1).
rdkeys  .macro
        sta $dc00
        bit $dc01
        bit $dc01
        bit $dc01
        bit $dc01
        lda $dc01
        .endm
keyscan lda #$ff                ; lines held with no column selected belong to joystick 1
        #rdkeys
        sta joym
        lda #%11111101
        #rdkeys
        and #$80
        eor #$80
        sta shiftf
        lda #%10111111
        #rdkeys
        and #$10
        eor #$10
        ora shiftf
        sta shiftf
        ldx #0
-       lda colsel,x
        #rdkeys
        eor #$ff
        and colmask,x
        and joym
        bne _found
        inx
        cpx #8
        bne -
        lda #$ff
        sta lastkey
        sta $dc00
        rts
_found  ldy #0
-       lsr
        bcs +
        iny
        bne -
+       sty itmp
        txa
        asl
        asl
        asl
        ora itmp
        cmp lastkey
        beq _rep
        sta lastkey
        ldy #25
        sty krep
        jmp _emit
_rep    dec krep
        bne _out
        ldy #3
        sty krep
_emit   tax
        lda shiftf
        beq +
        lda keytab_s,x
        jmp ++
+       lda keytab,x
+       beq _out
        cmp #$86
        beq _mute
        ldx khead
        sta KBUF,x
        inx
        txa
        and #15
        cmp ktail
        beq _out                ; full
        sta khead
        lda #0
        sta idle
        sta idle+1
        lda frame               ; a little entropy from the user's timing
        eor seed+3
        sta seed+3
_out    lda #$ff
        sta $dc00
        rts
_mute   lda krep                ; F3: once per key press, no repeat
        cmp #25
        bne _out
        lda mutef
        eor #1
        sta mutef
        beq +
        lda #$80                ; fall silent at once
        sta $d412
        bne ++
+       lda #249                ; breathe in at once
        sta breathc
+       ldx #3                  ; show it at the right end of the dotted line
-       lda s_mute,x
        ldy mutef
        bne +
        lda #2
+       sta SCREEN+23*40+36,x
        dex
        bpl -
        bmi _out
s_mute  .text "mute"
colsel  .byte $fe, $fd, $fb, $f7, $ef, $df, $bf, $7f
colmask .byte $ff, $7f, $ff, $ff, $ff, $ff, $ef, $ff
; matrix: col0 del ret rt f7 f1 f3 f5 dn / col1 3 w a 4 z s e ls / col2 5 r d 6 c f t x /
; col3 7 y g 8 b h u v / col4 9 i j 0 m k o n / col5 + p l - . : @ , / col6 £ * ; home rs = ^ / /
; col7 1 <- ctrl 2 space c= q stop
keytab  .byte 8, 13, 0, $88, $85, $86, 0, 0
        .text "3wa4zse", 0
        .text "5rd6cftx"
        .text "7yg8bhuv"
        .text "9ij0mkon"
        .text "+pl-.:", 0, ","
        .byte 0
        .text "*", 0, 0, 0, "=", 0, "/"
        .text "1", 0, 0, "2 ", 0, "q", 0
keytab_s .byte 8, 13, 0, $88, $85, $86, 0, 0
        .byte 0
        .text "wa", 0, "zse", 0
        .byte 0
        .text "rd", 0, "cftx"
        .text "'yg", 0, "bhuv"
        .byte 0
        .text "ij0mkon"
        .text "+pl->", 0, 0, "<"
        .byte 0
        .text "*", 0, 0, 0, "=", 0, "?"
        .text "!", 0, 0, 34, " ", 0, "q", 0
        .cerror keytab_s - keytab != 64 || * - keytab_s != 64, "keyboard table length"

; ---------------------------------------------------------------- brainwave oscilloscope
; a 320x8 pixel strip made of 40 characters, scrolled one pixel per frame
scope   ldx scmode
        lda scph
        clc
        adc sc_speed,x
        sta scph
        tay
        lda sine,y
        ldy sc_shift,x
        beq _flat
-       cmp #$80                ; arithmetic shift right
        ror
        dey
        bne -
        clc
        adc #4
        sta itmp
        lda burst
        beq +
        dec burst
        lda #3                  ; (no BIT-skip here: the next instruction has three bytes)
        bne _nz
+       lda sc_noise,x
_nz     and rng8
        clc
        adc itmp
        sec
        sbc #1
        bpl +
        lda #0
+       cmp #8
        bcc +
        lda #7
+       jmp _plot
_flat   lda #4
_plot   tay                     ; new y in Y, previous in scprev: light every row between them
        ldx scprev
        sty scprev
        stx itmp
        cpy itmp
        bcs +
        tya
        ldy itmp
        tax                     ; X = low, Y = high
+       lda #0
        sta ncol
-       lda rowbit,x
        ora ncol
        sta ncol
        cpx scprev+0            ; (harmless) keep going up to the higher one
        inx
        stx itmp
        dey
        bmi +
        cpy itmp
        bcs -
        cpx itmp                ; dummy
+       jmp scope_shift
rowbit  .byte 1, 2, 4, 8, 16, 32, 64, 128
sc_speed .byte 9, 23, 2, 0
sc_shift .byte 7, 5, 5, 0
sc_noise .byte 1, 3, 0, 0

; scope_shift: rotate every pixel row of the strip left; bit r of ncol enters row r at the right
scope_shift
        .for r := 0, r < 8, r += 1
        lsr ncol
        .for i := 39, i >= 0, i -= 1
        rol CHARSET + 8*((i < 32) ? 224 + i : 128 + i - 32) + r
        .endfor
        .endfor
        rts

; ---------------------------------------------------------------- sound
init_sid
        ldx #$18
        lda #0
-       sta $d400,x
        dex
        bpl -
        lda #$0f
        sta $d418
        ; fall through
snd_awake
        lda #$00                ; voice 3: silent while awake
        sta $d413
        lda #$00
        sta $d414
        lda #$00
        sta $d417
        lda #$0f
        sta $d418
        lda #$30
        sta $d40f
        rts
snd_dream
        lda #$a9                ; voice 3: slow filtered noise = breathing
        sta $d413
        lda #$09
        sta $d414
        lda #$f4                ; filter voice 3, resonance f
        sta $d417
        lda #$1f                ; low pass, volume 15
        sta $d418
        lda #$08
        sta $d416
        lda #$10
        sta $d40f
        rts

sound   lda scmode              ; breathing while dreaming (no typing clicks)
        cmp #2
        bne _nb
        lda mutef
        bne _nb
        inc breathc
        lda breathc
        cmp #70
        bne +
        lda #$80
        sta $d412
+       lda breathc
        cmp #250
        bcc _nb
        lda #0
        sta breathc
        lda #$81
        sta $d412
_nb     lda beepc
        beq _nbeep
        cmp #12
        bne +
        lda #$00
        sta $d405
        lda #$f0
        sta $d406
        lda #$00
        sta $d402
        lda #$08
        sta $d403
        lda #$00
        sta $d400
        lda #$48
        sta $d401
        lda #$41
        sta $d404
+       dec beepc
        bne _nbeep
        lda #$40
        sta $d404
_nbeep  lda tunec               ; melody on voice 1, bass on voice 2
        beq _nt
        dec tunec
        bne _nt
        ldx tunep
        lda tune,x
        cmp #255
        beq _tend
        cmp #254
        beq _trest
        tay
        lda notel,y
        sta $d400
        lda noteh,y
        sta $d401
        lda #$09
        sta $d405
        lda #$a4
        sta $d406
        lda #$10
        sta $d404
        lda #$11
        sta $d404
        jmp +
_trest  lda #$10
        sta $d404
+       lda tune+1,x
        sta tunec
        inx
        inx
        stx tunep
        jmp _nt
_tend   lda #$10
        sta $d404
        lda #0
        sta tunec
_nt     lda bassc
        beq _nbs
        dec bassc
        bne _nbs
        ldx bassp
        lda bass,x
        cmp #255
        beq _bend
        tay
        lda notel,y
        sta $d407
        lda noteh,y
        sta $d408
        lda #$0a
        sta $d40c
        lda #$86
        sta $d40d
        lda #$20
        sta $d40b
        lda #$21
        sta $d40b
        lda bass+1,x
        sta bassc
        inx
        inx
        stx bassp
        rts
_bend   lda #$20
        sta $d40b
        lda #0
        sta bassc
_nbs    rts

; =============================================================================================
; scripted session (SCRIPT=1): lines to type, $01 = fall asleep (wake after one dream), 0 = end
        .if SCRIPT
script_line
        ldy #0
        lda (scrp),y
        bne +
        jmp script_end
+       cmp #1
        bne +
        inc scrp
        bne *+4
        inc scrp+1
        sec
        rts
+       ldx #0
-       lda (scrp),y
        beq +
        sta INBUF,x
        inx
        iny
        bne -
+       stx inlen
        iny
        tya
        clc
        adc scrp
        sta scrp
        bcc +
        inc scrp+1
+       clc
        rts
script_end
        lda #$aa
        sta $cff4
done    jmp done
log_feed
        lda tok
        ldx tok+1
        jmp log_put
log_sample
        ldy #3
-       lda seed,y
        sta (seedp),y
        dey
        bpl -
        lda seedp
        clc
        adc #4
        sta seedp
        bcc +
        inc seedp+1
+       lda kT                  ; $8000 | K << 9 | id
        asl
        ora res+1
        ora #$80
        tax
        lda res
log_put ldy #0
        sta (logp),y
        iny
        txa
        sta (logp),y
        lda #$ff                ; end marker
        iny
        sta (logp),y
        iny
        sta (logp),y
        lda logp
        clc
        adc #2
        sta logp
        bcc +
        inc logp+1
+       rts
log_sum lda #0                  ; s = rol16(s) + h[i] over the 256 units -> second log at SUMLOG
        sta sum
        sta sum+1
        tax
-       asl sum
        rol sum+1
        lda sum
        adc HL,x
        sta sum
        lda sum+1
        adc HH,x
        sta sum+1
        inx
        bne -
        ldy #0
        lda sum
        sta (sump),y
        iny
        lda sum+1
        sta (sump),y
        lda sump
        clc
        adc #2
        sta sump
        bcc +
        inc sump+1
+       rts
script  .null "hello"
        .null "my name is alex"
        .null "what is my name?"
        .null "what time is it"
        .null "tell me a joke"
        .byte 1
        .null "what did you dream"
        .null "sing me a song"
        .byte 0
        .else
script  = 0
        .endif

; =============================================================================================
; text
s_header .text " DREAM STATE // GRU256 INT8 //          "
st_base
st_boot  .text "BOOTING "
st_awake .text "AWAKE   "
st_think .text "THINKING"
st_dream .text "DREAMING"
st_waking .text "WAKING  "
s_magic  .text "DRMSTATE"
s_boot1  .null "DREAM STATE ", VERSION
s_boot2  .null "neural resident for the c64 ultimate"
s_ai     .null "created by AI: code, model and words"
s_cpu    .null "cpu    6510 @ "
s_mhz    .null " mhz "
s_slow   .null "slow"
s_noturbo .null "no turbo here, so i think very slowly. (ultimate 64: set turbo control to u64 turbo registers.)"
s_reu    .null "reu    "
s_mb     .null " mb "
s_noreu  .null "no ram expansion. i need one to dream."
s_weights .null "cortex 729k weights, 8 bit "
s_cortex .null "gru    256 cells, 196608 synapses "
s_vocab  .null "lexicon 512 word pieces "
s_keys   .null "keys   f1 sleep  f3 breath  f7 forget"
s_ok     .null "ok"
s_wake   .null "waking up..."
s_nomodel .null "no model in the reu. boot from the dream state disk."
s_forget .null "memory cleared. who are you?"
s_mbl    .null " mb"
s_stranger .null "stranger"
s_sheep  .null " of electric sheep"
s_dots   .null "..."
s_unknown .null " unknown o'clock"

        .include "engine.asm"
        .include "tables.inc"
        .cerror * > $4000, "runtime code reaches into the product tables: ", *

; =============================================================================================
; init-only: the font, copied to $e000 before the model tables overwrite this area
init_font
        ldx #0
-       lda font,x
        sta CHARSET,x
        eor #$ff
        sta CHARSET+$400,x
        lda font+$100,x
        sta CHARSET+$100,x
        eor #$ff
        sta CHARSET+$500,x
        lda font+$200,x
        sta CHARSET+$200,x
        eor #$ff
        sta CHARSET+$600,x
        lda font+$300,x
        sta CHARSET+$300,x
        eor #$ff
        sta CHARSET+$700,x
        inx
        bne -
        lda #0                  ; brainwave strip chars: 224-255 and 128-135
-       sta CHARSET+224*8,x
        inx
        bne -
        ldx #63
-       sta CHARSET+128*8,x
        dex
        bpl -
        rts
font    .binary "font.bin"
