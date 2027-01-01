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

A row takes about 0.36 milliseconds: 0.26 to fetch it, 0.07 to add it up, and the rest to scale and store it.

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

One word piece takes 324 milliseconds at 48 MHz. To find out where they go, the engine was also run in a 6502
emulator that counts every access to memory:

| | How many | Time |
|---|---:|---:|
| fetching rows from the REU | 208,000 bytes | 208 ms |
| the inner loop | 207,000 products | 55 ms |
| writing to memory and chips, outside the inner loop | about 38,000 times | 38 ms |
| calculating, outside the inner loop | about 400,000 cycles | 9 ms |
| left over: starting 810 transfers, and everything not counted | | 14 ms |
| **measured** | | **324 ms** |

About 94% of this is for taking in a word piece (sections 2 to 6), and 6% for choosing the next one.

So the C64 spends two thirds of its time waiting for the REU, and the rest of the program is built around that.
It is also why it doesn't use all 16 MB: a network that big would have to fetch about 5 MB for every word piece,
and that alone takes 5 seconds.

## 9. What 48 MHz does, and what it doesn't

If you write programs for the C64 Ultimate, this may be the most useful part. The 48 MHz column was measured on a
real Ultimate 64, the 1 MHz column in the emulator VICE. The programs are in [`tests/`](tests).

| | 1 MHz (emulator) | 48 MHz (real) |
|---|---:|---:|
| calculating, and reading memory | 0.94 MHz | 47 MHz |
| one step of the inner loop | about 13 µs | 0.27 µs |
| a loop that only writes to memory, per byte | 10.6 µs | 1.0 µs |
| from REU to C64 | 0.95 MB/s | 1.0 MB/s |
| from C64 to REU | 0.94 MB/s | 4.9 MB/s |

- **Reading and calculating really are about 50 times as fast.**
- **Every write to memory takes a microsecond.** The CPU has to wait for its turn on the 1 MHz bus. In the time
  of one `sta`, it could do about 48 cycles of calculating. It doesn't matter whether you write to the zero
  page, the stack or a chip.
- **Writes go in step with the bus.** One write and 16 `nop`s together take 2 microseconds, not 1.7, because the
  next write has to wait until the bus begins a new cycle.
- **Fetching from the REU doesn't get any faster.** It stays at one byte per microsecond. The other way, from C64
  to REU, is five times as fast, but this program only needs the slow way.
- **The turbo starts late.** After a reset it takes about three seconds before it kicks in, whatever you write
  to `$D031`. DREAM STATE measures its own speed with a timer until two measurements agree.
- **`$8F` in `$D031`** means 48 MHz, and bit 7 switches off the bad lines, in which the video chip stops the
  CPU. That gives another 9%.

That makes the whole program 12 times as fast at 48 MHz as at 1 MHz, and not 48 times. In the VICE emulator, at
1 MHz, one word piece takes 4 seconds.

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
| `<time>` | prints the time from the clock of the Ultimate |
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
  on to its neighbour. At the right edge a sine wave comes in with some noise. Every dreamt word gives it a
  kick.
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
nothing has to be loaded. That takes about a second on an Ultimate 64, and 9 seconds at 1 MHz.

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
