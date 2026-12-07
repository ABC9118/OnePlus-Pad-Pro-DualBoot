#!/usr/bin/env bash
# caihong 外置启动产线（05）：kShimC ext4 模式。
#
# 干两件事，分两级：
#   payload（默认，今天就能用）：把内核 Image + DTB 打成 ARMADA_BOOT 的 ext4 镜像，
#                                直接 fastboot flash ARMADA_BOOT 就能用。
#   boot（实验，--with-boot）：再拉 kShimC 源码打一个带菜单运行体的 boot.img。
#                              依赖 caihong 的设备适配，见 docs/P3-KSHIM.md。
#
# 入参（环境变量）：
#   KERNEL_RUN_ID        mainline-kernel 的 run id，留空=取最近一次成功的
#   KSHIM_WITH_BOOT      1=同时产出 boot_kshim.img（默认 0）
#   GITHUB_REPOSITORY    默认 ABC9118/OnePlus-Pad-Pro-DualBoot
#   KSHIM_TOOLCHAIN_IMAGE  已有工具链镜像 id；留空则本地 docker build
set -euo pipefail

: "${GITHUB_REPOSITORY:=ABC9118/OnePlus-Pad-Pro-DualBoot}"
: "${KERNEL_RUN_ID:=}"
: "${KSHIM_WITH_BOOT:=0}"
: "${KSHIM_TOOLCHAIN_IMAGE:=}"
: "${RUNNER_TEMP:=/tmp/gh-runner}"

set -a; . ./config/kshim.env; . ./config/partitions.env; set +a

OUT=out/kshim
mkdir -p "$OUT" "$RUNNER_TEMP"

say() { printf '\n=== %s ===\n' "$*"; }
red() { printf '::error::%s\n' "$*"; exit 1; }

# ---------------------------------------------------------------------------
# 1) 取内核 artifact（与 02 同源，05 不重编内核）
# ---------------------------------------------------------------------------
say "取内核 artifact"
RID="$KERNEL_RUN_ID"
if [ -z "$RID" ]; then
  RID=$(gh run list --repo "$GITHUB_REPOSITORY" --workflow mainline-kernel.yml \
    --status success --limit 1 --json databaseId --jq '.[0].databaseId')
fi
[ -n "$RID" ] || red "找不到成功的 mainline-kernel run"
echo "kernel run = $RID" | tee "$OUT/kernel-run.txt"
gh run download "$RID" --repo "$GITHUB_REPOSITORY" -n caihong-mainline -D out/kernel
test -f out/kernel/Image || red "artifact 里没有 Image"
test -f out/kernel/sm8650-oneplus-caihong.dtb || red "artifact 里没有 caihong dtb"

# ---------------------------------------------------------------------------
# 2) 载荷前置断言（宁可这里红，也不要到设备上才发现形态不对）
# ---------------------------------------------------------------------------
say "校验内核与 DTB 形态"
python3 - "$KSHIM_DTB_MAX_MIB" "$KSHIM_MAX_FILE_MIB" <<'PY'
import os, struct, sys
dtb_max = int(sys.argv[1]) << 20
file_max = int(sys.argv[2]) << 20
img = 'out/kernel/Image'
dtb = 'out/kernel/sm8650-oneplus-caihong.dtb'

n = os.path.getsize(img)
if n > file_max:
    sys.exit(f'Image {n} 字节超过单文件上限 {file_max}')
with open(img, 'rb') as f:
    h = f.read(64)
if h[56:60] != b'ARM\x64':
    sys.exit('Image 魔数不对，不是未压缩 ARM64 Image')
text_off, image_size = struct.unpack_from('<QQ', h, 8)
if image_size == 0:
    sys.exit('Image 头 image_size = 0，kShimC 拒绝')
if text_off >= 2 << 20 or text_off % (64 << 10):
    sys.exit(f'text_offset={text_off:#x} 不满足 <2MiB 且 64KiB 对齐')

d = os.path.getsize(dtb)
if d > dtb_max:
    sys.exit(f'DTB {d} 字节超过上限 {dtb_max}')
if open(dtb, 'rb').read(4) != b'\xd0\x0d\xfe\xed':
    sys.exit('DTB 魔数不是 d00dfeed')
print(f'Image: {n} 字节 (header image_size={image_size}, text_offset={text_off:#x})')
print(f'DTB:   {d} 字节')
PY

# ---------------------------------------------------------------------------
# 3) 生成 ARMADA_BOOT 的载荷树（布局严格按 LINUX-BOOT-PROTOCOL.md）
# ---------------------------------------------------------------------------
say "生成载荷树"
TREE="$RUNNER_TEMP/armada_boot_tree"
rm -rf "$TREE"
VER="$TREE/kshim/systems/$KSHIM_SYSTEM_ID/versions/$KSHIM_BOOT_ID"
mkdir -p "$VER"
cp out/kernel/Image "$VER/Image"
cp out/kernel/sm8650-oneplus-caihong.dtb "$VER/board.dtb"

tr -d '\r\n' < config/cmdline.txt > "$RUNNER_TEMP/manifest-cmdline.txt"
python3 - "$TREE" "$KSHIM_SYSTEM_ID" "$KSHIM_BOOT_ID" "$KSHIM_TITLE" "$KSHIM_TIMEOUT_MS" \
  "$RUNNER_TEMP/manifest-cmdline.txt" <<'PY'
import hashlib, os, sys
tree, sid, bid, title, timeout_ms, cmdline_path = sys.argv[1:7]
ver = os.path.join(tree, 'kshim', 'systems', sid, 'versions', bid)

def digest(name):
    p = os.path.join(ver, name)
    d = hashlib.sha256(open(p, 'rb').read()).hexdigest()
    return os.path.getsize(p), d

img_size, img_sha = digest('Image')
dtb_size, dtb_sha = digest('board.dtb')
cmdline = open(cmdline_path).read().strip()
rel = open('out/kernel/kernelrelease.txt').read().strip() if os.path.exists('out/kernel/kernelrelease.txt') else 'unknown'
if len(cmdline) > 4095:
    sys.exit('cmdline 超过 4095 字节')

# boot.conf：外置 Linux 菜单的默认项与超时
open(os.path.join(tree, 'kshim/boot.conf'), 'w').write(
    'format=1\n'
    f'systems={sid}\n'
    f'default={sid}/current\n'
    f'timeout_ms={timeout_ms}\n')

# entries.conf：只有一个版本，previous 必须写 none
open(os.path.join(tree, 'kshim/systems', sid, 'entries.conf'), 'w').write(
    'format=2\n'
    f'current={bid}\n'
    'previous=none\n'
    f'versions={bid}\n')

# manifest.conf：字段顺序与取值按规范
open(os.path.join(ver, 'manifest.conf'), 'w').write(
    'format=1\n'
    f'system_id={sid}\n'
    f'title={title}\n'
    f'boot_id={bid}\n'
    f'kernel_release={rel}\n'
    'device=oneplus,opd2404\n'
    'image=Image\n'
    f'image_size={img_size}\n'
    f'image_sha256={img_sha}\n'
    'dtb=board.dtb\n'
    f'dtb_size={dtb_size}\n'
    f'dtb_sha256={dtb_sha}\n'
    'initrd=none\n'
    f'cmdline={cmdline}\n')
print(f'manifest: image={img_size} B, dtb={dtb_size} B, kernel_release={rel}')
print('cmdline:', cmdline)
PY

# 配置文件大小上限 8192 字节
while read -r f; do
  s=$(stat -c%s "$f")
  [ "$s" -le 8192 ] || red "$f 有 $s 字节，超过规范上限 8192"
done < <(find "$TREE" -name '*.conf')

# ---------------------------------------------------------------------------
# 4) 打成 ext4 镜像（尺寸必须与分区表里的 ARMADA_BOOT 完全一致）
# ---------------------------------------------------------------------------
say "生成 ARMADA_BOOT.img"
command -v mkfs.ext4 >/dev/null || red "缺 mke2fs（e2fsprogs）"
IMG="$OUT/ARMADA_BOOT.img"
truncate -s "$ARMADA_BOOT_BYTES" "$IMG"
mkfs.ext4 -q -F -L "$ARMADA_BOOT_FS_LABEL" -m 0 -b 4096 -O ^has_journal -d "$TREE" "$IMG"
e2fsck -fn "$IMG" >/dev/null || red "e2fsck 校验失败，镜像不自洽"

python3 - "$IMG" "$ARMADA_BOOT_BYTES" "$KSHIM_MAX_PAYLOAD_MIB" <<'PY'
import os, sys
img, want, payload_max = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]) << 20
got = os.path.getsize(img)
if got != want:
    sys.exit(f'镜像 {got} 字节，分区是 {want} 字节，必须一模一样')
base = os.path.join('out/kernel/Image'), os.path.join('out/kernel/sm8650-oneplus-caihong.dtb')
total = sum(os.path.getsize(p) for p in base)
if total > payload_max:
    sys.exit(f'载荷合计 {total} 字节，超过 {payload_max}')
print(f'ARMADA_BOOT.img: {got} 字节（与分区一致），载荷合计 {total} 字节')
PY

# 抽查镜像里的实际目录（避免 -d 静默丢文件）
debugfs -R "ls -l /kshim/systems/$KSHIM_SYSTEM_ID/versions/$KSHIM_BOOT_ID" "$IMG" 2>/dev/null \
  | grep -q Image || red "镜像里找不到 Image，mkfs -d 没把载荷写进去"

# ---------------------------------------------------------------------------
# 5) 可选：打带菜单的 boot.img（实验，需要 caihong 设备适配）
# ---------------------------------------------------------------------------
if [ "$KSHIM_WITH_BOOT" = "1" ]; then
  say "构建 kShimC 运行体与 boot.img（实验）"
  [ -f "$KSHIM_STOCK_BOOT_ZIP" ] || red "缺 $KSHIM_STOCK_BOOT_ZIP（把 boot.img 压成 zip 传到 stock/）"

  WORK="$RUNNER_TEMP/kshim-src"
  rm -rf "$WORK"
  git clone --quiet --depth 1 --branch "$KSHIM_REF" "$KSHIM_REPO" "$WORK"
  echo "$KSHIM_REPO @ $KSHIM_REF -> $(git -C "$WORK" rev-parse --short HEAD)" | tee "$OUT/kshim-source.txt"

  rm -rf "$RUNNER_TEMP/stock"
  mkdir -p "$RUNNER_TEMP/stock"
  unzip -oq "$KSHIM_STOCK_BOOT_ZIP" -d "$RUNNER_TEMP/stock"
  STOCK=$(find "$RUNNER_TEMP/stock" -maxdepth 2 -name 'boot*.img' | head -1)
  [ -n "$STOCK" ] || red "zip 里没有 boot*.img"
  cp "$STOCK" "$OUT/stock-boot.img"
  # 后面传给打包器的是这个副本，别让截断改在原始下载文件上而传了没截的那份
  STOCK="$OUT/stock-boot.img"

  python3 - "$STOCK" <<'PY'
import sys
h = open(sys.argv[1], 'rb').read(1664)
if h[:8] != b'ANDROID!':
    sys.exit('原厂 boot.img magic 不是 ANDROID!')
hv = int.from_bytes(h[40:44], 'little')
ram = int.from_bytes(h[12:16], 'little')
if hv != 4:
    sys.exit(f'原厂 boot header v{hv}，kShimC 只接受 v4')
if ram != 0:
    sys.exit(f'ramdisk_count={ram}，kShimC 要求空 ramdisk')
print('原厂 boot.img: v4、空 ramdisk，可用于打补丁')
PY

  # 原厂 boot.img 是整分区 dd 出来的（201,326,592 字节，尾部全是填充），
  # 而打包器会沿用输入容器的长度：直接喂它，输出的 boot.img 就和分区一样大（192 MiB），
  # boot_a 装不下。按 v4 头部算出真实长度，截断成「最小容器」再交给打包器。
  python3 - "$STOCK" <<'PY'
import os, sys
p = sys.argv[1]
with open(p, 'rb') as f:
    h = f.read(4096)
page = 4096
ks = int.from_bytes(h[8:12], 'little')
rs = int.from_bytes(h[12:16], 'little')
hs = int.from_bytes(h[20:24], 'little')
need = page + ((ks + page - 1) // page) * page + ((rs + page - 1) // page) * page
real = os.path.getsize(p)
print(f'stock boot.img: {real} 字节，按头部真实长度 {need} 字节'
      f'（header_size={hs}, kernel={ks}, ramdisk={rs}）')
if need > real:
    sys.exit('头部声明的长度比文件还大，原厂镜像本身就不完整')
if need < page + ks:
    sys.exit(f'算出来的长度 {need} 比内核本身还小，头部解析错了')
with open(p, 'r+b') as f:
    f.truncate(need)
print(f'已截断为 {os.path.getsize(p)} 字节')
PY

  # 工具链镜像 id 要覆盖到 kShimC 源码树里的 inputs/toolchain.json，
  # 不是本仓的路径——上游把镜像 id 钉在它自己的仓库根下。
  TOOLCHAIN_JSON="$WORK/inputs/toolchain.json"
  [ -f "$TOOLCHAIN_JSON" ] || red "kShimC 源码里没有 inputs/toolchain.json（上游布局变了？）"

  if [ -z "$KSHIM_TOOLCHAIN_IMAGE" ]; then
    say "构建工具链镜像"
    docker build -q -t kshim-toolchain:ci \
      --build-arg BASE="$KSHIM_TOOLCHAIN_BASE" -f docker/kshim-toolchain.Dockerfile . >/dev/null
    KSHIM_TOOLCHAIN_IMAGE=$(docker image inspect -f '{{.Id}}' kshim-toolchain:ci)
  fi

  python3 - "$TOOLCHAIN_JSON" "$KSHIM_TOOLCHAIN_IMAGE" <<'PY'
import json, sys
p, image = sys.argv[1], sys.argv[2]
d = json.load(open(p))
d['image_id'] = image
json.dump(d, open(p, 'w'), indent=2)
print('toolchain image_id ->', image)
PY

  REPO_ROOT="$PWD"
  # 先确认容器里真有交叉编译器（只是版本名不对，configure 就会红，看不出原因）
  docker run --rm --network=none "$KSHIM_TOOLCHAIN_IMAGE" bash -lc \
    'aarch64-linux-gnu-gcc -dumpversion; cmake --version | head -1; ninja --version' \
    || echo "::warning::容器里交叉编译器或 ninja 不全"

  if ! ( cd "$WORK" && python3 tools/build_boot_tools.py --mode "$KSHIM_MODE" --out _build/ext4-tools ); then
    # 上游把每个阶段的输出写进各自的 log，失败时吐出来，否则只能看到一句 RuntimeError
    shopt -s nullglob
    for f in "$WORK"/_build/ext4-tools/*.log; do
      echo "::group::$(basename "$f")"
      tail -n 120 "$f"
      echo "::endgroup::"
    done
    shopt -u nullglob
    red "build_boot_tools 失败（上游日志已在上方）"
  fi
  ( cd "$WORK" && python3 tools/build_external_boot.py \
      --boot-tools _build/ext4-tools \
      --stock-boot "$REPO_ROOT/$OUT/stock-boot.img" \
      --out "$REPO_ROOT/$OUT/boot" )
  test -f "$OUT/boot/boot.img" || red "打包器没输出 boot.img"
  cp "$OUT/boot/boot.img" "$OUT/boot_kshim.img"
  head -c 8 "$OUT/boot_kshim.img" | grep -q "ANDROID!" || red "产出的 boot_kshim.img 头不是 ANDROID!"
  SZ=$(stat -c%s "$OUT/boot_kshim.img")
  echo "boot_kshim.img = $SZ 字节" | tee "$OUT/boot-size.txt"
  # boot_a 是 96 MiB 级分区，超过就刷不进去，提前红
  [ "$SZ" -le 100663296 ] || red "boot_kshim.img 有 $SZ 字节，超过 boot_a 参考容量 96 MiB"
else
  echo "跳过 boot.img 构建（KSHIM_WITH_BOOT=0）"
fi

# ---------------------------------------------------------------------------
# 6) 清单与校验和
# ---------------------------------------------------------------------------
say "收尾"
{
  echo "kernel_run: $RID"
  echo "mode: $KSHIM_MODE"
  echo "system_id: $KSHIM_SYSTEM_ID"
  echo "boot_id: $KSHIM_BOOT_ID"
  echo "armada_boot_bytes: $(stat -c%s "$IMG")"
  echo "built_at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  echo "刷入（P2 完成分区后）："
  echo "  fastboot flash ARMADA_BOOT ARMADA_BOOT.img"
  echo "  fastboot flash boot boot_kshim.img      # 仅当存在"
} > "$OUT/BOOT-INFO.txt"
cat "$OUT/BOOT-INFO.txt"
( cd "$OUT" && sha256sum ARMADA_BOOT.img > SHA256SUMS && [ -f boot_kshim.img ] && sha256sum boot_kshim.img >> SHA256SUMS || true )
ls -lh "$OUT"
