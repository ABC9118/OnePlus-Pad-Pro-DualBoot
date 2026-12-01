# OnePlus Pad Pro (caihong) 双系统无损分区指南

在已解锁 BL 的一加平板 Pro 上把内置 UFS 划出一个 `linux` 分区，实现 **Android（Slot A）+ Ubuntu（Slot B）** 共存。

> **本文档的数字是按你这台机器实测的，不是示例**：512GB 版、给 Linux **100GB**、Android 保留约 391.6GB。
> 如果你的机器不同（或以后换了容量），只需要改 `gpt_edit.py` 最后一个参数，其余不用动。

---

## 0. 为什么不用 parted

一加平板 Pro 的官方 Recovery 里**没有 `parted` / `sgdisk` / `fdisk`**，只有 `make_f2fs`、`mke2fs`、`partprobe`。

所以分区不是“进 recovery 敲 parted”，而是**在电脑上把新的 GPT 算好，再 `adb push` 进去用 `dd` 写回两个位置**（主表在 LBA1、备份表在末尾）。这套流程在本机跑通过，下面的脚本和数字都是当时实际用过的。

好处是：不依赖设备上有任何分区工具，全程可以在电脑上先干跑、先自检 CRC，确认无误再动盘。

---

## 1. 本机实测参数（照抄，不要改）

| 项 | 值 |
| :--- | :--- |
| 设备 | `caihong` / OPD2404 / SM8650（fastboot 里 `product` 显示 `pineapple`） |
| LBA 大小 | 4096 B |
| 磁盘总容量 | 507,028,439,040 B（共 123,786,240 个 LBA） |
| 末可用 LBA | 123,786,234 |
| `userdata` | 分区 14，原范围 3,769,068 → 123,786,234 |
| **新 `userdata`** | 3,769,068 → **99,372,287**（391.59 GB） |
| **新 `linux`** | **99,372,288** → 123,786,234（100.00 GB，24,413,947 个 LBA） |
| 备份 GPT 位置 | LBA 123,786,235 .. 123,786,239 |

### 已经分过区？跳过这一节

只要 `fastboot getvar partition-size:linux` 能返回 `0x17486FB000`，说明 `linux` 分区已经在，**分区这步不要再做一遍**，直接去刷镜像。

```sh
adb reboot bootloader
fastboot getvar partition-size:linux     # 期望 0x17486FB000（99,999,526,912 字节）
```

---

## 2. 进 root shell

```sh
adb reboot recovery
adb shell id                # 必须 uid=0(root)
```

不是 root 就停下，别继续。

---

## 3. 备份原始 GPT（两处都要备）

```sh
cd /tmp

# 主表区：LBA 0..63（含保护 MBR、主头、主分区表）
adb exec-out 'dd if=/dev/block/sda bs=4096 count=64 2>/dev/null' > gpt_head.bin

# 备份表区：LBA 123786235..123786239
adb exec-out 'dd if=/dev/block/sda bs=4096 skip=123786235 count=5 2>/dev/null' > gpt_backup_orig.bin

ls -l gpt_head.bin gpt_backup_orig.bin      # 262144 / 20480
```

> 必须用 `adb exec-out`。`adb shell 'dd …' >` 会把 `\n` 转成 `\r\n`，写回去就是一张废表。

---

## 4. 生成新分区表并自检

### 4.1 解析脚本（先核对现状）

```sh
cat > /tmp/gpt_dump.py <<'PY'
import struct, zlib, sys
p = sys.argv[1] if len(sys.argv) > 1 else 'gpt_head.bin'
d = open(p, 'rb').read()
off = next((o for o in (4096, 512) if d[o:o+8] == b'EFI PART'), None)
if off is None:
    sys.exit("未找到 'EFI PART'，前 32 字节: " + d[:32].hex())
bs = off
h = d[off:off+92]
crc_h = struct.unpack_from('<I', h, 16)[0]
my, alt, fu, lu = struct.unpack_from('<QQQQ', h, 24)
entlba = struct.unpack_from('<Q', h, 72)[0]
nent, esz = struct.unpack_from('<II', h, 80)
crc_e = struct.unpack_from('<I', h, 88)[0]
tmp = bytearray(h); struct.pack_into('<I', tmp, 16, 0)
ok_h = (zlib.crc32(bytes(tmp)) & 0xffffffff) == crc_h
eoff = entlba * bs
ents = d[eoff:eoff + nent * esz]
ok_e = (zlib.crc32(ents) & 0xffffffff) == crc_e
total = (alt + 1) * bs
print(f"块大小(LBA)     : {bs} B")
print(f"磁盘总容量      : {total} B = {total/1e9:.2f} GB")
print(f"GPT 头 CRC      : {'通过' if ok_h else '不通过'}")
print(f"分区表 CRC      : {'通过' if ok_e else '不通过'}")
print(f"首个/末可用 LBA : {fu} / {lu}")
print()
print(f"{'序号':>4}  {'名称':<18}{'起始LBA':>12}{'结束LBA':>12}{'大小':>12}")
print("-" * 62)
for i in range(nent):
    e = ents[i*esz:(i+1)*esz]
    if e[:16] == b'\0' * 16:
        continue
    s, en, attr = struct.unpack_from('<QQQ', e, 32)
    name = e[56:128].decode('utf-16-le', 'ignore').rstrip('\0')
    print(f"{i+1:>4}  {name:<18}{s:>12}{en:>12}{(en-s+1)*bs/1e9:>10.2f}GB")
PY

python3 /tmp/gpt_dump.py /tmp/gpt_head.bin
```

应当出现 `userdata 3769068 123786234 491.59GB`，两处 CRC 均“通过”。**对不上就停。**

### 4.2 生成新表

```sh
cat > /tmp/gpt_edit.py <<'PY'
import struct, zlib, uuid, sys
SRC  = sys.argv[1] if len(sys.argv) > 1 else 'gpt_head.bin'
WANT = float(sys.argv[2]) if len(sys.argv) > 2 else 100.0
ALIGN = 256
d = open(SRC, 'rb').read()
off = next((o for o in (4096, 512) if d[o:o+8] == b'EFI PART'), None)
if off is None: sys.exit("找不到 GPT 头")
bs = off
h = d[off:off+92]
my, alt, fu, lu = struct.unpack_from('<QQQQ', h, 24)
entlba = struct.unpack_from('<Q', h, 72)[0]
nent, esz = struct.unpack_from('<II', h, 80)
last_lba = alt
ents = bytearray(d[entlba*bs:][:nent*esz])
E = [ents[i*esz:(i+1)*esz] for i in range(nent)]
def name_of(e): return e[56:128].decode('utf-16-le', 'ignore').rstrip('\0')
idx  = next((i for i, e in enumerate(E) if e[:16] != b'\0'*16 and name_of(e) == 'userdata'), None)
free = next((i for i, e in enumerate(E) if e[:16] == b'\0'*16), None)
if idx is None: sys.exit("没找到 userdata")
if free is None: sys.exit("分区表已满")
us, ue, _ = struct.unpack_from('<QQQ', E[idx], 32)
want_lba  = int(WANT * 1e9 // bs)
lin_end   = lu
lin_start = lin_end - want_lba + 1
if lin_start % ALIGN: lin_start += ALIGN - (lin_start % ALIGN)
new_ue = lin_start - 1
if lin_start <= us + 2048: sys.exit("空间不足")
for i, e in enumerate(E):
    if i in (idx, free) or e[:16] == b'\0'*16: continue
    s, en, _ = struct.unpack_from('<QQQ', e, 32)
    if not (en < us or s > lin_end): sys.exit("与 %s 冲突" % name_of(e))
struct.pack_into('<Q', E[idx], 40, new_ue)
lin = bytearray(128)
lin[0:16]  = uuid.UUID('0fc63daf-8483-4772-8e79-3d69d8477de4').bytes_le
lin[16:32] = uuid.uuid4().bytes_le
struct.pack_into('<QQQ', lin, 32, lin_start, lin_end, 0)
lin[56:128] = 'linux'.encode('utf-16-le').ljust(72, b'\0')
E[free] = bytes(lin)
new_ents = b''.join(E)
crc_e = zlib.crc32(new_ents) & 0xffffffff
def mk_header(my_lba, alt_lba, ent_lba):
    b = bytearray(d[off:off+92])
    struct.pack_into('<Q', b, 24, my_lba); struct.pack_into('<Q', b, 32, alt_lba)
    struct.pack_into('<Q', b, 72, ent_lba); struct.pack_into('<I', b, 88, crc_e)
    struct.pack_into('<I', b, 16, 0)
    struct.pack_into('<I', b, 16, zlib.crc32(bytes(b)) & 0xffffffff)
    return bytes(b).ljust(bs, b'\0')
bak_lba = last_lba - (nent * esz) // bs
prim = mk_header(1, last_lba, 2) + new_ents
back = new_ents + mk_header(last_lba, 1, bak_lba)
open('gpt_primary.bin', 'wb').write(prim)
open('gpt_backup.bin', 'wb').write(back)
def check(tag, blob, ho, eo):
    hh = blob[ho:ho+92]; t = bytearray(hh); struct.pack_into('<I', t, 16, 0)
    ok1 = (zlib.crc32(bytes(t)) & 0xffffffff) == struct.unpack_from('<I', hh, 16)[0]
    ee = blob[eo:eo+nent*esz]
    ok2 = (zlib.crc32(ee) & 0xffffffff) == struct.unpack_from('<I', hh, 88)[0]
    print("自检 %s: 头CRC %s  表CRC %s" % (tag, 'OK' if ok1 else 'FAIL', 'OK' if ok2 else 'FAIL'))
check('主 GPT', prim, 0, bs); check('备 GPT', back, len(back)-bs, 0)
print()
print("%-12s%13s%13s%12s" % ('分区', '起始LBA', '结束LBA', '大小'))
print('-'*52)
for i in (idx, free):
    e = E[i]; s, en, _ = struct.unpack_from('<QQQ', e, 32)
    print("%-12s%13d%13d%10.2fGB" % (name_of(e), s, en, (en-s+1)*bs/1e9))
print()
print("写回：dd if=/tmp/gpt_backup.bin of=/dev/block/sda bs=4096 seek=%d conv=fsync" % bak_lba)
print("      dd if=/tmp/gpt_primary.bin of=/dev/block/sda bs=4096 seek=1 conv=fsync")
PY

python3 /tmp/gpt_edit.py /tmp/gpt_head.bin 100
```

`100` 就是“给 Linux 100GB”。想改大小只改这个数（按 GB 算，起始会向上对齐到 256 个 LBA）。

预期输出（本机已验证）：

```text
自检 主 GPT: 头CRC OK  表CRC OK
自检 备 GPT: 头CRC OK  表CRC OK

分区                  起始LBA        结束LBA        大小
----------------------------------------------------
userdata          3769068     99372287    391.59GB
linux            99372288    123786234    100.00GB

写回：dd if=/tmp/gpt_backup.bin of=/dev/block/sda bs=4096 seek=123786235 conv=fsync
      dd if=/tmp/gpt_primary.bin of=/dev/block/sda bs=4096 seek=1 conv=fsync
```

四个数必须完全一致：`3769068`、`99372287`、`99372288`、`123786234`。

---

## 5. 写回并回读校验

**先写备份表、后写主表**：中途断电时主表还是旧的，机器仍能正常开机。

```sh
adb push /tmp/gpt_backup.bin /tmp/gpt_primary.bin /tmp/

adb shell 'dd if=/tmp/gpt_backup.bin  of=/dev/block/sda bs=4096 seek=123786235 conv=fsync'
adb shell 'dd if=/tmp/gpt_primary.bin of=/dev/block/sda bs=4096 seek=1 conv=fsync'
adb shell 'sync; partprobe /dev/block/sda; echo partprobe=$?'
```

回读（读的是磁盘上的真实字节）：

```sh
adb exec-out 'dd if=/dev/block/sda bs=4096 count=64 2>/dev/null' > /tmp/gpt_after.bin
python3 /tmp/gpt_dump.py /tmp/gpt_after.bin
```

必须看到：两处 `CRC 通过`、`userdata` 变成 391.59 GB、末尾多一行 `linux 99372288 123786234 100.00GB`。

**不对就立刻回滚**（见第 8 节）。

---

## 6. 让 bootloader 认账

```sh
adb reboot bootloader
fastboot getvar partition-size:linux     # 期望 0x17486FB000
fastboot getvar current-slot             # 仍应是 a
```

`partition-size:linux` 为空 = GPT 没写对，回第 5 节检查。

---

## 7. 格式化 userdata（必做）

`userdata` 现在是 391.59 GB，但里面那份 f2fs 还是按 491.59 GB 建的，Android 挂载会失败。

进 recovery → **清除数据 / 格式化数据分区**，格完正常启动，ColorOS 就能用了。

分完再回 Fastboot 刷镜像：

```sh
adb reboot bootloader
fastboot --disable-verity --disable-verification flash vbmeta_b vbmeta_disabled_b.img
fastboot erase dtbo_b
fastboot flash boot_b caihong-boot-linux.img
fastboot flash linux caihong-ubuntu26-rootfs.ext4.sparse.img
fastboot set_active b
fastboot reboot
```

完整顺序见 [../README.md](../README.md) 与 [README.md](README.md)。

---

## 8. 回滚（任一步出错都能回到出厂分区表）

```sh
cd /tmp
dd if=gpt_head.bin of=gpt_primary_orig.bin bs=4096 skip=1 count=5 status=none
adb push gpt_backup_orig.bin gpt_primary_orig.bin /tmp/
adb shell 'dd if=/tmp/gpt_backup_orig.bin  of=/dev/block/sda bs=4096 seek=123786235 conv=fsync'
adb shell 'dd if=/tmp/gpt_primary_orig.bin of=/dev/block/sda bs=4096 seek=1 conv=fsync'
adb shell 'sync; partprobe /dev/block/sda'
```

只回滚启动槽（不碰分区表）：

```sh
fastboot set_active a && fastboot reboot
```

---

## 9. 双系统切换

电脑端（Fastboot）：

```sh
# 回 Android
fastboot set_active a && fastboot reboot
# 进 Ubuntu
fastboot set_active b && fastboot reboot
```

Ubuntu 内切回 Android：

```bash
sudo caihong-slot android --reboot
```

或在应用菜单点 **“切换到 Android”**。

Android 内切回 Ubuntu：用 `CaihongSwitcher.apk`（需 Root），或在已 Root 的终端里：

```bash
su
bootctl set-active-boot-slot 1
reboot
```

> `bootctl` 是 Android 侧的另一个二进制，语法本来就是 `set-active-boot-slot`；
> fastboot 那边是下划线形式 `fastboot set_active a`，两者别混。

---

## 10. 救砖

进不去时按 **电源键 + 音量下** 强制进 Fastboot，切回 Slot A 回原厂 ColorOS：

```sh
fastboot set_active a
fastboot reboot
```

分区表也坏了就执行第 8 节回滚。
