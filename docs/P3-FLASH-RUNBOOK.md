# P3 刷入作业单（真机）

配套 `P3-KSHIM.md`，记录 2026-12-08 真机验证后确定下来的刷写顺序与现象对照。
本节结论优先于 `P3-KSHIM.md` 的「验收」小节。

## 一句话

能开机需要三样东西同时到位：`vbmeta_a` 关掉校验、`ARMADA_BOOT` 里的 `state.env` 不是空洞、
两张镜像同版本成对刷。把 `vbmeta_a` 和 `state.env` 弄错时，现象都不像「弄错了」，很容易绕远路。

## 1. `vbmeta_a` 关校验：一次性，且必须做

`fastboot boot <img>` 是内存直跳，不查 `vbmeta_a` 里那条对 `boot` 的 hash 描述符；
`fastboot flash boot` 之后走正常启动路径，描述符对不上就是「出 logo 零点几秒 → 回 bootloader」。

```bash
# 备份原件（回滚点，必须留）
adb shell su -c 'dd if=/dev/block/by-name/vbmeta_a of=/sdcard/vbmeta_a.img bs=4096'
adb pull /sdcard/vbmeta_a.img ~/caihong/part/vbmeta_a.img

# 关校验（fastboot 自己改写 vbmeta 头的 flags = 0x3，保留 chain 描述符）
fastboot --disable-verity --disable-verification flash vbmeta_a ~/caihong/part/vbmeta_a.img
```

- 回滚：`fastboot flash vbmeta_a ~/caihong/part/vbmeta_a.img`
- 副作用：dm-verity 与验签关闭，OTA 失效（本项目不走 OTA）
- 只在已解锁状态下成立；改 flags 后签名必然对不上，靠的是解锁态 ABL 不追究

原厂 `boot.img` 自带的 AVB footer 是 `algorithm=NONE`、auth block 0（本来就不带签名），
所以差异只可能在 `vbmeta_a` 的 hash 描述符上，不用去折腾 `boot.img` 的 footer。

## 2. 两张镜像必须同版本成对刷

```bash
fastboot flash ARMADA_BOOT ARMADA_BOOT.img
fastboot flash boot boot_kshim.img
```

`state.env`、`Image`、`board.dtb`、`manifest.conf` 全在 `ARMADA_BOOT` 里，
`boot_kshim.img` 只是菜单运行体。只刷 `boot` 就会出现「菜单还在读上一版内核/旧状态」。

## 3. `state.env` 不能是稀疏文件

`mke2fs -d` 会把全零文件写成 `Blockcount: 0` 的空洞，`kshim_ext4_map_span()` 见
`pblock == 0` 直接返回 `KSHIM_STORAGE_FORMAT`，菜单报「配置文件无效」。
用 `#` 填充：`head -c 8192 /dev/zero | tr '\0' '#'`。
`#` 同时在 `slot_is_empty()` 白名单（`#`/`\n`/`\r`/空格）里，因此既真实占块、
又被当成空 slot（→ `EMPTY` → `READY`），写入立即可用。
产线已硬校验「8192 字节 + 两块连续实分配」。

## 4. 现象对照

| 菜单/设备现象 | 真实原因 | 处置 |
|---|---|---|
| 页脚 `claim … b-22`，读不到 `/boot` | CAP bit29（LSDB）被判不支持 | 已修（补丁放行 bit29） |
| 「无配置文件(/boot/kshim/state.env)」 | 文件不存在（老镜像） | 刷新版 `ARMADA_BOOT.img` |
| 「配置文件无效」，要求 8 KB | 文件存在但空洞或大小 ≠ 8192 | 刷带 `#` 填充的 `ARMADA_BOOT.img` |
| `fastboot boot` 正常、刷入后秒回 bootloader | `vbmeta_a` 校验未关 | 按 §1 关校验 |
| 只换 `boot` 后菜单状态/内核没变 | 载荷在 `ARMADA_BOOT` | 两张一起刷 |

## 5. 刷完后必须验的两条

1. 菜单进得去、`ARMADA_BOOT` 能读（页脚 stage 为 `ext4`）。
2. 进菜单改一项设置（语言或超时）→ 重启再进 → 改动还在。
   只消失报错不算通过，因为「空 slot → READY」本来就不需要写；能保存才证明
   双槽轮换、CRC 与原地块写都成立。

## 6. rootfs 接入（P5 前置）

`linux`（sda15）是独立根分区，引导信息不进 rootfs：内核与 DTB 由 `ARMADA_BOOT` 提供，
cmdline 已固定为 `root=PARTLABEL=linux rootfstype=ext4 rw rootwait`。因此：

- 分区标签必须保持 `linux`（改了 cmdline 就得跟着改）；
- rootfs 里不要装 grub / systemd-boot（无 UEFI 路径，白装）；
- 内核模块必须按 `uname -r` 落到 rootfs 的 `/lib/modules/<release>/`，否则触摸/DRM/充电全废；
- `/etc/fstab` 用 `by-partlabel` 引用，不要写死 UUID（重刷后 UUID 会变）。
