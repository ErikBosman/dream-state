# DREAM STATE

*C64 Ultimate AI Dreams*

**Neural language models that run on a Commodore 64, chat with you, and talk in their sleep.**

![DREAM STATE 16 on the C64](docs/16mb-chat.png)

**[Manual](MANUAL.md)** · **[How it works](HOW-IT-WORKS.md)** · **[FAQ](#faq)** ·
**Downloads:** [16 MB: REU file](dist/16mb/dream-state-16mb.reu) + [program](dist/16mb/dream-state-16mb.prg) ·
[1 MB: the disk](dist/dream-state.d81)

## What is it?

DREAM STATE is a chatbot that lives inside a C64. You type a line and it answers, word by word. Leave it
alone for 45 seconds and it dozes off. The screen dims, it starts to breathe, and it mumbles about raster
beams, floppy disks and doors in the bottom border. Wake it up and ask what it dreamt: it still knows.

It is a real neural network, built on the same idea as the big chatbots, only very much smaller. Everything
a network has learned is stored in 729,088 numbers, the *weights*, of 8 bits each. They sit in the RAM
expansion (REU), and the 6510 of a C64 Ultimate does all the thinking, at 48 MHz. There is no PC behind it
and no internet connection.

Created by AI: code, models, training text and manual.

There are two versions:

- **DREAM STATE 16** (2027.3.0.0) fills a 16 MB REU with **twenty-one** of those networks. Seventeen are awake
  during the day, each with its own subject: the C64, code, games, music, the demo scene, old computers,
  AI, space, nature, animals, food, feelings, daily life, sums, science, the world, and itself. A
  *network picker* reads your line and chooses who answers. A *spelling help* fixes your typing mistakes
  first. A *diary* in the REU keeps your name, what you like, your last 256 lines and its last 256 dreams, and
  is saved to a file on the USB stick. It knows the time of day and talks accordingly. At night four other
  networks dream, drawn by lot and by the mood of the day: calm dreams, small nightmares, poems, and echoes of
  your day in made-up words, with a place and a companion that come back all night. Whisper a word while it
  sleeps and it turns up in the next dream. In the morning it reports on the night. And now and then a sheep
  jumps over the dotted line.
- **DREAM STATE** (2027.0.0.2) is the original: one network in 1 MB, on one disk that loads itself. It
  knows a bit about itself, old computers and dreams.

On an Ultimate 64 with firmware 3.16 the 1 MB version thinks of seven to eight word pieces per second, DREAM STATE 16
of about ten: its networks learned to skip a third of the work.

![Asleep, with a sheep in mid-jump](docs/16mb-dream.png)

*DREAM STATE 16 asleep, in the emulator, after a short talk about the sid chip and a friend who likes cats.
The dreams borrow from it: drift tries to remember what "chip" means, and a bear made of pixels says "cats" and
swims away. In between, verse rhymes "night and day" with "in the grey". The name at the left of the dotted
line is the network that is dreaming, drawn by lot for every dream: now glitch, stuck in a loop. The sheep is
counted at the top of its jump.*

## Start

**DREAM STATE 16:**

1. In the Ultimate menu (F2), turn on the REU at **16 MB** and set *Turbo Control* to *U64 Turbo
   Registers*.
2. Select [`dream-state-16mb.reu`](dist/16mb/dream-state-16mb.reu) on your USB stick and choose
   **Load into REU**.
3. Select [`dream-state-16mb.prg`](dist/16mb/dream-state-16mb.prg) and choose **Run**.

**The 1 MB version:**

1. In the Ultimate menu (F2), turn on the REU with 1 MB or more and set *Turbo Control* to *U64 Turbo
   Registers*.
2. Mount [`dist/dream-state.d81`](dist/dream-state.d81) in drive A (a 1581 drive).
3. `LOAD"*",8,1`, then `RUN`.

**The [manual](MANUAL.md) has the details:** keys, things to say, the twenty-one networks, keeping the diary,
and what to do when something goes wrong.

Keys of DREAM STATE 16: **F1** sleep or wake, **F3** breathing sound off/on, **F5** network name off/on, **F6** status,
**F7** night mode, **F8** forget everything. Leave it alone for 45 seconds and it starts to dream; RETURN wakes it up.
(The 1 MB version: **F1** sleep, **F3** breathing, **F7** forget, any letter wakes it.)

## How it works, in plain words

A language model can do one thing: **guess the next piece of a text**. Do that again and again, and you get
a sentence.

1. **You type a line.** It is cut into *word pieces*: whole words like `dream`, or parts like `megahert`.
   The network knows 512 of them.
2. **The network reads them one by one.** It has 256 cells that each hold one number, and every piece changes
   them. Together they are its short-term memory.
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
line, and a bit more luck in the draw. It goes on until you press a key.

The hard part is the arithmetic: more than 200,000 multiplications for every word piece, on a processor that
can't multiply. **[How it works](HOW-IT-WORKS.md)** shows how that is done, with the code, the measured
speeds and a map of the memory.

### DREAM STATE 16: twenty-one networks, one at a time

One network as big as 16 MB would be far too slow: every word piece would mean fetching 12 MB from the REU and
12.6 million multiplications, about seven seconds. So DREAM STATE 16 keeps twenty-one networks of the original size, and only one of them thinks at a time.
Before a network reads your line, two quick helpers read it first:

1. **The spelling help** looks up every word in a dictionary of 4727 words. A word that is one typing
   mistake away from a known word becomes that word. `whats the capitl of frnace` becomes
   `what's the capital of france`. Names stay as they are: 765 first names are in the dictionary, and so is
   the name you told it.
2. **The network picker** scores the words and word pairs of the line for each of the seventeen day
   networks, and picks the highest score. Here it picks **world**. For a line like `why` it picks nobody,
   and the network that answered last goes on.
3. **The chosen network** comes into the C64's memory (a few kilobytes of it: the weights stay in the REU)
   and answers, piece by piece, exactly like the 1 MB version.
4. **The diary** gets your line, and later the dream. Some networks can read from it.

```mermaid
flowchart LR
    you([your line]) --> spell[spelling help:<br/>4727 words]
    spell --> pick[network picker]
    pick -- "world" --> net[one of 17<br/>day networks]
    reu[(REU 16 MB:<br/>21 networks)] --> net
    net --> screen([screen])
    spell --> diary[(diary)]
    diary -.-> net
```

| In numbers | DREAM STATE 16 | DREAM STATE (1 MB) |
|---|---|---|
| Networks | 21, one GRU layer with 256 cells each | 1, the same size |
| Weights | 21 × 729,088 of 8 bits (65,536 of each always 0) | 729,088 of 8 bits |
| Vocabulary | 512 word pieces per network | 512 word pieces |
| Read from the REU | 144 KB for every word piece | 208 KB |
| Speed on an Ultimate 64 at 48 MHz (firmware 3.16) | about 0.093 seconds per word piece, about 10 per second (calculated) | 0.13 seconds, 7 to 8 per second |
| Speed on a C64 at 1 MHz | about 3 seconds per word piece | about 4 seconds (measured in an emulator) |
| Spelling help | 4727 words (765 of them names), fixes one typing mistake per word | none |
| Network picker | 8192 × 18 weights of 8 bits, right on 98% of unseen test lines | none |
| Diary | name, likes, home, 256 lines, 256 dreams, the sheep | name and the last dream |
| Training | about 24 minutes per network on one CPU core | 12 minutes on four CPU cores |

## FAQ

[What it is](#what-it-is) · [Hardware](#hardware) · [Talking](#talking) · [Dreaming](#dreaming) ·
[Changing it](#changing-it)

### What it is

**Is this a real neural network, or a list of ready-made answers?**
A real one: every word piece is calculated from the weights while you wait. But it is so small that it
learned many sentences by heart. In a test with 600 questions, 97% of its answers were word for word in its
training text. In its dreams it gets creative: two out of three contain a sentence that isn't in there.

**Is it the same as the big chatbots?**
The idea is the same: guess the next piece, again and again. The size isn't: they have many billions of
weights. They are also built differently. They are *transformers*, and this is a *GRU*, an older and simpler
design that suits a 6510 better.

**Are weights of 8 bits good enough?**
Yes. We compared it with the original, which has 32 bits for every weight. On talks they had never seen, both
get the same score.

**Does it need a PC, a server or the internet?**
No. Once it is loaded, everything happens in the C64. It sends nothing. The 1 MB version saves nothing; the
16 MB version writes its diary into the REU, and nowhere else.

**Who made this?**
An AI wrote the code, the training texts and the manual, trained the networks and tested them on a real C64.
A human had the idea, lent it the C64 and told it what to do better.

**Which version should I use?**
DREAM STATE 16 if your REU can be set to 16 MB, as on an Ultimate 64: it knows far more subjects, reads past
your typing mistakes and keeps a diary. The 1 MB version is simpler to start, because it loads itself from
one disk, and it also runs on an original C64 with a 1 MB REU and a 1581 drive (slowly).

### Hardware

**Do I need a C64 Ultimate?**
For a normal talk, yes, because of the 48 MHz. It was tested on an Ultimate 64 Elite with firmware 3.16. It
also runs at 1 MHz with a REU of 1 MB and a 1581 drive, but very slowly, and that was only tested in the
emulator VICE:

```bash
x64sc -reu -reusize 1024 -drive8type 1581 -drive8truedrive -autostart dist/dream-state.d81
```

Switch on warp mode while it loads and thinks, and switch it off to type.

**Can I use an old Commodore REU?**
Only if it was expanded to 1 MB or more. The network is 750 KB, and the biggest original, the 1750, has 512 KB.

**48 MHz, and still only eight to ten word pieces per second?**
In the 1 MB version every word piece needs 208 KB from the REU and 207,000 multiplications. With firmware 3.16 the REU hands over
3.5 MB per second in turbo mode, so the fetching takes about 58 ms and the sums about 55 ms. At 1 MHz, the same
word piece takes 4 seconds. Before the update to firmware 3.16 we measured 1 byte per microsecond from the REU,
and 0.32 seconds per word piece. DREAM STATE 16 skips a third of both (its reset gate doesn't look at the cells),
which makes about 93 ms.

**Why does the 1 MB version use only 1 MB of the 16 MB in the REU?**
For the same reason. A network that fills all 16 MB would need about seven seconds for every word piece. That's
why DREAM STATE 16 fills the 16 MB with twenty-one small networks instead of one big one, plus things it only has to
look up: the dictionary, the network picker and the diary. Only one network thinks at a time, so it is just as
fast as the 1 MB version.

**Why twenty-one small networks, and not one that knows everything?**
A network of this size can only learn so much. Give it seventeen subjects, and it learns each of them badly.
Give every subject its own network, and each one has all 729,088 weights for its own subject. The network
picker does the rest. It is the same trick the big chatbots call a *mixture of experts*, in a very simple form.

**Why a 1581 disk? Does an SD2IEC work?**
The network is 750 KB, and a 1541 disk holds 170 KB. An SD2IEC won't work, because the loader runs its own code
in the drive. On an Ultimate you don't need the disk at all: see *Without the wait* in the
[manual](MANUAL.md#start-it).

**Does it work on an NTSC machine?**
Nobody has tried it yet. It should, but the breathing and the song will be a bit faster, because the program
counts screen frames.

**Does it change my disks?**
No, it only reads its own disk. It does overwrite the REU: the first 750 KB (1 MB version), or all of it (16 MB).

**Can I load the REU file of DREAM STATE 16 from a disk?**
No, at 16 MB it would need more than twenty 1581 disks. Load it from a USB stick with the Ultimate menu.

**How do I stop it?**
Reset the C64. The network stays in the REU until you switch the machine off, so the next start takes only a
few seconds.

### Talking

**What can I talk about?**
Itself, its memory and its speed, other computers, games, music, the weather, love, being sad, the meaning of
life. It can tell a joke or a story, sing and beep. The [manual](MANUAL.md#talk-to-it) has a list of things to
say. In English only.

**Why does it say such strange things?**
It doesn't know what words mean, only which pieces often follow each other in its training text. Ask about
something that isn't in there and it says what sounds likely.

**Does it understand typing mistakes?**
DREAM STATE 16 does, most of the time: its spelling help changes a word it doesn't know into the most common
known word that is one typing mistake away, and it shows you the line as it read it. Names stay as you typed
them: it knows 765 first names, and it never changes the name you told it. The 1 MB version hardly
understands them. It cuts a word it doesn't know into parts that it has never seen together. We tried `helo`
five times: it gave five odd answers and never once said hello.

**How does DREAM STATE 16 know which network should answer?**
The network picker has learned, for 8192 groups of words and word pairs, how much each one points to each
subject. It adds up the points of the words in your line and takes the highest. On 6000 test lines it had
never seen, it chose right 98 times out of 100, and 94 times when one word of every line had a typing mistake. Lines like `why` or `tell me more`
don't point anywhere, and then the network that answered last goes on.

**Does it remember what I said before?**
The 1 MB version remembers your name and its last dream, until you press F7 or restart it, because the program
writes those down. DREAM STATE 16 writes much more into its diary: your name, something you like, where you
live, your last 256 lines and its last 256 dreams, and that survives a reset. Ask it `what do you know about
me` or `what did we talk about`. The networks themselves forget quickly. In their training text every question
stands on its own, so they start afresh with every line. In a test, three word pieces into the next line only
1% was left of the talk before.

**Can it keep the diary when I switch off?**
Not by itself, because the REU forgets everything without power. But the Ultimate can save the whole REU to a
file: *C64 Machine > Save REU Memory*. Load that file next time instead of the original. It keeps working
with newer versions of the program, as long as they use the same REU image, and
[`16mb/tools/diary.py`](16mb/tools/diary.py) carries it over to one that doesn't. The
[manual](MANUAL.md#the-diary-16-mb) shows how.

**Does it learn from what I say?**
No, the weights never change.

**Can it do sums?**
DREAM STATE 16 has a network for numbers. With numbers up to 12 it gets plus, minus and times right 99 times
out of 100. But it doesn't calculate: it learned the answers, the way you learned the tables at school, and
for bigger sums it says they are too big for it. The 1 MB version can't do sums at all: ask it what 2+2 is,
and it will send you to BASIC.

**Can I hear it talk?**
No, it talks on the screen. What you do hear is the SID: it breathes, beeps and sings. The hiss is its breath.
**F3** turns that off.

### Dreaming

**Are the dreams stored somewhere?**
They are made up on the spot, word by word. In the 1 MB version by the same network that talks to you; in
DREAM STATE 16 by three networks that only dream: drift, glitch and verse, one of them drawn by lot for every dream. DREAM
STATE 16 writes every dream into its diary afterwards.

**Does it dream the same things over and over?**
It used to. Up to version 2027.2.0.2 the night networks learned from about thirty sentences each, and recited
them: of 200 poems, 55 were a poem it had written before. Since 2027.2.1.0 their texts are built from parts,
hundreds of places, things, animals and colours with sentences to put them in, so they make new combinations.
Pieces of sentences from the last twenty dreams now come back 9% of the time instead of 36%, counted by how
often each network dreams. Dreams also borrow your
words: the last eight names and things you typed are kept in the diary, and a night network can say `<word>` to
have one of them printed. After a talk about the sid chip and your friend fred, it may dream *balloons spelled
sid in the sky*. [How it works](HOW-IT-WORKS.md#23-the-night-and-the-sheep) has the numbers.

**Does it really remember its dreams?**
The 1 MB version remembers the beginning of the last one: the program writes down the first 60 characters, and
the network decides when to talk about them. DREAM STATE 16 keeps its last 256 dreams, and can tell you an old
one when you ask for it.

**What is the sheep?**
A joke. Sleepers count sheep, so while DREAM STATE 16 sleeps a small sheep trots along the dotted line now and
then, and jumps. Every jump is counted in the diary. Ask `how many sheep did you count`.

**Can I let it dream all night?**
Yes. It goes on until someone presses a key, and it doesn't need more memory for the thousandth dream than for
the first. We left it alone for half an hour in the emulator, and it was still dreaming.

### Changing it

**Can I teach it other things, or another language?**
Yes, by training it again. For the 1 MB version, change the sentences in
[`corpus/gen_corpus.py`](corpus/gen_corpus.py); for DREAM STATE 16, the texts in [`16mb/texts/`](16mb/texts),
one for each network. Then follow the steps below. Any language that can do with the letters a to z will work.
You don't need a graphics card: a network takes 12 to 25 minutes on an ordinary PC.

**Can I make the network bigger?**
Not without changing the program, because that is written for 256 cells. And it gets slower quickly: twice as
many cells means four times as many weights to fetch and to multiply, so about half a second for every word
piece.

**Can I change the green?**
Yes: `C_BRIGHT` and `C_DIM` in [`src/main.asm`](src/main.asm), [`src/boot.asm`](src/boot.asm) and
[`16mb/src/main16.asm`](16mb/src/main16.asm) are the two colours. Then build it again.

## Build it yourself

You need Python 3 and [64tass](https://tass64.sourceforge.net). The trained networks are included.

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

### DREAM STATE 16

The builder also needs numpy:

```bash
python3 16mb/build16.py
```

This writes `dist/16mb/dream-state-16mb.reu`, `.prg` and `.d81`. The tests replay a whole scripted talk,
night included, in VICE and compare every word piece, every random number and the state of the network after
every step with the Python version:

```bash
python3 16mb/test16.py
```

To train the networks again you need PyTorch. Each one takes about 25 minutes on one CPU core, so run a few at
the same time if you have the cores:

```bash
16mb/tools/pipeline.sh 01-self work                 # text, word pieces, training, 8 bits: work/01-self/model
CHARS=16000000 16mb/tools/pipeline.sh 18-drift work 48   # the night networks: more text, more training
python3 16mb/tools/lex.py build 16mb/lex            # the spelling help and the network picker
```

Copy each `work/NN-name/model` to `16mb/model/NN-name/model` and build again, with `--new-image`: new networks
make a new REU image, and the build only accepts one that [`16mb/IMAGE`](16mb/IMAGE) names.

## What is where

| | |
|---|---|
| `dist/` | the disk and the REU image of the 1 MB version, ready to use |
| `dist/16mb/` | the REU image, the program and its disk of DREAM STATE 16 |
| `src/main.asm` | screen, keyboard, sound, talk and sleep (1 MB) |
| `src/engine.asm` | the network, the same in both versions |
| `src/boot.asm` | the disk loader, with its 1581 code |
| `16mb/src/main16.asm` | DREAM STATE 16: switching networks, spelling help, picker, diary, the sheep |
| `model/` | the trained network of the 1 MB version |
| `16mb/model/` | the twenty-one trained networks |
| `16mb/lex/` | the dictionary, the spelling tables and the network picker |
| `16mb/texts/` | what each of the twenty-one networks learned from, in a small template language |
| `16mb/tools/` | text generator, training, picker and spelling help, REU image, test checker, pictures, moving a diary to a new image, counting repeated dreams, upgrading a running Ultimate |
| `corpus/` | the generator of the training text (1 MB) |
| `tools/` | training, packing, disk image, tests, and `u64.py` to start programs over the network |
| `tests/` | the programs that measured the turbo mode and the REU |
