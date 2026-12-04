#!/bin/bash
# 由 ops-tools 的 patch 命令在 runner 上执行（仓库根目录）。
# 注意：GITHUB_TOKEN 没有 workflows 权限，push 包含 .github/workflows 变更的
# commit 会被 “refusing to allow ... without workflows permission” 拒掉（#3），
# 所以这里一律不碰 workflow 文件，只改 scripts/。
set -uo pipefail
R=ops/patch-report.txt
: > "$R"
fail=0
say() { echo "--- $* ---" >> "$R"; }

say "env"
git rev-parse --short HEAD >> "$R" 2>&1

# ---------------------------------------------------------------- pack_and_verify.sh
say "patch pack_and_verify.sh"
{
python3 - <<'PY'
p = 'scripts/p26/pack_and_verify.sh'
s = open(p).read()
orig = s
old = '    mount --bind /dev "$ROOTFS/dev" 2>/dev/null || true'
if old not in s and 'mount --bind /dev/pts' not in s:
    raise SystemExit('ERR: 两个锚点都不在（脚本可能已改过）')
if old in s:
    new = '''    # 不再 bind 宿主 /dev：chroot 里的 deb postinst 会把宿主 /dev/null 改成不可写，
    # 之后 workflow 里所有 >/dev/null 都 Permission denied（#41 发布步骤死在这）。
    # 沿用 build_rootfs.sh 造好的最小设备集，缺了才补。
    [ -c "$ROOTFS/dev/null" ]    || mknod -m 666 "$ROOTFS/dev/null" c 1 3 || true
    [ -c "$ROOTFS/dev/urandom" ] || mknod -m 666 "$ROOTFS/dev/urandom" c 1 9 || true
    [ -d "$ROOTFS/dev/pts" ]     || install -d -m 0755 "$ROOTFS/dev/pts"
    mount --bind /dev/pts "$ROOTFS/dev/pts" 2>/dev/null || true'''
    s = s.replace(old, new, 1)
old2 = 'umount "$PACK_MNT"'
if old2 not in s:
    raise SystemExit('ERR: 找不到 umount PACK_MNT')
if 'heal host /dev/null' not in s:
    s = s.replace(old2, old2 + '''

# heal host /dev/null（chroot 里跑的 postinst 会把它改坏，
# 否则后续 Publish release 步骤里 gh 连 git 都起不来）
if [ ! -c /dev/null ] || [ ! -w /dev/null ]; then
    rm -f /dev/null
    mknod -m 666 /dev/null c 1 3
fi''', 1)
open(p, 'w').write(s)
print('changed:', s != orig)
PY
} >> "$R" 2>&1 || { echo 'BLOCK pack FAILED' >> "$R"; fail=1; }

# ---------------------------------------------------------------- 校验
say "verify"
{ bash -n scripts/p26/pack_and_verify.sh && echo 'bash -n pack ok'; } >> "$R" 2>&1 \
  || { echo 'pack 语法错' >> "$R"; fail=1; }
B=$(grep -c 'mount --bind /dev "' scripts/p26/pack_and_verify.sh || true)
H=$(grep -c 'heal host /dev/null' scripts/p26/pack_and_verify.sh || true)
echo "bind_dev=$B heal=$H" >> "$R"
[ "$B" -eq 0 ] || { echo 'bind /dev 未移除' >> "$R"; fail=1; }
[ "$H" -ge 1 ] || { echo 'heal 未写入' >> "$R"; fail=1; }

say "diffstat"
git --no-pager diff --stat >> "$R" 2>&1 || true
say "result fail=$fail"
exit 0
