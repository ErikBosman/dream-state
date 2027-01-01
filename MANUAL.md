# DREAM STATE: manual

Version **2027.2.1.0** (16 MB) and **2027.0.0.2** (1 MB). What changed: see [versions](#versions).

DREAM STATE is a small language model that lives in your Commodore 64. You type, it answers. When you
leave it alone it falls asleep, and then it talks in its sleep. Everything happens inside the C64: the
networks sit in the RAM expansion (REU) and the 6510 does all the thinking. Nothing goes over the
internet.

Code, models and words were created by AI.

There are two versions:

| | **DREAM STATE 16** (2027.2.1.0) | **DREAM STATE** (2027.0.0.2) |
|---|---|---|
| REU | **16 MB** | 1 MB or more |
| Networks | 20: 17 for the day, each with its own subject, and 3 for the night | 1 |
| Typing mistakes | mostly fixed before it reads your line | not understood |
| Memory | a diary in the REU: your name, what you like, where you live, 256 lines, 256 dreams | your name and the last dream |
| Start | load the `.reu` file into the REU, then run the program | one disk, loads itself |
| Extras | a sheep, now and then, while it sleeps | |

Both answer at the same speed: seven to eight word pieces per second on an Ultimate 64 with firmware 3.16.

- [What you need](#what-you-need) · [Set up the Ultimate](#set-up-the-ultimate-once)
- [Start DREAM STATE 16](#start-dream-state-16) · [Start the 1 MB version](#start-the-1-mb-version)
- [Keys](#keys) · [Talk to it](#talk-to-it) · [The twenty networks](#the-twenty-networks-16-mb) ·
  [Typing mistakes](#typing-mistakes-16-mb) · [The diary](#the-diary-16-mb)
- [Let it sleep](#let-it-sleep) · [When something goes wrong](#when-something-goes-wrong) ·
  [Good to know](#good-to-know) · [Versions](#versions)

## What you need

- a **Commodore 64 Ultimate** or **Ultimate 64**, for the 48 MHz
- for DREAM STATE 16: the REU at **16 MB**, and the files **`dist/16mb/dream-state-16mb.reu`** and
  **`dist/16mb/dream-state-16mb.prg`** (or **`dream-state-16mb.d81`**) on a USB stick
- for the 1 MB version: a REU of **1 MB or more** and the disk **`dist/dream-state.d81`**

Made and tested on a PAL machine.

## Set up the Ultimate (once)

Open the Ultimate menu, press **F2** and check these settings:

| Where | Setting | Value |
|---|---|---|
| C64 and Cartridge Settings | RAM Expansion Unit | **Enabled** |
| C64 and Cartridge Settings | REU Size | **16 MB** (the 1 MB version is happy with 1 MB or more) |
| U64 Specific Settings | Turbo Control | **U64 Turbo Registers** |
| U64 Specific Settings | CPU Speed | **48** |
| C64 and Cartridge Settings | Command Interface | Enabled, if you want it to know the time |

A firmware update can switch the REU off. If DREAM STATE says there is no RAM expansion, look here first.

## Start DREAM STATE 16

1. In the Ultimate menu, go to **`dream-state-16mb.reu`** on your USB stick, press RETURN and choose
   **Load into REU**. This puts the twenty networks, the dictionary and an empty diary into the REU.
2. Go to **`dream-state-16mb.prg`** and choose **Run**. Or mount `dream-state-16mb.d81` and type
   `LOAD"*",8,1` and `RUN`.
3. It checks the REU, tells you how many lines and dreams are in its diary, and wakes up.

![DREAM STATE 16 talking](docs/16mb-chat.png)

The REU keeps everything until you switch the machine off. After a reset, start the program again
(step 2): it still knows you.

**Every time you switch on:** choose **Preload on Startup** on the `.reu` file (step 1) and set
*C64 and Cartridge Settings > REU Preload* to **Enabled**. The Ultimate then loads the file by itself at
power-on. Note that this loads the file as it is on the stick, with its diary (an empty one, unless you
saved your own: see [the diary](#the-diary-16-mb)).

## Start the 1 MB version

1. Mount `dream-state.d81` in drive A. If the Ultimate asks *Change drive type to 1581?*, choose **OK**.
2. Type `LOAD"*",8,1` and then `RUN`.
3. The first time, the disk moves the network into the REU. On an Ultimate 64 this takes about 70 seconds;
   a bar shows how far it is.

After that the network stays in the REU until you switch the machine off, so the next start takes only
a few seconds. Hold **SPACE** at the start to load it from the disk again anyway.

![The disk loader](docs/loading.png)

**Without the wait:** copy `dist/dream-state.reu` to your USB stick, select it in the Ultimate menu and
choose **Load into REU**. Then start the disk: it finds the network and starts at once. With **Preload
on Startup** and the setting *REU Preload: Enabled*, the Ultimate does this by itself every time you
switch it on.

## Keys

The same in both versions, except **F5**.

| Key | What it does |
|---|---|
| **RETURN** | send your line |
| **DEL** | rub out the last character |
| **F1** | go to sleep now |
| **F3** | breathing sound off or on |
| **F5** | the name of the network at the left of the dotted line off or on (16 MB) |
| **F7** | forget everything: your name and the talk so far (16 MB: the whole diary) |
| any letter, SPACE or RETURN | wake it up while it sleeps |

## Talk to it

Type in lower case and press RETURN. Short, simple English works best. The answer appears word by word,
seven to eight pieces per second.

| Say | What happens |
|---|---|
| `hello`, `how are you` | small talk |
| `who are you`, `where do you live` | it tells you about itself |
| `my name is alex` | it remembers your name |
| `what is my name?` | and it still knows it later |
| `how fast are you` | the real speed it measured at the start |
| `how much memory do you have` | the real size of your REU |
| `what time is it` | the real time at that moment, if the Command Interface is on |
| `tell me a story`, `tell me a joke` | it does its best |
| `sing`, `beep`, `flash the screen` | it really does that |
| `go to sleep`, `good night` | it falls asleep and starts to dream |
| `what did you dream` | a piece of its last dream |
| `help` | a hint |

It never gives exactly the same talk twice, because every word is chosen with a bit of chance.

**Only in DREAM STATE 16:**

| Say | What happens |
|---|---|
| `what is the capital of japan`, `tell me about cats`, `what is 7 plus 5` | another network answers: see below |
| `i live in utrecht`, `i like pizza` | it writes that down |
| `what do you know about me`, `where do i live` | and reads it back |
| `what did we talk about` | the last three subjects |
| `what did i say` | one of your last sixteen lines, word for word |
| `tell me an old dream` | one of its last 32 dreams, from the diary |
| `how many sheep did you count` | the real number |
| `how many networks do you have` | it explains its twenty brains |

## The twenty networks (16 MB)

DREAM STATE 16 has twenty networks of the same size as the one in the 1 MB version. Seventeen are awake
during the day, each with its own subject. Before it answers, a *network picker* reads your line and
chooses the one that fits best. Its name appears at the left end of the dotted line, above your input.
**F5** hides the name, and shows it again.

| Network | Talks about | Try |
|---|---|---|
| **self** | itself, you, the diary, sleeping, jokes and stories | `who are you`, `do you remember me` |
| **machine** | the C64: chips, ports, drives, the REU, the Ultimate | `tell me about the sid chip` |
| **code** | BASIC, machine code, bugs, hex, other languages | `what is a goto` |
| **games** | games, high scores, joysticks, adventures, chess | `what is your favourite game` |
| **music** | music, the SID as an instrument, bands, dancing | `do you like jazz` |
| **demo** | the demo scene, scroll texts, raster bars, pixel art, colours | `what is a demo party` |
| **history** | old computers, the Amiga, the first computers, the internet | `do you know the amiga` |
| **mind** | AI, robots, thinking, time, the big questions | `can a computer think` |
| **space** | planets, stars, rockets, black holes | `tell me about mars` |
| **nature** | weather, seasons, the sea, trees, mountains | `do you like rain` |
| **animals** | pets, sheep, birds, fish, dinosaurs | `do you like cats` |
| **food** | food and drink, cooking, coffee, stroopwafels | `what is your favourite food` |
| **heart** | feelings, love, friends, family, being sad | `i feel sad` |
| **life** | work, school, money, travel, tv, hobbies, sleep | `i hate mondays` |
| **numbers** | sums up to 12, pi, primes, infinity | `what is 7 times 8` |
| **science** | atoms, electricity, the body, inventions | `how does a magnet work` |
| **world** | countries, capitals, languages, the Romans and the Vikings | `what is the capital of norway` |

A line that doesn't point anywhere, like `why` or `tell me more`, stays with the network that answered
last. The picker is right about 98 times out of 100 on test lines it had never seen. When it is wrong,
the answer is usually still polite nonsense about the wrong subject: say it again with a clearer word in it.

The numbers network gets sums with numbers up to 12 right about 99 times out of 100. Bigger sums it
declines. It learned the answers, it does not calculate them.

The other three networks only dream: see [let it sleep](#let-it-sleep).

## Typing mistakes (16 MB)

DREAM STATE 16 reads your line through a dictionary of 4272 words first. A word it doesn't know but that
is one typing mistake away from a word it knows (a letter missing, one too many, one wrong, two swapped)
becomes that word, the most common one if there are more. Some short forms become their words too:
`u` is *you*, `r` is *are*, `pls` is *please*, `thx` is *thanks*, `im` is *i'm*.

When you press RETURN, your line moves up into the text window the way the networks read it. You type
`whats the capitl of frnace`, and it shows:

```
▶ what's the capital of france
```

Names stay as you typed them. 765 common first names are in the dictionary, from `aaron` and `anouk` to
`zeynep` and `zoran`; the name in its diary stays wherever you type it; and so does the word after
`my name is`, `call me`, `i'm` or `i am`. Places stay too: everything after `i live in`, `i'm from` or
`i come from`. A name it doesn't know can still change in the middle of a line: `my friend zed` becomes
`my friend red`.

## The diary (16 MB)

DREAM STATE 16 keeps a diary in the REU:

- your name, something you like and where you live, as soon as you tell it (`my name is ...`,
  `i like ...`, `i live in ...`)
- the last 256 lines you typed, as it read them
- the last 256 dreams
- the subjects you talked about, and how many sheep it counted
- the last eight names and things you typed, such as `fred` or `pizza`, which turn up in its dreams

Some networks know how to read from it: ask `what do you know about me`, `what did we talk about`,
`what did i say`, `tell me an old dream` or `how many sheep did you count`. When you start the program
again, it says how many lines and dreams it has, and welcomes you back by name.

The diary lives as long as the REU keeps its contents: a reset is fine, switching off is not.

**To keep the diary:** before you switch off, open the Ultimate menu and choose **C64 Machine > Save REU
Memory**. This writes the whole REU, all 16 MB, to a file on your USB stick. Next time, choose **Load into
REU** on that file instead of on `dream-state-16mb.reu`. To start afresh, load the original file again,
or press **F7**. A saved diary also works with a newer program, as long as that uses the same REU image: the
[versions](#versions) say when the image changes.

**To take the diary to a version with a new REU image:** copy the saved file to a PC with Python, and run

```
python3 16mb/tools/diary.py saved.reu dream-state-16mb.reu new.reu
```

with `dream-state-16mb.reu` of the new version. It writes `new.reu`: the new image with your diary. Load that one
into the REU.

## Let it sleep

It falls asleep when you press **F1**, when you say good night, or when you do not touch a key for
**45 seconds**. The screen dims, it breathes softly and it starts to mumble. The dreams are made up on
the spot, word by word, for as long as you let it sleep.

In DREAM STATE 16 three networks dream during the night. Before every dream it draws lots: drift dreams half
of the time, glitch and verse a quarter each. The brainwave, the waving line at the top, shows who is dreaming,
also when **F5** has hidden the name:

| Network | Dreams | Brainwave |
|---|---|---|
| **drift** | calm and slow: strange places, things that turn into other things, pieces of the day | slow, wide waves |
| **glitch** | small nightmares and strange bugs: error messages, the reset button, letters falling off the screen | a stumbling square wave |
| **verse** | short rhyming poems, on more than one line | a heartbeat |

The dreams are made up from pieces: hundreds of places, things, animals and colours, put together in new ways.
They also borrow from your day: the names and things you typed (the last eight), lines you typed, your name and
what you like. After a talk about pizza and your friend fred, fred may turn up in zero page.

Every dream goes into the diary. Now and then a small sheep trots along the dotted line and jumps. It is
counted at the top of its jump.

![Asleep, with a sheep in mid-jump](docs/16mb-dream.png)

**F3** switches the breathing off and on, also while it sleeps, without waking it. When it is off you see
`mute` in the bottom right corner. Singing and beeping still work. **F5** does the same for the name of the
network on the dotted line.

Press a letter to wake it up, and then ask `what did you dream`.

## When something goes wrong

| You see | Do this |
|---|---|
| `no ram expansion` | Turn on the REU (see *Set up*). |
| `reu 1 mb ... small` (16 MB version) | Set *REU Size* to **16 MB**, or use the 1 MB version. |
| `the reu does not hold the dream image of this version` | Load `dream-state-16mb.reu` into the REU first (see *Start DREAM STATE 16*). A REU file that doesn't fit this version, such as one saved with an older version, gives the same message. |
| `this disk needs a 1581 drive` | Set *Drive A Settings > Drive Type* to **1581** and mount the disk again. |
| `read error` or `checksum error` | Load again. If it stays, load `dream-state.reu` from the Ultimate menu. |
| `cpu 6510 @ 1 mhz ... slow` | Set *Turbo Control* to **U64 Turbo Registers** and *CPU Speed* to **48**. |
| `no model in the reu` (1 MB version) | You started the program without its network. Start it from the disk. |
| `unknown o'clock` | Set *Command Interface* to **Enabled**, then ask again. |
| It answers about the wrong subject (16 MB) | Say it again with a clearer word in it. `why` and `tell me more` stay with the network of the last answer. |

## Good to know

- Each network is tiny: 729,088 weights of 8 bits each. A modern chatbot has many billions. Ask about
  things outside its subjects and it improvises, sometimes nonsense.
- More questions? See the [FAQ](README.md#faq) and [how it works](HOW-IT-WORKS.md).
- DREAM STATE 16 uses the whole REU. The 1 MB version uses the first 750 KB. Whatever another program had
  there is overwritten.
- Without the turbo it also runs, but very slowly: about 4 seconds for one piece of a word.
- Asked how fast it is, DREAM STATE 16 sometimes says *three pieces of a word per second*. It learned that
  before firmware 3.16, which made the REU faster; now it manages seven to eight.

## Versions

**2027.2.1.0** (16 MB)
- New dreams. The three night networks learned from new texts, built from parts: hundreds of places, things,
  animals and colours, and sentences to put them in. The old texts had about thirty sentences each for glitch
  and verse, and the networks recited them. Now they make new combinations, and dream the same thing far less
  often.
- Dreams borrow from your day: the last eight names and things you typed are kept in the diary, and turn up in
  the dreams.
- The poems rhyme in new ways: every couplet takes both line ends from the same rhyme family.
- It needs its own REU file: the networks changed. A diary saved with an older version can't be loaded into it
  directly, but [`16mb/tools/diary.py`](16mb/tools/diary.py) carries it over (see [the diary](#the-diary-16-mb)).

**2027.2.0.2** (16 MB)
- **F5** hides or shows the name of the network on the dotted line.
- Names stay as you type them: 765 first names in the dictionary, and the name in the diary wherever it
  stands. `my friend fred` no longer becomes `my friend red`.
- 55 words the spelling help used to change although they were right now stay: `close the window` no longer
  becomes `closet the windows`.
- `what time is it` asks the Ultimate at that moment. It used to give the time at which the program started.
- A dream line starts with its first word: the small `z` in front of it is gone.
- At night the dreaming network is drawn by lot for every dream, instead of a fixed order.
- The brainwave has a shape of its own for each night network: slow waves, a stumbling square wave, a heartbeat.
- It uses the REU file of 2027.2.0.1, which didn't change: a diary saved with 2027.2.0.1 works with it. One
  saved with 2027.2.0.0 doesn't: the REU image changed then (new dictionary).

**2027.2.0.1** (16 MB): the same, except that the second line of keys on the start screen began at the left
edge.

**2027.0.0.2** (1 MB)
- `what time is it` asks the Ultimate at that moment, not at the start.
- A dream line starts with its first word: the small `z` in front of it is gone.

**2027.2.0.0** (16 MB): the first version with twenty networks, the spelling help, the diary and the sheep.

**2027.0.0.1** (1 MB): the breathing switch on F3, the `?` key, the aligned `ok` column.
