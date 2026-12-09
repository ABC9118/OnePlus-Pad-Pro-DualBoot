#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 预装应用安装器（thirdparty.lock 的唯一实现）
#
# 三条 rootfs 路线共用：gnome-base / gnome-iso / 2604-kde-deb。
# 9 个应用的下载、sha 校验、安装顺序、PAD-OSK 与 caihong-osk 的互斥、
# 浏览器兜底、报告表格，全部只在这里写一次。
#
# 入参（环境变量）
#   ROOTFS           必填，已装配好的 rootfs 目录
#   APPS             all（默认）/ none / 分组 dev,office / 应用名 chrome,onlyoffice
#   SEL              直接给空格分隔的应用 id（给了就忽略 APPS）
#   LOCK             默认 <repo>/scripts/prod/thirdparty.lock
#   REPORT           追加报告的 markdown 文件；留空只打印
#   RUNNER_TEMP      默认 /tmp
#   SKIP_EXT         true = 不装 GNOME 扩展（KDE 变体必须传 true）
#   BROWSER_FALLBACK true（默认）= 没选 chrome 时装 epiphany-browser 兜底
#   WITH_EXT_MGR     true（默认）= 装 gnome-shell-extension-manager
#   WITH_GDEBI       true（默认）= 装 gdebi（双击 deb）
#   APT_LISTS_READY  true = 调用方已做过 apt-get update，不再重复
# ---------------------------------------------------------------------------
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
R="${ROOTFS:?需要 ROOTFS（rootfs 目录）}"
[ -d "$R" ] || { echo "::error::ROOTFS 不存在: $R"; exit 1; }

LOCK="${LOCK:-$HERE/scripts/prod/thirdparty.lock}"
[ -s "$LOCK" ] || { echo "::error::缺应用清单: $LOCK"; exit 1; }

W="${RUNNER_TEMP:-/tmp}/install-apps"
mkdir -p "$W"
REPORT="${REPORT:-}"
APPS="${APPS:-all}"
SKIP_EXT="${SKIP_EXT:-false}"
BROWSER_FALLBACK="${BROWSER_FALLBACK:-true}"
WITH_EXT_MGR="${WITH_EXT_MGR:-true}"
WITH_GDEBI="${WITH_GDEBI:-true}"
APT_LISTS_READY="${APT_LISTS_READY:-false}"

[ "$(id -u)" = 0 ] && SUDO="" || SUDO="sudo"
CH="env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root TERM=dumb DEBIAN_FRONTEND=noninteractive"
APT="apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold -o Acquire::Languages=none -o Acquire::Retries=3"

say() { printf '\n=== %s ===\n' "$*"; }
rep() { [ -n "$REPORT" ] && echo "$*" >> "$REPORT" || true; }
die() { echo "::error::$*"; exit 1; }

apt_in() { $SUDO chroot "$R" $CH $APT "$@" >>"$W/apt.log" 2>&1; }

# 网页上拿不到 Actions 日志时，apt 的真实 E: 行就是唯一线索：失败即落报告
apt_fail_dump() {
  [ -s "$W/apt.log" ] || return 0
  tail -30 "$W/apt.log" >&2 || true
  { echo; echo '## apt 失败日志（末尾 30 行）'; echo '```'; tail -30 "$W/apt.log"; echo '```'; } >> "$REPORT" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# 1) 解析选择：SEL 优先，否则按 APPS 展开
# ---------------------------------------------------------------------------
SEL="${SEL:-}"
sel_has() { case " $SEL " in *" $1 "*) return 0 ;; esac; return 1; }
sel_add() { sel_has "$1" || SEL="$SEL $1"; }
apps_of() { awk -F'\t' -v t="$1" '!/^#/ && NF>=6 && ($1==t || $2==t) {print $1}' "$LOCK"; }

if [ -z "$SEL" ]; then
  if [ "$APPS" = "all" ]; then
    for a in $(awk -F'\t' '!/^#/ && NF>=6 {print $1}' "$LOCK"); do sel_add "$a"; done
  elif [ -z "$APPS" ] || [ "$APPS" = "none" ]; then
    :
  else
    for tok in $(printf '%s' "$APPS" | tr ',' ' '); do
      names=$(apps_of "$tok")
      [ -n "$names" ] || die "APPS 里有未知的应用或分组: $tok（合法值见 scripts/prod/thirdparty.lock）"
      for a in $names; do sel_add "$a"; done
    done
  fi
  SEL=$(printf '%s' "$SEL" | tr -s ' ')
  SEL="${SEL# }"
fi

say "预装应用选择: ${SEL:-（无）}"

# ---------------------------------------------------------------------------
# 2) 桌面工具（扩展管理器 / gdebi）——先装，后面 gdebi 的 mime 关联才有落点
# ---------------------------------------------------------------------------
EXTRA=""
[ "$WITH_EXT_MGR" = "true" ] && EXTRA="$EXTRA gnome-shell-extension-manager"
[ "$WITH_GDEBI" = "true" ]   && EXTRA="$EXTRA gdebi"
if [ -n "$EXTRA" ]; then
  say "桌面工具:$EXTRA"
  if ! apt_in install $EXTRA; then
    apt_fail_dump
    if [ "${EXT_NONFATAL:-false}" = "true" ]; then
      rep ""
      rep "**桌面工具安装失败（$EXTRA），已跳过（EXT_NONFATAL=true）**"
      say "桌面工具安装失败，已跳过（EXT_NONFATAL=true）"
    else
      die "桌面工具安装失败（$EXTRA），apt 报错已写入报告"
    fi
  fi
fi

# ---------------------------------------------------------------------------
# 3) apt 类应用
# ---------------------------------------------------------------------------
APT_PKGS=""
while IFS=$'\t' read -r name group kind value sha check; do
  case "$name" in ''|'#'*) continue ;; esac
  sel_has "$name" || continue
  [ "$kind" = "apt" ] && APT_PKGS="$APT_PKGS $value"
done < "$LOCK"

if [ -n "$APT_PKGS" ]; then
  say "apt 来源:$APT_PKGS"
  if !   apt_in install $APT_PKGS; then
    apt_fail_dump
    die "第三方 apt 包安装失败（$APT_PKGS）"
  fi
fi

# ---------------------------------------------------------------------------
# 4) deb 类应用：下载 → sha256 → 进 chroot 用 apt 解依赖
# ---------------------------------------------------------------------------
TD="$W/deb"; rm -rf "$TD"; mkdir -p "$TD"
TABLE="$W/table.md"; : > "$TABLE"

while IFS=$'\t' read -r name group kind value sha check; do
  case "$name" in ''|'#'*) continue ;; esac
  sel_has "$name" || continue
  [ "$kind" = "deb" ] || continue
  out="$TD/$name.deb"
  curl -fsSL --retry 3 -L -o "$out" "$value" || die "$name 下载失败: $value"
  if [ -n "${sha:-}" ] && [ "$sha" != "-" ]; then
    echo "$sha  $out" | sha256sum -c - >/dev/null || die "$name sha256 不匹配"
  fi
  echo "| $name | $group | deb | $(numfmt --to=iec "$(stat -c%s "$out")") | $(sha256sum "$out" | cut -c1-12) |" >> "$TABLE"
done < "$LOCK"

if ls "$TD"/*.deb >/dev/null 2>&1; then
  $SUDO mkdir -p "$R/tmp/third"
  $SUDO cp "$TD"/*.deb "$R/tmp/third/"
  mapfile -t TPKG < <(cd "$TD" && ls *.deb | sed 's|^|/tmp/third/|')
  apt_in install "${TPKG[@]}" || { tail -40 "$W/apt.log" >&2; die "第三方 deb 安装失败"; }
  $SUDO rm -rf "$R/tmp/third"
fi

# ---------------------------------------------------------------------------
# 5) GNOME 扩展（kind=ext）：解到 check 指向的目录
# ---------------------------------------------------------------------------
EX_DIR="$R/usr/share/gnome-shell/extensions"
if [ "$SKIP_EXT" = "true" ]; then
  say "SKIP_EXT=true，跳过 GNOME 扩展（KDE 变体不适用）"
else
  $SUDO mkdir -p "$EX_DIR"
  while IFS=$'\t' read -r name group kind value sha check; do
    case "$name" in ''|'#'*) continue ;; esac
    [ "$kind" = "ext" ] || continue
    sel_has "$name" || continue
    dest="${check#file:}"; dest="${dest%/metadata.json}"
    curl -fsSL --retry 3 -L -o "$W/$name.tgz" "$value" || die "$name 下载失败: $value"
    rm -rf "$W/$name.ext"; mkdir -p "$W/$name.ext"
    tar -xzf "$W/$name.tgz" -C "$W/$name.ext" --strip-components=1
    $SUDO rm -rf "$R$dest"
    $SUDO cp -a "$W/$name.ext" "$R$dest"
    echo "| $name | $group | ext | $(du -sh "$W/$name.ext" | cut -f1) | - |" >> "$TABLE"
  done < "$LOCK"
fi

# ---------------------------------------------------------------------------
# 6) PAD-OSK 与 caihong-osk 互斥
#    装了 PAD-OSK → 旧扩展必须移除（两个一起装会双弹键盘）
#    没装 PAD-OSK → 保留 caihong-osk（否则平板没有屏幕键盘）
# ---------------------------------------------------------------------------
if sel_has pad-osk; then
  $SUDO rm -rf "$EX_DIR/caihong-osk@caihong.local"
  say "PAD-OSK 已选 → 移除 caihong-osk"
else
  say "PAD-OSK 未选 → 保留 caihong-osk"
fi

# ---------------------------------------------------------------------------
# 7) 浏览器兜底
#    脚本里 firefox/thunderbird 是显式排除的，26.04 的 firefox 只剩 snap 过渡壳，
#    chroot 里 postinst 必失败。没选 Chrome 时不兜底就会产出一个没有浏览器的桌面。
# ---------------------------------------------------------------------------
if sel_has chrome; then
  say "Chrome 已选 → 不启用兜底浏览器"
elif [ "$BROWSER_FALLBACK" = "true" ]; then
  say "未选 Chrome → 安装 epiphany-browser 兜底"
  if ! apt_in install epiphany-browser; then
    apt_fail_dump
    die "兜底浏览器 epiphany-browser 安装失败"
  fi
  rep "浏览器兜底: 未选 Chrome，已装 GNOME Web（epiphany-browser）"
fi

# ---------------------------------------------------------------------------
# 8) 落盘清单 + 报告
# ---------------------------------------------------------------------------
$SUDO mkdir -p "$R/etc/caihong"
printf '%s\n' "$SEL" | tr ' ' '\n' | sed '/^$/d' | $SUDO tee "$R/etc/caihong/preinstalled.txt" >/dev/null

if [ -s "$TABLE" ]; then
  rep ""
  rep "| 应用 | 分类 | 类型 | 大小 | sha256 |"
  rep "| --- | --- | --- | --- | --- |"
  cat "$TABLE" >> "$REPORT"
else
  rep ""
  rep "（本次未选任何第三方 deb/扩展）"
fi

say "预装应用完成：$(printf '%s' "$SEL" | wc -w) 个"
