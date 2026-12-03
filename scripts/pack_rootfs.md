# scripts/pack_rootfs.sh — deb 装配模式的打包脚本

由 `tools/make_pack_script.py` 从 `scripts/p26/pack_and_verify.sh` 生成，**不要手改**。

与旧打包脚本（`scripts/fast_pack_and_verify.sh`）的差别只有一处：
「从 Arch 参考镜像补 caihong-adbd / NPU 库」那段被包进 `if mountpoint -q "$ARCH_MNT"`。
 deb 装配模式不下载 Arch 镜像（省 2.5 GB + 一轮解压），这些文件已由
`caihong-fastrpc` / `caihong-platform` 包提供；legacy 模式挂了镜像就照旧补。

浏览器（falkon / epiphany / chrome）、extras、verify、mkfs/img2simg 全部保持原样 ——
这些是 P3 才会搬进包的东西，现在改等于一次改两个变量。
