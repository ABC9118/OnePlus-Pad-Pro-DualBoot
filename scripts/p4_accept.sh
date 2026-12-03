#!/bin/bash
# caihong-accept —— 镜像自证脚本（P4）
#
# 用法（在刷好的机器上，root 或 sudo）：
#   caihong-accept            # 跑全部检查
#   caihong-accept -v         # 额外打印每项的取样值
#
# 输出：PASS / WARN / FAIL 表格 + 汇总；有 FAIL 时退出码 1。
# 设计原则：只读、幂等、不需要联网、不需要图形界面（SSH 里也能跑）。
#
# 判据来自 P0~P2 的结论与真机上踩过的坑，改动请同步 docs/P4_ACCEPTANCE.md。

VERBOSE=0
[ "${1:-}" = "-v" ] && VERBOSE=1

PASS=0; WARN=0; FAIL=0
declare -a ROWS

say()  { [ "$VERBOSE" = "1" ] && printf '    %s\n' "$*" >&2; }
row()  { # row <级别> <名称> <说明>
    local lvl="$1" name="$2" note="$3"
    case "$lvl" in
        PASS) PASS=$((PASS+1)) ;;
        WARN) WARN=$((WARN+1)) ;;
        FAIL) FAIL=$((FAIL+1)) ;;
    esac
    ROWS+=("$(printf '%-4s %-34s %s' "$lvl" "$name" "$note")")
}
have() { command -v "$1" >/dev/null 2>&1; }

echo "== caihong 镜像自证（P4） =="
echo "主机：$(cat /etc/hostname 2>/dev/null)   内核：$(uname -r)"
echo

# ---------------------------------------------------------------- 1 包完整性
# KDE 镜像不该装 caihong-desktop-gnome，其余每个 caihong 包都必须在位。
EXPECT="caihong-platform caihong-kernel caihong-sensors caihong-fastrpc caihong-audio \
caihong-vaapi caihong-libcamera caihong-tools-qt caihong-im caihong-kde caihong-desktop-kde"
MISS=""
for p in $EXPECT; do
    dpkg -s "$p" >/dev/null 2>&1 || MISS="$MISS $p"
done
if [ -z "$MISS" ]; then
    row PASS "caihong 包完整" "11 个（不含 gnome 元包）"
else
    row FAIL "caihong 包完整" "缺:$MISS"
fi
say "dpkg -l | grep caihong = $(dpkg -l 2>/dev/null | grep -c '^ii  caihong')"

# ------------------------------------------------------- 2 内核与模块同源
KREL="$(uname -r)"
if [ -d "/usr/lib/modules/$KREL" ] || [ -d "/lib/modules/$KREL" ]; then
    row PASS "内核与模块同源" "$KREL"
else
    row FAIL "内核与模块同源" "运行中 $KREL，但 /usr/lib/modules 里没有这个目录"
fi
say "modules: $(ls -1 /usr/lib/modules 2>/dev/null | tr '\n' ' ')"

# ------------------------------------------------------- 3 面板驱动是否加载
if lsmod 2>/dev/null | grep -qE 'panel_novatek_nt36532|nt36532'; then
    row PASS "面板驱动已加载" "$(lsmod | grep -oE '[a-z0-9_]*nt36532[a-z0-9_]*' | head -1)"
else
    # 驱动可能是 builtin
    if [ -d /sys/bus/spi/devices/spi0.0 ]; then
        row WARN "面板驱动已加载" "lsmod 里没有，但 spi0.0 存在（可能是 builtin）"
    else
        row FAIL "面板驱动已加载" "既没模块也没 spi0.0"
    fi
fi

# --------------------------------------------------------------- 4 背光
BL=/sys/class/backlight/ktz8866-backlight
if [ -d "$BL" ]; then
    CUR=$(cat "$BL/brightness" 2>/dev/null); MAX=$(cat "$BL/max_brightness" 2>/dev/null)
    if [ "${CUR:-0}" -gt 0 ] 2>/dev/null; then
        row PASS "背光可读且非零" "$CUR/$MAX"
    else
        row WARN "背光可读且非零" "当前亮度 $CUR（可能是 DPMS 关屏或亮度 0）"
    fi
else
    row FAIL "背光可读且非零" "没有 $BL"
fi

# --------------------------------------------------------------- 5 显示管理器
if systemctl is-active --quiet sddm 2>/dev/null || systemctl is-active --quiet display-manager 2>/dev/null; then
    row PASS "显示管理器在跑" "$(systemctl is-active sddm 2>/dev/null || systemctl is-active display-manager)"
else
    row FAIL "显示管理器在跑" "sddm / display-manager 都不是 active"
fi

# ----------------------------------------------------- 6 桌面会话（KWin）
if pgrep -x kwin_wayland >/dev/null 2>&1 || pgrep -f kwin_wayland >/dev/null 2>&1; then
    row PASS "KWin Wayland 会话在跑" "$(pgrep -f kwin_wayland | head -1)"
else
    row WARN "KWin Wayland 会话在跑" "没有 kwin_wayland 进程（没登录桌面时正常）"
fi

# ------------------------------------------------- 7 libcanberra 的 pulse 驱动
CDIR=/usr/lib/aarch64-linux-gnu/libcanberra-0.30
if [ -f "$CDIR/libcanberra-pulse.so" ]; then
    row PASS "canberra pulse 驱动" "libcanberra-pulse.so 在位"
else
    row FAIL "canberra pulse 驱动" "缺 libcanberra-pulse.so（KCM 测试按钮会哑）"
fi
say "canberra 目录: $(ls -1 "$CDIR" 2>/dev/null | tr '\n' ' ')"

# --------------------------------------------------------------- 8 音频通路
if aplay -L 2>/dev/null | grep -q '^pipewire'; then
    row PASS "音频走 PipeWire" "aplay -L 有 pipewire"
else
    row FAIL "音频走 PipeWire" "aplay -L 里没有 pipewire"
fi
if [ -d /usr/share/alsa/ucm2/conf.d/sm8650 ]; then
    row PASS "SM8650 UCM 配置" "在 /usr/share/alsa/ucm2/conf.d/sm8650"
else
    row WARN "SM8650 UCM 配置" "没有 sm8650 目录"
fi

# --------------------------------------------------------------- 9 电源键
if systemctl is-active --quiet caihong-powerkey 2>/dev/null; then
    row PASS "电源键短按熄屏服务" "caihong-powerkey active"
elif systemctl is-enabled --quiet caihong-powerkey 2>/dev/null; then
    row WARN "电源键短按熄屏服务" "enabled 但当前不是 active"
else
    row FAIL "电源键短按熄屏服务" "没有启用 caihong-powerkey"
fi
if [ -e /dev/input/event0 ]; then say "input: $(ls /dev/input/event* | wc -l) 个 event 设备"; fi

# ------------------------------------------------------- 10 fcitx5 自启
if [ -f /etc/xdg/autostart/caihong-fcitx5.desktop ]; then
    row PASS "fcitx5 兜底自启" "caihong-fcitx5.desktop 在位"
else
    row FAIL "fcitx5 兜底自启" "缺 /etc/xdg/autostart/caihong-fcitx5.desktop"
fi
if pgrep -x fcitx5 >/dev/null 2>&1; then say "fcitx5 进程：$(pgrep -x fcitx5 | tr '\n' ' ')"; fi

# --------------------------------------------------- 11 笔杆键右键服务
if systemctl is-active --quiet caihong-pen-button 2>/dev/null; then
    row PASS "笔杆键右键服务" "caihong-pen-button active"
elif systemctl is-enabled --quiet caihong-pen-button 2>/dev/null; then
    row WARN "笔杆键右键服务" "enabled 但当前不是 active"
else
    row FAIL "笔杆键右键服务" "没有启用 caihong-pen-button"
fi

# ------------------------------------------------------- 12 电源策略档位
if [ -f /etc/tuned/profiles/caihong/tuned.conf ]; then
    row PASS "电源档位 tuned 配置" "/etc/tuned/profiles/caihong"
else
    row FAIL "电源档位 tuned 配置" "缺 tuned.conf"
fi

# ------------------------------------------------------------------ 汇总
echo "--------------------------------------------------------------------------"
for r in "${ROWS[@]}"; do echo "$r"; done
echo "--------------------------------------------------------------------------"
echo "PASS $PASS / WARN $WARN / FAIL $FAIL"
if [ "$FAIL" -gt 0 ]; then
    echo
    echo "有 FAIL：先看上面的取样值，再对照 docs/P4_ACCEPTANCE.md 的排查列。"
    exit 1
fi
[ "$WARN" -gt 0 ] && echo "有 WARN：不影响基本可用，按需处理。"
exit 0
