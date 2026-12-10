package com.lxlia.player.ui

import android.content.Intent
import android.net.Uri
import androidx.lifecycle.viewModelScope
import com.lxlia.player.lx.HuaweiMusicConfig
import com.lxlia.player.lx.HuaweiMusicService
import com.lxlia.player.lx.HuaweiSyncedPlaylistData
import com.lxlia.player.lx.SearchSource
import com.lxlia.player.model.MusicPlaylist
import com.lxlia.player.model.Song
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

class HuaweiSilentReloginTask(
    val account: String,
    val password: String,
    val deferred: CompletableDeferred<Boolean> = CompletableDeferred(),
)

const val HUAWEI_FAV_PLAYLIST_ID = "huawei-favorites"
const val HUAWEI_RECENT_PLAYLIST_ID = "huawei-recent"

fun AppViewModel.refreshHuaweiStateFromService() {
    val snap = HuaweiMusicService.status()
    huaweiStatus = snap
    huaweiFavoriteTracks = HuaweiMusicService.effectiveFavorites()
    huaweiRecentTracks = HuaweiMusicService.effectiveRecent()
    if (platform == SearchSource.HW && !snap.digestConfigured) {
        platform = SearchSource.ALL
    }
}

fun AppViewModel.huaweiSummaryDetail(): String {
    val st = huaweiStatus
    if (!st.loggedIn) {
        return if (st.configured) {
            "未登录 · 浏览器登录华为账号，同步歌单与会员信息"
        } else {
            "未配置 · 浏览器登录华为账号，同步歌单与会员信息"
        }
    }
    val vip = st.membership?.summaryText?.takeIf { it.isNotBlank() } ?: "已登录华为账号"
    val stats = st.syncStats
    return if (stats != null && stats.lastSyncAt > 0L) {
        "$vip · 已同步 ${stats.syncedLists} 个歌单（${stats.syncedTracks} 首）"
    } else {
        "$vip · 点击同步歌单与收藏"
    }
}

fun AppViewModel.isMergedPlatformFavorites(): Boolean =
    huaweiStatus.config.mergeFavorites || accountsStatus.settings.mergeFavorites

fun AppViewModel.isHuaweiMergeFavorites(): Boolean =
    huaweiStatus.loggedIn && isMergedPlatformFavorites()

fun AppViewModel.isMergedPlatformRecent(): Boolean =
    huaweiStatus.config.mergeRecent || accountsStatus.settings.mergeRecent

fun AppViewModel.isHuaweiMergeRecent(): Boolean =
    isMergedPlatformRecent()

fun AppViewModel.displayFavoriteSongs(): List<Song> {
    val localFav = playlists.firstOrNull { it.isFavorite }?.songs.orEmpty()
    if (!isMergedPlatformFavorites()) return localFav
    val extra = ArrayList<Song>()
    if (huaweiStatus.loggedIn) extra.addAll(huaweiFavoriteTracks)
    extra.addAll(accountFavoriteTracks)
    return mergeSongsDistinct(localFav, extra)
}

fun AppViewModel.displayRecentSongs(): List<Song> {
    if (!isMergedPlatformRecent()) return recentSongs
    val extra = ArrayList<Song>()
    if (huaweiStatus.loggedIn) extra.addAll(huaweiRecentTracks)
    extra.addAll(accountRecentTracks)
    return mergeSongsDistinct(recentSongs, extra)
}

fun mergeSongsDistinct(primary: List<Song>, secondary: List<Song>): List<Song> {
    if (secondary.isEmpty()) return primary
    if (primary.isEmpty()) return secondary
    val seen = LinkedHashSet<String>()
    val out = ArrayList<Song>(primary.size + secondary.size)
    for (s in primary) if (seen.add(s.key)) out.add(s)
    for (s in secondary) if (seen.add(s.key)) out.add(s)
    return out
}

fun AppViewModel.isLocalLiked(song: Song): Boolean =
    playlists.firstOrNull { it.isFavorite }?.songs?.any { it.key == song.key } == true

fun AppViewModel.isHuaweiLiked(song: Song): Boolean =
    huaweiFavoriteTracks.any { it.key == song.key }

fun AppViewModel.reconcileHuaweiLibraryPlaylists(syncedPlaylists: List<HuaweiSyncedPlaylistData> = emptyList()) {
    val cfg = huaweiStatus.config
    val now = System.currentTimeMillis()
    val next = playlists.toMutableList()

    fun upsertList(id: String, name: String, cover: String, tracks: List<Song>) {
        val idx = next.indexOfFirst { !it.isFavorite && it.id == id }
        if (idx >= 0) {
            val old = next[idx]
            next[idx] = old.copy(
                name = name,
                songs = tracks,
                songIds = tracks.map { it.key },
                customCover = old.customCover.ifBlank { cover },
                updatedAt = now,
            )
        } else {
            next.add(
                MusicPlaylist(
                    id = id,
                    name = name,
                    kind = "lx",
                    songs = tracks,
                    songIds = tracks.map { it.key },
                    createdAt = now,
                    updatedAt = now,
                    customCover = cover,
                ),
            )
        }
    }

    for (pl in syncedPlaylists) {
        if (pl.tracks.isEmpty()) continue
        upsertList(pl.portableId, pl.name, pl.coverUrl, pl.tracks)
    }

    val favs = HuaweiMusicService.effectiveFavorites()
    if (!huaweiStatus.loggedIn || cfg.mergeFavorites || favs.isEmpty()) {
        next.removeAll { !it.isFavorite && it.id == HUAWEI_FAV_PLAYLIST_ID }
    } else {
        upsertList(
            id = HUAWEI_FAV_PLAYLIST_ID,
            name = "华为音乐 · 收藏",
            cover = favs.firstOrNull { it.coverUrl.isNotBlank() }?.coverUrl.orEmpty(),
            tracks = favs,
        )
    }

    val rec = HuaweiMusicService.effectiveRecent()
    if (!huaweiStatus.loggedIn || cfg.mergeRecent || rec.isEmpty()) {
        next.removeAll { !it.isFavorite && it.id == HUAWEI_RECENT_PLAYLIST_ID }
    } else {
        upsertList(
            id = HUAWEI_RECENT_PLAYLIST_ID,
            name = "华为音乐 · 最近播放",
            cover = rec.firstOrNull { it.coverUrl.isNotBlank() }?.coverUrl.orEmpty(),
            tracks = rec,
        )
    }

    playlists = next
    openedPlaylist?.let { cur ->
        when {
            cur.isFavorite -> openedPlaylist = cur.copy(songs = displayFavoriteSongs())
            cur.kind == "recent" -> openedPlaylist = cur.copy(songs = displayRecentSongs())
            else -> next.firstOrNull { it.id == cur.id }?.let { openedPlaylist = it }
        }
    }
    save()
}

fun AppViewModel.saveHuaweiConfig(next: HuaweiMusicConfig, toast: String = "华为音乐配置已保存到本机") {
    val prevDigest = huaweiStatus.digestConfigured
    val prevMergeFav = huaweiStatus.config.mergeFavorites
    val prevMergeRec = huaweiStatus.config.mergeRecent
    HuaweiMusicService.saveConfig(next)
    if (prevMergeFav != next.mergeFavorites) {
        accountsStatus = com.lxlia.player.lx.PlatformAccountsService.updateSettings(mergeFavorites = next.mergeFavorites)
    }
    refreshHuaweiStateFromService()
    refreshAccountsStateFromService()
    if (prevMergeFav != next.mergeFavorites || prevMergeRec != next.mergeRecent) {
        reconcileHuaweiLibraryPlaylists()
        reconcileAllPlatformAccountFavorites()
    }
    if (prevDigest != huaweiStatus.digestConfigured) {
        refreshHomeFeed(force = true, recalculateAlgo = true, immediateApply = true)
    }
    if (toast.isNotBlank()) notify(toast, 1800)
}

fun AppViewModel.startHuaweiBrowserLogin() {
    openAccountWebLogin("hw", null)
}

fun AppViewModel.startHuaweiPasswordLogin(
    account: String,
    password: String,
    remember: Boolean,
    autoRelogin: Boolean,
) {
    val saved = HuaweiMusicService.readSavedCredential()
    val useAccount = account.trim().ifBlank { saved?.account.orEmpty() }
    val usePassword = password.ifEmpty { saved?.password.orEmpty() }
    if (useAccount.isBlank() || usePassword.isEmpty()) {
        notify("请输入完整的华为账号和密码", 2200)
        return
    }
    if (remember) {
        runCatching {
            HuaweiMusicService.savePasswordCredential(useAccount, usePassword, autoRelogin)
            refreshHuaweiStateFromService()
        }.onFailure {
            notify("保存加密凭据失败：${it.message}", 2400)
        }
    }
    huaweiPasswordLoginOpen = false
    openAccountWebLogin("hw", useAccount to usePassword)
}

fun AppViewModel.reloginHuaweiNow() {
    val saved = HuaweiMusicService.readSavedCredential()
    if (saved != null) {
        openAccountWebLogin("hw", saved.account to saved.password)
    } else {
        openAccountWebLogin("hw", null)
    }
}

fun AppViewModel.toggleHuaweiAutoRelogin(enabled: Boolean) {
    runCatching {
        HuaweiMusicService.savePasswordCredential("", "", enabled)
        refreshHuaweiStateFromService()
        notify(if (enabled) "已开启华为音乐掉线自动续登" else "已关闭华为音乐掉线自动续登", 1800)
    }.onFailure {
        notify("设置失败：${it.message}", 2200)
    }
}

fun AppViewModel.clearHuaweiSavedCredential() {
    HuaweiMusicService.clearPasswordCredential()
    refreshHuaweiStateFromService()
    notify("已清除本机保存的华为账号密码", 1800)
}

suspend fun AppViewModel.runSilentHuaweiRelogin(): Boolean {
    val saved = HuaweiMusicService.readSavedCredential()
    val task = HuaweiSilentReloginTask(
        account = saved?.account.orEmpty(),
        password = saved?.password.orEmpty(),
    )
    return withContext(Dispatchers.Main.immediate) {
        huaweiSilentReloginTask = task
        try {
            withTimeoutOrNull(13_000L) { task.deferred.await() } ?: false
        } finally {
            if (huaweiSilentReloginTask === task) huaweiSilentReloginTask = null
        }
    }
}

fun AppViewModel.completeHuaweiSilentCallback(rawUrl: String, onDone: (Boolean) -> Unit) {
    viewModelScope.launch {
        val ok = runCatching {
            HuaweiMusicService.completeAuthInput(rawUrl)
            refreshHuaweiStateFromService()
            true
        }.getOrDefault(false)
        onDone(ok)
    }
}

fun AppViewModel.cancelHuaweiBrowserLogin() {
    HuaweiMusicService.cancelBrowserLogin()
    refreshHuaweiStateFromService()
}

fun AppViewModel.completeHuaweiAuthInput(rawInput: String) {
    viewModelScope.launch {
        try {
            HuaweiMusicService.completeAuthInput(rawInput)
            refreshHuaweiStateFromService()
            notify("华为账号登录成功", 2000)
            runCatching { HuaweiMusicService.refreshMembership() }
            refreshHuaweiStateFromService()
            if (huaweiStatus.config.autoSyncOnLogin) {
                syncHuaweiLibrary(silent = false)
            } else {
                refreshHomeFeed(force = true, recalculateAlgo = true, immediateApply = true)
            }
        } catch (e: Exception) {
            refreshHuaweiStateFromService()
            notify("华为账号登录失败：${e.message}", 2800)
        }
    }
}

fun AppViewModel.refreshHuaweiMembership() {
    viewModelScope.launch {
        try {
            val m = HuaweiMusicService.refreshMembership()
            refreshHuaweiStateFromService()
            notify("会员信息已刷新：${m.summaryText}", 2200)
        } catch (e: Exception) {
            notify("刷新会员失败：${e.message}", 2400)
        }
    }
}

fun AppViewModel.syncHuaweiLibrary(silent: Boolean = false) {
    if (huaweiStatus.syncing) return
    viewModelScope.launch {
        huaweiStatus = huaweiStatus.copy(syncing = true)
        try {
            val (_, syncedPlaylists) = HuaweiMusicService.syncLibrary()
            refreshHuaweiStateFromService()
            reconcileHuaweiLibraryPlaylists(syncedPlaylists)
            refreshHomeFeed(force = true, recalculateAlgo = true, immediateApply = true)
            scheduleAutoPlaylistSync()
            if (!silent) {
                val st = huaweiStatus.syncStats
                val warn = st?.warnings?.firstOrNull()?.let { "\n$it" }.orEmpty()
                notify("已同步 ${st?.syncedLists ?: 0} 个歌单（共 ${st?.syncedTracks ?: 0} 首）$warn", 2600)
            }
        } catch (e: Exception) {
            refreshHuaweiStateFromService()
            if (!silent) notify("华为音乐同步失败：${e.message}", 2800)
        }
    }
}

fun AppViewModel.logoutHuaweiAccount() {
    HuaweiMusicService.logout()
    refreshHuaweiStateFromService()
    reconcileHuaweiLibraryPlaylists()
    refreshHomeFeed(force = true, recalculateAlgo = true, immediateApply = true)
    notify("已退出华为账号登录", 1800)
}

fun AppViewModel.toggleHuaweiFavoriteLocal(song: Song, silent: Boolean = false): Boolean {
    val added = HuaweiMusicService.toggleLocalHuaweiFavorite(song)
    refreshHuaweiStateFromService()
    reconcileHuaweiLibraryPlaylists()
    togglePlatformFavoriteBidirectional("hw", song, forceWant = added, silent = silent)
    return added
}

fun AppViewModel.openHuaweiFavoritePicker(song: Song) {
    huaweiFavoritePickerSong = song
    huaweiCloudFavoriteHint = ""
    if (song.source == "hw" && huaweiStatus.loggedIn) {
        viewModelScope.launch {
            val (exist, checked) = HuaweiMusicService.favoriteExists(song.id)
            if (checked && huaweiFavoritePickerSong?.key == song.key) {
                huaweiCloudFavoriteHint = if (exist) "华为云端已收藏" else "华为云端未收藏"
            }
        }
    }
}
