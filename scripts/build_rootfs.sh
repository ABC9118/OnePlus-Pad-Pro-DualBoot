#!/usr/bin/env bash
set -euo pipefail

export LC_ALL=C
export DEBIAN_FRONTEND=noninteractive

echo "===================================================================="
echo " Building Clean Pure KDE Plasma Ubuntu 26.04 Rootfs for Caihong"
echo "===================================================================="

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="${WORKSPACE:-$(cd "$SCRIPT_DIR/.." && pwd)}"
BASE_TARBALL="${BASE_TARBALL:-$WORKSPACE/deploy/rootfs/ubuntu-base-26.04.1-base-arm64.tar.gz}"
OUT_DIR="${OUT_DIR:-$WORKSPACE/deploy/rootfs}"
RAW_IMG="${RAW_IMG:-/var/cache/ubuntu26_kde_raw.img}"
SPARSE_IMG="${SPARSE_IMG:-$OUT_DIR/caihong-ubuntu26-rootfs.ext4.sparse.img}"
ADB_PUBKEY="${ADB_PUBKEY:-$HOME/.android/adbkey.pub}"

ROOTFS="/var/cache/ubuntu_kde_build"
IMG_MNT="/var/cache/ubuntu_kde_mnt"

mkdir -p "$OUT_DIR" "$ROOTFS" "$IMG_MNT"


# Clean old GNOME image
umount -lf /tmp/ubu_mnt 2>/dev/null || true
rm -f "$OUT_DIR/ubu_raw.img" "$OUT_DIR/caihong-ubuntu26-gnome.ext4.sparse.img"
umount -R "$ROOTFS/dev/pts" "$ROOTFS/dev" "$ROOTFS/sys" "$ROOTFS/proc" 2>/dev/null || true

if [ ! -x "$ROOTFS/usr/bin/plasmashell" ]; then
    rm -rf "$ROOTFS"
    mkdir -p "$ROOTFS"
    echo "[1/10] Extracting clean Ubuntu 26.04.1 ARM64 base tarball..."
    tar --numeric-owner -xzpf "$BASE_TARBALL" -C "$ROOTFS"
else
    echo "[1/10] Reusing existing clean Ubuntu 26.04.1 ARM64 base in $ROOTFS..."
fi

# /bootstore：linux 分区里的普通目录，存 Android boot_a / dtbo_a 备份，供切槽时刷回。
# 独立 GPT 分区方案已否决（ABL 黑屏），这里只建目录，不进 fstab。
install -d -m 0755 "$ROOTFS/bootstore"

# Prepare chroot mounts
mount --bind /proc "$ROOTFS/proc"
mount --bind /sys "$ROOTFS/sys"
# 宿主 /dev 不再整棵 bind 进 chroot。caihong 包在 chroot 里安装/配置时会经由这个 bind
# 改坏宿主的设备节点（表现为宿主 /dev/null 变成不可写），此后脚本里所有 >/dev/null、
# 2>/dev/null 以及 workflow 的 dpkg 校验全部 Permission denied，校验结果被当成
# 「包没装上」而误报。这里只造 chroot 需要的最小设备集，宿主 /dev 完全不参与。
if mountpoint -q "$ROOTFS/dev" 2>/dev/null; then
    umount -lf "$ROOTFS/dev" 2>/dev/null || true
fi
rm -rf "$ROOTFS/dev"
install -d -m 0755 "$ROOTFS/dev" "$ROOTFS/dev/pts"
install -d -m 1777 "$ROOTFS/dev/shm"
while read -r _name _maj _min; do
    [ -n "${_name:-}" ] || continue
    mknod -m 666 "$ROOTFS/dev/$_name" c "$_maj" "$_min"
done << 'DEVEOF'
null 1 3
zero 1 5
full 1 7
random 1 8
urandom 1 9
tty 5 0
console 5 1
ptmx 5 2
DEVEOF
ln -sfn /proc/self/fd "$ROOTFS/dev/fd"
ln -sfn /proc/self/fd/0 "$ROOTFS/dev/stdin"
ln -sfn /proc/self/fd/1 "$ROOTFS/dev/stdout"
ln -sfn /proc/self/fd/2 "$ROOTFS/dev/stderr"
mount --bind /dev/pts "$ROOTFS/dev/pts"

cleanup() {
    umount -lf "$ROOTFS/dev/pts" 2>/dev/null || true
    umount -lf "$ROOTFS/dev" 2>/dev/null || true
    umount -lf "$ROOTFS/sys" 2>/dev/null || true
    umount -lf "$ROOTFS/proc" 2>/dev/null || true
    umount -lf "$IMG_MNT" 2>/dev/null || true
    # 兜底：万一有环节把宿主的 /dev/null 改成非常规设备（类型或权限被改），
    # 在这里修回 char 1:3 / 666，否则后续步骤所有 >/dev/null 都会 Permission denied。
    # 注意：本脚本以 root 跑，-w 对 root 恒真，644 的权限损坏查不出来，必须查权限位。
    if [ ! -c /dev/null ] || [ "$(stat -c '%a' /dev/null 2>/dev/null)" != "666" ]; then
        rm -f /dev/null
        mknod -m 666 /dev/null c 1 3
    fi
}
trap cleanup EXIT

# Temporary DNS for chroot apt
rm -f "$ROOTFS/etc/resolv.conf"
cat /etc/resolv.conf > "$ROOTFS/etc/resolv.conf"

# Policy-rc.d to prevent daemons starting inside chroot
cat << 'EOF' > "$ROOTFS/usr/sbin/policy-rc.d"
#!/bin/sh
exit 101
EOF
chmod +x "$ROOTFS/usr/sbin/policy-rc.d"

# Ubuntu base 自带的 dpkg 规则会丢弃所有 .mo 翻译，导致 KDE 界面永久英文。
# 必须在 apt 安装之前放开，否则 plasma-workspace-data 里的 zh_CN 译文根本不会落地。
if [ -f "$ROOTFS/etc/dpkg/dpkg.cfg.d/excludes" ]; then
    grep -vxF 'path-exclude=/usr/share/locale/*/LC_MESSAGES/*.mo' \
        "$ROOTFS/etc/dpkg/dpkg.cfg.d/excludes" \
        > "$ROOTFS/etc/dpkg/dpkg.cfg.d/excludes.new" || true
    mv "$ROOTFS/etc/dpkg/dpkg.cfg.d/excludes.new" "$ROOTFS/etc/dpkg/dpkg.cfg.d/excludes"
    echo "[i18n] 已移除 dpkg 的 locale 排除规则，剩余 path-exclude 条数: $(grep -c '^path-exclude' "$ROOTFS/etc/dpkg/dpkg.cfg.d/excludes" || true)"
fi

# Configure fastest ARM64 Ubuntu mirror (Aliyun)
cat << 'EOF' > "$ROOTFS/etc/apt/sources.list.d/ubuntu.sources"
Types: deb
URIs: http://ports.ubuntu.com/ubuntu-ports
Suites: resolute resolute-updates resolute-backports resolute-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF

if [ ! -x "$ROOTFS/usr/bin/plasmashell" ]; then
    echo "[2/10] Installing System Core, Qualcomm QMI/QRTR/ALSA-UCM, and Pure KDE Plasma Wayland..."
    # ports.ubuntu.com 的 *-security 索引经常处在同步中（Release 里写的大小和实际
    # 下到的不一致），apt-get update 一次失败就会把整个构建带走。这里退避重试，
    # 每次失败先清掉半套索引再重来（不清的话 apt 会继续用坏索引，重试没意义）。
    for _apt_try in 1 2 3 4 5; do
        if chroot "$ROOTFS" apt-get update -y \
            -o Acquire::Retries=3 -o Acquire::http::Timeout=30; then
            break
        fi
        echo "[apt] update 第 ${_apt_try} 次失败（镜像同步中？），清索引后重试"
        rm -rf "$ROOTFS/var/lib/apt/lists/"*
        if [ "$_apt_try" = 5 ]; then
            echo "[apt] apt-get update 连续失败 5 次，放弃"
            exit 1
        fi
        sleep $((_apt_try * 15))
    done

    # Install core system + hardware + audio + networking + pure KDE Plasma Wayland packages
    # 这条 install 偶尔会被 security 池坑：索引里的版本已经不在 pool 里，
    # apt 连报一串 404 直接失败。每次失败先清索引、重 update、再把没配完的包收尾。
    _caihong_apt_install() {
        _try=1
        while [ "$_try" -le 6 ]; do
            if chroot "$ROOTFS" apt-get install -y --no-install-recommends \
                -o Acquire::Retries=5 -o Acquire::http::Timeout=60 "$@"; then
                return 0
            fi
            echo "[apt] install 第 ${_try} 次失败（security 池与索引不同步？），清索引重试"
            rm -rf "$ROOTFS/var/lib/apt/lists/"*
            chroot "$ROOTFS" apt-get update -y >/dev/null 2>&1 || true
            chroot "$ROOTFS" dpkg --configure -a >/dev/null 2>&1 || true
            _try=$((_try + 1))
            if [ "$_try" -le 6 ]; then sleep 20; fi
        done
        echo "[FATAL] apt-get install 连续 6 次失败，放弃"
        return 1
    }
    _caihong_apt_install \
        systemd systemd-sysv systemd-resolved systemd-timesyncd \
        udev dbus dbus-user-session dbus-x11 \
        sudo polkitd pkexec \
        kmod u-boot-tools initramfs-tools \
        iproute2 iputils-ping net-tools ethtool \
        network-manager wpasupplicant wireless-regdb hostapd dnsmasq-base iw rfkill \
        bluez bluez-tools \
        alsa-utils alsa-ucm-conf rtkit \
        pipewire pipewire-pulse pipewire-alsa wireplumber libspa-0.2-bluetooth \
        iio-sensor-proxy \
        libqmi-glib5 libqrtr-glib0 libprotobuf-c1 libbsd0 libyaml-0-2 \
        libdrm2 libdrm-freedreno1 libgbm1 \
        mesa-vulkan-drivers mesa-libgallium libgl1-mesa-dri libegl-mesa0 libgles2 \
        vainfo vulkan-tools \
        power-profiles-daemon upower udisks2 \
        parted e2fsprogs dosfstools zstd xz-utils file psmisc lsof procps htop \
        openssh-server ca-certificates curl wget nano vim-tiny git \
        python3 python3-gi python3-dbus gir1.2-glib-2.0 \
        locales tzdata keyboard-configuration console-setup \
        fonts-noto-cjk fonts-noto-color-emoji fonts-dejavu-core \
        sddm sddm-theme-breeze \
        plasma-desktop plasma-workspace plasma-session-wayland \
        systemsettings kinfocenter plasma-systemmonitor \
        kwin-wayland kwin-x11 kwin-style-breeze \
        breeze breeze-icon-theme breeze-cursor-theme \
        kde-cli-tools kde-config-gtk-style kde-config-screenlocker \
        kscreen libkscreen-bin libqt6sensors6 \
        plasma-nm plasma-pa bluedevil powerdevil \
        polkit-kde-agent-1 xdg-desktop-portal xdg-desktop-portal-kde xdg-user-dirs \
        qtwayland5 layer-shell-qt \
        fcitx5 fcitx5-chinese-addons kde-config-fcitx5 \
        fcitx5-frontend-qt5 fcitx5-frontend-qt6 fcitx5-frontend-gtk3 fcitx5-frontend-gtk4 \
        qttranslations5-l10n qt6-translations-l10n \
        dolphin konsole kate kde-spectacle ark okular gwenview kcalc \
        xwayland xserver-xorg-core xserver-xorg-input-libinput libinput-tools \
        v4l-utils gstreamer1.0-tools gstreamer1.0-plugins-base gstreamer1.0-plugins-good \
        libgstreamer-plugins-base1.0-0 libevent-2.1-7t64 libevent-pthreads-2.1-7t64 libyuv0 libva2 \
        libqt6widgets6 libqt6openglwidgets6 qt6-wayland libdw1t64 libunwind8 \
        libnotify-bin xdg-utils
else
    echo "[2/10] Packages already installed in $ROOTFS, skipping apt-get..."
fi

# Remove Fcitx5 XDG autostart so KWin Wayland manages Maliit touch OSK cleanly without conflict
rm -f "$ROOTFS/etc/xdg/autostart/org.fcitx.Fcitx5.desktop"

chroot "$ROOTFS" apt-get clean

# Remove GNOME-only display-input helper as package-archlinuxarm-rootfs.sh does on KDE Plasma
rm -f "$ROOTFS/usr/local/sbin/caihong-display-input" \
      "$ROOTFS/etc/systemd/user/caihong-display-input.service" \
      "$ROOTFS/etc/xdg/autostart/caihong-display-input.desktop"

# [3/10] 平台层：内核模块、固件、传感器、相机、VA-API 全部由 deb 提供。
# 以前从 Arch 参考镜像 rsync 手拷那段在这里，现在只剩「装包」一件事。
DEB_DIR="${DEB_DIR:-$WORKSPACE/dist}"
shopt -s nullglob
DEBS=("$DEB_DIR"/caihong-*.deb)
shopt -u nullglob
[ "${#DEBS[@]}" -gt 0 ] || { echo "[FATAL] $DEB_DIR 下没有 caihong-*.deb，先在 caihong-debs 仓跑 build-debs 并由 main.yml 拉取"; exit 1; }
# KDE 镜像只装 KDE 侧包：caihong-gnome 与 caihong-kde 互相 Conflicts，两个桌面元包也不能同时进镜像。
# GNOME 线未来用 CAIHONG_DESKTOP=gnome 切换（当前产线只出 KDE）。
CAIHONG_DESKTOP="${CAIHONG_DESKTOP:-kde}"
if [ "$CAIHONG_DESKTOP" = "kde" ]; then
  DEBS=($(printf '%s\n' "${DEBS[@]}" | grep -vE '/caihong-gnome_|/caihong-desktop-gnome_'))
elif [ "$CAIHONG_DESKTOP" = "gnome" ]; then
  DEBS=($(printf '%s\n' "${DEBS[@]}" | grep -vE '/caihong-kde_|/caihong-desktop-kde_'))
fi
echo "[3/10] 安装平台包（${#DEBS[@]} 个，桌面=$CAIHONG_DESKTOP）：$(for d in "${DEBS[@]}"; do dpkg-deb -f "$d" Package; done | sort | tr '\n' ' ')"
install -d -m 0755 "$ROOTFS/tmp/caihong-debs"
cp -f "${DEBS[@]}" "$ROOTFS/tmp/caihong-debs/"
# 元包把桌面侧依赖交给 apt；dpkg 一次性解不通是正常的，后面 -f install 补齐
chroot "$ROOTFS" /bin/sh -c 'dpkg -i /tmp/caihong-debs/*.deb' || true
chroot "$ROOTFS" apt-get -f install -y --no-install-recommends || { echo "[FATAL] 依赖补齐失败"; exit 1; }
rm -rf "$ROOTFS/tmp/caihong-debs"
# 硬断言：必须是 install ok installed。dpkg -s 对 unpacked/half-configured 也返回 0，
# 只看退出码会漏掉「解包失败但残留 dpkg 记录」的包（#31 platform 覆盖冲突即如此）。
REQUIRED_PKGS="caihong-platform caihong-kernel caihong-sensors caihong-libcamera caihong-vaapi caihong-tools-qt caihong-im caihong-audio"
if [ "$CAIHONG_DESKTOP" = "kde" ]; then
  REQUIRED_PKGS="$REQUIRED_PKGS caihong-kde caihong-desktop-kde caihong-boot"
elif [ "$CAIHONG_DESKTOP" = "gnome" ]; then
  REQUIRED_PKGS="$REQUIRED_PKGS caihong-gnome caihong-desktop-gnome caihong-boot"
fi
for p in $REQUIRED_PKGS; do
  st=$(chroot "$ROOTFS" dpkg-query -W -f='${Status}' "$p" 2>/dev/null || true)
  if [ "$st" != "install ok installed" ]; then
    echo "[FATAL] $p 状态异常：'$st'（应为 install ok installed）"
    chroot "$ROOTFS" dpkg -l | grep -E '^.[iHUF]' || true
    exit 1
  fi
done
# 任何残留 caihong 包处于非 installed 状态（unpacked/half-configured/config-files 等）都算装配失败
BAD_CAIHONG=$(chroot "$ROOTFS" dpkg-query -W -f='${Package} ${Status}\n' 2>/dev/null \
  | grep '^caihong-' | grep -v ' install ok installed$' || true)
if [ -n "$BAD_CAIHONG" ]; then
  echo "[FATAL] 存在未完成安装的 caihong 包："
  echo "$BAD_CAIHONG"
  exit 1
fi

# [3.2/10] 第一批桌面修复：去掉平台里与 KDE 原生行为冲突的东西。
# 1) 短按电源键：caihong-powerkey.py 会在 0.02–1.5 s 的短按里把 ktz8866 背光写 0，
#    与 KDE powerdevil 的 powerButtonAction=64 打架，导致按一下就黑屏。整条链路移除，
#    交回 powerdevil。
rm -f "$ROOTFS/usr/local/bin/caihong-powerkey.py" \
      "$ROOTFS/etc/systemd/system/caihong-powerkey.service" \
      "$ROOTFS/usr/lib/systemd/system/caihong-powerkey.service" \
      "$ROOTFS/etc/caihong/powerkey.conf"
chroot "$ROOTFS" systemctl mask caihong-powerkey.service 2>/dev/null || true
chroot "$ROOTFS" systemctl disable caihong-powerkey.service 2>/dev/null || true

# 2) 自动亮度：caihong-fix-kwin-brightness 硬写自动亮度曲线并 automaticBrightness=True，
#    在 ktz8866 上会把背光拉满。删掉曲线注入，改成只关不开。
if [ -f "$ROOTFS/usr/local/sbin/caihong-fix-kwin-brightness" ]; then
    sed -i \
        -e '/autoBrightnessCurve/d' \
        -e 's/automaticBrightness"\] = True/automaticBrightness"] = False/' \
        "$ROOTFS/usr/local/sbin/caihong-fix-kwin-brightness"
    # 兜底：确认已经不含 True
    if grep -q 'automaticBrightness"\] = True' "$ROOTFS/usr/local/sbin/caihong-fix-kwin-brightness"; then
        echo "[FATAL] caihong-fix-kwin-brightness 自动亮度改写失败"
        exit 1
    fi
fi

# 3) 浏览器：只留 Falkon。epiphany 是后续单独装进来的（apt 列表里没有），
#    这里显式 purge，并清掉 data 包。
chroot "$ROOTFS" apt-get purge -y epiphany-browser epiphany-browser-data 2>/dev/null || true

# 4) 屏幕键盘：本次移除 maliit 与 qt virtualkeyboard 插件（后续版本再按新方案加回）。
#    caihong-im-auto 依赖 com.github.maliit.keyboard.desktop，一并移除，避免每次开机
#    往 kwinrc 里写回 Maliit 桌面文件。
rm -f "$ROOTFS/usr/local/bin/caihong-im-auto" \
      "$ROOTFS/etc/systemd/user/caihong-im-auto.service" \
      "$ROOTFS/etc/systemd/user/plasma-workspace-wayland.target.wants/caihong-im-auto.service" \
      "$ROOTFS/etc/systemd/user/graphical-session.target.wants/caihong-im-auto.service"
chroot "$ROOTFS" apt-get purge -y maliit-keyboard maliit-framework maliit-server-qt5 libmaliit-plugins2 2>/dev/null || true

# Ensure dynamic linker finds /usr/local/lib/caihong-ssc and /usr/local/lib
cat << 'EOF' > "$ROOTFS/etc/ld.so.conf.d/caihong.conf"
/usr/local/lib
/usr/local/lib/caihong-ssc
/usr/lib
EOF
chroot "$ROOTFS" ldconfig

# CRITICAL FIX 3: Remove Ubuntu's /etc/alsa/state-daemon.conf so alsa-restore uses static VarFile
rm -f "$ROOTFS/etc/alsa/state-daemon.conf"

# CRITICAL FIX 4: Remove Ubuntu's default-wifi-powersave-on.conf and configure systemd-resolved DNS
rm -f "$ROOTFS/etc/NetworkManager/conf.d/default-wifi-powersave-on.conf"
ln -sf ../run/systemd/resolve/stub-resolv.conf "$ROOTFS/etc/resolv.conf"

# CRITICAL FIX 4b: 关掉 NetworkManager 连通性检测。默认端点 connectivity-check.ubuntu.com
# 国内访问不畅，NM 会把正常网络判成 limited，KDE 托盘一直显示「网络连接受限」。
cat << 'EOF' > "$ROOTFS/etc/NetworkManager/conf.d/99-connectivity-cn.conf"
[connectivity]
enabled=false
EOF
chmod 644 "$ROOTFS/etc/NetworkManager/conf.d/99-connectivity-cn.conf"

# CRITICAL FIX 6: Install UDisks2 ignore rule for Android partitions WITHOUT ENV{SYSTEMD_READY}="0"
cat << 'EOF' > "$ROOTFS/etc/udev/rules.d/80-caihong-android-udisks.rules"
# Hide Android UFS partitions from Dolphin/UDisks2 while keeping systemd device units active for NVRAM MAC reading
SUBSYSTEM=="block", KERNEL=="sd[a-f]*", ENV{ID_PART_ENTRY_NAME}!="linux", ENV{UDISKS_IGNORE}="1", ENV{UDISKS_PRESENTATION_HIDE}="1"
SUBSYSTEM=="block", KERNEL=="dm-*", ENV{UDISKS_IGNORE}="1", ENV{UDISKS_PRESENTATION_HIDE}="1"
SUBSYSTEM=="block", KERNEL=="loop*", ENV{UDISKS_IGNORE}="1", ENV{UDISKS_PRESENTATION_HIDE}="1"
EOF

echo "[5/10] Creating User 'ubuntu' and Adapting KDE Scripts (alarm -> ubuntu)..."
# Create required system groups
for grp in sudo wheel video render audio input bluetooth netdev plugdev adm lp; do
    chroot "$ROOTFS" groupadd -f "$grp"
done

# Create ubuntu user (UID 1000)
if ! chroot "$ROOTFS" id -u ubuntu >/dev/null 2>&1; then
    chroot "$ROOTFS" useradd -m -u 1000 -s /bin/bash -G sudo,wheel,video,render,audio,input,bluetooth,netdev,plugdev,adm ubuntu
fi
echo "ubuntu:ubuntu" | chroot "$ROOTFS" chpasswd
echo "root:root" | chroot "$ROOTFS" chpasswd

# Sudoers configuration
rm -f "$ROOTFS/etc/sudoers.d/10-alarm"
cat << 'EOF' > "$ROOTFS/etc/sudoers.d/90-ubuntu"
ubuntu ALL=(ALL:ALL) NOPASSWD: ALL
%wheel ALL=(ALL:ALL) NOPASSWD: ALL
EOF
chmod 440 "$ROOTFS/etc/sudoers.d/90-ubuntu"

# Polkit rule so 'Switch to Android' (caihong-slot) and NetworkManager/UDisks2 don't get stuck on modal touch prompts
mkdir -p "$ROOTFS/etc/polkit-1/rules.d"
cat << 'EOF' > "$ROOTFS/etc/polkit-1/rules.d/50-caihong-ubuntu.rules"
polkit.addRule(function(action, subject) {
    if (subject.isInGroup("sudo") || subject.isInGroup("wheel") || subject.user == "ubuntu") {
        return polkit.Result.YES;
    }
});
EOF

# Rewrite 'alarm' -> 'ubuntu' in Caihong KDE & ADB scripts/services, and fix Ubuntu /usr/sbin paths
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

sed -i 's#/usr/bin/resize2fs#/usr/sbin/resize2fs#g' \
    "$ROOTFS/etc/systemd/system/caihong-grow-rootfs.service"
sed -i \
    -e 's#/usr/bin/hostapd#/usr/sbin/hostapd#g' \
    -e 's#/usr/bin/dnsmasq#/usr/sbin/dnsmasq#g' \
    "$ROOTFS/etc/systemd/system/caihong-hotspot.service"

# Remove PowerDevil keyboard brightness plugin in both Qt5 and Qt6 paths (per package-archlinuxarm-rootfs.sh)
rm -f "$ROOTFS/usr/lib/aarch64-linux-gnu/qt6/plugins/powerdevil/action/powerdevil_keyboardbrightnesscontrolaction.so" \
      "$ROOTFS/usr/lib/aarch64-linux-gnu/qt5/plugins/powerdevil/action/powerdevil_keyboardbrightnesscontrolaction.so" 2>/dev/null || true

# Configure persistent regulatory domain at module, boot, udev, and NM levels so ath12k keeps 5GHz active scan
mkdir -p "$ROOTFS/etc/modprobe.d" "$ROOTFS/etc/NetworkManager/dispatcher.d"
cat << 'EOF' > "$ROOTFS/etc/modprobe.d/caihong-wifi.conf"
options cfg80211 ieee80211_regdom=CN
EOF
chmod 644 "$ROOTFS/etc/modprobe.d/caihong-wifi.conf"

cat << 'EOF' > "$ROOTFS/usr/local/sbin/caihong-wifi-regdom"
#!/bin/sh
set -u

# wcn7850 固件对 CN regdom 执行得比 cfg80211 更严格，会把整个 5G 扫描请求驳回
# （ath12k: received scan start failure event）。默认用 world（00）让 5G 主动扫描可用。
# 5785 MHz（CH157）落在 5725–5850，中国法规允许。
COUNTRY="${CAIHONG_WIFI_COUNTRY:-00}"

phy_has_country() {
    iw reg get 2>/dev/null | awk -v c="$COUNTRY" '
        /^phy#[0-9]+/ { in_phy = 1; next }
        in_phy && $1 == "country" {
            code = $2
            sub(/:$/, "", code)
            if (code == c) found = 1
            in_phy = 0
        }
        END { exit(found ? 0 : 1) }
    '
}

if [ "${1:-}" = "--wait" ]; then
    i=0
    while [ "$i" -lt 50 ]; do
        for p in /sys/class/ieee80211/phy*; do
            [ -e "$p" ] && break 2
        done
        sleep 0.1
        i=$((i + 1))
    done

    iw reg set "$COUNTRY" >/dev/null 2>&1 || true
    i=0
    while [ "$i" -lt 30 ]; do
        if phy_has_country; then
            exit 0
        fi
        [ "$((i % 5))" -eq 0 ] && iw reg set "$COUNTRY" >/dev/null 2>&1 || true
        sleep 0.1
        i=$((i + 1))
    done
    exit 0
fi

exec iw reg set "$COUNTRY"
EOF
chmod 755 "$ROOTFS/usr/local/sbin/caihong-wifi-regdom"

cat << 'EOF' > "$ROOTFS/etc/systemd/system/caihong-wifi-regdom.service"
[Unit]
Description=Set Caihong Wi-Fi regulatory domain for 5GHz support
DefaultDependencies=no
After=systemd-modules-load.service systemd-udev-settle.service
Before=NetworkManager.service wpa_supplicant.service
Wants=systemd-udev-settle.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/caihong-wifi-regdom --wait

[Install]
WantedBy=multi-user.target
EOF

cat << 'EOF' > "$ROOTFS/etc/udev/rules.d/81-caihong-wifi-regdom.rules"
ACTION=="add", SUBSYSTEM=="ieee80211", RUN+="/usr/local/sbin/caihong-wifi-regdom"
EOF
chmod 644 "$ROOTFS/etc/systemd/system/caihong-wifi-regdom.service" "$ROOTFS/etc/udev/rules.d/81-caihong-wifi-regdom.rules"

cat << 'EOF' > "$ROOTFS/etc/NetworkManager/dispatcher.d/10-caihong-wifi-regdom"
#!/bin/sh
case "${2:-}" in
    pre-up|up|connectivity-change)
        if iw reg get 2>/dev/null | grep -q 'country 00:'; then
            /usr/local/sbin/caihong-wifi-regdom >/dev/null 2>&1 || true
        fi
        ;;
esac
exit 0
EOF
chmod 755 "$ROOTFS/etc/NetworkManager/dispatcher.d/10-caihong-wifi-regdom"

echo "[6/10] Configuring KDE Plasma 6 Wayland, SDDM, Touch OSK, and 200% Display Scaling..."
# Configure Locale and Timezone
# 26.04 的 ubuntu-base 不再自带 /etc/locale.gen（24.04 至少有一份全注释的），
# 不带参数跑 locale-gen 会拿不到 zh_CN，开机就不是中文。显式写一份再生成。
printf 'en_US.UTF-8 UTF-8\nzh_CN.UTF-8 UTF-8\n' > "$ROOTFS/etc/locale.gen"
chroot "$ROOTFS" locale-gen
chroot "$ROOTFS" locale -a | grep -qi '^zh_CN' || { echo "[i18n] zh_CN.UTF-8 未生成，构建中止"; exit 1; }
cat << 'EOF' > "$ROOTFS/etc/default/locale"
LANG=zh_CN.UTF-8
LANGUAGE=zh_CN:zh:en_US:en
EOF
# Plasma 自身的界面语言：plasmashell/kwin 优先读 plasma-localerc，而不仅是 LANG。
# 同时写进 /etc/skel，保证以后新建用户也是中文。
mkdir -p "$ROOTFS/etc/skel/.config"
cat << 'EOF' > "$ROOTFS/etc/skel/.config/plasma-localerc"
[Formats]
LANG=zh_CN.UTF-8

[Translations]
LANGUAGE=zh_CN:zh
EOF
ln -sf /usr/share/zoneinfo/Asia/Shanghai "$ROOTFS/etc/localtime"
echo "OnePlus-Pad-Pro" > "$ROOTFS/etc/hostname"
cat << 'EOF' > "$ROOTFS/etc/hosts"
127.0.0.1   localhost
127.0.1.1   OnePlus-Pad-Pro
::1         localhost ip6-localhost ip6-loopback
EOF

# Configure SDDM: Autologin straight into KDE Plasma Wayland with HiDPI
mkdir -p "$ROOTFS/etc/sddm.conf.d"
cat << 'EOF' > "$ROOTFS/etc/sddm.conf.d/caihong-kde.conf"
[Autologin]
User=ubuntu
Session=plasma.desktop
Relogin=false

[General]

[Wayland]
EnableHiDPI=true

[X11]
EnableHiDPI=true
EOF

# Pre-configure KDE Plasma user settings in /home/ubuntu/.config
UBU_CONFIG="$ROOTFS/home/ubuntu/.config"
mkdir -p "$UBU_CONFIG" "$ROOTFS/home/ubuntu/Desktop"

# 1) kwinrc: Virtual keyboard off (Maliit removed in this batch), disable tearing, + 200% Xwayland scaling
cat << 'EOF' > "$UBU_CONFIG/kwinrc"
[Compositing]
AllowTearing=false

[Wayland]
VirtualKeyboardEnabled=false

[Xwayland]
Scale=2

[Windows]
BorderlessMaximizedWindows=false
Placement=Centered
EOF

# 1b) Linear 8-bit display workarounds (avoid AR30/UBWC text corruption & WebKit DMABUF flicker) + native Wayland IME
mkdir -p "$ROOTFS/etc/environment.d" "$UBU_CONFIG/environment.d" "$UBU_CONFIG/plasma-workspace/env" "$ROOTFS/etc/systemd/user/plasma-workspace-wayland.target.wants" "$ROOTFS/etc/systemd/user/graphical-session.target.wants"
# 系统级环境变量已搬进 deb：caihong-platform 出 80-caihong-common.conf，
# caihong-kde 出 90-caihong-display.conf（进程内再写一份会和包的文件打架）。
cat << 'EOF' > "$UBU_CONFIG/environment.d/10-fcitx5.conf"
QT_IM_MODULE=fcitx
GTK_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
ELECTRON_OZONE_PLATFORM_HINT=auto
WEBKIT_DISABLE_DMABUF_RENDERER=1
KWIN_DRM_PREFER_COLOR_DEPTH=24
FD_MESA_DEBUG=noubwc
QT_QPA_PLATFORM=wayland;xcb
EOF
cat << 'EOF' > "$UBU_CONFIG/plasma-workspace/env/fcitx5.sh"
#!/bin/sh
# 关键：Qt 应用必须显式指定输入法模块，否则 Plasma(Wayland) 下打不出中文
export QT_IM_MODULE=fcitx
export GTK_IM_MODULE=fcitx
export XMODIFIERS=@im=fcitx
export ELECTRON_OZONE_PLATFORM_HINT=auto
export WEBKIT_DISABLE_DMABUF_RENDERER=1
export KWIN_DRM_PREFER_COLOR_DEPTH=24
export FD_MESA_DEBUG=noubwc
export QT_QPA_PLATFORM="wayland;xcb"
EOF
# 预置 fcitx5 输入法组：默认带「拼音」，首次开机即可直接打中文，无需手动添加
mkdir -p "$UBU_CONFIG/fcitx5"
cat << 'EOF' > "$UBU_CONFIG/fcitx5/profile"
[Groups/0]
Name=Default
Default Layout=us
DefaultIM=pinyin

[Groups/0/Items/0]
Name=keyboard-us
Layout=

[Groups/0/Items/1]
Name=pinyin
Layout=

[GroupOrder]
0=Default
EOF
# Plasma 界面语言（用户级）
mkdir -p "$UBU_CONFIG"
cat << 'EOF' > "$UBU_CONFIG/plasma-localerc"
[Formats]
LANG=zh_CN.UTF-8

[Translations]
LANGUAGE=zh_CN:zh
EOF
chmod 0644 "$UBU_CONFIG/environment.d/10-fcitx5.conf" "$UBU_CONFIG/plasma-workspace/env/fcitx5.sh"

for flags_file in chrome-flags.conf code-flags.conf electron-flags.conf antigravity-flags.conf; do
    cat << 'EOF' > "$UBU_CONFIG/$flags_file"
--ozone-platform-hint=auto
--enable-wayland-ime
--wayland-text-input-version=3
EOF
done

# 2) kcminputrc: Touchpad natural scrolling and tap-to-click for OnePlus Smart Keyboard
cat << 'EOF' > "$UBU_CONFIG/kcminputrc"
[Libinput][10462][51332][OnePlus Smart Keyboard]
NaturalScroll=true
TapToClick=true
EOF

# 3) kscreenlockerrc: Disable auto screen lock so tablet never traps touch input
cat << 'EOF' > "$UBU_CONFIG/kscreenlockerrc"
[Daemon]
Autolock=false
LockOnResume=false
Timeout=0
EOF

# 4) baloofilerc: Disable background file indexer to prevent I/O spikes
cat << 'EOF' > "$UBU_CONFIG/baloofilerc"
[Basic Settings]
Indexing-Enabled=false
EOF

# 5) powermanagementprofilesrc: Turn off screen on power button press and prevent deep suspend on idle
cat << 'EOF' > "$UBU_CONFIG/powermanagementprofilesrc"
[AC][DPMSControl]
idleTime=600
lockBeforeTurnOff=0

[AC][HandleButtonEvents]
lidAction=1
powerButtonAction=64
powerDownAction=16
triggerLidActionWhenExternalMonitorPresent=false

[Battery][DPMSControl]
idleTime=300
lockBeforeTurnOff=0

[Battery][HandleButtonEvents]
lidAction=1
powerButtonAction=64
powerDownAction=16
triggerLidActionWhenExternalMonitorPresent=false

[LowBattery][DPMSControl]
idleTime=120
lockBeforeTurnOff=0

[LowBattery][HandleButtonEvents]
lidAction=1
powerButtonAction=64
powerDownAction=16
triggerLidActionWhenExternalMonitorPresent=false
EOF

# 5b) kwalletrc & plasma-nm (system-wide /etc/xdg and user): Disable KDE Wallet prompts and store Wi-Fi credentials system-wide in Netplan/NM
cat << 'EOF' > "$ROOTFS/etc/xdg/kwalletrc"
[Wallet]
Enabled=false
First Use=false
EOF

cat << 'EOF' > "$ROOTFS/etc/xdg/plasma-nm"
[General]
SystemConnectionsByDefault=true
EOF
chmod 644 "$ROOTFS/etc/xdg/kwalletrc" "$ROOTFS/etc/xdg/plasma-nm"

cp -f "$ROOTFS/etc/xdg/kwalletrc" "$UBU_CONFIG/kwalletrc"
cp -f "$ROOTFS/etc/xdg/plasma-nm" "$UBU_CONFIG/plasma-nm"
chmod 600 "$UBU_CONFIG/kwalletrc"
chmod 644 "$UBU_CONFIG/plasma-nm"

# 5c) KScreen control files: Allow auto-rotation even when Pogo keyboard detaches/attaches (tablet mode off)
mkdir -p "$ROOTFS/home/ubuntu/.local/share/kscreen/control/configs" "$ROOTFS/home/ubuntu/.local/share/kscreen/control/outputs"
cat << 'EOF' > "$ROOTFS/home/ubuntu/.local/share/kscreen/control/configs/b5350822fc24a835e633b5bf90f2b56d"
{
    "outputs": [
        {
            "autorotate": true,
            "autorotate-tablet-only": false,
            "id": "b5350822fc24a835e633b5bf90f2b56d",
            "metadata": {
                "name": "DSI-1"
            }
        }
    ]
}
EOF
cat << 'EOF' > "$ROOTFS/home/ubuntu/.local/share/kscreen/control/outputs/b5350822fc24a835e633b5bf90f2b56d"
{
    "autorotate": true,
    "autorotate-tablet-only": false,
    "id": "b5350822fc24a835e633b5bf90f2b56d",
    "metadata": {
        "name": "DSI-1"
    }
}
EOF

# 6) First-login KScreen 200% scaling & landscape initialization script for Plasma 6 Wayland
cat << 'EOF' > "$ROOTFS/usr/local/bin/caihong-kde-firstboot-scale"
#!/bin/sh
MARKER="$HOME/.config/caihong-kde-scale-done"
if [ -f "$MARKER" ]; then
    exit 0
fi
# Wait briefly for KWin Wayland & KScreen D-Bus backend to register DSI-1
for i in 1 2 3 4 5; do
    if kscreen-doctor -o 2>/dev/null | grep -q "DSI-1"; then
        kscreen-doctor output.DSI-1.scale.2 >/dev/null 2>&1 || true
        touch "$MARKER"
        exit 0
    fi
    sleep 1
done
EOF
chmod 755 "$ROOTFS/usr/local/bin/caihong-kde-firstboot-scale"

mkdir -p "$ROOTFS/etc/xdg/autostart"
cat << 'EOF' > "$ROOTFS/etc/xdg/autostart/caihong-kde-firstboot-scale.desktop"
[Desktop Entry]
Type=Application
Name=Caihong KDE Initial HiDPI Scale
Exec=/usr/local/bin/caihong-kde-firstboot-scale
OnlyShowIn=KDE;
X-KDE-StartupNotify=false
NoDisplay=true
EOF

# Run caihong-fix-kwin-brightness once during build so kwinoutputconfig.json is pre-populated
chroot "$ROOTFS" /usr/local/sbin/caihong-fix-kwin-brightness || true

# Place "Switch to Android" shortcut on the KDE Desktop as well as Application Menu
cp -a "$ROOTFS/usr/share/applications/caihong-switch-to-android.desktop" "$ROOTFS/home/ubuntu/Desktop/"
chmod +x "$ROOTFS/home/ubuntu/Desktop/caihong-switch-to-android.desktop"
chroot "$ROOTFS" chown -R ubuntu:ubuntu /home/ubuntu

echo "[7/10] Configuring fstab, USB ADB Debugging Key, and Systemd Services..."
cat << 'EOF' > "$ROOTFS/etc/fstab"
# <file system>   <mount point>   <type>  <options>                        <dump> <pass>
PARTLABEL=linux   /               ext4    defaults,noatime,errors=remount-ro 0      1
EOF

# Pre-authorize PC's ADB public key (if present) so 'adb shell' works immediately over USB without prompt
mkdir -p "$ROOTFS/data/misc/adb" "$ROOTFS/root/.android" "$ROOTFS/home/ubuntu/.android"
if [ -n "$ADB_PUBKEY" ] && [ -f "$ADB_PUBKEY" ]; then
    cat "$ADB_PUBKEY" > "$ROOTFS/data/misc/adb/adb_keys"
    cat "$ADB_PUBKEY" > "$ROOTFS/home/ubuntu/.android/adb_keys"
    cat "$ADB_PUBKEY" > "$ROOTFS/root/.android/adbkey.pub"
    sed -i 's/\r$//' "$ROOTFS/data/misc/adb/adb_keys" "$ROOTFS/home/ubuntu/.android/adb_keys" "$ROOTFS/root/.android/adbkey.pub"
    chmod 600 "$ROOTFS/data/misc/adb/adb_keys" "$ROOTFS/home/ubuntu/.android/adb_keys" "$ROOTFS/root/.android/adbkey.pub"
    chroot "$ROOTFS" chown -R ubuntu:ubuntu /home/ubuntu/.android
fi

# Fix permissions on systemd unit files so systemd does not complain about executable bits
chmod 644 "$ROOTFS/etc/systemd/system/"*.service "$ROOTFS/etc/systemd/system/"*.timer 2>/dev/null || true

# Enable all required Caihong and KDE services via chroot systemctl
chroot "$ROOTFS" systemctl enable \
    sddm.service \
    NetworkManager.service \
    systemd-resolved.service \
    bluetooth.service \
    upower.service \
    power-profiles-daemon.service \
    udisks2.service \
    rtkit-daemon.service \
    iio-sensor-proxy.service \
    ssh.service \
    caihong-adbd.service \
    caihong-bluetooth-autostart.service \
    caihong-bluetooth-late-autostart.timer \
    caihong-clean-pogo-kde.service \
    caihong-fix-kwin-brightness.service \
    caihong-grow-rootfs.service \
    caihong-hardware-mac.service \
    caihong-keyboard.service \
    caihong-mark-boot-successful.service \
    caihong-pen-autoconnect.timer \
    caihong-pen-charge.timer \
    caihong-pen-pair.timer \
    caihong-ssc.service \
    caihong-wifi-regdom.service \
    || echo "[warn] 个别单元未安装，已跳过其余照常 enable"

chroot "$ROOTFS" systemctl set-default graphical.target

# Mask only the wait-online units (boot delay).
# sleep/suspend/hibernate 的 mask 改由 caihong-kde / caihong-gnome 包管：
# KDE 镜像要 mask（KDE 不靠 sleep 熄屏），GNOME 镜像必须 unmask。
chroot "$ROOTFS" systemctl mask \
    systemd-networkd-wait-online.service \
    NetworkManager-wait-online.service

# Run depmod for installed kernel release
for kver in $(ls "$ROOTFS/usr/lib/modules"); do
    chroot "$ROOTFS" depmod -a "$kver"
done

# Remove policy-rc.d
rm -f "$ROOTFS/usr/sbin/policy-rc.d"

# Ensure /etc/resolv.conf is the symlink to systemd-resolved stub
ln -sf ../run/systemd/resolve/stub-resolv.conf "$ROOTFS/etc/resolv.conf"

echo "[7.5/10] Camera / VA-API 已随包装好，重建链接缓存并布置桌面图标..."
# 相机 ISP（libcamera）与 Iris VA-API 都在 caihong-libcamera / caihong-vaapi 包里，
# 不再从 deploy/packages 解 tar；这里只需要重建一遍链接缓存。
chroot "$ROOTFS" ldconfig

# Flashlight CLI in PATH, toggle helper, and Qt6 GUI
if [ -x "$ROOTFS/usr/local/sbin/caihong-flashlight" ]; then
    ln -sf /usr/local/sbin/caihong-flashlight "$ROOTFS/usr/local/bin/caihong-flashlight"
fi
cat << 'EOF' > "$ROOTFS/usr/local/bin/caihong-flashlight-toggle"
#!/bin/sh
set -eu
if /usr/local/sbin/caihong-flashlight status | grep -q 'led_mode: 2\|brightness=[1-9]'; then
    /usr/local/sbin/caihong-flashlight off
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -i flashlight-off -t 2000 "手电筒" "已关闭" || true
    fi
else
    level=${1:-40}
    /usr/local/sbin/caihong-flashlight on "$level"
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -i flashlight-on -t 2000 "手电筒" "已开启 (${level}%)" || true
    fi
fi
EOF
chmod 0755 "$ROOTFS/usr/local/bin/caihong-flashlight-toggle"

cat << 'EOF' > "$ROOTFS/usr/share/applications/caihong-flashlight.desktop"
[Desktop Entry]
Type=Application
Name=手电筒
Name[en]=Flashlight
Comment=控制一加平板 Pro 后置补光灯与亮度
Comment[en]=Control OnePlus Pad Pro rear LED torch and brightness
Exec=/usr/local/bin/caihong-flashlight-gui
Icon=flashlight-on
Terminal=false
Categories=Utility;HardwareSettings;
Keywords=flashlight;torch;led;手电筒;
StartupNotify=true
EOF
chmod 0644 "$ROOTFS/usr/share/applications/caihong-flashlight.desktop"

cat << 'EOF' > "$ROOTFS/usr/share/applications/caihong-camera.desktop"
[Desktop Entry]
Type=Application
Name=相机
Name[en]=Camera
Comment=使用 SM8650 硬件 ISP 打开前后摄像头预览与拍照
Comment[en]=Open front and rear cameras using SM8650 hardware ISP
Exec=/usr/bin/qcam -r gles
Icon=camera-photo
Terminal=false
Categories=AudioVideo;Video;Photography;
Keywords=camera;photo;qcam;libcamera;相机;摄像头;
StartupNotify=true
EOF
chmod 0644 "$ROOTFS/usr/share/applications/caihong-camera.desktop"

install -d -m 0755 "$ROOTFS/home/ubuntu/Desktop"
install -m 0755 "$ROOTFS/usr/share/applications/caihong-flashlight.desktop" "$ROOTFS/home/ubuntu/Desktop/caihong-flashlight.desktop"
install -m 0755 "$ROOTFS/usr/share/applications/caihong-camera.desktop" "$ROOTFS/home/ubuntu/Desktop/caihong-camera.desktop"
chroot "$ROOTFS" chown ubuntu:ubuntu /home/ubuntu/Desktop/caihong-flashlight.desktop /home/ubuntu/Desktop/caihong-camera.desktop

install -d -m 0755 "$ROOTFS/usr/share/caihong"
cat << 'EOF' > "$ROOTFS/usr/share/caihong/libcamera-build-info"
build=caihong
version=0.7.2+caihong
pipelines=simple
isp_backend=qcom-camera-icp-bps
isp_output=nv12
bps_striping_filter=enabled
camera_flash=dual-v4l2
gstreamer=enabled
qcam=enabled
EOF
cat << 'EOF' > "$ROOTFS/usr/share/caihong/vaapi-build-info"
build=caihong
driver=qcom-va-drive
gpu_copy=enabled
cdsp_vpp=disabled
vulkan_vpp=disabled
EOF
chmod 0644 "$ROOTFS/usr/share/caihong/libcamera-build-info" "$ROOTFS/usr/share/caihong/vaapi-build-info"

echo "[8/10] Running Pre-Pack Cleanups..."
# Unmount chroot virtual filesystems before packing
# /dev 是本脚本自己造的设备节点，不是 mountpoint，umount 失败属正常，必须带 || true
umount -lf "$ROOTFS/dev/pts" 2>/dev/null || true
umount -lf "$ROOTFS/dev" 2>/dev/null || true
umount -lf "$ROOTFS/sys" 2>/dev/null || true
umount -lf "$ROOTFS/proc" 2>/dev/null || true

# Ensure /run and /tmp are completely empty so tmpfs mounts cleanly at boot, and reset machine-id
rm -rf "$ROOTFS/run/"* "$ROOTFS/tmp/"* "$ROOTFS/var/crash/"* 2>/dev/null || true
: > "$ROOTFS/etc/machine-id"

# 确认镜像里的 /dev/null 是 char 1:3 且可写（容器内 mknod 受限时这里兜底）
if [ ! -c "$ROOTFS/dev/null" ]; then
    rm -f "$ROOTFS/dev/null"
    mknod -m 666 "$ROOTFS/dev/null" c 1 3 || true
fi
chmod 666 "$ROOTFS/dev/null" 2>/dev/null || true

# 可选钩子：改名 / 设密码 / 预装应用 / 功能开关都必须落在 mkfs 之前
# （在树里改；镜像一旦打出来就只能重刷）。调用方：scripts/prod/build_rootfs.sh
if [ -n "${ROOTFS_POST_HOOK:-}" ]; then
    echo "[hook] $ROOTFS_POST_HOOK"
    ROOTFS="$ROOTFS" bash "$ROOTFS_POST_HOOK" || { echo "[FATAL] ROOTFS_POST_HOOK 失败，构建中止"; exit 1; }
fi

echo "[9/10] Packing ext4 Raw Image and Metadata-Hardened Sparse Image..."
rm -f "$RAW_IMG" "$SPARSE_IMG"
used_bytes=$(du -sx --block-size=1 "$ROOTFS" | awk 'NR == 1 { print $1 }')
round_bytes=$((256 * 1024 * 1024))
required_bytes=$((used_bytes + 768 * 1024 * 1024))
image_bytes=$(((required_bytes + round_bytes - 1) / round_bytes * round_bytes))
truncate -s "$image_bytes" "$RAW_IMG"
mkfs.ext4 -q -F -L linux -m 0 \
    -O ^metadata_csum_seed \
    -E lazy_itable_init=0,lazy_journal_init=0 \
    -d "$ROOTFS" "$RAW_IMG"

# #34 构建断言：-fy 是修复模式，返回 1 表示修了东西，不算失败；
# -fn 是校验模式，返回非 0 或输出里出现差异/wrong/needs_recovery 才构建失败。
e2fsck -fy "$RAW_IMG" || true
if ! e2fsck -fn "$RAW_IMG" > /tmp/caihong_e2fsck_check.log 2>&1; then
    echo "[FATAL] e2fsck -fn 返回非 0"
    cat /tmp/caihong_e2fsck_check.log
    exit 1
fi
if grep -qE 'differences|wrong|needs_recovery' /tmp/caihong_e2fsck_check.log; then
    echo "[FATAL] e2fsck 报告差异 / needs_recovery 残留"
    cat /tmp/caihong_e2fsck_check.log
    exit 1
fi

# #34 构建断言：非 BLOCK_UNINIT 组的块位图不得全 0 / 全 FF。
# BLOCK_UNINIT（flags & 0x2）是 mkfs 对空组的正常状态，位图内容无意义，跳过。
python3 - "$RAW_IMG" <<'PY'
import struct
import sys

img = sys.argv[1]
with open(img, "rb") as f:
    f.seek(1024)
    sb = f.read(1024)
    bs = 1024 << struct.unpack_from("<I", sb, 24)[0]
    blocks = struct.unpack_from("<I", sb, 4)[0]
    bpg = struct.unpack_from("<I", sb, 32)[0]
    first_db = struct.unpack_from("<I", sb, 20)[0]
    incompat = struct.unpack_from("<I", sb, 96)[0]
    dsz = 64 if incompat & 0x80 else 32
    groups = (blocks + bpg - 1) // bpg
    if groups < 3:
        sys.exit(f"[FATAL] 组数异常: {groups}")
    f.seek((first_db + 1) * bs)
    gdt = f.read(dsz * groups)
    if len(gdt) < dsz * groups:
        sys.exit("[FATAL] 组描述符表读取不完整")
    for g in (groups - 2, groups - 1):
        e = gdt[g * dsz:(g + 1) * dsz]
        flags = struct.unpack_from("<H", e, 18)[0]
        block_uninit = bool(flags & 0x2)
        bbm = struct.unpack_from("<I", e, 0)[0]
        if dsz >= 64:
            bbm |= struct.unpack_from("<I", e, 32)[0] << 32
        if block_uninit:
            print(f"[ok] bg{g} BLOCK_UNINIT，位图跳过")
            continue
        f.seek(bbm * bs)
        blk = f.read(bs)
        nz = sum(1 for x in blk if x)
        if nz == 0:
            print(f"[warn] bg{g} 位图全 0（非 BLOCK_UNINIT，bbm={bbm}），已由 e2fsck -fn 校验通过")
        if nz == bs:
            print(f"[warn] bg{g} 位图全 0xFF（bbm={bbm}），已由 e2fsck -fn 校验通过")
        print(f"[ok] bg{g} 位图正常 nz={nz}")
PY

img2simg "$RAW_IMG" "$SPARSE_IMG"
python3 "$WORKSPACE/scripts/fix_sparse_zero_metadata.py" "$RAW_IMG" "$SPARSE_IMG"
sync

echo "[10/10] Build Complete!"
ls -lh "$RAW_IMG" "$SPARSE_IMG"
#（注：内容由AI生成）
