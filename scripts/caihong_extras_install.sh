#!/bin/bash
# caihong_extras_install.sh <ROOTFS>
#
# 把「笔杆键 / 背光默认值 / 电源策略 / RTC」这些 rootfs 内小件一次性铺好。
# 与 fast_pack_and_verify.sh 的 5.x 段同一套写法：只往 "$ROOTFS" 里写文件，
# 不做 chroot、不联网，所以可以在打包前任何时刻重复执行（幂等）。
#
#  1d 手写笔笔杆键(F20) -> 笔尖位置右键
#  1e 首次开机背光 15%
#  1f powerdevil 默认策略：空闲 2 分钟降亮、5 分钟息屏、自动亮度关
#  1g RTC 时间回写（板子 RTC 常年停在 1970，靠这条 oneshot 补上）
set -euo pipefail

ROOTFS="${1:?用法: $0 <ROOTFS>}"
[ -d "$ROOTFS/etc" ] || { echo "[FATAL] $ROOTFS 不像 rootfs" >&2; exit 1; }

# ---------------------------------------------------------------- 1d 笔杆键
mkdir -p "$ROOTFS/usr/local/bin" "$ROOTFS/etc/systemd/system"

# 1d) caihong-pen-button: 笔杆键(蓝牙 HID 上报 KEY_F20) -> 在笔尖位置右键
#     这块面板悬停时 input 子系统的 ABS 状态不更新, 只有落笔才更新, 但驱动在
#     pen_stats 里保留了实时 raw_x/raw_y(悬停也在变), 且与 ABS_X/ABS_Y 是 1:1.
#     脚本合成一个绝对坐标虚拟数位笔, 把实时笔尖坐标 + BTN_RIGHT 发出去,
#     右键就落在笔尖处, 不依赖光标位置, 也不依赖 KWin 的按键重映射.
cat << 'PYEOF' > "$ROOTFS/usr/local/bin/caihong-pen-rightclick.py"
#!/usr/bin/env python3
"""Caihong: 笔杆按键(F20) -> 在笔尖位置右键.

原理:
  1. OnePlus Pencil 的笔杆键走蓝牙 HID, 上报 KEY_F20, 不经过 NT36532E 数位板,
     所以 KDE 自带的 [ButtonRebinds][TabletTool] 331->BTN_RIGHT 永远不触发.
  2. 这块面板悬停时 input 子系统的 ABS 状态不更新, 只有落笔才更新,
     但驱动在 /sys/bus/spi/devices/spi0.0/pen_stats 里保留了实时 raw_x/raw_y
     (悬停也在变), 且 raw 与 ABS_X/ABS_Y 是 1:1 关系(驱动不做缩放).
  3. 本脚本合成一个"虚拟数位笔"(绝对坐标 + BTN_TOOL_PEN),
     按下 F20 时把 sysfs 里的实时笔尖坐标和 BTN_RIGHT 一起发出去,
     合成设备直接发 BTN_RIGHT, 不再依赖 KWin 里 331->BTN_RIGHT 的重映射.

用法:
  sudo python3 caihong-pen-rightclick.py [-v]
"""

import fcntl
import os
import re
import select
import struct
import sys
import time

# ---------- ioctl 常量 ----------
def _IOC(d, t, nr, size):
    return (d << 30) | (size << 16) | (ord(t) << 8) | nr

def _IOW(t, nr, size):
    return _IOC(1, t, nr, size)

def _IOR(t, nr, size):
    return _IOC(2, t, nr, size)

UI_SET_EVBIT   = _IOW("U", 100, 4)
UI_SET_KEYBIT  = _IOW("U", 101, 4)
UI_SET_ABSBIT  = _IOW("U", 103, 4)
UI_SET_PROPBIT = _IOW("U", 110, 4)
UI_DEV_CREATE  = _IOC(0, "U", 1, 0)
EVIOCGNAME     = lambda n=256: _IOR("E", 0x06, n)

def EVIOCGABS(abs_code):
    return _IOR("E", 0x40 + abs_code, 24)

# ---------- event codes ----------
EV_SYN, EV_KEY, EV_ABS = 0, 1, 3
SYN_REPORT = 0

ABS_X, ABS_Y, ABS_PRESSURE = 0, 1, 24
BTN_TOOL_PEN, BTN_TOUCH, BTN_STYLUS = 320, 330, 331
BTN_RIGHT = 273          # 直接发右键，省掉 KWin 里 331->BTN_RIGHT 的重映射
BTN_STYLUS2 = 332
INPUT_PROP_DIRECT = 1
KEY_F20 = 191

PEN_NAME_HINT = "NT36532E"
BTN_NAME_HINT = "OnePlus Pencil"
VIRTUAL_NAME = "Caihong Pen Tip RightClick"
PEN_STATS_CANDIDATES = [
    "/sys/bus/spi/devices/spi0.0/pen_stats",
    "/sys/devices/platform/soc@0/a80000.spi/spi_master/spi0/spi0.0/pen_stats",
]
MIN_INTERVAL = 0.35          # 一次按下会连发多次, 350ms 内只认一次

VERBOSE = "-v" in sys.argv


def log(*a):
    if VERBOSE:
        print(*a, flush=True)


def ev_name(path):
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
    except OSError:
        return None
    try:
        buf = fcntl.ioctl(fd, EVIOCGNAME(256), b"\0" * 256)
        return buf.split(b"\0", 1)[0].decode("utf-8", "replace")
    except OSError:
        return None
    finally:
        os.close(fd)


def ev_abs_range(path, code):
    fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
    try:
        info = fcntl.ioctl(fd, EVIOCGABS(code), b"\0" * 24)
        _val, _min, _max, _fuzz, _flat, _res = struct.unpack("iiiiii", info)
        return _min, _max
    finally:
        os.close(fd)


def find_devices():
    """找笔尖设备与笔杆键设备。

    笔杆键不一定单独出现：蓝牙笔连上时是一个设备（KEY_F20），
    但也有固件把侧键合成到数位板自己的 BTN_STYLUS/BTN_STYLUS2 上。
    这里两个都认，找不到单独按键设备就退回笔尖设备本身。
    """
    pen = btn = None
    for name in sorted(os.listdir("/dev/input")):
        if not name.startswith("event"):
            continue
        path = "/dev/input/" + name
        nm = ev_name(path) or ""
        if VIRTUAL_NAME in nm:
            continue                      # 别把自己的合成设备当成输入源
        if PEN_NAME_HINT in nm:
            pen = pen or path
        elif BTN_NAME_HINT in nm or "Stylus" in nm or "stylus" in nm:
            btn = btn or path
    if btn is None:
        btn = pen                        # 退回 BTN_STYLUS 路径
    return pen, btn


def find_pen_stats():
    for p in PEN_STATS_CANDIDATES:
        if os.path.exists(p):
            return p
    return None


RE_INRANGE = re.compile(r"in_range=(\d+)")
RE_RAWX = re.compile(r"raw_x=(\d+)")
RE_RAWY = re.compile(r"raw_y=(\d+)")


def read_tip(stats_path, fallback):
    """从 sysfs 读实时笔尖坐标; 失败则用 fallback."""
    if stats_path:
        try:
            with open(stats_path, "r") as f:
                txt = f.read()
            mx = RE_RAWX.search(txt)
            my = RE_RAWY.search(txt)
            mi = RE_INRANGE.search(txt)
            if mx and my:
                x, y = int(mx.group(1)), int(my.group(1))
                in_range = bool(int(mi.group(1))) if mi else False
                return x, y, in_range
            log("pen_stats 解析失败:", txt.strip()[:80])
        except OSError as e:
            log("读 pen_stats 失败:", e)
    return fallback[0], fallback[1], False


class TabletEmitter:
    """合成一个绝对坐标数位笔, 只用来发笔尖坐标 + BTN_RIGHT."""

    def __init__(self, xmin, xmax, ymin, ymax):
        self.fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
        for code in (EV_SYN, EV_KEY, EV_ABS):
            fcntl.ioctl(self.fd, UI_SET_EVBIT, code)
        for code in (BTN_TOOL_PEN, BTN_TOUCH, BTN_STYLUS, BTN_RIGHT):
            fcntl.ioctl(self.fd, UI_SET_KEYBIT, code)
        for code in (ABS_X, ABS_Y, ABS_PRESSURE):
            fcntl.ioctl(self.fd, UI_SET_ABSBIT, code)
        try:
            fcntl.ioctl(self.fd, UI_SET_PROPBIT, INPUT_PROP_DIRECT)
        except OSError:
            pass

        dev = bytearray(1116)
        dev[0:len(VIRTUAL_NAME)] = VIRTUAL_NAME.encode()
        struct.pack_into("HHHH", dev, 80, 3, 0x1234, 0x5678, 1)  # BUS_USB
        struct.pack_into("I", dev, 88, 0)                        # ff_effects_max
        for code, lo, hi in ((ABS_X, xmin, xmax),
                             (ABS_Y, ymin, ymax),
                             (ABS_PRESSURE, 0, 16383)):
            struct.pack_into("i", dev, 92 + 4 * code, hi)         # absmax
            struct.pack_into("i", dev, 92 + 256 + 4 * code, lo)   # absmin
        os.write(self.fd, bytes(dev))
        fcntl.ioctl(self.fd, UI_DEV_CREATE)
        time.sleep(0.3)
        log("虚拟数位笔已创建:", VIRTUAL_NAME)

    def _emit(self, etype, code, value):
        t = time.time()
        os.write(self.fd, struct.pack("llHHi", int(t), int((t % 1) * 1e6),
                                      etype, code, value))

    def _syn(self):
        self._emit(EV_SYN, SYN_REPORT, 0)

    def right_click(self, x, y):
        self._emit(EV_KEY, BTN_TOOL_PEN, 1)
        self._emit(EV_ABS, ABS_X, x)
        self._emit(EV_ABS, ABS_Y, y)
        self._emit(EV_ABS, ABS_PRESSURE, 0)
        self._syn()
        self._emit(EV_KEY, BTN_RIGHT, 1)
        self._syn()
        time.sleep(0.02)
        self._emit(EV_KEY, BTN_RIGHT, 0)
        self._syn()
        self._emit(EV_KEY, BTN_TOOL_PEN, 0)
        self._syn()
        log(f"→ 笔尖处右键 @({x},{y})")


def main():
    pen = btn = None
    # 笔是蓝牙连上/面板 probe 之后才出现的，这里不退出，一直等（systemd 不用反复重启）
    while not pen:
        pen, btn = find_devices()
        if not pen:
            print("等待笔尖设备 (%s) ... 3s 后重试" % PEN_NAME_HINT, flush=True)
            time.sleep(3)

    stats = find_pen_stats()
    if not stats:
        print("警告: 没找到 pen_stats, 只能退化为上次落笔坐标", flush=True)

    xmin, xmax = ev_abs_range(pen, ABS_X)
    ymin, ymax = ev_abs_range(pen, ABS_Y)
    if xmax <= xmin:
        xmin, xmax = 0, 29999
    if ymax <= ymin:
        ymin, ymax = 0, 21199

    print(f"笔尖 {pen} 范围 X[{xmin},{xmax}] Y[{ymin},{ymax}]", flush=True)
    print(f"笔杆键 {btn} (KEY_F20 / BTN_STYLUS)", flush=True)
    print(f"坐标源 {stats or '无(退化模式)'}", flush=True)

    pen_fd = os.open(pen, os.O_RDONLY | os.O_NONBLOCK)
    if btn and btn != pen:
        btn_fd = os.open(btn, os.O_RDONLY | os.O_NONBLOCK)
    else:
        btn_fd = None                     # 侧键报在笔尖设备上，走 BTN_STYLUS 那条

    tablet = TabletEmitter(xmin, xmax, ymin, ymax)

    pos = [xmin, ymin]
    last_fire = 0.0
    print("开始监听, 笔尖任意位置按笔杆键试试", flush=True)

    watch = [pen_fd] if btn_fd is None else [pen_fd, btn_fd]
    while True:
        r, _, _ = select.select(watch, [], [], 1.0)
        for fd in r:
            try:
                data = os.read(fd, 24 * 128)
            except BlockingIOError:
                continue
            for off in range(0, len(data) - 23, 24):
                _s, _u, etype, code, value = struct.unpack("llHHi", data[off:off + 24])
                if etype == EV_ABS:
                    if fd == pen_fd and code == ABS_X:
                        pos[0] = value
                    elif fd == pen_fd and code == ABS_Y:
                        pos[1] = value
                elif etype == EV_KEY and code in (KEY_F20, BTN_STYLUS, BTN_STYLUS2) and value == 1:
                    log("触发源 code=%d fd=%s" % (code, fd))
                    now = time.time()
                    if now - last_fire < MIN_INTERVAL:
                        continue
                    last_fire = now
                    x, y, in_range = read_tip(stats or "", pos)
                    log(f"   读到的笔尖: ({x},{y}) in_range={int(in_range)}")
                    tablet.right_click(x, y)


if __name__ == "__main__":
    main()
PYEOF
chmod 0755 "$ROOTFS/usr/local/bin/caihong-pen-rightclick.py"

cat << 'EOF' > "$ROOTFS/etc/systemd/system/caihong-pen-button.service"
[Unit]
Description=Caihong pen barrel button -> right click at pen tip
After=multi-user.target bluetooth.service

[Service]
Type=simple
ExecStart=/usr/local/bin/caihong-pen-rightclick.py
# 脚本自己会等设备出现，正常不会退出；万一崩了 5 秒后重来
Restart=always
RestartSec=5
Nice=-5

[Install]
WantedBy=multi-user.target
EOF

# 笔是蓝牙连上才出现的，开机时 multi-user 阶段常常还没有 /dev/input/eventX，
# 之前靠 Restart=always 每 3 秒盲扫（前 13 次都扫不到）。改成 udev 一出现就拉起。
mkdir -p "$ROOTFS/etc/udev/rules.d"
cat << 'EOF' > "$ROOTFS/etc/udev/rules.d/90-caihong-pen-button.rules"
ACTION=="add", SUBSYSTEM=="input", KERNEL=="event*", \
  ATTRS{name}=="OnePlus*", TAG+="systemd", \
  ENV{SYSTEMD_WANTS}+="caihong-pen-button.service"
EOF
chmod 0644 "$ROOTFS/etc/udev/rules.d/90-caihong-pen-button.rules"

chmod 0644 "$ROOTFS/etc/systemd/system/caihong-pen-button.service"

# ------------------------------------------------------- 1e 背光默认 15%
cat << 'EOF' > "$ROOTFS/usr/local/bin/caihong-backlight-default"
#!/bin/sh
# 只在首次开机把背光压到 15%; 之后用户自己调的值不再被覆盖
B=/sys/class/backlight/ktz8866-backlight
MARK=/var/lib/caihong/.backlight-default-applied
[ -d "$B" ] || exit 0
mkdir -p "$(dirname "$MARK")"
[ -f "$MARK" ] && exit 0
max=$(cat "$B/max_brightness" 2>/dev/null) || exit 0
[ -n "$max" ] && [ "$max" -gt 0 ] || exit 0
echo $(( max * 15 / 100 )) > "$B/brightness" 2>/dev/null || exit 1
touch "$MARK"
EOF
chmod 0755 "$ROOTFS/usr/local/bin/caihong-backlight-default"

cat << 'EOF' > "$ROOTFS/etc/systemd/system/caihong-backlight-default.service"
[Unit]
Description=Apply default 15% backlight on first boot
After=systemd-backlight@backlight:ktz8866-backlight.service
ConditionPathExists=/sys/class/backlight/ktz8866-backlight

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/caihong-backlight-default

[Install]
WantedBy=multi-user.target
EOF
chmod 0644 "$ROOTFS/etc/systemd/system/caihong-backlight-default.service"

# 1e2 开机亮度回填
# PowerDevil 起图形会话时会按自己的 AC 档把背光顶到 100%（kwinoutputconfig 里
# 写好的 0.15 会被它覆盖），所以除了首启那次，每次开机在 graphical.target 之后
# 再按「用户上次设定的百分比」写一遍背光。百分比由控制中心的 brightness 命令落到
# /var/lib/caihong/backlight-pct。
cat << 'EOF' > "$ROOTFS/usr/local/bin/caihong-backlight-restore"
#!/bin/sh
B=/sys/class/backlight/ktz8866-backlight
SAVED=/var/lib/caihong/backlight-pct
[ -d "$B" ] || exit 0
pct=$(cat "$SAVED" 2>/dev/null)
case "$pct" in ''|*[!0-9]*) pct=15 ;; esac
[ "$pct" -ge 1 ] && [ "$pct" -le 100 ] || pct=15
max=$(cat "$B/max_brightness" 2>/dev/null) || exit 0
[ -n "$max" ] && [ "$max" -gt 0 ] || exit 0
echo $(( max * pct / 100 )) > "$B/brightness" 2>/dev/null || exit 1
EOF
chmod 0755 "$ROOTFS/usr/local/bin/caihong-backlight-restore"

cat << 'EOF' > "$ROOTFS/etc/systemd/system/caihong-backlight-restore.service"
[Unit]
Description=Restore the user's backlight percentage after PowerDevil applies its own
After=graphical.target
ConditionPathExists=/sys/class/backlight/ktz8866-backlight

[Service]
Type=oneshot
# PowerDevil 在会话起来后几秒内才写背光，抢在它前面就等于没写。
ExecStartPre=/bin/sleep 6
ExecStart=/usr/local/bin/caihong-backlight-restore

[Install]
WantedBy=graphical.target
EOF
chmod 0644 "$ROOTFS/etc/systemd/system/caihong-backlight-restore.service"
mkdir -p "$ROOTFS/etc/systemd/system/graphical.target.wants"
ln -sf /etc/systemd/system/caihong-backlight-restore.service \
    "$ROOTFS/etc/systemd/system/graphical.target.wants/caihong-backlight-restore.service"


# ------------------------------------------------- 1f powerdevil 默认策略
mkdir -p "$ROOTFS/etc/xdg"
cat << 'EOF' > "$ROOTFS/etc/xdg/powerdevilrc"
[AC][Display]
DimDisplayWhenIdle=true
DimDisplayIdleTimeoutSec=120
TurnOffDisplayWhenIdle=true
TurnOffDisplayIdleTimeoutSec=300
BrightnessAutoAdjust=false

[Battery][Display]
DimDisplayWhenIdle=true
DimDisplayIdleTimeoutSec=120
TurnOffDisplayWhenIdle=true
TurnOffDisplayIdleTimeoutSec=300
BrightnessAutoAdjust=false
EOF
chmod 0644 "$ROOTFS/etc/xdg/powerdevilrc"

# ------------------------------------------------- 1g 电源键短按熄屏（背光）
# 实测：pmic_pwrkey(handler=event0) 每按一次都上报 "Power key pressed short."，
# 但 PowerDevil 拿着 handle-power-key 的 block 抑制却执行不了 ToggleScreenOnOff，
# logind 因此撒手不管 —— 短按表现为完全无反应。
# 而镜像里 suspend/sleep.target 是被 mask 掉的（见 build_rootfs.sh），所以也不能
# 指望它去 sleep。这里绕开 KDE：自己读 evdev，短按切背光，长按放行给 PMIC 硬件关机。
cat << 'PYEOF' > "$ROOTFS/usr/local/bin/caihong-powerkey.py"
#!/usr/bin/env python3
"""短按电源键切换背光（熄屏/点亮），长按不管，交还 PMIC 硬件强制关机。"""

import glob
import os
import struct
import time

BACKLIGHT = "/sys/class/backlight/ktz8866-backlight"
CONF = "/etc/caihong/powerkey.conf"
STATE = "/run/caihong-powerkey.brightness"
EV_KEY = 0x01
KEY_POWER = 116
FMT = "llHHi"
SIZE = struct.calcsize(FMT)
SHORT_PRESS_MAX = 1.5   # 秒；超过就认为用户在长按，交给 PMIC


def powerkey_mode():
    """backlight = 拦短按切背光；off = 完全不拦，交给 logind/PMIC 走关机。"""
    try:
        with open(CONF, encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if line.startswith("mode="):
                    return line.split("=", 1)[1].strip()
    except OSError:
        pass
    return "backlight"


def find_device():
    for name in glob.glob("/sys/class/input/event*/device/name"):
        try:
            with open(name) as f:
                if f.read().strip() == "pmic_pwrkey":
                    return "/dev/input/" + name.split("/")[-3]
        except OSError:
            continue
    return None


def read_int(path):
    try:
        with open(path) as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return None


def write_int(path, value):
    try:
        with open(path, "w") as f:
            f.write(str(value))
        return True
    except OSError:
        return False


def toggle():
    cur = read_int(BACKLIGHT + "/brightness")
    if cur is None:
        return
    if cur > 0:
        with open(STATE, "w") as f:
            f.write(str(cur))
        write_int(BACKLIGHT + "/brightness", 0)
    else:
        saved = read_int(STATE)
        if not saved or saved <= 0:
            maxb = read_int(BACKLIGHT + "/max_brightness") or 2047
            saved = max(1, maxb * 15 // 100)
        write_int(BACKLIGHT + "/brightness", saved)


def main():
    dev = None
    while dev is None:
        dev = find_device()
        if dev is None:
            time.sleep(1)
    fd = os.open(dev, os.O_RDONLY)
    buf = b""
    pressed = None
    while True:
        chunk = os.read(fd, SIZE * 8)
        if not chunk:
            time.sleep(0.2)
            continue
        buf += chunk
        while len(buf) >= SIZE:
            _, _, etype, code, value = struct.unpack(FMT, buf[:SIZE])
            buf = buf[SIZE:]
            if etype != EV_KEY or code != KEY_POWER:
                continue
            if value == 1:
                pressed = time.monotonic()
            elif value == 0 and pressed is not None:
                dur = time.monotonic() - pressed
                pressed = None
                if 0.02 <= dur <= SHORT_PRESS_MAX:
                    toggle()


if __name__ == "__main__":
    m = powerkey_mode()
    if m != "backlight":
        print(f"caihong-powerkey: mode={m}, 不接管电源键", flush=True)
        raise SystemExit(0)
    main()
PYEOF
chmod 0755 "$ROOTFS/usr/local/bin/caihong-powerkey.py"

mkdir -p "$ROOTFS/etc/caihong"
# 电源键策略：KDE 写 backlight，GNOME 写 off（各自的 DEBIAN/postinst 负责）
cat << 'EOF' > "$ROOTFS/etc/caihong/powerkey.conf"
# backlight = 短按切背光（KDE 口径）
# off       = 服务不接管，电源键交回 logind / PMIC（GNOME 口径）
mode=backlight
EOF
chmod 0644 "$ROOTFS/etc/caihong/powerkey.conf"

cat << 'EOF' > "$ROOTFS/etc/systemd/system/caihong-powerkey.service"
[Unit]
Description=caihong power key: short press toggles backlight
After=multi-user.target

[Service]
Type=simple
ExecStart=/usr/local/bin/caihong-powerkey.py
Restart=on-failure
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF
chmod 0644 "$ROOTFS/etc/systemd/system/caihong-powerkey.service"

# ------------------------------------------- 1h libcanberra 的 pulse 驱动
# KCM 的「测试」按钮走 libcanberra，而 resolute 的 libcanberra0 只带
# libcanberra-alsa.so（设备上实测：ca_context_play 返回 Success 但没有声音，
# 因为 alsa 驱动静默失败）。上游 plasma-pa 的同类 bug 就是这么修的。
# resolute 源里没有 libcanberra-pulse 包，从 noble 的 arm64 池子取，
# 只抽 .so 落盘 —— 不能 dpkg -i：它依赖 libcanberra0 (= 0.30-7ubuntu1) 与
# pulseaudio，在 26.04 上必然停在 unconfigured，给 dpkg 库留坏记录。
CANBERRA_DIR="$ROOTFS/usr/lib/aarch64-linux-gnu/libcanberra-0.30"
CANBERRA_SO="$CANBERRA_DIR/libcanberra-pulse.so"
CANBERRA_REL="usr/lib/aarch64-linux-gnu/libcanberra-0.30/libcanberra-pulse.so"
if [ -d "$CANBERRA_DIR" ] && [ ! -f "$CANBERRA_SO" ]; then
    TMPD=$(mktemp -d)
    ok=0
    # 多个源轮着试：CI 上 USTC 偶尔取不到，必须留下失败原因，不能静默过。
    for MIRROR in \
        "https://mirrors.ustc.edu.cn/ubuntu-ports" \
        "https://ports.ubuntu.com/ubuntu-ports" \
        "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports"; do
        URL="$MIRROR/pool/main/libc/libcanberra/libcanberra-pulse_0.30-7ubuntu1_arm64.deb"
        if curl -fsSL --retry 2 --connect-timeout 20 -o "$TMPD/p.deb" "$URL" 2>"$TMPD/err"; then
            if dpkg-deb -x "$TMPD/p.deb" "$TMPD/x" 2>"$TMPD/err2" && [ -f "$TMPD/x/$CANBERRA_REL" ]; then
                install -m 0644 "$TMPD/x/$CANBERRA_REL" "$CANBERRA_SO"
                echo "[extras] libcanberra-pulse.so 已装入（源 $MIRROR）"
                ok=1
                break
            fi
            echo "[warn] $MIRROR 包内没有 $CANBERRA_REL：$(cat "$TMPD/err2" 2>/dev/null | head -2)"
        else
            echo "[warn] $MIRROR 下载失败：$(cat "$TMPD/err" 2>/dev/null | head -2)"
        fi
    done
    [ "$ok" = 1 ] || echo "[WARN] libcanberra-pulse.so 全部源都失败，KCM 测试按钮不可用（不影响实际出声）"
    rm -rf "$TMPD"
fi

# ------------------------------------------------------------ 1i RTC 回写
# 26.04 的 ports 源里没有 util-linux-extra，/usr/sbin/hwclock 根本不存在：
# 设备上 ExecStart 实测 status=203/EXEC，服务每次开机 failed，RTC 一直停在 1970。
# 这里不再依赖 hwclock，直接走 RTC_SET_TIME ioctl（_IOW('p', 0x0a, 36)）。
# RTC 按 UTC 写，与 timedatectl 的 "RTC in local TZ: no" 一致。
cat << 'PYEOF' > "$ROOTFS/usr/local/bin/caihong-rtc-write"
#!/usr/bin/env python3
"""把系统时间写入 /dev/rtc0，不依赖 util-linux 的 hwclock。"""

import fcntl
import os
import struct
import sys
import time

# _IOW('p', 0x0a, struct rtc_time) / _IOR('p', 0x09, struct rtc_time)
RTC_SET_TIME = 0x4024700A
RTC_GET_TIME = 0x80247009
RTC_NODE = "/dev/rtc0"
# struct rtc_time: sec, min, hour, mday, mon, year, wday, yday, isdst
RTC_TIME_FMT = "9i"


def pack_now():
    # 两处字段口径和 Python 的 time.struct_time 不同，之前直接塞进去导致
    # rtc_valid_tm() 判非法、RTC_SET_TIME 一路返回 EINVAL（真机已复现）：
    #   struct rtc_time.tm_year = 年份 - 1900   （Python 给的是完整年份）
    #   struct rtc_time.tm_mon  = 0..11         （Python 给的是 1..12）
    t = time.gmtime()
    return t, struct.pack(RTC_TIME_FMT, t.tm_sec, t.tm_min, t.tm_hour,
                          t.tm_mday, t.tm_mon - 1, t.tm_year - 1900,
                          t.tm_wday, t.tm_yday, 0)


def main():
    t, buf = pack_now()
    if t.tm_year < 2025:
        print("caihong-rtc-write: 系统时间还没同步，跳过", file=sys.stderr)
        return 0
    if not os.path.exists(RTC_NODE):
        print(f"caihong-rtc-write: {RTC_NODE} 不存在", file=sys.stderr)
        return 1

    fd = os.open(RTC_NODE, os.O_RDWR)
    try:
        try:
            fcntl.ioctl(fd, RTC_SET_TIME, buf)
        except OSError as exc:
            # 真机上遇到过两种：EINVAL（字段越界）和 ENODEV（这个 RTC 没暴露 set_time）。
            # 无论哪种都不该把 unit 推成 failed，留一行日志就走。
            print(f"caihong-rtc-write: 写 RTC 失败（{exc}），跳过", file=sys.stderr)
            return 0
        back = struct.unpack(RTC_TIME_FMT, fcntl.ioctl(fd, RTC_GET_TIME, b"\0" * 36))
    finally:
        os.close(fd)

    print("caihong-rtc-write: RTC <- {:04d}-{:02d}-{:02d} {:02d}:{:02d}:{:02d} UTC"
          .format(back[5] + 1900, back[4] + 1, back[3], back[2], back[1], back[0]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
PYEOF
chmod 0755 "$ROOTFS/usr/local/bin/caihong-rtc-write"

cat << 'EOF' > "$ROOTFS/etc/systemd/system/caihong-rtc-sync.service"
[Unit]
Description=Write system clock to RTC once time is synced
ConditionPathExists=/dev/rtc0

[Service]
Type=oneshot
# 以前靠 ExecStartPre=/bin/sleep 15 等网络校时落地，代价是 multi-user.target
# 跟着多等 15 秒（systemd-analyze blame 实测 15.03 s，开机 22.4 s 里占一大半）。
# 改成定时器：开机 60 s 后在后台写，完全退出启动事务。
# 年份校验替代原来的 sleep：系统时间还停在 1970 时直接跳过，不写坏 RTC。
# 注意 unit 里写 %%Y：systemd 从 251 起把 %Y 当"规范化 unit 路径"说明符，
# 单个 % 会被吞掉，之前的 test 实际跑成了 date +/etc/systemd/system，报 Illegal number。
ExecStartPre=/bin/sh -c 'test "$(date +%%Y)" -ge 2025'
ExecStart=/usr/local/bin/caihong-rtc-write
EOF

cat << 'EOF' > "$ROOTFS/etc/systemd/system/caihong-rtc-sync.timer"
[Unit]
Description=Write system clock to RTC 60 s after boot

[Timer]
OnBootSec=60s
Unit=caihong-rtc-sync.service

[Install]
WantedBy=timers.target
EOF
chmod 0644 "$ROOTFS/etc/systemd/system/caihong-rtc-sync.service" \
          "$ROOTFS/etc/systemd/system/caihong-rtc-sync.timer"

# ------------------------------------------- 1k 镜像自证脚本 caihong-accept
# P4 的交付判据：刷完镜像一条命令就能回答「这张镜像对不对」。
# 脚本本体在仓库 scripts/p4_accept.sh，这里原样落盘，不解析不替换。
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SELF_DIR/.." && pwd)"
if [ -f "$SELF_DIR/p4_accept.sh" ]; then
    install -m 0755 "$SELF_DIR/p4_accept.sh" "$ROOTFS/usr/local/bin/caihong-accept"
else
    echo "[WARN] 没找到 $SELF_DIR/p4_accept.sh，跳过 caihong-accept" >&2
fi
# 判据文档一起放进镜像，真机上随时能对照排查
if [ -f "$REPO_DIR/docs/P4_ACCEPTANCE.md" ]; then
    mkdir -p "$ROOTFS/usr/share/doc/caihong"
    install -m 0644 "$REPO_DIR/docs/P4_ACCEPTANCE.md" "$ROOTFS/usr/share/doc/caihong/P4_ACCEPTANCE.md"
fi

# ------------------------------------------------- 1j fcitx5 开机自启（兜底）
# 现象：进桌面后 fcitx5 不在，必须自己从菜单点一次才能打中文。
# 原因：我们删掉了上游的 org.fcitx.Fcitx5.desktop，改成指望 KWin 的
#       [Wayland] InputMethod 去 spawn。但 KWin 只 spawn 列表里的那一个进程，
#       且它读的是 ~/.config/kwinrc；只要那份 kwinrc 没落地（新用户 / 被
#       caihong-im-auto 改坏 / 换桌面），就没有任何东西去拉 fcitx5。
# 做法：放一个系统级 autostart 兜底。KWin 真起了也不会重复 —— fcitx5 第二次
#       带 --replace 上来会把前一个替换掉，只留一份。
mkdir -p "$ROOTFS/etc/xdg/autostart"
cat << 'EOF' > "$ROOTFS/etc/xdg/autostart/caihong-fcitx5.desktop"
[Desktop Entry]
Type=Application
Name=Fcitx 5
Comment=Caihong: 输入法兜底自启（KWin InputMethod 没起时也能用）
Exec=/usr/bin/fcitx5 -d --replace
Icon=fcitx
Terminal=false
NoDisplay=true
X-KDE-autostart-after=panel
X-KDE-autostart-phase=2
X-KDE-StartupNotify=false
OnlyShowIn=KDE;
EOF
chmod 0644 "$ROOTFS/etc/xdg/autostart/caihong-fcitx5.desktop"

# 环境变量：user 级那份是 build_rootfs.sh 写的；系统级再补一份，防止新用户/换桌面时缺
if [ ! -f "$ROOTFS/etc/environment.d/10-fcitx5.conf" ]; then
    mkdir -p "$ROOTFS/etc/environment.d"
    cat << 'EOF' > "$ROOTFS/etc/environment.d/10-fcitx5.conf"
QT_IM_MODULE=fcitx
GTK_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
EOF
    chmod 0644 "$ROOTFS/etc/environment.d/10-fcitx5.conf"
fi

# im-config：X11 会话与非 KDE 应用认这一套（内容就一行 run_im fcitx5）
if [ ! -f "$ROOTFS/home/ubuntu/.xinputrc" ]; then
    printf 'run_im fcitx5\n' > "$ROOTFS/home/ubuntu/.xinputrc"
    chmod 0644 "$ROOTFS/home/ubuntu/.xinputrc"
fi

mkdir -p "$ROOTFS/etc/systemd/system/multi-user.target.wants"
for u in caihong-pen-button.service caihong-backlight-default.service caihong-powerkey.service; do
    ln -sf "/etc/systemd/system/$u" "$ROOTFS/etc/systemd/system/multi-user.target.wants/$u"
done
# 默认不再启用 caihong-rtc-sync.timer：真机 `/dev/rtc0`（rtc-pm8xxx）不提供 set_time，
# 写进去只会拿到 ENODEV，而系统时间每次开机都由网络校时，写 RTC 没有实际收益。
# unit 与脚本仍然留在镜像里，将来内核补上 set_time 只需重新启用这个软链。

echo "[extras] 笔杆键 / 背光默认 / powerdevilrc / 电源键熄屏 / libcanberra-pulse / fcitx5 自启 / caihong-accept / RTC 已铺入 $ROOTFS"
