#!/usr/bin/env python3
"""把 .github/workflows/build-gnome-image.yml 的 step 换成独立 shell 脚本。

用途：P4「抽产线」——workflow 只留编排，逻辑落到 scripts/prod/*.sh。
原则：逐字搬运，只做 `${{ }}` → shell 变量的替换，不改判断、路径、参数、顺序。

用法：
    python3 scripts/prod/gen_gnome_script.py [src.yml] [out.sh]
默认 src=.github/workflows/build-gnome-image.yml, out=scripts/prod/build_rootfs_gnome.sh
"""
import sys

import yaml

# 精确字符串替换（不用正则）：旧 workflow 里的写法是固定的，带一个空格。
SUBS = [
    ("${{ inputs.stage }}", "$STAGE"),
    ("${{ inputs.iso_url }}", "$ISO_URL"),
    ("${{ inputs.stack_standard }}", "$STACK_STANDARD"),
    ("${{ inputs.deb_tag }}", "$DEB_TAG"),
    ("${{ inputs.publish }}", "$PUBLISH"),
    ("${{ steps.iso.outputs.url }}", "$ISO_RESOLVED_URL"),
    ("${{ steps.iso.outputs.name }}", "$ISO_NAME"),
    ("${{ steps.iso.outputs.sha }}", "$ISO_SHA"),
    ("${{ github.token }}", "${GH_TOKEN:-$GITHUB_TOKEN}"),
    ("${{ github.repository }}", "$GITHUB_REPOSITORY"),
]

HEAD = r'''#!/usr/bin/env bash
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

'''

CASE_BLOCK = '''case "$STAGE" in
  g3) REPORT="${REPORT:-ops/g3-report.md}" ;;
  *)  REPORT="${REPORT:-ops/g2-report.md}" ;;
esac
export REPORT

echo "stage=$STAGE iso_url=${ISO_URL:-<默认>} standard=$STACK_STANDARD deb_tag=${DEB_TAG:-<空>} publish=$PUBLISH"'''


def sub(text):
    for needle, repl in SUBS:
        text = text.replace(needle, repl)
    if "${{" in text:
        raise SystemExit("有未替换的表达式，先补 SUBS")
    return text


ACNT_EXACT = [
    ('sudo rm -rf "$R/home/ubuntu"', 'sudo rm -rf "$R/home/$USER_NAME"'),
    ("""sudo sed -i '/^ubuntu:/d' "$R/$f\"""", 'sudo sed -i "/^$USER_NAME:/d" "$R/$f"'),
    ("""if ! grep -q '^ubuntu:' "$R/etc/passwd"; then""", 'if ! grep -q "^$USER_NAME:" "$R/etc/passwd"; then'),
    ('adm ubuntu >>"$LOG"', 'adm "$USER_NAME" >>"$LOG"'),
    ('echo "ubuntu:ubuntu" | sudo chroot', "printf '%s:%s\\n' \"$USER_NAME\" \"$USER_PASS\" | sudo chroot"),
    ('echo "root:root" | sudo chroot', "printf 'root:%s\\n' \"$ROOT_PASS\" | sudo chroot"),
    ("""chk "ubuntu 用户 uid 1000"    "grep -q '^ubuntu:x:1000:' $R/etc/passwd\"""",
     'chk "$USER_NAME 用户 uid 1000" "grep -q ^$USER_NAME:x:1000: $R/etc/passwd"'),
    ("""chk "ubuntu 在 sudo 组"       "grep -q '^sudo:.*ubuntu' $R/etc/group\"""",
     'chk "$USER_NAME 在 sudo 组" "grep -q ^sudo:.*$USER_NAME $R/etc/group"'),
    ("""chk "ubuntu 有密码条目"       "sudo grep -q '^ubuntu:' $R/etc/shadow\"""",
     'chk "$USER_NAME 有密码条目" "sudo grep -q ^$USER_NAME: $R/etc/shadow"'),
    ("""chk "ubuntu 密码非空非锁"     "! sudo grep -qE '^ubuntu:[*!]' $R/etc/shadow\"""",
     'chk "$USER_NAME 密码非空非锁" "! sudo grep -qE ^$USER_NAME:[*!] $R/etc/shadow"'),
    ("""chk "ubuntu 家目录存在"       "test -d $R/home/ubuntu\"""",
     'chk "$USER_NAME 家目录存在" "test -d $R/home/$USER_NAME"'),
    ("grep -q '^ubuntu:'", "grep -q ^$USER_NAME:"),
    ("grep '^ubuntu:'", "grep ^$USER_NAME:"),
    ("""- 账户 ubuntu/ubuntu（uid 1000，sudo 组），root/root\\n""",
     """- 账户 $USER_NAME（uid 1000，sudo 组，密码见构建输入）+ root\\n"""),
]
ACNT_SKIP = ('REF_DIR=', 'DEFAULT_ISO=', 'NAME="caihong-', '"$OUT_DIR"/caihong-', 'cdimage.ubuntu.com')


def apply_account(text):
    for a, b in ACNT_EXACT:
        text = text.replace(a, b)
    out = []
    for line in text.split("\n"):
        out.append(line if any(m in line for m in ACNT_SKIP) else line.replace("ubuntu", "$USER_NAME"))
    return "\n".join(out)


def build(src, out):
    doc = yaml.safe_load(open(src))
    steps = doc["jobs"]["build"]["steps"]
    body = []

    for idx, step in enumerate(steps):
        name = step.get("name") or ""
        run = step.get("run") or ""
        if idx == 0 or not run.strip():
            continue  # 第 0 个是 actions/checkout，已在 workflow 里
        cond = step.get("if") or ""
        env = step.get("env") or {}
        run = sub(run)

        if name.startswith("确定报告路径"):
            # 原来是写 GITHUB_ENV，脚本里直接赋值
            run = CASE_BLOCK
        if name.startswith("解析 ISO"):
            # 原来是写 GITHUB_OUTPUT，跨 step 传值改成落一个 env 文件
            run = run.replace('echo "url=$URL" >> "$GITHUB_OUTPUT"',
                              'echo "ISO_RESOLVED_URL=$URL" >> "$RUNNER_TEMP/iso.env"')
            run = run.replace('echo "name=$NAME" >> "$GITHUB_OUTPUT"',
                              'echo "ISO_NAME=$NAME" >> "$RUNNER_TEMP/iso.env"')
            run = run.replace('echo "sha=$WANT" >> "$GITHUB_OUTPUT"',
                              'echo "ISO_SHA=$WANT" >> "$RUNNER_TEMP/iso.env"')
        # 断言 step 末尾只是把结果写 GITHUB_OUTPUT，不影响 job 结论
        run = run.replace('echo "fail=$FAIL" >> "$GITHUB_OUTPUT"', "")
        run = run.replace("${IN_URL:-$REF_DIR/$DEFAULT_ISO}",
                          "${ISO_URL:-$REF_DIR/$DEFAULT_ISO}")

        pre = ['%s="%s"' % (k, sub(str(v))) for k, v in env.items()]
        if name.startswith("下载并校验 ISO") or name.startswith("挂载 ISO"):
            pre = []  # 这几个值由 iso.env 提供，不要再写死

        lines = [
            "# ---------------------------------------------------------------------------",
            "# step: %s%s" % (name, ("   (原始 if: %s)" % cond) if cond else ""),
            "# ---------------------------------------------------------------------------",
            "(",
        ]
        lines += pre
        lines.append(run.rstrip("\n"))
        lines.append(") || exit $?")
        if "iso.env" in run:
            # iso.env 是上一 step 写在文件里的，source 出来的是 ISO_* 名字；
            # 挂载/下载这些 step 用的是裸 NAME/URL/WANT，这里在父 shell 映射一份（subshell 继承）
            lines.append('. "$RUNNER_TEMP/iso.env"')
            lines.append('NAME="$ISO_NAME"; URL="$ISO_RESOLVED_URL"; WANT="$ISO_SHA"; export NAME URL WANT')
        text = "\n".join(lines)

        if cond == "inputs.stage == 'g3'":
            text = 'if [ "$STAGE" = "g3" ]; then\n' + text + "\nfi"
        elif cond == "inputs.stage == 'g2'":
            text = 'if [ "$STAGE" = "g2" ]; then\n' + text + "\nfi"
        elif cond == "inputs.stage == 'g3' && inputs.publish == 'true'":
            text = 'if [ "$STAGE" = "g3" ] && [ "$PUBLISH" = "true" ]; then\n' + text + "\nfi"
        elif cond and cond != "always()":
            raise SystemExit("未识别的 if 条件: %r（step %s）" % (cond, name))
        body.append(text + "\n")

    content = HEAD + "\n" + apply_account("\n".join(body))
    with open(out, "w") as f:
        f.write(content)
    print("%s -> %s, %d 行" % (src, out, len(content.splitlines())))


if __name__ == "__main__":
    src = sys.argv[1] if len(sys.argv) > 1 else ".github/workflows/build-gnome-image.yml"
    out = sys.argv[2] if len(sys.argv) > 2 else "scripts/prod/build_rootfs_gnome.sh"
    build(src, out)
