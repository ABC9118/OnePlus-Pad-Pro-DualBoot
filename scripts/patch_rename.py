#!/usr/bin/env python3
# 一次性：把「改名调用」插到两个 pack 脚本的 mkfs 之前（scripts/ 下，GITHUB_TOKEN 可写）
INS = '''# ---- 普通用户名（main.yml 的 USER_NAME；非 ubuntu 时在打镜像前改名）----
if [ "${USER_NAME:-ubuntu}" != "ubuntu" ]; then
    bash "$(dirname "$0")/../rename_user.sh" "$ROOTFS" "$USER_NAME"
fi

'''
for p in ['scripts/p26/pack_and_verify.sh', 'scripts/legacy/fast_pack_and_verify.sh']:
    s = open(p).read()
    if 'rename_user.sh' in s:
        print('已有，跳过', p); continue
    a = 'mkfs.ext4 -q -F -L linux -m 0 \\\n'
    assert a in s, '缺少 mkfs 锚点：' + p
    s = s.replace(a, INS + a, 1)
    open(p, 'w').write(s)
    print('patched', p)
