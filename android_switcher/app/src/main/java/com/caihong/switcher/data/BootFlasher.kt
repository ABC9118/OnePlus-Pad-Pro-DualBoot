package com.caihong.switcher.data

import android.content.Context
import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/**
 * boot_a 里当前装的是谁。判定方式是内容比对，不看任何 flag：
 * 前 8 KB 与 /sdcard/caihong/boot_linux.img 相同 -> Linux；
 * 与 boot_android.img（备份）相同 -> Android；都对不上 -> 未识别。
 *
 * 上一版用「头 8 KB 里有没有 androidboot 字符串」，这个判据是错的：androidboot.*
 * 是 bootloader 传给内核的 cmdline，不写在 boot 镜像里，所以 Android 的 boot_a
 * 会被判成未识别（进而中止刷写），或者反过来误判成 Linux。
 */
enum class BootRole(val label: String) {
    ANDROID("Android"),
    LINUX("Linux"),
    UNKNOWN("未识别"),
}

/** 用户已选中的 Linux boot 镜像：原始文件名 + 大小。 */
data class SelectedImage(val name: String, val bytes: Long)

data class FlashState(
    val rootReady: Boolean = false,
    val rootDetail: String = "检查中…",
    val role: BootRole = BootRole.UNKNOWN,
    val image: SelectedImage? = null,
    val bootPartitionBytes: Long? = null,
    val hasAndroidBackup: Boolean = false,
    val lastError: String? = null,
) {
    /** 没选镜像时「重启到 Linux」按钮必须是灰的。 */
    val canFlash: Boolean
        get() = rootReady && (image?.bytes ?: 0L) > 0L
}

sealed interface FlashOutcome {
    data class Ok(val detail: String) : FlashOutcome
    data class Failed(val reason: String, val needsRoot: Boolean = false) : FlashOutcome
}

class BootFlasher(context: Context) {
    private val appContext = context.applicationContext

    companion object {
        const val IMAGE_DIR = "/sdcard/caihong"
        const val LINUX_IMAGE = "$IMAGE_DIR/boot_linux.img"
        const val LINUX_NAME = "$IMAGE_DIR/boot_linux.name"
        const val ANDROID_BOOT_BACKUP = "$IMAGE_DIR/boot_android.img"
        const val ANDROID_DTBO_BACKUP = "$IMAGE_DIR/dtbo_android.img"

        private const val BOOT_A = "/dev/block/by-name/boot_a"
        private const val BOOT_A_ALT = "/dev/block/bootdevice/by-name/boot_a"
        private const val DTBO_A = "/dev/block/by-name/dtbo_a"
        private const val DTBO_A_ALT = "/dev/block/bootdevice/by-name/dtbo_a"

        private const val PROBE_BYTES = 8192
    }

    suspend fun inspect(): FlashState {
        val idRes = RootShell.runRoot("id -u")
        if (!idRes.isSuccess || idRes.stdout.trim() != "0") {
            return FlashState(
                rootReady = false,
                rootDetail = "未获取 Root",
                lastError = idRes.stderr.trim().ifEmpty { "请在 Magisk / KernelSU 里给本应用 Root 权限" },
            )
        }

        val res = RootShell.runRoot(inspectScript())
        val map = res.stdout.lineSequence()
            .mapNotNull { line ->
                val idx = line.indexOf('=')
                if (idx <= 0) null else line.substring(0, idx) to line.substring(idx + 1).trim()
            }
            .toMap()

        val role = when (map["role"]) {
            "Android" -> BootRole.ANDROID
            "Linux" -> BootRole.LINUX
            else -> BootRole.UNKNOWN
        }
        val imgBytes = map["imgsize"]?.toLongOrNull()?.takeIf { it > 0L }
        val imgName = map["imgname"]?.takeIf { it.isNotBlank() } ?: "boot_linux.img"

        return FlashState(
            rootReady = true,
            rootDetail = "Root 已就绪",
            role = role,
            image = imgBytes?.let { SelectedImage(imgName, it) },
            bootPartitionBytes = map["part"]?.toLongOrNull()?.takeIf { it > 0L },
            hasAndroidBackup = (map["bak"]?.toLongOrNull() ?: 0L) > 0L,
        )
    }

    /**
     * 只做「把镜像放进 /sdcard/caihong」，不碰任何分区。
     * 选完镜像不等于切换系统，必须再点「重启到 Linux」并确认才会真正刷入。
     */
    suspend fun importImage(uri: Uri, displayName: String?): Result<SelectedImage> =
        withContext(Dispatchers.IO) {
            val cache = File(appContext.cacheDir, "boot_linux_import.img")
            try {
                val stream = appContext.contentResolver.openInputStream(uri)
                    ?: return@withContext Result.failure(IllegalStateException("打不开选中的文件"))
                stream.use { src -> cache.outputStream().use { out -> src.copyTo(out, 1 shl 20) } }

                val localSize = cache.length()
                if (localSize <= 0L) {
                    cache.delete()
                    return@withContext Result.failure(IllegalStateException("选中文件是空的"))
                }

                val safeName = (displayName ?: "boot_linux.img")
                    .substringAfterLast('/')
                    .ifBlank { "boot_linux.img" }

                val cmd = buildString {
                    append("mkdir -p ").append(IMAGE_DIR).append("; ")
                    append("cp ").append(RootShell.quoteArg(cache.absolutePath)).append(" ").append(LINUX_IMAGE).append("; ")
                    append("sync; ")
                    append("printf '%s' ").append(RootShell.quoteArg(safeName)).append(" > ").append(LINUX_NAME).append("; ")
                    append("stat -c %s ").append(LINUX_IMAGE)
                }
                val res = RootShell.runRootLong(cmd)
                cache.delete()
                val copied = res.stdout.trim().toLongOrNull() ?: 0L
                if (!res.isSuccess || copied <= 0L) {
                    Result.failure(IllegalStateException("拷贝到 $LINUX_IMAGE 失败：" + res.combinedOutput))
                } else {
                    Result.success(SelectedImage(safeName, copied))
                }
            } catch (t: Throwable) {
                cache.delete()
                Result.failure(t)
            }
        }

    /** 备份 -> 刷 boot_a -> 擦 dtbo_a -> 回读校验。不重启。 */
    suspend fun flash(): FlashOutcome {
        val idRes = RootShell.runRoot("id -u")
        if (!idRes.isSuccess || idRes.stdout.trim() != "0") {
            return FlashOutcome.Failed("需要 Root 权限才能刷入 boot_a", needsRoot = true)
        }

        val imgSize = RootShell.runRoot("stat -c %s $LINUX_IMAGE").stdout.trim().toLongOrNull() ?: 0L
        if (imgSize <= 0L) {
            return FlashOutcome.Failed("还没有选择 Linux boot 镜像，请先点「选择 Linux boot 镜像」")
        }

        val partSize = readPartitionBytes(BOOT_A, BOOT_A_ALT)
        if (partSize <= 0L) {
            return FlashOutcome.Failed("读不到 boot_a 分区大小，无法确认镜像放得下")
        }
        if (imgSize > partSize) {
            return FlashOutcome.Failed(
                "Linux 镜像 ${Formatters.formatBytes(imgSize)} 大于 boot_a 分区 " +
                    "${Formatters.formatBytes(partSize)}，刷不进去",
            )
        }

        if (detectRole() == BootRole.LINUX) {
            return FlashOutcome.Ok("boot_a 里已经是 Linux 内核，直接重启即可")
        }

        val backupRes = RootShell.runRootLong(backupScript())
        val bootBak = RootShell.runRoot("stat -c %s $ANDROID_BOOT_BACKUP").stdout.trim().toLongOrNull() ?: 0L
        val dtboBak = RootShell.runRoot("stat -c %s $ANDROID_DTBO_BACKUP").stdout.trim().toLongOrNull() ?: 0L
        if (!backupRes.isSuccess || bootBak <= 0L || dtboBak <= 0L) {
            return FlashOutcome.Failed(
                "备份 boot_a / dtbo_a 失败，未做任何修改。\n" + backupRes.combinedOutput,
            )
        }

        val writeRes = RootShell.runRootLong(writeScript(imgSize))
        if (!writeRes.isSuccess) {
            return FlashOutcome.Failed(
                "写 boot_a 失败，boot_a 可能已被部分覆盖。\n" +
                    "请进 fastboot 用 $ANDROID_BOOT_BACKUP 恢复 boot_a。\n" + writeRes.combinedOutput,
            )
        }
        if (detectRole() != BootRole.LINUX) {
            return FlashOutcome.Failed(
                "boot_a 写入后回读与镜像不一致。\n" +
                    "请进 fastboot 用 $ANDROID_BOOT_BACKUP 恢复 boot_a。",
            )
        }

        val dtboRes = RootShell.runRootLong(wipeDtboScript())
        RootShell.runRoot("sync")

        val note = if (dtboRes.isSuccess) "" else "\n（dtbo_a 擦除未确认成功：${dtboRes.combinedOutput}）"
        return FlashOutcome.Ok(
            "boot_a 已写入 Linux 内核（${Formatters.formatBytes(imgSize)}），dtbo_a 已清零。" +
                "\nAndroid 备份：$ANDROID_BOOT_BACKUP（${Formatters.formatBytes(bootBak)}）、" +
                "$ANDROID_DTBO_BACKUP（${Formatters.formatBytes(dtboBak)}），记得拷到 Linux 的 /bootstore/。" + note,
        )
    }

    suspend fun rebootNow(): ShellResult {
        RootShell.runRoot("sync")
        return RootShell.runRootLong("svc power reboot || setprop sys.powerctl reboot || reboot")
    }

    private suspend fun detectRole(): BootRole {
        val res = RootShell.runRoot(probeScript())
        return when (res.stdout.trim()) {
            "Android" -> BootRole.ANDROID
            "Linux" -> BootRole.LINUX
            else -> BootRole.UNKNOWN
        }
    }

    private suspend fun readPartitionBytes(primary: String, alt: String): Long {
        val res = RootShell.runRoot(
            "blockdev --getsize64 $primary 2>/dev/null || blockdev --getsize64 $alt 2>/dev/null",
        )
        return res.stdout.trim().lineSequence().firstOrNull()?.toLongOrNull() ?: 0L
    }

    private fun inspectScript(): String = buildString {
        append("B=").append(BOOT_A).append("; [ -e \"\$B\" ] || B=").append(BOOT_A_ALT).append("; ")
        append("echo part=\$(blockdev --getsize64 \"\$B\" 2>/dev/null); ")
        append("dd if=\"\$B\" bs=").append(PROBE_BYTES).append(" count=1 of=/data/local/tmp/.ch_a 2>/dev/null; ")
        append("if [ -s ").append(LINUX_IMAGE).append(" ]; then ")
        append("dd if=").append(LINUX_IMAGE).append(" bs=").append(PROBE_BYTES)
        append(" count=1 of=/data/local/tmp/.ch_l 2>/dev/null; ")
        append("cmp -s /data/local/tmp/.ch_a /data/local/tmp/.ch_l && echo role=Linux; ")
        append("fi; ")
        append("if [ -s ").append(ANDROID_BOOT_BACKUP).append(" ]; then ")
        append("dd if=").append(ANDROID_BOOT_BACKUP).append(" bs=").append(PROBE_BYTES)
        append(" count=1 of=/data/local/tmp/.ch_b 2>/dev/null; ")
        append("cmp -s /data/local/tmp/.ch_a /data/local/tmp/.ch_b && echo role=Android; ")
        append("fi; ")
        append("grep -qa androidboot /data/local/tmp/.ch_a && echo role=Android; ")
        append("echo imgsize=\$(stat -c %s ").append(LINUX_IMAGE).append(" 2>/dev/null); ")
        append("echo imgname=\$(cat ").append(LINUX_NAME).append(" 2>/dev/null); ")
        append("echo bak=\$(stat -c %s ").append(ANDROID_BOOT_BACKUP).append(" 2>/dev/null); ")
        append("echo dtbobak=\$(stat -c %s ").append(ANDROID_DTBO_BACKUP).append(" 2>/dev/null); ")
        append("rm -f /data/local/tmp/.ch_a /data/local/tmp/.ch_l /data/local/tmp/.ch_b")
    }

    private fun probeScript(): String = buildString {
        append("B=").append(BOOT_A).append("; [ -e \"\$B\" ] || B=").append(BOOT_A_ALT).append("; ")
        append("dd if=\"\$B\" bs=").append(PROBE_BYTES).append(" count=1 of=/data/local/tmp/.ch_p 2>/dev/null; ")
        append("R=Unknown; ")
        append("if [ -s ").append(LINUX_IMAGE).append(" ]; then ")
        append("dd if=").append(LINUX_IMAGE).append(" bs=").append(PROBE_BYTES)
        append(" count=1 of=/data/local/tmp/.ch_pl 2>/dev/null; ")
        append("cmp -s /data/local/tmp/.ch_p /data/local/tmp/.ch_pl && R=Linux; ")
        append("fi; ")
        append("if [ \"\$R\" = Unknown ] && [ -s ").append(ANDROID_BOOT_BACKUP).append(" ]; then ")
        append("dd if=").append(ANDROID_BOOT_BACKUP).append(" bs=").append(PROBE_BYTES)
        append(" count=1 of=/data/local/tmp/.ch_pb 2>/dev/null; ")
        append("cmp -s /data/local/tmp/.ch_p /data/local/tmp/.ch_pb && R=Android; ")
        append("fi; ")
        append("if [ \"\$R\" = Unknown ] && grep -qa androidboot /data/local/tmp/.ch_p; then R=Android; fi; ")
        append("echo \$R; ")
        append("rm -f /data/local/tmp/.ch_p /data/local/tmp/.ch_pl /data/local/tmp/.ch_pb")
    }

    private fun backupScript(): String = buildString {
        append("mkdir -p ").append(IMAGE_DIR).append("; ")
        append("B=").append(BOOT_A).append("; [ -e \"\$B\" ] || B=").append(BOOT_A_ALT).append("; ")
        append("D=").append(DTBO_A).append("; [ -e \"\$D\" ] || D=").append(DTBO_A_ALT).append("; ")
        append("[ -s ").append(ANDROID_BOOT_BACKUP).append(" ] || ")
        append("dd if=\"\$B\" of=").append(ANDROID_BOOT_BACKUP).append(" bs=1M conv=fsync; ")
        append("[ -s ").append(ANDROID_DTBO_BACKUP).append(" ] || ")
        append("dd if=\"\$D\" of=").append(ANDROID_DTBO_BACKUP).append(" bs=1M conv=fsync")
    }

    private fun writeScript(imgSize: Long): String = buildString {
        append("B=").append(BOOT_A).append("; [ -e \"\$B\" ] || B=").append(BOOT_A_ALT).append("; ")
        append("dd if=").append(LINUX_IMAGE).append(" of=\"\$B\" bs=1M conv=fsync || exit 1; ")
        append("sync; ")
        append("cmp -n ").append(imgSize).append(" \"\$B\" ").append(LINUX_IMAGE)
    }

    private fun wipeDtboScript(): String = buildString {
        append("D=").append(DTBO_A).append("; [ -e \"\$D\" ] || D=").append(DTBO_A_ALT).append("; ")
        append("S=\$(blockdev --getsize64 \"\$D\" 2>/dev/null); ")
        append("[ -n \"\$S\" ] || exit 1; ")
        append("dd if=/dev/zero of=\"\$D\" bs=1M count=\$((S / 1048576)) conv=fsync; ")
        append("R=\$((S % 1048576)); ")
        append("if [ \"\$R\" -gt 0 ]; then ")
        append("dd if=/dev/zero of=\"\$D\" bs=1 count=\$R seek=\$((S / 1048576)) conv=notrunc,fsync; ")
        append("fi; ")
        append("Z=\$(dd if=\"\$D\" bs=4096 count=1 2>/dev/null | tr -d '\\000' | wc -c); ")
        append("[ \"\$Z\" = 0 ] || exit 1; ")
        append("echo dtbo_zeroed")
    }
}
//（注：内容由AI生成）
