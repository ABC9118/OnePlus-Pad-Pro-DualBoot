#!/bin/bash
# kernel/build_module.sh —— 只编 sc8547_cp.ko 一个模块
#
# 为什么不整棵编：整内核一次 30–60 分钟，改一行充电判据不值当。这里只取设备在用的
# 那份内核（Osilvfe/linux @ 65fe223c），套上 kernel/patches/*.patch，用
# caihong_defconfig 编 drivers/power/supply 里的这一个模块，最后校验 vermagic
# 必须等于设备内核，否则模块 insmod 会被内核直接拒掉（Invalid module format）。
#
# 用法:
#   kernel/build_module.sh                              # arm64 机器 / CI 直接跑
#   KERNEL_DIR=/path/to/linux kernel/build_module.sh     # 复用已有内核树，不 clone
#   KERNEL_REF=<sha> KERNEL_REPO=<url> kernel/build_module.sh
#
# 产物: kernel/out/sc8547_cp.ko 与 kernel/out/sc8547_cp.ko.modinfo.txt
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"

KERNEL_REPO="${KERNEL_REPO:-https://github.com/Osilvfe/linux.git}"
KERNEL_REF="${KERNEL_REF:-65fe223c56b8c346bc9d0837f0c4a1a0781fc9ea}"
KVERMAGIC="${KVERMAGIC:-7.3.0-g65fe223c56b8-dirty}"
KVERMAGIC_CHECK="${KVERMAGIC_CHECK:-1}"
DEFCONFIG="${DEFCONFIG:-caihong_defconfig}"
ARCH="${ARCH:-arm64}"
JOBS="${JOBS:-$(nproc)}"
WORK="${WORK:-/tmp/caihong-kernel}"
OUT_DIR="${OUT_DIR:-$HERE/out}"
MODULE_TARGET="drivers/power/supply/sc8547_cp.ko"
MODULE_FILE="sc8547_cp.ko"

# vermagic = <version>-<localversion>；这里把 localversion 钉死，不然 CI 里
# 干净检出会编出 -g<sha>（没有 -dirty），和设备的 -g<sha>-dirty 差一个后缀。
# 具体值在拿到内核树之后按 kernelversion 前缀切出来（见下面 1b）。

CROSS_ARGS=()
if [ -n "${CROSS_COMPILE:-}" ]; then
    CROSS_ARGS=("CROSS_COMPILE=$CROSS_COMPILE" "CC=${CC:-${CROSS_COMPILE}gcc}")
fi

# ---------------------------------------------------------------- 1. 取内核树
if [ -n "${KERNEL_DIR:-}" ]; then
    LINUX_DIR="$KERNEL_DIR"
    echo "[1/5] 使用现成内核树：$LINUX_DIR"
else
    LINUX_DIR="$WORK/linux"
    if [ -d "$LINUX_DIR/.git" ]; then
        echo "[1/5] 复用已有检出：$LINUX_DIR"
        git -C "$LINUX_DIR" fetch -q --depth 1 origin "$KERNEL_REF" || true
        git -C "$LINUX_DIR" checkout -q "$KERNEL_REF"
    else
        echo "[1/5] 克隆 $KERNEL_REPO @ ${KERNEL_REF:0:12} ..."
        rm -rf "$LINUX_DIR"
        mkdir -p "$LINUX_DIR"
        git -C "$LINUX_DIR" init -q
        git -C "$LINUX_DIR" remote add origin "$KERNEL_REPO"
        # 按 sha 取单条历史，避免下整棵 5 GB 的树
        git -C "$LINUX_DIR" fetch -q --depth 1 origin "$KERNEL_REF"
        git -C "$LINUX_DIR" checkout -q FETCH_HEAD
    fi
fi
[ -f "$LINUX_DIR/Makefile" ] || { echo "[FATAL] $LINUX_DIR 不像内核源码树" >&2; exit 1; }
KVER_BASE="$(make -s -C "$LINUX_DIR" kernelversion)"
echo "      内核版本：$KVER_BASE"

# 1b. vermagic 拆成 <base><localversion>，localversion 直接喂给 make，绕开 git describe
LOCALVERSION_STAMP="${KVERMAGIC#"$KVER_BASE"}"
case "$LOCALVERSION_STAMP" in
    -*) ;;
    *) echo "[FATAL] KVERMAGIC=$KVERMAGIC 不以 $KVER_BASE 开头，localversion 推不出来" >&2; exit 1 ;;
esac

# -------------------------------------------------------------- 2. 套补丁
echo "[2/5] 应用 kernel/patches/*.patch ..."
shopt -s nullglob
PATCHES=("$HERE"/patches/*.patch)
shopt -u nullglob
[ ${#PATCHES[@]} -gt 0 ] || { echo "[FATAL] kernel/patches 下没有补丁" >&2; exit 1; }
for patch_file in "${PATCHES[@]}"; do
    name="$(basename "$patch_file")"
    if git -C "$LINUX_DIR" apply --reverse --check "$patch_file" >/dev/null 2>&1; then
        echo "      已应用：$name"
    else
        git -C "$LINUX_DIR" apply "$patch_file"
        echo "      已应用：$name"
    fi
done

# ------------------------------------------------- 3. 配置（钉死 localversion）
echo "[3/5] $DEFCONFIG + localversion=$LOCALVERSION_STAMP"
BUILD="$OUT_DIR/build"
mkdir -p "$BUILD"
# 这里踩过两次坑，结论是「尾巴必须走 make 变量 LOCALVERSION」：
#   · CONFIG_LOCALVERSION 只进 config_localversion 那一项，与 "+" 无关；
#   · 7.3 的 scripts/setlocalversion 已经没有 .scmversion 旁路了；套完补丁的工作树
#     是 dirty 的，走 scm_version --short 会追加 "+"，编出 7.3.0-g65fe223c56b8-dirty+，
#     到设备上就是 Invalid module format（CI #2、#3 各撞了一次）。
#   · 但该脚本末尾是：
#       elif [ "${LOCALVERSION+set}" != "set" ]; then scm_version="$(scm_version --short)"
#     也就是 LOCALVERSION 只要「被设置过」（哪怕空串）就完全不调 scm_version。
#     make 命令行变量会进 recipe 的环境变量（已实测），钉一个 LOCALVERSION 就把
#     localversion 变成严格可控：KERNELVERSION + LOCALVERSION，既无 "+" 也不查 git。
LVER_ARGS=("LOCALVERSION=$LOCALVERSION_STAMP")
make -C "$LINUX_DIR" O="$BUILD" ARCH="$ARCH" "${CROSS_ARGS[@]}" "${LVER_ARGS[@]}" "$DEFCONFIG" >/dev/null
# CONFIG_LOCALVERSION 保持 defconfig 的默认空值（caihong_defconfig 本来没设）：
# 用 scripts/config --set-str 写成空串时 auto.conf 里可能留下字面引号，
# setlocalversion 会把它当内容拼进 kernelrelease（实测会得到 7.3.0""-g<sha>）。
"$LINUX_DIR/scripts/config" --file "$BUILD/.config" --disable LOCALVERSION_AUTO
make -C "$LINUX_DIR" O="$BUILD" ARCH="$ARCH" "${CROSS_ARGS[@]}" "${LVER_ARGS[@]}" olddefconfig >/dev/null
grep -q "^CONFIG_CHARGER_SC8547_CAIHONG=m$" "$BUILD/.config" \
    || { echo "[FATAL] $DEFCONFIG 里 CONFIG_CHARGER_SC8547_CAIHONG 不是 m，编不出模块" >&2; exit 1; }

# ------------------------------------------------------------- 4. 只编这一个
echo "[4/5] make $MODULE_TARGET"
make -C "$LINUX_DIR" O="$BUILD" ARCH="$ARCH" "${CROSS_ARGS[@]}" "${LVER_ARGS[@]}" \
    modules_prepare -j"$JOBS" >/dev/null
# KBUILD_MODPOST_WARN=1 是这条单模块路线的关键：
#   我们只跑了 modules_prepare，没有 vmlinux.o / Module.symvers，modpost 无法在
#   构建期解析任何外部符号（regmap_write、devm_kmalloc、qcom_battmgr_caihong_* …），
#   默认行为是直接 Error 2 中止（CI #1 就是这么挂在 modules-only.symvers 上的）。
#   设备内核 CONFIG_MODVERSIONS 没开、也没有符号 CRC 校验，未定义符号在 insmod
#   时由运行中的内核自身导出表解析，正是普通树外模块的正常路径。
make -C "$LINUX_DIR" O="$BUILD" ARCH="$ARCH" "${CROSS_ARGS[@]}" "${LVER_ARGS[@]}" \
    KBUILD_MODPOST_WARN=1 "$MODULE_TARGET" -j"$JOBS"

KO="$BUILD/$MODULE_TARGET"
[ -f "$KO" ] || { echo "[FATAL] 没编出 $KO" >&2; exit 1; }

# --------------------------------------------------------- 5. 校验并收产物
echo "[5/5] 校验 vermagic（首段必须与设备 uname -r 逐字相等）..."
# 未定义符号数量只作信息输出：树外模块在构建期必然全是未定义，靠 insmod 时解析。
undef="$(nm -u "$KO" 2>/dev/null | wc -l || true)"
echo "      构建期未定义符号：${undef}（树外模块正常，insmod 时由运行内核解析）"
# .modinfo 里的 vermagic 是 "$(KERNELVERSION) <SMP> <preempt> mod_unload <arch>"，
# 后面那串开关位由 defconfig 决定，不可能和 KVERMAGIC 逐字相等；这里只比对
# 版本 + localversion 这一段，开关位交给「同一份 defconfig」来保证。
GOT="$(strings -a "$KO" | sed -n 's/^vermagic=//p' | head -1)"
# vermagic 里第一个空格之前是「版本+localversion」，后面才是 SMP/preempt/mod_unload/arch。
# 只认第一段逐字相等：这样 "…-dirty+" 这种多一个字符的尾巴也能当场抓住。
GOT_VER="${GOT%% *}"
echo "      期望：$KVERMAGIC"
echo "      实际：$GOT_VER   （完整：$GOT）"
if [ "$KVERMAGIC_CHECK" = "1" ] && [ "$GOT_VER" != "$KVERMAGIC" ]; then
    echo "[FATAL] vermagic 不一致，这个 .ko 插不进设备内核（Invalid module format）" >&2
    echo "        确认 KERNEL_REF / DEFCONFIG 是否与设备内核一致；确认没问题可用 KVERMAGIC_CHECK=0 跳过" >&2
    exit 1
fi

mkdir -p "$OUT_DIR"
cp -f "$KO" "$OUT_DIR/$MODULE_FILE"
{
    echo "kernel_repo=$KERNEL_REPO"
    echo "kernel_ref=$KERNEL_REF"
    echo "defconfig=$DEFCONFIG"
    echo "vermagic=$GOT"
    echo "sha256=$(sha256sum "$OUT_DIR/$MODULE_FILE" | cut -d' ' -f1)"
    echo "size=$(stat -c%s "$OUT_DIR/$MODULE_FILE")"
    echo "built_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "$OUT_DIR/$MODULE_FILE.modinfo.txt"

echo "完成：$OUT_DIR/$MODULE_FILE"
cat "$OUT_DIR/$MODULE_FILE.modinfo.txt"
echo
echo "装到设备上："
echo "  sudo cp $MODULE_FILE /lib/modules/\$(uname -r)/kernel/drivers/power/supply/"
echo "  sudo depmod -a && sudo modprobe -r sc8547_cp; sudo modprobe sc8547_cp"
echo "（charging 面板开着的话先关掉，模块被占用时 -r 会失败）"
