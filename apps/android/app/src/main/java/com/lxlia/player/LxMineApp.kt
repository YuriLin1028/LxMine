package com.lxlia.player

import android.app.Application
import coil.ImageLoader
import coil.ImageLoaderFactory
import coil.decode.SvgDecoder
import com.lxlia.player.audio.PlaybackController
import com.lxlia.player.core.Store
import com.lxlia.player.lx.CoverPalette
import com.lxlia.player.lx.Http
import com.lxlia.player.lx.LxEngine
import com.lxlia.player.lx.LxHost
import com.lxlia.player.lx.LocalMusic
import com.lxlia.player.lx.LocalServer
import com.lxlia.player.lx.MusicDownloads

/**
 * 进程级装配：与鸿蒙 Index 里创建的各个 service 对应，
 * 但放在 Application 上，保证 Activity 重建/退后台后后台播控、音源与同步都还在。
 */
class LxMineApp : Application(), ImageLoaderFactory {
    companion object {
        lateinit var instance: LxMineApp
            private set
    }

    lateinit var store: Store
    lateinit var host: LxHost
    lateinit var engine: LxEngine
    lateinit var localMusic: LocalMusic
    lateinit var downloads: MusicDownloads
    lateinit var server: LocalServer
    lateinit var coverPalette: CoverPalette
    @Volatile var isLowMemoryDevice: Boolean = false
        private set

    override fun onCreate() {
        super.onCreate()
        instance = this
        isLowMemoryDevice = runCatching {
            val am = getSystemService(ACTIVITY_SERVICE) as? android.app.ActivityManager
            val mi = android.app.ActivityManager.MemoryInfo()
            am?.getMemoryInfo(mi)
            val lowRamFlag = am?.isLowRamDevice == true
            val smallClass = (am?.memoryClass ?: 512) <= 256
            val totalLow = mi.totalMem in 1L..4_500_000_000L
            lowRamFlag || smallClass || totalLow
        }.getOrDefault(false)
        store = Store(this)
        server = LocalServer(this, Http.client)
        runCatching { server.start() }
        host = LxHost(Http.client)
        engine = LxEngine(host)
        localMusic = LocalMusic(this)
        downloads = MusicDownloads(this, Http.client)
        coverPalette = CoverPalette(Http.client)

        localMusic.initialize()
        downloads.initialize()
        com.lxlia.player.lx.HuaweiMusicService.init(this)
        com.lxlia.player.lx.PlatformAccountsService.init(this)
        PlaybackController.attachContext(this)

        PlaybackController.urlResolver = { song -> engine.resolveUrl(song) }
        PlaybackController.pinnedUrlResolver = { song, preferredBucket ->
            engine.resolveUrl(song, forceResolve = true, preferredBucket = preferredBucket)
        }
        PlaybackController.currentResolvedSourceIdProvider = {
            engine.lastWinnerSourceId.ifEmpty { engine.activeId }
        }
        PlaybackController.hasOtherSourceChecker = { excluded ->
            engine.sources.any { it.id !in excluded } ||
                com.lxlia.player.lx.PlatformAccountsService.status().accounts.values.any { acc ->
                    acc.loggedIn && acc.playbackReady && "account:${acc.provider}" !in excluded
                }
        }
        PlaybackController.previewFallbackResolver = { song, attempt, excludeSourceIds, excludeUrls ->
            val preferCross = attempt >= 1
            val effectiveExcludeIds = when {
                attempt == 0 -> excludeSourceIds.ifEmpty { listOfNotNull(engine.activeId.takeIf { it.isNotEmpty() }) }
                attempt >= 2 -> excludeSourceIds
                else -> emptyList()
            }
            engine.resolveUrl(
                song,
                excludeSourceIds = effectiveExcludeIds,
                raceAll = true,
                silent = true,
                forceResolve = true,
                preferCrossPlatform = preferCross,
                excludeUrls = excludeUrls,
                updateResolvedMeta = true,
            )
        }
        PlaybackController.localResolver = { song ->
            val local = localMusic.pathFor(song)
            if (local.isNotEmpty()) local else downloads.offline(song)
        }

        // 预热高频矢量与底栏导航图标到高分内存缓存（按 2× 超采样精确像素缓存，防止 24px 原始尺寸污染缓存导致图标发糊）。
        val loader = coil.Coil.imageLoader(this)
        val navIconPx = kotlin.math.round(20f * resources.displayMetrics.density * 2f).toInt().coerceIn(64, 256)
        listOf(
            "ic_home.svg",
            "ic_roam.svg",
            "ic_library.svg",
            "symbol_settings.svg",
            "ic_heart.svg",
            "ic_heart_fill.svg",
            "ic_play.svg",
            "ic_pause.svg",
            "ic_music.svg",
            "ic_play_next.svg",
            "ic_download.svg",
            "ic_down.svg",
            "ic_more.svg",
            "ic_switch_platform.svg",
            "ic_plus.svg",
            "ic_trash.svg",
            "ic_edit.svg",
            "ic_style_wand.svg",
            "ic_sparkle.svg",
            "chip_music.svg",
            "chip_music_on.svg",
            "chip_library.svg",
            "chip_library_on.svg",
            "chip_queue.svg",
            "chip_queue_on.svg",
            "chip_play.svg",
            "chip_play_on.svg",
            "chip_more.svg",
            "chip_more_on.svg",
            "ic_src_wy.png",
            "ic_src_tx.png",
            "ic_src_kg.png",
            "ic_src_kw.png",
            "ic_src_mg.png",
            "ic_src_hw.png",
        ).forEach { asset ->
            loader.enqueue(
                coil.request.ImageRequest.Builder(this)
                    .data("file:///android_asset/icons/$asset")
                    .size(navIconPx, navIconPx)
                    .precision(coil.size.Precision.EXACT)
                    .allowRgb565(false)
                    .memoryCacheKey("asset_icon:$asset:$navIconPx")
                    .crossfade(false)
                    .build(),
            )
        }

        // 播放服务由 MainActivity.onResume 在前台启动，返回应用时也会恢复连接。
    }

    override fun newImageLoader(): ImageLoader = ImageLoader.Builder(this)
        .components { add(SvgDecoder.Factory()) }
        .allowRgb565(true)
        .memoryCache {
            coil.memory.MemoryCache.Builder(this)
                .maxSizePercent(if (isLowMemoryDevice) 0.12 else 0.18)
                .build()
        }
        .diskCache {
            coil.disk.DiskCache.Builder()
                .directory(cacheDir.resolve("image_cache"))
                .maxSizeBytes(if (isLowMemoryDevice) 64L * 1024L * 1024L else 120L * 1024L * 1024L)
                .build()
        }
        .respectCacheHeaders(false)
        .crossfade(false)
        .build()

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= TRIM_MEMORY_RUNNING_MODERATE || level >= TRIM_MEMORY_UI_HIDDEN) {
            runCatching { coil.Coil.imageLoader(this).memoryCache?.clear() }
            runCatching { server.clearCaches() }
        }
    }

    override fun onLowMemory() {
        super.onLowMemory()
        runCatching { coil.Coil.imageLoader(this).memoryCache?.clear() }
        runCatching { server.clearCaches() }
    }
}
