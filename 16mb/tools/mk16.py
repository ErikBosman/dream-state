#!/usr/bin/env python3
"""Pack the 21 networks, the network picker, the spelling help and an empty diary into the 16 MB
REU image of the 16 MB version, and write the layout for the assembler.

    python3 16mb/tools/mk16.py MODELS LEX OUT.reu OUT.inc VERSION

  MODELS  one folder per network, named as the texts (01-self/int.npz and vocab_sorted.json ...)
  LEX     router.bin, spell.bin, words.bin and lex.json from lex.py build

REU image:
  $000000  header: "DRMST16M", the image version (16mb/IMAGE), the number of networks
  $000100  shared tables: a copy of C64 RAM $4000-$8dff (products, sigmoid, tanh, exp, levels, squares)
  $008000  diary facts (the program writes them; empty here)
  $010000  diary: 256 typed lines of 64 bytes, then 256 dreams of 128 bytes
  $01c000  the story of a night: 32 places, then 32 companions, 32 bytes each (length, letters) from texts/story.txt
  $020000  dictionary: 8192 words of 16 bytes (length, letters)
  $040000  network picker: 8192 rows of 32 bytes (a signed byte per class)
  $080000  spelling: 16384 buckets of 32 bytes (5 entries: check 2, position, letter, word 2)
  $100000  21 network slots of $b6000 bytes, each on a page and moved on by a few pages where needed (bases()):
             +$000000  a copy of C64 RAM $8e00-$afff for this network (scales, biases, vocabulary)
             +$002200  its hidden state while another network talks (512 bytes)
             +$004000  U rows, +$034000 class rows, +$036000 word rows, +$056000 token rows
  No transfer crosses a 512 KB line: the address counter of a real REU wraps there."""
import sys, os, json
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [HERE, os.path.join(HERE, '..', '..', 'tools')]
import intmodel as im, mkdata, gen

# the night network of a dream, by 4 random bits and the mood of the day (0 scary .. 4 happy): drift, glitch, verse, echo
NIGHT_DRAW = [[0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 2, 3, 3, 3, 3],
              [0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 3, 3, 3, 3],
              [0, 0, 0, 0, 0, 0, 1, 1, 1, 2, 2, 2, 3, 3, 3, 0],
              [0, 0, 0, 0, 0, 0, 1, 1, 2, 2, 2, 2, 3, 3, 3, 0],
              [0, 0, 0, 0, 0, 1, 2, 2, 2, 2, 2, 2, 3, 3, 3, 0]]
SPECIALS = ['<e>', '<u>', '<c>', '<d>', '<w>', '<time>', '<mhz>', '<reu>', '<name>', '<dreamt>', '<beep>', '<sing>', '<sleep>',
            '<flash>', '<like>', '<home>', '<said>', '<topics>', '<olddream>', '<lines>', '<dreams>', '<sheep>', '<br>', '<word>',
            '<morn>', '<noon>', '<eve>', '<late>', '<place>', '<who>', '<hear>']
SHARED_RAM, SHARED_LEN, SHARED_REU = 0x4000, 0x4E00, 0x000100
NET_RAM, NET_LEN, SPID = 0x8E00, 0x2200, 0x93C0
FACTS_REU, LINES_REU, DREAMS_REU, WORDS_REU, ROUTER_REU, SPELL_REU = 0x008000, 0x010000, 0x014000, 0x020000, 0x040000, 0x080000
STORY_REU = 0x01C000
SLOT0, SLOT = 0x100000, 0xB6000
OFF = dict(STATE=0x2200, U=0x4000, CW=0x34000, WW=0x36000, X=0x56000, END=0xB6000)
LOG_REU, SUM_REU, SEED_REU = 0xFF6000, 0xFFA000, 0xFFC000    # test builds: logs in the free end of the last slot
D = 256

def bases(n):
    """the REU address of each slot: on a page, no transfer across a 512 KB line (a row of U, CW or WW is 256 bytes,
    a row of X 768; the RAM image and the state must not cross one), and all below the logs of the test builds"""
    out = []; b = SLOT0
    for k in range(n):
        while not all(ok(b, line * 0x80000 - b) for line in range(b // 0x80000 + 1, (b + OFF['END'] - 1) // 0x80000 + 1)): b += 256
        out.append(b); b += OFF['END']
    assert b <= LOG_REU, hex(b)
    return out

def ok(base, o):
    if OFF['X'] <= o < OFF['END']: return (o - OFF['X']) % (3 * D) == 0
    return o % 256 == 0 and not (OFF['STATE'] < o < OFF['STATE'] + 512) and not (0 < o < NET_LEN)

def story():
    """the story tables: 32 places and 32 companions, 32 bytes each (length, letters)"""
    t = {}; cur = None
    for l in open(os.path.join(HERE, '..', 'texts', 'story.txt')):
        l = l.split('#')[0].strip()
        if l.startswith('['): cur = t.setdefault(l[1:-1], [])
        elif l: cur.append(l)
    out = bytearray()
    for k in ('place', 'who'):
        assert len(t[k]) == 32 and all(len(x) <= 31 and x.isascii() and x == x.lower() for x in t[k]), k
        for x in t[k]: out += bytes([len(x)]) + x.encode() + bytes(31 - len(x))
    return bytes(out)

def u8(a): return np.asarray(a, dtype=np.int64).astype(np.uint8).tobytes()

def net_images(p):
    """(shared RAM image, this network's RAM image) for model p"""
    sh = bytearray(SHARED_LEN); ni = bytearray(NET_LEN)
    for n, b in mkdata.blob_list(p):
        a = mkdata.RAM[n]
        if SHARED_RAM <= a < SHARED_RAM + SHARED_LEN: assert a + len(b) <= SHARED_RAM + SHARED_LEN, n; sh[a - SHARED_RAM:a - SHARED_RAM + len(b)] = b
        else: assert NET_RAM <= a and a + len(b) <= NET_RAM + NET_LEN, n; ni[a - NET_RAM:a - NET_RAM + len(b)] = b
    v = p['vocab']; sp = bytearray()
    for s in SPECIALS: i = v.index(s) if s in v else 0xFFFF; sp += bytes([i & 255, i >> 8])
    o = SPID - NET_RAM; assert not any(ni[o:o + len(sp)]); ni[o:o + len(sp)] = sp     # free bytes after CSTH
    return bytes(sh), bytes(ni)

def slot_dirs(models):
    """the model folder for each slot. Test builds (MK16_FILL=1) may leave networks out: their slots
    get the first trained network of the same kind"""
    names = [os.path.basename(f)[:-4] for f in gen.files()]; kind = {nm: gen.Net(f).kind for nm, f in zip(names, gen.files())}
    have = [nm for nm in names if os.path.exists(os.path.join(models, nm, 'model', 'int.npz'))]
    out = []
    for nm in names:
        if nm not in have:
            assert os.environ.get('MK16_FILL'), f'{nm}: no trained network'
            nm = next(h for h in have if kind[h] == kind[nm])
        out.append(nm)
    return out

def build(models, lexdir, out, inc, version):
    nets = [gen.Net(f) for f in gen.files()]; names = [os.path.basename(f)[:-4] for f in gen.files()]
    lex = json.load(open(os.path.join(lexdir, 'lex.json')))
    day = [n for n in nets if n.kind == 'day']; night = [n for n in nets if n.kind == 'night']
    assert nets == day + night and lex['classes'] == [n.name for n in day] + ['stay'] and len(nets) == 21
    img = bytearray(1 << 24)
    hdr = b'DRMST16M' + version.encode() + bytes([0, len(nets)])
    img[:len(hdr)] = hdr
    shared = None; B = bases(len(nets))
    for k, (n, nm) in enumerate(zip(slot_dirs(models), names)):
        if n != nm: print(f'  slot {k + 1}: {n} (test)')
        p = im.load(os.path.join(models, n, 'model'))
        assert p['U'].shape == (3 * D, D) and p['X'].shape[1] == 3 * D and len(p['vocab']) == 512, nm
        assert max(np.diff(p['cstart'])) <= 255, f'{nm}: a class with more than 255 words'
        sh, ni = net_images(p)
        if shared is None: shared = sh
        assert sh == shared, f'{nm}: shared tables differ'
        base = B[k]
        img[base:base + NET_LEN] = ni
        for sec, arr in (('U', p['U']), ('CW', p['Cw']), ('WW', p['Ww']), ('X', p['X'])):
            b = u8(np.asarray(arr).reshape(-1)); a = base + OFF[sec]; img[a:a + len(b)] = b
            assert a + len(b) <= base + OFF[{'U': 'CW', 'CW': 'WW', 'WW': 'X', 'X': 'END'}[sec]], (nm, sec)
        # 512 KB lines: on a 256-byte row border inside U, CW and WW, on a 768-byte row border inside X
        for line in range(base // 0x80000 + 1, (base + OFF['END'] - 1) // 0x80000 + 1): assert ok(base, line * 0x80000 - base), nm
    img[SHARED_REU:SHARED_REU + SHARED_LEN] = shared
    for f, a, size in (('words.bin', WORDS_REU, 0x20000), ('router.bin', ROUTER_REU, 0x40000), ('spell.bin', SPELL_REU, 0x80000)):
        b = open(os.path.join(lexdir, f), 'rb').read(); assert len(b) == size, f; img[a:a + size] = b
    assert not any(img[FACTS_REU:WORDS_REU]), 'the diary must be empty'
    st = story(); img[STORY_REU:STORY_REU + len(st)] = st
    open(out, 'wb').write(img)
    # the assembler's view
    L = ['; generated by 16mb/tools/mk16.py - do not edit', f'NCLASS = 32', f'NNETS = {len(nets)}', f'NDAY = {len(day)}',
         f'NROUTE = {len(lex["classes"])}', f'NWORDS = {lex["words"]}']
    for n, a in {**mkdata.RAM, **mkdata.WORK}.items(): L.append(f'{n} = ${a:04x}')
    for n in ('SHARED_RAM', 'SHARED_LEN', 'SHARED_REU', 'NET_RAM', 'NET_LEN', 'SPID', 'FACTS_REU', 'LINES_REU', 'DREAMS_REU', 'WORDS_REU',
              'ROUTER_REU', 'SPELL_REU', 'STORY_REU', 'SLOT0', 'SLOT', 'LOG_REU', 'SUM_REU', 'SEED_REU'):
        L.append(f'{n} = ${globals()[n]:06x}')
    for n, o in OFF.items(): L.append(f'SLOT_{n} = ${o:06x}')
    for i, s in enumerate(SPECIALS): L.append(f'K_{s.strip("<>").upper()} = {i}')
    L.append(f'NSPEC = {len(SPECIALS)}')
    open(inc, 'w').write('\n'.join(L) + '\n'); L = ['; generated by 16mb/tools/mk16.py - do not edit']
    L.append('NET_K   .byte ' + ', '.join(str(n.k) for n in nets))
    assert len(night) == 4 and all(max(r) < len(night) and len(r) == 16 for r in NIGHT_DRAW) and len(NIGHT_DRAW) == 5
    L.append('night                  ; drawn by chance for every dream, a row of 16 for each mood of the day')
    for r in NIGHT_DRAW: L.append('        .byte ' + ', '.join(str(len(day) + k) for k in r))
    L.append('NETPL   .byte ' + ', '.join(f'${(b >> 8) & 255:02x}' for b in B) + '     ; REU page of each slot')
    L.append('NETPH   .byte ' + ', '.join(f'${b >> 16:02x}' for b in B))
    L.append('NET_NAME')
    for n in nets: assert len(n.name) <= 7; L.append(f'        .text "{n.name:<7}"')
    bias = lex['bias']; assert all(-32768 <= b < 32768 for b in bias)
    L.append('RBIASL  .byte ' + ', '.join(f'${b & 255:02x}' for b in bias))
    L.append('RBIASH  .byte ' + ', '.join(f'${(b >> 8) & 255:02x}' for b in bias))
    open(inc[:-4] + '_data.inc', 'w').write('\n'.join(L) + '\n')
    print(f'{out}: {len(nets)} networks, {len(img) >> 20} MB; {inc}')

if __name__ == '__main__':
    build(*sys.argv[1:6])
