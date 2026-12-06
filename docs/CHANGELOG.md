# 变更记录

只记「已落地并核对过」的改动。未验证的写在 `GNOME.md` 的已知缺陷里。

## 2026-12-06

### 仓库规范化（按《仓库规范化草案 v2》推进）

| 阶段 | 项 | 状态 |
|---|---|---|
| P0.1 | 停用 `ops-tools.yml` 的 `panel <url>` 覆盖旁路 | 完成（`4530294`） |
| P0.4 | 控制中心独立成包 `caihong-control-center`（GTK4 + Adw 单文件） | 完成 |
| P0.5 | `map.tsv` 四条精确路径改归新包；`caihong-tools-qt` / `caihong-gnome` 不再带 | 完成 |
| P0.6 | `build-debs` 加空包断言：`tree/` 非空但 deb 里 0 文件 → 失败 | 完成 |
| P1.1 | 删三个补丁机 `patch3` / `patch-rootfs-fixes2` / `patch-workflow-rootfs-fixes` | 完成（更早） |
| P1.2 | 删六个迁移期 workflow `p0-classify` / `p1-compare` / `p1-image` / `p1-pack` / `p2-extract-overrides` / `p2-scan-overrides` | 完成（`02ae873`…`67eb740`） |
| P1.3 | `caihong-debs/README.md` | 完成 |
| P1.4 | `docs/ARCHITECTURE.md` | 完成 |
| P1.5 | `docs/GNOME.md` | 完成 |
| P1.6 | `docs/CHANGELOG.md`（本文件） | 完成 |
| P1.7 | `docs/CONTROL_CENTER.md` | 完成 |

### 驱动 / 显示 / 输入

| 项 | 改动 | 提交 |
|---|---|---|
| 刷新率无效 | `ApplyMonitorsConfig` 的逻辑显示器按 mutter 的 **6 成员**签名构造（无 `properties`），响应类型串回 `(uua(iiduba(ssa{sv}))a{sv})` | `caihong-debs@64ca233` |
| GPU 使用率恒 0 | 主线 `msm` 无 `gpu_busy_percentage`/`gpubusy`（源码 grep 为空），改扫 `/proc/<pid>/fdinfo/*` 的 `drm-engine-gpu:` 累计 ns，两次采样求差 ÷ 墙钟 | `caihong-debs@72ab715` |
| 屏幕键盘自动弹出 | 扩展屏蔽 `seat.touch_mode`，让辅助功能里的开关真正生效（GNOME 50 源码里那条是 OR 短路） | `caihong-debs@6c9a8fe` |
| 屏幕键盘按钮无反应 | `KeyboardManager.open()` 在 `_keyboard` 未建时是空操作；改为先 `set_boolean(SHOW_KEYBOARD,true)` 再用 `GLib.timeout_add(80ms)` 轮询 ≤12 次等 `keyboardActor`，超时回滚 | `caihong-debs@fc93508` |
| 充电上限 80/90 | 内核节点写 <100 必 `EIO`（ADSP 只认 100），改为软件到点停充：`/etc/caihong/charge-limit` + `charge_behaviour=inhibit-charge`，`caihong-charge-limit.timer` 60 s 巡检，低 3% 自动恢复 | `caihong-debs@c221116`、`8109ad4`、`effcfdd` |
| apt keyring 格式 | `caihong.gpg` 是 ASCII armored，apt 只认二进制；`caihong-keyring` 的 `postinst` 安装时就 `gpg --dearmor` | `caihong-debs@876146c` |
| 家目录属主 | `caihong-gnome` 的 `postinst` 补 `chown -R ubuntu:ubuntu /home/ubuntu` | `caihong-debs@006b59c` |
| 电源模式免密 | polkit 规则 `49-caihong-nopasswd.rules`（仅 `polkit.exec` + `sudo` 组 + 程序白名单） | `caihong-debs@006b59c` |

## 2026-12-05

| 项 | 改动 | 提交 |
|---|---|---|
| 只有背光（vermagic 不匹配） | `git apply -3` 不提交 → 树 dirty → `setlocalversion` 追加 `+` → 内核 vermagic 与 rootfs 的 `/lib/modules` 对不上。最终解法是把 `KERNELRELEASE` 直接钉成 `7.3.0${LOCALVERSION}` 传给 `kernelrelease` 与 `Image dtbs`，并加严格等值断言 + `strings Image` 自检 | `OnePlus-Pad-Pro-DualBoot@9cb28b8` |
| 内核 release 覆盖 | `kernel-release` 用 `--clobber` 把可用 boot 覆盖进 rootfs release；`BOOT-INFO.txt` 记 `vermagic` / `boot_size` / `built_at` | run `47537163367` |
| 控制中心 v0.3.0 | 系统切换页加校验与回滚，两份副本同步 | `caihong-debs@5069d56` |
| 版本号规则 | 取当天最大序号 +1；撞 tag 直接失败，不再 `--clobber` | `caihong-debs@3254f93` |
| 上游残留 | 卸掉镜像里「切换到 Android」桌面项；手电筒 CLI 收进 `caihong-platform` | `caihong-debs@2899470`、`0a351d5` |

## 2026-12-04

| 项 | 改动 |
|---|---|
| deb 装配线 | `build-debs.yml` 上线：按镜像 `dpkg` 的 `.list` 回抽文件 + `packaging/<pkg>/tree` 覆盖；`-Zzstd -z9` |
| 包拆分 | 16 个包按 `map.tsv` 最长前缀归属，未命中归 `caihong-platform` |
| APT 仓库 | 每次出包建签名仓库 `caihong-apt-repo-<ver>.tar.zst`，`stable` 分支供在线源 |
| 直启 rootfs | `config/caihong-direct-root-cmdline.txt`：`root=PARTLABEL=linux …` |
| 一键刷机 | 分区改 GPT + `dd` 方案（脚本仍在 `ops/`，待迁 `tools/`） |
