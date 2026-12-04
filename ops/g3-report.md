# GNOME g3 报告 2026-12-04T14:40:03Z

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
/dev/root      19529728 699778 18829950    4% /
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
用时 117s
体积 8.4G
文件数 179966
```

## 叠层失败 zh
```
create_inode: failed to create character device /home/runner/work/_temp/rootfs/usr/share/doc/gnome-user-docs-de, because File exists
FATAL ERROR: create_inode: failed to create hardlink, because File exists
Parallel unsquashfs: Using 1 processor
7251 inodes (4111 blocks) to write

```
