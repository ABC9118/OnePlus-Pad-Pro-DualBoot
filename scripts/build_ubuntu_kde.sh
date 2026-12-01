#!/usr/bin/env bash
# ============================================================================
# 一加平板 Pro (caihong) — Ubuntu + KDE rootfs 构建总入口
#
#     bash scripts/build_ubuntu_kde.sh 24.04
#     bash scripts/build_ubuntu_kde.sh 26.04
#
# 两个版本共用同一个分支（feat/resolute-plasma6），互不干扰：
#   - 24.04 走「零改写」：直接 exec scripts/build_ubuntu24_kde_clean.sh，
#     一次替换都不做，产物与合并前逐字节相同；
#   - 26.04 走断言式改写：exec scripts/build_ubuntu26_kde.sh，
#     由它在现场把 24.04 脚本改写成 26.04 版本。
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
