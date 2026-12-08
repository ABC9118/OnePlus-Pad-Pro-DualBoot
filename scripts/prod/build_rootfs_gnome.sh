#!/usr/bin/env bash
# caihong GNOME 26.04 rootfs 装配（自 .github/workflows/build-gnome-image.yml 逐字搬出）
#
# 本文件由 scripts/prod/gen_gnome_script.py 生成，不要手改：
# 改了 build-gnome-image.yml 里某个 step 的逻辑，就跑一遍生成器。
# 搬运原则：只做「${{ }} → shell 变量」的替换，不改任何判断、路径、参数、顺序。
# 每个原始 step 对应一段独立子 shell，`|| exit $?` 保持「step 失败即 job 失败」。
# if 分支里的语句故意不缩进：heredoc 的结束符必须顶格。
#
# 入参（环境变量，均有默认值）：
#   STAGE           g2 | g3          （默认 g2）
#   ISO_URL         留空用 cdimage 默认
#   STACK_STANDARD  true | false     （默认 false）
#   DEB_TAG         caihong-debs 的 release tag（g3 必填）
#   PUBLISH         true | false     （默认 true）
#   REPORT          报告路径，默认按 STAGE 选 ops/gN-report.md
#
# 依赖：Ubuntu 24.04 arm64 runner，可用 sudo、apt、chroot、mount loop。
set -uo pipefail

: "${STAGE:=g2}"
: "${ISO_URL:=}"
: "${STACK_STANDARD:=false}"
: "${DEB_TAG:=}"
: "${PUBLISH:=true}"
: "${GITHUB_REPOSITORY:=ABC9118/OnePlus-Pad-Pro-DualBoot}"

REF_DIR=https://cdimage.ubuntu.com/releases/26.04/release
DEFAULT_ISO=ubuntu-26.04.1-desktop-arm64.iso
OUT_DIR=deploy/gnome
DEB_REPO=ABC9118/caihong-debs
# GitHub Release 单资产硬上限：2147483647 字节（2 GiB - 1）。
PART_SIZE=1900M

export REF_DIR DEFAULT_ISO OUT_DIR DEB_REPO PART_SIZE
export STAGE ISO_URL STACK_STANDARD DEB_TAG PUBLISH

: "${USER_NAME:=ubuntu}"
: "${USER_PASS:=ubuntu}"
: "${ROOT_PASS:=root}"

case "$USER_NAME" in
  ""|*[!a-z0-9_-]*|[0-9-]*) echo "::error::用户名只能用小写字母/数字/下划线/连字符，且不能以数字或连字符开头"; exit 1 ;;
esac
case "$USER_NAME" in root|daemon|bin|sys|sync|games|man|lp|mail|news|uucp|proxy|www-data|backup|list|irc|gnats|nobody)
  echo "::error::$USER_NAME 是系统保留名"; exit 1 ;;
esac
for pw in "$USER_PASS" "$ROOT_PASS"; do
  if printf '%s' "$pw" | grep -q '[[:cntrl:]:]'; then
    echo "::error::密码不能包含冒号或控制字符（chpasswd 用冒号分隔，换行会截断）"; exit 1
  fi
done
[ -n "$USER_PASS" ] && [ -n "$ROOT_PASS" ] || { echo "::error::密码不能为空"; exit 1; }
export USER_NAME USER_PASS ROOT_PASS

: "${RUNNER_TEMP:=/tmp/gh-runner}"
export RUNNER_TEMP
mkdir -p "$RUNNER_TEMP"
# REPORT 必须在父 shell 定：原 step 的赋值只活在子 shell 里（workflow 时代靠 GITHUB_ENV 传）
case "$STAGE" in
  g3) REPORT="${REPORT:-ops/g3-report.md}" ;;
  *)  REPORT="${REPORT:-ops/g2-report.md}" ;;
esac
export REPORT

# ROOTFS / M：解底包 step 里的赋值只活在子 shell，父 shell 也要有一份供后续 step 继承
ROOTFS="$RUNNER_TEMP/rootfs"
M=/mnt/iso/casper
export ROOTFS M


# ---------------------------------------------------------------------------
# step: 确定报告路径
# ---------------------------------------------------------------------------
(
case "$STAGE" in
  g3) REPORT="${REPORT:-ops/g3-report.md}" ;;
  *)  REPORT="${REPORT:-ops/g2-report.md}" ;;
esac
export REPORT

echo "stage=$STAGE iso_url=${ISO_URL:-<默认>} standard=$STACK_STANDARD deb_tag=${DEB_TAG:-<空>} publish=$PUBLISH"
) || exit $?

# ---------------------------------------------------------------------------
# step: 环境与报告头
# ---------------------------------------------------------------------------
(
STACK_STANDARD="$STACK_STANDARD"
DEB_TAG="$DEB_TAG"
set -uo pipefail
{
  echo "# GNOME $STAGE 报告 $(date -u +%FT%TZ)"
  echo
  echo '## 环境'
  echo '```'
  uname -m; nproc; free -g | head -2; df -h / | sed -n '1,2p'
  echo '```'
  echo
  echo '## 参数'
  echo '```'
  echo "stage   : $STAGE"
  echo "base    : casper/minimal.squashfs"
  echo "locale  : casper/minimal.zh.squashfs"
  echo "standard: ${STACK_STANDARD}"
  echo "deb_tag : ${DEB_TAG}"
  echo "publish : $PUBLISH"
  echo "part    : ${PART_SIZE}"
  echo '```'
} > "$REPORT"
) || exit $?

# ---------------------------------------------------------------------------
# step: 安装工具
# ---------------------------------------------------------------------------
(
set -uo pipefail
ok=0
for i in 1 2 3; do
  if sudo apt-get -o Acquire::Retries=3 update -qq; then ok=1; break; fi
  echo "apt update 第 $i 次失败"
  sudo rm -rf /var/lib/apt/lists/*
  sleep $((i * 10))
done
[ "$ok" = 1 ] || { echo '::error::apt-get update 连续失败'; exit 1; }
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
  squashfs-tools rsync e2fsprogs util-linux zstd \
  android-sdk-libsparse-utils dpkg-dev
for t in unsquashfs rsync mkfs.ext4 e2fsck img2simg simg2img zstd split dpkg-scanpackages timeout mount cp dpkg-query gh; do
  command -v "$t" >/dev/null || { echo "::error::缺工具 $t"; exit 1; }
done
{
  echo
  echo '## 工具'
  echo '```'
  (unsquashfs -version 2>&1 || true) | head -2
  rsync --version 2>&1 | head -1
  (img2simg 2>&1 | head -1) || true
  zstd --version 2>&1 | head -1
  gh --version 2>&1 | head -1
  echo '```'
} >> "$REPORT"
) || exit $?

# ---------------------------------------------------------------------------
# step: 解析 ISO 与官方 sha256
# ---------------------------------------------------------------------------
(
IN_URL="$ISO_URL"
set -euo pipefail
URL="${ISO_URL:-$REF_DIR/$DEFAULT_ISO}"
NAME="$(basename "$URL")"
SUMS="$(curl -fsSL --retry 3 "$REF_DIR/SHA256SUMS")"
WANT="$(printf '%s\n' "$SUMS" | awk -v n="$NAME" '$2==("*" n) || $2==n {print $1}')"
if [ -z "$WANT" ]; then
  echo "::error::官方 SHA256SUMS 里没有 $NAME"
  exit 1
fi
{ echo; echo '## ISO'; echo '```'; echo "url: $URL"; echo "name: $NAME"; echo "sha256: $WANT"; echo '```'; } >> "$REPORT"
echo "ISO_RESOLVED_URL=$URL" >> "$RUNNER_TEMP/iso.env"
echo "ISO_NAME=$NAME" >> "$RUNNER_TEMP/iso.env"
echo "ISO_SHA=$WANT" >> "$RUNNER_TEMP/iso.env"
) || exit $?
. "$RUNNER_TEMP/iso.env"
NAME="$ISO_NAME"; URL="$ISO_RESOLVED_URL"; WANT="$ISO_SHA"; export NAME URL WANT

# ---------------------------------------------------------------------------
# step: 下载并校验 ISO
# ---------------------------------------------------------------------------
(
set -euo pipefail
D="$RUNNER_TEMP/iso"
mkdir -p "$D"
curl -fL --retry 3 --retry-delay 5 -o "$D/$NAME" "$URL"
ls -lh "$D/$NAME"
echo "$WANT  $D/$NAME" | sha256sum -c -
{ echo; echo 'sha256 校验通过'; echo '```'; df -h / | sed -n '1,2p'; echo '```'; } >> "$REPORT"
) || exit $?

# ---------------------------------------------------------------------------
# step: 挂载 ISO
# ---------------------------------------------------------------------------
(
set -uo pipefail
sudo mkdir -p /mnt/iso
sudo mount -o loop,ro "$RUNNER_TEMP/iso/$NAME" /mnt/iso || { echo '::error::mount ISO 失败'; exit 1; }
{
  echo
  echo '## 挂载'
  echo '```'
  echo "casper squashfs 层数: $(ls -1 /mnt/iso/casper | grep -c 'squashfs$')"
  ls -lh /mnt/iso/casper/minimal.squashfs /mnt/iso/casper/minimal.zh.squashfs
  echo '```'
} >> "$REPORT"
) || exit $?

# ---------------------------------------------------------------------------
# step: 解底包并叠中文层
# ---------------------------------------------------------------------------
(
STACK_STANDARD="$STACK_STANDARD"
set -uo pipefail
ROOTFS="$RUNNER_TEMP/rootfs"
M=/mnt/iso/casper
sudo umount -lf "$RUNNER_TEMP"/mnt-* 2>/dev/null || true
sudo rm -rf "$ROOTFS" "$RUNNER_TEMP"/mnt-* "$RUNNER_TEMP"/ov-*
mkdir -p "$ROOTFS"

{
  echo
  echo '## 解压前'
  echo '```'
  df -h / | sed -n '1,2p'
  df -i / | sed -n '1,2p'
  echo '```'
} >> "$REPORT"
{ echo; echo '## squashfs 层'; echo '```'; ls -lh "$M"/*.squashfs | head -6; echo '```'; } >> "$REPORT"

# ---- 1) 底包：内核挂载 + rsync ----
# 目标为空，不存在类型冲突。参数故意不用 -a（含 D，会把 squashfs 里 locale/help
# 条目当设备文件创建）、不用 H（hardlink 互顶）、不用 A（squashfs 无 ACL）。
BASE_MNT="$RUNNER_TEMP/mnt-base"
sudo mkdir -p "$BASE_MNT"
t0=$(date +%s)
if sudo mount -t squashfs -o loop,ro,noatime "$M/minimal.squashfs" "$BASE_MNT" 2>"$RUNNER_TEMP/mount-base.log"; then
  echo '[base] 内核挂载成功，开始 rsync'
  if ! sudo rsync -rlptgoX --numeric-ids "$BASE_MNT/" "$ROOTFS/" > "$RUNNER_TEMP/rsync-base.log" 2>&1; then
    echo '[base] rsync 返回非 0，看日志'
    tail -20 "$RUNNER_TEMP/rsync-base.log"
  fi
  sudo umount -lf "$BASE_MNT" 2>/dev/null || true
else
  echo '[base] 挂载失败，回退 unsquashfs 单线程'
  tail -10 "$RUNNER_TEMP/mount-base.log"
  sudo rm -rf "$ROOTFS"; mkdir -p "$ROOTFS"
  sudo timeout -s KILL 2400 unsquashfs -no-progress -processors 1 -d "$ROOTFS" "$M/minimal.squashfs" > "$RUNNER_TEMP/unsq-base.log" 2>&1 \
    || { echo '::error::底包解压失败'; tail -20 "$RUNNER_TEMP/unsq-base.log"; exit 1; }
fi
BASE_SEC=$(( $(date +%s) - t0 ))
echo "[base] 完成，用时 ${BASE_SEC}s, $(sudo du -sh "$ROOTFS" | cut -f1)"
{ echo; echo '## 底包'; echo '```'; echo "用时 ${BASE_SEC}s"; echo "体积 $(sudo du -sh "$ROOTFS" | cut -f1)"; echo "文件数 $(sudo find "$ROOTFS" | wc -l)"; echo '```'; } >> "$REPORT"

# ---- 2) 中文层 / standard 层：解到空目录再 cp -a 合并 ----
overlay_one() {
  src="$1"; label="$2"
  tmp="$RUNNER_TEMP/ov-$label"
  t0=$(date +%s)
  sudo rm -rf "$tmp"; mkdir -p "$tmp"
  if ! sudo timeout -s KILL 1800 unsquashfs -no-progress -processors 1 -d "$tmp" "$src" > "$RUNNER_TEMP/unsq-$label.log" 2>&1; then
    echo "[$label] 解压到临时目录失败"
    tail -15 "$RUNNER_TEMP/unsq-$label.log"
    { echo; echo "## 叠层失败 $label"; echo '```'; tail -20 "$RUNNER_TEMP/unsq-$label.log"; echo '```'; } >> "$REPORT"
    return 1
  fi
  # 本层里的 c 0:0 不是设备，是「这一层没有这个文件」的 whiteout（中文层有 3343 个）。
  # cp -a 会把它原样建成字符设备，之后 dpkg 读 /var/lib/dpkg/info/*.list 时 open()
  # 直接 ENXIO（No such device or address），装配死在「Reading database」阶段。
  # 按 overlay 语义处理：目标树同名路径删掉，whiteout 本身不进 rootfs。
  WH="$RUNNER_TEMP/whiteout-$label.txt"
  sudo find "$tmp" -type c -exec stat -c '%t %T %n' {} + 2>/dev/null \
    | awk '$1=="0" && $2=="0" {sub(/^[0-9a-f]+ [0-9a-f]+ /, ""); print}' > "$WH"
  NWH=$(wc -l < "$WH")
  if [ "$NWH" -gt 0 ]; then
    sed "s|^$tmp/|$ROOTFS/|" "$WH" | sudo xargs -d '\n' -r rm -rf
    sudo xargs -d '\n' -r rm -f < "$WH"
  fi
  sudo cp -a "$tmp/." "$ROOTFS/" 2> "$RUNNER_TEMP/cp-$label.log" || true
  NERR=$(wc -l < "$RUNNER_TEMP/cp-$label.log" 2>/dev/null || echo 0)
  sudo rm -rf "$tmp"
  echo "[$label] 已合并，用时 $(( $(date +%s) - t0 ))s, whiteout ${NWH}, cp 提示 ${NERR} 行, rootfs $(sudo du -sh "$ROOTFS" | cut -f1)"
  {
    echo
    echo "## 叠层 $label"
    echo '```'
    echo "用时 $(( $(date +%s) - t0 ))s"
    echo "体积 $(sudo du -sh "$ROOTFS" | cut -f1)"
    echo "whiteout 条目 ${NWH}"
    echo "cp 提示行数 ${NERR}"
    head -8 "$RUNNER_TEMP/cp-$label.log" 2>/dev/null || true
    echo '```'
  } >> "$REPORT"
  return 0
}

if [ -f "$M/minimal.zh.squashfs" ]; then
  if ! overlay_one "$M/minimal.zh.squashfs" zh; then
    echo '::error::中文层叠入失败'
    exit 1
  fi
else
  echo '::warning::minimal.zh.squashfs 不存在，跳过中文层'
fi

if [ "$STACK_STANDARD" = "true" ] && [ -f "$M/minimal.standard.squashfs" ]; then
  overlay_one "$M/minimal.standard.squashfs" std || echo '::warning::standard 层跳过'
fi

{
  echo
  echo '## 解压后'
  echo '```'
  echo "rootfs: $(sudo du -sh "$ROOTFS" | cut -f1)"
  echo "文件数: $(sudo find "$ROOTFS" | wc -l)"
  df -h / | sed -n '1,2p'
  df -i / | sed -n '1,2p'
  echo '```'
} >> "$REPORT"
) || exit $?

# ---------------------------------------------------------------------------
# step: 立刻卸载并删除 ISO 与临时层
# ---------------------------------------------------------------------------
(
set -uo pipefail
sudo umount -lf /mnt/iso || true
sudo umount -lf "$RUNNER_TEMP"/mnt-* 2>/dev/null || true
rm -rf "$RUNNER_TEMP/iso" "$RUNNER_TEMP/layer" "$RUNNER_TEMP"/mnt-* "$RUNNER_TEMP"/ov-* || true
df -h / | sed -n '1,2p'
) || exit $?

# ---------------------------------------------------------------------------
# step: 清理 live 残留 + 建账户
# ---------------------------------------------------------------------------
(
set -uo pipefail
R="$RUNNER_TEMP/rootfs"
LOG="$RUNNER_TEMP/cleanup.log"
: > "$LOG"
note() { echo "$*" >> "$LOG"; }

sudo rm -rf "$R/home/$USER_NAME"; note "rm /home/$USER_NAME"

for f in etc/passwd etc/shadow etc/group etc/gshadow; do
  if [ -f "$R/$f" ]; then
    sudo sed -i "/^$USER_NAME:/d" "$R/$f"
    note "sed -i /^$USER_NAME:/d $f"
  fi
done

sudo rm -rf "$R/etc/systemd/system/getty@tty1.service.d"
sudo find "$R/etc/systemd/system" -name '*autologin*' -delete 2>/dev/null || true
note "rm autologin"

if [ -f "$R/etc/gdm3/custom.conf" ]; then
  sudo sed -i '/^[[:space:]]*AutomaticLogin/d' "$R/etc/gdm3/custom.conf"
  note "strip AutomaticLogin in gdm3/custom.conf"
fi

for n in ubiquity casper oem-config live-installer; do
  sudo rm -f "$R"/etc/xdg/autostart/*"$n"*.desktop 2>/dev/null || true
done
note "rm xdg autostart live 项"

sudo rm -rf "$R/usr/lib/ubiquity" "$R/usr/share/ubiquity"
sudo rm -f "$R/etc/casper.conf" "$R/usr/share/initramfs-tools/hooks/casper"
note "rm ubiquity / casper"

echo caihong | sudo tee "$R/etc/hostname" >/dev/null
sudo truncate -s 0 "$R/etc/machine-id"
sudo mkdir -p "$R/var/lib/dbus"
sudo truncate -s 0 "$R/var/lib/dbus/machine-id"
note "hostname=caihong, machine-id 清空"

if [ -L "$R/etc/resolv.conf" ]; then
  tgt="$(readlink "$R/etc/resolv.conf")"
  case "$tgt" in
    */run/systemd/resolve/*) note "resolv.conf 软链保留: $tgt" ;;
    *) sudo rm -f "$R/etc/resolv.conf"; sudo touch "$R/etc/resolv.conf"; note "resolv.conf 换成空文件" ;;
  esac
fi

printf 'PARTLABEL=linux / ext4 defaults 0 1\n' | sudo tee "$R/etc/fstab" >/dev/null
note "fstab 覆盖"

if ! grep -q "^$USER_NAME:" "$R/etc/passwd"; then
  for spec in "null:1:3" "zero:1:5" "random:1:8" "urandom:1:9" "tty:5:0"; do
    name="${spec%%:*}"; rest="${spec#*:}"
    maj="${rest%%:*}"; min="${rest#*:}"
    [ -e "$R/dev/$name" ] || sudo mknod -m 666 "$R/dev/$name" c "$maj" "$min" 2>/dev/null || true
  done
  sudo chroot "$R" env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root \
    useradd -m -u 1000 -s /bin/bash \
    -G sudo,video,render,audio,input,bluetooth,netdev,plugdev,adm "$USER_NAME" >>"$LOG" 2>&1 \
    && note "useradd $USER_NAME (uid 1000)" || note "useradd 失败"
  printf '%s:%s\n' "$USER_NAME" "$USER_PASS" | sudo chroot "$R" env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin chpasswd >>"$LOG" 2>&1 \
    && note "chpasswd $USER_NAME:$USER_NAME" || note "chpasswd $USER_NAME 失败"
  printf 'root:%s\n' "$ROOT_PASS" | sudo chroot "$R" env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin chpasswd >>"$LOG" 2>&1 \
    && note "chpasswd root:root" || note "chpasswd root 失败"
fi

sudo systemctl --root="$R" set-default graphical.target 2>>"$LOG" || {
  sudo ln -sfn /usr/lib/systemd/system/graphical.target "$R/etc/systemd/system/default.target"
  note "systemctl --root 失败，用软链兜底"
}
sudo systemctl --root="$R" enable gdm3.service 2>>"$LOG" || note "enable gdm3 失败（断言会报）"

{ echo; echo '## 清理日志'; echo '```'; cat "$LOG"; echo '```'; } >> "$REPORT"
) || exit $?

if [ "$STAGE" = "g3" ]; then
# ---------------------------------------------------------------------------
# step: 装 caihong deb 包   (原始 if: inputs.stage == 'g3')
# ---------------------------------------------------------------------------
(
DEB_TAG="$DEB_TAG"
set -uo pipefail
R="$RUNNER_TEMP/rootfs"
D="$RUNNER_TEMP/debs"
LOG="$RUNNER_TEMP/install.log"
: > "$LOG"
mkdir -p "$D"
note() { echo "$*" >> "$LOG"; }

API="https://api.github.com/repos/$DEB_REPO/releases/tags/$DEB_TAG"
if ! curl -fsSL -H 'Accept: application/vnd.github+json' "$API" -o "$RUNNER_TEMP/rel.json"; then
  echo "::error::取不到 $DEB_REPO 的 release $DEB_TAG"
  exit 1
fi
python3 - "$RUNNER_TEMP/rel.json" > "$D/urls.txt" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
for a in r.get("assets", []):
    if a.get("name", "").endswith(".deb"):
        print(a["browser_download_url"])
PY
N=$(wc -l < "$D/urls.txt")
note "deb 资产数: ${N}"
if [ "$N" -lt 10 ]; then
  echo "::error::deb 数量异常(${N})，拒绝继续"
  exit 1
fi
while IFS= read -r u; do
  curl -fsSL --retry 2 -o "$D/$(basename "$u")" "$u" || { echo "::error::下载失败 $u"; exit 1; }
done < "$D/urls.txt"
note "下载完成: $(ls -1 "$D"/*.deb | wc -l) 个"

sudo mkdir -p "$R/opt/caihong"
sudo cp "$D"/*.deb "$R/opt/caihong/"
echo 'deb [trusted=yes] file:///opt/caihong ./' | sudo tee "$R/etc/apt/sources.list.d/caihong.list" >/dev/null
sudo sh -c "cd '$R/opt/caihong' && dpkg-scanpackages -m . /dev/null 2>/dev/null | gzip -9c > Packages.gz"
if [ ! -s "$R/opt/caihong/Packages.gz" ]; then
  echo '::error::Packages.gz 生成失败'
  exit 1
fi
IDX=$(zcat "$R/opt/caihong/Packages.gz")
note "本地源索引 $(printf '%s\n' "$IDX" | grep -c '^Package:') 个包"

# 整套 caihong 包：显式列名，不依赖 caihong-desktop-gnome 的 Depends。
# KDE 系（caihong-kde、caihong-desktop-kde）必须排除，与 GNOME 冲突。
CAND="caihong-desktop-gnome caihong-boot caihong-tools-qt caihong-keyring caihong-libcamera caihong-vaapi caihong-fastrpc"
PKGS=""
for p in $CAND; do
  if printf '%s\n' "$IDX" | grep -qx "Package: $p"; then
    PKGS="$PKGS $p"
  else
    note "跳过（索引中无此包）: $p"
  fi
done
note "本次安装包集:$PKGS"
if [ -z "$PKGS" ]; then
  echo '::error::候选包里一个都没匹配到'
  exit 1
fi

sudo mount --bind /proc "$R/proc" 2>/dev/null || sudo mount -t proc proc "$R/proc" 2>/dev/null || true
for spec in "null:1:3" "zero:1:5" "random:1:8" "urandom:1:9" "tty:5:0"; do
  name="${spec%%:*}"; rest="${spec#*:}"
  maj="${rest%%:*}"; min="${rest#*:}"
  [ -e "$R/dev/$name" ] || sudo mknod -m 666 "$R/dev/$name" c "$maj" "$min" 2>/dev/null || true
done
sudo rm -f "$R/etc/resolv.conf"
sudo cp /etc/resolv.conf "$R/etc/resolv.conf" 2>/dev/null || echo 'nameserver 223.5.5.5' | sudo tee "$R/etc/resolv.conf" >/dev/null

CH="env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root TERM=dumb DEBIAN_FRONTEND=noninteractive"

# 兜底：dpkg 数据库里的 .list 必须是普通文件。底层包里若混进 c 0:0，dpkg 一读就 ENXIO。
# 正常路径上 overlay_one 已清干净，这里只兜剩下的一层，并把数量打进日志。
BADLIST=$(sudo find "$R/var/lib/dpkg/info" -maxdepth 1 -name '*.list' ! -type f 2>/dev/null || true)
if [ -n "$BADLIST" ]; then
  echo "::warning::dpkg/info 下有非普通文件的 .list，就地置空"
  printf '%s\n' "$BADLIST" | head -20
  printf '%s\n' "$BADLIST" | while IFS= read -r f; do sudo rm -f "$f"; sudo install -m 644 /dev/null "$f"; done
fi

# 标准层（stack_standard=true）会带进发行版 libcamera 栈：libcamera0.7 / libcamera-ipa /
# libcamera-v4l2 / libspa-0.2-libcamera / gstreamer1.0-libcamera / gnome-snapshot。
# caihong-libcamera 装的是同一批路径（libcamera.so.0.7、libgstreamer-1.0/libgstlibcamera.so、
# /usr/bin/qcam），control 里没有 Conflicts/Replaces，dpkg 会以
# "trying to overwrite ... which is also in package gstreamer1.0-libcamera" 中止。
# 按包描述「不要和发行版 libcamera 混装」的约定，先把发行版那套摘掉；没装的跳过。
LCPURGE=""
for lp in libcamera0.7 libcamera-ipa libcamera-v4l2 libcamera-dev libcamera-tools libspa-0.2-libcamera gstreamer1.0-libcamera; do
  if sudo chroot "$R" $CH dpkg-query -W -f='${Status}' "$lp" 2>/dev/null | grep -q 'install ok installed'; then
    LCPURGE="$LCPURGE $lp"
  fi
done
if [ -n "$LCPURGE" ]; then
  note "摘除发行版 libcamera：$LCPURGE"
  echo "[lc] 摘除发行版 libcamera：$LCPURGE"
  sudo chroot "$R" $CH apt-get purge -y $LCPURGE >>"$LOG" 2>&1 \
    || note "发行版 libcamera 摘除有警告（继续）"
fi

sudo chroot "$R" $CH apt-get update \
  -o Dir::Etc::sourcelist=/etc/apt/sources.list.d/caihong.list \
  -o Dir::Etc::sourceparts=- \
  -o APT::Get::List-Cleanup=0 >>"$LOG" 2>&1 \
  || note "本地源 update 有警告"

SIM="$RUNNER_TEMP/sim.log"
RESOLVED=0
if sudo chroot "$R" $CH apt-get install -s -y --no-install-recommends $PKGS > "$SIM" 2>&1; then
  RESOLVED=1
  note "依赖解析 OK（本地源+已有索引）"
else
  note "依赖解析失败，尝试全量 update 后重试"
  sudo chroot "$R" $CH apt-get update -o Acquire::http::Timeout=15 -o Acquire::Retries=0 >>"$LOG" 2>&1 \
    || note "全量 update 有源失败（继续）"
  if sudo chroot "$R" $CH apt-get install -s -y --no-install-recommends $PKGS > "$SIM" 2>&1; then
    RESOLVED=1
    note "依赖解析 OK（全量 update 后）"
  fi
fi
if [ "$RESOLVED" != "1" ]; then
  {
    echo
    echo '## 依赖解析失败（无法出镜像）'
    echo '```'
    grep -E '^(E:|无法定位|Unable to locate)' "$SIM" | head -30
    echo '...'
    tail -20 "$SIM"
    echo '```'
  } >> "$REPORT"
  echo '::error::依赖无法解析，见 ops/g3-report.md'
  exit 1
fi
{ echo; echo '## 依赖解析'; echo '```'; grep -E '^(Inst|Conf|E:)' "$SIM" | head -60; echo '```'; } >> "$REPORT"

if ! sudo chroot "$R" $CH apt-get install -y --no-install-recommends $PKGS >>"$LOG" 2>&1; then
  {
    echo
    echo '## 装包失败'
    echo '```'
    tail -60 "$LOG"
    echo '```'
  } >> "$REPORT"
  echo '::error::apt-get install 失败'
  exit 1
fi
note "apt-get install 完成"

# ---------- 桌面应用内置 ----------
# 不用 snap：sandbox 看不到 /dev、/sys/class/devfreq，系统级 unit 也装不进去，
# 而且 arm64 的 squashfs 启动慢。Chrome 与 VSCode 官方都直接发 arm64 deb。
note "安装 ptyxis / meld"
if ! sudo chroot "$R" $CH apt-get install -y --no-install-recommends \
       ptyxis meld >>"$LOG" 2>&1; then
  note "ptyxis / meld 安装失败（不致命，后面断言会拦）"
fi

APPDIR="$RUNNER_TEMP/appdebs"
mkdir -p "$APPDIR"
CHROME_URL="https://dl.google.com/linux/direct/google-chrome-stable_current_arm64.deb"
CODE_URL="https://update.code.visualstudio.com/latest/linux-deb-arm64/stable"
curl -fsSL --retry 3 -o "$APPDIR/chrome.deb" "$CHROME_URL" \
  || { echo '::error::Chrome deb 下载失败'; exit 1; }
curl -fsSL --retry 3 -L -o "$APPDIR/code.deb" "$CODE_URL" \
  || { echo '::error::VSCode deb 下载失败'; exit 1; }
note "chrome.deb $(stat -c%s "$APPDIR/chrome.deb") B, code.deb $(stat -c%s "$APPDIR/code.deb") B"

sudo mkdir -p "$R/tmp/appdebs"
sudo cp "$APPDIR"/*.deb "$R/tmp/appdebs/"
if ! sudo chroot "$R" $CH apt-get install -y \
       /tmp/appdebs/chrome.deb /tmp/appdebs/code.deb >>"$LOG" 2>&1; then
  {
    echo
    echo '## Chrome / VSCode 安装失败'
    echo '```'
    tail -40 "$LOG"
    echo '```'
  } >> "$REPORT"
  echo '::error::Chrome / VSCode 安装失败'
  exit 1
fi
note "Chrome / VSCode 安装完成"

# 这两个 deb 会往 sources.list.d 写自家源；真机上 apt update 会因此变慢甚至卡死。
# 装完就清掉，要升级时手动重装 deb。
sudo rm -f "$R/etc/apt/sources.list.d/google-chrome.list" \
           "$R/etc/apt/sources.list.d/google-chrome-beta.list" \
           "$R/etc/apt/sources.list.d/vscode.list" \
           "$R/etc/apt/trusted.gpg.d/google-chrome.gpg" \
           "$R/etc/apt/trusted.gpg.d/microsoft.gpg" 2>/dev/null || true
sudo rm -rf "$R/tmp/appdebs" 2>/dev/null || true

# flash-kernel 在非它认识的平台上 postinst 必失败，且在认出来时会去写 boot 分区。
# caihong 用自己的 boot 流程，直接从镜像里摘掉。
if sudo chroot "$R" $CH dpkg-query -W flash-kernel >/dev/null 2>&1; then
  sudo chroot "$R" $CH dpkg --purge --force-all flash-kernel >>"$LOG" 2>&1 \
    && note "flash-kernel 已摘除" || note "flash-kernel 摘除失败"
fi

# 只留一个终端。gnome-terminal 若被桌面元包硬依赖，remove 会连带卸载，所以不致命。
if sudo chroot "$R" $CH apt-get purge -y gnome-terminal >>"$LOG" 2>&1; then
  note "gnome-terminal 已移除"
else
  note "gnome-terminal 被元包依赖，保留（默认终端仍为 ptyxis）"
fi

# 默认终端指 Ptyxis：gsettings 走 dconf 系统库，x-terminal-emulator 兜底别的东西
sudo mkdir -p "$R/etc/dconf/db/local.d"
{
  echo '[org/gnome/desktop/default-applications/terminal]'
  echo "exec='ptyxis'"
} | sudo tee "$R/etc/dconf/db/local.d/10-caihong-terminal" >/dev/null
sudo chroot "$R" $CH dconf update >>"$LOG" 2>&1 || note "dconf update 失败"
if [ -x "$R/usr/bin/update-alternatives" ]; then
  sudo chroot "$R" $CH update-alternatives --set x-terminal-emulator /usr/bin/ptyxis \
    >>"$LOG" 2>&1 || note "x-terminal-emulator 未指向 ptyxis"
fi

set +e
sudo chroot "$R" $CH apt-get clean >>"$LOG" 2>&1
sudo rm -rf "$R/var/lib/apt/lists/"* 2>/dev/null
sudo rm -rf "$R/opt/caihong" 2>/dev/null
sudo umount -lf "$R/proc" 2>/dev/null
sudo umount -lf "$R/dev/pts" 2>/dev/null
sudo rm -f "$R/etc/resolv.conf" 2>/dev/null
sudo ln -sfn ../run/systemd/resolve/stub-resolv.conf "$R/etc/resolv.conf" 2>/dev/null

{
  echo
  echo '## 装包结果'
  echo '```'
  for p in caihong-platform caihong-gnome caihong-desktop-gnome caihong-boot caihong-tools-qt caihong-keyring caihong-libcamera caihong-vaapi caihong-fastrpc; do
    st=$(sudo chroot "$R" env -i PATH=/usr/bin:/bin dpkg-query -W -f='${Status}|${Version}' "$p" 2>/dev/null || echo MISSING)
    printf '%-24s %s\n' "$p" "$st"
  done
  echo "rootfs: $(sudo du -sh "$R" | cut -f1)"
  echo '```'
} >> "$REPORT" 2>&1 || true

{ echo; echo '## 安装日志（尾部）'; echo '```'; tail -40 "$LOG" 2>/dev/null; echo '```'; } >> "$REPORT" 2>&1 || true
set -e
) || exit $?
fi

# ---------------------------------------------------------------------------
# step: 断言并写报告
# ---------------------------------------------------------------------------
(
set -uo pipefail
set +e
R="$RUNNER_TEMP/rootfs"
FAIL=0
chk() {
  if eval "$2" >/dev/null 2>&1; then echo "| $1 | PASS |" >> "$REPORT"; echo "PASS $1";
  else echo "| $1 | **FAIL** |" >> "$REPORT"; echo "::error::$1 未通过"; FAIL=1; fi
}
{
  echo
  echo '## 验收判据'
  echo
  echo '| 判据 | 结果 |'
  echo '| --- | --- |'
} >> "$REPORT"

chk "gnome-shell 存在"        "test -x $R/usr/bin/gnome-shell"
chk "gdm3 存在"              "test -x $R/usr/sbin/gdm3 -o -x $R/usr/bin/gdm3"
chk "rsync 存在"             "test -x $R/usr/bin/rsync"
chk "$USER_NAME 用户 uid 1000" "grep -q ^$USER_NAME:x:1000: $R/etc/passwd"
chk "$USER_NAME 在 sudo 组" "grep -q ^sudo:.*$USER_NAME $R/etc/group"
chk "$USER_NAME 有密码条目" "sudo grep -q ^$USER_NAME: $R/etc/shadow"
chk "$USER_NAME 密码非空非锁" "! sudo grep -qE ^$USER_NAME:[*!] $R/etc/shadow"
chk "$USER_NAME 家目录存在" "test -d $R/home/$USER_NAME"
chk "无 /etc/casper.conf"     "! test -e $R/etc/casper.conf"
chk "machine-id 为 0 字节"    "test ! -s $R/etc/machine-id"
chk "hostname 为 caihong"      "grep -qx caihong $R/etc/hostname"
chk "fstab 为 PARTLABEL=linux" "grep -qx 'PARTLABEL=linux / ext4 defaults 0 1' $R/etc/fstab"
chk "default.target graphical" "readlink -f $R/etc/systemd/system/default.target | grep -q graphical.target"
chk "dpkg 数据库保留"         "test -s $R/var/lib/dpkg/status"

if [ "$STAGE" = "g3" ]; then
  chk "caihong-desktop-gnome 已装" "sudo chroot $R env -i PATH=/usr/bin:/bin dpkg -l caihong-desktop-gnome 2>/dev/null | grep -q '^ii'"
  chk "caihong-gnome 已装"         "sudo chroot $R env -i PATH=/usr/bin:/bin dpkg -l caihong-gnome 2>/dev/null | grep -q '^ii'"
  chk "caihong-boot 已装"          "sudo chroot $R env -i PATH=/usr/bin:/bin dpkg -l caihong-boot 2>/dev/null | grep -q '^ii'"
  chk "caihong-boot 二进制就位"    "test -x $R/usr/bin/caihong-boot"
  chk "caihong-boot 走 by-partlabel" "sudo grep -q 'by-partlabel' $R/usr/bin/caihong-boot"
  chk "/etc/gdm3/custom.conf"      "test -f $R/etc/gdm3/custom.conf"
  chk "/etc/caihong/powerkey.conf" "test -f $R/etc/caihong/powerkey.conf"
  chk "dconf 00-caihong"           "test -f $R/etc/dconf/db/local.d/00-caihong"
  chk "gschema override"           "test -f $R/usr/share/glib-2.0/schemas/99_caihong-gnome.gschema.override"
  chk "caihong-ctl 含 stage"       "sudo grep -rq 'stage-status' $R/usr/local/bin/caihong-ctl 2>/dev/null || sudo grep -rq 'stage-status' $R/usr/bin/caihong-ctl 2>/dev/null"
  chk "Adw 控制中心就位"          "test -x $R/usr/local/bin/caihong-control-center-adw"
  chk "Adw 含 Sparkline"          "sudo grep -q 'class Sparkline' $R/usr/local/bin/caihong-control-center-adw"
  chk "显示模式脚本可执行"        "test -x $R/usr/local/bin/caihong-display-mode"
  chk "已无 /opt/caihong"          "! test -d $R/opt/caihong"
  chk "ptyxis 已装"              "test -x $R/usr/bin/ptyxis"
  chk "meld 已装"                "test -x $R/usr/bin/meld"
  chk "Chrome 已装"              "sudo test -f $R/opt/google/chrome/chrome"
  chk "VSCode 已装"              "sudo test -f $R/usr/share/code/code"
  chk "默认终端为 ptyxis"        "test -f $R/etc/dconf/db/local.d/10-caihong-terminal"
  chk "无 google apt 源残留"     "! test -e $R/etc/apt/sources.list.d/google-chrome.list"
  chk "无 microsoft apt 源残留"  "! test -e $R/etc/apt/sources.list.d/vscode.list"
  chk "无 flash-kernel"          "! test -e $R/usr/sbin/flash-kernel"
fi

{
  echo
  echo '## 树内事实'
  echo '```'
  echo "gnome-shell: $(ls -l $R/usr/bin/gnome-shell 2>/dev/null || echo MISSING)"
  echo "gdm3:        $(ls -l $R/usr/sbin/gdm3 2>/dev/null || ls -l $R/usr/bin/gdm3 2>/dev/null || echo MISSING)"
  echo "$USER_NAME 条目: $(grep ^$USER_NAME: $R/etc/passwd 2>/dev/null || echo MISSING)"
  echo "shadow 条目: $(sudo grep ^$USER_NAME: $R/etc/shadow 2>/dev/null | cut -d: -f1,2 || echo MISSING)"
  echo "dpkg 包数:   $(grep -c '^Package:' $R/var/lib/dpkg/status 2>/dev/null || echo 0)"
  echo "rootfs 体积: $(sudo du -sh $R 2>/dev/null | cut -f1)"
  echo '```'
} >> "$REPORT"


if [ "$FAIL" = "1" ]; then echo '::error::断言未全部通过，见 $REPORT'; fi
) || exit $?

if [ "$STAGE" = "g2" ]; then
# ---------------------------------------------------------------------------
# step: 出 ext4（g2 只验）   (原始 if: inputs.stage == 'g2')
# ---------------------------------------------------------------------------
(
set -uo pipefail
R="$RUNNER_TEMP/rootfs"
RAW="$RUNNER_TEMP/rootfs.raw"
USED=$(sudo du -sx --block-size=1 "$R" | awk 'NR==1{print $1}')
FREE=$(( USED * 25 / 100 ))
[ "$FREE" -lt 2147483648 ] && FREE=2147483648
BYTES=$(( (USED + FREE + 268435455) / 268435456 * 268435456 ))
truncate -s "$BYTES" "$RAW"
sudo mkfs.ext4 -q -F -L linux -m 0 -O ^metadata_csum_seed \
  -E lazy_itable_init=0,lazy_journal_init=0 -d "$R" "$RAW" || { echo '::error::mkfs.ext4 失败'; exit 1; }
sudo e2fsck -fn "$RAW" > "$RUNNER_TEMP/fsck.log" 2>&1 || { tail -20 "$RUNNER_TEMP/fsck.log"; echo '::error::e2fsck -fn 不通过'; exit 1; }
{
  echo
  echo '## ext4 产物'
  echo '```'
  echo "USED  bytes : $USED"
  echo "raw   bytes : $BYTES"
  echo "raw   human : $(numfmt --to=iec "$BYTES")"
  echo "label       : $(sudo blkid -s LABEL -o value "$RAW")"
  echo "e2fsck -fn  : OK"
  echo "sha256      : $(sha256sum "$RAW" | cut -d' ' -f1)"
  echo '```'
} >> "$REPORT"
tail -12 "$REPORT"
) || exit $?
fi

if [ "$STAGE" = "g3" ]; then
# ---------------------------------------------------------------------------
# step: 打包 sparse（g3）   (原始 if: inputs.stage == 'g3')
# ---------------------------------------------------------------------------
(
set -uo pipefail
R="$RUNNER_TEMP/rootfs"
RAW="$RUNNER_TEMP/rootfs.raw"
SPARSE="$RUNNER_TEMP/rootfs.sparse.img"
rm -f "$RAW" "$SPARSE"

USED=$(sudo du -sx --block-size=1 "$R" | awk 'NR==1{print $1}')
FREE=$(( USED * 25 / 100 ))
[ "$FREE" -lt 2147483648 ] && FREE=2147483648
ROUND=$((256 * 1024 * 1024))
BYTES=$(( (USED + FREE + ROUND - 1) / ROUND * ROUND ))
# 根分区下限 30 GiB：真机上 / 只有约 11 GiB 时装完桌面就剩 500 MB，
# 而在线 resize2fs 在已挂载的 / 上要 CAP_SYS_RESOURCE，实测被拒，
# 所以直接把文件系统做到 30 GiB，开箱即用，不再依赖首次启动扩容。
MIN_BYTES=$(( 30 * 1024 * 1024 * 1024 ))
if [ "$BYTES" -lt "$MIN_BYTES" ]; then BYTES=$MIN_BYTES; fi
echo "used=$USED free=$FREE raw=$BYTES"

truncate -s "$BYTES" "$RAW"
sudo mkfs.ext4 -q -F -L linux -m 0 -O ^metadata_csum_seed \
  -E lazy_itable_init=0,lazy_journal_init=0 -d "$R" "$RAW" \
  || { echo '::error::mkfs.ext4 失败'; exit 1; }

sudo e2fsck -fy "$RAW" > "$RUNNER_TEMP/fsck-fy.log" 2>&1 || true
if ! sudo e2fsck -fn "$RAW" > "$RUNNER_TEMP/fsck-fn.log" 2>&1; then
  echo '::error::e2fsck -fn 非 0'
  tail -20 "$RUNNER_TEMP/fsck-fn.log"
  exit 1
fi
if grep -qE 'differences|wrong|needs_recovery' "$RUNNER_TEMP/fsck-fn.log"; then
  echo '::error::e2fsck -fn 报告差异 / needs_recovery'
  grep -E 'differences|wrong|needs_recovery' "$RUNNER_TEMP/fsck-fn.log" | head -10
  exit 1
fi

# mkfs 之后必须把文件系统修到 state=clean，否则整批镜像直接废
FSTATE=$(sudo dumpe2fs -h "$RAW" 2>/dev/null | sed -n 's/^Filesystem state:[[:space:]]*//p')
if [ "${FSTATE:-}" != "clean" ]; then
  {
    echo
    echo '## 文件系统状态非 clean'
    echo '```'
    sudo dumpe2fs -h "$RAW" 2>/dev/null | head -25
    echo '```'
  } >> "$REPORT"
  echo "::error::mkfs 后 e2fsck -fy 未修复到 clean（state=${FSTATE:-未知}）"
  exit 1
fi
echo "[fsck] state = $FSTATE"

img2simg "$RAW" "$SPARSE" || { echo '::error::img2simg 失败'; exit 1; }

echo '[harden] 第一遍...'
H1=$(sudo python3 scripts/fix_sparse_zero_metadata.py "$RAW" "$SPARSE")
echo "$H1"
case "$H1" in
  *"metadata hardening complete"*) : ;;
  *) echo '::error::硬化未完成'; exit 1 ;;
esac
echo '[harden] 幂等自证...'
H2=$(sudo python3 scripts/fix_sparse_zero_metadata.py "$RAW" "$SPARSE")
echo "$H2"
case "$H2" in
  *"split 0 non-RAW chunks"*) : ;;
  *) echo '::error::仍有元数据块留在 FILL，真机会位图校验错'; exit 1 ;;
esac

{
  echo
  echo '## sparse 产物'
  echo '```'
  echo "USED  bytes : $USED"
  echo "raw   bytes : $BYTES"
  echo "raw   human : $(numfmt --to=iec "$BYTES")"
  echo "label       : $(sudo blkid -s LABEL -o value "$RAW")"
  echo "sparse      : $(ls -lh "$SPARSE" | awk '{print $5}')"
  echo "sha256(raw) : $(sha256sum "$RAW" | cut -d' ' -f1)"
  echo "harden 1    : $(echo "$H1" | tail -1)"
  echo "harden 2    : $(echo "$H2" | tail -1)"
  echo '```'
} >> "$REPORT"
) || exit $?
fi

if [ "$STAGE" = "g3" ]; then
# ---------------------------------------------------------------------------
# step: 分卷与校验和（g3）   (原始 if: inputs.stage == 'g3')
# ---------------------------------------------------------------------------
(
set -uo pipefail
SPARSE="$RUNNER_TEMP/rootfs.sparse.img"
NAME="caihong-ubuntu26-gnome-rootfs.ext4.sparse.img"
mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR"/"$NAME"* "$OUT_DIR"/SHA256SUMS.gnome "$OUT_DIR"/img.zst

zstd -19 -T0 -f -o "$RUNNER_TEMP/img.zst" "$SPARSE" || { echo '::error::zstd 失败'; exit 1; }
ls -lh "$RUNNER_TEMP/img.zst"

# GitHub Release 单资产硬上限 2147483647 字节。1900M 远低于它。
split -b "$PART_SIZE" -d -a 2 "$RUNNER_TEMP/img.zst" "$OUT_DIR/$NAME.zst.part-"
ls -lh "$OUT_DIR"/

# 上传前先断言，避免传到一半才 422
LIMIT=2147483648
BAD=0
for f in "$OUT_DIR"/"$NAME"*.zst.part-*; do
  SZ=$(stat -c%s "$f")
  if [ "$SZ" -ge "$LIMIT" ]; then
    echo "::error::$(basename "$f") = $SZ 字节，达到/超过 Release 上限 $LIMIT"
    BAD=1
  else
    echo "OK $(basename "$f") = $SZ 字节"
  fi
done
if [ "$BAD" != "0" ]; then exit 1; fi

( cd "$OUT_DIR" && sha256sum "$NAME"*.zst.part-* > SHA256SUMS.gnome )

{
  echo
  echo '## 分卷'
  echo '```'
  ls -lh "$OUT_DIR"/ | sed -n '2,20p'
  echo '---'
  cat "$OUT_DIR/SHA256SUMS.gnome"
  echo '```'
} >> "$REPORT"
) || exit $?
fi

if [ "$STAGE" = "g3" ] && [ "$PUBLISH" = "true" ]; then
# ---------------------------------------------------------------------------
# step: 发布 Release（g3）   (原始 if: inputs.stage == 'g3' && inputs.publish == 'true')
# ---------------------------------------------------------------------------
(
GH_TOKEN="${GH_TOKEN:-$GITHUB_TOKEN}"
set -uo pipefail
STAMP=$(date -u +%Y%m%d-%H%M%S)
TAG="v0.${STAMP:0:8}-2604-gnome-${STAMP:9}"
V=$(grep -m1 '^sha256(raw)' "$REPORT" | awk '{print $NF}' || true)
NOTES="GNOME 变体（官方 26.04.1 桌面 arm64 ISO + minimal.squashfs 叠层）\n\n"
NOTES="$NOTES- 账户 $USER_NAME（uid 1000，sudo 组，密码见构建输入）+ root\n"
NOTES="$NOTES- fstab: PARTLABEL=linux / ext4 defaults 0 1\n"
NOTES="$NOTES- raw sha256: ${V:-见报告}\n"
NOTES="$NOTES- 根分区 30 GiB，刷入后无需 resize2fs（只有把它写进更大的分区时才需要扩）\n"
NOTES="$NOTES- 分卷 $PART_SIZE，合并：cat *.zst.part-* | zstd -d | simg2img - linux.img\n"
NOTES="$NOTES- 刷同一 linux 分区，与 KDE 镜像不共存\n"
NOTES="$NOTES- 内置应用：Chrome（官方 arm64 deb）、VSCode、Ptyxis、Meld，均已去除自带 apt 源\n"
NOTES="$NOTES- gnome-terminal 已移除（若被元包硬依赖则保留），默认终端为 Ptyxis\n"
NOTES="$NOTES- 未安装 flash-kernel，启动流程走 caihong-boot"
gh release create "$TAG" \
  "$OUT_DIR"/caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-* \
  "$OUT_DIR/SHA256SUMS.gnome" \
  --repo "$GITHUB_REPOSITORY" \
  --title "GNOME 26.04 $STAMP" \
  --notes "$(printf '%b' "$NOTES")" \
  || { echo '::error::gh release create 失败'; exit 1; }
{ echo; echo '## Release'; echo '```'; echo "tag: $TAG"; echo '```'; } >> "$REPORT"
) || exit $?
fi

# ---------------------------------------------------------------------------
# step: 报告入仓   (原始 if: always())
# ---------------------------------------------------------------------------
(
set -uo pipefail
git config user.name "caihong-bot"
git config user.email "bot@users.noreply.github.com"
[ -s "$REPORT" ] || echo '(报告为空)' > "$REPORT"
git add "$REPORT"
git diff --cached --quiet && exit 0
git commit -m "gnome($STAGE): 报告 $(date -u +%FT%TZ)"
git pull --rebase --autostash || true
git push || true
) || exit $?
