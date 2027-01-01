#!/usr/bin/env python3
"""Train the DREAM STATE language model: token table -> GRU(256) -> class-factored softmax.

Phase 'float' trains an ordinary GRU. Phase 'qat' continues with the quantization the C64 uses
(8-bit weight codes with per-row scales, hidden state seen as 63 levels, sigmoid and tanh by table)
so the integer model in export.py loses as little as possible.

    python3 train.py float  OUT.pt  [minutes]
    python3 train.py cont   IN.pt OUT.pt [minutes]
    python3 train.py qat    IN.pt OUT.pt [minutes]
"""
import sys, os, time, math, json
import numpy as np
import torch, torch.nn as nn, torch.nn.functional as F

D = 256           # hidden units
V = 512           # vocabulary
C = 32            # output classes
LEVELS = 31       # hidden state seen by the matrix as round(h*31)/31, 63 levels
torch.set_num_threads(4)
torch.manual_seed(64)

def make_classes(train, n=C, vsize=V):
    """sqrt-frequency binning: tokens sorted by frequency, classes of equal total sqrt(freq)."""
    f = np.bincount(train, minlength=vsize).astype(np.float64) + 1.0
    order = np.argsort(-f, kind='stable')
    s = np.sqrt(f[order]); tot = s.sum(); acc = 0.0
    cls = np.zeros(vsize, dtype=np.int64)
    for t, v in zip(order, s):
        c = min(n - 1, int(acc / tot * n)); cls[t] = c; acc += v
    return cls

def ste_round(x): return x + (torch.round(x) - x).detach()

class Model(nn.Module):
    def __init__(self, cls):
        super().__init__()
        self.emb = nn.Embedding(V, D)
        self.gru = nn.GRU(D, D, batch_first=True)
        self.out_c = nn.Linear(D, C)
        self.out_w = nn.Linear(D, V)
        self.register_buffer('cls', torch.tensor(cls, dtype=torch.long))
        self.qat = False

    # ---- quantized pieces (used when self.qat) ----
    @staticmethod
    def fq_rows(w):
        """8-bit codes with per-row scale: w ~ s_row * code, code in -127..127."""
        amax = w.detach().abs().amax(dim=1, keepdim=True).clamp(min=1e-6)
        M = torch.clamp(torch.floor(16384.0 * amax / 127.0 + 0.5), 1, 255)   # as exported
        s = M / 16384.0
        return ste_round(w / s).clamp(-127, 127) * s

    @staticmethod
    def fq_h(h):
        return ste_round(h.clamp(-1, 1) * LEVELS) / LEVELS

    @staticmethod
    def fq_pre(x, step):       # pre-activations are looked up in tables with this step
        return ste_round(x / step) * step

    def gru_qat(self, x, h):
        """x: (B,T,3D) token-table part (input biases and the r/z hidden biases folded in, quantized
        like the export); h: (B,D). PyTorch gate order is r, z, n."""
        g = self.gru
        Wh = self.fq_rows(g.weight_hh_l0)          # (3D, D)
        bhn = ste_round(g.bias_hh_l0[2 * D:] * 64) / 64
        outs = []
        for t in range(x.shape[1]):
            hq = self.fq_h(h)
            gh = hq @ Wh.t()                      # (B,3D)
            xr, xz, xn = x[:, t].chunk(3, dim=1)
            hr, hz, hn = gh.chunk(3, dim=1)
            hn = hn + bhn
            q = lambda a: ste_round(a * 256) / 256
            z = q(torch.sigmoid(self.fq_pre(xz + hz, 1 / 16))).clamp(max=255 / 256)
            r = q(torch.sigmoid(self.fq_pre(xr + hr, 1 / 16))).clamp(max=255 / 256)
            n = q(torch.tanh(self.fq_pre(xn + r * hn, 1 / 32)))
            h = q(n + z * (h - n))
            outs.append(h)
        return torch.stack(outs, 1), h

    def forward(self, idx, h0):
        e = self.emb(idx)
        if not self.qat:
            y, h = self.gru(e, h0.unsqueeze(0))
            return y, h[0]
        g = self.gru
        fold = torch.cat([g.bias_ih_l0[:2 * D] + g.bias_hh_l0[:2 * D], g.bias_ih_l0[2 * D:]])
        x = e @ g.weight_ih_l0.t() + fold
        full = self.emb.weight @ g.weight_ih_l0.t() + fold     # the whole token table sets the step
        return self.gru_qat(self.fq_tab(x, full), h0)

    @staticmethod
    def fq_tab(x, full):
        """the token table is stored as 8-bit codes with one power-of-two step (>= 1/64)."""
        m = full.detach().abs().amax().clamp(min=1e-3)
        step = 2.0 ** max(-6, math.ceil(math.log2(m / 127.0)))
        return ste_round(x / step).clamp(-127, 127) * step

    def loss(self, y, tgt):
        if self.qat:
            yq = self.fq_h(y)
            lc = yq @ self.fq_rows(self.out_c.weight).t() + ste_round(self.out_c.bias * 64) / 64
            lw = yq @ self.fq_rows(self.out_w.weight).t() + ste_round(self.out_w.bias * 64) / 64
        else:
            lc = self.out_c(y); lw = self.out_w(y)
        c = self.cls[tgt]
        l1 = F.cross_entropy(lc.reshape(-1, C), c.reshape(-1), reduction='none')
        mask = (self.cls.view(1, 1, V) == c.unsqueeze(-1))
        lw = lw.masked_fill(~mask, -1e9)
        l2 = F.cross_entropy(lw.reshape(-1, V), tgt.reshape(-1), reduction='none')
        return (l1 + l2).mean()

def batches(data, B, T):
    """B parallel streams over the data, consecutive chunks of T (state carried across)."""
    n = (len(data) - 1) // B
    streams = torch.tensor(data[:n * B + 1].astype(np.int64))
    x = streams[:n * B].view(B, n); y = streams[1:n * B + 1].view(B, n)
    for i in range(0, n - T, T):
        yield x[:, i:i + T], y[:, i:i + T]

def evaluate(m, val, B=16, T=128):
    m.eval(); tot = 0; cnt = 0; h = torch.zeros(B, D)
    with torch.no_grad():
        for x, y in batches(val, B, T):
            out, h = m(x, h)
            tot += m.loss(out, y).item() * x.numel(); cnt += x.numel()
    m.train()
    return tot / cnt

def main():
    phase = sys.argv[1]
    train = np.load('corpus/train.npy'); val = np.load('corpus/val.npy')
    if phase == 'float':
        out, minutes = sys.argv[2], float(sys.argv[3]) if len(sys.argv) > 3 else 30
        m = Model(make_classes(train)); lr = 3e-3
    else:       # 'cont' continues float training, 'qat' fine-tunes with the C64's quantization
        src, out, minutes = sys.argv[2], sys.argv[3], float(sys.argv[4]) if len(sys.argv) > 4 else 20
        ck = torch.load(src); m = Model(ck['cls'].numpy()); m.load_state_dict(ck['model'])
        m.qat = phase == 'qat'; lr = 2e-4 if m.qat else 1e-3
    os.makedirs(os.path.dirname(out) or '.', exist_ok=True)
    B, T = (32, 48) if phase == 'qat' else (64, 64)
    opt = torch.optim.AdamW(m.parameters(), lr=lr, weight_decay=0.01)
    t0 = time.time(); step = 0; ep = 0; done = False; avg = None
    total_s = minutes * 60
    while not done:
        h = torch.zeros(B, D); ep += 1
        off = np.random.randint(0, 1000)
        for x, y in batches(train[off:], B, T):
            frac = (time.time() - t0) / total_s
            if frac >= 1: done = True; break
            for gr in opt.param_groups: gr['lr'] = lr * (0.1 + 0.9 * 0.5 * (1 + math.cos(math.pi * frac)))
            outp, h = m(x, h); h = h.detach()
            loss = m.loss(outp, y)
            opt.zero_grad(); loss.backward()
            nn.utils.clip_grad_norm_(m.parameters(), 1.0); opt.step()
            step += 1; avg = loss.item() if avg is None else 0.98 * avg + 0.02 * loss.item()
            if step % 200 == 0:
                print(f'{phase} ep {ep} step {step} {time.time()-t0:6.0f}s loss {avg:.3f} tok/s {step*B*T/(time.time()-t0):.0f}', flush=True)
            if step % 2000 == 0:
                torch.save({'model': m.state_dict(), 'cls': m.cls}, out)
    vl = evaluate(m, val)
    print(f'val loss {vl:.4f} (ppl {math.exp(vl):.2f}) after {step} steps', flush=True)
    torch.save({'model': m.state_dict(), 'cls': m.cls, 'val': vl}, out)

if __name__ == '__main__':
    main()
