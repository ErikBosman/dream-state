# How DREAM STATE works

This page is for people who want to know how a neural network fits into a C64. If you only want the
idea, read the [short version](README.md#how-it-works-in-plain-words) first.

All speeds on this page were measured on a real Ultimate 64 at 48 MHz. The programs that measured the
turbo and the memory are in [`tests/`](tests).

## The network

It is one layer of 256 cells of the type GRU (*gated recurrent unit*). Each cell holds one number between
-1 and 1. For every word piece that comes in, every cell works out three things:

| | |
|---|---|
| **reset** | how much of the old numbers to use for a new idea |
| **idea** | a new number between -1 and 1 |
| **update** | how much of the old number to keep |

The new number is a mix: `idea + (old - idea) × update`.

Those are 3 × 256 = 768 results, and for each of them the C64 has to multiply all 256 cells by 256 weights
and add it all up. That is where the time goes. The scores for the next word piece work the same way.

| Part | Weights |
|---|---:|
| from cells to cells, 768 × 256 | 196,608 |
| from word piece to cells, 512 × 768 | 393,216 |
| from cells to 32 groups, 32 × 256 | 8,192 |
| from cells to 512 word pieces, 512 × 256 | 131,072 |
| **together** | **729,088** |

**Why not a transformer, like the big models?** A transformer looks back at all earlier words for every
new word, so it needs more work and more memory the longer you talk. A GRU does the same amount of work
every time, and its whole memory of the talk is 256 numbers.

## Multiplying on a CPU that can't multiply

The cells are rounded to 63 levels, from -31 to 31. For each level there is one page of 256 bytes with the
product of that level and every possible 8-bit weight. Multiplying is now looking something up, and the
code for one weight is this:

```asm
        ldx W+k                 ; weight number k of this row
        adc TPROD,x             ; add weight × cell k
        bcc *+4                 ; count the carries in Y
        iny
        clc
```

The page for cell `k` is patched into the `adc`. That happens once per word piece, for all 256 cells. Then
the same 2.5 KB of code runs about 810 times, once for each row of weights. There is no loop counter, and
the sum stays in A and Y the whole time.

Every row has its own 8-bit scale, which is applied once to the finished sum. Thanks to that, 8 bits are
enough. On talks they had never seen, the original with 32-bit numbers and the 8-bit version get the same
score: 0.648 nats per word piece for both.

## Where the time goes

One word piece takes 324 ms:

| | | |
|---|---:|---|
| fetching 208 KB from the REU | 208 ms | 1 byte per microsecond |
| adding up 207,000 products | 55 ms | 0.27 microseconds each |
| everything else | about 60 ms | gates, scales, choosing, screen, keyboard, sound |

So the CPU isn't the brake, the 1 MHz bus is. If you write code for the C64 Ultimate, this may help you:

- **The REU doesn't get faster with the CPU.** It delivers 1 MB per second at 1 MHz and at 48 MHz.
- **Every write to memory takes a whole microsecond** at 48 MHz, because the CPU waits for the bus. That
  is as long as 48 cycles of calculating. Reading memory runs at full speed. That is why the inner loop
  above never writes.
- **The turbo starts late.** After a reset it takes about three seconds before it kicks in.

## Choosing the next piece

Giving all 512 word pieces a score would take 512 more rows. Instead, the pieces are divided into 32
groups. The network first chooses a group (32 rows), and then a piece from that group (10 rows on
average). It was trained to work that way, so nothing is lost.

It doesn't always take the best score. It draws lots, and a higher score is a better ticket. In a talk the
good scores get some extra weight (temperature 0.8), in a dream the unlikely ones do (1.07). The timing of
your key presses is mixed into the random numbers.

## Words, and words that do things

The 512 word pieces were found by joining the letters that stand together most often in the training text,
again and again. Common words became one piece, such as ` dream` and ` pixel`. Rare words are built from
parts.

Some pieces are not text. When the network "says" one of these, the program does something:

| It says | The program |
|---|---|
| *name* | prints your name |
| *time* | reads the clock of the Ultimate |
| *speed*, *memory* | prints the speed it measured and the real size of your REU |
| *dreamt* | quotes the beginning of its last dream |
| *beep*, *sing*, *flash* | does exactly that |
| *sleep* | falls asleep after this answer |

So the network decides **when** to use your name, and the program knows **what** it is.

## Sleeping

When it falls asleep, nothing is reset. The cells still hold what is left of your talk, and the network
gets the special piece for "dream" instead of a line from you. A dream is at most 90 word pieces long. Then
it is quiet for four seconds and the next one starts.

The program writes down the first 60 characters of every dream, so it can tell you about it later. When you
wake it up, the network gets the special piece for "woken up" and says something about that.

The breathing is voice 3 of the SID: noise through a low-pass filter, one breath every five seconds. The
brainwave at the top is a picture of 320 × 8 pixels, made of 40 characters, that moves one pixel per frame.
Every dreamt word gives it a kick.

## What is where in memory

| C64 | |
|---|---|
| `$0801` | the program, with the unrolled loop |
| `$4000`-`$7EFF` | the 63 pages with products |
| `$7F00` | the row of weights that was just fetched |
| `$8000`-`$BFFF` | other tables, the word pieces and the 256 cells |
| `$C000` | the screen |
| `$E000` | the character set |

| REU | |
|---|---|
| `$000000` | header, tables and word pieces (copied to the C64 at the start) |
| `$006C00` | weights from cells to cells |
| `$036C00` | weights of the groups |
| `$038C00` | weights of the word pieces |
| `$058D00` | weights from word piece to cells |
| `$0B8D00` | the program itself |

The address counter of a real REU jumps back to zero after 512 KB. A row of weights across that line would
come out wrong, so there is an empty page in front of `$058D00` that shifts the rows just enough.

## The disk

The network is 750 KB, so it needs a 1581 disk. The loader sends its own code to the drive. That code reads
whole tracks and passes them on two bits at a time. On a real Ultimate 64 it takes about 70 seconds. At the
end a checksum is made over everything in the REU. On the next start it is checked again, and if it is
right, nothing has to be loaded.

## Training

The training text comes from a program, [`corpus/gen_corpus.py`](corpus/gen_corpus.py). It contains
questions, answers and patterns about 35 subjects, and lists of things a C64 might dream about. From those
it makes 20,000 talks and dreams: 11 MB of text, 3.6 million word pieces.

The network read all of it 15 times. That took 12 minutes on four CPU cores, without a graphics card.

## How we know it calculates correctly

A model in Python ([`tools/intmodel.py`](tools/intmodel.py)) defines every number the C64 should find, down
to the last bit. The tests run the real program in an emulated C64, play a talk and a dream, and compare:

- every word piece it chose, and every random number
- a checksum over all 256 cells after every word piece
- all 512 word pieces, fed to the network once each

They also start the disk, and check what you see when something is wrong: no REU, a REU that is too small,
the wrong drive, a missing file, or one single wrong bit.
