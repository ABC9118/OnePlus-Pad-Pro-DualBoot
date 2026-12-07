package com.caihong.switcher.data

import java.util.zip.CRC32

/**
 * kShimC 的 /boot/kshim/state.env 编解码。
 *
 * 格式来源：kShimC `boot/vendor/kshim/src/core/boot_state.c`
 * `kshim_ext_state_format_slot()` —— 4 KiB 一个槽，两个槽（共 8 KiB），
 * 内容是 key=value 文本 + `crc32=%08x`，不足用 '#' 补齐，最后一字节强制 '\n'。
 * CRC-32 算的是 `crc32=` 那一行之前的全部字节（标准 IEEE，与 zlib.crc32 一致）。
 *
 * 切换系统只需要改 `default_target`，seq 单调递增，写非活动槽。
 */
object KshimState {
    const val SLOT_BYTES = 4096
    const val SLOTS = 2
    const val FILE_BYTES = SLOT_BYTES * SLOTS
    private const val HEADER = "# KShimC State Block v1\n"
    private const val MAX_DELAY_S = 60

    const val TARGET_MANIFEST = 0
    const val TARGET_ANDROID = 1
    const val TARGET_LINUX = 2
    const val TARGET_LAST = 3

    const val LAST_NONE = 0
    const val LAST_ANDROID = 1
    const val LAST_LINUX = 2

    data class Values(
        val language: String = "en",
        val defaultTarget: Int = TARGET_MANIFEST,
        val lastTarget: Int = LAST_NONE,
        val bootDelayS: Int? = null,
        val lastLinuxSystem: String = "",
        val lastLinuxVersion: String = "",
        val wallpaper: String = "",
    )

    private fun targetName(t: Int) = when (t) {
        TARGET_ANDROID -> "android"
        TARGET_LINUX -> "linux"
        TARGET_LAST -> "last"
        else -> "manifest"
    }

    private fun lastName(t: Int) = when (t) {
        LAST_ANDROID -> "android"
        LAST_LINUX -> "linux"
        else -> "none"
    }

    private fun validId(s: String, cap: Int): Boolean {
        if (s.length >= cap) return false
        return s.all { (it.isLetterOrDigit() && it.code < 128) || it == '.' || it == '_' || it == '-' }
    }

    private fun validPath(s: String, cap: Int): Boolean {
        if (s.length >= cap) return false
        return s.all {
            (it.isLetterOrDigit() && it.code < 128) || it == '.' || it == '_' || it == '-' || it == '/'
        }
    }

    @Throws(IllegalArgumentException::class)
    fun formatSlot(v: Values, seq: Long): ByteArray {
        require(seq > 0L) { "seq 必须大于 0" }
        require(v.language == "zh" || v.language == "en") { "language 只能是 zh / en" }
        require(v.defaultTarget in TARGET_MANIFEST..TARGET_LAST) { "default_target 越界" }
        require(v.lastTarget in LAST_NONE..LAST_LINUX) { "last_target 越界" }
        require(v.bootDelayS == null || v.bootDelayS in 0..MAX_DELAY_S) { "boot_delay_s 必须在 0..60" }
        require(validId(v.lastLinuxSystem, 64)) { "last_linux_system 含非法字符或超长" }
        require(validId(v.lastLinuxVersion, 64)) { "last_linux_version 含非法字符或超长" }
        require(validPath(v.wallpaper, 128)) { "wallpaper 含非法字符或超长" }

        val delay = v.bootDelayS?.toString() ?: "auto"
        val body = buildString {
            append(HEADER)
            append("version=1\n")
            append("seq=").append(seq).append('\n')
            append("language=").append(v.language).append('\n')
            append("default_target=").append(targetName(v.defaultTarget)).append('\n')
            append("last_target=").append(lastName(v.lastTarget)).append('\n')
            append("boot_delay_s=").append(delay).append('\n')
            append("last_linux_system=").append(v.lastLinuxSystem).append('\n')
            append("last_linux_version=").append(v.lastLinuxVersion).append('\n')
            append("wallpaper=").append(v.wallpaper).append('\n')
        }.toByteArray(Charsets.US_ASCII)

        val crc = CRC32().apply { update(body) }.value
        val trailer = ("crc32=%08x\n".format(crc)).toByteArray(Charsets.US_ASCII)
        if (body.size + trailer.size >= SLOT_BYTES) {
            throw IllegalArgumentException("状态体过大")
        }

        val slot = ByteArray(SLOT_BYTES) { '#'.code.toByte() }
        body.copyInto(slot, 0)
        trailer.copyInto(slot, body.size)
        slot[SLOT_BYTES - 1] = '\n'.code.toByte()
        return slot
    }

    /** 拼出完整 8 KiB：先写非活动槽（新 seq），活动槽原样保留。 */
    fun buildFile(existing: ByteArray?, v: Values): ByteArray {
        val (maxSeq, active) = parseSeq(existing)
        val seq = maxSeq + 1
        val target = if (active == 0) 1 else 0
        val file = ByteArray(FILE_BYTES)
        if (existing != null && existing.size == FILE_BYTES) {
            existing.copyInto(file)
        } else {
            file.fill('#'.code.toByte())
            for (i in 0 until SLOTS) file[i * SLOT_BYTES + SLOT_BYTES - 1] = '\n'.code.toByte()
        }
        formatSlot(v, seq).copyInto(file, target * SLOT_BYTES)
        return file
    }

    /** 返回 (最大 seq, 活动槽下标)；无法解析时 (0, -1)。 */
    fun parseSeq(existing: ByteArray?): Pair<Long, Int> {
        if (existing == null || existing.size != FILE_BYTES) return 0L to -1
        var bestSeq = 0L
        var bestSlot = -1
        for (i in 0 until SLOTS) {
            val seq = parseSlotSeq(existing.copyOfRange(i * SLOT_BYTES, (i + 1) * SLOT_BYTES))
            if (seq != null && seq > bestSeq) {
                bestSeq = seq
                bestSlot = i
            }
        }
        return bestSeq to bestSlot
    }

    private fun parseSlotSeq(slot: ByteArray): Long? {
        val text = String(slot, Charsets.US_ASCII)
        val marker = text.lastIndexOf("crc32=")
        if (marker < 0) return null
        val body = slot.copyOfRange(0, marker)
        val crcLine = text.substring(marker).trim()
        val want = crcLine.removePrefix("crc32=").take(8).toLongOrNull(16) ?: return null
        val got = CRC32().apply { update(body) }.value
        if (got != want) return null
        return Regex("(?m)^seq=(\\d+)$").find(text)?.groupValues?.get(1)?.toLongOrNull()
    }
}
