# P3/P4：kShimC 外置启动（caihong）

## 架构一句话

Android 内核留在 `boot.img` 里，Linux 内核搬进独立的 `ARMADA_BOOT` 分区；
开机时 kShimC 在 ABL 之后、内核之前插一层，出菜单，按选择把控制权交给谁。
**不擦 `dtbo_a`、不写 `boot_a`、不动槽位**（原因见 `WHY-NO-SLOT.md`）。

## 分区与目录

`ARMADA_BOOT`（1 GiB，ext4，PARTLABEL=`ARMADA_BOOT`）里按
`LINUX-BOOT-PROTOCOL.md` 的布局放：

```text
kshim/boot.conf                                  默认项与倒计时
kshim/systems/caihong/entries.conf               版本选择
kshim/systems/caihong/versions/kernel-v1/manifest.conf
kshim/systems/caihong/versions/kernel-v1/Image
kshim/systems/caihong/versions/kernel-v1/board.dtb
kshim/state.env                                  8 KiB，双槽 A/B + CRC-32
```

`state.env` 是唯一被「原地写」的文件：两个 4 KiB 槽，格式是 `key=value` 文本 + `crc32=%08x`，
不足补 `#`，最后一字节强制 `\n`。切换系统 = 往非活动槽写一份新的 `default_target`。

## 产线 05 做什么

`05-build-kshim.yml` → `scripts/prod/build_kshim.sh`：

1. 取 `mainline-kernel` 的 `Image` + `sm8650-oneplus-caihong.dtb`；
2. 校验形态：`ARM\x64` 魔数、`image_size != 0`、`text_offset < 2 MiB` 且 64 KiB 对齐、
   DTB 魔数 `d00dfeed`、单文件 ≤128 MiB、DTB ≤1 MiB；
3. 生成上述目录树 + `manifest.conf`（`cmdline` 直接取 `config/cmdline.txt`）；
4. `mkfs.ext4 -L ARMADA_BOOT -m 0 -b 4096 -O ^has_journal -d <tree>` 出
   `ARMADA_BOOT.img`，尺寸硬等于 `config/partitions.env` 里的 `ARMADA_BOOT_BYTES`；
5. `e2fsck -fn` + `debugfs ls` 抽查，确认载荷真写进去了；
6. 可选（`with_boot=true`）：拉 kShimC 源码 → 建工具链镜像 → 编运行体（`--mode ext4`）
   → 打 `boot_kshim.img`；产物长度必须与 `stock/boot.img` 相等，否则判 AVB 重封没生效。

> 改了 `scripts/prod/build_kshim.sh`、`config/*.env`、`config/cmdline.txt`、
> `docker/kshim-toolchain.Dockerfile`、`stock/boot.zip` 任一路径，`.github/workflows/05-selfcheck.yml`
> 会自动用 `workflow_call` 跑一次 `with_boot=true` 的完整链，不用手动点 Run workflow。
> 注意该文件不能写 `concurrency`，与被调用的 05 同名 group 会被判死锁。

## 首次跑 05 的预期

- `ARMADA_BOOT.img` 这条链**与设备无关**，第一次跑就应该绿；
- `boot_kshim.img` 这条链依赖 caihong 设备适配（见下表），能不能开机是硬件层面的事；
  但**产线本身**（建工具链、编运行体、打包、AVB 重封）在 2026-12-08 已经跑通。
- 红在哪就从哪改，不要为了让它变绿放宽断言。

## 05 实测结果（2026-12-08，run 47879588400）

| 项 | 实测值 |
|---|---|
| 内核输入 | run `47535079735`，`Image` 45,857,280 B，DTB 146,707 B |
| `ARMADA_BOOT.img` | 1,073,721,344 B，与 `ARMADA_BOOT_BYTES` 逐字节相等 |
| 载荷合计 | 46,003,987 B |
| `boot_kshim.img` | 201,326,592 B（= 192 MiB = `boot_a` 整段） |
| `boot_sha256` | `32479d87c968f6c4ffafc6f3ceb1f129774a53cb81f0fd3ce6890b49400dca69` |
| 运行体 | 16 MiB 槽，`runtime_sha256 1d5142…`，与上游 `reference_runtime_sha256` **不等**（预期，见下） |
| 布局 | `原厂 Android`(0, 36,479,040 B) + `Attached Shim`(38,469,632, 16,777,216 B) |
| artifact | `caihong-armada-boot`、`caihong-boot-kshim` |

三条踩过的坑，改产线前必须先知道：

1. **`stock/boot.img` 必须是整分区 dd，不能截断。**
   `repack_boot_v4.py` 靠输入末尾 64 字节的 `AVBf` footer 取 hash 描述符的
   salt / properties / rollback_index，再 `avbtool add_hash_footer` 重建；
   截断就直接 `no AVB footer (unspecified layout)` 失败。
   又因为打包器强制 `final_len == 输入长度`，产物必然等于分区长度——
   caihong 这里是 201,326,592 B，正好整段 `fastboot flash boot`。
2. **工具链镜像必须有无版本号的交叉编译器。**
   kshim 的 CMake 只找 `aarch64-linux-gnu-gcc` / `aarch64-linux-gnu-g++`，
   只装 `gcc-13-aarch64-linux-gnu` 会在 `configure-kshim` 阶段红，
   而 `build_boot_tools.py` 只抛一句 `RuntimeError`，必须自己把
   `_build/ext4-tools/*.log`、`boot/repack.log` 吐出来才看得见原因。
3. **`reference_runtime_sha256` 不等是预期。**
   上游是 `docker load` 的本地冻结归档，CI 是「同版本重装」，
   判据看 `result.json` 的 `runtime_slot_bytes == 16 MiB` 与 `passed`，
   不要指望字节相同。

## caihong 设备适配清单（做 boot_kshim 之前必须先落地）

| 项 | 要确定的值 | 现状 |
|---|---|---|
| 屏幕初始化（四路 VIG 开机画面） | VIG 基址、pipeline、分辨率 3392×2400 级 | 未做 |
| 内存交接基址 | 参考 `0xd5100000`，需按 caihong 实测 | 未做 |
| 按键 | PM8350 `pwrkey` + `resin`、PM8550 GPIO6 | 未做 |
| DTB 覆盖 | 必须用 caihong 自己的 DTB 覆盖 ABL 拼的 FDT | 待验证 |
| 运行体槽大小 | 16 MiB（上游 ext4 模式默认） | 沿用 |
| `state.env` 落盘 | ext4 原地块写入，不改元数据 | 已按上游实现 |

## P4 切换端

**Android 侧（本仓）**：`BootFlasher.kt` 不再写 `boot_a`、不再擦 `dtbo_a`，
改为把 `state.env` 写进 `ARMADA_BOOT`：

1. root 检查；
2. 找 `ARMADA_BOOT` 分区（`/dev/block/by-name`）；
3. 备份 `boot_a` / `dtbo_a` 到 `/sdcard/caihong/`（只在缺失时做，纯救援用，不参与切换）；
4. 读现有 `state.env` 取最大 `seq`，在活动槽之外的槽写 `seq+1`；
5. `mount -t ext4 -o rw` → `cp` → `sync` → `umount` → 回读 `cmp` 校验。

**Linux 侧（`ABC9118/caihong-debs`）**：`caihong-switch` 在有 `ARMADA_BOOT` 时改走
`/usr/lib/caihong/kshim_state.py`（写同一份 `state.env`），没有则回落旧 `caihong-boot`（写 `boot_a`）。

## 验收

- `05` 的 `ARMADA_BOOT.img` 能被 `fastboot flash ARMADA_BOOT` 写入；
- 进 Linux 后 `findmnt /boot` 指向 `ARMADA_BOOT`，`/boot/kshim/state.env` 存在且 8192 字节；
- Android 侧点「重启到 Linux」后，不再出现 `dtbo_a` 变为全零；
- 开机菜单能选 Android / Linux，且两次连续切换都成功（证明 `seq` 递增与槽轮换正确）。
