#!/usr/bin/env python3
'''caihong 菜单增强补丁（第二批）：启动模式识别 + 大字横幅 + 三段计时。

与第一批（kshim_caihong_patches.py）分开，是因为这一批改的是 UI 与交互语义，
与设备适配无关；分开后任一批改动都不会让另一批的断言位置漂移。

用法：
    python3 scripts/prod/kshim_menu_patches.py <kShimC 源码根目录>
'''
import sys
from pathlib import Path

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


def patch_boot_mode(root: Path) -> None:
    # caihong 的 ABL 不写 androidboot.mode，真机 cmdline 里是 oplusboot.mode=
    # （ColorOS = normal，recovery = recovery）。这里先认它，再退回 AOSP 的字段。
    edit(root, 'boot/vendor/kshim/src/core/main.c',
         'extern void _arm64_mmu_setup(void);',
         '''/* caihong: 本次开机是 normal / recovery / fastboot...，取自 ABL 的 bootargs。
 * OnePlus 的 ABL 给的是 oplusboot.mode，AOSP 惯例才是 androidboot.mode，
 * 所以先认前者。只保存可打印 ASCII，最长 23 字符。 */
static char BootModeTag[24] = "normal";

const char *kshim_boot_mode_tag(void) { return BootModeTag; }
int kshim_boot_mode_is_special(void) { return strcmp(BootModeTag, "normal") != 0; }

static int boot_mode_scan(const char *ba, int len, const char *key)
{
    size_t klen = strlen(key);
    int i;
    for (i = 0; ba != NULL && i + (int)klen <= len; i++) {
        int s, e;
        size_t n;
        if (i != 0 && ba[i - 1] != ' ')
            continue;
        if (memcmp(ba + i, key, klen) != 0)
            continue;
        s = i + (int)klen;
        e = s;
        while (e < len && ba[e] != ' ' && ba[e] != 0)
            e++;
        n = (size_t)(e - s);
        if (n == 0 || n >= sizeof(BootModeTag))
            return 0;
        for (i = 0; i < (int)n; i++) {
            if (ba[s + i] < 33 || ba[s + i] > 126)
                return 0;
        }
        memcpy(BootModeTag, ba + s, n);
        BootModeTag[n] = 0;
        return 1;
    }
    return 0;
}

void kshim_boot_mode_capture(const void *fdt)
{
    int chosen, len = 0;
    const char *ba;
    if (fdt == NULL)
        return;
    chosen = fdt_path_offset(fdt, "/chosen");
    if (chosen < 0)
        return;
    ba = fdt_getprop(fdt, chosen, "bootargs", &len);
    if (ba == NULL || len <= 0)
        return;
    if (boot_mode_scan(ba, len, "oplusboot.mode="))
        return;
    (void)boot_mode_scan(ba, len, "androidboot.mode=");
}

extern void _arm64_mmu_setup(void);''',
         '新增启动模式解析（oplusboot.mode 优先）')

    edit(root, 'boot/vendor/kshim/src/core/main.c',
         '''    const void *runtime_fdt = (const void *)(uintptr_t)device_tree_address;
    if (!runtime_fdt || dt_validate(runtime_fdt, fdt_totalsize(runtime_fdt))) {
        runtime_fdt = NULL;
        device_tree_address = 0;
    }''',
         '''    const void *runtime_fdt = (const void *)(uintptr_t)device_tree_address;
    if (!runtime_fdt || dt_validate(runtime_fdt, fdt_totalsize(runtime_fdt))) {
        runtime_fdt = NULL;
        device_tree_address = 0;
    }
    /* caihong: 记录本次启动模式，菜单右上角显示；不参与任何启动决策。 */
    kshim_boot_mode_capture(runtime_fdt);''',
         '在 DT 校验后解析启动模式')


def patch_ui_api(root: Path) -> None:
    # UI 层需要两个新能力：读当前高亮项（三段计时判定目标）、写大字横幅。
    edit(root, 'boot/vendor/kshim/src/include/lvgl_port.h',
         'void kshim_lvgl_set_status(kshim_lvgl_t *Context, const char *Text);',
         '''void kshim_lvgl_set_status(kshim_lvgl_t *Context, const char *Text);

/* caihong: 本次启动模式（ABL bootargs 的 oplusboot.mode / androidboot.mode）。 */
const char *kshim_boot_mode_tag(void);
int kshim_boot_mode_is_special(void);

/* caihong: 当前高亮条目索引；无焦点返回 -1。三段计时用它判定自动进入的目标。 */
int kshim_lvgl_focused_index(const kshim_lvgl_t *Context);

/* caihong: 标题栏下方的大字横幅；空串隐藏。非 Atlas 布局静默忽略。 */
void kshim_lvgl_set_banner(kshim_lvgl_t *Context, const char *Text);''',
         '声明模式徽标 / 焦点索引 / 大字横幅接口')

    edit(root, 'boot/vendor/kshim/src/ui/lvgl_port.c',
         '''void kshim_lvgl_set_status(kshim_lvgl_t *Context, const char *Text)
{''',
         '''int kshim_lvgl_focused_index(const kshim_lvgl_t *Context)
{
  if (!kshim_lvgl_ready(Context) || Context->Group == NULL) return -1;
  return KshimButtonIndex(lv_group_get_focused((lv_group_t *)Context->Group));
}

void kshim_lvgl_set_banner(kshim_lvgl_t *Context, const char *Text)
{
#if defined(CONFIG_KSHIM_UI_ATLAS) && CONFIG_KSHIM_UI_ATLAS
  if (kshim_lvgl_ready(Context)) AtlasSetBanner(Text);
#else
  (void)Context;
  (void)Text;
#endif
}

void kshim_lvgl_set_status(kshim_lvgl_t *Context, const char *Text)
{''',
         '实现焦点索引与大字横幅')


def patch_atlas_widgets(root: Path) -> None:
    edit(root, 'boot/vendor/kshim/src/ui/menu_atlas.h',
         'static lv_obj_t *mAtlasStatus;',
         '''static lv_obj_t *mAtlasStatus;
static lv_obj_t *mAtlasBanner;
static lv_obj_t *mAtlasBannerBox;''',
         '新增横幅控件句柄')

    edit(root, 'boot/vendor/kshim/src/ui/menu_atlas.h',
         'static lv_obj_t *mAtlasDebug;',
         '''static lv_obj_t *mAtlasDebug;

/* caihong: 大字横幅的写入口，供 lvgl_port.c 的三段计时调用。 */
static void AtlasSetBanner(const char *Text)
{
  if (mAtlasBanner == NULL)
    return;
  lv_label_set_text(mAtlasBanner, Text != NULL ? Text : "");
  if (mAtlasBannerBox == NULL)
    return;
  /* 有倒计时才需要框；recovery/fastbootd 下框里还要显示模式徽标，所以留着 */
  if ((Text != NULL && Text[0] != '\\0') || kshim_boot_mode_is_special())
    lv_obj_clear_flag(mAtlasBannerBox, LV_OBJ_FLAG_HIDDEN);
  else
    lv_obj_add_flag(mAtlasBannerBox, LV_OBJ_FLAG_HIDDEN);
}''',
         '新增横幅写入函数')

    edit(root, 'boot/vendor/kshim/src/ui/menu_atlas.h',
         '  const int32_t FooterH = H * 46 / 1000;',
         '''  const int32_t FooterH = H * 46 / 1000;
  /* caihong: 标题栏下方留给大字倒计时的横向条带 */
  const int32_t BannerH = H * 52 / 1000;''',
         '新增横幅高度常量')

    edit(root, 'boot/vendor/kshim/src/ui/menu_atlas.h',
         '''  if (mAtlasLang != NULL)
    lv_obj_set_style_text_align(mAtlasLang, LV_TEXT_ALIGN_RIGHT, 0);''',
         '''  if (mAtlasLang != NULL)
    lv_obj_set_style_text_align(mAtlasLang, LV_TEXT_ALIGN_RIGHT, 0);

  /* caihong: 标题栏下方单独一条方框：左边大字倒计时，右边本次启动模式。
   * 带边框、有底板，不再压在标题和诊断串那一条上（原来缩在右上角会被诊断串盖掉）。 */
  {
    char ModeBadge[48];
    lv_obj_t *Badge;
    mAtlasBannerBox = AtlasBox(mAtlasRoot, ContentX, HeaderH + 10, ContentW, BannerH,
                               ATLAS_PANEL, mWallpaperReady ? LV_OPA_80 : LV_OPA_COVER,
                               18, ATLAS_BORDER, 2);
    if (mAtlasBannerBox == NULL) return -1;
    (void)snprintf(ModeBadge, sizeof(ModeBadge), "boot: %s", kshim_boot_mode_tag());
    mAtlasBanner = AtlasText(mAtlasBannerBox, "", mAtlasTitleFont, ATLAS_TEXT,
                             0, 0, ContentW - 460, BannerH);
    if (mAtlasBanner != NULL)
      lv_obj_align(mAtlasBanner, LV_ALIGN_LEFT_MID, 28, 0);
    Badge = AtlasText(mAtlasBannerBox, ModeBadge, mAtlasBodyFont,
                      kshim_boot_mode_is_special() ? ATLAS_WARN : ATLAS_MUTED,
                      0, 0, 400, BannerH);
    if (Badge != NULL) {
      lv_obj_align(Badge, LV_ALIGN_RIGHT_MID, -28, 0);
      lv_obj_set_style_text_align(Badge, LV_TEXT_ALIGN_RIGHT, 0);
    }
    /* 普通开机且暂时没有倒计时就先藏起来；特殊模式先留着，徽标要可见 */
    if (!kshim_boot_mode_is_special())
      lv_obj_add_flag(mAtlasBannerBox, LV_OBJ_FLAG_HIDDEN);
  }''',
         '新增模式徽标与大字横幅')

    edit(root, 'boot/vendor/kshim/src/ui/menu_atlas.h',
         '''  mAtlasContent = AtlasBox(mAtlasRoot, ContentX, HeaderH, ContentW,
                           H - HeaderH - FooterH - 20, ATLAS_PANEL,''',
         '''  /* caihong: 内容区整体下移，给大字横幅让位 */
  mAtlasContent = AtlasBox(mAtlasRoot, ContentX, HeaderH + BannerH + 26, ContentW,
                           H - HeaderH - FooterH - 46 - BannerH, ATLAS_PANEL,''',
         '内容区下移 BannerH')

    edit(root, 'boot/vendor/kshim/src/ui/menu_atlas.h',
         '''  mAtlasSidebar = AtlasBox(mAtlasRoot, Margin, HeaderH, SideW, H - HeaderH - FooterH,''',
         '''  mAtlasSidebar = AtlasBox(mAtlasRoot, Margin, HeaderH + BannerH + 26, SideW,
                           H - HeaderH - FooterH - BannerH - 26,''',
         '侧栏同步下移 BannerH')


def patch_three_stage_timer(root: Path) -> None:
    edit(root, 'boot/vendor/kshim/src/core/platform.c',
         'static int platform_select(uint64_t fdt, const char *const *names,',
         '''/* caihong: 三段计时。A 段沿用设定值（menu.timeout）进默认项；动过光标进入 B 段，
 * 停手 KSHIM_IDLE_BOOT_MS 后进高亮项，高亮项不是系统/模式则落默认镜像；
 * 电源键确认系统/模式后进入 C 段，KSHIM_CONFIRM_BOOT_MS 后进入该项。 */
#define KSHIM_IDLE_BOOT_MS 120000U
#define KSHIM_CONFIRM_BOOT_MS 1000U
/* recovery/fastbootd 下用户就是要进这个模式，别让菜单拖 8 秒 */
#define KSHIM_SPECIAL_TIMEOUT_MS 3000U

static int menu_entry_bootable(const struct menu_page *page, size_t index)
{
    if (page == NULL || index >= page->count)
        return 0;
    return page->roles[index] == KSHIM_MENU_ROLE_ANDROID ||
           page->roles[index] == KSHIM_MENU_ROLE_INTERNAL ||
           page->roles[index] == KSHIM_MENU_ROLE_TF;
}

static int platform_select(uint64_t fdt, const char *const *names,''',
         '新增三段计时常量与可启动项判定')

    edit(root, 'boot/vendor/kshim/src/core/platform.c',
         '''        uint64_t start = get_current_time();
        for (;;) {
            menu_frame();''',
         '''        uint64_t start = get_current_time();
        /* caihong: 三段计时状态。idle_at/confirm_at 为 0 表示该段未激活。 */
        uint64_t idle_at = 0, confirm_at = 0;
        int confirm_index = -1;
        int last_focus = -2; /* -2 = 还没取过焦点，首帧只记下来，不算用户动过 */
        int banner_kind = -1;
        uint32_t banner_secs = UINT32_MAX;
        int banner_lang = -1; /* 语言 id；切语言后横幅要立刻重写 */
        for (;;) {
            menu_frame();''',
         '新增三段计时状态变量')

    edit(root, 'boot/vendor/kshim/src/core/platform.c',
         '''            if (menu.timeout && kshim_lvgl_has_interacted(&Lvgl)) {
                menu.timeout = 0;
#if defined(CONFIG_KSHIM_UI_ATLAS) && CONFIG_KSHIM_UI_ATLAS
                kshim_lvgl_cancel_countdown(&Lvgl);
#else
                kshim_lvgl_set_countdown(&Lvgl, 0);
                kshim_lvgl_set_status(&Lvgl, KSHIM_STR_AUTO_CANCELLED);
#endif
            }
            int index = kshim_lvgl_take_index(&Lvgl);''',
         '''            int index = -1;
            {
                int focus = kshim_lvgl_focused_index(&Lvgl);
                /* 首帧焦点可能还没落到菜单上（-1），先记下来，不算交互。 */
                if (last_focus == -2) {
                    last_focus = focus;
                } else if (focus != last_focus) {
                    /* 光标一变就重起 B 段计时，并取消未到期的 C 段。 */
                    last_focus = focus;
                    confirm_at = 0;
                    confirm_index = -1;
                    if (page != &menu.pages[MENU_PAGE_MAIN]) {
                        /* 子页没有自动启动，只把 B 段清掉 */
                        idle_at = 0;
                    } else if (menu.timeout || idle_at) {
                        menu.timeout = 0;
                        /* 不再用「交互即永久取消」：只把底栏倒计时归零，
                         * 由 B 段横幅接管提示。 */
                        kshim_lvgl_set_countdown(&Lvgl, 0);
                        idle_at = get_current_time() + KSHIM_IDLE_BOOT_MS;
                    }
                }
                int pressed = kshim_lvgl_take_index(&Lvgl);
                if (pressed >= 0 && (size_t)pressed < page->count) {
                    if (menu_entry_bootable(page, (size_t)pressed)) {
                        /* C 段：只有系统/模式类条目才给 1 秒缓冲 */
                        confirm_index = pressed;
                        confirm_at = get_current_time() + KSHIM_CONFIRM_BOOT_MS;
                    } else {
                        index = pressed;
                    }
                }
                if (confirm_at != 0 && get_current_time() >= confirm_at) {
                    confirm_at = 0;
                    index = confirm_index;
                }
            }''',
         '用电平判定替换「交互即取消倒计时」')

    edit(root, 'boot/vendor/kshim/src/core/platform.c',
         '''            if (menu.timeout && menu.default_ok &&
                get_current_time() - start >= (uint64_t)menu.timeout) {
                *selected = menu.original_initial;
                break;
            }''',
         '''            if (idle_at != 0 && page == &menu.pages[MENU_PAGE_MAIN] &&
                get_current_time() >= idle_at) {
                /* B 段：到点进高亮项；不是系统/模式就落默认镜像，绝不进子页。 */
                int target = kshim_lvgl_focused_index(&Lvgl);
                if (target < 0 || (size_t)target >= page->count ||
                    !menu_entry_bootable(page, (size_t)target))
                    target = (int)menu.original_initial;
                *selected = (size_t)target;
                break;
            }
            if (menu.timeout && menu.default_ok &&
                get_current_time() - start >= (uint64_t)menu.timeout) {
                *selected = menu.original_initial;
                break;
            }''',
         'B 段到期按高亮项/默认镜像落点')

    edit(root, 'boot/vendor/kshim/src/core/platform.c',
         '''            (void)delay(5000);''',
         '''            {
                /* caihong: 大字横幅。文案复用既有倒计时格式化函数（已在字体子集里），
                 * 只在整秒或阶段变化时重写，避免每帧刷新 LVGL 文本。 */
                uint64_t now = get_current_time();
                uint64_t left_ms = 0;
                int kind = -1;
                const char *name = NULL;
                if (confirm_at != 0) {
                    kind = 2;
                    left_ms = confirm_at > now ? confirm_at - now : 0;
                    if (confirm_index >= 0 && (size_t)confirm_index < page->count)
                        name = page->names[confirm_index];
                } else if (idle_at != 0) {
                    int focus = kshim_lvgl_focused_index(&Lvgl);
                    kind = 1;
                    left_ms = idle_at > now ? idle_at - now : 0;
                    if (focus >= 0 && (size_t)focus < page->count)
                        name = page->names[focus];
                    if (focus < 0 || (size_t)focus >= page->count ||
                        !menu_entry_bootable(page, (size_t)focus))
                        name = menu.original_initial < page->count
                             ? page->names[menu.original_initial] : name;
                } else if (menu.timeout != 0) {
                    uint64_t used = now > start ? now - start : 0;
                    kind = 0;
                    left_ms = used < (uint64_t)menu.timeout
                            ? (uint64_t)menu.timeout - used : 0;
                    if (menu.original_initial < page->count)
                        name = page->names[menu.original_initial];
                }
                if (kind < 0) {
                    if (banner_kind != -1) {
                        banner_kind = -1;
                        banner_secs = UINT32_MAX;
                        kshim_lvgl_set_banner(&Lvgl, "");
                    }
                } else {
                    uint32_t secs = (uint32_t)((left_ms + 999U) / 1000U);
                    /* 用现成的公共 getter：menu_locale.c 的 active_language 是 static，
                     * 跨文件调不到（上一版就是这里挂了）。 */
                    int lang = (int)kshim_menu_get_language();
                    /* 语言切了也要重写，否则横幅会停在旧语言直到下一秒 */
                    if (kind != banner_kind || secs != banner_secs || lang != banner_lang) {
                        char text[192];
                        banner_kind = kind;
                        banner_secs = secs;
                        banner_lang = lang;
                        /* B 段用 2:00 写法；A/C 段仍是 8 秒 / 1 秒 */
                        if (kind == 1)
                            (void)kshim_menu_format_countdown_clock(text, sizeof(text), secs, name);
                        else
                            (void)kshim_menu_format_countdown(text, sizeof(text), secs, name);
                        kshim_lvgl_set_banner(&Lvgl, text);
                    }
                }
            }
            (void)delay(5000);''',
         '每帧刷新大字横幅（整秒粒度）')


def patch_special_mode_label(root: Path) -> None:
    # recovery / fastbootd 同样落在 Android 这一条上：名字和描述要跟着模式改，
    # 否则菜单写「Android 原厂」、横幅写「N 秒后启动 Android 原厂」，会让人以为会正常开机。
    edit(root, 'boot/vendor/kshim/src/include/menu_locale.h',
         'const char *kshim_menu_role_description(kshim_menu_role_t role, const char *fallback);',
         '''const char *kshim_menu_role_description(kshim_menu_role_t role, const char *fallback);

/* caihong: 本次启动是不是 recovery/fastbootd（来自 main.c 的 oplusboot.mode 解析）。
 * 声明放在这里，避免 menu_locale.c 为了一个函数去拖 LVGL 头文件。 */
int kshim_boot_mode_is_special(void);''',
         'menu_locale 侧声明模式判定')

    edit(root, 'boot/vendor/kshim/src/include/menu_locale.h',
         '    KSHIM_TEXT_NAME_ANDROID,',
         '''    KSHIM_TEXT_NAME_ANDROID,
    KSHIM_TEXT_NAME_ANDROID_RECOVERY,
    KSHIM_TEXT_DESC_ANDROID_RECOVERY,''',
         '新增恢复流程用的条目文案 id')

    edit(root, 'boot/vendor/kshim/src/core/menu_locale.c',
         '        [KSHIM_TEXT_NAME_ANDROID]     = "Android 原厂",',
         '''        [KSHIM_TEXT_NAME_ANDROID]     = "Android 原厂",
        [KSHIM_TEXT_NAME_ANDROID_RECOVERY] = "Recovery / Fastbootd",
        [KSHIM_TEXT_DESC_ANDROID_RECOVERY] = "本次不是普通开机：选中即保留本次启动参数，继续进入恢复流程。",''',
         '中文：恢复流程条目名字与描述')

    edit(root, 'boot/vendor/kshim/src/core/menu_locale.c',
         '        [KSHIM_TEXT_NAME_ANDROID]     = "Stock Android",',
         '''        [KSHIM_TEXT_NAME_ANDROID]     = "Stock Android",
        [KSHIM_TEXT_NAME_ANDROID_RECOVERY] = "Recovery / Fastbootd",
        [KSHIM_TEXT_DESC_ANDROID_RECOVERY] = "Not a normal boot: keep these boot parameters and continue into recovery.",''',
         '英文：恢复流程条目名字与描述')

    edit(root, 'boot/vendor/kshim/src/core/menu_locale.c',
         '    id = kshim_menu_role_name_table[role];',
         '''    /* caihong: recovery / fastbootd 走的就是 Android 这一条，名字要跟着改 */
    if (role == KSHIM_MENU_ROLE_ANDROID && kshim_boot_mode_is_special()) {
        return kshim_menu_text(KSHIM_TEXT_NAME_ANDROID_RECOVERY);
    }
    id = kshim_menu_role_name_table[role];''',
         '名字按模式分流')

    edit(root, 'boot/vendor/kshim/src/core/menu_locale.c',
         '    id = kshim_menu_role_desc_table[role];',
         '''    /* caihong: 同上，描述也换成恢复流程的说法 */
    if (role == KSHIM_MENU_ROLE_ANDROID && kshim_boot_mode_is_special()) {
        return kshim_menu_text(KSHIM_TEXT_DESC_ANDROID_RECOVERY);
    }
    id = kshim_menu_role_desc_table[role];''',
         '描述按模式分流')


def patch_special_mode_default(root: Path) -> None:
    edit(root, 'boot/vendor/kshim/src/core/platform.c',
         '''    if (!selected) return -1;
    struct menu_selection menu = {.fdt = (const void *)(uintptr_t)fdt,''',
         '''    if (!selected) return -1;
    /* 超时改在 menu_build 之后按模式压；这里不动 timeout_ms 入参 */
    /* caihong: recovery / fastbootd 下默认项必须是 Android 那一条，否则 8 秒超时
     * 会按平时设的默认（比如 Ubuntu）走掉，用户以为 recovery 坏了。 */
    if (kshim_boot_mode_is_special() && roles != NULL) {
        size_t index;
        for (index = 0; index < count; index++) {
            if (roles[index] == KSHIM_MENU_ROLE_ANDROID) {
                initial = index;
                break;
            }
        }
    }
    struct menu_selection menu = {.fdt = (const void *)(uintptr_t)fdt,''',
         '特殊模式把默认项指向 Android 条目')


def patch_special_mode_timeout(root: Path) -> None:
    edit(root, 'boot/vendor/kshim/src/core/platform.c',
         '    if (settings && !menu.default_ok) menu.timeout = 0;',
         '''    if (settings && !menu.default_ok) menu.timeout = 0;
    /* caihong: recovery / fastbootd 下把 A 段从 8 秒压到 3 秒；
     * 没默认项（timeout 已被置 0）时保持 0，不许自动启动。 */
    if (menu.timeout != 0 && kshim_boot_mode_is_special())
        menu.timeout = KSHIM_SPECIAL_TIMEOUT_MS;''',
         '特殊模式压缩 A 段超时到 3 秒')


def patch_banner_clock(root: Path) -> None:
    edit(root, 'boot/vendor/kshim/src/include/menu_locale.h',
         'int kshim_menu_format_countdown(char *buffer, size_t capacity, uint32_t seconds, const char *name);',
         '''int kshim_menu_format_countdown(char *buffer, size_t capacity, uint32_t seconds, const char *name);

/* caihong: 分钟:秒 写法，B 段 120 秒显示成 2:00 比 120 秒好读。 */
int kshim_menu_format_countdown_clock(char *buffer, size_t capacity, uint32_t seconds, const char *name);''',
         '声明 mm:ss 倒计时格式化')

    edit(root, 'boot/vendor/kshim/src/core/menu_locale.c',
         'int kshim_menu_format_countdown(char *buffer, size_t capacity, uint32_t seconds, const char *name)',
         '''int kshim_menu_format_countdown_clock(char *buffer, size_t capacity,
                                     uint32_t seconds, const char *name)
{
    int has_name = (name != NULL) && (name[0] != '\\0');
    unsigned mm = (unsigned)(seconds / 60U);
    unsigned ss = (unsigned)(seconds % 60U);

    if (kshim_menu_active_language() == KSHIM_MENU_LANG_ZH_CN) {
        if (has_name) {
            return snprintf(buffer, capacity, "%u:%02u 后启动%s", mm, ss, name);
        }
        return snprintf(buffer, capacity, "%u:%02u 后自动启动", mm, ss);
    }
    if (has_name) {
        return snprintf(buffer, capacity, "Booting %s in %u:%02u", name, mm, ss);
    }
    return snprintf(buffer, capacity, "Booting in %u:%02u", mm, ss);
}

int kshim_menu_format_countdown(char *buffer, size_t capacity, uint32_t seconds, const char *name)''',
         '新增 mm:ss 倒计时格式化')


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit('用法: kshim_menu_patches.py <kShimC 源码根目录>')
    root = Path(sys.argv[1])
    if not (root / 'tools/build_external_boot.py').is_file():
        raise SystemExit(f'error: {root} 不像 kShimC 源码根目录')
    print('caihong 菜单增强补丁：')
    patch_boot_mode(root)
    patch_ui_api(root)
    patch_atlas_widgets(root)
    patch_three_stage_timer(root)
    patch_special_mode_label(root)
    patch_special_mode_default(root)
    patch_special_mode_timeout(root)
    patch_banner_clock(root)
    print(f'菜单增强补丁已落上（{EDITS[0]} 处）')
    return 0


if __name__ == '__main__':
    sys.exit(main())
