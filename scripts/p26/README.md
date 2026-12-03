# scripts/p26/ — 26.04 线的真文件（由 CI 产出，不要手改）

## 这三份是怎么来的

`.github/workflows/p1-land-2604.yml` 在 CI 里跑：

```
PROFILE_ONLY=1 bash scripts/build_ubuntu26_kde.sh
```

`build_ubuntu26_kde.sh` 会用三张精确计数表（`RULES_BUILD` / `RULES_VERIFY` / `RULES_PACK`）
就地改写 `scripts/` 下的 24.04 三件，改完自检（gone 正则 + must-appear），然后
`PROFILE_ONLY=1` 直接退出。workflow 把改写后的三份拷到这里再提交，同时
`git checkout --` 还原 24.04 原件。

对应关系：

| 这里 | 源头（24.04 原件，已冻结） |
|---|---|
| `build_rootfs.sh` | `scripts/build_ubuntu24_kde_clean.sh` |
| `verify_rootfs.sh` | `scripts/verify_ubuntu_kde_rootfs.sh` |
| `pack_and_verify.sh` | `scripts/fast_pack_and_verify.sh` |

## 现在是暂存位

还没接进任何 workflow。下一步是拿 `build_rootfs.sh` 做 dpkg 化：
把「从 Arch 镜像 rsync 手拷」换成「`dpkg -i dist/caihong-*.deb`」，
改完后再把这三份提到 `scripts/` 根部、24.04 三件进 `scripts/legacy/` 打 tag。

## 不要直接编辑

手改会和下次 CI 产出冲突；要改就改源头或改生成器，然后重跑 workflow。
