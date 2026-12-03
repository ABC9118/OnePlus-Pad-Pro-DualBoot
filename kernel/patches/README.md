# kernel/patches

`mainline-kernel` 工作流会按文件名顺序合入本目录的补丁（`*.patch` 用 `git apply -3`，`*.mbox` 用 `git am`）；`scripts/build_kernel_snapd.sh`（main.yml 的内核/boot 构建作业）也会幂等应用 `kernel/patches/*.patch`（先 `git apply --reverse --check`，已应用则跳过）。

## 默认路径：Osilvfe/linux.git @ caihong-v7.3

`.github/workflows/mainline-kernel.yml` 的默认输入：

- `kernel_repo` = `https://github.com/Osilvfe/linux.git`
- `kernel_ref`（分支）= `caihong-v7.3`
- `localversion` = `-g65fe223c56b8-dirty`（与设备 `/lib/modules` 的 vermagic 对齐）

这棵树已经自带 caihong 适配，包括：

- `arch/arm64/boot/dts/qcom/sm8650-oneplus-caihong.dts`
- `drivers/media/i2c/sc1320cs*`、`sc820cs*`（前后摄）
- `Documentation/power/caihong-pps-high-current.rst`（充电）

因此本目录**只放需要在默认树之上叠加的补丁**（例如 `0001-sc8547-vooc-taper-current.patch` 修 VOOC 判满）；没有补丁时工作流会跳过应用步骤。

> 注意：默认树是 `Osilvfe/linux`，**不是** Lenovo-Yoga-Tab-Plus 的 `linux-lapis`。后者是早期参考树，仅作历史备选，不再是 CI 默认值。

## 备选路径一：Lenovo-Yoga-Tab-Plus/linux-lapis（历史参考，非默认）

把 `kernel_repo` 改成 `https://github.com/Lenovo-Yoga-Tab-Plus/linux-lapis.git` 可复现早期适配。该树同样含 `sm8650-oneplus-caihong.dts`、相机与充电补丁，但与当前 `caihong-v7.3` 主线基线不同，仅用于对照/回溯，不作为产线构建入口。

## 备选路径二：从 torvalds/linux 自己叠补丁

把 `kernel_repo` 改成 `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git`，再把 `sm8650-oneplus-caihong` 的补丁序列（lore.kernel.org 搜型号，作者 Pengyu Luo）丢进来。

注意：DTS 里用到了 `oneplus,caihong-sndcard`、`oneplus,caihong-pogo`、`southchip,sc8547`、`kinetic,ktz8866`、`csot,ppc100hb1-1`、`novatek,nt36532e`、`awinic,aw88261`、`giantec,gt9772` 等 compatible，驱动不在主线，只有 DTS 编不出能亮的系统。
