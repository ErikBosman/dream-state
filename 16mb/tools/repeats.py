#!/usr/bin/env python3
"""How often the night networks dream the same things:  python3 16mb/tools/repeats.py [MODELS] [dreams]

Samples 200 dreams (or [dreams]) from each night network the way the C64 does: the cells carried from dream to
dream, <d> first, the network's own K, one random number generator started with the same number every time.
A fragment is a piece of a dream between ... . , : ? ! and <br>, of three words or more.

  repeated     fragments that were in one of the 20 dreams before
  by heart     fragments that are word for word in 1.5 million characters of the network's training text
  different    different fragments / all fragments
  same dream   dreams that are word for word a dream from before

MODELS is 16mb/model, or a folder with NN-name/model like pipeline.sh makes. See HOW-IT-WORKS.md, section 23."""
import sys, os, re, collections
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [HERE, os.path.join(HERE, '..', '..', 'tools')]
import intmodel as im, gen
from tok import Tok

SPLIT = re.compile(r'\.\.\.|[.,!?:]|<br>|<e>')
def fragments(t): return [f for f in (' '.join(x.split()) for x in SPLIT.split(t)) if len(f.split()) >= 3]

def dreams(p, K, n, seed=4242):
    m = im.IntModel(p); tk = Tok(p['vocab']); cs = p['cstart']; rng = im.Xorshift(seed); out = []
    for _ in range(n):
        m.step(tk.id['<d>']); ids = []
        for _ in range(90):                                     # MAX_DREAM on the C64
            c = im.sample_from(m.class_logits(), K, rng); w = int(cs[c] + im.sample_from(m.word_logits(c), K, rng))
            if tk.vocab[w] == '<e>': break
            ids.append(w); m.step(w)
        m.step(tk.id['<e>']); out.append(tk.decode(ids).strip())
    return out

def main(models, n):
    for f in gen.files():
        net = gen.Net(f)
        if net.kind != 'night': continue
        name = os.path.basename(f)[:-4]; p = im.load(os.path.join(models, name, 'model'))
        train = set(fragments(gen.Gen(net, gen.common(), 1).text(1_500_000).replace('<d>', ' ')))
        ds = dreams(p, net.k, n); rep = byh = 0; allf = []
        for i, t in enumerate(ds):
            seen = {x for u in ds[max(0, i - 20):i] for x in fragments(u)}
            for x in fragments(t): rep += x in seen; byh += x in train; allf.append(x)
        k = len(allf)
        print(f'{net.name:7} {k} fragments: repeated {100 * rep / k:.0f}%, by heart {100 * byh / k:.0f}%, '
              f'different {100 * len(set(allf)) / k:.0f}%, same dream {n - len(set(ds))} of {n}')
        for x, c in collections.Counter(allf).most_common(3): print(f'        {c:3}x {x}')

if __name__ == '__main__':
    a = sys.argv[1:]
    main(a[0] if a else os.path.join(HERE, '..', 'model'), int(a[1]) if len(a) > 1 else 200)
