#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOTFS="${ROOTFS:-/var/cache/ubuntu_kde_build}"
ARCH_MNT="${ARCH_MNT:-/var/cache/arch_mnt}"
WORKSPACE="${WORKSPACE:-$(cd "$SCRIPT_DIR/.." && pwd)}"
REPO_ARCH="${REPO_ARCH:-$WORKSPACE/caihong-linux-rootfs/rootfs/archlinuxarm}"
RAW_IMG="${RAW_IMG:-/var/cache/ubuntu24_kde_raw.img}"
SPARSE_LOCAL="${SPARSE_LOCAL:-/var/cache/caihong-ubuntu24-kde.ext4.sparse.img}"
SPARSE_OUT="${SPARSE_OUT:-$WORKSPACE/deploy/rootfs/caihong-ubuntu24-rootfs.ext4.sparse.img}"
ADB_PUBKEY="${ADB_PUBKEY:-$HOME/.android/adbkey.pub}"
# linux 分区固定 0x17486FB000 = 99999526912 字节（100 GB 十进制口径，与 flash 脚本一致）

mkdir -p "$ARCH_MNT" "$(dirname "$SPARSE_OUT")"
if ! mountpoint -q "$ARCH_MNT" && [ -n "${ARCH_RAW:-}" ]; then
    mount -o loop,ro "$ARCH_RAW" "$ARCH_MNT"
fi

umount -lf /var/cache/verify_kde_mnt 2>/dev/null || true

echo "[1/5] Copying caihong-adbd, caihong-npu, DBus policy, and latest Caihong units/scripts..."
cp -a "$ARCH_MNT/usr/lib/caihong-adbd" "$ROOTFS/usr/lib/"
cp -a "$ARCH_MNT/usr/lib/caihong-npu" "$ROOTFS/usr/lib/"
cp -a "$ARCH_MNT/usr/lib/libQnnHtp"* "$ROOTFS/usr/lib/"
cp -a "$ARCH_MNT/usr/share/caihong-npu" "$ROOTFS/usr/share/"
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
#      所以蓝牙能连上但笔连不上扫掳模式。全量拷进去并 enable 定时器。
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

# 5.6 预装浏览器：Falkon（Qt/KDE 原生，arm64 有真 deb）。Firefox / Chromium
#     在 24.04+ 只剩 snap 壳子，chroot 里根本装不出来，所以不用它们。
if [ ! -x "$ROOTFS/usr/bin/falkon" ]; then
    mount -t proc proc "$ROOTFS/proc" 2>/dev/null || true
    mount --bind /dev "$ROOTFS/dev" 2>/dev/null || true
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
    chroot "$ROOTFS" bash -c 'apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends falkon' \
        || echo "[WARN] falkon 安装失败（构建不因此中止）"
    chroot "$ROOTFS" apt-get clean >/dev/null 2>&1 || true
    rm -rf "$ROOTFS/var/lib/apt/lists/"* 2>/dev/null || true
    rm -f "$ROOTFS/etc/resolv.conf"
    ln -sf "${resolv_target:-/run/systemd/resolve/stub-resolv.conf}" "$ROOTFS/etc/resolv.conf"
    umount -lf "$ROOTFS/dev" 2>/dev/null || true
    umount -lf "$ROOTFS/sys" 2>/dev/null || true
    umount -lf "$ROOTFS/proc" 2>/dev/null || true
    if [ -x "$ROOTFS/usr/bin/falkon" ]; then
        echo "浏览器：已预装 falkon"
    fi
fi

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

echo "[2/5] Packing ext4 image（对齐上游：mkfs → loop 挂载 → rsync 灌入 → e2fsck）..."
rm -f "$RAW_IMG" "$SPARSE_LOCAL"
used_bytes=$(du -sx --block-size=1 "$ROOTFS" | awk 'NR == 1 { print $1 }')
required_bytes=$((used_bytes + 1024 * 1024 * 1024))
# 镜像按【整分区尺寸】建，不是「实际占用 + 一点余量」。原因：
# 老做法的镜像只有约 4 GiB，开机 caihong-grow-rootfs 跑 resize2fs 在线扩容到 93 GiB，
# 而扩容新增的第一组（bg 32，块 1048576，正好 4 GiB，就是原镜像末尾）被标成
# 「已初始化」却留着整块全零的块位图。此后每次开机 ext4lazyinit 一校验它就报
#   EXT4-fs error: ext4_validate_block_bitmap: bg 32: bad block bitmap checksum
# 撞上 fstab 的 errors=remount-ro，整块根分区立刻变只读 —— 应用菜单空、WiFi 面板
# 报 does not support adding connections、fcitx5 全废，都是这一条的下游症状。
# 直接把 fs 建成分区大小，开机 resize2fs 无事可做（"nothing to do"），这条竞态从根上消失。
TARGET_IMAGE_BYTES="${TARGET_IMAGE_BYTES:-99999526912}"
if [ "$required_bytes" -gt "$TARGET_IMAGE_BYTES" ]; then
    echo "[FATAL] rootfs 需要 ${required_bytes} 字节，已超过 linux 分区 ${TARGET_IMAGE_BYTES} 字节"
    exit 1
fi
image_bytes="$TARGET_IMAGE_BYTES"
truncate -s "$image_bytes" "$RAW_IMG"
# 镜像必须由内核写：mkfs -d（e2fsprogs 用户态灌树）会把未初始化组的零占位位图原样
# 留在盘上。上游 caihong-linux-rootfs 就是 mkfs → mount -o loop → rsync 这么做的。
# lazy_itable_init=1 让 inode table 保持空洞（93 GiB 全写零要多 1.5 GiB 磁盘和十几分钟），
# 首次用到时由内核初始化，是 ext4 的常规行为。
mkfs.ext4 -q -F -L linux -m 0 -b 4096 \
    -E lazy_itable_init=1,lazy_journal_init=1 \
    "$RAW_IMG"
PACK_MNT="${PACK_MNT:-/var/cache/caihong_pack_mnt}"
mkdir -p "$PACK_MNT"
mount -o loop "$RAW_IMG" "$PACK_MNT"
rsync -aHAX --numeric-ids "$ROOTFS/" "$PACK_MNT/"
sync -f "$PACK_MNT"
umount "$PACK_MNT"
rmdir "$PACK_MNT" 2>/dev/null || true

fsck_rc=0
e2fsck -fy "$RAW_IMG" >/dev/null 2>&1 || fsck_rc=$?
if [ "$fsck_rc" -gt 1 ]; then
    echo "[FATAL] e2fsck 修不动这个镜像（rc=$fsck_rc），不能发出去"
    exit 1
fi
# 修完再只读复查一遍：e2fsck 才是「位图/位图校验和是否自洽」的权威，
# 之前 verify 里那套「metadata 落在 sparse FILL 块」的启发式全是误报。
fsck_rc=0
e2fsck -fn "$RAW_IMG" >/tmp/e2fsck_recheck.log 2>&1 || fsck_rc=$?
if [ "$fsck_rc" -ne 0 ]; then
    echo "[FATAL] e2fsck -fn 复查不干净（rc=$fsck_rc），镜像不能发出去"
    grep -E '^(Pass|.*error|.*Error)' /tmp/e2fsck_recheck.log | head -20 || true
    exit 1
fi
img_blocks=$(dumpe2fs -h "$RAW_IMG" 2>/dev/null | awk -F: '/^Block count/{gsub(/ /,"",$2); print $2}')
if [ -z "$img_blocks" ] || [ "$((img_blocks * 4096))" -ne "$image_bytes" ]; then
    echo "[FATAL] 镜像块数与分区尺寸不符：${img_blocks:-?} 块 vs ${image_bytes} 字节"
    exit 1
fi
echo "镜像块数 ${img_blocks}（$((img_blocks * 4096)) 字节），与 linux 分区一致"

if [ "$(blkid -s LABEL -o value "$RAW_IMG")" != "linux" ]; then
    echo "[FATAL] 生成的 ext4 镜像没有 LABEL=linux"
    exit 1
fi

echo "[3/5] Converting to Android sparse image..."
img2simg "$RAW_IMG" "$SPARSE_LOCAL"

echo "[4/5] Copying verified sparse image to Windows output path..."
cp -f "$SPARSE_LOCAL" "$SPARSE_OUT"

echo "[5/5] Running full verification..."
sed -i 's/\r$//' "$WORKSPACE/scripts/verify_ubuntu_kde_rootfs.sh"
# 必须盯刚产出的那个文件：profile 里的 SPARSE_IMG 是裸名，从仓库根解析会命中
# build 阶段留在 CWD 的同名中间镜像（块布局不同），报出来的错会完全指向错的方向。
export SPARSE_IMG="$SPARSE_OUT"
echo "verify target: $SPARSE_IMG"
bash "$WORKSPACE/scripts/verify_ubuntu_kde_rootfs.sh"
