#!/usr/bin/env python3
"""Render the DREAM STATE screen from a memory dump of $C000-$FFFF (VICE 'save', 2-byte header)
to a PNG:  render.py DUMP OUT.png [scale]"""
import sys, zlib, struct
PAL = [(0,0,0),(255,255,255),(136,57,50),(103,182,189),(139,63,150),(85,160,73),(64,49,141),(191,206,114),
       (139,84,41),(87,66,0),(184,105,98),(80,80,80),(120,120,120),(148,224,137),(120,105,196),(159,159,159)]
def render(d, scale=2, bg=0):
    base = 0xC000
    scr = d[0:1000]; col = d[0xD800-base:0xD800-base+1000]; chars = d[0xE000-base:0xE800-base]
    W, H = 320, 200
    rows = []
    for y in range(H):
        line = bytearray()
        for x in range(W):
            i = (y // 8) * 40 + x // 8
            c = scr[i]; bit = chars[c * 8 + y % 8] >> (7 - x % 8) & 1
            line += bytes(PAL[col[i] & 15] if bit else PAL[bg]) * scale
        for _ in range(scale): rows.append(b'\0' + bytes(line))
    def chunk(t, b): return struct.pack('>I', len(b)) + t + b + struct.pack('>I', zlib.crc32(t + b))
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', W * scale, H * scale, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(b''.join(rows))) + chunk(b'IEND', b''))
if __name__ == '__main__':
    d = open(sys.argv[1], 'rb').read()[2:]
    open(sys.argv[2], 'wb').write(render(d, int(sys.argv[3]) if len(sys.argv) > 3 else 2))
