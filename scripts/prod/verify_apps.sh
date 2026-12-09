#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 应用面校验：把 rootfs 里实际装的包，与当期官方桌面 manifest 做集合 diff。
#
#   - 缺失全量打印（不再 head -40，这是上一次只看到 40 个的主因）
#   - 白名单 = 我们刻意不装的 173 个，口径见 scripts/prod/extra-pkgs.txt 顶部
#   - 另核对 extra-pkgs.txt 里那批"必须装"的有没有真装上
#
# 只出报告，不做硬断言（硬断言在 build_rootfs_base.sh 第 11 段）。
# 用法：verify_apps.sh <rootfs 路径> [release]
# ---------------------------------------------------------------------------
set -uo pipefail
R="${1:?用法: verify_apps.sh <rootfs> [release]}"
RELEASE="${2:-26.04.1}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

EXTRA_LIST="$HERE/scripts/prod/extra-pkgs.txt"
EXTRA_PKGS=$(grep -vE '^[[:space:]]*(#|$)' "$EXTRA_LIST" 2>/dev/null | tr '\n' ' ')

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

# 刻意不装：ISO 专属（live/casper/安装器）、发行版内核、主动删掉的、snap 壳，
# 以及按《缺口清单》判定不补的五类（固件 / ZFS+域 / 非中文语言包 / 非拼音输入法 / 内核开发件）
SKIP='^(casper|ubiquity|live-.*|livecd.*|linux-image.*|linux-headers.*|linux-modules.*|linux-tools.*|linux-generic.*|flash-kernel|firefox.*|thunderbird.*|cloud-init|squashfs-tools|ubuntustudio-.*|oem-.*|snapd-desktop-integration|linux-firmware.*|firmware-sof-signed|zfsutils-linux|zfs-zed|libzfs7linux|libnvpair3linux|libuutil3linux|libzpool7linux|linux-main-modules-zfs.*|realmd|adcli|language-pack-(de|en|es|fr|it|pt|ru)(-base)?|language-pack-gnome-(de|en|es|fr|it|pt|ru)(-base)?|hunspell-.*|hyphen-.*|mythes-.*|w(brazilian|british|french|italian|ngerman|ogerman|portuguese|spanish|swiss)|libreoffice-l10n-(de|en|es|fr|it|pt|ru).*|libreoffice-help-(de|en|es|fr|it|pt|ru).*|libreoffice-help-common|libreoffice-l10n-zh-tw|libreoffice-help-zh-tw|gnome-user-docs-(de|es|fr|it|pt|ru)|ibus-(chewing|hangul|m17n|mozc|unikey|table-).*|libchewing.*|libhangul.*|libm17n.*|m17n-db|mozc-.*|libclang.*|libllvm.*|device-tree-compiler|u-boot-tools|mtd-utils|libubootenv.*|libfdt1|libflashrom1|libftdi1-2|libiniparser4|bpftool|bpftrace|bpfcc-tools|python3-bpfcc|libbpfcc|trace-cmd|linux-perf|libtraceevent1.*|libtracefs1|libc6-dev|libc-dev-bin|linux-libc-dev|fonts-arphic-.*|gtk-im-libthai|libotf1|libgpg-error-l10n|libjcat1|initramfs-tools|finalrd|cryptsetup-initramfs|ubuntu-x13s-settings-.*|ubuntu-x1e-settings-.*)$'

REAL=$(printf '%s\n' "$MISSING" | grep -vE "$SKIP" | grep -v '^$' || true)
SKIPPED=$(printf '%s\n' "$MISSING" | grep -E "$SKIP" | grep -c . || true)

WANT_N=$(wc -l < /tmp/apps.want)
HAVE_N=$(wc -l < /tmp/apps.have)
MISS_N=$(printf '%s\n' "$MISSING" | grep -c . || true)
REAL_N=$(printf '%s\n' "$REAL" | grep -c . || true)

# 必须装的那批（extra-pkgs.txt）真的装上了吗
MUST_MISS=""
for p in $EXTRA_PKGS; do
  grep -qx "$p" /tmp/apps.have || MUST_MISS="$MUST_MISS $p"
done
MUST_N=$(echo $EXTRA_PKGS | wc -w)

echo "== 应用面校验"
echo "manifest : $src"
echo "期望包数 : $WANT_N"
echo "实际包数 : $HAVE_N"
echo "缺失合计 : $MISS_N"
echo "白名单豁免: $SKIPPED"
echo "真实缺口 : $REAL_N"
echo "必须补装 : $MUST_N，缺 $(echo $MUST_MISS | wc -w)"

if [ "$REAL_N" -gt 0 ]; then
  echo "--- 真实缺口（全量）"
  printf '%s\n' "$REAL"
fi
if [ -n "$MUST_MISS" ]; then
  echo "--- 必须补装但没装上:$MUST_MISS"
fi

if [ -n "${REPORT:-}" ]; then
  {
    echo
    echo '## 应用面校验'
    echo '```'
    echo "manifest : $src"
    echo "期望/实际: $WANT_N / $HAVE_N"
    echo "缺失合计 : $MISS_N"
    echo "白名单豁免: $SKIPPED"
    echo "真实缺口 : $REAL_N"
    echo "必须补装 : $MUST_N，缺 $(echo $MUST_MISS | wc -w)"
    [ -n "$MUST_MISS" ] && echo "未装上:$MUST_MISS"
    [ "$REAL_N" -gt 0 ] && printf '%s\n' "$REAL"
    echo '```'
  } >> "$REPORT"
fi

exit 0
