#!/usr/bin/env python3
"""caihong 适配补丁：在 CI 里对克隆下来的上游 kShimC 源码做最小改动。

不做 fork 的原因：下列每一处都是可判定的单点修改，用「文本必须唯一命中」的
补丁比长期维护一个分叉分支更省事；上游一旦改了这些地方，补丁会直接报错退出，
而不是静默失效在设备上表现为怪现象。

用法：
    python3 scripts/prod/kshim_caihong_patches.py <kShimC 源码根目录>
"""
import sys
from pathlib import Path


def edit(root: Path, relpath: str, old: str, new: str, why: str) -> None:
    p = root / relpath
    if not p.is_file():
        raise SystemExit(f"error: 找不到 {relpath}，上游目录结构变了？")
    s = p.read_text(encoding="utf-8")
    n = s.count(old)
    if n != 1:
        raise SystemExit(
            f"error: {relpath} 里待替换文本命中 {n} 次（必须 1 次），补丁失效：{why}"
        )
    p.write_text(s.replace(old, new, 1), encoding="utf-8")
    print(f"  patched {relpath}: {why}")


def patch_boot_cmdline(root: Path) -> None:
    # 上游无条件把三个诊断槽（~240 B）写进 boot 头 cmdline 字段。原厂该字段为空，
    # ABL 运行时才在其后拼 touch_panel0= / rootwait / ro / init=/init。注入后总长超
    # 出 ABL 缓冲，尾部被截断，Novatek 驱动找不到 touch_panel0=0:novatek,nf_nt36532，
    # 直接判 spi0.0 probe 失败 —— 安卓能进但完全无触摸。
    old = (
        "    slots = ' '.join(k+'='+value for k in "
        "('kshimreport.kshim_probe','kshimreport.kshim_s0','androidboot.kshim_s1')).encode()"
    )
    new = "    slots = b''  # caihong: 不注入诊断槽（会撑爆 ABL cmdline，截断 touch_panel0=）"
    edit(root, "tools/build_external_boot.py", old, new, "关闭诊断槽，保住原厂 cmdline")


def patch_menu_chinese(root: Path) -> None:
    # ext4 模式的这份 Kconfig 被 build_boot_tools.py 原样 copy 成 kShimC 的 .config，
    # 所以默认语言就在这里定。中文文案 128/128 都在 menu_locale.c 里，字形也已在
    # 字体子集（它的 required-text 就是扫 menu_locale.c / menu_text.h / menu_atlas.h），
    # 所以这里只改一个开关就够了，不需要重建字体、不需要翻译。
    old = "# CONFIG_KSHIM_MENU_CHINESE is not set\n"
    new = "CONFIG_KSHIM_MENU_CHINESE=y\n"
    edit(root, "boot/kshim-ext4.config", old, new,
         "菜单默认简体中文（语言页仍可切回 English）")


def patch_device_model_ui(root: Path) -> None:
    # 页脚用 OnePlus Pad Pro · OPD2404（不是 Pad 2 Pro / OPD2413），再接 build 号。
    # 字符集只有 ASCII + U+00B7，都在字体子集的 Latin-1 范围内，不用重建字体。
    old = (
        '  AtlasText(mAtlasRoot, "OnePlus Pad 2 Pro \\u00b7 OPD2413 \\u00b7 v" '
        "KSHIM_BUILD_VERSION, mAtlasBodyFont,"
    )
    new = (
        '  AtlasText(mAtlasRoot, "OnePlus Pad Pro \\u00b7 OPD2404 \\u00b7 v" '
        "KSHIM_BUILD_VERSION, mAtlasBodyFont,"
    )
    edit(root, "boot/vendor/kshim/src/ui/menu_atlas.h", old, new,
         "页脚改为 OnePlus Pad Pro · OPD2404")


def patch_board_enum(root: Path) -> None:
    old = "    DEVICE_BOARD_ONEPLUS_PAD2PRO,\n};"
    new = (
        "    DEVICE_BOARD_ONEPLUS_PAD2PRO,\n"
        "    DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG,\n};"
    )
    edit(root, "boot/vendor/kshim/src/include/device_info.h", old, new,
         "新增 caihong board 枚举")


def patch_soc_enum(root: Path) -> None:
    old = "    DEVICE_SOC_SM8850,\n};"
    new = (
        "    DEVICE_SOC_SM8850,\n"
        "    DEVICE_SOC_SM8650,\n};"
    )
    edit(root, "boot/vendor/kshim/src/include/device_info.h", old, new,
         "新增 SM8650 枚举（追加在末尾，不动既有取值）")


def patch_board_detect(root: Path) -> None:
    src = "boot/vendor/kshim/src/dt/device_info.c"
    edit(root, src,
         "    bool truncated, tb322, tb323, pad2pro, soc8750, soc8850;",
         "    bool truncated, tb322, tb323, pad2pro, caihong, soc8750, soc8850, soc8650;",
         "board/soc 判定增加 caihong、sm8650 标志位")

    anchor = (
        '        pad2pro = list_contains(compatible, compat_len, "qcom,sunp") '
        '&& stock_pad2pro(validated_fdt);'
    )
    added = (
        anchor + "\n"
        '        caihong = list_contains(compatible, compat_len, "qcom,pineapple") &&\n'
        '                  model && model[0] && strstr(model, ",caihong") != NULL;\n'
        '        soc8650 = list_contains(compatible, compat_len, "qcom,pineapple") ||\n'
        '                  list_contains(compatible, compat_len, "qcom,sm8650");'
    )
    edit(root, src, anchor, added,
         "pineapple + model 尾缀 ,caihong 识别为一加平板 Pro；SoC 认 SM8650")

    old = (
        "        if ((unsigned)tb322 + (unsigned)tb323 + (unsigned)pad2pro == 1)\n"
        "            info->board = tb322 ? DEVICE_BOARD_TB322FC : tb323 ? DEVICE_BOARD_TB323FU :\n"
        "                          DEVICE_BOARD_ONEPLUS_PAD2PRO;"
    )
    new = (
        "        if ((unsigned)tb322 + (unsigned)tb323 + (unsigned)pad2pro + (unsigned)caihong == 1)\n"
        "            info->board = tb322 ? DEVICE_BOARD_TB322FC : tb323 ? DEVICE_BOARD_TB323FU :\n"
        "                          caihong ? DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG :\n"
        "                          DEVICE_BOARD_ONEPLUS_PAD2PRO;"
    )
    edit(root, src, old, new, "board 结算纳入 caihong（互斥判断）")

    old = (
        "        if (soc8750 != soc8850)\n"
        "            info->soc = soc8750 ? DEVICE_SOC_SM8750 : DEVICE_SOC_SM8850;"
    )
    new = (
        "        if ((unsigned)soc8750 + (unsigned)soc8850 + (unsigned)soc8650 == 1)\n"
        "            info->soc = soc8750 ? DEVICE_SOC_SM8750 :\n"
        "                        soc8850 ? DEVICE_SOC_SM8850 : DEVICE_SOC_SM8650;"
    )
    edit(root, src, old, new, "SoC 结算改为三方互斥")


def patch_board_names(root: Path) -> None:
    src = "boot/vendor/kshim/src/core/platform.c"
    old = '             info->board == DEVICE_BOARD_ONEPLUS_PAD2PRO ? "OnePlus Pad 2 Pro (OPD2413)" :\n'
    new = old + '             info->board == DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG ? "OnePlus Pad Pro (OPD2404)" :\n'
    edit(root, src, old, new, "设备信息页显示正确型号")

    old = '             info->soc == DEVICE_SOC_SM8850 ? "SM8850" :\n'
    new = old + '             info->soc == DEVICE_SOC_SM8650 ? "SM8650" :\n'
    edit(root, src, old, new, "设备信息页显示 SM8650")

    old = '    if (board == DEVICE_BOARD_ONEPLUS_PAD2PRO) return "OnePlus Pad 2 Pro";\n'
    new = old + '    if (board == DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG) return "OnePlus Pad Pro";\n'
    edit(root, src, old, new, "设置页机型名称")

    old = '    if (board == DEVICE_BOARD_ONEPLUS_PAD2PRO) return "OPD2413";\n'
    new = old + '    if (board == DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG) return "OPD2404";\n'
    edit(root, src, old, new, "设置页机型代码")


def patch_tlmm_keys(root: Path) -> None:
    src = "boot/vendor/kshim/src/dt/keys.c"
    old = (
        "  for (Index = 0; Index < sizeof(Layouts) / sizeof(Layouts[0]); Index++) {\n"
        "    if (fdt_node_check_compatible(Blob, Provider,\n"
        "                                  Layouts[Index].Compatible) == 0)\n"
        "      return Layouts[Index].GpioCount;\n"
        "  }\n"
        "  return 0U;\n}"
    )
    new = (
        "  for (Index = 0; Index < sizeof(Layouts) / sizeof(Layouts[0]); Index++) {\n"
        "    if (fdt_node_check_compatible(Blob, Provider,\n"
        "                                  Layouts[Index].Compatible) == 0)\n"
        "      return Layouts[Index].GpioCount;\n"
        "  }\n"
        "  /* caihong: SM8650 的 TLMM（qcom,sm8650-tlmm）不在上表，会导致整组\n"
        "   * 按键解析失败、菜单三键全无响应。未知的 Qualcomm TLMM provider\n"
        "   * 改用 reg 大小推导 GPIO 数；调用方另有 dt_contains() 兑底，多算\n"
        "   * 也只会被那个检查挡下，不会越界。 */\n"
        "  {\n"
        "    int CompatibleLength = 0;\n"
        "    const char *Compatible =\n"
        "        fdt_getprop(Blob, Provider, \"compatible\", &CompatibleLength);\n"
        "    struct dt_range Range;\n"
        "    if (Compatible != NULL && CompatibleLength > 0 &&\n"
        "        QcomFdtStringContains(Compatible, CompatibleLength, \"-tlmm\") &&\n"
        "        dt_reg(Blob, Provider, 0, &Range) == 0 &&\n"
        "        Range.size >= 2U * (uint64_t)QCOM_TLMM_GPIO_STRIDE)\n"
        "      return (uint32_t)(Range.size / (uint64_t)QCOM_TLMM_GPIO_STRIDE);\n"
        "  }\n"
        "  return 0U;\n}"
    )
    edit(root, src, old, new, "支持 qcom,sm8650-tlmm（音量下键在 TLMM GPIO6）")


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit("用法: kshim_caihong_patches.py <kShimC 源码根目录>")
    root = Path(sys.argv[1])
    if not (root / "tools/build_external_boot.py").is_file():
        raise SystemExit(f"error: {root} 不像 kShimC 源码根目录")
    print("caihong 适配补丁：")
    patch_boot_cmdline(root)
    patch_menu_chinese(root)
    patch_device_model_ui(root)
    patch_board_enum(root)
    patch_soc_enum(root)
    patch_board_detect(root)
    patch_board_names(root)
    patch_tlmm_keys(root)
    print("全部补丁已落上（8 组）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
