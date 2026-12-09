# 待办与决策记录

按用户拍板顺序记，避免「上次说到哪儿了」。**状态速览更新于 2026-12-09。**

## 已拍板

| 事项 | 结论 | 日期 |
|---|---|---|
| P2 分区路径 | 走 **路径 B**：不保留 Linux 侧旧数据，安卓态内改表 + 抹 `linux` 头 16 MiB + 之后重刷 rootfs | 2026-12-07 |
| P2 分区工具 | **设备端 recovery + `sgdisk`**，不用助手离线算表（`gpt_split.py` 仅留作对照，不进仓库） | 2026-12-08 |
| 原厂 boot.img 投放方式 | 放仓库 `stock/boot.zip`（用户上传），05 产线从仓库读 | 2026-12-07 |
| P4 跨仓顺序 | 本仓（Android 侧 + shim）先推，`caihong-debs`（Linux 侧工具）同批推 | 2026-12-07 |
| 诊断槽 | **05 里关掉**（`build_external_boot.py` 的 `slots = b''`），理由见 §无触摸 | 2026-12-08 |
| caihong 适配 | **不 fork 上游**，CI 里打补丁；分两批：设备适配 54 处 + 菜单增强 25 处 | 2026-12-08 |
| `state.env` 填充 | 8192 B 双槽、首行 `# KShimC State Block v1`、`#` 填充、末行 crc32 | 2026-12-08 |
| 产物形态 | 单包 `caihong-kshim-<VER>` 六件套 + `out/release` 白名单硬门 | 2026-12-08 |
| boot_a 常驻 | **vbmeta 关校验**后刷入（否则未签名 shim 被拒、秒回 bootloader） | 2026-12-08 |
| 启动模式显示 | 解析 **`oplusboot.mode=`**（优先）→ `androidboot.mode=` → 缺省 normal | 2026-12-09 |
| 三段计时口径 | A 未按键=设定值进默认；B 动过光标停手 120 s 进高亮（非启动项落默认镜像）；C 电源键确认**仅启动类** 1 s | 2026-12-09 |
| 倒计时 UI | 标题栏下方独立方框（大字 64 px + 右端模式徽标），不放标题区/右上角 | 2026-12-09 |
| recovery / fastbootd | **合并显示**为 `Recovery / Fastbootd`（cmdline 完全一致，无法区分）；默认项重定向到 Android 条目 | 2026-12-09 |
| 特殊模式等待 | A 段压到 **3 秒**（`KSHIM_SPECIAL_TIMEOUT_MS`） | 2026-12-09 |
| B 段读数 | `mm:ss`（`2:00 后启动…`）；A/C 段仍用「N 秒」 | 2026-12-09 |
| 切语言 | 横幅缓存带语言 id，切换后立即重写，不等下一秒 | 2026-12-09 |

## 状态速览（2026-12-09）

- **05 产线：绿。** 最新 run `48223247088`（commit `9ccc7f0`）Success，产物
  `caihong-kshim-2026.12.09-r32-9ccc7f0`；`9ccc7f0` 是并行会话补传的内核 artifact
  取件三态 guard（显式 run id > 本地已有 artifact > 最近成功 run），菜单补丁与 r31 相同。
  上一轮 `48211078994`（`b15edac`，r31）同样绿。中间 `48208647208` 红过一次：
  `platform.c` 调了 `menu_locale.c` 的 static 函数 `kshim_menu_active_language()`，
  `-std=gnu2x` 下隐式声明是错误；已改用公共的 `kshim_menu_get_language()` 修复。
- **P2 分区：完成。** `userdata` 364.7 GiB / `linux` 92.1 GiB / `ARMADA_BOOT` 1024 MiB，
  与 `config/partitions.env` 逐项对齐；过程见 `docs/P2-PARTITION.md`（已是 sgdisk 实录版）。
- **boot_a 常驻：通。** vbmeta 关校验后刷入不再秒回 bootloader；`state.env` 读写、
  `caihong-boot` 三态切换（包仓）已落库。
- **菜单增强：已落库并部分真机验证。** 模式徽标（normal 灰 / recovery 橙）、三段计时、
  大字方框、recovery/fastbootd 合并改名、3 秒、mm:ss、语言即时刷新。规格见 `docs/P3-MENU.md`。
- **真机旧问题全部闭环：** 无触摸（诊断槽截断 cmdline）已修复复验；按键三键已响应；
  页脚/信息页已显示 `OnePlus Pad Pro · OPD2404`。
- **新发现（未修）：普通开机被误判成 recovery。** 真机徽标出现 `boot: reboot`（非 normal 非
  recovery 的值），`is_special()` 目前是「≠normal 即特殊」，把普通开机劫持进了特殊模式流程。
  修法已定：白名单（tag 含 `recovery`/`fastboot` 才算特殊），等真机取数确认后推。见 §待办 1。
- **Linux 侧未动工：** `linux` 仍是裸分区（未 mkfs、未写 rootfs），P5 未开始。

## 无触摸：已定位的根因（2026-12-08，已修复并真机复验）

上游 `tools/build_external_boot.py` 无条件把三个诊断槽（约 240 B）写进 boot 头 `cmdline`
字段，ABL 运行时在其后拼原厂长串（`touch_panel0=`、`rootwait`、`init=/init`…）时超出缓冲被截断，
Novatek 驱动找不到 `touch_panel0=0:novatek,nf_nt36532`，`spi0.0` probe 失败。
处置：05 里改成 `slots = b''` 并断言产物 cmdline 字段为空。复验 `commandline not match` 计数 0。

## 待办

### 1. 【高优先】reboot 误判：is_special() 改白名单

现象：普通安卓开机时菜单进入特殊模式（改名 Recovery / Fastbootd、3 秒、默认项重定向），
徽标显示 `boot: reboot`。根因：`strcmp(tag,"normal")!=0` 把一切陌生值都当特殊。

取数命令（等回传）：

```
adb shell getprop ro.boot.mode; adb shell cat /proc/cmdline | tr ' ' '\n' | grep -iE 'oplusboot|androidboot.mode'
adb shell su -c 'tr -d "\0" < /proc/bootloader_log' | tr ' ' '\n' | grep -i 'mode' | sort -u
```

修法（已给方案，等「推」）：只有 tag 含 `recovery` 或 `fastboot` 才算特殊；
`reboot`/空/未知一律按普通开机。徽标继续打印原始 tag 保留现场。菜单补丁 25 → 26 处。

### 2. 【高优先】P5：linux 分区格式化 + rootfs + 真实双系统启动

- `mkfs.ext4` `linux`（sda15）与 `ARMADA_BOOT`（sda16，产线镜像已含文件系统则跳过）；
- 写 Ubuntu 26.04 rootfs（交接给 rootfs 对话，事实源见 `caihong-交接说明.md`）；
- 内核 `.config` 核对：`CONFIG_EXT4_FS`、触摸/显示驱动 `=y`/`=m`；
- 从菜单选 Ubuntu 真实起一次，验收单见 `docs/P4_ACCEPTANCE.md`。

### 3. r32 包真机复验四点（`caihong-kshim-2026.12.09-r32-9ccc7f0`，菜单代码同 r31）

1. recovery 下第一条是否显示 `Recovery / Fastbootd` + 恢复流程描述；
2. 特殊模式 3 秒是否自动进 recovery（手感是否合适）；
3. 动光标后横幅是否显示 `2:00 后启动…`；
4. 切 English 横幅是否立即变。
   验完把结果回填 `docs/P3-MENU.md` §7 变更记录。
   （注意：第 1、2 点会受 §待办 1 的 reboot 误判干扰，建议修完一起验。）

### 4. SoC 一栏仍显示 UNKNOWN

`enum device_soc` 只有 `UNKNOWN / SM8750 / SM8850`。要显示 `SM8650` 需扩枚举 +
`qcom,pineapple` 判定，等拍板（不影响功能）。

### 5. skyward 分区表补 `metadata`

skyward 自带「擦除数据」在 caihong 上是死的（`the phone's table has no /metadata`）。
方案：分区表里补 `metadata`（sda10 / 64 MiB / f2fs）。注意：系统侧 `metadata` 分区**存在**
（P2 已重建），缺的是 skyward 自己的表认知，别混淆。

### 6. `vbmeta_disabled_b.img` 改名（用户要求「晚点给」）

脚本输入已是 `stock_vbmeta_a.img`，输出仍叫 `_b`。影响 `deploy/README.md`、
`deploy/00_repartition_guide.md`、`main.yml` 打印命令与旧 release 链接。
方案：新增 `vbmeta_disabled_a.img` + `--out` 参数，旧名保留一个版本周期标 deprecated。

### 7. `SlotManager.kt` 降级

槽位枚举与只读展示仍在；P4 只改了 `BootFlasher.kt`，其余留到下一批。

### 8. `deploy/00_repartition_guide.md` 顶部加 v2 声明

正文仍是 v1（单个 100 GB `linux`）数字；v2 真源在 `config/partitions.env`。
下次改文档时顶部加声明并把 §1 标历史。

### 9. `pad2pro → padpro` 全量重命名

未实施；`ui/menu_atlas.h` 侧栏仍硬编码 `Linux (ext4 /boot)`。涉及上游路径名的部分
不动（补丁锚点依赖），只改本仓自有命名与 UI 文案。

## 真机按键事实（已采集，供排查用）

| 按键 | 键值 | 来源 |
|---|---|---|
| 电源 | 116 | `pmk8550@0:pon_hlos@1300` pwrkey（SPMI SID0） |
| 音量+ | 115 | 同一颗 PMK8550 的 resin |
| 音量− | 114 | TLMM GPIO 6，active-low |

触摸控制器：Novatek **NT36532**，挂 `a90000.spi / spi0.0`（qupv3_1）。

## 构建自检纪律（每次 push 后必做）

1. 回读 raw 与本地 diff：`curl -sSfL https://raw.githubusercontent.com/ABC9118/OnePlus-Pad-Pro-DualBoot/<sha>/<path>`；
2. 干净上游副本重跑两批补丁（54 + 25 处全落上），检查生成的 C 无 NUL 字节
   （Python 模板里写 C 的 `'\0'` 必须写成 `'\\0'`）；
3. 跨文件只能用头文件声明过的接口（`-std=gnu2x` 隐式声明=编译错误，
   读语言用 `kshim_menu_get_language()`，别碰 static 的 `active_language`）；
4. CI 一轮 20–30 分钟，别用构建当语法检查器。
