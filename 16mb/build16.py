#!/usr/bin/env python3
"""Build the 16 MB version of DREAM STATE:  python3 16mb/build16.py

  dist/16mb/dream-state-16mb.reu   the 16 MB REU image: 20 networks, the network picker, the
                                   dictionary of the spelling help and an empty diary
  dist/16mb/dream-state-16mb.prg   the program (load the REU image into the REU first)
  dist/16mb/dream-state-16mb.d81   the same program on a disk

Needs 64tass and Python 3 with numpy, the trained networks in 16mb/model/<name>/model and the
picker and spelling tables in 16mb/lex (16mb/tools/lex.py build makes those, with torch)."""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
sys.path[:0] = [ROOT, os.path.join(ROOT, 'tools'), os.path.join(HERE, 'tools')]
import build, mkassets, mkdisk, mk16

B = os.path.join(ROOT, 'build16'); DIST = os.path.join(ROOT, 'dist', '16mb')
MODELS = os.environ.get('MODELS16', os.path.join(HERE, 'model')); LEX = os.path.join(HERE, 'lex')

def version():
    v = open(os.path.join(HERE, 'VERSION')).read().strip()
    open(os.path.join(B, 'version16.inc'), 'w').write(f'VERSION = "{v}"\n')
    return v

def tass(out, *defs, script=None):
    """assemble the program; script: the lines of a scripted session (test builds)"""
    lines = []; here = os.path.dirname(os.path.abspath(out))           # the script goes next to the program
    for l in script or []: lines.append('        .byte 1' if l == 1 else f'        .null "{l}"')
    open(os.path.join(here, 'script16.inc'), 'w').write('\n'.join(lines + ['        .byte 0']) + '\n')
    return build.tass(os.path.join(HERE, 'src', 'main16.asm'), out, *defs, '-I', here, '-I', B, '-I', os.path.join(B, 'assets'),
                      '-I', os.path.join(ROOT, 'src'))

def main():
    os.makedirs(os.path.join(B, 'assets'), exist_ok=True); os.makedirs(DIST, exist_ok=True)
    v = version(); mkassets.write(os.path.join(B, 'assets'))
    reu = os.path.join(DIST, 'dream-state-16mb.reu')
    mk16.build(MODELS, LEX, reu, os.path.join(B, 'model16.inc'), v)
    prg = tass(os.path.join(B, 'main16.prg'))
    open(os.path.join(DIST, 'dream-state-16mb.prg'), 'wb').write(prg)
    disk = mkdisk.D81('DREAM STATE 16', 'AI')
    disk.add('DREAM STATE 16', 0x82, prg, ((t, s) for t in range(1, 81) if t != 40 for s in range(40)))
    for t in ('----------------', ' CREATED BY AI  ', ' ' + v, ' LOAD THE .REU  ', ' FILE INTO THE  ', ' REU FIRST      ', '----------------'):
        disk.label(t)
    d81 = disk.image(); assert mkdisk.read_file(d81, 'DREAM STATE 16') == prg
    open(os.path.join(DIST, 'dream-state-16mb.d81'), 'wb').write(d81)
    lab = build.labels(os.path.join(B, 'main16.prg'))
    print(f'DREAM STATE {v} (16 MB): program {len(prg)} bytes (to ${0x801 + len(prg) - 2:04x}), code at $e800 to ${lab["hi_end"]:04x}')

if __name__ == '__main__': main()
