/*
 * caihong-slotctl —— 只写 A/B 槽位 GPT attribute、绝不动 xbl boot LUN 的切槽工具
 *
 * 为什么单独做这个：
 *   上游 qbootctl 的 -s 在写完 slot attribute 之后还会调
 *   gpt_utils_set_xbl_boot_partition() -> set_boot_lun()，那是切 UFS 的 boot LUN
 *   （msm8996 时代 XBL 放在两个 boot LUN 里）。本机 SM8650 的 xbl 是普通 GPT 分区
 *   （xbl_a / xbl_b），boot LUN 不该动；bBootLunEn 一旦被指错，设备直接落 fastboot，
 *   只能 9008 救。
 *
 * 本工具跟 qbootctl 共用同一份 bootctrl_impl.c，只靠链接期的 --wrap 把上面那个
 * 函数换成空实现。上游源码一行没改。
 *
 * 2026-12 真机事故（务必读）：
 *   装机后切到 b 直接落 bootloader，随后 ABL 对**任何**分区的 LoadImage 都报
 *   "Failed to load image from partition: Device Error"，system / recovery /
 *   fastbootd 全进不去，只能 9008。现象指向 GPT 本身被写坏（主/备表不一致），
 *   而不是槽位位写错。因此本版加了两道闸：
 *     1) probe：写之前裸读主/备 GPT，验头部 CRC、entry 数组 CRC、两表逐字节一致，
 *        任何一项不过就拒绝写入（-F 可强制）。
 *     2) -S 默认在置 active 之后补 bootable + successful（等同 fastboot set_active
 *        的语义），只写 active 会让 ABL 判 unbootable 并停在 bootloader。
 *
 * 用法：
 *   caihong-slotctl status            打印两槽的 active / bootable / successful
 *   caihong-slotctl probe             只读：主/备 GPT 完整性 + 两槽 attribute
 *   caihong-slotctl -S a|b [-N] [-F]  切槽（-N 不补 bootable/successful，-F 跳过 probe 闸）
 *
 * 和 qbootctl 一样必须 root（写 GPT 要走 UFS BSG）。
 */
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "bootctrl.h"
#include "crc32.h"
#include "gpt-utils.h"

/*
 * 用 ld 的 --wrap 把 gpt_utils_set_xbl_boot_partition 换掉：
 * bootctrl_impl.c 里那次调用会被链接到下面这个空实现。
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

static const char *slot_name(int slot)
{
	return slot ? "b" : "a";
}

static void print_status(void)
{
	int active = bootctl.getActiveBootSlot();
	int i;

	printf("Current slot: %s\n", bootctl.getSuffix(bootctl.getCurrentSlot()));
	printf("Active slot: %s\n", bootctl.getSuffix(active));
	for (i = 0; i < 2; i++) {
		int bootable = bootctl.isSlotBootable((unsigned)i);
		int ok = bootctl.isSlotMarkedSuccessful((unsigned)i);

		printf("SLOT %s: Active %d / Successful %d / Bootable %d%s\n",
		       slot_name(i),
		       i == active ? 1 : 0,
		       ok == 1 ? 1 : 0,
		       bootable == 1 ? 1 : 0,
		       (bootable < 0 || ok < 0) ? " (read failed)" : "");
	}
}

/*
 * ---------- 裸 GPT 体检（只读，绕开 gpt-utils 自己的读写路径） ----------
 * 只用 pread，按设备真实 logical_block_size 换算偏移 —— 上游那套写入一旦
 * 扇区假设不对，就会把表写到错的 LBA 上，事后表现就是 ABL 读什么都 Device Error。
 */
struct gpt_hdr_raw {
	unsigned char sig[8];
	uint32_t rev;
	uint32_t hdr_size;
	uint32_t hdr_crc;
	uint32_t rsvd;
	uint64_t my_lba;
	uint64_t alt_lba;
	uint64_t first_usable;
	uint64_t last_usable;
	unsigned char guid[16];
	uint64_t entry_lba;
	uint32_t num_entries;
	uint32_t entry_size;
	uint32_t entries_crc;
} __attribute__((packed));

static int read_at(int fd, void *buf, size_t n, uint64_t off)
{
	size_t done = 0;

	while (done < n) {
		ssize_t r = pread(fd, (char *)buf + done, n - done, (off_t)(off + done));
		if (r <= 0)
			return -1;
		done += (size_t)r;
	}
	return 0;
}

static void entry_name(const unsigned char *e, char *out, size_t n)
{
	size_t i = 0;

	for (; i + 2 < n && i < 36; i++) {
		uint16_t c;
		memcpy(&c, e + 56 + i * 2, 2);
		if (!c)
			break;
		out[i] = (char)(c & 0x7f);
	}
	out[i] = '\0';
}

/* 返回 0 = 这张表自洽；entries 非空时把 entry 数组拷出去给上层比对 */
static int gpt_check_table(int fd, unsigned ssz, uint64_t hdr_lba, const char *tag,
			   struct gpt_hdr_raw *out, unsigned char **entries,
			   size_t *entries_len)
{
	unsigned char raw[512];
	struct gpt_hdr_raw h;
	unsigned char *ents = NULL;
	size_t len;
	uint32_t stored, calc;

	memset(raw, 0, sizeof(raw));
	if (read_at(fd, raw, sizeof(raw), hdr_lba * (uint64_t)ssz) < 0) {
		printf("  %-7s 读不到（LBA %llu，扇区 %u）\n", tag,
		       (unsigned long long)hdr_lba, ssz);
		return -1;
	}
	memcpy(&h, raw, sizeof(h));
	if (memcmp(h.sig, "EFI PART", 8)) {
		printf("  %-7s 头部签名不对（不是 GPT 头）\n", tag);
		return -1;
	}
	stored = h.hdr_crc;
	/*
	 * 注意：校验前必须把**原始缓冲区**里的 CRC 字段清零，只清结构体副本没用
	 * （第一版就写错了，结果是任何表都报头部 CRC 不一致）。
	 */
	{
		uint32_t zero = 0;
		memcpy(raw + 16, &zero, sizeof(zero));
	}
	calc = efi_crc32(raw, h.hdr_size);
	if (calc != stored) {
		printf("  %-7s 头部 CRC 不一致（算 %08x / 存 %08x）\n", tag, calc, stored);
		return -1;
	}
	if (h.num_entries == 0 || h.entry_size < 128 || h.num_entries > 1024) {
		printf("  %-7s entry 参数异常（%u × %u）\n", tag, h.num_entries,
		       h.entry_size);
		return -1;
	}
	len = (size_t)h.num_entries * h.entry_size;
	ents = calloc(1, len);
	if (!ents)
		return -1;
	if (read_at(fd, ents, len, h.entry_lba * (uint64_t)ssz) < 0) {
		printf("  %-7s entry 数组读不到（LBA %llu）\n", tag,
		       (unsigned long long)h.entry_lba);
		free(ents);
		return -1;
	}
	calc = efi_crc32(ents, (unsigned long)len);
	if (calc != h.entries_crc) {
		printf("  %-7s entry 数组 CRC 不一致（算 %08x / 存 %08x）\n", tag, calc,
		       h.entries_crc);
		free(ents);
		return -1;
	}
	if (out)
		*out = h;
	if (entries) {
		*entries = ents;
		*entries_len = len;
	} else {
		free(ents);
	}
	return 0;
}

static unsigned gpt_logical_ssz(const char *disk)
{
	char p[PATH_MAX], buf[32];
	unsigned v = 0;
	FILE *f;
	const char *env = getenv("CAIHONG_SSZ");

	if (env && *env)
		return (unsigned)strtoul(env, NULL, 10);
	snprintf(p, sizeof(p), "/sys/class/block/%s/queue/logical_block_size", disk);
	f = fopen(p, "r");
	if (f) {
		if (fgets(buf, sizeof(buf), f))
			v = (unsigned)strtoul(buf, NULL, 10);
		fclose(f);
	}
	return v;
}

/* /dev/block/sda17 -> sda；/dev/block/mmcblk0p17 -> mmcblk0 */
static void disk_from_partition(const char *part, char *disk, size_t n)
{
	char base[PATH_MAX];
	char *slash, *b;
	size_t len;

	snprintf(base, sizeof(base), "%s", part);
	slash = strrchr(base, '/');
	b = slash ? slash + 1 : base;
	snprintf(disk, n, "%s", b);
	len = strlen(disk);
	while (len && isdigit((unsigned char)disk[len - 1]))
		disk[--len] = '\0';
	if (len && disk[len - 1] == 'p' && !strncmp(disk, "mmcblk", 6))
		disk[--len] = '\0';
}

static int gpt_probe(const char *force_node)
{
	const char *cand[] = { "/dev/block/by-name/boot_b", "/dev/block/by-name/boot_a",
			       "/dev/block/bootdevice/by-name/boot_b", NULL };
	char part[PATH_MAX] = "", disk[64] = "", node[PATH_MAX];
	struct gpt_hdr_raw ph, bh;
	unsigned char *pe = NULL, *be = NULL;
	size_t plen = 0, blen = 0;
	unsigned ssz;
	int fd = -1, rc = 0, i;

	if (force_node && *force_node) {
		snprintf(part, sizeof(part), "%s", force_node);
	} else {
		for (i = 0; cand[i]; i++) {
			if (realpath(cand[i], part))
				break;
			part[0] = '\0';
		}
	}
	if (!part[0]) {
		printf("找不到 boot_a / boot_b 的设备节点\n");
		return 1;
	}
	disk_from_partition(part, disk, sizeof(disk));
	if (force_node && *force_node)
		snprintf(node, sizeof(node), "%s", part);
	else
		snprintf(node, sizeof(node), "/dev/block/%s", disk);
	fd = open(node, O_RDONLY | O_CLOEXEC);
	if (fd < 0) {
		printf("打不开 %s: %s\n", node, strerror(errno));
		return 1;
	}
	ssz = gpt_logical_ssz(disk);
	if (!ssz)
		ssz = 4096;

	printf("disk      : %s\n", node);
	printf("扇区大小  : %u 字节%s\n", ssz, ssz == 4096 ? "（4K，上游 512 假设会错位）" : "");

	if (gpt_check_table(fd, ssz, 1, "primary", &ph, &pe, &plen)) {
		rc = 1;
		goto out;
	}
	printf("primary  OK  entry@%llu  %u×%u\n",
	       (unsigned long long)ph.entry_lba, ph.num_entries, ph.entry_size);
	{
		uint32_t k;
		for (k = 0; k < ph.num_entries; k++) {
			unsigned char *e = pe + (size_t)k * ph.entry_size;
			char name[40];
			uint64_t attr, first, last;

			entry_name(e, name, sizeof(name));
			if (strcmp(name, "boot_a") && strcmp(name, "boot_b"))
				continue;
			memcpy(&attr, e + 48, sizeof(attr));
			memcpy(&first, e + 32, sizeof(first));
			memcpy(&last, e + 40, sizeof(last));
			printf("  %-7s attr=0x%016llx  lba %llu..%llu\n", name,
			       (unsigned long long)attr, (unsigned long long)first,
			       (unsigned long long)last);
		}
	}

	if (gpt_check_table(fd, ssz, ph.alt_lba, "backup", &bh, &be, &blen)) {
		rc = 1;
		goto out;
	}
	if (blen != plen) {
		printf("backup   OK  但与主表长度不同（%zu vs %zu）\n", blen, plen);
		rc = 1;
	} else if (memcmp(pe, be, plen)) {
		printf("backup   !! entry 数组与主表不一致 —— ABL 读分区 Device Error 的典型成因\n");
		rc = 1;
	} else {
		printf("backup   OK  与主表逐字节一致\n");
	}
out:
	free(pe);
	free(be);
	close(fd);
	return rc;
}

static void usage(void)
{
	fprintf(stderr,
		"usage: caihong-slotctl status\n"
		"       caihong-slotctl probe         只读体检：主/备 GPT CRC 与两表一致性\n"
		"       caihong-slotctl -S a|b [-N] [-F]  切槽（只写 GPT attribute）\n"
		"\n"
		"  -S  never touches the UFS boot LUN / xbl switch (this is the point)\n"
		"  -N  do NOT also mark the target bootable + successful.\n"
		"      Without them ABL may treat the slot as unbootable and stop at\n"
		"      the bootloader (that is exactly what happened on 2026-12).\n"
		"  -F  force: skip the GPT probe gate (do not use unless you know why)\n"
		"  -s  is deliberately NOT implemented: see the top comment.\n");
}

int main(int argc, char **argv)
{
	int opt, rc, slot = -1;
	int do_set = 0, fix_flags = 1, force = 0;

	if (argc < 2) {
		usage();
		return 1;
	}

	if (!strcmp(argv[1], "status")) {
		print_status();
		return 0;
	}
	if (!strcmp(argv[1], "probe"))
		return gpt_probe(argc > 2 ? argv[2] : NULL);

	opterr = 0;
	while ((opt = getopt(argc, argv, "S:NFh")) != -1) {
		switch (opt) {
		case 'S':
			do_set = 1;
			slot = parse_slot(optarg);
			break;
		case 'N':
			fix_flags = 0;
			break;
		case 'F':
			force = 1;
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

	if (!force) {
		printf("[gate] 写前体检 GPT（不通过就拒绝写入，-F 可强制）\n");
		if (gpt_probe(NULL)) {
			fprintf(stderr,
				"[gate] GPT 体检不通过，已拒绝写入。\n"
				"       主备不一致 / CRC 错的情况下写槽位，会让 ABL 之后\n"
				"       读任何分区都报 Device Error，只能 9008。\n"
				"       确认要冒险请加 -F。\n");
			return 1;
		}
	}

	printf("Before: slot %s -> bootable %d / successful %d\n", slot_name(slot),
	       bootctl.isSlotBootable((unsigned)slot),
	       bootctl.isSlotMarkedSuccessful((unsigned)slot));

	rc = bootctl.setActiveBootSlot((unsigned)slot, false);
	if (rc < 0) {
		fprintf(stderr, "caihong-slotctl: failed to set slot %s active\n",
			slot_name(slot));
		return 1;
	}

	if (fix_flags) {
		/*
		 * markBootSuccessful() 先把 UNBOOTABLE 清掉（= 标 bootable），
		 * 再把 BOOT_SUCCESSFUL 置上；已经是这个状态就不写。
		 */
		rc = bootctl.markBootSuccessful((unsigned)slot);
		if (rc < 0) {
			fprintf(stderr,
				"caihong-slotctl: slot %s active, but failed to mark it "
				"bootable/successful — ABL 可能仍判 unbootable\n",
				slot_name(slot));
			return 1;
		}
	}

	printf("After:\n");
	print_status();
	return 0;
}
