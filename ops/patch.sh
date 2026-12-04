#!/bin/bash
# 由 ops-tools 的 patch 命令在 runner 上执行（仓库根目录）。
# GITHUB_TOKEN 没有 workflows 权限，推不了 .github/workflows/ 变更，
# 所以这里只改 scripts/。
set -uo pipefail
R=ops/patch-report.txt
: > "$R"
fail=0
say() { echo "--- $* ---" >> "$R"; }

echo "HEAD $(git rev-parse --short HEAD)" >> "$R"

# ---------------------------------------------------------------- compress 步骤的兜底
# compress 阶段只靠 zstd，不碰 /dev；但为了不依赖 chroot 阶段留下的状态，
# 在 compress 入口处就把 chroot 挂载解开 + 修好 /dev/null。
say "harden compress entry"
{
python3 - <<'PY'
p = 'scripts/p26/pack_and_verify.sh'
s = open(p).read()
orig = s

# 1) 收尾：解挂 chroot 挂载点 + 修回宿主 /dev/null。
#    workflow 的 “Free space before upload” 会 sudo rm -rf /var/cache/ubuntu_kde_build，
#    里面 dev/pts 若还挂着，rm 会报 Operation not permitted（#42）。
mark = '# ---- END OF pack_and_verify: cleanup ----'
if mark not in s:
    s = s.rstrip('\n') + '''

# ---- END OF pack_and_verify: cleanup ----
# 本脚本在 chroot 里跑过 deb postinst，可能把宿主 /dev/null 改坏；
# 同时把 chroot 的设备挂载点解干净，让 workflow 能直接 rm -rf 构建树。
for _m in "$ROOTFS/dev/pts" "$ROOTFS/dev" "$ROOTFS/sys" "$ROOTFS/proc"; do
    [ -n "${_m:-}" ] && umount -lf "$_m" || true
done
if [ ! -c /dev/null ] || [ ! -w /dev/null ]; then
    rm -f /dev/null
    mknod -m 666 /dev/null c 1 3
fi
ls -l /dev/null
'''

# 2) 把上次插在 PACK_MNT 后的 heal 块改成注释掉（避免双保险反而掩盖问题）
old = '''# heal host /dev/null（chroot 里跑的 postinst 会把它改坏，
# 否则后续 Publish release 步骤里 gh 连 git 都起不来）
if [ ! -c /dev/null ] || [ ! -w /dev/null ]; then
    rm -f /dev/null
    mknod -m 666 /dev/null c 1 3
fi'''
if old in s:
    s = s.replace(old, '''# （heal 已移到文件末尾，统一收尾）''', 1)

open(p, 'w').write(s)
print('changed:', s != orig)
PY
} >> "$R" 2>&1 || { echo 'BLOCK patch FAILED' >> "$R"; fail=1; }

say "verify"
{ bash -n scripts/p26/pack_and_verify.sh && echo 'bash -n pack ok'; } >> "$R" 2>&1 \
  || { echo 'pack 语法错' >> "$R"; fail=1; }
C=$(grep -c 'END OF pack_and_verify: cleanup' scripts/p26/pack_and_verify.sh || true)
echo "cleanup_block=$C" >> "$R"
[ "$C" -ge 1 ] || { echo 'cleanup 块未写入' >> "$R"; fail=1; }

say "diffstat"
git --no-pager diff --stat >> "$R" 2>&1 || true
say "result fail=$fail"
exit 0
