# scripts/p26/ — 26.04 线的真文件（P1 收尾后就是唯一真源，可以手改）

## 这三份是什么

| 文件 | 作用 |
|---|---|
| `build_rootfs.sh` | 26.04 rootfs 全量构建：解 base tarball → chroot apt 装 KDE Plasma 6 → 平台资产 → 出 sparse 镜像 |
| `verify_rootfs.sh` | 26.04 全量校验：会话文件 / 包名 / OSK 二进制 / 服务 / ldd / CRLF / sparse 元数据 |
| `pack_and_verify.sh` | 已建好的 `/var/cache/ubuntu_kde_build` 增量打包 + 调上面的校验 |

入口：`scripts/build_rootfs.sh`（dpkg 装配版构建）、`scripts/pack_rootfs.sh`（打包）都是薄入口，
`exec` 到这里；`scripts/build_ubuntu_kde.sh 26.04` 走 `scripts/profiles/26.04.env` 的 `ENTRY`，
直接指到 `build_rootfs.sh`。

## 来历（已完成的历史，别重复做）

这三份是 `.github/workflows/p1-land-2604.yml` 在 CI 里用
`PROFILE_ONLY=1 bash scripts/build_ubuntu26_kde.sh` 跑出来的：那套机制用三张精确计数表
（`RULES_BUILD` / `RULES_VERIFY` / `RULES_PACK`）就地改写 24.04 三件，改完自检（gone 正则 +
must-appear），再把结果拷到这里提交。

**P1 收尾已把机制删掉**：`scripts/build_ubuntu26_kde.sh`、`tools/make_pack_script.py`、
`p1-land-2604.yml` 全部删除，24.04 三件搬进 `scripts/legacy/` 冻结。从此这里就是真文件，
改 26.04 就改这三份，不再有「改写 + 计数断言」这一层。

## 两个已修的老坑

1. `WORKSPACE` 曾写 `$SCRIPT_DIR/..`，搬进 `scripts/p26/` 后解析成 `scripts/`，所有
   `deploy/`、`scripts/` 相对路径全错。已改 `../..`。
2. `pack_and_verify.sh` 末尾曾调 24.04 的 `verify_ubuntu_kde_rootfs.sh`，包名/会话名对不上会
   报一堆假失败。已改调同目录的 `verify_rootfs.sh`。
