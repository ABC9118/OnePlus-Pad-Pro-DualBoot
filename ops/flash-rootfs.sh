#!/usr/bin/env bash
# ============================================================================
# ops/flash-rootfs.sh —— 设备内一键刷 rootfs（下载 + 校验 + 解压 + 转换 + dd）
#
# 在平板的 caihong Linux 里以 root 运行。默认只刷 linux 分区（rootfs），
# --boot / --kshim 才会动 ARMADA_BOOT / boot 两个分区。
#
# 特点：
#   - 从 GitHub Release 下载资产并 sha256 校验（--ignore-missing，只验下到的）
#   - cat 分卷 → zstd 解压 → simg2img 转 raw → dd，全程管道流式，
#     不落 30 GiB raw 临时文件（转换用仓内 tools/simg2img.py）
#   - 写入前做分区存在性 + 容量断言，root 与覆盖确认提示
#
# 用法：
#   sudo bash ops/flash-rootfs.sh -t <release tag>            # 只刷 linux
#   sudo bash ops/flash-rootfs.sh -t <tag> --boot --kshim     # 三个分区都刷
#   sudo bash ops/flash-rootfs.sh -t latest -v 2604-kde-deb   # 指定变体
#   -r REPO 换仓库  -b BRANCH 取工具的分支  -d DIR 缓存目录  -y 免确认
# ============================================================================
set -euo pipefail

REPO="ABC9118/OnePlus-Pad-Pro-DualBoot"
BRANCH="feat/deb-packaging"
TAG=""
VARIANT=""
DIR="/var/cache/caihong-flash"
DO_BOOT=0
DO_KSHIM=0
ASSUME_YES=0

die() { echo "flash-rootfs: $*" >&2; exit 1; }
say() { echo "==> $*"; }

usage() {
  sed -n '3,22p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

while [ $# -gt 0 ]; do
  case "$1" in
    -t|--tag)     TAG="$2"; shift 2 ;;
    -v|--variant) VARIANT="$2"; shift 2 ;;
    -r|--repo)    REPO="$2"; shift 2 ;;
    -b|--branch)  BRANCH="$2"; shift 2 ;;
    -d|--dir)     DIR="$2"; shift 2 ;;
    --boot)       DO_BOOT=1; shift ;;
    --kshim)      DO_KSHIM=1; shift ;;
    -y|--yes)     ASSUME_YES=1; shift ;;
    -h|--help)    usage 0 ;;
    *)            die "未知参数：$1（-h 看用法）" ;;
  esac
done

# ---- 0) 前置检查 ------------------------------------------------------
[ "$(id -u)" = 0 ] || die "请用 root 运行：sudo bash $0 …"
command -v curl     >/dev/null || die "缺 curl"
command -v zstd     >/dev/null || die "缺 zstd（apt install zstd）"
command -v dd       >/dev/null || die "缺 dd"
command -v blockdev >/dev/null || die "缺 blockdev（util-linux）"
command -v python3  >/dev/null || die "缺 python3"

LINUX_DEV="/dev/block/by-name/linux"
BOOT_DEV="/dev/block/by-name/boot"
ARMADA_DEV="/dev/block/by-name/ARMADA_BOOT"
[ -b "$LINUX_DEV" ] || die "找不到分区 $LINUX_DEV"
if [ "$DO_BOOT" = 1 ] && [ ! -b "$ARMADA_DEV" ]; then die "找不到分区 $ARMADA_DEV"; fi
if [ "$DO_KSHIM" = 1 ] && [ ! -b "$BOOT_DEV" ]; then die "找不到分区 $BOOT_DEV"; fi

# ---- 1) 解析 Release tag ---------------------------------------------
if [ -z "$TAG" ] || [ "$TAG" = "latest" ]; then
  say "取 $REPO 最新 Release tag"
  TAG="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" \
        | grep -o '"tag_name": *"[^"]*"' | head -1 | cut -d'"' -f4)"
  [ -n "$TAG" ] || die "取不到 latest tag（网络或限流？可用 -t 显式指定）"
fi
say "目标 Release：$REPO @ $TAG"
BASE="https://github.com/$REPO/releases/download/$TAG"

# ---- 2) 下载校验和 + 资产 --------------------------------------------
mkdir -p "$DIR"
SUMS="$DIR/SHA256SUMS.release"
say "下载 SHA256SUMS.release"
curl -fSL --retry 3 "$BASE/SHA256SUMS.release" -o "$SUMS" || die "下载校验和失败"

# 变体：未指定就从校验和里探测（只允许一个，多个必须 -v 明示）
if [ -z "$VARIANT" ]; then
  VARIANTS="$(awk '{print $2}' "$SUMS" \
    | grep -o '^caihong-2604-[a-z0-9-]*-rootfs' | sort -u \
    | sed 's/^caihong-//;s/-rootfs$//')"
  case "$(echo "$VARIANTS" | grep -c .)" in
    0) die "Release 里没有任何 rootfs 资产" ;;
    1) VARIANT="$VARIANTS" ;;
    *) die "Release 含多个变体（$VARIANTS），用 -v 指定一个" ;;
  esac
fi
say "变体：$VARIANT"

dl() { # dl <文件名>
  say "下载 $1"
  curl -fSL --retry 3 "$BASE/$1" -o "$DIR/$1" || die "下载 $1 失败"
}

ROOTFS_PARTS="$(awk '{print $2}' "$SUMS" | grep "^caihong-$VARIANT-rootfs" | sort || true)"
[ -n "$ROOTFS_PARTS" ] || die "SHA256SUMS.release 里没有 caihong-$VARIANT-rootfs* 资产"
while IFS= read -r f; do [ -n "$f" ] && dl "$f"; done <<< "$ROOTFS_PARTS"

BOOT_IMG=""
KSHIM_IMG=""
if [ "$DO_BOOT" = 1 ]; then
  BOOT_IMG="$(awk '{print $2}' "$SUMS" | grep -m1 '^ARMADA_BOOT-.*\.img$' || true)"
  [ -n "$BOOT_IMG" ] || die "Release 里没有 ARMADA_BOOT-*.img（本版没带 boot？去掉 --boot 重试）"
  dl "$BOOT_IMG"
fi
if [ "$DO_KSHIM" = 1 ]; then
  KSHIM_IMG="$(awk '{print $2}' "$SUMS" | grep -m1 '^boot_kshim-.*\.img$' || true)"
  [ -n "$KSHIM_IMG" ] || die "Release 里没有 boot_kshim-*.img（本版没带 kshim？去掉 --kshim 重试）"
  dl "$KSHIM_IMG"
fi

say "sha256 校验"
(cd "$DIR" && sha256sum -c SHA256SUMS.release --ignore-missing --quiet) \
  || die "校验失败（文件损坏或下载不完整）"

# ---- 3) 准备 simg2img -------------------------------------------------
# 优先仓内纯 python 版（支持 stdin/stdout 管道，流式、零临时盘）；
# 没有才回退系统的 simg2img 二进制（不支持管道，需落临时文件）。
PY_TOOL="$DIR/simg2img.py"
if [ ! -s "$PY_TOOL" ]; then
  say "获取 tools/simg2img.py（branch=$BRANCH）"
  curl -fsSL --retry 3 "https://raw.githubusercontent.com/$REPO/$BRANCH/tools/simg2img.py" \
    -o "$PY_TOOL" || true
fi
MODE=""
if [ -s "$PY_TOOL" ] && python3 "$PY_TOOL" --selftest >/dev/null 2>&1; then
  MODE="py"
elif command -v simg2img >/dev/null; then
  MODE="bin"
else
  die "拿不到 simg2img（python 版下载/自检失败，且系统无 simg2img 二进制）"
fi
say "转换器：$MODE（$([ "$MODE" = py ] && echo 流式 || echo 二进制+临时文件)）"

# ---- 4) 容量断言 ------------------------------------------------------
LINUX_SZ="$(blockdev --getsize64 "$LINUX_DEV")"
say "linux 分区：$LINUX_DEV（$((LINUX_SZ / 1024 / 1024 / 1024)) GiB）"
# 从 sparse 头读逻辑尺寸（= raw 展开后大小），必须 ≤ 分区容量
RAW_SZ="$(cat "$DIR"/caihong-"$VARIANT"-rootfs*.part-* \
  | zstd -dc 2>/dev/null \
  | python3 -c "
import struct, sys
h = sys.stdin.buffer.read(28)
if len(h) < 28 or struct.unpack('<I', h[:4])[0] != 0xED26FF3A:
    print(0)
else:
    blk_sz, total_blks = struct.unpack('<II', h[12:20])
    print(blk_sz * total_blks)
")"
if [ "${RAW_SZ:-0}" -gt 0 ]; then
  if [ "$RAW_SZ" -gt "$LINUX_SZ" ]; then
    die "镜像逻辑尺寸 $RAW_SZ 字节 > linux 分区 $LINUX_SZ 字节，拒绝写入"
  fi
  say "镜像逻辑尺寸 $((RAW_SZ / 1024 / 1024 / 1024)) GiB ≤ 分区，可写入（首启 resize2fs 会撑满）"
else
  say "⚠ 读不到 sparse 头（大小校验跳过，靠 sha256 保证资产正确）"
fi

# ---- 5) 确认 ----------------------------------------------------------
echo "---------------------------------------------------------"
echo "  Release : $TAG"
echo "  变体    : $VARIANT"
echo "  刷入    : linux($LINUX_DEV)"
[ "$DO_BOOT"  = 1 ] && echo "            ARMADA_BOOT($ARMADA_DEV) ← $BOOT_IMG"
[ "$DO_KSHIM" = 1 ] && echo "            boot($BOOT_DEV) ← $KSHIM_IMG"
echo "  ⚠ 目标分区现有数据将被覆盖"
echo "---------------------------------------------------------"
if [ "$ASSUME_YES" != 1 ]; then
  read -r -p "确认刷入？输入 yes 继续：" REPLY
  [ "$REPLY" = "yes" ] || die "已取消"
fi

# ---- 6) 刷 linux（流式：cat | zstd | simg2img | dd） ------------------
say "刷写 linux 分区"
if [ "$MODE" = "py" ]; then
  cat "$DIR"/caihong-"$VARIANT"-rootfs*.part-* \
    | zstd -dc \
    | python3 "$PY_TOOL" - - \
    | dd of="$LINUX_DEV" bs=4M status=progress conv=fsync
else
  say "（回退二进制 simg2img：先落临时文件）"
  TMP_SP="$DIR/rootfs.sparse.img"
  TMP_RAW="$DIR/rootfs.raw.img"
  cat "$DIR"/caihong-"$VARIANT"-rootfs*.part-* | zstd -dc > "$TMP_SP"
  simg2img "$TMP_SP" "$TMP_RAW"
  rm -f "$TMP_SP"
  dd if="$TMP_RAW" of="$LINUX_DEV" bs=4M status=progress conv=fsync
  rm -f "$TMP_RAW"
fi

# ---- 7) 可选：ARMADA_BOOT / boot -------------------------------------
if [ "$DO_BOOT" = 1 ]; then
  IMG_SZ="$(stat -c %s "$DIR/$BOOT_IMG")"
  PART_SZ="$(blockdev --getsize64 "$ARMADA_DEV")"
  [ "$IMG_SZ" -le "$PART_SZ" ] || die "ARMADA_BOOT 镜像大于分区容量（$IMG_SZ > $PART_SZ）"
  say "刷写 ARMADA_BOOT ← $BOOT_IMG"
  dd if="$DIR/$BOOT_IMG" of="$ARMADA_DEV" bs=4M status=progress conv=fsync
fi
if [ "$DO_KSHIM" = 1 ]; then
  IMG_SZ="$(stat -c %s "$DIR/$KSHIM_IMG")"
  PART_SZ="$(blockdev --getsize64 "$BOOT_DEV")"
  [ "$IMG_SZ" -le "$PART_SZ" ] || die "boot 镜像大于分区容量（$IMG_SZ > $PART_SZ）"
  say "刷写 boot ← $KSHIM_IMG"
  dd if="$DIR/$KSHIM_IMG" of="$BOOT_DEV" bs=4M status=progress conv=fsync
fi

sync
say "完成。重启生效：reboot"
if [ "$DO_BOOT" = 0 ] && [ "$DO_KSHIM" = 0 ]; then
  echo "提示：本次只刷了 rootfs，boot/kshim 未动；开机菜单默认项由 kshim 的 state.env 控制。"
fi
