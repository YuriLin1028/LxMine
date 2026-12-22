package com.lxlia.player

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.ViewGroup
import android.webkit.WebView
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.getValue
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.lifecycleScope
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import com.lxlia.player.lx.LxHost
import com.lxlia.player.audio.PlaybackService
import com.lxlia.player.audio.PlaybackController
import com.lxlia.player.ui.AppScreen
import com.lxlia.player.ui.AppViewModelProvider
import com.lxlia.player.ui.handleDeepLink
import com.lxlia.player.ui.handleSharedText
import com.lxlia.player.ui.importFile
import com.lxlia.player.ui.onBackground
import com.lxlia.player.ui.onForeground
import com.lxlia.player.ui.onHostReady
import com.lxlia.player.ui.onOverlayPermissionReturn
import com.lxlia.player.ui.AppViewModel
import com.lxlia.player.ui.HANDOFF_OPEN
import com.lxlia.player.ui.openHandoffNotice
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.launch

/**
 * 单 Activity：可见界面全部 Compose；隐藏的 LX 运行时 WebView 挂在窗口里跑自定义音源。
 * 对应鸿蒙 Index 页里的 Web({ src: $rawfile('lx-runtime/index.html') }) 与舞台 Web。
 */
class MainActivity : ComponentActivity() {
    private val viewModel: AppViewModel by viewModels { AppViewModelProvider(LxMineApp.instance) }
    private var hostView: WebView? = null
    private var hostGeneration by mutableIntStateOf(0)
    private var mediaControllerFuture: ListenableFuture<MediaController>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        volumeControlStream = android.media.AudioManager.STREAM_MUSIC
        com.lxlia.player.data.AppUpdater.attachActivity(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // 直接衔接应用内启动动画或首页，避免系统图标再播放一次。
            splashScreen.setOnExitAnimationListener { it.remove() }
        }
        enableEdgeToEdge()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) window.isNavigationBarContrastEnforced = false
        @Suppress("DEPRECATION")
        if (Build.VERSION.SDK_INT < 35) window.navigationBarColor = android.graphics.Color.TRANSPARENT
        WindowCompat.setDecorFitsSystemWindows(window, false)
        WindowInsetsControllerCompat(window, window.decorView).apply {
            isAppearanceLightStatusBars = false
            isAppearanceLightNavigationBars = false
        }
        applyHighRefreshRate()
        applyOrientation(detail = false)
        requestNotificationPermission()
        handleIntent(intent)

        setContent {
            LaunchedEffect(viewModel.intro, viewModel.foreground) {
                if (viewModel.foreground) applyHighRefreshRate()
            }
            LaunchedEffect(viewModel.showPlayer, viewModel.styleName, viewModel.playing, viewModel.foreground, viewModel.commentsOpen, viewModel.dynamicStageFailed) {
                val active = viewModel.showPlayer && viewModel.foreground && !viewModel.commentsOpen &&
                    viewModel.playing && viewModel.styleName != "off" && !viewModel.dynamicStageFailed
                PlaybackController.setSpectrumEnabled(active)
                if (viewModel.foreground) applyHighRefreshRate()
            }
            AppScreen(
                viewModel = viewModel,
                lxRuntime = { modifier ->
                  key(hostGeneration) {
                    AndroidView(
                        modifier = modifier,
                        factory = { context ->
                            WebView(context).apply {
                                layoutParams = ViewGroup.LayoutParams(1, 1)
                                setBackgroundColor(0x00000000)
                                alpha = 0f
                                settings.javaScriptEnabled = true
                                settings.domStorageEnabled = true
                                settings.allowFileAccess = true
                                settings.allowFileAccessFromFileURLs = true
                                settings.allowUniversalAccessFromFileURLs = true
                                settings.cacheMode = android.webkit.WebSettings.LOAD_NO_CACHE
                                settings.mediaPlaybackRequiresUserGesture = false
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                                    WebView.setWebContentsDebuggingEnabled(BuildConfig.DEBUG)
                                }
                                addJavascriptInterface(LxMineApp.instance.host.bridge, "LxNativeBridge")
                                webViewClient = object : android.webkit.WebViewClient() {
                                    override fun onRenderProcessGone(view: WebView?, detail: android.webkit.RenderProcessGoneDetail?): Boolean {
                                        LxMineApp.instance.host.onRendererGone()
                                        viewModel.hostReady = false
                                        hostView = null
                                        hostGeneration++
                                        return true
                                    }
                                    override fun onPageFinished(view: WebView?, url: String?) {
                                        super.onPageFinished(view, url)
                                        LxMineApp.instance.host.onPageReady()
                                        viewModel.hostReady = true
                                        viewModel.onHostReady()
                                    }
                                }
                                LxMineApp.instance.host.attach(this)
                                hostView = this
                            }
                        },
                        onRelease = { view ->
                            runCatching {
                                if (hostView === view) hostView = null
                                (view.parent as? ViewGroup)?.removeView(view)
                                view.stopLoading()
                                view.removeJavascriptInterface("LxNativeBridge")
                                view.destroy()
                            }
                        },
                    )
                  }
                },
                onShowPlayerChanged = { visible -> applyOrientation(visible) },
            )
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // 小窗/折叠屏/旋转都由 Compose 的 BoxWithConstraints 处理，这里只需要同步方向策略。
        applyOrientation(viewModel.showPlayer)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    override fun onStart() {
        super.onStart()
        connectMediaSession()
    }

    override fun onStop() {
        disconnectMediaSession()
        super.onStop()
    }

    private fun connectMediaSession() {
        // 先以 started Service 形态拉起 PlaybackService，避免 Activity.onStop 解绑 MediaController 时顺带销毁后台播放服务与系统播控/灵动岛。
        runCatching { startService(Intent(this, PlaybackService::class.java)) }
        if (mediaControllerFuture != null) return
        runCatching {
            val token = SessionToken(this, ComponentName(this, PlaybackService::class.java))
            mediaControllerFuture = MediaController.Builder(this, token).buildAsync()
        }
    }

    private fun disconnectMediaSession() {
        mediaControllerFuture?.let { future ->
            runCatching { MediaController.releaseFuture(future) }
        }
        mediaControllerFuture = null
    }

    override fun onResume() {
        super.onResume()
        com.lxlia.player.data.AppUpdater.attachActivity(this)
        applyHighRefreshRate()
        // 绑定标准 Media3 MediaSessionService，确保系统播控与厂商灵动岛持续激活。
        connectMediaSession()
        viewModel.onForeground()
        PlaybackController.foregroundActive = true
        viewModel.onOverlayPermissionReturn()
        if (viewModel.updateNeedsInstallPermission && viewModel.updateDownloadedApk != null &&
            com.lxlia.player.data.AppUpdater.canInstallPackages(this)
        ) {
            viewModel.triggerDownloadedApkInstall()
        }
    }

    override fun onPause() {
        super.onPause()
        PlaybackController.foregroundActive = false
        PlaybackController.setSpectrumEnabled(false)
        viewModel.onBackground()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        val moderate = level == android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_MODERATE ||
            level == android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW ||
            level == android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL ||
            level >= android.content.ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN
        if (moderate) {
            runCatching { coil.Coil.imageLoader(this).memoryCache?.clear() }
            runCatching { LxMineApp.instance.server.clearCaches() }
        }
        val critical = level == android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL ||
            level >= android.content.ComponentCallbacks2.TRIM_MEMORY_COMPLETE
        val pressure = level == android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW ||
            critical ||
            level >= android.content.ComponentCallbacks2.TRIM_MEMORY_BACKGROUND
        if (pressure && (!viewModel.foreground || !viewModel.showPlayer)) {
            viewModel.stageMounted = false
            viewModel.mineStageMounted = false
            viewModel.foliaStageMounted = false
            viewModel.plainStageMounted = false
            viewModel.mineStageReady = false
            viewModel.foliaStageReady = false
            viewModel.dynamicStageReady = false
        } else if (critical && viewModel.showPlayer) {
            // 前台播放页遭遇系统临界内存告警时，优先释放非活跃 WebGL 槽位；低配机自动平滑降级到轻量纯歌词防止被 LMKD 强杀。
            val eff = viewModel.effectiveStyleName()
            if (LxMineApp.instance.isLowMemoryDevice && eff != "off") {
                viewModel.mineStageMounted = false
                viewModel.foliaStageMounted = false
                viewModel.mineStageReady = false
                viewModel.foliaStageReady = false
                viewModel.dynamicStageReady = false
                viewModel.dynamicStageFailed = true
                viewModel.plainStageMounted = true
            } else if (eff.startsWith("folia-")) {
                viewModel.mineStageMounted = false
                viewModel.mineStageReady = false
            } else {
                viewModel.foliaStageMounted = false
                viewModel.foliaStageReady = false
            }
        }
    }

    override fun onLowMemory() {
        super.onLowMemory()
        onTrimMemory(android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL)
    }

    override fun onDestroy() {
        com.lxlia.player.data.AppUpdater.detachActivity(this)
        hostView?.let { view ->
            runCatching {
                (view.parent as? ViewGroup)?.removeView(view)
                view.stopLoading()
                view.removeJavascriptInterface("LxNativeBridge")
                view.destroy()
            }
        }
        hostView = null
        super.onDestroy()
    }

    /** 解锁窗口最高物理分辨率刷新率（90Hz / 120Hz+），保障启动动画与液态交互满帧运行。 */
    private fun applyHighRefreshRate() {
        runCatching {
            @Suppress("DEPRECATION")
            val screen = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else windowManager.defaultDisplay
            if (screen == null) return
            val current = screen.mode
            val bestMode = screen.supportedModes
                .filter { it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight }
                .maxByOrNull { it.refreshRate }
            if (bestMode != null && bestMode.refreshRate >= 90f) {
                val params = window.attributes
                var changed = false
                if (params.preferredDisplayModeId != bestMode.modeId) {
                    params.preferredDisplayModeId = bestMode.modeId
                    changed = true
                }
                if (Build.VERSION.SDK_INT < 35 && params.preferredRefreshRate != bestMode.refreshRate) {
                    params.preferredRefreshRate = bestMode.refreshRate
                    changed = true
                }
                if (changed) {
                    window.attributes = params
                }
            }
        }
    }

    /** 手机端：非播放详情页锁竖屏；播放详情页依据设置决定是否突破系统竖屏锁定进入横屏。平板尊重系统旋转开关自由旋转。 */
    private fun applyOrientation(detail: Boolean) {
        val smallestWidth = resources.configuration.smallestScreenWidthDp
        val tablet = smallestWidth >= 600
        val target = when {
            tablet -> ActivityInfo.SCREEN_ORIENTATION_FULL_USER
            !detail -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            viewModel.allowLandscapeWhenLocked -> ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR
            else -> ActivityInfo.SCREEN_ORIENTATION_FULL_USER
        }
        if (requestedOrientation != target) {
            runCatching { requestedOrientation = target }
        }
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            runCatching { requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 11) }
        }
    }

    private fun handleIntent(intent: Intent?) {
        if (intent == null) return
        if (intent.action == HANDOFF_OPEN) {
            viewModel.openHandoffNotice(intent.data?.lastPathSegment)
            setIntent(Intent(this, MainActivity::class.java))
            return
        }
        val data: Uri? = intent.data
        if (data != null) {
            when (data.scheme) {
                "lxmine" -> viewModel.handleDeepLink(data.toString())
                "http", "https" -> viewModel.handleSharedText(data.toString())
                "content" -> viewModel.importFile(data, false)
            }
            return
        }
        if (intent.action == Intent.ACTION_SEND) {
            intent.getStringExtra(Intent.EXTRA_TEXT)?.let { text ->
                val sharedSong = Regex("lxmine://play\\?[^\\s]+").find(text)?.value
                if (sharedSong != null) {
                    viewModel.handleDeepLink(sharedSong)
                } else {
                    viewModel.handleSharedText(text)
                }
            }
            @Suppress("DEPRECATION")
            val file = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            if (file != null) viewModel.importFile(file, false)
        }
    }
}
