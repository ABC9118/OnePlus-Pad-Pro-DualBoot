# G1 勘察报告 2026-12-04T11:44:37Z

## 环境
```
aarch64
4
               total        used        free      shared  buff/cache   available
Mem:              15           1          13           0           1          14
Swap:              2           0           2
Filesystem      Size  Used Avail Use% Mounted on
/dev/root       145G   39G  106G  27% /
Filesystem       Inodes  IUsed    IFree IUse% Mounted on
/dev/root      19529728 699664 18830064    4% /
```

## 工具
```
unsquashfs version 4.6.1 (2023/03/25)
copyright (C) 2023 Phillip Lougher <phillip@squashfs.org.uk>
```

## ISO
```
url: https://cdimage.ubuntu.com/releases/26.04/release/ubuntu-26.04.1-desktop-arm64.iso
name: ubuntu-26.04.1-desktop-arm64.iso
sha256: c54d196489d3c867975fb3bbb72ca52ec2e137456e305481f81096304e4d2517
```

校验：sha256 OK
```
Filesystem      Size  Used Avail Use% Mounted on
/dev/root       145G   43G  102G  30% /
```

## ISO 根目录
```
EFI
boot
casper
dists
md5sum.txt
pool
ubuntu
ubuntu-ports
```

## .disk/info
```
Ubuntu 26.04.1 LTS "Resolute Raccoon" - Release arm64 (20260826)```

## casper/ 清单
```
total 3.9G
-r--r--r-- 1 root root 141M Aug 26 10:14 initrd
-r--r--r-- 1 root root  742 Aug 26 10:15 install-sources.yaml
-r--r--r-- 1 root root 1.8K Aug 26 10:09 minimal.de.manifest
-r--r--r-- 1 root root  48K Aug 26 10:09 minimal.de.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:09 minimal.de.size
-r--r--r-- 1 root root  16M Aug 26 10:10 minimal.de.squashfs
-r--r--r-- 1 root root 1.9K Aug 26 10:10 minimal.en.manifest
-r--r--r-- 1 root root  48K Aug 26 10:10 minimal.en.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:10 minimal.en.size
-r--r--r-- 1 root root  16M Aug 26 10:10 minimal.en.squashfs
-r--r--r-- 1 root root 1.8K Aug 26 10:10 minimal.es.manifest
-r--r--r-- 1 root root  48K Aug 26 10:10 minimal.es.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:10 minimal.es.size
-r--r--r-- 1 root root  16M Aug 26 10:10 minimal.es.squashfs
-r--r--r-- 1 root root 1.8K Aug 26 10:10 minimal.fr.manifest
-r--r--r-- 1 root root  48K Aug 26 10:10 minimal.fr.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:10 minimal.fr.size
-r--r--r-- 1 root root  16M Aug 26 10:10 minimal.fr.squashfs
-r--r--r-- 1 root root 1.8K Aug 26 10:10 minimal.it.manifest
-r--r--r-- 1 root root  48K Aug 26 10:10 minimal.it.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:10 minimal.it.size
-r--r--r-- 1 root root  16M Aug 26 10:11 minimal.it.squashfs
-r--r--r-- 1 root root  51K Aug 26 10:06 minimal.manifest
-r--r--r-- 1 root root  49K Aug 26 10:06 minimal.manifest.full
-r--r--r-- 1 root root 2.0K Aug 26 10:11 minimal.no-languages.manifest
-r--r--r-- 1 root root  47K Aug 26 10:11 minimal.no-languages.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:11 minimal.no-languages.size
-r--r--r-- 1 root root  16M Aug 26 10:11 minimal.no-languages.squashfs
-r--r--r-- 1 root root 1.8K Aug 26 10:11 minimal.pt.manifest
-r--r--r-- 1 root root  48K Aug 26 10:11 minimal.pt.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:11 minimal.pt.size
-r--r--r-- 1 root root  16M Aug 26 10:11 minimal.pt.squashfs
-r--r--r-- 1 root root 1.8K Aug 26 10:11 minimal.ru.manifest
-r--r--r-- 1 root root  48K Aug 26 10:11 minimal.ru.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:11 minimal.ru.size
-r--r--r-- 1 root root  16M Aug 26 10:11 minimal.ru.squashfs
-r--r--r-- 1 root root   11 Aug 26 10:06 minimal.size
-r--r--r-- 1 root root 2.9G Aug 26 10:09 minimal.squashfs
-r--r--r-- 1 root root 4.4K Aug 26 10:12 minimal.standard.de.manifest
-r--r--r-- 1 root root  53K Aug 26 10:12 minimal.standard.de.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:12 minimal.standard.de.size
-r--r--r-- 1 root root 2.7M Aug 26 10:13 minimal.standard.de.squashfs
-r--r--r-- 1 root root 4.2K Aug 26 10:13 minimal.standard.en.manifest
-r--r--r-- 1 root root  54K Aug 26 10:13 minimal.standard.en.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:13 minimal.standard.en.size
-r--r--r-- 1 root root 2.7M Aug 26 10:13 minimal.standard.en.squashfs
-r--r--r-- 1 root root 4.4K Aug 26 10:13 minimal.standard.es.manifest
-r--r--r-- 1 root root  53K Aug 26 10:13 minimal.standard.es.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:13 minimal.standard.es.size
-r--r--r-- 1 root root 2.7M Aug 26 10:13 minimal.standard.es.squashfs
-r--r--r-- 1 root root 4.5K Aug 26 10:13 minimal.standard.fr.manifest
-r--r--r-- 1 root root  53K Aug 26 10:13 minimal.standard.fr.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:13 minimal.standard.fr.size
-r--r--r-- 1 root root 2.7M Aug 26 10:13 minimal.standard.fr.squashfs
-r--r--r-- 1 root root 4.5K Aug 26 10:13 minimal.standard.it.manifest
-r--r--r-- 1 root root  53K Aug 26 10:13 minimal.standard.it.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:13 minimal.standard.it.size
-r--r--r-- 1 root root 2.7M Aug 26 10:14 minimal.standard.it.squashfs
-r--r--r-- 1 root root 1.9K Aug 26 10:14 minimal.standard.live.manifest
-r--r--r-- 1 root root  59K Aug 26 10:14 minimal.standard.live.manifest.full
-r--r--r-- 1 root root   11 Aug 26 10:14 minimal.standard.live.size
-r--r--r-- 1 root root 135M Aug 26 10:14 minimal.standard.live.squashfs
-r--r--r-- 1 root root 8.7K Aug 26 10:11 minimal.standard.manifest
-r--r--r-- 1 root root  57K Aug 26 10:11 minimal.standard.manifest.full
-r--r--r-- 1 root root 5.0K Aug 26 10:14 minimal.standard.no-languages.manifest
-r--r--r-- 1 root root  53K Aug 26 10:14 minimal.standard.no-languages.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:14 minimal.standard.no-languages.size
-r--r--r-- 1 root root 2.7M Aug 26 10:14 minimal.standard.no-languages.squashfs
-r--r--r-- 1 root root 4.2K Aug 26 10:14 minimal.standard.pt.manifest
-r--r--r-- 1 root root  54K Aug 26 10:14 minimal.standard.pt.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:14 minimal.standard.pt.size
-r--r--r-- 1 root root 2.7M Aug 26 10:15 minimal.standard.pt.squashfs
-r--r--r-- 1 root root 4.5K Aug 26 10:15 minimal.standard.ru.manifest
-r--r--r-- 1 root root  53K Aug 26 10:15 minimal.standard.ru.manifest.full
-r--r--r-- 1 root root    9 Aug 26 10:15 minimal.standard.ru.size
-r--r--r-- 1 root root 2.7M Aug 26 10:15 minimal.standard.ru.squashfs
-r--r--r-- 1 root root   11 Aug 26 10:11 minimal.standard.size
-r--r--r-- 1 root root 488M Aug 26 10:12 minimal.standard.squashfs
-r--r--r-- 1 root root 4.2K Aug 26 10:15 minimal.standard.zh.manifest
```

## install-sources.yaml
```yaml
kernel:
  default: linux-generic-hwe-24.04
sources:
- default: true
  description:
    en: A minimal but usable Ubuntu Desktop.
  id: ubuntu-desktop-minimal
  locale_support: langpack
  name:
    en: Ubuntu Desktop (minimized)
  path: minimal.squashfs
  preinstalled_langs:
  - de
  - en
  - es
  - fr
  - it
  - pt
  - ru
  - zh
  - ''
  size: 6513106944
  type: fsimage-layered
  variant: desktop
- default: false
  description:
    en: A full featured Ubuntu Desktop.
  id: ubuntu-desktop
  locale_support: langpack
  name:
    en: Ubuntu Desktop
  path: minimal.standard.squashfs
  preinstalled_langs:
  - de
  - en
  - es
  - fr
  - it
  - pt
  - ru
  - zh
  - ''
  size: 8097796096
  type: fsimage-layered
  variant: desktop
version: 2
```

## 各层 .size
```
minimal.de.size: 56233984
minimal.en.size: 56274944
minimal.es.size: 56225792
minimal.fr.size: 56233984
minimal.it.size: 56233984
minimal.no-languages.size: 56246272
minimal.pt.size: 56188928
minimal.ru.size: 56233984
minimal.size: 6513106944
minimal.standard.de.size: 57647104
minimal.standard.en.size: 57688064
minimal.standard.es.size: 57638912
minimal.standard.fr.size: 57647104
minimal.standard.it.size: 57647104
minimal.standard.live.size: 1774157824
minimal.standard.no-languages.size: 57647104
minimal.standard.pt.size: 57602048
minimal.standard.ru.size: 57643008
minimal.standard.size: 2925428736
minimal.standard.zh.size: 56659968
minimal.zh.size: 54136832
```

## 各层探测

| 层 | 大小 | 条目数 | gnome-shell | gdm3 | rsync | 读取 |
| --- | --- | --- | --- | --- | --- | --- |
| `minimal.de.squashfs` | 16M | 7551 | 0 | 0 | 0 | ok |
| `minimal.en.squashfs` | 16M | 8004 | 0 | 0 | 0 | ok |
| `minimal.es.squashfs` | 16M | 7549 | 0 | 0 | 0 | ok |
| `minimal.fr.squashfs` | 16M | 7551 | 0 | 0 | 0 | ok |
| `minimal.it.squashfs` | 16M | 7552 | 0 | 0 | 0 | ok |
| `minimal.no-languages.squashfs` | 16M | 7996 | 0 | 0 | 0 | ok |
| `minimal.pt.squashfs` | 16M | 7093 | 0 | 0 | 0 | ok |
| `minimal.ru.squashfs` | 16M | 7551 | 0 | 0 | 0 | ok |
| `minimal.squashfs` | 2.9G | 179974 | 1 | 1 | 1 | ok |
| `minimal.standard.de.squashfs` | 2.7M | 4689 | 0 | 0 | 0 | ok |
| `minimal.standard.en.squashfs` | 2.7M | 5129 | 0 | 0 | 0 | ok |
| `minimal.standard.es.squashfs` | 2.7M | 4614 | 0 | 0 | 0 | ok |
| `minimal.standard.fr.squashfs` | 2.7M | 4728 | 0 | 0 | 0 | ok |
| `minimal.standard.it.squashfs` | 2.7M | 4739 | 0 | 0 | 0 | ok |
| `minimal.standard.live.squashfs` | 135M | 2653 | 0 | 0 | 0 | ok |
| `minimal.standard.no-languages.squashfs` | 2.7M | 5164 | 0 | 0 | 0 | ok |
| `minimal.standard.pt.squashfs` | 2.7M | 4188 | 0 | 0 | 0 | ok |
| `minimal.standard.ru.squashfs` | 2.7M | 4753 | 0 | 0 | 0 | ok |
| `minimal.standard.squashfs` | 488M | 52302 | 0 | 0 | 0 | ok |
| `minimal.standard.zh.squashfs` | 2.6M | 4415 | 0 | 0 | 0 | ok |
| `minimal.zh.squashfs` | 16M | 7343 | 0 | 0 | 0 | ok |
Filesystem      Size  Used Avail Use% Mounted on
/dev/root       145G   43G  102G  30% /
