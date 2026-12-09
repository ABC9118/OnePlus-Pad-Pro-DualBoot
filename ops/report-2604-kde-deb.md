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
# 引擎在 [8/10] 已经 umount 掉 chroot 的 /proc /sys /dev，装应用前再挂回来
for d in proc sys dev dev/pts; do mount --bind "/$d" "\$R/$d" 2>/dev/null || true; done
cleanup_hook() {
  for d in dev/pts dev sys proc; do umount -lf "\$R/$d" 2>/dev/null || true; done
}
trap cleanup_hook EXIT
bash "$HERE/scripts/rename_user.sh" "\$R" "$USER_NAME"
printf '%s:%s\\nroot:%s\\n' "$USER_NAME" "$USER_PASS" "$ROOT_PASS" | chroot "\$R" chpasswd
mkdir -p "\$R/etc/caihong"
printf '{"switch_page": %s}\\n' "$CC_SWITCH_PAGE" > "\$R/etc/caihong/features.json"
ROOTFS="\$R" APPS="$APPS" REPORT="$REPORT" SKIP_EXT=true BROWSER_FALLBACK=true   WITH_EXT_MGR=false WITH_GDEBI="${EXT_GDEBI:-true}" APT_LISTS_READY=true   bash "$HERE/scripts/prod/install_apps.sh"
EOS


**中断**：第 1 行，命令 ，退出码 
