; =============================================================================================
;  DREAM STATE, 16 MB version - twenty one small 8-bit language models in the 16 MB REU of a
;  C64 Ultimate. A network picker chooses who answers each line, a spelling help mends typing
;  mistakes first, and a diary in the REU keeps what was said and dreamt.
;
;  Needs: a 16 MB REU holding dream-state-16mb.reu at address 0 (load it from the Ultimate
;  menu), a 6510 in turbo mode (U64: "U64 Turbo Registers", 48 MHz; $D031 is set here).
;  Memory: code $0801-$3fff and $e800-$fff9, shared tables $4000-$8dff, the network in use
;  $8e00-$afff, work arrays $b000-$bfff, screen $c000, buffers $c400-$c7ff, sheep $cf00,
;  charset $e000. The engine (../src/engine.asm) is the one of the 1 MB version.
; =============================================================================================
        .include "model16.inc"
        .include "version16.inc"        ; VERSION = "2027.2.0.x", written by 16mb/build16.py
        .weak
SCRIPT  = 0                     ; automated tests (VICE): 1 = scripted session, logged in the REU
        .endweak
BIG     = 1                     ; engine: the REU rows of the network in use start at pX/pU/pCW/pWW

SCREEN  = $c000
COLRAM  = $d800
CHARSET = $e000
TXT_TOP = 2
TXT_BOT = 22
INROW   = 24
OKCOL   = 35
C_BRIGHT = 13
C_DIM   = 5
TURBO_WAIT = SCRIPT ? 1 : 200   ; frames to wait for the turbo (it engages ~3 s after a reset)
IDLE_FRAMES = 50*45             ; doze off after 45 s without a key
MAX_REPLY = 60
MAX_DREAM = 90
CAP     = 46                    ; longest line after normalizing (TXT holds ' ' + 46)
DREAMMAX = 120                  ; longest dream kept in the diary
SCRIPT_DREAMS = 6               ; SCRIPT: dreams before the scripted wake-up
SCRIPT_HEAR = 2                 ; SCRIPT: the dream that hears a whispered word
SHEEP_Y = 216                   ; sprite y that puts the hooves on the dotted line
SPR0    = ($cf00 - SCREEN) / 64 ; sprite block of the first sheep frame

; diary facts: a 256-byte block in RAM, written to FACTS_REU after every change
F_SIG   = 0                     ; 8  "DIARY16!"
F_LINES = 8                     ; 2  lines typed, ever
F_DREAMS = 10                   ; 2  dreams kept, ever
F_SHEEP = 12                    ; 2  sheep counted
F_NTOP  = 14                    ; 1  topics remembered (0-4)
F_TOP   = 15                    ; 4  the last day networks (not self), newest first
F_NAME  = 20                    ; 16 length + the user's name
F_LIKE  = 36                    ; 24 length + something the user likes
F_HOME  = 60                    ; 24 length + where the user lives
F_NWORD = 84                    ; 1  day words kept (0-8): names and things the user typed, for <word> in dreams
F_WPOS  = 85                    ; 1  where the next day word goes (0-7)
F_WORDS = 86                    ; 128 the day words: 8 x (length + 15 letters)
NDAYW   = 8
F_MOOD  = 214                   ; 1  mood of the day, -4 (scary talk) .. 4 (happy talk); 0 after waking
F_PLACE = 215                   ; 1  the story of the night: a place (0-31)
F_WHO   = 216                   ; 1  and somebody (0-31)

; ---------------------------------------------------------------- zero page (UI $50-$9f)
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
candlen = $63                   ; name candidate (CAND)
cutn    = $64                   ; print_cut: most characters
sptr    = $65                   ; 2
tptr    = $67                   ; 2
pg      = $69
vlen    = $6a
reusz   = $6b
dreamlen = $6c
maxtok  = $6d
logp    = $6e                   ; 2 script: entries in the log
ucnt    = $70
sdone   = $71                   ; script: dreams finished while asleep
scrp    = $72                   ; 2 script pointer
sum     = $74                   ; 2 script: state checksum
sump    = $76                   ; 2 script: entries in the checksum log
seedp   = $78                   ; 2 script: entries in the seed log
okp     = $7a                   ; 2 status word at the end of a boot line
mhz     = $7c                   ; measured CPU speed
mhzw    = $7d
curnet  = $7e                   ; network in RAM ($ff: none)
daynet  = $7f                   ; the day network that talked last
nw      = $80                   ; words in TXT
wk      = $81                   ; word index
hsh     = $82                   ; 2 hash 1
hs2     = $84                   ; 2 hash 2 (the check)
bestw   = $86                   ; 2 best word of the spelling help
spos    = $88                   ; letter left out
rt      = $8c                   ; 2 temp
rt2     = $8e                   ; 2 temp
wp      = $90                   ; 2 word pointer
wl      = $92                   ; word length
wl2     = $93
tn      = $94                   ; length of TXTN
pcls    = $95                   ; normalize: class of the last character
rt3     = $96
pp      = $97                   ; 2 pattern list
cutd    = $99                   ; print_cut: 1 = dream (cut at a space, then "...")
shx     = $9a                   ; 2 IRQ: sheep x (0 = no sheep)
shwait  = $9c                   ; 2 IRQ: frames until the next sheep
shon    = $9e                   ; IRQ: a sheep is on its way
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
mutef   = $bc                   ; 1 = no breathing sound while asleep (F3)
joym    = $bd
netf    = $be                   ; 1 = no network name on the dotted line (F5)
; buffers
INBUF   = $0200                 ; 40
TXT     = $0228                 ; 48 ' ' + the line as the networks read it
TOKS    = $0260                 ; 2 x 48 (lo at TOKS, hi at TOKS+48)
CAND    = $0350                 ; 16 name candidate
KBUF    = $0360                 ; 16
TIMEB   = $0370                 ; 32
DREAMW  = $c400                 ; 128 dream being captured
DLENB   = $c47f                 ; its length, in front of DREAMB (diary entries are length + text)
DREAMB  = $c480                 ; 128 last dream
FACTS   = $c500                 ; 256 diary facts
LINEB   = $c600                 ; 128 a line or a dream from the diary
TXTN    = $c680                 ; 64 spelled line being built
WST     = $c6c0                 ; 32 word starts in TXT
WLN     = $c6e0                 ; 32 word lengths
PROT    = $c700                 ; 32 1 = keep the word as typed (names, places)
SPB     = $c720                 ; 32 spelling bucket
RRB     = $c740                 ; 32 picker row
ACCL    = $c760                 ; 32 picker sums
ACCH    = $c780                 ; 32
DBUF    = $c7a0                 ; 16 word with a letter left out
WBUF    = $c7b0                 ; 16 dictionary word: length, letters
LOGB    = $c7f0                 ; 8 script: log scratch
ZERO    = $c7f8                 ; 1 always 0: wipes the REU
FNAMEL  = FACTS+F_NAME
NIGHTSCR = $c800                ; F7 night mode: a second screen with one line of thoughts and the brainwave
QCH     = $cc00                 ; 256 typewriter queue: characters (13 = new line)
QCOL    = $cd00                 ; 256 and their colours
FAVB    = $ce80                 ; 128 the favourite dream of this night
HEARB   = $ce60                 ; 16 the word whispered while asleep (length + letters)
UCIB    = $ce40                 ; 32 UCI command
V       = $ce00                 ; variables:
slowf   = V+0                   ; 1 = text goes through the typewriter queue
qhead   = V+1
qtail   = V+2
qrate   = V+3                   ; most characters the IRQ types per frame (0 = by the queue length)
nightf  = V+4                   ; 1 = night mode (F7)
hearf   = V+5                   ; 1 = a word was whispered: the next dream hears it
hearon  = V+6                   ; 1 = this dream hears it (<word> prints it)
slines  = V+7                   ; lines typed since the start
favlen  = V+8
ndream  = V+9                   ; dreams kept this night
sheep0  = V+10                  ; 2 sheep at falling asleep
sleept  = V+12                  ; 6 hh:mm and 1 if the clock was read
ucis    = V+18                  ; 2 first two characters of the UCI status ("00" = ok)
usbdir  = V+20                  ; $ff: not known yet, $fe: no place for the diary file, else the index
filest  = V+21                  ; what happened to the diary file: 0 none, 1 loaded, 2 saved, 3 failed
gframes = V+22                  ; 2 frames of the last answer
gtoks   = V+24                  ; word pieces of the last answer
ucilen  = V+25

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
        jsr init_high           ; font, code for $e800 and the sheep live above $4000 in the file
        jsr init_vars
        jsr init_screen
        jsr init_sid
        jsr init_irq
        lda #$1b
        sta $d011
        cli
        jsr boot
mainloop
        jsr input_line
        bcs _sleep
        jsr chat
        lda sleepf
        beq mainloop
_sleep  jsr dream_mode
        jmp mainloop

sigbytes .byte $44, $52, $4d, $21          ; "DRM!" at $CFF0: the dev tools know it is us
done    jmp done                ; the end of a scripted session (low: VICE stops here, and the
                                ; KERNAL never runs at this address during its boot)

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

; boot: check the REU and the image, load the shared tables and the diary, tell the world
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
        lda rng8                ; a dry remark
        and #7
        tay
        lda dry_l,y
        ldx dry_h,y
        jsr print_str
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
+       cmp #16
        bcs +
        lda #<s_small
        ldx #>s_small
        jsr st_line
        #pstr s_need16
        jmp halt
+       jsr ok_line
        ; the image: "DRMST16M" and the image version at REU $000000
        lda #<W
        sta rg_c64
        lda #>W
        sta rg_c64+1
        lda #0
        sta rg_reu
        sta rg_reu+1
        sta rg_reu+2
        sta rg_len+1
        lda #32
        sta rg_len
        jsr reu_get
        ldx #s_magic_end-s_magic-1
-       lda W,x
        cmp s_magic,x
        bne _nomodel
        dex
        bpl -
        lda #<SHARED_RAM        ; the tables all networks share
        sta rg_c64
        lda #>SHARED_RAM
        sta rg_c64+1
        lda #<SHARED_REU
        sta rg_reu
        lda #>SHARED_REU
        sta rg_reu+1
        lda #SHARED_REU >> 16
        sta rg_reu+2
        lda #<SHARED_LEN
        sta rg_len
        lda #>SHARED_LEN
        sta rg_len+1
        jsr reu_get
        #pstr s_weights
        jsr ok_line
        #pstr s_lex
        lda #<NWORDS
        ldx #>NWORDS
        jsr print_dec16
        #pstr s_lex2
        jsr ok_line
        jsr facts_load
        jsr diary_file          ; an empty diary: load the diary file from the USB stick
        jsr last_dream
        #pstr s_diary
        lda FACTS+F_LINES
        ldx FACTS+F_LINES+1
        jsr print_dec16
        #pstr s_lines
        lda FACTS+F_DREAMS
        ldx FACTS+F_DREAMS+1
        jsr print_dec16
        #pstr s_dreams
        jsr ok_line
        #pstr s_dfile
        ldy filest
        lda fs_l,y
        ldx fs_hi,y
        jsr st_line
        jsr states_clear
        lda #0
        sta daynet
        jsr switch_net
        jsr uci_time
        jsr seed_rng
        lda mhz
        cmp #8
        bcs +
        jsr newline
        #pstr s_noturbo
        jsr newline
+       jsr newline
        jsr greet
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
; chat: read the line (normalize, spell, pick a network), echo it, feed it, print the reply
chat    jsr cur_off
        lda #C_DIM
        sta pcol
        jsr newline
        jsr normalize
        lda nw
        bne +
        rts                     ; nothing readable in it
+
        .if SCRIPT
        lda #<$6000
        ldx #>$6000
        jsr log_put
        .endif
        inc slines
        jsr facts_find          ; a name or a home in it: remember, and keep those words as typed
        jsr name_keep           ; the name in the diary stays as it is, wherever it stands
        jsr spell_line
        jsr find_like
        jsr day_words           ; names and things in it: words for the dreams
        lda #4                  ; prompt glyph, then the line as the networks read it
        jsr print_char
        ldx #0
-       cpx tlen
        beq +
        lda TXT,x
        stx ucnt
        jsr print_char
        ldx ucnt
        inx
        bne -
+       jsr newline
        jsr diary_line
        jsr route               ; A = network, or NDAY: stay with the one before
        cmp #NDAY
        bcc +
        lda daynet
+       jsr use_day
        jsr tok_txt
        ldx #st_think-st_base
        jsr set_state
        lda #1
        sta scmode
        ldx #K_U
        jsr feed_k
        jsr feed_toks
        jsr feed_tod
        ldx #K_C
        jsr feed_k
        lda #C_BRIGHT
        sta pcol
        ; fall through
; reply: generate the answer of the network in use
reply   ldx curnet
        lda NET_K,x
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
        jmp log_sum             ; checksum of the new hidden state for check16.py
        .endif
        jmp step
; feed_k: feed special number X (K_E, K_U ...) of the network in use
feed_k  txa
        asl
        tay
        lda SPID,y
        ldx SPID+1,y
        jmp feed
feed_toks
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
+       rts

; use_day: A = day network -> in use, and a topic for the diary (self is none)
use_day sta daynet
        jsr switch_net
        lda daynet
        beq _r
        cmp FACTS+F_TOP
        beq _r
        ldx #2
-       lda FACTS+F_TOP,x
        sta FACTS+F_TOP+1,x
        dex
        bpl -
        lda daynet
        sta FACTS+F_TOP
        lda FACTS+F_NTOP
        cmp #4
        bcs +
        inc FACTS+F_NTOP
+       jmp facts_save
_r      rts

; =============================================================================================
; dream_mode: talk in the sleep until a key is pressed, then wake up
dream_mode
        jsr cur_off
        ldx #st_dream-st_base
        jsr set_state
        lda #2
        sta scmode
        jsr snd_dream
        jsr q_flush
        jsr dim_text
        lda #0
        sta sdone
        jsr fall_asleep         ; the story of the night, the time, the diary file
_dl     lda #C_DIM
        sta pcol
        jsr newline             ; a dream line starts with its first word, nothing before it
        jsr xorshift            ; the night network of this dream, by chance and the mood of the day
        lda FACTS+F_MOOD        ; (check16.py draws the same)
        clc
        adc #4
        lsr
        asl
        asl
        asl
        asl
        sta rt
        lda seed+3
        and #15
        ora rt
        tax
        lda night,x             ; drift, glitch, verse or echo (the table comes from mk16.NIGHT_DRAW)
        pha
        sec
        sbc #NDAY-2             ; and its brainwave: 2 drift, 3 glitch, 4 verse, 5 echo
        sta scmode
        pla
        jsr switch_net
        .if SCRIPT
        lda sdone
        cmp #SCRIPT_HEAR
        bne +
        ldx #s_lighth_end-s_lighth-1
-       lda s_lighth,x
        sta HEARB,x
        dex
        bpl -
        stx hearf
+
        .endif
        ldx #K_D
        jsr feed_k
        lda hearf               ; a whispered word: this dream hears it
        sta hearon
        beq +
        ldx #K_HEAR
        jsr feed_k
        lda #0
        sta hearf
+       ldx curnet
        lda NET_K,x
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
        sta hearon
        jsr commit_dream
        plp
        bcs _woke_mid
        inc sdone
        ldx #200                ; pause between dreams: RETURN on an empty line or F1 wakes
-       stx rt3
        jsr dream_key
        bcs _woke
        lda frame
-       cmp frame
        beq -
        ldx rt3
        dex
        bne --
        jmp _dl
_woke_mid
        ldx #K_E
        jsr feed_k
_woke   jsr q_dump
        jsr flush_keys
        jsr clear_in
        lda #0
        sta FACTS+F_MOOD        ; a new day
        jsr snd_awake
        ; fall through
; wake_up: self is asked "wake up" (or what it dreamt) and answers
wake_up ldx #st_waking-st_base
        jsr set_state
        lda #1
        sta scmode
        lda #C_BRIGHT
        sta pcol
        jsr newline
        lda #0
        sta daynet
        jsr switch_net
        ldx #0
        lda seed
        and #1
        beq +
        ldx #s_wq2-s_wq1
+       ldy #0
-       lda s_wq1,x
        beq +
        sta TXT,y
        inx
        iny
        bne -
+       sty tlen
        jsr tok_txt
        ldx #K_U
        jsr feed_k
        jsr feed_toks
        jsr feed_tod
        ldx #K_C
        jsr feed_k
        jsr reply
        jmp wake_report
s_wq1   .null " wake up"
s_wq2   .null " what did you dream"

commit_dream
        lda dlen
        cmp #12
        bcc +
        inc ndream
        cmp favlen              ; the longest dream of the night is the favourite
        bcc _nf
        sta favlen
        tax
-       lda DREAMW-1,x
        sta FAVB-1,x
        dex
        bne -
        lda dlen
_nf     sta dreamlen
        sta DLENB
        tax
-       lda DREAMW-1,x
        sta DREAMB-1,x
        dex
        bne -
        jmp diary_dream
+       rts

; =============================================================================================
; gen_text: sample and print until <e>. mode 0 = reply, 1 = dream (a key interrupts: C=1)
gen_text
        lda #1
        sta slowf
        lda frame
        sta gframes
        lda frame+1
        sta gframes+1
        jsr gen_body
        php
        lda #0
        sta slowf
        lda ntok
        sta gtoks
        lda frame
        sec
        sbc gframes
        sta gframes
        lda frame+1
        sbc gframes+1
        sta gframes+1
        plp
        rts
gen_body
        lda #0
        sta ntok
        sta sleepf
gt_gl   jsr cur_gen
        jsr next_token
        .if SCRIPT
        jsr log_sample
        .endif
        jsr spec_index          ; X = which special (K_...), $ff = a word piece
        inx
        bne gt_sp
        jsr cur_off
        jsr print_tok
        jmp gt_fed
gt_sp   dex
        cpx #K_TIME
        bcc +
        stx rt3
        jsr cur_off
        ldx rt3
+       lda spec_jl,x
        sta _j+1
        lda spec_jh,x
        sta _j+2
_j      jmp $ffff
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
gt_word   jsr print_word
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
        jmp gt_fed
gt_like   jsr print_like
        jmp gt_fed
gt_home   jsr print_home
        jmp gt_fed
gt_said   jsr print_said
        jmp gt_fed
gt_topics jsr print_topics
        jmp gt_fed
gt_old    jsr print_olddream
        jmp gt_fed
gt_lines  ldx #F_LINES
        .byte $2c
gt_dreams ldx #F_DREAMS
        .byte $2c
gt_sheep  ldx #F_SHEEP
        lda #' '
        stx rt3
        jsr print_char
        ldx rt3
        lda FACTS,x
        pha
        lda FACTS+1,x
        tax
        pla
        jsr print_dec16
        jmp gt_fed
gt_br     jsr newline
        jmp gt_fed
gt_place  lda FACTS+F_PLACE
        ldx #>(STORY_REU & $ffff)
        bne gt_story
gt_who    lda FACTS+F_WHO
        ldx #>((STORY_REU + $400) & $ffff)
gt_story  jsr story_print
gt_tod
gt_hear
gt_fed    lda res
        ldx res+1
        jsr feed
        lda mode
        beq +
        lda #12                 ; a burst on the brainwave for every dreamt word
        sta burst
        jsr dream_key
        bcc +
        rts
+       inc ntok
        lda ntok
        cmp maxtok
        bcc gt_gl
gt_stop ldx #K_E                ; end the turn properly
        jsr feed_k
        clc
        rts
spec_tab = [gt_stop, gt_stop, gt_stop, gt_stop, gt_stop, gt_time, gt_mhz, gt_reu, gt_name, gt_dreamt, gt_beep, gt_sing, gt_sleepf, gt_flash, gt_like, gt_home, gt_said, gt_topics, gt_old, gt_lines, gt_dreams, gt_sheep, gt_br, gt_word, gt_tod, gt_tod, gt_tod, gt_tod, gt_place, gt_who, gt_hear]
spec_jl .byte <spec_tab
spec_jh .byte >spec_tab
        .cerror len(spec_tab) != NSPEC || K_TIME != 5 || K_LIKE != 14 || K_BR != 22 || K_WORD != 23 || K_MORN != 24 || K_PLACE != 28 || K_HEAR != 30, "specials out of order"

; spec_index: X = the special that 'res' is in the network in use (K_...), or $ff
spec_index
        ldy #2*(NSPEC-1)
        ldx #NSPEC-1
-       lda SPID,y
        cmp res
        bne +
        lda SPID+1,y
        cmp res+1
        beq ++
+       dey
        dey
        dex
        bpl -
+       rts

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
; While slowf is set the characters go into the typewriter queue and the IRQ types them.
print_char
        jsr capture
        ldx slowf
        bne q_put
        pha
        jsr q_flush
        pla
scr_char
        cmp #13
        bne +
        jmp newline_now
+       cmp #' '
        bne _ns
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
        rts
capture ldx capt
        beq _rts2
        ldx dlen
        cpx #DREAMMAX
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

newline lda slowf
        beq +
        lda #13
        jmp q_put
+       jsr q_flush
newline_now
        lda col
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

; print_dec16: A/X = 0..65535 in decimal
print_dec16
        sta rt
        stx rt+1
        lda #0
        sta rt2                 ; not 0 once a digit is out
        lda #3
        sta rt2+1               ; 10000, 1000, 100, 10
_pd     lda #0
        sta rt3
-       ldx rt2+1
        lda rt
        sec
        sbc p10l,x
        tay
        lda rt+1
        sbc p10h,x
        bcc +
        sta rt+1
        sty rt
        inc rt3
        bne -
+       lda rt3
        ora rt2
        beq _nx
        sta rt2
        lda rt3
        ora #'0'
        jsr print_char
_nx     dec rt2+1
        bpl _pd
        lda rt
        ora #'0'
        jmp print_char
p10l    .byte <10, <100, <1000, <10000
p10h    .byte >10, >100, >1000, >10000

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
        lda #0                  ; the sheep: sprite 0, plain and small, in front of the text
        sta $d015
        sta $d010
        sta $d017
        sta $d01b
        sta $d01c
        sta $d01d
        lda #C_BRIGHT
        sta $d027
        lda #SPR0
        sta SCREEN+$3f8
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
        jsr init_v
        lda #0
        sta ZERO
        sta TIMEB+19
        lda #$ff
        sta lastkey
        sta curnet
        lda #$5b
        sta rng8
        lda #4
        sta scprev
        lda #C_DIM
        sta pcol
        lda #<script
        sta scrp
        lda #>script
        sta scrp+1
        rts

; cursor: blinking block at curp (the IRQ blinks it)
cur_off php
        sei
        lda curvis
        beq +
        ldy #0
        lda (curp),y
        eor #$80
        sta (curp),y
+       lda #0
        sta curvis
        sta curon
        plp
        rts
; cur_gen: the cursor at the text while a network thinks, unless the typewriter is still busy
cur_gen lda qhead
        cmp qtail
        beq cur_text
        jmp cur_off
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
_il     lda curon           ; the typewriter hides the cursor while it types: show it again
        bne +
        lda qhead
        cmp qtail
        bne +
        jsr cur_in
+       sei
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
        cmp #$8c                ; F8: forget everything
        beq _forget
        cmp #$8b                ; F6: how everything is
        beq _status
        cmp #$80
        bcs _il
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
        jsr forget
        lda #C_DIM
        sta pcol
        jsr newline
        #pstr s_forget
        jsr newline
        jsr diary_save
        jmp input_line
_status jsr cur_off
        jsr status
        jmp input_line

; =============================================================================================
; tok_txt: TXT[0..tlen) in word pieces of the network in use, greedy longest match (as tools/tok.py)
tok_txt lda #0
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
        cmp #48
        bcc _next
_done   rts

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
        lda sdone               ; scripted wake-up after SCRIPT_DREAMS dreams
        cmp #SCRIPT_DREAMS
        lda #0
        rol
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
; IRQ: 50 Hz at raster line 250 - keyboard, cursor, brainwave, sound, flash, sheep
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
        jsr q_tick
        jsr night_tick
        jsr blink
        jsr scope
        jsr sound
        jsr flash
        jsr sheep
        pla
        tay
        pla
        tax
        pla
        rti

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
        cmp #$87
        beq _names
        cmp #$88
        beq _night
        cmp #$89                ; F2, F4: nothing
        beq _out
        cmp #$8a
        beq _out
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
_night  lda krep                ; F7: night mode, once per key press
        cmp #25
        bne _out
        lda nightf
        eor #1
        sta nightf
        beq +
        lda #$28                ; screen $c800
        sta $d018
        lda #0
        sta $d015
        beq _out
+       lda #$08
        sta $d018
        bne _out
_names  lda krep                ; F5: once per key press, no repeat
        cmp #25
        bne _out
        lda netf
        eor #1
        sta netf
        jsr draw_label
        jmp _out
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
keytab  .byte 8, 13, 0, $88, $85, $86, $87, 0
        .text "3wa4zse", 0
        .text "5rd6cftx"
        .text "7yg8bhuv"
        .text "9ij0mkon"
        .text "+pl-.:", 0, ","
        .byte 0
        .text "*", 0, 0, 0, "=", 0, "/"
        .text "1", 0, 0, "2 ", 0, "q", 0
keytab_s .byte 8, 13, 0, $8c, $89, $8a, $8b, 0     ; F8, F2, F4, F6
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
; a 320x8 pixel strip made of 40 characters, scrolled one pixel per frame. scmode: 0 awake, 1 thinking,
; 2 drift (slow waves), 3 glitch (a stumbling square wave), 4 verse (a heartbeat)
scope   ldx scmode
        lda rng8                ; glitch: the phase stumbles forward by chance
        lsr
        lsr
        lsr
        lsr
        and sc_jit,x
        clc
        adc sc_speed,x
        clc
        adc scph
        sta scph
        tay
        lda sc_wave,x           ; the shape: 0 sine, 1 square, 2 heartbeat
        beq _sin
        lsr
        bcc _beat
        lda sine,y              ; square: only the sign of the sine
        bmi +
        lda #127
        bne _amp
+       lda #$81
        bne _amp
_beat   cpy #64                 ; heartbeat: a beat in the first quarter of the turn, then flat
        lda #0
        bcs _amp
        tya
        lsr
        lsr
        lsr
        tay
        lda beat,y
        jmp _amp
_sin    lda sine,y
_amp    ldy sc_shift,x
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
sc_speed .byte 9, 23, 2, 4, 6, 11
sc_shift .byte 7, 5, 5, 5, 5, 6
sc_noise .byte 1, 3, 0, 3, 0, 1
sc_jit   .byte 0, 0, 0, 15, 0, 7
sc_wave  .byte 0, 0, 0, 1, 2, 0
beat     .byte $00, $20, $a0, $80, $60, $20, $00, $00   ; (x 1/32) 0 1 -3 -4 3 1 0 0: up is minus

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
        bcc _nb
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
; text
s_header .text " DREAM STATE // 20 X GRU256 //          "
st_base
st_boot  .text "BOOTING "
st_awake .text "AWAKE   "
st_think .text "THINKING"
st_dream .text "DREAMING"
st_waking .text "WAKING  "
s_magic  .text "DRMST16M", IMAGE      ; the image version (16mb/IMAGE), not the program version
s_magic_end
s_boot1  .null "DREAM STATE ", VERSION
s_boot2  .null "neural resident for the c64 ultimate"
s_ai     .null "created by AI: code, models and words"
s_cpu    .null "cpu    6510 @ "
s_mhz    .null " mhz "
s_slow   .null "slow"
s_noturbo .null "no turbo here, so i think very slowly. (ultimate 64: set turbo control to u64 turbo registers.)"
s_reu    .null "reu    "
s_mb     .null " mb "
s_noreu  .null "no ram expansion. i need one to dream."
s_ok     .null "ok"
s_wake   .null "waking up..."
s_mbl    .null " mb"
s_stranger .null " stranger"
s_sheep  .null " of electric sheep"
s_dots   .null "..."
s_unknown .null " unknown o'clock"

; =============================================================================================
; 2027.3: the typewriter, night mode, the time of day, the story of the night, sleep-typing,
; the report on waking, the status screen (F6) and the diary file on the USB stick
init_v  ldx #31
        lda #0
-       sta V,x
        dex
        bpl -
        lda #$ff
        sta usbdir
        ldx #0
        lda #' '
-       sta NIGHTSCR,x
        sta NIGHTSCR+$100,x
        sta NIGHTSCR+$200,x
        sta NIGHTSCR+$2e8,x
        inx
        bne -
        ldx #39
-       lda scope_codes,x
        sta NIGHTSCR+23*40,x
        dex
        bpl -
        rts

; typewriter: q_put (main) puts A with the colour pcol into the queue, the IRQ types it (q_tick)
q_put   ldx qhead
        inx
-       cpx qtail               ; full: wait for the IRQ
        beq -
        dex
        sta QCH,x
        pha
        lda pcol
        sta QCOL,x
        pla
        inx
        stx qhead
        rts
q_flush lda qhead               ; wait until everything is typed
        cmp qtail
        bne q_flush
        rts
q_dump  lda #255                ; type the rest at once
        sta qrate
        jsr q_flush
        lda #0
        sta qrate
        rts
q_tick  lda qhead
        cmp qtail
        beq _r
        jsr cur_off
        lda pcol
        pha
        ldx qrate
        bne +
        sec                     ; 1 character per frame, more when the queue grows
        sbc qtail
        ldx #1
        cmp #24
        bcc +
        inx
        cmp #64
        bcc +
        ldx #4
+       stx V+26
_l      ldy qtail
        cpy qhead
        beq _d
        lda QCOL,y
        sta pcol
        lda QCH,y
        inc qtail
        jsr scr_char
        dec V+26
        bne _l
_d      pla
        sta pcol
_r      rts
; night_tick: in night mode the line of thoughts and the input line go to the night screen
night_tick
        lda nightf
        beq _r
        ldx #39
-       lda SCREEN+TXT_BOT*40,x
        sta NIGHTSCR+TXT_BOT*40,x
        lda SCREEN+INROW*40,x
        sta NIGHTSCR+INROW*40,x
        dex
        bpl -
_r      rts

; tod_k: X = the special of the time of day (K_MORN .. K_LATE), $ff without a clock
tod_k
        .if SCRIPT
        lda slines              ; tests: morning, afternoon, evening, late by turns (check16.py)
        and #3
        clc
        adc #K_MORN
        tax
        rts
        .endif
        jsr uci_time
        ldx #$ff
        lda TIMEB+19
        beq _r
        lda TIMEB+11
        and #15
        asl
        sta rt3
        asl
        asl
        adc rt3
        sta rt3
        lda TIMEB+12
        and #15
        adc rt3                 ; the hour
        ldx #K_LATE
        cmp #5
        bcc _r
        ldx #K_MORN
        cmp #12
        bcc _r
        ldx #K_NOON
        cmp #18
        bcc _r
        ldx #K_EVE
        cmp #23
        bcc _r
        ldx #K_LATE
_r      rts
feed_tod
        jsr tod_k
        inx
        beq +
        dex
        jmp feed_k
+       rts
; greet: "good evening, <name>." at the start
greet   jsr tod_k
        inx
        beq _nc
        txa
        sec
        sbc #K_MORN+1
        tay
        lda gr_l,y
        ldx gr_h,y
        jsr print_str
        lda FNAMEL
        beq _dot
        lda #','
        jsr print_char
        jsr print_name
_dot    lda #'.'
        jsr print_char
        jmp newline
_nc     lda FNAMEL
        beq _r
        #pstr s_welcome
        lda #','
        jsr print_char
        jsr print_name
        jmp _dot
_r      rts
gr      = [s_gm, s_ga, s_ge, s_gl]
gr_l    .byte <gr
gr_h    .byte >gr

; story_print: A = entry (0-31), X = REU page (bits 8-15) of its table -> ' ' + the text
story_print
        pha
        asl
        asl
        asl
        asl
        asl
        sta rg_reu
        pla
        lsr
        lsr
        lsr
        stx rt3
        clc
        adc rt3
        sta rg_reu+1
        lda #STORY_REU >> 16
        sta rg_reu+2
        lda #<LINEB
        sta rg_c64
        lda #>LINEB
        sta rg_c64+1
        lda #32
        sta rg_len
        lda #0
        sta rg_len+1
        jsr reu_get
        lda LINEB
        beq _r
        cmp #32
        bcs _r
        lda #' '
        jsr print_char
        ldx #0
-       stx rt3
        lda LINEB+1,x
        jsr print_char
        ldx rt3
        inx
        cpx LINEB
        bne -
_r      rts
; print_hear: ' ' + the whispered word
print_hear
        lda #' '
        jsr print_char
        ldx #0
-       cpx HEARB
        beq +
        stx rt3
        lda HEARB+1,x
        jsr print_char
        ldx rt3
        inx
        bne -
+       rts

; mood_adj: A = spare byte of a whole word (kept): 4 scary, 8 happy move the mood of the day
mood_adj
        pha
        and #4
        beq +
        lda FACTS+F_MOOD
        cmp #$fc
        beq +
        dec FACTS+F_MOOD
+       pla
        pha
        and #8
        beq +
        lda FACTS+F_MOOD
        cmp #4
        beq +
        inc FACTS+F_MOOD
+       pla
        rts

; fall_asleep: the story of this night, the time and the sheep so far; the diary file is saved
fall_asleep
        lda rng8
        and #31
        sta FACTS+F_PLACE
        lda frame
        eor $d012
        eor rng8
        lsr
        lsr
        and #31
        sta FACTS+F_WHO
        jsr uci_time
        ldx #4
-       lda TIMEB+11,x
        sta sleept,x
        dex
        bpl -
        lda TIMEB+19
        sta sleept+5
        lda FACTS+F_SHEEP
        sta sheep0
        lda FACTS+F_SHEEP+1
        sta sheep0+1
        lda #0
        sta ndream
        sta favlen
        sta hearf
        jsr clear_in
        jsr facts_save
        jmp diary_save

; clear_in: an empty input line
clear_in
        ldx #37
        lda #' '
-       sta SCREEN+INROW*40+2,x
        dex
        bpl -
        lda #0
        sta inlen
        rts

; dream_key: C=1 = wake up (RETURN on an empty line, or F1). Letters typed while asleep gather on the
; input line; RETURN whispers the first word into the next dream.
dream_key
        .if SCRIPT
        lda sdone               ; scripted wake-up after SCRIPT_DREAMS dreams
        cmp #SCRIPT_DREAMS
        rts
        .endif
_k      jsr getkey
        beq _no
        cmp #13
        beq _ret
        cmp #$85
        beq _wake
        cmp #8
        beq _del
        cmp #' '
        bcc _k
        cmp #$80
        bcs _k
        ldx inlen
        cpx #37
        bcs _k
        sta INBUF,x
        sta SCREEN+INROW*40+2,x
        lda #C_BRIGHT
        sta COLRAM+INROW*40+2,x
        inc inlen
        bne _k
_del    ldx inlen
        beq _k
        dec inlen
        lda #' '
        sta SCREEN+INROW*40+1,x
        jmp _k
_ret    lda inlen
        beq _wake
        ldx #0                  ; the first word, letters only
        ldy #0
-       cpx inlen
        beq _w
        lda INBUF,x
        inx
        cmp #'a'
        bcc +
        cmp #'z'+1
        bcs +
        sta HEARB+1,y
        iny
        cpy #15
        bne -
        beq _w
+       cpy #0
        beq -
_w      sty HEARB
        tya
        beq +
        lda #1
        sta hearf
        lda #12                 ; it reaches the brainwave
        sta burst
+       jsr clear_in
        jmp _k
_wake   sec
        rts
_no     clc
        rts

; wake_report: after waking up, the program's own report of the night
wake_report
        lda ndream
        bne +
        rts
+       lda #C_DIM
        sta pcol
        jsr newline
        lda sleept+5
        beq _nt
        jsr uci_time
        lda TIMEB+19
        beq _nt
        #pstr s_slept
        ldx #0
-       stx rt3
        lda sleept,x
        jsr print_char
        ldx rt3
        inx
        cpx #5
        bne -
        #pstr s_to
        ldx #0
-       stx rt3
        lda TIMEB+11,x
        jsr print_char
        ldx rt3
        inx
        cpx #5
        bne -
        lda #'.'
        jsr print_char
        jsr newline
_nt     lda ndream
        jsr print_dec
        lda ndream
        cmp #1
        bne +
        #pstr s_rdream1
        jmp ++
+       #pstr s_rdreams
+       lda #' '
        jsr print_char
        lda FACTS+F_SHEEP
        sec
        sbc sheep0
        pha
        lda FACTS+F_SHEEP+1
        sbc sheep0+1
        tax
        pla
        jsr print_dec16
        #pstr s_rsheep
        jsr newline
        lda favlen
        beq +
        #pstr s_fav
        lda #70
        sta cutn
        lda #1
        sta cutd
        lda #<FAVB
        ldx #>FAVB
        ldy favlen
        jsr print_cut
        jsr newline
+       lda #0
        sta ndream
        sta favlen
        jsr facts_save
        jmp diary_save

; status (F6): how everything is
status  lda #C_DIM
        sta pcol
        jsr newline
        lda #<s_st0
        ldx #>s_st0
        jsr stat_lab
        lda mhz
        jsr print_dec
        #pstr s_mhzl
        lda #<s_st1
        ldx #>s_st1
        jsr stat_lab
        lda reusz
        jsr print_dec
        #pstr s_mbl
        lda #<s_st2
        ldx #>s_st2
        jsr stat_lab
        lda curnet
        jsr print_netname
        lda #<s_st3
        ldx #>s_st3
        jsr stat_lab
        jsr print_speed
        lda #<s_st4
        ldx #>s_st4
        jsr stat_lab
        lda FACTS+F_LINES
        ldx FACTS+F_LINES+1
        jsr print_dec16
        #pstr s_lines
        lda FACTS+F_DREAMS
        ldx FACTS+F_DREAMS+1
        jsr print_dec16
        #pstr s_dreams
        lda #<s_st5
        ldx #>s_st5
        jsr stat_lab
        lda FACTS+F_SHEEP
        ldx FACTS+F_SHEEP+1
        jsr print_dec16
        lda #<s_st6
        ldx #>s_st6
        jsr stat_lab
        jsr uci_time
        lda TIMEB+19
        bne +
        #pstr s_unknown
        jmp ++
+       ldx #0
-       stx rt3
        lda TIMEB,x
        jsr print_char
        ldx rt3
        inx
        cpx #16
        bne -
+       lda #<s_st7
        ldx #>s_st7
        jsr stat_lab
        ldx #0
        lda FACTS+F_MOOD
        bpl +
        cmp #$ff
        beq ++
        ldx #2
        bne ++
+       cmp #2
        bcc +
        ldx #1
+       lda md_l,x
        ldy md_h,x
        tax
        tya
        jsr print_str_ax
        lda #<s_st8
        ldx #>s_st8
        jsr stat_lab
        ldx filest
        lda fw_l,x
        ldy fw_h,x
        tax
        tya
        jsr print_str_ax
        jmp newline
print_str_ax                    ; X = low, A = high
        pha
        txa
        tay
        pla
        tax
        tya
        jmp print_str
stat_lab                        ; a new line, the label at A/X, dots up to column 13
        pha
        txa
        pha
        jsr newline
        pla
        tax
        pla
        jsr print_str
-       lda col
        cmp #13
        bcs +
        lda #'.'
        jsr print_char
        jmp -
+       lda #' '
        jmp print_char
; print_speed: word pieces per second of the last answer, with one decimal
print_speed
        lda gframes
        ora gframes+1
        bne +
        lda #'-'
        jmp print_char
+       lda #0                  ; gtoks * 500
        sta tmp
        sta tmp+1
        ldx gtoks
        beq _d
-       lda tmp
        clc
        adc #<500
        sta tmp
        lda tmp+1
        adc #>500
        sta tmp+1
        dex
        bne -
_d      ldy #0                  ; / gframes -> Y = tenths (at most 255)
-       lda tmp
        sec
        sbc gframes
        tax
        lda tmp+1
        sbc gframes+1
        bcc +
        stx tmp
        sta tmp+1
        iny
        bne -
        dey
+       tya
        ldx #0
-       cmp #10
        bcc +
        sbc #10
        inx
        bne -
+       pha
        txa
        jsr print_dec
        lda #'.'
        jsr print_char
        pla
        jsr print_dec
        #pstr s_pps
        rts

; ---------------------------------------------------------------- the diary file (UCI DOS)
; diary_file (boot): an empty diary in the REU is loaded from the file, if there is one
diary_file
        lda #4                  ; kept: the REU has a diary
        sta filest
        lda FACTS+F_LINES
        ora FACTS+F_LINES+1
        ora FACTS+F_DREAMS
        ora FACTS+F_DREAMS+1
        bne _r
        lda #0
        sta filest
        jsr usb_dir
        bcs _r
        ldy #0
        jsr uci_open
        bcs _r
        lda #$21                ; LOAD_REU
        jsr uci_reu
        php
        jsr uci_close
        plp
        bcs _r
        lda #1
        sta filest
        jmp facts_load
_r      rts
; diary_save: the diary to the file (after falling asleep, waking up and forgetting)
diary_save
        jsr usb_dir
        bcs _r
        ldy #1
        jsr uci_open
        bcs _f
        lda #$22                ; SAVE_REU
        jsr uci_reu
        php
        jsr uci_close
        plp
        bcs _f
        lda #2
        sta filest
        rts
_f      lda #3
        sta filest
_r      rts
; usb_dir: change to the folder of the diary file: the first of df_dirs that exists. C=1: none
usb_dir lda usbdir
        cmp #$fe
        beq _no
        cmp #$ff
        bne _cd
        lda #0
-       sta usbdir
        jsr _cd
        bcc _r
        lda usbdir
        clc
        adc #1
        cmp #5
        bne -
        lda #$fe
        sta usbdir
_no     sec
_r      rts
_cd     ldx usbdir
        lda df_l,x
        sta sp
        lda df_h,x
        sta sp+1
        lda #$11                ; CHANGE_DIR
        sta UCIB+1
        ldx #2
        ldy #0
-       lda (sp),y
        sta UCIB,x
        beq +
        inx
        iny
        bne -
+       stx ucilen
        jmp uci_cmd
; uci_open: Y = 0 read, 1 write (create or replace)
uci_open
        lda #$02                ; OPEN_FILE
        sta UCIB+1
        lda of_flags,y
        sta UCIB+2
        ldx #0
-       lda s_dfname,x
        sta UCIB+3,x
        inx
        cpx #s_dfname_end-s_dfname
        bne -
        txa
        clc
        adc #3
        sta ucilen
        jmp uci_cmd
of_flags .byte $01, $0a         ; FA_READ, FA_WRITE | FA_CREATE_ALWAYS
; uci_reu: A = LOAD_REU or SAVE_REU of the diary (facts, lines and dreams)
uci_reu sta UCIB+1
        ldx #7
-       lda ur_args,x
        sta UCIB+2,x
        dex
        bpl -
        lda #10
        sta ucilen
        jmp uci_cmd
ur_args .byte <FACTS_REU, >FACTS_REU, FACTS_REU >> 16, 0
        .byte <(DIARY_END - FACTS_REU), >(DIARY_END - FACTS_REU), (DIARY_END - FACTS_REU) >> 16, 0
uci_close
        lda #$03
        sta UCIB+1
        lda #2
        sta ucilen
        ; fall through
; uci_cmd: send UCIB (ucilen bytes, target DOS 1) and wait up to 15 s. C=0: the status says "00"
uci_cmd lda #$01
        sta UCIB
        lda $df1d
        cmp #$c9
        bne _f
        lda #2
        sta $df1c
        lda #8
        sta $df1c
        ldx #0
-       lda UCIB,x
        sta $df1d
        inx
        cpx ucilen
        bne -
        lda #1
        sta $df1c
        lda frame
        sta V+27
        lda frame+1
        sta V+28
_w      lda $df1c
        and #$30
        cmp #$20
        bcs _rd
        lda frame
        sec
        sbc V+27
        lda frame+1
        sbc V+28
        cmp #3                  ; 768 frames
        bcc _w
_f      sec
        rts
_rd     lda $df1c               ; the data: not needed
        bpl +
        lda $df1e
        jmp _rd
+       ldy #0
        lda #'x'
        sta ucis
-       lda $df1c
        and #$40
        beq +
        lda $df1f
        cpy #2
        bcs -
        sta ucis,y
        iny
        bne -
+       lda #2
        sta $df1c
        ldx #0
-       lda $df1c               ; wait until it is idle again
        and #$30
        beq +
        inx
        bne -
+       cpy #2
        bcc _f
        lda ucis
        cmp #'0'
        bne _f
        lda ucis+1
        cmp #'0'
        bne _f
        clc
        rts
df      = [s_df0, s_df1, s_df2, s_df3, s_df4]
df_l    .byte <df
df_h    .byte >df
s_df0   .null "/USB1/DREAMS"
s_df1   .null "/USB0/DREAMS"
s_df2   .null "/USB1"
s_df3   .null "/USB0"
s_df4   .null "/SD"
s_dfname .text "dream-diary.dat"
s_dfname_end
fs      = [s_none, s_ok, s_ok, s_fail, s_kept]      ; the status word of the diary file at the start
fs_l    .byte <fs
fs_hi   .byte >fs
fw      = [s_w0, s_w1, s_w2, s_w3, s_w4]
fw_l    .byte <fw
fw_h    .byte >fw
md      = [s_calm, s_happy, s_uneasy]
md_l    .byte <md
md_h    .byte >md
s_gm    .null "good morning"
s_ga    .null "good afternoon"
s_ge    .null "good evening"
s_gl    .null "still awake"
s_welcome .null "welcome back"
s_slept .null "slept from "
s_to    .null " to "
s_rdream1 .null " dream and"
s_rdreams .null " dreams and"
s_rsheep .null " sheep."
s_fav   .null "the best one:"
s_st0   .null "cpu"
s_st1   .null "reu"
s_st2   .null "network"
s_st3   .null "speed"
s_st4   .null "diary"
s_st5   .null "sheep"
s_st6   .null "clock"
s_st7   .null "mood"
s_st8   .null "diary file"
s_mhzl  .null " mhz"
s_pps   .null " pieces/s"
s_calm  .null "calm"
s_happy .null "cheerful"
s_uneasy .null "uneasy"
s_w0    .null "none"
s_w1    .null "loaded"
s_w2    .null "saved"
s_w3    .null "not saved"
s_w4    .null "in the reu"
s_none  .null "none"
s_fail  .null "fail"
s_kept  .null "kept"
s_dfile .null "diary file"
        .if SCRIPT
s_lighth .byte 10
        .text "lighthouse"
s_lighth_end
        .endif

        .include "engine.asm"
        .include "tables.inc"
        .cerror * > $4000, "runtime code reaches into the product tables: ", *

; =============================================================================================
; init-only: runs from the file before the shared tables overwrite this area
init_high
        ldx #0                  ; the font -> $e000 (and its reversed half)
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
        lda #<hi_load           ; the code for $e800
        sta sp
        lda #>hi_load
        sta sp+1
        lda #<hi_start
        sta tmp
        lda #>hi_start
        sta tmp+1
        ldx #(hi_end - hi_start + 255) >> 8
        ldy #0
-       lda (sp),y
        sta (tmp),y
        iny
        bne -
        inc sp+1
        inc tmp+1
        dex
        bne -
        ldx #127                ; the two sheep -> $cf00
-       lda sheep_load,x
        sta $cf00,x
        dex
        bpl -
        rts
font    .binary "font.bin"
sheep_load
        ; a tiny sheep walking right, two frames (legs apart, legs together); 21 rows of 3 bytes
        .byte 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0
        .byte %00011011, %00000000, 0
        .byte %00111111, %11011000, 0
        .byte %01111111, %11111100, 0
        .byte %01111111, %11101110, 0
        .byte %01111111, %11101100, 0
        .byte %00111111, %11000000, 0
        .byte %00100100, %10010000, 0
        .byte %01001000, %01001000, 0
        .byte 0
        .byte 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0, 0,0,0
        .byte %00011011, %00000000, 0
        .byte %00111111, %11011000, 0
        .byte %01111111, %11111100, 0
        .byte %01111111, %11101110, 0
        .byte %01111111, %11101100, 0
        .byte %00111111, %11000000, 0
        .byte %00100100, %10010000, 0
        .byte %00100100, %10010000, 0
        .byte 0

; =============================================================================================
; $e800-$fff9: the 16 MB parts (copied there by init_high)
hi_load
        .logical $e800
hi_start

; ---------------------------------------------------------------- REU helpers
reu_put jsr reu_setregs         ; C64 -> REU
        lda #$90
reu_go  sta REU_CMD
-       bit REU_STATUS
        bvc -
        rts
reu_fill                        ; the same C64 byte into the whole REU range
        jsr reu_setregs
        lda #$80
        sta $df0a
        lda #$90
        jsr reu_go
        lda #0
        sta $df0a
        rts

; ---------------------------------------------------------------- networks
; switch_net: A = network 0-20. The hidden state of the one in use goes to its slot, this one's
; scales, biases and vocabulary come into $8e00-$afff and its state into HL/HH.
switch_net
        cmp curnet
        bne +
        rts
+       pha
        ldx curnet
        bmi +
        jsr state_addr
        jsr reu_put
+       pla
        sta curnet
        .if SCRIPT
        clc
        adc #<$4000
        ldx #>$4000
        jsr log_put
        .endif
        ldx curnet
        lda #0
        sta rg_reu
        lda NETPL,x
        sta rg_reu+1
        lda NETPH,x
        sta rg_reu+2
        lda #<NET_RAM
        sta rg_c64
        lda #>NET_RAM
        sta rg_c64+1
        lda #<NET_LEN
        sta rg_len
        lda #>NET_LEN
        sta rg_len+1
        jsr reu_get
        ldx curnet
        jsr state_addr
        jsr reu_get
        ldx curnet              ; REU pages of its rows
        lda NETPL,x
        clc
        adc #<(SLOT_U >> 8)
        sta pU
        lda NETPH,x
        adc #>(SLOT_U >> 8)
        sta pU+1
        lda NETPL,x
        clc
        adc #<(SLOT_CW >> 8)
        sta pCW
        lda NETPH,x
        adc #>(SLOT_CW >> 8)
        sta pCW+1
        lda NETPL,x
        clc
        adc #<(SLOT_WW >> 8)
        sta pWW
        lda NETPH,x
        adc #>(SLOT_WW >> 8)
        sta pWW+1
        lda NETPL,x
        clc
        adc #<(SLOT_X >> 8)
        sta pX
        lda NETPH,x
        adc #>(SLOT_X >> 8)
        sta pX+1
        ldx #0                  ; the reset gate does not look at h: its part stays 0 (the engine skips those rows)
        txa
-       sta DRL,x
        sta DRH,x
        inx
        bne -
        jsr patch_all
        php                     ; its name on the dotted line (F5 in the IRQ draws it too)
        sei
        jsr draw_label
        plp
        rts
; draw_label: the name of network curnet at the left of the dotted line, or only dots (F5)
draw_label
        ldx #8
        lda #2
-       sta SCREEN+23*40,x
        dex
        bpl -
        lda netf
        bne _r
        lda curnet
        cmp #NNETS
        bcs _r
        asl
        asl
        asl
        sec
        sbc curnet
        tay
        ldx #1
-       lda NET_NAME,y
        cmp #' '
        beq _r
        sta SCREEN+23*40,x
        iny
        inx
        cpx #8
        bne -
_r      rts
; state_addr: X = network -> rg_* for its saved hidden state (HL/HH, 512 bytes)
state_addr
        lda #<SLOT_STATE
        sta rg_reu
        lda NETPL,x
        clc
        adc #>SLOT_STATE
        sta rg_reu+1
        lda NETPH,x
        adc #0
        sta rg_reu+2
        lda #<HL
        sta rg_c64
        lda #>HL
        sta rg_c64+1
        lda #0
        sta rg_len
        lda #2
        sta rg_len+1
        rts
        .cerror HH != HL + 256, "HL/HH must follow each other"

; states_clear: every network starts from silence
states_clear
        ldx #NNETS-1
-       stx rt3
        jsr state_addr
        lda #<ZERO
        sta rg_c64
        lda #>ZERO
        sta rg_c64+1
        jsr reu_fill
        ldx rt3
        dex
        bpl -
        rts

; forget (F8): wipe the diary and every network's state, self starts again
forget  lda #<ZERO
        sta rg_c64
        lda #>ZERO
        sta rg_c64+1
        lda #<LINES_REU
        sta rg_reu
        lda #>LINES_REU
        sta rg_reu+1
        lda #LINES_REU >> 16
        sta rg_reu+2
        lda #<(DIARY_END - LINES_REU)
        sta rg_len
        lda #>(DIARY_END - LINES_REU)
        sta rg_len+1
        jsr reu_fill
        jsr facts_clear
        jsr states_clear
        lda #0
        sta ndream
        sta favlen
        lda #$ff
        sta curnet
        lda #0
        sta daynet
        sta candlen
        sta dreamlen
        jmp switch_net
DIARY_END = DREAMS_REU + 256 * 128
        .cerror DIARY_END - LINES_REU > $ffff || DIARY_END > WORDS_REU || LINES_REU + 256 * 64 > DREAMS_REU, "diary layout"

; ---------------------------------------------------------------- diary
facts_rg
        lda #<FACTS
        sta rg_c64
        lda #>FACTS
        sta rg_c64+1
        lda #<FACTS_REU
        sta rg_reu
        lda #>FACTS_REU
        sta rg_reu+1
        lda #FACTS_REU >> 16
        sta rg_reu+2
        lda #0
        sta rg_len
        lda #1
        sta rg_len+1
        rts
facts_save
        jsr facts_rg
        jmp reu_put
facts_load
        jsr facts_rg
        jsr reu_get
        ldx #7
-       lda FACTS,x
        cmp s_dsig,x
        bne facts_clear
        dex
        bpl -
        lda FNAMEL
        cmp #16
        bcs facts_clear
        lda FACTS+F_LIKE
        cmp #24
        bcs facts_clear
        lda FACTS+F_HOME
        cmp #24
        bcs facts_clear
        lda FACTS+F_NTOP
        cmp #5
        bcs facts_clear
        ; the day words (a diary of 2027.2.0.1 has none): a ring that makes no sense is emptied
        lda FACTS+F_NWORD
        cmp #NDAYW+1
        bcs _ring
        lda FACTS+F_WPOS
        cmp #NDAYW
        bcs _ring
        ldx #F_WORDS
        ldy FACTS+F_NWORD
        beq _ok
-       lda FACTS,x
        beq _ring
        cmp #16
        bcs _ring
        txa
        clc
        adc #16
        tax
        dey
        bne -
_ok     rts
_ring   lda #0
        sta FACTS+F_NWORD
        sta FACTS+F_WPOS
        rts
facts_clear
        ldx #0
        txa
-       sta FACTS,x
        inx
        bne -
        ldx #7
-       lda s_dsig,x
        sta FACTS,x
        dex
        bpl -
        jmp facts_save
s_dsig  .text "DIARY16!"

; line_addr / dream_addr: A = slot -> rg_* for that diary entry, C64 side LINEB
line_addr
        sta rg_reu+1
        lda #0
        sta rg_reu
        lsr rg_reu+1            ; 64 * slot
        ror rg_reu
        lsr rg_reu+1
        ror rg_reu
        lda rg_reu+1
        clc
        adc #>LINES_REU
        sta rg_reu+1
        lda #LINES_REU >> 16
        sta rg_reu+2
        lda #64
        bne diary_len
dream_addr
        sta rg_reu+1
        lda #0
        sta rg_reu
        lsr rg_reu+1            ; 128 * slot
        ror rg_reu
        lda rg_reu+1
        clc
        adc #>DREAMS_REU
        sta rg_reu+1
        lda #DREAMS_REU >> 16
        sta rg_reu+2
        lda #128
diary_len
        sta rg_len
        lda #0
        sta rg_len+1
        lda #<LINEB
        sta rg_c64
        lda #>LINEB
        sta rg_c64+1
        rts
        .cerror (LINES_REU | DREAMS_REU) & $ff, "diary must start on a page"

diary_line                      ; the line as read (TXT) -> the diary
        ldx #1
-       cpx tlen
        beq +
        lda TXT,x
        sta LINEB,x
        inx
        bne -
+       dex
        stx LINEB
        lda FACTS+F_LINES
        jsr line_addr
        jsr reu_put
        inc FACTS+F_LINES
        bne +
        inc FACTS+F_LINES+1
+       jmp facts_save

diary_dream                     ; DLENB + DREAMB -> the diary
        lda FACTS+F_DREAMS
        jsr dream_addr
        lda #<DLENB
        sta rg_c64
        lda #>DLENB
        sta rg_c64+1
        jsr reu_put
        inc FACTS+F_DREAMS
        bne +
        inc FACTS+F_DREAMS+1
+       jmp facts_save

last_dream                      ; DREAMB := the newest dream of the diary (after a reset)
        lda #0
        sta dreamlen
        lda FACTS+F_DREAMS
        ora FACTS+F_DREAMS+1
        beq +
        lda FACTS+F_DREAMS
        sec
        sbc #1
        jsr dream_addr
        lda #<DLENB
        sta rg_c64
        lda #>DLENB
        sta rg_c64+1
        jsr reu_get
        lda DLENB
        cmp #DREAMMAX+1
        bcs +
        sta dreamlen
+       rts

; ---------------------------------------------------------------- printing the diary
print_dreamt
        lda dreamlen
        bne +
        #pstr s_sheep
        rts
+       lda #60
        sta cutn
        lda #1
        sta cutd
        lda #<DREAMB
        ldx #>DREAMB
        ldy dreamlen
        ; fall through
; print_cut: ' ' + Y characters at A/X. A dream (cutd=1): at most cutn, cut at a space, "...".
; A line (cutd=0): whole if it has at most cutn characters, else cut at a space.
print_cut
        sta sp
        stx sp+1
        sty rt
        lda cutd
        bne _cut
        cpy cutn
        bcc _all
        beq _all
_cut    ldy rt
        cpy cutn
        bcc +
        ldy cutn
+       sty rt
-       dey
        beq _all
        lda (sp),y
        cmp #' '
        bne -
        sty rt
_all    lda #' '
        jsr print_char
        ldy #0
-       cpy rt
        beq +
        lda (sp),y
        sty rt+1
        jsr print_char
        ldy rt+1
        iny
        bne -
+       lda cutd
        beq +
        #pstr s_dots
+       rts

; print_said: one of the last 16 lines before this one
print_said
        lda FACTS+F_LINES+1
        bne _ok
        lda FACTS+F_LINES
        cmp #2
        bcs _ok
        #pstr s_nothing
        rts
_ok     lda FACTS+F_LINES
        sec
        sbc #1
        sta rt
        lda FACTS+F_LINES+1
        sbc #0
        bne _m
        lda rt
        cmp #16
        bcc +
_m      lda #16
+       sta rt+1                ; choose from m = min(lines - 1, 16)
        lda rng8
-       cmp rt+1
        bcc +
        sbc rt+1
        jmp -
+       sta rt                  ; k - 1
        lda FACTS+F_LINES
        clc
        sbc rt                  ; lines - 1 - k
        sec
        sbc #1
        jsr line_addr
        jsr reu_get
        lda #36
        sta cutn
        lda #0
        sta cutd
        lda #<(LINEB+1)
        ldx #>(LINEB+1)
        ldy LINEB
        jmp print_cut

; print_olddream: one of the last 32 dreams of the diary
print_olddream
        lda FACTS+F_DREAMS
        ora FACTS+F_DREAMS+1
        bne +
        #pstr s_sheep
        rts
+       lda FACTS+F_DREAMS+1
        bne _m
        lda FACTS+F_DREAMS
        cmp #32
        bcc +
_m      lda #32
+       sta rt+1
        lda rng8
-       cmp rt+1
        bcc +
        sbc rt+1
        jmp -
+       sta rt                  ; k
        lda FACTS+F_DREAMS
        clc
        sbc rt                  ; dreams - 1 - k
        jsr dream_addr
        jsr reu_get
        lda #60
        sta cutn
        lda #1
        sta cutd
        lda #<(LINEB+1)
        ldx #>(LINEB+1)
        ldy LINEB
        jmp print_cut

; print_topics: the last three topics, "music, space and food"
print_topics
        lda FACTS+F_NTOP
        cmp #4
        bcc +
        lda #3
+       sta rt3
        bne +
        #pstr s_topics0
        rts
+       lda #0
        sta rt2+1
_tl     ldx rt2+1
        lda FACTS+F_TOP,x
        cmp #NDAY
        bcs +
        jsr print_netname
+       inc rt2+1
        lda rt2+1
        cmp rt3
        beq _e
        clc
        adc #1
        cmp rt3
        bne _comma
        #pstr s_and
        jmp _tl
_comma  lda #','
        jsr print_char
        jmp _tl
_e      rts
print_netname                   ; A = network -> ' ' + its name
        sta rt
        asl
        asl
        asl
        sec
        sbc rt
        sta rt
        lda #' '
        jsr print_char
        lda #7
        sta rt+1
-       ldy rt
        lda NET_NAME,y
        cmp #' '
        beq +
        jsr print_char
        inc rt
        dec rt+1
        bne -
+       rts

; print_name: a name candidate from this line ("i am x") becomes the fact first
print_name
        lda candlen
        beq +
        sta FNAMEL
        tax
-       lda CAND-1,x
        sta FNAMEL,x
        dex
        bne -
        stx candlen
        jsr facts_save
+       lda FNAMEL
        bne +
        #pstr s_stranger
        rts
+       ldx #F_NAME
        jmp print_fact
; print_word: <word> in a dream: one of the day words of the diary, by chance; none yet: one of four
print_word
        lda hearon
        beq +
        ldx #0
        jmp print_hear
+       lda FACTS+F_NWORD
        beq _fb
        sta rt+1
        lda rng8
-       cmp rt+1
        bcc +
        sbc rt+1
        jmp -
+       asl
        asl
        asl
        asl
        adc #F_WORDS            ; C=0: A was below 8
        tax
        jmp print_fact
_fb     lda rng8
        and #3
        tax
        lda wfb_l,x
        pha
        lda wfb_h,x
        tax
        pla
        jmp print_str
wfb     = [s_wfb0, s_wfb1, s_wfb2, s_wfb3]
wfb_l   .byte <wfb
wfb_h   .byte >wfb
s_wfb0  .null " sheep"
s_wfb1  .null " ready"
s_wfb2  .null " hello"
s_wfb3  .null " cursor"

; day_words: the names and things of the spelled line (1 or 2 in the spare byte of the dictionary's
; whole-word entry) go into the diary's ring of the last NDAYW, once each (as lex.Lex.day_words)
day_words
        lda #0
        sta wk
_w      lda wk
        cmp nw
        bcs _r
        tax
        jsr word_ptr
        lda wl
        cmp #3
        bcc _next
        cmp #16
        bcs _next
        jsr all_letters
        bcc _next
        lda wp
        sta sptr
        lda wp+1
        sta sptr+1
        ldy wl
        jsr lookup
        ldx #0
-       jsr entry_match
        bcc +
        lda SPB+2,x
        cmp #255
        bne +
        lda SPB+3,x
        jsr mood_adj
        and #3
        bne _take
+       txa
        clc
        adc #6
        tax
        cpx #30
        bcc -
        bcs _next
_take   jsr ring_find
        bcs _next
        lda FACTS+F_WPOS
        asl
        asl
        asl
        asl
        adc #F_WORDS
        tax
        lda wl
        sta FACTS,x
        ldy #0
-       lda (wp),y
        sta FACTS+1,x
        inx
        iny
        cpy wl
        bne -
        lda FACTS+F_WPOS
        clc
        adc #1
        and #NDAYW-1
        sta FACTS+F_WPOS
        lda FACTS+F_NWORD
        cmp #NDAYW
        bcs +
        inc FACTS+F_NWORD
+       jsr facts_save
_next   inc wk
        jmp _w
_r      rts
; ring_find: C=1 if the wl letters at (wp) are one of the day words already
ring_find
        ldx #F_WORDS
        lda FACTS+F_NWORD
        beq _no
        sta rt
_s      lda FACTS,x
        cmp wl
        bne _nx
        stx rt+1
        ldy #0
-       lda (wp),y
        cmp FACTS+1,x
        bne _ne
        inx
        iny
        cpy wl
        bne -
        sec
        rts
_ne     ldx rt+1
_nx     txa
        clc
        adc #16
        tax
        dec rt
        bne _s
_no     clc
        rts

print_like
        ldx #F_LIKE
        .byte $2c
print_home
        ldx #F_HOME
print_fact                      ; X = a fact in FACTS -> ' ' + it, or " a mystery"
        lda FACTS,x
        bne +
        #pstr s_mystery
        rts
+       sta rt
        inx
        stx rt+1
        lda #' '
        jsr print_char
-       ldx rt+1
        lda FACTS,x
        jsr print_char
        inc rt+1
        dec rt
        bne -
        rts

; ---------------------------------------------------------------- reading a typed line
; normalize: INBUF -> TXT = ' ' + words: runs of letters and ', runs of digits, - + * = alone,
; one space between them, at most CAP characters (as lex.normal); then split it into words
normalize
        lda #' '
        sta TXT
        lda #1
        sta tlen
        lda #0
        sta ucnt
        sta pcls
_nl     ldx ucnt
        cpx inlen
        beq _end
        inc ucnt
        lda INBUF,x
        sta rt
        jsr cclass
        bne +
        sta pcls                ; a separator
        beq _nl
+       sta rt+1
        cmp pcls
        bne _sp
        cmp #3
        bne _ch
_sp     ldx tlen                ; a space first, if something is there and there is room
        cpx #2
        bcc _ch
        cpx #CAP+1
        bcs _ch
        lda #' '
        sta TXT,x
        inc tlen
_ch     lda rt+1
        sta pcls
        ldx tlen
        cpx #CAP+1
        bcs _nl
        lda rt
        sta TXT,x
        inc tlen
        bne _nl
_end    ldx tlen                ; no space at the end
        lda TXT-1,x
        cmp #' '
        bne split
        cpx #2
        bcc split
        dec tlen
        ; fall through
; split: words of TXT -> WST, WLN, nw
split   ldx #1
        ldy #0
_sw     cpx tlen
        bcs _sd
        txa
        sta WST,y
-       inx
        cpx tlen
        bcs +
        lda TXT,x
        cmp #' '
        bne -
+       txa
        sec
        sbc WST,y
        sta WLN,y
        iny
        inx
        bne _sw
_sd     sty nw
        rts
; cclass: rt = character -> A = 0 separator, 1 letter or ', 2 digit, 3 one of - + * =
cclass  lda rt
        cmp #$27
        beq _l
        cmp #'a'
        bcs _hi
        cmp #'0'
        bcc _op
        cmp #'9'+1
        bcc _d
        cmp #'='
        beq _o
_s      lda #0
        rts
_hi     cmp #'z'+1
        bcs _s
_l      lda #1
        rts
_d      lda #2
        rts
_op     cmp #'-'
        beq _o
        cmp #'+'
        beq _o
        cmp #'*'
        bne _s
_o      lda #3
        rts

; ---------------------------------------------------------------- hashes (as lex.h1, lex.h2)
; hash1: Y bytes at (sptr) -> hsh = h*33 + c from $1505
hash1   sty rt
        lda #$05
        sta hsh
        lda #$15
        sta hsh+1
        ldy #0
_h      cpy rt
        beq _d
        lda hsh
        sta rt2
        lda hsh+1
        ldx #5
-       asl rt2
        rol
        dex
        bne -
        sta rt2+1
        lda rt2
        clc
        adc hsh
        sta hsh
        lda rt2+1
        adc hsh+1
        sta hsh+1
        lda (sptr),y
        clc
        adc hsh
        sta hsh
        bcc +
        inc hsh+1
+       iny
        bne _h
_d      rts
; hash2: Y bytes at (sptr) -> hs2 = rol3(h) ^ c from $2c71, never 0
hash2   sty rt
        lda #$71
        sta hs2
        lda #$2c
        sta hs2+1
        ldy #0
_h      cpy rt
        beq _d
        ldx #3
-       lda hs2+1
        asl
        rol hs2
        rol hs2+1
        dex
        bne -
        lda (sptr),y
        eor hs2
        sta hs2
        iny
        bne _h
_d      lda hs2
        ora hs2+1
        bne +
        inc hs2
+       rts
; hash_txt: A = position in TXT, Y = length -> hsh
hash_txt
        clc
        adc #<TXT
        sta sptr
        lda #>TXT
        adc #0
        sta sptr+1
        jmp hash1
; row_reu: hsh & mask, X = shift -> rg_reu = (value << X) + A * 65536
row_reu pha
        lda hsh
        sta rg_reu
        lda #0
        sta rg_reu+2
-       asl rg_reu
        rol rg_reu+1
        rol rg_reu+2
        dex
        bne -
        pla
        clc
        adc rg_reu+2
        sta rg_reu+2
        rts

; ---------------------------------------------------------------- the network picker
; route: the words and word pairs of TXT, hashed into 8192 rows of signed bytes, added up per
; class with the biases; the first largest sum wins -> A (0..NDAY-1 a network, NDAY = stay)
route   ldx #NROUTE-1
-       lda RBIASL,x
        sta ACCL,x
        lda RBIASH,x
        sta ACCH,x
        dex
        bpl -
        lda #0
        sta wk
_rw     lda wk
        cmp nw
        beq _pr
        tax
        ldy WLN,x
        lda WST,x
        jsr hash_txt
        jsr add_row
        inc wk
        bne _rw
_pr     lda #0
        sta wk
_rp     ldx wk
        inx
        cpx nw
        bcs _mx
        lda WST,x               ; from the first word to the end of the second
        clc
        adc WLN,x
        ldx wk
        sec
        sbc WST,x
        tay
        lda WST,x
        jsr hash_txt
        jsr add_row
        inc wk
        bne _rp
_mx     lda #0
        sta rt3
        ldx #1
_m      ldy rt3
        lda ACCL,x
        sec
        sbc ACCL,y
        sta rt
        lda ACCH,x
        sbc ACCH,y
        bvc +
        eor #$80
+       bmi _no
        bne _yes
        lda rt
        beq _no
_yes    stx rt3
_no     inx
        cpx #NROUTE
        bne _m
        .if SCRIPT
        lda rt3
        clc
        adc #<$5000
        ldx #>$5000
        jsr log_put
        .endif
        lda rt3
        rts
add_row lda hsh+1
        and #>(8192-1)
        sta rg_reu+1
        lda #ROUTER_REU >> 16
        ldx #5
        jsr row_reu
        lda #<RRB
        sta rg_c64
        lda #>RRB
        sta rg_c64+1
        lda #NROUTE
        sta rg_len
        lda #0
        sta rg_len+1
        jsr reu_get
        ldx #NROUTE-1
-       ldy #0
        lda RRB,x
        bpl +
        dey
+       clc
        adc ACCL,x
        sta ACCL,x
        tya
        adc ACCH,x
        sta ACCH,x
        dex
        bpl -
        rts
        .cerror ROUTER_REU & $ffff, "picker rows must start on a bank"

; ---------------------------------------------------------------- the spelling help
; lookup: Y letters at (sptr) -> hs2 = their check, SPB = their bucket (5 entries of 6 bytes:
; check lo, check hi, position of the letter left out (255 = the word itself, 254 = a short
; form), that letter, word number lo, hi)
lookup  sty wl2
        jsr hash1
        ldy wl2
        jsr hash2
        lda hsh+1
        and #>(16384-1)
        sta rg_reu+1
        lda #SPELL_REU >> 16
        ldx #5
        jsr row_reu
        lda #<SPB
        sta rg_c64
        lda #>SPB
        sta rg_c64+1
        lda #30
        sta rg_len
        lda #0
        sta rg_len+1
        jmp reu_get
        .cerror SPELL_REU & $ffff, "spelling table must start on a bank"
entry_match                     ; C=1 if entry X of SPB has the check hs2
        lda SPB,x
        cmp hs2
        bne +
        lda SPB+1,x
        cmp hs2+1
        bne +
        sec
        rts
+       clc
        rts
take_min                        ; bestw := the smaller of bestw and the word of entry X
        lda SPB+5,x
        cmp bestw+1
        bcc +
        bne ++
        lda SPB+4,x
        cmp bestw
        bcs ++
+       lda SPB+4,x
        sta bestw
        lda SPB+5,x
        sta bestw+1
+       rts
get_word                        ; A/X = word number -> WBUF (length, letters); C=1
        sta hsh
        stx rg_reu+1
        lda #WORDS_REU >> 16
        ldx #4
        jsr row_reu
        lda #<WBUF
        sta rg_c64
        lda #>WBUF
        sta rg_c64+1
        lda #16
        sta rg_len
        lda #0
        sta rg_len+1
        jsr reu_get
        sec
        rts
        .cerror WORDS_REU & $ffff, "dictionary must start on a bank"
all_letters                     ; C=1 if the wl characters at (wp) are letters or '
        ldy #0
-       lda (wp),y
        cmp #$27
        beq +
        cmp #'a'
        bcc _no
        cmp #'z'+1
        bcs _no
+       iny
        cpy wl
        bne -
        sec
        rts
_no     clc
        rts
word_ptr                        ; X = word -> wp, wl
        lda WLN,x
        sta wl
        lda WST,x
        clc
        adc #<TXT
        sta wp
        lda #>TXT
        adc #0
        sta wp+1
        rts

; spell_word: word wk of TXT. C=0: keep it as typed. C=1: use the dictionary word in WBUF.
; Known words and protected words stay. A short form becomes its word. Otherwise the most common
; dictionary word one typing mistake away (a letter missing, one too many, one wrong, two swapped).
spell_word
        ldx wk
        lda PROT,x
        bne _keep
        lda WLN,x
        cmp #16
        bcs _keep
        jsr word_ptr
        lda #$ff
        sta bestw+1
        lda wp
        sta sptr
        lda wp+1
        sta sptr+1
        ldy wl
        jsr lookup
        ldx #0
_e1     jsr entry_match
        bcc _n1
        lda SPB+2,x
        cmp #255
        beq _keep
        cmp #254
        beq _alias
        jsr take_min
_n1     txa
        clc
        adc #6
        tax
        cpx #30
        bcc _e1
        lda wl
        cmp #3
        bcc _fin
        jsr all_letters
        bcc _fin
        lda #0
        sta spos
_dj     ldy #0                  ; DBUF = the word without letter spos
        ldx #0
-       cpy spos
        beq +
        lda (wp),y
        sta DBUF,x
        inx
+       iny
        cpy wl
        bne -
        lda #<DBUF
        sta sptr
        lda #>DBUF
        sta sptr+1
        ldy wl
        dey
        jsr lookup
        ldx #0
_e2     jsr entry_match
        bcc _n2
        lda SPB+2,x
        cmp #255
        beq _t2
        cmp #254
        beq _n2
        sec
        sbc spos
        beq _t2
        cmp #1
        beq _adj
        cmp #$ff
        bne _n2
_adj    ldy spos
        lda (wp),y
        cmp SPB+3,x
        bne _n2
_t2     jsr take_min
_n2     txa
        clc
        adc #6
        tax
        cpx #30
        bcc _e2
        inc spos
        lda spos
        cmp wl
        bcc _dj
_fin    lda bestw+1
        cmp #$ff
        beq _keep
        lda bestw
        ldx bestw+1
        jmp get_word
_alias  lda SPB+4,x
        pha
        lda SPB+5,x
        tax
        pla
        jmp get_word
_keep   clc
        rts

; spell_line: TXT := its words after the spelling help, as long as they fit in CAP
spell_line
        lda #' '
        sta TXTN
        lda #1
        sta tn
        lda #0
        sta wk
_sw     lda wk
        cmp nw
        beq _done
        jsr spell_word
        bcs _new
        ldx wk
        jsr word_ptr
        lda wl
        sta rt
        lda wp
        sta rt2
        lda wp+1
        sta rt2+1
        jmp _app
_new    lda WBUF
        sta rt
        lda #<(WBUF+1)
        sta rt2
        lda #>(WBUF+1)
        sta rt2+1
_app    ldx tn                  ; new length: tn + space (if not the first) + word
        cpx #2
        lda rt
        adc tn
        cmp #CAP+2
        bcs _done               ; does not fit: the rest of the line is dropped
        ldx tn
        cpx #2
        bcc +
        lda #' '
        sta TXTN,x
        inx
+       ldy #0
-       cpy rt
        beq +
        lda (rt2),y
        sta TXTN,x
        inx
        iny
        bne -
+       stx tn
        inc wk
        jmp _sw
_done   ldx tn
        stx tlen
        dex
-       lda TXTN,x
        sta TXT,x
        dex
        bpl -
        jmp split

; ---------------------------------------------------------------- facts in a line
; find_pats: (pp) = patterns (.null each, 0 at the end) -> A = position in TXT after the first
; one found (in list order, each at its first place) and rt3 = its number; A = $ff: none
find_pats
        lda #0
        sta rt3
_pat    ldy #0
        lda (pp),y
        beq _none
        lda #0
        sta tpos
_pos    ldx tpos
        ldy #0
-       lda (pp),y
        beq _found
        cpx tlen
        bcs _nom
        cmp TXT,x
        bne _nom
        inx
        iny
        bne -
_nom    inc tpos
        lda tpos
        cmp tlen
        bcc _pos
        ldy #0
-       lda (pp),y
        beq +
        iny
        bne -
+       iny
        tya
        clc
        adc pp
        sta pp
        bcc +
        inc pp+1
+       inc rt3
        jmp _pat
_found  txa
        rts
_none   lda #$ff
        rts
; word_at: A = position in TXT -> X = the word that starts there ($ff: none)
word_at sta rt
        ldx #0
-       cpx nw
        beq +
        lda WST,x
        cmp rt
        beq ++
        inx
        bne -
+       ldx #$ff
+       rts
; rest_to: A = position in TXT, (rt2) = buffer -> A = length of the rest of the line copied
; there: at most 23 characters, cut at a space
rest_to sta rt
        lda tlen
        sec
        sbc rt
        cmp #24
        bcc _c
        ldy #23
-       tya
        clc
        adc rt
        tax
        lda TXT,x
        cmp #' '
        beq +
        dey
        bne -
        ldy #23
+       tya
_c      sta rt+1
        ldx rt
        ldy #0
-       cpy rt+1
        beq +
        lda TXT,x
        sta (rt2),y
        inx
        iny
        bne -
+       lda rt+1
        rts

; facts_find: on the line before the spelling help. "my name is x", "call me x": x is the name;
; "i'm x", "i am x": x is a name candidate if the dictionary does not know it (it counts once the
; answer says the name). "i live in ...": the rest is the home. Those words keep their spelling
; (as lex.protect).
facts_find
        lda #0
        sta candlen
        ldx #31
-       sta PROT,x
        dex
        bpl -
        lda #<name_pats
        sta pp
        lda #>name_pats
        sta pp+1
        jsr find_pats
        cmp #$ff
        beq _home
        jsr word_at
        cpx #$ff
        beq _home
        lda #1
        sta PROT,x
        stx wk
        lda WLN,x
        cmp #16
        bcs _home
        jsr word_ptr
        jsr all_letters
        bcc _home
        lda rt3
        cmp #2
        bcc _fact
        lda wp                  ; "i'm x", "i am x": a word the dictionary knows is no name
        sta sptr
        lda wp+1
        sta sptr+1
        ldy wl
        jsr lookup
        ldx #0
-       jsr entry_match
        bcc +
        lda SPB+2,x
        cmp #255
        bne +
        lda SPB+3,x             ; 0 (a word) or 2 (a thing): a known word is no name; 1: one of the names
        and #1
        beq _home
+       txa
        clc
        adc #6
        tax
        cpx #30
        bcc -
        ldy #0                  ; a candidate: it counts once the answer says the name
-       lda (wp),y
        sta CAND,y
        iny
        cpy wl
        bne -
        sty candlen
        jmp _home
_fact   ldy #0                  ; "my name is x", "call me x": noted at once
-       lda (wp),y
        sta FACTS+F_NAME+1,y
        iny
        cpy wl
        bne -
        sty FNAMEL
        jsr facts_save
_home   lda #<home_pats
        sta pp
        lda #>home_pats
        sta pp+1
        jsr find_pats
        cmp #$ff
        beq _r
        jsr word_at
        cpx #$ff
        beq _r
        stx wk
        lda #1
-       sta PROT,x
        inx
        cpx nw
        bcc -
        lda #<(FACTS+F_HOME+1)
        sta rt2
        lda #>(FACTS+F_HOME+1)
        sta rt2+1
        ldx wk
        lda WST,x
        jsr rest_to
        sta FACTS+F_HOME
        jmp facts_save
_r      rts
; name_keep: every word that is the name in the diary keeps its spelling (as lex.Lex.spell with a name)
name_keep
        lda FNAMEL
        beq _r
        ldx #0
_w      cpx nw
        bcs _r
        lda WLN,x
        cmp FNAMEL
        bne _n
        stx wk
        ldy WST,x
        ldx #0
-       lda TXT,y
        cmp FNAMEL+1,x
        bne _no
        iny
        inx
        cpx FNAMEL
        bne -
        ldx wk
        lda #1
        sta PROT,x
        bne _n
_no     ldx wk
_n      inx
        bne _w
_r      rts
; find_like: on the spelled line: "i like ..." -> the rest is something the user likes
find_like
        lda #<like_pats
        sta pp
        lda #>like_pats
        sta pp+1
        jsr find_pats
        cmp #$ff
        beq +
        pha
        lda #<(FACTS+F_LIKE+1)
        sta rt2
        lda #>(FACTS+F_LIKE+1)
        sta rt2+1
        pla
        jsr rest_to
        sta FACTS+F_LIKE
        jmp facts_save
+       rts
name_pats .null " my name is "
        .null " call me "
        .null " i'm "
        .null " i am "
        .byte 0
home_pats .null " i live in "
        .null " i am from "
        .null " i'm from "
        .null " i come from "
        .byte 0
like_pats .null " i like "
        .null " i love "
        .null " i enjoy "
        .byte 0

; ---------------------------------------------------------------- the sheep (IRQ)
; While asleep a tiny sheep trots along the dotted line now and then, with a big jump in the
; middle, where it is counted.
sheep   lda scmode              ; 2, 3, 4: asleep
        cmp #2
        bcs _on
        lda #<400               ; awake: the first sheep comes 8 s after falling asleep
        sta shwait
        lda #>400
        sta shwait+1
        lda shon
        beq +
        lda #0
        sta shon
        sta $d015
+       rts
_on     lda shon
        bne _mv
        lda shwait
        bne +
        lda shwait+1
        beq _go
        dec shwait+1
+       dec shwait
        rts
_go     lda #1
        sta shon
        lda #0
        sta shx
        sta shx+1
        rts
_mv     inc shx
        bne +
        inc shx+1
+       lda shx+1
        beq _dr
        lda shx
        cmp #<368
        bcc _dr
        lda #0                  ; off the right edge: the next one comes in 15-20 s
        sta shon
        sta $d015
        lda rng8
        sta shwait
        lda #3
        sta shwait+1
        rts
_dr     lda shx
        sta $d000
        lda shx+1
        sta $d010
        bne _sm
        lda shx
        sec
        sbc #168
        bcc _sm
        cmp #48
        bcs _sm
        tax
        lda hop_big,x
        jmp _y
_sm     lda shx
        and #15
        tax
        lda hop_small,x
_y      eor #$ff
        sec
        adc #SHEEP_Y
        sta $d001
        lda shx
        lsr
        lsr
        lsr
        and #1
        ora #SPR0
        sta SCREEN+$3f8
        lda nightf              ; no sheep in night mode
        eor #1
        sta $d015
        lda shx+1               ; counted at the top of the jump
        bne +
        lda shx
        cmp #192
        bne +
sheep_top
        inc FACTS+F_SHEEP
        bne +
        inc FACTS+F_SHEEP+1
+       rts
hop_small .byte 0, 1, 2, 2, 3, 3, 3, 3, 3, 3, 2, 2, 1, 0, 0, 0
hop_big .byte 0, 1, 2, 3, 4, 5, 5, 6, 7, 7, 8, 9, 9, 10, 10, 10, 11, 11, 11, 12, 12, 12, 12, 12
        .byte 12, 12, 12, 12, 12, 11, 11, 11, 10, 10, 10, 9, 9, 8, 7, 7, 6, 5, 5, 4, 3, 2, 1, 0

; ---------------------------------------------------------------- the network tables, strings
        .include "model16_data.inc"
dry_l   .byte <s_dry0, <s_dry1, <s_dry2, <s_dry3, <s_dry4, <s_dry5, <s_dry6, <s_dry7
dry_h   .byte >s_dry0, >s_dry1, >s_dry2, >s_dry3, >s_dry4, >s_dry5, >s_dry6, >s_dry7
s_dry0  .null "now with twenty opinions at once."
s_dry1  .null "sixteen megabytes of daydreams."
s_dry2  .null "twenty one brains. still no hands."
s_dry3  .null "no cloud was harmed in this boot."
s_dry4  .null "it counts sheep in binary."
s_dry5  .null "more memory, same old bugs."
s_dry6  .null "8 bits per thought. no refunds."
s_dry7  .null "warning: may talk in its sleep."
s_small  .null "small"
s_need16 .null "this is the 16 mb version: it needs a 16 mb reu. the 1 mb version runs with less."
s_weights .null "cortex 20 x 729k weights, 8 bit "
s_lex    .null "lexicon "
s_lex2   .null " words, 512 pieces "
s_diary  .null "diary  "
s_lines  .null " lines, "
s_dreams .null " dreams "
s_nomodel .null "the reu does not hold the dream image of this version. load dream-state-16mb.reu into the reu (ultimate menu: load into reu) and start this again."
s_forget .null "memory and diary cleared. who are you?"
s_mystery .null " a mystery"
s_nothing .null " nothing yet"
s_topics0 .null " nothing much yet"
s_and    .null " and"


; ---------------------------------------------------------------- scripted session (SCRIPT=1)
; lines to type, $01 = fall asleep (wake after SCRIPT_DREAMS dreams), 0 = end. The log goes to
; the REU: LOG_REU (16-bit entries, $ffff after the last), SUM_REU, SEED_REU.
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
        jsr q_flush
        lda #$aa
        sta $cff4
        jmp done
log_feed
        lda tok
        ldx tok+1
        jmp log_put
log_sample
        ldy #3
-       lda seed,y
        sta LOGB,y
        dey
        bpl -
        lda seedp               ; SEED_REU + 4 * entry
        sta rg_reu
        lda seedp+1
        asl rg_reu
        rol
        asl rg_reu
        rol
        clc
        adc #>SEED_REU
        sta rg_reu+1
        lda #SEED_REU >> 16
        sta rg_reu+2
        lda #4
        jsr log_w
        inc seedp
        bne +
        inc seedp+1
+       lda kT                  ; $8000 | K << 9 | id
        asl
        ora res+1
        ora #$80
        tax
        lda res
log_put sta LOGB                ; A/X = entry, then the end mark
        stx LOGB+1
        lda #$ff
        sta LOGB+2
        sta LOGB+3
        lda logp                ; LOG_REU + 2 * entry
        asl
        sta rg_reu
        lda logp+1
        rol
        clc
        adc #>LOG_REU
        sta rg_reu+1
        lda #LOG_REU >> 16
        sta rg_reu+2
        lda #4
        jsr log_w
        inc logp
        bne +
        inc logp+1
+       rts
log_w   sta rg_len
        lda #0
        sta rg_len+1
        lda #<LOGB
        sta rg_c64
        lda #>LOGB
        sta rg_c64+1
        jmp reu_put
log_sum lda #0                  ; s = rol16(s) + h[i] over the 256 units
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
        lda sum
        sta LOGB
        lda sum+1
        sta LOGB+1
        lda sump                ; SUM_REU + 2 * entry
        asl
        sta rg_reu
        lda sump+1
        rol
        clc
        adc #>SUM_REU
        sta rg_reu+1
        lda #SUM_REU >> 16
        sta rg_reu+2
        lda #2
        jsr log_w
        inc sump
        bne +
        inc sump+1
+       rts
        .cerror (LOG_REU | SUM_REU | SEED_REU) & $ff, "logs must start on a page"
script  .include "script16.inc"
        .else
script  = 0
        .endif

hi_end
        .cerror * > $fffa, "the code for $e800 reaches the vectors: ", *
        .here
