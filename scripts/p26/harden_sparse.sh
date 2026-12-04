#!/usr/bin/env bash
# ============================================================================
# 一加平板 Pro (caihong) — rootfs 打包 + sparse 零元数据硬化
#
# 为什么要有这一层：
#   caihong 的 ABL 展开 Android sparse 镜像时，对 CHUNK_TYPE_FILL(0) /
#   DONT_CARE 是「跳过不写」（分区内容保持原样）。而 img2simg 会把任何
#   「内容恰好全零」的区域编码成 FILL —— ext4 里全空块组的块位图正是全零的
#   元数据块。于是这些位图在设备上根本没被写入，读到的是上一次刷机留下的
#   旧数据 -> 内核 ext4_validate_block_bitmap 校验和失败 -> journal abort ->
#   根文件系统秒变只读（开机日志里的 bg 49 bad block bitmap checksum）。
#
#   修法与 SuJiuOvO/OnePlus-Pad-Pro-DualBoot 的 fast_pack_and_verify.sh 一致：
#   打完 sparse 之后调 scripts/fix_sparse_zero_metadata.py，把所有 ext4 元数据
#   块强制转成 CHUNK_RAW，保证每个元数据块都真实落盘。
#
# 顺序：
#   1) 原样跑 scripts/p26/pack_and_verify.sh（上游 loop+rsync 打包 + 全量校验）
#   2) e2fsck -fn 只读复查 raw 镜像（非 0 直接失败）
#   3) 对最终 sparse 产物做硬化
#   4) 幂等自证：再跑一遍必须是 0 转换，否则构建失败
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export WORKSPACE="${WORKSPACE:-$ROOT}"
RAW_IMG="${RAW_IMG:-/var/cache/ubuntu26_kde_raw.img}"
SPARSE_OUT="${SPARSE_OUT:-$WORKSPACE/deploy/rootfs/caihong-ubuntu26-rootfs.ext4.sparse.img}"
HARDEN="$WORKSPACE/scripts/fix_sparse_zero_metadata.py"

# ---- 1) 原打包流程（不改动任何一步）--------------------------------------
bash "$ROOT/scripts/p26/pack_and_verify.sh" "$@"

# ---- 2) 硬化前的硬前置检查 -----------------------------------------------
[ -f "$RAW_IMG" ]    || { echo "[FATAL] 找不到 raw 镜像 $RAW_IMG，无法解析 ext4 元数据块位置"; exit 1; }
[ -f "$SPARSE_OUT" ] || { echo "[FATAL] 找不到 sparse 产物 $SPARSE_OUT"; exit 1; }
[ -f "$HARDEN" ]     || { echo "[FATAL] 找不到硬化脚本 $HARDEN"; exit 1; }
for t in dumpe2fs debugfs python3 e2fsck; do
    command -v "$t" >/dev/null 2>&1 || { echo "[FATAL] 缺少 $t"; exit 1; }
done
sed -i 's/\r$//' "$HARDEN"

echo "[harden] e2fsck 只读复查（rc=0 才继续）..."
fsck_rc=0
e2fsck -fn "$RAW_IMG" >"/tmp/rootfs-e2fsck-readonly.log" 2>&1 || fsck_rc=$?
cat "/tmp/rootfs-e2fsck-readonly.log"
if [ "$fsck_rc" -ne 0 ]; then
    echo "[FATAL] raw 镜像 e2fsck -fn 返回 $fsck_rc（非 0 说明文件系统本身不一致），不能发出去"
    exit 1
fi

# ---- 3) sparse 零元数据硬化 ----------------------------------------------
echo "[harden] 把全零的 ext4 元数据块强制写成 CHUNK_RAW ..."
harden_log="$(python3 "$HARDEN" "$RAW_IMG" "$SPARSE_OUT")"
echo "$harden_log"
case "$harden_log" in
    *"metadata hardening complete"*) : ;;
    *) echo "[FATAL] 硬化脚本没有正常完成"; exit 1 ;;
esac

# ---- 4) 幂等自证：第二遍必须是 0 转换 ------------------------------------
echo "[harden] 幂等自证（第二遍必须 split 0 non-RAW chunks）..."
verify_log="$(python3 "$HARDEN" "$RAW_IMG" "$SPARSE_OUT")"
echo "硬化自证：$verify_log"
case "$verify_log" in
    *"split 0 non-RAW chunks"*) : ;;
    *) echo "[FATAL] 仍有 ext4 元数据块留在 FILL/DONT_CARE 里，真机上必然触发位图校验错"; exit 1 ;;
esac

echo "[harden] 完成：$SPARSE_OUT ($(ls -lh "$SPARSE_OUT" | awk '{print $5}'))"
