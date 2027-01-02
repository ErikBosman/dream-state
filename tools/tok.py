#!/usr/bin/env python3
"""Tokenizer for DREAM STATE: a 512-entry vocabulary (specials, characters, BPE word pieces),
applied by greedy longest match, which the 6502 reproduces exactly.

    python3 tok.py build corpus.txt vocab.json      # learn the vocabulary
    python3 tok.py encode vocab.json corpus.txt out.npy
"""
import re, sys, json, collections
import numpy as np

SPECIALS = ['<e>', '<u>', '<c>', '<d>', '<w>', '<time>', '<mhz>', '<reu>', '<name>', '<dreamt>',
            '<beep>', '<sing>', '<sleep>', '<flash>']
# only in the 16 MB version
SPECIALS += ['<like>', '<home>', '<said>', '<topics>', '<olddream>', '<lines>', '<dreams>', '<sheep>', '<br>', '<word>', '<morn>', '<noon>', '<eve>', '<late>', '<place>', '<who>', '<hear>']
ALPHA = "abcdefghijklmnopqrstuvwxyz0123456789 .,?!'-:\"*+=<>"
VOCAB = 512
SPLIT = re.compile('(' + '|'.join(re.escape(s) for s in SPECIALS) + ')')

def segments(text):
    """Yield ('special', s) or ('text', s) with text stripped; each text segment starts with a space."""
    for part in SPLIT.split(text.replace('\n', ' ')):
        if not part.strip(): continue
        if part in SPECIALS: yield ('special', part)
        else: yield ('text', ' ' + part.strip())

def build(corpus, out):
    text = open(corpus).read()
    words = collections.Counter()
    for kind, s in segments(text):
        if kind == 'text':
            for w in re.findall(r" ?[a-z0-9']+| ?[^a-z0-9' ]", s): words[w] += 1
    vocab = [s for s in SPECIALS if s in text] + list(ALPHA)
    # BPE over word units
    seqs = {w: list(w) for w in words}
    while len(vocab) < VOCAB:
        pairs = collections.Counter()
        for w, f in words.items():
            s = seqs[w]
            for a, b in zip(s, s[1:]): pairs[a, b] += f
        if not pairs: break
        (a, b), f = pairs.most_common(1)[0]
        m = a + b
        vocab.append(m)
        for w in words:
            s = seqs[w]; i = 0; t = []
            while i < len(s):
                if i + 1 < len(s) and s[i] == a and s[i + 1] == b: t.append(m); i += 2
                else: t.append(s[i]); i += 1
            seqs[w] = t
    while len(vocab) < VOCAB: vocab.append('~%d' % len(vocab))   # a small text runs out of pairs: unused ids
    json.dump(vocab, open(out, 'w'), indent=0)
    print(len(vocab), 'tokens; longest', max(vocab, key=len))

class Tok:
    def __init__(self, vocab):
        self.vocab = vocab if isinstance(vocab, list) else json.load(open(vocab))
        self.id = {s: i for i, s in enumerate(self.vocab)}
        self.maxlen = max(len(s) for s in self.vocab if s not in SPECIALS)
    def encode_text(self, s):
        out = []; i = 0
        while i < len(s):
            for L in range(min(self.maxlen, len(s) - i), 0, -1):
                t = s[i:i + L]
                if t in self.id and t not in SPECIALS:
                    out.append(self.id[t]); i += L; break
            else:
                i += 1          # character outside the alphabet: dropped
        return out
    def encode(self, text):
        out = []
        for kind, s in segments(text):
            out += [self.id[s]] if kind == 'special' else self.encode_text(s)
        return out
    def decode(self, ids):
        return ''.join(self.vocab[i] if self.vocab[i] not in SPECIALS else ' ' + self.vocab[i] for i in ids)

if __name__ == '__main__':
    if sys.argv[1] == 'build': build(sys.argv[2], sys.argv[3])
    elif sys.argv[1] == 'encode':
        t = Tok(sys.argv[2]); ids = t.encode(open(sys.argv[3]).read())
        np.save(sys.argv[4], np.array(ids, dtype=np.int16))
        n = len(open(sys.argv[3]).read())
        print(len(ids), 'tokens,', round(n / len(ids), 2), 'chars/token')
