#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 应用面校验：把 rootfs 里实际装的包，与当期官方桌面 manifest 做集合 diff。
#
# 只出报告，不做硬断言（版本换代本来就会换几个包）。
# 用法：verify_apps.sh <rootfs 路径> [release]
# ---------------------------------------------------------------------------
set -uo pipefail
R="${1:?用法: verify_apps.sh <rootfs> [release]}"
RELEASE="${2:-26.04.1}"

# 26.04.1 -> 26.04（点版本的 manifest 常常按主次版本命名）
MAJOR_MINOR="${RELEASE%.*}"

fetch_manifest() {
  local rel="$1" url
  for cand in "$rel" "$MAJOR_MINOR"; do
    url="https://cdimage.ubuntu.com/ubuntu/releases/$cand/release/ubuntu-$cand-desktop-arm64.manifest"
    if curl -fsSL --retry 2 -o /tmp/apps.manifest "$url" 2>/dev/null; then
      echo "$url"
      return 0
    fi
  done
  return 1
}

if ! src=$(fetch_manifest "$RELEASE"); then
  echo "manifest 取不到（release=$RELEASE），跳过应用面校验"
  exit 0
fi

# manifest 里是 "包名<TAB>版本"，另有 snap:xxx 行，deb 只看包名
grep -vE '^snap:' /tmp/apps.manifest | awk -F'\t' 'NF>=1 && $1 !~ /^#/ {print $1}' | sed 's/:.*//' | sort -u > /tmp/apps.want
dpkg-query --admindir="$R/var/lib/dpkg" -W -f='${Package}\n' 2>/dev/null | sort -u > /tmp/apps.have

MISSING=$(comm -23 /tmp/apps.want /tmp/apps.have)

# 允许缺失：ISO 专属（live/casper/安装器）、发行版内核、我们主动删掉的、snap 壳
WHITE='^(casper|ubiquity|live-|livecd|linux-image|linux-headers|linux-modules|linux-tools|linux-generic|flash-kernel|firefox|thunderbird|cloud-init|squashfs-tools|ubuntustudio-|oem-|snapd-desktop-integration)'

REAL=$(printf '%s\n' "$MISSING" | grep -vE "$WHITE" | grep -v '^$' || true)

WANT_N=$(wc -l < /tmp/apps.want)
HAVE_N=$(wc -l < /tmp/apps.have)
MISS_N=$(printf '%s\n' "$MISSING" | grep -c . || true)
REAL_N=$(printf '%s\n' "$REAL" | grep -c . || true)

echo "== 应用面校验"
echo "manifest : $src"
echo "期望包数 : $WANT_N"
echo "实际包数 : $HAVE_N"
echo "缺失合计 : $MISS_N（白名单内）"
echo "白名单外 : $REAL_N"

if [ "$REAL_N" -gt 0 ]; then
  echo "--- 白名单外缺失（值得看一眼）"
  printf '%s\n' "$REAL" | head -40
fi

if [ -n "${REPORT:-}" ]; then
  {
    echo
    echo '## 应用面校验'
    echo '```'
    echo "manifest : $src"
    echo "期望/实际: $WANT_N / $HAVE_N"
    echo "缺失合计 : $MISS_N（白名单内）"
    echo "白名单外 : $REAL_N"
    [ "$REAL_N" -gt 0 ] && printf '%s\n' "$REAL" | head -40
    echo '```'
  } >> "$REPORT"
fi

exit 0
