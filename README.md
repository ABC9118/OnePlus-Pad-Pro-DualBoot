# 一加平板 Pro（caihong）双系统

一加平板 Pro（`OPD2404` / 代号 `caihong` / 骁龙 8 Gen 3 / SM8650）的裸机双系统工程：
**原厂 ColorOS 与完整的 Linux 桌面装在同一台平板上，各自独占自己的分区，互不覆盖系统与数据。**

不跑虚拟机、不裁剪 Android、不替换 bootloader、也不切 A/B 槽位 —— 切换靠启动菜单选谁。

**第一次来，先记住三句：**

1. 只支持一加平板 Pro（`OPD2404` / `caihong`）。别的机器别刷。
2. 前提：Bootloader 已解锁，Android 侧已有 Root（Magisk / KernelSU / APatch）。
3. 动手前先备份原厂 `boot`、`dtbo`、`vbmeta` —— 救砖全靠它们。

## 当前状态

| 项目 | 状态 |
| :--- | :--- |
| `2604-gnome-base` rootfs（ubuntu-base + 官方桌面元包） | 产线跑通，9 应用断言全 PASS |
| `2604-kde-deb` rootfs（KDE Plasma 6，dpkg 装配） | 产线跑通，未真机首启 |
| `2604-gnome-iso` rootfs（拆官方桌面 ISO） | 产线可跑，应用开关暂未接入 |
| 24.04 + KDE Plasma 5.27 | 已冻结在 `scripts/legacy/`，不再加功能 |
| 01 启动链（内核 + kShimC + boot） | 跑通，首次全链 13m17s |
| 03 APK | 可跑 |
| 04 发布汇总 | **重写后尚未试跑** |
| 批次 4（APK 去刷机逻辑） | 未开工 |
| 批次 5（旧产线清理、文档收口） | 未开工 |

进度与历史的完整记录在 [docs/CHANGELOG.md](docs/CHANGELOG.md)，暂停/恢复请看 [docs/RESUME-20261209.md](docs/RESUME-20261209.md)。

## 双系统是怎么工作的

三个分区固定归属，一个分区放启动载荷：

| 分区 | 尺寸 | 归属 | 说明 |
| :--- | :--- | :--- | :--- |
| `super` | 原样 | ColorOS | 安卓动态分区，缩容后原样保留，OTA 照常 |
| `userdata` | 364.7 GiB | ColorOS | 安卓数据，缩容后原样保留 |
| `linux` | 92.1 GiB | Linux | ext4 根，从 `userdata` 尾部划出 |
| `ARMADA_BOOT` | 1 GiB | 两者共用 | kShimC 外置启动分区（ext4），放 Linux 内核、DTB、initramfs |

尺寸的唯一真源是 [config/partitions.env](config/partitions.env)，任何脚本、文档都不许另写死数字。

**关键设计：Linux 内核不进 `boot.img`。** `boot.img` 里只有 Android 内核 + kShimC 运行体 + 启动清单，Linux 的全部载荷落在独立的 `ARMADA_BOOT` ext4 分区里。带来两个好处：

- 换内核不用重打 `boot.img`，也不用重新刷 `boot` 分区；
- `boot.img` 体积与结构保持 Android 侧认可的样子（`header_version=2`），不碰 Android 的启动链。

所以「切系统」的实质只剩一件事：**改启动菜单的默认项**。

```mermaid
flowchart LR
    M["kShimC 启动菜单<br/>（音量键选、电源键确认）"] -->|"默认项 = Android"| A["ColorOS<br/>super + userdata"]
    M -->|"默认项 = Linux"| B["ARMADA_BOOT<br/>内核 + DTB + initramfs"]
    B --> C["linux 分区<br/>ext4 根"]
```

切换入口有三处，都不刷分区，只写默认项：

- **Android 侧**：`CaihongSwitcher` APK（需要 Root）
- **Linux 侧**：控制中心的「系统切换」页
- **电脑侧**：直接改 `ARMADA_BOOT` 里的清单，或 `fastboot flash boot` 换一个 kShimC

`dtbo` 的处理：Android 的 dtbo 由 Android 内核自己用；Linux 侧走 `ARMADA_BOOT` 里的 DTB，与 `dtbo` 无关，因此**不需要再擦除 dtbo**。

## 三个 rootfs 变体

| 变体 | 基础 | 桌面 | 特点 |
| :--- | :--- | :--- | :--- |
| `2604-gnome-base` | `ubuntu-base` + 官方桌面元包 | GNOME 26.04 | 最快（约 10 分钟），最稳，9 个应用开关完整 |
| `2604-gnome-iso` | 拆官方 26.04.1 桌面 ISO | GNOME 26.04 | 约 45 分钟，应用开关暂未接入 |
| `2604-kde-deb` | `ubuntu-base` + dpkg 装配 | KDE Plasma 6 | 约 60 分钟，KWin 6 走 QRHI，未真机验证 |

24.04（Plasma 5.27）线已冻结，脚本留在 `scripts/legacy/`，只修 bug 不加功能。

## 构建期可选装的 9 个应用

`scripts/prod/thirdparty.lock` 是唯一清单，构建时用 `APPS` 选：

```bash
APPS=all              # 全装（默认）
APPS=none             # 一个不装，最小系统
APPS=dev,office       # 按分组
APPS=chrome,onlyoffice  # 按 id，可混写
```

| 分组 | 应用 |
| :--- | :--- |
| `dev` | Ghostty、micro、VS Code |
| `office` | ONLYOFFICE |
| `net` | Chrome、FlClash |
| `store` | 星火商店 |
| `input` | PAD-OSK 屏幕键盘、Clipboard Indicator |

每个应用在 `02` 与 `04` 的表单里都有勾选框和用途说明。许可与再分发条款见 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。

## 构建：四条产线

| 产线 | 触发 | 做什么 | 产物 |
| :--- | :--- | :--- | :--- |
| `01-build-boot.yml` | `workflow_call` / `dispatch` | 三个 job：`kernel`（主线内核）→ `kshim` ∥ `boot` | `caihong-mainline`、`caihong-kshim-<VER>`、`caihong-boot` |
| `02-build-rootfs.yml` | 同上 | 一个变体一条 run，按 `variant` 分 | `caihong-<variant>-rootfs.ext4.sparse.img` |
| `03-build-apk.yml` | 同上 | Android 端切系统 App | `CaihongSwitcher-apk` |
| `04-release.yml` | 只 `dispatch` | 三个变体可选、boot 可 rebuild 或 reuse，汇总发版 | Release 资产 |

`04` 把产物统一成对外名字：

| 资产 | 内容 |
| :--- | :--- |
| `boot_kshim-<VER>.img` | 带中文启动菜单的 Android boot（刷 `boot`） |
| `ARMADA_BOOT-<VER>.img` | 内核 + DTB 的 ext4 启动分区镜像（刷 `ARMADA_BOOT`） |
| `caihong-2604-<variant>-rootfs.ext4.sparse.img.zst[.part-NN]` | 根文件系统（zstd + Android sparse，>1800M 自动分卷） |
| `CaihongSwitcher-*.apk` | 启动菜单遥控器 |
| `SHA256SUMS.release` | 全部资产的校验和 |
| `LICENSE` / `NOTICE` / `THIRD-PARTY-NOTICES.md` / `SOURCES.md` | 许可与源码声明 |

**红线**：每个 workflow ≤ 150 行，超了抽 `scripts/*.sh`；每个参数只有一处真相（`config/boot-params.env`、`config/cmdline.txt`、`config/kernel.lock`、`config/kshim.env`、`config/partitions.env`）；外部输入钉到 sha，分支名不算版本。

内核版本的三方一致性：`config/kernel.lock` 的 `KERNEL_RELEASE`、`caihong-debs` 里 `caihong-kernel/VERSION`、成品 `vermagic` 必须逐字相同，否则开机只剩背光。

## 从零到能用

### 第一步：拿镜像

在 [Releases](../../releases) 里按变体取，典型资产见上面的表。要自己编见 [docs/BUILD_FROM_SOURCE.md](docs/BUILD_FROM_SOURCE.md)（01 产线需要本机原厂 `boot.img`，投放位置见 [stock/README.md](stock/README.md)）。

### 第二步：划出 `linux` 与 `ARMADA_BOOT` 分区

分区在设备上做，用 Skyward recovery 自带的 `sgdisk`。官方 Recovery 里没有分区工具，但 Skyward 的 ramdisk 里有 `sgdisk`、`make_f2fs`、`mkfs.ext4`、`mke2fs`、`e2fsck`、`fsck.f2fs`，进 Skyward 之后 `adb shell` 就能直接用。

本机（512 GB）实测布局：

| 项 | LBA 范围 | 容量 |
| :--- | :--- | :--- |
| `userdata` | 3,769,068 – 99,372,287 | 364.7 GiB |
| `linux` | 99,372,288 – 123,524,095 | 92.1 GiB |
| `ARMADA_BOOT` | 123,524,096 – 123,786,234 | 1024 MiB |

`-a 1` 是关掉 256 LBA 的自动对齐，这条不能省：一旦让 `sgdisk` 自己挪起点，`userdata` 的起点就不再是红线 3,769,068。

```bash
# 1) 进 Skyward，必须是 root
adb reboot recovery
adb shell id                                   # 必须 uid=0(root)

# 2) 先整表备份，落到电脑上
adb shell 'sgdisk --backup=/tmp/gpt_backup.bin /dev/block/sda'
adb pull /tmp/gpt_backup.bin

# 3) 抄下 userdata 的身份，四个字段后面要原样写回
adb shell 'sgdisk -i 14 /dev/block/sda'

# 4) 改表
adb shell 'sgdisk -d 14 /dev/block/sda'
adb shell 'sgdisk -a 1 -n 14:3769068:99372287 \
  -t 14:1B81E7E6-F50D-419B-A739-2AEEF8DA3335 \
  -u 14:534AF3B4-59D8-3D50-AEDF-7330B5E7C917 \
  -c 14:userdata /dev/block/sda'
adb shell 'sgdisk -a 1 -n 15:99372288:123524095 -t 15:8300 -c 15:linux /dev/block/sda'
adb shell 'sgdisk -a 1 -n 16:123524096:123786234 -t 16:8300 -c 16:ARMADA_BOOT /dev/block/sda'

# 5) 校验，结论行必须是 No problems found
adb shell 'sgdisk -v /dev/block/sda'
```

上面的 type GUID `1B81E7E6-…` 与 unique GUID `534AF3B4-…` 是本机实测值，**换机器必须用第 3 步读出来的值**，写错等于把 `/data` 变成安卓眼里的陌生分区。

改完表还开不了机，这是最容易翻车的一步：`userdata` 与 `metadata` 必须**同批重建**，只格 `userdata` 会稳定卡在 `init_user0_failed`。正确做法是在 Skyward 里走「文件系统修复（fsck / repair）+ 格式化数据分区」，让它按官方顺序先修 `metadata` 的 f2fs 元数据、再格 `userdata`。`dd` 清零 `metadata`、手敲 `make_f2fs`、`fastboot -w` 三条路都试过，全都不行 —— 只抹内容不重建，挂载端就报 `invalid crc_offset: 0`。

验收（安卓能起来之后）：`fastboot getvar partition-size:linux` 应为 `0x17486FB000`，`partition-size:ARMADA_BOOT` 应为 `0x3FFFB000`（1,073,721,344 字节）。

回滚只回分区表、不动文件系统内容：

```bash
adb push gpt_backup.bin /tmp/gpt_backup.bin
adb shell 'sgdisk --load-backup=/tmp/gpt_backup.bin /dev/block/sda'
adb shell 'sgdisk -v /dev/block/sda'
```

每一步的判据、踩坑表和回滚细节见 [docs/P2-PARTITION.md](docs/P2-PARTITION.md)。早期那套「电脑上算 GPT → `dd` 回主表与备份表」的离线路线留在 [deploy/00_repartition_guide.md](deploy/00_repartition_guide.md)，只作对照，不再推荐。

### 第三步：刷入并首启

**强烈建议用 fastbootd 刷，别停在 bootloader 的 fastboot 里刷大镜像。** bootloader 报的 `max-download-size` 通常只有几百 MB，`linux` 这种 92 GiB 级的分区要被切成几十上百段来回往返，既慢又容易在中途超时重传；fastbootd 跑在 recovery 内核上，下载缓冲大得多，同样的线和端口下吞吐明显更高，`ARMADA_BOOT`、`boot` 这种小分区顺手一起交给它，不必来回切模式。

rootfs 是 Android sparse 镜像，`fastboot` 要 raw，先转：

```bash
cat caihong-2604-gnome-base-rootfs.ext4.sparse.img.zst.part-* > rootfs.zst
zstd -d rootfs.zst -o rootfs.sparse.img
python3 tools/simg2img.py rootfs.sparse.img linux.img   # 或 simg2img
```

刷之前先看清 bootloader 的下载窗口有多小，再进 fastbootd：

```bash
adb reboot bootloader
fastboot getvar max-download-size   # bootloader 阶段通常只有几百 MB

fastboot reboot fastboot            # 切到 fastbootd
fastboot getvar is-userspace        # 期望 yes，确认已经在 fastbootd 里
fastboot flash ARMADA_BOOT ARMADA_BOOT-<VER>.img
fastboot flash boot boot_kshim-<VER>.img
fastboot flash linux linux.img      # 92 GiB 级，耗时取决于 USB 速率
fastboot reboot
```

任何一步报 `Write to device failed` / `timeout`，重跑该条即可（fastboot 是覆盖写，重刷同一分区不会写坏），但不要退回 bootloader 去刷 `linux`。

首启 60–90 s 黑屏是正常的（rootfs 首次挂载 + 服务首启）。`linux` 分区会被 `resize2fs` 自动撑满，首启时 `df -h /` 看到的值可能还小于 92 G，等一次重启就对了。

默认账户 `ubuntu`/`ubuntu`（免密 sudo）、`root`/`root`，主机名 `OnePlus-Pad-Pro`；想换就在 dispatch 表单里填 `user_name` / 密码，构建时直接写进镜像。

**已经能进系统时**，`linux` 分区不必用 fastboot 刷，设备内一条命令即可（流式写入，不落几十 GiB 临时文件）：

```bash
sudo bash ops/flash-rootfs.sh -t <tag>                 # 只刷 rootfs
sudo bash ops/flash-rootfs.sh -t <tag> --boot --kshim   # 连 boot 两个分区一起刷
```

### 第四步：装切换入口

```bash
adb install CaihongSwitcher-<VER>.apk   # 装进 ColorOS 并授予 Root
```

之后在 APK 或控制中心里点一下就能切，不需要再碰 fastboot。

## 硬件适配清单

| 模块 | 做了什么 | 相关文件 |
| :--- | :--- | :--- |
| **显示与高刷** | 3000×2120 支持 120/144Hz；强制 8-bit `AR24`（关掉 10-bit AR30、UBWC 与撕裂）+ 原生 Wayland，消除文字花屏与窗口闪烁 | `scripts/patch_nt36532_144hz.py` |
| **触控与手写笔** | Novatek NT36532E 触控、手写笔、自动旋转、供电与按键息屏策略 | `scripts/patches/` |
| **输入法与虚拟键盘** | 内核只在磁吸键盘真的接上时才创建键盘/触控板设备；`caihong-im-auto` 监听热插拔，在屏幕键盘与 Fcitx5 拼音之间自动切换 | `scripts/patches/oneplus-pogo-dynamic-input.patch` |
| **后置手电筒** | 修正 PM8550 4CH Torch 步进电流为 `12.5mA/step`；优先控制 `yellow:flash-0` sysfs | `scripts/patches/leds-qcom-flash-pm8550-torch-ires.patch` |
| **相机与硬解** | 前后摄硬件 ISP（libcamera）、高通 Iris VA-API、BPS striping 过滤 | `deploy/packages/` |
| **Wi-Fi / 蓝牙 / ADB** | 5GHz 主动扫描、`btmgmt` FIFO 封装防 systemd 卡死、NVRAM MAC 读写修复、开机即 ADB 与 SSH | `scripts/patch_hardware_mac_btmgmt.py` |
| **充电与电源** | 充电阈值、旁路充电、三档性能策略 | `scripts/install_caihong_ppd.sh` |
| **控制中心** | 单文件 GTK4 + libadwaita GUI：充电阈值、性能档、刷新率、彩条测试、日志、切系统 | [docs/CONTROL_CENTER.md](docs/CONTROL_CENTER.md) |

## 救援：Skyward Recovery

设备上还有第三样东西 —— 装在独立 `recovery` 分区里的 Skyward recovery，用于分区、刷写、备份与 `/data` 抢救。源码在 [`nahida9118/skyward-pad`](https://github.com/nahida9118/skyward-pad)（上游 `kirklin/skyward`），`linux` 与 `ARMADA_BOOT` 两个分区就是在它的 `adb shell` 里用 `sgdisk` 划出来的。

| 能 | 不能 |
| :--- | :--- |
| 启动、分区、刷写、备份 | `/data` 解密与格式化 |
| 免授权 root adb shell、终端页 | 触摸（驱动会在 DRM commit 里挂死，故意不加载） |
| Wi-Fi | 振动（`qcom-haptics` 节点读取恒 EINVAL） |

**一个已知坑**：`recovery` 分区在这台机器上是纯 ramdisk（`kernel_size = 0`），内核来自 `boot`。因此 `boot` 里换成 kShimC 之后，进恢复要走 kShimC 菜单的 recovery 入口；走不通时把原厂 `boot` 刷回去再用：

```sh
fastboot flash boot 原厂boot.img && fastboot reboot recovery
```

## 许可与来源

- 本仓库新增与修改的部分：**GPL-3.0**，全文见 [LICENSE](LICENSE)
- fork 血统、修改范围与商标声明：[NOTICE](NOTICE)
- 第三方组件逐条清单：[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)
- 二进制对应的源码获取方式：[SOURCES.md](SOURCES.md)

本项目基于 Ubuntu 官方软件包构建修改版镜像，**不是 Canonical 官方发行版**，与 Canonical 无隶属关系。

## 文档索引

| 文档 | 讲什么 |
| :--- | :--- |
| [docs/RESUME-20261209.md](docs/RESUME-20261209.md) | **暂停快照**：当前分支状态、未完成清单、恢复第一件事 |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | 三个仓库、四条产线、当前实况与目标 |
| [docs/BUILD_FROM_SOURCE.md](docs/BUILD_FROM_SOURCE.md) | 从零复现：主机环境、内核编译、rootfs |
| [docs/P2-PARTITION.md](docs/P2-PARTITION.md) | 分区方案与 GPT 改动 |
| [docs/P3-KSHIM.md](docs/P3-KSHIM.md) | kShimC 外置启动的协议与适配清单 |
| [docs/P3-FLASH-RUNBOOK.md](docs/P3-FLASH-RUNBOOK.md) | 刷机手册 |
| [docs/CONTROL_CENTER.md](docs/CONTROL_CENTER.md) | 控制中心的页面、后端、deb 归属与验收 |
| [docs/GNOME.md](docs/GNOME.md) | GNOME 线 |
| [docs/P4_ACCEPTANCE.md](docs/P4_ACCEPTANCE.md) | 产线收口的验收标准 |
| [docs/WHY-NO-SLOT.md](docs/WHY-NO-SLOT.md) | 为什么不切 A/B 槽位 |
| [docs/TODO.md](docs/TODO.md) | 已拍板的决策与待办 |
| [docs/CHANGELOG.md](docs/CHANGELOG.md) | 进度与历史 |
| [deploy/README.md](deploy/README.md) | 部署资产清单与命令 |
| [deploy/00_repartition_guide.md](deploy/00_repartition_guide.md) | 无损缩容 `userdata` 并划出两个新分区 |

## 排错

<details>
<summary><b>刷完卡开机、黑屏、或提示启动校验失败，怎么救回 Android？</b></summary>

长按 **电源 + 音量下** 强制进 Fastboot，把安卓的 boot 与 dtbo 刷回去：

```sh
fastboot flash boot 安卓boot.img
fastboot flash dtbo 安卓dtbo.img
fastboot reboot
```
</details>

<details>
<summary><b>开机只剩背光，进不去 Linux？</b></summary>

先怀疑内核版本三方不一致：`config/kernel.lock` 的 `KERNEL_RELEASE`、`caihong-debs` 的 `caihong-kernel/VERSION`、镜像里的 vermagic 必须逐字相同。背光能亮说明内核起来了但找不到根，查 `ARMADA_BOOT` 里的清单指向的 rootfs 分卷是否完整。
</details>

<details>
<summary><b>为什么不能直接用 <code>img2simg</code> 生成的 sparse 镜像刷 <code>linux</code>？</b></summary>

不先 `fastboot erase linux` 就刷 Android sparse 镜像时，bootloader 会跳过 `CHUNK_TYPE_FILL(0)` 与 `DONT_CARE` 块，磁盘残留旧数据导致 ext4 元数据校验失败，回落成 `emergency_ro` 只读挂载。本仓库在打包阶段用 `scripts/fix_sparse_zero_metadata.py` 把 superblock、组描述符、bitmap、inode table、journal 的分片改写成 `CHUNK_RAW`，从源头消掉这个问题。
</details>

<details>
<summary><b>进了 Linux 之后手电筒不亮、拼音打不出中文、或画面花屏？</b></summary>

- **手电筒**：确认内核打上了 `leds-qcom-flash-pm8550-torch-ires.patch`，且 `/usr/local/sbin/caihong-flashlight` 是新版脚本。
- **拼音**：先跑 `fcitx5-diagnose`，再查 `/home/ubuntu/.config/plasma-localerc` 里 `LANG` 是否为 `zh_CN.UTF-8`；另一个常见原因是镜像里 `dpkg.cfg.d/excludes` 的 locale 排除规则没删干净。
- **虚拟键盘不弹**：查 `systemctl --user status caihong-im-auto.service`；接磁吸键盘时用 fcitx5。
- **文字花屏 / 窗口闪烁**：查 `/etc/environment.d/90-caihong-display.conf` 里 `KWIN_DRM_PREFER_COLOR_DEPTH=24`、`FD_MESA_DEBUG=noubwc`、`WEBKIT_DISABLE_DMABUF_RENDERER=1`、`QT_QPA_PLATFORM=wayland;xcb`，以及 `kwinrc` 的 `AllowTearing=false`；KDE 线的 KWin 6 另需 `QSG_RHI_BACKEND=opengl`。
</details>

## 致谢

- 主线内核与平台适配基线：[`Osilvfe/linux`](https://github.com/Osilvfe/linux)（`caihong-v7.3`）、[`Osilvfe/caihong-linux-rootfs`](https://github.com/Osilvfe/caihong-linux-rootfs)
- kShimC 启动菜单基座：[`ZEGEIZI/kShimC-oneplus-pad2-pro`](https://github.com/ZEGEIZI/kShimC-oneplus-pad2-pro)
- Recovery：[`kirklin/skyward`](https://github.com/kirklin/skyward)
- UFS 分区与 GPT 操作：Caleb Connolly 的 `qbootctl`
- 本仓库的上游：[`SuJiuOvO/OnePlus-Pad-Pro-DualBoot`](https://github.com/SuJiuOvO/OnePlus-Pad-Pro-DualBoot)