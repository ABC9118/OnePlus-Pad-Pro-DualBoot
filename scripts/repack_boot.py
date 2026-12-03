#!/usr/bin/env python3
# repack_boot.py —— 用「已知能启动」的 boot 镜像做模板，只替换内核（和可选的 dtb）
# python3 repack_boot.py --template boot_b.img --kernel Image --dtb caihong.dtb --out boot-new.img
import argparse, struct, sys

def align(x, p): return (x + p - 1) // p * p

class Img:
    def __init__(self, data):
        if data[:8] != b'ANDROID!': raise SystemExit('模板不是 Android boot 镜像')
        self.d = data
        self.page = struct.unpack('<I', data[36:40])[0]
        v0 = struct.unpack('<I', data[40:44])[0]
        v3 = struct.unpack('<I', data[28:32])[0]
        self.version = v0 if self.page in (2048, 4096, 8192, 16384) and v0 <= 2 else v3
        if self.version <= 2:
            self.ks = struct.unpack('<I', data[8:12])[0]
            self.rs = struct.unpack('<I', data[16:20])[0]
            self.ss = struct.unpack('<I', data[24:28])[0]
            self.ds = struct.unpack('<I', data[1632:1636])[0] if self.version == 2 else 0
        else:
            self.ks = struct.unpack('<I', data[8:12])[0]
            self.rs = struct.unpack('<I', data[12:16])[0]
            self.ss = 0; self.ds = 0; self.page = 4096

    def slices(self):
        p, off, out = self.page, self.page, {}
        for name, size in (('kernel', self.ks), ('ramdisk', self.rs), ('second', self.ss), ('dtb', self.ds)):
            out[name] = self.d[off:off + size]; off += align(size, p)
        out['tail'] = self.d[off:]
        return out

    def build(self, kernel, ramdisk=None, dtb=None):
        p = self.page
        head = bytearray(self.d[:p])
        parts = self.slices()
        rd = ramdisk if ramdisk is not None else parts['ramdisk']
        dt = dtb if dtb is not None else parts['dtb']
        if self.version <= 2:
            struct.pack_into('<I', head, 8, len(kernel))
            struct.pack_into('<I', head, 16, len(rd))
            struct.pack_into('<I', head, 24, len(parts['second']))
            if self.version == 2: struct.pack_into('<I', head, 1632, len(dt))
        else:
            struct.pack_into('<I', head, 8, len(kernel))
            struct.pack_into('<I', head, 12, len(rd))
        out = bytearray(head)
        for blob in (kernel, rd, parts['second'], dt):
            out += blob + bytes(align(len(blob), p) - len(blob))
        out += parts['tail']
        return bytes(out)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--template', required=True)
    ap.add_argument('--kernel', required=True)
    ap.add_argument('--ramdisk')
    ap.add_argument('--dtb')
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    img = Img(open(a.template, 'rb').read())
    k = open(a.kernel, 'rb').read()
    rd = open(a.ramdisk, 'rb').read() if a.ramdisk else None
    dt = open(a.dtb, 'rb').read() if a.dtb else None
    print(f'模板: header v{img.version} page={img.page} kernel={img.ks}B ramdisk={img.rs}B dtb={img.ds}B')
    out = img.build(k, rd, dt)
    open(a.out, 'wb').write(out)
    chk = Img(open(a.out, 'rb').read())
    print(f'输出: {a.out} {len(out)}B  kernel={chk.ks}B ramdisk={chk.rs}B dtb={chk.ds}B')

if __name__ == '__main__':
    sys.exit(main())
