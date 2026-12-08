# GNOME g3 报告 2026-12-08T14:38:09Z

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
standard: true
deb_tag : apt-0.20261206.5
publish : true
part    : 1900M
```

## 工具
```
unsquashfs version 4.6.1 (2023/03/25)
copyright (C) 2023 Phillip Lougher <phillip@squashfs.org.uk>
rsync  version 3.2.8  protocol version 31
Usage: img2simg [-s] <raw_image_file> <sparse_image_file> [<block_size>]
*** Zstandard CLI (64-bit) v1.6.0, by Yann Collet ***
gh version 2.106.0 (2026-11-25)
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
/dev/root      19529728 700044 18829684    4% /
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
用时 125s
体积 8.4G
文件数 179966
```

## 叠层 zh
```
用时 4s
体积 8.3G
whiteout 条目 3343
cp 提示行数 0
```

## 叠层 std
```
用时 27s
体积 9.8G
whiteout 条目 6
cp 提示行数 0
```

## 解压后
```
rootfs: 9.8G
文件数: 221745
Filesystem      Size  Used Avail Use% Mounted on
/dev/root       145G   53G   93G  37% /
Filesystem       Inodes  IUsed    IFree IUse% Mounted on
/dev/root      19529728 921796 18607932    5% /
```

## 清理日志
```
rm /home/nahida
sed -i /^nahida:/d etc/passwd
sed -i /^nahida:/d etc/shadow
sed -i /^nahida:/d etc/group
sed -i /^nahida:/d etc/gshadow
rm autologin
strip AutomaticLogin in gdm3/custom.conf
rm xdg autostart live 项
rm ubiquity / casper
hostname=caihong, machine-id 清空
resolv.conf 软链保留: ../run/systemd/resolve/stub-resolv.conf
fstab 覆盖
useradd nahida (uid 1000)
BAD PASSWORD: The password is shorter than 8 characters
chpasswd nahida:nahida
BAD PASSWORD: The password is shorter than 8 characters
chpasswd root:root
Created symlink /home/runner/work/_temp/rootfs/etc/systemd/system/default.target → /usr/lib/systemd/system/graphical.target.
Synchronizing state of gdm3.service with SysV service script with /usr/lib/systemd/systemd-sysv-install.
Executing: /usr/lib/systemd/systemd-sysv-install --root=/home/runner/work/_temp/rootfs enable gdm3
```

## 依赖解析
```
Inst eject [2.41.3-3ubuntu2] (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) []
Inst bsdextrautils [2.41.3-3ubuntu2] (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) []
Inst rfkill [2.41.3-3ubuntu2] (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) []
Inst libfdisk1 [2.41.3-3ubuntu2] (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) [fdisk:arm64 ]
Inst fdisk [2.41.3-3ubuntu2] (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) []
Inst libblkid1 [2.41.3-3ubuntu2] (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) [util-linux:arm64 on libblkid1:arm64] [mount:arm64 on libblkid1:arm64] [libmount1:arm64 util-linux:arm64 mount:arm64 ]
Conf libblkid1 (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) [libmount1:arm64 util-linux:arm64 mount:arm64 ]
Inst libmount1 [2.41.3-3ubuntu2] (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) [util-linux:arm64 on libblkid1:arm64] [util-linux:arm64 on libmount1:arm64] [mount:arm64 on libblkid1:arm64] [mount:arm64 on libmount1:arm64] [util-linux:arm64 mount:arm64 ]
Conf libmount1 (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) [util-linux:arm64 mount:arm64 ]
Inst libsmartcols1 [2.41.3-3ubuntu2] (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) [util-linux:arm64 on libblkid1:arm64] [util-linux:arm64 on libmount1:arm64] [util-linux:arm64 on libsmartcols1:arm64] [mount:arm64 on libblkid1:arm64] [mount:arm64 on libmount1:arm64] [mount:arm64 on libsmartcols1:arm64] [util-linux:arm64 uuid-runtime:arm64 mount:arm64 ]
Conf libsmartcols1 (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) [util-linux:arm64 uuid-runtime:arm64 mount:arm64 ]
Inst mount [2.41.3-3ubuntu2] (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) [util-linux:arm64 on libblkid1:arm64] [util-linux:arm64 on libmount1:arm64] [util-linux:arm64 on libsmartcols1:arm64] [util-linux:arm64 uuid-runtime:arm64 ]
Inst libuuid1 [2.41.3-3ubuntu2] (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) [util-linux:arm64 on libblkid1:arm64] [util-linux:arm64 on libmount1:arm64] [util-linux:arm64 on libsmartcols1:arm64] [util-linux:arm64 on libuuid1:arm64] [util-linux:arm64 uuid-runtime:arm64 ]
Conf libuuid1 (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) [util-linux:arm64 uuid-runtime:arm64 ]
Inst util-linux [2.41.3-3ubuntu2] (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) [uuid-runtime:arm64 ]
Conf util-linux (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64]) [uuid-runtime:arm64 ]
Inst uuid-runtime [2.41.3-3ubuntu2] (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst login [1:4.16.0-2+really2.41.3-3ubuntu2] (1:4.16.0-2+really2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst libpcre2-8-0 [10.46-1build1] (10.46-1ubuntu0.1 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Conf libpcre2-8-0 (10.46-1ubuntu0.1 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst bsdutils [1:2.41.3-3ubuntu2] (1:2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst caihong-audio (0.20261206.5 localhost [arm64])
Inst liblastlog2-2 (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst util-linux-extra (2.41.3-3ubuntu2.4 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst caihong-platform (0.20261206.5 localhost [arm64])
Inst caihong-boot (0.20261206.5 localhost [arm64])
Inst python3-gi-cairo (3.56.2-1 Ubuntu:26.04/resolute [arm64])
Inst caihong-control-center (0.20261206.5 localhost [all])
Inst caihong-kernel (7.3.0+git65fe223.20261206.5 localhost [arm64])
Inst caihong-sensors (0.20261206.5 localhost [arm64])
Inst libinput-bin [1.31.1-1ubuntu1.1] (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst libinput10 [1.31.1-1ubuntu1.1] (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst python3-libevdev (0.13.1-1 Ubuntu:26.04/resolute [all])
Inst python3-pyudev (0.24.3+tests-0ubuntu2 Ubuntu:26.04/resolute [all])
Inst libinput-tools (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst caihong-im (0.20261206.5 localhost [arm64])
Inst fonts-adwaita-sans (49.0+dfsg-2 Ubuntu:26.04/resolute [all])
Inst fonts-adwaita (49.0+dfsg-2 Ubuntu:26.04/resolute [all])
Inst gnome-session (50.1-0ubuntu0.1 Ubuntu:26.04/resolute-updates [all])
Inst caihong-gnome (0.20261206.5 localhost [all])
Inst python3-pyqt6.sip (13.11.0-1build1 Ubuntu:26.04/resolute [arm64])
Inst libb2-1 (0.98.1-1.1build2 Ubuntu:26.04/resolute [arm64])
Inst libdouble-conversion3 (3.4.0-1 Ubuntu:26.04/resolute [arm64])
Inst libpcre2-16-0 (10.46-1ubuntu0.1 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst libqt6core6t64 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
Inst libqt6dbus6 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
Inst libmd4c0 (0.5.2-2build1 Ubuntu:26.04/resolute [arm64])
Inst libopengl0 (1.7.0-3 Ubuntu:26.04/resolute [arm64])
Inst libts0t64 (1.22-1.1build2 Ubuntu:26.04/resolute [arm64])
Inst libxcb-image0 (0.4.0-2build2 Ubuntu:26.04/resolute [arm64])
Inst libxcb-render-util0 (0.3.10-1build1 Ubuntu:26.04/resolute [arm64])
Inst libxcb-cursor0 (0.1.6-1 Ubuntu:26.04/resolute [arm64])
Inst libxcb-icccm4 (0.4.2-1build1 Ubuntu:26.04/resolute [arm64])
Inst libxcb-keysyms1 (0.4.1-1build1 Ubuntu:26.04/resolute [arm64])
Inst libxcb-xinput0 (1.17.0-2ubuntu1 Ubuntu:26.04/resolute [arm64])
Inst libxcb-xkb1 (1.17.0-2ubuntu1 Ubuntu:26.04/resolute [arm64])
Inst libxkbcommon-x11-0 (1.13.1-1 Ubuntu:26.04/resolute [arm64])
Inst libqt6gui6 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
Inst libqt6network6 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
Inst libqt6opengl6 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
```

## 装包结果
```
caihong-platform         install ok installed|0.20261206.5
caihong-gnome            install ok installed|0.20261206.5
caihong-desktop-gnome    install ok installed|0.20261206.5
caihong-boot             install ok installed|0.20261206.5
caihong-tools-qt         install ok installed|0.20261206.5
caihong-keyring          install ok installed|0.20261206.5
caihong-libcamera        install ok installed|0.20261206.5
caihong-vaapi            install ok installed|0.20261206.5
caihong-fastrpc          install ok installed|0.20261206.5
rootfs: 12G
```

## 安装日志（尾部）
```
dpkg: warning: files list file for package 'gnome-user-docs-fr' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-de-base' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-gnome-fr-base' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-gnome-es' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-gnome-it-base' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'gnome-user-docs-pt' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-gnome-de-base' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'gnome-user-docs-es' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-en' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-gnome-es-base' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-it-base' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-fr-base' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'gnome-user-docs-it' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-de' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-ru-base' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'gnome-user-docs-ru' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-it' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-fr' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-ru' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-gnome-en-base' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-es-base' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-gnome-it' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-gnome-de' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-gnome-pt' missing; assuming package has no files currently installed
dpkg: warning: files list file for package 'language-pack-gnome-ru-base' missing; assuming package has no files currently installed
(Reading database ... 210773 files and directories currently installed.)
Removing flash-kernel (3.110ubuntu2.3) ...
Purging configuration files for flash-kernel (3.110ubuntu2.3) ...
Processing triggers for dracut (110-11) ...
update-initramfs: Generating /boot/initrd.img-7.0.0-30-generic
dracut[W]: Turning off host-only mode: /dev is not mounted!
Processing triggers for man-db (2.13.1-1build1) ...
flash-kernel 已摘除
Reading package lists...
Building dependency tree...
Reading state information...
Package 'gnome-terminal' is not installed, so not removed
Solving dependencies...
0 upgraded, 0 newly installed, 0 to remove and 427 not upgraded.
gnome-terminal 已移除
```

## 验收判据

| 判据 | 结果 |
| --- | --- |
| gnome-shell 存在 | PASS |
| gdm3 存在 | PASS |
| rsync 存在 | PASS |
| nahida 用户 uid 1000 | PASS |
| nahida 在 sudo 组 | PASS |
| nahida 有密码条目 | PASS |
| nahida 密码非空非锁 | PASS |
| nahida 家目录存在 | PASS |
| 无 /etc/casper.conf | PASS |
| machine-id 为 0 字节 | PASS |
| hostname 为 caihong | PASS |
| fstab 为 PARTLABEL=linux | PASS |
| default.target graphical | PASS |
| dpkg 数据库保留 | PASS |
| caihong-desktop-gnome 已装 | PASS |
| caihong-gnome 已装 | PASS |
| caihong-boot 已装 | PASS |
| caihong-boot 二进制就位 | PASS |
| caihong-boot 走 by-partlabel | PASS |
| /etc/gdm3/custom.conf | PASS |
| /etc/caihong/powerkey.conf | PASS |
| dconf 00-caihong | PASS |
| gschema override | PASS |
| caihong-ctl 含 stage | PASS |
| Adw 控制中心就位 | PASS |
| Adw 含 Sparkline | PASS |
| 显示模式脚本可执行 | PASS |
| 已无 /opt/caihong | PASS |
| ptyxis 已装 | PASS |
| meld 已装 | PASS |
| Chrome 已装 | PASS |
| VSCode 已装 | PASS |
| 默认终端为 ptyxis | PASS |
| 无 google apt 源残留 | PASS |
| 无 microsoft apt 源残留 | PASS |
| 无 flash-kernel | PASS |

## 树内事实
```
gnome-shell: -rwxr-xr-x 1 root root 68360 Jul 30 08:18 /home/runner/work/_temp/rootfs/usr/bin/gnome-shell
gdm3:        -rwxr-xr-x 1 root root 396056 Jun 22 16:05 /home/runner/work/_temp/rootfs/usr/sbin/gdm3
nahida 条目: nahida:x:1000:1000::/home/nahida:/bin/bash
shadow 条目: nahida:$y$j9T$YboHlPiK4Ry7/ohqNOyxS/$uTFoDaeCCc.EV40ZTsS7UhRSb2dNMIBeTDGxq5UhGA3
dpkg 包数:   1815
rootfs 体积: 12G
```

## sparse 产物
```
USED  bytes : 12536950784
raw   bytes : 32212254720
raw   human : 30G
label       : linux
sparse      : 13G
sha256(raw) : 985d862fd51240b091ecb2d3646481abc55170f0da3951019e2f6a87dfd84b64
harden 1    : Sparse metadata hardening complete: 167447 metadata blocks tracked, split 34 non-RAW chunks (152017 metadata blocks -> CHUNK_RAW), chunks 888 -> 899, size=12397.7 MiB
harden 2    : Sparse metadata hardening complete: 167447 metadata blocks tracked, split 0 non-RAW chunks (0 metadata blocks -> CHUNK_RAW), chunks 899 -> 899, size=12397.7 MiB
```

## 分卷
```
-rw-r--r-- 1 runner runner  372 Dec  8 15:05 SHA256SUMS.gnome
-rw-r--r-- 1 runner runner 1.9G Dec  8 15:05 caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-00
-rw-r--r-- 1 runner runner 1.9G Dec  8 15:05 caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-01
-rw-r--r-- 1 runner runner 1.3G Dec  8 15:05 caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-02
---
c2270d25f60f078b047e66ef18d0e70805b20b9258c59f8e5995f551bdfa58c7  caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-00
c813e310d11bca3682cbd6abc8c3308efc375919e9d60937d2e8f8bb6eeaadd2  caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-01
937f96b098512c0bf94f62c0bd064e7db20ebd97f7e74180d7d83e5f0a835194  caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-02
```

## Release
```
tag: v0.20261208-2604-gnome-150525
```
