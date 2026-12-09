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

REPO_ROOT="$PWD"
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
mkdir -p "$TREE/kshim"
# 菜单的会话设置存在 /boot/kshim/state.env，规格是 2 slot x 4096 B = 8192 B。
# 内容必须是「空状态」，但块必须真实分配：
#   1) mke2fs -d 会把全零文件写成稀疏空洞（实测 Blockcount: 0）；
#   2) shim 的 kshim_ext4_map_span() 遇到 pblock==0（空洞/未写 extent）直接判 FORMAT，
#      菜单就报「配置文件无效」。
# '#' 同时在 slot_is_empty() 的白名单里（'#'、'\n'、CR、空格），所以用 '#' 填充：
# 既真实占块、又被当作空 slot，加载后进 READY，写入立即可用。
head -c 8192 /dev/zero | tr '\0' '#' > "$TREE/kshim/state.env"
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

# state.env 必须「大小 8192 + 两块连续实分配」，否则 shim 会报无效：
# 大小不对 → KSHIM_STORAGE_FORMAT；空洞/不连续 → map_span() 同样 FORMAT。
rm -f "$RUNNER_TEMP/state.chk"
debugfs -R "dump -p /kshim/state.env $RUNNER_TEMP/state.chk" "$IMG" >/dev/null 2>&1 || true
[ "$(stat -c%s "$RUNNER_TEMP/state.chk" 2>/dev/null || echo 0)" = "8192" ] \
  || red "镜像里没有 8 KiB 的 /kshim/state.env，菜单设置无法保存"
BLK=$(debugfs -R "blocks /kshim/state.env" "$IMG" 2>/dev/null | grep -oE '[0-9]+' | head -2 | tr '\n' ' ')
set -- $BLK
if [ $# -lt 2 ] || [ "$(( $2 - $1 ))" != "1" ]; then
  red "state.env 不是「2 块连续实分配」（blocks: ${BLK:-空}），菜单会判无效"
fi
echo "state.env: 8192 字节，物理块 $1/$2 连续"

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

  # ---- caihong 适配补丁（不 fork 上游，逐处带命中断言）------------------------
  # 内容见 scripts/prod/kshim_caihong_patches.py，落多少处以它的输出为准
  # （BOOT-INFO 里记录实测值，不写死组数）。
  say "打 caihong 适配补丁"
  python3 "$REPO_ROOT/scripts/prod/kshim_caihong_patches.py" "$WORK" | tee "$OUT/caihong-patches.txt"
  grep -q "全部补丁已落上" "$OUT/caihong-patches.txt" \
    || red "caihong 适配补丁没全部落上，不要继续打包"

  # ---- 菜单增强补丁（启动模式徽标 / 大字横幅 / 三段计时）----------------------
  # 与上一批分开：改的是 UI 与交互语义，锚点不随设备适配漂移。
  say "打菜单增强补丁"
  python3 "$REPO_ROOT/scripts/prod/kshim_menu_patches.py" "$WORK" | tee -a "$OUT/caihong-patches.txt"
  grep -q "菜单增强补丁已落上" "$OUT/caihong-patches.txt" \
    || red "caihong 菜单增强补丁没全部落上，不要继续打包"

  rm -rf "$RUNNER_TEMP/stock"
  mkdir -p "$RUNNER_TEMP/stock"
  unzip -oq "$KSHIM_STOCK_BOOT_ZIP" -d "$RUNNER_TEMP/stock"
  STOCK=$(find "$RUNNER_TEMP/stock" -maxdepth 2 -name 'boot*.img' | head -1)
  [ -n "$STOCK" ] || red "zip 里没有 boot*.img"
  cp "$STOCK" "$OUT/stock-boot.img"
  # 这份必须保持「整分区 dd」的原始长度：repack_boot_v4 靠末尾 64 字节的 AVB footer
  # 才能重建 boot 的 hash 描述符；截短了会走 "no AVB footer (unspecified layout)" 分支失败。
  # 反过来说，产出长度必然等于分区长度，正好整段刷进 boot_a。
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
if any(h[44:1580]):
    sys.exit('原厂 boot 头的 cmdline 字段非空，诊断槽补丁的假设不再成立')
print('原厂 boot.img: v4、空 ramdisk、空 cmdline，可用于打补丁')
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

  # 中文默认必须真的落进 kShimC 编译用的 .config：build_boot_tools.py 把
  # boot/kshim-ext4.config 原样 copy 成 _build/ext4-tools/kshim/.config。
  # 只改源码里的 config 而构建走另份文件，是这类项目最常见的哑火方式。
  CfgFile="$WORK/_build/ext4-tools/kshim/.config"
  grep -qx 'CONFIG_KSHIM_MENU_CHINESE=y' "$CfgFile" \
    || red "kShimC 的 .config 里没有 CONFIG_KSHIM_MENU_CHINESE=y，中文默认没生效"
  grep -qx 'CONFIG_KSHIM_MENU_LANGUAGE_SWITCH=y' "$CfgFile" \
    || red "语言切换被关掉了，菜单里就没有语言页"
  echo ".config 已确认：CHINESE=y、LANGUAGE_SWITCH=y"

  if ! ( cd "$WORK" && python3 tools/build_external_boot.py \
      --boot-tools _build/ext4-tools \
      --stock-boot "$REPO_ROOT/$OUT/stock-boot.img" \
      --out "$REPO_ROOT/$OUT/boot" ); then
    shopt -s nullglob
    for f in "$REPO_ROOT/$OUT/boot"/*.log; do
      echo "::group::$(basename "$f")"
      tail -n 120 "$f"
      echo "::endgroup::"
    done
    shopt -u nullglob
    red "打包器失败（packer.log / repack.log 已在上方）"
  fi
  test -f "$OUT/boot/boot.img" || red "打包器没输出 boot.img"
  cp "$OUT/boot/boot.img" "$OUT/boot_kshim.img"
  head -c 8 "$OUT/boot_kshim.img" | grep -q "ANDROID!" || red "产出的 boot_kshim.img 头不是 ANDROID!"

  # 关键回归守卫：cmdline 字段必须是空的（原厂行为）。
  # 非空就说明诊断槽又被塞回去了，设备上会再次截断 touch_panel0= 导致无触摸。
  python3 - "$OUT/boot_kshim.img" <<'PY'
import sys
h = open(sys.argv[1], 'rb').read(1664)
if any(h[44:1580]):
    sys.exit('boot_kshim.img 的 cmdline 字段非空：诊断槽没关掉，设备上会再次无触摸')
print('boot_kshim.img cmdline 字段为空：与原厂一致，ABL 拼接不会截断')
PY

  SZ=$(stat -c%s "$OUT/boot_kshim.img")
  echo "boot_kshim.img = $SZ 字节" | tee "$OUT/boot-size.txt"
  # 打包器强制 final_len == 输入容器长度，所以这里只验「一致」
  STOCK_SZ=$(stat -c%s "$OUT/stock-boot.img")
  [ "$SZ" = "$STOCK_SZ" ] || red "boot_kshim.img 是 $SZ 字节，输入容器是 $STOCK_SZ 字节，AVB 重封没生效"
  echo "boot_kshim.img 等于 boot_a 分区长度 $STOCK_SZ 字节，可整段 fastboot flash boot"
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
  echo "state_env: /kshim/state.env 8192 字节，'#' 填充（实分配、被判空状态）"
  echo "diag_slots: disabled（保留原厂 cmdline）"
  echo "menu_language: zh-CN 默认（菜单内可切 English）"
  echo "caihong_patches: $(grep -o '（[0-9]* 处）' "$OUT/caihong-patches.txt" 2>/dev/null | tr -d '（）' || echo 未构建)"
  echo "menu_patches: 启动模式徽标 + 大字横幅 + 三段计时（A 设定值 / B 120s / C 1s）"
  echo "built_at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  echo "刷入（P2 完成分区后）："
  echo "  fastboot flash ARMADA_BOOT ARMADA_BOOT.img"
  echo "  fastboot flash boot boot_kshim.img      # 需先禁用 vbmeta 校验，否则锁回 bootloader"
} > "$OUT/BOOT-INFO.txt"
cat "$OUT/BOOT-INFO.txt"
( cd "$OUT" && sha256sum ARMADA_BOOT.img > SHA256SUMS && [ -f boot_kshim.img ] && sha256sum boot_kshim.img >> SHA256SUMS || true )
ls -lh "$OUT"
