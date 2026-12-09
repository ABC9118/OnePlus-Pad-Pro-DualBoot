# rootfs 构建报告 · 2604-kde-deb

```
variant  : 2604-kde-deb
series   : resolute 26.04.1
user     : caihong
apps     : ghostty,micro,vscode,chrome,onlyoffice,flclash,spark-store,pad-osk,clipboard-indicator
cc-switch: true
deb tag  : <latest>
```
deb tag : apt-0.20261209.1（18 个）

**中断**：第 149 行，命令 ，退出码 cat > "$HOOK" <<EOS
set -euo pipefail
R="/var/cache/ubuntu_kde_build"
# 引擎在 [8/10] 已经 umount 掉 chroot 的 /proc /sys；装应用前只把 proc/sys 挂回去。
# ⚠ 绝不 bind 宿主 /dev：引擎为此专门给 chroot 造了静态 /dev（scripts/build_rootfs.sh
#   46-49 行注释），bind 会让 chroot 里的 dpkg 经由它改坏宿主 /dev/null（#7 实锤：
#   宿主 /dev/null 变 644，后续所有步骤 Permission denied）。
for d in proc sys; do mount --bind "/\$d" "\$R/\$d" 2>/dev/null || true; done
cleanup_hook() {
  for d in sys proc; do umount -lf "\$R/\$d" 2>/dev/null || true; done
}
trap cleanup_hook EXIT
# 引擎在 [3/10]/[7/10] 把 resolv.conf 换成指向 /run/systemd/resolve 的软链（给成品镜像用），
# 而 [8/10] 又 rm -rf $ROOTFS/run/*，软链到钩子这步已是死链——DNS 全挂
# （#8 实锤：Temporary failure resolving 'ports.ubuntu.com'）。这里重新落回真文件。
rm -f "\$R/etc/resolv.conf"
cat /etc/resolv.conf > "\$R/etc/resolv.conf"
bash "$HERE/scripts/rename_user.sh" "\$R" "$USER_NAME"
printf '%s:%s\\nroot:%s\\n' "$USER_NAME" "$USER_PASS" "$ROOT_PASS" | chroot "\$R" chpasswd
mkdir -p "\$R/etc/caihong"
printf '{"switch_page": %s}\\n' "$CC_SWITCH_PAGE" > "\$R/etc/caihong/features.json"
ROOTFS="\$R" APPS="$APPS" REPORT="$REPORT" SKIP_EXT=true BROWSER_FALLBACK=true   WITH_EXT_MGR=false WITH_GDEBI="${EXT_GDEBI:-true}" EXT_NONFATAL=true APT_LISTS_READY=true   bash "$HERE/scripts/prod/install_apps.sh"
EOS


**中断**：第 1 行，命令 ，退出码 
