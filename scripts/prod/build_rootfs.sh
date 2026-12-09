#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# rootfs 统一入口（02-build-rootfs.yml 只调这一个脚本）
#
# 三个变体：
#   2604-gnome-base  ubuntu-base + ubuntu-desktop 元包（最快，10 min）
#   2604-gnome-iso   拆官方 26.04.1 桌面 ISO 的 squashfs（45 min）
#   2604-kde-deb     26.04 + KDE Plasma 6，dpkg 装配（60-70 min，真机未验）
#
# 为什么有这一层：三个变体的底包、账号、预装应用、产物命名以前分散在
# main.yml / 01-build-rootfs.yml / 01b 三处，04 只能靠字符串猜资产名。
# 这里统一成：
#   caihong-<variant>-rootfs.ext4.sparse.img.zst.part-*
#   ops/report-<variant>.md
#
# 入参（环境变量）
#   VARIANT          必填
#   SERIES/RELEASE   底包 codename / 版本（如 resolute / 26.04.1）
#   USER_NAME/USER_PASS/ROOT_PASS
#   APPS             直接给选择；不给则由下面 9 个 APP_* 布尔拼出来
#   APP_GHOSTTY ... APP_CLIPBOARD   9 个预装应用开关（true/false）
#   EXT_EXT_MGR / EXT_GDEBI          桌面工具
#   TRIM_DOCS / TRIM_LOCALES / TRIM_FIRMWARE
#   DEB_TAG          2604-kde-deb 取 caihong-debs 的 tag（留空=最新）
#   CC_SWITCH_PAGE   控制中心是否带「启动菜单」页
#   STAGE / ISO_URL / STACK_STANDARD  仅 gnome-iso
#   OUT_DIR          产物目录（默认 $RUNNER_TEMP/out）
# ---------------------------------------------------------------------------
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$HERE"

VARIANT="${VARIANT:?需要 VARIANT（2604-gnome-base / 2604-gnome-iso / 2604-kde-deb）}"
SERIES="${SERIES:-resolute}"
RELEASE="${RELEASE:-26.04.1}"
USER_NAME="${USER_NAME:-caihong}"
USER_PASS="${USER_PASS:-caihong}"
ROOT_PASS="${ROOT_PASS:-root}"
OUT_DIR="${OUT_DIR:-${RUNNER_TEMP:-/tmp}/out}"
DEB_TAG="${DEB_TAG:-}"
CC_SWITCH_PAGE="${CC_SWITCH_PAGE:-true}"
PLATFORM_REPO="${PLATFORM_REPO:-https://github.com/Osilvfe/caihong-linux-rootfs.git}"

mkdir -p "$OUT_DIR"
REPORT="$HERE/ops/report-${VARIANT}.md"

say() { printf '\n=== %s ===\n' "$*"; }
die() { echo "::error::$*"; exit 1; }

# ---------------------------------------------------------------------------
# 9 个勾选框 → APPS 字符串（workflow 只传布尔，拼接逻辑只在这里）
# ---------------------------------------------------------------------------
resolve_apps() {
  if [ -n "${APPS:-}" ]; then echo "$APPS"; return; fi
  local any=0 s="" pair id var v
  for pair in \
    ghostty:APP_GHOSTTY micro:APP_MICRO vscode:APP_VSCODE chrome:APP_CHROME \
    onlyoffice:APP_ONLYOFFICE flclash:APP_FLCLASH spark-store:APP_SPARK_STORE \
    pad-osk:APP_PAD_OSK clipboard-indicator:APP_CLIPBOARD; do
    id="${pair%%:*}"; var="${pair#*:}"
    eval "v=\${$var:-}"
    [ -n "$v" ] && any=1
    [ "$v" = "true" ] && s="$s,$id"
  done
  if [ "$any" = 0 ]; then echo "all"; else echo "${s#,}"; fi
}
APPS_RESOLVED="$(resolve_apps)"
export APPS="$APPS_RESOLVED"

{
  echo "# rootfs 构建报告 · $VARIANT"
  echo
  echo '```'
  echo "variant  : $VARIANT"
  echo "series   : $SERIES $RELEASE"
  echo "user     : $USER_NAME"
  echo "apps     : $APPS"
  echo "cc-switch: $CC_SWITCH_PAGE"
  echo "deb tag  : ${DEB_TAG:-<latest>}"
  echo '```'
} > "$REPORT"

# ---------------------------------------------------------------------------
# 变体分发
# ---------------------------------------------------------------------------
case "$VARIANT" in
  2604-gnome-base)
    say "2604-gnome-base → build_rootfs_base.sh"
    SERIES="$SERIES" RELEASE="$RELEASE" \
      USER_NAME="$USER_NAME" USER_PASS="$USER_PASS" ROOT_PASS="$ROOT_PASS" \
      APPS="$APPS" DEB_TAG="$DEB_TAG" \
      EXT_EXT_MGR="${EXT_EXT_MGR:-true}" EXT_GDEBI="${EXT_GDEBI:-true}" \
      TRIM_DOCS="${TRIM_DOCS:-true}" TRIM_LOCALES="${TRIM_LOCALES:-true}" TRIM_FIRMWARE="${TRIM_FIRMWARE:-true}" \
      CC_SWITCH_PAGE="$CC_SWITCH_PAGE" \
      OUT_DIR="$OUT_DIR" REPORT="$REPORT" \
      bash scripts/prod/build_rootfs_base.sh
    ;;

  2604-gnome-iso)
    say "2604-gnome-iso → build_rootfs_gnome.sh"
    # 该脚本自带发布/分卷与内置应用清单；这里只把命名与报告对齐
    STAGE="${STAGE:-g3}" \
      ISO_URL="${ISO_URL:-}" STACK_STANDARD="${STACK_STANDARD:-false}" \
      DEB_TAG="$DEB_TAG" PUBLISH=false \
      USER_NAME="$USER_NAME" USER_PASS="$USER_PASS" ROOT_PASS="$ROOT_PASS" \
      bash scripts/prod/build_rootfs_gnome.sh
    mkdir -p "$OUT_DIR"
    shopt -s nullglob
    for f in deploy/gnome/*; do cp -f "$f" "$OUT_DIR/"; done
    shopt -u nullglob
    {
      echo
      echo "> gnome-iso 的预装应用沿用脚本内置清单（9 个全装），"
      echo "> 勾选框暂不生效，批次 4 接入 scripts/prod/install_apps.sh 后统一。"
    } >> "$REPORT"
    ;;

  2604-kde-deb)
    say "2604-kde-deb → p26/build_rootfs.sh（deb 装配）"
    # 1) 底包
    mkdir -p deploy/rootfs
    BASE_TARBALL="${BASE_TARBALL:-$HERE/deploy/rootfs/ubuntu-base-${RELEASE}-base-arm64.tar.gz}"
    if [ ! -s "$BASE_TARBALL" ]; then
      URL="https://cdimage.ubuntu.com/ubuntu-base/releases/${RELEASE}/release/"
      BASE="$(curl -fsSL "$URL" | grep -oE "ubuntu-base-[0-9.]+-base-arm64\.tar\.gz" | sort -u | tail -1)"
      [ -n "$BASE" ] || die "cdimage 上找不到 ubuntu-base $RELEASE"
      curl -fL --retry 3 -o "$BASE_TARBALL" "$URL$BASE" || die "底包下载失败"
    fi
    say "底包 $(ls -lh "$BASE_TARBALL" | awk '{print $5}')"

    # 2) caihong deb + boot 镜像（与内核包同源）
    mkdir -p dist
    if [ -n "$DEB_TAG" ]; then TAG="$DEB_TAG"; else
      TAG="$(gh release list --repo ABC9118/caihong-debs --limit 1 --json tagName --jq '.[0].tagName')"
    fi
    [ -n "$TAG" ] || die "取不到 caihong-debs 的 Release"
    say "deb 来源：caihong-debs $TAG"
    gh release download "$TAG" --repo ABC9118/caihong-debs --pattern '*.deb' --dir dist --clobber \
      || die "deb 下载失败"
    echo "deb tag : $TAG（$(ls -1 dist/*.deb | wc -l) 个）" >> "$REPORT"

    # 3) 平台仓（pack 阶段要取 DBus policy / caihong 脚本）
    [ -d caihong-linux-rootfs ] || git clone --depth=1 "$PLATFORM_REPO" caihong-linux-rootfs \
      || die "平台仓克隆失败"

    # 4) 装配（脚本内部固定 /var/cache/ubuntu_kde_build）
    sudo -E BASE_TARBALL="$BASE_TARBALL" DEB_DIR="$PWD/dist" \
      bash scripts/p26/build_rootfs.sh

    # 5) 账号：先改名再设密码（顺序错了 chpasswd 会打到不存在的用户）
    sudo bash scripts/rename_user.sh /var/cache/ubuntu_kde_build "$USER_NAME" || die "改名失败"
    for pw in "$USER_PASS" "$ROOT_PASS"; do
      case "$pw" in *:*|*[[:cntrl:]]*) die "密码不能含冒号或控制字符" ;; esac
    done
    printf '%s:%s\nroot:%s\n' "$USER_NAME" "$USER_PASS" "$ROOT_PASS" \
      | sudo chroot /var/cache/ubuntu_kde_build chpasswd || die "设置密码失败"

    # 6) 预装应用（KDE 不装 GNOME 扩展）
    ROOTFS=/var/cache/ubuntu_kde_build APPS="$APPS" REPORT="$REPORT" \
      SKIP_EXT=true BROWSER_FALLBACK=true WITH_EXT_MGR=false WITH_GDEBI="${EXT_GDEBI:-true}" \
      APT_LISTS_READY=true \
      bash scripts/prod/install_apps.sh || die "预装应用失败"

    # 7) 功能开关
    sudo mkdir -p /var/cache/ubuntu_kde_build/etc/caihong
    printf '{"switch_page": %s}\n' "$CC_SWITCH_PAGE" \
      | sudo tee /var/cache/ubuntu_kde_build/etc/caihong/features.json >/dev/null

    # 8) 打包 + 校验（pack_and_verify 自带 e2fsck / LABEL=linux / verify）
    SPARSE_OUT="$OUT_DIR/caihong-2604-kde-rootfs.ext4.sparse.img" \
      bash scripts/pack_rootfs.sh || die "打包/校验失败"
    ;;

  *)
    die "未知 VARIANT: $VARIANT（合法值：2604-gnome-base / 2604-gnome-iso / 2604-kde-deb）"
    ;;
esac

# ---------------------------------------------------------------------------
# 产物统一命名 + 报告收尾
# ---------------------------------------------------------------------------
say "整理产物"
shopt -s nullglob
for f in "$OUT_DIR"/*rootfs*; do
  b="$(basename "$f")"
  case "$b" in
    "caihong-${VARIANT}-rootfs"*) continue ;;   # 已经是对的名字
  esac
  # 各实现的原名各不相同（caihong-ubuntu-26.04.1-gnome-base-rootfs… /
  # caihong-ubuntu26-gnome-rootfs…），统一成 caihong-<variant>-rootfs<后缀>
  suffix="${b#*rootfs}"
  mv -f "$f" "$OUT_DIR/caihong-${VARIANT}-rootfs${suffix}"
done
shopt -u nullglob

{
  echo
  echo "## 产物"
  echo '```'
  ls -lh "$OUT_DIR" | tail -n +2 || true
  echo '```'
} >> "$REPORT"

say "完成：$VARIANT"
