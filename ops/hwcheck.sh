#!/bin/sh
# caihong 硬件自检（只读）
#
# 用法：
#   curl -fsSL -o /tmp/hwcheck.sh <raw-url>
#   sudo sh /tmp/hwcheck.sh 2>&1 | tee /tmp/hw.txt
#
# 只读：不写文件、不改设置、不动分区。输出 Markdown，整段贴回去就行。
set -u

say() { printf '\n### %s\n\n```\n' "$1"; }
fin() { printf '```\n'; }
cat1() {
    if [ -e "$1" ]; then
        printf '%s = %s\n' "$1" "$(cat "$1" 2>/dev/null | tr -d '\0')"
    else
        printf '%s = (缺失)\n' "$1"
    fi
}
have() { command -v "$1" >/dev/null 2>&1; }

printf '# caihong 硬件自检报告\n\n```\n'
printf '生成时间 : %s\n' "$(date '+%F %T')"
printf '内核     : %s\n' "$(uname -r)"
printf '机型     : %s\n' "$(cat /sys/firmware/devicetree/base/model 2>/dev/null | tr -d '\0')"
printf '启动时长 : %s\n' "$(uptime -p 2>/dev/null || uptime)"
printf '```\n'

# ---------------------------------------------------------------- 系统
say "系统"
if [ -r /etc/os-release ]; then
    . /etc/os-release
    printf '发行版   : %s\n' "${PRETTY_NAME:-?}"
fi
printf '会话     : %s / %s\n' "${XDG_SESSION_TYPE:-?}" "${XDG_CURRENT_DESKTOP:-?}"
printf 'WAYLAND  : %s\n' "${WAYLAND_DISPLAY:-（未设置）}"
if have gnome-shell; then printf 'gnome-shell: %s\n' "$(gnome-shell --version 2>&1)"; fi
printf 'mutter   : %s\n' "$(dpkg-query -W -f='${Version}' mutter-common 2>/dev/null || dpkg-query -W -f='${Version}' mutter 2>/dev/null || echo '未装')"
printf 'mesa     : %s\n' "$(dpkg-query -W -f='${Version}' libgl1-mesa-dri 2>/dev/null || echo '未装 libgl1-mesa-dri')"
printf 'display mgr: %s\n' "$(systemctl is-active sddm 2>/dev/null | sed 's/^/sddm=/'; systemctl is-active gdm3 2>/dev/null | sed 's/^/gdm3=/') | tr '\n' ' ')"
fin

# ---------------------------------------------------------------- CPU / GPU
say "CPU / GPU"
printf 'CPU 型号 : %s\n' "$(grep -m1 'model name\|Hardware' /proc/cpuinfo | cut -d: -f2- | sed 's/^ *//')"
printf '核心数   : %s\n' "$(nproc)"
for p in /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor \
         /sys/devices/system/cpu/cpu0/cpufreq/scaling_min_freq \
         /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq \
         /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_cur_freq; do
    cat1 "$p"
done
for f in /sys/class/kgsl/kgsl-3d0/gpu_model \
         /sys/class/kgsl/kgsl-3d0/devfreq/cur_freq \
         /sys/class/kgsl/kgsl-3d0/devfreq/max_freq \
         /sys/class/kgsl/kgsl-3d0/devfreq/min_freq \
         /sys/class/kgsl/kgsl-3d0/gpu_available_frequencies \
         /sys/class/kgsl/kgsl-3d0/gpu_busy_percentage \
         /sys/class/kgsl/kgsl-3d0/temp; do
    cat1 "$f"
done
for d in /sys/class/devfreq/*; do
    [ -e "$d" ] || continue
    printf 'devfreq %-22s cur=%s max=%s governor=%s\n' "$(basename "$d")" \
        "$(cat "$d/cur_freq" 2>/dev/null || echo -)" \
        "$(cat "$d/max_freq" 2>/dev/null || echo -)" \
        "$(cat "$d/governor" 2>/dev/null || echo -)"
done
fin

say "渲染器（判断是不是软件渲染）"
if have glxinfo; then
    glxinfo -B 2>/dev/null | grep -Ei 'renderer|OpenGL version|Device:|Accelerated' || echo 'glxinfo 无输出'
else
    echo 'glxinfo 未装（可选: sudo apt install -y mesa-utils）'
fi
if have eglinfo; then eglinfo 2>/dev/null | grep -Ei 'renderer|vendor|Device' | head -10; fi
cat1 /sys/kernel/debug/dri/0/name
dmesg 2>/dev/null | grep -iE 'freedreno|msm_dpu|msm_drm|adreno|a[0-9]{3}' | tail -8
fin

# ---------------------------------------------------------------- 显示
say "显示"
for c in /sys/class/drm/card*-*; do
    [ -e "$c/status" ] || continue
    st=$(cat "$c/status" 2>/dev/null)
    [ "$st" = connected ] || continue
    printf 'connector: %s  status=%s enabled=%s\n' "$(basename "$c")" "$st" "$(cat "$c/enabled" 2>/dev/null)"
    if [ -r "$c/modes" ]; then head -3 "$c/modes" | sed 's/^/  mode: /'; fi
done
for b in /sys/class/backlight/*; do
    [ -e "$b" ] || continue
    printf 'backlight %-20s cur=%s max=%s\n' "$(basename "$b")" \
        "$(cat "$b/brightness" 2>/dev/null)" "$(cat "$b/max_brightness" 2>/dev/null)"
done
if have gsettings; then
    printf 'text-scaling-factor : %s\n' "$(gsettings get org.gnome.desktop.interface text-scaling-factor 2>/dev/null)"
    printf 'enable-animations   : %s\n' "$(gsettings get org.gnome.desktop.interface enable-animations 2>/dev/null)"
    printf 'mutter experimental : %s\n' "$(gsettings get org.gnome.mutter experimental-features 2>/dev/null)"
    printf 'scaling-monitor     : %s\n' "$(gsettings get org.gnome.mutter experimental-features 2>/dev/null)"
fi
fin

# ---------------------------------------------------------------- 触摸 / 输入
say "触摸 / 输入设备"
if have libinput; then
    libinput list-devices 2>/dev/null | grep -E '^(Device|Kernel|Capabilities|Size|  [A-Z])' | head -80
else
    echo 'libinput 未装（可选: sudo apt install -y libinput-tools）'
    ls /dev/input/by-path/ 2>/dev/null
fi
fin

# ---------------------------------------------------------------- 传感器
say "传感器（旋转 / 自动亮度）"
printf 'iio-sensor-proxy: %s\n' "$(systemctl is-active iio-sensor-proxy 2>/dev/null || echo '未安装')"
if [ -d /sys/bus/iio/devices ]; then
    for d in /sys/bus/iio/devices/iio:device*; do
        [ -e "$d" ] || continue
        printf 'iio %s : %s\n' "$(basename "$d")" "$(cat "$d/name" 2>/dev/null)"
    done
else
    echo '没有 /sys/bus/iio/devices'
fi
if have monitor-sensor; then
    echo '--- monitor-sensor（8 秒采样）---'
    timeout 8 monitor-sensor 2>&1 | head -30
else
    echo 'monitor-sensor 未装（可选: sudo apt install -y iio-sensor-proxy）'
fi
fin

# ---------------------------------------------------------------- 音频
say "音频"
if have aplay; then aplay -l 2>&1 | head -20; else echo 'aplay 未装（alsa-utils）'; fi
if have wpctl; then echo '--- wpctl status ---'; wpctl status 2>&1 | head -35; fi
if have pactl; then echo '--- pactl info ---'; pactl info 2>&1 | head -10; fi
ls /sys/class/sound/ 2>/dev/null | tr '\n' ' '; echo
fin

# ---------------------------------------------------------------- 无线
say "WiFi"
if have nmcli; then nmcli -t device status 2>&1 | head -10; else echo 'nmcli 未装'; fi
if have iw; then iw dev 2>&1 | head -20; fi
if have rfkill; then rfkill list 2>&1 | head -10; fi
lsmod 2>/dev/null | grep -E 'ath12k|ath11k|cfg80211|mac80211' || echo '(没有 ath* 模块加载)'
dmesg 2>/dev/null | grep -iE 'ath12k|wlan|wifi' | tail -12
fin

say "蓝牙"
if have bluetoothctl; then bluetoothctl list 2>&1 | head -5; else echo 'bluetoothctl 未装'; fi
printf 'bluetooth service: %s\n' "$(systemctl is-active bluetooth 2>/dev/null || echo inactive)"
rfkill list bluetooth 2>/dev/null
lsmod 2>/dev/null | grep -i bluetooth
fin

# ---------------------------------------------------------------- 电源
say "电源 / 电池 / 充电"
for p in /sys/class/power_supply/*; do
    [ -e "$p" ] || continue
    printf '%-28s type=%-12s cap=%s status=%s online=%s\n' "$(basename "$p")" \
        "$(cat "$p/type" 2>/dev/null)" \
        "$(cat "$p/capacity" 2>/dev/null || echo -)" \
        "$(cat "$p/status" 2>/dev/null || echo -)" \
        "$(cat "$p/online" 2>/dev/null || echo -)"
done
if have upower; then echo '--- upower ---'; upower -d 2>&1 | grep -E 'Device|state|percentage|time to|energy' | head -20; fi
fin

# ---------------------------------------------------------------- 温度
say "温度"
if have sensors; then sensors 2>&1 | head -30; fi
for z in /sys/class/thermal/thermal_zone*; do
    [ -e "$z" ] || continue
    printf '%-16s %3s C\n' "$(cat "$z/type" 2>/dev/null)" "$(( $(cat "$z/temp" 2>/dev/null || echo 0) / 1000 ))"
done
fin

# ---------------------------------------------------------------- 摄像头 / USB
say "摄像头"
if have v4l2-ctl; then v4l2-ctl --list-devices 2>&1 | head -20; else ls /dev/video* 2>/dev/null || echo '没有 /dev/video*'; fi
fin

say "USB"
if have lsusb; then lsusb 2>&1; fi
fin

# ---------------------------------------------------------------- 卡顿
say "卡顿诊断"
echo '--- 占 CPU 前 10 ---'
ps -eo pid,pcpu,pmem,rss,comm --sort=-pcpu 2>/dev/null | head -11
echo
printf 'gnome-shell 总 RSS : %s KB\n' "$(ps -o rss= -C gnome-shell 2>/dev/null | awk '{s+=$1} END {print (s?s:0)}')"
printf 'gnome-shell 进程数 : %s\n' "$(ps -C gnome-shell --no-headers 2>/dev/null | wc -l)"
echo '--- 近 5 分钟内核报错/掉帧线索 ---'
dmesg 2>/dev/null | grep -iE 'dpu|dsi|timeout|underrun|iommu|fault|reset' | tail -15
echo '--- 当前 GPU 占用 ---'
cat1 /sys/class/kgsl/kgsl-3d0/gpu_busy_percentage
cat1 /sys/class/kgsl/kgsl-3d0/devfreq/cur_freq
fin

printf '\n--- 报告结束 ---\n'
