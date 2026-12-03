#!/usr/bin/env bash
# ============================================================================
# 一加平板 Pro (caihong) — 26.04 rootfs 打包 + 全量校验入口
#
# 纯入口：真文件是 scripts/p26/pack_and_verify.sh（P1 落地），这里只负责把
# WORKSPACE 钉在仓库根再 exec，避免脚本被搬进子目录后相对路径漂移。
#
# 用完前一次构建留下的 /var/cache/ubuntu_kde_build 即可直接跑：
#     sudo -E bash scripts/pack_rootfs.sh
# deb 装配模式（没挂 Arch 参考镜像）也走这条，ARCH 段会自动跳过。
# ============================================================================
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export WORKSPACE="${WORKSPACE:-$ROOT}"
exec bash "$ROOT/scripts/p26/pack_and_verify.sh" "$@"
