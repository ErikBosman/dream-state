#!/usr/bin/env python3
"""Carry a diary over to a new REU image of DREAM STATE 16:

    python3 16mb/tools/diary.py SAVED.reu NEW.reu OUT.reu

SAVED.reu  the whole REU, saved on the Ultimate with C64 Machine > Save REU Memory (any version)
NEW.reu    the REU image of the new version (dist/16mb/dream-state-16mb.reu)
OUT.reu    the new image with the diary of SAVED.reu: load this one into the REU

The diary is the same in every version so far: facts, your last 256 lines and the last 256 dreams, from $008000
to $01BFFF. Only the networks, the dictionary and the picker change, and those come from NEW.reu."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mk16

DIARY, DIARY_END = mk16.FACTS_REU, mk16.DREAMS_REU + 256 * 128

def main(saved, new, out):
    a, b = open(saved, 'rb').read(), open(new, 'rb').read()
    for n, x in ((saved, a), (new, b)):
        if len(x) != 1 << 24 or x[:8] != b'DRMST16M': sys.exit(f'{n}: not a 16 MB REU with a DREAM STATE 16 image')
    if a[DIARY:DIARY + 8] != b'DIARY16!': sys.exit(f'{saved}: no diary in it (the program has not run on it yet)')
    f = a[mk16.FACTS_REU:mk16.FACTS_REU + 256]; lines, dreams = f[8] | f[9] << 8, f[10] | f[11] << 8
    name = f[21:21 + f[20]].decode('latin-1') if f[20] < 16 else ''
    open(out, 'wb').write(b[:DIARY] + a[DIARY:DIARY_END] + b[DIARY_END:])
    print(f'{out}: the image of {b[8:24].split(bytes(1))[0].decode()} with the diary of {saved}: '
          f'{lines} lines, {dreams} dreams' + (f', name {name}' if name else ''))

if __name__ == '__main__':
    if len(sys.argv) != 4: sys.exit(__doc__)
    main(*sys.argv[1:])
