#!/usr/bin/env bash
# caihong boot.img 打包（产线 02，逻辑自 .github/workflows/kernel-release.yml 抽出）
#
# 只做一件事：把 mainline-kernel 的 Image + dtb 打成 Android boot v2，
# 可选把产物追加进某个 rootfs release。
#
# 入参（环境变量）：
#   KERNEL_RUN_ID   mainline-kernel 的 run id，留空=自动取最近一次成功的
#   ROOTFS_TAG      要追加到的 release tag，留空=只出 artifact，不发版
#   GITHUB_REPOSITORY
#
# 参数来源：base/offsets/pagesize/header_version 在 config/boot-params.env，
#          cmdline 在 config/cmdline.txt（旧名兼容）。
set -euo pipefail

: "${KERNEL_RUN_ID:=}"
: "${ROOTFS_TAG:=}"
: "${GITHUB_REPOSITORY:=ABC9118/OnePlus-Pad-Pro-DualBoot}"
: "${RUNNER_TEMP:=/tmp/gh-runner}"
mkdir -p "$RUNNER_TEMP"

OUT_KERNEL=out/kernel
OUT_BOOT=out/boot
mkdir -p "$OUT_KERNEL" "$OUT_BOOT"

# ---------------------------------------------------------------------------
# 1) 取内核 artifact
# ---------------------------------------------------------------------------
# 三种取法：显式 run id > 本地已有 artifact（01 合并流水线的 download-artifact）> 找最近成功 run
RID="$KERNEL_RUN_ID"
if [ -n "$RID" ]; then
  echo "kernel run = $RID" | tee kernel-run.txt
  gh run download "$RID" --repo "$GITHUB_REPOSITORY" -n caihong-mainline -D "$OUT_KERNEL"
elif [ -f "$OUT_KERNEL/Image" ]; then
  echo "kernel artifact 已就位（01 同 run 上游），跳过下载" | tee kernel-run.txt
else
  RID=$(gh run list --repo "$GITHUB_REPOSITORY" --workflow mainline-kernel.yml \
    --status success --limit 1 --json databaseId --jq '.[0].databaseId')
  test -n "$RID" || { echo '::error::找不到成功的 mainline-kernel run'; exit 1; }
  echo "kernel run = $RID" | tee kernel-run.txt
  gh run download "$RID" --repo "$GITHUB_REPOSITORY" -n caihong-mainline -D "$OUT_KERNEL"
fi
ls -lh "$OUT_KERNEL"
test -f "$OUT_KERNEL/Image" || { echo '::error::artifact 里没有 Image'; exit 1; }
test -f "$OUT_KERNEL/sm8650-oneplus-caihong.dtb" || { echo '::error::artifact 里没有 caihong dtb'; exit 1; }

# ---------------------------------------------------------------------------
# 2) 取 mkbootimg（三级兜底：LineageOS 镜像 → googlesource → 按 sha 拉单文件）
# ---------------------------------------------------------------------------
mkdir -p tools
try_clone() {
  rm -rf tools/mkbootimg
  git clone --quiet --depth 1 "$1" tools/mkbootimg 2>/dev/null
}
if ! try_clone https://github.com/LineageOS/android_system_tools_mkbootimg.git; then
  echo 'LineageOS 镜像拉不到，改试 googlesource'
  if ! try_clone https://android.googlesource.com/platform/system/tools/mkbootimg; then
    echo 'googlesource 也拉不到，按 sha 拉单文件'
    mkdir -p tools/mkbootimg
    curl -fsSL --retry 3 -o tools/mkbootimg/mkbootimg.py \
      "https://raw.githubusercontent.com/LineageOS/android_system_tools_mkbootimg/808ecd09666ffe0ff5800f02af693abce56eb395/mkbootimg.py"
  fi
fi
test -f tools/mkbootimg/mkbootimg.py || { echo '::error::mkbootimg.py 没拿到'; exit 1; }
python3 -c "import ast,sys; ast.parse(open('tools/mkbootimg/mkbootimg.py').read())"

# ---------------------------------------------------------------------------
# 3) 校验 cmdline（唯一真相是 config/cmdline.txt；旧文件名只是兼容）
# ---------------------------------------------------------------------------
f=config/cmdline.txt
[ -f "$f" ] || f=config/caihong-direct-root-cmdline.txt
if [ ! -f "$f" ]; then
  echo '::error::缺少 config/cmdline.txt，不能凭空造 cmdline'
  exit 1
fi
tr -d '\r\n' < "$f" > "$RUNNER_TEMP/cmdline.txt"
echo "cmdline: $(cat "$RUNNER_TEMP/cmdline.txt")"

# ---------------------------------------------------------------------------
# 4) 打 boot.img（打包参数只有一处真相：config/boot-params.env）
# ---------------------------------------------------------------------------
set -a
. ./config/boot-params.env
set +a
python3 tools/mkbootimg/mkbootimg.py \
  --kernel "$OUT_KERNEL/Image" \
  --dtb "$OUT_KERNEL/sm8650-oneplus-caihong.dtb" \
  --cmdline "$(cat "$RUNNER_TEMP/cmdline.txt")" \
  --base "$BOOT_BASE" \
  --kernel_offset "$BOOT_KERNEL_OFFSET" \
  --ramdisk_offset "$BOOT_RAMDISK_OFFSET" \
  --second_offset "$BOOT_SECOND_OFFSET" \
  --tags_offset "$BOOT_TAGS_OFFSET" \
  --dtb_offset "$BOOT_DTB_OFFSET" \
  --pagesize "$BOOT_PAGESIZE" \
  --header_version "$BOOT_HEADER_VERSION" \
  --os_version "$BOOT_OS_VERSION" \
  --os_patch_level "$BOOT_OS_PATCH_LEVEL" \
  --output "$OUT_BOOT/caihong-boot-linux.img"
ls -lh "$OUT_BOOT/"
# boot.img 硬断言：宁可这里红，也不要 artifact 里只有内核
BOOT_IMG="$OUT_BOOT/caihong-boot-linux.img"
test -f "$BOOT_IMG" || { echo '::error::mkbootimg 没产出 boot.img'; exit 1; }
BSIZE=$(stat -c%s "$BOOT_IMG")
[ "$BSIZE" -gt 1048576 ] || { echo "::error::boot.img 只有 $BSIZE 字节，不正常"; exit 1; }
python3 - "$BOOT_IMG" <<'PYEOF'
import sys
h = open(sys.argv[1], "rb").read(64)
assert h[:8] == b"ANDROID!", "boot.img magic 不是 ANDROID!"
hv = int.from_bytes(h[40:44], "little")
assert hv == 2, "header_version=%d，期望 2" % hv
print("boot.img ok: magic=ANDROID! header_version=2")
PYEOF
echo "boot.img = $BSIZE 字节" | tee boot-size.txt


# ---------------------------------------------------------------------------
# 5) BOOT-INFO 与校验和
# ---------------------------------------------------------------------------
KINFO="$(head -1 "$OUT_KERNEL/build-info.txt" 2>/dev/null || echo 'kernel: 未知')"
VERMAGIC="$(cat "$OUT_KERNEL/kernelrelease.txt" 2>/dev/null || echo '未知')"
{
  echo "kernel: $KINFO"
  echo "kernel_run: $(cat kernel-run.txt)"
  echo "vermagic: $VERMAGIC"
  echo "boot_size: $(stat -c%s "$OUT_BOOT/caihong-boot-linux.img")"
  echo "image_size: $(stat -c%s "$OUT_KERNEL/Image")"
  echo "built_at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  echo "刷入（只写 boot 分区，不碰其它分区）："
  echo "  fastboot flash boot caihong-boot-linux.img"
  echo "生效判定（uname 不会变，因 LOCALVERSION 已钉死）："
  echo "  ls /proc/device-tree/soc@0/spmi@c400000/pmic@0/rtc@6100/ | grep allow"
} > "$OUT_BOOT/BOOT-INFO.txt"
cat "$OUT_BOOT/BOOT-INFO.txt"
( cd "$OUT_BOOT" && sha256sum caihong-boot-linux.img > SHA256SUMS.boot )
( cd "$OUT_KERNEL" && sha256sum Image sm8650-oneplus-caihong.dtb > SHA256SUMS.kernel )

# ---------------------------------------------------------------------------
# 6) 发版交给 workflow（本脚本只负责产出 boot.img + 校验和）
# ---------------------------------------------------------------------------
echo "产物：$OUT_BOOT（boot.img/BOOT-INFO/SHA256SUMS）与 $OUT_KERNEL（Image/dtb）"
