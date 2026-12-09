# 第三方组件许可清单

本仓库自身以 **GPL-3.0** 发布（见 [LICENSE](LICENSE)）。下表列出随本仓库分发或随构建产物分发的第三方组件、其许可，以及在本项目中的使用方式。

分发方式只有两种：仓库内的源码/脚本，以及 Release 里的二进制（`caihong-boot-linux.img`、`ARMADA_BOOT-*.img`、`boot_kshim-*.img`、`caihong-*-rootfs*`、`CaihongSwitcher-*.apk`）。下表两种都覆盖。

## 一、构建期与启动链

| 组件 | 许可 | 在本项目中的使用 | 源码 |
| :--- | :--- | :--- | :--- |
| Linux 内核（`caihong-v7.3`） | GPL-2.0-only | 编译进 `caihong-boot-linux.img` 与 `ARMADA_BOOT-*.img`；`kernel/patches/` 内含本项目补丁 | `Osilvfe/linux` @ `65fe223` + 本仓补丁 |
| kShimC | GPL-2.0 | 构建期克隆上游后打补丁（`scripts/prod/kshim_caihong_patches.py`），产物为 `boot_kshim-*.img` | `ZEGEIZI/kShimC-oneplus-pad2-pro` + 本仓补丁 |
| qbootctl | GPL-3.0 | `android_switcher/app/src/main/cpp/qbootctl.c`（已按 SM8650 改造为 `caihong_slotctl`）与 `deploy/tools/qbootctl` 预编译二进制 | 本仓同源 |
| bootctrl / gpt-utils / ufs-bsg | BSD-3-Clause（The Linux Foundation / QTI） | Android 侧切槽实现；**文件头版权与免责声明完整保留、未修改** | 文件内注释即完整许可 |
| crc32 | GPL-2.0-**or-later** | Android 侧 CRC 校验 | 与 GPL-3.0 兼容 |
| `tools/simg2img.py` | GPL-3.0（本仓自有） | 纯标准库 sparse → raw 转换 | 本仓 |

## 二、rootfs 内预装（`scripts/prod/thirdparty.lock`）

| 应用 | 许可 | 是否修改 | 获取方式 |
| :--- | :--- | :--- | :--- |
| Ghostty | MIT | 否 | Ubuntu 官方源 |
| micro | MIT | 否 | Ubuntu 官方源 |
| ONLYOFFICE Desktop Editors | AGPL-3.0 | 否 | 官方 deb |
| FlClash（含 mihomo） | GPL-3.0 | 否 | 官方 Release deb |
| 星火商店 spark-store | GPL-3.0 | 否 | 官方 Release deb |
| Clipboard Indicator | GPL-2.0 | 否 | GNOME Shell 扩展 |
| pad-osk | MIT | 否 | `HOSHINO61/ubuntu-pad-keyboard` |
| Google Chrome | 专有（Google 最终用户许可） | 否 | 官方 deb，条款见厂商文档 |
| Visual Studio Code | 专有（Microsoft Software License Terms） | 否 | 官方 deb，条款见厂商文档 |

> 表中最后两项为**构建期勾选项**，由 `APPS` 选择是否装入镜像。它们的许可由各自厂商提供，不适用本仓库的 GPL-3.0；把它打进对外分发的镜像前，请先确认该厂商的再分发条款。

## 三、平台适配二进制（`deploy/packages/`）

| 包 | 许可 | 说明 |
| :--- | :--- | :--- |
| `caihong-libcamera-ubuntu24-arm64.tar.gz` | LGPL-2.1（libcamera 头文件与库） | 相机 ISP 适配，未修改上游代码 |
| `caihong-vaapi-ubuntu24-arm64.tar.gz` | MIT（qcom-va-driver，libva-v4l2 contributors） | 包内自带 `usr/share/licenses/qcom-va-driver/` |

## 四、基础系统

rootfs 由 Canonical 的 `ubuntu-base` 解包后经 apt 装配而成。其中每个软件包依其自身许可分发（GPL、LGPL、MIT、BSD、Apache-2.0 等各不相同），**许可证全文随镜像保留在 `/usr/share/doc/<包名>/copyright`**，构建过程未裁剪 `doc` 目录（仅恢复了 dpkg 的 locale 排除规则）。

发行版软件包的对应源码可从 `archive.ubuntu.com` / `ports.ubuntu.com` 取到，方式见 [SOURCES.md](SOURCES.md)。

## 五、本仓库自有的 caihong 组件

`caihong-control-center`、`caihong-osk`、`caihong-flashlight-gui`、`caihong-kshim` 等以 `caihong-` 为前缀的组件均为本项目自有代码，以 GPL-3.0 发布。它们的 deb 构建源在 `ABC9118/caihong-debs`。

## 六、义务提示

- GPL-2.0 / GPL-3.0 / AGPL-3.0 组件以二进制分发时，须同时提供对应源码的获取途径 —— 见 [SOURCES.md](SOURCES.md)。
- BSD-3-Clause 组件须保留版权声明、条件列表与免责声明 —— 相关文件头已原样保留。
- MIT 组件须保留版权声明与许可声明 —— 镜像内 `/usr/share/doc/` 与仓库内 `deploy/packages/` 均已保留。