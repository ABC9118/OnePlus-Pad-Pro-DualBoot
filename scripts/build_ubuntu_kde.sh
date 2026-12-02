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

# [9/10] 段末尾那行调用 fix_sparse_zero_metadata.py 是历史遗留：它给 sparse 镜像
# 打的补丁只作用在这张中间镜像上，而这张镜像随后会被 fast_pack_and_verify.sh 用
# loop+rsync 重打一遍完整覆盖（还要多一次 GB 级读写），纯浪费 CI 时间。这里削掉，
# 两个版本都生效；源文件里那行留着不动，免得为一行重写 42KB 的唯一真源。
LEGACY="$ROOT/scripts/build_ubuntu24_kde_clean.sh"
if [ -f "$LEGACY" ] && grep -q 'fix_sparse_zero_metadata\.py' "$LEGACY"; then
    sed -i '/fix_sparse_zero_metadata\.py/d' "$LEGACY"
    echo "[entry] 已削掉 build_ubuntu24_kde_clean.sh 里白跑的 fix_sparse_zero_metadata 调用"
fi

exec bash "$ROOT/$ENTRY"
