# scripts/pack_rootfs.sh — 26.04 打包 + 全量校验入口

薄入口：真文件是 `scripts/p26/pack_and_verify.sh`，这里只把 `WORKSPACE` 钉在仓库根再
exec（脚本搬进 `scripts/p26/` 后，`$SCRIPT_DIR/..` 会指到 `scripts/`，路径会全错）。

P1 收尾后不再有「生成器改写」：`scripts/p26/pack_and_verify.sh` 里已经写好两件事 ——

1. 「从 Arch 参考镜像补 caihong-adbd / NPU 库」那段包进 `if mountpoint -q "$ARCH_MNT"`。
   deb 装配模式不下载 Arch 镜像（省 2.5 GB + 一轮解压），这些文件由 `caihong-fastrpc` /
   `caihong-platform` 包提供；legacy 模式挂了镜像就照旧补。
2. 末尾校验调 `scripts/p26/verify_rootfs.sh`（26.04 版），不再调 24.04 的
   `scripts/legacy/verify_ubuntu_kde_rootfs.sh`。**这条以前是隐形坑**：包名/会话名对不上时
   校验会报出一堆假失败。

浏览器（falkon / epiphany / chrome）、extras、verify、mkfs/img2simg 全部保持原样 ——
这些是 P3 才会搬进包的东西，现在改等于一次改两个变量。
