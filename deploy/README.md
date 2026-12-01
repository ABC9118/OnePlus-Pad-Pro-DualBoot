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
* **`caihong-ubuntu24-rootfs.ext4.sparse.img`** 或 **`caihong-ubuntu26-rootfs.ext4.sparse.img`**：Android Sparse 格式 KDE RootFS 镜像（24.04 由 `scripts/build_ubuntu24_kde_clean.sh` 生成，26.04 由 `scripts/build_ubuntu26_kde.sh` 生成；两者统一入口是 `scripts/build_ubuntu_kde.sh <版本>`），刷入 `linux` 分区。
* **（仅构建过程需要）**：
  * `linux-caihong-modules.pkg.tar.zst`、`caihong-platform-assets.tar.zst`（可通过 `python3 scripts/download_assets.py` 拉取）。
  * `ubuntu-base-24.04.5-base-arm64.tar.gz` 或 `ubuntu-base-26.04.1-base-arm64.tar.gz`（Canonical 官方 Base ARM64 基础包）。

---

## 一、分区：缩容 userdata、划出 `linux`

> 一加平板 Pro 的**官方 Recovery 不带 `parted`**。如果你的环境里没有 parted，就得走电脑端 **9008（EDL）** 把改好的 GPT 写回；下面这段是在**有 parted 的环境**（第三方 TWRP / 已 root 系统自带 parted）里执行的命令。

以总容量 256GB、给 Linux 100GB 为例（数字按第 3 步 `print` 的实际结果改）：

```sh
adb shell
su

parted /dev/block/sda
```

进入 `(parted)` 后逐条执行：

```text
unit GB
print
```

记下最后一项 `userdata` 的 **编号 / Start / End**，然后：

```text
rm 31
mkpart userdata ext4 18.5GB 156GB
mkpart linux ext4 156GB 100%
name 32 linux
print
quit
```

- `rm 31` 只改 GPT 指针，不动数据；但**改分区表前务必先备份**。
- `18.5GB` 是原 `userdata` 的 Start，必须原样照抄，否则安卓起不来。
- 新建的两个分区自动占用 31 / 32 号，`name 32 linux` 就是给第二个分区打上 `PARTLABEL=linux`——Ubuntu 内核靠 `root=PARTLABEL=linux` 找根分区。

分完回 Android 确认能正常开机、`userdata` 容量已变小，再继续。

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

* **默认普通用户**：`ubuntu`（密码：`ubuntu`，免密 `sudo` 权限）
* **系统管理员用户**：`root`（密码：`root`）
* **主机名**：`OnePlus-Pad-Pro`
* **桌面环境**：KDE Plasma Wayland，默认 200% HiDPI 缩放（24.04 → Plasma 5.27；26.04 → Plasma 6）
* **输入法**：fcitx5（拼音）+ 触摸虚拟键盘，插拔磁吸键盘时自动切换
* **调试通道**：开机自动开启 SSH（`22` 端口）与 USB ADB（`caihong-adbd`，可预置 PC 公钥实现免确认 `adb shell`）
