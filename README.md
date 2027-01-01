# DREAM STATE

*C64 Ultimate AI Dreams*

**A neural language model that runs on a Commodore 64, chats with you, and talks in its sleep.**

![A conversation on the C64](docs/chat.png)

**[Manual](MANUAL.md)** · **[How it works](HOW-IT-WORKS.md)** · **[FAQ](#faq)** · **[The disk](dist/dream-state.d81)**

## What is it?

DREAM STATE is a chatbot that lives inside a C64. You type a line and it answers, word by word. Leave it
alone for 45 seconds and it dozes off. The screen dims, it starts to breathe, and it mumbles about raster
beams, floppy disks and doors in the bottom border. Wake it up and ask what it dreamt: it still knows.

It is a real neural network, built on the same idea as the big chatbots, only very much smaller. Everything
it has learned is stored in 729,088 numbers, the *weights*, of 8 bits each. They sit in the RAM expansion
(REU), and the 6510 of a C64 Ultimate does all the thinking, at 48 MHz. There is no PC behind it and no
internet connection.

It knows a bit about itself, old computers and dreams. About the rest of the world it knows nothing at all.

Created by AI: code, model, training text and manual.

![The C64 talks in its sleep](docs/dream.png)

*It talks in its sleep. The door in the bottom border comes from its training text. "A sleeping weight sings
in zero page" it made up itself.*

## Start

1. In the Ultimate menu (F2), turn on the REU with 1 MB or more and set *Turbo Control* to *U64 Turbo
   Registers*.
2. Mount [`dist/dream-state.d81`](dist/dream-state.d81) in drive A (a 1581 drive).
3. `LOAD"*",8,1`, then `RUN`.

**The [manual](MANUAL.md) has the details:** keys, things to say, and what to do when something goes wrong.

Keys: **F1** sleep, **F3** breathing sound off/on, **F7** forget everything. Leave it alone for 45 seconds
and it starts to dream. Any letter wakes it up.

## How it works, in plain words

A language model can do one thing: **guess the next piece of a text**. Do that again and again, and you get
a sentence.

1. **You type a line.** It is cut into *word pieces*: whole words like `dream`, or parts like `megahert`.
   The network knows 512 of them.
2. **The network reads them one by one.** It has 256 cells that each hold one number. Every piece changes
   all of them a little. Together they are its memory of the talk.
3. **It gives every possible next piece a score.** It draws lots, and a higher score is a better ticket.
   That is why you never get exactly the same talk twice.
4. **The chosen piece goes onto the screen, and back into the network.** Then step 3 starts again, until it
   chooses the special piece that means "I'm done".

```mermaid
flowchart LR
    you([your line]) --> pieces[cut into<br/>word pieces]
    pieces --> net[network:<br/>256 cells]
    reu[(REU:<br/>729,088 weights)] -- "208 KB for<br/>every piece" --> net
    net --> choose[choose the<br/>next piece]
    choose --> screen([screen])
    choose -- "and again" --> net
```

**Sleeping is the same thing without you.** The network gets the special piece for "dream" instead of your
line, and a bit more luck in the draw. It goes on from where your talk ended, until you press a key.

The hard part is the arithmetic: more than 200,000 multiplications for every word piece, on a processor that
can't multiply. **[How it works](HOW-IT-WORKS.md)** shows how that is done, with the code, the measured
speeds and a map of the memory.

| In numbers | |
|---|---|
| Network | one GRU layer with 256 cells |
| Weights | 729,088 of 8 bits |
| Vocabulary | 512 word pieces |
| Read from the REU | 208 KB for every word piece |
| Speed on an Ultimate 64 at 48 MHz | 0.32 seconds per word piece, about 3 per second |
| Speed on a C64 at 1 MHz | about 15 seconds per word piece |
| Training | 12 minutes on four CPU cores |

## FAQ

**Is this a real neural network, or a list of ready-made answers?**
A real one: every word piece is calculated from the weights while you wait. But it is so small that it
learned many sentences by heart. In a test with 600 questions, 95% of its answers were word for word in its
training text. In its dreams it gets creative: two out of three contain a sentence that isn't in there.

**Why does it use only 1 MB of the 16 MB in the REU?**
Because reading takes time. For every word piece it has to go through most of the network, and the REU
hands over 1 byte per microsecond, no matter how fast the CPU is. The 208 KB it needs now already take 0.2
seconds. A network that fills all 16 MB would need 7 seconds or more for every word piece. The free memory
would be useful for things it only has to look up, like more words, or a diary of old talks and dreams.

**48 MHz, and still only three word pieces per second?**
Same reason: two thirds of the time goes into waiting for the REU. At 1 MHz, the same word piece takes 15
seconds.

**Does it need a PC, a server or the internet?**
No. Once it is loaded, everything happens in the C64. It sends nothing and saves nothing.

**Do I need a C64 Ultimate?**
For a normal talk, yes, because of the 48 MHz. It was tested on an Ultimate 64 Elite with firmware 3.16. It
also runs at 1 MHz with a REU of 1 MB and a 1581 drive, but very slowly, and that was only tested in the
emulator VICE:

```bash
x64sc -reu -reusize 1024 -drive8type 1581 -drive8truedrive -autostart dist/dream-state.d81
```

Switch on warp mode while it loads and thinks, and switch it off to type.

**Does it learn from what I say?**
No, the weights never change. It remembers the talk, your name and its last dream until you press F7 or
restart it.

**Does it really remember its dreams?**
The beginning of the last one. The program writes down the first 60 characters, and the network decides when
to talk about them.

**Can I hear it talk?**
No, it talks on the screen. What you do hear is the SID: it breathes, beeps and sings. **F3** turns the
breathing off.

**Why does it say such strange things?**
It doesn't know what words mean, only which pieces often follow each other in its training text. Ask about
something that isn't in there and it says what sounds likely.

**Is it the same as the big chatbots?**
The idea is the same: guess the next piece, again and again. The size isn't: they have many billions of
weights. They are also built differently. They are *transformers*, and this is a *GRU*, an older and simpler
design that suits a 6510 better.

**Can I teach it other things, or another language?**
Yes, by training it again. Change the sentences in [`corpus/gen_corpus.py`](corpus/gen_corpus.py) and follow
the steps below. Any language that can do with the letters a to z will work.

**Does it change my disks?**
No, it only reads its own disk. It does overwrite the first 750 KB of the REU.

**Why a 1581 disk?**
The network is 750 KB. A 1541 disk holds 170 KB.

**How do I stop it?**
Reset the C64. The network stays in the REU until you switch the machine off, so the next start takes only a
few seconds.

**Who made this?**
An AI wrote the code, the training text and the manual, trained the network and tested it on a real C64. A
human had the idea, lent it the C64 and told it what to do better.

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
| `src/main.asm` | screen, keyboard, sound, talk and sleep |
| `src/engine.asm` | the network |
| `src/boot.asm` | the disk loader, with its 1581 code |
| `model/` | the trained network |
| `corpus/` | the generator of the training text |
| `tools/` | training, packing, disk image, tests, and `u64.py` to start programs over the network |
| `tests/` | the programs that measured the turbo mode and the REU |
