# G2 叠层报告 2026-12-04T12:43:39Z

## 环境
```
aarch64
4
               total        used        free      shared  buff/cache   available
Mem:              15           1          13           0           1          14
Filesystem      Size  Used Avail Use% Mounted on
/dev/root       145G   39G  106G  27% /
```

## 叠层方案
```
base    : casper/minimal.squashfs
locale  : casper/minimal.zh.squashfs
standard: false
```

## 工具
```
unsquashfs version 4.6.1 (2023/03/25)
copyright (C) 2023 Phillip Lougher <phillip@squashfs.org.uk>
rsync  version 3.2.8  protocol version 31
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
/dev/root      19529728 699724 18830004    4% /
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
/dev/root      19529728 879560 18650168    5% /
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

## 验收判据（G2）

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
shadow 条目: ubuntu:$y$j9T$QqT8mAgKJteCjmDUbuwLu/$Fx8fM0netaLJQqRmRdMpaFewNvtonDRoPcANKuMJ0D6
dpkg 包数:   1531
rootfs 体积: 6.1G
```

## ext4 产物
```
USED  bytes : 6511923200
raw   bytes : 8858370048
raw   human : 8.3G
label       : linux
e2fsck -fn  : OK
sha256      : 404566a9afdb403a748f21247f77c7f923135bd272350bbaae81a7919722e73b
```
