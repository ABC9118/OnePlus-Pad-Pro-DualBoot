# GNOME g3 报告 2026-12-04T13:16:45Z

## 环境
```
aarch64
4
               total        used        free      shared  buff/cache   available
Mem:              15           1          13           0           1          14
Filesystem      Size  Used Avail Use% Mounted on
/dev/root       145G   39G  106G  27% /
```

## 参数
```
stage   : g3
base    : casper/minimal.squashfs
locale  : casper/minimal.zh.squashfs
standard: false
deb_tag : apt-0.20261204.7
publish : true
```

## 工具
```
unsquashfs version 4.6.1 (2023/03/25)
copyright (C) 2023 Phillip Lougher <phillip@squashfs.org.uk>
rsync  version 3.2.8  protocol version 31
Usage: img2simg [-s] <raw_image_file> <sparse_image_file> [<block_size>]
*** Zstandard CLI (64-bit) v1.6.0, by Yann Collet ***
```

## ISO
```
url: https://cdimage.ubuntu.com/releases/26.04/release/ubuntu-26.04.1-desktop-arm64.iso
name: ubuntu-26.04.1-desktop-arm64.iso
sha256: c54d196489d3c867975fb3bbb72ca52ec2e137456e305481f81096304e4d2517
```

sha256 校验通过
```
Filesystem      Size  Used Avail Use% Mounted on
/dev/root       145G   43G  102G  30% /
```

## 挂载
```
casper squashfs 层数: 21
-r--r--r-- 1 root root 2.9G Aug 26 10:09 /mnt/iso/casper/minimal.squashfs
-r--r--r-- 1 root root  16M Aug 26 10:15 /mnt/iso/casper/minimal.zh.squashfs
```

## 解压前
```
Filesystem      Size  Used Avail Use% Mounted on
/dev/root       145G   43G  102G  30% /
Filesystem       Inodes  IUsed    IFree IUse% Mounted on
/dev/root      19529728 699776 18829952    4% /
```

## squashfs superblock
```
Found a valid SQUASHFS 4:0 superblock on /mnt/iso/casper/minimal.squashfs.
Creation or last append time Wed Aug 26 10:09:43 2026
Filesystem size 3112999897 bytes (3040038.96 Kbytes / 2968.79 Mbytes)
Compression xz
Block size 131072
Filesystem is exportable via NFS
Inodes are compressed
Data is compressed
Uids/Gids (Id table) are compressed
Fragments are compressed
Always-use-fragments option is not specified
Xattrs are compressed
Duplicates are removed
Number of fragments 10218
```

## 中文层失败日志
```

FATAL ERROR: dir_scan: failed to make directory /home/runner/work/_temp/layer/zh, because No such file or directory
Parallel unsquashfs: Using 4 processors
7251 inodes (4111 blocks) to write

```

## 解压后
```
rootfs: 6.1G
Filesystem      Size  Used Avail Use% Mounted on
/dev/root       145G   49G   96G  34% /
Filesystem       Inodes  IUsed    IFree IUse% Mounted on
/dev/root      19529728 879612 18650116    5% /
```

## 清理日志
```
rm /home/ubuntu
sed -i /^ubuntu:/d etc/passwd
sed -i /^ubuntu:/d etc/shadow
sed -i /^ubuntu:/d etc/group
sed -i /^ubuntu:/d etc/gshadow
rm getty@tty1 autologin dir
strip AutomaticLogin in gdm3/custom.conf
rm xdg autostart live 项
rm ubiquity / casper
hostname=caihong, machine-id 清空
resolv.conf 软链保留: ../run/systemd/resolve/stub-resolv.conf
fstab 覆盖
useradd ubuntu (uid 1000)
BAD PASSWORD: The password is shorter than 8 characters
chpasswd ubuntu:ubuntu
BAD PASSWORD: The password is shorter than 8 characters
chpasswd root:root
Created symlink /home/runner/work/_temp/rootfs/etc/systemd/system/default.target → /usr/lib/systemd/system/graphical.target.
Synchronizing state of gdm3.service with SysV service script with /usr/lib/systemd/systemd-sysv-install.
Executing: /usr/lib/systemd/systemd-sysv-install --root=/home/runner/work/_temp/rootfs enable gdm3
```

## 依赖解析
```
Inst caihong-audio (0.20261204.7 localhost [arm64])
Inst caihong-platform (0.20261204.7 localhost [arm64])
Inst caihong-kernel (7.3.0+git65fe223.20261204.7 localhost [arm64])
Inst caihong-sensors (0.20261204.7 localhost [arm64])
Inst libinput-bin [1.31.1-1ubuntu1.1] (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst libinput10 [1.31.1-1ubuntu1.1] (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst python3-libevdev (0.13.1-1 Ubuntu:26.04/resolute [all])
Inst python3-pyudev (0.24.3+tests-0ubuntu2 Ubuntu:26.04/resolute [all])
Inst libinput-tools (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst caihong-im (0.20261204.7 localhost [arm64])
Inst fonts-adwaita-sans (49.0+dfsg-2 Ubuntu:26.04/resolute [all])
Inst fonts-adwaita (49.0+dfsg-2 Ubuntu:26.04/resolute [all])
Inst gnome-session (50.1-0ubuntu0.1 Ubuntu:26.04/resolute-updates [all])
Inst gnome-terminal-data (3.58.0-1ubuntu1 Ubuntu:26.04/resolute [all])
Inst gnome-terminal (3.58.0-1ubuntu1 Ubuntu:26.04/resolute [arm64])
Inst caihong-gnome (0.20261204.7 localhost [all])
Inst caihong-desktop-gnome (0.20261204.7 localhost [arm64])
Conf caihong-audio (0.20261204.7 localhost [arm64])
Conf caihong-platform (0.20261204.7 localhost [arm64])
Conf caihong-kernel (7.3.0+git65fe223.20261204.7 localhost [arm64])
Conf caihong-sensors (0.20261204.7 localhost [arm64])
Conf libinput-bin (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Conf libinput10 (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Conf python3-libevdev (0.13.1-1 Ubuntu:26.04/resolute [all])
Conf python3-pyudev (0.24.3+tests-0ubuntu2 Ubuntu:26.04/resolute [all])
Conf libinput-tools (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Conf caihong-im (0.20261204.7 localhost [arm64])
Conf fonts-adwaita-sans (49.0+dfsg-2 Ubuntu:26.04/resolute [all])
Conf fonts-adwaita (49.0+dfsg-2 Ubuntu:26.04/resolute [all])
Conf gnome-session (50.1-0ubuntu0.1 Ubuntu:26.04/resolute-updates [all])
Conf gnome-terminal-data (3.58.0-1ubuntu1 Ubuntu:26.04/resolute [all])
Conf gnome-terminal (3.58.0-1ubuntu1 Ubuntu:26.04/resolute [arm64])
Conf caihong-gnome (0.20261204.7 localhost [all])
Conf caihong-desktop-gnome (0.20261204.7 localhost [arm64])
```

## 装包失败
```
Fetched 1536 kB in 1s (1151 kB/s)
E: Can not write log (Is /dev/pts mounted?) - posix_openpt (19: No such device)
Selecting previously unselected package caihong-audio.
(Reading database ... 166445 files and directories currently installed.)
Preparing to unpack .../00-caihong-audio_0.20261204.7_arm64.deb ...
Unpacking caihong-audio (0.20261204.7) ...
Selecting previously unselected package caihong-platform.
Preparing to unpack .../01-caihong-platform_0.20261204.7_arm64.deb ...
Unpacking caihong-platform (0.20261204.7) ...
Replacing files in old package bluez (5.85-4ubuntu0.1) ...
Replacing files in old package alsa-ucm-conf (1.2.15.3-1ubuntu1.5) ...
Selecting previously unselected package caihong-kernel.
Preparing to unpack .../02-caihong-kernel_7.3.0%2Bgit65fe223.20261204.7_arm64.deb ...
Unpacking caihong-kernel (7.3.0+git65fe223.20261204.7) ...
Selecting previously unselected package caihong-sensors.
Preparing to unpack .../03-caihong-sensors_0.20261204.7_arm64.deb ...
Unpacking caihong-sensors (0.20261204.7) ...
Preparing to unpack .../04-libinput-bin_1.31.1-1ubuntu1.2_arm64.deb ...
Unpacking libinput-bin (1.31.1-1ubuntu1.2) over (1.31.1-1ubuntu1.1) ...
Preparing to unpack .../05-libinput10_1.31.1-1ubuntu1.2_arm64.deb ...
Unpacking libinput10:arm64 (1.31.1-1ubuntu1.2) over (1.31.1-1ubuntu1.1) ...
Selecting previously unselected package python3-libevdev.
Preparing to unpack .../06-python3-libevdev_0.13.1-1_all.deb ...
Unpacking python3-libevdev (0.13.1-1) ...
Selecting previously unselected package python3-pyudev.
Preparing to unpack .../07-python3-pyudev_0.24.3+tests-0ubuntu2_all.deb ...
Unpacking python3-pyudev (0.24.3+tests-0ubuntu2) ...
Selecting previously unselected package libinput-tools.
Preparing to unpack .../08-libinput-tools_1.31.1-1ubuntu1.2_arm64.deb ...
Unpacking libinput-tools (1.31.1-1ubuntu1.2) ...
Selecting previously unselected package caihong-im.
Preparing to unpack .../09-caihong-im_0.20261204.7_arm64.deb ...
Unpacking caihong-im (0.20261204.7) ...
Selecting previously unselected package fonts-adwaita-sans.
Preparing to unpack .../10-fonts-adwaita-sans_49.0+dfsg-2_all.deb ...
Unpacking fonts-adwaita-sans (49.0+dfsg-2) ...
Selecting previously unselected package fonts-adwaita.
Preparing to unpack .../11-fonts-adwaita_49.0+dfsg-2_all.deb ...
Unpacking fonts-adwaita (49.0+dfsg-2) ...
Selecting previously unselected package gnome-session.
Preparing to unpack .../12-gnome-session_50.1-0ubuntu0.1_all.deb ...
Unpacking gnome-session (50.1-0ubuntu0.1) ...
Selecting previously unselected package gnome-terminal-data.
Preparing to unpack .../13-gnome-terminal-data_3.58.0-1ubuntu1_all.deb ...
Unpacking gnome-terminal-data (3.58.0-1ubuntu1) ...
Selecting previously unselected package gnome-terminal.
Preparing to unpack .../14-gnome-terminal_3.58.0-1ubuntu1_arm64.deb ...
Unpacking gnome-terminal (3.58.0-1ubuntu1) ...
Selecting previously unselected package caihong-gnome.
Preparing to unpack .../15-caihong-gnome_0.20261204.7_all.deb ...
Unpacking caihong-gnome (0.20261204.7) ...
dpkg: error processing archive /tmp/apt-dpkg-install-nmWf1T/15-caihong-gnome_0.20261204.7_all.deb (--unpack):
 trying to overwrite '/etc/gdm3/custom.conf', which is also in package gdm3 (50.1-0ubuntu0.1)
df: no file systems processed
Selecting previously unselected package caihong-desktop-gnome.
Preparing to unpack .../16-caihong-desktop-gnome_0.20261204.7_arm64.deb ...
Unpacking caihong-desktop-gnome (0.20261204.7) ...
Errors were encountered while processing:
 /tmp/apt-dpkg-install-nmWf1T/15-caihong-gnome_0.20261204.7_all.deb
E: Sub-process /usr/bin/dpkg returned an error code (1)
```
