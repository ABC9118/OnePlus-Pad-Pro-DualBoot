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
6. 可选（`with_boot=true`）：拉 kShimC 源码 → 建工具链镜像 → 打 `boot_kshim.img`。

## 首次跑 05 的预期

- `ARMADA_BOOT.img` 这条链**与设备无关**，第一次跑就应该绿；
- `boot_kshim.img` 这条链**大概率会红**，属于预期，原因通常是：
  - 上游参考实现是 OPD2413（Pad 2 Pro / SM8750），屏幕时序、PMIC 按键、
    内存基址都不是 caihong 的；
  - 上游工具链镜像是 `docker load` 的本地归档，CI 里按
    `docker/kshim-toolchain.Dockerfile` 现建，`reference_runtime_sha256`
    比对可能不等（预期，判据看 `result.json` 的槽大小与硬件字段）。
- 红在哪就从哪改，不要为了让它变绿放宽断言。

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
