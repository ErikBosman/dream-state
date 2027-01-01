#!/usr/bin/env python3
"""DREAM STATE integer model: export from a trained checkpoint, and a bit-exact reference of what
the 6502 computes.

Everything below is integer arithmetic with the same rounding and wrap-around as the 6502 code:
  levels   v_j = LV[h_j]                          (63 levels, v in 0..62)
  dot      S   = sum_j T[v_j][w_ij]  (16-bit)     T[v][w] = round(code(w)*(v-31)/31) + 128
           dot = S - 32768
  scale    p   = (dot * M_row) >> 8               (floor; M_row is 8-bit unsigned)
  gates    z   = SIG[(pz + 2) >> 2]               pz = p_z + X_z[tok] << TX
           r   = SIG[(pr + 2) >> 2]
           hn  = p_n + BHN
           n   = TANH[(X_n[tok] << TX + ((hn * r) >> 8) + 1) >> 1]
           h'  = n + (((h - n) * z + 128) >> 8)
  output   logit = ((dot * M) >> 8) + B           (class rows, then the rows of the chosen class)
All "pre" values are in units of 1/64; h, n in units of 1/256; z, r in 1/256 (0..255).

    python3 intmodel.py export CKPT.pt VOCAB.json OUTDIR
    python3 intmodel.py sample OUTDIR [n_tokens] [temp] [seed] [prompt]
"""
import sys, os, json, math, struct
import numpy as np

D, V, C = 256, 512, 32
LEVELS = 31

def wrap16(x): return ((np.asarray(x, dtype=np.int64) + 32768) & 0xFFFF) - 32768

# --------------------------------------------------------------------------------- fixed tables
def product_table():
    T = np.zeros((64, 256), dtype=np.int64)
    for v in range(63):
        for w in range(256):
            code = max(-127, w - 256) if w >= 128 else w
            prod = code * (v - LEVELS)
            T[v, w] = (2 * prod + LEVELS) // (2 * LEVELS) + 128
    T[63] = 128
    assert T.min() >= 0 and T.max() <= 255
    return T

def level_table():
    """LV[h + 256] for h in -256..255 (h in units of 1/256)."""
    h = np.arange(-256, 256)
    v = np.floor(h * LEVELS / 256 + 0.5).astype(np.int64)
    return np.clip(v, -LEVELS, LEVELS) + LEVELS

def sig_table():
    i = np.arange(-128, 128)
    return np.clip(np.floor(256 / (1 + np.exp(-i / 16)) + 0.5), 0, 255).astype(np.int64)

def tanh_table():
    i = np.arange(-128, 128)
    return np.clip(np.floor(np.tanh(i / 32) * 256 + 0.5), -255, 255).astype(np.int64)

def exp_table():
    i = np.arange(256)
    return np.floor(255 * np.exp(-i / 8) + 0.5).astype(np.int64)

T_PROD, LV, SIG, TANH, EXPT = product_table(), level_table(), sig_table(), tanh_table(), exp_table()

# --------------------------------------------------------------------------------------- export
def quant_rows(w, unit):
    """w: (rows, D) float. Returns codes (int8 as 0..255 bytes), M (uint8) with
    (dot*M)>>8 ~ 64*s*dot where s is the row scale; unit = 64 (pre units per 1.0)."""
    amax = np.abs(w).max(axis=1).clip(1e-6)
    s = amax / 127.0
    M = np.clip(np.floor(unit * s * 256 + 0.5), 1, 255).astype(np.int64)
    s_eff = M / (unit * 256.0)
    codes = np.clip(np.floor(w / s_eff[:, None] + 0.5), -127, 127).astype(np.int64)
    return codes & 255, M, int((amax / 127.0 * unit * 256 > 255.5).sum())

def export(ckpt, vocab_file, outdir):
    import torch
    ck = torch.load(ckpt, map_location='cpu'); sd = ck['model']; cls = ck['cls'].numpy()
    vocab = json.load(open(vocab_file))
    os.makedirs(outdir, exist_ok=True)
    f = lambda k: sd[k].double().numpy()
    E, Wih, Whh, bih, bhh = f('emb.weight'), f('gru.weight_ih_l0'), f('gru.weight_hh_l0'), f('gru.bias_ih_l0'), f('gru.bias_hh_l0')
    # PyTorch order r, z, n  ->  ours z, r, n
    def zrn(a): r, z, n = np.split(a, 3, axis=0); return z, r, n
    Wz, Wr, Wn = zrn(Whh); biz, bir, bin_ = zrn(bih); bhz, bhr, bhn = zrn(bhh)
    X = E @ Wih.T                                   # (V, 3D), order r z n
    Xr, Xz, Xn = np.split(X, 3, axis=1)
    Xz = Xz + biz + bhz; Xr = Xr + bir + bhr; Xn = Xn + bin_
    Xall = np.concatenate([Xz, Xr, Xn], axis=1) * 64         # pre units
    TX = max(0, math.ceil(math.log2(np.abs(Xall).max() / 127.0)))
    Xc = np.clip(np.floor(Xall / 2 ** TX + 0.5), -127, 127).astype(np.int64)
    # token renumbering: order by class so each class is a contiguous id range
    order = np.argsort(cls, kind='stable')          # new id -> old id
    newid = np.empty(V, dtype=np.int64); newid[order] = np.arange(V)
    cls_sorted = cls[order]
    cstart = np.array([np.searchsorted(cls_sorted, c) for c in range(C)] + [V])
    Uc, UM, o1 = quant_rows(np.concatenate([Wz, Wr, Wn], axis=0), 64)
    Wc, Bc = f('out_c.weight'), f('out_c.bias')
    Ww, Bw = f('out_w.weight')[order], f('out_w.bias')[order]
    Cc, CM, o2 = quant_rows(Wc, 64)
    Wc_, WM, o3 = quant_rows(Ww, 64)
    # hidden bias for n (units 1/64) and output biases
    BHN = np.floor(bhn * 64 + 0.5).astype(np.int64)
    BC = np.floor(Bc * 64 + 0.5).astype(np.int64)
    BW = np.floor(Bw * 64 + 0.5).astype(np.int64)
    p = dict(TX=TX, U=Uc, UM=UM, X=(Xc[order] & 255), BHN=BHN, Cw=Cc, CM=CM, BC=BC,
             Ww=Wc_, WM=WM, BW=BW, cstart=cstart, vocab=[vocab[i] for i in order],
             overflow_rows=int(o1 + o2 + o3))
    def small(a):                                   # the smallest integer type that holds it
        a = np.asarray(a)
        fits = lambda t: a.min() >= np.iinfo(t).min and a.max() <= np.iinfo(t).max
        return a.astype(next(t for t in (np.uint8, np.int16, np.int32, np.int64) if fits(t)))
    np.savez_compressed(os.path.join(outdir, 'int.npz'), **{k: small(v) for k, v in p.items() if k != 'vocab'})
    json.dump(p['vocab'], open(os.path.join(outdir, 'vocab_sorted.json'), 'w'))
    print('exported: TX', TX, 'rows with clipped scale', p['overflow_rows'],
          'class sizes min/max', np.diff(cstart).min(), np.diff(cstart).max())
    return p

def load(outdir):
    z = np.load(os.path.join(outdir, 'int.npz'))
    p = {k: z[k].astype(np.int64) for k in z.files}         # (stored in small types, computed in 64 bits)
    p['TX'] = int(p['TX'])
    p['vocab'] = json.load(open(os.path.join(outdir, 'vocab_sorted.json')))
    return p

# ----------------------------------------------------------------------------- integer inference
class Xorshift:
    """xorshift32 (13, 17, 5), as on the 6502."""
    def __init__(self, seed): self.x = seed & 0xFFFFFFFF or 1
    def next(self):
        x = self.x
        x ^= (x << 13) & 0xFFFFFFFF; x ^= x >> 17; x ^= (x << 5) & 0xFFFFFFFF
        self.x = x; return x

def rowdots(W, v):
    """W: (rows, 256) bytes, v: (256,) levels -> signed 16-bit dots."""
    S = T_PROD[v[None, :], W].sum(axis=1)
    assert S.max() < 65536
    return S - 32768

def scale(dot, M): return (dot * M) >> 8

class IntModel:
    def __init__(self, p):
        self.p = p; self.h = np.zeros(D, dtype=np.int64)
        self.v = LV[self.h + 256]
        self.stats = {'maxpre': 0}
    def step(self, tok):
        """feed one token: returns nothing, updates h (and levels)."""
        p = self.p
        d = scale(rowdots(p['U'], self.v), p['UM'])
        dz, dr, dn = d[:D], d[D:2 * D], d[2 * D:]
        x = p['X'][tok]; x = np.where(x >= 128, x - 256, x) << p['TX']
        xz, xr, xn = x[:D], x[D:2 * D], x[2 * D:]
        pz = wrap16(dz + xz + 2); pr = wrap16(dr + xr + 2)      # rounding constants live in the X tables
        z = SIG[np.clip(pz >> 2, -128, 127) + 128]
        r = SIG[np.clip(pr >> 2, -128, 127) + 128]
        hn = wrap16(dn + p['BHN'])
        pn = wrap16(xn + 1 + ((hn * r) >> 8))
        n = TANH[np.clip(pn >> 1, -128, 127) + 128]
        self.h = n + (((self.h - n) * z + 128) >> 8)
        self.v = LV[self.h + 256]
        self.stats['maxpre'] = max(self.stats['maxpre'], int(np.abs(np.concatenate([dz + xz, dr + xr, hn, pn])).max()))
    def class_logits(self):
        return wrap16(scale(rowdots(self.p['Cw'], self.v), self.p['CM']) + self.p['BC'])
    def word_logits(self, c):
        a, b = self.p['cstart'][c], self.p['cstart'][c + 1]
        return wrap16(scale(rowdots(self.p['Ww'][a:b], self.v), self.p['WM'][a:b]) + self.p['BW'][a:b])

def sample_from(logits, K, rng):
    """K = temperature factor (32 = T 1.0). Returns index."""
    m = logits.max()
    idx = np.minimum(255, ((m - logits) * K) >> 8)
    w = EXPT[idx]; tot = int(w.sum())
    r = ((rng.next() & 0xFFFF) * tot) >> 16
    c = np.cumsum(w)
    return int(np.searchsorted(c, r, side='right'))

def logprob(logits, i):
    """natural-log probability (float) of index i under softmax(logits/64), for evaluation."""
    l = logits / 64.0; l = l - l.max()
    return l[i] - math.log(np.exp(l).sum())

def generate(p, n=200, K=32, seed=1, prompt=()):
    m = IntModel(p); rng = Xorshift(seed); out = []
    cs = p['cstart']
    for t in prompt: m.step(t)
    tok = prompt[-1] if prompt else p['vocab'].index('<d>')
    if not prompt: m.step(tok)
    for _ in range(n):
        c = sample_from(m.class_logits(), K, rng)
        w = cs[c] + sample_from(m.word_logits(c), K, rng)
        out.append(int(w)); m.step(w)
    return out, m

def evaluate(p, ids, n=4000):
    """bits per char style check: average nll (nats/token) of the integer model on ids."""
    m = IntModel(p); tot = 0.0; cs = p['cstart']
    inv = np.zeros(V, dtype=np.int64)
    for c in range(C): inv[cs[c]:cs[c + 1]] = c
    for a, b in zip(ids[:n], ids[1:n + 1]):
        m.step(a)
        c = inv[b]
        tot -= logprob(m.class_logits(), c) + logprob(m.word_logits(c), b - cs[c])
    return tot / n, m.stats

if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'export':
        export(sys.argv[2], sys.argv[3], sys.argv[4])
    elif cmd == 'sample':
        p = load(sys.argv[2]); n = int(sys.argv[3]) if len(sys.argv) > 3 else 200
        T = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0; seed = int(sys.argv[5]) if len(sys.argv) > 5 else 1
        K = int(round(32 / T))
        sys.path.insert(0, os.path.dirname(__file__)); from tok import Tok
        tk = Tok(p['vocab'])
        prompt = tk.encode(sys.argv[6]) if len(sys.argv) > 6 else ()
        out, m = generate(p, n, K, seed, list(prompt))
        print(tk.decode(out)); print(m.stats)
    elif cmd == 'eval':
        p = load(sys.argv[2])
        sys.path.insert(0, os.path.dirname(__file__)); from tok import Tok
        tk = Tok(p['vocab']); old = json.load(open(sys.argv[3]))
        remap = {i: p['vocab'].index(s) for i, s in enumerate(old)}
        ids = np.load(sys.argv[4]); ids = np.array([remap[int(i)] for i in ids[:6000]])
        nll, st = evaluate(p, ids, 3000)
        print(f'integer model nll {nll:.4f} nats/token (ppl {math.exp(nll):.2f})', st)
