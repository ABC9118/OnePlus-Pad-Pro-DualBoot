#!/bin/bash
# 由 ops-tools 的 patch 命令在 runner 上执行（仓库根目录）
set -euo pipefail

# ---------------------------------------------------------------- main.yml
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
    assert anchor in s, 'main.yml: 找不到 Publish 步骤'
    s = s.replace(anchor, heal + anchor, 1)

# 发布步骤本身不再依赖 /dev/null（Heal 在前，但双保险）
before = s
s = s.replace('if gh release view "$TAG" >/dev/null 2>&1; then',
              'if gh release view "$TAG" > /tmp/relcheck.log 2>&1; then')
print('main.yml changed:', s != orig, '| release-check 改写:', s != before)
open(p, 'w').write(s)
PY

# ---------------------------------------------------------------- pack_and_verify.sh
python3 - <<'PY'
p = 'scripts/p26/pack_and_verify.sh'
s = open(p).read()
orig = s

old = '    mount --bind /dev "$ROOTFS/dev" 2>/dev/null || true'
assert old in s, 'pack_and_verify.sh: 找不到 mount --bind /dev'
new = '''    # 不再 bind 宿主 /dev：chroot 里的 deb postinst 会把宿主 /dev/null 改成不可写，
    # 之后 workflow 里所有 >/dev/null 都 Permission denied（#41 发布步骤死在这）。
    # 沿用 build_rootfs.sh 造好的最小设备集，缺了才补。
    [ -c "$ROOTFS/dev/null" ]    || mknod -m 666 "$ROOTFS/dev/null" c 1 3 || true
    [ -c "$ROOTFS/dev/urandom" ] || mknod -m 666 "$ROOTFS/dev/urandom" c 1 9 || true
    [ -d "$ROOTFS/dev/pts" ]     || install -d -m 0755 "$ROOTFS/dev/pts"
    mount --bind /dev/pts "$ROOTFS/dev/pts" 2>/dev/null || true'''
s = s.replace(old, new, 1)

old2 = 'umount "$PACK_MNT"'
assert old2 in s, 'pack_and_verify.sh: 找不到 umount "$PACK_MNT"'
if 'heal host /dev/null' not in s:
    s = s.replace(old2, old2 + '''

# heal host /dev/null（chroot 里跑的 postinst 会把它改坏）
if [ ! -c /dev/null ] || [ ! -w /dev/null ]; then
    rm -f /dev/null
    mknod -m 666 /dev/null c 1 3
fi''', 1)

open(p, 'w').write(s)
print('pack_and_verify.sh changed:', s != orig)
PY

# ---------------------------------------------------------------- 校验
bash -n scripts/p26/pack_and_verify.sh && echo 'bash -n pack ok'
bash -n scripts/build_rootfs.sh && echo 'bash -n build_rootfs ok'
python3 - <<'PY'
import yaml
d = yaml.safe_load(open('.github/workflows/main.yml'))
found = []
for jid, job in d['jobs'].items():
    for st in job.get('steps', []):
        if st.get('name') in ('Heal /dev/null', 'Publish GitHub release'):
            found.append((jid, st['name']))
print('命中步骤:', found)
assert any(n == 'Heal /dev/null' for _j, n in found), 'Heal 步骤没进去'
assert any(n == 'Publish GitHub release' for _j, n in found), 'Publish 步骤没了'
print('yaml ok')
PY
grep -n "mount --bind /dev " scripts/p26/pack_and_verify.sh || echo 'bind /dev 已移除'
