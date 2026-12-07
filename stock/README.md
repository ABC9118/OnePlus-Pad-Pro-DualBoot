# stock/ —— 原厂 boot.img 投放处

05 产线在 `with_boot=true` 时会读这里的压缩包来打 kShimC 补丁。

## 要求

1. 文件名固定：`stock/boot.zip`。
2. 压缩包**根目录**下必须有一个 `boot*.img`（直接压缩 `boot.img`，不要再套一层文件夹）。
3. 必须是**本机原厂、未打补丁**的 `boot.img`，且满足：
   - Android boot header **v4**
   - ramdisk 为空（`ramdisk_size = 0`）
   - 无 boot signature（未签名/原厂签名态即可）
4. 提取方式（任一）：

```bash
# 从设备直接读（需 root）
adb shell su -c 'dd if=/dev/block/by-name/boot_a of=/sdcard/boot_stock.img'
adb pull /sdcard/boot_stock.img boot.img

# 从官方 OTA / 固件包里取 boot.img
```

5. 打包并校验：

```bash
zip -9 boot.zip boot.img
sha256sum boot.zip            # 记下来，写进下面的表格
```

## 记录表

| 来源 | 版本 | sha256 | 日期 |
|---|---|---|---|
|  |  |  |  |

## 注意

- 这个 zip 会进 Git 仓库，体积请控制在 100 MiB 以内（boot 一般 60～100 MiB，GitHub 单文件上限 100 MiB）。超了就改用 release 附件，并把 `config/kshim.env` 的 `KSHIM_STOCK_BOOT_ZIP` 指向下载后的本地路径。
- 换固件版本后必须重传，header 版本或 ramdisk 形态变了，打补丁会直接失败。
