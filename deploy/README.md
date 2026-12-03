# OnePlus Pad Pro (caihong) 双系统部署目录说明

本目录用于存放在一加平板 Pro（骁龙 8 Gen 3 / `OPD2404` / 代号 `caihong`）上实现 **原版 Android (ColorOS, Slot A) + Ubuntu 24.04 / 26.04 LTS ARM64 KDE Plasma Wayland (Slot B)** 双系统刷写所需的镜像资产、文档与轻量化工具。

> 刷入全部由手打命令完成，不提供 `.bat` 一键脚本。下面按「分区 → 合并解压 → 校验 → 刷入 → 切槽」的顺序给全，照抄即可。

---

## 文件与子目录说明

### 仓库内置（可直接获取）

| 路径 | 用途说明 |
| :--- | :--- |
| [00_repartition_guide.md](00_repartition_guide.md) | 内置 UFS 闪存无损缩容 `userdata` 并创建 `linux` 分区的详细命令指南 |
| [CaihongSwitcher.apk](CaihongSwitcher.apk) | Android 端双系统切换器（需 Root），用于在 Android 内一键切回 Ubuntu |
| [vbmeta_disabled_b.img](vbmeta_disabled_b.img) | 关闭 Slot B AVB 校验（flags=`0x3`）的 `vbmeta_b` 镜像，仅在设备提示验证失败无法启动时刷入 |
| `tools/qbootctl` | 预编译 ARM64 通用 UFS 槽位控制命令行工具 |
| `packages/` | 预编译 Ubuntu 适配包（`libcamera` 相机 ISP、Qualcomm Iris `VA-API` 驱动、`caihong-flashlight-gui`） |

### 需本地准备的大体积镜像（因超过 Git 单文件限制，未纳入 Git 跟踪）

在执行下面的刷入命令前，请先按 [../docs/BUILD_FROM_SOURCE.md](../docs/BUILD_FROM_SOURCE.md) 构建、或从 Release 下载：

* **`caihong-boot-linux.img`**：主线 Linux 7.3 内核与原生设备树镜像（由 `scripts/build_kernel_snapd.sh` 生成，刷入 `boot_b`）。
* **`caihong-ubuntu24-rootfs.ext4.sparse.img`** 或 **`caihong-ubuntu26-rootfs.ext4.sparse.img`**：Android Sparse 格式 KDE RootFS 镜像（24.04 由 `scripts/legacy/build_ubuntu24_kde_clean.sh` 生成，26.04 由 `scripts/p26/build_rootfs.sh` 生成；两者统一入口是 `scripts/build_ubuntu_kde.sh <版本>`），刷入 `linux` 分区。
* **（仅构建过程需要）**：
  * `linux-caihong-modules.pkg.tar.zst`、`caihong-platform-assets.tar.zst`（可通过 `python3 scripts/download_assets.py` 拉取）。
  * `ubuntu-base-24.04.5-base-arm64.tar.gz` 或 `ubuntu-base-26.04.1-base-arm64.tar.gz`（Canonical 官方 Base ARM64 基础包）。

---

## 一、分区：缩容 userdata、划出 `linux`

官方 Recovery 里**没有 `parted` / `sgdisk` / `fdisk`**，只有 `make_f2fs`、`mke2fs`、`partprobe`。所以分区是在**电脑上算好 GPT，再 `adb push` 用 `dd` 写回**，不依赖设备上的任何分区工具。

本机（512GB）实测数字，给 Linux 100GB：新 `userdata` = 3,769,068 → 99,372,287（391.59 GB），新 `linux` = 99,372,288 → 123,786,234（100.00 GB）。

```sh
# 1) 备份原表（两处都要）
adb exec-out 'dd if=/dev/block/sda bs=4096 count=64 2>/dev/null' > gpt_head.bin
adb exec-out 'dd if=/dev/block/sda bs=4096 skip=123786235 count=5 2>/dev/null' > gpt_backup_orig.bin

# 2) 电脑上算出新表（脚本见 00_repartition_guide.md 第 4 节，100 = 给 Linux 100GB）
python3 gpt_edit.py gpt_head.bin 100

# 3) 先备份表、后主表，写完回读校验
adb push gpt_backup.bin gpt_primary.bin /tmp/
adb shell 'dd if=/tmp/gpt_backup.bin  of=/dev/block/sda bs=4096 seek=123786235 conv=fsync'
adb shell 'dd if=/tmp/gpt_primary.bin of=/dev/block/sda bs=4096 seek=1 conv=fsync'
adb shell 'sync; partprobe /dev/block/sda'

# 4) bootloader 认账
adb reboot bootloader
fastboot getvar partition-size:linux     # 期望 0x17486FB000
```

- 必须用 `adb exec-out` 读盘，`adb shell 'dd …' >` 会 CRLF 污染。
- `userdata` 缩容后 f2fs 尺寸对不上，要在 recovery 里**清除数据/格式化数据分区**才能进 Android。
- 已经分过区（`partition-size:linux` 返回 `0x17486FB000`）就跳过本节。

完整脚本（`gpt_dump.py` / `gpt_edit.py` 全文）、自检输出与回滚命令见 [00_repartition_guide.md](00_repartition_guide.md)。

---

## 二、合并分片并解压（仅当拿到的是 `.part-*` 发布包）

以 26.04 为例；换 24.04 时把文件名里的 `26` 换成 `24`。

```sh
cat caihong-ubuntu26-rootfs.ext4.sparse.img.zst.part-* > rootfs.zst
zstd -d -f rootfs.zst -o caihong-ubuntu26-rootfs.ext4.sparse.img
rm -f rootfs.zst
```

## 三、校验（可选但建议）

```sh
sha256sum -c SHA256SUMS --ignore-missing
```

## 四、进 Fastboot 刷入

```sh
adb reboot bootloader
fastboot devices

# 关闭 Slot B 的 AVB 校验，并擦掉安卓的 DTBO（否则安卓设备树会盖掉主线设备树）
fastboot --disable-verity --disable-verification flash vbmeta_b vbmeta_disabled_b.img
fastboot erase dtbo_b

# 刷内核与根文件系统（rootfs 3~4 GB，需要几分钟，别中途拔线）
fastboot flash boot_b caihong-boot-linux.img
fastboot flash linux caihong-ubuntu26-rootfs.ext4.sparse.img

# 切到 Slot B 并重启
fastboot set_active b
fastboot reboot
```

> `fastboot flash linux` 写入的是 Android Sparse 格式镜像，Bootloader 会自行展开；**不要**先 `fastboot erase linux`，也不要自己过一遍 `img2simg`，否则会丢 `CHUNK_TYPE_FILL(0)` 语义导致首次挂载 ext4 报错。

## 五、切槽（双系统互切）

```sh
# 回 Android
fastboot set_active a && fastboot reboot

# 进 Ubuntu
fastboot set_active b && fastboot reboot
```

Android 内也可以用 `CaihongSwitcher.apk` 切到 Slot B；Ubuntu 内用 `sudo caihong-slot android --reboot` 切回 Android。

---

## 刷机前必须备份原厂分区

强烈建议在动任何分区与槽位前，先在 **Android Root Shell** 中导出原厂关键分区备份到电脑，以防误操作或未来还原：

```sh
adb shell "su -c 'dd if=/dev/block/by-name/boot_b of=/sdcard/stock_boot_b.img'"
adb shell "su -c 'dd if=/dev/block/by-name/dtbo_b of=/sdcard/stock_dtbo_b.img'"
adb shell "su -c 'dd if=/dev/block/by-name/vbmeta_a of=/sdcard/stock_vbmeta_a.img'"
adb shell "su -c 'dd if=/dev/block/by-name/vbmeta_b of=/sdcard/stock_vbmeta_b.img'"
adb pull /sdcard/stock_boot_b.img deploy/
adb pull /sdcard/stock_dtbo_b.img deploy/
adb pull /sdcard/stock_vbmeta_a.img deploy/
adb pull /sdcard/stock_vbmeta_b.img deploy/
```

---

## 预设 Ubuntu 系统信息

* **默认普通用户**：`ubuntu`（默认密码 `ubuntu`，免密 `sudo` 权限；CI 可在 workflow_dispatch 里填 `user_password` 覆盖）
* **系统管理员用户**：`root`（默认密码 `root`，可用 `root_password` 覆盖）
* **主机名**：`OnePlus-Pad-Pro`
* **桌面环境**：KDE Plasma Wayland，默认 200% HiDPI 缩放（24.04 → Plasma 5.27；26.04 → Plasma 6）
* **输入法**：fcitx5（拼音）；触摸虚拟键盘属于附加项，就算拉不起来也不影响拼音输入
* **调试通道**：开机自动开启 SSH（`22` 端口）与 USB ADB（`caihong-adbd`，可预置 PC 公钥实现免确认 `adb shell`）
