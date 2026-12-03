#!/bin/bash
# install_caihong_ppd.sh <ROOTFS>
#
# 在 **runner 宿主**（原生 arm64）上编译带 Qualcomm 平台驱动的 power-profiles-daemon，
# 再用 DESTDIR 装进 rootfs。不在 chroot 里编的理由：
#   * 宿主本来就是 arm64，编出来的二进制与 26.04 rootfs 的 glibc 向前兼容；
#   * 不用为了编译往镜像里塞 build-essential / meson / 一堆 -dev 包，省 200+ MB。
#
# 版本钉死在上游 commit 1a151ccd（0.30），带四片补丁（按顺序打）：
#   0001  新增 ppd-driver-qcom-cpufreq.c + 注册到构建与对象表
#   0001b 头文件 ppd-driver-qcom-cpufreq.h 与 dbusmock 集成测试
#   0002  balanced 档 CPU 由「不限制」改为「最高频的 60%」，避免日常档一有负载就冲顶
#   0003  balanced 档 GPU 也加帽（最高频的 80%），此前 balanced 的 GPU 是满速
#         没有这些补丁，平板上只看得到 placeholder 两档，选 performance 也没效果。
#
# 三档最终数值（CPU 上限 / GPU 上限）：
#   power-saver  30% / 50%
#   balanced     60% / 80%
#   performance  满速（含 boost）
set -euo pipefail

ROOTFS="${1:?用法: $0 <ROOTFS>}"
[ -d "$ROOTFS/etc" ] || { echo "[FATAL] $ROOTFS 不像 rootfs" >&2; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
PPD_SRC_DIR="$HERE/ppd"
WORK="${PPD_WORKDIR:-/tmp/caihong-ppd}"
URL="https://gitlab.freedesktop.org/upower/power-profiles-daemon/-/archive/1a151ccd8bb42c050960f65ca3dee31effde6b36/power-profiles-daemon-1a151ccd8bb42c050960f65ca3dee31effde6b36.tar.gz"
SHA256="a0c3514a84f43df2b6b331d11ec2497fe83e2e9db666a7ff1336cfefae63020d"

HOST_PKGS="meson ninja-build libglib2.0-dev libgudev-1.0-dev libupower-glib-dev libpolkit-gobject-1-dev"

need_host_deps() {
    command -v meson >/dev/null && command -v ninja >/dev/null || return 0
    for dep in glib-2.0 gudev-1.0 upower-glib polkit-gobject-1; do
        pkg-config --exists "$dep" || return 0
    done
    return 1
}

# runner 上自己装编译依赖：这样脚本不依赖 workflow 里额外加 apt 步骤，
# 谁在 arm64 机器上跑都能自洽。装不上就明确报错，不静默降级。
if need_host_deps; then
    echo "[ppd] 宿主缺少编译依赖，尝试 apt-get 安装..."
    if command -v sudo >/dev/null && sudo -n true 2>/dev/null; then
        sudo apt-get update -qq || true
        sudo apt-get install -y $HOST_PKGS \
            || { echo "[FATAL] 宿主编译依赖安装失败：$HOST_PKGS" >&2; exit 1; }
    else
        echo "[FATAL] 宿主缺少编译依赖（$HOST_PKGS），且没有免密 sudo" >&2
        exit 1
    fi
fi

for tool in curl meson ninja pkg-config patch tar sha256sum; do
    command -v "$tool" >/dev/null \
        || { echo "[FATAL] 缺少 $tool" >&2; exit 1; }
done
for dep in glib-2.0 gudev-1.0 upower-glib polkit-gobject-1; do
    pkg-config --exists "$dep" \
        || { echo "[FATAL] 缺少编译依赖 $dep" >&2; exit 1; }
done

mkdir -p "$WORK"
cd "$WORK"
if [ ! -f ppd.tar.gz ]; then
    echo "[ppd] 下载 0.30 (1a151ccd)..."
    curl -fL --retry 3 --retry-delay 2 -o ppd.tar.gz.tmp "$URL"
    mv ppd.tar.gz.tmp ppd.tar.gz
fi
echo "$SHA256  ppd.tar.gz" | sha256sum -c - >/dev/null \
    || { echo "[FATAL] tarball sha256 不匹配" >&2; exit 1; }

rm -rf src build
mkdir src
tar -xzf ppd.tar.gz -C src --strip-components=1

cd src
for p in 0001-qcom-cpufreq-driver.patch 0001b-qcom-header-and-tests.patch \
         0002-balanced-percent-80.patch 0003-gpu-balanced-percent.patch; do
    [ -f "$PPD_SRC_DIR/$p" ] || { echo "[FATAL] 缺补丁 $PPD_SRC_DIR/$p" >&2; exit 1; }
done
patch -p1 --batch < "$PPD_SRC_DIR/0001-qcom-cpufreq-driver.patch"
patch -p1 --batch < "$PPD_SRC_DIR/0001b-qcom-header-and-tests.patch"
patch -p1 --batch < "$PPD_SRC_DIR/0002-balanced-percent-80.patch"
patch -p1 --batch < "$PPD_SRC_DIR/0003-gpu-balanced-percent.patch"

meson setup build \
    --prefix=/usr \
    --libexecdir=libexec \
    --buildtype=plain \
    -Dtests=false \
    -Dgtk_doc=false >/dev/null
ninja -C build >/dev/null
DESTDIR="$ROOTFS" ninja -C build install >/dev/null

# ---- 校验：少一条都算失败，避免"编了个只有两档的 ppd"这种静默退化 ----
BIN="$ROOTFS/usr/libexec/power-profiles-daemon"
CTL="$ROOTFS/usr/bin/powerprofilesctl"
[ -x "$BIN" ] || { echo "[FATAL] $BIN 没装进去" >&2; exit 1; }
[ -x "$CTL" ] || { echo "[FATAL] $CTL 没装进去" >&2; exit 1; }
# 注意不能写成 strings | grep -q：pipefail 下 grep -q 提前退出会让 strings 吃
# SIGPIPE(141)，整条管道判失败，明明编进去了也会误报。
STRINGS_TMP="$(mktemp)"
strings -a "$BIN" > "$STRINGS_TMP"
grep -q "qcom-cpufreq-hw" "$STRINGS_TMP" \
    || { rm -f "$STRINGS_TMP"; echo "[FATAL] 二进制里没有 qcom cpufreq 驱动，补丁没生效" >&2; exit 1; }
rm -f "$STRINGS_TMP"
# meson 的 systemd system unit 目录是 /lib/systemd/system（不跟随 prefix），
# 26.04 里 /lib 是指向 usr/lib 的链接，两处都算对。
if [ ! -f "$ROOTFS/usr/lib/systemd/system/power-profiles-daemon.service" ] \
   && [ ! -f "$ROOTFS/lib/systemd/system/power-profiles-daemon.service" ]; then
    echo "[FATAL] 缺少 systemd unit" >&2
    exit 1
fi
[ -f "$ROOTFS/usr/share/dbus-1/system.d/net.hadess.PowerProfiles.conf" ] \
    || { echo "[FATAL] 缺少 D-Bus 策略文件" >&2; exit 1; }

echo "[ppd] power-profiles-daemon 0.30 + qcom 驱动已装入 $ROOTFS"
