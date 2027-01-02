#!/usr/bin/env python3
"""Writes the training text of one network of the 16 MB version from its file in 16mb/texts.

    python3 16mb/tools/gen.py 16mb/texts/11-animals.txt OUT.txt [characters] [seed]
    python3 16mb/tools/gen.py --check                 check all files

A text file has lists, intents (things you can talk about) and, for the night, dream sentences:

  net animals            the name on the screen
  kind day | night
  k 40                   temperature factor (32 / K)
  $pets                  a list, one item per line, up to an empty line
  :: cats [weight]       an intent
  k cats|a cat           key words: makes "cats", "tell me about cats", "do you like cats", ...
  ? have you got a cat   a question
  = they purr. do you have one? // say hello from me. // i see.      an answer // after yes // after no
  + they sleep a lot.    for "tell me more"
  ! because ...          for "why"
  ?1 ... =1 ...          questions and answers with the same digit belong together
  sum + | - | * | big    makes two numbers %a and %b and their result %s for this intent
  pairs                  a list of a|b lines up to an empty line; one of them becomes %a and %b
  * sentence             (night) a dream sentence
  *h sentence            (night) a dream that begins with a word whispered to the sleeper: the program feeds <hear> first
  = @me good ...         an answer for some times of the day only: m morning, n afternoon, e evening, l late at night

Answers of the day are put together: now and then an opening from texts/day.txt goes before one, and one of the
network's own $side remarks or a remark about the time of day after it. texts/more.txt adds answers with gaps to the
intents of all day networks ("net x", then ":: intent" again). The program feeds the time of day (<morn>, <noon>, <eve>
or <late>) before <c>, or nothing when it has no clock.

{a|b} picks one, [x] is there half of the time, $list takes an item, %list takes one and keeps it: in the
question, the answer and everything that follows (at night: the whole night). &list takes one and keeps it in
the same dream sentence only. The networks of the night also know the lists of texts/night.txt.

Answers without a digit are linked by the words they share with the question: "what is the hottest planet" gets
"venus is the hottest ...". --links shows what belongs to what."""
import random, re, sys, os, glob

ALPHA = set("abcdefghijklmnopqrstuvwxyz0123456789 .,?!'-:\"*+=<>")
SPECIALS = ['<e>', '<u>', '<c>', '<d>', '<w>', '<name>', '<like>', '<home>', '<time>', '<mhz>', '<reu>', '<said>', '<topics>',
            '<dreamt>', '<olddream>', '<lines>', '<dreams>', '<sheep>', '<beep>', '<sing>', '<flash>', '<sleep>', '<br>', '<word>',
            '<morn>', '<noon>', '<eve>', '<late>', '<place>', '<who>', '<hear>']
TOD = dict(m='<morn>', n='<noon>', e='<eve>', l='<late>')      # the time of day: 5-12, 12-18, 18-23, 23-5 o'clock
QWORDS = set('what whats what\'s who how why where when which do does did can could is are tell will would should have has give'.split())
MAXANSWER = 150            # an answer with an opening or a tail stays shorter than this (MAX_REPLY on the C64: 60 pieces)
ABOUT = "{|||{tell me|say something|talk|tell me something} about|what about|what do you {know|think} about|do you know|do you like|do you like|what do you think of}"
CONTRACT = [("what is", "what's"), ("who is", "who's"), ("where is", "where's"), ("it is", "it's"), ("that is", "that's"), ("i am", "i'm"),
            ("you are", "you're"), ("do not", "don't"), ("can not", "can't"), ("i have", "i've"), ("how is", "how's")]
MAXLINE = 37
NIGHTMAX = 150             # longest dream of the night texts, about 83 word pieces
WORDS = 'zero one two three four five six seven eight nine ten eleven twelve'.split()

def answer(digit, w):
    """[answer, after yes, after no, digits, times of day]"""
    tod = re.match(r'@([mnel]+) ', w)
    return ([x.strip() for x in w[tod.end() if tod else 0:].split('//')] + [None, None])[:3] + [digit, tod[1] if tod else '']

def more(path):
    """the lines of texts/more.txt for the day network in this file"""
    f = os.path.join(os.path.dirname(path), 'more.txt'); nm = os.path.basename(path)[3:-4]; out = []; on = False
    if not re.match(r'\d\d-', os.path.basename(path)) or not os.path.exists(f): return []
    for l in open(f).read().split('\n'):
        if l.startswith('net '): on = l[4:].strip() == nm; out.append(''); continue
        if on: out.append(l)
    return out

class Net:
    def __init__(s, path, text=None):
        s.path = path; s.lists = {}; s.intents = []; s.dreams = []; s.heard = []; s.react = []; s.name = ''; s.kind = 'day'; s.k = 40; s.weights = []
        cur = None; lst = None; prs = False
        for no, raw in enumerate(open(path).read().split('\n') + more(path) if text is None else text, 1):
            l = raw.rstrip('\n'); t = l.strip()
            if lst is not None:
                if not t: lst = None
                else: s.lists[lst].append(t)
                continue
            if prs:
                if not t: prs = False
                else: cur['pairs'].append(t.split('|'))
                continue
            if not t or t[0] == '#': continue
            if t == 'pairs': prs = True; continue
            if t.startswith('::') and (old := [i for i in s.intents if i['name'] == t[2:].split()[0]]): cur = old[0]
            elif t.startswith('::'):
                p = t[2:].split(); cur = dict(name=p[0], w=float(p[1]) if len(p) > 1 else 1.0, q=[], a=[], more=[], why=[], keys=[], sum=None, pairs=[]); s.intents.append(cur)
            elif t[0] == '$': lst = t[1:].strip(); s.lists[lst] = []
            elif t.startswith('net '): s.name = t[4:].strip()
            elif t.startswith('kind '): s.kind = t[5:].strip()
            elif t.startswith('k ') and cur is None: s.k = int(t[2:])
            elif (m := re.match(r'k(\d*) (.*)', t)): cur['keys'] += [(m[1], x) for x in m[2].split('|')]
            elif t.startswith('sum '): cur['sum'] = t[4:].strip()
            elif t.startswith('*h '): s.heard.append(t[3:].strip())
            elif t[0] == '*': s.dreams.append(t[1:].strip())
            elif t[0] == '~': s.react.append(t[1:].strip())
            elif t[0] == '?': m = re.match(r'\?(\d*)(.*)', t); cur['q'].append((m[1], m[2].strip()))
            elif t[0] == '=': m = re.match(r'=(\d*)(.*)', t); cur['a'].append(answer(m[1], m[2].strip()))
            elif t[0] == '+': cur['more'].append(t[1:].strip())
            elif t[0] == '!': cur['why'].append(t[1:].strip())
            else: sys.exit(f'{path}:{no}: what is this? {t}')

def normal(line):
    """what the program makes of a typed line: letters, numbers and + - * = apart, one space between them"""
    return ' '.join(re.findall(r"[a-z']+|[0-9]+|[-+*=]", line.lower()))

STOP = set("""a an the is are was were be been am do does did you your yours i me my mine it its it's that that's this these those there here of to in on at for with and or
but not no yes have has had can can't could will would should may might must what what's who whos when where why how which whose much many long most more very so as if then than from by
about into out up down over under after before all any some one they them their he she him her we us our get got go goes going make makes made tell say said know think like want
need just only also too still even ever never always now again thing things something anything nothing way kind good best better bad really i'm i've don't didn't doesn't you're
people first last other another own new take give let see look come find use called work works happens happen favourite""".split())
def words(t): return {w[:-1] if len(w) > 3 and w.endswith('s') and not w.endswith('ss') else w for w in re.findall(r"[a-z0-9']+", t.lower())} - STOP

def alternatives(t):
    """all texts that a pattern can become (for the choices; lists stay as they are)"""
    m = re.search(r'\{([^{}]*)\}|\[([^\[\]]*)\]', t)
    if not m: return [re.sub(r' +', ' ', t).strip()]
    return [x for c in (m[1].split('|') if m[1] is not None else ['', m[2]]) for x in alternatives(t[:m.start()] + c + t[m.end():])]

class Links:
    """which answers of an intent fit a question: the ones with the same digit, or the ones that share its words"""
    def __init__(s, i):
        s.a = i['a']; s.w = [words(a[0]) for a in s.a]; s.df = {}
        for w in s.w:
            for x in w: s.df[x] = s.df.get(x, 0) + 1
        Q = [set().union(*map(words, alternatives(q))) for d, q in i['q'] + i['keys']]; taken = set()
        s.subject = {x for x in s.df if sum(x in q for q in Q) > len(Q) / 2}        # words of nearly every question say nothing
        for d, q in i['q']:
            for u in alternatives(q):
                b = s.best(u) if not d else []
                if len(b) < len(s.a): taken |= set(b)
        s.free = [n for n, a in enumerate(s.a) if n not in taken and not a[3]]
        s.rest = s.free or [n for n, a in enumerate(s.a) if not a[3]] or list(range(len(s.a)))
    def best(s, u):
        q = words(u) - s.subject; sc = [sum(1 / s.df[x] for x in q & w) for w in s.w]; m = max(sc, default=0)
        return [n for n in range(len(sc)) if sc[n] >= m * 0.99] if m > 0 else []
    def fit(s, d, u):
        """(answers that fit best, answers that always fit) for the question u with the digits d"""
        if d: return [n for n, a in enumerate(s.a) if set(d) & set(a[3])], []
        b = s.best(u); return b, s.free if b else s.rest

class Gen:
    def __init__(s, net, common, seed):
        s.n = net; s.c = common; s.r = random.Random(seed); s.lists = dict(common.lists); s.asked = []
        s.tod = None; s.lists.update(night_common().lists if net.kind == 'night' else day_common().lists)
        s.lists.update(net.lists)
        for i in net.intents: i['cum'] = None
        s.keys = [k for i in net.intents for d, k in i['keys'] if len(k) < 20] or ['it']; s.lists['key'] = s.keys
    def pick(s, x): return x[int(s.r.random() * len(x))]
    def cq(s, name): return [q for i in s.c.intents if i['name'] == name for d, q in i['q']]
    def ex(s, t, bind, depth=0, loc=None):
        assert depth < 15, t
        if loc is None: loc = {}                    # &list: kept in this sentence only
        while (m := re.search(r'\[([^\[\]]*)\]', t)): t = t[:m.start()] + (m[1] if s.r.random() < 0.5 else '') + t[m.end():]
        while (m := re.search(r'\{([^{}]*)\}', t)): t = t[:m.start()] + s.pick(m[1].split('|')) + t[m.end():]
        def sub(m):
            k = m[2]
            if m[1] == '%' and k in bind: return bind[k]
            if m[1] == '&' and k in loc: return loc[k]
            if k not in s.lists: raise KeyError(f'{s.n.path}: no list {k} in: {t}')
            if m[1] == '$': return s.ex(s.pick(s.lists[k]), bind, depth + 1, loc)
            x = s.ex(s.pick(s.lists[k]), bind, depth + 1, loc)
            if m[1] == '&': loc[k] = x; return x
            if k not in bind: bind[k] = x
            return bind[k]
        t2 = re.sub(r'([$%&])([a-z]+)', sub, t)
        if '{' in t2 or '[' in t2: return s.ex(t2, bind, depth + 1, loc)
        return re.sub(r' +', ' ', t2).strip()
    def user(s, pats, bind):
        for _ in range(50):
            b = dict(bind); u = s.ex(s.pick(pats), b)
            for a, c in CONTRACT:
                if a in u and s.r.random() < 0.35: u = u.replace(a, c)
            if s.r.random() < 0.02: u = u + ' ' + s.pick(('please', 'then', 'now', 'again', 'my friend'))
            if s.r.random() < 0.03: u = s.pick(('hey', 'ok', 'so', 'and', 'well', 'please', 'hmm')) + ' ' + u
            if len(u) <= MAXLINE: bind.update(b); return normal(u)
        raise ValueError(f'{s.n.path}: too long for the input line: {pats}')
    def turn(s, out, u, a, label): out.append(f'<u> {u} {TOD[s.tod] + " " if s.tod else ""}<c> {a} <e>'); s.asked.append((label, u))
    def ask(s, i, bind):
        """a question of an intent and an answer that fits"""
        if 'links' not in i: i['links'] = Links(i)
        Q = [(d, q, False) for d, q in i['q']]; K = [(d, k, True) for d, k in i['keys']]
        for _ in range(50):
            d, q, key = s.pick(Q) if Q and (not K or s.r.random() < 0.5) else s.pick(Q + K)
            try: u = s.user([ABOUT + ' ' + q if key else q], bind)
            except ValueError: continue
            best, free = i['links'].fit(d, u); now = [n for n, a in enumerate(i['a']) if a[4] and s.tod and s.tod in a[4] and (not d or n in best)]
            if now and s.r.random() < 0.6: return u, i['a'][s.pick(now)]
            ok = lambda ns: [n for n in ns if not i['a'][n][4]] or [n for n in range(len(i['a'])) if not i['a'][n][4]]
            best, free = best and ok(best), free and ok(free)
            n = s.pick(best) if best and (not free or s.r.random() < 0.85) else s.pick(free); return u, i['a'][n]
    def dress(s, a, sums=False, q=True):
        """an answer, now and then with an opening before it or a remark after it"""
        r = s.r; L = s.lists; last = '?' in a or '<' in a; first = a
        if q and r.random() < 0.3 and '<' not in a[:12]: a = s.ex('$opening', {}) + ' ' + a
        g = r.random()
        if not last and not sums:
            if s.tod and g < 0.12: t = s.ex('$' + dict(m='morning', n='afternoon', e='evening', l='late')[s.tod], {})
            elif g < 0.38 and 'side' in L: t = s.ex('$side', {})
            else: t = ''
            if t and len(a) + len(t) < MAXANSWER: a = a + ' ' + t
        return a if len(a) < MAXANSWER else first
    def numbers(s, op):
        r = s.r
        if op == 'big': n = [str(r.randint(13, r.choice((30, 99, 999, 9999)))), str(r.randint(2, r.choice((20, 99, 999))))]; r.shuffle(n); return dict(a=n[0], b=n[1])
        a, b = r.randint(0, 12), r.randint(0, 12)
        if op == '-' and a < b: a, b = b, a
        res = a + b if op == '+' else a - b if op == '-' else a * b; w = r.random() < 0.25
        return dict(a=WORDS[a] if w else str(a), b=WORDS[b] if w else str(b), s=str(res))
    def exchange(s, out):
        """one intent with what may follow"""
        r = s.r; C = {i['name']: i for i in s.c.intents}; n = s.n
        i = r.choices(n.intents, weights=[x['w'] for x in n.intents])[0]; bind = s.numbers(i['sum']) if i['sum'] else dict(zip('ab', s.pick(i['pairs']))) if i['pairs'] else {}
        u, ans = s.ask(i, bind); a = s.ex(ans[0], bind); s.turn(out, u, a if ans[1] else s.dress(a, bool(i['sum']), u.split()[0] in QWORDS), n.name); used = set()
        if ans[1] and r.random() < 0.7:
            y = r.random() < 0.5; s.turn(out, s.user(s.cq('yes' if y else 'no'), {}), s.ex(ans[1 if y else 2], bind), 'stay'); return
        for _ in range(3):
            g = r.random()
            if g < 0.17:
                m = [x for x in i['more'] if x not in used]
                if m: x = s.pick(m); used.add(x); s.turn(out, s.user(s.cq('more'), {}), s.dress(s.ex(x, bind)), 'stay')
                else: s.turn(out, s.user(s.cq('more'), {}), s.ex(s.pick(C['more']['a'])[0], bind), 'stay'); return
            elif g < 0.30: s.turn(out, s.user(s.cq('why'), {}), s.ex(s.pick(i['why']) if i['why'] else s.pick(C['why']['a'])[0], bind), 'stay'); return
            elif g < 0.40: s.turn(out, s.user(s.cq('react'), {}), s.ex(s.pick(n.react) if n.react and r.random() < 0.6 else s.pick(C['react']['a'])[0], bind), 'stay'); return
            else: return
    def day(s):
        out = []; C = {i['name']: i for i in s.c.intents}; r = s.r; s.tod = s.pick('mnel') if r.random() < 0.9 else None
        if r.random() < 0.06: x = s.pick(('why', 'more', 'react', 'yes', 'no')); s.turn(out, s.user(s.cq(x), {}), s.ex(s.pick(C['lost']['a'])[0], {}), 'stay')
        for _ in range(r.randint(3, 9)):
            g = r.random()
            if g < 0.045: b = {}; u = s.user(s.cq('like'), b); s.turn(out, u, s.ex(s.pick(C['like']['a'])[0], b), s.n.name)
            elif g < 0.065: b = {}; u = s.user(s.cq('hate'), b); s.turn(out, u, s.ex(s.pick(C['hate']['a'])[0], b), s.n.name)
            elif g < 0.09: s.turn(out, s.user(s.cq('thanks'), {}), s.ex(s.pick(C['thanks']['a'])[0], {}), 'stay')
            else: s.exchange(out)
        return ' '.join(out)
    def night(s):
        """3 to 8 dreams that share the %lists. A dream has 1 to 4 sentences (verse: 1 or 2 couplets), but stops before
        it gets longer than NIGHTMAX characters, so that it fits in the C64's MAX_DREAM word pieces"""
        bind = {}; r = s.r; out = []; verse = s.n.name == 'verse'
        for _ in range(r.randint(3, 8)):
            k = r.randint(1, 2) if verse else r.randint(1, 4); parts = []; last = None; n = 0; hear = bool(s.n.heard) and r.random() < 0.15
            for _ in range(k):
                t = s.pick(s.n.heard if hear and not parts else s.n.dreams)
                if t == last: continue
                x = s.ex(t, bind)
                if parts and n + len(x) > NIGHTMAX: break
                last = t; parts.append(x); n += len(x) + 4
                if not verse and r.random() < 0.2: m = s.pick(s.lists['mumble']); parts.append(m); n += len(m) + 4
            if not verse and not hear and r.random() < 0.12: parts.insert(0, s.pick(s.lists['mumble']))
            if verse: t = ' <br> '.join(parts)
            else: t = ''.join((s.pick(('... ', '... ', '. ', ', ', '. mmh. ')) if j else s.pick(('', '', '', '', '... ', '... ', 'mmh... ') if not hear else ('', '... '))) + x for j, x in enumerate(parts)) + s.pick(('...', '.', '...', '.', '...', '. zzz'))
            out.append('<d> ' + ('<hear> ' if hear else '') + t.replace('zzz...', 'zzz').replace('.. zzz', '.. zzz') + ' <e>')
        return ' '.join(out)
    def text(s, chars):
        out = []; n = 0
        while n < chars: d = s.day() if s.n.kind == 'day' else s.night(); out.append(d); n += len(d) + 1
        t = '\n'.join(out) + '\n'; bad = set(re.sub('|'.join(SPECIALS + ['<3', ':->']), '', t)) - (ALPHA - set('<>')) - {'\n'}
        assert not bad, f'{s.n.path}: characters {bad}: ' + str([m.group(0) for m in re.finditer('.{0,20}[' + re.escape(''.join(bad)) + '].{0,20}', t)][:3]); return t

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def common(): return Net(os.path.join(HERE, 'texts', 'common.txt'))
def night_common(): return Net(os.path.join(HERE, 'texts', 'night.txt'))
def day_common(): return Net(os.path.join(HERE, 'texts', 'day.txt'))
def files(): return sorted(glob.glob(os.path.join(HERE, 'texts', '[0-9]*.txt')))

if __name__ == '__main__':
    if sys.argv[1] == '--check':
        c = common()
        for f in files():
            n = Net(f); g = Gen(n, c, 1)
            for i in n.intents:
                for d, q in list(i['q']):
                    b = dict(a='x', b='x', s='x') if i['sum'] or i['pairs'] else {}
                    try: g.user([q], b)
                    except ValueError: print('   too long for the input line:', q); i['q'].remove((d, q))
            t = g.text(400000)
            lens = [len(x) for x in re.findall(r'<c> (.*?) <e>' if n.kind == 'day' else r'<d> (.*?) <e>', t)]; one = [i['name'] for i in n.intents if not i['a'] or not (i['q'] or i['keys'])]
            print(f'{os.path.basename(f):16} intents {len(n.intents):3}  answers {sum(len(i["a"]) + len(i["more"]) + len(i["why"]) for i in n.intents):4}  dreams {len(n.dreams):3}  '
                  f'average length {sum(lens) / len(lens):5.1f}  longest {max(lens)}', 'NOT COMPLETE: ' + ' '.join(one) if one else '')
    elif sys.argv[1] == '--links':
        for f in sys.argv[2:]:
            for i in Net(f).intents:
                print(f'\n:: {i["name"]}'); g = {}
                for n, a in enumerate(i['a']): print(f'   {chr(97 + n)}{a[3]} {a[0][:88]}')
                L = Links(i); ab = lambda x: ''.join(chr(97 + n) for n in x)
                for d, q, key in [(d, q, '') for d, q in i['q']] + [(d, k, 'k ') for d, k in i['keys']]:
                    for u in alternatives(q): x = L.fit(d, u); g.setdefault(ab(x[0]) + '/' + ab(x[1]), []).append(key + u)
                for x in sorted(g): print(f'  {x}:', ' | '.join(g[x]))
    else:
        n = Net(sys.argv[1]); g = Gen(n, common(), int(sys.argv[4]) if len(sys.argv) > 4 else 1); t = g.text(int(float(sys.argv[3])) if len(sys.argv) > 3 else 8000000)
        open(sys.argv[2], 'w').write(t); print(os.path.basename(sys.argv[1]), len(t), 'characters')
