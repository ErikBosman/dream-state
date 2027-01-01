import sys
d=open(sys.argv[1],'rb').read()
if len(d)==258: d=d[2:]
T=[('row kernel 25600 MAC',25600),('abs write loop',25600),('zp write loop',25600),('1 write+16 nop',25600),('1 write+48 nop',25600),('48 nop only',25600),('write $e000 (rom in)',25600),('I/O write',25600),('pha loop',25600),('reu->c64 fixed adr',524288),('reu->c64 under rom',524288),('row kernel $01=35',25600)]
for i,(n,k) in enumerate(T):
  ta=d[i*4]|d[i*4+1]<<8; tb=d[i*4+2]|d[i*4+3]<<8; us=(0xffff-tb)*65536+(0xffff-ta)
  x=f'{k/us:7.3f} MB/s' if 'reu' in n else f'{us/k*1000:8.1f} ns/item'
  print(f'{n:22} {us:8d} us {x}')
