# OnePlus Pad Pro (caihong) 双系统无损分区操作指南

本文档指导如何在已解锁 BL + Root 的一加平板 Pro 上对内置 UFS 闪存划分出 `linux` 分区，实现 **原版 Android (ColorOS) + Ubuntu 24.04 / 26.04 ARM64** 双系统独立共存。

---

## 一、 原理说明

1. **A/B 槽位隔离**：
   * **Slot A**：保留原版 Android 内核（`boot_a`、`init_boot_a`、`dtbo_a`）。
   * **Slot B**：写入 Ubuntu 主线内核（`boot_b`），擦除 `dtbo_b`。
2. **磁盘空间分配**：
   * 一加平板 Pro 的主存储芯片为 `/dev/block/sda`，末尾分区为 `userdata`（Android 用户数据）。
   * 把 `userdata` 缩容（例如腾出 100GB），在末尾新建一个名为 `linux` 的 ext4 分区。
   * Android 启动时依然挂载 `userdata`；Ubuntu 启动时自动通过设备树参数 `root=PARTLABEL=linux` 挂载 `linux` 分区。

---

## 二、 分区操作步骤

> **重要：一加平板 Pro 的官方 Recovery 不带 `parted`。**
> 没有 parted 时，走电脑端 **9008（EDL）** 把改好的 GPT 写回，本节的 parted 段落整段跳过。
> 下面命令适用于**自带 `parted` 的环境**（第三方 TWRP，或已 root 的系统里装过 parted）。

### 1. 进入设备终端
```sh
adb reboot recovery
# 或直接在系统开机状态下用 root shell：
adb shell
su
```

### 2. 启动 parted
```sh
parted /dev/block/sda
```

### 3. 查看当前物理分区表
在 `(parted)` 交互提示符下输入：
```text
unit GB
print
```
找到最后一项（通常是编号最大的一项，名称为 `userdata`）。记录其：
* **Number（编号）**：例如 `31`
* **Start（起始位置）**：例如 `18.5GB`
* **End（结束位置）**：例如 `256GB`

### 4. 缩容 userdata 并新建 linux 分区

以总容量 256GB、给 Linux **100GB** 为例，分界点落在 `156GB`：

```text
rm 31
mkpart userdata ext4 18.5GB 156GB
mkpart linux ext4 156GB 100%
name 32 linux
print
quit
```

逐条解释：

| 命令 | 作用 |
| :--- | :--- |
| `rm 31` | 删掉 `userdata` 的分区项（只动 GPT 指针，不动数据） |
| `mkpart userdata ext4 18.5GB 156GB` | 用**原 Start** 重建 `userdata`，末尾收到 `156GB` |
| `mkpart linux ext4 156GB 100%` | 剩余空间全给 `linux` |
| `name 32 linux` | 给新分区打上 `PARTLABEL=linux`，内核靠它找根分区 |

*注意：`rm` 之后两个新分区会自动占用 31 / 32 号，`name` 要用 `print` 里看到的实际编号。`18.5GB` 必须原样照抄原来的 Start，否则安卓无法启动。**修改分区表前务必完整备份数据。***

### 5. 分完立刻做的事

不要急着刷 rootfs，先确认分区表是对的：

```sh
# 重启回 Android，确认能正常开机、存储容量变成 156GB 左右
adb reboot
# 再进 Fastboot
adb reboot bootloader
fastboot devices
```

确认无误后，按 [README.md](README.md#四进-fastboot-刷入) 的顺序刷入：

```sh
fastboot --disable-verity --disable-verification flash vbmeta_b vbmeta_disabled_b.img
fastboot erase dtbo_b
fastboot flash boot_b caihong-boot-linux.img
fastboot flash linux caihong-ubuntu26-rootfs.ext4.sparse.img
fastboot set_active b
fastboot reboot
```

---

## 三、 双系统切换方式

1. **在电脑端（Fastboot）切换**：
   ```sh
   # 回 Android
   fastboot set_active a && fastboot reboot
   # 进 Ubuntu
   fastboot set_active b && fastboot reboot
   ```
2. **在 Ubuntu 系统内直接切换回 Android**：
   * 打开终端输入：
     ```bash
     sudo caihong-slot android --reboot
     ```
   * 或在应用菜单中点击 **“切换到 Android”**，平板将自动设置 Slot A 并重启进入 ColorOS。
3. **在 Android 系统内切换回 Ubuntu**：
   * 用 `CaihongSwitcher.apk`（需 Root）点一下切换到 Slot B；
   * 或在已 Root 的终端（Termux / Magisk）中输入：
     ```bash
     su
     bootctl set-active-boot-slot 1
     reboot
     ```

---

## 四、 救砖

刷完进不去时，按住 **电源键 + 音量下** 强制重启进 Fastboot，切回 Slot A 即可回到原厂 ColorOS，数据不受影响：

```sh
fastboot set_active a
fastboot reboot
```
