package com.lxlia.player.lx

import com.lxlia.player.model.Song
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

data class ResolvedPlaybackHit(
    val url: String,
    val origin: String = "lx", // "account" | "lx"
    val sourceId: String = "",
    val sourceName: String = "",
    val switched: Boolean = false,
    val matchedSong: Song? = null,
    val trial: Boolean = false,
    val actualQuality: String = "",
)

interface AccountPlaybackResolver {
    fun isLoggedIn(platform: String): Boolean
    fun isVip(platform: String): Boolean
    fun vipPlatforms(): List<String>
    fun needsRefresh(platform: String): Boolean = false
    suspend fun resolveNative(
        platform: String,
        song: Song,
        quality: String,
        excludeUrls: List<String>,
        forceResolve: Boolean,
    ): ResolvedPlaybackHit?

    suspend fun resolveCrossPlatform(
        platforms: List<String>,
        song: Song,
        quality: String,
        excludeUrls: List<String>,
        forceResolve: Boolean,
    ): ResolvedPlaybackHit?
}

interface LxPlaybackResolver {
    fun hasSources(): Boolean
    suspend fun resolve(
        song: Song,
        quality: String,
        excludeSourceIds: List<String>,
        excludeUrls: List<String>,
        raceAll: Boolean,
        forceResolve: Boolean,
        preferCrossPlatform: Boolean,
    ): ResolvedPlaybackHit?
}

object PlaybackRacer {
    fun normalizeAccountPlatform(raw: String?): String = when (raw?.trim()?.lowercase().orEmpty()) {
        "hw", "huawei" -> "hw"
        "wy", "netease", "cloud" -> "wy"
        "tx", "qq", "qqmusic", "tencent" -> "tx"
        "kg", "kugou" -> "kg"
        "kw", "kuwo" -> "kw"
        else -> ""
    }

    fun accountIdFor(platform: String): String = if (platform.isNotBlank()) "account:$platform" else ""

    fun isValidHit(hit: ResolvedPlaybackHit?): Boolean {
        if (hit == null || hit.trial) return false
        val u = hit.url.trim()
        return u.startsWith("http://", ignoreCase = true) || u.startsWith("https://", ignoreCase = true)
    }

    /**
     * VIP-Prioritized Concurrent Racing Arbitrator (mirrors shared/playback-racer.cjs):
     * - Launches Account Lane and LX Source Lane concurrently at t = 0.
     * - When verified VIP exists and accountVipPriority=true:
     *   * Account VIP wins immediately if first.
     *   * Account VIP failure falls back immediately to already-racing LX Lane.
     *   * If LX finishes first, waits up to [vipGraceMs] OR until Account settles (whichever is earlier),
     *     preferring VIP Account if it succeeds in time, otherwise smoothly returning LX.
     * - When no verified VIP exists:
     *   * Head-to-head concurrent race with 0ms grace delay.
     */
    suspend fun raceAccountAndLx(
        song: Song,
        quality: String,
        excludeSourceIds: List<String> = emptyList(),
        excludeUrls: List<String> = emptyList(),
        raceAll: Boolean = false,
        forceResolve: Boolean = false,
        preferCrossPlatform: Boolean = false,
        accountVipPriority: Boolean = true,
        vipGraceMs: Long? = null,
        accountResolver: AccountPlaybackResolver? = null,
        lxResolver: LxPlaybackResolver? = null,
        qualityPrefs: Map<String, String>? = null,
        preferredBucket: String = "",
        preferredPlatform: String = "",
    ): ResolvedPlaybackHit = coroutineScope {
        val excludeSet = excludeSourceIds.toSet()
        val nativePlatform = normalizeAccountPlatform(song.source)
        val nativeAccountId = accountIdFor(nativePlatform)
        fun qFor(bucket: String): String = qualityPrefs?.get(bucket)?.takeIf { it.isNotBlank() } ?: quality
        val rawPreferred = preferredBucket.trim().lowercase()
        val pinnedBucket = if (rawPreferred == "lx") "lx" else normalizeAccountPlatform(rawPreferred)
        val prefPlat = normalizeAccountPlatform(preferredPlatform)

        val altByPlatform = LinkedHashMap<String, Song>()
        if (nativePlatform.isNotEmpty() && !preferCrossPlatform) altByPlatform[nativePlatform] = song
        for (alt in song.altSongs) {
            val ap = normalizeAccountPlatform(alt.source)
            if (ap.isNotEmpty() && ap !in altByPlatform) altByPlatform[ap] = alt
        }

        fun isPlatEligible(p: String): Boolean =
            accountResolver != null && p.isNotEmpty() && accountIdFor(p) !in excludeSet && accountResolver.isLoggedIn(p)
        fun isPlatVip(p: String): Boolean =
            isPlatEligible(p) && accountVipPriority && accountResolver!!.isVip(p)

        val prefPlatEligible = prefPlat.isNotEmpty() && isPlatEligible(prefPlat)
        val prefPlatVip = prefPlat.isNotEmpty() && isPlatVip(prefPlat)
        val nativeLoggedIn = nativePlatform.isNotEmpty() && !preferCrossPlatform && isPlatEligible(nativePlatform)
        val nativeHasVip = nativeLoggedIn && isPlatVip(nativePlatform)
        val rawOtherVips = if (accountResolver != null && accountVipPriority) {
            accountResolver.vipPlatforms().mapNotNull { raw ->
                val norm = normalizeAccountPlatform(raw)
                if (norm.isEmpty()) return@mapNotNull null
                if (norm == nativePlatform && !preferCrossPlatform) return@mapNotNull null
                if (accountIdFor(norm) in excludeSet) return@mapNotNull null
                norm
            }.distinct()
        } else {
            emptyList()
        }
        val otherVipPlatforms = if (prefPlat.isNotEmpty()) {
            rawOtherVips.filter { it == prefPlat } + rawOtherVips.filter { it != prefPlat }
        } else {
            rawOtherVips
        }
        val altLoggedInPlatforms = altByPlatform.keys.filter { it != nativePlatform && isPlatEligible(it) }

        val hasVipLane = nativeHasVip || prefPlatVip || otherVipPlatforms.isNotEmpty()
        val hasAnyAccountLane = hasVipLane || nativeLoggedIn || prefPlatEligible || altLoggedInPlatforms.isNotEmpty()
        val hasLxSources = lxResolver?.hasSources() == true

        // 切音质等场景显式锁定当前播放通道，严禁跨平台乱跳
        if (pinnedBucket == "lx" && hasLxSources && lxResolver != null) {
            val pinnedLx = try {
                lxResolver.resolve(song, qFor("lx"), excludeSourceIds, excludeUrls, raceAll, forceResolve, preferCrossPlatform)
                    ?.takeIf { isValidHit(it) }
            } catch (c: CancellationException) {
                throw c
            } catch (_: Throwable) {
                null
            }
            if (pinnedLx != null) return@coroutineScope pinnedLx
            throw IllegalStateException("第三方音源暂不支持该音质或暂不可播放")
        } else if (
            pinnedBucket.isNotEmpty() &&
            pinnedBucket != "lx" &&
            accountResolver != null &&
            accountIdFor(pinnedBucket) !in excludeSet &&
            accountResolver.isLoggedIn(pinnedBucket)
        ) {
            val pinnedQ = qFor(pinnedBucket)
            val pinnedHit = try {
                if (pinnedBucket == nativePlatform && !preferCrossPlatform) {
                    accountResolver.resolveNative(pinnedBucket, song, pinnedQ, excludeUrls, forceResolve)
                } else {
                    val altTarget = altByPlatform[pinnedBucket]
                    val directHit = if (altTarget != null) {
                        accountResolver.resolveNative(pinnedBucket, altTarget, pinnedQ, excludeUrls, forceResolve)?.takeIf { isValidHit(it) }
                    } else null
                    directHit ?: accountResolver.resolveCrossPlatform(listOf(pinnedBucket), song, pinnedQ, excludeUrls, forceResolve)
                }?.takeIf { isValidHit(it) }
            } catch (c: CancellationException) {
                throw c
            } catch (_: Throwable) {
                null
            }
            if (pinnedHit != null) return@coroutineScope pinnedHit
            if (hasLxSources && lxResolver != null) {
                val lxFallback = try {
                    lxResolver.resolve(song, qFor("lx"), excludeSourceIds, excludeUrls, raceAll, forceResolve, preferCrossPlatform)
                        ?.takeIf { isValidHit(it) }
                } catch (c: CancellationException) {
                    throw c
                } catch (_: Throwable) {
                    null
                }
                if (lxFallback != null) return@coroutineScope lxFallback
            }
            throw IllegalStateException("当前通道暂不支持该音质或暂不可播放")
        }

        suspend fun runAccountLane(): ResolvedPlaybackHit? {
            if (!hasAnyAccountLane || accountResolver == null) return null

            suspend fun runDirectFor(plat: String): ResolvedPlaybackHit? {
                if (!isPlatEligible(plat)) return null
                val target = altByPlatform[plat] ?: return null
                val raw = try {
                    accountResolver.resolveNative(plat, target, qFor(plat), excludeUrls, forceResolve)
                        ?.takeIf { isValidHit(it) }
                } catch (c: CancellationException) {
                    throw c
                } catch (_: Throwable) {
                    null
                } ?: return null
                return if (plat != nativePlatform && !raw.switched) {
                    raw.copy(switched = true, matchedSong = raw.matchedSong ?: target)
                } else {
                    raw
                }
            }

            suspend fun runPlatformPreferDirect(plat: String): ResolvedPlaybackHit? {
                if (!isPlatEligible(plat)) return null
                if (plat in altByPlatform) return runDirectFor(plat)
                return try {
                    accountResolver.resolveCrossPlatform(listOf(plat), song, qFor(plat), excludeUrls, forceResolve)
                        ?.takeIf { isValidHit(it) }
                } catch (c: CancellationException) {
                    throw c
                } catch (_: Throwable) {
                    null
                }
            }

            suspend fun runNative(): ResolvedPlaybackHit? = if (nativeLoggedIn) {
                try {
                    accountResolver.resolveNative(nativePlatform, song, qFor(nativePlatform), excludeUrls, forceResolve)
                        ?.takeIf { isValidHit(it) }
                } catch (c: CancellationException) {
                    throw c
                } catch (_: Throwable) {
                    null
                }
            } else null

            suspend fun runCrossList(platforms: List<String>): ResolvedPlaybackHit? {
                if (platforms.isEmpty()) return null
                for (p in platforms) {
                    if (p in altByPlatform) {
                        val hit = runDirectFor(p)
                        if (isValidHit(hit)) return hit
                    }
                }
                val searchPlats = platforms.filter { it !in altByPlatform }
                if (searchPlats.isEmpty()) return null
                return try {
                    accountResolver.resolveCrossPlatform(searchPlats, song, qFor(searchPlats.first()), excludeUrls, forceResolve)
                        ?.takeIf { isValidHit(it) }
                } catch (c: CancellationException) {
                    throw c
                } catch (_: Throwable) {
                    null
                }
            }

            suspend fun runAltLoggedIn(skipPlat: String): ResolvedPlaybackHit? {
                for (p in altLoggedInPlatforms) {
                    if (p == skipPlat) continue
                    val hit = runDirectFor(p)
                    if (isValidHit(hit)) return hit
                }
                return null
            }

            if (prefPlatEligible && prefPlat != nativePlatform) {
                runPlatformPreferDirect(prefPlat)?.let { return it }
                val remainingVips = otherVipPlatforms.filter { it != prefPlat }
                if (nativeHasVip) {
                    runNative()?.let { return it }
                    if (remainingVips.isNotEmpty()) runCrossList(remainingVips)?.let { return it }
                    return runAltLoggedIn(prefPlat)
                }
                if (remainingVips.isNotEmpty() && nativeLoggedIn) {
                    firstValidOf({ runNative() }, { runCrossList(remainingVips) })?.let { return it }
                    return runAltLoggedIn(prefPlat)
                }
                if (remainingVips.isNotEmpty()) runCrossList(remainingVips)?.let { return it }
                if (nativeLoggedIn) runNative()?.let { return it }
                return runAltLoggedIn(prefPlat)
            }

            return when {
                nativeHasVip -> runNative() ?: runCrossList(otherVipPlatforms) ?: runAltLoggedIn(nativePlatform)
                otherVipPlatforms.isNotEmpty() && nativeLoggedIn -> firstValidOf(
                    { runNative() },
                    { runCrossList(otherVipPlatforms) },
                ) ?: runAltLoggedIn(nativePlatform)
                otherVipPlatforms.isNotEmpty() -> runCrossList(otherVipPlatforms) ?: runAltLoggedIn(nativePlatform)
                nativeLoggedIn -> runNative() ?: runAltLoggedIn(nativePlatform)
                else -> runAltLoggedIn("")
            }
        }

        suspend fun runLxLane(): ResolvedPlaybackHit? {
            if (!hasLxSources || lxResolver == null) return null
            return try {
                lxResolver.resolve(song, qFor("lx"), excludeSourceIds, excludeUrls, raceAll, forceResolve, preferCrossPlatform)
                    ?.takeIf { isValidHit(it) }
            } catch (c: CancellationException) {
                throw c
            } catch (_: Throwable) {
                null
            }
        }

        if (!hasAnyAccountLane) {
            return@coroutineScope runLxLane() ?: throw IllegalStateException("暂未找到可用完整音源")
        }
        if (!hasLxSources) {
            return@coroutineScope runAccountLane()
                ?: throw IllegalStateException("当前账号暂无法播放此曲目，请检查会员权限或导入更多音源")
        }

        val useOfficialPriority = accountVipPriority && (hasVipLane || ((nativeLoggedIn || prefPlatEligible || altLoggedInPlatforms.isNotEmpty()) && vipGraceMs == null))

        // Third-party priority or explicit non-VIP head-to-head race (0ms grace delay)
        if (!useOfficialPriority) {
            val accountDeferred = async { runAccountLane() }
            val lxDeferred = async { runLxLane() }
            val winner = CompletableDeferred<ResolvedPlaybackHit?>()
            var remaining = 2
            val lock = Any()
            val j1 = launch {
                val hit = runCatching { accountDeferred.await() }.getOrNull()
                synchronized(lock) {
                    if (isValidHit(hit)) winner.complete(hit)
                    else if (--remaining <= 0) winner.complete(null)
                }
            }
            val j2 = launch {
                val hit = runCatching { lxDeferred.await() }.getOrNull()
                synchronized(lock) {
                    if (isValidHit(hit)) winner.complete(hit)
                    else if (--remaining <= 0) winner.complete(null)
                }
            }
            val best = winner.await()
            j1.cancel(); j2.cancel()
            accountDeferred.cancel(); lxDeferred.cancel()
            return@coroutineScope best ?: throw IllegalStateException("暂未找到可用完整音源")
        }

        // Official-source priority: give official lane a crisp head-start before spawning LX scripts;
        // fast-fail on VIP/copyright/offline restriction immediately cancels head-start and launches LX.
        val isVipRefreshing = hasVipLane && accountResolver != null && (
            (nativeHasVip && accountResolver.needsRefresh(nativePlatform)) ||
            otherVipPlatforms.any { accountResolver.needsRefresh(it) }
        )
        val defaultGrace = if (hasVipLane) (if (isVipRefreshing) 6000L else 3600L) else 1800L
        val grace = (vipGraceMs ?: defaultGrace).coerceAtLeast(0L)
        val defaultHeadStart = if (vipGraceMs != null) 0L else if (hasVipLane) (if (isVipRefreshing) 2200L else 1400L) else 850L
        val headStartMs = defaultHeadStart.coerceAtMost(grace)

        val accountDeferred = async { runAccountLane() }
        if (headStartMs > 0L) {
            val headDone = withTimeoutOrNull(headStartMs) {
                runCatching { accountDeferred.await() }.getOrNull()
                true
            } != null
            if (headDone) {
                val accHit = runCatching { accountDeferred.await() }.getOrNull()?.takeIf { isValidHit(it) }
                if (accHit != null) return@coroutineScope accHit
                val lxHit = runLxLane()?.takeIf { isValidHit(it) }
                return@coroutineScope lxHit ?: throw IllegalStateException("暂未找到可用完整音源")
            }
        }

        val lxDeferred = async { runLxLane() }
        val remainingGrace = (grace - headStartMs).coerceAtLeast(0L)
        val firstSettled = CompletableDeferred<Pair<String, ResolvedPlaybackHit?>>()
        val w1 = launch {
            val hit = runCatching { accountDeferred.await() }.getOrNull()
            firstSettled.complete("account" to hit)
        }
        val w2 = launch {
            val hit = runCatching { lxDeferred.await() }.getOrNull()
            firstSettled.complete("lx" to hit)
        }
        val (firstLane, firstHit) = firstSettled.await()
        w1.cancel(); w2.cancel()

        val result = when {
            firstLane == "account" && isValidHit(firstHit) -> {
                lxDeferred.cancel()
                firstHit
            }
            firstLane == "account" -> {
                // Account VIP settled invalid/restricted early -> immediately use already-racing LX!
                runCatching { lxDeferred.await() }.getOrNull()?.takeIf { isValidHit(it) }
            }
            isValidHit(firstHit) -> {
                // LX won first -> wait up to remaining grace ms OR until account settles (whichever is earlier)
                val vipHit = withTimeoutOrNull(remainingGrace) {
                    runCatching { accountDeferred.await() }.getOrNull()
                }?.takeIf { isValidHit(it) }
                if (vipHit != null) {
                    vipHit
                } else {
                    accountDeferred.cancel()
                    firstHit
                }
            }
            else -> {
                // LX failed -> await Account VIP
                runCatching { accountDeferred.await() }.getOrNull()?.takeIf { isValidHit(it) }
            }
        }
        accountDeferred.cancel()
        lxDeferred.cancel()
        result ?: throw IllegalStateException("暂未找到可用完整音源")
    }

    private suspend fun firstValidOf(
        first: suspend () -> ResolvedPlaybackHit?,
        second: suspend () -> ResolvedPlaybackHit?,
    ): ResolvedPlaybackHit? = coroutineScope {
        val out = CompletableDeferred<ResolvedPlaybackHit?>()
        var rem = 2
        val lock = Any()
        val a = async { first() }
        val b = async { second() }
        val j1 = launch {
            val hit = runCatching { a.await() }.getOrNull()
            synchronized(lock) {
                if (isValidHit(hit)) out.complete(hit) else if (--rem <= 0) out.complete(null)
            }
        }
        val j2 = launch {
            val hit = runCatching { b.await() }.getOrNull()
            synchronized(lock) {
                if (isValidHit(hit)) out.complete(hit) else if (--rem <= 0) out.complete(null)
            }
        }
        val res = out.await()
        j1.cancel(); j2.cancel(); a.cancel(); b.cancel()
        res
    }
}
