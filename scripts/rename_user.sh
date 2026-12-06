#!/usr/bin/env bash
# 把默认用户 ubuntu 改名成指定名字（KDE 线的 main.yml 用；GNOME 线在 useradd 时直接用变量，不走这里）
#
# 用法：rename_user.sh <rootfs 目录> <新用户名>
# 调用时机：pack 脚本里、所有 fix 之后、mkfs 之前——早于 fix 会被后面的
#           /home/ubuntu 写入覆盖，晚于 mkfs 就进不了镜像。
set -euo pipefail

R="${1:?用法: rename_user.sh <rootfs> <新用户名>}"
NEW="${2:?缺新用户名}"
OLD=ubuntu

[ "$NEW" = "$OLD" ] && { echo "用户名就是 ubuntu，不改"; exit 0; }
case "$NEW" in
  ""|*[!a-z0-9_-]*|[0-9-]*)
    echo "::error::用户名非法：$NEW（只许小写字母/数字/下划线/连字符，且不能数字或连字符开头）"; exit 1 ;;
esac
case "$NEW" in root|daemon|bin|sys|sync|games|man|lp|mail|news|uucp|proxy|www-data|backup|list|irc|gnats|nobody)
    echo "::error::$NEW 是系统保留名"; exit 1 ;;
esac
if chroot "$R" id -u "$NEW" >/dev/null 2>&1; then
  echo "用户 $NEW 已存在，跳过改名"
  exit 0
fi
chroot "$R" id -u "$OLD" >/dev/null 2>&1 \
  || { echo "::error::rootfs 里没有 $OLD 用户，无法改名"; exit 1; }

# 1) 改名 + 搬家目录（-m 会把 /home/ubuntu 挪到 /home/$NEW，属主按 uid 保留）
chroot "$R" usermod -l "$NEW" -d "/home/$NEW" -m "$OLD"
# 2) 同名私有组一起改（passwd 里记的是 gid，改组名不影响归属）
if chroot "$R" getent group "$OLD" >/dev/null; then
  chroot "$R" groupmod -n "$NEW" "$OLD"
fi

# 3) 文本里写死 /home/ubuntu 的引用（.desktop 的 Exec、systemd 单元、kscreen 配置等）
if [ -d "$R/home/$NEW" ]; then
  grep -rl --binary-files=without-match "/home/ubuntu" \
    "$R/etc" "$R/usr/share" "$R/home/$NEW" 2>/dev/null | while read -r f; do
    sed -i "s#/home/ubuntu#/home/$NEW#g" "$f"
  done
fi

# 4) gdm 自动登录（GNOME 线会把这条删掉，KDE 线若存在就跟着改名）
for f in "$R/etc/gdm3/custom.conf" "$R/etc/gdm3/daemon.conf"; do
  [ -f "$f" ] && sed -i "s/^[[:space:]]*AutomaticLogin=.*/AutomaticLogin=$NEW/" "$f"
done

# 5) sudoers.d 里按名字授权的那几行
for f in "$R"/etc/sudoers.d/*; do
  [ -f "$f" ] && sed -i "s/\bubuntu\b/$NEW/g" "$f"
done

chroot "$R" id "$NEW"
echo "已把默认用户 ubuntu 改名为 $NEW（家目录 /home/$NEW）"
