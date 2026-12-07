# 待办与决策记录

按用户拍板顺序记，避免「上次说到哪儿了」。

## 已拍板

| 事项 | 结论 | 日期 |
|---|---|---|
| P2 分区路径 | 走 **路径 B**：不保留 Linux 侧旧数据，安卓态内改表 + 抹 `linux` 头 16 MiB + 之后重刷 rootfs | 2026-12-07 |
| 原厂 boot.img 投放方式 | 放仓库 `stock/boot.zip`（用户上传），05 产线从仓库读 | 2026-12-07 |
| P4 跨仓顺序 | 本仓（Android 侧 + shim）先推，`caihong-debs`（Linux 侧工具）同批推 | 2026-12-07 |

## 状态速览（2026-12-08）

- 05 产线：**已跑通**。`ARMADA_BOOT.img`（1,073,721,344 B）与 `boot_kshim.img`（201,326,592 B）
  都在 run 47879588400 的 artifact 里，推送即自检由 `05-selfcheck.yml` 承担。
- 未验证的是硬件层：菜单能不能亮、按键能不能读、Linux 能不能起（见 P3 文档适配清单）。

## 待办（未拍板）

### 1. `vbmeta_disabled_b.img` 改名（用户要求「晚点给」）

现状：`scripts/create_vbmeta_disabled.py` 输入已经是 `deploy/stock_vbmeta_a.img`，
输出却叫 `deploy/vbmeta_disabled_b.img`，是 A/B 时代的遗留命名。

影响面：

- `deploy/README.md` 第 17 / 89 / 125 / 129 行
- `deploy/00_repartition_guide.md` 第 265 行
- `.github/workflows/main.yml` 第 616 行（打印的刷入命令）
- 已发布 release 里若挂过同名文件，改名会断掉旧下载链接

改名方案（等确认后执行）：新增 `vbmeta_disabled_a.img`，脚本加 `--out`，
旧文件保留一个版本周期并在 README 标注 deprecated。

### 2. P5 设备验证（P3 产线已绿，run 47879588400；剩硬件四道门）

1. ~~`boot_a` 实际尺寸~~ → 已确认 **192 MiB（201,326,592 B）**，
   `stock/boot.zip` 里的整段 dd 就是它；`boot_kshim.img` 同长度
2. `fastboot boot` 是否支持（决定能不能无损试启动）
3. 开机画面读取方式（kShimC 四路 VIG 相关）
4. 按键映射（音量键 + 电源键在 shim 里是否可读）
5. `vbmeta` 关闭后 `verifiedbootstate` 的实际取值

### 3. `SlotManager.kt` 降级

现在仍保留槽位枚举与只读展示。P4 只改了 `BootFlasher.kt`，
`SlotManager` 与 UI 里的槽位文案留到下一批，避免一次改太多定位困难。

### 4. `deploy/00_repartition_guide.md` 顶部加 v2 声明

指南正文仍是 v1（单个 100 GB `linux`）的数字。v2 的数字在 `config/partitions.env`，
下次改文档时在顶部加声明并把 §1 标注为历史，避免两套数字并存。
