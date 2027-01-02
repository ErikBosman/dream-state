; ---------------------------------------------------------------------------------------------
; DREAM STATE - 8-bit GRU language model engine for the C64 + REU
;
; Bit-exact with tools/intmodel.py (IntModel.step / class_logits / word_logits / sample_from).
; Needs model.inc (written by tools/mkdata.py) for the RAM layout, REU layout and token ids.
; Runs with $01=$35 (BASIC/KERNAL banked out), IRQs may stay on if the handler keeps A/X/Y.
;
;   engine_init    h := 0, patch the kernel with the levels of h
;   step           feed token 'tok' (16 bit): DMA its X row, U matvec (768 rows), gates, new h
;   next_token     class logits, sample class, word logits, sample word -> 'res' (16 bit)
;   reu_get        generic REU -> C64 transfer (rg_c64, rg_reu, rg_len)
;
; The hot loop is 'kernel': 256 unrolled steps that add T[v_j][w_j] (product table of level
; v_j, indexed by the weight byte w_j) into A with the carries counted in Y - no memory writes,
; because on the U64 at 48 MHz every write waits for the 1 MHz bus. The level of each column is
; patched into the high byte of its ADC operand once per token.
; ---------------------------------------------------------------------------------------------

; zero page ($10-$4f)
tok     = $10           ; 2  token to feed into step
ml      = $12           ; 2  smul operand (signed 16)
rl      = $14           ; 2  smul result
mm      = $16           ; 1  smul multiplier
rnd     = $17           ; 1  smul rounding ($00 or $80)
kp      = $18           ; 2  kernel patch pointer
rows    = $1a           ; 2  matvec rows left
reum    = $1c           ; 2  REU address bits 8-23 of the current row
tl      = $1e           ; 1  temp lo (th is passed in A)
zz      = $1f           ; 1  z gate
rr      = $20           ; 1  r gate
nl      = $21           ; 2  n
jj      = $23           ; 1  loop index
cls     = $24           ; 1  sampled class
cnt     = $25           ; 1  number of logits to sample from
maxl    = $26           ; 2  max logit
totl    = $28           ; 2  sum of weights
seed    = $2a           ; 4  xorshift32 state
kT      = $2e           ; 1  temperature factor K (32 = T 1.0, larger = colder)
res     = $2f           ; 2  sampled token
wa      = $31           ; 2  first token id of the sampled class
t32     = $33           ; 4  temp
rg_reu  = $37           ; 3  reu_get: REU address      (same order as the REU image header entries)
rg_c64  = $3a           ; 2  reu_get: C64 address
rg_len  = $3c           ; 2  reu_get: length
mvx     = $3e           ; 1  matvec row index in page
dl      = $3f           ; 2  sample: max - logit
u_a     = $41           ; 1  umul8
u_b     = $42           ; 1
sv      = $43           ; 1  temp
        .weak
BIG     = 0             ; 1 = the 16 MB version: the REU rows of the network in use start at pX, pU, pCW, pWW
        .endweak
        .if BIG
pX      = $44           ; 2  REU page of the token rows
pU      = $46           ; 2  REU page of the U rows
pCW     = $48           ; 2  REU page of the class rows
pWW     = $4a           ; 2  REU page of the word rows
        .endif

REU_STATUS = $df00
REU_CMD    = $df01

; ---------------------------------------------------------------------------------------------
; reu_get: REU -> C64, rg_len bytes from rg_reu to rg_c64
reu_get
        jsr reu_setregs
        lda #$91                ; execute, immediate, REU -> C64
        sta REU_CMD
-       bit REU_STATUS          ; wait for end of block (some cores start the DMA late)
        bvc -
        rts
reu_setregs
        lda rg_c64
        sta $df02
        lda rg_c64+1
        sta $df03
        lda rg_reu
        sta $df04
        lda rg_reu+1
        sta $df05
        lda rg_reu+2
        sta $df06
        lda rg_len
        sta $df07
        lda rg_len+1
        sta $df08
        lda #0
        sta $df0a
        rts

; ---------------------------------------------------------------------------------------------
; engine_init: h := 0 and patch all levels
engine_init
        ldx #0
        txa
-       sta HL,x
        sta HH,x
        .if BIG
        sta DRL,x
        sta DRH,x
        .endif
        inx
        bne -
        lda REU_STATUS          ; clear a stale end-of-block flag
        ; fall through
; patch_all: kernel levels from HL/HH
patch_all
        lda #<(kernel+5)
        sta kp
        lda #>(kernel+5)
        sta kp+1
        ldx #0
-       ldy HL,x
        lda HH,x
        bmi +
        lda LVT+256,y
        jmp ++
+       lda LVT,y
+       clc
        adc #>TPROD
        ldy #0
        sta (kp),y
        lda kp
        clc
        adc #10
        sta kp
        bcc +
        inc kp+1
+       inx
        bne -
        rts

; ---------------------------------------------------------------------------------------------
; matvec: for rows starting at REU reum*256 (one 256-byte row each), out[i] = (dot_i*M_i) >> 8
;   reum: first row, rows: count, mvm/mvol/mvoh operands: multiplier table, output lo/hi tables
;   (set them with the mv_set macro). Tables advance a page every 256 rows.
mv_set  .macro mt, ol, oh
        lda #<\mt
        sta mvm+1
        lda #>\mt
        sta mvm+2
        lda #<\ol
        sta mvol+1
        lda #>\ol
        sta mvol+2
        lda #<\oh
        sta mvoh+1
        lda #>\oh
        sta mvoh+2
        .endm

matvec
        lda rows
        ora rows+1
        bne +
        rts
+       lda #<W
        sta $df02
        lda #>W
        sta $df03
        lda #0
        sta $df04
        sta $df07
        sta $df0a
        lda #1
        sta $df08
        ldx #0
mvloop  lda reum
        sta $df05
        lda reum+1
        sta $df06
        lda #$b1                ; execute, autoload, immediate, REU -> C64
        sta REU_CMD
-       bit REU_STATUS
        bvc -
        stx mvx
        lda #0
        tay
        clc
        jsr kernel              ; Y:A = S = sum T[v_j][w_j]
        sta ml
        tya
        eor #$80                ; dot = S - 32768
        sta ml+1
        ldx mvx
mvm     lda $ffff,x
        jsr smul
        ldx mvx
        lda rl
mvol    sta $ffff,x
        lda rl+1
mvoh    sta $ffff,x
        inc reum
        bne +
        inc reum+1
+       lda rows
        bne +
        dec rows+1
+       dec rows
        lda rows
        ora rows+1
        beq mvdone
        inx
        bne mvloop
        inc mvm+2
        inc mvol+2
        inc mvoh+2
        jmp mvloop
mvdone  rts

; ---------------------------------------------------------------------------------------------
; smul:  rl = (ml * A) >> 8          ml signed 16, A unsigned 8, floor
; smulr: rl = (ml * A + 128) >> 8
; quarter squares: a*b = SQ1[a+b] - SQ2[b-a+255]
smul    ldy #0
        .byte $2c
smulr   ldy #$80
        sty rnd
        sta mm
        sta sa1+1
        sta sa2+1
        sta sa3+1
        sta sa4+1
        eor #$ff
        sta sb1+1
        sta sb2+1
        sta sb3+1
        sta sb4+1
        ldx ml                  ; low byte: hi(ml_lo * m + rnd)
        sec
sa1     lda SQ1L,x
sb1     sbc SQ2L,x
        tay
sa2     lda SQ1H,x
sb2     sbc SQ2H,x
        tax
        tya
        clc
        adc rnd
        txa
        adc #0
        sta rl
        ldx ml+1                ; high byte: ml_hi * m (unsigned), minus m*256 if negative
        sec
sa3     lda SQ1L,x
sb3     sbc SQ2L,x
        tay
sa4     lda SQ1H,x
sb4     sbc SQ2H,x
        tax
        tya
        clc
        adc rl
        sta rl
        txa
        adc #0
        bit ml+1
        bpl +
        sec
        sbc mm
+       sta rl+1
        rts

; ---------------------------------------------------------------------------------------------
; step: feed token 'tok'
step
        lda tok                 ; REU row of X[tok]: REU_X/256 + 3*tok
        asl
        sta t32
        lda tok+1
        rol
        sta t32+1
        lda t32
        clc
        adc tok
        sta t32
        lda t32+1
        adc tok+1
        sta t32+1
        lda t32
        clc
        .if BIG
        adc pX
        sta rg_reu+1
        lda t32+1
        adc pX+1
        .else
        adc #<(REU_X >> 8)
        sta rg_reu+1
        lda t32+1
        adc #>(REU_X >> 8)
        .endif
        sta rg_reu+2
        lda #0
        sta rg_reu
        sta rg_len
        lda #<XB
        sta rg_c64
        lda #>XB
        sta rg_c64+1
        lda #3
        sta rg_len+1
        jsr reu_get
        .if BIG
        lda pU
        sta reum
        lda pU+1
        .else
        lda #<(REU_U >> 8)
        sta reum
        lda #>(REU_U >> 8)
        .endif
        sta reum+1
        .if BIG                 ; the reset gate does not look at h: only the z rows and the n rows (DR stays 0)
        lda #0
        sta rows+1
        sta rows
        inc rows+1
        #mv_set UMT, DZL, DZH
        jsr matvec
        lda pU
        sta reum
        lda pU+1
        clc
        adc #2
        sta reum+1
        lda #0
        sta rows
        lda #1
        sta rows+1
        #mv_set UMT+512, DNL, DNH
        jsr matvec
        .else
        lda #<768
        sta rows
        lda #>768
        sta rows+1
        #mv_set UMT, DZL, DZH
        jsr matvec
        .endif
        ; fall through into gates

; gates: z, r, n, new h for the 256 units; patch the kernel with the new levels
gates
        lda #<(kernel+5)
        sta kp
        lda #>(kernel+5)
        sta kp+1
        ldx #0
gl      stx jj
        ldy XB,x                ; z = SIG[(dz + X_z<<TX + 2) >> 2]
        lda DZL,x
        clc
        adc XTL,y
        sta tl
        lda DZH,x
        adc XTH,y
        jsr sigidx
        sta zz
        ldx jj                  ; r = SIG[(dr + X_r<<TX + 2) >> 2]
        ldy XB+256,x
        lda DRL,x
        clc
        adc XTL,y
        sta tl
        lda DRH,x
        adc XTH,y
        jsr sigidx
        sta rr
        ldx jj                  ; hn = dn + BHN
        lda DNL,x
        clc
        adc BHNL,x
        sta ml
        lda DNH,x
        adc BHNH,x
        sta ml+1
        lda rr
        jsr smul                ; (hn * r) >> 8
        ldx jj                  ; n = TANH[(X_n<<TX + 1 + (hn*r)>>8) >> 1]
        ldy XB+512,x
        lda XNL,y
        clc
        adc rl
        sta tl
        lda XNH,y
        adc rl+1
        jsr tanhidx
        lda TANHL,x
        sta nl
        lda TANHH,x
        sta nl+1
        ldx jj                  ; h = n + (((h - n) * z + 128) >> 8)
        lda HL,x
        sec
        sbc nl
        sta ml
        lda HH,x
        sbc nl+1
        sta ml+1
        lda zz
        jsr smulr
        ldx jj
        lda rl
        clc
        adc nl
        sta HL,x
        tay
        lda rl+1
        adc nl+1
        sta HH,x
        bmi +                   ; level = LV[h + 256]
        lda LVT+256,y
        jmp ++
+       lda LVT,y
+       clc
        adc #>TPROD
        ldy #0
        sta (kp),y
        lda kp
        clc
        adc #10
        sta kp
        bcc +
        inc kp+1
+       inx
        beq +
        jmp gl
+       rts

; sigidx: A = th, tl = lo of t  ->  A = SIG[clamp(t >> 2)]
sigidx  tax
        clc
        adc #2
        cmp #4
        bcs _oor
        txa
        lsr
        tay
        lda tl
        ror
        tax
        tya
        lsr
        txa
        ror
        tax
        lda SIGT,x
        rts
_oor    txa
        bmi +
        lda SIGT+$7f
        rts
+       lda SIGT+$80
        rts

; tanhidx: A = th, tl = lo of t  ->  X = clamp(t >> 1) as a signed byte
tanhidx tax
        clc
        adc #1
        cmp #2
        bcs _oor
        txa
        lsr
        lda tl
        ror
        tax
        rts
_oor    txa
        bmi +
        ldx #$7f
        rts
+       ldx #$80
        rts

; ---------------------------------------------------------------------------------------------
; next_token: sample the next token from the current h -> res
next_token
        .if BIG
        lda pCW
        sta reum
        lda pCW+1
        .else
        lda #<(REU_CW >> 8)
        sta reum
        lda #>(REU_CW >> 8)
        .endif
        sta reum+1
        lda #NCLASS
        sta rows
        sta cnt
        lda #0
        sta rows+1
        #mv_set CMT, LGL, LGH
        jsr matvec
        ldx #NCLASS-1
-       lda LGL,x
        clc
        adc BCL,x
        sta LGL,x
        lda LGH,x
        adc BCH,x
        sta LGH,x
        dex
        bpl -
        jsr sample
        sta cls
        tax
        lda CSTL,x
        sta wa
        lda CSTH,x
        sta wa+1
        lda CSTL+1,x
        sec
        sbc wa
        sta cnt
        sta rows
        lda #0
        sta rows+1
        lda wa
        clc
        .if BIG
        adc pWW
        sta reum
        lda wa+1
        adc pWW+1
        .else
        adc #<(REU_WW >> 8)
        sta reum
        lda wa+1
        adc #>(REU_WW >> 8)
        .endif
        sta reum+1
        lda wa
        clc
        adc #<WMT
        sta mvm+1
        lda wa+1
        adc #>WMT
        sta mvm+2
        lda #<LGL
        sta mvol+1
        lda #>LGL
        sta mvol+2
        lda #<LGH
        sta mvoh+1
        lda #>LGH
        sta mvoh+2
        jsr matvec
        lda wa
        clc
        adc #<BWL
        sta _bwl+1
        lda wa+1
        adc #>BWL
        sta _bwl+2
        lda wa
        clc
        adc #<BWH
        sta _bwh+1
        lda wa+1
        adc #>BWH
        sta _bwh+2
        ldx #0
-       lda LGL,x
        clc
_bwl    adc $ffff,x
        sta LGL,x
        lda LGH,x
_bwh    adc $ffff,x
        sta LGH,x
        inx
        cpx cnt
        bne -
        jsr sample
        clc
        adc wa
        sta res
        lda wa+1
        adc #0
        sta res+1
        rts

; ---------------------------------------------------------------------------------------------
; sample: index from softmax-ish weights of LGL/LGH[0..cnt-1] -> A
;   w_i = EXP[min(255, ((max - l_i) * K) >> 8)], r = (rand16 * sum) >> 16, first i with cum_i > r
sample
        lda LGL
        sta maxl
        lda LGH
        sta maxl+1
        ldx #1
_mx     cpx cnt
        beq _mxd
        lda LGL,x
        cmp maxl
        lda LGH,x
        sbc maxl+1
        bvc +
        eor #$80
+       bmi +
        lda LGL,x
        sta maxl
        lda LGH,x
        sta maxl+1
+       inx
        jmp _mx
_mxd    lda #0
        sta totl
        sta totl+1
        ldx #0
_wl     stx jj
        lda maxl
        sec
        sbc LGL,x
        sta dl
        lda maxl+1
        sbc LGH,x
        sta dl+1
        ldy kT                  ; (d * K) >> 8 = d_hi*K + hi(d_lo*K), saturate at 255
        jsr umul8
        cpy #0
        bne _sat
        sta sv
        lda dl
        ldy kT
        jsr umul8
        tya
        clc
        adc sv
        bcs _sat
        tax
        jmp +
_sat    ldx #255
+       lda EXPT,x
        ldx jj
        clc
        adc totl
        sta totl
        sta CUL,x
        lda totl+1
        adc #0
        sta totl+1
        sta CUH,x
        inx
        cpx cnt
        bne _wl
        jsr xorshift
        lda seed                ; t32 = seed_lo16 * tot, keep the upper 16 bits
        sta t32
        lda seed+1
        sta t32+1
        lda #0
        sta t32+2
        sta t32+3
        ldx #16
        lsr t32+1
        ror t32
_ml     bcc +
        lda t32+2
        clc
        adc totl
        sta t32+2
        lda t32+3
        adc totl+1
        sta t32+3
+       ror t32+3
        ror t32+2
        ror t32+1
        ror t32
        dex
        bne _ml
        ldx #0
-       lda t32+2               ; r < cum_i ?
        cmp CUL,x
        lda t32+3
        sbc CUH,x
        bcc +
        inx
        cpx cnt
        bne -
        dex
+       txa
        rts

; umul8: A * Y -> A lo, Y hi (unsigned)
umul8   sta u_a
        sty u_b
        lda #0
        ldx #8
        lsr u_a
-       bcc +
        clc
        adc u_b
+       ror
        ror u_a
        dex
        bne -
        tay
        lda u_a
        rts

; xorshift32 (13, 17, 5) on seed[0..3], little endian
xorshift
        lda #0                  ; t = x << 13
        sta t32
        lda seed
        sta t32+1
        lda seed+1
        sta t32+2
        lda seed+2
        sta t32+3
        ldx #5
        jsr _shl
        jsr _xor
        lda seed+2              ; t = x >> 17
        sta t32
        lda seed+3
        sta t32+1
        lda #0
        sta t32+2
        sta t32+3
        lsr t32+1
        ror t32
        jsr _xor
        ldx #3                  ; t = x << 5
-       lda seed,x
        sta t32,x
        dex
        bpl -
        ldx #5
        jsr _shl
_xor    ldx #3
-       lda seed,x
        eor t32,x
        sta seed,x
        dex
        bpl -
        rts
_shl    asl t32
        rol t32+1
        rol t32+2
        rol t32+3
        dex
        bne _shl
        rts

; ---------------------------------------------------------------------------------------------
; the kernel: S = sum_j T[v_j][W_j], A = low byte, Y = carries. Enter with A=0, Y=0, C=0.
        .align 256
kernel
        .for k := 0, k < 256, k += 1
        ldx W+k
        adc TPROD,x             ; high byte patched to >TPROD + v_k
        bcc *+4
        iny
        clc
        .endfor
        rts
kernel_end
