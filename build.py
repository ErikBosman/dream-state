#!/usr/bin/env python3
"""Build DREAM STATE:  python3 build.py [--bump]

  dist/dream-state.d81    the disk (1581): boot loader + REU image
  dist/dream-state.reu    the REU image: int8 network + main program
  build/main.prg          the main program alone (needs dream-state.reu in the REU)

--bump counts the last part of the version number up first. Needs 64tass (in the PATH, in tools/,
or named by the environment variable TASS) and Python 3, nothing else."""
import sys, os, subprocess, shutil, re
ROOT = os.path.dirname(os.path.abspath(__file__)); os.chdir(ROOT)
sys.path.insert(0, 'tools')
import mkassets, mkdisk

def tass(src, out, *opts):
    exe = os.environ.get('TASS') or ('tools/64tass' if os.path.exists('tools/64tass') else shutil.which('64tass'))
    if not exe: sys.exit('64tass not found: install it (https://tass64.sourceforge.net) or set TASS')
    subprocess.run([exe, '-q', '-C', '--long-branch', *opts, '-I', 'build', '-I', 'build/assets', '-I', 'model', '-I', 'src',
                    '-o', out, '-l', out[:-4] + '.lbl', src], check=True)
    return open(out, 'rb').read()

def labels(prg):
    return {m[1]: int(m[2], 16) for m in re.finditer(r'^(\w+)\s*=\s*\$([0-9a-f]+)$', open(prg[:-4] + '.lbl').read(), re.M)}

def version(bump=False):
    v = open('VERSION').read().strip()
    if bump:
        a = v.split('.'); a[-1] = str(int(a[-1]) + 1); v = '.'.join(a); open('VERSION', 'w').write(v + '\n')
    open('build/version.inc', 'w').write(f'VERSION = "{v}"\n')
    return v

def main(args):
    os.makedirs('build/assets', exist_ok=True); os.makedirs('dist', exist_ok=True)
    v = version('--bump' in args)
    mkassets.write('build/assets')
    prg = tass('src/main.asm', 'build/main.prg')
    reu, consts = mkdisk.pack_reu(open('model/model.reu', 'rb').read(), prg)
    consts['MAIN_START'] = labels('build/main.prg')['start']
    open('build/disk.inc', 'w').write(''.join(f'{k} = {n}\n' for k, n in consts.items()))
    boot = tass('src/boot.asm', 'build/boot.prg')
    d81 = mkdisk.make_d81(boot, reu, v)
    assert mkdisk.read_file(d81, 'DREAM.REU') == reu and mkdisk.read_file(d81, 'DREAM STATE') == boot
    open('dist/dream-state.reu', 'wb').write(reu); open('dist/dream-state.d81', 'wb').write(d81)
    print(f'DREAM STATE {v}: main {len(prg)} bytes, boot {len(boot)}, REU image {len(reu)} ({consts["IMG_BLOCKS"]} blocks), '
          f'checksum ${consts["IMG_SUM"]:04x}')

if __name__ == '__main__': main(sys.argv[1:])
