#!/usr/bin/env bash
# ============================================================================
# 四条产线之四的落地脚本：把 dist/ 下的产物汇总成一个 Release。
#
# 调用方（04-release.yml）只负责下载 artifact 到 dist/<kind>/，其余全在这里：
#   1. 平坦化到 out/，同名即报错（两个桌面产出同名卷 = 分不清谁是谁）
#   2. 单资产 1900M 上限（GitHub Release 2 GiB 硬限，超了必须分卷）
#   3. 出 SHA256SUMS.release
#   4. 写 RELEASE_NOTES.md（资产表 + 账号 + 刷机命令）
#   5. 建/更新 release
#
# 环境变量：
#   RELEASE_TAG  必填，留空由调用方算
#   USER_NAME    默认 ubuntu，只写进说明
#   DIST         默认 dist；OUT 默认 out
#   GH_TOKEN     建 release 需要
# ============================================================================
set -euo pipefail

RELEASE_TAG="${RELEASE_TAG:?RELEASE_TAG 必填}"
USER_NAME="${USER_NAME:-ubuntu}"
DIST="${DIST:-dist}"
OUT="${OUT:-out}"

[ -d "$DIST" ] || { echo "::error::没有产物目录 $DIST"; exit 1; }

# ---- 1) 平坦化 + 查重 ------------------------------------------------
rm -rf "$OUT"; mkdir -p "$OUT"
while IFS= read -r -d '' f; do
  b="$(basename "$f")"
  case "$b" in
    SHA256SUMS*|RELEASE_NOTES.md|BOOT-INFO.txt) continue ;;
  esac
  if [ -e "$OUT/$b" ]; then
    echo "::error::资产重名：$b（来自 $f），两个桌面产出了同名文件，无法区分"
    exit 1
  fi
  cp "$f" "$OUT/$b"
done < <(find "$DIST" -type f -print0)
[ -n "$(ls -A "$OUT")" ] || { echo "::error::$OUT 里没有资产"; exit 1; }

# ---- 2) 单资产体积上限 -----------------------------------------------
BIG="$(find "$OUT" -maxdepth 1 -type f -size +1900M -print || true)"
if [ -n "$BIG" ]; then
  echo "::error::以下资产超过 1900M（GitHub Release 单文件 2 GiB 上限），必须先分卷："
  echo "$BIG"
  exit 1
fi

# ---- 3) 校验和 -------------------------------------------------------
( cd "$OUT" && find . -maxdepth 1 -type f ! -name 'RELEASE_NOTES.md' -print0 \
    | sort -z | xargs -0 sha256sum > SHA256SUMS.release )

# ---- 4) 说明 ---------------------------------------------------------
{
  echo "# $RELEASE_TAG"
  echo
  echo "一加平板 Pro（caihong / OPD2404 / SM8650）四产线汇总构建："
  echo "01 rootfs（GNOME，可选 KDE）+ 02 boot（boot.img）+ 03 APK。"
  echo
  echo "## 资产"
  echo
  echo "| 文件 | 用途 |"
  echo "| --- | --- |"
  for f in "$OUT"/caihong-ubuntu26-gnome-rootfs*.part-*; do
    [ -e "$f" ] || continue
    printf '| `%s` | GNOME rootfs 分卷（zstd） |\n' "$(basename "$f")"
  done
  for f in "$OUT"/caihong-ubuntu26-rootfs*.part-*; do
    [ -e "$f" ] || continue
    printf '| `%s` | KDE rootfs 分卷（zstd） |\n' "$(basename "$f")"
  done
  if [ -e "$OUT/caihong-boot-linux.img" ]; then
    echo '| `caihong-boot-linux.img` | Android boot v2（内核 + dtb，header_version=2） |'
  fi
  for f in "$OUT"/CaihongSwitcher-*.apk; do
    [ -e "$f" ] || continue
    printf '| `%s` | 双系统切换 APK |\n' "$(basename "$f")"
  done
  echo '| `SHA256SUMS.release` | 以上全部资产的校验和 |'
  echo
  echo "## 账号"
  echo
  printf -- '- 普通用户：`%s`\n' "$USER_NAME"
  echo "- 密码在构建时指定，不写进说明。"
  echo
  echo "## 刷机"
  echo
  echo "分卷先 cat 再解压，直接写 linux 分区："
  echo
  echo '```'
  echo 'cat caihong-ubuntu26-gnome-rootfs.ext4.sparse.img.zst.part-* \'
  echo '  | zstd -d \'
  echo '  | sudo dd of=/dev/block/by-name/linux bs=4M'
  echo '```'
  echo
  echo '校验：`sha256sum -c SHA256SUMS.release`。'
  echo
  echo "构建来源：${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/actions/runs/${GITHUB_RUN_ID:-}"
} > "$OUT/RELEASE_NOTES.md"

echo "--- 资产清单 ---"
ls -lh "$OUT"

# ---- 5) 发版 ---------------------------------------------------------
mapfile -t ASSETS < <(find "$OUT" -maxdepth 1 -type f ! -name 'RELEASE_NOTES.md' -print | sort)
if gh release view "$RELEASE_TAG" >/dev/null 2>&1; then
  echo "release $RELEASE_TAG 已存在，覆盖资产并改说明"
  gh release upload "$RELEASE_TAG" "${ASSETS[@]}" --clobber
  gh release edit "$RELEASE_TAG" --notes-file "$OUT/RELEASE_NOTES.md"
else
  gh release create "$RELEASE_TAG" "${ASSETS[@]}" \
    --title "Caihong $RELEASE_TAG" \
    --notes-file "$OUT/RELEASE_NOTES.md"
fi
echo "https://github.com/${GITHUB_REPOSITORY}/releases/tag/$RELEASE_TAG"
