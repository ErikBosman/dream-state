#!/usr/bin/env python3
"""Pictures of the 16 MB version for the docs, made in VICE:  shot16.py OUTDIR

  16mb-chat.png    the end of a scripted conversation
  16mb-dream.png   asleep, the moment a sheep is at the top of its jump (the sixteenth sheep)

Each is rendered from the emulator's memory as the CPU sees it (screen, colour RAM, charset and the
sprite registers), so it shows exactly what the C64 would show. Needs a build (16mb/build16.py)."""
import sys, os, tempfile
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path[:0] = [ROOT, os.path.join(ROOT, 'tools'), HERE, os.path.dirname(HERE)]
import subprocess, build, build16, render, test

CHAT = ['hi there', 'my name is alex', 'tell me about the sid chip', 'what is 7 plus 5', 'i like cats',
        'do you like pizza', 'what do you know about me', 'what did we talk about']
NIGHT = ['hello', 'tell me about the sid chip', 'my friend fred likes cats', 1]   # day words for the dreams: sid, chip, friend, fred, cats

def picture(ram, scale=2):
    d = bytearray(ram[0xC000:0x10000])
    import zlib, struct
    W, H = 320, 200; px = [[render.PAL[0]] * W for _ in range(H)]
    scr, col, chars = d[0:1000], d[0x1800:0x1800 + 1000], d[0x2000:0x2800]
    for y in range(H):
        for x in range(W):
            i = (y // 8) * 40 + x // 8
            if chars[scr[i] * 8 + y % 8] >> (7 - x % 8) & 1: px[y][x] = render.PAL[col[i] & 15]
    vic = ram[0xD000:0xD030]
    for s in range(8):                                   # sprites: single colour, not expanded, in front
        if not vic[0x15] >> s & 1: continue
        sx = vic[2 * s] + (256 if vic[0x10] >> s & 1 else 0) - 24; sy = vic[2 * s + 1] - 50
        data = d[ram[0xC3F8 + s] * 64:][:63]; c = render.PAL[vic[0x27 + s] & 15]
        for r in range(21):
            for b in range(24):
                if data[r * 3 + b // 8] >> (7 - b % 8) & 1 and 0 <= sx + b < W and 0 <= sy + r < H: px[sy + r][sx + b] = c
    rows = b''.join(b'\0' + b''.join(bytes(p) * scale for p in row) * 1 for row in px for _ in range(scale))
    chunk = lambda t, b: struct.pack('>I', len(b)) + t + b + struct.pack('>I', zlib.crc32(t + b))
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', W * scale, H * scale, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(rows, 9)) + chunk(b'IEND', b''))

def run(tmp, lines, stop, ignore=0):
    """a scripted session in VICE, stopped at label 'stop' (after 'ignore' earlier passes): the RAM as the CPU sees it"""
    prg = os.path.join(tmp, 's.prg'); build16.tass(prg, '-D', 'SCRIPT=1', script=lines)
    lab = build.labels(prg); img = os.path.join(tmp, 'reu'); ram = os.path.join(tmp, 'ram'); mon = os.path.join(tmp, 'mon')
    open(img, 'wb').write(open(os.path.join(ROOT, 'dist', '16mb', 'dream-state-16mb.reu'), 'rb').read())
    open(mon, 'w').write(f'break {lab[stop]:04x}\n' + (f'ignore 1 {ignore}\n' if ignore else '') +
                         f'command 1 "save \\"{ram}\\" 0 0000 ffff ; quit"\n')
    subprocess.run(test.x64sc() + ['-warp', '-limitcycles', str(int(60e9)), '-moncommands', mon, *test.PRG, '-reu', '-reusize', '16384',
                   '-reuimage', img, '-autostart', prg], cwd=tmp, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=7200)
    assert os.path.exists(ram), f'{stop}: not reached'
    return open(ram, 'rb').read()[2:]

if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'docs')
    with tempfile.TemporaryDirectory() as tmp:
        open(os.path.join(out, '16mb-chat.png'), 'wb').write(picture(run(tmp, CHAT, 'done')))
    with tempfile.TemporaryDirectory() as tmp:
        open(os.path.join(out, '16mb-dream.png'), 'wb').write(picture(run(tmp, NIGHT, 'sheep_top', 15)))
    print('pictures in', out)
