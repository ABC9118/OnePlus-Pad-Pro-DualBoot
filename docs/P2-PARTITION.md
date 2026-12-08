# P2 分区实录：recovery + sgdisk 路线

> 记录 2026-12-08 那次实际操作：9008 恢复**原厂分区表**之后，不靠离线算表，
> 直接在设备上用 recovery 自带的 `sgdisk` 把 `userdata` 缩短，空出 `linux` 与 `ARMADA_BOOT`。
> 所有数字以 `config/partitions.env` 为准，本文只记过程、判据和踩过的坑。
> 早期那套「离线算 GPT → 出 `gpt_primary.bin` → dd 回去」的脚本（`gpt_split.py`）不再进仓库，
> 只作对照：它算出过和本文逐字节一致的表，但用户的拍板是**分区一律用设备端工具**。

## 0. 三条结论（先看这里）

1. `sgdisk` 能干净完成这件事，前提是 `-a 1` 禁自动对齐，并且**重建前把 type GUID / unique GUID / name / attributes 抄回**，否则 `/data` 的身份丢失，安卓会当成陌生分区。
2. 改完表**不等于能开机**。`userdata` 和 `metadata` 必须**同批重建**；只格 `userdata` 会稳定卡在 `init_user0_failed`。
3. 重建的正确做法是 recovery 自带的**「文件系统修复 + 格式化」**。`dd` 清 `metadata`、手敲 `make_f2fs`、`fastboot -w` 三条路都验证过，**都不行**（见 §5）。

## 1. 前置：整份备份原厂表

```bash
# 设备端整表备份（含主表 + 备份表）
adb shell 'sgdisk --backup=/tmp/gpt_backup.bin /dev/block/sda'
adb pull /tmp/gpt_backup.bin

# 再单独存一份前 64 LBA 的原始 GPT 镜像，双重保险
adb shell 'dd if=/dev/block/sda of=/tmp/gpt_full.bin bs=4096 count=64'
adb pull /tmp/gpt_full.bin
```

两份文件都落到 PC 的 `~/caihong/part/`。回滚方式见 §7。

## 2. 抄下 `userdata` 的身份

```bash
N=$(sgdisk -p /dev/block/sda | awk '$7=="userdata"{print $1}')
sgdisk -i $N /dev/block/sda
```

本机实测值（caihong，SM8650）：

| 项 | 值 |
|---|---|
| 分区号 | 14 |
| type GUID | `1B81E7E6-F50D-419B-A739-2AEEF8DA3335`（Android user data） |
| unique GUID | `534AF3B4-59D8-3D50-AEDF-7330B5E7C917` |
| name | `userdata` |
| attributes | `0000000000000000` |
| 原范围 | 3769068 – 123786234（120,017,167 扇区，457.8 GiB） |

磁盘 GUID：`23E38A40-49D6-7D76-A436-D3E752F1A4F6`。

## 3. 改表

等价复现命令（实际执行时的参数与此一致，若顺序有偏差以 `sgdisk -p` 输出为准）：

```bash
# 1) 删掉原 userdata，按新终点重建，身份四个字段原样抄回
sgdisk -d 14 /dev/block/sda
sgdisk -a 1 -n 14:3769068:99372287 \
       -t 14:1B81E7E6-F50D-419B-A739-2AEEF8DA3335 \
       -u 14:534AF3B4-59D8-3D50-AEDF-7330B5E7C917 \
       -c 14:userdata /dev/block/sda

# 2) linux 根分区（ext4），code 8300
sgdisk -a 1 -n 15:99372288:123524095 -t 15:8300 -c 15:linux /dev/block/sda

# 3) ARMADA_BOOT（ext4，1 GiB），code 8300
sgdisk -a 1 -n 16:123524096:123786234 -t 16:8300 -c 16:ARMADA_BOOT /dev/block/sda

# 4) 校验
sgdisk -v /dev/block/sda
```

`-a 1` 是**关闭 256 LBA 自动对齐**。这条不能省：一旦让 `sgdisk` 自己挪起点，`userdata` 的起始 LBA 就不再是红线 `3769068`。

`sgdisk -v` 会报三条 Warning，都是**原厂几何自带**，不是改表引入的：

- 分区表只有 32 项（OnePlus 原厂就是 32）；
- 主表只占 LBA 2 一个扇区；
- 末可用扇区是奇数，导致第 16 号分区无法「结束在 2 的倍数后一位」。

结论行是 `No problems found` 才算通过。

## 4. 结果

| # | 分区 | 范围（LBA） | 尺寸 | code |
|---|---|---|---|---|
| 1 | ssd | 6–7 | 8 KiB | A02C |
| 2 | persist | 8–8199 | 32 MiB | A026 |
| 3 | misc | 8200–8455 | 1 MiB | A01F |
| 4 | keystore | 8456–8583 | 512 KiB | A02D |
| 5 | frp | 8584–8711 | 512 KiB | FFFF |
| 6–9 | vbmeta_system_a/b、vbmeta_vendor_a/b | 8712–8775 | 各 64 KiB | FFFF |
| 10 | metadata | 8776–25159 | 64 MiB | FFFF |
| 11 | rawdump | 25160–90695 | 256 MiB | A01C |
| 12 | splash_odm | 90696–99051 | 32.6 MiB | FFFF |
| 13 | super | 99052–3769067 | 14 GiB | FFFF |
| 14 | userdata | 3769068–99372287 | 364.7 GiB（95,603,220 扇区） | 1B81E7E6… |
| 15 | linux | 99372288–123524095 | 92.1 GiB（24,151,808 扇区） | 8300 |
| 16 | ARMADA_BOOT | 123524096–123786234 | 1024 MiB（262,139 扇区） | 8300 |

设备端验收（安卓起来后 `adb shell` 抓）：

```bash
adb shell 'cat /proc/partitions | grep -E "sda(10|14|15|16)"'
#   8       10      65536 sda10     -> 64 MiB    metadata
#   8       14  382412880 sda14     -> 364.7 GiB userdata
#   8       15   96607232 sda15     -> 92.1 GiB  linux
# 259        0    1048556 sda16     -> 1024 MiB  ARMADA_BOOT
```

`/proc/partitions` 的单位是 KiB，所以 `382412880 KiB / 1024 / 1024 = 364.7 GiB`。

## 5. 坑：分区改完开不了机（`init_user0_failed`）

改完表重启，安卓起不来，recovery 弹 `--prompt_and_wipe_data --reason=init_user0_failed`。
当时的日志（skyward recovery 0.5.1）：

```
F2FS-fs (sda10): invalid crc_offset: 0
F2FS-fs (sda10): Failed to get valid F2FS checkpoint
skyward: partitions not mounted: mount metadata as f2fs: Structure needs cleaning (os error 117)
skyward: erasing ended: Data failed: the phone's table has no /metadata
```

逐条排除过、**确认无效**的四种做法：

| 做法 | 结果 |
|---|---|
| 只重新格式化 `userdata`（`make_f2fs`） | 仍 `init_user0_failed`；`metadata` 里的 FBE keyblob 还是指着旧 `/data` |
| `dd if=/dev/zero of=metadata` 整段清零 | **更坏**：把 `metadata` 的文件系统一起清了，`vold`/recovery 都挂不上（`os error 117`） |
| 清零后再手敲 `make_f2fs / metadata` | 仍是裸区硬写，挂载端报 `invalid crc_offset: 0` |
| `fastboot -w` | bootloader 只能 erase 成零、不能建 f2fs/ext4，回到同一个错 |

**有效做法**：recovery 界面里的**「文件系统修复（fsck / repair）+ 格式化数据分区」**，
让它按官方顺序先修 `metadata` 的 f2fs 元数据（checkpoint / crc_offset），再格 `userdata`。跑完之后安卓正常开机。

所以对 `metadata` 的正确认知是：

- 它是**独立文件系统**（本机为 f2fs，64 MiB，挂在 `/metadata`，安卓里是只读挂载）；
- 它承载 FBE 的 keyblob 目录，`userdata` 换了尺寸/重格之后，两边的 key 必须一起重来；
- **只抹内容不重建 = 挂不上**，这是最容易踩的一步。

## 6. 已知缺陷：skyward 的「擦除数据」在这台机上是死的

上面的自愈之所以失败，是因为 skyward 的分区表里没有 `metadata` 这一项：

```
skyward: erasing ended: Data failed: the phone's table has no /metadata
```

表现在 caihong 上就是：一旦再出现 `init_user0_failed`，它自己擦不了，只能人肉进 recovery 点修复+格式化。

修法（待拍板，未实施）：在 caihong 的 skyward 分区表里补一条 `metadata`（sda10 / 64 MiB / f2fs），
并把「数据分区重建必须先修复 metadata」写进擦除流程。

## 7. 回滚

```bash
adb push ~/caihong/part/gpt_backup.bin /tmp/gpt_backup.bin
adb shell 'sgdisk --load-backup=/tmp/gpt_backup.bin /dev/block/sda'
adb shell 'sgdisk -v /dev/block/sda'
```

回滚只恢复分区表，**不动文件系统内容**：原 `linux`/`ARMADA_BOOT` 区域回到「属于 `userdata` 的尾部」但在表里已不可见，
`userdata` 恢复到 457.8 GiB 之后需要重新格式化才能被安卓使用（旧数据在改表时就已视为放弃，见 TODO「P2 走路径 B」）。

## 8. 事实核对

| 项 | 值 | 来源 |
|---|---|---|
| 设备 | 一加平板 Pro / `OPD2404` / `caihong` / SM8650 | `fastboot getvar all` |
| LBA 大小 | 4096 B | `sgdisk -p` |
| 整盘 | 123,786,240 LBA（472.2 GiB） | `sgdisk -p` |
| 首/末可用 | 6 / 123,786,234 | `sgdisk -p` |
| 备份 GPT | 123,786,235–123,786,239 | `sgdisk -p` |
| `metadata` 实测 | f2fs，62 MiB（`df`），已用 35 MiB | `adb shell df -h` |
| 改表工具 | recovery 自带 `sgdisk`（另有 `make_f2fs`、`mkfs.ext4`、`mke2fs`、`e2fsck`、`fsck.f2fs`） | `adb shell ls /system/bin` |

## 9. 未完成

- `ARMADA_BOOT.img` 尚未刷入（等本轮数据分区收口后再刷）。
- `linux` 分区尚未格式化为 ext4 / 尚未写入 rootfs。
- skyward 分区表补 `metadata`：待拍板。
