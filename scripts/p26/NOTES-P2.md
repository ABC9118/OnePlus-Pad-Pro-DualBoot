# P2 笔记：被覆盖的包文件

`p2-scan-overrides`（run 47102223991）用 `dpkg -V` 在线上镜像上做了全量校验，结论：

| 类别 | 数量 | 判断 |
| --- | --- | --- |
| `missing` | 8,082 | 镜像构建时按 `--path-exclude` 砍掉的 `/usr/share/doc`、`/usr/share/locale/*.mo`，属预期 |
| 内容被改（普通文件） | 2 | `/usr/bin/powerprofilesctl`、`/usr/libexec/power-profiles-daemon` — 自编 PPD，按决定废弃，不保留 |
| 内容被改（conffile） | 1 | `/etc/bluetooth/main.conf`（bluez）→ 已收进 `caihong-platform` |
| 软链→真文件（`dpkg -V` 看不见） | 1 | `/usr/share/alsa/ucm2/conf.d/sm8650/SM8650-MTP.conf`（alsa-ucm-conf）→ 已收进 `caihong-platform` |

后两项的处理方式：文件放进 `packaging/caihong-platform/tree/`（`make_tree.py` 最后覆盖），
control 里加 `Replaces: bluez, alsa-ucm-conf`（Debian 政策 7.6.1：Replaces 的包可以接管对方 conffile），
清单落在 `packaging/overrides.tsv`。

为什么之前没发现：P0 的分类只枚举「不属于任何 apt 包」的文件；这两个文件是**包的白产**，
只是内容被设备适配层改过，所以在 `unowned-ours.txt` 里根本不存在，deb 线就自然丢了。
`dpkg -V` 用的是 `/var/lib/dpkg/info/*.md5sums` 里的原始校验和，不需要下载任何 `.deb`，
是这类差异唯一便宜的查法；唯一盲区是软链被替成真文件（md5sums 不收录软链）。
