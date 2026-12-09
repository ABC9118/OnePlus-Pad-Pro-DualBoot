# 对应源码获取（GPL / AGPL 义务）

本仓库以 GitHub Release 形式分发二进制。按 GPL-2.0 §3、GPL-3.0 §6、AGPL-3.0 §13 的要求，这里给出每个二进制**对应源码**的准确获取方式与复现方法。

有效期：自该版本发布起至少三年。

## 一、内核二进制

产物：`caihong-boot-linux.img`、`ARMADA_BOOT-*.img`、`boot_kshim-*.img` 里的 Linux 载荷。

对应源码由三部分组成，缺一不可：

| 部分 | 位置 |
| :--- | :--- |
| 主线内核基线 | `https://github.com/Osilvfe/linux` 提交 `65fe223c56b8c346bc9d0837f0c4a1a0781fc9ea`（分支 `caihong-v7.3`） |
| 本项目补丁 | 本仓库 `kernel/patches/*.patch` |
| 使用的内核配置 | 本仓库 `kernel/configs/caihong_defconfig.snapshot` |

版本号 `7.3.0-g65fe223c56b8-dirty` 中的 `-dirty` 表示构建时工作树里有未提交改动，这正是上面「补丁 + 配置快照」必须一起提供的原因 —— 只取上游提交无法得到同样的二进制。

复现：

```bash
git clone https://github.com/Osilvfe/linux.git
cd linux && git checkout 65fe223c56b8c346bc9d0837f0c4a1a0781fc9ea
for p in /path/to/OnePlus-Pad-Pro-DualBoot/kernel/patches/*.patch; do
  git apply "$p"
done
cp /path/to/OnePlus-Pad-Pro-DualBoot/kernel/configs/caihong_defconfig.snapshot .config
make ARCH=arm64 LLVM=1 olddefconfig
make ARCH=arm64 LLVM=1 -j"$(nproc)"
```

完整的交叉编译环境、DTB 与打包步骤见 [docs/BUILD_FROM_SOURCE.md](docs/BUILD_FROM_SOURCE.md)。

## 二、kShimC 二进制

产物：`boot_kshim-*.img`（`boot.img` 内含 kShimC 运行体 + 启动清单）。

| 部分 | 位置 |
| :--- | :--- |
| 上游基线 | `https://github.com/ZEGEIZI/kShimC-oneplus-pad2-pro`，分支 `main`（见 `config/kshim.env` 的 `KSHIM_REPO` / `KSHIM_REF`） |
| 本项目适配补丁 | `scripts/prod/kshim_caihong_patches.py`（构建期对克隆下来的源码打补丁，不 fork 上游） |

复现：

```bash
git clone https://github.com/ZEGEIZI/kShimC-oneplus-pad2-pro.git
cd kShimC-oneplus-pad2-pro && git checkout main
python3 /path/to/OnePlus-Pad-Pro-DualBoot/scripts/prod/kshim_caihong_patches.py .
```

补丁内容与适配清单见 [docs/P3-KSHIM.md](docs/P3-KSHIM.md)。

> 注：上游基线取的是 `main` 分支。若上游后续推进，`boot_kshim-*.img` 的构建输入会随之上移；需要精确复现某个历史版本时，以该版本构建 run 日志里记录的 commit 为准，本仓库每次构建都会把它写进 `BOOT-INFO.txt`。

## 三、Android APK

产物：`CaihongSwitcher-*.apk`。

对应源码完整位于本仓库 `android_switcher/`（Kotlin + C，切槽逻辑在 `app/src/main/cpp/`）。构建入口 `.github/workflows/03-build-apk.yml`，或本地 `bash scripts/prod/build_apk.sh`。

## 四、rootfs 镜像

产物：`caihong-*-rootfs.ext4.sparse.img(.zst[.part-NN])`。

rootfs 由 Canonical 的 `ubuntu-base` 解包、再经 apt 与 deb 装配而成，**本仓库没有修改发行版软件包的源码**。对应源码的取得方式：

- 发行版软件包：`http://ports.ubuntu.com/ubuntu-ports/`（arm64），按镜像内 `/var/lib/dpkg/status` 里的版本号取同版本源码包；
- 本项目自有的 `caihong-*` 包：`https://github.com/ABC9118/caihong-debs`；
- 装配脚本：`scripts/build_rootfs.sh`（dpkg 装配引擎）、`scripts/prod/build_rootfs*.sh`、`scripts/prod/install_apps.sh`；
- 平台适配二进制：`deploy/packages/`（来源与许可见 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)）。

镜像内每个包的许可证全文随包保留在 `/usr/share/doc/<包名>/copyright`。

## 五、rootfs 内的 GPL / AGPL 应用

| 应用 | 许可 | 源码 |
| :--- | :--- | :--- |
| ONLYOFFICE Desktop Editors | AGPL-3.0 | `https://github.com/ONLYOFFICE/DesktopEditors` |
| FlClash | GPL-3.0 | `https://github.com/concord-net/FlClash` |
| 星火商店 spark-store | GPL-3.0 | `https://gitee.com/spark-store-project/spark-store` |
| Clipboard Indicator | GPL-2.0 | `https://github.com/Tudmotu/gnome-shell-extension-clipboard-indicator` |

以上四者均为**未修改**的官方发行包，按原样装入镜像。精确版本见 `scripts/prod/thirdparty.lock`。

## 六、其他获取途径

上述源码都以公开仓库形式长期可访问。若某个地址失效，或你需要其他交付形式（例如打包归档），请在本仓库开 issue 说明版本 tag，我们会提供等价的可获取途径。