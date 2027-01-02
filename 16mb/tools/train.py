#!/usr/bin/env python3
"""Trains one network of the 16 MB version on one CPU core.

    python3 16mb/tools/train.py DIR [million word pieces to read] [other network's DIR to start from]

DIR must hold train.npy, val.npy and vocab.json (see pipeline.sh). Writes DIR/float.pt. The network is the
same as in the 1 MB version (tools/train.py)."""
import sys, os, time, math, json
import numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'tools'))
import torch, torch.nn as nn
torch.set_num_threads(1)
import train as T
torch.set_num_threads(1)
torch.manual_seed(64); np.random.seed(64)


def classes(train, cap=255):
    """the classes of tools/train.py, but no class with more than 255 words: the C64 counts them in a byte
    (a small text leaves many rare words, which all land in the last class)"""
    cls = T.make_classes(train); f = np.bincount(train, minlength=T.V) + 1.0; order = np.argsort(-f, kind='stable')
    for c in range(T.C - 1, 0, -1):
        mem = [t for t in order if cls[t] == c]                 # the most frequent first
        while len(mem) > cap: cls[mem.pop(0)] = c - 1
    assert np.bincount(cls, minlength=T.C).max() <= cap
    return cls

def warm(m, d, src):
    """start from another network: its cells, and the word pieces that both know"""
    ck = torch.load(os.path.join(src, 'float.pt')); sd = ck['model']; a = json.load(open(os.path.join(src, 'vocab.json'))); b = json.load(open(os.path.join(d, 'vocab.json')))
    ia = {w: i for i, w in enumerate(a)}; n = 0
    with torch.no_grad():
        for k, p in m.gru.named_parameters(): p.copy_(sd['gru.' + k])
        for i, w in enumerate(b):
            if w in ia: j = ia[w]; m.emb.weight[i] = sd['emb.weight'][j]; m.out_w.weight[i] = sd['out_w.weight'][j]; m.out_w.bias[i] = sd['out_w.bias'][j]; n += 1
    print(f'started from {src}: {n} of {len(b)} word pieces known', flush=True)

def main():
    d = sys.argv[1]; total = float(sys.argv[2]) * 1e6 if len(sys.argv) > 2 else 40e6
    train = np.load(d + '/train.npy'); val = np.load(d + '/val.npy'); m = T.Model(classes(train)); lr = 3e-3
    if len(sys.argv) > 3: warm(m, d, sys.argv[3])
    w = m.gru.weight_hh_l0                      # the reset gate looks only at the word piece, not at the cells: a third
    with torch.no_grad(): w[:T.D] = 0           # fewer rows to fetch on the C64 (PyTorch keeps the gates in the order r, z, n)
    w.register_hook(lambda g: torch.cat([torch.zeros_like(g[:T.D]), g[T.D:]]))
    B, L = 64, 64; steps = int(total / (B * L)); opt = torch.optim.AdamW(m.parameters(), lr=lr, weight_decay=0.01); t0 = time.time(); step = 0; avg = None
    while step < steps:
        h = torch.zeros(B, T.D)
        for x, y in T.batches(train[np.random.randint(0, 1000):], B, L):
            if step >= steps: break
            f = step / steps
            for g in opt.param_groups: g['lr'] = lr * min(1, (step + 1) / 200) * (0.05 + 0.95 * 0.5 * (1 + math.cos(math.pi * f)))
            o, h = m(x, h); h = h.detach(); loss = m.loss(o, y); opt.zero_grad(); loss.backward(); nn.utils.clip_grad_norm_(m.parameters(), 1.0); opt.step(); step += 1
            avg = loss.item() if avg is None else 0.98 * avg + 0.02 * loss.item()
            if step % 500 == 0: print(f'step {step} of {steps}  {time.time() - t0:5.0f} s  loss {avg:.3f}  {step * B * L / (time.time() - t0):.0f} pieces/s', flush=True)
    v = T.evaluate(m, val); print(f'val loss {v:.4f} after {step} steps, {time.time() - t0:.0f} s', flush=True)
    torch.save({'model': m.state_dict(), 'cls': m.cls, 'val': v}, d + '/float.pt')

if __name__ == '__main__': main()
