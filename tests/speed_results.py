import sys
d=open(sys.argv[1],'rb').read()
if len(d)==258: d=d[2:]
names=[('cpu loop',281600+100*6),('reu->c64 512K',524288),('c64->reu 512K',524288),('1024x512B dma',524288),('mac unrolled',25600),('mac loop',25600),('ptbuild x100',12700),('io read loop',25600),('cpu (d031 b7)',281600+600),('mac unr (b7)',25600),('reu->c64 (b7)',524288),('cpu blanked',281600+600)]
for i,(n,k) in enumerate(names):
  ta=d[i*4]|d[i*4+1]<<8; tb=d[i*4+2]|d[i*4+3]<<8; us=(0xffff-tb)*65536+(0xffff-ta)
  extra=''
  if 'dma' in n or 'reu' in n: extra=f'{k/us:8.3f} MB/s'
  elif 'cpu' in n: extra=f'{k/us:8.2f} eff MHz'
  else: extra=f'{us/k:8.3f} us/item'
  print(f'{n:16} {us:9d} us  {extra}')
print('done',hex(d[0xff]),'slots',d[0xf0])
