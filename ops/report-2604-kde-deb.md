# rootfs 构建报告 · 2604-kde-deb

```
variant  : 2604-kde-deb
series   : resolute 26.04.1
user     : caihong
apps     : ghostty,micro,vscode,chrome,onlyoffice,flclash,spark-store,pad-osk,clipboard-indicator
cc-switch: true
deb tag  : <latest>
```
deb tag : apt-0.20261209.1（18 个）

## apt 失败日志（末尾 30 行）
```
Ign:8 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 gir1.2-vte-2.91 arm64 0.84.0-2
Ign:9 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 gdebi all 0.9.5.8
Err:9 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 gdebi all 0.9.5.8
  Temporary failure resolving 'ports.ubuntu.com'
Err:8 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 gir1.2-vte-2.91 arm64 0.84.0-2
  Temporary failure resolving 'ports.ubuntu.com'
Err:7 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 libvte-2.91-0 arm64 0.84.0-2
  Temporary failure resolving 'ports.ubuntu.com'
Err:6 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 libsimdutf31 arm64 8.0.0-1
  Temporary failure resolving 'ports.ubuntu.com'
Err:5 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 libvte-2.91-common arm64 0.84.0-2
  Temporary failure resolving 'ports.ubuntu.com'
Err:4 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 gir1.2-gtk-3.0 arm64 3.24.52-0ubuntu1
  Temporary failure resolving 'ports.ubuntu.com'
Err:3 http://ports.ubuntu.com/ubuntu-ports resolute-updates/main arm64 gir1.2-atk-1.0 arm64 2.60.4-0ubuntu0.1
  Temporary failure resolving 'ports.ubuntu.com'
Err:2 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 gdebi-core all 0.9.5.8
  Temporary failure resolving 'ports.ubuntu.com'
Err:1 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 python3-debian all 1.0.1ubuntu2
  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/p/python-debian/python3-debian_1.0.1ubuntu2_all.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/universe/g/gdebi/gdebi-core_0.9.5.8_all.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/a/at-spi2-core/gir1.2-atk-1.0_2.60.4-0ubuntu0.1_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/g/gtk%2b3.0/gir1.2-gtk-3.0_3.24.52-0ubuntu1_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/v/vte2.91/libvte-2.91-common_0.84.0-2_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/s/simdutf/libsimdutf31_8.0.0-1_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/v/vte2.91/libvte-2.91-0_0.84.0-2_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/v/vte2.91/gir1.2-vte-2.91_0.84.0-2_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/universe/g/gdebi/gdebi_0.9.5.8_all.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Unable to fetch some archives, maybe run apt update or try with --fix-missing?
```

**桌面工具安装失败（ gdebi），已跳过（EXT_NONFATAL=true）**

## apt 失败日志（末尾 30 行）
```
The following NEW packages will be installed:
  ghostty libgtk4-layer-shell0 micro xclip
0 upgraded, 4 newly installed, 0 to remove and 18 not upgraded.
Need to get 21.0 MB of archives.
After this operation, 44.7 MB of additional disk space will be used.
Ign:1 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 libgtk4-layer-shell0 arm64 1.3.0-1
Ign:2 http://ports.ubuntu.com/ubuntu-ports resolute-updates/universe arm64 ghostty arm64 1.3.0~us1-0ubuntu1.2
Ign:3 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 micro arm64 2.0.15-2
Ign:4 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 xclip arm64 0.13-4build1
Ign:4 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 xclip arm64 0.13-4build1
Ign:3 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 micro arm64 2.0.15-2
Ign:2 http://ports.ubuntu.com/ubuntu-ports resolute-updates/universe arm64 ghostty arm64 1.3.0~us1-0ubuntu1.2
Ign:1 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 libgtk4-layer-shell0 arm64 1.3.0-1
Ign:1 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 libgtk4-layer-shell0 arm64 1.3.0-1
Ign:2 http://ports.ubuntu.com/ubuntu-ports resolute-updates/universe arm64 ghostty arm64 1.3.0~us1-0ubuntu1.2
Ign:3 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 micro arm64 2.0.15-2
Ign:4 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 xclip arm64 0.13-4build1
Err:4 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 xclip arm64 0.13-4build1
  Temporary failure resolving 'ports.ubuntu.com'
Err:3 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 micro arm64 2.0.15-2
  Temporary failure resolving 'ports.ubuntu.com'
Err:2 http://ports.ubuntu.com/ubuntu-ports resolute-updates/universe arm64 ghostty arm64 1.3.0~us1-0ubuntu1.2
  Temporary failure resolving 'ports.ubuntu.com'
Err:1 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 libgtk4-layer-shell0 arm64 1.3.0-1
  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/universe/g/gtk4-layer-shell/libgtk4-layer-shell0_1.3.0-1_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/universe/g/ghostty/ghostty_1.3.0%7eus1-0ubuntu1.2_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/universe/m/micro/micro_2.0.15-2_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/x/xclip/xclip_0.13-4build1_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Unable to fetch some archives, maybe run apt update or try with --fix-missing?
```

## 构建失败（末尾 80 行）
```
Created symlink '/etc/systemd/system/sshd.service' -> '/usr/lib/systemd/system/ssh.service'.
Created symlink '/etc/systemd/system/multi-user.target.wants/ssh.service' -> '/usr/lib/systemd/system/ssh.service'.
Created symlink '/etc/systemd/system/default.target' -> '/usr/lib/systemd/system/graphical.target'.
Created symlink '/etc/systemd/system/systemd-networkd-wait-online.service' -> '/dev/null'.
Created symlink '/etc/systemd/system/NetworkManager-wait-online.service' -> '/dev/null'.
[7.5/10] Camera / VA-API 已随包装好，重建链接缓存并布置桌面图标...
[8/10] Running Pre-Pack Cleanups...
[hook] /home/runner/work/_temp/rootfs-work/kde-post.sh
uid=1000(caihong) gid=1001(caihong) groups=1001(caihong),4(adm),27(sudo),29(audio),44(video),46(plugdev),993(input),989(render),103(netdev),986(bluetooth),1000(wheel)
已把默认用户 ubuntu 改名为 caihong（家目录 /home/caihong）

=== 预装应用选择: ghostty micro vscode chrome onlyoffice flclash spark-store pad-osk clipboard-indicator ===

=== 桌面工具: gdebi ===
Ign:8 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 gir1.2-vte-2.91 arm64 0.84.0-2
Ign:9 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 gdebi all 0.9.5.8
Err:9 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 gdebi all 0.9.5.8
  Temporary failure resolving 'ports.ubuntu.com'
Err:8 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 gir1.2-vte-2.91 arm64 0.84.0-2
  Temporary failure resolving 'ports.ubuntu.com'
Err:7 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 libvte-2.91-0 arm64 0.84.0-2
  Temporary failure resolving 'ports.ubuntu.com'
Err:6 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 libsimdutf31 arm64 8.0.0-1
  Temporary failure resolving 'ports.ubuntu.com'
Err:5 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 libvte-2.91-common arm64 0.84.0-2
  Temporary failure resolving 'ports.ubuntu.com'
Err:4 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 gir1.2-gtk-3.0 arm64 3.24.52-0ubuntu1
  Temporary failure resolving 'ports.ubuntu.com'
Err:3 http://ports.ubuntu.com/ubuntu-ports resolute-updates/main arm64 gir1.2-atk-1.0 arm64 2.60.4-0ubuntu0.1
  Temporary failure resolving 'ports.ubuntu.com'
Err:2 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 gdebi-core all 0.9.5.8
  Temporary failure resolving 'ports.ubuntu.com'
Err:1 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 python3-debian all 1.0.1ubuntu2
  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/p/python-debian/python3-debian_1.0.1ubuntu2_all.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/universe/g/gdebi/gdebi-core_0.9.5.8_all.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/a/at-spi2-core/gir1.2-atk-1.0_2.60.4-0ubuntu0.1_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/g/gtk%2b3.0/gir1.2-gtk-3.0_3.24.52-0ubuntu1_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/v/vte2.91/libvte-2.91-common_0.84.0-2_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/s/simdutf/libsimdutf31_8.0.0-1_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/v/vte2.91/libvte-2.91-0_0.84.0-2_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/v/vte2.91/gir1.2-vte-2.91_0.84.0-2_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/universe/g/gdebi/gdebi_0.9.5.8_all.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Unable to fetch some archives, maybe run apt update or try with --fix-missing?

=== 桌面工具安装失败，已跳过（EXT_NONFATAL=true） ===

=== apt 来源: ghostty micro ===
The following NEW packages will be installed:
  ghostty libgtk4-layer-shell0 micro xclip
0 upgraded, 4 newly installed, 0 to remove and 18 not upgraded.
Need to get 21.0 MB of archives.
After this operation, 44.7 MB of additional disk space will be used.
Ign:1 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 libgtk4-layer-shell0 arm64 1.3.0-1
Ign:2 http://ports.ubuntu.com/ubuntu-ports resolute-updates/universe arm64 ghostty arm64 1.3.0~us1-0ubuntu1.2
Ign:3 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 micro arm64 2.0.15-2
Ign:4 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 xclip arm64 0.13-4build1
Ign:4 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 xclip arm64 0.13-4build1
Ign:3 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 micro arm64 2.0.15-2
Ign:2 http://ports.ubuntu.com/ubuntu-ports resolute-updates/universe arm64 ghostty arm64 1.3.0~us1-0ubuntu1.2
Ign:1 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 libgtk4-layer-shell0 arm64 1.3.0-1
Ign:1 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 libgtk4-layer-shell0 arm64 1.3.0-1
Ign:2 http://ports.ubuntu.com/ubuntu-ports resolute-updates/universe arm64 ghostty arm64 1.3.0~us1-0ubuntu1.2
Ign:3 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 micro arm64 2.0.15-2
Ign:4 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 xclip arm64 0.13-4build1
Err:4 http://ports.ubuntu.com/ubuntu-ports resolute/main arm64 xclip arm64 0.13-4build1
  Temporary failure resolving 'ports.ubuntu.com'
Err:3 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 micro arm64 2.0.15-2
  Temporary failure resolving 'ports.ubuntu.com'
Err:2 http://ports.ubuntu.com/ubuntu-ports resolute-updates/universe arm64 ghostty arm64 1.3.0~us1-0ubuntu1.2
  Temporary failure resolving 'ports.ubuntu.com'
Err:1 http://ports.ubuntu.com/ubuntu-ports resolute/universe arm64 libgtk4-layer-shell0 arm64 1.3.0-1
  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/universe/g/gtk4-layer-shell/libgtk4-layer-shell0_1.3.0-1_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/universe/g/ghostty/ghostty_1.3.0%7eus1-0ubuntu1.2_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/universe/m/micro/micro_2.0.15-2_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Failed to fetch http://ports.ubuntu.com/ubuntu-ports/pool/main/x/xclip/xclip_0.13-4build1_arm64.deb  Temporary failure resolving 'ports.ubuntu.com'
E: Unable to fetch some archives, maybe run apt update or try with --fix-missing?
::error::第三方 apt 包安装失败（ ghostty micro）
[FATAL] ROOTFS_POST_HOOK 失败，构建中止
```
