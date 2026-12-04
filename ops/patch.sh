#!/bin/bash
# 由 ops-tools 的 patch 命令在 runner 上执行（仓库根目录）。
# 所有块都容错，结果写进 ops/patch-report.txt 随 commit 回传，
# 这样即使某段报错也能拿到 traceback（沙箱侧看不到 Actions 日志）。
set -uo pipefail
R=ops/patch-report.txt
: > "$R"
fail=0

say() { echo "--- $* ---" >> "$R"; }

say "env"
python3 --version >> "$R" 2>&1
python3 -c 'import yaml; print("pyyaml ok")' >> "$R" 2>&1 || echo 'pyyaml 缺失（不依赖它）' >> "$R"

# ---------------------------------------------------------------- main.yml
say "patch main.yml"
{
python3 - <<'PY'
p = '.github/workflows/main.yml'
s = open(p).read()
orig = s
heal = '''      # rootfs / pack 阶段在 chroot 里跑 deb postinst 时，会把宿主的 /dev/null 改成
      # 不可写（#41 发布步骤就死在这：line 23: /dev/null: Permission denied，
      # 连 gh 调 git 都起不来）。发布前兼底修回 char 1:3 / 666。
      - name: Heal /dev/null
        run: |
          if [ ! -c /dev/null ] || [ ! -w /dev/null ]; then
            sudo rm -f /dev/null
            sudo mknod -m 666 /dev/null c 1 3
          fi
          ls -l /dev/null
          test -w /dev/null

'''
if 'Heal /dev/null' not in s:
    anchor = '      - name: Publish GitHub release'
    if anchor not in s:
        raise SystemExit('ERR: 找不到 Publish 步骤')
    s = s.replace(anchor, heal + anchor, 1)
before = s
s = s.replace('if gh release view "$TAG" >/dev/null 2>&1; then',
              'if gh release view "$TAG" > /tmp/relcheck.log 2>&1; then')
open(p, 'w').write(s)
print('changed:', s != orig, '| relcheck:', s != before)
PY
} >> "$R" 2>&1 || { echo 'BLOCK main.yml FAILED' >> "$R"; fail=1; }

# ---------------------------------------------------------------- pack_and_verify.sh
say "patch pack_and_verify.sh"
{
python3 - <<'PY'
p = 'scripts/p26/pack_and_verify.sh'
s = open(p).read()
orig = s
old = '    mount --bind /dev "$ROOTFS/dev" 2>/dev/null || true'
if old not in s:
    raise SystemExit('ERR: 找不到 mount --bind /dev')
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

# heal host /dev/null（chroot 里跑的 postinst 会把它改坏）
if [ ! -c /dev/null ] || [ ! -w /dev/null ]; then
    rm -f /dev/null
    mknod -m 666 /dev/null c 1 3
fi''', 1)
open(p, 'w').write(s)
print('changed:', s != orig)
PY
} >> "$R" 2>&1 || { echo 'BLOCK pack FAILED' >> "$R"; fail=1; }

# ---------------------------------------------------------------- 校验（不依赖 pyyaml）
say "verify"
{ bash -n scripts/p26/pack_and_verify.sh && echo 'bash -n pack ok'; } >> "$R" 2>&1 || { echo 'pack 语法错' >> "$R"; fail=1; }
{ bash -n scripts/build_rootfs.sh && echo 'bash -n build ok'; } >> "$R" 2>&1 || { echo 'build 语法错' >> "$R"; fail=1; }
H=$(grep -c 'Heal /dev/null' .github/workflows/main.yml || true)
P=$(grep -c 'Publish GitHub release' .github/workflows/main.yml || true)
B=$(grep -c 'mount --bind /dev "' scripts/p26/pack_and_verify.sh || true)
echo "Heal=$H Publish=$P bind_dev=$B" >> "$R"
[ "$H" -ge 1 ] || { echo 'Heal 未写入' >> "$R"; fail=1; }
[ "$B" -eq 0 ] || { echo 'bind /dev 未移除' >> "$R"; fail=1; }

say "diffstat"
git --no-pager diff --stat >> "$R" 2>&1 || true
say "result fail=$fail"
exit 0
