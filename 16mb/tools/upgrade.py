#!/usr/bin/env python3
"""Bring a running C64 Ultimate up to a new version of DREAM STATE without losing the diary: only the parts of
the REU image that changed are written into the REU over the network, the diary ($008000-$01bfff) is left
alone, and the new program is started.

    python3 16mb/tools/upgrade.py ADDRESS OLD.reu NEW.reu [NEW.prg] [--dry-run]

  ADDRESS  the network address of the Ultimate (its web interface and its "Ultimate DMA service" must be on:
           menu F2, Network services)
  OLD.reu  the REU image that is in the REU now (the one you loaded from the menu)
  NEW.reu  the new REU image
  NEW.prg  the new program: sent and started at the end (without it: start it yourself from the menu)
  --dry-run  only say what would be written

It compares the two images in blocks of 4 KB and writes every block that differs, except the diary, through the
DMA service (TCP port 64, command $ff07: write into the REU). A new version whose REU image is the same as the old
one writes nothing. Stop the program first (reset the C64), so that it does not write into the REU meanwhile."""
import sys, socket, struct, urllib.request

BLOCK = 0x1000
DIARY = (0x008000, 0x01C000)          # the diary facts, lines and dreams: never written
CHUNK = 0xF000                        # at most this much per DMA command (the length field is 16 bits)

def changed(old, new):
    """(address, bytes) of the runs of blocks that differ, outside the diary"""
    runs = []; a = None
    for o in range(0, len(new), BLOCK):
        diff = old[o:o + BLOCK] != new[o:o + BLOCK] and not (DIARY[0] <= o < DIARY[1])
        if diff and a is None: a = o
        if not diff and a is not None: runs.append((a, new[a:o])); a = None
    if a is not None: runs.append((a, new[a:]))
    return runs

def write_reu(host, runs):
    with socket.create_connection((host, 64), timeout=20) as s:
        for a, data in runs:
            for k in range(0, len(data), CHUNK):
                p = (a + k).to_bytes(3, 'little') + data[k:k + CHUNK]
                s.sendall(struct.pack('<HH', 0xFF07, len(p)) + p)
            print(f'  ${a:06x}-${a + len(data) - 1:06x}  {len(data) // 1024} KB')

def run_prg(host, prg):
    r = urllib.request.Request(f'http://{host}/v1/runners:run_prg', data=prg, method='POST',
                               headers={'Content-Type': 'application/octet-stream'})
    with urllib.request.urlopen(r, timeout=20) as f: return f.status

def main(a):
    dry = '--dry-run' in a; a = [x for x in a if x != '--dry-run']
    if len(a) not in (3, 4): sys.exit(__doc__)
    host, old, new = a[0], open(a[1], 'rb').read(), open(a[2], 'rb').read()
    assert len(old) == len(new) == 1 << 24, 'both REU images must be 16 MB'
    assert new[:8] == b'DRMST16M', 'NEW.reu is no DREAM STATE image'
    runs = changed(old, new); total = sum(len(d) for _, d in runs)
    print(f'{len(runs)} changed parts, {total / (1 << 20):.1f} MB to write (the diary stays)')
    if dry:
        for a_, d in runs: print(f'  ${a_:06x}-${a_ + len(d) - 1:06x}  {len(d) // 1024} KB')
        return
    if runs: write_reu(host, runs)
    if len(a) == 4: print('program started' if run_prg(host, open(a[3], 'rb').read()) == 200 else 'could not start the program')

if __name__ == '__main__': main(sys.argv[1:])
