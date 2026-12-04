#!/bin/bash
# 由 ops-tools 的 patch 命令在 runner 上执行（仓库根目录）。
# GITHUB_TOKEN 没有 workflows 权限，推不了 .github/workflows/ 变更，只改 scripts/。
set -uo pipefail
R=ops/patch-report.txt
: > "$R"
fail=0
say() { echo "--- $* ---" >> "$R"; }
echo "HEAD $(git rev-parse --short HEAD)" >> "$R"

say "fix heal to unconditional"
{
python3 - <<'PY'
p = 'scripts/p26/pack_and_verify.sh'
s = open(p).read()
orig = s

old = '''if [ ! -c /dev/null ] || [ ! -w /dev/null ]; then
    rm -f /dev/null
    mknod -m 666 /dev/null c 1 3
fi
ls -l /dev/null'''

new = '''# 无条件重建：本脚本以 root 跑，[ -w /dev/null ] 对 root 恒真，
# 所以按 -w 判断会漏修——而真正做重定向的是非 root 的 runner shell，
# /dev/null 一旦不是 666 就会 “Permission denied”（#41/#43 都死在这）。
rm -f /dev/null
mknod -m 666 /dev/null c 1 3 || true
chmod 666 /dev/null || true
ls -l /dev/null'''

if old in s:
    s = s.replace(old, new, 1)
    print('replaced (cleanup block)')
else:
    # 兼容：旧版插在 PACK_MNT 后的 heal 块
    old2 = '''if [ ! -c /dev/null ] || [ ! -w /dev/null ]; then
    rm -f /dev/null
    mknod -m 666 /dev/null c 1 3
fi'''
    if old2 in s:
        s = s.replace(old2, new, 1)
        print('replaced (inline heal)')
    else:
        raise SystemExit('ERR: 找不到 heal 块')

open(p, 'w').write(s)
print('changed:', s != orig)
PY
} >> "$R" 2>&1 || { echo 'BLOCK patch FAILED' >> "$R"; fail=1; }

say "verify"
{ bash -n scripts/p26/pack_and_verify.sh && echo 'bash -n pack ok'; } >> "$R" 2>&1 \
  || { echo '语法错' >> "$R"; fail=1; }
U=$(grep -c 'mknod -m 666 /dev/null c 1 3 || true' scripts/p26/pack_and_verify.sh || true)
echo "unconditional_heal=$U" >> "$R"
[ "$U" -ge 1 ] || { echo 'heal 未改成无条件' >> "$R"; fail=1; }

say "diffstat"
git --no-pager diff --stat scripts/ >> "$R" 2>&1 || true
say "result fail=$fail"
exit 0
