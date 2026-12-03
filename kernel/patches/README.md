# kernel/patches

`mainline-kernel` 工作流会把这里的补丁按文件名顺序合入主线内核。

## 需要的补丁

- `sm8650-oneplus-caihong` 设备树序列（`dt-bindings: arm: qcom` + `arm64: dts: qcom`）
- 配套的 panel 驱动（双 DSI、双 DSC，需要 `slice_per_pkt = 2`）

来源：`lore.kernel.org` 搜索 `sm8650-oneplus-caihong`，作者 Pengyu Luo（mitltlatltl@gmail.com）。
用 `b4 shazam <msgid>` 或页面上的 mbox 链接取完整序列。

## 命名

- `*.patch`：`git apply -3` 合入
- `*.mbox`：`git am` 合入（lore 直接下载的 mbox 就是这种）

两种不要混用同一份改动。
