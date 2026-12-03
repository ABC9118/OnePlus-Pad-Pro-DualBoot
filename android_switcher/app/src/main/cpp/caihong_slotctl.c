/*
 * caihong-slotctl —— 只写 A/B 槽位 GPT attribute、绝不动 xbl boot LUN 的切槽工具
 *
 * 为什么单独做这个：
 *   上游 qbootctl 的 -s 在写完 slot attribute 之后还会调
 *   gpt_utils_set_xbl_boot_partition() -> set_boot_lun()，那是切 UFS 的 boot LUN
 *   （msm8996 时代 XBL 放在两个 boot LUN 里）。本机 SM8650 的 xbl 是普通 GPT 分区
 *   （xbl_a / xbl_b），boot LUN 不该动；bBootLunEn 一旦被指错，设备直接落 fastboot，
 *   只能 9008 救。Android 侧因此只用 vendor 的 bootctl，从不在 Linux 侧调 qbootctl -s。
 *
 * 本工具跟 qbootctl 共用同一份 bootctrl_impl.c，只靠链接期的 --wrap 把上面那个
 * 函数换成空实现，剩下的就是「把目标槽标成 active」这一半——也就是 ABL 真正读的
 * 那部分。上游源码一行没改。
 *
 * 用法：
 *   caihong-slotctl status        打印当前槽 / 下次启动槽
 *   caihong-slotctl -S a          把 slot a 标为 active（只写属性）
 *
 * 和 qbootctl 一样必须 root（写 GPT 要走 UFS BSG）。
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "bootctrl.h"
#include "gpt-utils.h"

/*
 * 用 ld 的 --wrap 把 gpt_utils_set_xbl_boot_partition 换掉：
 * bootctrl_impl.c 里那次调用会被链接到下面这个空实现，
 * 于是 setActiveBootSlot() 只剩「写 slot attribute」这一半。
 * 这样做不用改上游的 bootctrl_impl.c / gpt-utils.c 一行代码。
 * 编译时必须带：-Wl,--wrap=gpt_utils_set_xbl_boot_partition
 */
int __wrap_gpt_utils_set_xbl_boot_partition(enum boot_chain chain)
{
	(void)chain;
	fprintf(stderr,
		"caihong-slotctl: skipped xbl boot LUN switch (attributes only)\n");
	return 0;
}

static int parse_slot(const char *s)
{
	if (!s || !*s)
		return -1;
	if (*s == '_')
		s++;			/* qbootctl 的输出带前导下划线 */
	if (!strcmp(s, "a") || !strcmp(s, "0") || !strcmp(s, "A"))
		return 0;
	if (!strcmp(s, "b") || !strcmp(s, "1") || !strcmp(s, "B"))
		return 1;
	return -1;
}

static void usage(void)
{
	fprintf(stderr,
		"usage: caihong-slotctl status\n"
		"       caihong-slotctl -S a|b    set active slot, GPT attributes only\n"
		"\n"
		"  -S  never touches the UFS boot LUN / xbl switch (this is the point)\n"
		"  -s  is deliberately NOT implemented: see the comment at the top of\n"
		"      this file. Use Android's bootctl (or the APK) for anything else.\n");
}

int main(int argc, char **argv)
{
	int opt, rc, slot = -1;
	int do_set = 0;

	if (argc < 2) {
		usage();
		return 1;
	}

	if (!strcmp(argv[1], "status")) {
		printf("Current slot: %s\n", bootctl.getSuffix(bootctl.getCurrentSlot()));
		printf("Active slot: %s\n", bootctl.getSuffix(bootctl.getActiveBootSlot()));
		return 0;
	}

	opterr = 0;
	while ((opt = getopt(argc, argv, "S:h")) != -1) {
		switch (opt) {
		case 'S':
			do_set = 1;
			slot = parse_slot(optarg);
			break;
		case 'h':
			usage();
			return 0;
		default:
			usage();
			return 1;
		}
	}

	if (!do_set || slot < 0) {
		usage();
		return 1;
	}

	rc = bootctl.setActiveBootSlot((unsigned)slot, false);
	if (rc < 0) {
		fprintf(stderr, "caihong-slotctl: failed to set slot %s active\n",
			slot ? "b" : "a");
		return 1;
	}

	printf("Active slot: %s\n", bootctl.getSuffix(bootctl.getActiveBootSlot()));
	return 0;
}
