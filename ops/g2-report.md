# GNOME g2 报告 2026-12-06T01:08:52Z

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
stage   : g2
base    : casper/minimal.squashfs
locale  : casper/minimal.zh.squashfs
standard: false
deb_tag : 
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
/dev/root      19529728 699769 18829959    4% /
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
用时 129s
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
/dev/root      19529728 880401 18649327    5% /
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

## 树内事实
```
gnome-shell: -rwxr-xr-x 1 root root 68360 Jul 30 08:18 /home/runner/work/_temp/rootfs/usr/bin/gnome-shell
gdm3:        -rwxr-xr-x 1 root root 396056 Jun 22 16:05 /home/runner/work/_temp/rootfs/usr/sbin/gdm3
ubuntu 条目: ubuntu:x:1000:1000::/home/ubuntu:/bin/bash
shadow 条目: ubuntu:$y$j9T$D3EXx64VWGadM1iH/FGN0/$xTdriLbKskfJ6Q5IJ7qUXqFkVnMNkUptmDHGwYYi6i5
dpkg 包数:   1497
rootfs 体积: 8.5G
```

## ext4 产物
```
USED  bytes : 9030508544
raw   bytes : 11542724608
raw   human : 11G
label       : linux
e2fsck -fn  : OK
sha256      : fa419a47b8a98a91248f32aac4ed0159845e27968655eba92e4f430454107c76
```
