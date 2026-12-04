# G5 打磨清单（据真机反馈 2026-12-04）

测试环境：**KDE 镜像 + 手动 `apt install --no-install-recommends gnome-shell gnome-session …`**，
由 sddm 启动 GNOME 50.1 Wayland 会话。不是 GNOME 镜像本身。

这条前提很重要：Dock 缺失、Yaru 主题缺失、GNOME 应用少、拼音缺失，很大程度上是
「裸装 GNOME」而不是「镜像的样子」。镜像用的 `minimal.squashfs` 就是
`ubuntu-desktop-minimal`，Yaru / Dock / 全套 GNOME 应用应该在树里（G3 报告会验证）。

但下面四条是真问题，与裸装无关。

---

## P0 — 阻塞「日常可用」

### P0-1 GNOME Shell 卡住 → 闪退 → 回内核 console → 回登录界面

现象：桌面突然卡住，闪退到内核输出界面，过一会回登录界面，重新登录才能进。
这就是 **gnome-shell 进程崩溃 + gdm/sddm 重开会话**，不是整机重启。

怀疑点（按可能性排序）：

1. **GPU hang / GMU 通信异常**。开机日志里已有：
   `platform 3d6a000.gmu: delay in fenced register write (0x8a1)`
   且 `devfreq 3d00000.gpu` 的 `max=366MHz`（Adreno 750 标称 900–1004MHz）。
   GPU 上限只有三成多，mutter 提交的帧一旦超过它能承载的量，就容易 TDR → 合成器 crash。
2. **OPP 表不全**。若 `available_frequencies` 最高就是 366MHz，需改内核 GPU OPP。
3. freedreno 在某条 EGL 路径上崩（zink / 某些格式）。可先试 `GSK_RENDERER=gl` 对照。

定位命令（真机，GNOME 会话里）：

```bash
coredumpctl list --no-pager | tail -20
journalctl -b -p err --no-pager | tail -60
journalctl -b --no-pager | grep -iE 'gnome-shell|mutter|segfault|core dump|GPU hang|drm.*error|msm|timed out' | tail -40
cat /sys/class/devfreq/3d00000.gpu/available_frequencies
```

判据：
- `coredumpctl` 里有 `gnome-shell` / `mutter` 的 core → 合成器自己崩，看 stack。
- 日志里有 `gpu hang` / `TDR` / `fence timeout` → 是 GPU 侧，归内核。
- 两者都没 → 可能是 OOM（内存不足导致被杀），看 `oom-kill`。

### P0-2 屏幕亮度完全不受控

已知事实：`/sys/class/backlight/ktz8866-backlight/` 存在，`cur=610 max=2047`。
GNOME 亮度滑块无效。KDE 线也有同一问题（已有 `caihong-fix-kwin-brightness`）。

三步验证（区分“写不进”还是“写了不生效”）：

```bash
ls -l /sys/class/backlight/
cat /sys/class/backlight/ktz8866-backlight/brightness
sudo sh -c 'echo 300 > /sys/class/backlight/ktz8866-backlight/brightness'; echo rc=$?
cat /sys/class/backlight/ktz8866-backlight/brightness
```

- `echo` 报 Permission denied → udev 规则问题：给 backlight 加 `SUBSYSTEM=="backlight", TAG+="systemd", MODE="0664", GROUP="video"`。
- `echo` 成功、`brightness` 变了但屏幕不变 → ktz8866 驱动的 brightness 回调没接到寄存器，归内核。
- `echo` 成功、读回也变了、但 GNOME 滑块不动它 → gsd-power 没找到设备，查 `journalctl -b | grep -i backlight`。

另：任务 #24 记录 `systemd-backlight@ktz8866` 失败，与此同源。

---

## P1 — 影响体验，不阻塞

### P1-1 144Hz 花屏，且总被设回 144Hz

面板：`card0-DSI-1`，`3000x2120`。144Hz 下花屏 = DPU/DSI 带宽或 timing 不够。

处理方向：**镜像默认锁 60Hz**，把 144Hz 从可见 mode 里去掉或降优先级。
两个层次：
1. 内核 DSI 面板驱动里，把 144Hz 的 `display-timings` 放到列表末尾或删除（最彻底，gnome 看不到就选不了）。
2. rootfs 预置 `/etc/xdg/monitors.xml`（mutter 会读，作为默认布局）。

验证：`cat /sys/class/drm/card0-DSI-1/modes`；`gnome-randr` 或显示设置里看可选刷新率。

### P1-2 短按音量键弹出关机菜单（应息屏 / 调音量）

说明音量键上报的不是 `KEY_VOLUMEUP/DOWN`，而是被当成了 `KEY_POWER`
（GNOME 的 `power-button-action=interactive` 就是弹关机菜单；这条设置在 `caihong-gnome` 的
gschema override 里已经写了，所以只要上报 POWER 就必然弹菜单）。

定位：

```bash
sudo libinput debug-events --show-keycodes
# 按住音量键，看它报的是 key 114/115（VOLUMEUP/DOWN）还是 116（POWER）
```

若报 116，则改内核键位映射：`gpio-keys` 或 `pmic_pwrkey` 的 `linux,code`，
以及 `/etc/udev/hwdb.d/` 里的 key remap。这是内核/DT 层的事，归 G5 内核侧。

### P1-3 无拼音输入法

口径：**用 IBus，不用 fcitx5**（已定）。镜像需要预置：

- 包：`ibus` `ibus-libpinyin` `ibus-gtk3` `ibus-gtk4` `fonts-noto-cjk` `language-pack-zh-hans`
- 默认输入法：`im-config -n ibus`
- 引擎启用：`gsettings set org.gnome.desktop.input-sources sources "[('xkb','us'),('ibus','libpinyin')]"`
- 环境：`/etc/environment` 加 `GTK_IM_MODULE=ibus` `QT_IM_MODULE=ibus` `XMODIFIERS=@im=ibus`

### P1-4 默认语言要中文

- `/etc/default/locale`：`LANG=zh_CN.UTF-8` `LANGUAGE=zh_CN:zh`
- `locale-gen zh_CN.UTF-8`（postinst 里跑）
- 中文层 `minimal.zh.squashfs` 已叠，但那只带 language-pack，不改默认 locale

---

## P2 — 完整性

### P2-1 「一整套环境，跟 ISO 装出来一样」

现在 G3 用 `stack_standard=false`，只有 `minimal.squashfs`（最小桌面）。
要接近 ISO 装完的效果，叠 `minimal.standard.squashfs`（+488M 压缩）：

```
stage=g3, stack_standard=true
```

它带来完整 GNOME 应用集（文档、图像、媒体播放器等）。

### P2-2 Dock / Yaru 主题

理论上 `minimal.squashfs` 已含 `ubuntu-desktop-minimal` → `yaru-theme-*` + `gnome-shell-extension-ubuntu-dock`。
G3 断言里要明确验证这几个包在不在，不在则由 `caihong-gnome` 的 Depends 补。

### P2-3 已验证正常

- 音频（扬声器 + 麦克风，PipeWire 1.6.2）
- 触摸屏（Novatek NT36532E）
- 手写笔触摸 + 笔上按键切换触控板
- WiFi 5GHz / 蓝牙 / 加速度计 / 环境光

---

## 执行顺序

1. 先拿 P0-1 / P0-2 的真机日志（不看到日志不改代码）。
2. 同轮把 P1-3 / P1-4（中文 + 拼音 + locale）写进 `caihong-gnome` 的 tree 与 postinst。
3. P1-1（锁 60Hz）与 P1-2（音量键）归内核，与 GPU OPP 一起做一次内核构建。
4. P2-1 用 `stack_standard=true` 重出一版镜像。
