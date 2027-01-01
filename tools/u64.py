#!/usr/bin/env python3
"""Talk to the C64 Ultimate over its REST API and DMA socket (DREAM STATE dev helper).
u64.py run FILE.prg [--force] | guard | release | mem ADDR LEN [outfile] | wait ADDR VALUE [timeout]
       reu FILE [offset_hex] | poke ADDR HEXBYTES | info | unz IN.z64 OUT

The C64 is shared with other work. 'run' only starts a program when the C64 sits idle at a
fresh READY prompt (stable for 3 s) or when one of our own programs (signature DRM! at $CFF0)
is running; 'release' resets to READY only when our program is still the one running."""
import sys, time, socket, struct, urllib.request, os, base64, zlib
IP = os.environ.get('U64_IP') or sys.exit('set U64_IP to the address of your Ultimate 64')
SIG_ADDR, SIG = 0xCFF0, b'DRM!'

def http(m, p, d=None, t=20):
    r = urllib.request.Request(f'http://{IP}{p}', data=d, method=m,
        headers={'Content-Type': 'application/octet-stream'} if d else {})
    return urllib.request.urlopen(r, timeout=t).read()
def mem(a, n): return http('GET', f'/v1/machine:readmem?address={a:04X}&length={n}')
def poke(a, b): return http('PUT', f'/v1/machine:writemem?address={a:04X}&data={b.hex()}')
def run(f): return http('POST', '/v1/runners:run_prg', open(f, 'rb').read()).decode().strip()
def reu(f, off=0):
    d = open(f, 'rb').read(); s = socket.create_connection((IP, 64), timeout=20); t = time.time(); n = 32768
    for a in range(0, len(d), n):
        b = d[a:a+n]; p = struct.pack('<I', off+a)[:3] + b
        s.sendall(struct.pack('<HH', 0xff07, len(p)) + p)
    s.shutdown(socket.SHUT_WR)
    try:
        while s.recv(64): pass
    except OSError: pass
    print(f'{len(d)} bytes to REU ${off:06x} in {time.time()-t:.1f}s')
def screen_text():
    return ''.join(chr(c+64) if 0 < c < 27 else chr(c) if 32 <= c < 64 else ' ' for c in mem(0x0400, 1000))
def mine(): return mem(SIG_ADDR, 4) == SIG
def idle_once():
    t = screen_text(); used = [l for l in (t[i:i+40].strip() for i in range(0, 1000, 40)) if l]
    return (len(used) >= 1 and used[-1] == 'READY.'
            and all(('COMMODORE' in l or 'BYTES FREE' in l or l == 'READY.') for l in used))
def guard():
    if mine(): return True
    if not idle_once(): return False
    time.sleep(3)
    return mine() or idle_once()
def release():
    if mine(): http('PUT', '/v1/machine:reset'); return True
    return False
def wait(a, v, to=60):
    t = time.time()
    while time.time() - t < to:
        if mem(a, 1)[0] == v: return True
        time.sleep(0.5)
    return False

if __name__ == '__main__':
    c = sys.argv[1]
    if c == 'run':
        if '--force' not in sys.argv and not guard():
            sys.exit('C64 busy (not idle at READY, not ours): not touching it')
        print(run(sys.argv[2]))
    elif c == 'guard':
        ok = guard(); print('free' if ok else 'busy')
        if not ok: sys.exit(1)
    elif c == 'release': print('reset to READY' if release() else 'not ours, left alone')
    elif c == 'mem':
        d = mem(int(sys.argv[2], 16), int(sys.argv[3]))
        if len(sys.argv) > 4: open(sys.argv[4], 'wb').write(d)
        else: print(d.hex(' '))
    elif c == 'wait': print(wait(int(sys.argv[2], 16), int(sys.argv[3], 16), float(sys.argv[4]) if len(sys.argv) > 4 else 60))
    elif c == 'reu':
        if '--force' not in sys.argv and not guard():
            sys.exit('C64 busy (not idle at READY, not ours): not touching the REU')
        args = [a for a in sys.argv[2:] if a != '--force']
        reu(args[0], int(args[1], 16) if len(args) > 1 else 0)
    elif c == 'poke': print(poke(int(sys.argv[2], 16), bytes.fromhex(sys.argv[3])))
    elif c == 'info': print(http('GET', '/v1/info').decode())
    elif c == 'unz':
        d = zlib.decompress(base64.b64decode(open(sys.argv[2]).read())); open(sys.argv[3], 'wb').write(d)
        print(len(d), 'bytes')
