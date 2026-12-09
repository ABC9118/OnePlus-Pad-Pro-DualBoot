# {{RELEASE_TITLE}}

{{NOTES_EXTRA}}

## 本版包含
{{ASSET_TABLE}}

## 1. 校验
```bash
sha256sum -c SHA256SUMS.release
```

## 2. 合并切片（rootfs 是分卷的）
```bash
# Linux / macOS
cat caihong-2604-gnome-base-rootfs.ext4.sparse.img.zst.part-* > rootfs.img.zst
# Windows（cmd）
copy /b caihong-2604-gnome-base-rootfs.ext4.sparse.img.zst.part-00+...part-01 rootfs.img.zst
```

## 3. 解压
```bash
zstd -d rootfs.img.zst -o rootfs.sparse.img
```

## 4. 转成 raw（fastboot 需要 raw）
```bash
# Linux
sudo apt install -y android-sdk-libsparse-utils
simg2img rootfs.sparse.img linux.img
# Windows / 没有 simg2img 的环境：用仓内 tools/simg2img.py
python tools/simg2img.py rootfs.sparse.img linux.img
```

## 5. 刷入（推荐 fastbootd）
```bash
adb reboot bootloader
fastboot reboot fastboot          # 进 fastbootd，大分区写入更稳
fastboot flash ARMADA_BOOT ARMADA_BOOT-{{KSHIM_VER}}.img
fastboot flash boot boot_kshim-{{KSHIM_VER}}.img
fastboot flash linux linux.img    # 30 GiB 镜像，USB3 约 15–25 分钟
fastboot reboot
```

<details><summary>备选：bootloader 直刷（fastbootd 不可用时）</summary>

```bash
fastboot flash ARMADA_BOOT ARMADA_BOOT-{{KSHIM_VER}}.img
fastboot flash boot boot_kshim-{{KSHIM_VER}}.img
fastboot flash linux linux.img
fastboot reboot
```
大镜像在 bootloader 下可能超时（`Write to device failed`），失败就重进 fastbootd。
</details>

<details><summary>备选：设备内一键脚本（已能进 caihong 系统时）</summary>

```bash
sudo bash ops/flash-rootfs.sh -t <本版 tag>                    # 只刷 linux（rootfs）
sudo bash ops/flash-rootfs.sh -t <本版 tag> --boot --kshim     # 连 boot 两个分区一起刷
```
脚本自动下载、校验、流式写入，不落 30 GiB raw 临时文件。
</details>

## 6. 首次开机
- 60–90 s 黑屏是正常的（rootfs 首次挂载 + 服务首启）；
- rootfs 首次启动会自动 `resize2fs` 撑满 92.1 GiB（`x-systemd.growfs`），`df -h /` 看到 30 G 不用慌，等一次重启；
- 不要执行 `fastboot -w`，会清掉 userdata。

## 账号
普通用户 `{{USER_NAME}}`，root 密码见构建参数（不写明文）。
