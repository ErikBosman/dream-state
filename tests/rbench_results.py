"""Reads the results of rbench.asm:  python3 tests/rbench_results.py dump.bin
dump.bin holds C64 memory from $0340 (at least 16 bytes), or all 64 KB (with or without the 2 load-address bytes).
On an Ultimate 64:  curl "http://<address>/v1/machine:readmem?address=0340&length=16" -o dump.bin"""
import sys
d = open(sys.argv[1], 'rb').read()
if len(d) in (65536, 65538): d = d[len(d) - 65536 + 0x340:]
PHI2 = 985248                                   # PAL: the CIA timers count at the 1 MHz bus clock
tests = [('CPU loop', 5267599, 'MHz'), ('REU -> C64, 64 x 32 KB', 1 << 21, 'MB/s'),
         ('REU -> C64, 8192 x 256 B', 1 << 21, 'MB/s'), ('writes to RAM, 10 cycles each', 262144, 'us')]
for i, (name, n, unit) in enumerate(tests):
    ta = d[i * 4] | d[i * 4 + 1] << 8; tb = d[i * 4 + 2] | d[i * 4 + 3] << 8
    us = ((0xffff - tb) * 65536 + (0xffff - ta)) / PHI2 * 1e6
    if unit == 'us': print(f'{name:30} {us / 1e3:9.1f} ms  {us / n:7.3f} us per write')
    elif i == 2: print(f'{name:30} {us / 1e3:9.1f} ms  {n / us:7.3f} MB/s, {us / 8192:.2f} us per row')
    else: print(f'{name:30} {us / 1e3:9.1f} ms  {n / us:7.3f} {unit}')
