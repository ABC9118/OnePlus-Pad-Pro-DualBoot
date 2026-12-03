# scripts/legacy/ — 已冻结的 24.04 三件

| 文件 | 作用 |
|---|---|
| `build_ubuntu24_kde_clean.sh` | 24.04 noble + KDE Plasma 5.27 全量构建（唯一真源，1,089 行） |
| `verify_ubuntu_kde_rootfs.sh` | 24.04 全量校验 |
| `fast_pack_and_verify.sh` | 24.04 增量打包 + 调上面的校验 |

## 为什么搬进来

这几份原来是 `scripts/` 根下的唯一真源，26.04 靠一个 251 行的「断言式改写器」在 CI 现场把它们
改写成 resolute + Plasma 6 再跑。P1 把改写结果落成真文件放进 `scripts/p26/` 之后，改写器就只剩
副作用，已删除（commit `2af8c8c`）。24.04 线冻结，原样搬到这里，**内容不再改动**。

tag：`p1-legacy-frozen`。

## 调用关系

`scripts/build_ubuntu_kde.sh 24.04` → 读 `scripts/profiles/24.04.env` 的 `ENTRY` →
`exec scripts/legacy/build_ubuntu24_kde_clean.sh`。

搬目录时把三份脚本里的 `WORKSPACE` 从 `$SCRIPT_DIR/..` 改成 `$SCRIPT_DIR/../..`（否则会解析成
`scripts/`，`deploy/`、`scripts/patches/` 全部指错），`fast_pack_and_verify.sh` 内部对校验脚本的
调用也改成同目录的 `verify_ubuntu_kde_rootfs.sh`。除此之外没动一行逻辑。

## 别在这里加新东西

24.04 已冻结（用户拍板）。新功能一律进 `scripts/p26/` 或 `packaging/`。
