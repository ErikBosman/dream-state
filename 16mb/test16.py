#!/usr/bin/env python3
"""Tests of the 16 MB version in the VICE emulator:  python3 16mb/test16.py [name ...]

  chat     a scripted session with typing mistakes, several networks and a night of six dreams (one hears a whispered word):
           every sampled token, random number and hidden state checksum must equal the Python
           reference, and so must the network picked and the word pieces fed for every line;
           then the diary in the REU must hold the name, the liked thing, the lines and the dreams
  short    the same with two lines and no night (quick)
  again    a second start with the diary of 'short' in the REU: "good morning, alex."
  errors   no REU, a 1 MB REU, a 16 MB REU without the image: the right message

Needs x64sc (VICE 3.x), 64tass, numpy, and a build (16mb/build16.py). VICE runs the C64 at 1 MHz,
48 times slower than an Ultimate 64: 'chat' takes a while."""
import sys, os, tempfile, time, concurrent.futures as cf
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
sys.path[:0] = [ROOT, os.path.join(ROOT, 'tools'), os.path.join(HERE, 'tools')]
import build, build16, check16, mk16
from test import Vice, PRG

REU = os.path.join(ROOT, 'dist', '16mb', 'dream-state-16mb.reu')
CHAT = ['hello', 'my name is alex', 'whats the capitl of frnace', 'why', 'i like pizza', 'what is 7 plus 5',
        'tell me about the sid chip', 'my friend fred likes cats', 'call me zed', 'zed is back', 'do you remember', 1,
        'what did you dream', 'what do you know about me', 'what did we talk about']
# fred: a name from texts/names.txt (the spelling help would make it "red"); zed: no name it knows (it would
# make it "red" too), but the name in the diary by then, so it stays. check16 checks the words fed.
SHORT = ['hello', 'my name is alex']

def screen(v, rows=range(25)): return [''.join(chr(c) if 32 <= c < 127 else ' ' for c in v.ram[0xC000 + 40 * r:][:40]).rstrip() for r in rows]

def scripted(tmp, lines, reu=None):
    prg = os.path.join(tmp, 't.prg'); build16.tass(prg, '-D', 'SCRIPT=1', script=lines)
    v = Vice(tmp, prg, build.labels(prg)['done'], reu or open(REU, 'rb').read(), *PRG, cycles=40e9, timeout=6000)
    return v, prg

def diary(img):
    f = img[mk16.FACTS_REU:mk16.FACTS_REU + 256]
    s = lambda o: f[o + 1:o + 1 + f[o]].decode('latin-1')
    return dict(sig=f[:8], lines=f[8] | f[9] << 8, dreams=f[10] | f[11] << 8, name=s(20), like=s(36), home=s(60))

def session(tmp, lines, dreams, name='alex'):
    v, prg = scripted(tmp, lines)
    if not v.ok: return False, 'the script did not finish', None
    reu = os.path.join(tmp, 'reu.out'); open(reu, 'wb').write(v.reu)
    import io, contextlib
    out = io.StringIO()
    with contextlib.redirect_stdout(out): good = check16.check(reu, build16.MODELS, build16.LEX, lines)
    d = diary(v.reu); n = sum(1 for l in lines if l != 1)
    facts = d['sig'] == b'DIARY16!' and d['lines'] == n and d['name'] == name and d['dreams'] >= dreams
    msg = ' | '.join(out.getvalue().strip().split('\n')[:6]) + f' | diary: {d["lines"]} lines, {d["dreams"]} dreams, name {d["name"]!r}, likes {d["like"]!r}'
    open(os.path.join(ROOT, 'build16', f'screen-{len(lines)}.txt'), 'w').write('\n'.join(screen(v)) + '\n')
    return good and facts, msg, v

def t_chat(tmp):
    ok, msg, v = session(tmp, CHAT, 4, 'zed')
    return ok and v is not None and diary(v.reu)['like'] == 'pizza', msg
def t_short(tmp):
    ok, msg, v = session(tmp, SHORT, 0)
    if v is not None: open(os.path.join(ROOT, 'build16', 'after-short.reu'), 'wb').write(v.reu)
    return ok, msg
def t_again(tmp):
    img = os.path.join(ROOT, 'build16', 'after-short.reu')
    if not os.path.exists(img): return False, 'run short first'
    v, prg = scripted(tmp, ['hello'], open(img, 'rb').read())
    if not v.ok: return False, 'did not finish'
    s = '\n'.join(screen(v)); return 'good morning, alex.' in s and 'diary  2 lines' in s, 'greeting seen' if 'good morning, alex.' in s else 'no greeting'
def t_errors(tmp):
    prg = os.path.join(tmp, 'e.prg'); build16.tass(prg); halt = build.labels(prg)['halt']
    cases = [('no REU', None, 'no ram expansion'), ('1 MB REU', bytes(1 << 20), '16 mb reu'), ('no image', bytes(1 << 24), 'does not hold')]
    res = []
    for i, (name, reu, want) in enumerate(cases):
        sub = os.path.join(tmp, str(i)); os.mkdir(sub)
        v = Vice(sub, prg, halt, reu, *PRG, cycles=60e6)
        res.append((name, v.ok and want in ' '.join(screen(v, range(2, 23)))))
    return all(ok for _, ok in res), ', '.join(f'{n}: {"ok" if ok else "WRONG"}' for n, ok in res)

TESTS = dict(chat=t_chat, short=t_short, again=t_again, errors=t_errors)

def run(name):
    t = time.time()
    with tempfile.TemporaryDirectory() as tmp:
        try: ok, msg = TESTS[name](tmp)
        except Exception as e: ok, msg = False, f'{type(e).__name__}: {e}'
    return name, ok, msg, time.time() - t

if __name__ == '__main__':
    names = sys.argv[1:] or list(TESTS)
    if any(n not in TESTS for n in names): sys.exit(__doc__)
    if 'again' in names and 'short' in names: names.remove('again'); later = ['again']
    else: later = []
    failed = 0
    for batch in (names, later):
        with cf.ThreadPoolExecutor(4) as ex:
            for f in cf.as_completed([ex.submit(run, n) for n in batch]):
                n, ok, msg, t = f.result(); failed += not ok
                print(f'{"PASS" if ok else "FAIL"}  {n:<7} {t:5.0f} s  {msg}', flush=True)
    print('all passed' if not failed else f'{failed} failed'); sys.exit(failed > 0)
