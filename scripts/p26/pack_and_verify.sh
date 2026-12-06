#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOTFS="${ROOTFS:-/var/cache/ubuntu_kde_build}"
ARCH_MNT="${ARCH_MNT:-/var/cache/arch_mnt}"
WORKSPACE="${WORKSPACE:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
REPO_ARCH="${REPO_ARCH:-$WORKSPACE/caihong-linux-rootfs/rootfs/archlinuxarm}"
RAW_IMG="${RAW_IMG:-/var/cache/ubuntu26_kde_raw.img}"
SPARSE_LOCAL="${SPARSE_LOCAL:-/var/cache/caihong-ubuntu26-kde.ext4.sparse.img}"
SPARSE_OUT="${SPARSE_OUT:-$WORKSPACE/deploy/rootfs/caihong-ubuntu26-rootfs.ext4.sparse.img}"
ADB_PUBKEY="${ADB_PUBKEY:-$HOME/.android/adbkey.pub}"

mkdir -p "$ARCH_MNT" "$(dirname "$SPARSE_OUT")"
if ! mountpoint -q "$ARCH_MNT" && [ -n "${ARCH_RAW:-}" ]; then
    mount -o loop,ro "$ARCH_RAW" "$ARCH_MNT"
fi

umount -lf /var/cache/verify_kde_mnt 2>/dev/null || true

echo "[1/5] Copying caihong-adbd, caihong-npu, DBus policy, and latest Caihong units/scripts..."
# deb 装配模式下没挂 Arch 参考镜像：这些文件来自 caihong-fastrpc / caihong-platform 包
if mountpoint -q "$ARCH_MNT"; then
    cp -a "$ARCH_MNT/usr/lib/caihong-adbd" "$ROOTFS/usr/lib/"
    cp -a "$ARCH_MNT/usr/lib/caihong-npu" "$ROOTFS/usr/lib/"
    cp -a "$ARCH_MNT/usr/lib/libQnnHtp"* "$ROOTFS/usr/lib/"
    cp -a "$ARCH_MNT/usr/share/caihong-npu" "$ROOTFS/usr/share/"
else
    echo "[1/5] 未挂 Arch 参考镜像（deb 装配模式），adbd / NPU 库由包提供"
fi
cp -a "$ARCH_MNT/usr/share/caihong" "$ROOTFS/usr/share/" 2>/dev/null || true
cp -a "$ARCH_MNT/usr/lib/dri/msm_drv_video.so" "$ROOTFS/usr/lib/dri/" 2>/dev/null || true
cp -a "$ARCH_MNT/usr/lib/dri/msm_drv_video.so" "$ROOTFS/usr/lib/aarch64-linux-gnu/dri/" 2>/dev/null || true

# Fix 1: DBus policy for caihong-keyboard.service (org.caihong.Keyboard1)
mkdir -p "$ROOTFS/etc/dbus-1/system.d"
cp -f "$REPO_ARCH/etc/dbus-1/system.d/org.caihong.Keyboard1.conf" "$ROOTFS/etc/dbus-1/system.d/org.caihong.Keyboard1.conf"
sed -i 's/\r$//' "$ROOTFS/etc/dbus-1/system.d/org.caihong.Keyboard1.conf"
chmod 644 "$ROOTFS/etc/dbus-1/system.d/org.caihong.Keyboard1.conf"

# Fix 2: Sync newer Caihong scripts & units from git repo (incl. TimeoutStartSec=120 caihong-hardware-mac)
for f in \
    usr/local/sbin/caihong-flashlight \
    usr/local/sbin/caihong-hardware-mac \
    usr/local/sbin/caihong-keyboard \
    usr/local/sbin/caihong-charge \
    usr/local/sbin/caihong-clean-pogo-kde \
    usr/local/sbin/caihong-fix-kwin-brightness \
    etc/systemd/system/caihong-hardware-mac.service \
    etc/systemd/system/caihong-keyboard.service \
    etc/systemd/system/caihong-charge.service \
    etc/systemd/system/caihong-clean-pogo-kde.service \
    etc/systemd/system/caihong-fix-kwin-brightness.service; do
    if [ -f "$WORKSPACE/scripts/rootfs_overlay/$f" ]; then
        cp -f "$WORKSPACE/scripts/rootfs_overlay/$f" "$ROOTFS/$f"
    else
        cp -f "$REPO_ARCH/$f" "$ROOTFS/$f"
    fi
    sed -i 's/\r$//' "$ROOTFS/$f"
done
cp -f "$WORKSPACE/caihong-linux-rootfs/rootfs/armada/etc/systemd/system/caihong-bluetooth-late-autostart.timer" \
    "$ROOTFS/etc/systemd/system/caihong-bluetooth-late-autostart.timer"
sed -i 's/\r$//' "$ROOTFS/etc/systemd/system/caihong-bluetooth-late-autostart.timer"
chmod 755 \
    "$ROOTFS/usr/local/sbin/caihong-flashlight" \
    "$ROOTFS/usr/local/sbin/caihong-hardware-mac" \
    "$ROOTFS/usr/local/sbin/caihong-keyboard" \
    "$ROOTFS/usr/local/sbin/caihong-charge" \
    "$ROOTFS/usr/local/sbin/caihong-clean-pogo-kde" \
    "$ROOTFS/usr/local/sbin/caihong-fix-kwin-brightness"
chmod 644 "$ROOTFS/etc/systemd/system/caihong-"*.service "$ROOTFS/etc/systemd/system/caihong-"*.timer 2>/dev/null || true

sed -i 's/\r$//' "$WORKSPACE/scripts/patch_hardware_mac_btmgmt.py"
python3 "$WORKSPACE/scripts/patch_hardware_mac_btmgmt.py" "$ROOTFS/usr/local/sbin/caihong-hardware-mac"

# Fix 3: Rewrite 'alarm' -> 'ubuntu' in KDE & ADB configs, and install /home/ubuntu/.android/adb_keys
sed -i \
    -e 's#/home/alarm#/home/ubuntu#g' \
    -e 's/machine=alarm@/machine=ubuntu@/g' \
    -e 's/-o alarm -g alarm/-o ubuntu -g ubuntu/g' \
    -e 's/chown alarm:alarm/chown ubuntu:ubuntu/g' \
    -e 's/alarm user/ubuntu user/g' \
    -e 's/^User=alarm$/User=ubuntu/' \
    -e 's/^Group=alarm$/Group=ubuntu/' \
    -e 's/^Environment=ADBD_USER=alarm$/Environment=ADBD_USER=ubuntu/' \
    "$ROOTFS/etc/systemd/system/caihong-clean-pogo-kde.service" \
    "$ROOTFS/usr/local/sbin/caihong-clean-pogo-kde" \
    "$ROOTFS/etc/systemd/system/caihong-fix-kwin-brightness.service" \
    "$ROOTFS/usr/local/sbin/caihong-fix-kwin-brightness" \
    "$ROOTFS/etc/systemd/system/caihong-adbd.service.d/20-user.conf"

if [ -n "$ADB_PUBKEY" ] && [ -f "$ADB_PUBKEY" ]; then
    mkdir -p "$ROOTFS/home/ubuntu/.android" "$ROOTFS/data/misc/adb" "$ROOTFS/root/.android"
    cat "$ADB_PUBKEY" > "$ROOTFS/home/ubuntu/.android/adb_keys"
    cat "$ADB_PUBKEY" > "$ROOTFS/data/misc/adb/adb_keys"
    cat "$ADB_PUBKEY" > "$ROOTFS/root/.android/adbkey.pub"
    sed -i 's/\r$//' "$ROOTFS/home/ubuntu/.android/adb_keys" "$ROOTFS/data/misc/adb/adb_keys" "$ROOTFS/root/.android/adbkey.pub"
    chmod 600 "$ROOTFS/home/ubuntu/.android/adb_keys" "$ROOTFS/data/misc/adb/adb_keys" "$ROOTFS/root/.android/adbkey.pub"
    chroot "$ROOTFS" chown -R ubuntu:ubuntu /home/ubuntu/.android
fi

# Fix 4: Ubuntu installs resize2fs, hostapd, and dnsmasq in /usr/sbin (not /usr/bin)
sed -i 's#/usr/bin/resize2fs#/usr/sbin/resize2fs#g' \
    "$ROOTFS/etc/systemd/system/caihong-grow-rootfs.service"
sed -i \
    -e 's#/usr/bin/hostapd#/usr/sbin/hostapd#g' \
    -e 's#/usr/bin/dnsmasq#/usr/sbin/dnsmasq#g' \
    "$ROOTFS/etc/systemd/system/caihong-hotspot.service"

# ---------------------------------------------------------------------------
# Fix 5: 设备层补齐（对齐上游 caihong-platform 的 rootfs/archlinuxarm 全量默认值）
#
# 上游把整棵 rootfs/archlinuxarm 打进 caihong-platform 包，所以那份 git 树就是
# 「已确认可用」的设备层真源。我们之前只挑了零星几个 unit，导致充电阈值恢复、
# 触摸矩阵校正、手电筒面板部件、关机超时这些都没进镜像。
# ---------------------------------------------------------------------------
PLASMA6=0
if [ -f "$ROOTFS/usr/share/wayland-sessions/plasma.desktop" ]; then
    PLASMA6=1
fi

# 5.1 触摸 / 手写笔矩阵校正。之前按「GNOME 专用」删掉了，但上游 KDE 树一直保留：
#     它只在输出画幅与 3000x2120 面板比例不一致（黑边/居中缩放）时才重算
#     calibrationMatrix，原生分辨率下是空操作，留着不亏。
for f in \
    usr/local/sbin/caihong-display-input \
    etc/systemd/user/caihong-display-input.service \
    etc/xdg/autostart/caihong-display-input.desktop; do
    [ -f "$REPO_ARCH/$f" ] || continue
    mkdir -p "$ROOTFS/$(dirname "$f")"
    cp -f "$REPO_ARCH/$f" "$ROOTFS/$f"
    sed -i \
        -e 's#/home/alarm#/home/ubuntu#g' \
        -e 's/-o alarm -g alarm/-o ubuntu -g ubuntu/g' \
        -e 's/chown alarm:alarm/chown ubuntu:ubuntu/g' \
        -e 's/^User=alarm$/User=ubuntu/' \
        "$ROOTFS/$f"
done
if [ -f "$ROOTFS/usr/local/sbin/caihong-display-input" ]; then
    chmod 755 "$ROOTFS/usr/local/sbin/caihong-display-input"
    chmod 644 "$ROOTFS/etc/systemd/user/caihong-display-input.service" 2>/dev/null || true
    chmod 644 "$ROOTFS/etc/xdg/autostart/caihong-display-input.desktop" 2>/dev/null || true
    mkdir -p "$ROOTFS/home/ubuntu/.config/systemd/user/graphical-session.target.wants"
    ln -sf /etc/systemd/user/caihong-display-input.service \
        "$ROOTFS/home/ubuntu/.config/systemd/user/graphical-session.target.wants/caihong-display-input.service"
    # 宿主机上没有 ubuntu 用户（runner 是 runner），必须 chroot 进去改属主
    chroot "$ROOTFS" chown -R ubuntu:ubuntu /home/ubuntu/.config/systemd
fi

# 5.2 充电：caihong-charge 的脚本和 unit 一直都在，但从没 enable，所以
#     `caihong charge limit 20 80 --save` 保存的阈值重启就丢。这里补 enable，
#     同时把上游可选的 autocharge 守护进程带上并【保持关闭】：镜像绝不自己限充。
for f in \
    usr/local/sbin/caihong-autocharge \
    etc/caihong-autocharge.json \
    etc/systemd/system/caihong-autocharge.service; do
    [ -f "$REPO_ARCH/$f" ] || continue
    mkdir -p "$ROOTFS/$(dirname "$f")"
    cp -f "$REPO_ARCH/$f" "$ROOTFS/$f"
    sed -i 's/\r$//' "$ROOTFS/$f"
done
if [ -f "$ROOTFS/usr/local/sbin/caihong-autocharge" ]; then
    chmod 755 "$ROOTFS/usr/local/sbin/caihong-autocharge"
fi
chmod 644 "$ROOTFS/etc/caihong-autocharge.json" 2>/dev/null || true
chmod 644 "$ROOTFS/etc/systemd/system/caihong-autocharge.service" 2>/dev/null || true
mkdir -p "$ROOTFS/etc/systemd/system/multi-user.target.wants"
ln -sf /etc/systemd/system/caihong-charge.service \
    "$ROOTFS/etc/systemd/system/multi-user.target.wants/caihong-charge.service"
rm -f "$ROOTFS/etc/systemd/system/multi-user.target.wants/caihong-autocharge.service"
# 镜像里绝不预置已保存的限充配置：首次开机必须是原厂充电策略
rm -f "$ROOTFS/etc/caihong-charge.json"

# 5.3 关机/重启不再吊死：gunyah_wdt 只认 <=32s，上游把 watchdog 压到 25s，
#     另外给 stop / job 加了 30s / 60s 硬上限。
for f in \
    etc/systemd/system.conf.d/10-caihong-reboot-watchdog.conf \
    etc/systemd/system.conf.d/10-caihong-shutdown-timeouts.conf \
    etc/systemd/system/service.d/10-caihong-stop-timeout.conf \
    etc/systemd/system/poweroff.target.d/10-caihong-job-timeout.conf \
    etc/systemd/system/reboot.target.d/10-caihong-job-timeout.conf \
    etc/systemd/user/app.slice.d/50-caihong-scheduling.conf \
    etc/systemd/user/background.slice.d/50-caihong-scheduling.conf \
    etc/systemd/user/session.slice.d/50-caihong-scheduling.conf; do
    [ -f "$REPO_ARCH/$f" ] || continue
    mkdir -p "$ROOTFS/$(dirname "$f")"
    cp -f "$REPO_ARCH/$f" "$ROOTFS/$f"
done

# 5.4 手电筒改成 Plasma 面板小部件（metadata 要求 Plasma API >= 6.0，只在 6 上装）。
#     首登助手用 plasmashell 的 evaluateScript 把部件挂到面板，带 marker 不会重复添加。
if [ "$PLASMA6" = 1 ] && [ -d "$REPO_ARCH/usr/share/plasma/plasmoids/org.ahaan.flashlight" ]; then
    mkdir -p "$ROOTFS/usr/share/plasma/plasmoids"
    cp -a "$REPO_ARCH/usr/share/plasma/plasmoids/org.ahaan.flashlight" \
        "$ROOTFS/usr/share/plasma/plasmoids/"
    chown -R 0:0 "$ROOTFS/usr/share/plasma/plasmoids/org.ahaan.flashlight" 2>/dev/null || true
    for f in \
        usr/local/sbin/caihong-flashlight-panel \
        etc/xdg/autostart/caihong-flashlight-panel.desktop; do
        [ -f "$REPO_ARCH/$f" ] || continue
        mkdir -p "$ROOTFS/$(dirname "$f")"
        cp -f "$REPO_ARCH/$f" "$ROOTFS/$f"
        sed -i \
            -e 's#/home/alarm#/home/ubuntu#g' \
            -e 's/-o alarm -g alarm/-o ubuntu -g ubuntu/g' \
            "$ROOTFS/$f"
    done
    chmod 755 "$ROOTFS/usr/local/sbin/caihong-flashlight-panel" 2>/dev/null || true
    chmod 644 "$ROOTFS/etc/xdg/autostart/caihong-flashlight-panel.desktop" 2>/dev/null || true
fi

# 5.4b 手电筒 sysfs 授权：caihong-flashlight 直接读写 /sys/class/leds/*:flash/brightness，
#      上游靠这条 udev 规则把节点交给 video 组（ubuntu 已在 video 组），
#      少了它面板部件点灯只会拿到 permission denied。
if [ -f "$REPO_ARCH/usr/lib/udev/rules.d/99-caihong-flashlight.rules" ]; then
    mkdir -p "$ROOTFS/usr/lib/udev/rules.d"
    cp -f "$REPO_ARCH/usr/lib/udev/rules.d/99-caihong-flashlight.rules" \
        "$ROOTFS/usr/lib/udev/rules.d/99-caihong-flashlight.rules"
    sed -i 's/\r$//' "$ROOTFS/usr/lib/udev/rules.d/99-caihong-flashlight.rules"
    chmod 644 "$ROOTFS/usr/lib/udev/rules.d/99-caihong-flashlight.rules"
fi

# 5.5 自动亮度：build 阶段跑过一次，这里在脚本/路径都就位后再跑一遍（幂等：
#     已有原厂曲线会直接跳过），保证 kwinoutputconfig.json 里一定带自动亮度。
chroot "$ROOTFS" /usr/local/sbin/caihong-fix-kwin-brightness || true

# 5.5b 手写笔：上游那套 pen 协议层（pair / autoconnect / charge）我们一个都没带，
#      所以蓝牙能连上但笔连不上扫描模式。全量拷进去并 enable 定时器。
for f in \
    usr/local/sbin/caihong-pen-pair \
    usr/local/sbin/caihong-pen-autoconnect \
    usr/local/sbin/caihong-pen-charge \
    etc/caihong-pen.json \
    etc/systemd/system/caihong-pen-pair.service \
    etc/systemd/system/caihong-pen-pair.timer \
    etc/systemd/system/caihong-pen-autoconnect.service \
    etc/systemd/system/caihong-pen-autoconnect.timer \
    etc/systemd/system/caihong-pen-charge.service \
    etc/systemd/system/caihong-pen-charge.timer; do
    [ -f "$REPO_ARCH/$f" ] || continue
    mkdir -p "$ROOTFS/$(dirname "$f")"
    cp -f "$REPO_ARCH/$f" "$ROOTFS/$f"
    sed -i 's/\r$//' "$ROOTFS/$f"
    case "$f" in
        usr/local/sbin/*) chmod 755 "$ROOTFS/$f" ;;
        *) chmod 644 "$ROOTFS/$f" ;;
    esac
done
mkdir -p "$ROOTFS/etc/systemd/system/timers.target.wants"
for t in \
    caihong-pen-pair.timer \
    caihong-pen-autoconnect.timer \
    caihong-pen-charge.timer; do
    [ -f "$ROOTFS/etc/systemd/system/$t" ] || continue
    ln -sf "/etc/systemd/system/$t" "$ROOTFS/etc/systemd/system/timers.target.wants/$t"
done

# 5.6 预装浏览器：官方 Google Chrome（arm64）。Google 从 2025 起发 arm64 构建，
#     dl.google.com 上 google-chrome-stable_current_arm64.deb 是 142 MB 的真 deb（不是壳）。
#     Ubuntu 源里的 chromium / firefox 全是 snap 过渡包（Pre-Depends: snapd），chroot 里
#     装不出来，所以这里只走官方 deb；Falkon（Qt 原生）继续留着兜底，Epiphany 也留着
#     （verify 会断言它存在，删了要多改一处，先不折腾）。
if [ ! -x "$ROOTFS/usr/bin/falkon" ]; then
    mount -t proc proc "$ROOTFS/proc" 2>/dev/null || true
    # 不再 bind 宿主 /dev：chroot 里的 deb postinst 会把宿主 /dev/null 改成不可写，
    # 之后 workflow 里所有 >/dev/null 都 Permission denied（#41 发布步骤死在这）。
    # 沿用 build_rootfs.sh 造好的最小设备集，缺了才补。
    [ -c "$ROOTFS/dev/null" ]    || mknod -m 666 "$ROOTFS/dev/null" c 1 3 || true
    [ -c "$ROOTFS/dev/urandom" ] || mknod -m 666 "$ROOTFS/dev/urandom" c 1 9 || true
    [ -d "$ROOTFS/dev/pts" ]     || install -d -m 0755 "$ROOTFS/dev/pts"
    mount --bind /dev/pts "$ROOTFS/dev/pts" 2>/dev/null || true
    mount --bind /sys "$ROOTFS/sys" 2>/dev/null || true
    # chroot 里的 /etc/resolv.conf 是指向 /run/systemd/resolve/stub-resolv.conf 的
    # 符号链接，而镜像里那个文件不存在（/run 是空的）。cp -f 会顺着链接写进不存在的
    # 目录而静默失败，于是 apt 报 Temporary failure resolving 'ports.ubuntu.com'。
    # 这里先摘掉链接换成真实文件，装完再把原链接还原（verify 要求它是链接）。
    resolv_target="$(readlink "$ROOTFS/etc/resolv.conf" 2>/dev/null || true)"
    rm -f "$ROOTFS/etc/resolv.conf"
    if [ -s /etc/resolv.conf ]; then
        cp -f /etc/resolv.conf "$ROOTFS/etc/resolv.conf"
    fi
    if [ ! -s "$ROOTFS/etc/resolv.conf" ] || grep -qE '^nameserver (127\.|::1)' "$ROOTFS/etc/resolv.conf"; then
        printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' >> "$ROOTFS/etc/resolv.conf"
    fi
    echo "chroot DNS: $(tr '\n' ' ' < "$ROOTFS/etc/resolv.conf")"
    chroot "$ROOTFS" bash -c 'apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends epiphany-browser falkon' \
        || echo "[WARN] 浏览器安装失败（构建不因此中止）"

    # --- 官方 Chrome arm64 ---
    # 走 dpkg -i 而不是解包，让 postinst 自己建 chrome-sandbox 的 setuid 位和 apt 源；
    # 缺依赖用 apt-get install -f 兜。装不上只 WARN（Falkon 还能用），装上了就设为默认。
    CHROME_URL="${CHROME_URL:-https://dl.google.com/linux/direct/google-chrome-stable_current_arm64.deb}"
    CHROME_DEB_IN_ROOTFS="/tmp/$(basename "$CHROME_URL")"
    if curl -fL --retry 3 -o "$ROOTFS$CHROME_DEB_IN_ROOTFS" "$CHROME_URL"; then
        chroot "$ROOTFS" bash -c "DEBIAN_FRONTEND=noninteractive dpkg -i '$CHROME_DEB_IN_ROOTFS'" \
            || echo "[WARN] chrome dpkg -i 报错，继续用 install -f 补依赖"
        chroot "$ROOTFS" bash -c 'DEBIAN_FRONTEND=noninteractive apt-get install -f -y --no-install-recommends' \
            || echo "[WARN] chrome 依赖补齐失败"
        rm -f "$ROOTFS$CHROME_DEB_IN_ROOTFS"
        if [ -x "$ROOTFS/opt/google/chrome/google-chrome" ]; then
            chmod 4755 "$ROOTFS/opt/google/chrome/chrome-sandbox" 2>/dev/null || true
            # 真依赖自检：缺库这一刻就红，不用等刷完机点了图标才发现
            if chroot "$ROOTFS" /opt/google/chrome/google-chrome --version >/dev/null 2>&1; then
                echo "浏览器：Google Chrome 已安装并把默认浏览器指向它"
            else
                echo "[WARN] chrome 装上了但 --version 跑不起来（多半缺库）"
            fi
        else
            echo "[WARN] chrome 没装上（官方 deb 解出来没有 /opt/google/chrome）"
        fi
    else
        echo "[WARN] 下载 chrome arm64 deb 失败"
    fi

    # U 盘：NTFS 走 ntfs-3g（内核没开 ntfs3），FAT32 由 dosfstools 覆盖，
    # exFAT 需要内核 CONFIG_EXFAT_FS（当前 caihong_defconfig 没开，装 exfatprogs 备用）。
    # python3-pyqt6 是控制中心的运行时依赖；pulseaudio-utils 提供 pactl，
    # 排查音频时 KDE 设置里的「测试」按钮和脚本都要用它。
    chroot "$ROOTFS" bash -c 'DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ntfs-3g exfatprogs mtools python3-pyqt6 pulseaudio-utils' \
        || echo "[WARN] 存储/控制中心依赖安装失败（构建不因此中止）"
    chroot "$ROOTFS" apt-get clean >/dev/null 2>&1 || true
    rm -rf "$ROOTFS/var/lib/apt/lists/"* 2>/dev/null || true
    rm -f "$ROOTFS/etc/resolv.conf"
    ln -sf "${resolv_target:-/run/systemd/resolve/stub-resolv.conf}" "$ROOTFS/etc/resolv.conf"
    umount -lf "$ROOTFS/dev" 2>/dev/null || true
    umount -lf "$ROOTFS/sys" 2>/dev/null || true
    umount -lf "$ROOTFS/proc" 2>/dev/null || true
    for b in falkon epiphany; do
        [ -x "$ROOTFS/usr/bin/$b" ] && echo "浏览器：已预装 $b（兜底）"
    done
    # 默认浏览器：Chrome 在就指 Chrome，否则退回 Epiphany（旧的兜底行为）
    if [ -x "$ROOTFS/opt/google/chrome/google-chrome" ]; then
        chroot "$ROOTFS" bash -c 'command -v xdg-settings >/dev/null && xdg-settings set default-web-browser google-chrome.desktop' \
            || echo "[WARN] 默认浏览器设置失败（构建不因此中止）"
    else
        chroot "$ROOTFS" bash -c 'command -v xdg-settings >/dev/null && xdg-settings set default-web-browser org.gnome.Epiphany.desktop' \
            || echo "[WARN] 默认浏览器设置失败（构建不因此中止）"
    fi
fi

# 5.7 音频路由 / 控制中心 / fcitx5 字号（rootfs 内补齐，不改上游包）
echo "[1/5] Installing audio routing, control center and fcitx5 defaults..."
install -m 0755 "$WORKSPACE/assets/audio/caihong-audio-route" "$ROOTFS/usr/local/bin/caihong-audio-route"
cat << 'EOF' > "$ROOTFS/etc/systemd/system/caihong-audio-route.service"
[Unit]
Description=Caihong speaker routing (UCM profile has no device section)
After=sound.target alsa-restore.service
Wants=alsa-restore.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStartPre=/bin/sleep 2
ExecStart=/usr/local/bin/caihong-audio-route

[Install]
WantedBy=multi-user.target
EOF
chmod 644 "$ROOTFS/etc/systemd/system/caihong-audio-route.service"
mkdir -p "$ROOTFS/etc/systemd/system/multi-user.target.wants"
ln -sf /etc/systemd/system/caihong-audio-route.service \
    "$ROOTFS/etc/systemd/system/multi-user.target.wants/caihong-audio-route.service"

# 5.7a 控制中心：充电 / 性能 / 显示 / 工具 四板块合一，取代原来散落的
#      charge / camera / flashlight / switch-to-android 四个桌面图标。
install -m 0755 "$WORKSPACE/assets/control-center/caihong-ctl" "$ROOTFS/usr/local/bin/caihong-ctl"
install -m 0755 "$WORKSPACE/assets/control-center/caihong-control-center" \
    "$ROOTFS/usr/local/bin/caihong-control-center"
# 同一份 C 源码编出来的「只写 attribute」版本。caihong-switch 调它，绝不调 qbootctl -s：
# 上游 -s 会连带调 gpt_utils_set_xbl_boot_partition() -> set_boot_lun()，切 UFS boot LUN；
# 本机 xbl 是普通 GPT 分区，那一刀会让设备落 fastboot。这里靠链接期 --wrap 把那个函数
# 换成空实现，只留「写 slot attribute」这一半。构建机就是 aarch64，直接编译即可。
SLOTCTL_SRC="$WORKSPACE/android_switcher/app/src/main/cpp"
if command -v cc >/dev/null 2>&1; then
    SLOTCTL_TMP="$(mktemp -d)/caihong-slotctl"
    if cc -O2 -Wl,--wrap=gpt_utils_set_xbl_boot_partition -o "$SLOTCTL_TMP" \
        "$SLOTCTL_SRC/caihong_slotctl.c" "$SLOTCTL_SRC/bootctrl_impl.c" \
        "$SLOTCTL_SRC/gpt-utils.c" "$SLOTCTL_SRC/ufs-bsg.c" "$SLOTCTL_SRC/crc32.c"; then
        install -m 0755 "$SLOTCTL_TMP" "$ROOTFS/usr/local/bin/caihong-slotctl"
        echo "5.7a2: caihong-slotctl 已编译并装入 rootfs"
    else
        echo "5.7a2: !!! caihong-slotctl 编译失败" >&2
        [ "${REQUIRE_SLOTCTL:-0}" = 1 ] && exit 1
    fi
else
    echo "5.7a2: !!! 构建机没有 cc，caihong-slotctl 无法编译" >&2
    [ "${REQUIRE_SLOTCTL:-0}" = 1 ] && exit 1
fi
install -d -m 0755 "$ROOTFS/usr/share/polkit-1/rules.d"
install -m 0644 "$WORKSPACE/assets/control-center/50-caihong-ctl.rules" \
    "$ROOTFS/usr/share/polkit-1/rules.d/50-caihong-ctl.rules"
install -m 0644 "$WORKSPACE/assets/control-center/caihong-control-center.desktop" \
    "$ROOTFS/usr/share/applications/caihong-control-center.desktop"

# 旧入口全部撤掉（含桌面图标）。控制中心里的「工具」板块已经能开相机、手电筒、
# 切 Android；switch-to-android.desktop 留着（工具板块用 gio launch 调它），
# 但桌面上不再放图标。
rm -f "$ROOTFS/usr/share/applications/caihong-charge.desktop" \
      "$ROOTFS/usr/share/applications/caihong-camera.desktop" \
      "$ROOTFS/usr/share/applications/caihong-flashlight.desktop" \
      "$ROOTFS/usr/share/polkit-1/rules.d/50-caihong-charge.rules" \
      "$ROOTFS/usr/local/bin/caihong-charge-mode" \
      "$ROOTFS/usr/local/bin/caihong-charge-panel" \
      "$ROOTFS/home/ubuntu/Desktop/caihong-charge.desktop" \
      "$ROOTFS/home/ubuntu/Desktop/caihong-camera.desktop" \
      "$ROOTFS/home/ubuntu/Desktop/caihong-flashlight.desktop" \
      "$ROOTFS/home/ubuntu/Desktop/caihong-switch-to-android.desktop"

# 5.7a2 双系统互切：Linux -> Android（slot A）
#   Android 侧是 CaihongSwitcher.apk 切到 slot B；Linux 侧就用这条命令切回 slot A。
#   桌面入口我们自己装一份（上游 archlinuxarm 树里那份 Exec 不确定，覆盖掉更安全），
#   控制中心的「切换到 Android」也是 gio launch 这个 .desktop。
install -m 0755 "$WORKSPACE/assets/switcher/caihong-switch" \
    "$ROOTFS/usr/local/bin/caihong-switch"
install -d -m 0755 "$ROOTFS/usr/share/polkit-1/rules.d"
install -m 0644 "$WORKSPACE/assets/switcher/51-caihong-switch.rules" \
    "$ROOTFS/usr/share/polkit-1/rules.d/51-caihong-switch.rules"
install -m 0644 "$WORKSPACE/assets/switcher/caihong-switch-to-android.desktop" \
    "$ROOTFS/usr/share/applications/caihong-switch-to-android.desktop"

# 每次开机把当前槽标成 successful。不做这件事，A/B 的 bootcontrol 会一直认为
# Linux 槽「未验证成功」，几次之后 ABL 就把它标 unbootable，只能 fastboot 救回来。
cat << 'EOF' > "$ROOTFS/etc/systemd/system/caihong-boot-mark.service"
[Unit]
Description=Mark the current A/B slot as boot successful
ConditionPathExists=/usr/local/sbin/qbootctl

[Service]
Type=oneshot
# UFS BSG 写 GPT 偶发失败不该拖累开机
ExecStart=/bin/sh -c '/usr/local/sbin/qbootctl -m || true'
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
chmod 644 "$ROOTFS/etc/systemd/system/caihong-boot-mark.service"
ln -sf /etc/systemd/system/caihong-boot-mark.service \
    "$ROOTFS/etc/systemd/system/multi-user.target.wants/caihong-boot-mark.service"

install -d -m 0755 "$ROOTFS/etc/xdg/fcitx5/conf"
install -m 0644 "$WORKSPACE/assets/fcitx5/classicui.conf" \
    "$ROOTFS/etc/xdg/fcitx5/conf/classicui.conf"

# 5.7b 笔杆键 / 背光默认 15% / 开机亮度回填 / powerdevil 空闲降亮息屏 / RTC 回写
bash "$WORKSPACE/scripts/caihong_extras_install.sh" "$ROOTFS"

# 5.7c power-profiles-daemon：宿主编译（带 qcom cpufreq 驱动）后 DESTDIR 灌进 rootfs，
#      失败必须中止——只有两档的 ppd 比没有更糟（用户以为切了 performance）。
bash "$WORKSPACE/scripts/install_caihong_ppd.sh" "$ROOTFS"

cat << 'EOF' > "$ROOTFS/etc/ld.so.conf.d/caihong.conf"
/usr/local/lib
/usr/local/lib/caihong-ssc
/usr/lib/caihong-adbd
/usr/lib/caihong-npu
/usr/lib/caihong-npu/qnn
/usr/lib
EOF
chroot "$ROOTFS" ldconfig

rm -rf "$ROOTFS/run/"* "$ROOTFS/tmp/"* 2>/dev/null || true
: > "$ROOTFS/etc/machine-id"

echo "[2/5] Packing ext4 image（照抄上游 package-armada-rootfs.sh：小镜像 → loop → rsync → e2fsck）..."
rm -f "$RAW_IMG" "$SPARSE_LOCAL"
used_bytes=$(du -sx --block-size=1 "$ROOTFS" | awk 'NR == 1 { print $1 }')
# 尺寸规则与上游 Osilvfe/caihong-linux-rootfs 完全一致：
#   余量 = max(实际占用 * 25%, 2048 MiB)，再向上取整到 256 MiB。
# 得到的是「小镜像」，开机由 caihong-grow-rootfs 用 resize2fs 扩到整分区 ——
# 这条路径在上游镜像上长期跑得住，所以不自造「整分区大镜像」：那样刷机时
# 设备端要把 93 GiB 全写成零，纯属浪费时间和闪存寿命。
IMAGE_SLACK_PERCENT="${IMAGE_SLACK_PERCENT:-25}"
IMAGE_MIN_FREE_MIB="${IMAGE_MIN_FREE_MIB:-2048}"
percent_free=$((used_bytes * IMAGE_SLACK_PERCENT / 100))
minimum_free=$((IMAGE_MIN_FREE_MIB * 1024 * 1024))
if [ "$percent_free" -lt "$minimum_free" ]; then
    free_bytes=$minimum_free
else
    free_bytes=$percent_free
fi
required_bytes=$((used_bytes + free_bytes))
round_bytes=$((256 * 1024 * 1024))
image_bytes=$(((required_bytes + round_bytes - 1) / round_bytes * round_bytes))
truncate -s "$image_bytes" "$RAW_IMG"
# 镜像必须由内核写（mkfs → mount -o loop → rsync）：mkfs -d 用 e2fsprogs 用户态灌树，
# 会把未初始化组的零占位位图原样留在盘上，配合事后打 sparse 补丁就容易出
# bg 32 bad block bitmap checksum 这类事故。上游全程不碰 mkfs -d、也不打 sparse 补丁。
# ---- 普通用户名（main.yml 的 USER_NAME；非 ubuntu 时在打镜像前改名）----
if [ "${USER_NAME:-ubuntu}" != "ubuntu" ]; then
    bash "$(dirname "$0")/../rename_user.sh" "$ROOTFS" "$USER_NAME"
fi

mkfs.ext4 -q -F -L linux -m 0 \
    -E lazy_itable_init=0,lazy_journal_init=0 \
    "$RAW_IMG"
PACK_MNT="${PACK_MNT:-/var/cache/caihong_pack_mnt}"
mkdir -p "$PACK_MNT"
mount -o loop "$RAW_IMG" "$PACK_MNT"
rsync -aHAX --numeric-ids "$ROOTFS/" "$PACK_MNT/"
sync -f "$PACK_MNT"
umount "$PACK_MNT"

# （heal 已移到文件末尾，统一收尾）
rmdir "$PACK_MNT" 2>/dev/null || true

# 上游只跑一遍 e2fsck -fy；这里多一条「修不动就中止」（rc>1 才是真故障，rc=1 是已修好）。
fsck_rc=0
e2fsck -fy "$RAW_IMG" >/dev/null 2>&1 || fsck_rc=$?
if [ "$fsck_rc" -gt 1 ]; then
    echo "[FATAL] e2fsck 修不动这个镜像（rc=$fsck_rc），不能发出去"
    exit 1
fi
echo "ext4 逻辑大小: ${image_bytes} 字节（开机 resize2fs 再扩到整分区）"

if [ "$(blkid -s LABEL -o value "$RAW_IMG")" != "linux" ]; then
    echo "[FATAL] 生成的 ext4 镜像没有 LABEL=linux"
    exit 1
fi

echo "[3/5] Converting to Android sparse image..."
img2simg "$RAW_IMG" "$SPARSE_LOCAL"

echo "[4/5] Copying verified sparse image to Windows output path..."
cp -f "$SPARSE_LOCAL" "$SPARSE_OUT"

echo "[5/5] Running full verification..."
sed -i 's/\r$//' "$WORKSPACE/scripts/p26/verify_rootfs.sh"
# 必须盯刚产出的那个文件：profile 里的 SPARSE_IMG 是裸名，从仓库根解析会命中
# build 阶段留在 CWD 的同名中间镜像（块布局不同），报出来的错会完全指向错的方向。
export SPARSE_IMG="$SPARSE_OUT"
echo "verify target: $SPARSE_IMG"
bash "$WORKSPACE/scripts/p26/verify_rootfs.sh"

# ---- END OF pack_and_verify: cleanup ----
# 本脚本在 chroot 里跑过 deb postinst，可能把宿主 /dev/null 改坏；
# 同时把 chroot 的设备挂载点解干净，让 workflow 能直接 rm -rf 构建树。
for _m in "$ROOTFS/dev/pts" "$ROOTFS/dev" "$ROOTFS/sys" "$ROOTFS/proc"; do
    [ -n "${_m:-}" ] && umount -lf "$_m" || true
done
# 无条件重建：本脚本以 root 跑，[ -w /dev/null ] 对 root 恒真，
# 所以按 -w 判断会漏修——而真正做重定向的是非 root 的 runner shell，
# /dev/null 一旦不是 666 就会 “Permission denied”（#41/#43 都死在这）。
rm -f /dev/null
mknod -m 666 /dev/null c 1 3 || true
chmod 666 /dev/null || true
ls -l /dev/null
