#!/usr/bin/env python3
"""定点修补 .github/workflows/build-gnome-image.yml。

只做三件事，全部基于行匹配，不做整文件重写：
  1. dconf update 之后插入：家目录属主修正 + 剔除 Android 切换入口
  2. g3 断言块里 dconf 00-caihong 之后插入：local 已编译、无切换入口
可重复运行（已打过直接跳过）。
"""
import io
import sys

P = '.github/workflows/build-gnome-image.yml'
A = 'sudo chroot "$R" $CH dconf update'
B = 'chk "dconf 00-caihong"'

INS_A = [
    '          # 家目录归属：.local/.local/share 常被以 root 创建，meld 等无法建配置目录',
    '          if [ -d "$R/home/ubuntu" ]; then',
    '            sudo chown -R 1000:1000 "$R/home/ubuntu" >>"$LOG" 2>&1 || note "chown /home/ubuntu 失败"',
    '          fi',
    '          # 剔除 Android 切换入口（caihong-boot 自带的 desktop）',
    '          if [ -e "$R/usr/share/applications/caihong-switch-to-android.desktop" ]; then',
    '            sudo rm -f "$R/usr/share/applications/caihong-switch-to-android.desktop"',
    '            note "已剔除 caihong-switch-to-android.desktop"',
    '          fi',
]

INS_B = [
    '            chk "dconf 数据库已编译"      "test -f $R/etc/dconf/db/local"',
    '            chk "无 Android 切换入口"    "! test -e $R/usr/share/applications/caihong-switch-to-android.desktop"',
]


def main():
    src = io.open(P, encoding='utf-8').read()
    if 'chown -R 1000:1000' in src:
        print('already patched, skip')
        return 0
    if A not in src:
        print('ERROR anchor A missing', file=sys.stderr)
        return 1
    if B not in src:
        print('ERROR anchor B missing', file=sys.stderr)
        return 1

    out, da, db = [], False, False
    for ln in src.split('\n'):
        out.append(ln)
        if not da and A in ln:
            out.extend(INS_A)
            da = True
        elif not db and B in ln:
            out.extend(INS_B)
            db = True

    io.open(P, 'w', encoding='utf-8', newline='\n').write('\n'.join(out))
    print('patched: A=%s B=%s' % (da, db))
    return 0


if __name__ == '__main__':
    sys.exit(main())
