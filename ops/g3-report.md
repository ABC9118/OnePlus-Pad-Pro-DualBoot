# GNOME g3 报告 2026-12-04T14:45:34Z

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
deb_tag : apt-0.20261204.8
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
/dev/root      19529728 699782 18829946    4% /
```

## squashfs 层
```
-r--r--r-- 1 root root  16M Aug 26 10:10 /mnt/iso/casper/minimal.de.squashfs
-r--r--r-- 1 root root  16M Aug 26 10:10 /mnt/iso/casper/minimal.en.squashfs
-r--r--r-- 1 root root  16M Aug 26 10:10 /mnt/iso/casper/minimal.es.squashfs
-r--r--r-- 1 root root  16M Aug 26 10:10 /mnt/iso/casper/minimal.fr.squashfs
-r--r--r-- 1 root root  16M Aug 26 10:11 /mnt/iso/casper/minimal.it.squashfs
-r--r--r-- 1 root root  16M Aug 26 10:11 /mnt/iso/casper/minimal.no-languages.squashfs
```

## 底包
```
用时 126s
体积 8.4G
文件数 179966
```

## 叠层 zh
```
用时 2s
体积 8.5G
cp 提示行数 63
cp: cannot overwrite directory '/home/runner/work/_temp/rootfs/./usr/share/doc/language-pack-gnome-fr-base' with non-directory
cp: cannot overwrite directory '/home/runner/work/_temp/rootfs/./usr/share/doc/language-pack-gnome-es' with non-directory
cp: cannot overwrite directory '/home/runner/work/_temp/rootfs/./usr/share/doc/language-pack-gnome-pt' with non-directory
cp: cannot overwrite directory '/home/runner/work/_temp/rootfs/./usr/share/doc/gnome-user-docs-de' with non-directory
cp: cannot overwrite directory '/home/runner/work/_temp/rootfs/./usr/share/doc/language-pack-gnome-ru' with non-directory
cp: cannot overwrite directory '/home/runner/work/_temp/rootfs/./usr/share/doc/gnome-user-docs-it' with non-directory
cp: cannot overwrite directory '/home/runner/work/_temp/rootfs/./usr/share/doc/language-pack-pt-base' with non-directory
cp: cannot overwrite directory '/home/runner/work/_temp/rootfs/./usr/share/doc/language-pack-en' with non-directory
```

## 解压后
```
rootfs: 8.5G
文件数: 183907
Filesystem      Size  Used Avail Use% Mounted on
/dev/root       145G   51G   94G  36% /
Filesystem       Inodes  IUsed    IFree IUse% Mounted on
/dev/root      19529728 880412 18649316    5% /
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
Inst caihong-audio (0.20261204.8 localhost [arm64])
Inst caihong-platform (0.20261204.8 localhost [arm64])
Inst caihong-kernel (7.3.0+git65fe223.20261204.8 localhost [arm64])
Inst caihong-sensors (0.20261204.8 localhost [arm64])
Inst libinput-bin [1.31.1-1ubuntu1.1] (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst libinput10 [1.31.1-1ubuntu1.1] (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst python3-libevdev (0.13.1-1 Ubuntu:26.04/resolute [all])
Inst python3-pyudev (0.24.3+tests-0ubuntu2 Ubuntu:26.04/resolute [all])
Inst libinput-tools (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst caihong-im (0.20261204.8 localhost [arm64])
Inst fonts-adwaita-sans (49.0+dfsg-2 Ubuntu:26.04/resolute [all])
Inst fonts-adwaita (49.0+dfsg-2 Ubuntu:26.04/resolute [all])
Inst gnome-session (50.1-0ubuntu0.1 Ubuntu:26.04/resolute-updates [all])
Inst gnome-terminal-data (3.58.0-1ubuntu1 Ubuntu:26.04/resolute [all])
Inst gnome-terminal (3.58.0-1ubuntu1 Ubuntu:26.04/resolute [arm64])
Inst caihong-gnome (0.20261204.8 localhost [all])
Inst caihong-desktop-gnome (0.20261204.8 localhost [arm64])
Conf caihong-audio (0.20261204.8 localhost [arm64])
Conf caihong-platform (0.20261204.8 localhost [arm64])
Conf caihong-kernel (7.3.0+git65fe223.20261204.8 localhost [arm64])
Conf caihong-sensors (0.20261204.8 localhost [arm64])
Conf libinput-bin (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Conf libinput10 (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Conf python3-libevdev (0.13.1-1 Ubuntu:26.04/resolute [all])
Conf python3-pyudev (0.24.3+tests-0ubuntu2 Ubuntu:26.04/resolute [all])
Conf libinput-tools (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Conf caihong-im (0.20261204.8 localhost [arm64])
Conf fonts-adwaita-sans (49.0+dfsg-2 Ubuntu:26.04/resolute [all])
Conf fonts-adwaita (49.0+dfsg-2 Ubuntu:26.04/resolute [all])
Conf gnome-session (50.1-0ubuntu0.1 Ubuntu:26.04/resolute-updates [all])
Conf gnome-terminal-data (3.58.0-1ubuntu1 Ubuntu:26.04/resolute [all])
Conf gnome-terminal (3.58.0-1ubuntu1 Ubuntu:26.04/resolute [arm64])
Conf caihong-gnome (0.20261204.8 localhost [all])
Conf caihong-desktop-gnome (0.20261204.8 localhost [arm64])
```

## 装包结果
```
caihong-platform         ii 0.20261204.8
caihong-gnome            ii 0.20261204.8
caihong-desktop-gnome    ii 0.20261204.8
