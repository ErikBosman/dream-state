#!/usr/bin/env python3
"""Disk and REU image writer for DREAM STATE (used by build.py).

REU image = the model image of mkdata.py + the main program (page aligned, behind the model).
D81 = standard Commodore 1581 image: the boot program first, then DREAM.REU as one sequential run."""

def checksum(img):
    """the one in boot.asm: per page an 8-bit sum with end-around carry, over the pages a 16-bit rotate and add"""
    assert len(img) % 256 == 0
    total = 0
    for p in range(0, len(img), 256):
        s = c = 0
        for b in img[p:p + 256]:
            t = s + b + c; s, c = t & 255, t >> 8
        s = (s + c) & 255
        total = (((total << 1) & 0xFFFF) + (total >> 15) + s) & 0xFFFF
    return total

def pack_reu(model, main_prg):
    """-> (image, constants for disk.inc)"""
    assert len(model) % 256 == 0 and main_prg[:2] == b'\x01\x08'
    code = main_prg[2:]
    img = bytearray(model) + code + bytes(-len(code) % 256)
    consts = dict(IMG_PAGES=len(img) // 256, IMG_SUM=checksum(img), IMG_BLOCKS=(len(img) + 253) // 254,
                  MAIN_PAGE=len(model) // 256, MAIN_LEN=len(code))
    return bytes(img), consts

TRACKS, SECTORS, DIRT = 80, 40, 40

def petscii(s): return s.upper().encode('ascii')
def pad(s, n): return petscii(s)[:n].ljust(n, b'\xa0')

class D81:
    def __init__(self, name, ident):
        self.d = bytearray(TRACKS * SECTORS * 256)
        self.used = {(DIRT, s) for s in range(4)}
        self.entries = []; self.name = name; self.ident = ident
    def put(self, t, s, data): o = ((t - 1) * SECTORS + s) * 256; self.d[o:o + len(data)] = data
    def add(self, name, typ, data, order):
        """order: iterable of free (track, sector) to use, one after the other"""
        chunks = [data[i:i + 254] for i in range(0, len(data), 254)]
        places = []
        for ts in order:
            if ts not in self.used: places.append(ts)
            if len(places) == len(chunks): break
        assert len(places) == len(chunks), 'disk full'
        for i, (ts, c) in enumerate(zip(places, chunks)):
            self.used.add(ts)
            link = places[i + 1] if i + 1 < len(places) else (0, len(c) + 1)
            self.put(*ts, bytes(link) + c)
        self.entries.append((typ, places[0], name, len(chunks)))
    def label(self, text): self.entries.append((0x80, (0, 0), text, 0))     # a DEL entry as decoration
    def image(self):
        ndir = (len(self.entries) + 7) // 8
        for s in range(4, 3 + ndir): self.used.add((DIRT, s))
        hdr = bytearray(256)
        hdr[0:4] = bytes([DIRT, 3, 0x44, 0]); hdr[4:20] = pad(self.name, 16)
        hdr[20:29] = b'\xa0\xa0' + pad(self.ident, 2) + b'\xa0' + b'3D' + b'\xa0\xa0'
        self.put(DIRT, 0, hdr)
        for half in (0, 1):
            b = bytearray(256)
            b[0:8] = (bytes([DIRT, 2]) if half == 0 else bytes([0, 255])) + b'\x44\xbb' + pad(self.ident, 2) + b'\xc0\x00'
            for i in range(40):
                t = half * 40 + i + 1; free = [(t, s) not in self.used for s in range(SECTORS)]
                b[16 + 6 * i] = sum(free)
                for s in range(SECTORS):
                    if free[s]: b[17 + 6 * i + s // 8] |= 1 << (s % 8)
            self.put(DIRT, 1 + half, b)
        for k in range(ndir):
            sec = bytearray(256)
            sec[0:2] = bytes([DIRT, 4 + k]) if k + 1 < ndir else b'\x00\xff'
            for j, (typ, ts, name, blocks) in enumerate(self.entries[8 * k:8 * k + 8]):
                e = 32 * j
                sec[e + 2] = typ; sec[e + 3], sec[e + 4] = ts
                sec[e + 5:e + 21] = pad(name, 16); sec[e + 30] = blocks & 255; sec[e + 31] = blocks >> 8
            self.put(DIRT, 3 + k, sec)
        return bytes(self.d)

def make_d81(boot, reu, version):
    disk = D81('DREAM STATE', 'AI')
    tracks = lambda r: ((t, s) for t in r if t != DIRT for s in range(SECTORS))
    disk.add('DREAM STATE', 0x82, boot, tracks(range(80, 77, -1)))
    disk.label('----------------')
    disk.label(' CREATED BY AI  ')
    disk.label(' ' + version)
    disk.label('----------------')
    disk.add('DREAM.REU', 0x81, reu, tracks(range(1, 81)))
    return disk.image()

def read_file(img, name):
    """read a file back through directory and links (used to check what was written)"""
    sec = lambda t, s: img[((t - 1) * SECTORS + s) * 256:][:256]
    t, s = DIRT, 3
    while t:
        d = sec(t, s)
        for e in range(0, 256, 32):
            if d[e + 2] & 7 in (1, 2) and d[e + 5:e + 21] == pad(name, 16):
                out = b''; ft, fs = d[e + 3], d[e + 4]
                while ft:
                    b = sec(ft, fs); ft, fs = b[0], b[1]
                    out += b[2:] if ft else b[2:fs + 1]
                return out
        t, s = d[0], d[1]
    raise KeyError(name)
