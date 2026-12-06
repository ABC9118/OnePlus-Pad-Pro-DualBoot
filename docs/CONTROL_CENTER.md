# 控制中心（caihong-control-center）

## 1. 它是什么

一份 **单文件 Python GUI**（GTK4 + libadwaita，`gi.repository` 的 `Adw/Gtk/Gdk/Gio/GLib`），约 1682 行，不是编译产物。

- 包：`caihong-debs/packaging/caihong-control-center/`，`Architecture: all`
- 两个文件名，两份**独立副本**（不是软链接）：`/usr/local/bin/caihong-control-center`（规范名）与 `caihong-control-center-adw`（历史名，旧 `.desktop` 与脚本还引用它）
- 运行时的 app id 由 `argv[0]` 决定（`io.github.abc9118.CaihongControl` / `...CaihongControlAdw`），所以两者能同会话并存
- 改一份必须同步另一份：两文件当前逐字节相同，用 `cmp` 守

## 2. 页面与后端

| 页面 | 类 | 后端 |
|---|---|---|
| 概览 | `OverviewPage` | 只读采样（`/sys`、`/proc`）；图表用 `Gtk.DrawingArea` + cairo |
| 系统切换 | `SwitchPage` | `pkexec caihong-boot`（切 Android slot，带校验与回滚） |
| 性能 | `PerformancePage` | `pkexec caihong-ctl`（power profile） |
| 充电 | `ChargingPage` | `pkexec caihong-ctl limit ...`（80/90/100；<100 走软件停充） |
| 显示 | `DisplayPage` | `caihong-display-mode`（**同会话直调，不 pkexec**） |
| 测试/彩条 | `TestPage` | 纯本地绘制，全屏窗口 |
| 输入（笔/背光） | `InputPage` | `pkexec caihong-ctl` |
| 日志 | `LogsPage` | `journalctl` 过滤 |

写操作一律 `pkexec` 异步执行，不阻塞 GUI 主线程；唯一的例外是刷新率——它要连当前会话的 mutter，必须同会话调用。

## 3. 依赖（写进 `DEBIAN/control` 的）

`python3, python3-gi, python3-cairo, python3-gi-cairo, gir1.2-gtk-4.0, gir1.2-adw-1`

`python3-cairo` 与 `python3-gi-cairo` **两个都要**：前者是 pycairo 本体，后者提供 GObject ↔ cairo.Context 的 foreign struct 转换器。只装前者时 `DrawingArea` 的 draw callback 抛 `Couldn't find foreign struct converter for 'cairo.Context'`，表现是概览页一条折线都画不出来。

## 4. 归属与迁移（容易漏的地方）

- `packaging/map.tsv` 里这四条路径归 `caihong-control-center`，**同一路径不允许出现两行**：
  - `/usr/local/bin/caihong-control-center`
  - `/usr/local/bin/caihong-control-center-adw`
  - `/usr/share/applications/caihong-control-center.desktop`
  - `/usr/share/applications/caihong-control-center-adw.desktop`
- `caihong-tools-qt` 与 `caihong-gnome` 的 `tree/` 里不能再有这些路径，否则 dpkg 报 overwrite。
- `Replaces` / `Breaks`: `caihong-tools-qt (<< 0.20261205.20), caihong-gnome (<< 0.20261205.20)`。不写会在升级时撞文件冲突；阈值要随「最后一次从旧包删掉该文件的版本」前移。
- 装配线回抽文件按 `.list` 归属，`map.tsv` 写错会把文件又装回旧包，**而且不报错**。

## 5. 断掉的第一条旁路

`ops-tools.yml` 的 `panel <url>` 分支曾经能从外链拉一份 GUI 覆盖 `assets/control-center/`。已停用（`4530294`），`cmd==panel` 时直接 `::error::` 退出，P6 整文件删除。

但 `assets/control-center/` 的文件仍然存在，并且还被装配脚本使用（见第 6 节）。

## 6. 尚未断的第二条旁路（KDE legacy 线）

`scripts/p26/pack_and_verify.sh` 与 `scripts/legacy/fast_pack_and_verify.sh` 里仍有：

```sh
install -m 0755 "$WORKSPACE/assets/control-center/caihong-control-center" "$ROOTFS/usr/local/bin/caihong-control-center"
install -m 0644 "$WORKSPACE/assets/control-center/caihong-control-center.desktop" ...
install -m 0755 "$WORKSPACE/assets/control-center/caihong-ctl" "$ROOTFS/usr/local/bin/caihong-ctl"
install -m 0644 "$WORKSPACE/assets/control-center/50-caihong-ctl.rules" ...
```

也就是说：**KDE 走 `rootfs_engine=legacy` 时，装进镜像的仍是 A 仓 `assets/control-center/` 的旧副本**，不是 B 仓的 `caihong-control-center` 包。GNOME 线与 `rootfs_engine=deb` 不受影响。

修法两个方向，都会改变 rootfs 字节，需要单独立项验证：

1. legacy 脚本改成「不装 GUI，要求 rootfs 里已有 caihong-control-center deb」——即 KDE 线必须用 `rootfs_engine=deb`。
2. 保留 legacy 路径，但让 `assets/control-center/` 的文件由 B 仓包内容生成，保证两边字节一致。

推荐 1：少一份副本，代价是 legacy 路径的可用性要靠 `deb` 引擎保证。

## 7. 验收（无需重刷镜像）

```bash
sudo apt install --only-upgrade caihong-control-center caihong-gnome
sed -n '1p' "$(which caihong-control-center)"     # 应为 python3 shebang
cmp /usr/local/bin/caihong-control-center /usr/local/bin/caihong-control-center-adw
dpkg -V caihong-tools-qt caihong-control-center   # 应无输出
```

逐面板点：充电阈值、性能档、刷新率、系统切换、彩条页、日志页。任一项后端不可用时应置灰，不应整窗崩溃。
