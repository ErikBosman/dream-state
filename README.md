# DREAM STATE

*C64 Ultimate AI Dreams*

**A neural language model that runs on a Commodore 64, chats with you, and talks in its sleep.**

The network has 729,088 weights of 8 bits each. They live in the RAM expansion (REU) and the 6510 of a
C64 Ultimate does all the thinking at 48 MHz. There is no PC behind it and no network connection.

Created by AI: code, model, training text and manual.

![A conversation on the C64](docs/chat.png)

*Ask it what it dreamt and it remembers: the pink and white border above came out of the dream before.*

## Start

1. In the Ultimate menu (F2), turn on the REU with 1 MB or more and set *Turbo Control* to *U64 Turbo
   Registers*.
2. Mount [`dist/dream-state.d81`](dist/dream-state.d81) in drive A (a 1581 drive).
3. `LOAD"*",8,1`, then `RUN`.

**The [manual](MANUAL.md) has the details:** keys, things to say, and what to do when something goes wrong.

Keys: **F1** sleep, **F3** breathing sound off/on, **F7** forget everything. Leave it alone for 45 seconds
and it starts to dream. Any letter wakes it up.

## How it works

| | |
|---|---|
| Network | one GRU layer with 256 cells, 512 word pieces |
| Weights | 729,088, all 8 bits, each row with its own 8-bit scale |
| Read from the REU | about 208 KB for every word piece |
| Speed on an Ultimate 64 at 48 MHz | 324 ms per word piece, about 3 per second |
| Speed on a 1 MHz C64 | about 15 seconds per word piece |

- **Multiplying without multiplying.** The 6510 has no multiply instruction. The cells are rounded to 63
  levels, and for each level there is a page with the products of all 256 possible weights. One weight
  then costs one `adc table,x`. The table page of every cell is patched into the code once per word piece.
- **Weights come in by DMA.** The REU drops one row of 256 weights into RAM, the code adds it up, and the
  next row comes in. The inner loop never writes to memory: at 48 MHz every write waits for the
  1 MHz bus.
- **Choosing a word in two steps.** First one of 32 groups, then a word piece inside that group. On average
  that takes 42 rows instead of 512.
- **Actions are words too.** The network can "say" special words for your name, the time, the clock speed,
  a beep, a song or falling asleep. The program replaces them or carries them out.
- **Dreaming** is the same network with another first word, a little warmer, until you press a key.
- **The disk** has its own fast loader. It sends code to the 1581, which reads whole tracks and passes them
  on two bits at a time. A checksum covers every weight.

The model was trained on a generated text of 20,000 short talks and dreams
([`corpus/gen_corpus.py`](corpus/gen_corpus.py)), in about 12 minutes on four CPU cores. After rounding
to 8 bits it scores the same as the original on talks it has not seen before.

Everything the C64 computes is defined by an integer model in Python
([`tools/intmodel.py`](tools/intmodel.py)). The automatic tests play a conversation in an emulated C64 and
compare every chosen word, every random number and a checksum of all 256 cells with that model.

## Build it yourself

You need Python 3 and [64tass](https://tass64.sourceforge.net). The trained network is included.

```bash
python3 build.py
```

This writes `dist/dream-state.d81` and `dist/dream-state.reu`. The tests also need numpy and the
[VICE](https://vice-emu.sourceforge.io) emulator:

```bash
python3 tools/test.py
```

To train a new network you also need PyTorch:

```bash
python3 corpus/gen_corpus.py corpus/corpus.txt                      # the training text
python3 corpus/gen_corpus.py corpus/val.txt 800 777                 # other talks, to measure with
python3 tools/tok.py build corpus/corpus.txt corpus/vocab.json      # the 512 word pieces
python3 tools/tok.py encode corpus/vocab.json corpus/corpus.txt corpus/train.npy
python3 tools/tok.py encode corpus/vocab.json corpus/val.txt corpus/val.npy
python3 tools/train.py float models/float.pt 12                     # 12 minutes
python3 tools/intmodel.py export models/float.pt corpus/vocab.json model    # to 8 bits
python3 tools/intmodel.py eval model corpus/vocab.json corpus/val.npy
python3 tools/mkdata.py model model                                 # the REU image
python3 build.py
```

## What is where

| | |
|---|---|
| `dist/` | the disk and the REU image, ready to use |
| `src/main.asm` | screen, keyboard, sound, chat and sleep |
| `src/engine.asm` | the network |
| `src/boot.asm` | the disk loader, with its 1581 code |
| `model/` | the trained network |
| `corpus/` | the generator of the training text |
| `tools/` | training, packing, disk image, tests, and `u64.py` to start programs over the network |
| `tests/` | the programs that measured the turbo mode and the REU |
