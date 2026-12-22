package com.lxlia.player.ui

import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.lxlia.player.LxMineApp
import com.lxlia.player.audio.PlaybackController
import com.lxlia.player.core.AppData
import com.lxlia.player.lx.CoverColors
import com.lxlia.player.lx.EMPTY_COVER_COLORS
import com.lxlia.player.lx.SearchSource
import com.lxlia.player.model.FeedPlaylist
import com.lxlia.player.model.HomeFeed
import com.lxlia.player.model.LyricLine
import com.lxlia.player.model.MusicPlaylist
import com.lxlia.player.model.Song
import com.lxlia.player.model.SyncSourcePayload
import kotlinx.coroutines.Job
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

data class LyricPreferences(
    val colorMode: String = "cover-gradient",
    val primary: String = "#7DD3FC",
    val secondary: String = "#A5B4FC",
    val showTranslation: Boolean = true,
    val showRomaji: Boolean = true,
    val lyricScale: Float = 1f,
    val lyricLineSpacing: Float = 1.2f,
    val lyricMaxLines: Int = 0,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("colorMode", colorMode)
        .put("primary", primary)
        .put("secondary", secondary)
        .put("showTranslation", showTranslation)
        .put("showRomaji", showRomaji)
        .put("lyricScale", Math.round(lyricScale.coerceIn(0.55f, 1.50f) * 100.0) / 100.0)
        .put("lyricLineSpacing", Math.round(lyricLineSpacing.coerceIn(0.85f, 1.80f) * 100.0) / 100.0)
        .put("lyricMaxLines", lyricMaxLines.coerceIn(0, 10))

    companion object {
        private val modes = listOf("cover-solid", "cover-gradient", "custom-solid", "custom-gradient")
        private val hex = Regex("^#[0-9a-fA-F]{6}$")
        private val LEGACY_GOLD_PRIMARY = "#" + "F4D2" + "8A"
        private val LEGACY_SAGE_SECONDARY = "#" + "8FB2" + "A6"

        fun fromJson(value: String?): LyricPreferences {
            if (value.isNullOrBlank()) return LyricPreferences()
            val json = runCatching { JSONObject(value) }.getOrNull() ?: return LyricPreferences()
            val rawScale = json.optDouble("lyricScale", 1.0)
            val rawSpacing = json.optDouble("lyricLineSpacing", 1.2)
            val rawMaxLines = json.optInt("lyricMaxLines", 0)
            val parsedMode = json.optString("colorMode").takeIf { modes.contains(it) } ?: "cover-gradient"
            val rawPrimary = json.optString("primary").takeIf { hex.matches(it) } ?: "#7DD3FC"
            val rawSecondary = json.optString("secondary").takeIf { hex.matches(it) } ?: "#A5B4FC"
            val migrateLegacyCoverGold = parsedMode.startsWith("cover") && rawPrimary.equals(LEGACY_GOLD_PRIMARY, ignoreCase = true)
            val resolvedPrimary = if (migrateLegacyCoverGold) "#7DD3FC" else rawPrimary
            val resolvedSecondary = if (migrateLegacyCoverGold || (parsedMode.startsWith("cover") && rawSecondary.equals(LEGACY_SAGE_SECONDARY, ignoreCase = true))) {
                "#A5B4FC"
            } else {
                rawSecondary
            }
            return LyricPreferences(
                colorMode = parsedMode,
                primary = resolvedPrimary,
                secondary = resolvedSecondary,
                showTranslation = json.optBoolean("showTranslation", true),
                showRomaji = json.optBoolean("showRomaji", true),
                lyricScale = if (rawScale.isFinite()) rawScale.toFloat().coerceIn(0.55f, 1.50f) else 1f,
                lyricLineSpacing = if (rawSpacing.isFinite()) rawSpacing.toFloat().coerceIn(0.85f, 1.80f) else 1.2f,
                lyricMaxLines = rawMaxLines.coerceIn(0, 10),
            )
        }
    }
}

fun lyricPrimary(value: LyricPreferences, cover: CoverColors): String =
    if (value.colorMode.startsWith("custom")) value.primary else cover.first

fun lyricSecondary(value: LyricPreferences, cover: CoverColors): String = when {
    !value.colorMode.endsWith("gradient") -> lyricPrimary(value, cover)
    value.colorMode.startsWith("custom") -> value.secondary
    else -> cover.last
}

fun parseLyricOffset(text: String): Long? {
    val value = text.trim().toDoubleOrNull() ?: return null
    if (!value.isFinite()) return null
    return Math.round(value).coerceIn(-10000L, 10000L)
}

/** 切换歌曲平台弹窗上下文（来自播放队列或曲库歌单）。 */
data class SwitchPlatformTarget(
    val song: Song,
    val fromQueue: Boolean,
    val queueIndex: Int = -1,
    val playlistId: String = "",
    val playlistKind: String = "",
)

/** 列表输入项：歌曲列表页统一用这个结构渲染（与鸿蒙 SongListInput 同构）。 */
data class SongListInput(val songs: List<Song>, val kind: String)

/**
 * 应用状态与动作，逐项对应鸿蒙 Index.ets。
 * 播放器状态以 PlaybackController 为准，这里只镜像成 Compose 状态。
 */
class AppViewModel(internal val app: LxMineApp) : ViewModel() {
    internal val appDataMutex = Mutex()
    val tabs = listOf("发现", "随心听", "资料库", "设置")
    val platforms: List<SearchSource>
        get() = SearchSource.entries.filter { it != SearchSource.HW || huaweiStatus.digestConfigured }
    val searchKinds = listOf("歌曲", "歌单", "歌手", "专辑", "歌词", "播客")
    val searchKindIds = listOf("music", "songlist", "artist", "album", "lyric", "podcast")
    val searchSuggestions = listOf("华语流行", "周杰伦", "林俊杰", "邓紫棋", "陈奕迅", "薛之谦", "经典老歌", "纯音乐", "粤语", "轻音乐")

    // ---- 布局 ----
    var tab by mutableStateOf("发现")
    internal var pendingPlaylistImport: String? = null
    var wide by mutableStateOf(false)
    var statusInset by mutableStateOf(0f)
    var bottomInset by mutableStateOf(0f)
    var viewportWidth by mutableStateOf(400)
    var viewportHeight by mutableStateOf(800)
    var landscape by mutableStateOf(false)
    var discoveryCompact by mutableStateOf(false)
    var dockCollapsed by mutableStateOf(false)

    // ---- 搜索 ----
    var searchOpen by mutableStateOf(false)
    var searchMorph by mutableStateOf(0f)
    var keyword by mutableStateOf("")
    var submitted by mutableStateOf("")
    var platform by mutableStateOf(SearchSource.ALL)
    var searchKind by mutableStateOf("music")
    var results by mutableStateOf<List<Song>>(emptyList())
    var entities by mutableStateOf<List<com.lxlia.player.lx.CatalogueEntity>>(emptyList())
    var openedEntity by mutableStateOf<com.lxlia.player.lx.CatalogueEntity?>(null)
    var entitySongs by mutableStateOf<List<Song>>(emptyList())
    var loading by mutableStateOf(false)
    var hasMore by mutableStateOf(false)
    var searchHistory by mutableStateOf<List<String>>(emptyList())
    var searchWasCompact = false
    internal var searchToken by mutableStateOf(0)
    internal var searchProgressAt = 0L

    // ---- 首页 ----
    var homeFeed by mutableStateOf<HomeFeed?>(null)
    var homePlatform by mutableStateOf("wy")
    var homeChipAnchor by mutableStateOf("banner")
    var hiddenHomeSections by mutableStateOf<List<String>>(emptyList())
    var feedSection by mutableStateOf("")
    var feedSectionLoading by mutableStateOf(false)
    var feedSectionToken = 0
    var feedScrollOffset = 0
    var feedReveal by mutableStateOf(0f)
    var feedClosing by mutableStateOf(false)
    var openedFeedSourceId by mutableStateOf("")
    var openedFeedLoading by mutableStateOf(false)
    var homeAtBottom = false
    internal var homeFeedRefreshing = false
    internal var homeFeedToken = 0
    internal var pendingHomeFeed: HomeFeed? = null
    internal var homeFeedApplyJob: Job? = null
    var lastHomeScrollAt = 0L

    // ---- 曲库 / 本地音乐 / 下载 ----
    var playlists by mutableStateOf<List<MusicPlaylist>>(emptyList())
    var huaweiStatus by mutableStateOf(com.lxlia.player.lx.HuaweiMusicService.status())
    var huaweiFavoriteTracks by mutableStateOf<List<Song>>(com.lxlia.player.lx.HuaweiMusicService.effectiveFavorites())
    var huaweiRecentTracks by mutableStateOf<List<Song>>(com.lxlia.player.lx.HuaweiMusicService.effectiveRecent())
    var huaweiFavoritePickerSong by mutableStateOf<Song?>(null)
    var huaweiCloudFavoriteHint by mutableStateOf("")
    var accountsStatus by mutableStateOf(com.lxlia.player.lx.PlatformAccountsService.status())
    var accountFavoriteTracks by mutableStateOf<List<Song>>(com.lxlia.player.lx.PlatformAccountsService.allLoggedInFavorites())
    var accountRecentTracks by mutableStateOf<List<Song>>(com.lxlia.player.lx.PlatformAccountsService.allLoggedInRecent())
    var selectedAccountTab by mutableStateOf("hw")
    var libraryPlatformTab by mutableStateOf("lm")
    var createPlaylistTargetPlatform by mutableStateOf("lm")
    var accountWebLoginPlatform by mutableStateOf("")
    var accountWebLoginSessionId by mutableStateOf(0)
    var accountWebLoginRelogin by mutableStateOf(false)
    var accountCookieLoginPlatform by mutableStateOf("")
    var accountSyncingPlatform by mutableStateOf("")
    /** 响应式红心集合：任何列表项直接读取此状态即可在点击喜欢当帧立即重组变红。 */
    val likedKeys: Set<String> by derivedStateOf {
        val local = playlists.asSequence()
            .filter { it.isFavorite }
            .flatMap { it.songs.asSequence() }
            .map { it.key }
        val extra = buildList {
            if (huaweiStatus.loggedIn) addAll(huaweiFavoriteTracks.map { it.key })
            addAll(accountFavoriteTracks.map { it.key })
        }
        if (extra.isNotEmpty()) (local + extra.asSequence()).toSet() else local.toSet()
    }
    var openedPlaylist by mutableStateOf<MusicPlaylist?>(null)
    var renamingPlaylistId by mutableStateOf("")
    var editPlaylistTarget by mutableStateOf<MusicPlaylist?>(null)
    var switchPlatformTarget by mutableStateOf<SwitchPlatformTarget?>(null)
    var recentSongs by mutableStateOf<List<Song>>(emptyList())
    var localTracks by mutableStateOf<List<Song>>(emptyList())
    var localMusicBusy by mutableStateOf(false)
    var scanOpen by mutableStateOf(false)
    var scanItems by mutableStateOf<List<Pair<String, String>>>(emptyList())
    var downloadsOpen by mutableStateOf(false)
    var downloadsReturnTab by mutableStateOf("资料库")
    var settingsScrollOffset by mutableStateOf(0)
    var downloadItems by mutableStateOf<List<com.lxlia.player.lx.MusicDownload>>(emptyList())
    private var adoptedDownloads: List<String> = emptyList()
    private var lastDownloadUiAt: Long = 0L
    var downloadExportRequest by mutableStateOf(0L)
    var pendingDownloadExportId: String? = null
    var batchExportFolderPickRequest by mutableStateOf(0L)
    var pendingBatchExportDownloadIds: List<String> = emptyList()
    var batchDownloadPickerSongs by mutableStateOf<List<Song>?>(null)
    var batchDownloadPickerTitle by mutableStateOf("选择要下载的歌曲")
    var batchCollectPickerSongs by mutableStateOf<List<Song>?>(null)
    var batchCollectPickerTitle by mutableStateOf("选择要收藏的歌曲")
    var pendingBatchDownloadSongs: List<Song> = emptyList()
    var queueOrderOpen by mutableStateOf(false)
    var moreSubSheet by mutableStateOf("")
    var returnSheetAfterSub by mutableStateOf("")
    var batchFolderPickRequest by mutableStateOf(0L)
    var coverPickerPlaylist by mutableStateOf<MusicPlaylist?>(null)
    var pendingCoverPickPlaylistId: String = ""
    var playlistCoverPickRequest by mutableStateOf(0L)
    var colorPickerTarget by mutableStateOf("") // "" | "primary" | "secondary"
    var libraryMosaicSeed by mutableStateOf(0)
    var libraryViewMode by mutableStateOf("list")
    var libraryOrder by mutableStateOf<List<String>>(emptyList())
    var libraryShapes by mutableStateOf<Map<String, String>>(emptyMap())
    var libraryDiyOpen by mutableStateOf(false)
    var libraryRestoreOffset by mutableStateOf(0)
    var playlistReturnTab = "资料库"
    var playlistReturnFeed = ""
    var playlistReturnSearch = false
    var playlistReturnFeedOffset = 0
    var playlistReturnHomeOffset = 0
    var searchReturnToPlayer by mutableStateOf(false)
    var playlistReturnToPlayer by mutableStateOf(false)
    internal var playingFromSearch: Boolean = false
    internal val searchAddedPlaylistMap = mutableMapOf<String, String>()

    // ---- 列表工具 ----
    var listSearchOpen by mutableStateOf(false)
    var listQuery by mutableStateOf("")
    var librarySearchOpen by mutableStateOf(false)
    var libraryQuery by mutableStateOf("")
    var listSortMode by mutableStateOf("added")
    var manualOrder by mutableStateOf<List<String>>(emptyList())
    var orderOpen by mutableStateOf(false)
    var orderSongs by mutableStateOf<List<Song>>(emptyList())

    // ---- 播放 ----
    var selected by mutableStateOf<Song?>(null)
    var queue by mutableStateOf<List<Song>>(emptyList())
    var roamMode by mutableStateOf(false)
    var roamLoading by mutableStateOf(false)
    var roamIpodMode by mutableStateOf(false)
    var roamIpodLocked by mutableStateOf(false)
    internal val roamPool = mutableListOf<Song>()
    internal val roamHistory = mutableListOf<Song>()
    internal val roamSeenKeys = mutableListOf<String>()
    val roamReasons = androidx.compose.runtime.mutableStateMapOf<String, String>()
    internal var roamBatchSeed = 0
    internal var roamToken = 0
    internal var roamLastSong: Song? = null
    internal var roamLastPositionMs: Long = 0L
    var playing by mutableStateOf(false)
    var stageFadingOut by mutableStateOf(false)
    var foreground by mutableStateOf(true)
    var positionMs by mutableStateOf(0L)
    var duration by mutableStateOf(0L)
    var lyrics by mutableStateOf<List<LyricLine>>(emptyList())
    var lyricsSongKey by mutableStateOf("")
    internal var lyricsExactMatched = false
    internal var lyricLoadToken = 0
    var translatedLyrics: List<LyricLine> = emptyList()
    var romajiLyrics: List<LyricLine> = emptyList()
    var stageTranslations by mutableStateOf<List<LyricLine>>(emptyList())

    internal fun resetLyricsForSong(songKey: String) {
        lyricLoadToken++
        lyricsSongKey = songKey
        lyricsExactMatched = false
        lyrics = emptyList()
        translatedLyrics = emptyList()
        romajiLyrics = emptyList()
        stageTranslations = emptyList()
        PlaybackController.setLyrics(emptyList(), lyricOffset)
    }
    var coverColors by mutableStateOf(EMPTY_COVER_COLORS)
    var resolving by mutableStateOf(false)
    var playbackUrl by mutableStateOf("")
    private var playerShown by mutableStateOf(false)
    var showPlayer: Boolean
        get() = playerShown
        set(value) {
            if (playerShown == value) return
            // Every entry/exit starts a new chrome session. Home must never
            // inherit a hidden dock from the previous immersive player.
            stageControlsVisible = true
            playerShown = value
            com.lxlia.player.audio.DesktopLyricsOverlay.updateAppVisibility(foreground, value)
        }
    var playerReveal by mutableStateOf(0f)
    var stageControlsVisible by mutableStateOf(true)
    var commentsOpen by mutableStateOf(false)
    var lyricOffset by mutableStateOf(0L)
    var lyricPrefs by mutableStateOf(LyricPreferences())
    internal var playToken = 0
    internal var lastPositionUiAt = 0L
    var livePositionMs = 0L
    private var lastPlaybackSave = 0L
    private var lastPlaybackDiskSave = 0L
    private var snapshotSong: Song? = null
    private var snapshotQueue: List<Song>? = null
    private var snapshotSongJson = ""
    private var snapshotQueueJson = ""
    var pendingPlayback: PlaybackSnapshot? = null
    var intro by mutableStateOf(false)
    var introFinished = true
    var addToPlaylistSong by mutableStateOf<Song?>(null)
    var pendingFilePickForSource = true
    var filePickRequest by mutableStateOf(0L)
    var audioPickRequest by mutableStateOf(0L)
    var scanRequest by mutableStateOf(0)
    var addToPlaylistChoices by mutableStateOf<List<MusicPlaylist>>(emptyList())
    var addToPlaylistPlatform by mutableStateOf("")
    var lastDiskSaveAt = 0L

    // ---- 在线版本更新 ----
    var updateChecking by mutableStateOf(false)
    var updateDialogVisible by mutableStateOf(false)
    var updateInfo by mutableStateOf<com.lxlia.player.data.AppUpdateInfo?>(null)
    var updateError by mutableStateOf("")
    var updateDownloading by mutableStateOf(false)
    var updateProgress by mutableStateOf(com.lxlia.player.data.UpdateProgress())
    var updateDownloadedApk by mutableStateOf<java.io.File?>(null)
    var updateNeedsInstallPermission by mutableStateOf(false)
    private var updateDownloadJob: kotlinx.coroutines.Job? = null

    fun currentAppVersion(): String = runCatching {
        app.packageManager.getPackageInfo(app.packageName, 0).versionName ?: com.lxlia.player.BuildConfig.VERSION_NAME
    }.getOrDefault(com.lxlia.player.BuildConfig.VERSION_NAME)

    fun checkAppUpdate(silent: Boolean = false) {
        if (updateChecking) return
        updateChecking = true
        if (!silent) {
            updateError = ""
        }
        viewModelScope.launch {
            try {
                val info = com.lxlia.player.data.AppUpdater.checkForUpdate(currentAppVersion(), app)
                updateInfo = info
                updateError = ""
                updateDownloadedApk = null
                updateNeedsInstallPermission = false
                if (info.hasUpdate || !silent) {
                    updateDialogVisible = true
                }
            } catch (e: Throwable) {
                if (!silent) {
                    updateInfo = null
                    updateError = e.message ?: "无法连接更新服务器"
                    updateDialogVisible = true
                }
            } finally {
                updateChecking = false
            }
        }
    }

    fun startAppUpdateDownload() {
        val asset = updateInfo?.asset ?: return
        if (updateDownloading) return
        updateDownloading = true
        updateError = ""
        updateNeedsInstallPermission = false
        updateProgress = com.lxlia.player.data.UpdateProgress(total = asset.size)
        updateDownloadJob?.cancel()
        updateDownloadJob = viewModelScope.launch {
            try {
                val file = com.lxlia.player.data.AppUpdater.downloadApk(app, asset) { p ->
                    updateProgress = p
                }
                updateDownloadedApk = file
                updateDownloading = false
                triggerDownloadedApkInstall()
            } catch (e: Throwable) {
                updateDownloading = false
                if (e !is kotlinx.coroutines.CancellationException) {
                    updateError = e.message ?: "下载失败，请稍后重试"
                }
            }
        }
    }

    fun triggerDownloadedApkInstall() {
        val file = updateDownloadedApk ?: return
        if (!com.lxlia.player.data.AppUpdater.canInstallPackages(app)) {
            updateNeedsInstallPermission = true
            com.lxlia.player.data.AppUpdater.openInstallPermissionSettings(app)
            return
        }
        updateNeedsInstallPermission = false
        runCatching {
            com.lxlia.player.data.AppUpdater.launchOverwriteInstall(app, file)
        }.onFailure {
            updateError = "无法拉起系统安装器：${it.message}"
        }
    }

    fun cancelAppUpdateDownload() {
        updateDownloadJob?.cancel()
        updateDownloadJob = null
        updateDownloading = false
    }

    fun dismissUpdateDialog() {
        cancelAppUpdateDownload()
        updateDialogVisible = false
    }

    // ---- 音源/设置/同步 ----
    var sources by mutableStateOf<List<SyncSourcePayload>>(emptyList())
    var activeId by mutableStateOf("")
    var sourceReady by mutableStateOf(false)
    var quality by mutableStateOf("128k")
    var qualityPrefs by mutableStateOf(com.lxlia.player.model.QualityCatalog.normalizePrefs(null, "128k"))
    var currentResolvedSourceId by mutableStateOf("")
    var currentResolvedSourceName by mutableStateOf("")
    var currentActualQuality by mutableStateOf("")
    internal var pendingQualitySwitchKey: String = ""
    internal var pendingQualitySwitchTarget: String = ""
    internal var desiredPlayDuringSwitch: Boolean = false
    internal var autoMixPreloadedSourceId: String = ""
    internal var autoMixPreloadedSourceName: String = ""
    internal var autoMixPreloadedQuality: String = ""

    internal val refreshingQuality = mutableSetOf<String>()

    fun entitlementTierForBucket(bucket: String): Int {
        val b = com.lxlia.player.model.QualityCatalog.normalizeBucket(bucket)
        if (b == "lx") return 3
        if (b == "hw") {
            if (!huaweiStatus.loggedIn) return 0
            val m = huaweiStatus.membership ?: return 0
            if (!m.isVip || (m.expireMs > 0L && m.expireMs <= System.currentTimeMillis())) return 0
            return when {
                m.isSuperDiamond || m.tier >= 3 -> 3
                m.isSvip || m.tier >= 2 -> 2
                m.isVip || m.tier >= 1 -> 1
                else -> 0
            }
        }
        val rec = accountsStatus.accounts[b] ?: return 0
        if (!com.lxlia.player.lx.PlatformAccountsService.isEntitledVip(rec)) return 0
        return when {
            rec.isSvip -> 2
            rec.isVip -> 1
            else -> 0
        }
    }

    fun bucketQualityDetail(bucket: String): String {
        val b = com.lxlia.player.model.QualityCatalog.normalizeBucket(bucket)
        if (b == "lx") return "已导入第三方 LX 音源脚本播放与下载优先档位"
        val tier = entitlementTierForBucket(b)
        if (b == "hw") {
            if (!huaweiStatus.loggedIn) return "未登录华为音乐账号，仅可选标准音质"
            return when {
                tier >= 3 -> "超钻会员 · Hi-Res、超高清与空间音频以实际返回为准"
                tier >= 2 -> "超级音乐会员 · Hi-Res 以单曲授权为准"
                tier >= 1 -> "音乐会员 · 高清 HQ、无损 SQ、Hi-Res 以单曲授权为准"
                else -> "普通账号 · 仅可选标准音质"
            }
        }
        val rec = accountsStatus.accounts[b]
        if (rec == null || !rec.loggedIn) return "未登录官方账号，仅可选基础免费音质"
        return when {
            tier >= 2 -> "SVIP 会员 · 已解锁全部高阶无损与母带音质（超限时自动适配）"
            tier >= 1 -> "VIP 会员 · 已解锁无损音质（更高母带档位需 SVIP）"
            else -> "普通账号 · 仅可选免费音质（高音质需对应平台会员）"
        }
    }

    fun activeQualityChannelLabel(bucketOverride: String? = null): String {
        val b = com.lxlia.player.model.QualityCatalog.normalizeBucket(bucketOverride ?: activeQualityBucket())
        val bLabel = com.lxlia.player.model.QualityCatalog.bucketLabel(b)
        val base = if (b != "lx") {
            "${bLabel}官方源"
        } else {
            val sn = currentResolvedSourceName.trim()
            if (sn.isNotEmpty()) "第三方音源 · $sn" else "第三方音源"
        }
        val act = currentActualQuality.trim()
        if (act.isEmpty()) return base
        val actNorm = com.lxlia.player.model.QualityCatalog.normalizeValue(b, act, "")
        val selNorm = com.lxlia.player.model.QualityCatalog.normalizeValue(b, effectiveQualityForSong(), "")
        if (actNorm.isEmpty()) return base
        val actShort = com.lxlia.player.model.QualityCatalog.shortLabelFor(b, actNorm)
        return if (selNorm.isNotEmpty() && actNorm != selNorm) "$base · 实际输出 $actShort" else "$base · 实际 $actShort"
    }

    fun activeQualityBucket(songOverride: Song? = null): String {
        val song = songOverride ?: selected
        val resolved = currentResolvedSourceId.trim().lowercase()
        if (songOverride == null && resolved.isNotEmpty()) {
            return if (resolved.startsWith("account:")) {
                com.lxlia.player.model.QualityCatalog.normalizeBucket(resolved)
            } else {
                "lx"
            }
        }
        if (song != null && accountsStatus.settings.accountVipPriority) {
            val b = com.lxlia.player.model.QualityCatalog.normalizeBucket(song.source)
            if (b == "hw" && huaweiStatus.loggedIn) return "hw"
            if (b != "lx" && accountsStatus.accounts[b]?.loggedIn == true) return b
        }
        return "lx"
    }

    fun effectiveQualityForSong(songOverride: Song? = null): String {
        val b = activeQualityBucket(songOverride)
        val raw = com.lxlia.player.model.QualityCatalog.qualityFor(qualityPrefs, b, quality)
        return com.lxlia.player.model.QualityCatalog.clampForTier(b, raw, entitlementTierForBucket(b), "128k")
    }
    private var styleValue by mutableStateOf("mine-7")
    var resolvedStyleName by mutableStateOf("mine-7")
    internal var smartStageCacheSig: String = ""
    internal var smartStageCacheMap: MutableMap<String, String> = mutableMapOf()
    private var restoringSettings: Boolean = false
    var styleName: String
        get() = styleValue
        set(value) {
            dynamicStageFailed = false
            styleValue = value
            if (value == com.lxlia.player.audio.SMART_STAGE_MODE_ID) {
                updateSmartStage(false)
            } else {
                resolvedStyleName = value
            }
            val nextEffective = effectiveStyleName()
            if (nextEffective != "off") {
                if (nextEffective.startsWith("folia-")) lastFoliaStyle = nextEffective
                else lastMineStyle = nextEffective
            }
            syncDynamicStageReady()
        }
    fun syncDynamicStageReady() {
        val eff = effectiveStyleName()
        dynamicStageReady = when {
            eff == "off" || dynamicStageFailed -> false
            eff.startsWith("folia-") -> foliaStageReady
            else -> mineStageReady
        }
    }
    fun effectiveStyleName(): String =
        if (styleValue == com.lxlia.player.audio.SMART_STAGE_MODE_ID) resolvedStyleName else styleValue
    fun resolvedStyleLabel(): String {
        val eff = effectiveStyleName()
        return com.lxlia.player.model.MINE_RADIO_MODES.firstOrNull { it.id == eff }?.label.orEmpty()
    }
    fun updateSmartStage(forceCommit: Boolean = false) {
        if (styleValue != com.lxlia.player.audio.SMART_STAGE_MODE_ID) return
        val decision = com.lxlia.player.audio.SmartStageSelector.select(
            song = selected,
            lyrics = lyrics,
            primaryHex = coverColors.first,
            secondaryHex = coverColors.last,
            cachedSignature = smartStageCacheSig,
            cachedChoices = smartStageCacheMap,
            forceCommit = forceCommit,
        )
        resolvedStyleName = decision.modeId
        if (decision.modeId != "off") {
            if (decision.modeId.startsWith("folia-")) lastFoliaStyle = decision.modeId
            else lastMineStyle = decision.modeId
        }
        syncDynamicStageReady()
        if (decision.ready && selected != null) {
            if (smartStageCacheSig != decision.catalogSignature) {
                smartStageCacheSig = decision.catalogSignature
                smartStageCacheMap.clear()
            }
            if (smartStageCacheMap[decision.songKey] != decision.modeId) {
                smartStageCacheMap[decision.songKey] = decision.modeId
                if (smartStageCacheMap.size > 500) {
                    val firstKey = smartStageCacheMap.keys.firstOrNull()
                    if (firstKey != null) smartStageCacheMap.remove(firstKey)
                }
                if (storeReady && !restoringSettings) save()
            }
        }
    }
    var appearance by mutableStateOf("system")
    var stageBgOpacity by mutableStateOf(0.78f)
    var stageBgMode by mutableStateOf("cover")
    var stageBgBlur by mutableStateOf(0)
    var stageBgScale by mutableStateOf(1.0f)
    var stageBgImagePath by mutableStateOf("")
    var stageBgDataUrl by mutableStateOf("")
    var pageBgImagePath by mutableStateOf("")
    var pageBgOpacity by mutableStateOf(0.35f)
    var pageBgMode by mutableStateOf("cover")
    var pageBgBlur by mutableStateOf(0)
    var pageBgScale by mutableStateOf(1.0f)
    var audioFx by mutableStateOf(com.lxlia.player.audio.AudioFxConfig())
    var spatialHardwareStatus by mutableStateOf(com.lxlia.player.audio.SpatialHardwareStatus())
    var bluetoothCarLyricsEnabled by mutableStateOf(false)
    var bluetoothCarLyricsMode by mutableStateOf(com.lxlia.player.audio.BluetoothCarLyrics.MODE_TITLE)
    var bluetoothAudioConnected by mutableStateOf(false)
    var mobileDesktopLyricsEnabled by mutableStateOf(false)
    var mobileDesktopLyricsLocked by mutableStateOf(false)
    var mobileDesktopLyricScale by mutableStateOf(1.0f)
    var mobileDesktopLyricLines by mutableStateOf(1)
    var mobileDesktopLyricShowTranslation by mutableStateOf(true)
    var mobileDesktopLyricShowRomaji by mutableStateOf(true)
    internal var lyricLoadingKey: String = ""
    internal var matchedFromSongKey: String = ""
    internal var roamFetchJob: kotlinx.coroutines.Job? = null
    internal var roamAdvanceSeq: Int = 0
    internal var lastRoamAdvanceAt: Long = 0L
    private val playbackListenerToken: Long = System.nanoTime()
    var mobileDesktopLyricColorMode by mutableStateOf("cover-gradient")
    var mobileDesktopLyricColor by mutableStateOf("#7DD3FC")
    var mobileDesktopLyricColor2 by mutableStateOf("#A5B4FC")
    var mobileDesktopLyricX by mutableStateOf(0.07f)
    var mobileDesktopLyricY by mutableStateOf(0.045f)
    var mobileDesktopLyricWidth by mutableStateOf(0.86f)
    var overlayPermissionPromptOpen by mutableStateOf(false)
    internal var pendingEnableDesktopLyrics: Boolean = false
    var earMonitorOpen by mutableStateOf(false)
    var earMonitorState by mutableStateOf(com.lxlia.player.audio.EarMonitorState())
    var earMonitorPermissionRequest by mutableStateOf(0L)
    internal var pendingEarMonitorMode: String = ""
    internal val earMonitor = com.lxlia.player.audio.EarMonitorEngine()
    var soundfieldState by mutableStateOf(com.lxlia.player.audio.SoundfieldSnapshot())
    internal var soundfieldCalibrating by mutableStateOf(false)
    var soundfieldCalStatus by mutableStateOf("")
    internal var pendingSoundfieldCalibration: Boolean = false
    internal var lastSoundfieldMetaAt: Long = 0L
    internal var lastSoundfieldLyricsSig: String = ""
    internal var sfBarrierHoldActive: Boolean = false
    internal var sfBarrierCommitJob: kotlinx.coroutines.Job? = null
    internal var sfPeerSongKey: String = ""
    internal var sfPeerTickJob: kotlinx.coroutines.Job? = null
    internal var homeFeedFetchedAt: Long = 0L
    internal var homeFeedDayKey: Int = 0
    internal var lastLiveHomeReenrichAt: Long = 0L
    internal var habitDirtyEvents: Int = 0

    internal fun liveRecPrefs(): android.content.SharedPreferences =
        app.getSharedPreferences("lxmine_rec_live", android.content.Context.MODE_PRIVATE)

    internal fun loadLiveRecExclusions(includeHomeShown: Boolean): Set<String> {
        val prefs = liveRecPrefs()
        val now = System.currentTimeMillis()
        val out = linkedSetOf<String>()
        fun readList(key: String, ttlMs: Long) {
            val raw = prefs.getString(key, null) ?: return
            runCatching {
                val arr = org.json.JSONArray(raw)
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val k = o.optString("k")
                    val ts = o.optLong("t", 0L)
                    if (k.isNotEmpty() && now - ts <= ttlMs) out.add(k)
                }
            }
        }
        readList("skipped", 48L * 3_600_000L)
        if (includeHomeShown) {
            readList("home_shown", 48L * 3_600_000L)
        } else {
            readList("roam_seen", 5L * 86_400_000L)
        }
        return out
    }

    internal fun appendLiveRecKeys(prefKey: String, keys: List<String>, maxItems: Int, ttlMs: Long) {
        if (keys.isEmpty()) return
        val prefs = liveRecPrefs()
        val now = System.currentTimeMillis()
        val map = linkedMapOf<String, Long>()
        runCatching {
            val arr = org.json.JSONArray(prefs.getString(prefKey, "[]") ?: "[]")
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val k = o.optString("k")
                val ts = o.optLong("t", 0L)
                if (k.isNotEmpty() && now - ts <= ttlMs) map[k] = ts
            }
        }
        keys.forEach { k -> if (k.isNotEmpty()) map[k] = now }
        val trimmed = map.entries.toList().takeLast(maxItems)
        val arr = org.json.JSONArray()
        trimmed.forEach { (k, ts) -> arr.put(org.json.JSONObject().put("k", k).put("t", ts)) }
        prefs.edit().putString(prefKey, arr.toString()).apply()
    }

    internal fun recordRoamSeenSongs(songs: List<Song>) {
        val ks = buildList {
            songs.forEach { s ->
                add(s.key)
                com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(s).takeIf { it.isNotEmpty() }?.let(::add)
            }
        }
        appendLiveRecKeys("roam_seen", ks, 260, 5L * 86_400_000L)
    }

    internal fun recordSkippedSong48h(song: Song) {
        val ks = buildList {
            add(song.key)
            com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(song).takeIf { it.isNotEmpty() }?.let(::add)
        }
        appendLiveRecKeys("skipped", ks, 120, 48L * 3_600_000L)
    }

    internal fun recordHomeShownSongs(songs: List<Song>) {
        val ks = buildList {
            songs.forEach { s ->
                add(s.key)
                com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(s).takeIf { it.isNotEmpty() }?.let(::add)
            }
        }
        appendLiveRecKeys("home_shown", ks, 120, 48L * 3_600_000L)
    }

    internal fun pruneRoamPoolForArtist(singer: String) {
        if (roamPool.isEmpty() || singer.isBlank()) return
        val skippedArts = com.lxlia.player.lx.HomeFeedApi.splitArtists(singer)
            .map { com.lxlia.player.lx.HomeFeedApi.normArtistToken(it) }
            .filter { it.isNotEmpty() }
            .toSet()
        if (skippedArts.isEmpty()) return
        roamPool.removeAll { candidate ->
            com.lxlia.player.lx.HomeFeedApi.splitArtists(candidate.singer)
                .any { com.lxlia.player.lx.HomeFeedApi.normArtistToken(it) in skippedArts }
        }
    }
    internal var preResolveJob: Job? = null
    var autoMixEnabled by mutableStateOf(false)
    var autoMixPreview by mutableStateOf("")
    var playPauseFadeEnabled by mutableStateOf(true)
    var stageResetCameraOnSong by mutableStateOf(true)
    internal var currentAutoMixPlan: com.lxlia.player.audio.AutoMixPlan? = null
    internal var autoMixPlanDurationMs: Long = 0L
    internal var autoMixPreloadKey: String = ""
    internal var autoMixPreloadToken: Int = 0
    internal var autoMixPreloadInFlight: Boolean = false
    internal var autoMixPreloadStartedAt: Long = 0L
    internal var autoMixPreloadAttempts: Int = 0
    internal var autoMixPreloadRetryAt: Long = 0L
    internal var autoMixNextSongKey: String = ""
    internal val autoMixFailedUrls: MutableMap<String, MutableList<String>> = mutableMapOf()
    internal val autoMixNextLyricsCache: MutableMap<String, List<LyricLine>> = mutableMapOf()
    internal val autoMixNextLyricsPending: MutableSet<String> = mutableSetOf()
    internal var autoMixTriggeredKey: String = ""
    internal var autoMixPreloadJob: Job? = null
    var dislikedKeys by mutableStateOf<List<String>>(emptyList())
    var blockedArtists by mutableStateOf<List<String>>(emptyList())
    var blockedArtistsDialogOpen by mutableStateOf(false)
    var pendingBlockArtistSong by mutableStateOf<Song?>(null)
    internal val artistHabitScores = mutableMapOf<String, Pair<Double, Long>>()
    internal var listenTrackSong: Song? = null
    internal var listenTrackAccumMs: Long = 0L
    internal var listenTrackLastTickAt: Long = 0L
    internal var listenTrackCommitted: Boolean = false
    internal var listenTrackScrobbled: Boolean = false
    var sleepMode by mutableStateOf("off")
    var sleepEndAt by mutableStateOf(0L)
    var sleepFinishSong by mutableStateOf(false)
    var sleepPendingStop by mutableStateOf(false)
    var sleepRemainingText by mutableStateOf("")
    internal var sleepTimerJob: Job? = null
    var pendingClearRecent by mutableStateOf(false)
    var stageMounted by mutableStateOf(false)
    var mineStageMounted by mutableStateOf(false)
    var foliaStageMounted by mutableStateOf(false)
    var plainStageMounted by mutableStateOf(false)
    var mineStageReady by mutableStateOf(false)
    var foliaStageReady by mutableStateOf(false)
    var dynamicStageReady by mutableStateOf(false)
    var dynamicStageFailed by mutableStateOf(false)
    var lastMineStyle by mutableStateOf("mine-0")
    var lastFoliaStyle by mutableStateOf("folia-partita")
    var mode by mutableStateOf("列表循环")
    var settingsPanel by mutableStateOf("main")
    var sourcesOpen by mutableStateOf(false)
    var sourcesReveal by mutableStateOf(1f)
    var sourcesClosing by mutableStateOf(false)
    var startupAnimation by mutableStateOf(false)
    var resumeOnStartup by mutableStateOf(false)
    var downloadSyncLyrics by mutableStateOf(false)
    var confirmClearLocalOpen by mutableStateOf(false)
    var allowLandscapeWhenLocked by mutableStateOf(true)
    var mixWithOthers by mutableStateOf(false)
    var refreshAlgoOnDoubleTap by mutableStateOf(true)
    var algoRefreshSeed by mutableStateOf(0)
    var lanAutoSync by mutableStateOf(false)
    var lanHandoffEnabled by mutableStateOf(true)
    var systemHandoff by mutableStateOf(false)
    var handoffNoticeBlocked by mutableStateOf(false)
    var handoffPicking by mutableStateOf(false)
    internal var handoffCandidates: List<com.lxlia.player.lx.LanDevice> = emptyList()
    internal val handoffNotice = HandoffNotice(app, viewModelScope,
        onIgnore = { dismissLanHandoff(handoffCandidates) },
        onFailure = {
            handoffNoticeBlocked = true
            handoffNoticeFallback()
        })
    var lanHandoffPeers by mutableStateOf<List<com.lxlia.player.lx.LanDevice>>(emptyList())
    var islandAlign by mutableStateOf("auto")
    var islandWidthDelta by mutableStateOf(0)
    var islandHeightDelta by mutableStateOf(0)
    var islandOffsetX by mutableStateOf(0)
    var islandOffsetY by mutableStateOf(0)
    var islandPreviewActive by mutableStateOf(false)
    internal val handoffDismissed = mutableMapOf<String, String>()
    internal val handoffClaimedGuard = mutableMapOf<String, Long>()
    internal var handoffAnnounceJob: kotlinx.coroutines.Job? = null
    internal var lastHandoffAnnounceAt: Long = 0L
    internal var lastHandoffRev: Long = 0L
    internal var lastHandoffStateSig: String = ""
    var lanManualTarget by mutableStateOf("")
    var localLanIp by mutableStateOf("")
    var lanPort by mutableStateOf(0)
    internal val coverAttemptAt = java.util.concurrent.ConcurrentHashMap<String, Long>()
    var settings: MutableMap<String, Any> = mutableMapOf()
    var storeReady = false
    var hostReady = false

    // ---- 提示与弹层 ----
    var message by mutableStateOf("")
    var toastMessage by mutableStateOf("")
    private var errorState by mutableStateOf("")
    var error: String
        get() = errorState
        set(value) {
            errorState = if (value.isBlank()) "" else sanitizeUiError(value)
        }
    var showSheet by mutableStateOf(false)
    var sheet by mutableStateOf("")
    var draft by mutableStateOf("")
    var sourceImportReport by mutableStateOf("")
    var busy by mutableStateOf(false)

    var deviceId = ""
    var deviceName = "Android"
    var lanSsid by mutableStateOf("")
    var devices by mutableStateOf<List<com.lxlia.player.lx.LanDevice>>(emptyList())
    var trustedDevices by mutableStateOf<List<com.lxlia.player.lx.TrustedDevice>>(emptyList())
    var trustCircleTransitive by mutableStateOf(true)
    internal val trustedMap = java.util.concurrent.ConcurrentHashMap<String, com.lxlia.player.lx.TrustedDevice>()
    internal val pendingVouches = java.util.Collections.synchronizedList(mutableListOf<com.lxlia.player.lx.PendingVouch>())
    internal val vouchInFlight = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()
    internal val vouchBackoff = java.util.concurrent.ConcurrentHashMap<String, Long>()
    var incoming by mutableStateOf<com.lxlia.player.lx.SyncIncoming?>(null)
    var applying by mutableStateOf(false)
    var pendingDeletePlaylist by mutableStateOf<MusicPlaylist?>(null)
    var pendingRemoveSource by mutableStateOf<SyncSourcePayload?>(null)
    var pendingRemoveTrusted by mutableStateOf<com.lxlia.player.lx.TrustedDevice?>(null)
    var carAvailable = false
    var carConnected = false
    var carDetail = ""

    val localMusic get() = app.localMusic
    val downloads get() = app.downloads
    val engine get() = app.engine
    val host get() = app.host
    val store get() = app.store
    internal var lanDiscovery: com.lxlia.player.lx.LanDiscovery? = null
    internal var lanSyncServer: com.lxlia.player.lx.LanSyncServer? = null
    internal var autoSyncJob: Job? = null
    internal var autoSyncReconcileJob: Job? = null
    internal val autoSyncInFlight = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()
    internal val autoSyncExchanged = java.util.concurrent.ConcurrentHashMap<String, String>()
    internal val autoSyncBackoff = java.util.concurrent.ConcurrentHashMap<String, Long>()
    internal var lastAutoSyncToastAt: Long = 0L
    internal var batchDownloadJob: Job? = null
    private var pollJob: Job? = null
    private var messageJob: Job? = null

    init {
        PlaybackController.bindListenerOwner(playbackListenerToken)
        PlaybackController.onState = { state -> handlePlaybackState(state) }
        PlaybackController.onFadeOutChanged = { fadingOut -> stageFadingOut = fadingOut }
        PlaybackController.onTime = { time -> handlePlaybackTime(time) }
        PlaybackController.fallbackUrlResolver = { song ->
            engine.resolveUrl(
                song,
                excludeSourceIds = if (engine.sources.size > 1 && activeId.isNotEmpty()) listOf(activeId) else emptyList(),
                raceAll = true,
                forceResolve = true,
                preferCrossPlatform = true,
            )
        }
        PlaybackController.currentResolvedSourceIdProvider = {
            engine.lastWinnerSourceId.ifEmpty { activeId }
        }
        engine.onResolvedSourceChanged = { songKey, resolvedId, resolvedName, resolvedQuality ->
            val curKey = selected?.key ?: PlaybackController.current?.key
            if (curKey.isNullOrEmpty() || songKey == curKey || songKey == matchedFromSongKey) {
                currentResolvedSourceId = resolvedId
                currentResolvedSourceName = resolvedName
                currentActualQuality = resolvedQuality
                if (pendingQualitySwitchKey == songKey && pendingQualitySwitchTarget.isNotEmpty()) {
                    val req = pendingQualitySwitchTarget
                    pendingQualitySwitchKey = ""
                    pendingQualitySwitchTarget = ""
                    val deliveredBucket = com.lxlia.player.model.QualityCatalog.normalizeBucket(
                        if (resolvedId.startsWith("account:")) resolvedId else "lx"
                    )
                    val reqNorm = com.lxlia.player.model.QualityCatalog.normalizeValue(deliveredBucket, req, "128k")
                    val actNorm = com.lxlia.player.model.QualityCatalog.normalizeValue(deliveredBucket, resolvedQuality.ifBlank { reqNorm }, reqNorm)
                    val actLabel = com.lxlia.player.model.QualityCatalog.labelFor(deliveredBucket, actNorm)
                    if (actNorm != reqNorm) {
                        val message = if (deliveredBucket == "hw" && reqNorm == "ultrahd")
                            "华为返回 $actLabel，未启用华为原版的 AI 超高清增强"
                        else "本次实际播放 $actLabel"
                        notify(message, 3200)
                    } else {
                        notify("已切换至 ${com.lxlia.player.model.QualityCatalog.bucketLabel(deliveredBucket)} · $actLabel", 1800)
                    }
                }
            }
        }
        PlaybackController.hasOtherSourceChecker = { excluded ->
            engine.sources.any { it.id !in excluded }
        }
        PlaybackController.previewFallbackResolver = { song, attempt, excludeSourceIds, excludeUrls ->
            val preferCross = attempt >= 1
            val effectiveExcludeIds = when {
                attempt == 0 -> excludeSourceIds.ifEmpty { if (activeId.isNotEmpty()) listOf(activeId) else emptyList() }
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
        PlaybackController.onPreviewRecovered = { tip ->
            viewModelScope.launch(Dispatchers.Main.immediate) { notify(tip, 2800) }
        }
        PlaybackController.onRemotePlayRequest = {
            viewModelScope.launch(Dispatchers.Main.immediate) {
                val song = selected ?: pendingPlayback?.song
                if (song != null) {
                    val rawPos = maxOf(livePositionMs, positionMs, pendingPlayback?.positionMs ?: 0L)
                    playSong(song, queue.ifEmpty { listOf(song) }, rawPos, true, playingFromSearch)
                }
            }
        }
        PlaybackController.onError = { _ ->
            resolving = false
            desiredPlayDuringSwitch = false
            pendingQualitySwitchKey = ""
            pendingQualitySwitchTarget = ""
        }
        PlaybackController.onSourceReady = { song, url ->
            val keyMatches = selected?.key == song.key ||
                matchedFromSongKey == song.key ||
                PlaybackController.current?.key == song.key
            if (keyMatches) {
                playbackUrl = url
                resolving = false
                desiredPlayDuringSwitch = false
                val targetSong = selected ?: song
                if (lyrics.isEmpty() && lyricLoadingKey != targetSong.key && lyricLoadingKey != song.key) {
                    loadLyricsFor(targetSong)
                }
                loadCoverColors(targetSong)
                preResolveNextTrack()
            }
        }
        earMonitor.onStateChanged = { st ->
            viewModelScope.launch(Dispatchers.Main.immediate) {
                earMonitorState = st
            }
        }
        PlaybackController.startSpatialMonitor(app) { st ->
            viewModelScope.launch(Dispatchers.Main.immediate) {
                spatialHardwareStatus = st
                checkHuaweiSpatialRoute()
            }
        }
        viewModelScope.launch {
            kotlinx.coroutines.delay(1200L)
            val accSnap = com.lxlia.player.lx.PlatformAccountsService.status()
            var anyRefreshed = false
            for (provider in listOf("tx", "wy", "kg", "kw")) {
                if (accSnap.accounts[provider]?.loggedIn == true) {
                    runCatching {
                        kotlinx.coroutines.withContext(Dispatchers.IO) {
                            com.lxlia.player.lx.PlatformAccountsService.refreshAccount(provider)
                        }
                    }
                    anyRefreshed = true
                }
            }
            if (anyRefreshed) refreshAccountsStateFromService()
        }
        PlaybackController.onBluetoothAudioChanged = { connected ->
            viewModelScope.launch(Dispatchers.Main.immediate) {
                bluetoothAudioConnected = connected
                checkHuaweiSpatialRoute()
            }
        }
        PlaybackController.startBluetoothMonitor(app)
        bluetoothAudioConnected = PlaybackController.bluetoothAudioConnected
        com.lxlia.player.audio.DesktopLyricsOverlay.init(app)
        com.lxlia.player.audio.DesktopLyricsOverlay.onLockChanged = { locked ->
            viewModelScope.launch(Dispatchers.Main.immediate) {
                mobileDesktopLyricsLocked = locked
                save()
                notify(if (locked) "已锁定桌面歌词（触摸穿透）" else "已解锁桌面歌词", 1600)
            }
        }
        com.lxlia.player.audio.DesktopLyricsOverlay.onCloseRequested = {
            viewModelScope.launch(Dispatchers.Main.immediate) {
                mobileDesktopLyricsEnabled = false
                save()
                notify("桌面歌词已关闭", 1600)
            }
        }
        com.lxlia.player.audio.DesktopLyricsOverlay.onGeometryChanged = { xFrac, yFrac, wFrac, scale ->
            viewModelScope.launch(Dispatchers.Main.immediate) {
                val cleanW = wFrac.coerceIn(
                    com.lxlia.player.audio.DesktopLyricsOverlay.MIN_WIDTH_FRACTION,
                    com.lxlia.player.audio.DesktopLyricsOverlay.MAX_WIDTH_FRACTION,
                )
                mobileDesktopLyricWidth = cleanW
                val maxXFrac = (1f - cleanW + 0.08f).coerceAtLeast(0.08f)
                mobileDesktopLyricX = xFrac.coerceIn(
                    com.lxlia.player.audio.DesktopLyricsOverlay.MIN_X_FRACTION,
                    maxXFrac,
                )
                mobileDesktopLyricY = yFrac.coerceIn(
                    com.lxlia.player.audio.DesktopLyricsOverlay.MIN_Y_FRACTION,
                    com.lxlia.player.audio.DesktopLyricsOverlay.MAX_Y_FRACTION,
                )
                mobileDesktopLyricScale = scale.coerceIn(
                    com.lxlia.player.audio.DesktopLyricsOverlay.MIN_FONT_SCALE,
                    com.lxlia.player.audio.DesktopLyricsOverlay.MAX_FONT_SCALE,
                )
                scheduleSave()
            }
        }
        PlaybackController.isSleepStopAtEnd = { sleepMode == "song" || sleepPendingStop }
        PlaybackController.isRoamActive = { roamMode }
        PlaybackController.onBeforeCompleted = {
            if (sleepMode == "song" || sleepPendingStop) {
                clearSleepTimer(silent = true)
                notify("定时关闭已到，当前歌曲已播完暂停", 2400)
                true
            } else false
        }
        PlaybackController.onRoamAdvance = { step, completed ->
            if (roamMode) {
                if (completed && mode == "单曲循环") {
                    false
                } else {
                    advanceRoam(step, completed = completed)
                    true
                }
            } else {
                false
            }
        }
        PlaybackController.onAutoMixCommit = { nextSong, nextUrl ->
            selected = nextSong
            playbackUrl = nextUrl
            resolving = false
            desiredPlayDuringSwitch = false
            currentResolvedSourceId = autoMixPreloadedSourceId
            currentResolvedSourceName = autoMixPreloadedSourceName
            currentActualQuality = autoMixPreloadedQuality
            autoMixPreloadedSourceId = ""
            autoMixPreloadedSourceName = ""
            autoMixPreloadedQuality = ""
            positionMs = PlaybackController.positionMs
            livePositionMs = positionMs
            lastPositionUiAt = System.currentTimeMillis()
            duration = PlaybackController.durationMs.coerceAtLeast(nextSong.durationMs)
            resetLyricsForSong(nextSong.key)
            coverColors = EMPTY_COLORS()
            autoMixPreloadToken++
            autoMixPreloadInFlight = false
            autoMixPreloadAttempts = 0
            autoMixPreloadKey = ""
            autoMixPreloadRetryAt = 0L
            autoMixTriggeredKey = ""
            currentAutoMixPlan = null
            updateSmartStage(false)
            loadCoverColors(nextSong)
            loadLyricsFor(nextSong)
            refreshAutoMixPlan()
            recentSongs = listOf(nextSong) + recentSongs.filter { it.key != nextSong.key }
            store.saveRecentSongs(Song.listToJson(recentSongs))
            syncPlaybackState()
        }
        PlaybackController.onSongChanged = { song ->
            if (song.key != selected?.key && song.key != matchedFromSongKey) {
                flushListenHabit(completed = false)
                selected = song
                listenTrackSong = song
                listenTrackAccumMs = 0L
                listenTrackLastTickAt = 0L
                listenTrackCommitted = false
                listenTrackScrobbled = false
                playbackUrl = ""
                currentActualQuality = ""
                resolving = true
                // 切歌瞬间同步控制器当前起播位置并清空上一首歌词，同时并发拉取新歌词（#5）
                val initPos = PlaybackController.positionMs.coerceAtLeast(0L)
                positionMs = initPos
                livePositionMs = initPos
                duration = song.durationMs
                resetLyricsForSong(song.key)
                coverColors = EMPTY_COLORS()
                autoMixPreloadToken++
                autoMixPreloadInFlight = false
                autoMixPreloadAttempts = 0
                autoMixPreloadKey = ""
                autoMixPreloadRetryAt = 0L
                autoMixTriggeredKey = ""
                currentAutoMixPlan = null
                updateSmartStage(false)
                loadCoverColors(song)
                loadLyricsFor(song)
                refreshAutoMixPlan()
            }
            syncPlaybackState()
        }
        localMusic.onChange = { songs ->
            localTracks = songs
            val opened = openedPlaylist
            if (opened?.kind == "local") {
                openedPlaylist = opened.copy(songs = songs, songIds = songs.map { it.key }, updatedAt = System.currentTimeMillis())
            }
        }
        localMusic.onError = { error = sanitizeUiError(it) }
        downloads.urlResolver = { song, requestedQuality ->
            val hit = engine.resolveUrlWithMeta(song, forceResolve = true, silent = true, qualityOverride = requestedQuality)
            hit.url to hit.actualQuality.ifBlank { requestedQuality }
        }
        downloads.lyricResolver = { song ->
            val media = runCatching { engine.lyricAndCoverBundle(song, needTranslation = true, needRomaji = false) }.getOrNull()
            if (media == null || media.lines.isEmpty()) "" else buildString {
                if (song.name.isNotBlank()) append("[ti:${song.name}]\n")
                if (song.singer.isNotBlank()) append("[ar:${song.singer}]\n")
                if (song.albumName.isNotBlank()) append("[al:${song.albumName}]\n")
                fun fmtTag(ms: Long): String {
                    val m = (ms.coerceAtLeast(0L) / 60000L).toString().padStart(2, '0')
                    val s = ((ms.coerceAtLeast(0L) % 60000L) / 1000L).toString().padStart(2, '0')
                    val cs = ((ms.coerceAtLeast(0L) % 1000L) / 10L).toString().padStart(2, '0')
                    return "[$m:$s.$cs]"
                }
                val transMap = media.translation.associateBy { it.timeMs / 250L }
                for (line in media.lines) {
                    val txt = line.text.trim()
                    if (txt.isEmpty()) continue
                    val tag = fmtTag(line.timeMs)
                    append(tag).append(txt).append('\n')
                    val tr = (transMap[line.timeMs / 250L] ?: transMap[line.timeMs / 250L - 1L] ?: transMap[line.timeMs / 250L + 1L])?.text?.trim().orEmpty()
                    if (tr.isNotEmpty() && tr != txt) {
                        append(tag).append(tr).append('\n')
                    }
                }
            }.trim()
        }
        downloads.onError = { detail ->
            val clean = sanitizeUiError(detail)
            error = clean
            notify(clean, 3000)
        }
        downloads.onChange = { items ->
            val prevById = HashMap<String, com.lxlia.player.lx.MusicDownload>(downloadItems.size * 2)
            for (old in downloadItems) prevById[old.id] = old
            var stateChanged = items.size != downloadItems.size
            for (item in items) {
                val previous = prevById[item.id]
                if (previous == null || previous.state != item.state || previous.publicUri != item.publicUri) {
                    stateChanged = true
                }
                if (item.state == "complete" && previous != null && previous.state != "complete") {
                    localMusic.unmarkDismissedDownloads(listOf(item.song.key))
                    notify("下载完成：${item.song.name}", 2200)
                }
            }
            val now = System.currentTimeMillis()
            if (stateChanged || now - lastDownloadUiAt >= 500L) {
                lastDownloadUiAt = now
                downloadItems = items
            }
            if (stateChanged) {
                val completed = items.filter { it.state == "complete" }.map {
                    com.lxlia.player.lx.DownloadTrack(it.song, it.path, downloads.readLyricText(it))
                }
                val signature = completed.map { "${it.path}|${it.lyric.length}" }
                if (completed.isNotEmpty() && signature != adoptedDownloads) {
                    adoptedDownloads = signature
                    localMusic.adoptDownloads(completed)
                    localTracks = localMusic.songs()
                }
            }
        }
        downloadItems = downloads.items()
        localTracks = localMusic.songs()
        viewModelScope.launch { initialize() }
    }

    private fun EMPTY_COLORS() = EMPTY_COVER_COLORS

    private fun handlePlaybackState(state: String) {
        playing = state == "playing"
        if (playing) resolving = false
        duration = PlaybackController.durationMs
        if (state == "playing") {
            listenTrackLastTickAt = System.currentTimeMillis()
            selected?.let { song ->
                if (listenTrackSong?.key != song.key) {
                    flushListenHabit(completed = false)
                    listenTrackSong = song
                    listenTrackAccumMs = 0L
                    listenTrackCommitted = false
                    listenTrackScrobbled = false
                }
                val dislikedSet = dislikedKeys.toSet()
                val blockedNorms = blockedArtists.map { com.lxlia.player.lx.HomeFeedApi.normArtistToken(it) }.filter { it.isNotEmpty() }.toSet()
                if (!com.lxlia.player.lx.HomeFeedApi.isSongHidden(song, dislikedSet, blockedNorms)) {
                    recentSongs = listOf(song) + recentSongs.filter { it.key != song.key }
                    store.saveRecentSongs(Song.listToJson(recentSongs))
                }
                refreshPersonalizationIfNeeded()
            }
        } else {
            val now = System.currentTimeMillis()
            if (listenTrackLastTickAt > 0L) {
                listenTrackAccumMs += (now - listenTrackLastTickAt).coerceIn(0L, 10_000L)
                listenTrackLastTickAt = 0L
            }
            if (state == "completed") {
                flushListenHabit(completed = true)
            }
        }
        if (state == "playing" || state == "paused") savePlayback(true)
        syncPlaybackState()
    }

    internal fun recordArtistHabit(singer: String, delta: Double) {
        if (singer.isBlank() || delta == 0.0) return
        val now = System.currentTimeMillis()
        for (name in com.lxlia.player.lx.HomeFeedApi.splitArtists(singer)) {
            val prev = artistHabitScores[name]
            val decayed = if (prev != null) {
                val ageMs = (now - prev.second).coerceAtLeast(0L).toDouble()
                prev.first * kotlin.math.exp(-ageMs / (21.0 * 86_400_000.0))
            } else 0.0
            artistHabitScores[name] = (decayed + delta).coerceIn(-25.0, 60.0) to now
        }
        if (artistHabitScores.size > 200) {
            val keep = artistHabitScores.entries
                .sortedByDescending { kotlin.math.abs(it.value.first) + (it.value.second / 1e13) }
                .take(160)
            artistHabitScores.clear()
            keep.forEach { artistHabitScores[it.key] = it.value }
        }
    }

    internal fun currentArtistHabitScores(): Map<String, Double> {
        if (artistHabitScores.isEmpty()) return emptyMap()
        val now = System.currentTimeMillis()
        val out = linkedMapOf<String, Double>()
        artistHabitScores.forEach { (artist, pair) ->
            val ageMs = (now - pair.second).coerceAtLeast(0L).toDouble()
            val v = pair.first * kotlin.math.exp(-ageMs / (21.0 * 86_400_000.0))
            if (kotlin.math.abs(v) >= 0.08) out[artist] = v
        }
        return out
    }

    private fun reportListenTime(song: Song, dur: Long, completed: Boolean) {
        val played = listenTrackAccumMs
        if (listenTrackScrobbled || played < (if (completed) 15_000L else 30_000L)) return
        listenTrackScrobbled = true
        if (!accountsStatus.settings.scrobbleEnabled) return
        viewModelScope.launch {
            runCatching { com.lxlia.player.lx.PlatformAccountsService.reportPlayback(song, played, dur, completed) }
        }
    }

    internal fun flushListenHabit(completed: Boolean) {
        val song = listenTrackSong ?: return
        val now = System.currentTimeMillis()
        if (listenTrackLastTickAt > 0L) {
            listenTrackAccumMs += (now - listenTrackLastTickAt).coerceIn(0L, 10_000L)
            listenTrackLastTickAt = 0L
        }
        val dur = maxOf(duration, song.durationMs)
        val listened = if (completed) maxOf(listenTrackAccumMs, dur) else listenTrackAccumMs
        val ratio = if (dur > 0L) listened.toDouble() / dur.toDouble() else 0.0
        val isComplete = completed || ratio >= 0.65 || listened >= 90_000L
        reportListenTime(song, dur, completed)
        if (listenTrackCommitted) return
        val isEarlySkip = !isComplete && listened in 1_500L..19_999L && dur > 45_000L && ratio < 0.22
        val delta = when {
            isComplete -> 3.6
            isEarlySkip -> -1.8
            listened >= 30_000L -> 1.2
            else -> 0.0
        }
        if (delta != 0.0) {
            listenTrackCommitted = true
            recordArtistHabit(song.singer, delta)
            if (isEarlySkip) {
                recordSkippedSong48h(song)
                pruneRoamPoolForArtist(song.singer)
            }
            habitDirtyEvents++
            if (habitDirtyEvents >= 3 && hostReady && storeReady) {
                refreshPersonalizationIfNeeded(force = true)
            }
            if (storeReady) scheduleSave(1200L)
        }
    }

    private fun handlePlaybackTime(time: Long) {
        // 切歌解析期间忽略旧歌残余回调，避免进度条短暂跳回上一首位置（#5）；若控制器已实际在播则自愈清理 resolving。
        if (resolving) {
            if (PlaybackController.playing && !PlaybackController.isResolving) {
                resolving = false
                playing = true
                if (playbackUrl.isEmpty() && PlaybackController.currentUrl.isNotEmpty()) {
                    playbackUrl = PlaybackController.currentUrl
                }
            } else {
                return
            }
        }
        livePositionMs = time
        val now = System.currentTimeMillis()
        if (playing) {
            if (listenTrackLastTickAt > 0L) {
                listenTrackAccumMs += (now - listenTrackLastTickAt).coerceIn(0L, 2_500L)
            }
            listenTrackLastTickAt = now
            val dur = maxOf(duration, selected?.durationMs ?: 0L)
            listenTrackSong?.let { reportListenTime(it, dur, false) }
            if (!listenTrackCommitted && (listenTrackAccumMs >= 90_000L || (dur > 30_000L && listenTrackAccumMs >= (dur * 0.65).toLong()))) {
                flushListenHabit(completed = false)
            }
        }
        if (now - lastPositionUiAt >= if (showPlayer || roamIpodMode) 200 else 1000) {
            lastPositionUiAt = now
            positionMs = time
        }
        pushSoundfieldPlaybackMeta(force = false)
        val current = PlaybackController.durationMs
        if (current != duration) duration = current
        tickAutoMix(time, current)
        if (now - lastPlaybackSave > 5000) savePlayback()
    }

    internal fun syncPlaybackState() {
        if (soundfieldState.mode == "slave") return
        queue = PlaybackController.queue
        mode = PlaybackController.mode
        val ctrlCur = PlaybackController.current
        if (ctrlCur != null && (PlaybackController.playing || PlaybackController.isResolving || selected == null || ctrlCur.key == selected?.key)) {
            selected = ctrlCur
        }
        playing = PlaybackController.playing && (ctrlCur?.key == selected?.key || (matchedFromSongKey.isNotEmpty() && ctrlCur?.key == matchedFromSongKey))
        playbackUrl = PlaybackController.currentUrl
        if (PlaybackController.playing || playbackUrl.isNotEmpty() || !PlaybackController.isResolving) resolving = false
        pushSoundfieldPlaybackMeta(force = true)
        scheduleLanPlaybackAnnounce(force = false)
    }

    // ---- 初始化 ----

    private suspend fun initialize() {
        deviceId = store.loadDeviceId()
        deviceName = android.os.Build.MODEL ?: "Android"
        loadTrustedCircle()
        val server = com.lxlia.player.lx.LanSyncServer()
        lanSyncServer = server
        server.setIdentity(deviceId, deviceName)
        server.autoSyncEnabled = { lanAutoSync }
        server.verifyTrust = { peerId, token -> verifyTrustedPeer(peerId, token) }
        server.onAcceptVouch = { _, introduced -> handleIncomingVouch(introduced) }
        server.onUnpair = { peerId ->
            viewModelScope.launch { removeTrustedLocal(peerId) }
        }
        server.onAutoPlaylists = { peerId, peerName, peerDigest, incomingLists ->
            applyIncomingAutoPlaylists(peerId, peerName, peerDigest, incomingLists)
        }
        val pullReceiver = com.lxlia.player.lx.LanPullReceiver(deviceId, server)
        lanDiscovery = com.lxlia.player.lx.LanDiscovery(deviceId, deviceName)
        server.onPeerAnnounce = { parsed, remoteIp ->
            lanDiscovery?.injectPeer(parsed, remoteIp, replyUdp = true)
        }
        server.onHandoffClaim = { claim -> handleIncomingLanHandoffClaim(claim) }
        lanDiscovery?.pullRequests = { lanSyncServer?.pullRequests() ?: org.json.JSONArray() }
        lanDiscovery?.autoSyncProvider = { lanAutoSync }
        lanDiscovery?.syncDigestProvider = { com.lxlia.player.lx.computeSyncDigest(playlists) }
        lanDiscovery?.playbackProvider = { buildLocalLanPlaybackSummary() }
        lanDiscovery?.onHandoffClaimUdp = { claim ->
            viewModelScope.launch { handleIncomingLanHandoffClaim(claim) }
        }
        lanDiscovery?.onDevices = { list ->
            viewModelScope.launch {
                devices = list
                refreshLanHandoffCandidate()
                syncTrustedDisplayNames(list)
                flushPendingVouches()
                if (lanAutoSync && storeReady) {
                    scheduleAutoSyncReconcile(delayMs = 300L, forceLocalPush = false)
                }
            }
            list.forEach { device -> device.pullRequests.forEach { requestId ->
                viewModelScope.launch(Dispatchers.IO) {
                    runCatching { pullReceiver.receive(device, requestId) }
                        .onFailure { withContext(Dispatchers.Main) { message = "同步接收失败：${it.message}" } }
                }
            } }
        }
        runCatching {
            val startedPort = withContext(Dispatchers.IO) {
                val port = lanSyncServer?.start() ?: 0
                lanDiscovery?.port = port
                lanDiscovery?.start(app)
                port
            }
            lanPort = startedPort
            localLanIp = withContext(Dispatchers.IO) { com.lxlia.player.lx.LanDiscovery.localIpv4() }
        }.onFailure { message = "局域网同步启动失败：${it.message}" }
        com.lxlia.player.audio.SoundfieldEngine.init(
            context = app,
            deviceId = { deviceId },
            deviceName = { deviceName },
            devices = { devices },
            httpPort = { lanPort },
            trustTokenFor = { peerId -> trustedMap[peerId]?.token ?: "" },
            verifyTrust = { peerId, token -> verifyTrustedPeer(peerId, token) },
            onState = { snap ->
                viewModelScope.launch {
                    val prevMode = soundfieldState.mode
                    soundfieldState = snap
                    if (prevMode != snap.mode) refreshLanHandoffCandidate()
                    if (snap.mode == "slave") {
                        if (prevMode != "slave") {
                            notify("已加入多设备声场 · 点击播放页右上角可随时调节", 2600)
                        }
                        syncPeerPlayerFromSoundfield(snap)
                    } else if (prevMode == "slave") {
                        exitPeerPlayerFromSoundfield()
                    }
                }
            },
            onPauseLocal = { viewModelScope.launch { if (playing) PlaybackController.pause() } },
            onBarrierHold = { wantPlaying, _ ->
                viewModelScope.launch {
                    sfBarrierCommitJob?.cancel()
                    if (wantPlaying && playing) {
                        sfBarrierHoldActive = true
                        PlaybackController.pause()
                    }
                }
            },
            onBarrierCommit = { wantPlaying, targetPosMs, startAtMasterMs ->
                viewModelScope.launch {
                    sfBarrierCommitJob?.cancel()
                    if (!wantPlaying) {
                        sfBarrierHoldActive = false
                        return@launch
                    }
                    val releaseAt = startAtMasterMs - com.lxlia.player.audio.SoundfieldMath.TARGET_LEAD_MS
                    val waitMs = (releaseAt - System.currentTimeMillis()).coerceAtLeast(0L)
                    sfBarrierCommitJob = viewModelScope.launch {
                        if (waitMs > 0L) kotlinx.coroutines.delay(waitMs)
                        sfBarrierHoldActive = false
                        if (kotlin.math.abs(PlaybackController.positionMs - targetPosMs) > 90L) {
                            PlaybackController.seek(targetPosMs)
                        }
                        if (!PlaybackController.playing) {
                            PlaybackController.resume()
                        }
                        playing = true
                        syncPlaybackState()
                        pushSoundfieldPlaybackMeta(force = true, fromBarrier = true)
                    }
                }
            },
            onRemoteCmd = { action, op, posMs, song ->
                viewModelScope.launch {
                    if (action == "playback") {
                        when (op) {
                            "toggle" -> togglePlayback()
                            "play" -> if (!playing) togglePlayback()
                            "pause" -> if (playing) togglePlayback()
                            "seek" -> seek(posMs)
                            "next" -> advance(1)
                            "prev" -> advance(-1)
                        }
                    } else if (action == "play-song" && song != null) {
                        playSong(song, queue.ifEmpty { listOf(song) }, preserveQueue = true, fromSoundfieldRemote = true)
                    }
                }
            },
        )
        lanSsid = lanDiscovery?.ssid ?: ""
        lanSyncServer?.onSoundfieldLyrics = { com.lxlia.player.audio.SoundfieldEngine.getLeaderLyricsPayload() }
        lanSyncServer?.onIncomingChanged = {
            viewModelScope.launch {
                if (!applying) {
                    val request = lanSyncServer?.pollIncoming()
                    if (request?.id != incoming?.id) {
                        incoming = request
                    }
                }
            }
        }

        val data = store.loadAppData()
        settings = parseSettings(data.settingsJson)
        // 深链或接续已经设置了待播快照时，磁盘里的旧快照不能覆盖它。
        if (pendingPlayback == null) store.loadPlaybackSnapshot().takeIf { it.isNotEmpty() }?.let { json ->
            runCatching {
                val snapshot = PlaybackSnapshot.fromJson(JSONObject(json))
                if (snapshot != null) {
                    pendingPlayback = snapshot
                    selected = snapshot.song
                    queue = snapshot.queue
                    positionMs = snapshot.positionMs
                    livePositionMs = snapshot.positionMs
                    duration = snapshot.song.durationMs
                    PlaybackController.restoreSnapshot(snapshot.song, snapshot.queue, snapshot.positionMs)
                    loadCoverColors(snapshot.song)
                }
            }
        }
        restoreSettings()

        // 播放服务比 Activity 活得久：从通知/桌面重新进来时以控制器为准，
        // 否则底栏会回到旧快照，播放键还会把正在响的歌误判成暂停。
        if (PlaybackController.current != null) {
            pendingPlayback = null
            syncPlaybackState()
            positionMs = PlaybackController.positionMs
            livePositionMs = positionMs
            duration = PlaybackController.durationMs.coerceAtLeast(selected?.durationMs ?: 0)
            playing = PlaybackController.playing
        }
        // 先渲染上次的首页快照，网络刷新在后台替换，避免冷启动长时间空白。
        store.loadHomeCache("all").takeIf { it.isNotEmpty() }?.let { cached ->
            val parsed = HomeFeed.fromJson(cached)
            if (parsed != null && parsed.charts.firstOrNull()?.parts?.isNotEmpty() == true) {
                homeFeed = com.lxlia.player.lx.HomeFeedApi.filterFeed(parsed, dislikedKeys.toSet(), blockedArtists)
            }
        }
        val loadedPlaylists = parsePlaylists(data.playlistsJson)
        playlists = if (loadedPlaylists.none { it.isFavorite }) {
            listOf(createPlaylist("我的收藏", true)) + loadedPlaylists
        } else {
            loadedPlaylists
        }
        sources = uniqueSyncSources(SyncSourcePayload.listFromJson(data.sourcesJson))
        recentSongs = Song.listFromJson(store.loadRecentSongs())
        if (sources.isEmpty() && data.sourceScript.isNotEmpty()) {
            sources = listOf(engine.sourceFromScript(data.sourceScript))
        }
        var restoredActiveId = data.activeSourceId
        val privateHash = com.lxlia.player.BuildConfig.PRIVATE_TEST_SOURCES_SHA256
        if (privateHash.isNotEmpty() && settings[com.lxlia.player.core.PrivateTestSources.SEEDED_SETTING] != privateHash) {
            val personal = withContext(Dispatchers.IO) { com.lxlia.player.core.PrivateTestSources.read(app) }
            if (personal != null) {
                // Add missing sources once, preserving imported sources, the active
                // selection and all playlists/settings when installing an update.
                val hadSources = sources.isNotEmpty()
                val existingIds = sources.map { it.id }.toSet()
                sources = uniqueSyncSources(sources + personal.sources.filterNot { it.id in existingIds })
                if (!hadSources && restoredActiveId.isEmpty()) restoredActiveId = personal.activeId
                settings[com.lxlia.player.core.PrivateTestSources.SEEDED_SETTING] = privateHash
            }
        }
        engine.restore(sources, restoredActiveId.ifEmpty { sources.firstOrNull()?.id.orEmpty() }, quality, qualityPrefs)
        engine.onSourcesChanged = {
            sources = engine.sources
            activeId = engine.activeId
            sourceReady = engine.ready
        }
        engine.onPersist = { save() }
        engine.onMessage = { notify(it, 2500) }
        engine.onError = { _ -> }
        engine.onTrackAutoMatched = { original, matched ->
            viewModelScope.launch(Dispatchers.Main.immediate) {
                persistAutoMatchedSong(original, matched)
            }
        }
        sourceReady = engine.ready
        activeId = engine.activeId
        storeReady = true
        save()
        if (lanAutoSync) {
            viewModelScope.launch(Dispatchers.IO) { runCatching { lanDiscovery?.announceNow() } }
            scheduleAutoSyncReconcile(delayMs = 500L, forceLocalPush = true)
        }
        restorePlaybackIfReady()
    }

    internal var backGuardUntil = 0L

    private fun parseSettings(json: String): MutableMap<String, Any> {
        val map = mutableMapOf<String, Any>()
        runCatching {
            val objectJson = JSONObject(json)
            objectJson.keys().forEach { key -> map[key] = objectJson.get(key) }
        }
        return map
    }

    internal fun restoreSettings() {
        val rawLyrics = settings["lxmine_lyrics"] as? String ?: runCatching {
            (settings["lxmine_lyrics"] as? JSONObject)?.toString()
        }.getOrNull()
        var loadedPrefs = LyricPreferences.fromJson(rawLyrics)
        val hasScaleInJson = runCatching { rawLyrics != null && JSONObject(rawLyrics).has("lyricScale") }.getOrDefault(false)
        if (!hasScaleInJson) {
            (settings["lxmine_lyric_scale"] as? Number)?.toFloat()?.takeIf { it.isFinite() }?.let {
                loadedPrefs = loadedPrefs.copy(lyricScale = it.coerceIn(0.55f, 1.50f))
            }
        }
        lyricPrefs = loadedPrefs
        settings["lxmine_lyrics"] = lyricPrefs.toJson().toString()
        settings["lxmine_lyric_scale"] = Math.round(lyricPrefs.lyricScale * 100.0) / 100.0
        updateStageTranslations()
        resumeOnStartup = settings["lxmine_resume_on_startup"] == true
        downloadSyncLyrics = settings["lxmine_download_sync_lyrics"] == true
        downloads.syncLyricsEnabled = downloadSyncLyrics
        allowLandscapeWhenLocked = (settings["lxmine_allow_landscape_when_locked"] as? Boolean)
            ?: (settings["lxmine_allow_landscape_locked"] as? Boolean)
            ?: true
        mixWithOthers = settings["lxmine_mix_with_others"] == true
        com.lxlia.player.audio.PlaybackController.setMixWithOthers(mixWithOthers)
        refreshAlgoOnDoubleTap = (settings["lxmine_refresh_algo_double_tap"] as? Boolean) ?: true
        lanAutoSync = settings["lxmine_lan_auto_sync"] == true
        lanHandoffEnabled = (settings["lxmine_lan_handoff_island"] as? Boolean) ?: true
        systemHandoff = settings["lxmine_handoff_presentation"] == "system"
        handoffNoticeBlocked = systemHandoff && !handoffNotice.available()
        (settings["lxmine_island_prefs"] as? JSONObject)?.let { obj ->
            val rawAlign = obj.optString("align", "auto")
            islandAlign = if (rawAlign in listOf("left", "center", "right")) rawAlign else "auto"
            islandWidthDelta = obj.optInt("widthDelta", 0).coerceIn(-40, 120)
            islandHeightDelta = obj.optInt("heightDelta", 0).coerceIn(-8, 24)
            islandOffsetX = obj.optInt("offsetX", 0).coerceIn(-80, 80)
            islandOffsetY = obj.optInt("offsetY", 0).coerceIn(-16, 40)
        }
        refreshLanHandoffCandidate()
        lanManualTarget = (settings["lxmine_lan_manual_target"] as? String).orEmpty()
        appearance = (settings["lxmine_appearance"] as? String)?.takeIf { it in listOf("dark", "light", "system") } ?: "system"
        startupAnimation = false
        intro = false
        (settings["lxlia_search_history"] as? JSONArray)?.let { array ->
            val list = mutableListOf<String>()
            for (index in 0 until array.length()) array.optString(index).takeIf { it.isNotEmpty() }?.let(list::add)
            searchHistory = list.take(10)
        }
        (settings["lxlia_audio_quality"] as? String)?.takeIf { it in listOf("128k", "320k", "flac", "flac24bit") }?.let { quality = it }
        val loadedQPrefs = mutableMapOf<String, String>()
        (settings["lxmine_quality_prefs"] as? JSONObject)?.let { obj ->
            obj.keys().forEach { k ->
                obj.optString(k).takeIf { it.isNotBlank() }?.let { v -> loadedQPrefs[k] = v }
            }
        }
        qualityPrefs = com.lxlia.player.model.QualityCatalog.normalizePrefs(loadedQPrefs, quality)
        engine.setQualityPrefs(qualityPrefs)
        (settings["lxmine_smart_stage_cache"] as? String)?.takeIf { it.isNotBlank() }?.let { raw ->
            runCatching {
                val obj = JSONObject(raw)
                smartStageCacheSig = obj.optString("sig")
                smartStageCacheMap.clear()
                obj.optJSONObject("choices")?.let { mapObj ->
                    mapObj.keys().forEach { k ->
                        mapObj.optString(k).takeIf { it.isNotEmpty() }?.let { v -> smartStageCacheMap[k] = v }
                    }
                }
            }
        }
        (settings["lxlia_native_style"] as? String)?.takeIf { com.lxlia.player.model.MINE_RADIO_MODES.any { mode -> mode.id == it } }?.let {
            restoringSettings = true
            try { styleName = it } finally { restoringSettings = false }
        }
        (settings["lxmine_stage_bg_opacity"] as? Number)?.toFloat()?.let { stageBgOpacity = it.coerceIn(0f, 1f) }
        (settings["lxmine_stage_bg_mode"] as? String)?.let { stageBgMode = normalizeBgMode(it) }
        (settings["lxmine_stage_bg_blur"] as? Number)?.toInt()?.let { stageBgBlur = it.coerceIn(0, 24) }
        (settings["lxmine_stage_bg_scale"] as? Number)?.toFloat()?.takeIf { it.isFinite() }?.let { stageBgScale = it.coerceIn(1.0f, 1.6f) }
        (settings["lxmine_page_bg_opacity"] as? Number)?.toFloat()?.let { pageBgOpacity = it.coerceIn(0.10f, 0.85f) }
        (settings["lxmine_page_bg_mode"] as? String)?.let { pageBgMode = normalizeBgMode(it) }
        (settings["lxmine_page_bg_blur"] as? Number)?.toInt()?.let { pageBgBlur = it.coerceIn(0, 24) }
        (settings["lxmine_page_bg_scale"] as? Number)?.toFloat()?.takeIf { it.isFinite() }?.let { pageBgScale = it.coerceIn(1.0f, 1.6f) }
        loadCustomStageBgImage()
        loadCustomPageBgImage()
        autoMixEnabled = settings["lxmine_automix"] == true
        playPauseFadeEnabled = settings["lxmine_play_pause_fade"] != false
        PlaybackController.playPauseFadeEnabled = playPauseFadeEnabled
        stageResetCameraOnSong = settings["lxmine_stage_reset_camera"] != false
        bluetoothCarLyricsEnabled = settings["lxmine_bt_car_lyrics"] == true
        bluetoothCarLyricsMode = com.lxlia.player.audio.BluetoothCarLyrics.normalizeMode(
            settings["lxmine_bt_car_lyrics_mode"] as? String
        )
        PlaybackController.setBluetoothCarLyrics(bluetoothCarLyricsEnabled, bluetoothCarLyricsMode)
        mobileDesktopLyricsEnabled = settings["lxmine_mobile_desktop_lyrics"] == true
        mobileDesktopLyricsLocked = settings["lxmine_mobile_desktop_lyrics_locked"] == true
        (settings["lxmine_mobile_desktop_lyric_size"] as? Number)?.toFloat()?.takeIf { it.isFinite() }?.let {
            mobileDesktopLyricScale = it.coerceIn(
                com.lxlia.player.audio.DesktopLyricsOverlay.MIN_FONT_SCALE,
                com.lxlia.player.audio.DesktopLyricsOverlay.MAX_FONT_SCALE,
            )
        }
        (settings["lxmine_mobile_desktop_lyric_lines"] as? Number)?.toInt()?.let {
            mobileDesktopLyricLines = if (it >= 2) 2 else 1
        }
        mobileDesktopLyricShowTranslation = settings["lxmine_mobile_desktop_lyric_show_translation"] != false
        mobileDesktopLyricShowRomaji = settings["lxmine_mobile_desktop_lyric_show_romaji"] != false
        val validDesktopModes = setOf("cover-solid", "cover-gradient", "custom-solid", "custom-gradient")
        val savedDesktopMode = (settings["lxmine_mobile_desktop_lyric_color_mode"] as? String)?.takeIf { it in validDesktopModes }
        mobileDesktopLyricColorMode = savedDesktopMode ?: "cover-gradient"
        (settings["lxmine_mobile_desktop_lyric_color"] as? String)?.takeIf { Regex("^#[0-9a-fA-F]{6}$").matches(it) }?.let {
            if (savedDesktopMode != null || !it.equals("#22C55E", ignoreCase = true)) {
                mobileDesktopLyricColor = it
            }
        }
        (settings["lxmine_mobile_desktop_lyric_color2"] as? String)?.takeIf { Regex("^#[0-9a-fA-F]{6}$").matches(it) }?.let {
            mobileDesktopLyricColor2 = it
        }
        (settings["lxmine_mobile_desktop_lyric_w"] as? Number)?.toFloat()?.takeIf { it.isFinite() }?.let {
            mobileDesktopLyricWidth = it.coerceIn(
                com.lxlia.player.audio.DesktopLyricsOverlay.MIN_WIDTH_FRACTION,
                com.lxlia.player.audio.DesktopLyricsOverlay.MAX_WIDTH_FRACTION,
            )
        }
        (settings["lxmine_mobile_desktop_lyric_x"] as? Number)?.toFloat()?.takeIf { it.isFinite() }?.let {
            val maxXFrac = (1f - mobileDesktopLyricWidth + 0.08f).coerceAtLeast(0.08f)
            mobileDesktopLyricX = it.coerceIn(
                com.lxlia.player.audio.DesktopLyricsOverlay.MIN_X_FRACTION,
                maxXFrac,
            )
        }
        (settings["lxmine_mobile_desktop_lyric_y"] as? Number)?.toFloat()?.takeIf { it.isFinite() }?.let {
            mobileDesktopLyricY = it.coerceIn(
                com.lxlia.player.audio.DesktopLyricsOverlay.MIN_Y_FRACTION,
                com.lxlia.player.audio.DesktopLyricsOverlay.MAX_Y_FRACTION,
            )
        }
        if (mobileDesktopLyricsEnabled && !com.lxlia.player.audio.DesktopLyricsOverlay.canDrawOverlays(app)) {
            mobileDesktopLyricsEnabled = false
        }
        syncDesktopLyricsOverlay()
        sleepFinishSong = settings["lxmine_sleep_finish_song"] == true
        (settings["lxmine_disliked_keys"] as? JSONArray)?.let { arr ->
            val list = mutableListOf<String>()
            for (i in 0 until arr.length()) arr.optString(i).takeIf { it.isNotEmpty() }?.let(list::add)
            dislikedKeys = list.distinct()
        }
        (settings["lxmine_blocked_artists"] as? JSONArray)?.let { arr ->
            val list = mutableListOf<String>()
            val seen = mutableSetOf<String>()
            for (i in 0 until arr.length()) {
                val raw = arr.optString(i).trim()
                val norm = com.lxlia.player.lx.HomeFeedApi.normArtistToken(raw)
                if (raw.isNotEmpty() && norm.isNotEmpty() && seen.add(norm)) list.add(raw)
            }
            blockedArtists = list
        }
        val rawHabits = settings["lxmine_artist_habits"] as? String
            ?: (settings["lxmine_artist_habits"] as? JSONObject)?.toString()
        if (!rawHabits.isNullOrBlank()) {
            runCatching {
                val obj = JSONObject(rawHabits)
                artistHabitScores.clear()
                obj.keys().forEach { artist ->
                    val entry = obj.optJSONObject(artist)
                    if (entry != null) {
                        val s = entry.optDouble("s", Double.NaN)
                        val t = entry.optLong("t", System.currentTimeMillis())
                        if (s.isFinite()) artistHabitScores[artist] = s to t
                    }
                }
            }
        }
        val rawFx = settings["lxmine_audio_fx"] as? String ?: (settings["lxmine_audio_fx"] as? JSONObject)?.toString()
        if (!rawFx.isNullOrBlank()) {
            runCatching {
                val obj = JSONObject(rawFx)
                val bands = mutableListOf<Int>()
                obj.optJSONArray("customBands")?.let { arr ->
                    for (i in 0 until minOf(5, arr.length())) bands.add(arr.optInt(i, 0).coerceIn(-12, 12))
                }
                while (bands.size < 5) bands.add(0)
                audioFx = com.lxlia.player.audio.AudioFxConfig(
                    preset = obj.optString("preset", "off"),
                    customBands = bands,
                    spatial = obj.optBoolean("spatial", false),
                    reverb = obj.optString("reverb", "none").takeIf { it in listOf("none", "small", "hall") } ?: "none",
                    spatialMode = obj.optString("spatialMode", "system").takeIf { it in listOf("off", "system", "binaural") } ?: "system",
                )
            }
        }
        if (qualityPrefs["hw"] == "spatial" && (audioFx.spatial || audioFx.spatialMode != "off" ||
                !com.lxlia.player.audio.HuaweiSpatialOutput.ready(app))) {
            qualityPrefs = qualityPrefs + ("hw" to "flac")
            engine.setQualityPrefs(qualityPrefs)
        }
        PlaybackController.setAudioFx(audioFx)
        (settings["lxlia_play_mode"] as? String)?.takeIf { it in PlaybackController.modeValues }?.let {
            mode = it
            PlaybackController.setMode(it)
        }
        (settings["lxmine_home_platform"] as? String)?.takeIf { it in listOf("wy", "tx", "kw", "kg") }?.let { homePlatform = it }
        (settings["lxlia_lyric_offset"] as? Number)?.toLong()?.let { lyricOffset = it.coerceIn(-10000, 10000) }
        // 曲库拼贴只随机一次：种子落设置，之后每次启动复用同一排列。
        (settings["lxmine_mosaic_seed"] as? Number)?.toLong()?.takeIf { it > 0 }?.let { libraryMosaicSeed = it.toInt() }
        if (libraryMosaicSeed == 0) {
            libraryMosaicSeed = (1..Int.MAX_VALUE - 1).random()
            settings["lxmine_mosaic_seed"] = libraryMosaicSeed
            if (storeReady) save()
        }
        libraryViewMode = if (settings["lxmine_library_view_mode_v2"] == true) {
            if (settings["lxmine_library_view_mode"] == "mosaic") "mosaic" else "list"
        } else {
            settings["lxmine_library_view_mode_v2"] = true
            "list"
        }
        (settings["lxmine_library_order"] as? JSONArray)?.let { arr ->
            val list = mutableListOf<String>()
            for (i in 0 until arr.length()) arr.optString(i).takeIf { it.isNotEmpty() }?.let(list::add)
            libraryOrder = list.distinct()
        }
        (settings["lxmine_hidden_home_sections"] as? JSONArray)?.let { arr ->
            val list = mutableListOf<String>()
            for (i in 0 until arr.length()) arr.optString(i).takeIf { it.isNotEmpty() }?.let(list::add)
            hiddenHomeSections = list.distinct()
        }
        val rawShapes = settings["lxmine_library_shapes"] as? String
            ?: (settings["lxmine_library_shapes"] as? JSONObject)?.toString()
        if (!rawShapes.isNullOrBlank()) {
            runCatching {
                val obj = JSONObject(rawShapes)
                val map = linkedMapOf<String, String>()
                obj.keys().forEach { k ->
                    obj.optString(k).takeIf { it.isNotEmpty() }?.let { v -> map[k] = v }
                }
                libraryShapes = map
            }
        }
        PlaybackController.setLyricOffset(lyricOffset)
    }

    private fun stageBgFile(): java.io.File = java.io.File(app.filesDir, "custom_stage_bg.jpg")

    private fun loadCustomStageBgImage() {
        val file = stageBgFile()
        if (!file.exists() || file.length() <= 0L) return
        viewModelScope.launch(Dispatchers.IO) {
            try {
                val bytes = file.readBytes()
                val b64 = android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP)
                withContext(Dispatchers.Main) {
                    stageBgImagePath = file.absolutePath
                    stageBgDataUrl = "data:image/jpeg;base64,$b64"
                }
            } catch (_: Throwable) {}
        }
    }

    fun updateStageBgOpacity(value: Float) {
        stageBgOpacity = value.coerceIn(0f, 1f)
        scheduleSave()
    }

    fun updateStageBgMode(value: String) {
        stageBgMode = normalizeBgMode(value)
        save()
    }

    fun updateStageBgBlur(value: Int) {
        stageBgBlur = value.coerceIn(0, 24)
        scheduleSave()
    }

    fun updateStageBgScale(value: Float) {
        stageBgScale = value.coerceIn(1.0f, 1.6f)
        scheduleSave()
    }

    private fun applyExifOrientation(raw: ByteArray, bmp: android.graphics.Bitmap): android.graphics.Bitmap {
        val orientation = runCatching {
            android.media.ExifInterface(java.io.ByteArrayInputStream(raw))
                .getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, android.media.ExifInterface.ORIENTATION_NORMAL)
        }.getOrDefault(android.media.ExifInterface.ORIENTATION_NORMAL)
        val matrix = android.graphics.Matrix()
        when (orientation) {
            android.media.ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            android.media.ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            android.media.ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            android.media.ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.preScale(-1f, 1f)
            android.media.ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.preScale(1f, -1f)
            android.media.ExifInterface.ORIENTATION_TRANSPOSE -> { matrix.postRotate(90f); matrix.preScale(-1f, 1f) }
            android.media.ExifInterface.ORIENTATION_TRANSVERSE -> { matrix.postRotate(270f); matrix.preScale(-1f, 1f) }
            else -> return bmp
        }
        return runCatching {
            val rotated = android.graphics.Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true)
            if (rotated !== bmp) bmp.recycle()
            rotated
        }.getOrDefault(bmp)
    }

    fun importStageBgImage(uri: android.net.Uri) {
        viewModelScope.launch(Dispatchers.IO) {
            try {
                val raw = app.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return@launch
                val decoded = com.lxlia.player.audio.OkHttpArtworkBitmapLoader.decodeSampledBitmap(raw, 1920) ?: return@launch
                val bmp = applyExifOrientation(raw, decoded)
                val out = java.io.ByteArrayOutputStream()
                bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 86, out)
                bmp.recycle()
                val jpegBytes = out.toByteArray()
                val file = stageBgFile()
                file.writeBytes(jpegBytes)
                val b64 = android.util.Base64.encodeToString(jpegBytes, android.util.Base64.NO_WRAP)
                withContext(Dispatchers.Main) {
                    stageBgImagePath = "${file.absolutePath}?t=${System.currentTimeMillis()}"
                    stageBgDataUrl = "data:image/jpeg;base64,$b64"
                    notify("已更新播放页自定义背景图")
                }
            } catch (_: Throwable) {
                withContext(Dispatchers.Main) { notify("背景图读取失败") }
            }
        }
    }

    fun clearStageBgImage() {
        val file = stageBgFile()
        runCatching { if (file.exists()) file.delete() }
        stageBgImagePath = ""
        stageBgDataUrl = ""
        notify("已恢复默认专辑封面背景")
    }

    private fun pageBgFile(): java.io.File = java.io.File(app.filesDir, "custom_page_bg.jpg")

    private fun loadCustomPageBgImage() {
        val file = pageBgFile()
        if (file.exists() && file.length() > 0L) {
            pageBgImagePath = file.absolutePath
        }
    }

    fun updatePageBgOpacity(value: Float) {
        pageBgOpacity = value.coerceIn(0.10f, 0.85f)
        scheduleSave()
    }

    fun updatePageBgMode(value: String) {
        pageBgMode = normalizeBgMode(value)
        save()
    }

    fun updatePageBgBlur(value: Int) {
        pageBgBlur = value.coerceIn(0, 24)
        scheduleSave()
    }

    fun updatePageBgScale(value: Float) {
        pageBgScale = value.coerceIn(1.0f, 1.6f)
        scheduleSave()
    }

    fun importPageBgImage(uri: android.net.Uri) {
        viewModelScope.launch(Dispatchers.IO) {
            try {
                val raw = app.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return@launch
                val decoded = com.lxlia.player.audio.OkHttpArtworkBitmapLoader.decodeSampledBitmap(raw, 1920) ?: return@launch
                val bmp = applyExifOrientation(raw, decoded)
                val out = java.io.ByteArrayOutputStream()
                bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 86, out)
                bmp.recycle()
                val file = pageBgFile()
                file.writeBytes(out.toByteArray())
                withContext(Dispatchers.Main) {
                    pageBgImagePath = "${file.absolutePath}?t=${System.currentTimeMillis()}"
                    notify("已更新页面自定义背景图")
                }
            } catch (_: Throwable) {
                withContext(Dispatchers.Main) { notify("页面背景图读取失败") }
            }
        }
    }

    fun clearPageBgImage() {
        val file = pageBgFile()
        runCatching { if (file.exists()) file.delete() }
        pageBgImagePath = ""
        notify("已恢复默认页面背景")
    }

    fun removeDownload(id: String, deleteSourceFile: Boolean = false) {
        removeDownloads(listOf(id), deleteSourceFile)
    }

    fun removeDownloads(ids: List<String>, deleteSourceFile: Boolean = false) {
        if (ids.isEmpty()) return
        if (deleteSourceFile && playing) {
            val targetSet = ids.toSet()
            val curKey = selected?.key.orEmpty()
            if (curKey.isNotEmpty() && downloadItems.any { it.id in targetSet && it.song.key == curKey }) {
                PlaybackController.pause()
            }
        }
        viewModelScope.launch(Dispatchers.IO) {
            val result = app.downloads.removeBatch(ids, deleteSourceFile)
            withContext(Dispatchers.Main) {
                if (deleteSourceFile && (result.removedPaths.isNotEmpty() || result.removedSongKeys.isNotEmpty())) {
                    localMusic.removeAdoptedPaths(result.removedPaths, result.removedSongKeys)
                    localTracks = localMusic.songs()
                }
                val label = if (ids.size > 1) "${ids.size} 项下载" else "下载任务"
                val message = when {
                    !deleteSourceFile -> "已移除${label}记录"
                    result.failedFileCount > 0 -> "已清理应用内音频，另有 ${result.failedFileCount} 个外部另存文件受系统权限限制，请在文件管理中手动删除"
                    else -> "已删除${label}及本地源文件"
                }
                notify(message, if (result.failedFileCount > 0) 3600 else 2200)
            }
        }
    }

    internal fun sanitizeUiError(raw: String?): String {
        val msg = raw?.trim().orEmpty()
        if (msg.isEmpty()) return "当前操作暂不可用，请稍后重试"
        val isRawTech = Regex(
            "[A-Za-z_]{4,}|CONTAINER_ERR|Unsupported|HTTP\\s*\\d|ECONN|ETIMEDOUT|IO_ERR|Exception|Source error|ERROR_CODE|MediaCodec|Socket|SSL|TLS|Unable to resolve|Failed to connect",
            RegexOption.IGNORE_CASE,
        ).containsMatchIn(msg)
        return if (isRawTech) "当前音源或网络暂不可用，请切换其他音源或稍后重试" else msg
    }

    internal suspend fun persist() = appDataMutex.withLock {
        settings["lxmine_lyrics"] = lyricPrefs.toJson().toString()
        settings["lxmine_lyric_scale"] = Math.round(lyricPrefs.lyricScale * 100.0) / 100.0
        settings["lxmine_resume_on_startup"] = resumeOnStartup
        settings["lxmine_download_sync_lyrics"] = downloadSyncLyrics
        settings["lxmine_allow_landscape_when_locked"] = allowLandscapeWhenLocked
        settings["lxmine_mix_with_others"] = mixWithOthers
        settings["lxmine_refresh_algo_double_tap"] = refreshAlgoOnDoubleTap
        settings["lxmine_lan_auto_sync"] = lanAutoSync
        settings["lxmine_lan_handoff_island"] = lanHandoffEnabled
        settings["lxmine_handoff_presentation"] = if (systemHandoff) "system" else "simulated"
        settings["lxmine_island_prefs"] = JSONObject()
            .put("align", islandAlign)
            .put("widthDelta", islandWidthDelta)
            .put("heightDelta", islandHeightDelta)
            .put("offsetX", islandOffsetX)
            .put("offsetY", islandOffsetY)
        settings["lxmine_lan_manual_target"] = lanManualTarget
        settings["lxmine_home_platform"] = homePlatform
        settings["lxlia_startup_animation"] = startupAnimation
        settings["lxlia_audio_quality"] = quality
        settings["lxmine_quality_prefs"] = JSONObject().apply {
            qualityPrefs.forEach { (k, v) -> put(k, v) }
        }
        settings["lxlia_native_style"] = styleName
        settings["lxmine_stage_bg_opacity"] = stageBgOpacity.toDouble()
        settings["lxmine_stage_bg_mode"] = stageBgMode
        settings["lxmine_stage_bg_blur"] = stageBgBlur
        settings["lxmine_stage_bg_scale"] = stageBgScale.toDouble()
        settings["lxmine_page_bg_opacity"] = pageBgOpacity.toDouble()
        settings["lxmine_page_bg_mode"] = pageBgMode
        settings["lxmine_page_bg_blur"] = pageBgBlur
        settings["lxmine_page_bg_scale"] = pageBgScale.toDouble()
        settings["lxmine_automix"] = autoMixEnabled
        settings["lxmine_play_pause_fade"] = playPauseFadeEnabled
        settings["lxmine_stage_reset_camera"] = stageResetCameraOnSong
        settings["lxmine_bt_car_lyrics"] = bluetoothCarLyricsEnabled
        settings["lxmine_bt_car_lyrics_mode"] = bluetoothCarLyricsMode
        settings["lxmine_mobile_desktop_lyrics"] = mobileDesktopLyricsEnabled
        settings["lxmine_mobile_desktop_lyrics_locked"] = mobileDesktopLyricsLocked
        settings["lxmine_mobile_desktop_lyric_size"] = Math.round(mobileDesktopLyricScale * 100.0) / 100.0
        settings["lxmine_mobile_desktop_lyric_lines"] = mobileDesktopLyricLines
        settings["lxmine_mobile_desktop_lyric_show_translation"] = mobileDesktopLyricShowTranslation
        settings["lxmine_mobile_desktop_lyric_show_romaji"] = mobileDesktopLyricShowRomaji
        settings["lxmine_mobile_desktop_lyric_color_mode"] = mobileDesktopLyricColorMode
        settings["lxmine_mobile_desktop_lyric_color"] = mobileDesktopLyricColor
        settings["lxmine_mobile_desktop_lyric_color2"] = mobileDesktopLyricColor2
        settings["lxmine_mobile_desktop_lyric_x"] = Math.round(mobileDesktopLyricX * 1000.0) / 1000.0
        settings["lxmine_mobile_desktop_lyric_y"] = Math.round(mobileDesktopLyricY * 1000.0) / 1000.0
        settings["lxmine_mobile_desktop_lyric_w"] = Math.round(mobileDesktopLyricWidth * 1000.0) / 1000.0
        settings["lxmine_sleep_finish_song"] = sleepFinishSong
        settings["lxmine_disliked_keys"] = JSONArray(dislikedKeys)
        settings["lxmine_blocked_artists"] = JSONArray(blockedArtists)
        val habitsJson = JSONObject()
        artistHabitScores.forEach { (artist, pair) ->
            habitsJson.put(artist, JSONObject().put("s", Math.round(pair.first * 100.0) / 100.0).put("t", pair.second))
        }
        settings["lxmine_artist_habits"] = habitsJson.toString()
        settings["lxmine_audio_fx"] = JSONObject()
            .put("preset", audioFx.preset)
            .put("customBands", JSONArray(audioFx.customBands))
            .put("spatial", audioFx.spatial)
            .put("reverb", audioFx.reverb)
            .put("spatialMode", audioFx.spatialMode)
            .toString()
        val cacheObj = JSONObject()
        smartStageCacheMap.forEach { (k, v) -> cacheObj.put(k, v) }
        settings["lxmine_smart_stage_cache"] = JSONObject()
            .put("sig", smartStageCacheSig)
            .put("choices", cacheObj)
            .toString()
        settings["lxmine_appearance"] = appearance
        settings["lxmine_library_view_mode"] = libraryViewMode
        settings["lxmine_library_view_mode_v2"] = true
        settings["lxmine_library_order"] = JSONArray(libraryOrder)
        settings["lxmine_hidden_home_sections"] = JSONArray(hiddenHomeSections)
        val shapesObj = JSONObject()
        libraryShapes.forEach { (k, v) -> shapesObj.put(k, v) }
        settings["lxmine_library_shapes"] = shapesObj.toString()
        settings["lxlia_play_mode"] = mode
        settings["lxlia_lyric_offset"] = lyricOffset
        val sourcesSnapshot = sources.toList()
        val activeSnapshot = activeId
        val settingsSnapshot = settings.toMap()
        val playlistsSnapshot = playlists.toList()
        try {
            withContext(Dispatchers.IO) {
                val data = AppData(
                    sourceScript = sourcesSnapshot.firstOrNull { it.id == activeSnapshot }?.script.orEmpty(),
                    sourcesJson = SyncSourcePayload.listToJson(sourcesSnapshot),
                    activeSourceId = activeSnapshot,
                    settingsJson = JSONObject(settingsSnapshot).toString(),
                    playlistsJson = MusicPlaylist.listToJson(playlistsSnapshot),
                )
                store.saveAppData(data)
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (exception: Exception) {
            error = "保存失败：${exception.message}"
        }
    }

    private var saveDebounceJob: Job? = null

    fun save() {
        saveDebounceJob?.cancel()
        viewModelScope.launch { persist() }
    }

    fun scheduleSave(delayMs: Long = 260L) {
        saveDebounceJob?.cancel()
        saveDebounceJob = viewModelScope.launch {
            delay(delayMs)
            persist()
        }
    }

    // ---- 导航 ----

    var leftInset by mutableStateOf(0f)
    var rightInset by mutableStateOf(0f)

    fun configureViewport(
        width: Int,
        height: Int,
        topInset: Float,
        bottomInsetValue: Float,
        leftInsetValue: Float = 0f,
        rightInsetValue: Float = 0f,
    ) {
        viewportWidth = width
        viewportHeight = height
        statusInset = topInset
        bottomInset = bottomInsetValue
        leftInset = leftInsetValue
        rightInset = rightInsetValue
        wide = width >= 700
        val nextLandscape = width > height
        if (nextLandscape != landscape) landscape = nextLandscape
        syncStageControls()
        if (height < 500) searchMorph = 1f else if (!discoveryCompact) searchMorph = 0f
    }

    fun headerHeight(): Float {
        val base = if (tab == "发现" && !compactHeader()) (if (searchOpen) 180f else 138f) else 82f
        return base + statusInset
    }

    fun homeExpandedHeaderHeight(): Float = 138f + statusInset

    fun compactHeader(): Boolean = discoveryCompact || viewportHeight < 500

    fun primaryTitle(): String = when (tab) {
        "发现" -> "LxMine"
        "随心听" -> "随心听"
        "资料库" -> "曲库"
        else -> "设置"
    }

    fun headerSubtitle(): String = when (tab) {
        "资料库" -> "${playlists.size} 个歌单"
        else -> ""
    }

    fun secondaryHeader(): Boolean = openedPlaylist != null || downloadsOpen || settingsPanel != "main" || sourcesOpen || (tab == "发现" && searchOpen)

    fun secondaryTitle(): String = when {
        openedPlaylist != null -> openedPlaylist?.name.orEmpty()
        downloadsOpen -> "下载"
        sourcesOpen -> "音源"
        settingsPanel == "playback" -> "播放与音效"
        settingsPanel == "accounts" || settingsPanel == "huawei" -> "音乐平台账号"
        settingsPanel == "appearance" -> "外观与背景"
        settingsPanel == "lyrics" -> "歌词设置"
        settingsPanel == "developer" -> "关于 LxMine"
        settingsPanel == "general" -> "通用与交互"
        settingsPanel == "sync" -> "局域网同步"
        tab == "发现" && searchOpen -> openedEntity?.name ?: "搜索"
        else -> "LxMine"
    }

    fun secondarySubtitle(): String = when {
        openedPlaylist != null -> {
            val list = openedPlaylist!!
            if (openedFeedLoading && list.songs.isEmpty()) "" else "${list.songs.size} 首歌曲"
        }
        downloadsOpen -> if (downloadItems.isNotEmpty()) "${downloadItems.size} 个下载" else ""
        sourcesOpen -> "${sources.size} 个音源"
        tab == "发现" && searchOpen && openedEntity != null -> if (entitySongs.isNotEmpty()) "${entitySongs.size} 首歌曲" else if (loading) "正在读取…" else ""
        tab == "发现" && searchOpen && openedEntity == null -> "公共音乐检索"
        else -> ""
    }

    fun secondaryBackLabel(): String = when {
        downloadsOpen -> if (downloadsReturnTab == "设置") "返回设置" else "返回曲库"
        sourcesOpen || settingsPanel != "main" -> "返回设置"
        tab == "发现" && searchOpen -> if (openedEntity != null) "返回搜索" else if (searchReturnToPlayer) "返回播放" else "返回首页"
        openedPlaylist != null && playlistReturnToPlayer -> "返回播放"
        else -> "返回"
    }

    fun secondaryBack(): () -> Unit = when {
        downloadsOpen -> ({ closeDownloads() })
        sourcesOpen -> ({ closeSources() })
        settingsPanel != "main" -> ({ openSettingsPanel("main") })
        tab == "发现" && searchOpen -> ({
            if (openedEntity != null) openedEntity = null else closeSearch()
        })
        openedPlaylist != null -> ({ closeOpenedPlaylist() })
        else -> ({ })
    }

    fun secondaryDock(): Boolean = settingsPanel != "main" ||
        (feedSection.isNotEmpty() && !feedClosing) || openedPlaylist != null || downloadsOpen || (sourcesOpen && !sourcesClosing)

    fun navigateTab(target: String) {
        if (searchOpen) {
            searchToken++
            loading = false
        }
        searchReturnToPlayer = false
        playlistReturnToPlayer = false
        playlistReturnSearch = false
        searchAddedPlaylistMap.clear()
        settingsPanel = "main"
        tab = target
        if (target != "随心听") {
            roamIpodMode = false
            roamIpodLocked = false
        }
        openedPlaylist = null
        openedFeedSourceId = ""
        downloadsOpen = false
        sourcesOpen = false
        sourcesClosing = false
        searchOpen = false
        listSearchOpen = false
        listQuery = ""
        librarySearchOpen = false
        libraryQuery = ""
        feedSection = ""
        error = ""
        discoveryCompact = if (target == "发现") (primaryScrollOffsets["发现"] ?: 0f) > 56f else false
        searchMorph = if (discoveryCompact || viewportHeight < 500) 1f else 0f
        if (target == "发现") maybeRefreshHomeOnResumeOrTab()
        lastScrollOffset = -1f
        scrollTravel = 0f
        dockCollapsed = false
        if (target == "随心听") {
            startRoamMode(forceNext = false)
        }
    }

    // 底部播控一栏/两栏统一由主容器手指上下滑方向切换（对齐随心听），
    // homeScroll 仅维护首页顶栏搜索胶囊几何与滚动偏移，绝不在触底回弹时误翻底栏。
    private var lastScrollOffset = -1f
    private val primaryScrollOffsets = mutableMapOf<String, Float>()
    private var scrollTravel = 0f
    private var suppressScrollUntil = 0L
    private var maxScrollSeen = 0f

    fun homeScroll(offset: Float, canTrackDock: Boolean = true) {
        if (!searchOpen && feedSection.isEmpty() && openedPlaylist == null && !downloadsOpen &&
            !sourcesOpen && settingsPanel == "main"
        ) {
            primaryScrollOffsets[tab] = offset
        }
        if (tab == "发现" && !searchOpen && feedSection.isEmpty() && openedPlaylist == null) {
            lastHomeScrollAt = System.currentTimeMillis()
            val next = offset > 56f || (offset > 4f && discoveryCompact)
            discoveryCompact = next
            searchMorph = if (next || viewportHeight < 500) 1f else 0f
        }
        if (offset > maxScrollSeen + 2) maxScrollSeen = offset
        if (offset < maxScrollSeen - 90) homeAtBottom = false
        lastScrollOffset = offset
    }

    var chipAnchorHoldUntil = 0L

    fun expandDock() {
        dockCollapsed = false
        scrollTravel = 0f
        lastScrollOffset = -1f
        suppressScrollUntil = System.currentTimeMillis() + 600
    }

    /** 全一级页面统一：手指上滑收起一栏、下滑展开两栏（与随心听手感完全对齐）。 */
    fun setDockCollapsedFromSwipe(collapsed: Boolean) {
        if (dockCollapsed != collapsed) {
            dockCollapsed = collapsed
            scrollTravel = 0f
            lastScrollOffset = -1f
            chipAnchorHoldUntil = System.currentTimeMillis() + 700
        }
    }

    fun onHomeChip(anchor: String) {
        homeChipAnchor = anchor
        chipAnchorHoldUntil = System.currentTimeMillis() + 800
    }

    /** 首页板块锚点偏移（首页列表记录）与胶囊点击后的滚动请求。 */
    internal val anchorOffsets = mutableMapOf<String, Float>()
    var homeChipsRestYDp by mutableFloatStateOf(-1f)
    var scrollRequest by mutableStateOf<String?>(null)

    fun storeAnchorOffset(anchor: String, y: Float) {
        anchorOffsets[anchor] = y
        if (anchor == "chipsSlot" && kotlin.math.abs(homeChipsRestYDp - y) > 0.5f) {
            homeChipsRestYDp = y
        }
    }

    fun requestScrollToAnchor(anchor: String) {
        scrollRequest = anchor
    }

    fun hideHomeSection(sectionId: String, label: String) {
        if (sectionId !in hiddenHomeSections) {
            hiddenHomeSections = hiddenHomeSections + sectionId
            save()
        }
        notify("已关闭「$label」，可在「设置 → 通用与交互」中重新开启", 2200)
    }

    fun setHomeSectionVisible(sectionId: String, visible: Boolean) {
        hiddenHomeSections = if (visible) {
            hiddenHomeSections.filterNot { it == sectionId }
        } else {
            (hiddenHomeSections + sectionId).distinct()
        }
        save()
    }

    private val orderedHomeAnchors = arrayOf("banner", "forYou", "newSongs", "playlists", "charts", "hot", "category")

    fun updateChipAnchorDirectly(anchor: String) {
        if (System.currentTimeMillis() < chipAnchorHoldUntil) return
        if (anchor != homeChipAnchor) homeChipAnchor = anchor
    }

    /**
     * 胶囊高亮：取最后一个滚过胶囊栏下沿的可见板块；页底高亮最后一个可见板块。
     * 全程零临时 List 分配，防止首页滚动高频 GC。
     */
    fun updateChipAnchorFromScroll(offset: Float) {
        if (System.currentTimeMillis() < chipAnchorHoldUntil) return
        val line = statusInset + 180f
        val hidden = hiddenHomeSections
        var active = "banner"
        var lastVisible = ""
        for (anchor in orderedHomeAnchors) {
            if (anchor != "banner" && anchor in hidden) continue
            if (anchor != "banner") lastVisible = anchor
            val y = anchorOffsets[anchor] ?: continue
            if (y - offset <= line) active = anchor else break
        }
        if (homeAtBottom && lastVisible.isNotEmpty()) {
            active = lastVisible
        }
        if (active != homeChipAnchor) homeChipAnchor = active
    }

    fun openSearch() {
        if (searchOpen && tab == "发现" && openedPlaylist == null) return
        resetListTools()
        searchReturnToPlayer = false
        searchAddedPlaylistMap.clear()
        searchWasCompact = compactHeader()
        tab = "发现"
        openedPlaylist = null
        downloadsOpen = false
        feedSection = ""
        keyword = ""
        submitted = ""
        results = emptyList()
        entities = emptyList()
        openedEntity = null
        loading = false
        searchOpen = true
        discoveryCompact = false
        searchMorph = 0f
    }

    fun closeSearch() {
        searchOpen = false
        // 让仍在路上的搜索请求作废，避免关掉搜索页后旧结果又把它填满。
        searchToken++
        loading = false
        val shouldReturn = searchReturnToPlayer
        searchReturnToPlayer = false
        searchAddedPlaylistMap.clear()
        discoveryCompact = searchWasCompact
        searchMorph = if (searchWasCompact || viewportHeight < 500) 1f else 0f
        if (shouldReturn && selected != null) {
            showPlayer = true
        }
    }

    fun openSettingsPanel(panel: String) {
        settingsPanel = panel
    }

    fun syncStageControls() {
        if (!showPlayer && !stageControlsVisible) stageControlsVisible = true
    }

    fun toggleStageControls(show: Boolean) {
        if (!showPlayer) return
        stageControlsVisible = show
    }

    fun notify(text: String, durationMs: Int = 2500) {
        if (!foreground) return
        toastMessage = text
        messageJob?.cancel()
        messageJob = viewModelScope.launch {
            kotlinx.coroutines.delay(durationMs.toLong().coerceAtLeast(800))
            if (toastMessage == text) toastMessage = ""
        }
    }

    fun onClearedApp() {
        handoffNotice.clear()
        pollJob?.cancel()
        autoSyncJob?.cancel()
        batchDownloadJob?.cancel()
        autoMixPreloadJob?.cancel()
        preResolveJob?.cancel()
        sleepTimerJob?.cancel()
        if (PlaybackController.unbindListenerOwner(playbackListenerToken)) {
            PlaybackController.onState = null
            PlaybackController.onFadeOutChanged = null
            PlaybackController.onTime = null
            PlaybackController.onPreviewRecovered = null
            PlaybackController.onError = null
            PlaybackController.onSourceReady = null
            PlaybackController.onBluetoothAudioChanged = null
            PlaybackController.isSleepStopAtEnd = null
            PlaybackController.isRoamActive = null
            PlaybackController.onBeforeCompleted = null
            PlaybackController.onRoamAdvance = null
            PlaybackController.onAutoMixCommit = null
            PlaybackController.onSongChanged = null
        }
        lanSyncServer?.onIncomingChanged = null
        earMonitor.stop()
        lanDiscovery?.stop()
        lanSyncServer?.stop()
    }

    override fun onCleared() {
        onClearedApp()
        super.onCleared()
    }

    companion object {
        fun create(app: LxMineApp): AppViewModel = AppViewModel(app)
    }
}

/** 接续/持久化的播放快照（显式接续时 explicit = true）。 */
data class PlaybackSnapshot(
    val song: Song,
    val queue: List<Song>,
    val positionMs: Long,
    val playing: Boolean,
    val explicit: Boolean = false,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("song", song.toJson())
        .put("queue", JSONArray().apply { queue.forEach { put(it.toJson()) } })
        .put("positionMs", positionMs)
        .put("playing", playing)
        .put("explicit", explicit)

    companion object {
        fun fromJson(json: JSONObject?): PlaybackSnapshot? {
            if (json == null) return null
            val song = Song.fromJson(json.optJSONObject("song")) ?: return null
            val queue = mutableListOf<Song>()
            json.optJSONArray("queue")?.let { array ->
                for (index in 0 until array.length()) Song.fromJson(array.optJSONObject(index))?.let(queue::add)
            }
            val position = json.optLong("positionMs")
            if (!json.has("positionMs")) return null
            return PlaybackSnapshot(song, queue, position, json.optBoolean("playing"), json.optBoolean("explicit"))
        }
    }
}

fun createPlaylist(name: String, favorite: Boolean = false): MusicPlaylist = MusicPlaylist(
    id = "lx-${System.currentTimeMillis()}-${(0..1_000_000).random().toString(36)}",
    name = name,
    kind = "lx",
    createdAt = System.currentTimeMillis(),
    updatedAt = System.currentTimeMillis(),
    isFavorite = favorite,
)

fun playlistWithSong(playlist: MusicPlaylist, song: Song, remove: Boolean = false): MusicPlaylist {
    val songs = playlist.songs.filter { it.key != song.key }.toMutableList()
    if (!remove) songs.add(0, song)
    return playlist.copy(
        songs = songs,
        songIds = songs.map { it.key },
        updatedAt = System.currentTimeMillis(),
    )
}

fun parsePlaylists(json: String, imported: Boolean = false): List<MusicPlaylist> {
    val parsed = MusicPlaylist.listFromJson(json)
    if (parsed.isEmpty()) return parsed
    if (imported) {
        return parsed.map { item -> if (item.isFavorite) item.copy(isFavorite = false) else item }
    }
    return MusicPlaylist.normalizeList(parsed)
}

fun uniqueSyncSources(sources: List<SyncSourcePayload>): List<SyncSourcePayload> {
    val seen = mutableSetOf<String>()
    return sources.filter { source ->
        val key = "${source.name}:${source.script.hashCode()}"
        seen.add(key)
    }
}

fun songKey(song: Song): String = song.key
