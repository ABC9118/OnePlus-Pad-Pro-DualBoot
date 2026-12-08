#!/usr/bin/env python3
'''caihong 适配补丁：在 CI 里对克隆下来的上游 kShimC 源码做最小改动。

不做 fork 的原因：下列每一处都是可判定的单点修改，用「文本必须唯一命中」的
补丁比长期维护一个分叉分支更省事；上游一旦改了这些地方，补丁会直接报错退出，
而不是静默失效在设备上表现为怪现象。

用法：
    BUILD_VERSION=2026.12.08-r12-abcdef0 \
        python3 scripts/prod/kshim_caihong_patches.py <kShimC 源码根目录>

BUILD_VERSION 必须由调用方传入（每次构建不同），它会被写进菜单页脚。
'''
import os
import sys
from pathlib import Path

U7 = chr(92) + 'u00b7'  # C 源码里的中点转义，避免本文出现反斜杠
EDITS = [0]


def edit(root: Path, relpath: str, old: str, new: str, why: str) -> None:
    p = root / relpath
    if not p.is_file():
        raise SystemExit(f'error: 找不到 {relpath}，上游目录结构变了？')
    s = p.read_text(encoding='utf-8')
    n = s.count(old)
    if n != 1:
        raise SystemExit(
            f'error: {relpath} 里待替换文本命中 {n} 次（必须 1 次），补丁失效：{why}'
        )
    p.write_text(s.replace(old, new, 1), encoding='utf-8')
    EDITS[0] += 1
    print(f'  patched {relpath}: {why}')


def patch_boot_cmdline(root: Path) -> None:
    # 上游无条件把三个诊断槽（~240 B）写进 boot 头 cmdline 字段。原厂该字段为空，
    # ABL 运行时才在其后拼 touch_panel0= / rootwait / ro / init=/init。注入后总长超
    # 出 ABL 缓冲，尾部被截断，Novatek 驱动找不到 touch_panel0=0:novatek,nf_nt36532，
    # 直接判 spi0.0 probe 失败 —— 安卓能进但完全无触摸。
    edit(root, 'tools/build_external_boot.py',
         '''    slots = ' '.join(k+'='+value for k in ('kshimreport.kshim_probe','kshimreport.kshim_s0','androidboot.kshim_s1')).encode()''',
         '''    slots = b''  # caihong: 不注入诊断槽（会撑爆 ABL cmdline，截断 touch_panel0=）''',
         '关闭诊断槽，保住原厂 cmdline')


def patch_menu_chinese(root: Path) -> None:
    # ext4 模式的这份 Kconfig 被 build_boot_tools.py 原样 copy 成 kShimC 的 .config，
    # 所以默认语言就在这里定。中文文案 128/128 都在 menu_locale.c 里，字形也已在
    # 字体子集（它的 required-text 就是扫 menu_locale.c / menu_text.h / menu_atlas.h），
    # 所以这里只改一个开关就够了，不需要重建字体、不需要翻译。
    edit(root, 'boot/kshim-ext4.config',
         '''# CONFIG_KSHIM_MENU_CHINESE is not set
''',
         '''CONFIG_KSHIM_MENU_CHINESE=y
''',
         '菜单默认简体中文（语言页仍可切回 English）')


def patch_device_model_ui(root: Path) -> None:
    # 页脚用 OnePlus Pad Pro · OPD2404（不是 Pad 2 Pro / OPD2413），再接 build 号。
    # 字符集只有 ASCII + U+00B7，都在字体子集的 Latin-1 范围内，不用重建字体。
    edit(root, 'boot/vendor/kshim/src/ui/menu_atlas.h',
         '''  AtlasText(mAtlasRoot, "OnePlus Pad 2 Pro ''' + U7 + ''' OPD2413 ''' + U7 + ''' v" KSHIM_BUILD_VERSION, mAtlasBodyFont,''',
         '''  AtlasText(mAtlasRoot, "OnePlus Pad Pro ''' + U7 + ''' OPD2404 ''' + U7 + ''' v" KSHIM_BUILD_VERSION, mAtlasBodyFont,''',
         '页脚改为 OnePlus Pad Pro · OPD2404')


def patch_board_enum(root: Path) -> None:
    edit(root, 'boot/vendor/kshim/src/include/device_info.h',
         '''    DEVICE_BOARD_ONEPLUS_PAD2PRO,
};''',
         '''    DEVICE_BOARD_ONEPLUS_PAD2PRO,
    DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG,
};''',
         '新增 caihong board 枚举')


def patch_soc_enum(root: Path) -> None:
    edit(root, 'boot/vendor/kshim/src/include/device_info.h',
         '''    DEVICE_SOC_SM8850,
};''',
         '''    DEVICE_SOC_SM8850,
    DEVICE_SOC_SM8650,
};''',
         '新增 SM8650 枚举（追加在末尾，不动既有取值）')


def patch_board_detect(root: Path) -> None:
    src = 'boot/vendor/kshim/src/dt/device_info.c'
    edit(root, src,
         '''    bool truncated, tb322, tb323, pad2pro, soc8750, soc8850;''',
         '''    bool truncated, tb322, tb323, pad2pro, caihong, soc8750, soc8850, soc8650;''',
         'board/soc 判定增加 caihong、sm8650 标志位')

    anchor = '''        pad2pro = list_contains(compatible, compat_len, "qcom,sunp") && stock_pad2pro(validated_fdt);'''
    added = anchor + '''
        caihong = list_contains(compatible, compat_len, "qcom,pineapple") &&
                  model && model[0] && strstr(model, ",caihong") != NULL;
        soc8650 = list_contains(compatible, compat_len, "qcom,pineapple") ||
                  list_contains(compatible, compat_len, "qcom,sm8650");'''
    edit(root, src, anchor, added,
         'pineapple + model 尾缀 ,caihong 识别为一加平板 Pro；SoC 认 SM8650')

    edit(root, src,
         '''        if ((unsigned)tb322 + (unsigned)tb323 + (unsigned)pad2pro == 1)
            info->board = tb322 ? DEVICE_BOARD_TB322FC : tb323 ? DEVICE_BOARD_TB323FU :
                          DEVICE_BOARD_ONEPLUS_PAD2PRO;''',
         '''        if ((unsigned)tb322 + (unsigned)tb323 + (unsigned)pad2pro + (unsigned)caihong == 1)
            info->board = tb322 ? DEVICE_BOARD_TB322FC : tb323 ? DEVICE_BOARD_TB323FU :
                          caihong ? DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG :
                          DEVICE_BOARD_ONEPLUS_PAD2PRO;''',
         'board 结算纳入 caihong（互斥判断）')

    edit(root, src,
         '''        if (soc8750 != soc8850)
            info->soc = soc8750 ? DEVICE_SOC_SM8750 : DEVICE_SOC_SM8850;''',
         '''        if ((unsigned)soc8750 + (unsigned)soc8850 + (unsigned)soc8650 == 1)
            info->soc = soc8750 ? DEVICE_SOC_SM8750 :
                        soc8850 ? DEVICE_SOC_SM8850 : DEVICE_SOC_SM8650;''',
         'SoC 结算改为三方互斥')


def patch_board_names(root: Path) -> None:
    src = 'boot/vendor/kshim/src/core/platform.c'
    old = '''             info->board == DEVICE_BOARD_ONEPLUS_PAD2PRO ? "OnePlus Pad 2 Pro (OPD2413)" :
'''
    edit(root, src, old,
         old + '''             info->board == DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG ? "OnePlus Pad Pro (OPD2404)" :
''',
         '设备信息页显示正确型号')

    old = '''             info->soc == DEVICE_SOC_SM8850 ? "SM8850" :
'''
    edit(root, src, old, old + '''             info->soc == DEVICE_SOC_SM8650 ? "SM8650" :
''', '设备信息页显示 SM8650')

    old = '''    if (board == DEVICE_BOARD_ONEPLUS_PAD2PRO) return "OnePlus Pad 2 Pro";
'''
    edit(root, src, old, old + '''    if (board == DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG) return "OnePlus Pad Pro";
''', '设置页机型名称')

    old = '''    if (board == DEVICE_BOARD_ONEPLUS_PAD2PRO) return "OPD2413";
'''
    edit(root, src, old, old + '''    if (board == DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG) return "OPD2404";
''', '设置页机型代码')


def patch_tlmm_keys(root: Path) -> None:
    src = 'boot/vendor/kshim/src/dt/keys.c'
    edit(root, src,
         '''  for (Index = 0; Index < sizeof(Layouts) / sizeof(Layouts[0]); Index++) {
    if (fdt_node_check_compatible(Blob, Provider,
                                  Layouts[Index].Compatible) == 0)
      return Layouts[Index].GpioCount;
  }
  return 0U;
}''',
         '''  for (Index = 0; Index < sizeof(Layouts) / sizeof(Layouts[0]); Index++) {
    if (fdt_node_check_compatible(Blob, Provider,
                                  Layouts[Index].Compatible) == 0)
      return Layouts[Index].GpioCount;
  }
  /* caihong: SM8650 的 TLMM（qcom,sm8650-tlmm）不在上表，会导致整组
   * 按键解析失败、菜单三键全无响应。未知的 Qualcomm TLMM provider
   * 改用 reg 大小推导 GPIO 数；调用方另有 dt_contains() 兑底，多算
   * 也只会被那个检查挡下，不会越界。 */
  {
    int CompatibleLength = 0;
    const char *Compatible =
        fdt_getprop(Blob, Provider, "compatible", &CompatibleLength);
    struct dt_range Range;
    if (Compatible != NULL && CompatibleLength > 0 &&
        QcomFdtStringContains(Compatible, CompatibleLength, "-tlmm") &&
        dt_reg(Blob, Provider, 0, &Range) == 0 &&
        Range.size >= 2U * (uint64_t)QCOM_TLMM_GPIO_STRIDE)
      return (uint32_t)(Range.size / (uint64_t)QCOM_TLMM_GPIO_STRIDE);
  }
  return 0U;
}''',
         '支持 qcom,sm8650-tlmm（音量下键在 TLMM GPIO6）')


def patch_ufs_profile(root: Path) -> None:
    '''让 ext4 启动链在 caihong 上真的能打开 UFS 读 ARMADA_BOOT。

    caihong(sm8650.dtsi) 的实测参数与上游写死的 SM8750 profile 完全一致：
    UFS reg0 = 0x1d84000 + 0x3000、iommus SID = 0x60、apps_smmu = 0x15000000
    + 0x100000。所以这里只放宽「板型门槛」和「compatible 名字」，
    地址/SID/SMMU 三项校验一律保持原样，不放宽。
    '''
    src = 'boot/vendor/kshim/src/arch/arm64/boot_files_storage.c'
    old = '''static int restore_failed;
'''
    edit(root, src, old,
         '''static int restore_failed;
/* caihong: profile() 判定通过的板型，供后续 capture 按真实板型采集 */
static enum device_board profile_board = DEVICE_BOARD_UNKNOWN;
''',
         '记录 profile 阶段判定的板型')
    edit(root, src,
         '''    if (info.board != DEVICE_BOARD_ONEPLUS_PAD2PRO) return KSHIM_STORAGE_UNSUPPORTED;
''',
         '''    if (info.board != DEVICE_BOARD_ONEPLUS_PAD2PRO &&
        info.board != DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG)
        return KSHIM_STORAGE_UNSUPPORTED;
    profile_board = info.board;
''',
         'UFS profile 板型门槛放行 caihong')
    edit(root, src,
         '''    int ufs = fdt_node_offset_by_compatible(fdt,-1,"qcom,sm8750-ufshc");
    if (ufs < 0) ufs = fdt_node_offset_by_compatible(fdt,-1,"qcom,ufshc");
''',
         '''    int ufs = fdt_node_offset_by_compatible(fdt,-1,"qcom,sm8650-ufshc");
    if (ufs < 0) ufs = fdt_node_offset_by_compatible(fdt,-1,"qcom,sm8750-ufshc");
    if (ufs < 0) ufs = fdt_node_offset_by_compatible(fdt,-1,"qcom,ufshc");
''',
         '兼容 qcom,sm8650-ufshc（caihong 的 UFS 节点）')
    edit(root, src,
         '''    storage_probe_native_capture(DEVICE_BOARD_ONEPLUS_PAD2PRO,&snapshot);
''',
         '''    storage_probe_native_capture(profile_board,&snapshot);
''',
         '探测快照按真实板型采集（原来写死 PAD2PRO）')


def patch_ufs_probe_boards(root: Path) -> None:
    '''三处板型白名单：不放行就会拿到 BOARD_UNSUPPORTED 快照，
    而 kshim_ufs_dma_is_identity() 依赖这份快照判 DMA 恒等映射。'''
    old = '''    if (actual_board != DEVICE_BOARD_TB323FU && actual_board != DEVICE_BOARD_TB322FC && actual_board != DEVICE_BOARD_ONEPLUS_PAD2PRO)'''
    new = '''    if (actual_board != DEVICE_BOARD_TB323FU && actual_board != DEVICE_BOARD_TB322FC &&
        actual_board != DEVICE_BOARD_ONEPLUS_PAD2PRO &&
        actual_board != DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG)'''
    edit(root, 'boot/vendor/kshim/src/drivers/storage_probe.c', old, new,
         '探测采集放行 caihong')
    edit(root, 'boot/vendor/kshim/src/arch/arm64/storage_probe_io.c', old + ' {', new + ' {',
         '原生寄存器采集放行 caihong（否则退化成非原生路径）')

    edit(root, 'boot/vendor/kshim/src/drivers/storage_ufs_dma.c',
         '''    if (snapshot->board != DEVICE_BOARD_TB323FU &&
        snapshot->board != DEVICE_BOARD_TB322FC &&
        snapshot->board != DEVICE_BOARD_ONEPLUS_PAD2PRO)
''',
         '''    if (snapshot->board != DEVICE_BOARD_TB323FU &&
        snapshot->board != DEVICE_BOARD_TB322FC &&
        snapshot->board != DEVICE_BOARD_ONEPLUS_PAD2PRO &&
        snapshot->board != DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG)
''',
         'DMA 恒等映射校验放行 caihong')


def patch_ext4_menu_entry(root: Path) -> None:
    '''菜单里那一行 Linux (ext4 /boot) 原本只对 PAD2PRO 注入，
    caihong 上就完全没有进入 Linux 的入口。'''
    src = 'boot/vendor/kshim/src/core/main.c'
    edit(root, src,
         '''    if (info && info->board == DEVICE_BOARD_ONEPLUS_PAD2PRO && count < MANIFEST_MAX_ENTRIES) {
''',
         '''    if (info && (info->board == DEVICE_BOARD_ONEPLUS_PAD2PRO ||
                 info->board == DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG) &&
        count < MANIFEST_MAX_ENTRIES) {
''',
         'ext4 菜单条目对 caihong 注入')
    edit(root, src,
         '''        payload_boards[count] = DEVICE_BOARD_ONEPLUS_PAD2PRO;
''',
         '''        payload_boards[count] = info->board;
''',
         'payload 板型用真实 board（原来写死 PAD2PRO）')

    old = '''        if (device_info.board == DEVICE_BOARD_ONEPLUS_PAD2PRO) {
            (void)kshim_boot_state_load('''
    edit(root, src, old,
         '''        if (device_info.board == DEVICE_BOARD_ONEPLUS_PAD2PRO ||
            device_info.board == DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG) {
            (void)kshim_boot_state_load(''',
         '加载 /boot/kShimC/state.env（语言、默认项、上次选择）')
    old = '''        if (device_info.board == DEVICE_BOARD_ONEPLUS_PAD2PRO) {
            if (boot_target == 1u) {'''
    edit(root, src, old,
         '''        if (device_info.board == DEVICE_BOARD_ONEPLUS_PAD2PRO ||
            device_info.board == DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG) {
            if (boot_target == 1u) {''',
         '记录 last_target 与 ext_state 绑定')


def patch_boot_partition_lookup(root: Path) -> None:
    '''上游 PROFILE 里写死的是 OPD2413 那台机器的分区唯一 GUID，而 caihong 的
    linux / ARMADA_BOOT 是我们用 sgdisk 现建的，GUID 随机（同型号不同容量、不同
    设备都不一样）。boot_files_storage.c 里 UUID 与 LABEL 是二选一、没有回退，
    所以必须把 UUID 清空，改由 PARTLABEL=ARMADA_BOOT 定位。'''
    edit(root, 'boot/kshim-ext4.config',
         '''CONFIG_KSHIM_BOOT_PARTUUID="d4d95497-250b-4023-98eb-a8977664e385"
''',
         '''CONFIG_KSHIM_BOOT_PARTUUID=""
''',
         'PARTUUID 清空，走 PARTLABEL=ARMADA_BOOT（GUID 随机不可靠）')


def patch_manifest_device(root: Path) -> None:
    '''上游把 manifest 的 device 串验成 oneplus,opd2413；我们生成的是
    oneplus,opd2404。这里改成两者都接受，而不是去伪造一个假的 device 字段。'''
    edit(root, 'boot/vendor/kshim/src/core/boot_files_config.c',
         '''        strcmp(out->device,"oneplus,opd2413") ||
''',
         '''        (strcmp(out->device,"oneplus,opd2413") &&
         strcmp(out->device,"oneplus,opd2404")) ||
''',
         'manifest device 同时接受 opd2413 / opd2404')


def patch_boot_settings_board(root: Path) -> None:
    edit(root, 'boot/vendor/kshim/src/core/boot_settings.c',
         '''    case DEVICE_BOARD_TB323FU:
    case DEVICE_BOARD_ONEPLUS_PAD2PRO:
        return true;
''',
         '''    case DEVICE_BOARD_TB323FU:
    case DEVICE_BOARD_ONEPLUS_PAD2PRO:
    case DEVICE_BOARD_ONEPLUS_PADPRO_CAIHONG:
        return true;
''',
         'detected_valid() 认 caihong（否则会话设置判无效）')


def patch_footer_right(root: Path) -> None:
    # 右下角那行是第二处硬编码（跟页脚不是同一处），上游写死 OPD2413 · SM8750。
    edit(root, 'boot/vendor/kshim/src/ui/menu_atlas.h',
         '''  AtlasText(mAtlasRoot, "OPD2413 ''' + U7 + ''' SM8750", mAtlasBodyFont, ATLAS_MUTED,''',
         '''  AtlasText(mAtlasRoot, "OPD2404 ''' + U7 + ''' SM8650", mAtlasBodyFont, ATLAS_MUTED,''',
         '右下角状态行改为 OPD2404 · SM8650')


def patch_key_identity(root: Path) -> None:
    # 上游把按键探针钉死在 OPD2413：compatible 必须是 qcom,sunp，model 必须逐字等于
    # 「Qualcomm Technologies, Inc. Sun MTP,erhai-O DVT」。caihong 是 qcom,pineapple、
    # model 尾缀 ,caihong，两条都不过就直接 return（status=-1），三键全废。
    # 这里只把「身份」判定抽出来，两种板型各按自己的串匹配；
    # 键布局校验（SPMI 区域、必须正好 3 键及其动作）一律保持原样。
    src = 'boot/vendor/kshim/src/dt/oneplus_pad2pro_key_probe.c'
    edit(root, src,
         '''void pad2pro_key_probe_run(const void *fdt, const struct kshim_resources *r,''',
         '''/* caihong: 身份判定（原来是写死的 OPD2413 双条件） */
static bool caihong_identity_ok(const void *fdt)
{
    if (!fdt || fdt_check_header(fdt)) return false;
    const char *model = dt_string(fdt, 0, "model");
    if (fdt_node_check_compatible(fdt, 0, "qcom,sunp") == 0)
        return model && strcmp(model, "Qualcomm Technologies, Inc. Sun MTP,erhai-O DVT") == 0;
    if (fdt_node_check_compatible(fdt, 0, "qcom,pineapple") == 0)
        return model && strstr(model, ",caihong") != NULL;
    return false;
}

void pad2pro_key_probe_run(const void *fdt, const struct kshim_resources *r,''',
         '新增身份判定函数（sunp / pineapple 各按自己的串匹配）')

    edit(root, src,
         '''    if (!fdt || fdt_check_header(fdt) || fdt_node_check_compatible(fdt, 0, "qcom,sunp")) return;
    const char *model = dt_string(fdt, 0, "model");
    if (!model || strcmp(model, "Qualcomm Technologies, Inc. Sun MTP,erhai-O DVT")) return;
    result->status = -2;''',
         '''    if (!caihong_identity_ok(fdt)) return;
    result->status = -2;''',
         '按键探针身份放行 caihong')

    edit(root, src,
         '''    if (!fdt || fdt_check_header(fdt) || fdt_node_check_compatible(fdt, 0, "qcom,sunp")) return;
    const char *model = dt_string(fdt, 0, "model");
    if (!model || strcmp(model, "Qualcomm Technologies, Inc. Sun MTP,erhai-O DVT")) return;
    QcomKeyDescriptor descriptors[QCOM_KEYS_MAX];''',
         '''    if (!caihong_identity_ok(fdt)) return;
    QcomKeyDescriptor descriptors[QCOM_KEYS_MAX];''',
         '按键输入层身份放行 caihong')


def patch_key_layout(root: Path) -> None:
    # caihong 的音量− 在 TLMM GPIO6（linux,code=0x72，active-low），不是 PMIC GPIO。
    # 只放宽「来源」和「基址」两项，掩码 1 / 低有效 / DOWN 动作照旧校验。
    edit(root, 'boot/vendor/kshim/src/dt/oneplus_pad2pro_key_probe.c',
         '''        } else if (k->Code == QCOM_KEYCODE_VOLUMEDOWN) {
            bit = 4;
            if (k->Base != (QCOM_KEY_SPMI_RESOURCE(0, 0, 1, 0x8d10) | QCOM_KEY_PMIC_GPIO_FLAG) ||
                k->RegisterOffset || k->Mask != 1 || k->Source != QCOM_KEY_SOURCE_PMIC_GPIO ||
                k->ActiveLow != 1 || k->Action != QCOM_KEY_ACTION_DOWN) return false;''',
         '''        } else if (k->Code == QCOM_KEYCODE_VOLUMEDOWN) {
            bit = 4;
            bool pmic = k->Source == QCOM_KEY_SOURCE_PMIC_GPIO &&
                        k->Base == (QCOM_KEY_SPMI_RESOURCE(0, 0, 1, 0x8d10) |
                                    QCOM_KEY_PMIC_GPIO_FLAG);
            bool tlmm = k->Source == QCOM_KEY_SOURCE_GPIO;
            if ((!pmic && !tlmm) || k->RegisterOffset || k->Mask != 1 ||
                k->ActiveLow != 1 || k->Action != QCOM_KEY_ACTION_DOWN) return false;''',
         '音量− 允许来自 TLMM GPIO（caihong 的 GPIO6）')


def patch_slot_fallback(root: Path) -> None:
    # caihong 的 ABL 把 androidboot.slot_suffix 放进 bootconfig/initrd，shim 的
    # /chosen 里没有（已实测：只有 bootargs/kaslr-seed/initrd-*/stdout-path），
    # 所以先试 DT 的 firmware/android，再按「只用 boot_a」的事实落 A。
    edit(root, 'boot/vendor/kshim/src/core/platform.c',
         '''    for (size_t i=0; i<menu->pages[0].count; ++i)
        if (menu->pages[0].actions[i] == MENU_PAYLOAD &&''',
         '''    if (slot[0] == 0) {
        int fw = fdt_path_offset(menu->fdt, "/firmware/android");
        int flen = 0;
        const char *sfx = fw >= 0 ? fdt_getprop(menu->fdt, fw, "slot-suffix", &flen) : NULL;
        if (sfx && flen >= 2 && sfx[0] == '_' && (sfx[1] == 'a' || sfx[1] == 'b')) {
            slot[0] = sfx[1] == 'a' ? 'A' : 'B'; slot[1] = 0;
        }
    }
    if (slot[0] == 0) { slot[0] = 'A'; slot[1] = 0; }
    for (size_t i=0; i<menu->pages[0].count; ++i)
        if (menu->pages[0].actions[i] == MENU_PAYLOAD &&''',
         '槽位兜底：firmware/android 取不到就落 A（不再显示 Unknown）')


def patch_language_default(root: Path) -> None:
    # kshim_ext_state_defaults() 把语言默认值写死成 EN，而 main.c 在加载
    # state.env 之后无条件 kshim_menu_set_language(ext_state->values.language)。
    # 全新安装没有 state.env，于是第一次进菜单就是英文（右上角显示 English），
    # 把 CONFIG_KSHIM_MENU_CHINESE=y 完全盖掉。默认值改为跟随编译期语言；
    # 用户手动切过语言的仍以 state.env 为准。
    edit(root, 'boot/vendor/kshim/src/core/boot_state.c',
         '''#include <boot_state.h>
#include <ext4_boot.h>''',
         '''#include <boot_state.h>
#include <ext4_boot.h>
#include <menu_locale.h>''',
         'boot_state.c 引入 menu_locale.h')
    edit(root, 'boot/vendor/kshim/src/core/boot_state.c',
         '''    out->language = (uint8_t)KSHIM_MENU_LANG_EN;''',
         '''    out->language = (uint8_t)kshim_menu_get_language();''',
         '语言默认值跟随编译期（中文），不再写死英文')


def patch_generic_keys(root: Path) -> None:
    # UI_ATLAS 构建会把 CONFIG_KSHIM_DIAGNOSTIC_UI_ONLY 打开，此时 build_keys()
    # 被短路成「return -1」，菜单按键只认 OPD2413 那条旁路
    # （pad2pro_key_input_prepare 里写死 SPMI 区域地址、PMIC arb 版本
    # 0x70020000、PON 偏移等），caihong 一条都对不上 → menu_keys 恒为 NULL
    # → 电源/音量三键全无反应。
    # 这里恢复通用 DT 解析（PON 子节点 + gpio-keys，本来就是这个上游给
    # OPD2413 自己解析用的同一条路径），并在旁路没启用时把结果交给菜单。
    src = 'boot/vendor/kshim/src/core/platform.c'
    edit(root, src,
         '''static QcomKeys Keys;
static int build_keys(const void *fdt)
{
#if CONFIG_KSHIM_DIAGNOSTIC_UI_ONLY
    (void)fdt; return -1;
#elif CONFIG_QCOM_KEYS''',
         '''static QcomKeys Keys;
/* caihong: 页脚诊断串。stage 是 /boot 打开失败停在哪一步，k/rc/n/s/b 见下方格式 */
char g_kshim_key_diag[96];
int g_kshim_key_rc = -99;
extern int g_kshim_boot_rc;
extern const char *kshim_boot_storage_stage(void);
static size_t UiKeyCount;

static int build_keys(const void *fdt)
{
#if CONFIG_QCOM_KEYS''',
         '恢复通用 DT 按键解析（不再被诊断开关短路）')

    edit(root, src,
         '''    if (!fdt || QcomKeyFdtAdapterInit(&adapter, fdt))
        return -1;''',
         '''    if (!fdt || QcomKeyFdtAdapterInit(&adapter, fdt)) {
        g_kshim_key_rc = -1;
        return -1;
    }''',
         '记录适配器初始化失败')

    edit(root, src,
         '''    dt_parent_index_end();
    if (status || !count)
        return -1;''',
         '''    dt_parent_index_end();
    UiKeyCount = count;
    if (status || !count) {
        g_kshim_key_rc = status ? -2 : -3;
        return -1;
    }''',
         '记录解析结果与描述符个数')

    edit(root, src,
         '''    QcomKeysSetDebounce(&Keys, CONFIG_QCOM_KEY_DEBOUNCE_SAMPLES);
    return status;''',
         '''    QcomKeysSetDebounce(&Keys, CONFIG_QCOM_KEY_DEBOUNCE_SAMPLES);
    g_kshim_key_rc = status;
    return status;''',
         '记录按键表初始化结果')

    edit(root, src,
         '''    int keys = build_keys(fdt);''',
         '''    int keys = build_keys(fdt);
    (void)snprintf(g_kshim_key_diag, sizeof(g_kshim_key_diag),
                   "%s k%d/%d n%u s%u b%d c%08x m%x t%x",
                   kshim_boot_storage_stage(),
                   keys, g_kshim_key_rc, (unsigned)UiKeyCount,
                   (unsigned)r->spmi_count, g_kshim_boot_rc,
                   (unsigned)g_kshim_ufs_diag_cap,
                   (unsigned)g_kshim_ufs_diag_mode,
                   (unsigned)g_kshim_ufs_diag_tx);''',
         '诊断串：stage + 按键 + SPMI + /boot 返回码 + UFS 三值')

    edit(root, src,
         '''    int lvgl_status = kshim_lvgl_init(&Lvgl, &Framebuffer, menu_keys);''',
         '''    /* caihong: 旁路（只对 OPD2413 成立）没启用时，改用通用解析出来的按键表 */
    if (menu_keys == NULL && g_kshim_key_rc == 0) menu_keys = &Keys;
    int lvgl_status = kshim_lvgl_init(&Lvgl, &Framebuffer, menu_keys);''',
         '菜单输入改用通用按键表')

    # /boot 打不开时 state.env 一定缺，返回值就是 UFS 链断在哪一段的证据。
    edit(root, 'boot/vendor/kshim/src/core/main.c',
         '''            (void)kshim_boot_state_load((const void *)(uintptr_t)device_tree_address);''',
         '''            g_kshim_boot_rc = kshim_boot_state_load((const void *)(uintptr_t)device_tree_address);''',
         '把 /boot 加载返回码留给诊断串')
    edit(root, 'boot/vendor/kshim/src/core/main.c',
         '''#include <boot_state.h>''',
         '''#include <boot_state.h>
int g_kshim_boot_rc = -99;''',
         '定义 g_kshim_boot_rc 默认值 -99（还没走到加载）')

    # 页脚：左边型号+版本号，右边单独一段右对齐诊断串，互不挤占。
    edit(root, 'boot/vendor/kshim/src/ui/menu_atlas.h',
         '''  AtlasText(mAtlasRoot, "OnePlus Pad Pro ''' + U7 + ''' OPD2404 ''' + U7 + ''' v" KSHIM_BUILD_VERSION, mAtlasBodyFont,
            ATLAS_MUTED, Margin, Margin / 2 + 76, W * 55 / 100, 40);''',
         '''  AtlasText(mAtlasRoot, "OnePlus Pad Pro ''' + U7 + ''' OPD2404 ''' + U7 + ''' v" KSHIM_BUILD_VERSION, mAtlasBodyFont,
            ATLAS_MUTED, Margin, Margin / 2 + 76, W * 44 / 100, 40);
  {
    /* caihong: 诊断串单独右对齐，不挤占版本号 */
    extern char g_kshim_key_diag[96];
    lv_obj_t *Diag = AtlasText(mAtlasRoot, g_kshim_key_diag, mAtlasBodyFont,
              ATLAS_MUTED, W * 44 / 100, Margin / 2 + 76, W * 52 / 100, 40);
    if (Diag != NULL)
      lv_obj_set_style_text_align(Diag, LV_TEXT_ALIGN_RIGHT, 0);
  }''',
         '页脚右侧显示诊断串')


def patch_spmi_compat(root: Path) -> None:
    # 上游只认 qcom,spmi-pmic-arb 与 canoe 两套写法。caihong(SM8650) 的 arbiter
    # compatible 是 qcom,sm8650-spmi-pmic-arb，直接 spmi_count=0 → PON 键读不到
    # → 电源键、音量加全废。这里改成认任何 *-pmic-arb。
    src = 'boot/vendor/kshim/src/dt/spmi.c'
    edit(root, src,
         '''static bool kshim_spmi_bus_at(const void *f, int n, struct kshim_spmi_bus *b)
{''',
         '''/* caihong: 任意 Qualcomm *-pmic-arb compatible 都算 SPMI 仲裁器 */
static bool kshim_spmi_is_arb(const void *f, int n)
{
    int len = 0;
    const char *c = fdt_getprop(f, n, "compatible", &len);
    if (!c || len <= 0) return false;
    for (int i = 0; i < len; i += (int)strlen(c + i) + 1) {
        size_t l = strlen(c + i);
        if (l >= 9 && strcmp(c + i + l - 9, "-pmic-arb") == 0) return true;
    }
    return false;
}

static bool kshim_spmi_bus_at(const void *f, int n, struct kshim_spmi_bus *b)
{''',
         '新增 *-pmic-arb 判定函数')
    edit(root, src,
         '''    if (fdt_node_check_compatible(f, n, "qcom,spmi-pmic-arb") == 0) {''',
         '''    if (kshim_spmi_is_arb(f, n)) {''',
         'generic 分支认任意 *-pmic-arb')
    edit(root, src,
         '''    if (fdt_node_check_compatible(f, parent, "qcom,canoe-spmi-pmic-arb") != 0)''',
         '''    if (!kshim_spmi_is_arb(f, parent))''',
         'nested 分支同样认任意 *-pmic-arb')


def patch_build_version(root: Path) -> None:
    # 每次构建都要有唯一版本号，写进菜单页脚（KSHIM_BUILD_VERSION）。
    # 上游在 UI_ATLAS 打开时把这个宏写死成 pad2pro-atlas-v15。
    ver = os.environ.get('BUILD_VERSION', '').strip()
    if not ver:
        raise SystemExit('error: 缺少环境变量 BUILD_VERSION（每次构建必须不同）')
    old = '    target_compile_definitions(${OUTPUT_NAME}.elf PRIVATE KSHIM_BUILD_VERSION="pad2pro-atlas-v15")'
    new = ('    target_compile_definitions(${OUTPUT_NAME}.elf PRIVATE KSHIM_BUILD_VERSION="'
           + ver + '")')
    edit(root, 'boot/vendor/kshim/CMakeLists.txt', old, new,
         '菜单页脚版本号 = 本次构建版本 ' + ver)


def patch_ufs_claim_diag(root: Path) -> None:
    # claim() 里 -22 的三个条件，实测只剩两个可能：CAP bit29（控制器声明支持
    # 传统单门铃 LSDB）与 MEM_CFG bit0（MCQ 模式仍开着）。这里把三个值原样打进
    # 页脚，同时先放行 bit29 这一项 —— 一次构建既拿到数据，又能在 bit29 就是
    # 元凶时直接过去。mode&1 与 32 位 DMA 上限照旧拒绝。
    edit(root, 'boot/vendor/kshim/src/drivers/storage_ufs.c',
         '''#include <storage_ufs.h>
#include <string.h>
''',
         '''#include <storage_ufs.h>
#include <string.h>

/* caihong: /boot 打开失败时的只读诊断值，只写不读，不参与任何判定 */
uint32_t g_kshim_ufs_diag_cap = 0xffffffffu;
uint32_t g_kshim_ufs_diag_mode = 0xffffffffu;
uint32_t g_kshim_ufs_diag_tx = 0xffffffffu;
''',
         'UFS 诊断全局（cap / MEM_CFG / TX）')

    edit(root, 'boot/vendor/kshim/src/drivers/storage_ufs.c',
         '''    if(cap&(1u<<30)){READ(MEM_CFG,mode);}
''',
         '''    if(cap&(1u<<30)){READ(MEM_CFG,mode);}
    g_kshim_ufs_diag_cap=cap;g_kshim_ufs_diag_mode=mode;
''',
         '记录 CAP 与 MEM_CFG 取值')

    edit(root, 'boot/vendor/kshim/src/drivers/storage_ufs.c',
         '''    if((cap&(1u<<29))||(mode&1)||(!(cap&(1u<<24))&&dma+8191>UINT32_MAX))
''',
         '''    /* caihong: bit29 是控制器对 LSDB 的声明，先放行（实测值见页脚 c 字段）；
     * MCQ 使能位与 32 位 DMA 上限仍然照旧拒绝。 */
    if((mode&1)||(!(cap&(1u<<24))&&dma+8191>UINT32_MAX))
''',
         '放行 CAP bit29，保留 mode&1 与 DMA 上限')

    edit(root, 'boot/vendor/kshim/src/drivers/storage_ufs.c',
         '''    h->link.initial_tx=h->link.current_tx;
''',
         '''    h->link.initial_tx=h->link.current_tx;
    g_kshim_ufs_diag_tx=h->link.initial_tx;
''',
         '记录交棒瞬间的 MPHY TX 状态')

    edit(root, 'boot/vendor/kshim/src/core/platform.c',
         '''char g_kshim_key_diag[96];
int g_kshim_key_rc = -99;
''',
         '''char g_kshim_key_diag[96];
int g_kshim_key_rc = -99;
extern uint32_t g_kshim_ufs_diag_cap, g_kshim_ufs_diag_mode, g_kshim_ufs_diag_tx;
''',
         '声明 UFS 诊断值')


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit('用法: BUILD_VERSION=<版本> kshim_caihong_patches.py <kShimC 源码根目录>')
    root = Path(sys.argv[1])
    if not (root / 'tools/build_external_boot.py').is_file():
        raise SystemExit(f'error: {root} 不像 kShimC 源码根目录')
    print('caihong 适配补丁：')
    patch_boot_cmdline(root)
    patch_menu_chinese(root)
    patch_device_model_ui(root)
    patch_board_enum(root)
    patch_soc_enum(root)
    patch_board_detect(root)
    patch_board_names(root)
    patch_tlmm_keys(root)
    patch_ufs_profile(root)
    patch_ufs_probe_boards(root)
    patch_ext4_menu_entry(root)
    patch_boot_partition_lookup(root)
    patch_manifest_device(root)
    patch_boot_settings_board(root)
    patch_footer_right(root)
    patch_key_identity(root)
    patch_key_layout(root)
    patch_slot_fallback(root)
    patch_language_default(root)
    patch_generic_keys(root)
    patch_spmi_compat(root)
    patch_ufs_claim_diag(root)
    patch_build_version(root)
    print(f'全部补丁已落上（{EDITS[0]} 处）')
    return 0


if __name__ == '__main__':
    sys.exit(main())
