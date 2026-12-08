# 待办与决策记录

按用户拍板顺序记，避免「上次说到哪儿了」。

## 已拍板

| 事项 | 结论 | 日期 |
|---|---|---|
| P2 分区路径 | 走 **路径 B**：不保留 Linux 侧旧数据，安卓态内改表 + 抹 `linux` 头 16 MiB + 之后重刷 rootfs | 2026-12-07 |
| P2 分区工具 | **设备端 recovery + `sgdisk`**，不用助手离线算 GPT（`gpt_split.py` 仅留作对照，不进仓库） | 2026-12-08 |
| 原厂 boot.img 投放方式 | 放仓库 `stock/boot.zip`（用户上传），05 产线从仓库读 | 2026-12-07 |
| P4 跨仓顺序 | 本仓（Android 侧 + shim）先推，`caihong-debs`（Linux 侧工具）同批推 | 2026-12-07 |
| 诊断槽 | **05 里关掉**（`build_external_boot.py` 的 `slots = b''`），理由见下方「无触摸」 | 2026-12-08 |
| 三处 caihong 适配 | **不 fork 上游**，在 05 里对克隆源码打补丁（`scripts/prod/kshim_caihong_patches.py`） | 2026-12-08 |

## 状态速览（2026-12-08）

- 05 产线：**已跑通**。`ARMADA_BOOT.img`（1,073,721,344 B）与 `boot_kshim.img`（201,326,592 B）
  都在 artifact 里，推送即自检由 `05-selfcheck.yml` 承担。带补丁的 run 47985536238 **绿**。
- P2 分区：**表已改完，安卓已能开机**。`userdata` 364.7 GiB / `linux` 92.1 GiB / `ARMADA_BOOT` 1024 MiB，
  `/proc/partitions` 与计划逐项对齐。过程与坑见 `docs/P2-PARTITION.md`。
- `fastboot boot` **可用**（真机 `Booting OKAY`），所以硬件验证走临时启动，不占 `boot_a`。
- 真机三条已知问题：① 菜单按键无响应 ② 型号串写死成 Pad 2 Pro ③ 进安卓无触摸。
  ③ **已修好并真机复验**（`commandline not match` 计数 0、`touchpanel` 正常注册）；
  ① ② 的源码改动已落进 05 补丁（待下一个 artifact 真机复验）。
- 已知遗留：刷进 `boot_a` 后重启只有背光（未签名 shim 被原厂 vbmeta 拒），用户暂时搁置；
  当前验证一律走 `fastboot boot`。

## 无触摸：已定位的根因（2026-12-08）

现象：`boot_kshim.img` 启动后安卓能进，但完全没有触摸。

证据（同一台机器、同一份固件，只换启动路径）：

| 项 | 原厂 `boot_a` | `boot_kshim.img` |
|---|---|---|
| `/proc/cmdline` 尾部 | `..._vid:novatek,nf_nt36532 touch_panel0=0:novatek,nf_nt36532: rootwait ro init=/init silent_boot.mode=nonsilent` | 断在 `...mdss_dsi_panel_csot_nt3653` |
| 触摸驱动日志 | 无异常（5120 行，`commandline not match` 出现 0 次） | `commandline not match, please update dts` + `probe of spi0.0 failed with error -1` |

原因：上游 `tools/build_external_boot.py` **无条件**把三个诊断槽（约 240 B）写进 boot 头的
`cmdline` 字段（`header[44:1580]`）。原厂该字段为空，ABL 运行时才在它后面拼一大串
（含 `touch_panel0=`、`rootwait`、`ro`、`init=/init`）。注入后总长超出 ABL 缓冲，尾部被截断，
Oplus Novatek 驱动找不到 `touch_panel0=0:novatek,nf_nt36532`，直接把 `spi0.0` probe 判失败。

处置：05 在 clone 之后把该语句改成 `slots = b''`（回到原厂行为），并在产出后断言
`boot_kshim.img` 的 cmdline 字段为空。代价是 shim 的诊断回填关闭——caihong 上原本也全是
`rc=-1`/`en=0` 之类的失败值，没有信息损失。

## 待办

### 1. 三处 caihong 适配：已落地为 CI 补丁（不 fork）

改判理由：三处都是可判定的单点修改，长期维护一个上游 fork 反而贵。现在入口是
`scripts/prod/kshim_caihong_patches.py`，`build_kshim.sh` 在 clone 之后调用它，每处都用
「文本必须唯一命中」断言，上游一改结构会直接红，而不是静默失效。

| # | 文件 | 改动 |
|---|---|---|
| 1 | `tools/build_external_boot.py` | `slots = b''`，保住 ABL 拼的原厂 cmdline（§无触摸） |
| 2 | `ui/menu_atlas.h` | 页脚由 `OnePlus Pad 2 Pro · OPD2413` 改为 `kShimC · v<build>` |
| 3 | `include/device_info.h` | 新增 `DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG` |
| 4 | `dt/device_info.c` | `qcom,pineapple` + model 尾缀 `,caihong` 判为一加平板 Pro，并入互斥结算 |
| 5 | `core/platform.c` | 设备信息页 / 设置页显示 `OnePlus Pad Pro` / `OPD2404` |
| 6 | `dt/keys.c` | 未知 Qualcomm TLMM provider 用 `reg` 大小推导 GPIO 数 → `qcom,sm8650-tlmm` 可解析 |

第 6 处对非 caihong 机型中性：表内机型（canoe/kaanapali/sm8450/sm8550）走的还是原路径，
只有原本返回 0（整组按键建不起来）的情况才会走到推导分支；多算不会越界，因为
`QcomFdtGetGpio()` 里还有 `dt_contains(range, base+off, 8)` 兜底。

待真机复验：① 菜单三键是否响应 ② 页脚/信息页文案是否对。

### 2. SoC 一栏仍显示 UNKNOWN

`enum device_soc` 只有 `UNKNOWN / SM8750 / SM8850`，没有 SM8650；`qcom,pineapple` 也不在
`soc8750`/`soc8850` 的匹配串里。要显示 `SM8650` 需扩枚举 + 加一条 `qcom,pineapple` 判定，
等拍板（不影响按键与分区功能）。

### 3. 真机按键事实（已采集，供排查用）

| 按键 | 键值 | 来源 |
|---|---|---|
| 电源 | 116 | `pmk8550@0:pon_hlos@1300` 的 pwrkey（SPMI SID0） |
| 音量+ | 115 | 同一颗 PMK8550 的 resin |
| 音量− | 114 | TLMM GPIO 6，active-low（`gpio_keys/vol_up: gpios = <&tlmm 6 1>`） |

触摸控制器：Novatek **NT36532**，挂在 `a90000.spi / spi0.0`（qupv3_1）。

### 4. skyward 分区表补 `metadata`

现状：`skyward: erasing ended: Data failed: the phone's table has no /metadata`。
后果是它自带的「擦除数据」在 caihong 上是死的，下次再 `init_user0_failed` 只能人肉进 recovery 点
「文件系统修复 + 格式化」。方案：在 caihong 的分区表里补 `metadata`（sda10 / 64 MiB / f2fs）。

### 5. `vbmeta_disabled_b.img` 改名（用户要求「晚点给」）

现状：`scripts/create_vbmeta_disabled.py` 输入已经是 `deploy/stock_vbmeta_a.img`，
输出却叫 `deploy/vbmeta_disabled_b.img`，是 A/B 时代的遗留命名。

影响面：

- `deploy/README.md` 第 17 / 89 / 125 / 129 行
- `deploy/00_repartition_guide.md` 第 265 行
- `.github/workflows/main.yml` 第 616 行（打印的刷入命令）
- 已发布 release 里若挂过同名文件，改名会断掉旧下载链接

改名方案（等确认后执行）：新增 `vbmeta_disabled_a.img`，脚本加 `--out`，
旧文件保留一个版本周期并在 README 标注 deprecated。这是「刷 `boot_a` 常驻」的前置。

### 6. P5 设备验证（产线已绿，run 47985536238）

1. ~~`boot_a` 实际尺寸~~ → 已确认 **192 MiB（201,326,592 B）**
2. ~~`fastboot boot` 是否支持~~ → **支持**，真机 `Booting OKAY`，作为默认验证通道
3. 开机画面读取方式（kShimC 四路 VIG 相关）
4. ~~按键映射事实~~ → 已采集（见 §3），代码已改（见 §1 第 6 处），等真机复验
5. `vbmeta` 关闭后 `verifiedbootstate` 的实际取值
6. `linux` 分区格式化 ext4 + 写 rootfs，然后验 P5 真实启动（目前 `linux` 还是裸分区）

### 7. `SlotManager.kt` 降级

现在仍保留槽位枚举与只读展示。P4 只改了 `BootFlasher.kt`，
`SlotManager` 与 UI 里的槽位文案留到下一批，避免一次改太多定位困难。

### 8. `deploy/00_repartition_guide.md` 顶部加 v2 声明

指南正文仍是 v1（单个 100 GB `linux`）的数字。v2 的数字在 `config/partitions.env`，
下次改文档时在顶部加声明并把 §1 标注为历史，避免两套数字并存。
