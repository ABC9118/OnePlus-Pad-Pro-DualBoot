#!/usr/bin/env python3
"""把 scripts/p26/build_rootfs.sh（26.04 断言式改写的产物）改成 dpkg 装配版的 scripts/build_rootfs.sh

用法： python3 tools/make_build_rootfs.py

改的是什么（每处都带断言，源文件一变动就报错，不会静默产出残缺脚本）：
  1. 去掉挂载 Arch 参考镜像那一段（不再需要参照系统）
  2. 「内核模块 / 固件 rsync + 平台资源 tar + 各种 cp」整段 -> dpkg -i dist/caihong-*.deb
  3. 「相机 BPS blob + libcamera tar + VA-API tar」整段 -> 包已提供，只留 ldconfig
  4. 手电筒 GUI 二进制 -> caihong-tools-qt 包提供
  5. systemctl enable 容忍个别单元缺失

为什么不直接手改那一千行：改法是机械替换，写成生成器以后再来一次（P3 加 caihong-gnome）
只需改这里的锚点，不必重新 diff 整份脚本。
"""
import pathlib
import sys

SRC = pathlib.Path("scripts/p26/build_rootfs.sh")
DST = pathlib.Path("scripts/build_rootfs.sh")


def cut(text: str, start: str, end: str, new: str) -> str:
    i = text.find(start)
    if i < 0:
        raise SystemExit(f"[make_build_rootfs] 找不到起点: {start.splitlines()[0][:60]!r}")
    j = text.find(end, i)
    if j < 0:
        raise SystemExit(f"[make_build_rootfs] 找不到终点: {end.splitlines()[0][:60]!r}")
    return text[:i] + new + text[j:]


def drop(text: str, block: str) -> str:
    if block not in text:
        raise SystemExit(f"[make_build_rootfs] 找不到要删的块: {block.splitlines()[0][:60]!r}")
    return text.replace(block, "", 1)


def main() -> int:
    if not SRC.is_file():
        print(f"ERROR: 缺 {SRC}，先跑 p1-land-2604", file=sys.stderr)
        return 2
    t = SRC.read_text(encoding="utf-8")

    # 1) 不再挂载 Arch 参考镜像
    t = drop(t, '''# 1. Mount working Arch Linux reference image read-only
if ! mountpoint -q "$ARCH_MNT"; then
    mount -o loop,ro "$ARCH_RAW" "$ARCH_MNT"
fi
''')
    for var in (
        'MODULES_PKG="${MODULES_PKG:-$WORKSPACE/deploy/boot/linux-caihong-modules.pkg.tar.zst}"\n',
        'PLATFORM_TAR="${PLATFORM_TAR:-$WORKSPACE/deploy/boot/caihong-platform-assets.tar.zst}"\n',
        'ARCH_RAW="${ARCH_RAW:-/var/cache/arch.raw.img}"\n',
        'ARCH_MNT="/var/cache/arch_mnt"\n',
    ):
        t = drop(t, var)
    t = t.replace('mkdir -p "$OUT_DIR" "$ARCH_MNT" "$ROOTFS" "$IMG_MNT"',
                  'mkdir -p "$OUT_DIR" "$ROOTFS" "$IMG_MNT"')

    # 2) 平台层：手拷 -> 装包
    stage3 = '''# [3/10] 平台层：内核模块、固件、传感器、相机、VA-API 全部由 deb 提供。
# 以前从 Arch 参考镜像 rsync 手拷那段在这里，现在只剩「装包」一件事。
DEB_DIR="${DEB_DIR:-$WORKSPACE/dist}"
shopt -s nullglob
DEBS=("$DEB_DIR"/caihong-*.deb)
shopt -u nullglob
[ "${#DEBS[@]}" -gt 0 ] || { echo "[FATAL] $DEB_DIR 下没有 caihong-*.deb，先跑 p1-debs"; exit 1; }
echo "[3/10] 安装平台包（${#DEBS[@]} 个）：$(for d in "${DEBS[@]}"; do dpkg-deb -f "$d" Package; done | sort | tr '\\n' ' ')"
install -d -m 0755 "$ROOTFS/tmp/caihong-debs"
cp -f "${DEBS[@]}" "$ROOTFS/tmp/caihong-debs/"
# 元包把桌面侧依赖交给 apt；dpkg 一次性解不通是正常的，后面 -f install 补齐
chroot "$ROOTFS" /bin/sh -c 'dpkg -i /tmp/caihong-debs/*.deb' || true
chroot "$ROOTFS" apt-get -f install -y --no-install-recommends || { echo "[FATAL] 依赖补齐失败"; exit 1; }
rm -rf "$ROOTFS/tmp/caihong-debs"
for p in caihong-platform caihong-kernel caihong-sensors caihong-libcamera caihong-vaapi caihong-tools-qt caihong-im caihong-audio; do
    chroot "$ROOTFS" dpkg -s "$p" >/dev/null 2>&1 || { echo "[FATAL] $p 没有装上"; exit 1; }
done
'''
    t = cut(t,
            'if [ ! -d "$ROOTFS/usr/lib/modules/7.3.0-g77f2f22ff4f9" ]',
            '# Ensure dynamic linker finds /usr/local/lib/caihong-ssc and /usr/local/lib',
            '# Remove GNOME-only display-input helper as package-archlinuxarm-rootfs.sh does on KDE Plasma\n'
            'rm -f "$ROOTFS/usr/local/sbin/caihong-display-input" \\\n'
            '      "$ROOTFS/etc/systemd/user/caihong-display-input.service" \\\n'
            '      "$ROOTFS/etc/xdg/autostart/caihong-display-input.desktop"\n\n'
            + stage3 + '\n')

    # 3) 相机 / VA-API
    t = cut(t,
            '# Ensure camera BPS striping firmware blobs are present',
            'chroot "$ROOTFS" ldconfig\n\n# Flashlight CLI in PATH',
            '# 相机 ISP（libcamera）与 Iris VA-API 都在 caihong-libcamera / caihong-vaapi 包里，\n'
            '# 不再从 deploy/packages 解 tar；这里只需要重建一遍链接缓存。\n'
            'chroot "$ROOTFS" ldconfig\n\n# Flashlight CLI in PATH')
    t = t.replace('echo "[7.5/10] Installing Caihong Camera ISP (libcamera), Iris VA-API, and Flashlight UX..."',
                  'echo "[7.5/10] Camera / VA-API 已随包装好，重建链接缓存并布置桌面图标..."')

    # 4) 手电筒 GUI 由包提供
    t = drop(t, '''if [ -f "$WORKSPACE/deploy/packages/caihong-flashlight-gui" ]; then
    install -m 0755 "$WORKSPACE/deploy/packages/caihong-flashlight-gui" "$ROOTFS/usr/local/bin/caihong-flashlight-gui"
fi
''')

    # 5) enable 容错
    old_enable = '''    caihong-wifi-regdom.service

chroot "$ROOTFS" systemctl set-default graphical.target'''
    if old_enable not in t:
        raise SystemExit("[make_build_rootfs] 找不到 systemctl enable 列表结尾")
    t = t.replace(old_enable, '''    caihong-wifi-regdom.service \\
    || echo "[warn] 个别单元未安装，已跳过其余照常 enable"

chroot "$ROOTFS" systemctl set-default graphical.target''')

    # 收尾归整：cut 边界处可能留下粘连行或重复的 ldconfig
    t = t.replace('# Flashlight CLI in PATHchroot "$ROOTFS" ldconfig\n\n', '')
    t = t.replace('chroot "$ROOTFS" ldconfig\n\nchroot "$ROOTFS" ldconfig\n',
                  'chroot "$ROOTFS" ldconfig\n')

    if "ARCH_MNT" in t:
        raise SystemExit("[make_build_rootfs] 还有 ARCH_MNT 残留")
    if "deploy/packages/caihong-libcamera" in t or "deploy/packages/caihong-vaapi" in t:
        raise SystemExit("[make_build_rootfs] 还有 deploy/packages 解包残留")

    DST.write_text(t, encoding="utf-8")
    print(f"[make_build_rootfs] 写出 {DST}（{len(t.splitlines())} 行）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
