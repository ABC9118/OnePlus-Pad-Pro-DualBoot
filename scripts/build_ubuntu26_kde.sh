#!/usr/bin/env bash
# ============================================================================
# 一加平板 Pro (caihong) — Ubuntu 26.04 "resolute" + KDE Plasma 6 rootfs 入口
#
# 为什么不复制一份 1000 行的构建脚本：
#   scripts/build_ubuntu24_kde_clean.sh 是这套镜像唯一的事实来源，24.04 那条线
#   还要继续能跑。这里用「断言式改写」在 CI 现场把它改成 26.04 版本：每条改写
#   都必须恰好命中预期次数，命中数不对就整条构建失败 —— 上游脚本哪天挪了一行，
#   CI 会立刻报错，而不是默默产出一个「24.04 假设 + 26.04 包名」的混合镜像。
#
# 被改写的文件（就地，只存在于 CI 的临时工作区）：
#   scripts/build_ubuntu24_kde_clean.sh  包名 / apt suite / 会话名 / locale / 产物名
#   scripts/verify_ubuntu_kde_rootfs.sh  镜像路径 / 会话文件 / OSK 二进制断言
#   scripts/fast_pack_and_verify.sh      产物文件名
#
# 环境变量 PROFILE_ONLY=1 时只做改写与自检，不进入构建（本地调试用）。
# ============================================================================
set -euo pipefail

WORKSPACE="${WORKSPACE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SCRIPTS="$WORKSPACE/scripts"
BUILD="$SCRIPTS/build_ubuntu24_kde_clean.sh"
VERIFY="$SCRIPTS/verify_ubuntu_kde_rootfs.sh"
PACK="$SCRIPTS/fast_pack_and_verify.sh"
MARKER="$SCRIPTS/.profile26.done"

for f in "$BUILD" "$VERIFY" "$PACK"; do
    [ -f "$f" ] || { echo "[profile] 缺少 $f"; exit 1; }
done

if [ -f "$MARKER" ]; then
    echo "[profile] 工作区已改写过（重试场景），跳过改写"
else
    python3 - "$BUILD" "$VERIFY" "$PACK" <<'PY'
import pathlib
import sys

build, verify, pack = (pathlib.Path(p) for p in sys.argv[1:4])


def apply(path: pathlib.Path, rules) -> None:
    text = path.read_text(encoding="utf-8")
    for old, new, want in rules:
        got = text.count(old)
        if got != want:
            head = old.splitlines()[0][:70]
            raise SystemExit(
                f"[profile] {path.name}: 期望命中 {want} 次，实际 {got} 次 -> {head!r}"
            )
        text = text.replace(old, new)
    path.write_text(text, encoding="utf-8")


ENV_OLD = "\n".join([
    "KWIN_DRM_PREFER_COLOR_DEPTH=24",
    "FD_MESA_DEBUG=noubwc",
    "ELECTRON_OZONE_PLATFORM_HINT=auto",
    "WEBKIT_DISABLE_DMABUF_RENDERER=1",
    "QT_QPA_PLATFORM=wayland;xcb",
])
ENV_NEW = "\n".join([
    "KWIN_DRM_PREFER_COLOR_DEPTH=24",
    "FD_MESA_DEBUG=noubwc",
    "# KWin 6 改走 QRHI 渲染，freedreno 上 Vulkan 后端不稳，强制 OpenGL",
    "QSG_RHI_BACKEND=opengl",
    "ELECTRON_OZONE_PLATFORM_HINT=auto",
    "WEBKIT_DISABLE_DMABUF_RENDERER=1",
    "QT_QPA_PLATFORM=wayland;xcb",
])

LOCALE_OLD = 'chroot "$ROOTFS" locale-gen en_US.UTF-8 zh_CN.UTF-8'
LOCALE_NEW = "\n".join([
    "# 26.04 的 ubuntu-base 不再自带 /etc/locale.gen（24.04 至少有一份全注释的），",
    "# 不带参数跑 locale-gen 会拿不到 zh_CN，开机就不是中文。显式写一份再生成。",
    "printf 'en_US.UTF-8 UTF-8\\nzh_CN.UTF-8 UTF-8\\n' > \"$ROOTFS/etc/locale.gen\"",
    'chroot "$ROOTFS" locale-gen',
])

APT_UPDATE_OLD = 'chroot "$ROOTFS" apt-get update -y'
APT_INSTALL_OLD = '    chroot "$ROOTFS" apt-get install -y --no-install-recommends \\'
# 同理：update 成功不代表 install 能成。ports 的 *-security 索引偶尔比 pool 新，
# 索引里的版本（如 util-linux 2.41.3-3ubuntu2.4）已经被从 pool 撤掉，apt 会连报
# 一串 404 整个构建挂掉。这里包一层「刷新索引 + 重装」，最多 6 次。
APT_INSTALL_NEW = "\n".join([
    "    # 这条 install 偶尔会被 security 池坑：索引里的版本已经不在 pool 里，",
    "    # apt 连报一串 404 直接失败。每次失败先清索引、重 update、再把没配完的包收尾。",
    "    _caihong_apt_install() {",
    "        _try=1",
    "        while [ \"$_try\" -le 6 ]; do",
    "            if chroot \"$ROOTFS\" apt-get install -y --no-install-recommends \\",
    "                -o Acquire::Retries=5 -o Acquire::http::Timeout=60 \"$@\"; then",
    "                return 0",
    "            fi",
    "            echo \"[apt] install 第 ${_try} 次失败（security 池与索引不同步？），清索引重试\"",
    "            rm -rf \"$ROOTFS/var/lib/apt/lists/\"*",
    "            chroot \"$ROOTFS\" apt-get update -y >/dev/null 2>&1 || true",
    "            chroot \"$ROOTFS\" dpkg --configure -a >/dev/null 2>&1 || true",
    "            _try=$((_try + 1))",
    "            if [ \"$_try\" -le 6 ]; then sleep 20; fi",
    "        done",
    "        echo \"[FATAL] apt-get install 连续 6 次失败，放弃\"",
    "        return 1",
    "    }",
    "    _caihong_apt_install \\",
])
# 注意：本块会被替换到 24.04 构建脚本里那行（原本缩进 4 个空格）的位置上，
# 所以除首行外的缩进要在字符串里自带。
APT_UPDATE_NEW = "\n".join([
    "# ports.ubuntu.com 的 *-security 索引经常处在同步中（Release 里写的大小和实际",
    "    # 下到的不一致），apt-get update 一次失败就会把整个构建带走。这里退避重试，",
    "    # 每次失败先清掉半套索引再重来（不清的话 apt 会继续用坏索引，重试没意义）。",
    "    for _apt_try in 1 2 3 4 5; do",
    "        if chroot \"$ROOTFS\" apt-get update -y \\",
    "            -o Acquire::Retries=3 -o Acquire::http::Timeout=30; then",
    "            break",
    "        fi",
    "        echo \"[apt] update 第 ${_apt_try} 次失败（镜像同步中？），清索引后重试\"",
    "        rm -rf \"$ROOTFS/var/lib/apt/lists/\"*",
    "        if [ \"$_apt_try\" = 5 ]; then",
    "            echo \"[apt] apt-get update 连续失败 5 次，放弃\"",
    "            exit 1",
    "        fi",
    "        sleep $((_apt_try * 15))",
    "    done",
])

# --- Wi-Fi 监管域：US 的 6 GHz 整段是 PASSIVE-SCAN，ath12k 开机首次扫描要逐个
# 信道静听 beacon（实测 13.5 s，CN 域同样一次扫描 0.8 s）。设备在国内，6 GHz 本来
# 没有牌照，落 CN 既不损失能力也不再白白等那十几秒。
REGDOM_MODPROBE_OLD = "options cfg80211 ieee80211_regdom=US"
REGDOM_MODPROBE_NEW = "options cfg80211 ieee80211_regdom=CN"
REGDOM_COUNTRY_OLD = 'COUNTRY="${CAIHONG_WIFI_COUNTRY:-US}"'
REGDOM_COUNTRY_NEW = 'COUNTRY="${CAIHONG_WIFI_COUNTRY:-CN}"'

RULES_BUILD = [
    # --- apt 源：noble -> resolute（四个 suite 均已确认存在）---
    ("Suites: noble noble-updates noble-backports noble-security",
     "Suites: resolute resolute-updates resolute-backports resolute-security", 1),
    # --- 基础 tarball ---
    ("ubuntu-base-24.04.5-base-arm64.tar.gz",
     "ubuntu-base-26.04.1-base-arm64.tar.gz", 1),
    # --- 包名：26.04 取消 / 改名 / t64 回滚 ---
    ("plasma-workspace-wayland \\", "plasma-session-wayland \\", 1),
    ("kscreen libkf5screen-bin libqt5sensors5",
     "kscreen libkscreen-bin libqt6sensors6", 1),
    ("mesa-vulkan-drivers mesa-va-drivers libgl1-mesa-dri",
     "mesa-vulkan-drivers mesa-libgallium libgl1-mesa-dri", 1),
    # 26.04 universe 里 maliit-keyboard 仍然在，且 plasma-keyboard 全项目没有
    # Shift 键（平板打不出大写与符号），所以这里保留 maliit，只换 virtualkeyboard 的包名。
    ("maliit-keyboard qtvirtualkeyboard-plugin qtwayland5 layer-shell-qt",
     "maliit-keyboard qt6-virtualkeyboard-plugin qtwayland5 layer-shell-qt", 1),
    ("qttranslations5-l10n \\", "qttranslations5-l10n qt6-translations-l10n \\", 1),
    ("fcitx5-frontend-qt5 fcitx5-frontend-qt6 fcitx5-frontend-gtk3 \\",
     "fcitx5-frontend-qt5 fcitx5-frontend-qt6 fcitx5-frontend-gtk3 fcitx5-frontend-gtk4 \\", 1),
    ("libqt6widgets6t64 libqt6openglwidgets6t64",
     "libqt6widgets6 libqt6openglwidgets6", 1),
    # --- 会话名与触摸键盘 ---
    ("Session=plasmawayland.desktop", "Session=plasma.desktop", 1),
    # --- powerdevil 的 Qt6 插件路径变成 multiarch；不改就删不掉按键背光动作 ---
    ("/usr/lib/qt6/plugins/powerdevil/action/",
     "/usr/lib/aarch64-linux-gnu/qt6/plugins/powerdevil/action/", 1),
    # --- 渲染后端与 locale ---
    (ENV_OLD, ENV_NEW, 1),
    (LOCALE_OLD, LOCALE_NEW, 1),
    # --- 产物名 ---
    ("caihong-ubuntu24", "caihong-ubuntu26", 2),
    ("ubuntu24_kde_raw.img", "ubuntu26_kde_raw.img", 1),
    # --- 文案 ---
    ("Ubuntu 24.04 Rootfs", "Ubuntu 26.04 Rootfs", 1),
    ("Ubuntu 24.04.5 ARM64", "Ubuntu 26.04.1 ARM64", 2),
    ("KDE Plasma 5.27 Wayland, SDDM", "KDE Plasma 6 Wayland, SDDM", 1),
    ("for Plasma 5.27 Wayland", "for Plasma 6 Wayland", 1),
    # --- Wi-Fi 监管域 US -> CN（见上方 REGDOM_* 注释）---
    (REGDOM_MODPROBE_OLD, REGDOM_MODPROBE_NEW, 1),
    (REGDOM_COUNTRY_OLD, REGDOM_COUNTRY_NEW, 1),
    # --- apt：镜像同步导致的 update 失败，退避重试 ---
    (APT_UPDATE_OLD, APT_UPDATE_NEW, 1),
    # --- apt：security 索引指向已撤包的版本时，install 会 404，刷新重装 ---
    # 必须排在 update 规则之后：本规则新插入的文本里又含 update 那一行。
    (APT_INSTALL_OLD, APT_INSTALL_NEW, 1),
]

RULES_VERIFY = [
    # verify 自己默认的镜像路径：漏改会去挂一个不存在的文件，mount 返回 32，
    # 整个 job 报 "failed to setup loop device"（而镜像其实已经打好了）
    ("/var/cache/ubuntu24_kde_raw.img", "/var/cache/ubuntu26_kde_raw.img", 1),
    ("caihong-ubuntu24-rootfs.ext4.sparse.img",
     "caihong-ubuntu26-rootfs.ext4.sparse.img", 1),
    ("plasmawayland.desktop", "plasma.desktop", 1),
    ("KDE Plasma 5.27 Wayland", "KDE Plasma 6 Wayland", 1),
    ("Ubuntu 24.04 Rootfs", "Ubuntu 26.04 Rootfs", 1),
    # regdom 不放规则表：verify 那侧可能已经是 CN（上一轮就改了），也可能是 US。
    # 用精确次数断言会在「已经是 CN」时命中 0 次直接 exit（run 47044799509 就这么挂的），
    # 改成下面的幂等替换。
]

RULES_PACK = [
    ("caihong-ubuntu24", "caihong-ubuntu26", 2),
    ("ubuntu24_kde_raw.img", "ubuntu26_kde_raw.img", 1),
]

apply(build, RULES_BUILD)
apply(verify, RULES_VERIFY)
apply(pack, RULES_PACK)

# regdom 幂等兜底：有 US 就换成 CN，已经 CN 就什么都不做
_verify_text = verify.read_text(encoding="utf-8")
_verify_new = _verify_text.replace("ieee80211_regdom=US", "ieee80211_regdom=CN")
if _verify_new != _verify_text:
    verify.write_text(_verify_new, encoding="utf-8")
    print("[profile] verify: regdom US -> CN")

print("[profile] 26.04 断言式改写完成")
PY

    rc=0
    # 该消失的必须消失。注意 caihong-libcamera-ubuntu24-arm64.tar.gz 这类是上游
    # 固定资产名（24.04 编好的二进制，故意复用），不在检查范围内。
    gone='plasmawayland\.desktop|regdom=US|org\.kde\.plasma\.keyboard\.desktop|mesa-va-drivers|libkf5screen-bin|libqt6widgets6t64|libqt6openglwidgets6t64|Suites: noble|ubuntu24_kde_raw|ubuntu24-kde|caihong-ubuntu24-rootfs'
    if grep -nE "$gone" "$BUILD" "$VERIFY" "$PACK"; then
        echo "[profile] !! 仍有 24.04 残留"
        rc=1
    fi
    # 该出现的必须出现
    for pat in 'Suites: resolute' 'plasma-session-wayland' 'maliit-keyboard' \
               'Session=plasma.desktop' \
               'aarch64-linux-gnu/qt6/plugins/powerdevil' 'QSG_RHI_BACKEND=opengl' \
               'ieee80211_regdom=CN' \
               'zh_CN.UTF-8 UTF-8' '_caihong_apt_install'; do
        grep -qF "$pat" "$BUILD" || { echo "[profile] !! 构建脚本缺少 $pat"; rc=1; }
    done
    for pat in 'plasma.desktop' 'ieee80211_regdom=CN' '/usr/bin/maliit-keyboard' \
               'ubuntu26_kde_raw.img' 'caihong-ubuntu26-rootfs.ext4.sparse.img'; do
        grep -qF "$pat" "$VERIFY" || { echo "[profile] !! verify 脚本缺少 $pat"; rc=1; }
    done
    [ "$rc" -eq 0 ] || exit 1
    echo "[profile] 自检通过"
    touch "$MARKER"
fi

bash -n "$BUILD"
bash -n "$VERIFY"
bash -n "$PACK"

if [ "${PROFILE_ONLY:-0}" = "1" ]; then
    echo "[profile] PROFILE_ONLY=1，改写完成后退出"
    exit 0
fi

echo "[profile] 进入 26.04 + Plasma 6 构建"
exec bash "$BUILD"
