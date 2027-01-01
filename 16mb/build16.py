#!/usr/bin/env python3
"""Build the 16 MB version of DREAM STATE:  python3 16mb/build16.py [--new-image]

  dist/16mb/dream-state-16mb.reu   the 16 MB REU image: 20 networks, the network picker, the
                                   dictionary of the spelling help and an empty diary
  dist/16mb/dream-state-16mb.prg   the program (load the REU image into the REU first)
  dist/16mb/dream-state-16mb.d81   the same program on a disk

Needs 64tass and Python 3 with numpy, the trained networks in 16mb/model/<name>/model and the
picker and spelling tables in 16mb/lex (16mb/tools/lex.py build makes those, with torch).
--new-image: this version changes the REU image; its version and checksum go into 16mb/IMAGE (without
it, the build stops when the image is not the one 16mb/IMAGE names)."""
import sys, os, hashlib
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
sys.path[:0] = [ROOT, os.path.join(ROOT, 'tools'), os.path.join(HERE, 'tools')]
import build, mkassets, mkdisk, mk16

B = os.path.join(ROOT, 'build16'); DIST = os.path.join(ROOT, 'dist', '16mb')
MODELS = os.environ.get('MODELS16', os.path.join(HERE, 'model')); LEX = os.path.join(HERE, 'lex')

def version(new_image=False):
    """the program version (16mb/VERSION), and the image version (16mb/IMAGE): the version that last changed what is
    in the REU, with a checksum of it. The program only starts with an image of its image version, so a new version
    that leaves the REU as it was still starts with the REU file, and the saved diaries, of the one before.
    new_image: this version changes the image (build16.py --new-image writes its checksum into 16mb/IMAGE)"""
    v = open(os.path.join(HERE, 'VERSION')).read().strip(); iv, ih = open(os.path.join(HERE, 'IMAGE')).read().split()
    if new_image: iv, ih = v, None
    open(os.path.join(B, 'version16.inc'), 'w').write(f'VERSION = "{v}"\nIMAGE = "{iv}"\n')
    return v, iv, ih

def tass(out, *defs, script=None):
    """assemble the program; script: the lines of a scripted session (test builds)"""
    lines = []; here = os.path.dirname(os.path.abspath(out))           # the script goes next to the program
    for l in script or []: lines.append('        .byte 1' if l == 1 else f'        .null "{l}"')
    open(os.path.join(here, 'script16.inc'), 'w').write('\n'.join(lines + ['        .byte 0']) + '\n')
    return build.tass(os.path.join(HERE, 'src', 'main16.asm'), out, *defs, '-I', here, '-I', B, '-I', os.path.join(B, 'assets'),
                      '-I', os.path.join(ROOT, 'src'))

def main(new_image=False):
    os.makedirs(os.path.join(B, 'assets'), exist_ok=True); os.makedirs(DIST, exist_ok=True)
    v, iv, ih = version(new_image); mkassets.write(os.path.join(B, 'assets'))
    reu = os.path.join(DIST, 'dream-state-16mb.reu')
    mk16.build(MODELS, LEX, reu, os.path.join(B, 'model16.inc'), iv)
    h = hashlib.sha256(open(reu, 'rb').read()[256:]).hexdigest()       # everything but the header
    if new_image: open(os.path.join(HERE, 'IMAGE'), 'w').write(f'{iv} {h}\n'); ih = h
    if h != ih: sys.exit(f'the REU image is no longer the one of image version {iv}: build with --new-image if this version changes it')
    prg = tass(os.path.join(B, 'main16.prg'))
    open(os.path.join(DIST, 'dream-state-16mb.prg'), 'wb').write(prg)
    disk = mkdisk.D81('DREAM STATE 16', 'AI')
    disk.add('DREAM STATE 16', 0x82, prg, ((t, s) for t in range(1, 81) if t != 40 for s in range(40)))
    for t in ('----------------', ' CREATED BY AI  ', ' ' + v, ' LOAD THE .REU  ', ' FILE INTO THE  ', ' REU FIRST      ', '----------------'):
        disk.label(t)
    d81 = disk.image(); assert mkdisk.read_file(d81, 'DREAM STATE 16') == prg
    open(os.path.join(DIST, 'dream-state-16mb.d81'), 'wb').write(d81)
    lab = build.labels(os.path.join(B, 'main16.prg'))
    print(f'DREAM STATE {v} (16 MB, REU image {iv}): program {len(prg)} bytes (to ${0x801 + len(prg) - 2:04x}), code at $e800 to ${lab["hi_end"]:04x}')

if __name__ == '__main__': main('--new-image' in sys.argv[1:])
