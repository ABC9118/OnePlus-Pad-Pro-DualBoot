package com.caihong.switcher.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.caihong.switcher.data.BootRole
import com.caihong.switcher.data.FlashState
import com.caihong.switcher.data.Formatters
import com.caihong.switcher.ui.theme.LocalAppPalette

/**
 * 切换页：只有两个动作。
 *   1) 选择 Linux boot 镜像（随时可以重选，不碰分区）
 *   2) 重启到 Linux（没选镜像时灰掉；点了先弹确认，确认后才刷入）
 * 打开 App 不再自动弹文件选择器。
 */
@Composable
fun BootSwapScreen(
    state: FlashState,
    isBusy: Boolean,
    busyLabel: String,
    banner: String?,
    bannerIsError: Boolean,
    onPickImage: () -> Unit,
    onFlashAndReboot: () -> Unit,
    onRefresh: () -> Unit,
    onDismissBanner: () -> Unit,
) {
    val palette = LocalAppPalette.current
    var showConfirm by remember { mutableStateOf(false) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(palette.background)
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 28.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text("caihong 双系统", color = palette.textPrimary, fontSize = 26.sp, fontWeight = FontWeight.Bold)
        Text(
            "boot 槽互换 · 只动 A 槽（boot_a / dtbo_a）",
            color = palette.textSecondary,
            fontSize = 13.sp,
        )

        Surface(
            color = palette.card,
            shape = RoundedCornerShape(24.dp),
            border = BorderStroke(1.dp, palette.border),
            modifier = Modifier.fillMaxWidth(),
        ) {
            Column(
                modifier = Modifier.padding(20.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                StatusRow(
                    label = "Root",
                    value = state.rootDetail,
                    valueColor = if (state.rootReady) palette.androidAccent else palette.errorAccent,
                )
                StatusRow(
                    label = "当前 boot_a",
                    value = state.role.label,
                    valueColor = when (state.role) {
                        BootRole.LINUX -> palette.linuxAccent
                        BootRole.ANDROID -> palette.androidAccent
                        BootRole.UNKNOWN -> palette.amberAccent
                    },
                )
                StatusRow(
                    label = "Linux 镜像",
                    value = state.image?.let { "${it.name}（${Formatters.formatBytes(it.bytes)}）" } ?: "未选择",
                    valueColor = if (state.image != null) palette.textPrimary else palette.textMuted,
                )
                StatusRow(
                    label = "boot_a 容量",
                    value = Formatters.formatBytes(state.bootPartitionBytes),
                    valueColor = palette.textSecondary,
                )
                StatusRow(
                    label = "Android 备份",
                    value = if (state.hasAndroidBackup) "已备份" else "尚未备份（首次切换时自动生成）",
                    valueColor = if (state.hasAndroidBackup) palette.textPrimary else palette.textMuted,
                )

                state.lastError?.let {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(palette.amberAccent.copy(alpha = 0.12f), RoundedCornerShape(12.dp))
                            .padding(12.dp),
                    ) {
                        Text(it, color = palette.amberAccent, fontSize = 12.sp)
                    }
                }
            }
        }

        if (banner != null) {
            Surface(
                color = if (bannerIsError) {
                    palette.errorAccent.copy(alpha = 0.12f)
                } else {
                    palette.androidAccent.copy(alpha = 0.12f)
                },
                shape = RoundedCornerShape(18.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        banner,
                        color = if (bannerIsError) palette.errorAccent else palette.androidAccent,
                        fontSize = 13.sp,
                    )
                    TextButton(onClick = onDismissBanner) {
                        Text("知道了", fontSize = 12.sp, color = palette.textSecondary)
                    }
                }
            }
        }

        OutlinedButton(
            onClick = onPickImage,
            enabled = !isBusy,
            shape = RoundedCornerShape(16.dp),
            border = BorderStroke(1.dp, palette.border),
            modifier = Modifier
                .fillMaxWidth()
                .height(52.dp),
        ) {
            Text(
                if (state.image == null) "选择 Linux boot 镜像" else "重新选择 Linux boot 镜像",
                color = palette.textPrimary,
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
            )
        }

        Button(
            onClick = { showConfirm = true },
            enabled = state.canFlash && !isBusy,
            shape = RoundedCornerShape(16.dp),
            colors = ButtonDefaults.buttonColors(
                containerColor = palette.linuxAccent,
                contentColor = Color.White,
                disabledContainerColor = palette.cardMuted,
                disabledContentColor = palette.textMuted,
            ),
            modifier = Modifier
                .fillMaxWidth()
                .height(56.dp),
        ) {
            Text(
                when {
                    isBusy -> busyLabel
                    !state.rootReady -> "重启到 Linux（需要 Root）"
                    state.image == null -> "重启到 Linux（先选镜像）"
                    else -> "重启到 Linux"
                },
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold,
            )
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = if (state.role == BootRole.LINUX) {
                    "boot_a 已是 Linux，重启即可进入 Ubuntu"
                } else {
                    "选镜像只做拷贝；点上面按钮并确认后才会写入 boot_a"
                },
                color = palette.textMuted,
                fontSize = 12.sp,
                modifier = Modifier.width(240.dp),
            )
            TextButton(onClick = onRefresh, enabled = !isBusy) {
                Text("刷新状态", fontSize = 12.sp, color = palette.textSecondary)
            }
        }

        Spacer(Modifier.height(8.dp))
        Text(
            "刷入顺序：备份 boot_a / dtbo_a → dd 写 boot_a → dtbo_a 整块清零 → 回读校验 → 重启。\n" +
                "任一环节失败都会中止并保留原分区内容，不会把设备写死。",
            color = palette.textMuted,
            fontSize = 11.sp,
        )
    }

    if (showConfirm) {
        AlertDialog(
            onDismissRequest = { showConfirm = false },
            title = { Text("确认切换到 Linux？") },
            text = {
                Text(
                    "将把「${state.image?.name ?: "已选镜像"}」写入 boot_a，" +
                        "并清空 dtbo_a。\n\n" +
                        "写入前会自动备份当前 Android 的 boot_a 与 dtbo_a 到 /sdcard/caihong/。" +
                        "刷完会立即重启。",
                    fontSize = 13.sp,
                )
            },
            confirmButton = {
                Button(
                    onClick = {
                        showConfirm = false
                        onFlashAndReboot()
                    },
                    colors = ButtonDefaults.buttonColors(
                        containerColor = palette.linuxAccent,
                        contentColor = Color.White,
                    ),
                ) {
                    Text("确认并重启", fontSize = 13.sp)
                }
            },
            dismissButton = {
                TextButton(onClick = { showConfirm = false }) {
                    Text("取消", fontSize = 13.sp)
                }
            },
        )
    }
}

@Composable
private fun StatusRow(label: String, value: String, valueColor: Color) {
    val palette = LocalAppPalette.current
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.Top,
    ) {
        Text(label, color = palette.textSecondary, fontSize = 13.sp)
        Spacer(Modifier.width(12.dp))
        Text(
            value,
            color = valueColor,
            fontSize = 13.sp,
            fontWeight = FontWeight.Medium,
            modifier = Modifier.weight(1f, fill = false),
        )
    }
}
//（注：内容由AI生成）
