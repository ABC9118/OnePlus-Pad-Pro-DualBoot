package com.caihong.switcher.data

import android.content.Context
import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/** 槽里装的是哪个系统。 */
enum class SlotRole(val label: String) {
    ANDROID("Android"),
    LINUX("Linux"),
    UNKNOWN("未识别"),
}

/**
 * 本机切换逻辑：boot 槽互换，全部只动 A 槽。
 *
 * 为什么不用 A/B 槽位：
 * SM8650 上 qbootctl -s 会走 gpt_utils_set_xbl_boot_partition() -> set_boot_lun()，
 * 那是 msm8996 时代 XBL 放两个 UFS boot LUN 的机制，新平台上会把 bBootLunEn 指错，
 * 设备直接落 fastboot，只能 9008。本机 bootctrl HAL 也不完整。
 *
 * 镜像路径：
 *   /sdcard/caihong/boot_linux.img      用户选的 Linux boot
 *   /sdcard/caihong/boot_android.img    Android boot_a 备份
 *   /sdcard/caihong/dtbo_android.img    Android dtbo_a 备份
 */
class SlotManager(
    context: Context,
    private val statsReader: DeviceStatsReader,
) {
    private val appContext = context.applicationContext

    companion object {
        const val IMAGE_DIR = "/sdcard/caihong"
        const val LINUX_IMAGE = "$IMAGE_DIR/boot_linux.img"
        const val ANDROID_BOOT_BACKUP = "$IMAGE_DIR/boot_android.img"
        const val ANDROID_DTBO_BACKUP = "$IMAGE_DIR/dtbo_android.img"

        private const val BOOT_A = "/dev/block/by-name/boot_a"
        private const val BOOT_A_LEGACY = "/dev/block/bootdevice/by-name/boot_a"
        private const val DTBO_A = "/dev/block/by-name/dtbo_a"
        private const val DTBO_A_LEGACY = "/dev/block/bootdevice/by-name/dtbo_a"
    }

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

        val script = buildString {
            append("B=").append(BOOT_A).append("; [ -e \"\$B\" ] || B=").append(BOOT_A_LEGACY).append("; ")
            append("echo bootsize=\$(blockdev --getsize64 \"\$B\" 2>/dev/null); ")
            append("dd if=\"\$B\" bs=8192 count=1 of=/data/local/tmp/.caihong_s 2>/dev/null; ")
            append("if grep -qa androidboot /data/local/tmp/.caihong_s; then echo role=Android; ")
            append("elif grep -qa 'ANDROID!' /data/local/tmp/.caihong_s; then echo role=Linux; ")
            append("else echo role=Unknown; fi; ")
            append("rm -f /data/local/tmp/.caihong_s; ")
            append("echo linuximg=\$(stat -c %s ").append(LINUX_IMAGE).append(" 2>/dev/null); ")
            append("echo bootbak=\$(stat -c %s ").append(ANDROID_BOOT_BACKUP).append(" 2>/dev/null); ")
            append("echo dtbobak=\$(stat -c %s ").append(ANDROID_DTBO_BACKUP).append(" 2>/dev/null)")
        }
        val res = RootShell.runRoot(script)
        val map = res.stdout.lines().mapNotNull { line ->
            val idx = line.indexOf('=')
            if (idx <= 0) null else line.substring(0, idx) to line.substring(idx + 1).trim()
        }.toMap()

        val role = when (map["role"]) {
            "Android" -> SlotRole.ANDROID
            "Linux" -> SlotRole.LINUX
            else -> SlotRole.UNKNOWN
        }

        val linuxBytes = map["linuximg"]?.toLongOrNull()?.takeIf { it > 0 }
        val bootBakBytes = map["bootbak"]?.toLongOrNull()?.takeIf { it > 0 }

        val warnings = buildList {
            if (role == SlotRole.UNKNOWN) add("认不出 boot_a 的 boot 头，可能分区被写过一半")
            if (linuxBytes == null) add("还没放入 Linux boot 镜像")
            if (bootBakBytes == null) add("还没有 Android boot_a 备份")
        }

        return BootState(
            currentSlot = propSlot,
            nextBootSlot = propSlot,
            rootAvailable = true,
            rootDetail = "Root 已就绪",
            backendLabel = "boot 槽互换",
            bootARole = role,
            linuxImageBytes = linuxBytes,
            androidBootBackupBytes = bootBakBytes,
            androidDtboBackupBytes = map["dtbobak"]?.toLongOrNull()?.takeIf { it > 0 },
            bootAPartitionBytes = map["bootsize"]?.toLongOrNull()?.takeIf { it > 0 },
            lastError = warnings.takeIf { it.isNotEmpty() }?.joinToString("；"),
        ) to probeLinuxPartitionBytes()
    }

    /**
     * 把 Linux boot 写进 boot_a。target 只接受 A；传 B 会直接拒绝，避免误操作。
     */
    suspend fun switchSlot(target: SlotId, rebootAfter: Boolean): SwitchOutcome {
        if (target != SlotId.A) {
            return SwitchOutcome.Failure("本机只支持把 Linux 写进 boot_a，已忽略 ${target.suffix}")
        }

        val idRes = RootShell.runRoot("id -u")
        if (!idRes.isSuccess || idRes.stdout.trim() != "0") {
            return SwitchOutcome.Failure("需要 Root 权限才能刷写 boot_a", needsRoot = true)
        }

        val imgSize = RootShell.runRoot("stat -c %s " + LINUX_IMAGE).stdout.trim().toLongOrNull() ?: 0L
        if (imgSize <= 0L) {
            return SwitchOutcome.Failure(
                "没找到 $LINUX_IMAGE\n请先在 App 首次启动时选择 caihong-boot-linux.img",
            )
        }

        val partSize = RootShell.runRoot(
            "blockdev --getsize64 $BOOT_A 2>/dev/null || blockdev --getsize64 $BOOT_A_LEGACY",
        ).stdout.trim().toLongOrNull() ?: 0L
        if (partSize <= 0L) {
            return SwitchOutcome.Failure("读不到 boot_a 分区大小，无法确认镜像放得下")
        }
        if (imgSize > partSize) {
            return SwitchOutcome.Failure(
                "Linux 镜像 ${Formatters.formatBytes(imgSize)} 大于 boot_a 分区 " +
                    "${Formatters.formatBytes(partSize)}，刷不进去",
            )
        }

        when (probeBootARole()) {
            SlotRole.LINUX -> return SwitchOutcome.Success(
                SlotId.A, false, "boot_a 已经是 Linux 内核，直接重启即可（或点「立即重启」）",
            )
            SlotRole.UNKNOWN -> return SwitchOutcome.Failure(
                "无法识别 boot_a 当前内容，出于防变砖考虑已停止。\n" +
                    "请先在 fastboot 里确认 boot_a 是 Android boot。",
            )
            SlotRole.ANDROID -> Unit
        }

        val backupCmd = buildString {
            append("mkdir -p ").append(IMAGE_DIR).append("; ")
            append("[ -s ").append(ANDROID_BOOT_BACKUP).append(" ] || dd if=").append(BOOT_A)
            append(" of=").append(ANDROID_BOOT_BACKUP).append(" bs=1M conv=fsync 2>/dev/null || ")
            append("[ -s ").append(ANDROID_BOOT_BACKUP).append(" ] || dd if=").append(BOOT_A_LEGACY)
            append(" of=").append(ANDROID_BOOT_BACKUP).append(" bs=1M conv=fsync; ")
            append("[ -s ").append(ANDROID_DTBO_BACKUP).append(" ] || dd if=").append(DTBO_A)
            append(" of=").append(ANDROID_DTBO_BACKUP).append(" bs=1M conv=fsync 2>/dev/null || ")
            append("[ -s ").append(ANDROID_DTBO_BACKUP).append(" ] || dd if=").append(DTBO_A_LEGACY)
            append(" of=").append(ANDROID_DTBO_BACKUP).append(" bs=1M conv=fsync")
        }
        val backupRes = RootShell.runRootLong(backupCmd)
        val bootBakSize = RootShell.runRoot("stat -c %s $ANDROID_BOOT_BACKUP").stdout.trim().toLongOrNull() ?: 0L
        if (!backupRes.isSuccess || bootBakSize <= 0L) {
            return SwitchOutcome.Failure(
                "备份 Android boot_a 失败，未做任何修改。\n" + backupRes.combinedOutput,
            )
        }

        val flashCmd = buildString {
            append("dd if=").append(LINUX_IMAGE)
            append(" of=").append(BOOT_A).append(" bs=1M conv=fsync 2>/dev/null || ")
            append("dd if=").append(LINUX_IMAGE)
            append(" of=").append(BOOT_A_LEGACY).append(" bs=1M conv=fsync")
        }
        val flashRes = RootShell.runRootLong(flashCmd)
        if (!flashRes.isSuccess) {
            return SwitchOutcome.Failure(
                "写 boot_a 失败，boot_a 可能已被部分覆盖。\n" +
                    "请立即进 fastboot 用原厂 boot 恢复 boot_a。\n" + flashRes.combinedOutput,
            )
        }

        val wipeDtboCmd = buildString {
            append("D=").append(DTBO_A).append("; [ -e \"\$D\" ] || D=").append(DTBO_A_LEGACY).append("; ")
            append("S=\$(blockdev --getsize64 \"\$D\" 2>/dev/null); ")
            append("[ -n \"\$S\" ] && dd if=/dev/zero of=\"\$D\" bs=\"\$S\" count=1 conv=fsync 2>/dev/null")
        }
        RootShell.runRootLong(wipeDtboCmd)

        if (probeBootARole() != SlotRole.LINUX) {
            return SwitchOutcome.Failure(
                "boot_a 写入后回读不是 Linux。\n" +
                    "请进 fastboot 用原厂 boot 恢复 boot_a。",
            )
        }

        RootShell.runRoot("sync")
        if (rebootAfter) {
            val rebootRes = RootShell.runRootLong("svc power reboot || setprop sys.powerctl reboot || reboot")
            if (!rebootRes.isSuccess) {
                return SwitchOutcome.Success(
                    SlotId.A, false,
                    "boot_a 已换成 Linux 内核，请手动重启进入 Ubuntu。\n（${rebootRes.combinedOutput}）",
                )
            }
        }

        val backupInfo = Formatters.formatBytes(bootBakSize)
        return SwitchOutcome.Success(
            SlotId.A, rebootAfter,
            if (rebootAfter) {
                "正在重启进入 Linux。\nAndroid boot_a 已备份 $ANDROID_BOOT_BACKUP（$backupInfo），" +
                    "请记得拷到 Linux 的 /bootstore/。"
            } else {
                "boot_a 已换成 Linux 内核，下次重启进入 Ubuntu。\n" +
                    "备份：$ANDROID_BOOT_BACKUP（$backupInfo），请记得拷到 /bootstore/。"
            },
        )
    }

    /**
     * 把用户通过文件选择器选中的 img 拷到 /sdcard/caihong/boot_linux.img。
     * 走 App cache + root cp：分区存储下 App 自己写不了 /sdcard/caihong，root 可以。
     */
    suspend fun importLinuxImage(uri: Uri): Result<Long> = withContext(Dispatchers.IO) {
        val cacheFile = File(appContext.cacheDir, "boot_linux_import.img")
        try {
            val input = appContext.contentResolver.openInputStream(uri)
                ?: return@withContext Result.failure(IllegalStateException("打不开选中的文件"))
            input.use { src -> cacheFile.outputStream().use { out -> src.copyTo(out, 1 shl 20) } }
            val localSize = cacheFile.length()
            if (localSize <= 0L) {
                cacheFile.delete()
                return@withContext Result.failure(IllegalStateException("选中文件为空"))
            }
            val res = RootShell.runRootLong(
                "mkdir -p " + IMAGE_DIR +
                    " && cp " + RootShell.quoteArg(cacheFile.absolutePath) + " " + LINUX_IMAGE +
                    " && sync && stat -c %s " + LINUX_IMAGE,
            )
            cacheFile.delete()
            val copied = res.stdout.trim().toLongOrNull() ?: 0L
            if (!res.isSuccess || copied <= 0L) {
                Result.failure(IllegalStateException("拷贝到 $LINUX_IMAGE 失败：" + res.combinedOutput))
            } else {
                Result.success(copied)
            }
        } catch (t: Throwable) {
            cacheFile.delete()
            Result.failure(t)
        }
    }

    suspend fun rebootNow(): ShellResult {
        RootShell.runRoot("sync")
        return RootShell.runRootLong("svc power reboot || setprop sys.powerctl reboot || reboot")
    }

    private suspend fun probeBootARole(): SlotRole {
        val cmd = buildString {
            append("B=").append(BOOT_A).append("; [ -e \"\$B\" ] || B=").append(BOOT_A_LEGACY).append("; ")
            append("dd if=\"\$B\" bs=8192 count=1 of=/data/local/tmp/.caihong_role 2>/dev/null; ")
            append("if grep -qa androidboot /data/local/tmp/.caihong_role; then echo Android; ")
            append("elif grep -qa 'ANDROID!' /data/local/tmp/.caihong_role; then echo Linux; ")
            append("else echo Unknown; fi; ")
            append("rm -f /data/local/tmp/.caihong_role")
        }
        val res = RootShell.runRoot(cmd)
        return when (res.stdout.trim()) {
            "Android" -> SlotRole.ANDROID
            "Linux" -> SlotRole.LINUX
            else -> SlotRole.UNKNOWN
        }
    }

    private suspend fun probeLinuxPartitionBytes(): Long? {
        val res = RootShell.runRoot(
            "blockdev --getsize64 /dev/block/bootdevice/by-name/linux 2>/dev/null || " +
                "blockdev --getsize64 /dev/block/by-name/linux 2>/dev/null",
        )
        return if (res.isSuccess) res.stdout.trim().lines().firstOrNull()?.toLongOrNull() else null
    }
}
