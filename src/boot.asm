; =============================================================================================
;  DREAM STATE - disk loader
;
;  Puts the 750 KB REU image (neural network + program) from the D81 into the REU and starts it.
;  If the right image is already in the REU (checksum), nothing is loaded and it starts at once.
;
;  The 1581 gets its own code (drv): it reads whole tracks into the track cache and clocks the
;  bytes out two bits at a time over CLK and DATA. The C64 starts every byte by letting go of
;  DATA, so nothing but the 30 us within one byte depends on timing, and other devices on the
;  bus are never disturbed (ATN is not used). The C64 side runs at 1 MHz; bad lines are switched
;  off on an Ultimate 64 ($D031 bit 7) and avoided by looking at the raster everywhere else.
;
;  disk.inc comes from tools/mkdisk.py: IMG_PAGES, IMG_SUM, MAIN_PAGE, MAIN_LEN, MAIN_START
; =============================================================================================
        .include "version.inc"
        .include "disk.inc"
        .weak
FASTTEST = 0                    ; 1 = use the U64 byte loop in VICE (screen off: no bad lines there either)
        .endweak
        .cerror IMG_PAGES > $0bff, "the image covers the byte that check_reu writes"

SCR     = $0400
COL     = $d800
CHR     = $3800                 ; our font while loading (MAIN ends below $3800)
BUF     = $3700                 ; one page
STUB    = $0334                 ; the last few instructions run here while MAIN overwrites us

LISTEN_LOW = $23                ; $dd00: VIC bank 0, DATA low  = "wait"
LISTEN_GO  = $03                ; $dd00: VIC bank 0, all lines released = "send the next byte"

C_BRIGHT = 13
C_DIM   = 5
OKCOL   = 35

; KERNAL
SETMSG  = $ff90
SETLFS  = $ffba
SETNAM  = $ffbd
OPEN    = $ffc0
CLOSE   = $ffc3
CHKIN   = $ffc6
CHKOUT  = $ffc9
CLRCHN  = $ffcc
CHRIN   = $ffcf
CHROUT  = $ffd2
READST  = $ffb7

; zero page (BASIC's, we never go back)
dst     = $10                   ; 2  screen pointer
src     = $12                   ; 2
clr     = $14                   ; 2  colour pointer
pcol    = $16
dev     = $17
prow    = $2c                   ; row written last
turbo   = $18                   ; 1 = U64 turbo registers are there
page    = $19                   ; 2  page counter of the checksum
sum     = $1b                   ; 2
acc     = $1d                   ; 2  progress bar accumulator
bar     = $1f                   ; cells filled
pos     = $20                   ; 3  REU address of the next byte = bytes received
n       = $23
msgi    = $24                   ; next message
tmp     = $25                   ; 2
rain    = $27
from    = $28                   ; where the received block starts in BUF
tries   = $29
blk     = $2a                   ; 2  blocks received

        * = $0801
        .word (+), 2027
        .text $9e, format("%d", start), ":", $8f, " DREAM STATE - CREATED BY AI", 0
+       .word 0

start   cld
        lda #0
        sta $d020
        sta $d021
        jsr SETMSG              ; no KERNAL messages
        lda $ba                 ; the drive we came from
        cmp #8
        bcs +
        lda #8
+       sta dev
        ; U64 turbo registers? $D031 then reads back what was written. 1 MHz for the serial bus
        lda #0
        sta turbo
        sta $d031
        lda $d031
        bne +
        inc turbo
+       .if FASTTEST
        lda #1
        sta turbo
        .endif
        jsr screen
        jsr check_reu
        bcs +
        #at 17, s_noreu
        jmp halt
+       lda $cb                 ; SPACE held down: load again in any case
        cmp #60
        beq _load
        #at 17, s_look
        jsr check_image
        beq run_it
_load   #at 17, s_drive
        jsr find_1581
        bcs +
        #at 19, s_no1581
        jmp halt
+       jsr status_ok
        #at 18, s_send
        jsr start_drive
        jsr receive
        bcc +
        #at 21, s_rderr
        jmp halt
+       #at 21, s_verify
        jsr check_image
        beq run_it
        #at 21, s_bad
halt    jmp halt

run_it    #at 21, s_wake
        ; hand over: a stub outside of the program area fetches MAIN from the REU and starts it
        sei
        ldx #stub_end-stub-1
-       lda stub,x
        sta STUB,x
        dex
        bpl -
        lda #$35
        sta $01
        lda #$7f
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #<$0801             ; REU -> $0801
        sta $df02
        lda #>$0801
        sta $df03
        lda #0
        sta $df04
        sta $df0a
        lda #<MAIN_PAGE
        sta $df05
        lda #>MAIN_PAGE
        sta $df06
        lda #<MAIN_LEN
        sta $df07
        lda #>MAIN_LEN
        sta $df08
        jmp STUB
stub    lda #$91
        sta $df01
-       bit $df00
        bvc -
        jmp MAIN_START
stub_end

; ---------------------------------------------------------------------------------------------
; text
at      .macro row, text
        lda #<\text
        ldy #>\text
        ldx #\row
        jsr puts
        .endm

; puts: text A/Y at the start of row X; $01 = bright, $02 = dim, $0d = next row, 0 = end
puts    sta src
        sty src+1
        lda #C_DIM
        sta pcol
        jsr emptyrow
_pl     ldy #0
        lda (src),y
        beq _done
        inc src
        bne +
        inc src+1
+       cmp #$0d
        beq _nl
        cmp #3
        bcs _ch
        tay
        lda _cols-1,y
        sta pcol
        bne _pl
_ch     sta (dst),y
        lda pcol
        sta (clr),y
        inc dst
        inc clr
        bne _pl
        inc dst+1
        inc clr+1
        bne _pl
_nl     inx
        jsr emptyrow
        jmp _pl
_done   stx prow
        rts
_cols   .byte C_BRIGHT, C_DIM

; emptyrow: clear row X and point dst/clr at it
emptyrow
        jsr rowptr
        ldy #39
        lda #' '
-       sta (dst),y
        dey
        bpl -
        rts

; rowptr: dst/clr = start of row X (X is kept)
rowptr  lda rowl,x
        sta dst
        sta clr
        lda rowh,x
        sta dst+1
        and #3
        ora #>COL
        sta clr+1
        rts
rowl    .byte <(SCR + 40 * range(25))
rowh    .byte >(SCR + 40 * range(25))

; status_ok: "ok" at the end of the row that was written last
status_ok
        ldx prow
        lda dst                 ; fill with dots up to OKCOL
        sec
        sbc rowl,x
        tay
        jsr rowptr
-       cpy #OKCOL
        bcs +
        lda #'.'
        sta (dst),y
        lda #C_DIM
        sta (clr),y
        iny
        bne -
+       lda #'o'
        sta (dst),y
        lda #C_BRIGHT
        sta (clr),y
        iny
        sta (clr),y
        lda #'k'
        sta (dst),y
        rts

; ---------------------------------------------------------------------------------------------
; screen: font, colours, header, logo, credits
screen  lda #$0b
        sta $d011
        ldx #0
-       lda font,x
        sta CHR,x
        eor #$ff
        sta CHR+$400,x
        lda font+$100,x
        sta CHR+$100,x
        eor #$ff
        sta CHR+$500,x
        lda font+$200,x
        sta CHR+$200,x
        eor #$ff
        sta CHR+$600,x
        lda font+$300,x
        sta CHR+$300,x
        eor #$ff
        sta CHR+$700,x
        lda #' '
        sta SCR,x
        sta SCR+$100,x
        sta SCR+$200,x
        sta SCR+$2e8,x
        lda #C_DIM
        sta COL,x
        sta COL+$100,x
        sta COL+$200,x
        sta COL+$2e8,x
        inx
        bne -
        lda #$1e                ; screen $0400, font $3800
        sta $d018
        lda #$c8
        sta $d016
        ldx #39
-       lda s_head,x
        ora #$80
        sta SCR,x
        lda #C_BRIGHT
        sta COL,x
        lda #2                  ; dotted lines around the weight stream
        sta SCR+22*40,x
        sta SCR+24*40,x
        dex
        bpl -
        ; the logo: two words in block letters, one bit per cell
        ldx #0
_lr     stx tmp
        txa                     ; rows 2-6 and 8-12
        clc
        adc #2
        cmp #7
        bcc +
        adc #0                  ; (carry set: one empty row between the words)
+       tax
        jsr rowptr
        lda dst                 ; 32 cells, centred
        clc
        adc #4
        sta dst
        sta clr
        ldx tmp
        txa
        asl
        asl                     ; four bytes per row
        tax
        ldy #0
_lb     lda logo,x
        sta tmp+1
        lda #8
        sta n
_lc     asl tmp+1
        bcc +
        lda #3
        sta (dst),y
        lda #C_BRIGHT
        sta (clr),y
+       iny
        dec n
        bne _lc
        inx
        cpy #32
        bne _lb
        ldx tmp
        inx
        cpx #10
        bne _lr
        #at 14, s_by
        lda #$1b
        sta $d011
        rts

; ---------------------------------------------------------------------------------------------
; the REU
; check_reu: C = 1 if there is a REU of at least 1 MB (banks 3 and 11 are different memory)
check_reu
        lda $df00               ; clear an old end-of-block bit
        lda #$5a
        sta $df04
        lda #$a5
        sta $df05
        lda $df04
        cmp #$5a
        bne _no
        lda $df05
        cmp #$a5
        bne _no
        lda #$03                ; old := ($03ff00)
        ldx #$91
        ldy #<(rt4)
        jsr _one
        lda rt4                  ; ($0bff00) := not old   (behind the end of the image)
        eor #$ff
        sta rt4+1
        lda #$0b
        ldx #$90
        ldy #<(rt4+1)
        jsr _one
        lda #$03                ; still the old value there? then it is not a mirror
        ldx #$91
        ldy #<(rt4+2)
        jsr _one
        lda #$0b
        ldx #$91
        ldy #<(rt4+3)
        jsr _one
        lda rt4
        cmp rt4+2
        bne _no
        eor #$ff
        cmp rt4+3
        bne _no
        sec
        rts
_no     clc
        rts
_one    sta $df06               ; one byte between REU A:$ff00 and page(rt4):Y, command X
        lda #$ff
        sta $df05
        lda #0
        sta $df04
        sta $df08
        sta $df0a
        lda #1
        sta $df07
        sty $df02
        lda #>rt4
        sta $df03
        stx $df01
        ; fall through
; reuwait: until the transfer is done (on the U64 the DMA starts a little after the write)
reuwait bit $df00
        bvc reuwait
        rts
        .align 4
rt4      .fill 4

; check_image: Z = 1 if the REU holds our image: magic, then a checksum over all pages
; (each page: 8-bit sum with end-around carry; pages: 16-bit rotate and add)
check_image
        lda #0
        sta page
        sta page+1
        sta sum
        sta sum+1
        sta $df04
        sta $df0a
        lda turbo               ; the CPU may run at full speed here
        beq +
        lda #$8f
        sta $d031
+       ldy #0                  ; (the KERNAL interrupt stays on, it does not touch the REU)
_pg     lda #<BUF
        sta $df02
        lda #>BUF
        sta $df03
        lda #0
        sta $df07
        sta $df04
        lda page
        sta $df05
        lda page+1
        sta $df06
        lda #1
        sta $df08
        lda #$91
        sta $df01
        jsr reuwait
        lda page
        ora page+1
        bne +
        ldx #7                  ; first page: the magic word, to fail quickly
-       lda BUF,x
        cmp s_magic,x
        bne _bad
        dex
        bpl -
+       ldy #0
        tya
        clc
-       adc BUF,y
        iny
        bne -                   ; (iny and bne leave the carry alone)
        adc #0
        sta tmp
        asl sum
        rol sum+1
        lda sum                 ; + old bit 15 + page sum
        adc tmp
        sta sum
        bcc +
        inc sum+1
+       inc page
        bne +
        inc page+1
+       lda page
        cmp #<IMG_PAGES
        bne _pg
        lda page+1
        cmp #>IMG_PAGES
        bne _pg
        lda sum
        cmp #<IMG_SUM
        bne _bad
        lda sum+1
        cmp #>IMG_SUM
_bad    php
        lda turbo
        beq +
        lda #0                  ; back to 1 MHz for the serial bus
        sta $d031
+       plp
        rts

; ---------------------------------------------------------------------------------------------
; the drive
; find_1581: C = 1 if the device is a 1581: its ROM has "jmp $959d" at $ff54
find_1581
        lda #0
        jsr SETNAM
        lda #15
        ldx dev
        ldy #15
        jsr SETLFS
        jsr OPEN
        bcs _no
        ldx #<c_mr
        ldy #>c_mr
        lda #6
        jsr command
        ldx #15
        jsr CHKIN
        bcs _no
        ldx #0
-       jsr CHRIN
        cmp s_rom,x
        bne _noc
        inx
        cpx #3
        bne -
        jsr CLRCHN
        sec
        rts
_noc    jsr CLRCHN
_no     clc
        rts
c_mr    .text "M-R", $54, $ff, 3
s_rom   .byte $4c, $9d, $95

; command: send A bytes from X/Y to the command channel
command stx src
        sty src+1
        sta n
        ldx #15
        jsr CHKOUT
        bcs +                   ; no such device (the output is still the screen)
        ldy #0
-       lda (src),y
        jsr CHROUT
        iny
        cpy n
        bne -
+       jmp CLRCHN

; start_drive: upload the drive code in pieces of 32 bytes and run it
start_drive
        lda #<drv_code
        sta _from+1
        lda #>drv_code
        sta _from+2
        lda #<DRV
        sta c_mw+3
        lda #>DRV
        sta c_mw+4
        lda #(drv_end - drv_code + 31) / 32
        sta tries
_mw     ldx #31
_from   lda $ffff,x
        sta c_mw+6,x
        dex
        bpl _from
        ldx #<c_mw
        ldy #>c_mw
        lda #38
        jsr command
        lda _from+1
        clc
        adc #32
        sta _from+1
        bcc +
        inc _from+2
+       lda c_mw+3
        clc
        adc #32
        sta c_mw+3
        bcc +
        inc c_mw+4
+       dec tries
        bne _mw
        ldx #<c_me
        ldy #>c_me
        lda #5
        jmp command
c_mw    .text "M-W", 0, 0, 32
        .fill 32
c_me    .text "M-E", <DRV, >DRV

; ---------------------------------------------------------------------------------------------
; receive: the file, block by block, into the REU from address 0.   C = 1 on a read error
receive sei
        lda #LISTEN_LOW
        sta $dd00
        lda turbo               ; U64: bad lines off, still 1 MHz; the raster test is not needed
        beq +
        lda #$80
        sta $d031
        .if FASTTEST
        lda #$0b
        sta $d011
        .endif
+       lda #0
        sta $df08
        sta $df0a
        sta acc
        sta acc+1
        sta bar
        sta pos
        sta pos+1
        sta pos+2
        sta msgi
        sta blk
        sta blk+1
        ldx #39                 ; an empty bar
        lda #10
-       sta SCR+19*40,x
        dex
        bpl -
        ldx #0                  ; give the drive time to start: at least 100 ms
        ldy #80
-       dex
        bne -
        dey
        bne -
_block  bit $dd00               ; CLK goes high when the drive has a block ready
        bvs _ready
        lda $d012               ; the drive is reading a track: keep the screen alive
        bne _block
        jsr idle
        jmp _block
_ready  ldy #$ff                ; the first byte: how many follow
        jsr getbytes
        lda BUF+$ff
        beq _eof
        cmp #$ff
        beq _err
        sta n
        eor #$ff
        tay
        iny                     ; Y = 256 - n: the block ends at the end of the page
        sty from
        jsr getbytes
        jsr store
        jsr progress
        jmp _block
_err    sec
        .byte $24
_eof    clc
        php
        lda turbo
        beq +
        lda #0
        sta $d031
+       lda #$07                ; let go of the bus
        sta $dd00
        plp                     ; (also brings the interrupt flag back: still set)
        cli
        rts

; store: the n bytes BUF+from..BUF+255 -> REU at 'pos'. The address is written for every transfer
; and a transfer never crosses a page: REU address counters may wrap at 512 KB
store   lda #>BUF
        sta $df03
        lda n
        sta tmp
_part   lda #0                  ; up to the end of the REU page...
        sec
        sbc pos
        beq _all
        cmp tmp
        bcc _go
_all    lda tmp                 ; ...or all that is left
_go     sta $df07
        sta tmp+1
        lda from
        sta $df02
        clc
        adc tmp+1
        sta from
        lda pos
        sta $df04
        lda pos+1
        sta $df05
        lda pos+2
        sta $df06
        lda #$90
        sta $df01
        jsr reuwait
        lda pos
        clc
        adc tmp+1
        sta pos
        bcc +
        inc pos+1
        bne +
        inc pos+2
+       lda tmp
        sec
        sbc tmp+1
        sta tmp
        bne _part
        rts

; getbytes: Y..255 -> BUF,Y
rxbits  .macro
        lda #LISTEN_GO          ; let go of DATA: the drive starts the byte
        sta $dd00
        nop
        nop
        nop
        lda $dd00               ; 10 cycles later: bits 0 and 1
        lsr
        lsr
        eor $dd00               ; every 8 cycles two more
        lsr
        lsr
        eor $dd00
        lsr
        lsr
        eor $dd00
        ldx #LISTEN_LOW         ; busy
        stx $dd00
        eor #LISTEN_GO
        sta BUF,y
        iny
        .endm
        .align 128
getbytes
        lda turbo
        bne fast
safe    lda $d012               ; stay out of the two lines before a bad line: 68 cycles per byte
        and #6                  ; plus the waiting
        cmp #2
        beq safe
        #rxbits
        bne safe
        rts
fast    #rxbits                 ; no bad lines: 58 cycles per byte
        bne fast
        rts

; ---------------------------------------------------------------------------------------------
; progress: after every block of (usually) 254 bytes
progress
        inc blk
        bne +
        inc blk+1
+       lda blk                 ; the weight stream: 40 of the bytes that just came in, as bars
        and #3
        bne +
        ldy #39
-       lda BUF+200,y
        jsr level
        sta SCR+23*40,y
        dey
        bpl -
+       ; the bar: 40 cells for IMG_BLOCKS blocks
        lda acc
        clc
        adc #40
        sta acc
        bcc +
        inc acc+1
+       lda acc
        sec
        sbc #<IMG_BLOCKS
        tax
        lda acc+1
        sbc #>IMG_BLOCKS
        bcc _nobar
        stx acc
        sta acc+1
        ldy bar
        cpy #40
        bcs _nobar
        lda #3
        sta SCR+19*40,y
        lda #C_BRIGHT
        sta COL+19*40,y
        inc bar
        ; a new line of its dream every five cells
        lda bar
        sec
-       sbc #5
        beq _msg
        bcs -
        bcc _nobar
_msg    jmp message
_nobar  lda blk                 ; kilobytes, now and then
        and #3
        cmp #2
        bne +
        jmp kbytes
+       rts
level   eor #$80                ; signed weight -> glyph 17..24 (a bar of 1 to 8 pixels)
        lsr
        lsr
        lsr
        lsr
        lsr
        clc
        adc #17
        rts
; idle: move the weight stream to the left while the drive reads
idle    ldx #0
-       lda SCR+23*40+1,x
        sta SCR+23*40,x
        inx
        cpx #39
        bne -
        inc rain
        ldy rain
        lda BUF,y
        jsr level
        sta SCR+23*40+39
        rts

; kbytes: bytes / 1024 as three digits in row 18
kbytes  lda pos+1               ; (pos+2:pos+1) / 4
        sta tmp
        lda pos+2
        lsr
        ror tmp
        lsr
        ror tmp
        sta tmp+1
        ldx #0
_d100   lda tmp
        sec
        sbc #100
        tay
        lda tmp+1
        sbc #0
        bcc +
        sta tmp+1
        sty tmp
        inx
        bne _d100
+       txa
        ora #'0'
        sta SCR+18*40+30
        lda tmp
        ldx #0
-       cmp #10
        bcc +
        sbc #10
        inx
        bne -
+       ora #'0'
        sta SCR+18*40+32
        txa
        ora #'0'
        sta SCR+18*40+31
        rts

; message: the next line while loading
message ldx msgi
        lda msgl,x
        sta _ms+1
        lda msgh,x
        sta _ms+2
        inx
        cpx #msgl_end-msgl
        bcc +
        dex
+       stx msgi
        ldx #0
        ldy #0
_ms     lda $ffff,x
        bne +
        lda #' '
        dex
+       sta SCR+21*40,y
        inx
        iny
        cpy #40
        bne _ms
        rts

; ---------------------------------------------------------------------------------------------
; the 1581
DRV     = $0300
port    = $4001                 ; 0 DATA in, 1 DATA out, 2 CLK in, 3 CLK out, 4 ATN ack (kept 0)
zp      = $0b                   ; (track/sector slots of job buffers we do not use)
zcnt    = $0d
T0      = $0500                 ; byte -> port value for bits 1:0, 3:2, 5:4, 7:6
T1      = $0600
T2      = $0700
T3      = $0800
JOBBUF  = 6                     ; $0900; job slot $08, track/sector $17/$18
CACHE   = $0c                   ; page of the track cache: 20 sectors of one side

drv_code
        .logical DRV
        sei
        lda port
        pha
        lda #$08                ; CLK low: busy
        sta port
        ldx #0                  ; the four translation tables
_mk     txa
        and #3
        tay
        lda _pat,y
        sta T0,x
        txa
        lsr
        lsr
        pha
        and #3
        tay
        lda _pat,y
        sta T1,x
        pla
        lsr
        lsr
        pha
        and #3
        tay
        lda _pat,y
        sta T2,x
        pla
        lsr
        lsr
        tay
        lda _pat,y
        sta T3,x
        inx
        bne _mk
        ; look for the file in the directory (track 40, from sector 3)
        lda #40
        sta _trk
        lda #3
        sta _sec
_dir    jsr _get
        bcs _fail
        sta zp+1
        lda #0
        sta zp
_ent    ldy #5
        ldx #0
-       lda (zp),y
        cmp _name,x
        bne _next
        iny
        inx
        cpx #_name_end-_name
        bne -
        ldy #3
        lda (zp),y
        sta _trk
        iny
        lda (zp),y
        sta _sec
        ; send it block by block
_send   jsr _get
        bcs _fail
        sta zp+1
        sta _src+2
        ldy #0
        sty zp
        lda (zp),y              ; link: next track, next sector
        sta _ntrk
        iny
        lda (zp),y
        sta _nsec
        tax
        dex                     ; last block: the "sector" is the index of its last byte
        txa
        ldx _ntrk
        beq +
        lda #254
+       sta (zp),y              ; byte 1 := number of data bytes
        clc
        adc #1
        jsr _page
        lda _nsec
        sta _sec
        lda _ntrk
        sta _trk
        bne _send
        lda #0                  ; end of file
        beq _last
_next   lda zp
        clc
        adc #32
        sta zp
        bne _ent
        ldy #0                  ; (zp = 0 again) next directory sector
        lda (zp),y
        beq _fail
        sta _trk
        iny
        lda (zp),y
        sta _sec
        jmp _dir
_fail   lda #$ff
_last   ldy #9                  ; one block of one byte: 0 = end, $ff = error
        sty _src+2
        sta $0901
        sty zp+1
        ldy #0
        sty zp
        lda #1
        jsr _page
        lda #0                  ; let go of the bus and return to the DOS
        sta port
        sta _ctrk
        pla
        sta port
        cli
        rts

; _page: send A bytes from offset 1 of page zp+1
_page   sta zcnt
        lda #1
        sta _src+1
        tay
        lda (zp),y
        tax
        ldy T0,x
        lda #0                  ; CLK high: ready
        sta port
_byte   lda #1
        nop
        nop
-       bit port                ; until the C64 holds DATA low
        beq -
-       bit port                ; until it lets go
        bne -
        sty port                ; bits 1:0
        lda T1,x
        nop
        nop
        nop
        nop
        sta port                ; bits 3:2, 16 cycles = 8 us later
        lda T2,x
        nop
        nop
        nop
        nop
        sta port
        lda T3,x
        nop
        nop
        nop
        nop
        sta port
        inc _src+1              ; hold the last pair while the next byte is prepared
_src    ldx $0c01
        ldy T0,x
        dec zcnt
        beq +
        lda #0
        sta port
        beq _byte
+       lda #$08                ; busy
        sta port
        rts

; _get: page of sector _trk/_sec in the track cache -> A.  C = 1: read error
_get    ldx #0
        lda _sec
        cmp #20
        bcc +
        sbc #20
        inx
+       sta _s20
        lda _trk
        cmp _ctrk
        bne +
        cpx _cside
        beq _hit
+       stx _cside
        lda #5
        sta _try
_rd     lda _trk                ; the DOS reads the whole side into the cache
        sta $0b + 2 * JOBBUF
        sta _ctrk
        lda _sec
        sta $0c + 2 * JOBBUF
        cli
        lda #$80
        ldx #JOBBUF
        jsr $ff54
        sei
        cmp #2
        bcc _hit
        dec _try
        bne _rd
        lda #0
        sta _ctrk
        sec
        rts
_hit    lda _s20
        clc
        adc #CACHE
        rts

_pat    .byte $0a, $02, $08, $00 ; the lines are inverted: 0 = pull low. bit 1 DATA, bit 3 CLK
_name   .text "DREAM.REU", $a0
_name_end
_trk    .byte 0
_sec    .byte 0
_ntrk   .byte 0
_nsec   .byte 0
_ctrk   .byte 0
_cside  .byte 0
_s20    .byte 0
_try    .byte 0
        .cerror * > T0, "drive code too long"
        .here
drv_end

; ---------------------------------------------------------------------------------------------
s_magic .text "DRMSTATE"
s_head  .text " DREAM STATE ", VERSION, " // LOADING"
        .fill s_head + 40 - *, ' '
s_by    .text 2, "neural resident for the c64 ultimate", $0d
        .text 1, "created by AI: code, model and words", 0
s_look  .text 2, "looking for a cortex in the reu...", 0
s_noreu .text 1, "no ram expansion of 1 mb or more.", $0d
        .text 2, "ultimate menu: f2 > c64 and cartridge", $0d
        .text 2, "settings > ram expansion unit: enabled.", 0
s_drive .text 2, "drive  1581 ", 0
s_send  .text 2, "cortex on its way to the reu:   0 kb", 0
s_no1581 .text 1, "this disk needs a 1581 drive.", $0d
        .text 2, "ultimate menu: set drive a to 1581.", 0
s_rderr .text 1, "read error. try again, or load the file", $0d
        .text 2, "dream-state.reu from the ultimate menu.", 0
s_verify .text 2, "checking every weight...", 0
s_bad   .text 1, "checksum error: please load again.", 0
s_wake  .text 1, "cortex found. waking up...", 0

m0      .null "unpacking 196608 recurrent weights"
m1      .null "teaching it to count sheep"
m2      .null "folding the long term memory"
m3      .null "replacing fear of the kernal by wonder"
m4      .null "warming up the sleeping part"
m5      .null "hiding a dream behind the basic rom"
m6      .null "almost there. please do not wake it"
m7      .null "plugging in the last neurons"
msgl    .byte <m0, <m1, <m2, <m3, <m4, <m5, <m6, <m7
msgl_end
msgh    .byte >m0, >m1, >m2, >m3, >m4, >m5, >m6, >m7

; two words, five rows each, 32 cells wide
logo
        .include "logo.inc"

font    .binary "font.bin"
boot_end
        .cerror boot_end > BUF, "boot program too long"
