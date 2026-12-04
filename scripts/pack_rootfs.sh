#!/usr/bin/env bash
# ============================================================================
# 一加平板 Pro (caihong) — 26.04 rootfs 打包 + sparse 硬化 + 全量校验入口
#
# 纯入口：真文件是 scripts/p26/pack_and_verify.sh（打包与校验）与
# scripts/p26/harden_sparse.sh（在其上追加 sparse 零元数据硬化）。这里只负责
# 把 WORKSPACE 钉在仓库根再 exec，避免脚本被搬进子目录后相对路径漂移。
#
# 为什么多一层硬化：ABL 展开 sparse 时跳过 CHUNK_TYPE_FILL(0)，全零的 ext4
# 元数据块（全空块组的位图）会没写进去，残留旧数据导致位图校验和失败 → 只读。
#
# 用完前一次构建留下的 /var/cache/ubuntu_kde_build 即可直接跑：
#     sudo -E bash scripts/pack_rootfs.sh
# deb 装配模式（没挂 Arch 参考镜像）也走这条，ARCH 段会自动跳过。
# ============================================================================
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export WORKSPACE="${WORKSPACE:-$ROOT}"
exec bash "$ROOT/scripts/p26/harden_sparse.sh" "$@"
