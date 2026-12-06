# GNOME 26.04 装配线

## 1. 入口

`.github/workflows/build-gnome-image.yml`，`workflow_dispatch`，两个阶段：

| stage | 做什么 |
|---|---|
| `g2` | 装基础 ISO → 叠 `minimal.squashfs`（可选）→ 清理 → 只验证，不发版 |
| `g3` | 在 g2 基础上 `apt install` caihong deb → sparse 化 → 分片 → 建 release |

输入：`iso_url`（留空用 cdimage 的 26.04 LTS arm64 桌面 ISO）、`stack_standard`（是否叠完整桌面，约 +488 MiB 压缩）、`deb_tag`（`caihong-debs` 的 release tag）、`publish`。

## 2. 产物

tag 规则：`v0.<YYYYMMDD>-2604-gnome-<HHMMSS>`，例如 `v0.20261205-2604-gnome-120015`。

| 资产 | 说明 |
|---|---|
| `caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-00/01/02` | rootfs，`split` 分片后单独 zstd 压缩，刷机时按序拼接再解压 |
| `SHA256SUMS.gnome` | 上面前缀的校验和 |
| `caihong-boot-linux.img` | 由 `kernel-release.yml` 追加，46 MB 量级 |
| `Image` / `sm8650-oneplus-caihong.dtb` | 内核与设备树，便于单独替换 |
| `SHA256SUMS.kernel` / `SHA256SUMS.boot` | 对应校验和 |
| `BOOT-INFO.txt` | `kernel`(提交 sha)、`kernel_run`、`vermagic`、`boot_size`、`image_size`、`built_at` |

刷机：rootfs 分片 → `cat` 拼接 → `zstd -d` → `dd` 到 `linux` 分区；`caihong-boot-linux.img` → `fastboot flash boot`。

## 3. 与 KDE 线的差异

| 维度 | GNOME 线 | KDE 线 |
|---|---|---|
| workflow | `build-gnome-image.yml` | `main.yml` |
| rootfs 装配 | 固定两步（g2 装配、g3 上包），只出 26.04 | `rootfs_engine` 可选 `legacy`(旧单体脚本) / `deb`(dpkg 装配)，支持 24.04 / 26.04 |
| 桌面包 | `caihong-gnome`：tree 里只有 `etc/caihong`、`etc/dconf`、`etc/xdg`、`usr/share/gnome-shell`、`usr/share/glib-2.0/schemas`；`/etc/gdm3` 只在 `map.tsv` 里声明归属，文件本身由镜像自带 | `caihong-kde`（含 `etc/sddm.conf.d`、Plasma 相关） |
| 登录管理器 | GDM（镜像自带） | SDDM |
| 发布 | 自己建 release | tag 驱动或 dispatch，`release_tag` 可指定 |

两者共用：内核（`mainline-kernel.yml` → `kernel-release.yml`）、deb 装配（`caihong-debs` 的 `build-debs`）、`config/cmdline.txt`。

## 4. 已知缺陷（截至 2026-12-06）

| 现象 | 状态 |
|---|---|
| 刷新率切换无效 | 已修：`ApplyMonitorsConfig` 逻辑显示器按 mutter 的 6 成员签名构造（`caihong-debs` `64ca233`），待装新包复验 |
| 屏幕键盘：重启后自动弹出 | 已修：扩展屏蔽 `seat.touch_mode`（`6c9a8fe`） |
| 屏幕键盘：顶栏按钮点了没反应 | 已修：先置 `SHOW_KEYBOARD` 再轮询等 Keyboard actor，80 ms × 12（`fc93508`），待复验 |
| GPU 使用率恒为 0 | 已修采样方式：主线 `msm` 无 busy 节点，改扫 `/proc/<pid>/fdinfo/*` 的 `drm-engine-gpu`（`72ab715`）。**底层 GPU 是否真在接管仍未定位**（`sm8650-gpucc: sync_state() pending due to 3d6a000.gmu`） |
| 花屏（尤其选中文字时） | 未定性。DPU/DSI/DRM 无报错，只有反复的 `3d6a000.gmu: delay in fenced register write (0x8a1)` |
| 控制中心「全屏彩条」页点开整个程序退出 | 未定位，缺 traceback；需从终端启动复现 |
| 充电上限 80/90 | 内核节点写 <100 必 `EIO`（ADSP 只接受 100），改为软件到点停充（`charge_behaviour=inhibit-charge`）+ timer |
| 屏幕键盘扩展的 `GLib` 轮询 | 依赖 GNOME Shell 50 的 `KeyboardManager.keyboardActor`，51 若改接口需同步 |
