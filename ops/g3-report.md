# GNOME g3 报告 2026-12-05T03:18:45Z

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
deb_tag : apt-0.20261205.3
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
/dev/root      19529728 699783 18829945    4% /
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
用时 4s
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
/dev/root      19529728 880413 18649315    5% /
```

## 清理日志
```
rm /home/ubuntu
sed -i /^ubuntu:/d etc/passwd
sed -i /^ubuntu:/d etc/shadow
sed -i /^ubuntu:/d etc/group
sed -i /^ubuntu:/d etc/gshadow
rm autologin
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
Inst libpcre2-8-0 [10.46-1build1] (10.46-1ubuntu0.1 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Conf libpcre2-8-0 (10.46-1ubuntu0.1 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst caihong-audio (0.20261205.3 localhost [arm64])
Inst caihong-platform (0.20261205.3 localhost [arm64])
Inst caihong-boot (0.20261205.3 localhost [arm64])
Inst caihong-kernel (7.3.0+git65fe223.20261205.3 localhost [arm64])
Inst caihong-sensors (0.20261205.3 localhost [arm64])
Inst libinput-bin [1.31.1-1ubuntu1.1] (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst libinput10 [1.31.1-1ubuntu1.1] (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst python3-libevdev (0.13.1-1 Ubuntu:26.04/resolute [all])
Inst python3-pyudev (0.24.3+tests-0ubuntu2 Ubuntu:26.04/resolute [all])
Inst libinput-tools (1.31.1-1ubuntu1.2 Ubuntu:26.04/resolute-updates, Ubuntu:26.04/resolute-security [arm64])
Inst caihong-im (0.20261205.3 localhost [arm64])
Inst fonts-adwaita-sans (49.0+dfsg-2 Ubuntu:26.04/resolute [all])
Inst fonts-adwaita (49.0+dfsg-2 Ubuntu:26.04/resolute [all])
Inst gnome-session (50.1-0ubuntu0.1 Ubuntu:26.04/resolute-updates [all])
Inst caihong-gnome (0.20261205.3 localhost [all])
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
Inst libqt6widgets6 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
Inst libqt6openglwidgets6 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
Inst libqt6printsupport6 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
Inst libqt6sql6 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
Inst libqt6test6 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
Inst libqt6xml6 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
Inst python3-pyqt6 (6.10.2-2build5 Ubuntu:26.04/resolute [arm64])
Inst libqt6waylandclient6 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
Inst libqt6wlshellintegration6 (6.10.2+dfsg-7 Ubuntu:26.04/resolute [arm64])
Inst libqt6svg6 (6.10.2-2 Ubuntu:26.04/resolute [arm64])
Inst libqt6qml6 (6.10.2+dfsg-3 Ubuntu:26.04/resolute [arm64])
Inst libqt6qmlmodels6 (6.10.2+dfsg-3 Ubuntu:26.04/resolute [arm64])
Inst libqt6qmlworkerscript6 (6.10.2+dfsg-3 Ubuntu:26.04/resolute [arm64])
Inst libqt6qmlmeta6 (6.10.2+dfsg-3 Ubuntu:26.04/resolute [arm64])
Inst libqt6quick6 (6.10.2+dfsg-3 Ubuntu:26.04/resolute [arm64])
Inst libqt6waylandcompositor6 (6.10.2-4 Ubuntu:26.04/resolute [arm64])
Inst qt6-wayland (6.10.2-4 Ubuntu:26.04/resolute [arm64])
Inst caihong-tools-qt (0.20261205.3 localhost [arm64])
Inst caihong-desktop-gnome (0.20261205.3 localhost [arm64])
Inst caihong-fastrpc (0.20261205.3 localhost [arm64])
Inst caihong-keyring (0.20261205.3 localhost [all])
Inst caihong-libcamera (0.20261205.3 localhost [arm64])
Inst caihong-vaapi (0.20261205.3 localhost [arm64])
```

## 装包结果
```
caihong-platform         install ok installed|0.20261205.3
caihong-gnome            install ok installed|0.20261205.3
caihong-desktop-gnome    install ok installed|0.20261205.3
caihong-boot             install ok installed|0.20261205.3
caihong-tools-qt         install ok installed|0.20261205.3
caihong-keyring          install ok installed|0.20261205.3
caihong-libcamera        install ok installed|0.20261205.3
caihong-vaapi            install ok installed|0.20261205.3
caihong-fastrpc          install ok installed|0.20261205.3
rootfs: 9.0G
```

## 安装日志（尾部）
```
Setting up libqt6xml6:arm64 (6.10.2+dfsg-7) ...
Setting up libqt6sql6:arm64 (6.10.2+dfsg-7) ...
Setting up libinput-tools (1.31.1-1ubuntu1.2) ...
Setting up gnome-session (50.1-0ubuntu0.1) ...
Setting up libqt6dbus6:arm64 (6.10.2+dfsg-7) ...
Setting up caihong-im (0.20261205.3) ...
Setting up libqt6gui6:arm64 (6.10.2+dfsg-7) ...
Setting up libqt6network6:arm64 (6.10.2+dfsg-7) ...
Setting up libqt6qml6:arm64 (6.10.2+dfsg-3) ...
Setting up libqt6opengl6:arm64 (6.10.2+dfsg-7) ...
Setting up libqt6qmlmodels6:arm64 (6.10.2+dfsg-3) ...
Setting up libqt6widgets6:arm64 (6.10.2+dfsg-7) ...
Setting up libqt6qmlworkerscript6:arm64 (6.10.2+dfsg-3) ...
Setting up libqt6svg6:arm64 (6.10.2-2) ...
Setting up libqt6waylandclient6:arm64 (6.10.2+dfsg-7) ...
Setting up libqt6qmlmeta6:arm64 (6.10.2+dfsg-3) ...
Setting up libqt6openglwidgets6:arm64 (6.10.2+dfsg-7) ...
Setting up libqt6wlshellintegration6:arm64 (6.10.2+dfsg-7) ...
Setting up libqt6printsupport6:arm64 (6.10.2+dfsg-7) ...
Setting up python3-pyqt6 (6.10.2-2build5) ...
Setting up libqt6quick6:arm64 (6.10.2+dfsg-3) ...
Setting up libqt6waylandcompositor6:arm64 (6.10.2-4) ...
Setting up qt6-wayland:arm64 (6.10.2-4) ...
Setting up caihong-tools-qt (0.20261205.3) ...
Processing triggers for fontconfig (2.17.1-3ubuntu1) ...
Processing triggers for desktop-file-utils (0.28-1build1) ...
Processing triggers for hicolor-icon-theme (0.18-2build1) ...
Processing triggers for gnome-menus (3.38.1-1ubuntu1) ...
Processing triggers for libc-bin (2.43-2ubuntu2.3) ...
Processing triggers for man-db (2.13.1-1build1) ...
Processing triggers for libselinux1:arm64 (3.9-4build1) ...
Processing triggers for libglib2.0-0t64:arm64 (2.88.0-1) ...
Processing triggers for dbus (1.16.2-2ubuntu4) ...
Processing triggers for install-info (7.2-5ubuntu2) ...
Setting up caihong-gnome (0.20261205.3) ...
Running in chroot, ignoring command 'daemon-reload'
Setting up caihong-boot (0.20261205.3) ...
Running in chroot, ignoring command 'daemon-reload'
Setting up caihong-desktop-gnome (0.20261205.3) ...
apt-get install 完成
```

## 验收判据

| 判据 | 结果 |
| --- | --- |
| gnome-shell 存在 | PASS |
| gdm3 存在 | PASS |
| rsync 存在 | PASS |
| ubuntu 用户 uid 1000 | PASS |
| ubuntu 在 sudo 组 | PASS |
| ubuntu 有密码条目 | PASS |
| ubuntu 密码非空非锁 | PASS |
| ubuntu 家目录存在 | PASS |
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

## 树内事实
```
gnome-shell: -rwxr-xr-x 1 root root 68360 Jul 30 08:18 /home/runner/work/_temp/rootfs/usr/bin/gnome-shell
gdm3:        -rwxr-xr-x 1 root root 396056 Jun 22 16:05 /home/runner/work/_temp/rootfs/usr/sbin/gdm3
ubuntu 条目: ubuntu:x:1000:1000::/home/ubuntu:/bin/bash
shadow 条目: ubuntu:$y$j9T$k7YowHuZe5N3htqGv1HH5/$TXCoZQv/dARZNyjmWTFmbQDpcDDLYsxdUv29Rbba0U3
dpkg 包数:   1553
rootfs 体积: 9.0G
```

## sparse 产物
```
USED  bytes : 9637371904
raw   bytes : 32212254720
raw   human : 30G
label       : linux
sparse      : 9.5G
sha256(raw) : 2558b35b088d111e5e135efc86611a50ae9f9056de9ec739387fd40429735b8f
harden 1    : Sparse metadata hardening complete: 167447 metadata blocks tracked, split 33 non-RAW chunks (154837 metadata blocks -> CHUNK_RAW), chunks 787 -> 800, size=9647.1 MiB
harden 2    : Sparse metadata hardening complete: 167447 metadata blocks tracked, split 0 non-RAW chunks (0 metadata blocks -> CHUNK_RAW), chunks 800 -> 800, size=9647.1 MiB
```

## 分卷
```
-rw-r--r-- 1 runner runner  372 Dec  5 03:38 SHA256SUMS.gnome
-rw-r--r-- 1 runner runner 1.9G Dec  5 03:38 caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-00
-rw-r--r-- 1 runner runner 1.9G Dec  5 03:38 caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-01
-rw-r--r-- 1 runner runner 508M Dec  5 03:38 caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-02
---
0c09310a03bd037d137cd6e9074284c5d64ed15a03914f7adeee29b63dc599ff  caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-00
095e02920ee46dab2cd24e04c193d5dfc469b61b772ee6c095999285e274b4a3  caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-01
4ffed1e99738697978b1528cd836d865e2634932fb55ca6709d20a0d49ded059  caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-02
```

## Release
```
tag: v0.20261205-2604-gnome-033858
```
