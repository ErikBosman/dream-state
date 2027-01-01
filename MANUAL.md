# DREAM STATE: manual

Version 2027.0.0.1

DREAM STATE is a small language model that lives in your Commodore 64. You type, it answers. When you
leave it alone it falls asleep, and then it talks in its sleep. Everything happens inside the C64: the
network sits in the RAM expansion (REU) and the 6510 does all the thinking. Nothing goes over the
internet and nothing is saved.

Code, model and words were created by AI.

![The disk loader](docs/loading.png)

## What you need

- a **Commodore 64 Ultimate** or **Ultimate 64**, for the 48 MHz
- a **RAM expansion (REU) of 1 MB or more**, which the Ultimate has built in
- the disk **`dist/dream-state.d81`**

Made and tested on a PAL machine.

## Set up the Ultimate (once)

Open the Ultimate menu, press **F2** and check these settings:

| Where | Setting | Value |
|---|---|---|
| C64 and Cartridge Settings | RAM Expansion Unit | **Enabled** |
| C64 and Cartridge Settings | REU Size | **1 MB or more** (16 MB is fine) |
| U64 Specific Settings | Turbo Control | **U64 Turbo Registers** |
| U64 Specific Settings | CPU Speed | **48** |
| C64 and Cartridge Settings | Command Interface | Enabled, if you want it to know the time |

A firmware update can switch the REU off. If DREAM STATE says there is no RAM expansion, look here first.

## Start it

1. Mount `dream-state.d81` in drive A. If the Ultimate asks *Change drive type to 1581?*, choose **OK**.
2. Type `LOAD"*",8,1` and then `RUN`.
3. The first time, the disk moves the network into the REU. On an Ultimate 64 this takes about 70 seconds;
   a bar shows how far it is.

After that the network stays in the REU until you switch the machine off, so the next start takes only
a few seconds. Hold **SPACE** at the start to load it from the disk again anyway.

**Without the wait:** copy `dist/dream-state.reu` to your USB stick, select it in the Ultimate menu and
choose **Load into REU**. Then start the disk: it finds the network and starts at once. With **Preload
on Startup** and the setting *REU Preload: Enabled*, the Ultimate does this by itself every time you
switch it on.

## Keys

| Key | What it does |
|---|---|
| **RETURN** | send your line |
| **DEL** | rub out the last character |
| **F1** | go to sleep now |
| **F3** | breathing sound off or on |
| **F7** | forget everything: your name, the talk so far, the last dream |
| any letter, SPACE or RETURN | wake it up while it sleeps |

## Talk to it

Type in lower case and press RETURN. Short, simple English works best. The answer appears word by word,
about three pieces per second.

![A conversation](docs/chat.png)

| Say | What happens |
|---|---|
| `hello`, `how are you` | small talk |
| `who are you`, `where do you live` | it tells you about itself |
| `my name is alex` | it remembers your name (up to 12 letters) |
| `what is my name?` | and it still knows it later |
| `how fast are you` | the real speed it measured at the start |
| `how much memory do you have` | the real size of your REU |
| `what time is it` | the real time, if the Command Interface is on |
| `tell me a story`, `tell me a joke` | it does its best |
| `sing`, `beep`, `flash the screen` | it really does that |
| `do you know the amiga`, `what is your favourite game` | it has opinions |
| `go to sleep`, `good night` | it falls asleep and starts to dream |
| `what did you dream` | a piece of its last dream |
| `help` | a hint |

It never gives exactly the same talk twice, because every word is chosen with a bit of chance.

## Let it sleep

It falls asleep when you press **F1**, when you say good night, or when you do not touch a key for
**45 seconds**. The screen dims, it breathes softly and it starts to mumble. The dreams are not stored
anywhere: the network makes them up on the spot, word by word, for as long as you let it sleep.

**F3** switches the breathing off and on, also while it sleeps, without waking it. When it is off you see
`mute` in the bottom right corner. Singing and beeping still work.

Press a letter to wake it up, and then ask `what did you dream`.

## When something goes wrong

| You see | Do this |
|---|---|
| `no ram expansion of 1 mb or more` | Turn on the REU and set it to 1 MB or more (see *Set up*). |
| `this disk needs a 1581 drive` | Set *Drive A Settings > Drive Type* to **1581** and mount the disk again. |
| `read error` or `checksum error` | Load again. If it stays, load `dream-state.reu` from the Ultimate menu. |
| `cpu 6510 @ 1 mhz ... slow` | Set *Turbo Control* to **U64 Turbo Registers** and *CPU Speed* to **48**. |
| `no model in the reu` | You started the program without its network. Start it from the disk. |
| `unknown o'clock` | Set *Command Interface* to **Enabled** and start again. |

## Good to know

- It is tiny: 729,088 weights of 8 bits each. A modern chatbot has many billions. It knows small talk
  about itself, old computers and dreams. Ask about other things and it improvises, sometimes nonsense.
- More questions? See the [FAQ](README.md#faq) and [how it works](HOW-IT-WORKS.md).
- It remembers the talk only until you press F7, restart it or switch off.
- It uses the first 750 KB of the REU. Whatever another program had there is overwritten.
- Without the turbo it also runs, but very slowly: about 15 seconds for one piece of a word.
