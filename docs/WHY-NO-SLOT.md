# 为什么本机不用 A/B 槽位切换

一句话结论：**SM8650 + 本机 bootctrl 实现下，改槽位会把设备送进 fastboot，严重的只能 9008。**
所以 caihong 的切换从第一天起就是「单 `boot_a` 换内容」，不是「切 slot」。

## 证据

`android_switcher/app/src/main/java/com/caihong/switcher/data/SlotManager.kt` 的注释记录了当时的实测：

- `qbootctl -s` 在 SM8650 上会走 `gpt_utils_set_xbl_boot_partition()` → `set_boot_lun()`，
  把 `bBootLunEn` 指到错误的分区；
- 设备随后直接落 fastboot，无法从任何槽位启动，只能 9008 补救；
- 本机 bootctrl HAL 也不完整，`setActiveBootSlot` 不可靠。

## 因此现行机制是

| 动作 | 旧机制（v1，单 boot_a 换内核） | 新机制（v2，分区 A+B + kShimC） |
|---|---|---|
| 进 Linux | `dd` Linux boot 到 `boot_a`，`dtbo_a` 整块清零 | 写 `ARMADA_BOOT` 里的 `kshim/state.env` 默认项，重启后由菜单加载 |
| 进 Android | `dd` Android boot 回 `boot_a`，`dtbo_a` 写回备份 | 同上，默认项改成 android |
| 动分区表 | 不动 | 只在 P2 一次性改（缩 linux、加 ARMADA_BOOT） |
| 动 vbmeta | 必要时关 AVB | 不变 |

新机制连 `boot_a` 都不写了：kShimC 在 ABL 之后、内核之前插一层，用自己的 DTB 覆盖
ABL 拼出来的 FDT，所以 `dtbo_a` 也不需要擦。这也是它能和 Android 共存的原因。

## 三条禁令

1. 不许再调 `qbootctl -s` / `fastboot --set-active`，任何脚本里出现都算回归。
2. 不许在代码里引入「槽位」概念做逻辑分支（只读展示可以）。
3. 想把方案改回 A/B 之前，先在本机实测三件事：`bBootLunEn` 实际指向、`setActiveBootSlot`
   是否返回成功、以及切完能否正常启动 —— 三项都过再谈。

分区数字见 `config/partitions.env`；切换端改造见 `docs/P3-KSHIM.md` 的 P4 小节。
