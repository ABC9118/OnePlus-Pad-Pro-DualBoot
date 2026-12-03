#!/usr/bin/env python3
# caihong-probe.py v2 —— 一加平板 Pro（OPD2404 / caihong）引导链只读探针
#   sudo python3 caihong-probe.py                 # 扫全机
#   python3 caihong-probe.py --boot boot_b.img    # 只看一个本地镜像（不需要 root）
import os, re, struct, sys
from pathlib import Path

SECTOR = 512
ALIGN = 4096

def read_at(path, off, n):
    """对齐读：从 off 向下对齐到 4K，再切出需要的字节。"""
    base = (off // ALIGN) * ALIGN
    fd = os.open(path, os.O_RDONLY)
    try:
        buf = os.pread(fd, n + (off - base), base)
    finally:
        os.close(fd)
    return buf[off - base: off - base + n]

def parts_map():
    out = {}
    for ue in Path('/sys/class/block').glob('sd*/uevent'):
        try: t = ue.read_text()
        except OSError: continue
        n = re.search(r'^DEVNAME=(.+)$', t, re.M)
        p = re.search(r'^PARTNAME=(.+)$', t, re.M)
        if n and p:
            out[p.group(1).strip()] = '/dev/' + n.group(1).strip()
    return out

def disk_of(node):
    name = os.path.basename(os.path.realpath(node))
    m = re.match(r'^(.*?)(\d+)$', name)
    return '/dev/' + (m.group(1) if m else name)

def size_of(path):
    try:
        if path.startswith('/dev/'):
            p = Path('/sys/class/block') / os.path.basename(path) / 'size'
            return int(p.read_text().strip()) * SECTOR
        return os.path.getsize(path)
    except OSError:
        return None

def decode_attr(a):
    if a is None: return 'n/a'
    return (f"0x{a:016x} priority={(a>>48)&3} active={(a>>50)&1} tries={(a>>51)&7} "
            f"successful={(a>>54)&1} unbootable={(a>>55)&1}")

def gpt_attrs(disk, names):
    h = read_at(disk, ALIGN, 92)
    if h[:8] != b'EFI PART': h = read_at(disk, SECTOR, 92)
    if h[:8] != b'EFI PART': return {}
    entlba, num, esz = struct.unpack('<QII', h[72:88])
    alt = struct.unpack('<Q', h[32:40])[0]
    tabs = {'primary': (entlba, num, esz)}
    h2 = read_at(disk, alt * ALIGN, 92)
    if h2[:8] == b'EFI PART':
        e2, n2, z2 = struct.unpack('<QII', h2[72:88])
        tabs['backup'] = (e2, n2, z2)
    res = {}
    for name in names:
        res[name] = {}
        for tag, (lba, n, z) in tabs.items():
            raw = read_at(disk, lba * ALIGN, n * z)
            val = None
            for i in range(n):
                e = raw[i*z:(i+1)*z]
                if e[:16] == b'\0'*16: continue
                if e[56:128].decode('utf-16-le', 'ignore').rstrip('\0') == name:
                    val = struct.unpack('<Q', e[48:56])[0]; break
            res[name][tag] = val
    return res

def avb_tail(path):
    sz = size_of(path)
    if not sz: return 'n/a'
    tail = read_at(path, sz - ALIGN, ALIGN)
    i = tail.rfind(b'AVBf')
    if i < 0:
        return 'NO footer（无签名，可 fastboot boot，不可 flash 进 boot 分区）'
    ft = tail[i:i+64]
    vmaj, vmin = struct.unpack('<II', ft[4:12])
    orig, voff, vsz = struct.unpack('<QQQ', ft[12:36])
    vh = read_at(path, sz - voff, 256) if voff < sz else b''
    alg = struct.unpack('<I', vh[20:24])[0] if vh[:4] == b'AVB0' else -1
    names = {0: 'NONE', 1: 'SHA256_RSA2048', 2: 'SHA256_RSA4096', 3: 'SHA256_RSA8192',
             4: 'SHA512_RSA2048', 5: 'SHA512_RSA4096', 6: 'SHA512_RSA8192'}
    return (f'footer v{vmaj}.{vmin} 原镜像={orig}B vbmeta={vsz}B alg={names.get(alg, alg)}({alg})')

def vbmeta_info(path):
    sz = size_of(path)
    head = read_at(path, 0, 256)
    if head[:4] != b'AVB0':
        return f'{sz}B 不是 AVB0 镜像（前 8 字节 {head[:8].hex()}）'
    vmaj, vmin = struct.unpack('<II', head[4:12])
    auth, aux = struct.unpack('<QQ', head[12:28])
    alg = struct.unpack('<I', head[28:32])[0]
    names = {0: 'NONE', 1: 'SHA256_RSA2048', 2: 'SHA256_RSA4096', 3: 'SHA256_RSA8192',
             4: 'SHA512_RSA2048', 5: 'SHA512_RSA4096', 6: 'SHA512_RSA8192'}
    return f'{sz}B AVB0 v{vmaj}.{vmin} auth={auth}B aux={aux}B alg={names.get(alg, alg)}'

def boot_header(path):
    h = read_at(path, 0, 1660)
    if h[:8] != b'ANDROID!': return '不是 Android boot 镜像'
    page = struct.unpack('<I', h[36:40])[0]
    ver = struct.unpack('<I', h[40:44])[0]
    if ver in (0, 1, 2) and page in (2048, 4096, 8192, 16384):
        ks, rs, ss = (struct.unpack('<I', h[o:o+4])[0] for o in (8, 16, 24))
        ds = struct.unpack('<I', h[1632:1636])[0] if ver == 2 else 0
        name = h[48:64].rstrip(b'\0').decode('utf-8', 'ignore')
        cmd = h[64:576].split(b'\0')[0].decode('utf-8', 'ignore')
        lines = [f'header v{ver} page={page} name="{name}"',
                 f'    kernel={ks}B ({ks/1048576:.1f}MiB) ramdisk={rs}B second={ss}B dtb={ds}B']
        if ver == 2 and ds == 0:
            lines.append('    dtb=0 → 模板里没有独立 dtb，dtb 可能串在 kernel 尾部，打包时不要加 --dtb')
        if cmd:
            lines.append(f'    cmdline: {cmd[:200]}')
        return '\n'.join(lines)
    hv = struct.unpack('<I', h[28:32])[0]
    hs = struct.unpack('<I', h[20:24])[0]
    ks = struct.unpack('<I', h[8:12])[0]
    rs = struct.unpack('<I', h[12:16])[0]
    return (f'header v{hv} header_size={hs} kernel={ks}B ({ks/1048576:.1f}MiB) ramdisk={rs}B\n'
            f'    v3/v4 布局：dtb 和 cmdline 在 vendor_boot 里，不要用 --dtb 重打包')

def main():
    args = sys.argv[1:]
    one = None
    if '--boot' in args:
        one = args[args.index('--boot') + 1]
    if one:
        print(f'== {one} ==  {size_of(one)}B')
        print(' ', boot_header(one).replace('\n', '\n  '))
        print('  AVB:', avb_tail(one))
        return 0

    p = parts_map()
    print(f'== 分区表 ==  PARTNAME {len(p)} 项')
    boot_b = p.get('boot_b')
    if boot_b:
        disk = disk_of(boot_b)
        print(f'\n== 槽位（GPT 属性，只读）==  {disk}')
        g = gpt_attrs(disk, ['boot_a', 'boot_b'])
        for n in ('boot_a', 'boot_b'):
            d = g.get(n, {})
            print(f'  {n:7s} primary {decode_attr(d.get("primary"))}')
            print(f'  {"":7s} backup  {decode_attr(d.get("backup"))}')

    print('\n== 启动镜像 ==')
    for n in ('boot_a', 'boot_b', 'init_boot_a', 'init_boot_b'):
        path = p.get(n)
        if not path: continue
        print(f'  {n:13s} {path}')
        print('   ', boot_header(path).replace('\n', '\n    '))
        print(f'    AVB: {avb_tail(path)}')

    print('\n== vbmeta ==')
    for n in ('vbmeta_a', 'vbmeta_b'):
        if p.get(n): print(f'  {n}: {vbmeta_info(p[n])}')

    print('\n== 内核 ==')
    print('  uname:', os.uname().release)
    try:
        print('  cmdline:', Path('/proc/cmdline').read_text().strip()[:300])
    except OSError:
        pass
    return 0

if __name__ == '__main__':
    sys.exit(main())
