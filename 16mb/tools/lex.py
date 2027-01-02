#!/usr/bin/env python3
"""The parts of the 16 MB version that are not networks: the network picker and the spelling help,
and the exact Python reference of what the C64 does with a typed line before a network sees it.

    python3 16mb/tools/lex.py build OUTDIR          router.bin, spell.bin, words.bin, lex.json
    python3 16mb/tools/lex.py try OUTDIR "line" ... what the C64 makes of these lines
    python3 16mb/tools/lex.py things OUTDIR         mark the things to dream of in spell.bin of a build

A typed line goes through three steps, on the C64 exactly as here:
  normal()  lower case words: runs of letters and ', runs of digits, and - + * = on their own
  spell()   a word that is not in the dictionary becomes the most common word one typing mistake away;
            names (texts/names.txt), the name in the diary and the name after "my name is" stay as typed
  route()   a linear classifier over the words and word pairs picks the network (or "stay")
and one more thing the C64 does with a line, for the night:
  day_words() the names and things in it go into the diary, for <word> in dreams"""
import sys, os, re, json, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen

CAP = 46                    # longest normalized line (TXT on the C64 holds 48 bytes with the leading space)
NR, RB = 8192, 32           # router: buckets, bytes per bucket
NS, SB, SE = 16384, 32, 5   # spelling: buckets, bytes per bucket, entries per bucket (6 bytes each)
NW, WB = 8192, 16           # words: most words, bytes per word (length + 15 characters)
EXACT, ALIAS = 255, 254
RARE = 1500                 # a whole name may push out the variant of a word from here on (the dictionary is by frequency)
NDAYW = 8                   # day words in the diary (FACTS+F_WORDS on the C64)
DREAM_STOP = set("""the my c v st old will nice up afraid sad two seven thirteen thinking all happy alive smart angry dark nothing over
someone alone bored way quiet late tired ill cold rich waiting minor major burning yourself weird dying death crying chance change
cheating ups god heaven religion soul blood stupidity anger fear fight loneliness sadness stress burnout headache boredom failure
crush dating emptiness insomnia black blue red green cyan purple pink white brown yellow chinese dutch french german spanish english
latin dividing freezing believing forth current end chatgpt""".split())   # key words that make no thing to dream of
SCARY = set("""afraid scared scary fear fears monster monsters ghost ghosts spider spiders snake snakes dark darkness nightmare
nightmares storm storms thunder lightning crash crashed horror death dying dead sad sadness angry anger broken lonely alone crying
cry exam exams virus viruses sick ill hate pain hurt fight war worried worry stress panic shark sharks zombie zombies bats lost
""".split())             # words that make the night more glitchy (4 in the spare byte)
HAPPY = set("""happy happiness love loved lovely fun funny laugh laughing joy great nice beautiful sunshine sunny music sing song
songs dance dancing friend friends birthday party cake chocolate rainbow rainbows flowers flower kitten kittens puppy puppies poem
poems hug hugs smile holiday holidays beach summer kind kindness wonderful awesome cool sweet proud pizza cats dogs star stars
""".split())             # words that make the night more poetic (8 in the spare byte)
ALIASES = {'u': 'you', 'r': 'are', 'ur': 'your', 'pls': 'please', 'plz': 'please', 'thx': 'thanks', 'im': "i'm", 'dont': "don't",
           'cant': "can't", 'whats': "what's", 'wat': 'what', 'wut': 'what', 'y': 'why', 'luv': 'love', 'cuz': 'because', 'coz': 'because',
           'hoi': 'hello', 'hallo': 'hello', 'gday': 'hello', 'ya': 'you', 'yeh': 'yeah', 'ok': 'ok', 'k': 'ok', 'kk': 'ok', 'lol': 'lol'}

def nets():
    """(day networks, night networks) as gen.Net objects, in file order"""
    N = [gen.Net(f) for f in gen.files()]
    return [n for n in N if n.kind == 'day'], [n for n in N if n.kind == 'night']

# ------------------------------------------------------------------------------------------- hashes
def h1(bs):
    h = 0x1505
    for c in bs: h = (h * 33 + c) & 0xFFFF
    return h

def h2(bs):
    h = 0x2C71
    for c in bs: h = (((h << 3) | (h >> 13)) & 0xFFFF) ^ c
    return h or 1

# ------------------------------------------------------------------------------------------ normal
def normal(line):
    """what the C64's normalize makes of a typed line (list of words)"""
    out = ''; prev = 'S'
    for ch in line.lower():
        c = 'L' if 'a' <= ch <= 'z' or ch == "'" else 'D' if '0' <= ch <= '9' else 'O' if ch in '-+*=' else 'S'
        if c == 'S': prev = 'S'; continue
        if (c != prev or c == 'O') and out and len(out) < CAP: out += ' '
        prev = c
        if len(out) < CAP: out += ch
    return out.rstrip(' ').split()

NAMEP = [' my name is ', ' call me ', " i'm ", ' i am ']
HOMEP = [' i live in ', ' i am from ', " i'm from ", ' i come from ']
LIKEP = [' i like ', ' i love ', ' i enjoy ']

def find(s, pats):
    """position after the first pattern found (in list order, each at its first place), or -1"""
    for p in pats:
        i = s.find(p)
        if i >= 0: return i + len(p)
    return -1

def protect(words):
    """words that the spelling help leaves alone: a name after NAMEP, everything after HOMEP"""
    s = ' ' + ' '.join(words); st = []; i = 1
    for w in words: st.append(i); i += len(w) + 1
    keep = [False] * len(words)
    i = find(s, NAMEP)
    if i >= 0: keep[st.index(i)] = True
    i = find(s, HOMEP)
    if i >= 0: keep[st.index(i):] = [True] * (len(words) - st.index(i))
    return keep

# ------------------------------------------------------------------------------------------- tables
class Lex:
    def __init__(s, d):
        s.R = open(os.path.join(d, 'router.bin'), 'rb').read(); s.S = open(os.path.join(d, 'spell.bin'), 'rb').read()
        s.W = open(os.path.join(d, 'words.bin'), 'rb').read(); j = json.load(open(os.path.join(d, 'lex.json')))
        s.bias = j['bias']; s.classes = j['classes']
    def word(s, i): b = s.W[i * WB:(i + 1) * WB]; return b[1:1 + b[0]].decode()
    def lookup(s, w):
        """entries (pos, deleted char, id) whose key is w"""
        b = w.encode(); k = h2(b); o = (h1(b) & (NS - 1)) * SB; out = []
        for e in range(SE):
            x = s.S[o + 6 * e:o + 6 * e + 6]
            if x[0] | x[1] << 8 == k: out.append((x[2], x[3], x[4] | x[5] << 8))
        return out
    def spell1(s, w):
        """(word, corrected?) for one word"""
        if len(w) > 15: return w, False
        best = None
        for pos, c, i in s.lookup(w):
            if pos == EXACT: return w, False
            if pos == ALIAS: return s.word(i), True
            best = i if best is None else min(best, i)                 # w is a dictionary word with one letter missing
        if len(w) >= 3 and all('a' <= ch <= 'z' or ch == "'" for ch in w):
            for j in range(len(w)):
                d = w[:j] + w[j + 1:]
                for pos, c, i in s.lookup(d):
                    if pos == EXACT or pos == j or (pos != ALIAS and abs(pos - j) == 1 and c == ord(w[j])):
                        best = i if best is None else min(best, i)       # one letter too many, one wrong, two swapped
        return (s.word(best), True) if best is not None else (w, False)
    def known_word(s, w):
        """a dictionary word that is not a name (its whole-word entry has 0 or 2 in the spare byte)"""
        return any(p == EXACT and c & 1 == 0 for p, c, i in s.lookup(w))
    def dream_word(s, w):
        """a name or a thing of the dictionary (1 or 2 in the spare byte), as the C64's day_words checks it"""
        return 3 <= len(w) <= 15 and all('a' <= ch <= 'z' or ch == "'" for ch in w) and any(p == EXACT and c & 3 for p, c, i in s.lookup(w))
    def mood(s, m, words):
        """the C64's mood of the day (-4 .. 4) after a spelled line: down for every scary word, up for every happy one"""
        for w in words:
            if not (3 <= len(w) <= 15 and all('a' <= ch <= 'z' or ch == "'" for ch in w)): continue
            for p, c, i in s.lookup(w):                          # in bucket order, up to the first name or thing
                if p != EXACT: continue
                if c & 4: m = max(m - 1, -4)
                if c & 8: m = min(m + 1, 4)
                if c & 3: break
        return m
    def day_words(s, ring, words):
        """the C64's day_words: the dream words of a spelled line go into the diary's ring of the last NDAYW, once
        each. ring = [slots, number kept, next slot]; returns the new ring"""
        slots, n, pos = list(ring[0]), ring[1], ring[2]
        for w in words:
            if s.dream_word(w) and w not in slots[:n]:
                slots[pos] = w; pos = (pos + 1) % NDAYW; n = min(n + 1, NDAYW)
        return [slots, n, pos]
    def facts(s, words, name):
        """the C64's facts_find on the names in a line: (the name in the diary, a name candidate).
        "my name is x", "call me x": x is the name at once. "i'm x", "i am x": x is a candidate, unless it is a
        known word that is no name; it becomes the name when the answer says the name."""
        t = ' ' + ' '.join(words); st = {}; i = 1
        for k, w in enumerate(words): st[i] = k; i += len(w) + 1
        for k, p in enumerate(NAMEP):
            i = t.find(p)
            if i >= 0: break
        else: return name, ''
        w = words[st[i + len(p)]]
        if len(w) >= 16 or not all('a' <= ch <= 'z' for ch in w): return name, ''
        if k < 2: return w, ''
        return (name, '') if s.known_word(w) else (name, w)
    def spell(s, words, name=''):
        """the words after the spelling help; the name in the diary stays as it is, wherever it stands"""
        out = []; n = 0; keep = [k or (name != '' and w == name) for k, w in zip(protect(words), words)]
        for w, k in zip(words, keep):
            x, c = (w, False) if k else s.spell1(w)
            if n + (1 if out else 0) + len(x) > CAP: break             # the C64 stops at the end of TXT
            out.append(x); n += (1 if len(out) > 1 else 0) + len(x)
        return out
    def scores(s, words):
        sc = list(s.bias)
        fs = [h1(w.encode()) & (NR - 1) for w in words] + [h1((a + ' ' + b).encode()) & (NR - 1) for a, b in zip(words, words[1:])]
        for f in fs:
            row = s.R[f * RB:f * RB + len(sc)]
            for c in range(len(sc)): sc[c] += row[c] - 256 if row[c] >= 128 else row[c]
        assert all(-32768 <= x < 32768 for x in sc)
        return sc
    def route(s, words):
        sc = s.scores(words); return sc.index(max(sc))
    def line(s, typed, name=''):
        """everything the C64 does with a typed line before the network: (words, class)"""
        w = s.spell(normal(typed), name); return w, s.route(w)

# -------------------------------------------------------------------------------------------- build
def samples(day, chars, seed):
    """(label, user line) from every day network"""
    c = gen.common(); out = []
    for n in day:
        g = gen.Gen(n, c, seed); g.text(chars); out += [(lab, u) for lab, u in g.asked]
    return out

def answer_words(day, chars, seed):
    c = gen.common(); cnt = {}
    for n in day:
        t = gen.Gen(n, c, seed).text(chars)
        for a in re.findall(r'<c> (.*?) <e>', t):
            for w in normal(re.sub(r'<[a-z]+>', ' ', a)): cnt[w] = cnt.get(w, 0) + 1
    return cnt

def first_names():
    """first names that the spelling help leaves as they are (16mb/texts/names.txt)"""
    out = []
    for t in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'texts', 'names.txt')):
        out += t.split('#')[0].split()
    assert all(2 <= len(w) <= 15 and w.isalpha() and w.isascii() and w.islower() for w in out) and len(set(out)) == len(out)
    return out

def things(words):
    """the words of the dictionary that are things to dream of: the last word of every key word of the day networks'
    intents and of their lists of cities, dishes, pets, places and tools (nearly all of them nouns), but not DREAM_STOP"""
    day, _ = nets(); heads = set()
    for n in day + [gen.common()]:
        pats = [k for i in n.intents for d, k in i['keys']] + [x for nm in ('city', 'dish', 'pet', 'places', 'tool') for x in n.lists.get(nm, [])]
        for k in pats:
            for a in gen.alternatives(k):
                ws = re.findall(r"[a-z']+", re.sub(r'[$%&][a-z]+|<[a-z]+>', ' ', a))
                if ws: heads.add(ws[-1])
    return {w for w in words if w in heads and w not in DREAM_STOP and 3 <= len(w) <= 15}

def tables(words, nameset, n0=None, thingset=frozenset()):
    """words.bin and spell.bin for a dictionary (the id of a word is its place in the list). The entry of a
    whole word has 0 in its spare byte, 1 for a name, 2 for a thing to dream of (plus 4 scary, 8 happy): 'i am x' takes a name, but not
    another known word; a name or a thing that the user types goes into the diary for the dreams (day_words)."""
    wid = {w: i for i, w in enumerate(words)}
    W = bytearray(NW * WB)
    for i, w in enumerate(words): W[i * WB] = len(w); W[i * WB + 1:i * WB + 1 + len(w)] = w.encode()
    ent = {}
    def put(key, pos, c, i):
        k = (key, pos, c)
        if k not in ent or ent[k] > i: ent[k] = i
    for w, i in wid.items():
        put(w, EXACT, (1 if w in nameset else 2 if w in thingset else 0) | (4 if w in SCARY else 8 if w in HAPPY else 0), i)
        if len(w) >= 3 and all('a' <= ch <= 'z' or ch == "'" for ch in w):
            for j in range(len(w)): put(w[:j] + w[j + 1:], j, ord(w[j]), i)
    for a, t in ALIASES.items():
        if a != t and a not in wid: put(a, ALIAS, 0, wid[t])
    S = bytearray(NS * SB); fill = [0] * NS; lost = 0; n0 = len(words) if n0 is None else n0
    def order(x):                   # common words first, exact first; then the names added after them (from n0 on):
        (key, pos, c), i = x        # the whole names first, so that a full bucket costs a name only its variants
        return (0, i, pos != EXACT) if i < n0 else (1 if pos == EXACT else 2, i, 0)
    for (key, pos, c), i in sorted(ent.items(), key=order):
        b = key.encode(); k = h2(b); bk = h1(b) & (NS - 1); o = bk * SB
        if fill[bk] == SE:
            lost += 1
            if pos == EXACT:                # a whole word takes the place of the typing-mistake variant of the rarest
                v = [(S[o + 6 * e + 4] | S[o + 6 * e + 5] << 8, e) for e in range(SE) if S[o + 6 * e + 2] < ALIAS]
                if v and (i < n0 or max(v)[0] >= RARE):   # word in the bucket (a name: if that word is not common)
                    S[o + 6 * max(v)[1]:o + 6 * max(v)[1] + 6] = bytes([k & 255, k >> 8, pos, c, i & 255, i >> 8])
            continue
        o += 6 * fill[bk]; S[o:o + 6] = bytes([k & 255, k >> 8, pos, c, i & 255, i >> 8]); fill[bk] += 1
    return W, S, f'{len(ent)} keys, {lost} lost in full buckets, fullest bucket {max(fill)}'

def mark_things(d):
    """mark the things to dream of in the spelling table of an existing build (the words and the router stay)"""
    j = json.load(open(os.path.join(d, 'lex.json'))); L = Lex(d); words = [L.word(i) for i in range(j['words'])]
    W, S, info = tables(words, set(first_names()), j.get('names0', j['words']), things(words))
    assert W == L.W, 'the dictionary changed'
    open(os.path.join(d, 'spell.bin'), 'wb').write(S)
    print(f'{len(things(words))} things to dream of marked, {info}')

def add_names(d):
    """the names of names.txt into the dictionary of an existing build (after its words; the router stays)"""
    j = json.load(open(os.path.join(d, 'lex.json'))); L = Lex(d)
    n0 = j.get('names0', j['words']); words = [L.word(i) for i in range(n0)]; nm = first_names()
    words += [w for w in nm if w not in set(words)]
    W, S, info = tables(words, set(nm), n0)
    open(os.path.join(d, 'spell.bin'), 'wb').write(S); open(os.path.join(d, 'words.bin'), 'wb').write(W)
    j['words'] = len(words); j['names0'] = n0; j['names'] = len(nm); json.dump(j, open(os.path.join(d, 'lex.json'), 'w'))
    print(f'dictionary {len(words)} words ({len(nm)} names), {info}')

def build(d):
    import numpy as np, torch
    os.makedirs(d, exist_ok=True); day, night = nets(); names = [n.name for n in day] + ['stay']
    data = samples(day, 500000, 11); test = samples(day, 60000, 99)
    print(len(data), 'lines to learn from,', len(test), 'to test')
    # dictionary: words of the lines by frequency, then words of the answers
    cnt = {}
    for lab, u in data:
        for w in normal(u): cnt[w] = cnt.get(w, 0) + 1
    words = sorted((w for w in cnt if len(w) <= 15), key=lambda w: (-cnt[w], w))
    aw = answer_words(day, 150000, 5); words += sorted((w for w in aw if w not in cnt and len(w) <= 15), key=lambda w: (-aw[w], w))
    for a, t in ALIASES.items():
        if t not in words: words.append(t)
    words = words[:NW]; n0 = len(words); nm = first_names(); words += [w for w in nm if w not in set(words)][:NW - len(words)]
    W, S, info = tables(words, set(nm), n0, things(words))
    print(f'dictionary {len(words)} words ({len(nm)} names), {info}')
    # router
    def feats(u):
        w = normal(u)
        return [h1(x.encode()) & (NR - 1) for x in w] + [h1((a + ' ' + b).encode()) & (NR - 1) for a, b in zip(w, w[1:])]
    def tensors(D):
        X = [feats(u) for _, u in D]; y = torch.tensor([names.index(lab) for lab, _ in D])
        off = torch.tensor([0] + [len(x) for x in X[:-1]]).cumsum(0); return torch.tensor([f for x in X for f in x]), off, y
    torch.manual_seed(7); emb = torch.nn.EmbeddingBag(NR, len(names), mode='sum'); torch.nn.init.zeros_(emb.weight)
    bias = torch.zeros(len(names), requires_grad=True); opt = torch.optim.Adam(list(emb.parameters()) + [bias], lr=0.05)
    Xf, Xo, Y = tensors(data); Tf, To, TY = tensors(test)
    for ep in range(60):
        perm = torch.randperm(len(Y))
        for k in range(0, len(Y), 4096):
            idx = perm[k:k + 4096]
            # gather the bags of this batch
            st = Xo[idx]; en = torch.where(idx + 1 < len(Xo), Xo[(idx + 1).clamp(max=len(Xo) - 1)], torch.tensor(len(Xf)))
            fl = torch.cat([Xf[a:b] for a, b in zip(st.tolist(), en.tolist())]); of = torch.tensor([0] + (en - st).tolist()[:-1]).cumsum(0)
            loss = torch.nn.functional.cross_entropy(emb(fl, of) + bias, Y[idx]) + 1e-5 * emb.weight.pow(2).sum()
            opt.zero_grad(); loss.backward(); opt.step()
        if ep % 20 == 19:
            with torch.no_grad(): acc = ((emb(Tf, To) + bias).argmax(1) == TY).float().mean().item()
            print(f'router epoch {ep + 1}: loss {loss.item():.3f}, right on unseen lines {acc * 100:.1f}%')
    Wt = emb.weight.detach().numpy(); sc = np.abs(Wt).max() / 127
    Rq = np.clip(np.round(Wt / sc), -127, 127).astype(np.int64); bq = [int(round(x)) for x in (bias.detach().numpy() / sc)]
    R = bytearray(NR * RB)
    for f in range(NR): R[f * RB:f * RB + len(names)] = bytes(int(x) & 255 for x in Rq[f])
    open(os.path.join(d, 'router.bin'), 'wb').write(R); open(os.path.join(d, 'spell.bin'), 'wb').write(S); open(os.path.join(d, 'words.bin'), 'wb').write(W)
    json.dump({'bias': bq, 'classes': names, 'words': len(words), 'names0': n0, 'names': len(nm), 'nets': [n.name for n in day + night]}, open(os.path.join(d, 'lex.json'), 'w'))
    L = Lex(d); ok = sum(L.route(L.spell(normal(u))) == names.index(lab) for lab, u in test[:6000])
    print(f'8-bit router with spelling: right on {ok / 60:.1f}% of 6000 unseen lines')

if __name__ == '__main__':
    if sys.argv[1] == 'build': build(sys.argv[2])
    elif sys.argv[1] == 'things': mark_things(sys.argv[2])
    elif sys.argv[1] == 'try':
        L = Lex(sys.argv[2])
        for t in sys.argv[3:]:
            w, c = L.line(t); sc = L.scores(w); top = sorted(range(len(sc)), key=lambda i: -sc[i])[:3]
            print(f'{t!r:40} -> {" ".join(w)!r:40} {L.classes[c]:8}', ' '.join(f'{L.classes[i]}:{sc[i]}' for i in top))
