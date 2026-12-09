# P3 菜单行为规格（kShimC on caihong）

2026-12-09 定稿。这份文档只讲**菜单这一层**：启动模式识别、三段计时、横幅与方框、特殊模式（recovery / fastbootd）下的表现。

代码不 fork 上游，全部由两个补丁脚本落在 CI 里，改的是 `ZEGEIZI/kShimC-oneplus-pad2-pro@f060599`：

| 脚本 | 命中数 | 管什么 |
|---|---|---|
| `scripts/prod/kshim_caihong_patches.py` | 54 处 | 设备适配：cmdline、按键、UFS、中文默认、页脚、board 识别等 |
| `scripts/prod/kshim_menu_patches.py` | 25 处 | 菜单层：模式识别、三段计时、方框、特殊模式文案与默认项 |

两个脚本都逐处做「待替换文本必须唯一命中 1 次」断言，构建脚本再各自 grep「已落上（N 处）」做门禁；
任一处锚点漂移都会在 CI 里红，不会静默产出残废镜像。

---

## 1. 启动模式识别

真机取数结论（ColorOS / recovery / fastbootd 三次实测）：

| 场景 | `ro.boot.mode` | `/proc/cmdline` 里的字段 | kshim 徽标 |
|---|---|---|---|
| ColorOS 正常开机 | `normal` | `oplusboot.mode=normal` | `boot: normal`（灰） |
| recovery | `recovery` | `oplusboot.mode=recovery`、`oplus_ftm_mode.oplus_ftm_mode=ftmrecovery` | `boot: recovery`（橙） |
| fastbootd | — | 与 recovery **完全一致** | `boot: recovery`（橙） |

- OnePlus 的 ABL 不写 `androidboot.mode`，写的是 **`oplusboot.mode`**；解析顺序是 `oplusboot.mode=` → `androidboot.mode=` → 缺省 `normal`。
- 解析入口在 `core/main.c` 的 `kshim_main()`，DT 校验之后调 `kshim_boot_mode_capture(runtime_fdt)`；
  结果只用于显示与菜单行为，不参与任何启动决策。
- **fastbootd 无法与 recovery 区分**：两者 cmdline 一致，`fastboot getvar all` 里唯一相关的 `is-userspace: yes`
  只有进到 fastbootd 之后才有。要分开只能让 recovery 侧写标记，代价远大于收益，已放弃。

## 2. 三段计时

| 阶段 | 触发条件 | 倒计时 | 到点行为 |
|---|---|---|---|
| A | 全程未按键 | 设定值（`config/kshim.env` 的 `KSHIM_TIMEOUT_MS`，默认 8000；**特殊模式压到 3000**） | 进默认项 |
| B | 动过光标后停手 | 120 s（`KSHIM_IDLE_BOOT_MS`） | 进当前高亮项；高亮项不是系统/模式则落默认镜像，不进子页 |
| C | 电源键确认**系统/模式**类条目 | 1 s（`KSHIM_CONFIRM_BOOT_MS`） | 进该项 |
| C′ | 电源键确认**非启动类**条目（高级选项/语言/关机…） | 无 | 立即生效（原有行为） |

边界规则：

- C 段的 1 秒内再按方向键 → 取消 C，回 B 并重新起算 120 秒；
- 光标从首帧的 -1 落到实际条目不算「用户交互」（`last_focus` 用 `-2` 作哨兵），否则一开机就会把 A 段掐掉；
- 子页（高级选项等）不参与自动启动：进子页即清掉 B 段，避免 120 秒后按子页下标选错目标；
- 「可启动」判定统一走 `menu_entry_bootable()`：`ANDROID` / `INTERNAL` / `TF` 三种角色。

## 3. 横幅与模式徽标

标题栏（`HeaderH`）下方是一条独立方框，`AtlasBox` 画的，不是裸文字：

```
┌──────────────────────────────────────────────────────────────┐
│ KShimC                                        [ 简体中文 ]    │  HeaderH
│ OnePlus Pad Pro · OPD2404 · v<VER>        按键诊断串（右对齐） │
├──────────────────────────────────────────────────────────────┤
│ ┌────────────────────────────────────────────────────────┐ │  HeaderH+10
│ │  2:00 后启动 Ubuntu 26.04                 boot: normal   │ │  高 H*52/1000
│ └────────────────────────────────────────────────────────┘ │  圆角 18、2 px 边框
│  ┌──────────┐  ┌────────────────────────────────────────────┐│  +26 px
│  │ 侧栏      │  │ 菜单条目                                    ││
└──────────────────────────────────────────────────────────────┘
```

- 尺寸全部按屏高等比：`BannerH = H * 52 / 1000`，方框宽 = 内容区宽 `ContentW`，左右各留 28 px 内边距；
- 大字用标题字号（Atlas 下 64 px），框内左对齐、垂直居中；右侧是模式徽标（44 px）；
- 侧栏与内容区整体下移 `BannerH + 26`，不再与方框重叠；
- 徽标颜色：`normal` 用 `ATLAS_MUTED` 灰，其它用 `ATLAS_WARN` 橙；
- **文案复用既有格式化函数**，不新造字符串，原因是字体子集是按 `menu_locale.c` / `menu_text.h` / `menu_atlas.h`
  扫出来的，随手在别处写中文会渲染成空白；
- 显隐：无倒计时且非特殊模式 → 整框隐藏（不留空框）；特殊模式 → 常显，保证徽标一直在；
- 刷新粒度：阶段或整秒变化才重写 LVGL 文本，也监听语言 id（公共 getter `kshim_menu_get_language()`），切语言立刻重写。

B 段文案是 `mm:ss`（`kshim_menu_format_countdown_clock()`），A/C 段仍是 `N 秒后启动`（`kshim_menu_format_countdown()`）。

## 4. 特殊模式（recovery / fastbootd）下的行为

`kshim_boot_mode_is_special()` 为真时：

1. **条目改名**：`KSHIM_MENU_ROLE_ANDROID` 的名字/描述改走 `KSHIM_TEXT_NAME_ANDROID_RECOVERY` /
   `KSHIM_TEXT_DESC_ANDROID_RECOVERY` → `Recovery / Fastbootd` +「本次不是普通开机：选中即保留本次启动参数，继续进入恢复流程。」
   这样横幅读作「3 秒后启动 Recovery / Fastbootd」，不会再出现「启动 Android 原厂」这种误导；
2. **默认项重定向**：`platform_select()` 在 `menu_build()` 之前把 `initial` 指到 `ROLE_ANDROID` 那一条。
   否则按平时设的默认（Ubuntu）走，`adb reboot recovery` 会进 Linux，看着像 recovery 坏了；
3. **A 段压到 3 秒**（`KSHIM_SPECIAL_TIMEOUT_MS`）：用户本来就是要去 recovery，没有必要等满 8 秒；
   注意顺序是先判 `default_ok` 再压缩，`timeout` 已被置 0 的情况不会被动抬起来；
4. **方框常显**：见上一节。

## 5. 真机验证清单

刷完 05 的包（当前最新：`caihong-kshim-2026.12.09-r32-9ccc7f0`，六件套；菜单代码与 r31 相同）后，按这个顺序看
（注意：在 §6 第一条修掉之前，普通开机可能也会被当成特殊模式，验证时以徽标实际值为准）：

```
adb reboot                                  # 1) 正常开机：徽标 boot: normal（灰），8 秒进默认项
adb reboot recovery                         # 2) 菜单第一条应为 Recovery / Fastbootd + 中文描述
adb shell getprop ro.boot.mode              #    recovery 里看 ro.boot.mode = recovery
adb reboot                                  # 3) 特殊模式下 3 秒应自动进 recovery
```

- 动光标 → 横幅变 `2:00 后启动 xxx`；停手 120 秒进高亮项；
- 电源键确认系统项 → 横幅 `1 秒后启动 xxx`；确认「高级选项」→ 立即进子页且方框消失；
- 进子页再返回，模式徽标应仍在（特殊模式）；
- 菜单里切 English，横幅应立即变成英文，不等下一秒。

## 6. 已知限制

- **【待修】陌生 mode 值会被误判成特殊模式**：`is_special()` 目前是「≠normal 即特殊」，
  真机普通开机出现过 `boot: reboot`，导致菜单被劫持进 Recovery / Fastbootd 流程（3 秒 + 默认项重定向）。
  修法已定：白名单——tag 含 `recovery` / `fastboot` 才算特殊，其余（`reboot`、空、未知）按普通开机；
  徽标继续打印原始 tag。见 `docs/TODO.md` 待办 1，等真机取数确认后落补丁；
- recovery 与 fastbootd 合并显示，无法只显示其中一个；
- 方框高度与内容区下移量是固定比例，若后续换小屏（短边 < 1080）需要重看比例；
- `mm:ss` 只在 B 段用；A 段仍显示「8 秒」，C 段仍显示「1 秒」，这是刻意的（短时间读数用秒更直观）。

## 7. 变更记录

| 日期 | 内容 |
|---|---|
| 2026-12-08 | 模式徽标 + 三段计时首版 |
| 2026-12-09 | 倒计时收进标题栏下方方框；recovery/fastbootd 合并改名；特殊模式默认项重定向 + 3 秒；B 段改 mm:ss；切语言立即刷新 |
| 2026-12-09 | 修构建：`platform.c` 误调 static 的 `kshim_menu_active_language()`（gnu2x 隐式声明=错误，run 48208647208 红），改用公共 `kshim_menu_get_language()`；run 48211078994 绿，产物 `caihong-kshim-2026.12.09-r31-b15edac` |
| 2026-12-09 | 真机发现 reboot 误判（见 §6 第一条），白名单修法待推；四点复验待做 |
| 2026-12-09 | 产线 r32（`9ccc7f0`，内核 artifact 取件三态 guard，另一会话推送）：菜单代码不变，验证基准包更新为 r32 |
