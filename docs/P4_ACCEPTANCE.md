# P4 验收：deb 装配线的交付判据

P4 的定义：**deb 线产出的镜像可以当作正式交付物发出去**，并且「这张镜像到底对不对」不靠人肉敲命令，靠镜像自带的一条命令回答。

在刷好的机器上（root 或 sudo）：

```bash
caihong-accept        # 全部 12 项
caihong-accept -v     # 附带取样值，方便定位
```

退出码 0 = 无 FAIL；1 = 有 FAIL。SSH 里能跑，不需要图形界面。

## 12 项判据与排查

| # | 检查项 | PASS 判据 | FAIL 时的排查方向 |
|---|---|---|---|
| 1 | caihong 包完整 | 11 个包全部 `ii`（**不含 `caihong-desktop-gnome`**，KDE 镜像不该装它） | `dpkg -l \| grep caihong`；少包说明 `p1-debs` 产物不全或 `dpkg -i` 被依赖拦住，看 `apt -f install` 的输出 |
| 2 | 内核与模块同源 | `uname -r` 在 `/usr/lib/modules/` 下有同名目录 | 这就是「只有背光」的真因：boot 镜像与 `caihong-kernel` 不是同一个 tag。重刷成对的 boot + rootfs，或重跑 `p1-debs` 让 artifact 带上同 tag 的 boot |
| 3 | 面板驱动已加载 | `lsmod` 有 `nt36532*`，或 `/sys/bus/spi/devices/spi0.0` 存在（builtin） | 两者都没有 → 模块没装进 rootfs 或 DKMS 未生效 |
| 4 | 背光可读且非零 | `/sys/class/backlight/ktz8866-backlight/brightness > 0` | 为 0 时先看 `bl_power`：`1` 是 DPMS 关屏（不是黑屏故障），可 `kscreen-doctor --dpms on` |
| 5 | 显示管理器在跑 | `sddm` 或 `display-manager` 为 active | `journalctl -b -u sddm`、`/var/log/sddm.log`；`journalctl -u display-manager` 常常是空的，别被它误导 |
| 6 | KWin 会话在跑 | 有 `kwin_wayland` 进程 | 没登录桌面时 WARN 属正常；登录后仍没有 → 看 `~/.local/share/kscreen/`、`~/.config/kwinoutputconfig.json` 是否被首启脚本写坏 |
| 7 | canberra pulse 驱动 | `libcanberra-pulse.so` 在位 | KCM 里点「测试」报 `No such driver` 或「假成功没声音」就是这里。只抽 `.so`，**不要 `dpkg -i`** 整个包（依赖 `libcanberra0 (= 0.30-7ubuntu1)` 会卡在 unconfigured） |
| 8 | 音频走 PipeWire | `aplay -L` 有 `pipewire` | `systemctl --user status pipewire wireplumber`；UCM 缺了则看 `caihong-audio` 包 |
| 9 | 电源键短按熄屏 | `caihong-powerkey` active | 看 `journalctl -u caihong-powerkey`；这脚本按设备名 `pmic_pwrkey` 找 evdev，名字变了就找不到。长按仍由 PMIC 硬件处理，不做拦截 |
| 10 | fcitx5 兜底自启 | `/etc/xdg/autostart/caihong-fcitx5.desktop` 在位 | 只有这条路可靠：KWin 的 `[Wayland] InputMethod` 是单值单选，指到 maliit 就永远不会拉 fcitx5。检查 `grep -A3 '\[Wayland\]' ~/.config/kwinrc` |
| 11 | 笔杆键右键服务 | `caihong-pen-button` active | `journalctl -u caihong-pen-button`；确认 `/sys/bus/spi/devices/spi0.0/pen_stats` 能读到实时坐标 |
| 12 | 电源档位 tuned 配置 | `/etc/tuned/profiles/caihong/tuned.conf` 在位 | `tuned` 只是 Recommends，没装 tuned 也不影响本项（本项只校验配置文件） |

## 已知的「WARN 是正常的」场景

- **没登录桌面**：第 6 项（KWin 会话）会是 WARN，第 4 项亮度可能为 0。
- **`caihong-pen-button` 在无笔状态下**：服务仍应 active，不要因为没笔事件就判它坏。
- **`caihong-desktop-gnome` 缺失**：永远不该算失败，这就是 11/12 的来源。

## 这套判据是怎么来的

- 包完整性与「11/12」：`#25` 真机实测，缺的一直是 GNOME 元包；`main.yml` 的断言已从「比个数」改成「点名核对并排除 GNOME 元包」。
- 内核与模块同源：`#25` 只有背光的根因是 boot 与模块树不同源；现在 `p1-debs` 会把同 tag 的 `caihong-boot-linux.img` 打进 `caihong-debs`，装配时缺失直接失败。
- canberra：`plasma-pa` 的测试音走 libcanberra，resolute 的 `libcanberra0` 只带 alsa 驱动，ctypes 直调 `ca_context_play` 会返回 `rc=0` 却完全没声音（假成功）。
- 电源键：`PowerDevil` 持有 `handle-power-key` 抑制，logind 收到短按但不下发；且 `suspend.target`/`sleep.target` 被我们自己的 `build_rootfs.sh` mask 掉，所以短按走背光方案。
