# 一加平板 Pro（caihong）双系统

一加平板 Pro（`OPD2404` / 代号 `caihong` / 骁龙 8 Gen 3 / SM8650）的裸机双系统工程：
**原厂 ColorOS 17 与完整的 Linux 桌面装在同一台平板上，各自独占自己的分区，互不覆盖系统与数据。**

不跑虚拟机、不裁剪 Android、不替换 bootloader、也不切 A/B 槽位 —— 切换靠换 `boot` 分区里的内核。

**第一次来，先记住三句：**

1. 只支持一加平板 Pro（`OPD2404` / `caihong`）。别的机器别刷。
2. 前提：Bootloader 已解锁，Android 侧已有 Root（Magisk / KernelSU / APatch）。
3. 动手前先备份原厂 `boot`、`dtbo`、`vbmeta` —— 救砖全靠它们。

## 现在到哪一步了

| 项目 | 状态 |
| :--- | :--- |
| KDE 24.04（Plasma 5.27） | 可用 |
| KDE 26.04（Plasma 6） | 可用 |
| GNOME 26.04 | 可用，产线仍在收口 |
| 双系统互切（CaihongSwitcher / 控制中心 / fastboot） | 可用 |
| 控制中心统一到 deb | 进行中（P0） |
| 四条构建产线收口 | 进行中（P4） |
| Skyward recovery 的 `/data` 解密 | 未打通 |
| 刷入 Linux boot 后进入 recovery | 已知不通，需先刷回原厂 boot |

这张表是唯一的进度真相。细节与历史在 [docs/CHANGELOG.md](docs/CHANGELOG.md)。

## 双系统是怎么工作的

**槽位始终不变，唯一会变的是 `boot` 分区里放的是谁的内核。** 开机时 bootloader 只认 `boot` 里的东西，所以"切系统"这个动作的实质就是：把目标系统的 boot 镜像写进去，然后重启。

```mermaid
flowchart LR
    S["切换动作<br/>CaihongSwitcher / 控制中心 / fastboot"]
    S -->|"写入安卓 boot<br/>+ 安卓 dtbo"| Boot
    S -->|"写入 Linux boot<br/>擦除 dtbo"| Boot
    Boot["boot 分区（唯一，槽位不变）"] --> A["ColorOS 17<br/>super + userdata"]
    Boot --> B["Ubuntu + KDE / GNOME<br/>linux 分区"]
```

三个不变的分区各自归一个系统独占：

| 分区 | 归属 | 说明 |
| :--- | :--- | :--- |
| `super` | ColorOS | 安卓动态分区，缩容后原样保留，OTA 照常 |
| `userdata` | ColorOS | 安卓数据，缩容后原样保留 |
| `linux` | Ubuntu | 从 `userdata` 尾部划出的独立分区，Ubuntu 的根 |

两个跟着内核走的分区：

- **`boot`**：安卓内核 ↔ 主线 Linux 内核（内嵌 `sm8650-oneplus-caihong.dtb`）。linux 内核的 cmdline 指定 `root=PARTLABEL=linux`。
- **`dtbo`**：进安卓必须刷回安卓自己的 dtbo；进 Linux **必须擦除**，否则安卓 DTBO 会覆盖主线设备树。

这样设计的好处是安卓侧完全不用动：不切槽，就不会有"忘了切回来"把机器留在另一个槽上的情况，`super` 和 `userdata` 也永远不会被另一个系统碰到。代价是切换本身要写 `boot` 分区，写坏了就起不来 —— 所以两个切换入口都做了校验与回滚，没把握时用 fastboot 手动切。

## 可以刷哪几个版本

| 版本 | 桌面 | 适用 |
| :--- | :--- | :--- |
| Ubuntu 24.04 | KDE Plasma 5.27 | 稳定线，长期在用 |
| Ubuntu 26.04 | KDE Plasma 6 | 新栈，KWin 6 / QRHI 相关配置不同 |
| Ubuntu 26.04 | GNOME 26.04 | 独立产线，走 deb 装配 |

三条线共用同一套内核与分区方案，差别在 rootfs 与桌面栈。

## 硬件适配清单

| 模块 | 做了什么 | 相关文件 |
| :--- | :--- | :--- |
| **显示与高刷** | 3000×2120 支持 120/144Hz；强制 8-bit `AR24`（关掉 10-bit AR30、UBWC 与撕裂）+ 原生 Wayland，消除文字花屏与窗口闪烁 | `scripts/patch_nt36532_144hz.py`、`/etc/environment.d/90-caihong-display.conf` |
| **触控与手写笔** | Novatek NT36532E 触控、手写笔、自动旋转、供电与按键息屏策略 | `scripts/build_ubuntu24_kde_clean.sh` |
| **输入法与虚拟键盘** | 内核只在磁吸键盘真的接上时才创建键盘/触控板设备；`caihong-im-auto` 监听实体键盘热插拔，在虚拟键盘（24.04 `maliit-keyboard` / 26.04 `plasma-keyboard`）与 Fcitx5 拼音之间自动切换 | `scripts/patches/oneplus-pogo-dynamic-input.patch` |
| **后置手电筒** | 修正 PM8550 4CH Torch 步进电流为 `12.5mA/step`；脚本优先控制 `yellow:flash-0` sysfs，另有 Qt6 亮度界面 | `scripts/patches/leds-qcom-flash-pm8550-torch-ires.patch`、`scripts/rootfs_overlay/` |
| **相机与硬解** | 前后摄硬件 ISP（libcamera 0.7.2 + qcam）、高通 Iris VA-API、BPS striping 过滤 | `scripts/patches/libcamera-bps-striping-filter.patch`、`deploy/packages/` |
| **Wi-Fi / 蓝牙 / ADB** | 5GHz 主动扫描、`btmgmt` FIFO 封装防 systemd 卡死、NVRAM MAC 读写修复、开机即 ADB 与 SSH | `scripts/patch_hardware_mac_btmgmt.py` |
| **双系统互切** | 安卓端 Jetpack Compose App；Linux 端集成在控制中心里，都带写入校验与回滚 | `android_switcher/`、[docs/CONTROL_CENTER.md](docs/CONTROL_CENTER.md) |
| **控制中心** | 单文件 GTK4 + libadwaita GUI，管充电阈值、性能档、刷新率、彩条测试、日志与切系统 | [docs/CONTROL_CENTER.md](docs/CONTROL_CENTER.md) |

## 从零到能用

### 第一步：拿到两个镜像

在 [Releases](../../releases) 里按版本取，典型资产：

| 资产 | 用途 |
| :--- | :--- |
| `caihong-boot-linux.img` | 刷进 `boot` 的 Linux 内核 |
| `caihong-ubuntu{24,26}-rootfs.ext4.sparse.img.zst.part-*` | 分片发布的根文件系统，需合并解压 |
| `CaihongSwitcher-*.apk` | Android 端切系统 |
| `SHA256SUMS.*`、`BOOT-INFO.txt` | 校验与构建信息 |

要自己编的话见 [docs/BUILD_FROM_SOURCE.md](docs/BUILD_FROM_SOURCE.md)。

### 第二步：在 UFS 上划出 `linux` 分区

官方 Recovery 里没有 `parted`/`sgdisk`/`fdisk`（只有 `make_f2fs`、`mke2fs`、`partprobe`），所以分区**不在设备上做**：在电脑上把新 GPT 算好，`adb push` 进去 `dd` 回主表与备份表两个位置。

本机（512 GB）实测，给 Linux 100 GB：

| 项 | 值 |
| :--- | :--- |
| 磁盘 | 123,786,240 LBA × 4096 B（507.03 GB） |
| 新 `userdata` | 3,769,068 → 99,372,287（391.59 GB） |
| 新 `linux` | 99,372,288 → 123,786,234（100.00 GB） |

完整脚本、CRC 自检与回滚见 [deploy/00_repartition_guide.md](deploy/00_repartition_guide.md)。做完用 `fastboot getvar partition-size:linux` 验证，应为 `0x17486FB000`。

> 已经分过区（这条命令能返回上面那个值）就跳过，直接进第三步。

### 第三步：刷入 Linux 并首次启动

```sh
# 分片包先合并
cat caihong-ubuntu26-rootfs.ext4.sparse.img.zst.part-* > rootfs.zst
zstd -d rootfs.zst -o caihong-ubuntu26-rootfs.ext4.sparse.img

fastboot devices

# 内核写进 boot，擦掉安卓 dtbo（否则它会覆盖主线设备树）
fastboot flash boot caihong-boot-linux.img
fastboot erase dtbo

# 根文件系统写进 linux 分区（3~4 GB，要几分钟）
fastboot flash linux caihong-ubuntu26-rootfs.ext4.sparse.img

fastboot reboot
```

> 分区名若带槽后缀（`boot_a` / `dtbo_a`），按设备实际名字加。AVB 的处理见 [deploy/README.md](deploy/README.md)。

首次启动会自动把 `linux` 分区扩到完整容量。默认账户 `ubuntu`/`ubuntu`（免密 sudo）、`root`/`root`，主机名 `OnePlus-Pad-Pro`；想改就在 `workflow_dispatch` 里填 `user_password` / `root_password`，构建时直接写入镜像。

### 第四步：把切换打通

```sh
adb install CaihongSwitcher.apk    # 装进 ColorOS 并授予 Root
```

之后日常切换三条路都能走：

- **在 Android 里切到 Ubuntu**：打开 **CaihongSwitcher**，点切换 —— 它把 Linux 的 boot 写进 `boot`、擦掉 `dtbo`，然后重启。
- **在 Ubuntu 里切回 Android**：打开**控制中心**的「系统切换」页 —— 它把安卓的 boot 与 dtbo 写回去，然后重启。终端里也能直接调它的后端。
- **电脑端 manual / 救砖**：

```sh
# 回安卓
fastboot flash boot 安卓boot.img
fastboot flash dtbo 安卓dtbo.img
fastboot reboot

# 去 Linux
fastboot flash boot caihong-boot-linux.img
fastboot erase dtbo
fastboot reboot
```

## 构建是怎么组织的

三个仓库，环形依赖，交替推进：

| 仓库 | 职责 | 主要产物 |
| :--- | :--- | :--- |
| 本仓 `OnePlus-Pad-Pro-DualBoot` | 镜像装配：官方 ISO + caihong deb + 内核 → 可刷镜像 | release 里的 rootfs 分片、`caihong-boot-linux.img`、dtb、APK、校验和 |
| `ABC9118/caihong-debs` | 包仓：16 个 deb 的装配源 + 签名 APT 仓库 | release `apt-0.YYYYMMDD.N` |
| `Osilvfe/linux`（`caihong-v7.3`） | 内核补丁 + defconfig | `caihong-mainline` artifact |

镜像产线要 deb tag，包仓要镜像 release tag，所以一次功能落地是「镜像 → 抽包 → 再镜像」的交替循环。目标是把 11 条 workflow 收成四条产线：

| 产线 | 触发 | 输入 |
| :--- | :--- | :--- |
| `01-build-rootfs.yml` | `workflow_call` / `dispatch` | `ubuntu_version`、`desktop`、`release_name`、`user_name`（密码走 secrets） |
| `02-build-boot.yml` | 同上 | `kernel_ref`（留空读 `config/kernel.lock`） |
| `03-build-apk.yml` | 同上 | `version` |
| `04-release.yml` | 只 `dispatch` | 上面全部 + 两个密码 |

收口进行中，当前的实况与目标对照见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

**红线**：每个 workflow ≤ 150 行，超了抽 `scripts/*.sh`；每个参数只有一处真相（`config/boot-params.env`、`config/cmdline.txt`、`config/kernel.lock`）；外部输入钉到 sha，分支名不算版本。

## 救援：Skyward Recovery

设备上除 Android 与 Linux 外还有第三样东西 —— 一个装在独立 `recovery` 分区里的 Skyward recovery，用于分区、刷写、备份与 `/data` 抢救。源码在 [`ABC9118/skyward`](https://github.com/ABC9118/skyward)（fork 自 `kirklin/skyward`），本仓只放设备配置与说明。

`linux` 分区就是用它划出来的 —— 官方 recovery 没有分区工具。

| 能 | 不能 |
| :--- | :--- |
| 启动、分区、刷写、备份 | `/data` 解密与格式化 |
| 免授权 root adb shell、终端页 | 触摸（驱动会在 DRM commit 里挂死，故意不加载） |
| Wi-Fi | 振动（`qcom-haptics` 节点读取恒 EINVAL） |

**一个已知坑**：`boot` 里是 Linux 内核时，选择启动 recovery 会直接进入 Linux。这台机器的 `recovery` 分区是纯 ramdisk（`kernel_size = 0`），内核来自 `boot`。当前要进恢复，只能先把原厂 `boot` 刷回去，用完再刷回来：

```sh
fastboot flash boot 原厂boot.img && fastboot reboot recovery
```

## 文档索引

| 文档 | 讲什么 |
| :--- | :--- |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | 三个仓库、四条产线、当前实况与目标 |
| [docs/BUILD_FROM_SOURCE.md](docs/BUILD_FROM_SOURCE.md) | 从零复现：主机环境、内核编译、RootFS |
| [docs/CONTROL_CENTER.md](docs/CONTROL_CENTER.md) | 控制中心的页面、后端、deb 归属与验收 |
| [docs/GNOME.md](docs/GNOME.md) | GNOME 线 |
| [docs/P4_ACCEPTANCE.md](docs/P4_ACCEPTANCE.md) | 产线收口的验收标准 |
| [docs/CHANGELOG.md](docs/CHANGELOG.md) | 进度与历史 |
| [deploy/README.md](deploy/README.md) | 部署目录清单、分区/刷入/切槽全套命令、默认账号 |
| [deploy/00_repartition_guide.md](deploy/00_repartition_guide.md) | 无损缩容 `userdata` 并划出 `linux` 分区 |

## 排错

<details>
<summary><b>刷完卡开机、黑屏、或提示启动校验失败，怎么救回 Android？</b></summary>

长按 **电源 + 音量下** 强制进 Fastboot，把安卓的 boot 与 dtbo 刷回去：

```sh
fastboot flash boot 安卓boot.img
fastboot flash dtbo 安卓dtbo.img
fastboot reboot
```

原厂镜像在任何一次动手之前就该备份好，这时候就是它派上用场的时候。
</details>

<details>
<summary><b>为什么不能直接用 <code>img2simg</code> 生成 sparse 镜像刷 <code>linux</code>？</b></summary>

不先 `fastboot erase linux` 就刷 Android sparse 镜像时，bootloader 会跳过 `CHUNK_TYPE_FILL(0)` 和 `DONT_CARE` 块，磁盘残留旧数据会导致 ext4 元数据校验失败，回落成 `emergency_ro` 只读挂载。本仓库在打包阶段用 `scripts/fix_sparse_zero_metadata.py` 把 superblock、组描述符、bitmap、inode table、journal 相关分片全部改写成 `CHUNK_RAW`，从源头消掉这个问题。
</details>

<details>
<summary><b>进了 Ubuntu 之后手电筒不亮、拼音打不出中文、或者画面花屏？</b></summary>

- **手电筒**：确认内核打上了 `leds-qcom-flash-pm8550-torch-ires.patch`，且 `/usr/local/sbin/caihong-flashlight` 是新版脚本。
- **拼音**：先跑 `fcitx5-diagnose`，再查 `/home/ubuntu/.config/plasma-localerc` 里 `LANG` 是否为 `zh_CN.UTF-8`。另一个常见原因是镜像里 `dpkg.cfg.d/excludes` 的 locale 排除规则没删干净，`plasma-workspace-data` 的 zh_CN 会被丢掉。
- **虚拟键盘不弹**：属附加项，不影响拼音。查 `systemctl --user status caihong-im-auto.service`；接磁吸键盘时用 fcitx5 即可。
- **文字花屏 / 窗口闪烁**：查 `/etc/environment.d/90-caihong-display.conf` 里 `KWIN_DRM_PREFER_COLOR_DEPTH=24`、`FD_MESA_DEBUG=noubwc`、`WEBKIT_DISABLE_DMABUF_RENDERER=1`、`QT_QPA_PLATFORM=wayland;xcb`，以及 `kwinrc` 的 `AllowTearing=false`。26.04 的 KWin 6 走 QRHI，另需 `QSG_RHI_BACKEND=opengl`（freedreno 上 Vulkan 后端不稳）。
</details>

## 致谢

- 主线内核与平台适配基线：[Osilvfe/caihong-linux-rootfs](https://github.com/Osilvfe/caihong-linux-rootfs)、`Osilvfe/linux`（`caihong-v7.3`）
- Recovery：[kirklin/skyward](https://github.com/kirklin/skyward)
- UFS 分区与 GPT 编辑的参考实现：`qbootctl`
