#!/usr/bin/env python3
"""Replay a DREAM STATE session log (from a SCRIPT=1 run in VICE) through the Python integer model.
Every sampled token and the checksum of the 256-unit hidden state after every fed token must match.
    checklog.py DUMP MODELDIR [-v]        DUMP = C64 memory $C000-$FFFF as saved by the monitor"""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
import numpy as np, intmodel as im
from tok import Tok
d = open(sys.argv[1], 'rb').read()[2:]
p = im.load(sys.argv[2]); tk = Tok(p['vocab']); cs = np.asarray(p['cstart'])
log, sums = d[0x2800:0x3000], d[0x3000:0x3480]
m = im.IntModel(p); rng = im.Xorshift(12345)
def checksum(h):
    s = 0
    for v in h: s = (((s * 2) & 0xFFFF) + (s >> 15) + (int(v) & 0xFFFF)) & 0xFFFF
    return s
ok = nfed = nsmp = 0; badseed = []; bad = []; badsum = []; text = []
for i in range(0, len(log) - 1, 2):
    v = log[i] | log[i + 1] << 8
    if v == 0xFFFF: break
    if v & 0x8000:                      # a sample: replay it, then carry on with the C64's choice
        K = (v >> 9) & 63; t = v & 511
        c = im.sample_from(m.class_logits(), K, rng)
        w = int(cs[c] + im.sample_from(m.word_logits(c), K, rng))
        if w == t: ok += 1
        else: bad.append(f'entry {i // 2}: expected {tk.vocab[w]!r}, got {tk.vocab[t]!r}')
        text.append(tk.vocab[t])
        sd = int.from_bytes(d[0x3480 + 4 * nsmp:0x3484 + 4 * nsmp], 'little')
        if sd != rng.x: badseed.append((nsmp, i // 2, hex(sd), hex(rng.x)))
        nsmp += 1
    else:
        m.step(v); text.append('[' + tk.vocab[v] + ']')
        s = sums[2 * nfed] | sums[2 * nfed + 1] << 8
        if s != checksum(m.h): badsum.append((nfed, i // 2, tk.vocab[v]))
        nfed += 1
print(f'samples matched {ok}, mismatched {len(bad)}; hidden states matched {nfed - len(badsum)} of {nfed}')
for b in bad[:5]: print('  sample', b)
print(f'random generator states matched {nsmp - len(badseed)} of {nsmp}', *(['first wrong:', badseed[0]] if badseed else []))
if badsum: print('  first wrong state: step %d (log entry %d, token %r); wrong steps:' % badsum[0], [b[0] for b in badsum][:40])
if '-v' in sys.argv: print(''.join(x if not x.startswith('[') else ' ' + x for x in text))
sys.exit(1 if bad or badsum or badseed or not ok else 0)
