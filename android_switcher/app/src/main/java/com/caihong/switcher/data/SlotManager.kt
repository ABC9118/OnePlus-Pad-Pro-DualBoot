package com.caihong.switcher.data

import android.content.Context
import java.io.File
import java.util.Locale

/** 槽里装的是哪个系统。正在运行的槽由运行时确定，另一个槽靠 boot 镜像头探测。 */
enum class SlotRole(val label: String) {
    ANDROID("Android"),
    LINUX("Linux"),
    UNKNOWN("未识别"),
}

/**
 * 槽位读写。
 *
 * 三条硬约束（都踩过，别改回去）：
 *
 * 1. 写槽位只走系统自带的 bootctl（bootctrl HAL）。它写的是引导器真正读取的 A/B 记录，
 *    并会顺带重置目标槽的 tries_remaining —— 和 fastboot set_active 是同一套语义。
 *
 * 2. 绝不调用 qbootctl -s。它改的是 GPT 分区项的 attribute 位；本机 SM8650 同时存在
 *    xbl_a / xbl_b，走这条路会触发 gpt_utils_set_xbl_boot_partition() -> set_boot_lun()，
 *    那是 msm8996 时代「XBL 放在两个 UFS boot LUN」的机制，在新平台上会把 bBootLunEn
 *    指到错误的位置，设备直接落 fastboot，只能 9008 救。
 *
 * 3. qbootctl 只用于只读查询（无参 dump / -b / -n），不做任何写入。
 *
 * 补充（真机踩到的）：本机 ColorOS repack 的 vendor 里没有 bootctrl HAL，
 * 系统 bootctl 执行只会返回 "Error getting bootctrl v1.0 module"。所以第 1 条
 * 不能当成唯一出路 —— 内置的 libcaihong_slotctl.so（同一份 cpp、链接期 --wrap 掉
 * gpt_utils_set_xbl_boot_partition）作为兜底，只写 GPT 的 A/B attribute。
 */
class SlotManager(
    context: Context,
    private val statsReader: DeviceStatsReader,
) {
    private val nativeLibDir = context.applicationInfo.nativeLibraryDir
    private val qbootctlBin = File(nativeLibDir, "libqbootctl.so")

    /** 只写 GPT attribute 的内置写入器（不依赖 ROM 的 bootctrl HAL）。 */
    private val slotctlBin = File(nativeLibDir, "libcaihong_slotctl.so")

    suspend fun inspect(): Pair<BootState, Long?> {
        val propSlot = statsReader.readCurrentSlotProp()

        val idRes = RootShell.runRoot("id -u")
        if (!idRes.isSuccess || idRes.stdout.trim() != "0") {
            val detail = idRes.stderr.trim().ifEmpty { "需要在 Magisk / KernelSU 中授予 Root 权限" }
            return BootState(
                currentSlot = propSlot,
                nextBootSlot = propSlot,
                rootAvailable = false,
                rootDetail = "未获取 Root",
                backendLabel = "只读模式",
                lastError = detail,
            ) to null
        }

        val qbootPath = qbootctlBin.takeIf { it.exists() }?.absolutePath
        val dumpRes = if (qbootPath != null) {
            RootShell.runRoot(RootShell.quoteArg(qbootPath))
        } else {
            ShellResult(-1, "", "未找到内置 libqbootctl.so")
        }
        val dump = if (dumpRes.isSuccess && dumpRes.stdout.isNotBlank()) {
            SlotOutputParser.parseDump(dumpRes.stdout)
        } else {
            null
        }

        val bootctlCmd = findSystemBootctl()
        val bootctlCurrent = bootctlCmd?.let {
            SlotOutputParser.parseActiveSlotOutput(
                RootShell.runRoot(RootShell.quoteArg(it) + " get-current-slot").stdout,
            )
        }
        val bootctlActive = bootctlCmd?.let {
            SlotOutputParser.parseActiveSlotOutput(
                RootShell.runRoot(RootShell.quoteArg(it) + " get-active-boot-slot").stdout,
            )
        }

        val current = propSlot ?: bootctlCurrent ?: dump?.currentSlot
        val active = bootctlActive ?: dump?.activeSlot ?: current
        val other = current?.opposite()

        val warnings = buildList {
            if (bootctlCmd == null) {
                add("系统里没有 bootctl（缺 bootctrl HAL），切槽将使用内置写入器")
            }
            val meta = other?.let { dump?.slots?.get(it) }
            if (meta != null && !meta.bootable) {
                add("槽位 " + meta.slot.suffix + " 已被标记为不可启动，切过去会落 fastboot")
            }
            if (other != null && probeSlotRole(other) == SlotRole.ANDROID) {
                add("另一个槽里看起来也是 Android，请确认 Linux 是否已刷入")
            }
        }
        val warn: String? = if (warnings.isEmpty()) null else warnings.joinToString("；")

        val backend = when {
            bootctlCmd != null -> "bootctl"
            slotctlBin.exists() -> "内置写入器"
            dump != null -> "qbootctl(只读)"
            else -> "仅属性"
        }

        return BootState(
            currentSlot = current,
            nextBootSlot = active,
            slots = dump?.slots ?: emptyMap(),
            rootAvailable = true,
            rootDetail = "Root 已就绪",
            backendLabel = backend,
            lastError = warn ?: dumpRes.combinedOutput.takeIf { !dumpRes.isSuccess && it.isNotBlank() },
        ) to probeLinuxPartitionBytes()
    }

    suspend fun switchSlot(target: SlotId, rebootAfter: Boolean): SwitchOutcome {
        val idRes = RootShell.runRoot("id -u")
        if (!idRes.isSuccess || idRes.stdout.trim() != "0") {
            return SwitchOutcome.Failure("需要 Root 权限才能切换槽位", needsRoot = true)
        }

        val (state, _) = inspect()
        if (state.currentSlot == target) {
            return SwitchOutcome.Failure("槽位 " + target.suffix + " 已经是当前活动槽，无需切换")
        }

        // 预检：目标槽被引导器标成 unbootable 时，切过去只会被跳过并落到 fastboot。
        val meta = state.slots[target]
        if (meta != null && !meta.bootable) {
            return SwitchOutcome.Failure(
                "槽位 " + target.suffix + " 已被引导器标记为不可启动（unbootable），" +
                    "现在切过去会被直接跳过，落到 fastboot。\n" +
                    "请先在 fastboot 里执行 fastboot set_active " + target.cliArg +
                    " 重置重试计数；若仍起不来，需要用原厂包恢复 boot / init_boot / " +
                    "vendor_boot / vbmeta / dtbo 的 " + target.suffix + " 分区。",
            )
        }

        // 写入分两条路：
        //   1) ROM 自带的 bootctl（bootctrl HAL）—— 语义最正，还会重置目标槽 tries_remaining；
        //   2) 内置 libcaihong_slotctl.so -S —— 只写 GPT 的 A/B attribute，绝不碰 xbl boot LUN。
        // 本机 ROM 没打包 bootctrl HAL（bootctl 直接报 "Error getting bootctrl v1.0 module"），
        // 所以第 2 条不是备胎而是必需项；两条都失败才报错，并提示 fastboot 走法。
        val failures = mutableListOf<String>()
        var writeOk = false

        val bootctlPath = findSystemBootctl()
        if (bootctlPath != null) {
            val res = RootShell.runRoot(
                RootShell.quoteArg(bootctlPath) + " set-active-boot-slot " + target.index,
            )
            val verify = RootShell.runRoot(
                RootShell.quoteArg(bootctlPath) + " get-active-boot-slot",
            )
            if (res.isSuccess && SlotOutputParser.parseActiveSlotOutput(verify.stdout) == target) {
                writeOk = true
            } else {
                failures += "bootctl: " +
                    res.combinedOutput.ifEmpty { "回读不是 " + target.suffix }
            }
        } else {
            failures += "bootctl: 系统里没有 bootctl"
        }

        if (!writeOk) {
            if (!slotctlBin.exists()) {
                failures += "内置写入器: 找不到 libcaihong_slotctl.so"
            } else {
                val res = RootShell.runRoot(
                    RootShell.quoteArg(slotctlBin.absolutePath) + " -S " + target.cliArg,
                )
                val dumpRes = RootShell.runRoot(RootShell.quoteArg(qbootctlBin.absolutePath))
                val parsed = if (dumpRes.isSuccess) {
                    SlotOutputParser.parseDump(dumpRes.stdout)
                } else {
                    null
                }
                if (res.isSuccess && parsed?.activeSlot == target) {
                    writeOk = true
                } else {
                    failures += "内置写入器: " +
                        res.combinedOutput.ifEmpty { "回读不是 " + target.suffix }
                }
            }
        }

        if (!writeOk) {
            return SwitchOutcome.Failure(
                "写入槽位失败（两条路都没成）：\n" + failures.joinToString("\n") +
                    "\n可改用 fastboot：fastboot set_active " + target.cliArg + " && fastboot reboot",
            )
        }

        RootShell.runRoot("sync")
        if (rebootAfter) {
            val rebootRes = RootShell.runRoot("svc power reboot || setprop sys.powerctl reboot || reboot")
            if (!rebootRes.isSuccess) {
                return SwitchOutcome.Success(
                    targetSlot = target,
                    rebooting = false,
                    detail = "已把下次启动槽位设为 " + target.suffix + "，请手动重启生效 (" +
                        rebootRes.combinedOutput + ")",
                )
            }
        }

        val roleLabel = probeSlotRole(target).label
        return SwitchOutcome.Success(
            targetSlot = target,
            rebooting = rebootAfter,
            detail = if (rebootAfter) {
                "正在重启并切换到 " + roleLabel + " (" + target.suffix + ")"
            } else {
                "已将下次启动槽位设为 " + target.suffix + "（" + roleLabel + "），稍后重启即可进入"
            },
        )
    }

    suspend fun rebootNow(): ShellResult {
        RootShell.runRoot("sync")
        return RootShell.runRoot("svc power reboot || setprop sys.powerctl reboot || reboot")
    }

    /**
     * 判断某个槽里装的是什么系统：读该槽 boot 镜像头 8KB，Android 的 boot.img 必含
     * androidboot.*，Linux 的 mkbootimg 产物一般没有；不是 Android boot 格式则判为未知。
     */
    private suspend fun probeSlotRole(slot: SlotId): SlotRole {
        val byName = "/dev/block/by-name/boot" + slot.suffix
        val legacy = "/dev/block/bootdevice/by-name/boot" + slot.suffix
        val hdr = "/data/local/tmp/.caihong_slot_hdr"
        val cmd = "dd if=" + byName + " of=" + hdr + " bs=8192 count=1 2>/dev/null || " +
            "dd if=" + legacy + " of=" + hdr + " bs=8192 count=1 2>/dev/null; " +
            "if grep -qa 'ANDROID!' " + hdr + "; then " +
            "if grep -qa 'androidboot' " + hdr + "; then echo ANDROID; else echo LINUX; fi; " +
            "else echo UNKNOWN; fi; rm -f " + hdr
        val res = RootShell.runRoot(cmd)
        return when (res.stdout.trim().uppercase(Locale.ROOT)) {
            "ANDROID" -> SlotRole.ANDROID
            "LINUX" -> SlotRole.LINUX
            else -> SlotRole.UNKNOWN
        }
    }

    private suspend fun findSystemBootctl(): String? {
        val check = RootShell.runRoot(
            "command -v bootctl 2>/dev/null || " +
                "( [ -x /vendor/bin/bootctl ] && echo /vendor/bin/bootctl ) || " +
                "( [ -x /system_ext/bin/bootctl ] && echo /system_ext/bin/bootctl )",
        )
        return check.stdout.trim().lineSequence().firstOrNull { it.startsWith("/") }
    }

    private suspend fun probeLinuxPartitionBytes(): Long? {
        val res = RootShell.runRoot(
            "blockdev --getsize64 /dev/block/bootdevice/by-name/linux 2>/dev/null || " +
                "blockdev --getsize64 /dev/block/by-name/linux 2>/dev/null",
        )
        return if (res.isSuccess) res.stdout.trim().lines().firstOrNull()?.toLongOrNull() else null
    }
}
