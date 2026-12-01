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
> 因此本机实际采用的是**电脑端 9008（EDL）重刷分区表**：把缩容后的 GPT 表连同分区定义一起写回，而不是在设备上跑 `parted`。
> 下面第 2 节的 `parted` 命令仅适用于**自带 `parted` 的第三方 Recovery（如 TWRP）**，走 EDL 路径的可以整段跳过。

### 1. 进入设备终端（仅 parted 路径需要）
平板开机并连接电脑，确保打开 USB 调试，然后在终端执行：
```sh
adb reboot recovery
# 或直接在系统开机状态下用 root shell：
adb shell
su
```

### 2. 启动 parted（仅当你的 Recovery 提供 parted）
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

### 4. 重新划分 userdata 与新建 linux 分区
假设总容量 256GB，起始位置为 `18.5GB`，希望留出 64GB 给 Ubuntu，则分界点选在 `192GB`：

```text
rm <userdata编号>
mkpart userdata ext4 <原Start位置> 192GB
mkpart linux ext4 192GB 100%
name <新linux分区编号> linux
print
quit
```

*注意：`rm <编号>` 只改 GPT 分区表指针，只要起始扇区完全一致，多数情况下文件系统内容还在，但**修改分区表前必须完整备份数据**。*

### 5. 分完立刻做的事

分区表改完后**不要急着刷 rootfs**，先确认：

```sh
# 回到 Android 系统，确认能正常开机、userdata 容量已缩容
# 再进 Fastboot
adb reboot bootloader
fastboot devices
```

确认 `linux` 分区已存在（`fastboot getvar all` 里可以看到分区表），再按 [README.md](README.md#刷入命令手打逐条执行) 的 fastboot 命令逐条刷入：

```sh
fastboot --disable-verity --disable-verification flash vbmeta_b vbmeta_disabled_b.img
fastboot erase dtbo_b
fastboot flash boot_b caihong-boot-linux.img
fastboot flash linux caihong-ubuntu26-rootfs.ext4.sparse.img
fastboot --set-active=b
fastboot reboot
```

---

## 三、 双系统切换方式

1. **在电脑端（Fastboot）切换**：
   ```sh
   # 回 Android
   fastboot --set-active=a && fastboot reboot
   # 进 Ubuntu
   fastboot --set-active=b && fastboot reboot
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
fastboot --set-active=a
fastboot reboot
```
