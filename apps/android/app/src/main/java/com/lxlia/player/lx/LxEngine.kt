package com.lxlia.player.lx
import org.json.JSONArray
import org.json.JSONObject

import com.lxlia.player.model.LyricLine
import com.lxlia.player.model.Song
import com.lxlia.player.model.SyncSourcePayload
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

data class ResolvedSongMedia(
    val lines: List<LyricLine> = emptyList(),
    val translation: List<LyricLine> = emptyList(),
    val romaji: List<LyricLine> = emptyList(),
    val coverUrl: String = "",
    val exactIdMatch: Boolean = false,
)

/**
 * 音源装配：声明、启用、播放地址解析与歌词获取。
 * 放在应用级，使后台播控切歌也能解析地址；界面只观察它的变化。
 */
class LxEngine(private val host: LxHost) {
    private val activationMutex = Mutex()
    private val urlCache = java.util.concurrent.ConcurrentHashMap<String, CachedUrlEntry>()
    private data class CachedUrlEntry(
        val url: String,
        val sourceId: String,
        val sourceName: String,
        val actualQuality: String,
        val at: Long,
    )
    private val urlCacheTtlMs = 90_000L
    @Volatile
    var lastWinnerSourceId: String = ""
        private set
    @Volatile
    var lastWinnerSourceName: String = ""
        private set
    var sources: List<SyncSourcePayload> = emptyList()
        private set
    var activeId: String = ""
        private set
    var quality: String = "128k"
        private set
    @Volatile
    var qualityPrefs: Map<String, String> = com.lxlia.player.model.QualityCatalog.normalizePrefs(null, "128k")
        private set
    var ready: Boolean = false
        private set

    var onSourcesChanged: (() -> Unit)? = null
    var onMessage: ((String) -> Unit)? = null
    var onError: ((String) -> Unit)? = null
    var onPersist: (() -> Unit)? = null
    var onTrackAutoMatched: ((Song, Song) -> Unit)? = null
    var onResolvedSourceChanged: ((String, String, String, String) -> Unit)? = null

    private fun entitlementTierForBucket(bucket: String): Int {
        val b = com.lxlia.player.model.QualityCatalog.normalizeBucket(bucket)
        if (b == "lx") return 3
        if (b == "hw") {
            val st = HuaweiMusicService.status()
            if (!st.loggedIn) return 0
            val m = st.membership ?: return 0
            if (!m.isVip || (m.expireMs > 0L && m.expireMs <= System.currentTimeMillis())) return 0
            return when {
                m.isSuperDiamond || m.tier >= 3 -> 3
                m.isSvip || m.tier >= 2 -> 2
                m.isVip || m.tier >= 1 -> 1
                else -> 0
            }
        }
        val rec = PlatformAccountsService.status().accounts[b] ?: return 0
        if (!com.lxlia.player.lx.PlatformAccountsService.isEntitledVip(rec)) return 0
        return when {
            rec.isSvip -> 2
            rec.isVip -> 1
            else -> 0
        }
    }

    private fun effectivePrefsMap(qualityOverride: String = ""): Map<String, String> {
        val ov = qualityOverride.trim()
        return com.lxlia.player.model.QualityCatalog.BUCKETS.associateWith { b ->
            val raw = ov.ifBlank { qualityPrefs[b] ?: quality }
            com.lxlia.player.model.QualityCatalog.clampForTier(b, raw, entitlementTierForBucket(b), "128k")
        }
    }

    fun restore(sources: List<SyncSourcePayload>, activeId: String, quality: String, qualityPrefs: Map<String, String>? = null) {
        this.sources = sources
        this.activeId = activeId
        this.quality = quality
        this.qualityPrefs = com.lxlia.player.model.QualityCatalog.normalizePrefs(qualityPrefs, quality)
    }

    fun setQuality(value: String) {
        if (quality != value) {
            quality = value
            urlCache.clear()
        }
        onPersist?.invoke()
    }

    fun setQualityPrefs(prefs: Map<String, String>) {
        val norm = com.lxlia.player.model.QualityCatalog.normalizePrefs(prefs, quality)
        if (qualityPrefs != norm) {
            qualityPrefs = norm
            quality = norm["lx"] ?: quality
            urlCache.clear()
        }
        onPersist?.invoke()
    }

    fun setSources(list: List<SyncSourcePayload>, activeId: String = this.activeId) {
        sources = list
        this.activeId = activeId
        urlCache.clear()
        onSourcesChanged?.invoke()
        onPersist?.invoke()
    }

    fun sourceFromScript(script: String): SyncSourcePayload {
        val name = Regex("@name\\s+([^\\r\\n*]+)").find(script)?.groupValues?.get(1)?.trim().orEmpty()
        return SyncSourcePayload(
            id = "android-source-${System.currentTimeMillis()}-${(0..1_000_000).random().toString(36)}",
            name = name.ifEmpty { "自定义音源" },
            script = script,
            importedAt = System.currentTimeMillis(),
        )
    }

    /** 启用一个音源脚本；静默模式不弹出报错横幅。 */
    suspend fun activate(source: SyncSourcePayload, silent: Boolean = false): Boolean =
        activationMutex.withLock { activateSource(source, silent) }

    private suspend fun activateSource(source: SyncSourcePayload, silent: Boolean = false): Boolean {
        ready = false
        return try {
            host.loadSource(
                source.script,
                LxSourceInfo(
                    name = source.name,
                    description = source.description,
                    version = source.version,
                    author = source.author,
                    homepage = source.homepage,
                ),
            )
            activeId = source.id
            ready = true
            onSourcesChanged?.invoke()
            onPersist?.invoke()
            if (!silent) onMessage?.invoke("已启用「${source.name}」")
            true
        } catch (error: CancellationException) {
            throw error
        } catch (error: Throwable) {
            if (!silent) onError?.invoke("音源加载失败：${error.message}")
            false
        }
    }

    fun activeSource(): SyncSourcePayload? = sources.firstOrNull { it.id == activeId }

    /** 重新绑定当前音源（WebView 重建、启动恢复后调用），首选失败时静默尝试其余已导入音源。 */
    suspend fun restoreSource() {
        if (ready && host.ready) return
        val active = activeSource()
        val ordered = if (active != null) listOf(active) + sources.filter { it.id != active.id } else sources
        for (candidate in ordered) {
            if (activate(candidate, silent = true)) return
        }
    }

    fun songInfo(song: Song, qualityOverride: String? = null): LxSongInfo {
        val source = song.source.ifEmpty { "kw" }
        return LxSongInfo(
            source = source,
            songmid = song.id,
            name = song.name,
            singer = song.singer,
            albumName = song.albumName,
            albumId = song.albumId,
            interval = (song.durationMs / 1000).coerceAtLeast(0),
            type = host.quality(source, qualityOverride ?: quality),
            hash = song.hash,
            hashes = song.hashes,
            strMediaMid = song.strMediaMid,
            songId = song.songId,
        )
    }

    /**
     * 取播放地址。与鸿蒙 playSong 一致：当前音源失败时依次尝试其余音源（最多 6 个），
     * 成功即切换为当前音源；全部失败抛出聚合错误。
     */
    private fun friendlyError(raw: String?): String {
        val msg = raw?.trim().orEmpty()
        if (msg.isEmpty()) return "暂未找到可用完整音源，请稍后重试"
        val looksEnglishTech = msg.all { it.code < 128 } ||
            Regex("ECONN|ETIMEDOUT|ENOTFOUND|fetch failed|socket|HTTP \\d{3}|timeout|status code|UnknownHost", RegexOption.IGNORE_CASE).containsMatchIn(msg)
        return if (looksEnglishTech) "当前歌曲暂无法获取完整音源，请检查网络或导入更多音源" else msg
    }

    suspend fun resolveUrl(
        song: Song,
        excludeSourceIds: List<String> = emptyList(),
        raceAll: Boolean = false,
        silent: Boolean = false,
        forceResolve: Boolean = false,
        preferCrossPlatform: Boolean = false,
        excludeUrls: List<String> = emptyList(),
        preferredBucket: String = "",
        updateResolvedMeta: Boolean = !silent,
    ): String = resolveUrlWithMeta(
        song = song,
        excludeSourceIds = excludeSourceIds,
        raceAll = raceAll,
        silent = silent,
        forceResolve = forceResolve,
        preferCrossPlatform = preferCrossPlatform,
        excludeUrls = excludeUrls,
        preferredBucket = preferredBucket,
        updateResolvedMeta = updateResolvedMeta,
    ).url

    suspend fun resolveUrlWithMeta(
        song: Song,
        excludeSourceIds: List<String> = emptyList(),
        raceAll: Boolean = false,
        silent: Boolean = false,
        forceResolve: Boolean = false,
        preferCrossPlatform: Boolean = false,
        excludeUrls: List<String> = emptyList(),
        preferredBucket: String = "",
        qualityOverride: String = "",
        updateResolvedMeta: Boolean = !silent,
    ): ResolvedPlaybackHit = withContext(Dispatchers.IO) {
        val hasAccount = PlatformAccountsService.hasAnyPlaybackAccount()
        if (sources.isEmpty() && !hasAccount) throw IllegalStateException("先在设置中启用一个音源或登录音乐平台账号")
        val songBucket = com.lxlia.player.model.QualityCatalog.normalizeBucket(song.source)
        val effectivePrefs = effectivePrefsMap(qualityOverride)
        val effQuality = effectivePrefs[songBucket] ?: com.lxlia.player.model.QualityCatalog.clampForTier(
            songBucket,
            qualityOverride.trim().ifBlank { quality },
            entitlementTierForBucket(songBucket),
            "128k",
        )
        val prefsSig = com.lxlia.player.model.QualityCatalog.BUCKETS.joinToString(",") { b ->
            "$b:${effectivePrefs[b] ?: quality}"
        }
        val cacheKey = "${song.key}|$preferredBucket|$prefsSig"
        val now = System.currentTimeMillis()
        if (!forceResolve && !preferCrossPlatform && excludeSourceIds.isEmpty() && excludeUrls.isEmpty() && !raceAll && preferredBucket.isEmpty() && qualityOverride.isBlank()) {
            val cached = urlCache[cacheKey]
            if (cached != null && now - cached.at < urlCacheTtlMs && cached.url.isNotEmpty()) {
                if (updateResolvedMeta) {
                    lastWinnerSourceId = cached.sourceId
                    lastWinnerSourceName = cached.sourceName
                    withContext(Dispatchers.Main) {
                        onResolvedSourceChanged?.invoke(song.key, cached.sourceId, cached.sourceName, cached.actualQuality)
                    }
                }
                return@withContext ResolvedPlaybackHit(
                    url = cached.url,
                    origin = if (cached.sourceId.startsWith("account:")) "account" else "lx",
                    sourceId = cached.sourceId,
                    sourceName = cached.sourceName,
                    actualQuality = cached.actualQuality,
                )
            }
        } else {
            urlCache.remove(cacheKey)
        }
        val accountSnap = PlatformAccountsService.status()
        val lxResolver = object : LxPlaybackResolver {
            override fun hasSources(): Boolean = sources.isNotEmpty()
            override suspend fun resolve(
                song: Song,
                quality: String,
                excludeSourceIds: List<String>,
                excludeUrls: List<String>,
                raceAll: Boolean,
                forceResolve: Boolean,
                preferCrossPlatform: Boolean,
            ): ResolvedPlaybackHit? {
                if (sources.isEmpty()) return null
                val isAutoCross = song.source == "qishui" || song.source == "mg" || song.source == "hw" || song.source == "huawei" || song.source == "local" || song.id.startsWith("sf-")
                val resolved = if (isAutoCross) song else runCatching { resolveIdentity(song) }.getOrDefault(song)
                val effectivePreferCross = preferCrossPlatform || isAutoCross || resolved.source == "qishui" || resolved.source == "mg" || resolved.source == "hw" || resolved.source == "huawei"
                val payload = JSONObject()
                    .put("sources", org.json.JSONArray().apply {
                        for (src in sources) {
                            put(
                                JSONObject()
                                    .put("id", src.id)
                                    .put("name", src.name)
                                    .put("description", src.description)
                                    .put("author", src.author)
                                    .put("version", src.version)
                                    .put("homepage", src.homepage)
                                    .put("script", src.script)
                            )
                        }
                    })
                    .put("activeId", activeId)
                    .put("song", resolved.toJson())
                    .put("quality", quality)
                    .put("excludeSourceIds", org.json.JSONArray(excludeSourceIds))
                    .put("excludeUrls", org.json.JSONArray(excludeUrls))
                    .put("raceAll", raceAll)
                    .put("forceResolve", forceResolve)
                    .put("preferCrossPlatform", effectivePreferCross)
                val raw = host.catalogue("race-music-url", payload.toString())
                val obj = JSONObject(raw)
                val url = obj.optString("url", "")
                if (!url.startsWith("http://") && !url.startsWith("https://")) return null
                return ResolvedPlaybackHit(
                    url = url,
                    origin = "lx",
                    sourceId = obj.optString("sourceId", ""),
                    sourceName = obj.optString("sourceName", ""),
                    actualQuality = obj.optString("type", ""),
                    switched = obj.optBoolean("switched", false),
                    matchedSong = obj.optJSONObject("matchedSong")?.let { Song.fromJson(it) },
                )
            }
        }
        try {
            val hit = PlaybackRacer.raceAccountAndLx(
                song = song,
                quality = effQuality,
                excludeSourceIds = excludeSourceIds,
                excludeUrls = excludeUrls,
                raceAll = raceAll,
                forceResolve = forceResolve,
                preferCrossPlatform = preferCrossPlatform,
                accountVipPriority = accountSnap.settings.accountVipPriority,
                accountResolver = PlatformAccountsService.createResolver(host, effectivePrefs),
                lxResolver = lxResolver,
                qualityPrefs = effectivePrefs,
                preferredBucket = preferredBucket,
                preferredPlatform = accountSnap.settings.preferredPlayPlatform,
            )
            val url = hit.url
            val winnerId = hit.sourceId
            val winnerName = hit.sourceName
            val switched = hit.switched
            val matchedSong = hit.matchedSong
            val resolvedActualQ = hit.actualQuality.ifBlank { effQuality }
            if (updateResolvedMeta) {
                lastWinnerSourceId = winnerId
                lastWinnerSourceName = winnerName
                withContext(Dispatchers.Main) {
                    onResolvedSourceChanged?.invoke(song.key, winnerId, winnerName, resolvedActualQ)
                }
            }
            urlCache[cacheKey] = CachedUrlEntry(url, winnerId, winnerName, resolvedActualQ, System.currentTimeMillis())
            if (urlCache.size > 80) {
                val oldest = urlCache.entries.minByOrNull { it.value.at }?.key
                if (oldest != null) urlCache.remove(oldest)
            }
            val isVirtualTrack = song.source == "qishui" || song.source == "mg" || song.source == "migu"
            if (isVirtualTrack && matchedSong != null && matchedSong.key != song.key) {
                withContext(Dispatchers.Main) {
                    onTrackAutoMatched?.invoke(song, matchedSong)
                }
            }
            if (!silent && winnerId.isNotEmpty() && !winnerId.startsWith("account:") && winnerId != activeId) {
                activeId = winnerId
                withContext(Dispatchers.Main) {
                    onSourcesChanged?.invoke()
                    onPersist?.invoke()
                }
            }
            if (!silent && switched && winnerName.isNotEmpty()) {
                withContext(Dispatchers.Main) {
                    onMessage?.invoke("已自动切换至「$winnerName」")
                }
            }
            return@withContext hit.copy(actualQuality = resolvedActualQ)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Throwable) {
            throw IllegalStateException(friendlyError(error.message))
        }
    }

    /** 静默预解析下一首播放地址并写入 90s 缓存，显著缩短切歌等待。 */
    suspend fun preResolveUrl(song: Song) {
        if (song.source == "local" || (sources.isEmpty() && !PlatformAccountsService.hasAnyPlaybackAccount())) return
        val effectivePrefs = effectivePrefsMap()
        val prefsSig = com.lxlia.player.model.QualityCatalog.BUCKETS.joinToString(",") { b ->
            "$b:${effectivePrefs[b] ?: quality}"
        }
        val cacheKey = "${song.key}||$prefsSig"
        val cached = urlCache[cacheKey]
        if (cached != null && System.currentTimeMillis() - cached.at < urlCacheTtlMs) return
        runCatching { resolveUrl(song, silent = true) }
    }

    private suspend fun awaitHostReady(maxWaitMs: Long = 3500L): Boolean {
        var waited = 0L
        while (!host.ready && waited < maxWaitMs) {
            delay(120)
            waited += 120
        }
        return host.ready
    }

    private fun isRawLyricConsistent(raw: String, song: Song): Boolean {
        if (raw.isBlank()) return false
        fun norm(s: String): String = s.lowercase().replace(Regex("[\\s\\-_()（）【】\\[\\]·.,!?'\"`]+"), "")
        val tiMatch = Regex("\\[ti\\s*:\\s*([^\\]]+)\\]", RegexOption.IGNORE_CASE).find(raw)
        val arMatch = Regex("\\[ar\\s*:\\s*([^\\]]+)\\]", RegexOption.IGNORE_CASE).find(raw)
        val origArtists = song.singer.split(Regex("[、,&/;，/|]+")).map(::norm).filter { it.length >= 2 && it != "未知歌手" && it != "群星" }
        if (arMatch != null && origArtists.isNotEmpty()) {
            val lrcArtists = arMatch.groupValues[1].split(Regex("[、,&/;，/|]+")).map(::norm).filter { it.length >= 2 && it != "未知歌手" && it != "群星" }
            if (lrcArtists.isNotEmpty() && origArtists.none { a -> lrcArtists.any { b -> a == b || a.contains(b) || b.contains(a) } }) {
                return false
            }
        }
        val origTitle = norm(song.name.replace(Regex("\\((?:live|现场|原版|正式版|国语|粤语)[^)]*\\)", RegexOption.IGNORE_CASE), ""))
        if (tiMatch != null && origTitle.length >= 2) {
            val parts = tiMatch.groupValues[1].split(Regex("\\s*-\\s*")).map(::norm).filter { it.isNotEmpty() }
            if (parts.isNotEmpty() && parts.none { p -> p == origTitle || (minOf(p.length, origTitle.length) >= 3 && (p.contains(origTitle) || origTitle.contains(p))) }) {
                return false
            }
        }
        return true
    }

    private fun lyricsLinesMatch(refLines: List<LyricLine>, candLines: List<LyricLine>): Boolean {
        if (refLines.isEmpty() || candLines.isEmpty()) return false
        fun norm(s: String): String = s.lowercase().replace(Regex("[\\s\\-_()（）【】\\[\\]·.,!?'\"`:：]+"), "")
        val refSet = refLines.map { norm(it.text) }.filter { it.length >= 2 }.toSet()
        if (refSet.isEmpty()) return true
        var hits = 0
        val sample = minOf(candLines.size, 14)
        for (i in 0 until sample) {
            val b = norm(candLines[(i * candLines.size) / sample].text)
            if (b.isNotEmpty() && (b in refSet || refSet.any { r -> r.contains(b) || b.contains(r) })) hits++
        }
        return hits >= maxOf(2, (sample + 1) / 2)
    }

    /**
     * 歌词 + 封面 100% 级联校验兜底：始终核对平台原生 ID 的官方歌词（exactIdMatch），
     * 防止第三方音源脚本通过模糊搜索返回同名异曲歌词覆盖原曲。
     */
    suspend fun lyricAndCoverBundle(
        song: Song,
        needTranslation: Boolean,
        needRomaji: Boolean,
    ): ResolvedSongMedia = withContext(Dispatchers.IO) {
        var coverUrl: String = song.coverUrl
        val (customTriple, publicFull) = coroutineScope {
            val customDeferred = async {
                if (!ready || song.source == "local") return@async Triple(emptyList<LyricLine>(), emptyList<LyricLine>(), emptyList<LyricLine>())
                withTimeoutOrNull(3000L) {
                    runCatching {
                        val resolved = resolveIdentity(song)
                        val bundle = host.requestLyricBundle(songInfo(resolved))
                        val rawCustom = bundle.lxlyric.ifEmpty { bundle.lyric }
                        if (isRawLyricConsistent(rawCustom, song)) {
                            Triple(
                                LyricParser.parse(rawCustom),
                                LyricParser.parse(bundle.tlyric),
                                LyricParser.parse(bundle.romalrc.ifEmpty { bundle.rlyric }),
                            )
                        } else {
                            Triple(emptyList(), emptyList(), emptyList())
                        }
                    }.getOrNull()
                } ?: Triple(emptyList(), emptyList(), emptyList())
            }
            val publicDeferred = async {
                if (!awaitHostReady()) return@async null
                runCatching { songAssets(song) }.getOrNull()
            }
            customDeferred.await() to publicDeferred.await()
        }
        val (customLines, customTranslation, customRomaji) = customTriple
        var lines = customLines
        var translation = customTranslation
        var romaji = customRomaji
        var exactIdMatch = false
        if (publicFull != null) {
            runCatching {
                val publicLines = LyricParser.parse(publicFull.optString("lyric"))
                val publicTrans = LyricParser.parse(publicFull.optString("tlyric"))
                val publicRoma = LyricParser.parse(publicFull.optString("romalrc"))
                val isExact = publicFull.optBoolean("exactIdMatch", false) && publicLines.isNotEmpty()
                if (isExact) {
                    exactIdMatch = true
                    val customHasWords = customLines.any { it.words.size > 1 }
                    val publicHasWords = publicLines.any { it.words.size > 1 }
                    lines = if (customHasWords && !publicHasWords && lyricsLinesMatch(publicLines, customLines)) {
                        customLines
                    } else {
                        publicLines
                    }
                    translation = publicTrans.ifEmpty { if (lyricsLinesMatch(publicLines, customLines)) customTranslation else emptyList() }
                    romaji = publicRoma.ifEmpty { if (lyricsLinesMatch(publicLines, customLines)) customRomaji else emptyList() }
                } else {
                    val hasTimelineLyrics = lines.size > 1 || (lines.size == 1 && lines[0].text.contains("纯音乐"))
                    if (publicLines.size > lines.size || !hasTimelineLyrics) {
                        if (publicLines.isNotEmpty()) lines = publicLines
                    }
                    if (translation.isEmpty()) translation = publicTrans
                    if (romaji.isEmpty()) romaji = publicRoma
                }
                val foundCover = publicFull.optString("coverUrl")
                if (coverUrl.isEmpty() && foundCover.isNotEmpty()) {
                    coverUrl = foundCover
                }
            }
        }
        ResolvedSongMedia(lines, translation, romaji, coverUrl, exactIdMatch)
    }

    /** 仅拉取公开 song-assets（支持与直连通道并发流式呈现，不互相阻塞）。 */
    suspend fun publicSongAssetsMedia(song: Song): ResolvedSongMedia? = withContext(Dispatchers.IO) {
        if (!awaitHostReady()) return@withContext null
        val publicFull = runCatching { songAssets(song) }.getOrNull() ?: return@withContext null
        val publicLines = LyricParser.parse(publicFull.optString("lyric"))
        val publicTrans = LyricParser.parse(publicFull.optString("tlyric"))
        val publicRoma = LyricParser.parse(publicFull.optString("romalrc"))
        val isExact = publicFull.optBoolean("exactIdMatch", false) && publicLines.isNotEmpty()
        val foundCover = publicFull.optString("coverUrl").ifEmpty { song.coverUrl }
        ResolvedSongMedia(publicLines, publicTrans, publicRoma, foundCover, isExact)
    }

    /** 仅拉取第三方自定义音源歌词（带 2.4s 硬超时，不拖慢公开直连首屏呈现）。 */
    suspend fun customLyricMedia(song: Song): ResolvedSongMedia? = withContext(Dispatchers.IO) {
        if (!ready || song.source == "local") return@withContext null
        withTimeoutOrNull(2400L) {
            runCatching {
                val resolved = resolveIdentity(song)
                val bundle = host.requestLyricBundle(songInfo(resolved))
                val rawCustom = bundle.lxlyric.ifEmpty { bundle.lyric }
                if (isRawLyricConsistent(rawCustom, song)) {
                    ResolvedSongMedia(
                        lines = LyricParser.parse(rawCustom),
                        translation = LyricParser.parse(bundle.tlyric),
                        romaji = LyricParser.parse(bundle.romalrc.ifEmpty { bundle.rlyric }),
                        coverUrl = song.coverUrl,
                        exactIdMatch = false,
                    )
                } else null
            }.getOrNull()
        }
    }

    /** 保留旧签名供兼容调用。 */
    suspend fun lyricBundle(song: Song, needTranslation: Boolean, needRomaji: Boolean): Triple<List<LyricLine>, List<LyricLine>, List<LyricLine>> {
        val media = lyricAndCoverBundle(song, needTranslation, needRomaji)
        return Triple(media.lines, media.translation, media.romaji)
    }

    /** 批量水合缺失封面：通过共享运行时 song-covers 多平台并发补齐。 */
    suspend fun fetchSongCovers(songs: List<Song>): Map<String, String> = withContext(Dispatchers.IO) {
        val missing = songs
            .filter { it.coverUrl.isEmpty() && it.source != "local" && it.id.isNotEmpty() }
            .distinctBy { it.key }
        if (missing.isEmpty() || !awaitHostReady()) return@withContext emptyMap()
        val out = linkedMapOf<String, String>()
        for (chunk in missing.chunked(24)) {
            runCatching {
                val params = JSONObject().put(
                    "songs",
                    JSONArray().apply { chunk.forEach { put(it.toJson()) } },
                )
                val raw = host.catalogue("song-covers", params.toString())
                val json = JSONObject(raw)
                json.keys().forEach { key ->
                    val url = json.optString(key).trim()
                    if (url.startsWith("http://", true) || url.startsWith("https://", true)) {
                        out[key] = url.replaceFirst(Regex("^http://", RegexOption.IGNORE_CASE), "https://")
                    }
                }
            }
        }
        out
    }

    /** 获取同名同歌手跨平台候选曲目列表（含华为音乐与封面补全）。 */
    suspend fun platformCandidates(
        song: Song,
        sources: List<String> = listOf("hw", "tx", "wy", "kg", "kw"),
    ): List<Song> = withContext(Dispatchers.IO) {
        val results = mutableListOf<Song>()
        val seen = mutableSetOf<String>()
        val wantHw = "hw" in sources && HuaweiMusicService.isDigestConfigured()
        val lxSources = sources.filter { it != "hw" }
        val query = listOf(song.name, song.singer.replace(Regex("未知歌手|本地文件"), "").split(Regex("[、/,，;&]+")).firstOrNull().orEmpty())
            .filter { it.isNotBlank() }
            .joinToString(" ")
            .trim()

        val hwCandidates = if (wantHw && (query.isNotEmpty() || song.name.isNotBlank())) {
            runCatching {
                val raw = HuaweiMusicService.searchSongsSync(
                    query.ifEmpty { song.name },
                    page = 1,
                    limit = if (lxSources.isEmpty()) 20 else 10,
                ).items
                fun norm(s: String): String = s.lowercase().replace(Regex("""[\s\-_()（）【】\[\]·.,'"]+"""), "")
                val tName = norm(song.name)
                val tArtist = norm(song.singer.split(Regex("[、/,，;&]+")).firstOrNull().orEmpty())
                raw.sortedByDescending { c ->
                    val cn = norm(c.name)
                    val ca = norm(c.singer)
                    var sc = 0
                    if (tName.isNotEmpty() && cn == tName) sc += 60
                    else if (tName.isNotEmpty() && (cn.contains(tName) || tName.contains(cn))) sc += 32
                    if (tArtist.isNotEmpty() && ca.contains(tArtist)) sc += 25
                    if (song.durationMs > 0L && c.durationMs > 0L) {
                        val diff = kotlin.math.abs(c.durationMs - song.durationMs)
                        if (diff <= 3000L) sc += 18 else if (diff <= 8000L) sc += 8
                    }
                    sc
                }
            }.getOrDefault(emptyList())
        } else emptyList()

        val lxResults = mutableListOf<Song>()
        if (lxSources.isNotEmpty() && awaitHostReady(2500L)) {
            runCatching {
                val params = JSONObject()
                    .put("song", song.toJson())
                    .put("sources", JSONArray(lxSources))
                val raw = host.catalogue("platform-candidates", params.toString())
                Song.listFromJson(raw).forEach { cand ->
                    lxResults.add(cand)
                }
            }
        }
        // 单平台筛选或候选不足时使用原生 SearchApi 补充
        if (lxSources.isNotEmpty() && query.isNotEmpty() && (lxSources.size == 1 || lxResults.isEmpty())) {
            val targetSources = if (lxSources.size == 1) listOf(SearchSource.of(lxSources.first())) else listOf(SearchSource.ALL)
            for (src in targetSources) {
                runCatching {
                    SearchApi.search(src, query, page = 1, limit = 16).items.forEach { cand ->
                        if (cand.source in lxSources) lxResults.add(cand)
                    }
                }
            }
        }

        if (lxSources.isEmpty()) {
            hwCandidates.forEach { cand -> if (seen.add(cand.key)) results.add(cand) }
        } else {
            val hwBest = hwCandidates.take(3)
            val maxLen = maxOf(lxResults.size, hwBest.size)
            for (i in 0 until maxLen) {
                if (i < hwBest.size && seen.add(hwBest[i].key)) results.add(hwBest[i])
                if (i < lxResults.size && seen.add(lxResults[i].key)) results.add(lxResults[i])
            }
            hwCandidates.drop(3).forEach { cand -> if (seen.add(cand.key)) results.add(cand) }
        }

        val missingCovers = results.filter { it.coverUrl.isEmpty() }.take(12)
        if (missingCovers.isNotEmpty()) {
            val covers = fetchSongCovers(missingCovers)
            if (covers.isNotEmpty()) {
                for (i in results.indices) {
                    val url = covers[results[i].key]
                    if (!url.isNullOrEmpty() && results[i].coverUrl.isEmpty()) {
                        results[i] = results[i].copy(coverUrl = url)
                    }
                }
            }
        }
        results
    }

    suspend fun importPlaylist(input: String, source: String): String = withContext(Dispatchers.IO) {
        host.importPlaylist(input, source)
    }
    suspend fun songAssets(song: Song): JSONObject = withContext(Dispatchers.IO) {
        if (!awaitHostReady()) return@withContext JSONObject()
        val assets = JSONObject(host.catalogue("song-assets", song.toJson().toString()))
        if (assets.optString("coverUrl").isEmpty() && ready) {
            try {
                val resolved = resolveIdentity(song)
                if (host.supports(resolved.source, "pic")) {
                    val raw = withTimeoutOrNull(6000) { host.request("pic", songInfo(resolved)) }.orEmpty().trim()
                    val url = if (raw.startsWith("{")) JSONObject(raw).optString("url") else raw
                    if (url.startsWith("https://") || url.startsWith("http://")) assets.put("coverUrl", url.replaceFirst("http://", "https://"))
                }
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                // Keep independently retrieved public lyrics when a source picture request fails.
            }
        }
        assets
    }

    suspend fun resolveIdentity(song: Song): Song {
        if (song.source != "qishui" && song.source != "mg" && song.source != "hw" && song.source != "huawei") return song
        val supported = host.supportedSources("musicUrl").ifEmpty { listOf("wy", "tx", "kg", "kw") }
        val input = song.toJson().put("matchSources", org.json.JSONArray(supported))
        return runCatching {
            Song.fromJson(JSONObject(host.catalogue("match-song", input.toString())))
        }.getOrNull() ?: song
    }

    suspend fun catalogue(operation: String, paramsJson: String): String = withContext(Dispatchers.IO) {
        host.catalogue(operation, paramsJson)
    }
}
