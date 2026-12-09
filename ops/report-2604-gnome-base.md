# rootfs 构建报告 · 2604-gnome-base

```
variant  : 2604-gnome-base
series   : resolute 26.04.1
user     : caihong
apps     : ghostty,micro,vscode,chrome,onlyoffice,flclash,spark-store,pad-osk,clipboard-indicator
cc-switch: true
deb tag  : <latest>
```

## 构建输入
```
series    : resolute
release   : 26.04.1
stage     : g3
deb tag   : <latest>
snaps     : true
trim      : docs=true locales=true firmware=true
应用面    : ubuntu-desktop + 77 个 ISO 差额包（scripts/prod/extra-pkgs.txt）
预装应用  : APPS=ghostty,micro,vscode,chrome,onlyoffice,flclash,spark-store,pad-osk,clipboard-indicator → ghostty micro vscode chrome onlyoffice flclash spark-store pad-osk clipboard-indicator
```

## 预装应用清单（9 个，分类见 thirdparty.lock）
```
| 分类 | 应用 | 本次 |
| --- | --- | --- |
| dev | ghostty | 装 |
| dev | micro | 装 |
| dev | vscode | 装 |
| net | chrome | 装 |
| office | onlyoffice | 装 |
| net | flclash | 装 |
| store | spark-store | 装 |
| input | pad-osk | 装 |
| input | clipboard-indicator | 装 |
```

## 底包
```
size : 35092106 B
tree : 120M
pkgs : 87
```

## libcamera 冲突处理
```
方式: deb 自带 Replaces，直接覆盖（不摘发行版包）
```

| 应用 | 分类 | 类型 | 大小 | sha256 |
| --- | --- | --- | --- | --- |
| vscode | dev | deb | 247M | 1ac5614ca85e |
| chrome | net | deb | 136M | 389039a64fe6 |
| onlyoffice | office | deb | 260M | e176077c1797 |
| flclash | net | deb | 36M | dbdd83d85d15 |
| spark-store | store | deb | 82M | 00ea0647db30 |
| pad-osk | input | deb | 1.5M | fec7392f4ea8 |
| clipboard-indicator | input | ext | 1.2M | - |

## snap 离线包
```
-rw------- 1 root root 4.0K Dec  9 01:48 bare_5.snap
-rw------- 1 root root  62M Dec  9 01:48 core24_2323.snap
-rw------- 1 root root  91M Dec  9 01:48 desktop-security-center_253.snap
-rw------- 1 root root 562M Dec  9 01:48 gnome-46-2404_185.snap
-rw------- 1 root root  92M Dec  9 01:48 gtk-common-themes_1535.snap
-rw------- 1 root root 189M Dec  9 01:48 mesa-2404_1836.snap
-rw------- 1 root root  74M Dec  9 01:48 snap-store_1523.snap
-rw------- 1 root root 448K Dec  9 01:48 snapd-desktop-integration_404.snap
-rw------- 1 root root  28M Dec  9 01:48 snapd_28331.snap
```

## 验收判据

| 判据 | 结果 |
| --- | --- |
| gnome-shell 可执行 | PASS |
| gdm3 可执行 | PASS |
| gnome-shell 版本 50.x | PASS |
| 无 firefox | PASS |
| 无 thunderbird | PASS |
| 无发行版内核 | PASS |
| 无 pyqt6 | PASS |
| 控制中心 GUI | PASS |
| caihong-ctl 后端 | PASS |
| 扩展管理器 | PASS |
| gdebi（双击 deb） | PASS |
| 图形浏览器（chrome 或兜底） | **FAIL** |
| 功能开关 features.json | PASS |
| 默认中文 locale | PASS |
| 时区上海 | PASS |
| 账户 uid 1000 | PASS |
| fstab PARTLABEL | PASS |
| default.target graphical | PASS |
| dpkg 数据库 | PASS |
| 依赖闭包完整 | PASS |
| ISO 差额包齐全（77 个） | PASS |
| 应用 ghostty | PASS |
| 应用 micro | PASS |
| 应用 vscode | PASS |
| 应用 chrome | PASS |
| 应用 onlyoffice | PASS |
| 应用 flclash | PASS |
| 应用 spark-store | PASS |
| 应用 pad-osk | PASS |
| 应用 clipboard-indicator | PASS |
| caihong-osk 已移除 | PASS |

## 树内事实
```
gnome-shell: GNOME Shell 50.1
dpkg 包数:   1866
rootfs 体积: 7.7G
```

## 产物
```
raw    : 30G
zstd   : level 3
packed : 2.6G
```

## 产物
```
-rw-r--r-- 1 runner runner  270 Dec  9 01:51 SHA256SUMS.base
-rw-r--r-- 1 runner runner 1.9G Dec  9 01:51 caihong-2604-gnome-base-rootfs.ext4.sparse.img.zst.part-00
-rw-r--r-- 1 runner runner 751M Dec  9 01:51 caihong-2604-gnome-base-rootfs.ext4.sparse.img.zst.part-01
```

## 应用面校验
```
manifest : https://cdimage.ubuntu.com/ubuntu/releases/26.04.1/release/ubuntu-26.04.1-desktop-arm64.manifest
期望/实际: 1802 / 1866
缺失合计 : 197
白名单豁免: 197
真实缺口 : 0
必须补装 : 77，缺 0
```
