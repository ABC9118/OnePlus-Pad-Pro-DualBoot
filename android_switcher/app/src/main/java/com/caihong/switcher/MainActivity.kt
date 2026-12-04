package com.caihong.switcher

import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.caihong.switcher.data.BootFlasher
import com.caihong.switcher.data.FlashOutcome
import com.caihong.switcher.data.FlashState
import com.caihong.switcher.data.Formatters
import com.caihong.switcher.ui.BootSwapScreen
import com.caihong.switcher.ui.theme.CaihongSwitcherTheme
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val flasher = BootFlasher(applicationContext)

        setContent {
            val systemDark = isSystemInDarkTheme()
            var darkOverride by remember { mutableStateOf<Boolean?>(null) }
            val isDark = darkOverride ?: systemDark

            DisposableEffect(isDark) {
                enableEdgeToEdge(
                    statusBarStyle = if (isDark) {
                        SystemBarStyle.dark(Color.TRANSPARENT)
                    } else {
                        SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
                    },
                    navigationBarStyle = if (isDark) {
                        SystemBarStyle.dark(Color.TRANSPARENT)
                    } else {
                        SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
                    },
                )
                onDispose {}
            }

            CaihongSwitcherTheme(darkTheme = isDark) {
                val scope = rememberCoroutineScope()
                val lifecycleOwner = LocalLifecycleOwner.current

                var state by remember { mutableStateOf(FlashState()) }
                var isBusy by remember { mutableStateOf(false) }
                var busyLabel by remember { mutableStateOf("处理中…") }
                var banner by remember { mutableStateOf<String?>(null) }
                var bannerIsError by remember { mutableStateOf(false) }

                suspend fun refresh() {
                    state = flasher.inspect()
                }

                // 只查询文件名，用来在界面上显示「已选择 xxx.img」；不再自动弹选择器。
                fun displayNameOf(uri: Uri): String? = runCatching {
                    contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0 && cursor.moveToFirst()) cursor.getString(idx) else null
                    }
                }.getOrNull()

                val pickImageLauncher = rememberLauncherForActivityResult(
                    contract = ActivityResultContracts.OpenDocument(),
                ) { uri ->
                    if (uri == null) return@rememberLauncherForActivityResult
                    scope.launch {
                        isBusy = true
                        busyLabel = "正在拷贝镜像…"
                        banner = null
                        val name = displayNameOf(uri)
                        val result = flasher.importImage(uri, name)
                        isBusy = false
                        busyLabel = "处理中…"
                        banner = if (result.isSuccess) {
                            val picked = result.getOrThrow()
                            "已选择 ${picked.name}（${Formatters.formatBytes(picked.bytes)}）。" +
                                "\n现在可以点「重启到 Linux」，确认后才会写入 boot_a。"
                        } else {
                            "选择失败：" + (result.exceptionOrNull()?.message ?: "未知错误")
                        }
                        bannerIsError = !result.isSuccess
                        refresh()
                    }
                }

                LaunchedEffect(Unit) { refresh() }

                DisposableEffect(lifecycleOwner) {
                    val observer = LifecycleEventObserver { _, event ->
                        if (event == Lifecycle.Event.ON_RESUME) {
                            scope.launch { refresh() }
                        }
                    }
                    lifecycleOwner.lifecycle.addObserver(observer)
                    onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
                }

                BootSwapScreen(
                    state = state,
                    isBusy = isBusy,
                    busyLabel = busyLabel,
                    banner = banner,
                    bannerIsError = bannerIsError,
                    onPickImage = {
                        banner = null
                        pickImageLauncher.launch(arrayOf("*/*"))
                    },
                    onFlashAndReboot = {
                        scope.launch {
                            isBusy = true
                            busyLabel = "正在备份并写入…"
                            banner = null
                            when (val outcome = flasher.flash()) {
                                is FlashOutcome.Ok -> {
                                    busyLabel = "正在重启…"
                                    banner = outcome.detail + "\n\n正在重启进入 Linux…"
                                    bannerIsError = false
                                    val reboot = flasher.rebootNow()
                                    if (!reboot.isSuccess) {
                                        isBusy = false
                                        busyLabel = "处理中…"
                                        banner = outcome.detail + "\n\n重启失败：" + reboot.combinedOutput
                                        bannerIsError = true
                                    }
                                }

                                is FlashOutcome.Failed -> {
                                    isBusy = false
                                    busyLabel = "处理中…"
                                    banner = outcome.reason
                                    bannerIsError = true
                                    refresh()
                                }
                            }
                        }
                    },
                    onRefresh = { scope.launch { refresh() } },
                    onDismissBanner = { banner = null },
                )
            }
        }
    }
}
//（注：内容由AI生成）
