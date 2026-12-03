#!/usr/bin/env python3
# repack_boot.py —— 以“已知能启动”的 boot 镜像为模板，只替换内核（可选 dtb）
#   python3 repack_boot.py --template boot_b.img --kernel Image --dtb caihong.dtb --out boot-test.img
# 默认丢掉模板尾部的填充/AVB footer，产出干净未签名镜像（给 fastboot boot 用）
import argparse, struct, sys

def align(x, p): return (x + p - 1) // p * p

class Img:
    def __init__(self, data):
        if data[:8] != b'ANDROID!':
            raise SystemExit('模板不是 Android boot 镜像')
        self.d = data
        self.page = struct.unpack('<I', data[36:40])[0]
        self.version = struct.unpack('<I', data[40:44])[0]
        if self.version <= 2:
            if self.page not in (2048, 4096, 8192, 16384):
                raise SystemExit(f'page_size 异常: {self.page}')
            self.ks = struct.unpack('<I', data[8:12])[0]
            self.rs = struct.unpack('<I', data[16:20])[0]
            self.ss = struct.unpack('<I', data[24:28])[0]
            self.ds = struct.unpack('<I', data[1632:1636])[0] if self.version == 2 else 0
        else:
            self.ks = struct.unpack('<I', data[8:12])[0]
            self.rs = struct.unpack('<I', data[12:16])[0]
            self.ss = self.ds = 0
            self.page = 4096

    def slices(self):
        p, off, out = self.page, self.page, {}
        for name, size in (('kernel', self.ks), ('ramdisk', self.rs),
                           ('second', self.ss), ('dtb', self.ds)):
            out[name] = self.d[off:off + size]
            off += align(size, p)
        out['tail'] = self.d[off:]
        return out

    def build(self, kernel, ramdisk=None, dtb=None, keep_tail=False):
        p = self.page
        head = bytearray(self.d[:p])
        s = self.slices()
        rd = ramdisk if ramdisk is not None else s['ramdisk']
        dt = dtb if dtb is not None else s['dtb']
        if self.version <= 2:
            struct.pack_into('<I', head, 8, len(kernel))
            struct.pack_into('<I', head, 16, len(rd))
            struct.pack_into('<I', head, 24, len(s['second']))
            if self.version == 2:
                struct.pack_into('<I', head, 1632, len(dt))
        else:
            struct.pack_into('<I', head, 8, len(kernel))
            struct.pack_into('<I', head, 12, len(rd))
        out = bytearray(head)
        for blob in (kernel, rd, s['second'], dt):
            out += blob + bytes(align(len(blob), p) - len(blob))
        if keep_tail:
            out += s['tail']
        return bytes(out)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--template', required=True)
    ap.add_argument('--kernel', required=True)
    ap.add_argument('--ramdisk')
    ap.add_argument('--dtb')
    ap.add_argument('--out', required=True)
    ap.add_argument('--keep-tail', action='store_true')
    a = ap.parse_args()

    img = Img(open(a.template, 'rb').read())
    k = open(a.kernel, 'rb').read()
    rd = open(a.ramdisk, 'rb').read() if a.ramdisk else None
    dt = open(a.dtb, 'rb').read() if a.dtb else None

    print(f'模板: v{img.version} page={img.page} kernel={img.ks}B ({img.ks/1048576:.1f}MiB) '
          f'ramdisk={img.rs}B dtb={img.ds}B')
    if img.version == 2 and img.ds == 0 and dt is None:
        print('提示: 模板 dtb 段为 0，ABL 可能吃的是串在 kernel 尾部的 dtb；'
              '此时应把 dtb 拼到 Image 后面再打包')
    if img.version >= 3 and dt is not None:
        print('提示: v3/v4 的 dtb 在 vendor_boot 里，已忽略 --dtb')

    out = img.build(k, rd, dt, a.keep_tail)
    open(a.out, 'wb').write(out)
    chk = Img(open(a.out, 'rb').read())
    print(f'输出: {a.out} {len(out)}B kernel={chk.ks}B ramdisk={chk.rs}B dtb={chk.ds}B')
    print(f'分区余量: 192MiB - {len(out)/1048576:.1f}MiB = {(201326592-len(out))/1048576:.1f}MiB')

if __name__ == '__main__':
    sys.exit(main())
