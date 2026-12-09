#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# caihong rootfs · ubuntu-base 路线
#
#   底包：ubuntu-base-<RELEASE>-base-arm64.tar.gz（官方 cdimage）
#   桌面：ubuntu-desktop 全量（GNOME 官方版本，不裁剪应用面）
#   叠加：caihong deb 套件 + 第三方 deb + 桌面扩展
#
# 设计约束（可维护性）：
#   - 脚本里不出现任何发行版版本号；SERIES / RELEASE 由 workflow 传参
#   - 应用面 = ubuntu-desktop 元包 + scripts/prod/extra-pkgs.txt（ISO 差额，逐条可查）
#   - 第三方预装应用 = scripts/prod/thirdparty.lock，构建时用 APPS 选择装哪些
#   - 发行版特有的包名（libcamera0.x 之类）用正则匹配
# ---------------------------------------------------------------------------
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=/dev/null
. "$HERE/config/rootfs-base.conf"

STAGE="${STAGE:-g3}"
SERIES="${SERIES:?需要 SERIES（发行版 codename，如 resolute）}"
RELEASE="${RELEASE:?需要 RELEASE（版本号，如 26.04.1）}"
PUBLISH="${PUBLISH:-false}"
DEB_REPO="${DEB_REPO:-ABC9118/caihong-debs}"
DEB_TAG="${DEB_TAG:-}"
USER_NAME="${USER_NAME:-caihong}"
USER_PASS="${USER_PASS:-caihong}"
ROOT_PASS="${ROOT_PASS:-root}"
INSTALL_SNAPS="${INSTALL_SNAPS:-true}"
# 预装应用选择：all（默认）/ none / 组名 dev,office / 应用名 chrome,onlyoffice
APPS="${APPS:-all}"

W="${RUNNER_TEMP:-/tmp}/rootfs-base"
R="$W/rootfs"
OUT_DIR="${OUT_DIR:-$W/out}"
REPORT="${REPORT:-$HERE/ops/g3-report-base.md}"
BASE_URL=$(printf "$BASE_URL_TMPL" "$RELEASE" "$RELEASE")
MANIFEST_URL=$(printf "$MANIFEST_URL_TMPL" "$RELEASE" "$RELEASE")

# 应用面差额清单（ISO 有、元包不带）与第三方应用清单
EXTRA_LIST="$HERE/scripts/prod/extra-pkgs.txt"
[ -s "$EXTRA_LIST" ] || { echo "::error::缺差额包清单: $EXTRA_LIST"; exit 1; }
EXTRA_PKGS=$(grep -vE '^[[:space:]]*(#|$)' "$EXTRA_LIST" | tr '\n' ' ')
LOCK="$HERE/scripts/prod/thirdparty.lock"

# APPS -> SEL（应用 id 的空格分隔串），组名在这里展开成 id
SEL=""
sel_has() { case " $SEL " in *" $1 "*) return 0 ;; esac; return 1; }
sel_add() { sel_has "$1" || SEL="$SEL $1"; }
apps_of() { awk -F'\t' -v t="$1" '!/^#/ && NF>=6 && ($1==t || $2==t) {print $1}' "$LOCK"; }
if [ "$APPS" = "all" ]; then
  for a in $(awk -F'\t' '!/^#/ && NF>=6 {print $1}' "$LOCK"); do sel_add "$a"; done
elif [ -z "$APPS" ] || [ "$APPS" = "none" ]; then
  :
else
  for tok in $(printf '%s' "$APPS" | tr ',' ' '); do
    names=$(apps_of "$tok")
    [ -n "$names" ] || { echo "::error::APPS 里有未知的应用或分组: $tok（合法值见 scripts/prod/thirdparty.lock）"; exit 1; }
    for a in $names; do sel_add "$a"; done
  done
fi
SEL=$(printf '%s' "$SEL" | tr -s ' ')
SEL="${SEL# }"

CH="env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root TERM=dumb DEBIAN_FRONTEND=noninteractive"
APT="apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold -o Acquire::Languages=none -o Acquire::Retries=3"

mkdir -p "$W" "$OUT_DIR" "$(dirname "$REPORT")"
[ -s "$REPORT" ] || : > "$REPORT"

say()  { echo "$*"; echo "[$(date -u +%H:%M:%S)] $*" >> "$W/trace.log"; }
rep()  { echo "$*" >> "$REPORT"; }
hdr()  { { echo; echo "## $*"; echo '```'; } >> "$REPORT"; }
endh() { echo '```' >> "$REPORT"; }

# ---------------------------------------------------------------------------
# 0) 预检
# ---------------------------------------------------------------------------
say "底包: $BASE_URL"
code=$(curl -sIL -o /dev/null -w '%{http_code}' "$BASE_URL")
[ "$code" = "200" ] || { echo "::error::底包不可达（HTTP $code）: $BASE_URL"; exit 1; }
code=$(curl -sIL -o /dev/null -w '%{http_code}' "http://$PORTS_HOST/ubuntu-ports/dists/$SERIES/Release")
[ "$code" = "200" ] || { echo "::error::ports 源没有 $SERIES（HTTP $code）"; exit 1; }
code=$(curl -sIL -o /dev/null -w '%{http_code}' "$MANIFEST_URL")
[ "$code" = "200" ] || { echo "::warning::应用面 manifest 取不到（HTTP $code），校验阶段会跳过"; }

hdr "构建输入"
rep "series    : $SERIES"
rep "release   : $RELEASE"
rep "stage     : $STAGE"
rep "deb tag   : ${DEB_TAG:-<latest>}"
rep "snaps     : $INSTALL_SNAPS"
rep "trim      : docs=$TRIM_DOCS locales=$TRIM_LOCALES firmware=$TRIM_FIRMWARE"
rep "应用面    : ubuntu-desktop + $(echo $EXTRA_PKGS | wc -w) 个 ISO 差额包（scripts/prod/extra-pkgs.txt）"
rep "预装应用  : APPS=$APPS → ${SEL:-<无>}"
endh

hdr "预装应用清单（9 个，分类见 thirdparty.lock）"
rep "| 分类 | 应用 | 本次 |"
rep "| --- | --- | --- |"
while IFS=$'\t' read -r _n _g _k _v _s _c; do
  case "$_n" in ''|'#'*) continue ;; esac
  if sel_has "$_n"; then _st="装"; else _st="跳过"; fi
  rep "| $_g | $_n | $_st |"
done < "$LOCK"
endh

# ---------------------------------------------------------------------------
# 1) 解底包
# ---------------------------------------------------------------------------
( set -uo pipefail
  say "[1/12] 解底包"
  sudo rm -rf "$R"; sudo mkdir -p "$R"
  curl -fsSL --retry 3 -o "$W/base.tgz" "$BASE_URL" || { echo '::error::底包下载失败'; exit 1; }
  t0=$(date +%s)
  sudo tar -xzf "$W/base.tgz" -C "$R" --numeric-owner --xattrs --acls \
    || { echo '::error::底包解压失败'; exit 1; }
  say "解压用时 $(( $(date +%s) - t0 ))s，$(sudo du -sh "$R" | cut -f1)"
  hdr "底包"
  rep "size : $(stat -c%s "$W/base.tgz") B"
  rep "tree : $(sudo du -sh "$R" | cut -f1)"
  rep "pkgs : $(grep -c '^Package:' "$R/var/lib/dpkg/status")"
  endh
) || exit $?

# ---------------------------------------------------------------------------
# 2) chroot 准备：源、policy-rc.d、挂载
# ---------------------------------------------------------------------------
( set -uo pipefail
  say "[2/12] chroot 准备"
  sudo tee "$R/etc/apt/sources.list.d/ubuntu.sources" >/dev/null <<EOF
Types: deb
URIs: http://$PORTS_HOST/ubuntu-ports
Suites: $SERIES $SERIES-updates $SERIES-backports $SERIES-security
Components: main universe restricted multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
  sudo rm -f "$R/etc/apt/sources.list"
  # 服务一律不启动：chroot 里没有 systemd，postinst 起服务必失败
  printf '#!/bin/sh\nexit 101\n' | sudo tee "$R/usr/sbin/policy-rc.d" >/dev/null
  sudo chmod 755 "$R/usr/sbin/policy-rc.d"
  sudo cp /etc/resolv.conf "$R/etc/resolv.conf"
  for d in proc sys dev dev/pts dev/shm; do
    [ -e "$R/$d" ] || sudo mkdir -p "$R/$d"
    mountpoint -q "$R/$d" 2>/dev/null || sudo mount --bind "/$d" "$R/$d" 2>/dev/null || true
  done
  sudo chroot "$R" $CH $APT update >>"$W/apt.log" 2>&1 \
    || { echo '::error::apt update 失败'; tail -20 "$W/apt.log"; exit 1; }
  say "apt update 完成"
) || exit $?

# ---------------------------------------------------------------------------
# 3) 桌面：ubuntu-minimal -> ubuntu-desktop
# ---------------------------------------------------------------------------
( set -uo pipefail
  say "[3/12] 装桌面（这一步最长）"
  t0=$(date +%s)
  # ubuntu-minimal：补 systemd-sysv / locales / init 这套底包里没有的
  sudo chroot "$R" $CH $APT install ubuntu-minimal >>"$W/apt.log" 2>&1 \
    || { echo '::error::ubuntu-minimal 安装失败'; tail -30 "$W/apt.log"; exit 1; }
  # ubuntu-desktop：全量 recommends；firefox/thunderbird 在命令行上排除
  # （"pkg-" 语法让 apt 即使被 recommends 也不会装它）
  sudo chroot "$R" $CH $APT install $DESKTOP_META \
      $(for p in $EXCLUDE_PKGS; do printf '%s- ' "$p"; done) >>"$W/apt.log" 2>&1 \
    || { echo '::error::桌面安装失败'; tail -40 "$W/apt.log"; exit 1; }

  # ISO 差额包：ubuntu-desktop 元包带不到的那批（file-roller/nano/gparted…）
  # 单独一次解析，装挂了日志里能直接看到是哪个包
  sudo chroot "$R" $CH $APT install --install-recommends $EXTRA_PKGS >>"$W/apt.log" 2>&1 \
    || { echo '::error::ISO 差额包安装失败'
         tail -40 "$W/apt.log"
         { echo; echo '## ISO 差额包安装失败'; echo '```'; tail -60 "$W/apt.log"; echo '```'; } >> "$REPORT"
         exit 1; }
  say "补装 ISO 差额 $(echo $EXTRA_PKGS | wc -w) 个"

  for p in $PURGE_PKGS; do
    sudo chroot "$R" $CH $APT purge "$p" >>"$W/apt.log" 2>&1 || true
  done
  say "桌面安装用时 $(( $(date +%s) - t0 ))s"
) || exit $?

# ---------------------------------------------------------------------------
# 4) 中文、时区、扩展管理器、deb 处理器
# ---------------------------------------------------------------------------
( set -uo pipefail
  say "[4/12] 中文化与桌面组件"
  sudo chroot "$R" $CH $APT install $LANG_PKGS $DESKTOP_EXTRA >>"$W/apt.log" 2>&1 \
    || { echo '::error::中文/桌面组件安装失败'; tail -30 "$W/apt.log"; exit 1; }

  printf 'zh_CN.UTF-8 UTF-8\nen_US.UTF-8 UTF-8\n' | sudo tee "$R/etc/locale.gen" >/dev/null
  sudo chroot "$R" $CH locale-gen >>"$W/apt.log" 2>&1 || true

  sudo tee "$R/etc/default/locale" >/dev/null <<EOF
LANG=$LANG_DEFAULT
LANGUAGE=zh_CN:zh
EOF
  echo "$TZ_DEFAULT" | sudo tee "$R/etc/timezone" >/dev/null
  sudo ln -sfn "/usr/share/zoneinfo/$TZ_DEFAULT" "$R/etc/localtime"
  sudo mkdir -p "$R/etc/skel/.config"
  echo "zh_CN" | sudo tee "$R/etc/skel/.config/user-dirs.locale" >/dev/null

  # 双击 deb 用 gdebi（App Center 的 mime 关联在各版本不稳，gdebi 是确定的）
  sudo mkdir -p "$R/etc/xdg"
  sudo tee "$R/etc/xdg/mimeapps.list" >/dev/null <<'EOF'
[Default Applications]
application/vnd.debian.binary-package=gdebi.desktop;
EOF
  say "locale=$LANG_DEFAULT tz=$TZ_DEFAULT"
) || exit $?

# ---------------------------------------------------------------------------
# 5) 拉 caihong deb，并决定 libcamera 冲突怎么处理
#
#    新版 caihong-libcamera 带 Replaces: libcamera0.7, gstreamer1.0-libcamera，
#    可以直接覆盖那两个同名文件；这时什么都不用摘，gnome-snapshot 也能留着
#    （它 Depends 于 gstreamer1.0-libcamera，摘包会把它一起带走）。
#    老版没有 Replaces，只能摘发行版栈——那是旧路径，报告里会标出来。
# ---------------------------------------------------------------------------
( set -uo pipefail
  say "[5/12] 拉 caihong deb"
  D="$W/debs"; mkdir -p "$D"
  if [ -z "${DEB_TAG:-}" ]; then
    DEB_TAG=$(curl -fsSL "https://github.com/$DEB_REPO/releases.atom" \
      | grep -oE '<id>tag:github.com,2008:Repository/[0-9]+/[^<]+' | head -1 | sed 's|.*/||')
  fi
  [ -n "$DEB_TAG" ] || { echo '::error::取不到 caihong deb tag'; exit 1; }
  say "deb tag = $DEB_TAG"

  curl -fsSL -H 'Accept: application/vnd.github+json' \
    "https://api.github.com/repos/$DEB_REPO/releases/tags/$DEB_TAG" -o "$W/rel.json" \
    || { echo '::error::取 release 失败'; exit 1; }
  python3 - "$W/rel.json" > "$D/urls.txt" <<'PYJSON'
import json, sys
r = json.load(open(sys.argv[1]))
for a in r.get("assets", []):
    if a.get("name", "").endswith(".deb"):
        print(a["browser_download_url"])
PYJSON
  [ "$(wc -l < "$D/urls.txt")" -ge 8 ] || { echo '::error::deb 资产数量异常'; exit 1; }
  while IFS= read -r u; do
    curl -fsSL --retry 2 -o "$D/$(basename "$u")" "$u" || { echo "::error::下载失败 $u"; exit 1; }
  done < "$D/urls.txt"

  LC_DEB=$(ls "$D"/caihong-libcamera_*.deb 2>/dev/null | head -1 || true)
  REPL=""
  [ -n "$LC_DEB" ] && REPL=$(dpkg-deb -f "$LC_DEB" Replaces 2>/dev/null || true)

  hdr "libcamera 冲突处理"
  if printf '%s' "$REPL" | grep -q 'gstreamer1.0-libcamera'; then
    rep "方式: deb 自带 Replaces，直接覆盖（不摘发行版包）"
    say "caihong-libcamera 已声明 Replaces，跳过摘包"
  else
    rep "方式: 无 Replaces，摘发行版 libcamera 栈（gnome-snapshot 会一起被移除）"
    say "caihong-libcamera 没有 Replaces，摘发行版栈"
    LCP=$(sudo chroot "$R" $CH dpkg-query -W -f='${Package}\n' 2>/dev/null | grep -E "$LIBCAMERA_RE" | tr '\n' ' ')
    if [ -n "$LCP" ]; then
      rep "purged: $LCP"
      sudo chroot "$R" $CH $APT purge $LCP >>"$W/apt.log" 2>&1 || say "摘除有警告（继续）"
    fi
  fi
  endh
) || exit $?

# ---------------------------------------------------------------------------
# 6) 装 caihong deb
# ---------------------------------------------------------------------------
( set -uo pipefail
  say "[6/12] 装 caihong deb"
  D="$W/debs"
  sudo mkdir -p "$R/opt/caihong"
  sudo cp "$D"/*.deb "$R/opt/caihong/"
  echo 'deb [trusted=yes] file:///opt/caihong ./' | sudo tee "$R/etc/apt/sources.list.d/caihong.list" >/dev/null
  sudo sh -c "cd '$R/opt/caihong' && dpkg-scanpackages -m . /dev/null 2>/dev/null | gzip -9c > Packages.gz"
  [ -s "$R/opt/caihong/Packages.gz" ] || { echo '::error::Packages.gz 生成失败'; exit 1; }

  IDX=$(zcat "$R/opt/caihong/Packages.gz")
  PKGS=""
  for p in $CAIHONG_PKGS $CAIHONG_OPTIONAL; do
    if printf '%s\n' "$IDX" | grep -qx "Package: $p"; then PKGS="$PKGS $p"; else say "跳过（索引无）: $p"; fi
  done
  say "安装:$PKGS"
  sudo chroot "$R" $CH $APT update -o Dir::Etc::sourcelist=/etc/apt/sources.list.d/caihong.list \
      -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0 >>"$W/apt.log" 2>&1 || true
  sudo chroot "$R" $CH $APT install --no-install-recommends $PKGS >>"$W/apt.log" 2>&1 \
    || { echo '::error::caihong deb 安装失败'; tail -40 "$W/apt.log"; { echo; echo '## 装包失败'; echo '```'; tail -60 "$W/apt.log"; echo '```'; } >> "$REPORT"; exit 1; }
) || exit $?

# ---------------------------------------------------------------------------
# 7) 第三方应用
# ---------------------------------------------------------------------------
( set -uo pipefail
  say "[7/12] 装第三方应用（APPS=$APPS）"
  : > "$W/third-list.txt"
  TD="$W/third"; rm -rf "$TD"; mkdir -p "$TD"

  # 先按选择下载/收集：apt 包留给 apt 解析，deb 落盘并校验
  APT_PKGS=""
  while IFS=$'\t' read -r name group kind value sha check; do
    case "$name" in ''|'#'*) continue ;; esac
    sel_has "$name" || continue
    case "$kind" in
      apt)
        APT_PKGS="$APT_PKGS $value"
        ;;
      deb)
        out="$TD/$name.deb"
        curl -fsSL --retry 3 -L -o "$out" "$value" || { echo "::error::$name 下载失败: $value"; exit 1; }
        if [ -n "${sha:-}" ] && [ "$sha" != "-" ]; then
          echo "$sha  $out" | sha256sum -c - || { echo "::error::$name sha256 不匹配"; exit 1; }
        fi
        echo "| $name | $group | deb | $(numfmt --to=iec "$(stat -c%s "$out")") | $(sha256sum "$out" | cut -c1-12) |" >> "$W/third-list.txt"
        ;;
      ext)
        ;; # 扩展在下面单独处理（要解包，不能跟着 deb 一起 dpkg -i）
    esac
  done < "$LOCK"

  if [ -n "$APT_PKGS" ]; then
    say "apt 来源:$APT_PKGS"
    sudo chroot "$R" $CH $APT install $APT_PKGS >>"$W/apt.log" 2>&1 \
      || { echo '::error::第三方 apt 包安装失败'; tail -30 "$W/apt.log"; exit 1; }
  fi

  if ls "$TD"/*.deb >/dev/null 2>&1; then
    sudo mkdir -p "$R/tmp/third"
    sudo cp "$TD"/*.deb "$R/tmp/third/"
    mapfile -t TPKG < <(cd "$TD" && ls *.deb | sed 's|^|/tmp/third/|')
    if ! sudo chroot "$R" $CH $APT install "${TPKG[@]}" >>"$W/apt.log" 2>&1; then
      { echo; echo '## 第三方 deb 安装失败'; echo '```'; tail -50 "$W/apt.log"; echo '```'; } >> "$REPORT"
      echo '::error::第三方 deb 安装失败'
      exit 1
    fi
    sudo rm -rf "$R/tmp/third"
  fi

  # 桌面扩展（kind=ext）：tar 包解到 check 指向的目录
  EX_DIR="$R/usr/share/gnome-shell/extensions"
  sudo mkdir -p "$EX_DIR"
  while IFS=$'\t' read -r name group kind value sha check; do
    case "$name" in ''|'#'*) continue ;; esac
    [ "$kind" = "ext" ] || continue
    sel_has "$name" || continue
    dest="${check#file:}"; dest="${dest%/metadata.json}"
    curl -fsSL --retry 3 -L -o "$W/$name.tgz" "$value" || { echo "::error::$name 下载失败: $value"; exit 1; }
    rm -rf "$W/$name.ext"; mkdir -p "$W/$name.ext"
    tar -xzf "$W/$name.tgz" -C "$W/$name.ext" --strip-components=1
    sudo rm -rf "$R$dest"
    sudo cp -a "$W/$name.ext" "$R$dest"
    echo "| $name | $group | ext | $(du -sh "$W/$name.ext" | cut -f1) | - |" >> "$W/third-list.txt"
  done < "$LOCK"

  # PAD-OSK 与 caihong-osk 功能重叠：只有选了 PAD-OSK 才停用旧的
  if sel_has pad-osk; then
    sudo rm -rf "$EX_DIR/caihong-osk@caihong.local"
    say "PAD-OSK 已选 → 停用 caihong-osk"
  else
    say "PAD-OSK 未选 → 保留 caihong-osk"
  fi

  hdr "第三方（本次选装）"
  if [ -s "$W/third-list.txt" ]; then
    rep "| 应用 | 分类 | 类型 | 大小 | sha256 |"
    rep "| --- | --- | --- | --- | --- |"
    cat "$W/third-list.txt" >> "$REPORT"
  else
    rep "（本次未选任何预装应用）"
  fi
  endh
) || exit $?

# ---------------------------------------------------------------------------
# 8) snap（App Center 等）：下载 .snap 落盘，首启离线安装
# ---------------------------------------------------------------------------
( set -uo pipefail
  if [ "$INSTALL_SNAPS" != "true" ]; then say "[8/12] 跳过 snap"; exit 0; fi
  say "[8/12] 准备 snap 离线包"
  command -v snap >/dev/null 2>&1 || { say "构建机没有 snap，跳过（镜像里 App Center 需联网首启）"; exit 0; }
  SD="$W/snaps"; mkdir -p "$SD"
  SNAP_LIST="core24 bare gnome-46-2404 gtk-common-themes mesa-2404 snapd snapd-desktop-integration snap-store desktop-security-center"
  for s in $SNAP_LIST; do
    ( cd "$SD" && snap download "$s" >/dev/null 2>&1 ) || say "下载失败: $s（跳过）"
  done
  if ls "$SD"/*.snap >/dev/null 2>&1; then
    sudo mkdir -p "$R/opt/caihong/snaps"
    sudo cp "$SD"/*.snap "$R/opt/caihong/snaps/"
    sudo tee "$R/usr/local/sbin/caihong-snap-seed" >/dev/null <<'EOS'
#!/bin/sh
# 首启离线安装随镜像带来的 snap（--dangerous 不需要断言）
set -u
D=/opt/caihong/snaps
[ -d "$D" ] || exit 0
for n in core24 bare gnome-46-2404 gtk-common-themes mesa-2404 snapd snapd-desktop-integration; do
  f=$(ls "$D"/${n}_*.snap 2>/dev/null | head -1) || true
  [ -n "${f:-}" ] && snap install --dangerous "$f" >>/var/log/caihong-snap.log 2>&1
done
for n in snap-store desktop-security-center; do
  f=$(ls "$D"/${n}_*.snap 2>/dev/null | head -1) || true
  [ -n "${f:-}" ] && snap install --dangerous "$f" >>/var/log/caihong-snap.log 2>&1
done
rm -rf "$D"
EOS
    sudo chmod 755 "$R/usr/local/sbin/caihong-snap-seed"
    sudo tee "$R/etc/systemd/system/caihong-snap-seed.service" >/dev/null <<'EOS'
[Unit]
Description=Caihong: install bundled snaps on first boot
After=snapd.service network-online.target
Wants=network-online.target
ConditionPathExists=/opt/caihong/snaps

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/caihong-snap-seed
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOS
    sudo chroot "$R" $CH systemctl enable caihong-snap-seed.service >>"$W/apt.log" 2>&1 || \
      sudo ln -sfn /etc/systemd/system/caihong-snap-seed.service "$R/etc/systemd/system/multi-user.target.wants/caihong-snap-seed.service"
    hdr "snap 离线包"
    ls -lh "$R/opt/caihong/snaps" | sed -n '2,20p' >> "$REPORT"
    endh
  fi
) || exit $?

# ---------------------------------------------------------------------------
# 9) 体积裁剪
# ---------------------------------------------------------------------------
( set -uo pipefail
  say "[9/12] 裁剪"
  if [ "$TRIM_DOCS" = "true" ]; then
    sudo rm -rf "$R"/usr/share/doc/* "$R"/usr/share/man/* "$R"/usr/share/info/* "$R"/usr/share/gtk-doc/*
    say "文档/man 已裁"
  fi
  if [ "$TRIM_LOCALES" = "true" ]; then
    sudo find "$R/usr/share/locale" -mindepth 1 -maxdepth 1 -type d \
      ! -name 'zh_CN' ! -name 'zh_TW' ! -name 'zh_HK' ! -name 'en*' ! -name 'C' -exec rm -rf {} + 2>/dev/null || true
    say "locale 已裁（保留 zh/en）"
  else
    say "locale 未裁"
  fi
  if [ "$TRIM_FIRMWARE" = "true" ]; then
    for v in nvidia intel mellanox realtek rtl_nic amdgpu i915; do
      sudo rm -rf "$R/usr/lib/firmware/$v" "$R/lib/firmware/$v" 2>/dev/null || true
    done
    say "非高通固件已裁"
  else
    say "固件未裁"
  fi
  sudo rm -rf "$R"/var/lib/apt/lists/* "$R"/var/cache/apt/archives/*.deb 2>/dev/null || true
  sudo find "$R" -name '__pycache__' -type d -prune -exec rm -rf {} + 2>/dev/null || true
  sudo rm -rf "$R/opt/caihong" 2>/dev/null || true
  say "rootfs $(sudo du -sh "$R" | cut -f1)"
) || exit $?

# ---------------------------------------------------------------------------
# 10) 账户与系统收尾
# ---------------------------------------------------------------------------
( set -uo pipefail
  say "[10/12] 账户与收尾"
  echo caihong | sudo tee "$R/etc/hostname" >/dev/null
  sudo truncate -s 0 "$R/etc/machine-id"
  printf 'PARTLABEL=linux / ext4 defaults 0 1\n' | sudo tee "$R/etc/fstab" >/dev/null

  if ! grep -q "^$USER_NAME:" "$R/etc/passwd"; then
    sudo chroot "$R" $CH useradd -m -u 1000 -s /bin/bash \
      -G sudo,video,render,audio,input,bluetooth,netdev,plugdev,adm "$USER_NAME" >>"$W/apt.log" 2>&1 \
      || say "useradd 失败"
    printf '%s:%s\n' "$USER_NAME" "$USER_PASS" | sudo chroot "$R" $CH chpasswd >>"$W/apt.log" 2>&1 || true
    printf 'root:%s\n' "$ROOT_PASS" | sudo chroot "$R" $CH chpasswd >>"$W/apt.log" 2>&1 || true
  fi

  # 扩展默认启用：按实际装进系统的扩展生成，不在脚本里写死 UUID
  #   pad-osk 装了但默认不启用（和 GNOME 自带触摸键盘会双弹，留给用户自己开）
  #   没装 pad-osk 时 caihong-osk 是唯一屏幕键盘，要留着启用
  if sel_has pad-osk; then EXCL='^(caihong-osk|pad-osk)$'; else EXCL='^$'; fi
  EXTS=$(find "$R/usr/share/gnome-shell/extensions" -maxdepth 2 -name metadata.json -printf '%h\n' 2>/dev/null \
         | xargs -r -n1 basename | grep -vE "$EXCL" | sed "s/.*/'&'/" | paste -sd, -)
  sudo mkdir -p "$R/etc/dconf/db/local.d"
  {
    echo '[org/gnome/desktop/input-sources]'
    echo "sources=$INPUT_SOURCES"
    if [ -n "$EXTS" ]; then
      echo '[org/gnome/shell]'
      echo "enabled-extensions=[$EXTS]"
    fi
  } | sudo tee "$R/etc/dconf/db/local.d/00-caihong" >/dev/null
  sudo chroot "$R" $CH dconf update >>"$W/apt.log" 2>&1 || say "dconf update 失败"

  sudo systemctl --root="$R" set-default graphical.target >>"$W/apt.log" 2>&1 || \
    sudo ln -sfn /usr/lib/systemd/system/graphical.target "$R/etc/systemd/system/default.target"
  sudo systemctl --root="$R" enable gdm3.service >>"$W/apt.log" 2>&1 || say "enable gdm3 失败（检查 unit 名）"

  sudo umount -lf "$R/dev/shm" 2>/dev/null || true
  sudo umount -lf "$R/dev/pts" 2>/dev/null || true
  sudo umount -lf "$R/dev" 2>/dev/null || true
  sudo umount -lf "$R/sys" 2>/dev/null || true
  sudo umount -lf "$R/proc" 2>/dev/null || true
  say "收尾完成"
) || exit $?

# ---------------------------------------------------------------------------
# 11) 验收
# ---------------------------------------------------------------------------
( set -uo pipefail
  say "[11/12] 验收"
  FAIL=0
  chk() {
    if eval "$2" >/dev/null 2>&1; then echo "| $1 | PASS |" >> "$REPORT"; echo "PASS $1"
    else echo "| $1 | **FAIL** |" >> "$REPORT"; echo "::error::$1"; FAIL=1; fi
  }
  { echo; echo '## 验收判据'; echo; echo '| 判据 | 结果 |'; echo '| --- | --- |'; } >> "$REPORT"

  chk "gnome-shell 可执行"      "test -x $R/usr/bin/gnome-shell"
  chk "gdm3 可执行"             "test -x $R/usr/sbin/gdm3 -o -x $R/usr/bin/gdm3"
  chk "gnome-shell 版本 50.x"   "sudo chroot $R env -i PATH=/usr/bin:/bin gnome-shell --version 2>/dev/null | grep -qE 'GNOME Shell 5[0-9]'"
  chk "无 firefox"              "! sudo chroot $R env -i PATH=/usr/bin:/bin dpkg -l firefox | grep -q '^ii'"
  chk "无 thunderbird"          "! sudo chroot $R env -i PATH=/usr/bin:/bin dpkg -l thunderbird | grep -q '^ii'"
  chk "无发行版内核"             "! test -e $R/boot/vmlinuz"
  chk "无 pyqt6"                "! sudo chroot $R env -i PATH=/usr/bin:/bin dpkg -l python3-pyqt6 | grep -q '^ii'"
  chk "控制中心 GUI"            "test -x $R/usr/local/bin/caihong-control-center-adw"
  chk "caihong-ctl 后端"        "test -x $R/usr/local/bin/caihong-ctl -o -x $R/usr/bin/caihong-ctl"
  chk "扩展管理器"               "test -x $R/usr/bin/extension-manager"
  chk "gdebi（双击 deb）"        "test -f $R/usr/share/applications/gdebi.desktop -a -x $R/usr/bin/gdebi-gtk"
  chk "默认中文 locale"          "grep -q '^LANG=zh_CN.UTF-8' $R/etc/default/locale"
  chk "时区上海"                 "grep -qx Asia/Shanghai $R/etc/timezone"
  chk "账户 uid 1000"            "grep -q ^$USER_NAME:x:1000: $R/etc/passwd"
  chk "fstab PARTLABEL"          "grep -qx 'PARTLABEL=linux / ext4 defaults 0 1' $R/etc/fstab"
  chk "default.target graphical" "readlink -f $R/etc/systemd/system/default.target | grep -q graphical.target"
  chk "dpkg 数据库"              "test -s $R/var/lib/dpkg/status"
  # 元包依赖闭包：抓「我们摘了某个被 Depends 的包」这类事故（例如摘 libcamera 连带 gnome-snapshot）
  chk "依赖闭包完整"             "sudo chroot $R env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin apt-get check"

  # ISO 差额包（extra-pkgs.txt）：聚合断言，缺哪个写进报告
  MISS_X=""
  for p in $EXTRA_PKGS; do
    sudo chroot "$R" env -i PATH=/usr/bin:/bin dpkg -l "$p" 2>/dev/null | grep -q '^ii' || MISS_X="$MISS_X $p"
  done
  chk "ISO 差额包齐全（$(echo $EXTRA_PKGS | wc -w) 个）" "test -z '$MISS_X'"
  [ -z "$MISS_X" ] || rep "差额包缺失:$MISS_X"

  # 预装应用：按 lock 的 check 字段逐条断言，只查本次选中的
  while IFS=$'\t' read -r a_name a_group a_kind a_value a_sha a_check; do
    case "$a_name" in ''|'#'*) continue ;; esac
    sel_has "$a_name" || continue
    case "$a_check" in
      dpkg:*) chk "应用 $a_name" "sudo chroot $R env -i PATH=/usr/bin:/bin dpkg -l ${a_check#dpkg:} | grep -q '^ii'" ;;
      file:*) chk "应用 $a_name" "test -f $R${a_check#file:}" ;;
    esac
  done < "$LOCK"

  # 只有选了 PAD-OSK 才要求 caihong-osk 被移除；没选则要求它还在
  if sel_has pad-osk; then
    chk "caihong-osk 已移除" "! test -d $R/usr/share/gnome-shell/extensions/caihong-osk@caihong.local"
  else
    chk "caihong-osk 保留"   "test -d $R/usr/share/gnome-shell/extensions/caihong-osk@caihong.local"
  fi

  { echo; echo '## 树内事实'; echo '```'
    echo "gnome-shell: $(sudo chroot "$R" env -i PATH=/usr/bin:/bin gnome-shell --version 2>/dev/null || echo '?')"
    echo "dpkg 包数:   $(grep -c '^Package:' $R/var/lib/dpkg/status 2>/dev/null || echo 0)"
    echo "rootfs 体积: $(sudo du -sh $R 2>/dev/null | cut -f1)"
    echo '```'; } >> "$REPORT"

  [ "$FAIL" = "0" ] || echo '::error::有断言未通过，见报告'
) || true

# ---------------------------------------------------------------------------
# 12) 产物
# ---------------------------------------------------------------------------
if [ "$STAGE" = "g2" ]; then
( set -uo pipefail
  say "[12/12] g2 出 ext4 验证"
  RAW="$W/rootfs.raw"
  USED=$(sudo du -sx --block-size=1 "$R" | awk 'NR==1{print $1}')
  BYTES=$(( (USED * 13 / 10 + 268435455) / 268435456 * 268435456 ))
  [ "$BYTES" -lt "$MIN_FS_BYTES" ] && BYTES=$MIN_FS_BYTES
  rm -f "$RAW"; truncate -s "$BYTES" "$RAW"
  sudo mkfs.ext4 -q -F -L linux -m 0 -E lazy_itable_init=0,lazy_journal_init=0 -d "$R" "$RAW" \
    || { echo '::error::mkfs 失败'; exit 1; }
  sudo e2fsck -fn "$RAW" > "$W/fsck.log" 2>&1 || { echo '::error::e2fsck 不通过'; tail -20 "$W/fsck.log"; exit 1; }
  hdr "ext4"
  rep "raw : $(numfmt --to=iec "$BYTES")"
  rep "fsck: OK"
  endh
) || exit $?
fi

if [ "$STAGE" = "g3" ]; then
( set -uo pipefail
  say "[12/12] g3 打包"
  RAW="$W/rootfs.raw"; SP="$W/rootfs.sparse.img"
  USED=$(sudo du -sx --block-size=1 "$R" | awk 'NR==1{print $1}')
  BYTES=$(( (USED * 13 / 10 + 268435455) / 268435456 * 268435456 ))
  [ "$BYTES" -lt "$MIN_FS_BYTES" ] && BYTES=$MIN_FS_BYTES
  rm -f "$RAW" "$SP"; truncate -s "$BYTES" "$RAW"
  sudo mkfs.ext4 -q -F -L linux -m 0 -E lazy_itable_init=0,lazy_journal_init=0 -d "$R" "$RAW" \
    || { echo '::error::mkfs 失败'; exit 1; }
  sudo e2fsck -fy "$RAW" > "$W/fsck-fy.log" 2>&1 || true
  sudo e2fsck -fn "$RAW" > "$W/fsck-fn.log" 2>&1 || { echo '::error::e2fsck -fn 非 0'; tail -20 "$W/fsck-fn.log"; exit 1; }
  FSTATE=$(sudo dumpe2fs -h "$RAW" 2>/dev/null | sed -n 's/^Filesystem state:[[:space:]]*//p')
  [ "${FSTATE:-}" = "clean" ] || { echo "::error::文件系统状态不是 clean（$FSTATE）"; exit 1; }
  img2simg "$RAW" "$SP" || { echo '::error::img2simg 失败'; exit 1; }

  NAME="caihong-ubuntu-${RELEASE}-gnome-base-rootfs.ext4.sparse.img"
  rm -f "$OUT_DIR"/"$NAME"* "$OUT_DIR"/SHA256SUMS.base
  t0=$(date +%s)
  zstd -"$IMG_ZSTD_LEVEL" -T0 -f -o "$W/img.zst" "$SP" || { echo '::error::zstd 失败'; exit 1; }
  say "压缩用时 $(( $(date +%s) - t0 ))s"
  split -b "$PART_SIZE" -d -a 2 "$W/img.zst" "$OUT_DIR/$NAME.zst.part-"
  ( cd "$OUT_DIR" && sha256sum "$NAME"*.zst.part-* > SHA256SUMS.base )
  hdr "产物"
  rep "raw    : $(numfmt --to=iec "$BYTES")"
  rep "zstd   : level $IMG_ZSTD_LEVEL"
  rep "packed : $(du -sh "$OUT_DIR" | cut -f1)"
  endh
  ls -lh "$OUT_DIR"
) || exit $?
fi

if [ "$STAGE" = "g3" ] && [ "$PUBLISH" = "true" ]; then
( set -uo pipefail
  GH_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
  REPO="${GITHUB_REPOSITORY:-ABC9118/OnePlus-Pad-Pro-DualBoot}"
  STAMP=$(date -u +%Y%m%d-%H%M%S)
  TAG="base-${RELEASE//./}-gnome-${STAMP:9}"
  NOTES="GNOME 变体 · ubuntu-base ${RELEASE} 路线\n\n"
  NOTES="$NOTES- GNOME $( $R/usr/bin/gnome-shell --version 2>/dev/null | awk '{print $3}' )\n"
  NOTES="$NOTES- 账户 $USER_NAME（uid 1000，sudo）\n"
  NOTES="$NOTES- 默认 zh_CN.UTF-8 / Asia/Shanghai / ibus 拼音\n"
  NOTES="$NOTES- 合并：cat *.zst.part-* | zstd -d | simg2img - linux.img\n"
  gh release create "$TAG" "$OUT_DIR"/*.zst.part-* "$OUT_DIR/SHA256SUMS.base" \
    --repo "$REPO" --title "GNOME 26.04 base $STAMP" --notes "$(printf '%b' "$NOTES")" \
    || { echo '::error::发布失败'; exit 1; }
) || exit $?
fi

say "完成"
