#!/usr/bin/env bash
# ============================================================================
# 四条产线之四的落地脚本 v2：dist/ 汇总 → 压缩分卷 → 校验和 → 说明渲染 → 发版。
#
# 调用方（04-release.yml）负责把各 artifact 下载到 dist/<kind>/，其余全在这里：
#   1. 平坦化到 out/，同名即报错（两个桌面产出同名卷 = 分不清谁是谁）
#      同时把对外卷名里的 ubuntu 商标去掉（caihong-ubuntu26-* → caihong-2604-*）
#   1b. 把 LICENSE / NOTICE / THIRD-PARTY-NOTICES.md / SOURCES.md 一并放进资产
#      （二进制分发时 GPL 要求随附许可与源码获取声明）
#   2. rootfs 大文件统一处理：sparse 原图 → zstd 压缩；单文件 >1800M → .part-NN 分卷
#      （GitHub Release 单文件 2 GiB 硬限，1800M 留了余量）
#   3. 出 SHA256SUMS.release
#   4. 按 scripts/prod/release-notes.template.md 渲染 RELEASE_NOTES.md
#      （占位符 {{RELEASE_TITLE}}/{{NOTES_EXTRA}}/{{ASSET_TABLE}}/{{KSHIM_VER}}/{{USER_NAME}}）
#   5. 建/更新 release（DRAFT=true 走草稿）
#
# 环境变量：
#   RELEASE_TAG    必填，留空由调用方算
#   RELEASE_TITLE  默认 Caihong <tag>
#   NOTES_EXTRA    多行文本，追加在标题下（写「本次修了什么」）
#   USER_NAME      默认 caihong，只写进说明
#   DIST           默认 dist；OUT 默认 out；TEMPLATE 默认仓内模板
#   DRAFT          true = 草稿 release
#   GH_TOKEN       建 release 需要
# ============================================================================
set -euo pipefail

RELEASE_TAG="${RELEASE_TAG:?RELEASE_TAG 必填}"
RELEASE_TITLE="${RELEASE_TITLE:-Caihong $RELEASE_TAG}"
NOTES_EXTRA="${NOTES_EXTRA:-}"
USER_NAME="${USER_NAME:-caihong}"
DIST="${DIST:-dist}"
OUT="${OUT:-out}"
DRAFT="${DRAFT:-false}"
TEMPLATE="${TEMPLATE:-scripts/prod/release-notes.template.md}"
SPLIT_BYTES=$((1800 * 1024 * 1024))
LIMIT_BYTES=$((1900 * 1024 * 1024))

die() { echo "::error::$*" >&2; exit 1; }

# 对外卷名去商标：内部变体名（2604-kde-deb 等）与构建脚本里的默认名一律不动，
# 只在发布这一步换成不带 Canonical 商标的名字。改这里不影响任何构建产物与断言。
public_name() {
  case "$1" in
    caihong-ubuntu26-*) echo "caihong-2604-${1#caihong-ubuntu26-}" ;;
    caihong-ubuntu24-*) echo "caihong-2404-${1#caihong-ubuntu24-}" ;;
    *) echo "$1" ;;
  esac
}

[ -d "$DIST" ] || die "没有产物目录 $DIST"
[ -f "$TEMPLATE" ] || die "缺说明模板 $TEMPLATE"
command -v zstd    >/dev/null || die "缺 zstd"
command -v python3 >/dev/null || die "缺 python3"

# ---- 1) 平坦化 + 查重 ------------------------------------------------
rm -rf "$OUT"; mkdir -p "$OUT"
while IFS= read -r -d '' f; do
  b="$(public_name "$(basename "$f")")"
  case "$b" in
    SHA256SUMS*|RELEASE_NOTES.md|BOOT-INFO.txt) continue ;;  # 工件自带的同名文件不进 release
  esac
  if [ -e "$OUT/$b" ]; then
    die "资产重名：$b（来自 $f），两个产线产出同名文件无法区分"
  fi
  cp "$f" "$OUT/$b"
done < <(find "$DIST" -type f -print0)
[ -n "$(ls -A "$OUT")" ] || die "$OUT 里没有资产"

# ---- 1b) 许可与源码声明：随二进制一起分发 -----------------------------
# 只拷仓库根目录的这几份；缺失不报错（本地试跑时可以没有）。
for n in LICENSE NOTICE THIRD-PARTY-NOTICES.md SOURCES.md; do
  if [ -f "$n" ]; then
    cp "$n" "$OUT/$n"
  else
    echo "::warning::缺 $n，本次 release 不附该文件"
  fi
done

# ---- 2) rootfs 大文件：先压 zstd，再切 1800M 分卷 --------------------
shopt -s nullglob
for f in "$OUT"/caihong-*-rootfs*.ext4.sparse.img; do
  echo "压缩：$(basename "$f")"
  zstd -q -T0 -f --rm "$f"
done
for f in "$OUT"/caihong-*-rootfs*.zst; do
  sz="$(stat -c %s "$f")"
  if [ "$sz" -gt "$SPLIT_BYTES" ]; then
    echo "分卷：$(basename "$f")（$((sz / 1024 / 1024)) MiB → part-00…）"
    split -b "$SPLIT_BYTES" -d -a 2 "$f" "$f.part-"
    rm -f "$f"
  fi
done
shopt -u nullglob

# ---- 3) 单资产体积红线 -----------------------------------------------
BIG="$(find "$OUT" -maxdepth 1 -type f -size "+${LIMIT_BYTES}c" -print || true)"
if [ -n "$BIG" ]; then
  echo "::error::以下资产超过 1900M（GitHub Release 单文件 2 GiB 上限）："
  echo "$BIG"
  exit 1
fi

# ---- 4) 校验和 -------------------------------------------------------
( cd "$OUT" && find . -maxdepth 1 -type f ! -name 'RELEASE_NOTES.md' -print0 \
    | sort -z | xargs -0 sha256sum > SHA256SUMS.release )

# ---- 5) kshim 版本号（从 boot_kshim-<VER>.img 提取）------------------
KSHIM_VER=""
for f in "$OUT"/boot_kshim-*.img; do
  [ -e "$f" ] || continue
  b="$(basename "$f")"
  KSHIM_VER="${b#boot_kshim-}"
  KSHIM_VER="${KSHIM_VER%.img}"
  break
done

# ---- 6) 说明渲染 ------------------------------------------------------
export NOTES_EXTRA
python3 - "$OUT" "$TEMPLATE" "$RELEASE_TAG" "$RELEASE_TITLE" "$KSHIM_VER" "$USER_NAME" <<'PYEOF'
import glob
import os
import sys

out, template, tag, title, kshim_ver, user = sys.argv[1:7]
notes_extra = os.environ.get("NOTES_EXTRA", "").strip()

rows = []
covered = set()
def add(pattern, desc):
    for p in sorted(glob.glob(os.path.join(out, pattern))):
        name = os.path.basename(p)
        rows.append((name, desc))
        covered.add(name)

add("boot_kshim-*.img",        "带 kShimC 中文启动菜单的 Android boot（刷 boot 分区）")
add("ARMADA_BOOT-*.img",       "Linux 内核 + DTB 的 ext4 启动分区镜像（1 GiB）")
add("caihong-*-rootfs*.part-*", "rootfs 切片（zstd 压缩 + Android sparse）")
add("caihong-*-rootfs*.zst",   "rootfs 镜像（zstd 压缩 + Android sparse，未分卷）")
add("CaihongSwitcher-*.apk",       "开机菜单遥控器（改默认项/语言/倒计时）")
add("CaihongSwitcher-*.apk.sha256", "APK 校验文件")
add("THIRD-PARTY-NOTICES.md",  "第三方组件许可清单")
add("SOURCES.md",              "对应源码获取（GPL/AGPL 义务）")
add("NOTICE",                  "来源与致谢")
add("LICENSE",                 "本仓库许可（GPL-3.0）")
for name in sorted(os.listdir(out)):
    if name in covered or name in ("RELEASE_NOTES.md", "SHA256SUMS.release"):
        continue
    rows.append((name, "其它资产"))

if not any("rootfs" in n for n, _ in rows):
    print("::warning::资产里没有任何 rootfs 切片", file=sys.stderr)

table = "| 文件 | 说明 |\n| --- | --- |\n"
if rows:
    table += "\n".join("| `%s` | %s |" % (n, d) for n, d in rows)
else:
    table += "|（无）| |"

text = open(template, encoding="utf-8").read()
for key, val in (
    ("{{RELEASE_TITLE}}", title or ("Caihong " + tag)),
    ("{{NOTES_EXTRA}}", notes_extra),
    ("{{ASSET_TABLE}}", table),
    ("{{KSHIM_VER}}", kshim_ver or "<VER>"),
    ("{{USER_NAME}}", user),
):
    text = text.replace(key, val)
# NOTES_EXTRA 为空时清掉占位留下的空行堆叠
if not notes_extra:
    text = text.replace("# " + (title or ("Caihong " + tag)) + "\n\n\n",
                        "# " + (title or ("Caihong " + tag)) + "\n\n")

with open(os.path.join(out, "RELEASE_NOTES.md"), "w", encoding="utf-8") as fh:
    fh.write(text)
print("说明渲染完成（kshim 版本：%s，资产 %d 项）" % (kshim_ver or "无", len(rows)))
PYEOF

echo "--- 资产清单 ---"
ls -lh "$OUT"

# ---- 7) 发版 ---------------------------------------------------------
mapfile -t ASSETS < <(find "$OUT" -maxdepth 1 -type f ! -name 'RELEASE_NOTES.md' -print | sort)
if gh release view "$RELEASE_TAG" >/dev/null 2>&1; then
  echo "release $RELEASE_TAG 已存在，覆盖资产并改说明"
  gh release upload "$RELEASE_TAG" "${ASSETS[@]}" --clobber
  gh release edit "$RELEASE_TAG" --title "$RELEASE_TITLE" --notes-file "$OUT/RELEASE_NOTES.md"
else
  if [ "$DRAFT" = "true" ]; then
    gh release create "$RELEASE_TAG" "${ASSETS[@]}" \
      --title "$RELEASE_TITLE" --notes-file "$OUT/RELEASE_NOTES.md" --draft
  else
    gh release create "$RELEASE_TAG" "${ASSETS[@]}" \
      --title "$RELEASE_TITLE" --notes-file "$OUT/RELEASE_NOTES.md"
  fi
fi
echo "https://github.com/${GITHUB_REPOSITORY:-ABC9118/OnePlus-Pad-Pro-DualBoot}/releases/tag/$RELEASE_TAG"
