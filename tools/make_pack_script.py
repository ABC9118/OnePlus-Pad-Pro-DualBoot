#!/usr/bin/env python3
"""生成 scripts/pack_rootfs.sh（deb 装配模式用的打包脚本）

来源： scripts/p26/pack_and_verify.sh（26.04 断言式改写的产物）

做两件事：
  1. 把「从 Arch 参考镜像补 caihong-adbd / NPU 库」那段包进
     `if mountpoint -q "$ARCH_MNT"` 里。deb 装配模式不下载 Arch 镜像，这些文件
     已由 caihong-fastrpc / caihong-platform 包提供；legacy 模式挂了镜像就照旧补。
  2. 末尾的校验换成 scripts/p26/verify_rootfs.sh（26.04 版），别再调 24.04 那份。

其余（浏览器安装、extras、mkfs/img2simg）一律保持原样 —— 这些是 P3 才会搬进包的东西，
现在动它们等于一次改两个变量。
"""
import pathlib
import sys

SRC = pathlib.Path("scripts/p26/pack_and_verify.sh")
DST = pathlib.Path("scripts/pack_rootfs.sh")

OLD = '''cp -a "$ARCH_MNT/usr/lib/caihong-adbd" "$ROOTFS/usr/lib/"
cp -a "$ARCH_MNT/usr/lib/caihong-npu" "$ROOTFS/usr/lib/"
cp -a "$ARCH_MNT/usr/lib/libQnnHtp"* "$ROOTFS/usr/lib/"
cp -a "$ARCH_MNT/usr/share/caihong-npu" "$ROOTFS/usr/share/"
'''

NEW = '''# deb 装配模式下没挂 Arch 参考镜像：这些文件来自 caihong-fastrpc / caihong-platform 包
if mountpoint -q "$ARCH_MNT"; then
    cp -a "$ARCH_MNT/usr/lib/caihong-adbd" "$ROOTFS/usr/lib/"
    cp -a "$ARCH_MNT/usr/lib/caihong-npu" "$ROOTFS/usr/lib/"
    cp -a "$ARCH_MNT/usr/lib/libQnnHtp"* "$ROOTFS/usr/lib/"
    cp -a "$ARCH_MNT/usr/share/caihong-npu" "$ROOTFS/usr/share/"
else
    echo "[1/5] 未挂 Arch 参考镜像（deb 装配模式），adbd / NPU 库由包提供"
fi
'''

VERIFY_OLD = '''echo "[5/5] Running full verification..."
sed -i 's/\\r$//' "$WORKSPACE/scripts/verify_ubuntu_kde_rootfs.sh"
# 必须盯刚产出的那个文件：profile 里的 SPARSE_IMG 是裸名，从仓库根解析会命中
# build 阶段留在 CWD 的同名中间镜像（块布局不同），报出来的错会完全指向错的方向。
export SPARSE_IMG="$SPARSE_OUT"
echo "verify target: $SPARSE_IMG"
bash "$WORKSPACE/scripts/verify_ubuntu_kde_rootfs.sh"
'''

VERIFY_NEW = '''echo "[5/5] Running full verification（26.04 版校验）..."
sed -i 's/\\r$//' "$WORKSPACE/scripts/p26/verify_rootfs.sh"
# 必须盯刚产出的那个文件：profile 里的 SPARSE_IMG 是裸名，从仓库根解析会命中
# build 阶段留在 CWD 的同名中间镜像（块布局不同），报出来的错会完全指向错的方向。
export SPARSE_IMG="$SPARSE_OUT"
echo "verify target: $SPARSE_IMG"
bash "$WORKSPACE/scripts/p26/verify_rootfs.sh"
'''


def main() -> int:
    if not SRC.is_file():
        print(f"ERROR: 缺 {SRC}", file=sys.stderr)
        return 2
    t = SRC.read_text(encoding="utf-8")
    if t.count(OLD) != 1:
        raise SystemExit(f"[make_pack_script] ARCH 段期望命中 1 次，实际 {t.count(OLD)} 次")
    t = t.replace(OLD, NEW, 1)
    if t.count(VERIFY_OLD) != 1:
        raise SystemExit(f"[make_pack_script] verify 段期望命中 1 次，实际 {t.count(VERIFY_OLD)} 次")
    t = t.replace(VERIFY_OLD, VERIFY_NEW, 1)
    DST.write_text(t, encoding="utf-8")
    print(f"[make_pack_script] 写出 {DST}（{len(t.splitlines())} 行）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
