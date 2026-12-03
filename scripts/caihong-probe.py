#!/usr/bin/env python3
# caihong-probe.py —— 一加平板 Pro（OPD2404 / caihong）引导链只读探针
# 只读，不写任何字节。用法: sudo python3 caihong-probe.py
import os, re, struct, sys
from pathlib import Path

def disks():
    out = {}
    for ue in Path('/sys/class/block').glob('sd*/uevent'):
        try: t = ue.read_text()
        except OSError: continue
        m = re.search(r'^PARTNAME=(.+)$', t, re.M)
        n = re.search(r'^DEVNAME=(.+)$', t, re.M)
        if m and n: out[m.group(1).strip()] = '/dev/' + n.group(1).strip()
    return out

def size_bytes(node):
    real = os.path.realpath(node)
    p = Path('/sys/class/block') / os.path.basename(real) / 'size'
    try: return int(p.read_text().strip()) * 512
    except OSError: return None

def gpt_attrs(disk, names):
    """从主/备两张 GPT 里读 boot_* 的属性字。"""
    res = {}
    try:
        f = open(disk, 'rb')
    except OSError:
        return {}
    try:
        blk = Path('/sys/class/block') / os.path.basename(os.path.realpath(disk)) / 'queue/logical_block_size'
        ssz = int(blk.read_text().strip())
    except OSError:
        f.seek(4096); ssz = 4096 if f.read(8) == b'EFI PART' else 512
    f.seek(ssz); h = f.read(92)
    if h[:8] != b'EFI PART':
        f.close(); return {}
    entlba, num, esz = struct.unpack('<QII', h[72:88])
    alt = struct.unpack('<Q', h[32:40])[0]
    f.seek(entlba * ssz); pents = f.read(num * esz)
    res['primary'] = {'ents': pents, 'n': num, 'z': esz}
    f.seek(alt * ssz); h2 = f.read(92)
    if h2[:8] == b'EFI PART':
        e2, n2, z2 = struct.unpack('<QII', h2[72:88])
        f.seek(e2 * ssz); res['backup'] = {'ents': f.read(n2 * z2), 'n': n2, 'z': z2}
    else:
        res['backup'] = None
    f.close()
    out = {}
    for name in names:
        out[name] = {}
        for tag in ('primary', 'backup'):
            g = res.get(tag)
            if not g: out[name][tag] = None; continue
            val = None
            for i in range(g['n']):
                e = g['ents'][i*g['z']:(i+1)*g['z']]
                if e[:16] == b'\0'*16: continue
                if e[56:128].decode('utf-16-le', 'ignore').rstrip('\0') == name:
                    val = struct.unpack('<Q', e[48:56])[0]; break
            out[name][tag] = val
    return out

def decode(a):
    if a is None: return 'n/a'
    d = {'priority': (a >> 48) & 3, 'active': (a >> 50) & 1, 'tries': (a >> 51) & 7,
         'successful': (a >> 54) & 1, 'unbootable': (a >> 55) & 1}
    return (f"0x{a:016x} priority={d['priority']} active={d['active']} tries={d['tries']} "
            f"successful={d['successful']} unbootable={d['unbootable']}")

def avb(node):
    sz = size_bytes(node)
    if not sz: return 'n/a'
    try:
        with open(node, 'rb') as f:
            f.seek(sz - 64); ft = f.read(64)
            if ft[:4] != b'AVBf':
                return 'NO footer（写进 boot 分区会被 ABL 拒绝）'
            vmaj, vmin = struct.unpack('<II', ft[4:12])
            orig, voff, vsz = struct.unpack('<QQQ', ft[12:36])
            f.seek(sz - voff); vh = f.read(24)
            alg = struct.unpack('<I', vh[20:24])[0] if vh[:4] == b'AVB0' else -1
            return f'footer v{vmaj}.{vmin} image={orig} vbmeta={vsz}B alg={alg}'
    except OSError as e:
        return f'读失败 {e}'

def boot_header(node):
    sz = size_bytes(node)
    if not sz: return 'n/a'
    try:
        with open(node, 'rb') as f:
            h = f.read(1660)
    except OSError as e:
        return f'读失败 {e}'
    if h[:8] != b'ANDROID!': return '不是 Android boot 镜像'
    page = struct.unpack('<I', h[36:40])[0]
    ver = struct.unpack('<I', h[40:44])[0]
    hv3 = struct.unpack('<I', h[28:32])[0]
    if page in (2048, 4096, 8192, 16384) and ver <= 2:
        ks, rs, ss = struct.unpack('<I', h[8:12])[0], struct.unpack('<I', h[16:20])[0], struct.unpack('<I', h[24:28])[0]
        name = h[48:64].rstrip(b'\0').decode('utf-8', 'ignore')
        cmd = h[64:576].split(b'\0')[0].decode('utf-8', 'ignore')
        return f'header v{ver} page={page} name="{name}" kernel={ks}B ramdisk={rs}B second={ss}B cmdline: {cmd[:120]}'
    return (f'header v{hv3} kernel={struct.unpack("<I", h[8:12])[0]}B '
            f'ramdisk={struct.unpack("<I", h[12:16])[0]}B header_size={struct.unpack("<I", h[20:24])[0]}')

def main():
    parts = disks()
    print(f'== 分区表 ==  共 {len(parts)} 个 PARTNAME')
    need = ['boot_a', 'boot_b', 'init_boot_a', 'init_boot_b',
            'vendor_boot_a', 'vendor_boot_b', 'vbmeta_a', 'vbmeta_b']
    miss = [n for n in need if n not in parts]
    if miss:
        print('  缺少:', ', '.join(miss), '（退回用 lsblk -o NAME,SIZE,PARTLABEL）')

    boot_a = parts.get('boot_a')
    if boot_a:
        disk = '/dev/' + os.path.basename(os.path.dirname(os.path.realpath(boot_a)))
        print(f'\n== 槽位（GPT 属性，只读）==  磁盘 {disk}')
        g = gpt_attrs(disk, ['boot_a', 'boot_b'])
        for n in ('boot_a', 'boot_b'):
            print(f"  {n:8s} primary {decode(g.get(n, {}).get('primary'))}")
            print(f"  {'':8s} backup  {decode(g.get(n, {}).get('backup'))}")

    print('\n== 启动镜像 ==')
    for n in ('boot_a', 'boot_b', 'init_boot_a', 'init_boot_b', 'vendor_boot_a', 'vendor_boot_b'):
        p = parts.get(n)
        if not p: continue
        print(f'  {n:14s} {p:16s} {size_bytes(p)}B  AVB: {avb(p)}')
        print(f'  {"":14s} {boot_header(p)}')

    print('\n== 内核 ==')
    print('  uname:', os.uname().release)

if __name__ == '__main__':
    sys.exit(main())
