#!/usr/bin/env bash
# ============================================================================
# 一加平板 Pro (caihong) — Ubuntu + KDE rootfs 构建总入口
#
#     bash scripts/build_ubuntu_kde.sh 24.04
#     bash scripts/build_ubuntu_kde.sh 26.04
#
# 两个版本各有一套真文件，互不干扰（P1 收尾后的形态）：
#   - 24.04 已冻结：exec scripts/legacy/build_ubuntu24_kde_clean.sh，原样不动；
#   - 26.04：exec scripts/p26/build_rootfs.sh，P1 落地好的真文件，
#     不再有「CI 现场断言式改写」那套机制。
#
# 版本相关的路径/产物名全部来自 scripts/profiles/<ver>.env，
# 由 scripts/load_profile.sh 加载。
# ============================================================================
set -euo pipefail

VER="${1:-}"
if [ -z "$VER" ]; then
    echo "用法: bash scripts/build_ubuntu_kde.sh <24.04|26.04>" >&2
    exit 1
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=/dev/null
. "$ROOT/scripts/load_profile.sh"
load_caihong_profile "$VER"

echo "[entry] 版本 $UBUNTU_VER / apt suite $DIST_SUITE"
echo "[entry] 入口 $ENTRY"
echo "[entry] 产物 $SPARSE_IMG"
cd "$ROOT"

exec bash "$ROOT/$ENTRY"
