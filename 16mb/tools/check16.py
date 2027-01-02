#!/usr/bin/env python3
"""Replay the log of a scripted session of the 16 MB version (a SCRIPT=1 build run in VICE) through
the Python reference: every sampled token, every random number and the checksum of the hidden state
after every fed token must match, and for every typed line the network picker's choice and the word
pieces fed (after the spelling help) must be the ones lex.py and tok.py give, and so must the day words in
the diary at the end (the names and things typed, for <word> in dreams).

    check16.py REU MODELS LEX [-v] -- line line 1 line ...     (1 = falling asleep)
    REU = the REU image after the run (the log is in the free end of the last slot)"""
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [HERE, os.path.join(HERE, '..', '..', 'tools')]
import numpy as np, intmodel as im, lex, mk16
from tok import Tok

def checksum(h):
    s = 0
    for v in h: s = (((s * 2) & 0xFFFF) + (s >> 15) + (int(v) & 0xFFFF)) & 0xFFFF
    return s

F_NWORD, F_WPOS, F_WORDS = 84, 85, 86                    # the day words in the diary facts (main16.asm)

def day_words(img):
    """(day words, next slot) in the diary of an REU image"""
    f = img[mk16.FACTS_REU:mk16.FACTS_REU + 256]; o = lambda k: F_WORDS + 16 * k
    return [f[o(k) + 1:o(k) + 1 + f[o(k)]].decode('latin-1') for k in range(f[F_NWORD])], f[F_WPOS]

def words16(img, a, n):
    return [img[a + 2 * i] | img[a + 2 * i + 1] << 8 for i in range(n)]

def check(reu, models, lexdir, script, verbose=False):
    img = open(reu, 'rb').read()
    log = words16(img, mk16.LOG_REU, (mk16.SUM_REU - mk16.LOG_REU) // 2)
    log = log[:log.index(0xFFFF)]
    sums = words16(img, mk16.SUM_REU, (mk16.SEED_REU - mk16.SUM_REU) // 2)
    seeds = [int.from_bytes(img[mk16.SEED_REU + 4 * i:mk16.SEED_REU + 4 * i + 4], 'little') for i in range((0x1000000 - mk16.SEED_REU) // 4)]
    L = lex.Lex(lexdir); nday = len(L.classes) - 1
    dirs = mk16.slot_dirs(models); P = {}; nets = []
    for d in dirs:
        if d not in P: P[d] = im.load(os.path.join(models, d, 'model'))
    for d in dirs: nets.append((P[d], im.IntModel(P[d]), Tok(P[d]['vocab'])))   # one state per slot, like the C64
    rng = im.Xorshift(12345); lines = [l for l in script if l != 1]
    cur = None; day = 0; nl = 0; want = None; fed = None; name = cand = ''   # the name in the diary, as the C64 keeps it
    ring = [[''] * lex.NDAYW, 0, 0]                                           # its day words
    mood = 0; slept = False                                                   # the mood of the day, 0 again after a night
    TOD = ['<morn>', '<noon>', '<eve>', '<late>']                             # the time of day of a test: by turns
    ok = nfed = nsmp = 0; bad = []; text = []
    for i, v in enumerate(log):
        if v & 0x8000:                                   # a sample: replay it, then carry on with the C64's choice
            p, m, tk = nets[cur]; K = (v >> 9) & 63; t = v & 511; cs = p['cstart']
            c = im.sample_from(m.class_logits(), K, rng)
            w = int(cs[c] + im.sample_from(m.word_logits(c), K, rng))
            if w == t: ok += 1
            else: bad.append(f'log {i}: sampled {tk.vocab[t]!r}, the model says {tk.vocab[w]!r}')
            if seeds[nsmp] != rng.x: bad.append(f'log {i}: random state {seeds[nsmp]:08x}, the model says {rng.x:08x}')
            nsmp += 1; text.append(tk.vocab[t])
            if tk.vocab[t] == '<name>' and cand: name, cand = cand, ''     # "i am x": x counts once the answer says the name
        elif v >> 8 == 0x40:
            cur = v & 0xFF; text.append(f'\n[{dirs[cur]}] ')
        elif v == 0x6000:                                # a typed line starts
            ws = lex.normal(lines[nl]); name, cand = L.facts(ws, name)
            words = L.spell(ws, name); cls = L.route(words); nl += 1; ring = L.day_words(ring, words)
            if slept: mood = 0; slept = False
            mood = L.mood(mood, words)
            want = [cls, words]; text.append(f'\n> {" ".join(words)}')
        elif v >> 8 == 0x50:
            if want is None or v & 0xFF != want[0]: bad.append(f'log {i}: picked class {v & 0xFF}, lex.py says {want and want[0]}')
            day = want[0] if want[0] < nday else day; want.append(day); fed = []
        elif v < 0x200:
            p, m, tk = nets[cur]
            if tk.vocab[v] == '<d>':                     # a dream: its network was drawn by chance, like this
                k = nday + mk16.NIGHT_DRAW[(mood + 4) >> 1][(rng.next() >> 24) & 15]; slept = True
                if cur != k: bad.append(f'log {i}: dream by {dirs[cur]}, the draw says {dirs[k]}')
                text.append(f'\n[{dirs[cur]}, drawn] ')
            m.step(v)
            if sums[nfed] != checksum(m.h): bad.append(f'log {i}: hidden state checksum differs after {tk.vocab[v]!r}')
            nfed += 1
            if fed is not None:                          # the pieces of a typed line: <u> ... <c>
                fed.append(v)
                if tk.vocab[v] == '<c>':
                    cls, words, net = want
                    exp = [tk.id['<u>']] + tk.encode_text(' ' + ' '.join(words)) + [tk.id[TOD[nl & 3]], tk.id['<c>']]
                    if cur != net: bad.append(f'line {" ".join(words)!r}: answered by {dirs[cur]}, expected {dirs[net]}')
                    if fed != exp: bad.append(f'line {" ".join(words)!r}: fed {tk.decode(fed)!r}, expected {tk.decode(exp)!r}')
                    fed = None; want = None
        else:
            bad.append(f'log {i}: unknown entry {v:04x}')
    got, pos = day_words(img)
    if got != ring[0][:ring[1]] or pos != ring[2]: bad.append(f'day words in the diary {got} (next {pos}), lex.py says {ring[0][:ring[1]]} (next {ring[2]})')
    print(f'{len(log)} log entries: samples matched {ok} of {nsmp}, hidden states {nfed}, lines {nl} of {len(lines)}, '
          f'day words {" ".join(got) or "none"}, mood {mood}; {len(bad)} differences')
    for b in bad[:12]: print('  ' + b)
    if verbose: print(''.join(x if x.startswith(('\n', ' ')) or not x.startswith('<') else ' ' + x for x in text))
    return not bad and nl == len(lines) and nsmp > 0

if __name__ == '__main__':
    a = sys.argv[1:]; k = a.index('--'); opts, script = a[:k], [1 if x == '1' else x for x in a[k + 1:]]
    v = '-v' in opts; opts = [o for o in opts if o != '-v']
    sys.exit(0 if check(*opts[:3], script, v) else 1)
