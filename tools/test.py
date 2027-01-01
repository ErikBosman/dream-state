#!/usr/bin/env python3
"""Automatic tests of DREAM STATE in the VICE emulator:  python3 tools/test.py [name ...]

  chat       a scripted conversation with one dream; every sampled token, every random number and
             the checksum of the network state after every token must equal the Python model
  capture    the same with the build that mirrors the colours (used to record the screen)
  tokens     all 512 tokens once: reads every row of the token table from the REU
  disk       boot from the D81 with an emulated 1581: the REU must hold the image, byte for byte
  fastdisk   the same with the loader's Ultimate 64 byte loop
  again      second boot with the REU still filled: must start without loading
  errors     loader messages: no REU, REU too small, 1541, file missing, one flipped bit

Needs x64sc (VICE 3.x; in the PATH, in tools/ or named by X64SC), 64tass and numpy. VICE runs the C64
at 1 MHz, 48 times slower than an Ultimate 64, so 'chat', 'capture' and 'tokens' take some minutes."""
import sys, os, subprocess, tempfile, shutil, time, concurrent.futures as cf
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); os.chdir(ROOT)
sys.path[:0] = [ROOT, os.path.join(ROOT, 'tools')]
import build, mkdisk

def x64sc():
    exe = os.environ.get('X64SC') or ('tools/x64sc' if os.path.exists('tools/x64sc') else shutil.which('x64sc'))
    if not exe: sys.exit('x64sc not found: install VICE or set X64SC')
    data = os.path.abspath('tools/vicedata')            # the emulator's ROM folder, if it is not installed
    return [os.path.abspath(exe) if os.sep in exe else exe, '-console', '-default'] + (['-directory', data] if os.path.exists(data) else [])

def label(prg, name): return build.labels(prg)[name]
def read(p): return open(p, 'rb').read()

class Vice:
    """one emulator run: stop at an address, keep the 64 KB of RAM (self.ram) and the REU (self.reu)"""
    def __init__(self, tmp, program, stop, reu=None, *opts, cycles=300e6, timeout=1500):
        mon, ram, img = (os.path.join(tmp, n) for n in ('mon', 'ram', 'reu'))
        open(mon, 'w').write(f'break {stop:04x}\ncommand 1 "save \\"{ram}\\" 0 0000 ffff ; quit"\n')
        args = x64sc() + ['-warp', '-limitcycles', str(int(cycles)), '-moncommands', mon, *opts]
        if reu is not None:
            open(img, 'wb').write(reu); args += ['-reu', '-reusize', str(len(reu) // 1024), '-reuimage', img, '-reuimagerw']
        subprocess.run(args + ['-autostart', os.path.abspath(program)], cwd=tmp, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=timeout)
        self.ok = os.path.exists(ram)
        self.ram = read(ram)[2:] if self.ok else None
        self.reu = read(img) if reu is not None else None
    def text(self, rows): return [''.join(chr(c) if 32 <= c < 127 else ' ' for c in self.ram[0x400 + 40 * r:][:40]).rstrip() for r in rows]

PRG = ('-autostartprgmode', '1')
D1581 = ('-drive8type', '1581', '-drive8truedrive')
def mb1(image=b''): return image + bytes((1 << 20) - len(image))

def script(tmp, *defs):
    prg = os.path.join(tmp, 't.prg'); build.tass('src/main.asm', prg, *defs)
    v = Vice(tmp, prg, label(prg, 'done'), mb1(read('dist/dream-state.reu')), *PRG, cycles=12e9, timeout=3000)
    if not v.ok: return False, 'the script did not finish'
    dump = os.path.join(tmp, 'dump'); open(dump, 'wb').write(b'\0\xc0' + v.ram[0xC000:])
    r = subprocess.run([sys.executable, 'tools/checklog.py', dump, 'model'], capture_output=True, text=True)
    return r.returncode == 0, ' | '.join((r.stdout + r.stderr).strip().split('\n'))
def t_chat(tmp): return script(tmp, '-D', 'SCRIPT=1')
def t_capture(tmp): return script(tmp, '-D', 'SCRIPT=1', '-D', 'CAPTURE=1')
def t_tokens(tmp): return script(tmp, '-D', 'SCRIPT=2')

def boot(tmp, d81, reu):
    disk = os.path.join(tmp, 'd.d81'); open(disk, 'wb').write(d81)
    main = read('build/main.prg')[2:]; want = read('dist/dream-state.reu')
    v = Vice(tmp, disk, label('build/main.prg', 'start'), reu, *D1581)
    if not v.ok: return False, 'the main program was not reached'
    bad = sum(a != b for a, b in zip(v.reu, want))
    same = v.ram[0x801:0x801 + len(main)] == main
    return bad == 0 and same, f'{len(want)} bytes in the REU, {bad} wrong; main program in RAM ' + ('correct' if same else 'WRONG')
def t_disk(tmp): return boot(tmp, read('dist/dream-state.d81'), mb1())
def t_fastdisk(tmp):
    prg = os.path.join(tmp, 'b.prg'); b = build.tass('src/boot.asm', prg, '-D', 'FASTTEST=1')
    return boot(tmp, mkdisk.make_d81(b, read('dist/dream-state.reu'), 'TEST'), mb1())
def t_again(tmp):
    disk = os.path.join(tmp, 'd.d81'); shutil.copy('dist/dream-state.d81', disk)
    v = Vice(tmp, disk, label('build/boot.prg', 'run_it'), mb1(read('dist/dream-state.reu')), *D1581, cycles=40e6)
    return v.ok and 'looking for' in v.text([17])[0], 'started without loading' if v.ok else 'did not start'

def t_errors(tmp):
    b = read('build/boot.prg'); reu = read('dist/dream-state.reu'); bad = bytearray(reu); bad[700123] ^= 0x10
    empty = mkdisk.D81('DREAM STATE', 'AI')
    empty.add('DREAM STATE', 0x82, b, ((t, s) for t in (80, 79, 78) for s in range(40)))
    good = read('dist/dream-state.d81'); cases = [
        ('no REU', good, None, D1581, 'no ram expansion'), ('512 KB REU', good, bytes(1 << 19), D1581, 'no ram expansion'),
        ('1541', None, mb1(), PRG + ('-drive8type', '1541', '-drive8truedrive'), 'needs a 1581'),
        ('file missing', empty.image(), mb1(), D1581, 'read error'),
        ('one flipped bit', mkdisk.make_d81(b, bytes(bad), 'TEST'), mb1(), D1581, 'checksum error')]
    res = []
    for i, (name, d81, r, opts, want) in enumerate(cases):
        sub = os.path.join(tmp, str(i)); os.mkdir(sub); f = 'build/boot.prg'
        if d81: f = os.path.join(sub, 'd.d81'); open(f, 'wb').write(d81)
        v = Vice(sub, f, label('build/boot.prg', 'halt'), r, *opts)
        res.append((name, v.ok and any(want in t for t in v.text(range(16, 23)))))
    return all(ok for _, ok in res), ', '.join(f'{n}: {"ok" if ok else "WRONG"}' for n, ok in res)

TESTS = dict(chat=t_chat, capture=t_capture, tokens=t_tokens, disk=t_disk, fastdisk=t_fastdisk, again=t_again, errors=t_errors)

def run(name):
    t = time.time()
    with tempfile.TemporaryDirectory() as tmp:
        try: ok, msg = TESTS[name](tmp)
        except Exception as e: ok, msg = False, f'{type(e).__name__}: {e}'
    return name, ok, msg, time.time() - t

if __name__ == '__main__':
    names = sys.argv[1:] or list(TESTS)
    if any(n not in TESTS for n in names): sys.exit(__doc__)
    build.main([]); failed = 0
    with cf.ThreadPoolExecutor(os.cpu_count() or 2) as ex:
        for f in cf.as_completed([ex.submit(run, n) for n in names]):
            n, ok, msg, t = f.result(); failed += not ok
            print(f'{"PASS" if ok else "FAIL"}  {n:<9} {t:5.0f} s  {msg}', flush=True)
    print('all passed' if not failed else f'{failed} failed'); sys.exit(failed > 0)
