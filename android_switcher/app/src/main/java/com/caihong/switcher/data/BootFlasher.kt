package com.caihong.switcher.data

import android.content.Context
import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/**
 * 切换实现（v2：kShimC 外置启动）。
 *
 * 与 v1 的根本区别：**不再写 boot_a、不再清零 dtbo_a**。
 * 现在的做法是把 kShimC 的 `/boot/kshim/state.env` 里的 `default_target` 改成
 * 目标系统然后重启，由开机菜单把控制权交给谁。原因见 docs/WHY-NO-SLOT.md。
 *
 * boot_a / dtbo_a 的备份仍然保留，但只作为救援副本，不参与切换流程。
 */
enum class BootRole(val label: String) {
    ANDROID("Android"),
    LINUX("Linux"),
    UNKNOWN("未识别"),
}

/** 用户已选中的 Linux boot 镜像：v2 下只用于展示，不参与切换。 */
data class SelectedImage(val name: String, val bytes: Long)

data class FlashState(
    val rootReady: Boolean = false,
    val rootDetail: String = "检查中…",
    val role: BootRole = BootRole.UNKNOWN,
    val image: SelectedImage? = null,
    val bootPartitionBytes: Long? = null,
    val hasAndroidBackup: Boolean = false,
    val lastError: String? = null,
    /** ARMADA_BOOT 存在且 state.env 可读，才允许切换。 */
    val kShimReady: Boolean = false,
) {
    /** 没做 P2 分区（找不到 ARMADA_BOOT）时按钮必须是灰的。 */
    val canFlash: Boolean
        get() = rootReady && kShimReady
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

        private const val PART = "/dev/block/by-name/ARMADA_BOOT"
        private const val PART_ALT = "/dev/block/bootdevice/by-name/ARMADA_BOOT"
        private const val BOOT_A = "/dev/block/by-name/boot_a"
        private const val BOOT_A_ALT = "/dev/block/bootdevice/by-name/boot_a"
        private const val DTBO_A = "/dev/block/by-name/dtbo_a"
        private const val DTBO_A_ALT = "/dev/block/bootdevice/by-name/dtbo_a"

        private const val MOUNT_DIR = "/data/local/tmp/caihong_boot"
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

        val probe = File(appContext.cacheDir, "state_probe.env")
        val res = RootShell.runRootLong(inspectScript(probe.absolutePath))
        val map = res.stdout.lineSequence()
            .mapNotNull { line ->
                val idx = line.indexOf('=')
                if (idx <= 0) null else line.substring(0, idx) to line.substring(idx + 1).trim()
            }
            .toMap()

        val partBytes = map["part"]?.toLongOrNull()?.takeIf { it > 0L }
        val stateBytes = map["state"]?.toLongOrNull() ?: 0L
        val kShimReady = partBytes != null && stateBytes == KshimState.FILE_BYTES.toLong()

        val role = if (kShimReady) {
            when (parseDefaultTarget(probe)) {
                KshimState.TARGET_LINUX -> BootRole.LINUX
                KshimState.TARGET_ANDROID -> BootRole.ANDROID
                else -> BootRole.UNKNOWN
            }
        } else {
            BootRole.UNKNOWN
        }
        probe.delete()

        val imgBytes = map["imgsize"]?.toLongOrNull()?.takeIf { it > 0L }
        val imgName = map["imgname"]?.takeIf { it.isNotBlank() } ?: "boot_linux.img"

        return FlashState(
            rootReady = true,
            rootDetail = when {
                partBytes == null -> "未发现 ARMADA_BOOT 分区（P2 分区还没做）"
                !kShimReady -> "ARMADA_BOOT 存在，但 kshim/state.env 还没建（先刷 05 产线的镜像）"
                else -> "kShimC 就绪（ARMADA_BOOT ${Formatters.formatBytes(partBytes)}）"
            },
            role = role,
            image = imgBytes?.let { SelectedImage(imgName, it) },
            bootPartitionBytes = partBytes,
            hasAndroidBackup = (map["bak"]?.toLongOrNull() ?: 0L) > 0L,
            kShimReady = kShimReady,
        )
    }

    private fun parseDefaultTarget(file: File): Int {
        if (!file.exists() || file.length() != KshimState.FILE_BYTES.toLong()) return KshimState.TARGET_MANIFEST
        val bytes = file.readBytes()
        val parsed = KshimState.parseSeq(bytes)
        val from = if (parsed.second == 1) KshimState.SLOT_BYTES else 0
        val text = String(bytes, from, KshimState.SLOT_BYTES, Charsets.US_ASCII)
        return when (Regex("(?m)^default_target=(\\w+)$").find(text)?.groupValues?.get(1)) {
            "linux" -> KshimState.TARGET_LINUX
            "android" -> KshimState.TARGET_ANDROID
            "last" -> KshimState.TARGET_LAST
            else -> KshimState.TARGET_MANIFEST
        }
    }

    /**
     * v2 里“选择镜像”只是把文件放进 /sdcard/caihong 备着，不参与切换。
     * 真正的切换由 [switchTo] 完成。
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

    /** 兼容旧调用点：等价于「默认项设为 Linux」。 */
    suspend fun flash(): FlashOutcome = switchTo(KshimState.TARGET_LINUX)

    /** 把 state.env 的 default_target 改成 [target]，不碰 boot_a / dtbo_a。 */
    suspend fun switchTo(target: Int): FlashOutcome {
        val idRes = RootShell.runRoot("id -u")
        if (!idRes.isSuccess || idRes.stdout.trim() != "0") {
            return FlashOutcome.Failed("需要 Root 权限才能写 ARMADA_BOOT", needsRoot = true)
        }

        val probe = File(appContext.cacheDir, "state_probe.env")
        RootShell.runRootLong(inspectScript(probe.absolutePath))
        val existing = if (probe.exists() && probe.length() == KshimState.FILE_BYTES.toLong()) {
            probe.readBytes()
        } else {
            null
        }

        val values = KshimState.Values(
            language = if (existing != null) languageOf(existing) else "zh",
            defaultTarget = target,
            lastTarget = KshimState.LAST_NONE,
            lastLinuxSystem = "caihong",
            lastLinuxVersion = "kernel-v1",
        )
        val payload = File(appContext.cacheDir, "state_new.env")
        payload.writeBytes(KshimState.buildFile(existing, values))
        if (payload.length() != KshimState.FILE_BYTES.toLong()) {
            return FlashOutcome.Failed("生成的 state.env 不是 8192 字节，已中止")
        }

        val res = RootShell.runRootLong(writeScript(payload.absolutePath))
        val ok = res.isSuccess && res.stdout.contains("kshim_state_written")
        payload.delete()
        probe.delete()
        if (!ok) {
            return FlashOutcome.Failed(
                "写入 ARMADA_BOOT 失败，未切换系统。\n" + res.combinedOutput.trim(),
            )
        }

        val name = if (target == KshimState.TARGET_ANDROID) "Android" else "Linux"
        return FlashOutcome.Ok(
            "默认启动项已设为 $name（写 kshim/state.env，未改 boot_a、未动 dtbo_a）。" +
                "\n重启后由开机菜单按默认项启动；菜单里仍可手动改选。",
        )
    }

    private fun languageOf(bytes: ByteArray): String {
        val text = String(bytes, Charsets.US_ASCII)
        return if (text.contains("language=zh")) "zh" else "en"
    }

    suspend fun rebootNow(): ShellResult {
        RootShell.runRoot("sync")
        return RootShell.runRootLong("svc power reboot || setprop sys.powerctl reboot || reboot")
    }

    private fun inspectScript(probePath: String): String = buildString {
        append("P=").append(PART).append("; [ -e \"\$P\" ] || P=").append(PART_ALT).append("; ")
        append("M=").append(MOUNT_DIR).append("; ")
        append("echo part=\$(blockdev --getsize64 \"\$P\" 2>/dev/null); ")
        append("rm -f ").append(probePath).append("; ")
        append("mkdir -p \"\$M\"; ")
        append("grep -q \" \$M \" /proc/mounts || mount -t ext4 -o ro \"\$P\" \"\$M\" 2>/dev/null; ")
        append("if [ -f \"\$M/kshim/state.env\" ]; then ")
        append("cp \"\$M/kshim/state.env\" ").append(probePath).append(" 2>/dev/null; ")
        append("echo state=\$(stat -c %s \"\$M/kshim/state.env\" 2>/dev/null); fi; ")
        append("grep -q \" \$M \" /proc/mounts && umount \"\$M\" 2>/dev/null; ")
        append("echo imgsize=\$(stat -c %s ").append(LINUX_IMAGE).append(" 2>/dev/null); ")
        append("echo imgname=\$(cat ").append(LINUX_NAME).append(" 2>/dev/null); ")
        append("echo bak=\$(stat -c %s ").append(ANDROID_BOOT_BACKUP).append(" 2>/dev/null)")
    }

    /** 第一次切换前留一份 boot_a / dtbo_a 救援副本，只补缺不覆盖。 */
    private fun rescueBackupScript(): String = buildString {
        append("mkdir -p ").append(IMAGE_DIR).append("; ")
        append("B=").append(BOOT_A).append("; [ -e \"\$B\" ] || B=").append(BOOT_A_ALT).append("; ")
        append("D=").append(DTBO_A).append("; [ -e \"\$D\" ] || D=").append(DTBO_A_ALT).append("; ")
        append("[ -s ").append(ANDROID_BOOT_BACKUP).append(" ] || ")
        append("dd if=\"\$B\" of=").append(ANDROID_BOOT_BACKUP).append(" bs=1M conv=fsync 2>/dev/null; ")
        append("[ -s ").append(ANDROID_DTBO_BACKUP).append(" ] || ")
        append("dd if=\"\$D\" of=").append(ANDROID_DTBO_BACKUP).append(" bs=1M conv=fsync 2>/dev/null; ")
        append("true")
    }

    private fun writeScript(payloadPath: String): String = buildString {
        append(rescueBackupScript()).append("; ")
        append("P=").append(PART).append("; [ -e \"\$P\" ] || P=").append(PART_ALT).append("; ")
        append("M=").append(MOUNT_DIR).append("; ")
        append("mkdir -p \"\$M\"; ")
        append("grep -q \" \$M \" /proc/mounts && umount \"\$M\" 2>/dev/null; ")
        append("mount -t ext4 -o rw \"\$P\" \"\$M\" || exit 21; ")
        append("mkdir -p \"\$M/kshim\" || exit 22; ")
        append("cp ").append(RootShell.quoteArg(payloadPath)).append(" \"\$M/kshim/state.env\" || exit 23; ")
        append("sync; ")
        append("cmp -s ").append(RootShell.quoteArg(payloadPath)).append(" \"\$M/kshim/state.env\" || { umount \"\$M\"; exit 24; }; ")
        append("umount \"\$M\" || exit 25; ")
        append("echo kshim_state_written")
    }
}
//（注：内容由AI生成）
