package com.lxlia.player.ui

import androidx.lifecycle.viewModelScope
import com.lxlia.player.lx.HuaweiMusicConfig
import com.lxlia.player.lx.HuaweiMusicService
import com.lxlia.player.lx.HuaweiSyncedPlaylistData
import com.lxlia.player.lx.SearchSource
import com.lxlia.player.model.MusicPlaylist
import com.lxlia.player.model.Song
import kotlinx.coroutines.launch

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
        return "此版本未安装华为音乐接入模块"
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

private fun AppViewModel.allVipAccountPlatforms(): List<String> {
    val out = ArrayList<String>(5)
    if (huaweiStatus.loggedIn && huaweiStatus.membership?.isVip == true) out.add("hw")
    out.addAll(accountsStatus.vipPlatforms)
    return out
}

fun AppViewModel.displayFavoriteSongs(): List<Song> {
    val localFav = playlists.firstOrNull { it.isFavorite }?.songs.orEmpty()
    if (!isMergedPlatformFavorites()) return localFav
    val extra = ArrayList<Song>()
    if (huaweiStatus.loggedIn) extra.addAll(huaweiFavoriteTracks)
    extra.addAll(accountFavoriteTracks)
    val merged = mergeSongsDistinct(localFav, extra)
    if (!accountsStatus.settings.mergeDuplicateSongs) return merged
    return com.lxlia.player.lx.SongDedupe.dedupeMergedSongs(
        songs = merged,
        preferredPlatform = accountsStatus.settings.preferredPlayPlatform,
        loggedInPlatforms = loggedInAccountPlatforms(),
        vipPlatforms = allVipAccountPlatforms(),
    )
}

fun AppViewModel.displayRecentSongs(): List<Song> {
    if (!isMergedPlatformRecent()) return recentSongs
    val extra = ArrayList<Song>()
    if (huaweiStatus.loggedIn) extra.addAll(huaweiRecentTracks)
    extra.addAll(accountRecentTracks)
    val merged = mergeSongsDistinct(recentSongs, extra)
    if (!accountsStatus.settings.mergeDuplicateSongs) return merged
    return com.lxlia.player.lx.SongDedupe.dedupeMergedSongs(
        songs = merged,
        preferredPlatform = accountsStatus.settings.preferredPlayPlatform,
        loggedInPlatforms = loggedInAccountPlatforms(),
        vipPlatforms = allVipAccountPlatforms(),
    )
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

fun AppViewModel.startHuaweiBrowserLogin() = notify("此版本未安装华为音乐接入模块", 2200)

fun AppViewModel.refreshHuaweiMembership() {
    viewModelScope.launch {
        try {
            val m = HuaweiMusicService.refreshMembership()
            refreshHuaweiStateFromService()
            notify("会员信息已刷新：${m.summaryText}", 2200)
        } catch (e: Exception) {
            notify("会员刷新失败，请检查登录状态和网络后重试", 2400)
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
