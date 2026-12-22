package com.lxlia.player.ui

import androidx.lifecycle.viewModelScope
import com.lxlia.player.lx.AccountSyncedPlaylist
import com.lxlia.player.lx.HuaweiMusicService
import com.lxlia.player.lx.PlatformAccountsService
import com.lxlia.player.model.MusicPlaylist
import com.lxlia.player.model.Song
import kotlinx.coroutines.launch

val ACCOUNT_PLATFORM_ORDER: List<String> = listOf("hw", "tx", "wy", "kg", "kw")

fun accountPlatformName(platform: String): String = when (platform) {
    "hw" -> "华为音乐"
    "tx" -> "QQ 音乐"
    "wy" -> "网易云音乐"
    "kg" -> "酷狗音乐"
    "kw" -> "酷我音乐"
    else -> platform
}

fun accountPlatformShortName(platform: String): String = when (platform) {
    "hw" -> "华为音乐"
    "tx" -> "QQ 音乐"
    "wy" -> "网易云音乐"
    "kg" -> "酷狗音乐"
    "kw" -> "酷我音乐"
    else -> platform
}

fun accountPlatformFavName(platform: String): String = when (platform) {
    "hw" -> "华为音乐 · 收藏"
    "tx" -> "QQ 音乐 · 我喜欢"
    "wy" -> "网易云音乐 · 我喜欢的音乐"
    "kg" -> "酷狗音乐 · 我喜欢"
    "kw" -> "酷我音乐 · 我喜欢"
    else -> "$platform · 收藏"
}

fun accountPlatformIcon(platform: String): String = when (platform) {
    "hw" -> "ic_src_hw.png"
    "tx" -> "ic_src_tx.png"
    "wy" -> "ic_src_wy.png"
    "kg" -> "ic_src_kg.png"
    "kw" -> "ic_src_kw.png"
    else -> "ic_music.svg"
}

fun playlistPlatformOf(playlist: MusicPlaylist): String {
    val id = playlist.id.lowercase()
    return when {
        id.startsWith("huawei-") -> "hw"
        id.startsWith("tx:") -> "tx"
        id.startsWith("wy:") -> "wy"
        id.startsWith("kg:") -> "kg"
        id.startsWith("kw:") -> "kw"
        playlist.name.startsWith("华为音乐") -> "hw"
        playlist.name.startsWith("QQ音乐") || playlist.name.startsWith("QQ 音乐") -> "tx"
        playlist.name.startsWith("网易云") -> "wy"
        playlist.name.startsWith("酷狗") -> "kg"
        playlist.name.startsWith("酷我") -> "kw"
        else -> "lm"
    }
}

fun AppViewModel.isPlatformLoggedIn(platform: String): Boolean =
    if (platform == "hw") huaweiStatus.loggedIn else accountsStatus.accounts[platform]?.loggedIn == true

fun AppViewModel.loggedInAccountPlatforms(): List<String> =
    ACCOUNT_PLATFORM_ORDER.filter { isPlatformLoggedIn(it) }

fun AppViewModel.platformFavoritesOf(platform: String): List<Song> =
    if (platform == "hw") huaweiFavoriteTracks else PlatformAccountsService.cachedFavoritesFor(platform)

private fun songBelongsToAccountPlatform(song: Song, platform: String): Boolean {
    val src = song.source.lowercase()
    return when (platform) {
        "hw" -> src == "hw" || src == "huawei"
        "tx" -> src == "tx" || src == "qq"
        "wy" -> src == "wy" || src == "netease"
        "kg" -> src == "kg" || src == "kugou"
        "kw" -> src == "kw" || src == "kuwo"
        else -> false
    }
}

fun AppViewModel.platformRecentOf(platform: String): List<Song> {
    val cloud = if (platform == "hw") huaweiRecentTracks else PlatformAccountsService.cachedRecentFor(platform)
    val localForPlatform = recentSongs.filter { songBelongsToAccountPlatform(it, platform) }
    return mergeSongsDistinct(localForPlatform, cloud)
}

fun AppViewModel.isSongLikedOnPlatform(song: Song, platform: String): Boolean {
    if (!isPlatformLoggedIn(platform)) return false
    val list = platformFavoritesOf(platform)
    val n = song.name.trim().lowercase()
    val a = song.singer.trim().lowercase()
    return list.any { it.key == song.key || (n.isNotEmpty() && it.name.trim().lowercase() == n && it.singer.trim().lowercase() == a) }
}

fun AppViewModel.refreshAccountsStateFromService() {
    accountsStatus = PlatformAccountsService.status()
    accountFavoriteTracks = PlatformAccountsService.allLoggedInFavorites()
    accountRecentTracks = PlatformAccountsService.allLoggedInRecent()
}

fun AppViewModel.accountsSummaryDetail(): String {
    val tags = ArrayList<String>()
    if (huaweiStatus.loggedIn) {
        val m = huaweiStatus.membership
        val hwVip = when {
            m?.isSuperDiamond == true || (m?.tier ?: 0) >= 3 -> "超钻"
            m?.isSvip == true || (m?.tier ?: 0) >= 2 -> "超级会员"
            m?.isVip == true -> "VIP"
            else -> "已登录"
        }
        tags.add("华为($hwVip)")
    }
    val names = mapOf("tx" to "QQ音乐", "wy" to "网易云", "kg" to "酷狗", "kw" to "酷我")
    for (p in PlatformAccountsService.PLATFORMS) {
        val acc = accountsStatus.accounts[p]
        if (acc != null && acc.loggedIn) {
            val v = when {
                acc.isSvip -> "SVIP"
                acc.isVip -> "VIP"
                else -> "普通"
            }
            tags.add("${names[p]}($v)")
        }
    }
    if (tags.isNotEmpty()) {
        val raceText = if (accountsStatus.settings.accountVipPriority) " · 会员优先竞速" else ""
        return "已登录 ${tags.joinToString(" · ")}$raceText"
    }
    return "未登录 · 支持华为、QQ、网易云、酷狗、酷我账号同步歌单与会员优先播放"
}

fun AppViewModel.updateAccountsSettings(
    accountVipPriority: Boolean? = null,
    mergeFavorites: Boolean? = null,
    mergeRecent: Boolean? = null,
    scrobbleEnabled: Boolean? = null,
    mergeDuplicateSongs: Boolean? = null,
    preferredPlayPlatform: String? = null,
) {
    val prevMergeFav = isMergedPlatformFavorites()
    val prevMergeRec = isMergedPlatformRecent()
    accountsStatus = PlatformAccountsService.updateSettings(
        accountVipPriority = accountVipPriority,
        mergeFavorites = mergeFavorites,
        mergeRecent = mergeRecent,
        scrobbleEnabled = scrobbleEnabled,
        mergeDuplicateSongs = mergeDuplicateSongs,
        preferredPlayPlatform = preferredPlayPlatform,
    )
    if (mergeFavorites != null || mergeRecent != null) {
        HuaweiMusicService.saveConfig(
            huaweiStatus.config.copy(
                mergeFavorites = mergeFavorites ?: huaweiStatus.config.mergeFavorites,
                mergeRecent = mergeRecent ?: huaweiStatus.config.mergeRecent,
            ),
        )
        refreshHuaweiStateFromService()
    }
    refreshAccountsStateFromService()
    if ((mergeFavorites != null && prevMergeFav != mergeFavorites) || (mergeRecent != null && prevMergeRec != mergeRecent)) {
        reconcileHuaweiLibraryPlaylists()
        reconcileAllPlatformAccountFavorites()
    }
    if (mergeDuplicateSongs != null || preferredPlayPlatform != null) {
        openedPlaylist?.let { cur ->
            when {
                cur.isFavorite -> openedPlaylist = cur.copy(songs = displayFavoriteSongs())
                cur.kind == "recent" -> openedPlaylist = cur.copy(songs = displayRecentSongs())
            }
        }
    }
    val prefLabels = mapOf("" to "自动", "hw" to "华为音乐", "tx" to "QQ 音乐", "wy" to "网易云音乐", "kg" to "酷狗音乐", "kw" to "酷我音乐")
    val msg = when {
        accountVipPriority != null -> if (accountVipPriority) "已开启会员账号优先并发竞速" else "已切换为第三方音源优先"
        mergeFavorites != null -> if (mergeFavorites) "已实时合并各平台收藏到「我的收藏」" else "已拆分为独立平台收藏歌单"
        mergeRecent != null -> if (mergeRecent) "已实时合并各平台最近播放" else "已拆分为独立平台最近播放歌单"
        mergeDuplicateSongs != null -> if (mergeDuplicateSongs) "已开启多平台同名歌曲去重合并" else "已关闭同名歌曲去重合并"
        preferredPlayPlatform != null -> "优先播放平台已设为：${prefLabels[preferredPlayPlatform] ?: "自动"}"
        scrobbleEnabled != null -> if (scrobbleEnabled) "已开启听歌时长上报至原平台" else "已关闭听歌时长上报"
        else -> ""
    }
    if (msg.isNotBlank()) notify(msg, 1800)
}

fun AppViewModel.updatePlatformSyncOptions(
    platform: String,
    syncFavorites: Boolean? = null,
    syncPlaylists: Boolean? = null,
    syncRecent: Boolean? = null,
    autoSyncOnLogin: Boolean? = null,
) {
    accountsStatus = PlatformAccountsService.updateSyncOptions(platform, syncFavorites, syncPlaylists, syncRecent, autoSyncOnLogin)
    refreshAccountsStateFromService()
}

fun AppViewModel.reconcileAllPlatformAccountFavorites(
    platformSynced: Pair<String, List<AccountSyncedPlaylist>>? = null,
) {
    val mergedFav = isMergedPlatformFavorites()
    val mergedRec = isMergedPlatformRecent()
    val now = System.currentTimeMillis()
    val next = playlists.toMutableList()

    fun upsertList(id: String, name: String, cover: String, tracks: List<Song>) {
        val ckey = MusicPlaylist.canonicalCloudPlaylistKey(id)
        val idx = next.indexOfFirst { !it.isFavorite && (it.id == id || (ckey.isNotEmpty() && MusicPlaylist.canonicalCloudPlaylistKey(it.id) == ckey)) }
        if (idx >= 0) {
            val old = next[idx]
            next[idx] = old.copy(
                id = id,
                name = name,
                songs = tracks,
                songIds = tracks.map { it.key },
                customCover = old.customCover.ifBlank { cover },
                updatedAt = now,
            )
            if (ckey.isNotEmpty()) {
                for (k in next.size - 1 downTo 0) {
                    if (k != idx && !next[k].isFavorite && MusicPlaylist.canonicalCloudPlaylistKey(next[k].id) == ckey) {
                        next.removeAt(k)
                    }
                }
            }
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

    if (platformSynced != null) {
        for (pl in platformSynced.second) {
            upsertList(pl.portableId, pl.name, pl.coverUrl, pl.tracks)
        }
    }

    for (p in PlatformAccountsService.PLATFORMS) {
        val acc = accountsStatus.accounts[p]
        val favId = "$p:fav"
        val favs = PlatformAccountsService.cachedFavoritesFor(p)
        if (acc == null || !acc.loggedIn || mergedFav || favs.isEmpty()) {
            next.removeAll { !it.isFavorite && it.id == favId }
        } else {
            upsertList(
                id = favId,
                name = accountPlatformFavName(p),
                cover = favs.firstOrNull { it.coverUrl.isNotBlank() }?.coverUrl.orEmpty(),
                tracks = favs,
            )
        }
        val recId = "$p:recent"
        val recs = PlatformAccountsService.cachedRecentFor(p)
        if (acc == null || !acc.loggedIn || mergedRec || recs.isEmpty()) {
            next.removeAll { !it.isFavorite && it.id == recId }
        } else {
            upsertList(
                id = recId,
                name = "${accountPlatformName(p)} · 最近播放",
                cover = recs.firstOrNull { it.coverUrl.isNotBlank() }?.coverUrl.orEmpty(),
                tracks = recs,
            )
        }
    }

    playlists = MusicPlaylist.normalizeList(next)
    openedPlaylist?.let { cur ->
        when {
            cur.isFavorite -> openedPlaylist = cur.copy(songs = displayFavoriteSongs())
            cur.kind == "recent" -> openedPlaylist = cur.copy(songs = displayRecentSongs())
            else -> next.firstOrNull { it.id == cur.id }?.let { openedPlaylist = it }
        }
    }
    save()
}

fun AppViewModel.openAccountWebLogin(platform: String, autofill: Pair<String, String>? = null) {
    if (platform == "hw") { notify("此版本未安装华为音乐接入模块", 2200); return }
    val alreadyLoggedIn = isPlatformLoggedIn(platform)
    // 每次打开网页登录先清理该平台及第三方 SSO 的 WebView 残留 Cookie/Storage，
    // 保证退出重登或切换账号时不会自动秒登回原账号。
    PlatformAccountsService.clearPlatformWebSession(platform)
    accountWebLoginRelogin = alreadyLoggedIn
    accountWebLoginSessionId += 1
    accountWebLoginPlatform = platform
}

fun AppViewModel.loginPlatformAccountWithCookie(platform: String, cookie: String) {
    val label = accountPlatformName(platform)
    viewModelScope.launch {
        try {
            val rec = PlatformAccountsService.loginWithCookie(platform, cookie)
            refreshAccountsStateFromService()
            notify("${label}登录成功（${rec.vipLabel}）", 2200)
            if (rec.loggedIn && rec.syncOptions.autoSyncOnLogin) {
                syncPlatformAccount(platform)
            }
        } catch (e: Exception) {
            notify("${label}登录失败：${e.message}", 2600)
        }
    }
}

fun AppViewModel.refreshPlatformAccount(platform: String) {
    val label = accountPlatformName(platform)
    viewModelScope.launch {
        try {
            val rec = PlatformAccountsService.refreshAccount(platform)
            refreshAccountsStateFromService()
            val verified = accountsStatus.accounts[platform]
            if (rec.lastError.isNotBlank() || verified?.membershipVerified != true) {
                notify("会员权益未能核实，请检查登录状态和网络后重试")
            } else notify("${label}会员状态已刷新：${verified.vipLabel}", 2200)
        } catch (e: Exception) {
            notify("刷新失败：${e.message}", 2400)
        }
    }
}

fun AppViewModel.syncPlatformAccount(platform: String) {
    val label = accountPlatformName(platform)
    viewModelScope.launch {
        accountSyncingPlatform = platform
        try {
            val (rec, syncedLists) = PlatformAccountsService.syncAccount(platform)
            refreshAccountsStateFromService()
            reconcileAllPlatformAccountFavorites(platform to syncedLists)
            scheduleAutoPlaylistSync()
            notify("已同步 ${rec.syncedLists} 个${label}歌单（共 ${rec.syncedTracks} 首）", 2400)
        } catch (e: Exception) {
            notify("同步失败：${e.message}", 2600)
        } finally {
            if (accountSyncingPlatform == platform) accountSyncingPlatform = ""
        }
    }
}

fun AppViewModel.logoutPlatformAccount(platform: String) {
    val label = accountPlatformName(platform)
    accountsStatus = PlatformAccountsService.logout(platform)
    refreshAccountsStateFromService()
    playlists = playlists.filterNot { !it.isFavorite && it.id.startsWith("$platform:") }
    reconcileAllPlatformAccountFavorites()
    notify("已退出${label}登录", 1800)
}

fun AppViewModel.togglePlatformFavoriteBidirectional(
    platform: String,
    song: Song,
    forceWant: Boolean? = null,
    silent: Boolean = false,
) {
    val favName = accountPlatformFavName(platform)
    viewModelScope.launch {
        val (added, cloudSynced, note) = PlatformAccountsService.togglePlatformFavoriteBidirectional(platform, song, forceWant)
        if (platform == "hw") {
            refreshHuaweiStateFromService()
            reconcileHuaweiLibraryPlaylists()
        } else {
            refreshAccountsStateFromService()
            reconcileAllPlatformAccountFavorites()
        }
        if (!silent) {
            val actionText = if (added) "已添加到「$favName」" else "已从「$favName」移出"
            val suffix = when {
                cloudSynced -> "（已双向同步至平台云端）"
                note.isNotBlank() -> "（$note）"
                else -> ""
            }
            notify(actionText + suffix, 2000)
        }
    }
}

fun AppViewModel.createPlaylistOnTarget(platform: String, name: String) {
    val clean = name.trim()
    if (clean.isEmpty()) return
    if (platform == "lm" || !isPlatformLoggedIn(platform)) {
        val created = createPlaylist(clean)
        playlists = playlists + created
        save()
        scheduleAutoPlaylistSync()
        notify("已新建「${created.name}」", 1800)
        return
    }
    viewModelScope.launch {
        val pName = accountPlatformName(platform)
        if (platform == "hw") {
            val (plData, cloudSynced, note) = HuaweiMusicService.createOwnedPlaylist(clean)
            if (plData != null) {
                val created = MusicPlaylist(
                    id = plData.portableId,
                    name = plData.name,
                    kind = "lx",
                    songs = emptyList(),
                    songIds = emptyList(),
                    createdAt = System.currentTimeMillis(),
                    updatedAt = System.currentTimeMillis(),
                    customCover = plData.coverUrl,
                )
                playlists = playlists + created
                save()
                scheduleAutoPlaylistSync()
                notify("已新建「${created.name}」" + if (cloudSynced) "（已同步至华为云端）" else if (note.isNotBlank()) "（$note）" else "", 2200)
            } else {
                notify("创建失败：$note", 2400)
            }
        } else {
            val (plData, cloudSynced, note) = PlatformAccountsService.createPlatformPlaylistBidirectional(platform, clean)
            if (plData != null) {
                val created = MusicPlaylist(
                    id = plData.portableId,
                    name = plData.name,
                    kind = "lx",
                    songs = emptyList(),
                    songIds = emptyList(),
                    createdAt = System.currentTimeMillis(),
                    updatedAt = System.currentTimeMillis(),
                    customCover = plData.coverUrl,
                )
                playlists = playlists + created
                save()
                scheduleAutoPlaylistSync()
                notify("已新建「${created.name}」" + if (cloudSynced) "（已同步至${pName}云端）" else if (note.isNotBlank()) "（$note）" else "", 2200)
            } else {
                notify("创建失败：$note", 2400)
            }
        }
    }
}

fun AppViewModel.syncCloudPlaylistSongIfNeeded(playlistId: String, song: Song, add: Boolean) {
    val pid = playlistId.trim()
    if (pid.isEmpty()) return
    when {
        pid == HUAWEI_FAV_PLAYLIST_ID -> {
            viewModelScope.launch {
                HuaweiMusicService.toggleHuaweiFavoriteBidirectional(song, add)
                refreshHuaweiStateFromService()
            }
        }
        pid.startsWith("huawei-owned-") -> {
            val remoteId = pid.removePrefix("huawei-owned-")
            viewModelScope.launch {
                val (ok, note) = HuaweiMusicService.changeOwnedPlaylistSong(remoteId, song, add)
                if (ok) notify(if (add) "已双向同步添加到华为云端歌单" else "已双向同步从华为云端移除", 1600)
                else if (note.isNotBlank()) notify(note, 1800)
            }
        }
        pid.matches(Regex("^(tx|wy|kg|kw):fav$")) -> {
            val p = pid.substringBefore(':')
            viewModelScope.launch {
                PlatformAccountsService.togglePlatformFavoriteBidirectional(p, song, add)
                refreshAccountsStateFromService()
            }
        }
        pid.matches(Regex("^(tx|wy|kg|kw):(owned|pl):.+")) -> {
            val parts = pid.split(":", limit = 3)
            val p = parts[0]
            val remoteId = parts[2]
            viewModelScope.launch {
                val (ok, note) = PlatformAccountsService.changePlatformPlaylistSongBidirectional(p, remoteId, song, add)
                if (ok) notify(if (add) "已双向同步添加到${accountPlatformName(p)}云端歌单" else "已双向同步从${accountPlatformName(p)}云端移除", 1600)
                else if (note.isNotBlank()) notify(note, 1800)
            }
        }
    }
}

fun AppViewModel.syncCloudPlaylistDeleteIfNeeded(playlistId: String) {
    val pid = playlistId.trim()
    when {
        pid.startsWith("huawei-owned-") -> {
            val remoteId = pid.removePrefix("huawei-owned-")
            viewModelScope.launch {
                val (ok, note) = HuaweiMusicService.deleteOwnedPlaylist(remoteId)
                if (ok) notify("已同步删除华为云端歌单", 1800)
                else if (note.isNotBlank()) notify("已删除本机歌单（$note）", 2000)
            }
        }
        pid.matches(Regex("^(tx|wy|kg|kw):(owned|pl):.+")) -> {
            val parts = pid.split(":", limit = 3)
            val p = parts[0]
            val remoteId = parts[2]
            viewModelScope.launch {
                val (ok, note) = PlatformAccountsService.deletePlatformPlaylistBidirectional(p, remoteId)
                if (ok) notify("已同步删除${accountPlatformName(p)}云端歌单", 1800)
                else if (note.isNotBlank()) notify("已删除本机歌单（$note）", 2000)
            }
        }
    }
}
