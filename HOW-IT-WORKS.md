# How DREAM STATE works

This is the long version: how a neural network fits into a C64, down to the bits. If you only want the idea,
read the [short version](README.md#how-it-works-in-plain-words).

All speeds were measured on a real Ultimate 64 (PAL), unless it says otherwise. All examples are real output
of the network in this repository, and the code is the code that runs.

1. [From letters to word pieces](#1-from-letters-to-word-pieces)
2. [The network](#2-the-network)
3. [Numbers without decimals](#3-numbers-without-decimals)
4. [Following one cell](#4-following-one-cell)
5. [The inner loop](#5-the-inner-loop)
6. [From the REU to the sum and back](#6-from-the-reu-to-the-sum-and-back)
7. [Choosing the next piece](#7-choosing-the-next-piece)
8. [Where the time goes](#8-where-the-time-goes)
9. [What 48 MHz does, and what it doesn't](#9-what-48-mhz-does-and-what-it-doesnt)
10. [Running a talk](#10-running-a-talk)
11. [Sleeping](#11-sleeping)
12. [Fifty times per second](#12-fifty-times-per-second)
13. [What is where in memory](#13-what-is-where-in-memory)
14. [The disk](#14-the-disk)
15. [Training](#15-training)
16. [How we know it calculates correctly](#16-how-we-know-it-calculates-correctly)
17. [Try it on your PC](#17-try-it-on-your-pc)

**Part two: DREAM STATE 16**

18. [Twenty-one networks in 16 MB](#18-twenty-one-networks-in-16-mb)
19. [Changing networks](#19-changing-networks)
20. [The network picker](#20-the-network-picker)
21. [The spelling help](#21-the-spelling-help)
22. [The diary](#22-the-diary)
23. [The night, and the sheep](#23-the-night-and-the-sheep)
24. [Training twenty-one networks](#24-training-twenty-one-networks)
25. [Testing DREAM STATE 16](#25-testing-dream-state-16)
26. [Version 2027.3: faster, and aware of the time](#26-version-20273-faster-and-aware-of-the-time)

## 1. From letters to word pieces

The network doesn't see letters. It sees numbers from 0 to 511, and each number stands for a *word piece*.
The list of 512 was made from the training text:

- 14 special words, such as `<u>` for "the user speaks" (section 10)
- 50 single characters: the letters, the digits and some punctuation
- 448 longer pieces. They were found by taking the two pieces that stand next to each other most often,
  joining them into a new piece, and starting over. This is called *byte pair encoding*.

Common words ended up as one piece, with the space in front included. Others are built from parts:

| You type | The network gets |
|---|---|
| `how fast are you?` | `_how` `_f` `ast` `_are` `_you` `?` |
| `my name is alex` | `_my` `_name` `_is` `_al` `e` `x` |
| `zwieback` | `_z` `w` `i` `e` `b` `ack` |

(`_` is a space.) On average one piece is three characters long. To cut your line, the C64 compares all 512
pieces with the text at the current position and takes the longest one that fits. Then it goes on behind it.

## 2. The network

It is a single layer of 256 cells of the type *GRU* (gated recurrent unit). The state of the network is one
number between -1 and 1 in every cell, 256 in total. That is its whole short-term memory.

Every word piece that comes in changes the state. For each cell there are three questions:

```
update   z = sigmoid( Xz[piece] + Uz · state )         how much of the old value stays?
reset    r = sigmoid( Xr[piece] + Ur · state )         how much does the state count for the new idea?
idea     n = tanh   ( Xn[piece] + r × (Un · state) )   the new idea

new value = n + (old value - n) × z
```

`U · state` means: multiply all 256 cells by 256 weights and add it all up. There are 3 × 256 = 768 of those
sums for every word piece, and they are the real work.

`X[piece]` needs no work at all. In the original network, this is a multiplication too. But there are only
512 different pieces, so all 512 answers were calculated in advance. They are stored as a table with one row
of 768 numbers for every piece.

To say something, the network gives every possible next piece a score, in two steps (section 7). Together:

| Part | Size | Weights |
|---|---|---:|
| `U`, from state to cells | 768 × 256 | 196,608 |
| `X`, from word piece to cells | 512 × 768 | 393,216 |
| scores of the groups | 32 × 256 | 8,192 |
| scores of the word pieces | 512 × 256 | 131,072 |
| **together** | | **729,088** |

**Why not a transformer, like the big models?** A transformer looks back at all earlier pieces for every new
one, so it needs more memory and more work the longer you talk. A GRU does the same work every time, and its
whole memory is 256 numbers. That suits a machine with 64 KB.

## 3. Numbers without decimals

The 6510 only knows whole numbers of 8 bits, so every value has its own fixed scale:

| Value | Stored as | Meaning |
|---|---|---|
| weight | -127 to 127 | times the scale of its row / 16,384 (in `X`: always 1/8) |
| scale of a row | 1 to 255 | 1,312 of them: one for every row of `U` and of the scores |
| cell | -255 to 255 | in steps of 1/256 |
| cell, as the sums see it | 63 levels, -31 to 31 | in steps of 1/31 |
| sums, scores | 16 bits with sign | in steps of 1/64 |
| `z`, `r` | 0 to 255 | in steps of 1/256 |

`sigmoid`, `tanh` and the powers of *e* come from tables of 256 entries each. These are the exact rules, where
`>> 8` means "divide by 256 and round down":

```
sum    = Σ  PRODUCT[level of cell k][weight k]  -  32768
scaled = (sum × scale of the row) >> 8

z = SIGMOID[(scaled_z + Xz + 2) >> 2]
r = SIGMOID[(scaled_r + Xr + 2) >> 2]
n = TANH   [(Xn + (((scaled_n + bias) × r) >> 8) + 1) >> 1]

cell = n + (((cell - n) × z + 128) >> 8)
```

Everything after training is done with these whole numbers, in Python as well as on the C64, so the two can be
compared bit by bit.

**Is 8 bits enough?** Yes. What makes it work is that every row has its own scale: a row with small weights
uses the full range of -127 to 127 as well. On talks they had never seen, the original with 32-bit decimals
scores 0.6483 and the 8-bit version also 0.6483 (nats per word piece, lower is better). In other words: on
average, both are about as unsure as someone who has to choose between two words.

## 4. Following one cell

Here is cell number 64 in the moment after you typed `hello`. The network reads `<c>`, which means: now it is
your turn to speak.

| Step | Numbers | |
|---|---|---|
| old value | -230 | -230/256 = **-0.90** |
| level for the sums | -28 | |
| update: sum over all cells | -1090 × 72 >> 8 = -307 | 72 is the scale of this row |
| update: from `<c>` | -307 - 288 = -595 | -595/64 = -9.3 |
| update | sigmoid(-9.3) → 0 | keep **nothing** of the old value |
| reset | sigmoid(2.8) → 242 | use 95% of the state |
| idea: sum over all cells | 475 × 242 >> 8 = 449 | |
| idea: from `<c>` | 449 + 336 = 785 | 785/64 = 12.3 |
| idea | tanh(12.3) → 255 | |
| new value | 255 + 0 | **+1.00** |

So this cell flips from -0.90 to +1.00 when it is the machine's turn. In the same moment the other 255 cells
go through the same steps. Nobody decided what cell 64 is for; that came out of the training.

## 5. The inner loop

For every word piece the C64 needs more than 207,000 products of a weight and a cell, and the 6510 has no
instruction to multiply. So the products are not calculated, but looked up.

The cells are rounded to 63 levels. For every level there is one page of 256 bytes with the product of that
level and every possible weight, 63 pages in total, 16 KB. To each product 128 is added, so that there are no
negative numbers:

```
PRODUCT[level][weight] = round(weight × level / 31) + 128
```

Adding one product to the sum is now this, and it is repeated 256 times, once for each cell:

```asm
        ldx W+k                 ; the weight for cell k
        adc TPROD,x             ; + product. The high byte of this address is the level of cell k
        bcc *+4                 ; the low byte of the sum stays in A...
        iny                     ; ...and the high byte in Y
        clc
```

Four things make this fast:

- **The code is changed while it runs.** As soon as a cell has its new value, its page number is written into
  the `adc` that belongs to it. That happens once per word piece. After that the same 2,560 bytes of code are
  used for all 810 rows of weights.
- **There is no loop.** All 256 steps are written out, so nothing has to be counted.
- **The sum can't get too big.** 256 × 255 is 65,280, and that just fits in 16 bits. The 128 that was added to
  each product makes 256 × 128 = 32,768 in total, which is taken off once at the end.
- **It never writes to memory.** Why that matters so much is in section 9.

One step takes 12.5 clock cycles on average: 0.27 microseconds at 48 MHz, about 13 at 1 MHz.

The products are rounded, by 0.48 at most. In a sum of 256 products those errors largely cancel out: a typical
sum is about 1,200, and it is off by about 3.

## 6. From the REU to the sum and back

The row of 256 weights that the loop needs is always in the same place, page `$7F00`. The REU puts it there.
Most of its registers never change, because the REU can reload them by itself. So for each new row, three
writes are enough:

```asm
mvloop  lda reum                ; which page of the REU
        sta $df05
        lda reum+1
        sta $df06
        lda #$b1                ; go: REU to C64, and reload the other registers afterwards
        sta REU_CMD
-       bit REU_STATUS          ; wait until the block is there
        bvc -
        ...
        jsr kernel              ; the 256 steps from section 5
```

After that the sum has to be multiplied by the scale of its row, this time for real: 16 bits times 8 bits. For
that there is an old trick with squares:

```
a × b = (a + b)² / 4 - (a - b)² / 4
```

With a table of `x² / 4` a multiplication becomes two lookups and a subtraction. It is needed only once for
every row, and twice more for every cell: for `× r` and `× z`.

A row takes about 0.16 milliseconds: 0.08 to fetch it, 0.07 to add it up, and the rest to scale and store it.
Before firmware 3.16 of the Ultimate it was 0.36, of which fetching took 0.26 (sections 8 and 9).

## 7. Choosing the next piece

To choose the next piece, the network could give all 512 pieces a score. That would take 512 more rows of
weights: two thirds more work for every piece. So it is done in two steps:

1. The pieces are divided over 32 **groups**. The network gives every group a score (32 rows) and chooses one.
2. It gives every **piece in that group** a score and chooses one.

The groups are not equal. The most common pieces are in the smallest groups: the first group has only `.` and
`_the`, and the last one has 108 pieces that are hardly ever used. That way the second step takes 10 rows on
average. The network was trained to work with these groups, so nothing is lost.

### Drawing lots

A score only says how likely a piece is. The choice itself is a draw:

```
ticket[i] = EXP[ min(255, ((best score - score[i]) × K) >> 8) ]       with EXP[x] = 255 × e^(-x/8)

draw      = (16 random bits × sum of all tickets) >> 16
```

The best score always gets 255 tickets, the others fewer. Then the C64 adds up the tickets from the start until
it gets past the number that was drawn. After `hello`, for example, the 32 groups have 592 tickets together: 255
for the group of `_hello`, 199 for the one with `_gre` and `_ok`, 106 for the one with `_h`, and 32 for all the
others.

`K` is the *temperature*. In a talk it is 40, which makes the good scores win more often. In a dream it is 30,
so that unlikely pieces get a better chance. (The usual temperature `T` is 32 / K: 0.8 and 1.07.)

The random numbers come from a 32-bit *xorshift* generator. Every key you press mixes the current frame number
into it, so it depends on your timing and no two talks are the same.

### A real example

This is what the network thinks may follow after you type `hello`:

```
_hello   ███████████████████████  43%      hello. ...
_gre     ███████████              21%      greetings. ...
_h       ██████████               18%      hi. ...
_ok      ███████                  13%      ok. ...
others   ███                       6%
```

In one try it drew `_gre`, with 21% of the tickets. What came after that was hardly a draw at all. Every next
piece had nearly 100%:

`_gre` `et` `ing` `s` `.` `_forty` `_eight` `_megahertz` `_of` `_at` `te` `nt` `ion` `,` `_all` `_for` `_you` `.`

*greetings. forty eight megahertz of attention, all for you.* It knows this sentence by heart, as it does most
of its answers. In a dream there are many more crossroads. The percentages show how likely each choice was:

`when` 5% · `the` 93% · `power` 98% · `led is` 99% · `on` 97% · `i` 97% · `know` 98% · `someone` 97% ·
`remembers me` 99% · `...` 37% · **`no`** 1% · **`five`** 0.5% · `more minutes` 99% · `,` 15% · `the` 20% ·
**`weights`** 5% · `are` 65% · **`warm`** 11% · `today` 33% · `...` 28% · `zzz` 18%

Each time it picks something unlikely, the dream takes a turn.

## 8. Where the time goes

One word piece takes about 130 milliseconds at 48 MHz, on an Ultimate 64 Elite with firmware 3.16: 0.132 seconds
each in an answer of 31 pieces, 0.124 in one of 9. The engine was also run in a 6502 emulator that counts every
access to memory, and the speed of each kind of access was measured on the real machine
([`tests/rbench.asm`](tests/rbench.asm), section 9). Together:

| | How many | Time |
|---|---:|---:|
| fetching rows from the REU, 810 transfers of about 256 bytes | 208,000 bytes | 66 ms |
| the inner loop | 207,000 products | 55 ms |
| calculating and writing outside the inner loop | about 400,000 cycles | 10 ms |
| **measured** | | **about 130 ms** |

About 94% of this is for taking in a word piece (sections 2 to 6), and 6% for choosing the next one.

So the C64 spends half of its time waiting for the REU, and the rest of the program is built around that.

Before firmware 3.16 the same word piece took 324 milliseconds, with the same program:

| before firmware 3.16 | How many | Time |
|---|---:|---:|
| fetching rows from the REU | 208,000 bytes | 208 ms |
| the inner loop | 207,000 products | 55 ms |
| writing to memory and chips, outside the inner loop | about 38,000 times | 38 ms |
| calculating, outside the inner loop | about 400,000 cycles | 9 ms |
| left over: starting 810 transfers, and everything not counted | | 14 ms |
| **measured** | | **324 ms** |

Two things changed: the REU hands over three and a half times as many bytes per second, and a write to memory
no longer waits for the 1 MHz bus. Then the C64 spent two thirds of its time waiting for the REU.

It is also why one network doesn't fill all 16 MB. A network that big would have 2048 cells. For every word
piece it would have to fetch 12 MB and multiply 12.6 million times: about seven seconds.

## 9. What 48 MHz does, and what it doesn't

If you write programs for the C64 Ultimate, this may be the most useful part. The two 48 MHz columns were measured
on a real Ultimate 64 Elite, before and after the update to firmware 3.16; the 1 MHz column in the emulator VICE.
The programs are in [`tests/`](tests): `rbench.asm` for firmware 3.16, the others for before.

| | 1 MHz (emulator) | 48 MHz, before 3.16 | 48 MHz, firmware 3.16 |
|---|---:|---:|---:|
| calculating, and reading memory | 0.94 MHz | 47 MHz | 46 MHz |
| one step of the inner loop | about 13 µs | 0.27 µs | 0.27 µs |
| a loop of 10 cycles that writes to memory, per byte | 10.6 µs | 1.0 µs | 0.22 µs |
| from REU to C64, in blocks of 32 KB | 0.95 MB/s | 1.0 MB/s | 3.56 MB/s |
| from REU to C64, rows of 256 bytes, each with its own 9 register writes | 0.78 MB/s | | 3.15 MB/s |
| from C64 to REU | 0.94 MB/s | 4.9 MB/s | not measured |

- **Reading and calculating really are about 50 times as fast.**
- **Before firmware 3.16, every write to memory took a microsecond.** The CPU had to wait for its turn on the
  1 MHz bus. In the time of one `sta`, it could do about 48 cycles of calculating. It didn't matter whether you
  wrote to the zero page, the stack or a chip. And writes went in step with the bus: one write and 16 `nop`s
  together took 2 microseconds, not 1.7, because the next write had to wait until the bus began a new cycle.
- **With firmware 3.16, a write to memory costs no more than any other cycle.** The loop of 10 cycles takes
  0.217 µs, exactly what 10 cycles take at 46 MHz.
- **Setting up a transfer still costs time.** A row of 256 bytes takes 81 µs, of which the transfer itself is 72.
  The other 9 µs are the nine writes to the REU's registers, about a microsecond each: writes to chips seem to
  wait for the bus still. So fetch big blocks where you can.
- **Fetching from the REU got three and a half times as fast with firmware 3.16.** Before, it stayed at one
  byte per microsecond, whatever the CPU did. The other way, from C64 to REU, was five times as fast then; it
  wasn't measured again, because the test only reads, to leave the diary in the REU alone.
- **The turbo starts late.** After a reset it takes about three seconds before it kicks in, whatever you write
  to `$D031`. DREAM STATE measures its own speed with a timer until two measurements agree.
- **`$8F` in `$D031`** means 48 MHz, and bit 7 switches off the bad lines, in which the video chip stops the
  CPU. That gives another 9%.

That makes the whole program 30 times as fast at 48 MHz as at 1 MHz, and not 48 times (before firmware 3.16: 12
times). In the VICE emulator, at 1 MHz, one word piece takes 4 seconds.

## 10. Running a talk

The network sees a talk as one long text. Special words show who is speaking:

| | |
|---|---|
| `<u>` | the user speaks |
| `<c>` | the computer speaks |
| `<e>` | end of the turn |
| `<d>` | a dream begins |
| `<w>` | someone woke it up |

When you type `hello`, the program feeds the network `<u>` `_hello` `<c>`. Then it repeats: choose a piece,
print it, feed it back. This goes on until the network chooses `<e>`, or for 60 pieces at most.

### Words that do things

Nine other special words are instructions for the program. The network learned when to use them, and the program
carries them out:

| The network says | The program |
|---|---|
| `<name>` | prints your name, or `stranger` |
| `<time>` | asks the Ultimate for the time at that moment, and prints it |
| `<mhz>` | prints the speed it measured at the start |
| `<reu>` | prints the size of your REU |
| `<dreamt>` | prints the beginning of the last dream |
| `<beep>` `<sing>` `<flash>` | makes the sound, plays the song, flashes the screen |
| `<sleep>` | falls asleep after this answer |

Take your name. When you type `my name is alex`, the program sees `my name is` and puts `alex` aside. The
network reads the same line, recognises what kind of sentence it is, and answers with something like *hi `<name>`.
i stored your name where the kernal can't find it.* Only when it really says `<name>`, the program keeps the
name. So the network decides **when**, and the program knows **what**. That way a network of this size can use
names it has never seen.

## 11. Sleeping

After 45 seconds without a key, the program feeds the network `<d>`. It is the same network with the same
weights. What is different is the first word and the temperature. Nothing is reset, but hardly any of your talk
gets into the dream. In a test, 12% of it was left after the first word piece and 3% after the second. A new line
from you wipes it out just as fast. That is what the training text taught it: there, every question stands on its
own.

A dream ends when the network chooses `<e>`, or after 90 pieces. Then it is quiet for four seconds and the next
one begins. Meanwhile the program writes down the first 60 characters, for when you ask what it dreamt.

If you press a key, it gets `<w>` `<c>`: you were woken up, now speak. In the training text that is followed by
sentences such as *oh, hello. i dreamt `<dreamt>`*.

Is it really making things up? We tried it. Of its answers to 600 questions, 581 were word for word in its
training text, so in a talk it mostly repeats what it learned. Dreams are different: in 273 of 400
there was at least one sentence that isn't in there.

## 12. Fifty times per second

While all this is going on, an interrupt keeps the screen alive:

- **Keyboard.** It reads the keys directly, without the KERNAL. At 48 MHz that is almost too fast: the lines of
  the keyboard need some time to settle, and without a few extra reads in between, one key could show up as
  another.
- **Brainwave.** The strip at the top is a picture of 320 × 8 pixels, made of 40 characters. Every frame it
  moves one pixel to the left. That takes 320 `rol` instructions in a row, because every byte passes one bit
  on to its neighbour. At the right edge a new column comes in: one dot, with a line to the dot of the column
  before, so that the wave stays connected. Where the dot goes depends on the mood, from a small table for each:

  | Mood | Shape | Speed | Height | Noise |
  |---|---|---|---|---|
  | awake, listening | sine | 9 | ±1 | a little |
  | thinking | sine | 23 | ±4 | some |
  | asleep: drift | sine | 2 | ±4 | none |
  | asleep: glitch | square, and the speed stumbles by chance | 4 to 19 | ±4 | some |
  | asleep: verse | heartbeat: a short beat, then flat | 6 | ±4 | none |

  *Speed* is how far the wave moves on per frame, out of 256 for a whole turn. Every dreamt word gives it a
  kick of noise for a quarter of a second. (The 1 MB version knows only the first three.)
- **Sound.** The breathing is voice 3 of the SID: noise through a low-pass filter, one breath every five
  seconds. The song uses voice 1 for the melody and voice 2 for the bass.

## 13. What is where in memory

| C64 | |
|---|---|
| `$0200`-`$03FF` | your line, your name, the last dream |
| `$0801`-`$3FFF` | the program, with the 2,560 bytes of the inner loop |
| `$4000`-`$7EFF` | the products: 63 pages, one for each level |
| `$7F00`-`$7FFF` | the row of weights that was just fetched |
| `$8000`-`$83FF` | sigmoid, tanh and the powers of *e* |
| `$8400`-`$85FF` | from cell to level |
| `$8600`-`$8DFF` | the squares |
| `$8E00`-`$9BFF` | scales, constants and the sizes of the groups |
| `$9C00`-`$ADFF` | the 512 word pieces |
| `$AE00`-`$AFFF` | the bias of every cell |
| `$B000`-`$BFFF` | work space: 768 sums, the 256 cells, scores and tickets |
| `$C000`-`$C3FF` | the screen |
| `$E000`-`$E7FF` | the character set |

| REU | |
|---|---|
| `$000000` | header: what goes where in the C64 |
| `$000100` | all tables for the C64, 27 KB |
| `$006C00` | `U`: 768 rows of 256 |
| `$036C00` | the groups: 32 rows |
| `$038C00` | the word pieces: 512 rows |
| `$058C00` | one empty page |
| `$058D00` | `X`: 512 rows of 768 |
| `$0B8D00` | the program itself, 11 KB |
| `$0BB900` | the end: 768,256 bytes |

**Why the empty page?** The address counter of a real REU is 19 bits wide and jumps from `$07FFFF` back to
`$000000`. A transfer that crosses that line continues at the beginning of the REU. The empty page shifts the
table just enough to make one row end exactly there. Loading crosses the line too, so the loader writes the
full address again for every transfer.

## 14. The disk

The network is 750 KB. That fits on a 1581 disk (800 KB), but the normal way of loading would take a very long
time. So the loader sends its own code to the drive, which has a 6502 of its own.

- The drive reads a whole side of a track at once into its memory: 20 blocks.
- It sends them over in packets: first a byte that says how many will follow, then up to 254 bytes. A zero means
  the end, 255 means a read error.
- For every byte, the C64 lets go of the DATA line: "send the next one". From there on, both count clock cycles.
  The drive puts two bits at a time on the CLK and DATA lines, every 8 microseconds, and the C64 picks them up
  exactly in between:

```asm
        sta $dd00               ; let go of DATA: the drive starts the byte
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
```

One byte takes 58 cycles. Only the 34 cycles in the middle of it have to be exact, and after every byte the two
find each other again.

The video chip is the enemy here. In every eighth line of the screen it stops the CPU for 40 cycles, and the
C64 would miss its bits. On an Ultimate 64 those bad lines can be switched off. On other machines the loader
looks at the raster first and waits if a bad line is near.

On a real Ultimate 64, loading takes about 70 seconds. At the end the C64 reads everything back from the REU and
makes a checksum: the bytes of each page are added up, and then the pages, with the total rotated one bit every
time, so that swapped pages are noticed too. At the next start it only makes the checksum. If it is right,
nothing has to be loaded. That takes less than a second on an Ultimate 64, and 9 seconds at 1 MHz.

## 15. Training

### The text

Nobody typed 11 MB of C64 talk. The text comes from a program, [`corpus/gen_corpus.py`](corpus/gen_corpus.py).
It has questions and answers about 35 subjects, and sentences with gaps and choices:

```
the {drive|datasette|floppy|modem} {sings|sang|hums|hummed} {a $adj song|$thing|to me}
```

Together with lists of colours, places and things, that makes 20,000 talks and dreams, 3.6 million word pieces.
Every talk is a chain of questions and answers. In between, the machine sometimes falls asleep and wakes up.

### The learning

The network reads the text and keeps guessing the next piece. After every guess, all weights are moved a tiny
bit in the direction that would have made the right piece more likely.

| | |
|---|---|
| Method | AdamW, learning rate from 0.003 down to 0.0003 |
| At the same time | 64 places in the text, 64 pieces each |
| Steps | 13,294 |
| Read the text | 15 times |
| Time | 12 minutes on four CPU cores, without a graphics card |

After that, the weights are rounded to 8 bits and the tables are made
([`tools/intmodel.py`](tools/intmodel.py)). There is also a way to train on with the rounding built in
(`train.py qat`). It turned out not to be needed.

## 16. How we know it calculates correctly

The model in [`tools/intmodel.py`](tools/intmodel.py) isn't an imitation of the C64. It is the definition: it
says what every number has to be, to the last bit. [`tools/test.py`](tools/test.py) runs the real program in an
emulated C64 and compares:

- a talk with a dream in it: every piece that was chosen, every random number, and after every piece a checksum
  over all 256 cells
- all 512 word pieces, fed to the network once each, so that every row of `X` is used
- the disk: every byte that ends up in the REU
- what you see when something is wrong: no REU, a REU that is too small, the wrong drive, a missing file, or one
  single wrong bit

One wrong weight, one carry too many, and the checksums differ from there on.

On the real Ultimate 64 the engine did a shorter test, with made-up weights. After 24 word pieces, all 24 choices
and all 256 cells were right.

## 17. Try it on your PC

With Python and numpy, you can run the same network on your PC. It calculates exactly what the C64 does.

```bash
python3 tools/intmodel.py sample model 60 0.8 5 "<u> hello <c>"
```

This makes 60 word pieces at temperature 0.8, with random seed 5. After its answer it goes on and plays you as
well. Leave out the text and it dreams:

```bash
python3 tools/intmodel.py sample model 120 1.07 3
```

Try another temperature. At 0.3 it says the same things again and again. At 2 it talks like someone with a fever.

---

# Part two: DREAM STATE 16

Everything above holds for every network of DREAM STATE 16 too: the engine is the same code, and it reads and
calculates exactly the same way. What is new is around it: twenty networks instead of one, a picker that
chooses between them, a spelling help, a diary, and a sheep.

## 18. Twenty-one networks in 16 MB

A bigger network would be smarter, but it would also be slower, because every word piece needs almost every
weight once: fetched from the REU and multiplied (sections 8 and 9). A network that fills 16 MB would need about
seven seconds per word piece. Twenty networks of 729,088 weights each fill the same 16 MB, but only one of them
thinks at a time, so each word piece still needs 208 KB and 0.13 seconds.

Each network learned its own subject, with its own 512 word pieces: `machine` has pieces like `_joystick`,
`_cartridge` and `_megahertz`, `food` has `_breakfast`, `_pineapple` and `_chocolate`. A network that only has
to know about food uses all of its weights for food.

| REU | |
|---|---|
| `$000000` | header: `DRMST16M`, the image version, the number of networks |
| `$000100` | the tables all networks share, 19.5 KB (C64 `$4000`-`$8DFF`) |
| `$008000` | the diary: facts, 256 bytes |
| `$010000` | the diary: your last 256 lines, 64 bytes each |
| `$014000` | the diary: the last 256 dreams, 128 bytes each |
| `$020000` | the dictionary: 8192 words of 16 bytes (4727 used: 4006 words and 721 names) |
| `$040000` | the network picker: 8192 rows of 32 bytes (18 used) |
| `$080000` | the spelling help: 16384 buckets of 32 bytes |
| `$01C000` | the story of a night: 32 places and 32 companions (section 26) |
| `$100000` | network 1, **self**: 728 KB |
| `$1B6000` | network 2, **machine** |
| ... | one every 728 KB, sometimes a few hundred bytes later (see below) |
| `$F39000` | network 21, **echo**, up to `$FEEFFF` |
| `$FF6000` | free: the tests write their log here |

The program only starts when the header holds the *image version* it was built for: the version that last
changed anything in the REU image. A version that only changes the program, like 2027.2.0.2, keeps the image
version of the one before (2027.2.0.1), so its REU file, and a diary saved with it, keep working. The builder
makes sure the image really stayed the same: [`16mb/IMAGE`](16mb/IMAGE) holds the image version and a checksum
of everything in the image but its header, and the build stops when they no longer match.

Every network has the same 728 KB layout:

| | |
|---|---|
| `+$000000` | its part of the C64 memory, 8.5 KB (C64 `$8E00`-`$AFFF`): scales, biases, group sizes, word pieces, and where its special words are |
| `+$002200` | its 256 cells, saved while another network talks, 512 bytes |
| `+$004000` | `U`: 768 rows of 256 |
| `+$034000` | the groups: 32 rows |
| `+$036000` | the word pieces: 512 rows |
| `+$056000` | `X`: 512 rows of 768 |

Up to version 2027.2 there were twenty networks, each in a slot of 768 KB that started on a multiple of 64 KB,
with 40 KB free at the end of each. To make room for a twenty-first, version 2027.3 packs them: each starts on a
page (256 bytes) right after the one before. The program finds them in a table of their pages, `NETPL`/`NETPH`.

**No row crosses a 512 KB line.** Real REUs had trouble with transfers that cross a 512 KB boundary (section 13).
The Ultimate doesn't, but the builder checks it anyway: every 512 KB line inside a network falls exactly between
two rows. Packed, that no longer happens by itself: the builder moves a network a few pages on where a line would
cut a row of `X` (768 bytes), its cells or its part of the C64 memory. All twenty-one together moved 4 KB.

## 19. Changing networks

In the 1 MB version the REU addresses of `U`, `X` and the rest are numbers in the code. In DREAM STATE 16 they
are four pointers in the zero page, which the engine adds to the row number. That is the only change in the
engine. With `BIG = 0` it assembles to exactly the same bytes as before, so the 1 MB version didn't change.

To let another network talk, the program:

1. saves the 256 cells of the network that was talking, 512 bytes, into its slot
2. fetches the new network's 8.5 KB into C64 memory at `$8E00`, and its saved cells into `$B900`
3. sets the four pointers to its slot
4. writes its cell levels into the inner loop (`patch_all`, the same as after every word piece)
5. prints its name at the left of the dotted line, unless **F5** switched the names off

That is 9.7 KB through the REU, about 3 milliseconds. You don't notice it: the first word piece of the answer
takes 40 times as long.

Because every network keeps its own cells, a network that is asked again continues where it was. It makes little
difference, because the training texts treat every question on its own (section 11), but it means that no
network ever sees the end of another network's sentence.

The tables for sigmoid, tanh, the powers of *e* and the squares (section 3) are the same for every network. The
product tables too: they depend only on the level, not on the weights. So the builder checks that they are
identical in all twenty-one networks, and the program loads them once, at the start.

## 20. The network picker

Before any network reads your line, the picker decides which one should. It doesn't understand anything. It
counts.

It takes every word of the line, and every pair of words next to each other, and turns each into a number from
0 to 8191 with a *hash*: start at 5381, and for every letter multiply by 33 and add the letter. Each of those
numbers points to a row of 18 bytes in the REU: how much this word, or this pair, says for each of the 17 day
networks, and for the 18th choice, "stay". The picker adds up the rows of all words and pairs, adds a starting
value for each choice, and takes the highest sum.

These are the real numbers for five of the 18 choices:

| `what's the capital of france` | self | machine | space | world | stay |
|---|---:|---:|---:|---:|---:|
| starting values | -6 | -32 | -29 | -17 | 19 |
| `what's` | -5 | 13 | 15 | 2 | -48 |
| `the` | -5 | 38 | 17 | 17 | -61 |
| `capital` | -1 | -3 | -3 | **58** | -5 |
| `of` | -41 | -13 | 4 | 27 | -8 |
| `france` | -1 | 0 | 0 | **53** | -5 |
| `what's the` | 3 | 18 | 7 | 12 | -2 |
| `the capital` | 0 | -2 | -2 | 23 | 0 |
| `capital of` | -1 | -2 | -2 | **55** | -5 |
| `of france` | -1 | -1 | 0 | 10 | 0 |
| **sum** | -58 | 16 | 7 | **240** | -115 |

`what's` and `the` say little, except that this is a real question and not a `why`: "stay" loses a lot. `capital`,
`capital of` and `france` decide it.

Different words can land on the same row. With 8192 rows that happens, but rarely for two words that both
matter, and the training takes it into account.

**Stay.** Some lines point nowhere: `why`, `tell me more`, `really?`, `thank you`. Every day network learned
what to do with them (they come from a shared part of the training texts), so the picker learned to say
"stay", and then the network that answered last goes on. That is how `tell me about the moon` followed by
`why` stays with **space**.

**How it learned.** From the training texts of the seventeen day networks came 96,536 lines, each marked with
the network it belongs to, or with "stay". A small program learned the 8192 × 18 numbers from them, the way
the big networks learn, in 60 rounds. Then the numbers were rounded to 8 bits. On 6000 lines it had never seen,
passed through the spelling help first, it chose right 98.4 times out of 100. With one typing mistake in one of
the longer words of each line, it was still right 93.5 times out of 100; the spelling help had repaired the line
completely in 85.6 of them. Version 2027.2.0.0 repaired 86.5, but partly by accident: `hat` and `lie` were among
55 words missing from its spelling table (section 21), so a typed `hat` always became `what`, and `lie` became
`like`. That repaired the test's `what` typed as `hat`, and spoiled your `hat`.

On the C64 the picker costs one REU transfer of 18 bytes per word and per pair, and 18 additions each. For a
line of six words that is 11 rows, less than a millisecond.

## 21. The spelling help

Before the picker, the spelling help reads every word. If a word isn't in the dictionary of 4727 words, but one
typing mistake away from a word that is, it is replaced. One typing mistake means: a letter missing (`helo`), a
letter too many (`helllo`), a wrong letter (`hallo`), or two letters swapped (`hlelo`).

Trying every possible mistake would be slow: for a word of five letters, there are more than 300. The trick,
called *symmetric delete*, needs only deletions. Take the dictionary word `hello` and write down every version
with one letter left out: `ello`, `hllo`, `helo`, `helo`, `hell`. Do the same with what you typed. If the two
lists share a word, the two words are one mistake apart, and *where* the letter was left out on each side says
which mistake it was:

| You typed | Left out | Dictionary word | Left out | The mistake |
|---|---|---|---|---|
| `helo` | nothing | `hello` | letter 3 | a letter missing |
| `helllo` | letter 3 | `hello` | nothing | a letter too many |
| `hallo` | letter 2 | `hello` | letter 2 | a wrong letter |
| `hlelo` | letter 2 (`l`) | `hello` | letter 3 (`l`) | two letters swapped |

The builder did the dictionary side in advance: all 4727 words and their deletions, 28,338 of them, in a table
of 16,384 buckets in the REU. A bucket is chosen with the same kind of hash as in the picker, and holds up to five
entries of six bytes:

| Bytes | |
|---|---|
| 2 | a second hash of the text, to tell entries in the same bucket apart |
| 1 | which letter was left out, or 255: this is the word itself, or 254: a short form |
| 1 | the letter that was left out; for the word itself: 1 if it is a name, 2 if it is a thing to dream of (section 22) |
| 2 | the number of the word in the dictionary |

The words are numbered by how often they occur in the training texts. When more than one word fits, the lowest
number wins: `teh` could be `the` or `ten`, and `the` is more common. Short forms like `u` and `pls` are in the
table as words of their own, with a pointer to their meaning.

1080 entries didn't fit in their full bucket and were left out. Which ones is decided with care: a word itself
always gets in, and pushes out a deletion of another word; the deletions of rare words go first. In version
2027.2.0.0 the entries simply came in order, and whatever came last into a full bucket was left out, whole words
too. 55 words weren't found as themselves, and were changed even when you typed them right: `close the window`
became `closet the windows`.

**Names.** A name is rarely in the training texts, so the spelling help used to change it into the nearest word:
`fred` into `red`, `brian` into `brain`, `sven` into `seven`. Now the dictionary has 765 first names as well
([`16mb/texts/names.txt`](16mb/texts/names.txt)): 721 new ones at its end, numbered after all the words, and
44 that were in it already. Their own entries carry a 1, so the program can tell them from other words. Being
last, a name never wins from a word: a typing mistake one step from `red` and from `fred` becomes `red`. A name
may push the deletions of rare words out of a full bucket, not those of common ones. Three names found no room:
`francis`, `janet` and `roos`. Left out on purpose are names that are
also words (`bill`, `may`, `will`, `grace`), and short names that are one mistake away from too many words
(`ian`, `joe`, `amy`, `eva`).

Some words are never changed: numbers, words of 16 letters or more, the name in the diary wherever it stands
(`name_keep`), the word after `my name is`, `call me`, `i'm` or `i am`, and everything after `i live in`,
`i am from`, `i'm from` or `i come from`. `i'm happy` doesn't make you Happy: after `i'm` and `i am` a word only
counts as a name when it isn't in the dictionary, or when it is there as a name.

For a word of five letters the C64 looks in six buckets: one for the word, one for each deletion. Each look is an
REU transfer of 30 bytes and two hashes.

## 22. The diary

The diary takes up 48 KB of the REU, and the program writes to it after every line and every dream:

| | |
|---|---|
| facts, 256 bytes | a signature, the number of lines, dreams and sheep, the last four subjects, your name, something you like, where you live, the last eight names and things you typed |
| lines | your last 256 lines, as the networks read them |
| dreams | the last 256 dreams, up to 120 characters each |

The facts are copied into C64 memory at the start and written back after every change. Lines and dreams go
straight into the REU, in a circle: line 257 overwrites line 1.

**Who reads it?** The networks, in a way. Their training texts contain special words that stand for things
from the diary, just like `<name>` (section 10):

| The network says | The program prints |
|---|---|
| `<like>` | something you like, or *a mystery* |
| `<home>` | where you live |
| `<said>` | one of your last 16 lines, chosen at random |
| `<olddream>` | one of the last 32 dreams |
| `<topics>` | the last three subjects, such as *space, food and music* |
| `<lines>` `<dreams>` `<sheep>` | the numbers |
| `<word>` | one of the last eight names and things you typed, such as *pizza* or *fred* |

The network never sees what the program prints. It says `<said>` and goes on with its sentence, and the program
fills in the words. That is why a network with 512 word pieces can repeat any line you typed, letter for letter.

**Names.** `my name is alex` and `call me alex` write `alex` into the diary at once. `i am alex` is less certain:
it might be `i am hungry`. So that name is only kept if the dictionary doesn't know the word and the answer then
really says `<name>`.

**Day words.** Real dreams are made of pieces of the day, and so are these. The dictionary of the spelling help
(section 21) marks every whole word in one spare byte: 1 for the 765 first names, 2 for 963 *things*. The things
are the last words of the key words the day networks listen for (*pizza*, *cats*, *the sid chip*), minus 75 that
make poor things to dream of, such as *old*, *two* and *sad*. After every line the program looks up each of its
words. The spelling help has just done the same lookup, so it is quick. The names and things go into a ring of
eight in the diary facts, each word once, the oldest making room. When a night network says `<word>`, the program
prints one of the eight, chosen at random, and before you have typed anything it says *sheep*, *ready*, *hello*
or *cursor*. The night texts put `<word>` where any word fits: *somebody whispered `<word>`*, *the word `<word>`
was written across the moon in cyan letters*. So the night after you talked about pizza and your friend fred,
fred may walk through zero page.

## 23. The night, and the sheep

The three night networks never talk to you. Before every dream the program draws lots: it takes the next number
from the same random number generator that chooses the word pieces (section 7), and three bits of it point into
a table of eight:

| Bits | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|---|
| Network | drift | drift | drift | drift | glitch | glitch | verse | verse |

So drift dreams half of the nights' dreams, and glitch and verse a quarter each, in no fixed order: three
nightmares in a row can happen, as in real nights. (Version 2027.2.0.0 went round a fixed circle of eight.)
Because it is the same generator, the test build, which always starts it with the same number, still gets the
same night every time, and the check can follow it (section 25).

Each of them also has its own brainwave (section 12): drift slow, wide waves, glitch a square wave that stumbles
forward, verse a heartbeat.

- **drift** dreams calm scenes. Places (from the datasette to a train station with no trains), things, animals
  and colours are put together by a small grammar: *a fox gave me a compass and said keep it safe*, *the colours
  of the user port melt into red*. A place or a thing can come back during one night.
- **glitch** dreams small nightmares: error messages, parts of the C64 that stutter, count backwards or swap
  places with the border, and the things it fears, from a magnet to a firmware update.
- **verse** writes poems of two or four lines. Each couplet takes both line ends from the same rhyme family, so
  any beginning rhymes with any other. Its special word `<br>` starts a new line.

All three borrow from the day: `<word>` (section 22), `<said>`, `<name>` and `<like>`.

**Why the dreams used to repeat.** Up to version 2027.2.0.2 the night texts were mostly whole sentences, about
thirty each for glitch and verse. A network of 729,088 weights learns thirty sentences by heart, and then recites
them. Since 2027.2.1.0 the texts are built from parts: shared lists of 70 places, 70 things, 30 animals, 16
colours and more ([`night.txt`](16mb/texts/night.txt)), and sentences with gaps. The networks learn how the parts
fit together, and make new combinations. Measured with [`repeats.py`](16mb/tools/repeats.py) on 200 dreams of
each network, sampled as the C64 does, where a fragment is a piece of a dream between punctuation marks, of three
words or more:

| | repeated from the 20 dreams before | | word for word in the training text | | different fragments | |
|---|---:|---:|---:|---:|---:|---:|
| | before | now | before | now | before | now |
| drift | 22% | 9% | 73% | 52% | 54% | 84% |
| glitch | 54% | 12% | 98% | 84% | 21% | 64% |
| verse | 46% | 6% | 96% | 53% | 32% | 86% |

Of the 200 old poems, 55 were word for word a poem that had come before; now 2 are. The numbers count `<word>`
as a word of its own. On the C64 it becomes one of your words, which makes the dreams more varied still.

When a key wakes it up, **self** gets `<u>` and then *wake up* or *what did you dream*, chosen at random, and
`<c>`. It answers like any other line, often with the last dream.

**The sheep** is a sprite of 24 × 21 pixels, of which it uses 8 rows, in the same green as the text. The
interrupt that runs fifty times per second (section 12) moves it. Eight seconds after it falls asleep, the
first sheep enters at the left and walks one pixel per frame, with two frames of legs and small hops. In the
middle it makes a big jump of 12 pixels, and at the top of the jump it is counted in the diary. After it leaves
on the right, the next one comes 15 to 20 seconds later. When it wakes up, the sheep disappears.

## 24. Training twenty-one networks

The training texts in [`16mb/texts/`](16mb/texts) are written in a small template language. A file has
*intents*: questions with several wordings, answers with several wordings, and what may follow, like `why` or
`tell me more`. Lists like `$pet` (cat, dog, rabbit, ...) and parts like `%a` and `%b` fill in the blanks.
[`16mb/tools/gen.py`](16mb/tools/gen.py) turns a file into 8 million characters of talk: questions in all
their wordings, follow-ups, and the shared part
[`common.txt`](16mb/texts/common.txt) that every day network gets. For the numbers network, `sum +` makes
real sums: *what is 7 plus 5*, *12*.

The night texts have no intents, only dreams: sentences with gaps, which share the lists of
[`night.txt`](16mb/texts/night.txt). A gap can hold a sentence with gaps of its own (drift's `$event`), and
`&list` picks one item that stays the same within one sentence, for the stutters of glitch:
`&bug. &bug. &bug` becomes *drive not ready. drive not ready. drive not ready*. A dream stops before it gets
longer than 150 characters, about 50 word pieces, so that it ends where it meant to and not at the C64's limit
of 90. Since 2027.2.1.0 the night networks learn from 16 million characters instead of 8, and get 48 million word
pieces of training: the more ways a text can go, the more text it takes to show them.

Each network then gets its own 512 word pieces, and 40 million word pieces of training, about 25 minutes on one
CPU core. The builder runs four at a time. After training, every network is rounded to 8 bits exactly as in
section 15.

One thing had to be added. The engine keeps the size of each of the 32 groups (section 7) in one byte, so a group
can have at most 255 word pieces. With 512 pieces that is rarely a problem, but the verse network had a group of
324. The training now moves the most common pieces of an overfull group to the group before it.

Each network also has its own `K` (section 7), written at the top of its text: 40 for most, 30 to 34 for the
night, where unlikely pieces should get a chance, 44 for the world with its facts, and 56 for numbers, where only
the best piece is any good. With 30 the numbers network got 389 of all 429 sums up to 12 right, with 56 it gets
425.

How well each network learned its text, measured on 400,000 characters of talk it had never seen: the average
surprise per word piece, in nats as in section 3, lower is better. The 1 MB network scores 0.648 on its own text,
but the numbers can't be compared across texts: a text that says things in fewer ways is easier to guess.

| Network | Surprise | `K` | | Network | Surprise | `K` |
|---|---:|---:|---|---|---:|---:|
| self | 0.435 | 40 | | food | 0.363 | 40 |
| machine | 0.331 | 40 | | heart | 0.409 | 38 |
| code | 0.370 | 40 | | life | 0.399 | 40 |
| games | 0.384 | 40 | | numbers | 0.487 | 56 |
| music | 0.410 | 40 | | science | 0.321 | 40 |
| demo | 0.378 | 40 | | world | 0.384 | 44 |
| history | 0.313 | 40 | | drift | 0.805 | 30 |
| mind | 0.350 | 40 | | glitch | 0.631 | 30 |
| space | 0.308 | 40 | | verse | 0.981 | 34 |
| nature | 0.327 | 40 | | echo | 0.991 | 30 |
| animals | 0.331 | 40 | | | | |

The night networks are meant to be surprising: a dream should not be predictable. Their numbers went up in
2027.2.1.0 (drift was 0.602, glitch 0.493, verse 0.390), because their new texts can go on in many more ways.
That is what made them dream the same things less often (section 23). In 2027.3.0.0 the day networks went up
too, by about a tenth (self was 0.333, machine 0.246): their answers now come with openings, remarks and
times of day, so there is more to guess (section 26). Among the day networks, numbers is the hardest, because
every sum has exactly one right answer and it is never the same one.

## 25. Testing DREAM STATE 16

The test build of DREAM STATE 16 types a script by itself: fourteen lines with typing mistakes, names, questions
for different networks, questions about the diary, and then a night of dreams, each by a network drawn by lot. One name, `fred`, is in the
list of names; the other, `zed`, isn't, but it is the name in the diary when it comes back. While it runs in the emulator
VICE, it writes a log into the free end of the last network's slot:

- every word piece fed to a network, and after each one a checksum over its 256 cells
- every word piece chosen, with its temperature and the state of the random number generator
- every change of network, and what the picker chose for every line

Afterwards [`16mb/tools/check16.py`](16mb/tools/check16.py) replays the whole session with the Python networks,
one random number generator for all of them, just like the C64. It also draws the lots for every dream, and
checks that the network the C64 drew is the one that dreamt. It also passes every line of the script through
the Python version of the spelling help and the picker, and checks that the C64 fed exactly the same word pieces
to exactly the same network. Then it reads the diary from the REU: the name, what you like, the number of lines
and dreams, and the eight day words, which must be the ones the Python version of `day_words` gives.

In the last run, all 419 chosen word pieces, all 419 random numbers, all 550 checksums, all 14 lines and all six
draws of the night were right, and the diary held everything it should, down to its eight day words: *dream,
france, pizza, sid, chip, friend, fred, cats*. Other tests check the messages without a REU, with a REU of 1 MB,
and with a REU that holds no image, and that a second start finds the diary of the first and says *welcome back*.

## 26. Version 2027.3: faster, and aware of the time

**A gate that doesn't look back.** A GRU cell has three gates (section 2), and each one looks at the word piece
and at the cells' own last state. For the *reset* gate, the look back turned out to be worth very little. In
2027.3.0.0 the training keeps the reset gate's 65,536 weights on the cells at 0 from the first step to the last,
and the engine skips those 256 rows of `U` altogether: it multiplies 512 rows instead of 768 for every word
piece. The table that would hold their results is set to 0 every time a network comes in, so the gate sees only
the word piece. With the same text and the same number of steps, a test training reached the same surprise with
and without those rows (animals 0.270 against 0.270, drift 0.852 against 0.852).

By the numbers of section 8, this takes a third off the largest parts of the work:

| | 2027.2 | 2027.3 |
|---|---:|---:|
| fetching rows from the REU | 208,000 bytes, 66 ms | 142,000 bytes, 45 ms |
| the inner loop | 207,000 products, 55 ms | 142,000 products, 38 ms |
| the rest | 10 ms | 10 ms |
| **one word piece** | **about 130 ms (measured)** | **about 93 ms (calculated)** |

About ten and a half word pieces a second, instead of seven and a half. The 1 MB version keeps its full engine;
the change is switched on only for the 16 MB build.

**Twenty-one slots.** The fourth night network, *echo*, needed a slot of its own. A slot is 728 KB and 20 of them
sat on 768 KB boundaries, which left no room. Now the slots are packed one after the other, each starting on a
page, with the rule of section 18: no transfer may cross a 512 KB line of the REU. The
packer in [`16mb/tools/mk16.py`](16mb/tools/mk16.py) moves a slot up a page at a time until every row of `U`, `CW`,
`WW` and `X`, the RAM image and the state each lie on one side of every line. The program finds each slot in two
small tables of REU pages.

**The time of day.** The Ultimate's clock gives the hour, and every line you type now ends with one of four
word pieces: *morning* (5 to 12), *afternoon* (12 to 18), *evening* (18 to 23) or *late* (23 to 5). The training
texts put one of these after nine in ten questions, and some answers only go with one of them: *it's late. the
screen is the brightest thing in the room* only comes after *late*. So the time is simply part of what the
network reads. The greeting at the start uses it too.

**The day shapes the night.** The dictionary has two more marks: scary words (*storm*, *monster*, *afraid*)
and happy ones (*party*, *music*, *friends*). Each one moves the mood of the day a step, from -4 to 4. The lot
for each dream (section 23) now comes from one of five rows of sixteen: the more uneasy the day, the more
often glitch dreams (seven times in sixteen); the happier, the more often verse (six times in sixteen). After waking, the mood is calm again.

**A story for the night.** When it falls asleep, DREAM STATE 16 draws a place and a companion from two lists of
32 each ([`16mb/texts/story.txt`](16mb/texts/story.txt)). The night networks learned two more word pieces,
`<place>` and `<who>`, and the program writes the story's place and companion where a network chooses them, just
as it writes a day word for `<word>` (section 23). So they come back in dream after dream.

**Whispering.** While it sleeps you can type. RETURN whispers the first word: the next dream begins with
`<d>` and then `<hear>`, and the word you whispered takes that place. The night networks learned what to do after
`<hear>`: echo repeats it in syllables, the others weave it in.

**The morning report and the diary file.** On waking it says when it slept, how many dreams and sheep there
were, and the longest dream of the night. Then the diary, all 80 KB of it from `$008000`, goes to a file on the
USB stick through the Ultimate's command interface (`SAVE_REU`, and `LOAD_REU` at the next start when the REU
diary is empty). The program tries a few folders (`/USB1/DREAMS` first, then `/USB0/DREAMS`, the sticks themselves and the SD
card), and gives up after 15 seconds if the interface doesn't answer.

**The typewriter.** Answers now appear letter by letter. The printing routines put letters into a queue of 256,
and the interrupt, fifty times a second, takes one, two or four letters out, depending on how full it is. Any key
empties it at once. Night mode (**F7**) shows a second screen with only the line being dreamt and the brainwave,
copied there by the same interrupt.

**Testing it.** The test script of section 25 now also checks the time-of-day piece of every line (the test
build takes morning, afternoon, evening and late in turns), the mood of the day, and the lot drawn from the right
row. It caught two mistakes in the new code before they got anywhere: the byte used to clear every network's
state was not 0, so each network started from a little noise, and the reset gate's results were left over from
whatever had been in that memory, since the engine no longer wrote them.
