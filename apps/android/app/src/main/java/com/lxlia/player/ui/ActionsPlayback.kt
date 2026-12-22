package com.lxlia.player.ui

import androidx.lifecycle.viewModelScope
import com.lxlia.player.audio.PlaybackController
import com.lxlia.player.audio.HuaweiSpatialOutput
import com.lxlia.player.lx.EMPTY_COVER_COLORS
import com.lxlia.player.lx.LyricParser
import com.lxlia.player.lx.HuaweiMusicService
import com.lxlia.player.lx.PlatformAccountsService
import com.lxlia.player.model.QualityCatalog
import com.lxlia.player.model.LyricLine
import com.lxlia.player.model.MusicPlaylist
import com.lxlia.player.model.Song
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

// ---- 播放、歌词、收藏：对应鸿蒙 Index.ets 中的同名动作 ----

fun AppViewModel.playSong(
    song: Song,
    list: List<Song>,
    startMs: Long = 0,
    autoPlay: Boolean = true,
    fromSearch: Boolean = false,
    playAllSearch: Boolean = false,
    preserveQueue: Boolean = false,
    preserveRoam: Boolean = false,
    fromSoundfieldRemote: Boolean = false,
    preferredBucket: String = "",
) {
    if (!fromSoundfieldRemote && soundfieldState.mode == "slave") {
        com.lxlia.player.audio.SoundfieldEngine.sendRemotePlaySong(song)
        return
    }
    pendingPlayback = null
    matchedFromSongKey = ""
    if (!preserveRoam && roamMode) {
        selected?.let { cur ->
            val dur = duration.takeIf { it > 0L } ?: cur.durationMs
            val pos = positionMs.coerceAtLeast(0L)
            roamLastSong = cur
            roamLastPositionMs = if (dur > 5000L && pos >= dur - 2500L) 0L else pos
        }
        roamMode = false
    } else if (preserveRoam) {
        roamLastSong = song
        roamLastPositionMs = startMs.coerceAtLeast(0L)
    }
    var playList = if (preserveRoam) listOf(song) else list.ifEmpty { listOf(song) }
    var resolvedFromSearch = if (preserveRoam) false else fromSearch
    if (!preserveRoam && ((fromSearch && !playAllSearch) || preserveQueue)) {
        val mappedId = if (fromSearch) searchAddedPlaylistMap[song.key] else null
        var switchedToTarget = false
        if (mappedId != null) {
            val targetList = playlists.firstOrNull { it.id == mappedId }
            if (targetList != null && targetList.songs.any { it.key == song.key }) {
                playList = targetList.songs
                resolvedFromSearch = false
                switchedToTarget = true
            }
        }
        if (!switchedToTarget) {
            if (queue.isNotEmpty()) {
                val existingIdx = queue.indexOfFirst { it.key == song.key }
                playList = if (existingIdx >= 0) {
                    queue.toList()
                } else {
                    val curKey = selected?.key
                    val curIdx = if (curKey != null) queue.indexOfFirst { it.key == curKey } else -1
                    val insertAt = if (curIdx >= 0) (curIdx + 1).coerceAtMost(queue.size) else 0
                    queue.toMutableList().apply { add(insertAt, song) }
                }
            } else {
                playList = listOf(song)
            }
        }
    }
    playingFromSearch = resolvedFromSearch
    var targetSong = song
    val bypassOffline = preferredBucket.isNotEmpty() && targetSong.source != "local"
    var local = if (bypassOffline) "" else localMusic.pathFor(targetSong).ifEmpty { downloads.offline(targetSong) }
    if (local.isEmpty() && targetSong.source == "local") {
        val targetName = targetSong.name.trim().lowercase()
        val targetSinger = targetSong.singer.trim().lowercase()
        val matchedLocal = localMusic.songs().firstOrNull { item ->
            val n = item.name.trim().lowercase()
            if (n.isEmpty() || n != targetName) return@firstOrNull false
            if (targetSinger.isEmpty()) return@firstOrNull true
            val s = item.singer.trim().lowercase()
            s.isEmpty() || s == targetSinger || s.contains(targetSinger) || targetSinger.contains(s)
        }
        if (matchedLocal != null) {
            targetSong = matchedLocal
            playList = playList.map { if (it.key == song.key) matchedLocal else it }
            local = localMusic.pathFor(matchedLocal)
        }
    }
    val index = playList.indexOfFirst { it.key == targetSong.key }.coerceAtLeast(0)
    // 仅在尚未导入任何音源且未登录任何可播放平台账号时跳转设置；有账号或音源时并发竞速播放。
    if (local.isEmpty() && sources.isEmpty() && !com.lxlia.player.lx.PlatformAccountsService.hasAnyPlaybackAccount()) {
        tab = "设置"
        return
    }
    val sameSongQualitySwitch = preferredBucket.isNotEmpty() && selected?.key == targetSong.key
    selected = targetSong
    if (!sameSongQualitySwitch) {
        coverColors = EMPTY_COVER_COLORS
    }
    autoMixPreloadToken++
    autoMixPreloadInFlight = false
    autoMixPreloadAttempts = 0
    autoMixPreloadKey = ""
    autoMixTriggeredKey = ""
    autoMixPreloadedSourceId = ""
    autoMixPreloadedSourceName = ""
    autoMixPreloadedQuality = ""
    currentAutoMixPlan = null
    queue = playList
    positionMs = startMs.coerceAtLeast(0)
    livePositionMs = positionMs
    duration = targetSong.durationMs
    if (!sameSongQualitySwitch) {
        resetLyricsForSong(targetSong.key)
    }
    resolving = true
    error = ""
    playbackUrl = ""
    if (preferredBucket.isEmpty()) {
        currentResolvedSourceId = ""
        currentResolvedSourceName = ""
        currentActualQuality = ""
        pendingQualitySwitchKey = ""
        pendingQualitySwitchTarget = ""
    }
    if (!sameSongQualitySwitch) {
        updateSmartStage(false)
        loadCoverColors(targetSong)
        loadLyricsFor(targetSong)
    }
    refreshAutoMixPlan()
    PlaybackController.playFromList(playList, index, startMs, autoPlay, preferredBucket = preferredBucket)
}

fun AppViewModel.togglePlayback() {
    if (soundfieldState.mode == "slave") {
        com.lxlia.player.audio.SoundfieldEngine.sendRemotePlayback("toggle")
        return
    }
    if (resolving) return
    if (playing) {
        PlaybackController.pause()
    } else if (PlaybackController.current?.key != selected?.key || !PlaybackController.resume()) {
        val song = selected
        if (song == null) {
            tab = "发现"
            openSearch()
            return
        }
        val rawPos = maxOf(livePositionMs, positionMs, pendingPlayback?.positionMs ?: 0L)
        val dur = maxOf(duration, song.durationMs)
        val resumePos = if (dur > 5000L && rawPos >= dur - 2500L) 0L else rawPos
        playSong(song, queue.ifEmpty { listOf(song) }, resumePos, true, playingFromSearch)
        return
    }
    duration = PlaybackController.durationMs
    syncPlaybackState()
}

fun AppViewModel.advance(step: Int) {
    if (soundfieldState.mode == "slave") {
        com.lxlia.player.audio.SoundfieldEngine.sendRemotePlayback(if (step < 0) "prev" else "next")
        return
    }
    PlaybackController.advance(step)
}

fun AppViewModel.removeFromQueue(song: Song) {
    val next = PlaybackController.removeFromQueue(song.key)
    queue = next
    if (next.isEmpty()) {
        selected = null
        playing = false
        positionMs = 0L
        livePositionMs = 0L
        duration = 0L
    }
    autoMixPreloadKey = ""
    autoMixPreloadRetryAt = 0L
    autoMixTriggeredKey = ""
    refreshAutoMixPlan()
    savePlayback(true)
    notify("已从播放队列移除「${song.name}」", 1600)
}

fun AppViewModel.playNext(song: Song) {
    if (queue.isEmpty() || selected == null) {
        playSong(song, listOf(song))
        return
    }
    if (selected?.key == song.key) {
        notify("当前正在播放「${song.name}」", 1600)
        return
    }
    val next = PlaybackController.enqueueNext(song)
    queue = next
    autoMixPreloadKey = ""
    autoMixPreloadRetryAt = 0L
    autoMixTriggeredKey = ""
    refreshAutoMixPlan()
    savePlayback(true)
    notify("已设为下一首播放「${song.name}」", 1600)
}

fun AppViewModel.applyQueueOrder(keys: List<String>) {
    queueOrderOpen = false
    val next = PlaybackController.reorderQueue(keys)
    queue = next
    autoMixPreloadKey = ""
    autoMixPreloadRetryAt = 0L
    autoMixTriggeredKey = ""
    refreshAutoMixPlan()
    savePlayback(true)
    notify("已更新播放队列顺序", 1600)
    maybeReturnToParentSheet()
}

fun AppViewModel.seek(timeMs: Long) {
    val target = timeMs.coerceAtLeast(0L)
    if (soundfieldState.mode == "slave") {
        com.lxlia.player.audio.SoundfieldEngine.sendRemotePlayback("seek", target)
        return
    }
    positionMs = target
    livePositionMs = target
    lastPositionUiAt = System.currentTimeMillis()
    scheduleLanPlaybackAnnounce(force = true)
    autoMixTriggeredKey = ""
    autoMixPreloadRetryAt = 0L
    PlaybackController.seek(target)
}

fun AppViewModel.setPlayMode(value: String) {
    mode = value
    PlaybackController.setMode(value)
    refreshAutoMixPlan()
    save()
}

fun AppViewModel.refreshQualityOptions(bucket: String) {
    if (!refreshingQuality.add(bucket)) return
    viewModelScope.launch {
        try {
            when (bucket) {
                "lx" -> {
                    val song = selected
                    if (song == null || song.source == "local" || !engine.ready) {
                        notify("当前没有可查询的在线音源")
                        return@launch
                    }
                    val supported = QualityCatalog.optionsFor("lx").filter { host.quality(song.source, it.value) == it.value }
                    notify("当前音源支持 " + supported.joinToString("、") { it.shortLabel }, 2400)
                    return@launch
                }
                "hw" -> {
                    if (!huaweiStatus.loggedIn) { notify("请先登录华为音乐"); return@launch }
                    HuaweiMusicService.refreshMembership()
                    refreshHuaweiStateFromService()
                }
                else -> {
                    val rec = PlatformAccountsService.refreshAccount(bucket)
                    refreshAccountsStateFromService()
                    if (!rec.loggedIn) { notify("请先登录" + QualityCatalog.bucketLabel(bucket)); return@launch }
                    if (rec.lastError.isNotBlank() || !rec.membershipVerified) {
                        notify("会员权益未能核实，请稍后重试")
                        return@launch
                    }
                }
            }
            val opts = QualityCatalog.optionsFor(bucket, entitlementTierForBucket(bucket))
            notify(QualityCatalog.bucketLabel(bucket) + "音质已刷新 · " + opts.joinToString("、") { it.shortLabel }, 2500)
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (_: Exception) {
            notify("音质刷新失败，请检查登录状态和网络后重试")
        } finally {
            refreshingQuality.remove(bucket)
        }
    }
}

internal fun AppViewModel.checkHuaweiSpatialRoute() {
    if (qualityPrefs["hw"] != "spatial" || HuaweiSpatialOutput.ready(app)) return
    setQuality("flac", "hw")
    notify("当前输出不支持华为空间音频，已恢复默认音质")
}

fun AppViewModel.setQuality(value: String, bucketOverride: String? = null, showToast: Boolean = false) {
    val bucket = com.lxlia.player.model.QualityCatalog.normalizeBucket(bucketOverride ?: activeQualityBucket())
    val maxTier = entitlementTierForBucket(bucket)
    val normVal = com.lxlia.player.model.QualityCatalog.clampForTier(bucket, value, maxTier, "128k")
    if (bucket == "hw" && value == "spatial") {
        if (normVal != "spatial") {
            notify("请先刷新华为音乐超钻会员权益")
            return
        }
        if (!HuaweiSpatialOutput.ready(app)) {
            checkHuaweiSpatialRoute()
            notify("请佩戴指定耳机，并开启系统空间音频")
            return
        }
        setAudioFx(com.lxlia.player.audio.AudioFxConfig(spatialMode = "off", customBands = audioFx.customBands))
    }
    val prevEffective = com.lxlia.player.model.QualityCatalog.clampForTier(bucket, qualityPrefs[bucket] ?: quality, maxTier, "128k")
    val nextPrefs = qualityPrefs.toMutableMap().apply { put(bucket, normVal) }
    val changed = prevEffective != normVal || qualityPrefs[bucket] != normVal
    qualityPrefs = com.lxlia.player.model.QualityCatalog.normalizePrefs(nextPrefs, quality)
    if (bucket == "lx") quality = normVal
    engine.setQualityPrefs(qualityPrefs)
    save()
    val bLabel = com.lxlia.player.model.QualityCatalog.bucketLabel(bucket)
    val qLabel = com.lxlia.player.model.QualityCatalog.labelFor(bucket, normVal)
    val cur = selected
    val curBucket = activeQualityBucket()
    val actualNorm = if (currentActualQuality.isNotEmpty()) {
        com.lxlia.player.model.QualityCatalog.normalizeValue(curBucket, currentActualQuality, "")
    } else ""
    val needsReload = cur != null &&
        cur.source != "local" &&
        bucket == curBucket &&
        (changed || (actualNorm.isNotEmpty() && actualNorm != normVal) || downloads.offline(cur).isNotEmpty())
    if (needsReload && cur != null) {
        if (showToast) {
            notify("正在切换${bLabel}音质至 $qLabel…", 1400)
            pendingQualitySwitchKey = cur.key
            pendingQualitySwitchTarget = normVal
        }
        val resumeMs = maxOf(livePositionMs, positionMs).coerceAtLeast(0L)
        val wantPlay = playing || desiredPlayDuringSwitch || PlaybackController.isResolving
        desiredPlayDuringSwitch = wantPlay
        autoMixPreloadToken++
        autoMixPreloadInFlight = false
        autoMixPreloadedSourceId = ""
        autoMixPreloadedSourceName = ""
        autoMixPreloadedQuality = ""
        PlaybackController.cancelAutoMix()
        playSong(
            cur,
            queue.ifEmpty { listOf(cur) },
            startMs = resumeMs,
            autoPlay = wantPlay,
            preserveQueue = true,
            preserveRoam = roamMode,
            preferredBucket = bucket,
        )
    } else if (showToast) {
        notify("已保存${bLabel}默认音质为 $qLabel", 1600)
    }
}

fun AppViewModel.cycleField(field: String) {
    when (field) {
        "style" -> {
            val modes = com.lxlia.player.model.MINE_RADIO_MODES
            val index = modes.indexOfFirst { it.id == styleName }
            styleName = modes[(index + 1) % modes.size].id
        }
        "mode" -> {
            val values = PlaybackController.modeValues
            setPlayMode(values[(values.indexOf(mode).coerceAtLeast(0) + 1) % values.size])
        }
        "quality" -> {
            val b = activeQualityBucket()
            val opts = com.lxlia.player.model.QualityCatalog.optionsFor(b, entitlementTierForBucket(b))
            val values = opts.map { it.value }
            val cur = effectiveQualityForSong()
            val idx = values.indexOf(cur).coerceAtLeast(0)
            setQuality(values[(idx + 1) % values.size], bucketOverride = b, showToast = true)
        }
    }
    save()
}

fun AppViewModel.liked(song: Song): Boolean = song.key in likedKeys

private fun AppViewModel.switchSearchQueueToPlaylist(song: Song, target: MusicPlaylist): Boolean {
    if (searchOpen) searchAddedPlaylistMap[song.key] = target.id
    if (playingFromSearch && selected?.key == song.key && target.songs.isNotEmpty()) {
        queue = target.songs
        PlaybackController.replaceQueueKeepPlaying(target.songs)
        playingFromSearch = false
        refreshAutoMixPlan()
        savePlayback(true)
        return true
    }
    return false
}

fun AppViewModel.likeLocalDirect(song: Song, silent: Boolean = false): Boolean {
    val existingFav = playlists.firstOrNull { it.isFavorite }
    val favorite = (existingFav ?: createPlaylist("我的收藏", true)).copy(
        isFavorite = true,
        name = existingFav?.name?.takeIf { it.isNotEmpty() && it != "我喜欢的" } ?: "我的收藏",
    )
    val baseLists = if (existingFav == null) playlists + favorite else playlists
    val wasLiked = favorite.songs.any { it.key == song.key }
    val next = playlistWithSong(favorite, song, wasLiked)
    playlists = baseLists.map { if (it.id == next.id) next else it }
    if (openedPlaylist?.id == next.id) {
        openedPlaylist = next.copy(songs = displayFavoriteSongs())
    }
    if (!wasLiked && switchSearchQueueToPlaylist(song, next)) {
        if (!silent) notify("已收藏，后续播放已切换为「我的收藏」", 2200)
    } else if (!silent) {
        notify(if (wasLiked) "已取消收藏" else "已添加到「我的收藏」", 1600)
    }
    save()
    scheduleAutoPlaylistSync()
    refreshPersonalizationIfNeeded()
    return !wasLiked
}

fun AppViewModel.like(song: Song) {
    val loggedIn = loggedInAccountPlatforms()
    if (!isMergedPlatformFavorites() && loggedIn.isNotEmpty()) {
        openHuaweiFavoritePicker(song)
        return
    }
    val want = !liked(song)
    val mergedCopies = buildList {
        add(song)
        addAll(song.altSongs)
    }
    if (!want) {
        mergedCopies.forEach { copy ->
            if (isLocalLiked(copy)) likeLocalDirect(copy, silent = loggedIn.isNotEmpty())
        }
    } else if (!isLocalLiked(song)) {
        likeLocalDirect(song, silent = loggedIn.isNotEmpty())
    }
    if (isMergedPlatformFavorites() && loggedIn.isNotEmpty()) {
        val nativePlat = com.lxlia.player.lx.PlaybackRacer.normalizeAccountPlatform(song.source)
        val prefPlat = accountsStatus.settings.preferredPlayPlatform
        val targetPairs: List<Pair<String, Song>> = if (want) {
            when {
                prefPlat.isNotEmpty() && prefPlat in loggedIn -> {
                    val matchCopy = mergedCopies.firstOrNull { com.lxlia.player.lx.PlaybackRacer.normalizeAccountPlatform(it.source) == prefPlat } ?: song
                    listOf(prefPlat to matchCopy)
                }
                nativePlat.isNotEmpty() && nativePlat in loggedIn -> listOf(nativePlat to song)
                else -> loggedIn.filter { p ->
                    if (p == "hw") huaweiStatus.config.syncFavorites
                    else accountsStatus.accounts[p]?.syncOptions?.syncFavorites != false
                }.map { it to song }
            }
        } else {
            loggedIn.mapNotNull { p ->
                val matchCopy = mergedCopies.firstOrNull { isSongLikedOnPlatform(it, p) }
                if (matchCopy != null) p to matchCopy else null
            }
        }
        if (targetPairs.isEmpty()) {
            notify(if (want) "已添加到「我的收藏」" else "已取消收藏", 1600)
        } else {
            targetPairs.forEachIndexed { idx, (p, targetSong) ->
                togglePlatformFavoriteBidirectional(p, targetSong, forceWant = want, silent = idx > 0)
            }
        }
    }
}

fun AppViewModel.collectSongsBatch(songs: List<Song>) {
    if (songs.isEmpty()) return
    val existingFav = playlists.firstOrNull { it.isFavorite }
    val favorite = (existingFav ?: createPlaylist("我的收藏", true)).copy(
        isFavorite = true,
        name = existingFav?.name?.takeIf { it.isNotEmpty() && it != "我喜欢的" } ?: "我的收藏",
    )
    val baseLists = if (existingFav == null) listOf(favorite) + playlists else playlists
    val existingKeys = favorite.songs.mapTo(HashSet()) { it.key }
    val toAdd = mutableListOf<Song>()
    for (song in songs) {
        if (existingKeys.add(song.key)) toAdd.add(song)
    }
    if (toAdd.isEmpty()) {
        notify("所选歌曲均已收藏", 1800)
        return
    }
    val nextSongs = toAdd + favorite.songs
    val next = favorite.copy(
        songs = nextSongs,
        songIds = nextSongs.map { it.key },
        updatedAt = System.currentTimeMillis(),
    )
    playlists = baseLists.map { if (it.id == next.id) next else it }
    if (openedPlaylist?.id == next.id) {
        openedPlaylist = if (next.isFavorite && isMergedPlatformFavorites()) {
            val merged = displayFavoriteSongs()
            next.copy(songs = merged, songIds = merged.map { it.key })
        } else next
    }
    save()
    scheduleAutoPlaylistSync()
    refreshPersonalizationIfNeeded()
    notify("已批量收藏 ${toAdd.size} 首歌曲", 2000)
}

fun AppViewModel.openBatchCollectPicker(songs: List<Song>, title: String = "选择要收藏的歌曲") {
    val distinct = songs.distinctBy { it.key }
    if (distinct.isEmpty()) {
        notify("当前列表没有可收藏的歌曲", 2000)
        return
    }
    batchCollectPickerTitle = title
    batchCollectPickerSongs = distinct
}

fun AppViewModel.collectSongsToPlaylist(
    songs: List<Song>,
    targetPlaylistId: String?,
    newPlaylistName: String? = null,
) {
    val clean = songs.distinctBy { it.key }
    if (clean.isEmpty()) return
    val cleanNew = newPlaylistName?.trim().orEmpty()
    if (cleanNew.isNotEmpty()) {
        val created = createPlaylist(cleanNew, false).copy(
            songs = clean,
            songIds = clean.map { it.key },
            updatedAt = System.currentTimeMillis(),
        )
        playlists = playlists + created
        save()
        scheduleAutoPlaylistSync()
        refreshPersonalizationIfNeeded()
        notify("已新建「$cleanNew」并收藏 ${clean.size} 首歌曲", 2200)
        return
    }
    if (targetPlaylistId.isNullOrBlank()) {
        val existingFav = playlists.firstOrNull { it.isFavorite }
        val favorite = (existingFav ?: createPlaylist("我的收藏", true)).copy(
            isFavorite = true,
            name = existingFav?.name?.takeIf { it.isNotEmpty() && it != "我喜欢的" } ?: "我的收藏",
        )
        val baseLists = if (existingFav == null) listOf(favorite) + playlists else playlists
        val existingKeys = favorite.songs.mapTo(HashSet()) { it.key }
        val toAdd = clean.filter { existingKeys.add(it.key) }
        val skipped = clean.size - toAdd.size
        if (toAdd.isEmpty()) {
            notify("所选歌曲均已在「我的收藏」中", 1800)
            return
        }
        val nextSongs = toAdd + favorite.songs
        val next = favorite.copy(
            songs = nextSongs,
            songIds = nextSongs.map { it.key },
            updatedAt = System.currentTimeMillis(),
        )
        playlists = baseLists.map { if (it.id == next.id) next else it }
        if (openedPlaylist?.id == next.id) openedPlaylist = next
        save()
        scheduleAutoPlaylistSync()
        refreshPersonalizationIfNeeded()
        notify(
            if (skipped > 0) "已收藏 ${toAdd.size} 首到「我的收藏」（跳过 $skipped 首重复）"
            else "已收藏 ${toAdd.size} 首到「我的收藏」",
            2200,
        )
        return
    }
    val target = playlists.firstOrNull { it.id == targetPlaylistId } ?: return
    val existingKeys = target.songs.mapTo(HashSet()) { it.key }
    val toAdd = clean.filter { existingKeys.add(it.key) }
    val skipped = clean.size - toAdd.size
    if (toAdd.isEmpty()) {
        notify("所选歌曲均已在「${target.name}」中", 1800)
        return
    }
    val nextSongs = toAdd + target.songs
    val next = target.copy(
        songs = nextSongs,
        songIds = nextSongs.map { it.key },
        updatedAt = System.currentTimeMillis(),
    )
    playlists = playlists.map { if (it.id == next.id) next else it }
    if (openedPlaylist?.id == next.id) openedPlaylist = next
    save()
    scheduleAutoPlaylistSync()
    refreshPersonalizationIfNeeded()
    if (playlistPlatformOf(target) != "lm") {
        toAdd.forEach { s -> syncCloudPlaylistSongIfNeeded(target.id, s, add = true) }
    }
    notify(
        if (skipped > 0) "已收藏 ${toAdd.size} 首到「${target.name}」（跳过 $skipped 首重复）"
        else "已收藏 ${toAdd.size} 首到「${target.name}」",
        2200,
    )
}

/** 严格过滤掉收藏/我喜欢、最近播放与本地音乐，仅保留可添加歌曲的目标歌单。 */
fun isAddTargetPlaylist(playlist: MusicPlaylist): Boolean {
    if (playlist.isFavorite) return false
    if (playlist.kind.isNotEmpty() && playlist.kind != "lx") return false
    val id = playlist.id.trim().lowercase()
    if (id.isEmpty()) return false
    if (id == "huawei-favorites" || id == "huawei-recent") return false
    if (id.endsWith(":fav") || id.endsWith(":recent")) return false
    return true
}

/** 固定独立页两步流程（先选平台、再选该平台下的非收藏歌单，可随时返回重选平台）。 */
fun AppViewModel.addToPlaylist(song: Song, preserveReturnParent: Boolean = false) {
    val candidates = playlists.filter { isAddTargetPlaylist(it) }
    moreSubSheet = ""
    if (!preserveReturnParent) returnSheetAfterSub = ""
    addToPlaylistSong = song
    addToPlaylistChoices = candidates
    addToPlaylistPlatform = ""
    sheet = "添加到歌单"
    showSheet = true
}

fun AppViewModel.commitAddToPlaylist(playlistId: String) {
    val song = addToPlaylistSong
    val list = playlists.firstOrNull { it.id == playlistId }
    if (song == null || list == null) {
        showSheet = false
        addToPlaylistSong = null
        addToPlaylistPlatform = ""
        returnSheetAfterSub = ""
        return
    }
    val next = playlistWithSong(list, song)
    playlists = playlists.map { if (it.id == next.id) next else it }
    if (openedPlaylist?.id == next.id) openedPlaylist = next
    val switched = switchSearchQueueToPlaylist(song, next)
    save()
    scheduleAutoPlaylistSync()
    syncCloudPlaylistSongIfNeeded(list.id, song, add = true)
    message = if (switched) "已添加到「${list.name}」，后续播放已切换为该歌单" else "已添加到「${list.name}」"
    notify(message, if (switched) 2200 else 1800)
    showSheet = false
    addToPlaylistSong = null
    addToPlaylistPlatform = ""
    returnSheetAfterSub = ""
}

fun AppViewModel.downloadSong(song: Song) {
    if (!engine.ready && !com.lxlia.player.lx.PlatformAccountsService.hasAnyPlaybackAccount()) {
        error = "先启用音源或登录音乐平台账号再下载"
        notify(error)
        tab = "设置"
        return
    }
    if (downloads.offline(song).isNotEmpty()) {
        notify("「${song.name}」已下载完成", 2000)
        return
    }
    val added = downloads.enqueueBatch(
        listOf(com.lxlia.player.lx.DownloadEnqueueSpec(song = song, quality = effectiveQualityForSong(song)))
    )
    if (added > 0) {
        message = "已加入下载队列「${song.name}」，可在曲库下载页精准管理"
        notify(message, 2400)
    } else {
        notify("「${song.name}」已在下载队列中", 2000)
    }
}

/** 批量下载选歌弹窗：让用户自主勾选要下载的曲目后再拉起目录选择器（#1）。 */
fun AppViewModel.openBatchDownloadPicker(songs: List<Song>, title: String = "选择要下载的歌曲") {
    val onlineSongs = songs
        .filter { it.source != "local" && localMusic.pathFor(it).isEmpty() }
        .distinctBy { it.key }
    if (onlineSongs.isEmpty()) {
        notify("当前列表没有可下载的在线歌曲", 2000)
        return
    }
    val needsNetwork = onlineSongs.any { downloads.offline(it).isEmpty() }
    if (needsNetwork && !engine.ready && !com.lxlia.player.lx.PlatformAccountsService.hasAnyPlaybackAccount()) {
        error = "先启用音源或登录音乐平台账号再批量下载"
        notify(error)
        tab = "设置"
        return
    }
    batchDownloadPickerTitle = title
    batchDownloadPickerSongs = onlineSongs
}

/** 批量下载：拉起系统目录选择器（SAF OpenDocumentTree），把所有歌曲（含已私有缓存曲目）真正写入可见目录。 */
fun AppViewModel.downloadBatch(songs: List<Song>) {
    val onlineSongs = songs
        .filter { it.source != "local" && localMusic.pathFor(it).isEmpty() }
        .distinctBy { it.key }
    if (onlineSongs.isEmpty()) {
        notify("当前列表没有可下载的在线歌曲", 2000)
        return
    }
    val needsNetwork = onlineSongs.any { downloads.offline(it).isEmpty() }
    if (needsNetwork && !engine.ready && !com.lxlia.player.lx.PlatformAccountsService.hasAnyPlaybackAccount()) {
        error = "先启用音源或登录音乐平台账号再批量下载"
        notify(error)
        tab = "设置"
        return
    }
    pendingBatchDownloadSongs = onlineSongs
    batchFolderPickRequest = System.nanoTime()
}

fun AppViewModel.executeBatchDownloadToTree(treeUri: android.net.Uri) {
    val songs = pendingBatchDownloadSongs
    pendingBatchDownloadSongs = emptyList()
    if (songs.isEmpty()) return
    runCatching {
        app.contentResolver.takePersistableUriPermission(
            treeUri,
            android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION or android.content.Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
        )
    }
    batchDownloadJob?.cancel()
    batchDownloadJob = viewModelScope.launch {
        val toQueue = mutableListOf<com.lxlia.player.lx.DownloadEnqueueSpec>()
        val cachedSongs = mutableListOf<Song>()
        for (song in songs) {
            if (downloads.offline(song).isNotEmpty()) cachedSongs.add(song)
            else if (!downloads.isDownloadedOrActive(song)) {
                toQueue.add(com.lxlia.player.lx.DownloadEnqueueSpec(song = song, quality = effectiveQualityForSong(song), targetTreeUri = treeUri))
            }
        }
        val queued = if (toQueue.isNotEmpty()) downloads.enqueueBatch(toQueue) else 0
        var exported = 0
        for (song in cachedSongs) {
            runCatching { if (downloads.exportOfflineToTree(song, treeUri)) exported++ }
        }
        val summary = buildString {
            if (queued > 0) append("已加入下载队列 $queued 首（限流 2 线程，可在曲库下载页管理）")
            if (exported > 0) {
                if (queued > 0) append("，")
                append("导出已缓存 $exported 首")
            }
            if (queued == 0 && exported == 0) append("所选歌曲已在下载队列中")
        }
        message = summary
        notify(summary, 3200)
    }
}

fun AppViewModel.cancelDownload(id: String) {
    downloads.cancel(id)
}

fun AppViewModel.pauseDownload(id: String) {
    downloads.pause(id)
}

fun AppViewModel.resumeDownload(id: String) {
    downloads.resume(id)
}

fun AppViewModel.prioritizeDownload(id: String) {
    downloads.prioritize(id)
}

fun AppViewModel.pauseAllDownloads() {
    downloads.pauseAll()
}

fun AppViewModel.resumeAllDownloads() {
    downloads.resumeAll()
}

fun AppViewModel.retryFailedDownloads() {
    downloads.retryFailed()
}

fun AppViewModel.downloadSummaryDetail(): String {
    val active = downloadItems.count { it.state == "downloading" }
    val queued = downloadItems.count { it.state == "queued" }
    val paused = downloadItems.count { it.state == "paused" || it.state == "interrupted" }
    val done = downloadItems.count { it.state == "complete" }
    if (active > 0 || queued > 0) {
        val speed = downloadItems.filter { it.state == "downloading" }.sumOf { it.speedBytesPerSec }
        val speedText = when {
            speed >= 1048576L -> " · ${"%.1f".format(speed / 1048576.0)} MB/s"
            speed > 0L -> " · ${maxOf(1L, speed / 1024L)} KB/s"
            else -> ""
        }
        return "下载中 $active 首${if (queued > 0) " · 排队 $queued 首" else ""}$speedText"
    }
    if (paused > 0) return "已暂停 $paused 首 · $done 首已完成"
    return "$done 首已完成"
}

fun AppViewModel.requestDownloadExport(id: String) {
    pendingDownloadExportId = id
    downloadExportRequest = System.nanoTime()
}

fun AppViewModel.requestBatchDownloadExport(ids: List<String>) {
    val valid = ids.filter { id -> downloadItems.any { it.id == id && it.state == "complete" } }
    if (valid.isEmpty()) return
    if (valid.size == 1) {
        requestDownloadExport(valid[0])
        return
    }
    pendingBatchExportDownloadIds = valid
    batchExportFolderPickRequest = System.nanoTime()
}

fun AppViewModel.exportDownloadsBatchToTree(treeUri: android.net.Uri) {
    val ids = pendingBatchExportDownloadIds
    pendingBatchExportDownloadIds = emptyList()
    if (ids.isEmpty()) return
    viewModelScope.launch {
        runCatching {
            app.contentResolver.takePersistableUriPermission(
                treeUri,
                android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION or android.content.Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
        }
        var okCount = 0
        for (id in ids) {
            try {
                downloads.exportToTree(id, treeUri)
                okCount += 1
            } catch (_: Exception) {}
        }
        notify(if (okCount > 0) "已批量另存 $okCount 首歌曲到所选目录" else "批量另存失败")
    }
}

fun AppViewModel.exportDownload(uri: android.net.Uri) {
    val id = pendingDownloadExportId ?: return
    pendingDownloadExportId = null
    viewModelScope.launch {
        try {
            downloads.exportTo(id, uri)
            runCatching { app.contentResolver.takePersistableUriPermission(uri,
                android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION or android.content.Intent.FLAG_GRANT_WRITE_URI_PERMISSION) }
            notify("已保存到系统所选位置")
        } catch (exception: Exception) {
            error = "保存失败：${exception.message}"
            notify(error)
        }
    }
}

/** 将补齐的封面同步写回当前选中曲目、播放队列、搜索结果、最近播放、首页与曲库歌单。 */
fun AppViewModel.applyHydratedCovers(covers: Map<String, String>) {
    if (covers.isEmpty()) return
    fun patchSongs(list: List<Song>): Pair<List<Song>, Boolean> {
        var changed = false
        val next = list.map { item ->
            val url = covers[item.key]
            if (!url.isNullOrEmpty() && item.coverUrl.isEmpty()) {
                changed = true
                item.copy(coverUrl = url)
            } else item
        }
        return next to changed
    }

    selected?.let { cur ->
        val url = covers[cur.key]
        if (!url.isNullOrEmpty() && cur.coverUrl.isEmpty()) {
            selected = cur.copy(coverUrl = url)
        }
    }
    PlaybackController.applyCoverMap(covers)
    downloads.updateCovers(covers)

    val (nextQueue, queueChanged) = patchSongs(queue)
    if (queueChanged) queue = nextQueue

    val (nextResults, resultsChanged) = patchSongs(results)
    if (resultsChanged) results = nextResults

    val (nextEntitySongs, entityChanged) = patchSongs(entitySongs)
    if (entityChanged) entitySongs = nextEntitySongs

    val (nextRecent, recentChanged) = patchSongs(recentSongs)
    if (recentChanged) {
        recentSongs = nextRecent
        store.saveRecentSongs(Song.listToJson(nextRecent))
        if (openedPlaylist?.kind == "recent") {
            openedPlaylist = openedPlaylist?.copy(songs = nextRecent)
        }
    }

    homeFeed?.let { feed ->
        val (nextForYou, fyChanged) = patchSongs(feed.forYou)
        val (nextSimilar, simChanged) = patchSongs(feed.similar)
        val (nextDaily, dailyChanged) = patchSongs(feed.dailySongs)
        val (nextNew, newChanged) = patchSongs(feed.newSongs)
        val dailyCover = feed.daily?.cover.orEmpty().ifEmpty {
            nextDaily.firstOrNull { it.coverUrl.isNotEmpty() }?.coverUrl.orEmpty()
        }
        val dailyObjChanged = feed.daily != null && dailyCover.isNotEmpty() && dailyCover != feed.daily.cover
        if (fyChanged || simChanged || dailyChanged || newChanged || dailyObjChanged) {
            val updatedFeed = feed.copy(
                forYou = if (fyChanged) nextForYou else feed.forYou,
                similar = if (simChanged) nextSimilar else feed.similar,
                dailySongs = if (dailyChanged) nextDaily else feed.dailySongs,
                newSongs = if (newChanged) nextNew else feed.newSongs,
                daily = if (dailyObjChanged) feed.daily?.copy(cover = dailyCover) else feed.daily,
            )
            homeFeed = updatedFeed
            store.saveHomeCache("all", updatedFeed.toJson().toString())
        }
    }

    openedPlaylist?.let { opened ->
        val (nextOpenedSongs, openedChanged) = patchSongs(opened.songs)
        if (openedChanged) {
            openedPlaylist = opened.copy(songs = nextOpenedSongs)
        }
    }

    var playlistsMutated = false
    val nextPlaylists = playlists.map { pl ->
        val (patched, plChanged) = patchSongs(pl.songs)
        if (plChanged) {
            playlistsMutated = true
            pl.copy(songs = patched)
        } else pl
    }
    if (playlistsMutated) {
        playlists = nextPlaylists
        save()
    }
}

/** 异步批量补齐列表中缺失的歌曲封面（自带 30s 请求去重）。 */
fun AppViewModel.hydrateCoversFor(songs: List<Song>) {
    val now = System.currentTimeMillis()
    val candidates = songs
        .filter { it.coverUrl.isEmpty() && it.source != "local" && it.id.isNotEmpty() }
        .distinctBy { it.key }
        .filter { song ->
            val prev = coverAttemptAt[song.key] ?: 0L
            if (now - prev < 30_000L) false else {
                coverAttemptAt[song.key] = now
                true
            }
        }
    if (candidates.isEmpty()) return
    viewModelScope.launch {
        val covers = runCatching { engine.fetchSongCovers(candidates) }.getOrDefault(emptyMap())
        if (covers.isNotEmpty()) {
            applyHydratedCovers(covers)
        }
    }
}

/** 检查曲库中暂无任何封面的歌单，主动补齐前几首歌曲封面并持久化，杜绝无封面歌单卡。 */
fun AppViewModel.hydrateLibraryPlaylistCovers() {
    val seeds = mutableListOf<Song>()
    for (pl in playlists) {
        if (pl.kind == "lx" && pl.songs.isNotEmpty() && pl.songs.none { it.coverUrl.isNotEmpty() }) {
            seeds.addAll(pl.songs.take(3))
        }
    }
    if (recentSongs.isNotEmpty() && recentSongs.first().coverUrl.isEmpty()) {
        seeds.addAll(recentSongs.take(3))
    }
    if (seeds.isNotEmpty()) {
        hydrateCoversFor(seeds)
    }
}

fun AppViewModel.openSwitchPlatformFromQueue(queueIndex: Int, song: Song) {
    if (song.source == "local") return
    openSubSheetFromSheet("播放队列") {
        switchPlatformTarget = SwitchPlatformTarget(
            song = song,
            fromQueue = true,
            queueIndex = queueIndex,
        )
    }
}

/** 从播控栏「更多」独立触发切换当前歌曲平台（#12）。 */
fun AppViewModel.openSwitchPlatformFromPlayer(song: Song) {
    if (song.source == "local") {
        notify("本地音频无需切换平台", 1600)
        return
    }
    val qIdx = queue.indexOfFirst { it.key == song.key }
    closeSheet()
    switchPlatformTarget = SwitchPlatformTarget(
        song = song,
        fromQueue = true,
        queueIndex = qIdx,
    )
}

/** 当前曲目就绪后在后台静默预解析下一首的音源 URL，切歌秒开（#9）。 */
fun AppViewModel.preResolveNextTrack() {
    val next = peekNextQueueSong() ?: return
    if (next.source == "local" || localMusic.pathFor(next).isNotEmpty() || downloads.offline(next).isNotEmpty()) return
    if (!engine.ready) return
    preResolveJob?.cancel()
    preResolveJob = viewModelScope.launch {
        delay(1200)
        runCatching { engine.preResolveUrl(next) }
    }
}

fun AppViewModel.openSwitchPlatformFromPlaylist(playlist: MusicPlaylist, song: Song) {
    if (song.source == "local") return
    switchPlatformTarget = SwitchPlatformTarget(
        song = song,
        fromQueue = false,
        playlistId = playlist.id,
        playlistKind = playlist.kind,
    )
}

fun AppViewModel.confirmSwitchPlatform(candidate: Song) {
    val target = switchPlatformTarget ?: return
    switchPlatformTarget = null
    val oldSong = target.song
    if (candidate.key == oldSong.key && candidate.coverUrl == oldSong.coverUrl) {
        notify("已是当前所选平台版本", 1500)
        maybeReturnToParentSheet()
        return
    }
    val mergedCandidate = if (candidate.coverUrl.isEmpty() && oldSong.coverUrl.isNotEmpty()) {
        candidate.copy(coverUrl = oldSong.coverUrl)
    } else candidate

    if (target.fromQueue) {
        val nextQueue = queue.toMutableList()
        val idx = if (target.queueIndex in nextQueue.indices && nextQueue[target.queueIndex].key == oldSong.key) {
            target.queueIndex
        } else {
            nextQueue.indexOfFirst { it.key == oldSong.key }
        }
        if (idx in nextQueue.indices) {
            nextQueue[idx] = mergedCandidate
            queue = nextQueue
            PlaybackController.replaceQueueSong(idx, oldSong.key, mergedCandidate)
        }
        // 同时将切换后的可播平台版本写回包含原曲的自建/导入歌单，下次直接可播
        replaceSongInPlaylists(oldSong, mergedCandidate)
        if (selected?.key == oldSong.key) {
            playSong(mergedCandidate, queue, startMs = 0, autoPlay = true)
        } else {
            savePlayback(true)
        }
        if (mergedCandidate.coverUrl.isEmpty()) hydrateCoversFor(listOf(mergedCandidate))
        notify("已切换为${platformName(mergedCandidate.source)}版本", 1800)
        maybeReturnToParentSheet()
        return
    }

    // 来自曲库歌单（自建/导入歌单、我喜欢的、最近播放）
    if (target.playlistKind == "recent") {
        val nextRecent = recentSongs.map { if (it.key == oldSong.key) mergedCandidate else it }.distinctBy { it.key }
        recentSongs = nextRecent
        store.saveRecentSongs(Song.listToJson(nextRecent))
        if (openedPlaylist?.kind == "recent") {
            openedPlaylist = openedPlaylist?.copy(
                songs = nextRecent,
                songIds = nextRecent.map { it.key },
                updatedAt = System.currentTimeMillis(),
            )
        }
    } else {
        val currentList = playlists.firstOrNull { it.id == target.playlistId }
        if (currentList != null) {
            val replaced = mutableListOf<Song>()
            val seen = mutableSetOf<String>()
            for (item in currentList.songs) {
                val nextItem = if (item.key == oldSong.key) mergedCandidate else item
                if (seen.add(nextItem.key)) replaced.add(nextItem)
            }
            val updatedList = currentList.copy(
                songs = replaced,
                songIds = replaced.map { it.key },
                updatedAt = System.currentTimeMillis(),
            )
            playlists = playlists.map { if (it.id == updatedList.id) updatedList else it }
            if (openedPlaylist?.id == updatedList.id) openedPlaylist = updatedList
            save()
            scheduleAutoPlaylistSync()
        }
    }

    // 若该曲同时存在于播放队列或正在播放，一并同步更新
    val queueIdx = queue.indexOfFirst { it.key == oldSong.key }
    if (queueIdx >= 0) {
        val nextQueue = queue.toMutableList()
        nextQueue[queueIdx] = mergedCandidate
        queue = nextQueue
        PlaybackController.replaceQueueSong(queueIdx, oldSong.key, mergedCandidate)
    }
    if (selected?.key == oldSong.key) {
        playSong(mergedCandidate, queue.ifEmpty { listOf(mergedCandidate) }, startMs = 0, autoPlay = true)
    } else if (queueIdx >= 0) {
        savePlayback(true)
    }
    if (mergedCandidate.coverUrl.isEmpty()) hydrateCoversFor(listOf(mergedCandidate))
    notify("已切换为${platformName(mergedCandidate.source)}版本", 1800)
}

fun AppViewModel.loadCoverColors(song: Song) {
    viewModelScope.launch {
        if (song.coverUrl.isNotEmpty()) {
            val initialColors = app.coverPalette.colors(song.coverUrl)
            if (selected?.key == song.key) {
                coverColors = initialColors
                updateSmartStage(false)
                syncDesktopLyricsOverlay()
            }
        }
        val assets = if (song.source == "local" && song.coverUrl.isNotEmpty()) null
            else runCatching { engine.songAssets(song) }.getOrNull()
        val cover = assets?.optString("coverUrl").orEmpty().ifEmpty { song.coverUrl }
        if (cover.isNotEmpty() && cover != song.coverUrl) {
            applyHydratedCovers(mapOf(song.key to cover))
        }
        if (selected?.key != song.key && matchedFromSongKey != song.key) return@launch
        val activeSongKey = selected?.key ?: song.key
        if (cover.isNotEmpty()) {
            val colors = app.coverPalette.colors(cover)
            if (selected?.key == activeSongKey) {
                coverColors = colors
                updateSmartStage(false)
                syncDesktopLyricsOverlay()
            }
        }
    }
}

/** 歌词渐进流式秒出 + 100% 级联兜底：直连原生通道、song-assets 与自定义源三路并发，先到先显，逐字/翻译/封面后到无缝原地升级。 */
fun AppViewModel.loadLyricsFor(song: Song, retryCount: Int = 0) {
    val token = ++lyricLoadToken
    lyricLoadingKey = song.key
    if (song.source == "local") {
        val localLines = LyricParser.parse(localMusic.lyricFor(song))
        if (localLines.isNotEmpty() && (selected?.key == song.key || matchedFromSongKey == song.key)) {
            lyricLoadingKey = ""
            lyricsSongKey = selected?.key ?: song.key
            lyrics = localLines
            translatedLyrics = emptyList()
            romajiLyrics = emptyList()
            updateStageTranslations()
            PlaybackController.setLyrics(localLines, lyricOffset)
            return
        }
    }
    viewModelScope.launch {
        var appliedPriority = 0 // 0=none, 1=fastSearch, 2=custom, 3=verifiedSongAssets, 4=exactIdMatch
        suspend fun applyIncoming(media: com.lxlia.player.lx.ResolvedSongMedia, priority: Int) {
            if (token != lyricLoadToken || (selected?.key != song.key && matchedFromSongKey != song.key)) return
            val activeSongKey = selected?.key ?: song.key
            val sameSongLyrics = lyricsSongKey == activeSongKey
            val effectivePriority = if (media.exactIdMatch) 4 else priority
            val incomingHasWords = media.lines.any { it.words.size > 1 }
            val currentHasWords = lyrics.any { it.words.size > 1 }
            var changed = false
            var mainReplaced = false
            val shouldReplaceMain = media.lines.isNotEmpty() && (
                !sameSongLyrics ||
                    lyrics.isEmpty() ||
                    effectivePriority > appliedPriority ||
                    (effectivePriority == appliedPriority && ((incomingHasWords && !currentHasWords) || (!lyricsExactMatched && media.lines.size > lyrics.size)))
                )
            if (shouldReplaceMain) {
                val prevFirst = lyrics.firstOrNull()?.text.orEmpty()
                val nextFirst = media.lines.firstOrNull()?.text.orEmpty()
                mainReplaced = sameSongLyrics && lyrics.isNotEmpty() && (prevFirst != nextFirst || kotlin.math.abs(lyrics.size - media.lines.size) > 4)
                lyricsSongKey = activeSongKey
                appliedPriority = effectivePriority
                if (media.exactIdMatch) lyricsExactMatched = true
                lyrics = media.lines
                changed = true
            }
            if (media.translation.isNotEmpty() && (!sameSongLyrics || mainReplaced || translatedLyrics.isEmpty() || effectivePriority >= appliedPriority)) {
                lyricsSongKey = activeSongKey
                translatedLyrics = media.translation
                changed = true
            } else if ((!sameSongLyrics || mainReplaced) && translatedLyrics.isNotEmpty()) {
                translatedLyrics = emptyList()
                changed = true
            }
            if (media.romaji.isNotEmpty() && (!sameSongLyrics || mainReplaced || romajiLyrics.isEmpty() || effectivePriority >= appliedPriority)) {
                lyricsSongKey = activeSongKey
                romajiLyrics = media.romaji
                changed = true
            } else if ((!sameSongLyrics || mainReplaced) && romajiLyrics.isNotEmpty()) {
                romajiLyrics = emptyList()
                changed = true
            }
            if (changed) {
                updateStageTranslations()
                PlaybackController.setLyrics(if (lyricsSongKey == activeSongKey) lyrics else emptyList(), lyricOffset)
                updateSmartStage(true)
                refreshAutoMixPlan()
            }
            if (media.coverUrl.isNotEmpty() && media.coverUrl != song.coverUrl) {
                applyHydratedCovers(mapOf(song.key to media.coverUrl))
                val colors = app.coverPalette.colors(media.coverUrl)
                if (selected?.key == activeSongKey) {
                    coverColors = colors
                    syncDesktopLyricsOverlay()
                }
            }
        }

        // 三路并发，先到先显，高可信度官方/校验歌词无条件覆写低可信度快查结果。
        val fastJob = if (song.source != "local") {
            viewModelScope.launch {
                val direct = withContext(Dispatchers.IO) {
                    runCatching { com.lxlia.player.lx.LyricService.publicBundle(song) }.getOrNull()
                }
                if (direct != null && (direct.lines.isNotEmpty() || direct.translation.isNotEmpty() || direct.romaji.isNotEmpty())) {
                    val fastExact = song.source == "wy" || song.source == "tx" || song.source == "kw"
                    applyIncoming(
                        com.lxlia.player.lx.ResolvedSongMedia(
                            lines = direct.lines,
                            translation = direct.translation,
                            romaji = direct.romaji,
                            coverUrl = song.coverUrl,
                            exactIdMatch = fastExact,
                        ),
                        priority = if (fastExact) 4 else 1,
                    )
                }
            }
        } else null
        val publicJob = viewModelScope.launch {
            val pub = runCatching { engine.publicSongAssetsMedia(song) }.getOrNull()
            if (pub != null) applyIncoming(pub, priority = 3)
        }
        val customJob = if (song.source != "local") {
            viewModelScope.launch {
                val custom = runCatching { engine.customLyricMedia(song) }.getOrNull()
                if (custom != null && (custom.lines.isNotEmpty() || custom.translation.isNotEmpty() || custom.romaji.isNotEmpty())) {
                    applyIncoming(custom, priority = 2)
                }
            }
        } else null

        fastJob?.join()
        publicJob.join()
        customJob?.join()
        if (lyricLoadingKey == song.key) lyricLoadingKey = ""
        if (token != lyricLoadToken || (selected?.key != song.key && matchedFromSongKey != song.key)) return@launch
        val activeSongKey = selected?.key ?: song.key
        val currentSongHasLyrics = lyricsSongKey == activeSongKey && lyrics.isNotEmpty()
        if (retryCount < 2 && (!currentSongHasLyrics || selected?.coverUrl.isNullOrEmpty())) {
            delay(if (retryCount == 0) 1200 else 3200)
            if (token == lyricLoadToken && (selected?.key == song.key || matchedFromSongKey == song.key)) {
                loadCoverColors(selected ?: song)
                loadLyricsFor(selected ?: song, retryCount = retryCount + 1)
            }
        }
    }
}

fun AppViewModel.reloadLyricExtras() {
    selected?.let { song -> loadLyricsFor(song) }
}

/** 翻译与罗马音按 ±650ms 就近对齐主歌词时间戳后合并为舞台副歌词。 */
fun AppViewModel.updateStageTranslations() {
    val alignedTrans = LyricParser.alignAuxToMain(lyrics, translatedLyrics)
    val alignedRoma = LyricParser.alignAuxToMain(lyrics, romajiLyrics)
    val grouped = linkedMapOf<Long, MutableList<String>>()
    val merged = buildList {
        if (lyricPrefs.showTranslation) addAll(alignedTrans)
        if (lyricPrefs.showRomaji) addAll(alignedRoma)
    }
    val placeholderRe = Regex("^[\\\\/\\-—–_~·•\\s]+$")
    for (line in merged) {
        val clean = line.text.trim()
        if (clean.isEmpty() || placeholderRe.matches(clean)) continue
        val values = grouped.getOrPut(line.timeMs) { mutableListOf() }
        if (!values.contains(clean)) values.add(clean)
    }
    stageTranslations = grouped.entries.sortedBy { it.key }.map { (time, values) ->
        LyricLine(time, values.joinToString("\n"))
    }
    PlaybackController.setTranslationLines(stageTranslations)
    PlaybackController.setAuxLyrics(
        if (lyricPrefs.showTranslation) alignedTrans else emptyList(),
        if (lyricPrefs.showRomaji) alignedRoma else emptyList(),
    )
}

fun AppViewModel.setLyricColorMode(value: String) {
    lyricPrefs = lyricPrefs.copy(colorMode = value)
    save()
}

fun AppViewModel.setLyricPrimary(value: String) {
    lyricPrefs = lyricPrefs.copy(primary = value)
    save()
}

fun AppViewModel.setLyricSecondary(value: String) {
    lyricPrefs = lyricPrefs.copy(secondary = value)
    save()
}

fun AppViewModel.setShowTranslation(value: Boolean) {
    lyricPrefs = lyricPrefs.copy(showTranslation = value)
    mobileDesktopLyricShowTranslation = value
    updateStageTranslations()
    syncDesktopLyricsOverlay()
    save()
    if (value && translatedLyrics.isEmpty()) reloadLyricExtras()
}

fun AppViewModel.setShowRomaji(value: Boolean) {
    lyricPrefs = lyricPrefs.copy(showRomaji = value)
    mobileDesktopLyricShowRomaji = value
    updateStageTranslations()
    syncDesktopLyricsOverlay()
    save()
    if (value && romajiLyrics.isEmpty()) reloadLyricExtras()
}

fun AppViewModel.setLyricScale(value: Float) {
    val rounded = (Math.round(value.coerceIn(0.55f, 1.50f) * 100f) / 100f).coerceIn(0.55f, 1.50f)
    lyricPrefs = lyricPrefs.copy(lyricScale = rounded)
    scheduleSave()
}

fun AppViewModel.setLyricLineSpacing(value: Float) {
    val rounded = (Math.round(value.coerceIn(0.85f, 1.80f) * 100f) / 100f).coerceIn(0.85f, 1.80f)
    lyricPrefs = lyricPrefs.copy(lyricLineSpacing = rounded)
    scheduleSave()
}

fun AppViewModel.setLyricMaxLines(value: Int) {
    lyricPrefs = lyricPrefs.copy(lyricMaxLines = value.coerceIn(0, 10))
    save()
}

fun AppViewModel.setAudioFx(config: com.lxlia.player.audio.AudioFxConfig) {
    if (qualityPrefs["hw"] == "spatial" && (config.spatial || config.spatialMode != "off")) {
        setQuality("flac", "hw")
        notify("已关闭华为空间音频，恢复默认音质")
    }
    audioFx = config
    PlaybackController.setAudioFx(config)
    scheduleSave()
}

fun AppViewModel.setSpatialMode(mode: String) {
    val normalized = if (mode in listOf("off", "system", "binaural")) mode else "system"
    setAudioFx(audioFx.copy(spatialMode = normalized))
    spatialHardwareStatus = PlaybackController.querySpatialStatus(app)
}

fun AppViewModel.requestEarMonitorMode(nextMode: String) {
    if (nextMode == "off") {
        pendingEarMonitorMode = ""
        earMonitor.setMode("off")
        return
    }
    val granted = androidx.core.content.ContextCompat.checkSelfPermission(
        app,
        android.Manifest.permission.RECORD_AUDIO,
    ) == android.content.pm.PackageManager.PERMISSION_GRANTED
    if (!granted) {
        pendingEarMonitorMode = nextMode
        earMonitorPermissionRequest = System.nanoTime()
        return
    }
    val ok = earMonitor.setMode(nextMode)
    if (!ok) {
        notify("耳返启动失败，请检查麦克风占用或权限", 2200)
    }
}

fun AppViewModel.onEarMonitorPermissionResult(granted: Boolean) {
    val target = pendingEarMonitorMode
    val wantSfCal = pendingSoundfieldCalibration
    pendingEarMonitorMode = ""
    pendingSoundfieldCalibration = false
    if (!granted) {
        notify("未获得麦克风权限，请在系统应用权限设置中开启「麦克风」", 3200)
        runCatching {
            val intent = android.content.Intent(
                android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                android.net.Uri.fromParts("package", app.packageName, null),
            ).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
            app.startActivity(intent)
        }
        return
    }
    if (wantSfCal) {
        startSoundfieldCalibration()
        return
    }
    if (target.isNotEmpty()) {
        val ok = earMonitor.setMode(target)
        if (!ok) notify("耳返启动失败，请确认耳机与麦克风未被占用后重试", 2600)
    }
}

fun AppViewModel.soundfieldActive(): Boolean {
    val s = soundfieldState
    return s.active || s.mode == "slave" || (s.mode == "master" && s.nodes.size > 1)
}

fun AppViewModel.soundfieldSummary(): String {
    val s = soundfieldState
    return when {
        s.syncState == "checking" && s.syncText.isNotEmpty() -> s.syncText
        soundfieldActive() -> {
            val rtt = if (s.avgRttMs > 0f) " · 同步 ${s.avgRttMs}ms" else ""
            "声场已同步 · ${s.nodes.size.coerceAtLeast(2)} 台设备$rtt"
        }
        else -> "多设备协同 · 拖拽摆位与智能自检"
    }
}

fun AppViewModel.syncPeerPlayerFromSoundfield(snap: com.lxlia.player.audio.SoundfieldSnapshot) {
    val sl = snap.slave ?: return
    if (PlaybackController.playing) PlaybackController.pause()
    val remoteSong = sl.song
    if (remoteSong != null) {
        val nextKey = "${remoteSong.source}:${remoteSong.id}:${remoteSong.name}"
        if (nextKey != sfPeerSongKey) {
            sfPeerSongKey = nextKey
            pendingPlayback = null
    matchedFromSongKey = ""
            selected = remoteSong
            duration = remoteSong.durationMs
            positionMs = sl.posMs
            livePositionMs = sl.posMs
            resolving = false
            error = ""
            resetLyricsForSong(remoteSong.key)
            updateSmartStage(false)
            loadCoverColors(remoteSong)
            viewModelScope.launch {
                val fetched = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                    com.lxlia.player.audio.SoundfieldEngine.fetchLeaderLyrics()
                }
                val stillSame = sfPeerSongKey == nextKey && soundfieldState.mode == "slave"
                if (stillSame && fetched != null && fetched.optBoolean("ok", false)) {
                    val lArr = fetched.optJSONArray("lines")
                    val mainLines = if (lArr != null) {
                        (0 until lArr.length()).mapNotNull { i ->
                            val o = lArr.optJSONObject(i) ?: return@mapNotNull null
                            val wArr = o.optJSONArray("words")
                            val words = if (wArr != null) {
                                (0 until wArr.length()).mapNotNull { j ->
                                    val wo = wArr.optJSONObject(j) ?: return@mapNotNull null
                                    com.lxlia.player.model.LyricWord(wo.optString("text"), wo.optLong("timeMs"), wo.optLong("durationMs"))
                                }
                            } else emptyList()
                            com.lxlia.player.model.LyricLine(o.optLong("timeMs"), o.optString("text"), words)
                        }
                    } else emptyList()
                    if (mainLines.isNotEmpty()) {
                        val tArr = fetched.optJSONArray("translation")
                        val rArr = fetched.optJSONArray("romaji")
                        val tLines = if (tArr != null) {
                            (0 until tArr.length()).mapNotNull { i ->
                                val o = tArr.optJSONObject(i) ?: return@mapNotNull null
                                com.lxlia.player.model.LyricLine(o.optLong("timeMs"), o.optString("text"))
                            }
                        } else emptyList()
                        val rLines = if (rArr != null) {
                            (0 until rArr.length()).mapNotNull { i ->
                                val o = rArr.optJSONObject(i) ?: return@mapNotNull null
                                com.lxlia.player.model.LyricLine(o.optLong("timeMs"), o.optString("text"))
                            }
                        } else emptyList()
                        lyrics = mainLines
                        translatedLyrics = tLines
                        romajiLyrics = rLines
                        updateStageTranslations()
                        return@launch
                    }
                }
                if (stillSame) {
                    loadLyricsFor(remoteSong)
                }
            }
        } else if (remoteSong.durationMs > 0L && duration != remoteSong.durationMs) {
            duration = remoteSong.durationMs
        }
    }
    if (lyrics.isEmpty() && sl.lyricLine.isNotBlank()) {
        val curMs = sl.posMs.coerceAtLeast(0L)
        val preview = mutableListOf(com.lxlia.player.model.LyricLine((curMs - 500L).coerceAtLeast(0L), sl.lyricLine))
        if (sl.lyricNext.isNotBlank()) {
            preview.add(com.lxlia.player.model.LyricLine(curMs + 3500L, sl.lyricNext))
        }
        lyrics = preview
        if (sl.lyricTrans.isNotBlank()) {
            translatedLyrics = listOf(com.lxlia.player.model.LyricLine((curMs - 500L).coerceAtLeast(0L), sl.lyricTrans))
            updateStageTranslations()
        }
    }
    playing = sl.playing
    if (sfPeerTickJob == null || sfPeerTickJob?.isActive != true) {
        sfPeerTickJob = viewModelScope.launch {
            while (soundfieldState.mode == "slave") {
                val curSl = soundfieldState.slave
                if (curSl != null) {
                    val baseAt = (if (curSl.posAtMasterMs > 0L) curSl.posAtMasterMs else System.currentTimeMillis()) + curSl.clockOffsetMs.toLong()
                    val computed = if (curSl.playing) {
                        val raw = (curSl.posMs + (System.currentTimeMillis() - baseAt)).coerceAtLeast(0L)
                        if (duration > 0L) raw.coerceAtMost(duration) else raw
                    } else {
                        curSl.posMs.coerceAtLeast(0L)
                    }
                    playing = curSl.playing
                    livePositionMs = computed
                    positionMs = computed
                }
                delay(if (showPlayer) 180L else 600L)
            }
        }
    }
}

fun AppViewModel.exitPeerPlayerFromSoundfield() {
    sfPeerTickJob?.cancel()
    sfPeerTickJob = null
    sfPeerSongKey = ""
    pendingPlayback = null
    matchedFromSongKey = ""
    resolving = false
    val cur = selected
    if (cur != null && cur.source == "local" && localMusic.pathFor(cur).isEmpty() && downloads.offline(cur).isEmpty()) {
        val targetName = cur.name.trim().lowercase()
        val targetSinger = cur.singer.trim().lowercase()
        val matchedLocal = localMusic.songs().firstOrNull { item ->
            val n = item.name.trim().lowercase()
            if (n.isEmpty() || n != targetName) return@firstOrNull false
            if (targetSinger.isEmpty()) return@firstOrNull true
            val s = item.singer.trim().lowercase()
            s.isEmpty() || s == targetSinger || s.contains(targetSinger) || targetSinger.contains(s)
        }
        if (matchedLocal != null) {
            selected = matchedLocal
        } else if (cur.name.isNotEmpty()) {
            selected = cur.copy(source = "wy", id = "sf-${cur.name}")
        }
    }
    playing = PlaybackController.playing && PlaybackController.current?.key == selected?.key
}

fun AppViewModel.pushSoundfieldPlaybackMeta(force: Boolean = false, fromBarrier: Boolean = false) {
    if (soundfieldState.mode != "master") return
    if (sfBarrierHoldActive && !fromBarrier) return
    val now = System.currentTimeMillis()
    if (!force && now - lastSoundfieldMetaAt < 260L) return
    lastSoundfieldMetaAt = now
    val curSong = selected
    val targetMs = (livePositionMs + lyricOffset).coerceAtLeast(0L)
    val lyrList = lyrics
    var curIdx = -1
    if (lyrList.isNotEmpty()) {
        for (i in lyrList.indices) {
            if (lyrList[i].timeMs <= targetMs) curIdx = i else break
        }
    }
    val curLine = lyrList.getOrNull(curIdx)
    val nextLine = lyrList.getOrNull(curIdx + 1)
    val curTrans = if (curLine != null && translatedLyrics.isNotEmpty()) {
        translatedLyrics.firstOrNull { kotlin.math.abs(it.timeMs - curLine.timeMs) <= 520L }?.text ?: ""
    } else ""
    val bundleSongKey = curSong?.let { "${it.source}:${it.id}:${it.name}" }.orEmpty()
    val lyricsBundleJson = if (bundleSongKey.isNotEmpty() && lyrList.isNotEmpty()) {
        val bSig = "$bundleSongKey|${lyrList.size}|${translatedLyrics.size}|${romajiLyrics.size}"
        if (bSig != lastSoundfieldLyricsSig) {
            lastSoundfieldLyricsSig = bSig
            org.json.JSONObject()
                .put("songKey", bundleSongKey)
                .put("lines", org.json.JSONArray().apply { lyrList.take(1000).forEach { put(it.toJson()) } })
                .put("translation", org.json.JSONArray().apply { translatedLyrics.take(1000).forEach { put(it.toJson()) } })
                .put("romaji", org.json.JSONArray().apply { romajiLyrics.take(1000).forEach { put(it.toJson()) } })
        } else null
    } else null
    com.lxlia.player.audio.SoundfieldEngine.updatePlaybackMeta(
        playing = playing,
        song = curSong?.let { if (duration > 0L && it.durationMs <= 0L) it.copy(durationMs = duration) else it },
        posMs = livePositionMs,
        lyricLine = curLine?.text ?: "",
        lyricNext = nextLine?.text ?: "",
        lyricTrans = curTrans,
        audioUrl = playbackUrl,
        forcePush = force,
        fromBarrier = fromBarrier,
        lyricsBundle = lyricsBundleJson,
    )
}

fun AppViewModel.recheckSoundfieldSync() {
    if (soundfieldState.syncState == "checking") return
    com.lxlia.player.audio.SoundfieldEngine.triggerLightAlign("manual")
    notify("已发起无感时钟校准（不会中断播放）", 1600)
}

fun AppViewModel.inviteSoundfieldDevice(deviceId: String) {
    val res = com.lxlia.player.audio.SoundfieldEngine.inviteDevice(deviceId)
    res.onSuccess {
        pushSoundfieldPlaybackMeta(force = true)
        notify("已发送声场加入邀请", 1800)
    }.onFailure {
        notify("邀请失败：${it.message}", 2200)
    }
}

fun AppViewModel.removeSoundfieldDevice(deviceId: String) {
    com.lxlia.player.audio.SoundfieldEngine.removeDevice(deviceId)
}

fun AppViewModel.dissolveSoundfield() {
    com.lxlia.player.audio.SoundfieldEngine.dissolve()
    soundfieldCalStatus = ""
    notify("已解散多设备声场", 1800)
}

fun AppViewModel.updateSoundfieldNode(
    deviceId: String,
    x: Float? = null,
    y: Float? = null,
    role: String? = null,
    gain: Float? = null,
    delayMs: Float? = null,
    dragging: Boolean = false,
) {
    com.lxlia.player.audio.SoundfieldEngine.updateNode(deviceId, x, y, role, gain, delayMs, dragging)
}

fun AppViewModel.applySoundfieldPreset(presetId: String) {
    com.lxlia.player.audio.SoundfieldEngine.applyPreset(presetId)
}

fun AppViewModel.chimeSoundfieldNode(deviceId: String) {
    com.lxlia.player.audio.SoundfieldEngine.triggerChime(deviceId, "locate", 80)
    notify("已发送定位试音", 1500)
}

fun AppViewModel.respondSoundfieldInvite(accept: Boolean) {
    com.lxlia.player.audio.SoundfieldEngine.respondInvite(accept)
}

fun AppViewModel.leaveSoundfieldSlave() {
    com.lxlia.player.audio.SoundfieldEngine.leaveSlave()
    notify("已退出声场节点模式", 1800)
}

fun AppViewModel.setSoundfieldSlaveGain(gain: Float) {
    com.lxlia.player.audio.SoundfieldEngine.setSlaveGain(gain)
}

fun AppViewModel.saveSoundfieldRoomPreset(name: String) {
    com.lxlia.player.audio.SoundfieldEngine.saveRoomPreset(name)
    notify("已保存房间声场方案", 1800)
}

fun AppViewModel.deleteSoundfieldRoomPreset(id: String) {
    com.lxlia.player.audio.SoundfieldEngine.deleteRoomPreset(id)
}

fun AppViewModel.applySoundfieldRoomPreset(id: String, name: String) {
    val invited = com.lxlia.player.audio.SoundfieldEngine.applyRoomPreset(id)
    pushSoundfieldPlaybackMeta(force = true)
    notify("已恢复「$name」（邀请 $invited 台在线设备）", 2000)
}

fun AppViewModel.requestSoundfieldCalibration() {
    if (soundfieldCalibrating) return
    val granted = androidx.core.content.ContextCompat.checkSelfPermission(
        app,
        android.Manifest.permission.RECORD_AUDIO,
    ) == android.content.pm.PackageManager.PERMISSION_GRANTED
    if (!granted) {
        pendingSoundfieldCalibration = true
        earMonitorPermissionRequest = System.nanoTime()
        return
    }
    startSoundfieldCalibration()
}

internal fun AppViewModel.startSoundfieldCalibration() {
    if (soundfieldCalibrating) return
    soundfieldCalibrating = true
    soundfieldCalStatus = "准备启动麦克风声学校准…"
    viewModelScope.launch(Dispatchers.IO) {
        val result = com.lxlia.player.audio.SoundfieldEngine.runAcousticCalibration { msg ->
            viewModelScope.launch { soundfieldCalStatus = msg }
        }
        withContext(Dispatchers.Main) {
            soundfieldCalibrating = false
            val text = result.fold(
                onSuccess = { it },
                onFailure = { "校准失败：${it.message}" },
            )
            soundfieldCalStatus = text
            notify(text, 2800)
        }
    }
}

fun AppViewModel.setEarMonitorMicVolume(value: Float) {
    earMonitor.setMicVolume(value)
}

fun AppViewModel.setEarMonitorVocalVolume(value: Float) {
    earMonitor.setVocalVolume(value)
}

fun AppViewModel.setAutoMixEnabled(enabled: Boolean) {
    autoMixEnabled = enabled
    if (!enabled) {
        PlaybackController.cancelAutoMix()
        currentAutoMixPlan = null
        autoMixPreview = ""
        autoMixPreloadToken++
        autoMixPreloadInFlight = false
        autoMixPreloadAttempts = 0
        autoMixPreloadJob?.cancel()
        autoMixPreloadKey = ""
        autoMixTriggeredKey = ""
    } else {
        refreshAutoMixPlan()
    }
    save()
}

fun AppViewModel.peekNextQueueSong(): Song? {
    PlaybackController.peekNextSong()?.let { return it }
    val cur = selected ?: return null
    if (queue.size <= 1 || mode == "单曲循环") return null
    val idx = queue.indexOfFirst { it.key == cur.key }
    if (idx < 0) return null
    if (mode == "顺序播放" && idx >= queue.lastIndex) return null
    val nextIdx = (idx + 1) % queue.size
    return queue.getOrNull(nextIdx)?.takeIf { it.key != cur.key }
}

fun AppViewModel.ensureAutoMixPreload(forceRetry: Boolean = false) {
    if (!autoMixEnabled || resolving || sleepMode == "song" || sleepPendingStop || PlaybackController.autoMixActive) return
    val cur = selected ?: return
    val next = peekNextQueueSong() ?: return
    val plan = currentAutoMixPlan ?: return
    if (!plan.enabled) return
    val pairKey = "${cur.key}->${next.key}"
    val now = System.currentTimeMillis()
    if (PlaybackController.isPreloadedFor(next)) {
        autoMixPreloadKey = pairKey
        autoMixPreloadInFlight = false
        autoMixPreloadRetryAt = 0L
        return
    }
    if (!forceRetry && autoMixPreloadInFlight && autoMixPreloadKey == pairKey && (now - autoMixPreloadStartedAt) < 12_000L) {
        return
    }
    if (!forceRetry && autoMixPreloadKey == pairKey && now < autoMixPreloadRetryAt) {
        return
    }
    if (autoMixPreloadKey != pairKey) {
        autoMixPreloadAttempts = 0
    }
    if (autoMixPreloadAttempts >= 3 && !forceRetry) return
    val attempt = autoMixPreloadAttempts
    autoMixPreloadAttempts++
    val token = ++autoMixPreloadToken
    autoMixPreloadKey = pairKey
    autoMixPreloadInFlight = true
    autoMixPreloadStartedAt = now
    autoMixPreloadRetryAt = now + 12_000L
    val capturedPlan = plan
    autoMixPreloadJob?.cancel()
    autoMixPreloadJob = viewModelScope.launch {
        var usedUrl = ""
        try {
            val rawLocal = localMusic.pathFor(next).ifEmpty { downloads.offline(next) }
            val localPath = rawLocal.removePrefix("file://")
            if (localPath.isNotEmpty()) {
                autoMixPreloadedSourceId = ""
                autoMixPreloadedSourceName = ""
                autoMixPreloadedQuality = ""
                PlaybackController.preloadNext(next, localPath, true, capturedPlan.nextEntryMs)
            } else if (engine.ready || com.lxlia.player.lx.PlatformAccountsService.hasAnyPlaybackAccount()) {
                val badUrls = autoMixFailedUrls[next.key]?.toList().orEmpty()
                val hit = engine.resolveUrlWithMeta(
                    song = next,
                    raceAll = true,
                    silent = true,
                    forceResolve = attempt > 0,
                    preferCrossPlatform = attempt >= 1,
                    excludeUrls = badUrls,
                )
                if (token != autoMixPreloadToken || selected?.key != cur.key) return@launch
                usedUrl = hit.url
                if (hit.url.isNotEmpty()) {
                    autoMixPreloadedSourceId = hit.sourceId
                    autoMixPreloadedSourceName = hit.sourceName
                    autoMixPreloadedQuality = hit.actualQuality
                    PlaybackController.preloadNext(next, hit.url, false, capturedPlan.nextEntryMs)
                } else {
                    throw IllegalStateException("empty preload url")
                }
            } else {
                autoMixPreloadInFlight = false
                autoMixPreloadRetryAt = System.currentTimeMillis() + 3000L
                return@launch
            }
            // 等待副轨 ExoPlayer 进入 STATE_READY（最多 10s），避免坏链静默卡死
            val deadline = System.currentTimeMillis() + 10_000L
            while (token == autoMixPreloadToken && System.currentTimeMillis() < deadline) {
                if (PlaybackController.isPreloadedFor(next)) {
                    autoMixPreloadInFlight = false
                    autoMixPreloadRetryAt = 0L
                    if (playing && !PlaybackController.autoMixActive && selected?.key == cur.key) {
                        tickAutoMix(livePositionMs.takeIf { it > 0L } ?: positionMs, duration)
                    }
                    return@launch
                }
                delay(150)
            }
            if (token != autoMixPreloadToken) return@launch
            if (usedUrl.isNotEmpty()) {
                val list = autoMixFailedUrls.getOrPut(next.key) { mutableListOf() }
                if (usedUrl !in list) list.add(usedUrl)
                while (list.size > 4) list.removeAt(0)
            }
            autoMixPreloadInFlight = false
            autoMixPreloadRetryAt = System.currentTimeMillis() + 2500L
            if (autoMixPreloadAttempts < 3 && autoMixEnabled) {
                delay(1200)
                if (token == autoMixPreloadToken && autoMixEnabled) ensureAutoMixPreload(true)
            }
        } catch (_: Throwable) {
            if (token != autoMixPreloadToken) return@launch
            if (usedUrl.isNotEmpty()) {
                val list = autoMixFailedUrls.getOrPut(next.key) { mutableListOf() }
                if (usedUrl !in list) list.add(usedUrl)
                while (list.size > 4) list.removeAt(0)
            }
            autoMixPreloadInFlight = false
            autoMixPreloadRetryAt = System.currentTimeMillis() + 2500L
            if (autoMixPreloadAttempts < 3 && autoMixEnabled) {
                delay(1200)
                if (token == autoMixPreloadToken && autoMixEnabled) ensureAutoMixPreload(true)
            }
        }
    }
}

fun AppViewModel.prefetchNextLyricsForAutoMix(next: Song) {
    val key = next.key
    if (autoMixNextLyricsCache.containsKey(key) || autoMixNextLyricsPending.contains(key)) return
    if (next.source == "local") {
        autoMixNextLyricsCache[key] = LyricParser.parse(localMusic.lyricFor(next))
        return
    }
    if (next.name.isBlank()) return
    autoMixNextLyricsPending.add(key)
    viewModelScope.launch {
        val lines = runCatching {
            engine.lyricAndCoverBundle(next, needTranslation = false, needRomaji = false).lines
        }.getOrDefault(emptyList())
        autoMixNextLyricsPending.remove(key)
        autoMixNextLyricsCache[key] = lines
        if (autoMixNextLyricsCache.size > 24) {
            val oldest = autoMixNextLyricsCache.keys.firstOrNull()
            if (oldest != null) autoMixNextLyricsCache.remove(oldest)
        }
        val curNext = peekNextQueueSong()
        if (autoMixEnabled && !PlaybackController.autoMixActive && curNext?.key == key) {
            refreshAutoMixPlan()
        }
    }
}

fun AppViewModel.refreshAutoMixPlan() {
    if (!autoMixEnabled) {
        currentAutoMixPlan = null
        autoMixPlanDurationMs = 0L
        autoMixPreview = ""
        return
    }
    val cur = selected ?: return
    val prevNextKey = autoMixNextSongKey
    val next = peekNextQueueSong()
    autoMixNextSongKey = next?.key.orEmpty()
    if (next != null) {
        val pairKey = "${cur.key}->${next.key}"
        if (autoMixTriggeredKey.isNotEmpty() && autoMixTriggeredKey != pairKey) autoMixTriggeredKey = ""
        if (prevNextKey.isNotEmpty() && prevNextKey != next.key && !PlaybackController.autoMixActive) {
            autoMixPreloadToken++
            autoMixPreloadInFlight = false
            autoMixPreloadKey = ""
            autoMixPreloadRetryAt = 0L
            autoMixPreloadAttempts = 0
            autoMixPreloadJob?.cancel()
        }
    }
    val realDur = PlaybackController.durationMs.takeIf { it > 15_000L }
        ?: duration.takeIf { it > 15_000L }
        ?: cur.durationMs
    autoMixPlanDurationMs = realDur
    val cachedNextLyrics = if (next != null) autoMixNextLyricsCache[next.key].orEmpty() else emptyList()
    if (next != null && !autoMixNextLyricsCache.containsKey(next.key)) {
        prefetchNextLyricsForAutoMix(next)
    }
    val plan = com.lxlia.player.audio.AutoMixPlanner.plan(
        currentSong = cur,
        currentDurationMs = realDur,
        currentLyrics = lyrics,
        nextSong = next,
        nextLyrics = cachedNextLyrics,
    )
    currentAutoMixPlan = if (plan.enabled) plan else null
    autoMixPreview = if (plan.enabled && next != null) "${plan.summary} → ${next.name}" else plan.summary
    // 延迟至起播 4.5s 后再预热副轨，避免切歌瞬间与舞台/歌词渲染争抢网络与解码器
    if (plan.enabled && next != null && playing && !resolving && !PlaybackController.autoMixActive && PlaybackController.livePositionMs() >= 4500L) {
        ensureAutoMixPreload(false)
    }
}

fun AppViewModel.tickAutoMix(posMs: Long, durMs: Long) {
    if (!autoMixEnabled || !playing || sleepMode == "song" || sleepPendingStop || PlaybackController.autoMixActive) return
    val cur = selected ?: return
    val next = peekNextQueueSong() ?: return
    val effDur = PlaybackController.durationMs.takeIf { it > 15_000L }
        ?: durMs.takeIf { it > 15_000L }
        ?: cur.durationMs
    var plan = currentAutoMixPlan
    if ((plan == null || kotlin.math.abs(effDur - autoMixPlanDurationMs) > 2500L) && effDur > 22_000L) {
        refreshAutoMixPlan()
        plan = currentAutoMixPlan
    }
    if (plan == null || !plan.enabled) return
    val pairKey = "${cur.key}->${next.key}"
    // 播放满 4.5 秒后再后台预热副轨，确保切歌瞬间动效满帧无卡顿
    if (posMs >= 4500L) {
        ensureAutoMixPreload(false)
    }
    val remainingMs = (effDur - posMs).coerceAtLeast(0L)
    if (posMs >= plan.mixStartMs && remainingMs >= 1600L && autoMixTriggeredKey != pairKey && PlaybackController.isPreloadedFor(next)) {
        autoMixTriggeredKey = pairKey
        val effCrossfade = plan.crossfadeMs.coerceAtMost((remainingMs - 250L).coerceAtLeast(1600L)).coerceAtLeast(1600L)
        PlaybackController.startAutoMix(effCrossfade, plan.strategy, plan.tempoMatch, plan.rateA, plan.rateB)
    }
}

fun AppViewModel.isSongInUserLibrary(song: Song?): Boolean {
    if (song == null) return false
    if (song.source == "local") return true
    if (song.key in likedKeys) return true
    if (localMusic.pathFor(song).isNotEmpty() || downloads.offline(song).isNotEmpty()) return true
    return playlists.any { pl -> pl.kind == "lx" && pl.songs.any { it.key == song.key } }
}

private fun AppViewModel.replaceSongInPlaylists(oldSong: Song, replacement: Song) {
    var changed = false
    val updatedPlaylists = playlists.map { pl ->
        if (pl.kind != "lx" || pl.songs.none { it.key == oldSong.key }) {
            pl
        } else {
            changed = true
            val seen = mutableSetOf<String>()
            val nextSongs = mutableListOf<Song>()
            for (item in pl.songs) {
                val cand = if (item.key == oldSong.key) replacement else item
                if (seen.add(cand.key)) nextSongs.add(cand)
            }
            pl.copy(
                songs = nextSongs,
                songIds = nextSongs.map { it.key },
                updatedAt = System.currentTimeMillis(),
            )
        }
    }
    if (changed) {
        playlists = updatedPlaylists
        openedPlaylist?.let { op ->
            updatedPlaylists.firstOrNull { it.id == op.id }?.let { openedPlaylist = it }
        }
        save()
        scheduleAutoPlaylistSync()
    }
}

/** 导入歌单（汽水/咪咕等）自动匹配到可播平台版本后，静默回写到歌单、队列与最近播放，下次播放秒开。 */
fun AppViewModel.persistAutoMatchedSong(original: Song, matched: Song) {
    if (original.key == matched.key) return
    val merged = matched.copy(
        coverUrl = matched.coverUrl.ifEmpty { original.coverUrl },
        albumName = matched.albumName.ifEmpty { original.albumName },
        durationMs = if (matched.durationMs > 0L) matched.durationMs else original.durationMs,
    )
    val qIdx = queue.indexOfFirst { it.key == original.key }
    if (qIdx >= 0) {
        val nextQueue = queue.toMutableList()
        nextQueue[qIdx] = merged
        queue = nextQueue
        PlaybackController.replaceQueueSong(qIdx, original.key, merged)
    }
    if (selected?.key == original.key) {
        matchedFromSongKey = original.key
        selected = merged
        if (lyricsSongKey == original.key) {
            lyricsSongKey = merged.key
        }
        if (lyrics.isEmpty() && lyricLoadingKey != original.key && lyricLoadingKey != merged.key) {
            loadLyricsFor(merged)
        }
    }
    if (recentSongs.any { it.key == original.key }) {
        recentSongs = recentSongs.map { if (it.key == original.key) merged else it }.distinctBy { it.key }
        store.saveRecentSongs(Song.listToJson(recentSongs))
    }
    replaceSongInPlaylists(original, merged)
    if (merged.coverUrl.isEmpty()) hydrateCoversFor(listOf(merged))
}

fun AppViewModel.dislikedSongsCount(): Int {
    val byId = dislikedKeys.count { ':' in it }
    val byCanonical = dislikedKeys.count { '|' in it }
    return maxOf(byId, byCanonical)
}

private fun AppViewModel.purgeHiddenFromFeedsAndRecent() {
    val dislikedSet = dislikedKeys.toSet()
    val blockedNorms = blockedArtists.map { com.lxlia.player.lx.HomeFeedApi.normArtistToken(it) }.filter { it.isNotEmpty() }.toSet()
    val keep: (Song) -> Boolean = { !com.lxlia.player.lx.HomeFeedApi.isSongHidden(it, dislikedSet, blockedNorms) }

    val nextRecent = recentSongs.filter(keep)
    if (nextRecent.size != recentSongs.size) {
        recentSongs = nextRecent
        store.saveRecentSongs(Song.listToJson(nextRecent))
        if (openedPlaylist?.kind == "recent") {
            openedPlaylist = openedPlaylist?.copy(songs = nextRecent, songIds = nextRecent.map { it.key })
        }
    }
    homeFeed?.let { feed ->
        val filtered = com.lxlia.player.lx.HomeFeedApi.filterFeed(feed, dislikedSet, blockedArtists)
        homeFeed = filtered
        store.saveHomeCache("all", filtered.toJson().toString())
    }
    pendingHomeFeed?.let { pending ->
        pendingHomeFeed = com.lxlia.player.lx.HomeFeedApi.filterFeed(pending, dislikedSet, blockedArtists)
    }
    openedPlaylist?.let { op ->
        if (op.id == "daily-30" || op.id.startsWith("similar-")) {
            val kept = op.songs.filter(keep)
            if (kept.size != op.songs.size) {
                openedPlaylist = op.copy(songs = kept, songIds = kept.map { it.key })
            }
        }
    }
}

fun AppViewModel.dislikeSong(song: Song, closeCurrentSheet: Boolean = false) {
    if (closeCurrentSheet) closeSheet()
    val canonical = com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(song)
    val additions = listOf(song.key, canonical).filter { it.isNotEmpty() && it !in dislikedKeys }
    if (additions.isNotEmpty()) {
        dislikedKeys = (additions + dislikedKeys).distinct().take(600)
    }
    recordArtistHabit(song.singer, -2.5)
    save()
    purgeHiddenFromFeedsAndRecent()
    roamPool.removeAll { it.key == song.key || com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(it) == canonical }
    roamLastSong?.let { last ->
        if (last.key == song.key || com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(last) == canonical) {
            roamLastSong = null
            roamLastPositionMs = 0L
        }
    }
    notify("已屏蔽「${song.name}」，将不再向你推荐", 1800)
    val cur = selected
    val isCurrent = cur != null && (cur.key == song.key || com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(cur) == canonical)
    if (isCurrent) {
        if (roamMode) {
            advanceRoam(1, skipHistory = true)
            return
        }
        val nextQueue = queue.filterNot {
            it.key == song.key || com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(it) == canonical
        }
        if (nextQueue.isNotEmpty()) {
            val idx = queue.indexOfFirst { it.key == cur.key }.coerceAtLeast(0)
            val nextSong = nextQueue[idx % nextQueue.size]
            playSong(nextSong, nextQueue)
        } else {
            PlaybackController.pause()
        }
    }
}

fun AppViewModel.dislikeCurrentSong() {
    val song = selected ?: return
    dislikeSong(song, closeCurrentSheet = true)
}

fun AppViewModel.clearDislikedSongs() {
    dislikedKeys = emptyList()
    save()
    notify("已清空不感兴趣屏蔽列表", 1800)
}

fun AppViewModel.requestBlockArtistForSong(song: Song) {
    if (showSheet) closeSheet()
    val artists = com.lxlia.player.lx.HomeFeedApi.splitArtists(song.singer)
    when {
        artists.isEmpty() -> notify("当前歌曲没有可屏蔽的歌手信息", 1800)
        artists.size == 1 -> blockArtist(artists[0])
        else -> pendingBlockArtistSong = song
    }
}

fun AppViewModel.blockArtist(artistName: String) {
    val clean = artistName.trim()
    val norm = com.lxlia.player.lx.HomeFeedApi.normArtistToken(clean)
    if (clean.isEmpty() || norm.isEmpty()) return
    val exists = blockedArtists.any { com.lxlia.player.lx.HomeFeedApi.normArtistToken(it) == norm }
    if (!exists) {
        blockedArtists = (listOf(clean) + blockedArtists).take(200)
    }
    recordArtistHabit(clean, -6.0)
    save()
    purgeHiddenFromFeedsAndRecent()
    val blockedNorms = setOf(norm)
    roamPool.removeAll { com.lxlia.player.lx.HomeFeedApi.isArtistBlocked(it.singer, blockedNorms) }
    roamLastSong?.let { last ->
        if (com.lxlia.player.lx.HomeFeedApi.isArtistBlocked(last.singer, blockedNorms)) {
            roamLastSong = null
            roamLastPositionMs = 0L
        }
    }
    val cur = selected
    if (cur != null && com.lxlia.player.lx.HomeFeedApi.isArtistBlocked(cur.singer, blockedNorms)) {
        if (roamMode) {
            notify("已屏蔽歌手「$clean」，将不再向你推荐", 2200)
            advanceRoam(1, skipHistory = true)
            return
        }
        val nextQueue = queue.filterNot { com.lxlia.player.lx.HomeFeedApi.isArtistBlocked(it.singer, blockedNorms) }
        if (nextQueue.isNotEmpty()) {
            val idx = queue.indexOfFirst { it.key == cur.key }.coerceAtLeast(0)
            playSong(nextQueue[idx % nextQueue.size], nextQueue)
        } else {
            PlaybackController.pause()
        }
    }
    notify("已屏蔽歌手「$clean」，将不再向你推荐", 2200)
}

fun AppViewModel.unblockArtist(artistName: String) {
    val norm = com.lxlia.player.lx.HomeFeedApi.normArtistToken(artistName)
    blockedArtists = blockedArtists.filterNot { com.lxlia.player.lx.HomeFeedApi.normArtistToken(it) == norm }
    save()
    if (blockedArtists.isEmpty()) blockedArtistsDialogOpen = false
    notify("已取消屏蔽「$artistName」", 1800)
}

fun AppViewModel.clearBlockedArtists() {
    blockedArtists = emptyList()
    blockedArtistsDialogOpen = false
    save()
    notify("已清空屏蔽歌手列表", 1800)
}

private fun AppViewModel.buildRoamSeedSongs(): List<Song> {
    val disliked = dislikedKeys.toSet()
    val blockedNorms = blockedArtists.map { com.lxlia.player.lx.HomeFeedApi.normArtistToken(it) }.filter { it.isNotEmpty() }.toSet()
    val out = mutableListOf<Song>()
    val seen = mutableSetOf<String>()
    fun addIfValid(song: Song) {
        if (song.source == "local") return
        if (com.lxlia.player.lx.HomeFeedApi.isSongHidden(song, disliked, blockedNorms)) return
        val ck = com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(song).ifEmpty { song.key }
        if (seen.add(ck)) out.add(song)
    }
    // 1. 当前正在播放与最近真实听歌优先（实时响应当下听歌心情）
    selected?.let(::addIfValid)
    recentSongs.take(4).forEach(::addIfValid)
    // 2. 收藏与歌单按天 + 随心听批次动态轮换采样，避免每天永远锁死前几首老收藏
    val favSongs = playlists.firstOrNull { it.isFavorite }?.songs.orEmpty()
        .filter { it.source != "local" && !com.lxlia.player.lx.HomeFeedApi.isSongHidden(it, disliked, blockedNorms) }
    if (favSongs.isNotEmpty()) {
        val daySlot = (System.currentTimeMillis() / 86_400_000L).toInt()
        val shift = Math.floorMod(daySlot * 3 + roamBatchSeed * 5, favSongs.size)
        for (i in 0 until minOf(6, favSongs.size)) {
            addIfValid(favSongs[(shift + i * 2) % favSongs.size])
        }
    }
    // 3. 补充非收藏歌单与其余最近播放，扩大探索覆盖面
    val extraPl = playlists.filterNot { it.isFavorite }.flatMap { it.songs.take(12) }
    if (extraPl.isNotEmpty()) {
        val shift = Math.floorMod((System.currentTimeMillis() / 3_600_000L).toInt() + roamBatchSeed * 3, extraPl.size)
        for (i in 0 until minOf(3, extraPl.size)) addIfValid(extraPl[(shift + i) % extraPl.size])
    }
    recentSongs.drop(4).take(6).forEach(::addIfValid)
    return out.take(12)
}

private fun AppViewModel.roamFallbackSongs(
    excludeSet: Set<String>,
    disliked: Set<String>,
    blockedNorms: Set<String>,
): List<Song> {
    val feed = homeFeed
    val out = mutableListOf<Song>()
    val seen = excludeSet.toMutableSet()
    fun push(list: List<Song>?, reason: String) {
        list?.forEach { s ->
            if (com.lxlia.player.lx.HomeFeedApi.isSongHidden(s, disliked, blockedNorms)) return@forEach
            val ck = com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(s).ifEmpty { s.key }
            if (s.key in seen || ck in seen) return@forEach
            seen.add(s.key)
            seen.add(ck)
            if (s.key !in roamReasons) roamReasons[s.key] = reason
            out.add(s)
        }
    }
    push(feed?.forYou, "猜你喜欢")
    push(feed?.dailySongs, "每日推荐")
    push(feed?.newSongs, "新歌探索")
    push(playlists.firstOrNull { it.isFavorite }?.songs, "常听收藏")
    push(recentSongs, "最近常听")
    push(queue, "当前队列")
    if (out.isEmpty() && excludeSet.isNotEmpty()) {
        // 严格去重集合已耗尽时降级为仅排除当前曲目与拉黑曲目，避免随心听误报网络异常。
        val relaxedSeen = mutableSetOf<String>()
        selected?.let { cur ->
            relaxedSeen.add(cur.key)
            com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(cur).takeIf { it.isNotEmpty() }?.let(relaxedSeen::add)
        }
        fun pushRelaxed(list: List<Song>?, reason: String) {
            list?.forEach { s ->
                if (com.lxlia.player.lx.HomeFeedApi.isSongHidden(s, disliked, blockedNorms)) return@forEach
                val ck = com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(s).ifEmpty { s.key }
                if (s.key in relaxedSeen || ck in relaxedSeen) return@forEach
                relaxedSeen.add(s.key)
                relaxedSeen.add(ck)
                if (s.key !in roamReasons) roamReasons[s.key] = reason
                out.add(s)
            }
        }
        pushRelaxed(feed?.forYou, "猜你喜欢")
        pushRelaxed(feed?.dailySongs, "每日推荐")
        pushRelaxed(feed?.newSongs, "新歌探索")
        pushRelaxed(playlists.firstOrNull { it.isFavorite }?.songs, "常听收藏")
        pushRelaxed(recentSongs, "最近常听")
        pushRelaxed(queue, "当前队列")
    }
    return out
}

private suspend fun AppViewModel.fetchRoamPoolSuspended(resetSeen: Boolean) {
    val existing = roamFetchJob
    if (existing != null && existing.isActive) {
        existing.join()
        if (!resetSeen || roamPool.isNotEmpty()) return
    }
    val job = viewModelScope.launch {
        roamLoading = true
        val token = ++roamToken
        try {
            if (!hostReady) {
                var waited = 0
                while (!hostReady && waited < 3500) {
                    delay(120L)
                    waited += 120
                }
            }
            if (resetSeen) {
                roamSeenKeys.clear()
                selected?.let { cur ->
                    val ck = com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(cur)
                    if (ck.isNotEmpty()) roamSeenKeys.add(ck)
                    roamSeenKeys.add(cur.key)
                }
            }
            val disliked = dislikedKeys.toSet()
            val blockedNorms = blockedArtists.map { com.lxlia.player.lx.HomeFeedApi.normArtistToken(it) }.filter { it.isNotEmpty() }.toSet()
            val excludeSet = mutableSetOf<String>()
            excludeSet.addAll(loadLiveRecExclusions(includeHomeShown = false))
            excludeSet.addAll(roamSeenKeys)
            roamPool.forEach { s ->
                excludeSet.add(s.key)
                com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(s).takeIf { it.isNotEmpty() }?.let(excludeSet::add)
            }
            selected?.let { cur ->
                excludeSet.add(cur.key)
                com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(cur).takeIf { it.isNotEmpty() }?.let(excludeSet::add)
            }
            val seeds = buildRoamSeedSongs()
            val liveBatchSeed = (++roamBatchSeed) + ((System.currentTimeMillis() / 3_600_000L).toInt() and 0xFFFF)
            val batch = runCatching {
                com.lxlia.player.lx.HomeFeedApi.fetchRoamBatch(
                    host = host,
                    seedSongs = seeds,
                    excludeKeys = excludeSet.take(400),
                    dislikedKeys = disliked,
                    blockedArtists = blockedArtists,
                    artistHabitScores = currentArtistHabitScores(),
                    batchSeed = liveBatchSeed,
                    limit = 20,
                )
            }.getOrNull()
            if (token != roamToken) return@launch
            val rawSongs = if (batch != null && batch.songs.isNotEmpty()) {
                batch.reasons.forEach { (k, v) -> roamReasons[k] = v }
                batch.songs
            } else {
                roamFallbackSongs(excludeSet, disliked, blockedNorms)
            }
            val localSeen = excludeSet.toMutableSet()
            val additions = mutableListOf<Song>()
            for (s in rawSongs) {
                if (com.lxlia.player.lx.HomeFeedApi.isSongHidden(s, disliked, blockedNorms)) continue
                val ck = com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(s)
                if (s.key in localSeen || (ck.isNotEmpty() && ck in localSeen)) continue
                localSeen.add(s.key)
                if (ck.isNotEmpty()) localSeen.add(ck)
                additions.add(s)
            }
            if (additions.isEmpty() && rawSongs.isNotEmpty()) {
                // 放宽严格排除集，避免冷启动或高频切歌时把回退曲目全部过滤空。
                val curKey = selected?.key.orEmpty()
                val curCk = selected?.let { com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(it) }.orEmpty()
                val relaxed = mutableSetOf<String>()
                for (s in rawSongs) {
                    if (com.lxlia.player.lx.HomeFeedApi.isSongHidden(s, disliked, blockedNorms)) continue
                    val ck = com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(s)
                    if (s.key == curKey || (curCk.isNotEmpty() && ck == curCk)) continue
                    if (s.key in relaxed || (ck.isNotEmpty() && ck in relaxed)) continue
                    relaxed.add(s.key)
                    if (ck.isNotEmpty()) relaxed.add(ck)
                    additions.add(s)
                }
            }
            if (additions.isNotEmpty()) {
                roamPool.addAll(additions)
                recordRoamSeenSongs(additions)
                while (roamPool.size > 60) roamPool.removeAt(roamPool.lastIndex)
                hydrateCoversFor(additions.take(12))
            }
        } finally {
            if (token == roamToken) roamLoading = false
        }
    }
    roamFetchJob = job
    job.join()
}

fun AppViewModel.ensureRoamPool() {
    if (!roamMode || roamLoading || roamPool.size >= 8) return
    viewModelScope.launch { fetchRoamPoolSuspended(resetSeen = false) }
}

fun AppViewModel.advanceRoam(step: Int, completed: Boolean = false, skipHistory: Boolean = false) {
    if (!completed) {
        val now = android.os.SystemClock.elapsedRealtime()
        if (now - lastRoamAdvanceAt < 180L) return
        lastRoamAdvanceAt = now
    }
    if (completed) flushListenHabit(completed = true)
    if (step < 0) {
        if (roamHistory.isEmpty()) {
            PlaybackController.clearSeamlessSwitch()
            notify("已经是随心听第一首了", 1600)
            return
        }
        roamAdvanceSeq++
        val prev = roamHistory.removeAt(roamHistory.lastIndex)
        selected?.let { cur -> roamPool.add(0, cur) }
        playSong(prev, listOf(prev), autoPlay = true, preserveRoam = true)
        return
    }
    val seq = ++roamAdvanceSeq
    viewModelScope.launch {
        val disliked = dislikedKeys.toSet()
        val blockedNorms = blockedArtists.map { com.lxlia.player.lx.HomeFeedApi.normArtistToken(it) }.filter { it.isNotEmpty() }.toSet()
        fun popValid(): Song? {
            while (roamPool.isNotEmpty()) {
                val cand = roamPool.removeAt(0)
                if (!com.lxlia.player.lx.HomeFeedApi.isSongHidden(cand, disliked, blockedNorms)) return cand
            }
            return null
        }
        var next = popValid()
        if (next == null) {
            fetchRoamPoolSuspended(resetSeen = false)
            if (seq != roamAdvanceSeq) return@launch
            next = popValid()
        }
        if (next == null) {
            fetchRoamPoolSuspended(resetSeen = true)
            if (seq != roamAdvanceSeq) return@launch
            next = popValid()
        }
        if (seq != roamAdvanceSeq) return@launch
        if (next == null) {
            PlaybackController.clearSeamlessSwitch()
            notify("暂时没有获取到新的随心听推荐，请检查网络后重试", 2200)
            return@launch
        }
        if (!skipHistory) {
            selected?.let { cur ->
                roamHistory.add(cur)
                while (roamHistory.size > 80) roamHistory.removeAt(0)
            }
        }
        val ck = com.lxlia.player.lx.HomeFeedApi.canonicalSongKey(next)
        if (ck.isNotEmpty() && ck !in roamSeenKeys) roamSeenKeys.add(ck)
        if (next.key !in roamSeenKeys) roamSeenKeys.add(next.key)
        if (roamSeenKeys.size > 400) {
            val drop = roamSeenKeys.size - 300
            repeat(drop) { roamSeenKeys.removeAt(0) }
        }
        playSong(next, listOf(next), autoPlay = true, preserveRoam = true)
        ensureRoamPool()
    }
}

fun AppViewModel.startRoamMode(forceNext: Boolean = false) {
    val wasRoam = roamMode
    roamMode = true
    if (wasRoam && selected != null && !forceNext) {
        if (!playing && !resolving) togglePlayback()
        ensureRoamPool()
        return
    }
    if (!forceNext && roamLastSong != null) {
        val resumeSong = roamLastSong!!
        val disliked = dislikedKeys.toSet()
        val blockedNorms = blockedArtists.map { com.lxlia.player.lx.HomeFeedApi.normArtistToken(it) }.filter { it.isNotEmpty() }.toSet()
        if (!com.lxlia.player.lx.HomeFeedApi.isSongHidden(resumeSong, disliked, blockedNorms)) {
            playSong(resumeSong, listOf(resumeSong), startMs = roamLastPositionMs.coerceAtLeast(0L), autoPlay = true, preserveRoam = true)
            ensureRoamPool()
            return
        }
        roamLastSong = null
        roamLastPositionMs = 0L
    }
    advanceRoam(1, skipHistory = !wasRoam)
}

fun AppViewModel.setPlayPauseFadeEnabled(enabled: Boolean) {
    playPauseFadeEnabled = enabled
    PlaybackController.playPauseFadeEnabled = enabled
    save()
}

fun AppViewModel.setStageResetCameraOnSong(enabled: Boolean) {
    stageResetCameraOnSong = enabled
    save()
}

fun AppViewModel.viewCurrentArtist() {
    val song = selected ?: return
    val artist = song.singer.split(Regex("[、/,，;&]+")).firstOrNull()?.trim().orEmpty()
    if (artist.isEmpty() || artist == "未知歌手") {
        notify("当前歌曲没有可用的艺人信息", 1800)
        return
    }
    val fromPlayer = showPlayer
    closeSheet()
    showPlayer = false
    tab = "发现"
    searchKind = "artist"
    keyword = artist
    openSearch()
    searchReturnToPlayer = fromPlayer
    keyword = artist
    search()
}

fun AppViewModel.viewCurrentAlbum() {
    val song = selected ?: return
    val rawAlbum = song.albumName.trim()
    val album = rawAlbum.ifEmpty { song.name.trim() }
    if (album.isEmpty()) {
        notify("当前歌曲没有可用的专辑信息", 1800)
        return
    }
    val fromPlayer = showPlayer
    closeSheet()
    showPlayer = false
    tab = "发现"
    searchKind = if (rawAlbum.isNotEmpty()) "album" else "music"
    keyword = album
    openSearch()
    searchReturnToPlayer = fromPlayer
    keyword = album
    search()
}

fun AppViewModel.openSimilarSongs() {
    val song = selected ?: return
    val fromPlayer = showPlayer
    closeSheet()
    showPlayer = false
    val returnTab = tab
    val shell = MusicPlaylist(
        id = "similar-${song.key}",
        name = "相似歌曲 · ${song.name}",
        kind = "lx",
        songs = emptyList(),
        createdAt = System.currentTimeMillis(),
        updatedAt = System.currentTimeMillis(),
        preserveQueue = true,
    )
    playlistReturnTab = returnTab
    playlistReturnFeed = feedSection
    playlistReturnSearch = searchOpen
    playlistReturnToPlayer = fromPlayer
    openedPlaylist = shell
    openedFeedLoading = true
    tab = "资料库"
    discoveryCompact = false
    viewModelScope.launch {
        try {
            val disliked = dislikedKeys.toSet()
            val blockedNorms = blockedArtists.map { com.lxlia.player.lx.HomeFeedApi.normArtistToken(it) }.filter { it.isNotEmpty() }.toSet()
            val found = mutableListOf<Song>()
            runCatching {
                val raw = engine.catalogue("similar-songs", song.toJson().toString())
                val arr = JSONObject(raw).optJSONArray("items")
                if (arr != null) {
                    for (i in 0 until arr.length()) {
                        Song.fromJson(arr.optJSONObject(i))?.let { cand ->
                            if (cand.key != song.key && !com.lxlia.player.lx.HomeFeedApi.isSongHidden(cand, disliked, blockedNorms)) found.add(cand)
                        }
                    }
                }
            }
            if (found.size < 8) {
                val artist = song.singer.split(Regex("[、/,，;&]+")).firstOrNull()?.trim().orEmpty().ifEmpty { song.name }
                val searchRes = runCatching {
                    com.lxlia.player.lx.SearchApi.search(com.lxlia.player.lx.SearchSource.ALL, artist, page = 1, limit = 24).items
                }.getOrDefault(emptyList())
                val seen = found.map { it.key }.toMutableSet()
                seen.add(song.key)
                searchRes.forEach { cand ->
                    if (!com.lxlia.player.lx.HomeFeedApi.isSongHidden(cand, disliked, blockedNorms) && seen.add(cand.key)) found.add(cand)
                }
            }
            openedFeedLoading = false
            if (found.isEmpty()) {
                notify("暂时没有找到相似歌曲", 2000)
                openedPlaylist = null
                tab = returnTab
                return@launch
            }
            openedPlaylist = shell.copy(songs = found, songIds = found.map { it.key })
            hydrateCoversFor(found.take(36))
        } catch (_: Throwable) {
            openedFeedLoading = false
            openedPlaylist = null
            tab = returnTab
            notify("获取相似歌曲失败", 2000)
        }
    }
}

fun AppViewModel.setSleepTimer(modeId: String, minutes: Int) {
    sleepTimerJob?.cancel()
    sleepTimerJob = null
    sleepPendingStop = false
    if (modeId == "off") {
        clearSleepTimer()
        return
    }
    if (modeId == "song" || minutes < 0) {
        sleepMode = "song"
        sleepEndAt = 0L
        sleepRemainingText = "播完本首"
        notify("定时关闭：播完本首后暂停", 2000)
        return
    }
    val mins = minutes.coerceIn(1, 480)
    sleepMode = modeId
    sleepEndAt = System.currentTimeMillis() + mins * 60_000L
    updateSleepRemainingText()
    notify("定时关闭：${mins} 分钟后停止播放", 2000)
    sleepTimerJob = viewModelScope.launch {
        while (sleepMode != "off" && sleepMode != "song") {
            val left = sleepEndAt - System.currentTimeMillis()
            if (left <= 0L) {
                if (sleepFinishSong && playing) {
                    sleepPendingStop = true
                    sleepRemainingText = "播完本首后暂停"
                    notify("倒计时结束，将播完当前歌曲后暂停", 2400)
                } else {
                    clearSleepTimer(silent = true)
                    PlaybackController.fadeOutAndPause(1400L)
                    notify("定时关闭已到，已暂停播放", 2400)
                }
                break
            }
            updateSleepRemainingText()
            delay(1000)
        }
    }
}

private fun AppViewModel.updateSleepRemainingText() {
    val leftSec = ((sleepEndAt - System.currentTimeMillis()) / 1000L).coerceAtLeast(0L)
    val mins = leftSec / 60L
    val secs = leftSec % 60L
    sleepRemainingText = String.format(java.util.Locale.US, "%02d:%02d", mins, secs)
}

fun AppViewModel.clearSleepTimer(silent: Boolean = false) {
    sleepTimerJob?.cancel()
    sleepTimerJob = null
    sleepMode = "off"
    sleepEndAt = 0L
    sleepPendingStop = false
    sleepRemainingText = ""
    if (!silent) notify("已关闭定时关闭", 1600)
}

fun AppViewModel.setSleepFinishSong(enabled: Boolean) {
    sleepFinishSong = enabled
    save()
}

fun AppViewModel.confirmClearRecentSongs() {
    pendingClearRecent = false
    recentSongs = emptyList()
    store.saveRecentSongs("[]")
    if (openedPlaylist?.kind == "recent") {
        openedPlaylist = openedPlaylist?.copy(songs = emptyList(), songIds = emptyList(), updatedAt = System.currentTimeMillis())
    }
    notify("已清空最近播放记录", 1800)
}

fun AppViewModel.setLyricOffset(value: Long) {
    lyricOffset = value.coerceIn(-10000, 10000)
    PlaybackController.setLyricOffset(lyricOffset)
    scheduleSave()
}

fun AppViewModel.setBluetoothCarLyricsEnabled(enabled: Boolean) {
    bluetoothCarLyricsEnabled = enabled
    PlaybackController.setBluetoothCarLyrics(enabled, bluetoothCarLyricsMode)
    save()
    notify(
        if (enabled) {
            if (bluetoothAudioConnected) "蓝牙车载歌词已开启（已检测到蓝牙音频，播放时自动同步）"
            else "蓝牙车载歌词已开启（连接车载蓝牙后自动同步）"
        } else {
            "蓝牙车载歌词已关闭"
        },
        2400,
    )
}

fun AppViewModel.setBluetoothCarLyricsMode(mode: String) {
    bluetoothCarLyricsMode = com.lxlia.player.audio.BluetoothCarLyrics.normalizeMode(mode)
    PlaybackController.setBluetoothCarLyrics(bluetoothCarLyricsEnabled, bluetoothCarLyricsMode)
    save()
}

fun AppViewModel.previewPrimary(): String = lyricPrimary(lyricPrefs, coverColors)
fun AppViewModel.previewSecondary(): String = lyricSecondary(lyricPrefs, coverColors)

/** 播放快照：进度刷新时只写最后一次位置，整条队列只在需要落盘时序列化。 */
fun AppViewModel.savePlayback(persist: Boolean = false) {
    val song = selected ?: return
    if (!storeReady || pendingPlayback != null) return
    scheduleLanPlaybackAnnounce(force = persist)
    val now = System.currentTimeMillis()
    if (!persist && now - lastDiskSaveAt < 15000) return
    lastDiskSaveAt = now
    val position = if (persist) PlaybackController.positionMs else livePositionMs
    val json = JSONObject()
        .put("song", song.toJson())
        .put("queue", JSONArray().apply { queue.forEach { put(it.toJson()) } })
        .put("positionMs", position)
        .put("playing", playing)
        .put("explicit", false)
    store.savePlaybackSnapshot(json.toString())
}

fun AppViewModel.restorePlaybackIfReady() {
    if (intro || !storeReady) return
    val saved = pendingPlayback ?: return
    if (!resumeOnStartup && !saved.explicit) {
        pendingPlayback = null
        matchedFromSongKey = ""
        playing = false
        loadCoverColors(saved.song)
        loadLyricsFor(saved.song)
        return
    }
    val hasOffline = localMusic.pathFor(saved.song).isNotEmpty() || downloads.offline(saved.song).isNotEmpty()
    val canOnline = engine.ready || com.lxlia.player.lx.PlatformAccountsService.hasAnyPlaybackAccount()
    if (!hasOffline && !canOnline) return
    pendingPlayback = null
    matchedFromSongKey = ""
    playSong(
        saved.song,
        saved.queue.ifEmpty { listOf(saved.song) },
        saved.positionMs.coerceAtLeast(0),
        saved.explicit || resumeOnStartup,
    )
}

fun AppViewModel.finishIntro() {
    intro = false
    introFinished = true
    restorePlaybackIfReady()
}
