# kernel/

设备在用的内核不是这里的代码，而是上游 fork：**`Osilvfe/linux` @ `65fe223c56b8`**，
配置 `arch/arm64/configs/caihong_defconfig`，产物 vermagic 是
`7.3.0-g65fe223c56b8-dirty`（`-dirty` 来自构建时工作树带补丁）。

本目录只放**改到内核的补丁**和**只编单个模块的脚本**，不镜像整棵内核。

## patches/

| 补丁 | 作用 |
| --- | --- |
| `0001-sc8547-vooc-taper-current.patch` | 修 VOOC 判满随机触发：`sc8547_vooc_battery_state.current_ua` 之前没人写，判据读到的是栈上残留值 |

### 0001 在修什么

`sc8547_update_vooc_current_policy()` 里 `full` 的判据是

```
full = status == FULL || capacity >= 100 ||
       (voltage_uv >= 4480000 && (current_ua == -ENODATA || |current_ua| < 1500000))
```

而 `sc8547_get_vooc_battery_state()` 只读了 VOLTAGE/TEMP/CAPACITY/STATUS，**从没读
CURRENT_NOW**，`current_ua` 于是保持栈上垃圾值。后果是真机上 vbat 刚到 4.50 V、
电池电流还有 8–9 A 时被判“充满”：`terminal condition status=1 rc=-114`，VBUS 泄到
几十毫伏，battmgr 判定拔线，11 秒一轮；而同一份 `.ko` 过一阵又完全正常
（`curve advanced 0->1->2->3`、降到 22.4 W 稳跑 50 多秒），因为栈上的残留值每次都不同。

补丁做了三件事：结构体加 `current_ua`、读状态时先置 `-ENODATA` 再读
`POWER_SUPPLY_PROP_CURRENT_NOW`（读失败不致命，按“未知”处理即不拿电流做门限）、
两处判据（`full` 与曲线 `point->exit`）都要求电流已经落到 1.5 A 以下。

## 内核 config 基线（snapshot）

`kernel/configs/caihong_defconfig.snapshot` 是与产线内核同基线的**完整 `.config` 快照**（10279 行，sha256 `dd12e445322dec22bdfcbfbb471ecf43882779795b0c2d9915ccdca3a7a30e95`），对应 `Osilvfe/linux@65fe223c56b8`、vermagic `7.3.0-g65fe223c56b8-dirty`（deb 包版本 `7.3.0+git65fe223.20261204.*`）。

- 它由根目录旧文件 `caihong-known-good.txt` 改名而来；`config-running.txt` 曾与它逐字节相同，已删除（无独立信息）。
- 它是 **full `.config` 快照**，不是内核树里的精简 `arch/arm64/configs/caihong_defconfig`；用途是配置对照、差异审查与 `mainline-kernel.yml` 的可选输入（该 workflow 会把它复制为 `caihong_defconfig` 再 `make caihong_defconfig`）。
- 产线 rootfs 构建（`scripts/build_kernel_snapd.sh`）默认使用内核树自带的 `caihong_defconfig`，不直接读这份快照；改动内核配置应在内核树侧修改并重新构建，验证通过后再回导更新本快照与 sha256。

## build_module.sh

```bash
kernel/build_module.sh                                  # CI / arm64 机器
KERNEL_DIR=/path/to/linux kernel/build_module.sh         # 复用已有内核树
KERNEL_REF=<sha> KVERMAGIC=7.3.0-g<sha>-dirty kernel/build_module.sh
```

它会：按 sha 浅克隆内核 → 应用 `patches/*.patch`（幂等，已应用会跳过）→
`caihong_defconfig` → 把 `LOCALVERSION` 钉成 vermagic 的 `-g...` 部分并关掉
`LOCALVERSION_AUTO`（否则 CI 里干净检出会少一个 `-dirty`，模块插不进去）→
`modules_prepare` → 只编 `drivers/power/supply/sc8547_cp.ko` →
`strings` 校验 vermagic 与期望一致，不一致直接失败。

产物在 `kernel/out/`：`sc8547_cp.ko` 与 `.modinfo.txt`（含 sha256、vermagic）。

## 两条使用路径

1. **新镜像**：什么都不用做。`scripts/build_kernel_snapd.sh` 会把 `kernel/patches/*.patch`
   一起打进整内核构建，镜像里的 `.ko` 自然带修复。
2. **已经刷好的设备热替换**：跑 `.github/workflows/kernel-module.yml`（Actions 里手动
   dispatch，或改动 `kernel/**` 自动触发），下 artifact，然后

   ```bash
   sudo cp sc8547_cp.ko /lib/modules/$(uname -r)/kernel/drivers/power/supply/
   sudo depmod -a
   sudo modprobe -r sc8547_cp && sudo modprobe sc8547_cp
   ```

   验证：再插一次充电器，`dmesg | grep VOOC` 里应该看到 `curve advanced` 一路推进，
   而不是开机后前几次就 `terminal condition status=1`。
