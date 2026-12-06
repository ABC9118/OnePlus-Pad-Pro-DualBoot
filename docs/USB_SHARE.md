# USB 共享（caihong-usbshare）

把 Ubuntu 侧的文件通过 USB 交给 Windows 或 macOS，电脑上直接出现一个名为
`CAIHONG` 的可移动磁盘。走的是 USB mass storage（UMS），不是 MTP。

## 为什么不是 MTP

Linux 侧没有可用的 MTP responder：libmtp 只有 client，AOSP 的 Mtpd 依赖
Android 的 MediaProvider 和 Binder，搬不过来。自实现 PTP/MTP 服务端工作量大且
兼容性难保证。UMS 在两端都免驱，代价是块设备独占（见下文）。

Android 侧原生 MTP 不受影响：切回 Android 插电脑，看到的是 Android 分区；
`caihong-usbshare` 只服务 Ubuntu 侧的文件。

## 前提

- 内核开了 `CONFIG_USB_CONFIGFS` 与 `CONFIG_USB_CONFIGFS_MASS_STORAGE`；caihong_defconfig 已开，不用重编。
- USB 控制器处于 device 角色：`ls /sys/class/udc` 有输出。为空时先试
  `echo device > /sys/class/usb_role/*/role`，设备名以 `ls /sys/class/usb_role` 为准。
- 已装 `caihong-usbshare`（`caihong-desktop-gnome` 与 `caihong-desktop-kde` 都依赖它）。

## 用法

```sh
sudo caihong-usbshare on       # 交给电脑，先卸载本机挂载
sudo caihong-usbshare status   # 看当前是交给电脑还是本机在用
sudo caihong-usbshare off      # 收回，重新挂回 /mnt/caihong-share
```

首次 `on` 会在 `/var/lib/caihong/usbshare.img` 创建 16 GiB 稀疏镜像并格式化为
exFAT（卷标 `CAIHONG`）。开机时该镜像自动 loop 挂载到 `/mnt/caihong-share`，
平时当普通目录用。

## 独占是硬约束

mass storage 把整块设备交给电脑。`on` 会先 `umount`，有进程占用时报出进程并
拒绝切换。电脑端写完请先“安全弹出”，再执行 `caihong-usbshare off`；
直接拔线可能写坏 exFAT。

## 参数

`/etc/caihong/usbshare.conf`（conffiles 保护，升级不覆盖）：

| 项 | 默认 | 说明 |
|---|---|---|
| `SIZE_GB` | 16 | 镜像容量，只在镜像不存在时生效；改大小要先删镜像（会丢数据） |
| `IMG` | `/var/lib/caihong/usbshare.img` | 镜像路径 |
| `MNT` | `/mnt/caihong-share` | 本机挂载点 |
| `RO` | 0 | 1 = 电脑端只读；可写时拔线有损坏风险 |
| `OWNER_UID` | 1000 | 挂回本机时的属主（exFAT 无 Unix 权限，靠挂载参数） |

## 故障排查

| 现象 | 先查什么 | 处理 |
|---|---|---|
| `没有 /sys/class/udc` | `ls /sys/class/udc` | 控制器在 host 模式，切 role 或确认设备树没钉死 host |
| `绑定 UDC 失败` | `cat /sys/kernel/config/usb_gadget/*/UDC` | 被其他 gadget 占用；先解绑再试 |
| 电脑看不到盘 | 线材、换口 | 用支持数据的 USB-C 线，换到电脑直连口 |
| `挂载失败` | `fsck.exfat -y /var/lib/caihong/usbshare.img` | 上次拔线写坏，修复后重新 `off` |
| 挂回后属主不对 | `ls -ln /mnt/caihong-share` | 改 `OWNER_UID` 后 `off` 再 `on` |
