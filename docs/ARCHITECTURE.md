# 架构：三个仓库与四条产线

本文只写"现在实际是什么"，规划与进度见 `CHANGELOG.md`。

## 1. 三个仓库

| 仓库 | 分支 | 职责 | 主要产物 |
|---|---|---|---|
| `ABC9118/OnePlus-Pad-Pro-DualBoot` | `feat/deb-packaging` | 镜像装配线：Ubuntu 官方 ISO + caihong deb + 内核 → 可刷镜像 | release 资产：rootfs 分片 `*.ext4.sparse.img.zst.part-NN`、`caihong-boot-linux.img`、`Image`、`sm8650-oneplus-caihong.dtb`、`SHA256SUMS.{gnome,kernel,boot}`、`BOOT-INFO.txt`、`CaihongSwitcher-*.apk` |
| `ABC9118/caihong-debs` | `main` | 包仓：16 个 deb 的装配源 + 签名 APT 仓库 | release `apt-0.YYYYMMDD.N`：全部 deb + `caihong-apt-repo-<ver>.tar.zst` + `SHA256SUMS.debs`；另有 `stable` 分支供在线源 |
| 内核源（暂在上游） | `Osilvfe/linux` 的 `caihong-v7.3` | 内核补丁 + defconfig | 由 `mainline-kernel.yml` 编成名为 `caihong-mainline` 的 artifact |

> 内核源目前仍是别人的 fork。P3 的目标是搬到 `ABC9118/caihong-linux` 并在 `config/kernel.lock` 里钉死 40 位 sha，构建不再依赖分支名。

## 2. 依赖是环形的，推进顺序是交替的

- 镜像产线要 **deb tag**：GNOME 装配的 g3 阶段 `apt install` 包仓 release 里的 deb（`deb_tag`）。
- 包仓要 **镜像 release tag**（`image_tag`）：`build-debs` 下载镜像 release，按 `dpkg` 的 `.list` 把文件回抽成包，再用 `packaging/<pkg>/tree` 覆盖。

所以一次功能落地是交替的：

```
镜像 release（含旧 deb）
  → build-debs（回抽 + 覆盖 → 新 deb tag）
    → 下一个镜像 release（叠新 deb）
```

例外：`caihong-control-center` 这类纯 Python / 纯脚本的独立 deb，可以直接 `dpkg -i` 装到已启动的设备上验证，不必等新镜像。

## 3. 当前产线（实况）

| workflow | 触发 | 关键输入 | 产物 |
|---|---|---|---|
| `build-gnome-image.yml` | dispatch | `stage`(g2/g3)、`iso_url`、`stack_standard`、`deb_tag`、`publish` | GNOME 26.04 rootfs + release |
| `main.yml` | tag `v*-2404` / `v*-2604`、dispatch | `ubuntu_version`、`build_target`、`rootfs_engine`(legacy/deb)、`kernel_mode`、`kernel_run_id`、`debs_tag`、`publish`、`release_tag` | KDE / 通用 rootfs + 内核 + release |
| `mainline-kernel.yml` | dispatch | 内核仓、分支、`LOCALVERSION` | `caihong-mainline` artifact（`Image` + dtb + 模块） |
| `kernel-release.yml` | dispatch | kernel run id | `caihong-boot-linux.img` + `BOOT-INFO.txt`，追加进 rootfs release |
| `kernel-module.yml` | dispatch | 模块名 | 单模块快速验证 |
| `android-switcher.yml` | dispatch | — | `CaihongSwitcher-<sha>.apk` |
| `ops-tools.yml` | dispatch | 子命令 | 运维动作（`panel` 已停用） |
| `ops-rebuild.yml` | dispatch | — | 运维重建（待 P6 退役） |

## 4. 目标产线（P4）

| 文件 | 触发 | 输入 |
|---|---|---|
| `01-build-rootfs.yml` | `workflow_call` + `workflow_dispatch` | `ubuntu_version`(24.04/26.04)、`desktop`(kde/gnome)、`release_name`、`user_name`；密码走 `secrets` |
| `02-build-boot.yml` | 同上 | `kernel_ref`（留空读 `config/kernel.lock`） |
| `03-build-apk.yml` | 同上 | `version` |
| `04-release.yml` | 只 `workflow_dispatch` | `release_name`、`user_name`、两个密码、`ubuntu_version` |

## 5. 红线

- 每个 workflow 文件 ≤ 150 行，超了就抽 `scripts/*.sh`。
- 每个参数只有一处真相：boot 参数在 `config/boot-params.env`，cmdline 在 `config/cmdline.txt`，内核版本在 `config/kernel.lock`。
- 外部输入全部钉版本：分支名不算版本。
- 搬运与改逻辑不同时做，否则双轨 sha 对比没有意义。
