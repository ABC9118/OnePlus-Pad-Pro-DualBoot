# kernel/patches

`mainline-kernel` 工作流会按文件名顺序合入这里的补丁（`*.patch` 用 `git apply -3`，`*.mbox` 用 `git am`）。

## 默认路径：直接编自带 caihong 支持的树

仓库默认 `kernel_repo` = `https://github.com/Lenovo-Yoga-Tab-Plus/linux-lapis.git`，
这棵树里已经有：

- `arch/arm64/boot/dts/qcom/sm8650-oneplus-caihong.dts`
- `drivers/media/i2c/sc1320cs*`、`sc820cs*`（前后摄）
- `Documentation/power/caihong-pps-high-current.rst`（充电）

所以这个目录**可以为空**，工作流会跳过补丁步骤。

## 备选路径：从 torvalds/linux 自己叠补丁

把 `kernel_repo` 改成 `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git`，
再把 `sm8650-oneplus-caihong` 的补丁序列（lore.kernel.org 搜型号，作者 Pengyu Luo）丢进来。
注意：DTS 里用到了 `oneplus,caihong-sndcard`、`oneplus,caihong-pogo`、
`southchip,sc8547`、`kinetic,ktz8866`、`csot,ppc100hb1-1`、`novatek,nt36532e`、
`awinic,aw88261`、`giantec,gt9772` 等 compatible，驱动不在主线，只有 DTS 编不出能亮的系统。
