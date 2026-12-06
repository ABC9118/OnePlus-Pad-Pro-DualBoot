#!/usr/bin/env python3
# 一次性：KDE 线（main.yml）的 chpasswd 早于改名执行，rootfs 里此刻只有 ubuntu，
# 于是 chpasswd 对 chen 报 "Authentication token manipulation error"（main.yml #47）。
# 改法：目标用户不存在时落到 ubuntu —— usermod -l 不动 /etc/shadow 的密码哈希，
# 改名后 chen 沿用同一份，不需要在改名后再设一次密码。
# 用完即删（由 patch-kde-accounts.yml 调一次）。
p = ".github/workflows/main.yml"
s = open(p).read()

old = r"""          printf '%s:%s\nroot:%s\n' "$IN_USER_NAME" "$IN_USER_PW" "$IN_ROOT_PW" \
            | sudo chroot /var/cache/ubuntu_kde_build chpasswd"""

new = r"""          # KDE 线此刻 rootfs 里只有 ubuntu：改名由 pack 阶段的 rename_user.sh 做，
          # usermod -l 不动 shadow 里的密码哈希，所以先给 ubuntu 设密码，改名后 chen 沿用同一份。
          TARGET="$IN_USER_NAME"
          if ! sudo chroot /var/cache/ubuntu_kde_build id -u "$TARGET" >/dev/null 2>&1; then
            echo "rootfs 里暂无 $TARGET，改给 ubuntu 设密码（pack 阶段改名后自动沿用）"
            TARGET=ubuntu
          fi
          printf '%s:%s\nroot:%s\n' "$TARGET" "$IN_USER_PW" "$IN_ROOT_PW" \
            | sudo chroot /var/cache/ubuntu_kde_build chpasswd"""

if "TARGET=\"$IN_USER_NAME\"" in s:
    print("已打过补丁，跳过")
elif old not in s:
    raise SystemExit("未找到目标片段，放弃（main.yml 可能已被改动）")
else:
    open(p, "w").write(s.replace(old, new, 1))
    print("已打补丁：chpasswd 目标用户按 rootfs 实况回落到 ubuntu")
