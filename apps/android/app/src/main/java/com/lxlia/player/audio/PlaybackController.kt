@file:androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)

package com.lxlia.player.audio

import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaSession
import com.lxlia.player.model.LyricLine
import com.lxlia.player.model.Song
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * 播放调度：队列、顺序、切歌与系统播控都集中在这里（对应鸿蒙 PlayerService + Index 的 advance）。
 * 播放地址由 LxEngine 按当前音源解析，失败时由引擎在其它音源间回退。
 * 该对象属于进程级单例：Activity 销毁后后台播控仍能切歌。
 */
object PlaybackController {
    private val main = Handler(Looper.getMainLooper())
    private val coroutineErrorHandler = CoroutineExceptionHandler { _, _ -> }
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate + coroutineErrorHandler)

    @Volatile private var appContext: android.content.Context? = null
    @Volatile private var listenerOwnerToken: Long = 0L
    @Volatile private var cachedArtworkKey: String = ""
    @Volatile private var cachedArtworkUrl: String = ""
    @Volatile private var cachedArtworkBytes: ByteArray? = null
    private var artworkJob: Job? = null

    fun bindListenerOwner(token: Long) {
        listenerOwnerToken = token
    }

    fun unbindListenerOwner(token: Long): Boolean {
        if (listenerOwnerToken != token) return false
        listenerOwnerToken = 0L
        return true
    }

    fun attachContext(context: android.content.Context) {
        appContext = context.applicationContext
    }

    val isResolving: Boolean get() = isResolvingTrack
    val isDurationGatePending: Boolean get() = pendingDurationGatePlay
    val autoPlayDesired: Boolean get() = autoPlay
    val isFadingOut: Boolean get() = ppFadeDirection == "out"
    @Volatile private var seamlessSwitchPending: Boolean = false

    /** 切歌/自动切歌/试听兜底/AI 混音期间保持系统媒体会话为 PLAYING，杜绝实况窗与灵动岛切歌闪退。 */
    val isSeamlessTransition: Boolean
        get() = !isFadingOut && (
            autoMixActive ||
                (autoPlay && (isResolvingTrack || pendingDurationGatePlay || previewRecovering || seamlessSwitchPending))
            )

    var isSleepStopAtEnd: (() -> Boolean)? = null
    var isRoamActive: (() -> Boolean)? = null

    internal fun willAutoAdvanceOnEnd(): Boolean {
        if (!autoPlay || isFadingOut) return false
        if (isSleepStopAtEnd?.invoke() == true) return false
        if (autoMixActive || previewRecovering) return true
        if (isRoamActive?.invoke() == true) return true
        if (mode == "单曲循环") return true
        if (queue.isEmpty() || current == null) return false
        val index = queue.indexOfFirst { it.key == current?.key }.coerceAtLeast(0)
        if (mode == "顺序播放" && index >= queue.lastIndex) return false
        return true
    }

    internal fun markSeamlessSwitchPending() {
        if (autoPlay && !isFadingOut) {
            seamlessSwitchPending = true
        }
    }

    fun clearSeamlessSwitch() {
        if (seamlessSwitchPending) {
            seamlessSwitchPending = false
            onSessionStateRefresh?.invoke()
        }
    }

    /** 确保 PlaybackService 处于启动态（避免进程回收或解绑后后台播控/灵动岛丢失）。 */
    fun ensureServiceStarted() {
        if (player != null) return
        val ctx = appContext ?: return
        runCatching {
            ctx.startService(android.content.Intent(ctx, PlaybackService::class.java))
        }
    }

    internal fun buildLibraryMediaItem(song: Song): MediaItem =
        MediaItem.Builder()
            .setMediaId(song.key)
            .setMediaMetadata(buildMediaMetadata(song))
            .build()

    var onRemotePlayRequest: (() -> Unit)? = null
    var onRoamAdvance: ((step: Int, completed: Boolean) -> Boolean)? = null

    /** 启动冷恢复快照时同步给控制器，使锁屏/耳机/灵动岛首次点击播放即可直接起播。 */
    fun restoreSnapshot(song: Song, list: List<Song>, startMs: Long) {
        if (current != null || playing || isResolvingTrack) return
        autoPlay = false
        current = song
        queue = list.ifEmpty { listOf(song) }
        currentIndex = queue.indexOfFirst { it.key == song.key }.coerceAtLeast(0)
        positionMs = startMs.coerceAtLeast(0L)
        startPosition = positionMs
        durationMs = song.durationMs.coerceAtLeast(0L)
        prefetchArtworkFor(song)
        onSessionStateRefresh?.invoke()
    }

    internal fun buildMediaMetadata(
        song: Song,
        titleOverride: String? = null,
        artistOverride: String? = null,
        albumOverride: String? = null,
    ): MediaMetadata {
        val activeSong = current?.takeIf { it.key == song.key } ?: song
        val title = (titleOverride ?: activeSong.name).ifBlank { "LxMine" }
        val artist = artistOverride ?: activeSong.singer
        val album = albumOverride ?: activeSong.albumName
        val cover = activeSong.coverUrl.trim()
        val builder = MediaMetadata.Builder()
            .setTitle(title)
            .setDisplayTitle(title)
            .setArtist(artist)
            .setSubtitle(artist)
            .setAlbumTitle(album)
            .setMediaType(MediaMetadata.MEDIA_TYPE_MUSIC)
            .setIsBrowsable(false)
            .setIsPlayable(true)
        val metaDur = maxOf(
            if (current?.key == activeSong.key) durationMs else 0L,
            activeSong.durationMs,
        )
        if (metaDur > 0L) {
            builder.setDurationMs(metaDur)
        }
        if (cover.isNotEmpty()) {
            runCatching { Uri.parse(cover) }.getOrNull()?.let { builder.setArtworkUri(it) }
        }
        val bytes = cachedArtworkBytes
        if (bytes != null && bytes.isNotEmpty() && cachedArtworkKey == activeSong.key && cachedArtworkUrl == cover) {
            builder.setArtworkData(bytes, MediaMetadata.PICTURE_TYPE_FRONT_COVER)
        }
        return builder.build()
    }

    internal fun currentSessionMetadata(): MediaMetadata? {
        val song = current ?: return null
        if (carLyricActiveOverride && currentCarLyricText.isNotBlank()) {
            val fields = BluetoothCarLyrics.formatMetadata(song, currentCarLyricText, bluetoothCarLyricsMode)
            return buildMediaMetadata(song, fields.title, fields.artist, fields.album)
        }
        return buildMediaMetadata(song)
    }

    private fun prefetchArtworkFor(song: Song) {
        val ctx = appContext ?: return
        val cover = song.coverUrl.trim()
        if (cover.isEmpty()) {
            if (cachedArtworkKey != song.key) {
                cachedArtworkKey = song.key
                cachedArtworkUrl = ""
                cachedArtworkBytes = null
            }
            return
        }
        if (cachedArtworkKey == song.key && cachedArtworkUrl == cover && cachedArtworkBytes != null) return
        val targetKey = song.key
        artworkJob?.cancel()
        artworkJob = scope.launch {
            val jpeg = withContext(Dispatchers.IO) {
                OkHttpArtworkBitmapLoader.fetchArtworkJpegBytes(ctx, cover)
            }
            if (current?.key != targetKey) return@launch
            if (jpeg != null && jpeg.isNotEmpty()) {
                cachedArtworkKey = targetKey
                cachedArtworkUrl = cover
                cachedArtworkBytes = jpeg
                val activeSong = current ?: return@launch
                val active = player
                val item = active?.currentMediaItem
                if (active != null && item != null && item.mediaId == targetKey) {
                    val refreshed = currentSessionMetadata() ?: buildMediaMetadata(activeSong)
                    runCatching {
                        active.replaceMediaItem(
                            active.currentMediaItemIndex,
                            item.buildUpon().setMediaMetadata(refreshed).build(),
                        )
                    }
                }
                onSessionStateRefresh?.invoke()
            }
        }
    }

    private var player: ExoPlayer? = null
    internal val spectrum = PcmSpectrum()
    internal val fxProcessor = SoftwareAudioFxProcessor()
    internal val secondaryFxProcessor = SoftwareAudioFxProcessor()
    private val primaryFx = AudioFxEngine()
    private val secondaryFx = AudioFxEngine()
    private var audioFxConfig: AudioFxConfig = AudioFxConfig()
    private val bluetoothMonitor = BluetoothAudioMonitor()
    private var audioManagerRef: android.media.AudioManager? = null
    private var playbackConfigCallback: android.media.AudioManager.AudioPlaybackCallback? = null
    private var modeChangedListener: Any? = null
    @Volatile private var interruptedByCall: Boolean = false
    @Volatile private var callSceneCurrentlyActive: Boolean = false
    @Volatile private var lastCallSceneExitAt: Long = 0L
    @Volatile private var lastInterruptResumeAt: Long = 0L
    @Volatile private var lastRemotePauseAt: Long = 0L
    @Volatile private var lastRemotePlayPauseToggleAt: Long = 0L
    @Volatile private var lastManualAdvanceAt: Long = 0L
    @Volatile private var transientFocusSuppressed: Boolean = false
    private var focusResumeCheckJob: Job? = null
    private var callResumeJob: Job? = null

    private fun isTelephonyAudioMode(): Boolean {
        val am = audioManagerRef ?: return false
        val mode = runCatching { am.mode }.getOrDefault(android.media.AudioManager.MODE_NORMAL)
        return mode == android.media.AudioManager.MODE_RINGTONE ||
            mode == android.media.AudioManager.MODE_IN_CALL ||
            (android.os.Build.VERSION.SDK_INT >= 30 && mode == android.media.AudioManager.MODE_CALL_SCREENING)
    }

    private fun queryCallSceneActive(): Boolean {
        val am = audioManagerRef ?: return false
        val mode = runCatching { am.mode }.getOrDefault(android.media.AudioManager.MODE_NORMAL)
        if (mode == android.media.AudioManager.MODE_RINGTONE ||
            mode == android.media.AudioManager.MODE_IN_CALL ||
            mode == android.media.AudioManager.MODE_IN_COMMUNICATION ||
            (android.os.Build.VERSION.SDK_INT >= 30 && mode == android.media.AudioManager.MODE_CALL_SCREENING)
        ) {
            return true
        }
        val configs = runCatching { am.activePlaybackConfigurations }.getOrNull().orEmpty()
        return configs.any { cfg ->
            val usage = runCatching { cfg.audioAttributes.usage }.getOrDefault(0)
            usage == android.media.AudioAttributes.USAGE_VOICE_COMMUNICATION ||
                usage == android.media.AudioAttributes.USAGE_NOTIFICATION_RINGTONE
        }
    }

    private fun evaluateCallSceneTransition() {
        val activeNow = queryCallSceneActive()
        val wasActive = callSceneCurrentlyActive
        callSceneCurrentlyActive = activeNow
        if (activeNow && !wasActive) {
            callResumeJob?.cancel()
            callResumeJob = null
            val exo = player
            val intendedPlaying = playing || (autoPlay && ppFadeDirection != "out") || (exo?.isPlaying == true)
            if (intendedPlaying) {
                interruptedByCall = true
                if (mixWithOthers && exo != null && exo.isPlaying) {
                    cancelActiveCrossfade()
                    cancelFade()
                    cancelPlayPauseFade(true)
                    exo.pause()
                }
            }
        } else if (!activeNow && wasActive) {
            lastCallSceneExitAt = System.currentTimeMillis()
            if (interruptedByCall) {
                scheduleCallResume()
            }
        }
    }

    private fun scheduleCallResume(delayMs: Long = 450L) {
        callResumeJob?.cancel()
        callResumeJob = scope.launch {
            delay(delayMs)
            if (queryCallSceneActive()) {
                callSceneCurrentlyActive = true
                return@launch
            }
            callSceneCurrentlyActive = false
            if (!interruptedByCall) return@launch
            val song = current ?: run {
                interruptedByCall = false
                return@launch
            }
            interruptedByCall = false
            lastInterruptResumeAt = System.currentTimeMillis()
            val exo = player ?: return@launch
            if (exo.isPlaying && exo.playbackSuppressionReason == Player.PLAYBACK_SUPPRESSION_REASON_NONE && ppFadeDirection != "out") {
                exo.volume = 1f
                if (bluetoothAudioConnected && exo.playbackState == Player.STATE_READY) {
                    // 车机/蓝牙通话 SCO 切回 A2DP 后，AudioTrack 可能处于静音假播放态，快速重连输出路由确保发声。
                    runCatching {
                        exo.pause()
                        delay(80L)
                        if (player === exo && autoPlay && ppFadeDirection != "out") {
                            exo.volume = 1f
                            exo.playWhenReady = true
                            exo.play()
                        }
                    }
                }
                return@launch
            }
            exo.setAudioAttributes(musicAudioAttributes(), /* handleAudioFocus = */ !mixWithOthers)
            if (currentUrl.isEmpty() || exo.playbackState == Player.STATE_IDLE || exo.playerError != null) {
                internalPlay(song, positionMs.coerceAtLeast(0L), autoPlay = true)
                return@launch
            }
            resume()
        }
    }

    fun startCallAudioMonitor(context: android.content.Context) {
        stopCallAudioMonitor()
        val am = context.applicationContext.getSystemService(android.content.Context.AUDIO_SERVICE) as? android.media.AudioManager ?: return
        audioManagerRef = am
        callSceneCurrentlyActive = queryCallSceneActive()
        val cb = object : android.media.AudioManager.AudioPlaybackCallback() {
            override fun onPlaybackConfigChanged(configs: MutableList<android.media.AudioPlaybackConfiguration>?) {
                main.post { evaluateCallSceneTransition() }
            }
        }
        playbackConfigCallback = cb
        runCatching { am.registerAudioPlaybackCallback(cb, main) }
        if (android.os.Build.VERSION.SDK_INT >= 31) {
            val listener = android.media.AudioManager.OnModeChangedListener {
                main.post { evaluateCallSceneTransition() }
            }
            modeChangedListener = listener
            runCatching { am.addOnModeChangedListener(context.applicationContext.mainExecutor, listener) }
        }
    }

    fun stopCallAudioMonitor() {
        val am = audioManagerRef
        playbackConfigCallback?.let { cb -> runCatching { am?.unregisterAudioPlaybackCallback(cb) } }
        playbackConfigCallback = null
        if (android.os.Build.VERSION.SDK_INT >= 31) {
            (modeChangedListener as? android.media.AudioManager.OnModeChangedListener)?.let { l ->
                runCatching { am?.removeOnModeChangedListener(l) }
            }
        }
        modeChangedListener = null
        audioManagerRef = null
        callResumeJob?.cancel()
        callResumeJob = null
    }

    @Volatile var bluetoothCarLyricsEnabled: Boolean = false
        private set
    @Volatile var bluetoothCarLyricsMode: String = BluetoothCarLyrics.MODE_TITLE
        private set
    @Volatile var bluetoothAudioConnected: Boolean = false
        private set
    var onBluetoothAudioChanged: ((Boolean) -> Unit)? = null
    private var lastCarLyricKey: String = ""
    private var lastCarLyricText: String = ""
    private var lastCarLyricSentAt: Long = 0L
    @Volatile var carLyricActiveOverride: Boolean = false
        private set
    @Volatile var currentCarLyricText: String = ""
        private set

    fun startBluetoothMonitor(context: android.content.Context) {
        bluetoothMonitor.start(context) { connected ->
            bluetoothAudioConnected = connected
            main.post {
                onBluetoothAudioChanged?.invoke(connected)
                syncBluetoothCarLyric(force = true)
            }
        }
    }

    fun stopBluetoothMonitor() {
        bluetoothMonitor.stop()
    }

    fun setBluetoothCarLyrics(enabled: Boolean, mode: String = bluetoothCarLyricsMode) {
        bluetoothCarLyricsEnabled = enabled
        bluetoothCarLyricsMode = BluetoothCarLyrics.normalizeMode(mode)
        main.post { syncBluetoothCarLyric(force = true) }
    }

    var secondaryPlayerFactory: (() -> ExoPlayer)? = null
    var onBeforeCompleted: (() -> Boolean)? = null
    var onAutoMixCommit: ((Song, String) -> Unit)? = null
    var onFadeOutChanged: ((Boolean) -> Unit)? = null

    private var secondaryPlayer: ExoPlayer? = null
    private var preloadedSong: Song? = null
    private var preloadedUrl: String = ""
    private var preloadedReady: Boolean = false
    private var mixJob: Job? = null
    private var fadeJob: Job? = null
    @Volatile var playPauseFadeEnabled: Boolean = true
    private var ppFadeJob: Job? = null
    private var ppFadeDirection: String = ""
    private var ppFadeVolume: Float = 1f

    private fun cancelPlayPauseFade(restoreVolume: Boolean = false) {
        val wasFadingOut = ppFadeDirection == "out"
        ppFadeJob?.cancel()
        ppFadeJob = null
        ppFadeDirection = ""
        if (wasFadingOut) main.post { onFadeOutChanged?.invoke(false) }
        if (restoreVolume && !autoMixActive) {
            ppFadeVolume = 1f
            main.post { player?.volume = 1f }
        }
    }

    private fun startFadeIn(exoPlayer: ExoPlayer, durationMs: Long = 680L, fromVolume: Float = 0.01f) {
        cancelPlayPauseFade(false)
        val startVol = fromVolume.coerceIn(0f, 1f)
        ppFadeDirection = "in"
        ppFadeVolume = startVol
        exoPlayer.volume = startVol
        ppFadeJob = scope.launch {
            val dur = durationMs.coerceAtLeast(120L)
            val startAt = System.currentTimeMillis()
            while (true) {
                if (player !== exoPlayer || autoMixActive || ppFadeDirection != "in") break
                val t = ((System.currentTimeMillis() - startAt).toFloat() / dur.toFloat()).coerceIn(0f, 1f)
                val eased = Math.pow(t.toDouble(), 1.65).toFloat()
                val nextVol = (startVol + (1f - startVol) * eased).coerceIn(0f, 1f)
                ppFadeVolume = nextVol
                runCatching { exoPlayer.volume = nextVol }
                if (t >= 1f) break
                delay(16)
            }
            if (ppFadeDirection == "in") {
                ppFadeDirection = ""
                ppFadeVolume = 1f
                if (player === exoPlayer && !autoMixActive) runCatching { exoPlayer.volume = 1f }
            }
        }
    }

    fun replaceQueueKeepPlaying(nextQueue: List<Song>) {
        if (nextQueue.isEmpty()) return
        queue = nextQueue.toList()
        nextShuffleSongKey = ""
        upNextKeys.clear()
        cancelAutoMix()
        val curKey = current?.key
        currentIndex = if (curKey != null) queue.indexOfFirst { it.key == curKey }.coerceAtLeast(0) else 0
        onSessionStateRefresh?.invoke()
    }
    var autoMixActive: Boolean = false
        private set
    @Volatile private var seekGuardTarget: Long = -1L
    @Volatile private var seekGuardUntil: Long = 0L
    private var nextShuffleSongKey: String = ""
    private val shuffleBagKeys = ArrayDeque<String>()
    private val shufflePlayedKeys = linkedSetOf<String>()
    private val shuffleHistoryKeys = ArrayDeque<String>()
    private var shuffleQueueSig: String = ""
    private val upNextKeys = ArrayDeque<String>()

    private fun computeShuffleQueueSig(list: List<Song>): String {
        if (list.isEmpty()) return ""
        val mid = list[list.size / 2]
        var hash = list.size
        for (s in list) {
            hash = 31 * hash + s.key.hashCode()
        }
        return "${list.size}:${list.first().key}:${mid.key}:${list.last().key}:$hash"
    }

    private fun resetShuffleState(curKey: String? = null) {
        shuffleBagKeys.clear()
        shufflePlayedKeys.clear()
        shuffleHistoryKeys.clear()
        shuffleQueueSig = computeShuffleQueueSig(queue)
        if (!curKey.isNullOrEmpty()) shufflePlayedKeys.add(curKey)
    }

    private fun syncShuffleForQueue(list: List<Song>, curKey: String) {
        val sig = computeShuffleQueueSig(list)
        if (sig != shuffleQueueSig) {
            shuffleBagKeys.clear()
            shufflePlayedKeys.clear()
            shuffleHistoryKeys.clear()
            shuffleQueueSig = sig
        }
        if (curKey.isNotEmpty()) markShufflePlayed(curKey)
    }

    private fun markShufflePlayed(key: String) {
        if (key.isEmpty()) return
        shufflePlayedKeys.add(key)
        shuffleBagKeys.removeAll { it == key }
    }

    private fun ensureShuffleBag(curKey: String) {
        val sig = computeShuffleQueueSig(queue)
        if (sig != shuffleQueueSig) {
            shuffleBagKeys.clear()
            shufflePlayedKeys.clear()
            shuffleHistoryKeys.clear()
            shuffleQueueSig = sig
        }
        if (curKey.isNotEmpty()) shufflePlayedKeys.add(curKey)
        val valid = queue.map { it.key }.toHashSet()
        val kept = shuffleBagKeys.filter { it in valid && it != curKey && it !in shufflePlayedKeys }
        shuffleBagKeys.clear()
        shuffleBagKeys.addAll(kept)
        if (shuffleBagKeys.isNotEmpty()) return
        val unplayed = mutableListOf<String>()
        val seen = HashSet<String>(queue.size * 2)
        for (s in queue) {
            val k = s.key
            if (k == curKey || k in shufflePlayedKeys || !seen.add(k)) continue
            unplayed.add(k)
        }
        val pool = if (unplayed.isNotEmpty()) {
            unplayed
        } else {
            shufflePlayedKeys.clear()
            if (curKey.isNotEmpty()) shufflePlayedKeys.add(curKey)
            val nextRound = mutableListOf<String>()
            val seen2 = HashSet<String>(queue.size * 2)
            for (s in queue) {
                val k = s.key
                if (k == curKey || !seen2.add(k)) continue
                nextRound.add(k)
            }
            nextRound
        }
        for (i in pool.lastIndex downTo 1) {
            val j = (0..i).random()
            val tmp = pool[i]
            pool[i] = pool[j]
            pool[j] = tmp
        }
        shuffleBagKeys.addAll(pool)
    }

    private fun peekShuffleNextSong(curKey: String): Song? {
        if (queue.size <= 1) return null
        ensureShuffleBag(curKey)
        val nextKey = shuffleBagKeys.firstOrNull() ?: return null
        return queue.firstOrNull { it.key == nextKey }
    }

    private fun popShuffleIndex(curKey: String, step: Int): Int {
        if (queue.size <= 1) return 0
        if (step < 0) {
            while (shuffleHistoryKeys.isNotEmpty()) {
                val prevKey = shuffleHistoryKeys.removeLast()
                if (prevKey == curKey) continue
                val prevIdx = queue.indexOfFirst { it.key == prevKey }
                if (prevIdx >= 0) {
                    if (curKey.isNotEmpty()) {
                        shufflePlayedKeys.remove(curKey)
                        shuffleBagKeys.removeAll { it == curKey }
                        shuffleBagKeys.addFirst(curKey)
                    }
                    return prevIdx
                }
            }
        }
        ensureShuffleBag(curKey)
        if (curKey.isNotEmpty()) {
            shuffleHistoryKeys.addLast(curKey)
            while (shuffleHistoryKeys.size > 200) shuffleHistoryKeys.removeFirst()
        }
        val nextKey = shuffleBagKeys.removeFirstOrNull()
        if (nextKey != null) {
            shufflePlayedKeys.add(nextKey)
            val nextIdx = queue.indexOfFirst { it.key == nextKey }
            if (nextIdx >= 0) return nextIdx
        }
        val curIdx = queue.indexOfFirst { it.key == curKey }.coerceAtLeast(0)
        return (curIdx + 1) % queue.size
    }

    private fun resolveUpNextIndex(): Int {
        if (upNextKeys.isEmpty() || queue.isEmpty()) return -1
        val curKey = current?.key
        val cleaned = ArrayDeque<String>()
        var foundIdx = -1
        for (key in upNextKeys) {
            if (key.isEmpty() || key == curKey) continue
            val idx = queue.indexOfFirst { it.key == key }
            if (idx >= 0) {
                if (foundIdx < 0) foundIdx = idx
                cleaned.addLast(key)
            }
        }
        upNextKeys.clear()
        upNextKeys.addAll(cleaned)
        return foundIdx
    }

    /** 将歌曲插播到当前播放曲目之后，并优先于随机队列生效。 */
    fun enqueueNext(song: Song): List<Song> {
        val cur = current ?: return queue
        if (queue.isEmpty() || cur.key == song.key) return queue
        val filtered = queue.filter { it.key != song.key }.toMutableList()
        val curIdx = filtered.indexOfFirst { it.key == cur.key }.let { if (it >= 0) it else currentIndex.coerceIn(0, (filtered.size - 1).coerceAtLeast(0)) }
        filtered.add((curIdx + 1).coerceIn(0, filtered.size), song)
        queue = filtered
        currentIndex = curIdx
        upNextKeys.removeAll { it == song.key }
        upNextKeys.addFirst(song.key)
        nextShuffleSongKey = song.key
        cancelAutoMix()
        onSessionStateRefresh?.invoke()
        return queue
    }

    fun setAudioFx(config: AudioFxConfig) {
        val spatialChanged = audioFxConfig.spatialMode != config.spatialMode
        audioFxConfig = config
        fxProcessor.updateConfig(config)
        secondaryFxProcessor.updateConfig(config)
        main.post {
            val p = player
            if (spatialChanged && p != null) {
                val shouldKeepPlaying = p.playWhenReady || playing
                runCatching {
                    p.setAudioAttributes(musicAudioAttributes(), /* handleAudioFocus = */ !mixWithOthers)
                    if (ppFadeDirection.isEmpty() && !autoMixActive) {
                        p.volume = 1f
                    }
                    if (shouldKeepPlaying && !p.playWhenReady && p.playbackState != Player.STATE_ENDED && p.playbackState != Player.STATE_IDLE) {
                        p.playWhenReady = true
                        p.play()
                    }
                }
            }
            p?.audioSessionId?.takeIf { it > 0 }?.let { primaryFx.attach(it, config) }
            secondaryPlayer?.audioSessionId?.takeIf { it > 0 }?.let { secondaryFx.attach(it, config) }
        }
    }

    fun setMusicMonitorGain(gain: Float) {
        fxProcessor.setMonitorGain(gain)
        secondaryFxProcessor.setMonitorGain(gain)
    }

    fun startSpatialMonitor(context: android.content.Context, listener: (SpatialHardwareStatus) -> Unit) {
        primaryFx.startSpatialMonitor(context, listener)
    }

    fun querySpatialStatus(context: android.content.Context): SpatialHardwareStatus =
        primaryFx.querySpatialStatus(context)

    fun setSpectrumEnabled(enabled: Boolean) = spectrum.setEnabled(enabled)

    @Volatile
    var mixWithOthers: Boolean = false
        private set

    internal fun musicAudioAttributes(): AudioAttributes = AudioAttributes.Builder()
        .setUsage(C.USAGE_MEDIA)
        .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
        .setSpatializationBehavior(
            if (audioFxConfig.spatialMode == "off") C.SPATIALIZATION_BEHAVIOR_NEVER
            else C.SPATIALIZATION_BEHAVIOR_AUTO
        )
        .build()

    fun setMixWithOthers(enabled: Boolean) {
        mixWithOthers = enabled
        main.post {
            player?.setAudioAttributes(musicAudioAttributes(), /* handleAudioFocus = */ !enabled)
        }
    }

    internal fun spectrumFrame(): PcmSpectrum.Frame? =
        player?.takeIf { it.isPlaying }?.let { spectrum.frameAt(it.currentPosition * 1000) }

    var queue: List<Song> = emptyList()
        private set
    var currentIndex: Int = -1
        private set
    var current: Song? = null
        private set
    var mode: String = "列表循环"
        private set
    var playing: Boolean = false
        private set
    var positionMs: Long = 0
        private set

    /** 主线程读取 ExoPlayer 实时播放时刻，避免 200ms–1000ms UI 节流导致 Folia/MineRadio 歌词落后于人声。 */
    fun livePositionMs(): Long {
        if (isResolvingTrack) return positionMs
        val now = System.currentTimeMillis()
        if (seekGuardUntil > 0L && now < seekGuardUntil && seekGuardTarget >= 0L) {
            val raw = if (Looper.myLooper() == Looper.getMainLooper()) (player?.currentPosition ?: positionMs) else positionMs
            return if (kotlin.math.abs(raw - seekGuardTarget) > 2500L) seekGuardTarget else raw.coerceAtLeast(0L)
        }
        val live = if (Looper.myLooper() == Looper.getMainLooper()) player?.currentPosition else null
        return if (live != null && live >= 0L) live else positionMs.coerceAtLeast(0L)
    }
    var durationMs: Long = 0
        private set
    /** 当前实际播放的地址（远程 URL 或 file:// 路径）。 */
    var currentUrl: String = ""
        private set

    /** 解析播放地址；由引擎注入，包含全源并行竞速与跨平台兜底。 */
    var urlResolver: (suspend (Song) -> String)? = null
    /** 带通道锁定的地址解析器（用于播放页切音质时留在当前通道）。 */
    var pinnedUrlResolver: (suspend (Song, String) -> String)? = null
    /** 运行时检测到 30s/60s VIP 试听或时长不符串歌时的无感全源/跨平台重解析器。 */
    var previewFallbackResolver: (suspend (song: Song, attempt: Int, excludeSourceIds: List<String>, excludeUrls: List<String>) -> String)? = null
    var currentResolvedSourceIdProvider: (() -> String)? = null
    var hasOtherSourceChecker: ((excludeSourceIds: List<String>) -> Boolean)? = null
    /** 本地/离线文件路径解析：命中则跳过在线解析。 */
    var localResolver: ((Song) -> String?)? = null
    var onPreviewRecovered: ((String) -> Unit)? = null
    private var previewRetryKey: String = ""
    private var previewRetryCount: Int = 0
    private val previewBadUrls = mutableListOf<String>()
    private val previewBadSourceIds = mutableListOf<String>()
    @Volatile
    private var previewRecovering: Boolean = false
    @Volatile
    private var pendingDurationGatePlay: Boolean = false

    var onSongChanged: ((Song) -> Unit)? = null
    var onSessionStateRefresh: (() -> Unit)? = null
    var onSourceReady: ((Song, String) -> Unit)? = null
    var onState: ((String) -> Unit)? = null
    var onTime: ((Long) -> Unit)? = null
    var onError: ((String) -> Unit)? = null
    var fallbackUrlResolver: (suspend (Song) -> String)? = null

    private var playToken = 0
    private var retriedSongKey = ""
    private var consecutiveAutoSkipCount = 0
    private var consecutiveMismatchSkips = 0
    @Volatile
    private var isResolvingTrack = false

    private fun handleMismatchExhausted(mismatch: String, token: Int) {
        if (token != playToken) return
        pendingDurationGatePlay = false
        player?.playWhenReady = false
        player?.pause()
        val canAutoNext = autoPlay &&
            mode != "单曲循环" &&
            (isRoamActive?.invoke() == true || queue.size > 1) &&
            consecutiveMismatchSkips < 5
        if (canAutoNext) {
            consecutiveMismatchSkips++
            seamlessSwitchPending = true
            onPreviewRecovered?.invoke(
                if (mismatch == "wrong") "当前歌曲音源曲目不符，已自动切换下一首"
                else "当前歌曲暂无完整音源，已自动切换下一首"
            )
            main.postDelayed({
                if (token == playToken) {
                    advance(1, completed = false, fromAutoAdvance = true)
                }
            }, 260L)
            return
        }
        seamlessSwitchPending = false
        playing = false
        emitState("paused")
        onSessionStateRefresh?.invoke()
        onPreviewRecovered?.invoke(
            if (mismatch == "wrong") "检测到音源返回曲目与原曲不符，已拦截，请切换音源或平台"
            else "检测到试听片段且暂无可用完整音源，已停止"
        )
    }

    private fun friendlyError(raw: String?): String {
        val msg = raw?.trim().orEmpty()
        if (msg.isEmpty()) return "当前音源暂不可播放，请切换其他音源或重试"
        val isRawTech = Regex("[A-Za-z_]{4,}|CONTAINER_ERR|Unsupported|HTTP\\s*\\d|ECONN|ETIMEDOUT|IO_ERR|Exception|Source error|ERROR_CODE|MediaCodec|Socket|SSL|TLS|Unable to resolve", RegexOption.IGNORE_CASE).containsMatchIn(msg)
        return if (isRawTech) "当前音源暂不可播放，请切换其他音源或重试" else msg
    }
    private var ticker: Job? = null
    private var resolveJob: Job? = null
    private var autoPlay = true
    private var startPosition = 0L
    private var localPath: String? = null

    val isReady: Boolean get() = player != null
    fun updateArtwork(song: Song) {
        if (current?.key != song.key) return
        current = song
        queue = queue.map { if (it.key == song.key) song else it }
        prefetchArtworkFor(song)
        val active = player
        val item = active?.currentMediaItem
        if (active != null && item != null && item.mediaId == song.key) {
            val metadata = currentSessionMetadata() ?: buildMediaMetadata(song)
            runCatching {
                active.replaceMediaItem(active.currentMediaItemIndex, item.buildUpon().setMediaMetadata(metadata).build())
            }
        }
        onSessionStateRefresh?.invoke()
    }

    /** 原位替换队列中的歌曲（如切换平台或批量补全封面）。 */
    fun replaceQueueSong(index: Int, oldKey: String, newSong: Song) {
        if (current?.key == oldKey) {
            current = newSong
        }
        if (queue.isEmpty()) return
        val mutable = queue.toMutableList()
        if (index in mutable.indices && mutable[index].key == oldKey) {
            mutable[index] = newSong
        } else {
            val found = mutable.indexOfFirst { it.key == oldKey }
            if (found in mutable.indices) mutable[found] = newSong
        }
        queue = mutable
    }

    /** 从播放队列移除歌曲；若删的是当前曲目则无缝切到下一首，删掉最后一首则暂停。 */
    fun removeFromQueue(targetKey: String): List<Song> {
        if (queue.isEmpty()) return queue
        val idx = queue.indexOfFirst { it.key == targetKey }
        if (idx < 0) return queue
        val wasCurrent = current?.key == targetKey
        val nextList = queue.filterIndexed { i, _ -> i != idx }
        queue = nextList
        nextShuffleSongKey = ""
        upNextKeys.removeAll { it == targetKey }
        cancelAutoMix()
        if (nextList.isEmpty()) {
            pause()
            currentIndex = -1
            current = null
            currentUrl = ""
            return nextList
        }
        if (wasCurrent) {
            val nextIdx = idx.coerceAtMost(nextList.lastIndex)
            currentIndex = nextIdx
            internalPlay(nextList[nextIdx], 0L, playing || autoPlay)
        } else {
            val curKey = current?.key
            currentIndex = if (curKey != null) nextList.indexOfFirst { it.key == curKey }.coerceAtLeast(0) else 0
        }
        return nextList
    }

    /** 按用户手动拖动的新顺序重排播放队列，不中断当前播放曲目。 */
    fun reorderQueue(orderedKeys: List<String>): List<Song> {
        if (queue.size <= 1 || orderedKeys.isEmpty()) return queue
        val rank = HashMap<String, Int>(orderedKeys.size)
        orderedKeys.forEachIndexed { idx, key -> if (!rank.containsKey(key)) rank[key] = idx }
        val sorted = queue.sortedBy { rank[it.key] ?: Int.MAX_VALUE }
        queue = sorted
        nextShuffleSongKey = ""
        cancelAutoMix()
        val curKey = current?.key
        if (curKey != null) {
            currentIndex = sorted.indexOfFirst { it.key == curKey }.coerceAtLeast(0)
        }
        return sorted
    }

    fun applyCoverMap(covers: Map<String, String>) {
        if (covers.isEmpty() || queue.isEmpty()) return
        var changed = false
        queue = queue.map { song ->
            val url = covers[song.key]
            if (!url.isNullOrEmpty() && song.coverUrl.isEmpty()) {
                changed = true
                song.copy(coverUrl = url)
            } else song
        }
        val active = current
        if (active != null) {
            val url = covers[active.key]
            if (!url.isNullOrEmpty() && active.coverUrl.isEmpty()) {
                updateArtwork(active.copy(coverUrl = url))
            }
        }
        if (changed) onState?.invoke(if (playing) "playing" else "paused")
    }

    fun onPlayerReady(exoPlayer: ExoPlayer) {
        player = exoPlayer
        exoPlayer.setAudioAttributes(musicAudioAttributes(), /* handleAudioFocus = */ !mixWithOthers)
        exoPlayer.audioSessionId.takeIf { it > 0 }?.let { primaryFx.attach(it, audioFxConfig) }
        exoPlayer.addListener(object : Player.Listener {
            override fun onAudioSessionIdChanged(audioSessionId: Int) {
                if (audioSessionId > 0) primaryFx.attach(audioSessionId, audioFxConfig)
            }
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (isResolvingTrack) return
                when (playbackState) {
                    Player.STATE_READY -> {
                        val activeSong = current
                        val realDur = exoPlayer.duration
                        val mismatch = classifyStreamDurationMismatch(activeSong, realDur)
                        if (activeSong != null && mismatch != "ok") {
                            val activeToken = playToken
                            val started = triggerVipPreviewRecovery(activeSong, 0L, mismatch) {
                                main.post { handleMismatchExhausted(mismatch, activeToken) }
                            }
                            if (started) {
                                // 先保持 previewRecovering = true 再暂停旧试听流，避免系统灵动岛在兜底切源期间瞬退。
                                pendingDurationGatePlay = false
                                exoPlayer.playWhenReady = false
                                exoPlayer.pause()
                            } else {
                                handleMismatchExhausted(mismatch, activeToken)
                            }
                            return
                        }
                        resolvedDuration()
                        if (pendingDurationGatePlay) {
                            if (autoPlay && playPauseFadeEnabled) startFadeIn(exoPlayer, 680L, 0.01f) else exoPlayer.volume = 1f
                            exoPlayer.playWhenReady = autoPlay
                            pendingDurationGatePlay = false
                            onSessionStateRefresh?.invoke()
                        } else if (exoPlayer.playWhenReady && ppFadeDirection.isEmpty() && !autoMixActive && exoPlayer.volume < 0.05f) {
                            runCatching { exoPlayer.volume = 1f }
                        }
                        if (startPosition > 200L) {
                            val safeDur = maxOf(
                                exoPlayer.duration.takeIf { it > 0L } ?: 0L,
                                durationMs,
                                activeSong?.durationMs ?: 0L,
                            )
                            val target = if (safeDur > 500L) {
                                startPosition.coerceAtMost((safeDur - 250L).coerceAtLeast(0L))
                            } else {
                                startPosition
                            }
                            startPosition = 0L
                            if (kotlin.math.abs(exoPlayer.currentPosition - target) > 1200L) {
                                seekGuardTarget = target
                                seekGuardUntil = System.currentTimeMillis() + 3500L
                                exoPlayer.seekTo(target)
                            }
                        } else {
                            startPosition = 0L
                        }
                        val readyPos = exoPlayer.currentPosition
                        val now = System.currentTimeMillis()
                        if (seekGuardUntil > 0L && now < seekGuardUntil && kotlin.math.abs(readyPos - seekGuardTarget) > 2500L) {
                            // 跳转尚未落稳，忽略跳转前旧时间戳，避免进度条来回抖动。
                        } else {
                            if (seekGuardUntil > 0L) {
                                seekGuardUntil = 0L
                                seekGuardTarget = -1L
                            }
                            emitTime(readyPos)
                        }
                    }
                    Player.STATE_ENDED -> {
                        if (willAutoAdvanceOnEnd()) seamlessSwitchPending = true
                        handleCompleted()
                    }
                    Player.STATE_IDLE -> Unit
                }
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (isResolvingTrack) return
                if (isPlaying && ppFadeDirection == "out") return
                if (isPlaying) {
                    seamlessSwitchPending = false
                    consecutiveAutoSkipCount = 0
                    consecutiveMismatchSkips = 0
                    if (ppFadeDirection.isEmpty() && !autoMixActive && exoPlayer.volume < 0.05f) {
                        runCatching { exoPlayer.volume = 1f }
                    }
                }
                playing = isPlaying
                emitState(if (isPlaying) "playing" else "paused")
                if (isPlaying) startTicker() else stopTicker()
                syncBluetoothCarLyric(force = true)
                if (isPlaying || !isSeamlessTransition) {
                    onSessionStateRefresh?.invoke()
                }
            }

            override fun onPlaybackSuppressionReasonChanged(playbackSuppressionReason: Int) {
                if (isResolvingTrack) return
                if (playbackSuppressionReason == Player.PLAYBACK_SUPPRESSION_REASON_TRANSIENT_AUDIO_FOCUS_LOSS) {
                    transientFocusSuppressed = true
                    focusResumeCheckJob?.cancel()
                    focusResumeCheckJob = null
                    if (autoPlay && ppFadeDirection != "out" && queryCallSceneActive()) {
                        callSceneCurrentlyActive = true
                        interruptedByCall = true
                    }
                } else if (playbackSuppressionReason == Player.PLAYBACK_SUPPRESSION_REASON_NONE) {
                    val wasTransient = transientFocusSuppressed
                    transientFocusSuppressed = false
                    if (exoPlayer.playWhenReady) {
                        interruptedByCall = false
                        if (ppFadeDirection.isEmpty() && !autoMixActive) {
                            runCatching { exoPlayer.volume = 1f }
                        }
                        if (wasTransient && autoPlay && ppFadeDirection != "out") {
                            onSessionStateRefresh?.invoke()
                            focusResumeCheckJob?.cancel()
                            focusResumeCheckJob = scope.launch {
                                delay(320L)
                                if (player !== exoPlayer || isResolvingTrack || !autoPlay || ppFadeDirection == "out") return@launch
                                if (exoPlayer.playbackSuppressionReason != Player.PLAYBACK_SUPPRESSION_REASON_NONE) return@launch
                                if (exoPlayer.playWhenReady && exoPlayer.playbackState == Player.STATE_READY) {
                                    if (!exoPlayer.isPlaying || bluetoothAudioConnected) {
                                        runCatching {
                                            exoPlayer.pause()
                                            delay(80L)
                                            if (player === exoPlayer && autoPlay && ppFadeDirection != "out" &&
                                                exoPlayer.playbackSuppressionReason == Player.PLAYBACK_SUPPRESSION_REASON_NONE
                                            ) {
                                                exoPlayer.volume = 1f
                                                exoPlayer.playWhenReady = true
                                                exoPlayer.play()
                                            }
                                        }
                                    } else if (ppFadeDirection.isEmpty() && !autoMixActive) {
                                        runCatching { exoPlayer.volume = 1f }
                                    }
                                    onSessionStateRefresh?.invoke()
                                }
                            }
                        }
                    }
                }
            }

            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                if (isResolvingTrack || playWhenReady) return
                when (reason) {
                    Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_FOCUS_LOSS -> {
                        val inCall = queryCallSceneActive() || callSceneCurrentlyActive
                        if (inCall && autoPlay) {
                            callSceneCurrentlyActive = true
                            interruptedByCall = true
                        } else {
                            interruptedByCall = false
                            autoPlay = false
                        }
                    }
                    Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_BECOMING_NOISY -> {
                        val nearCallHangup = interruptedByCall ||
                            queryCallSceneActive() ||
                            (System.currentTimeMillis() - lastCallSceneExitAt in 0..2800L)
                        if (nearCallHangup) {
                            interruptedByCall = true
                            scheduleCallResume(520L)
                        } else {
                            autoPlay = false
                        }
                    }
                }
            }

            override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
                if (isResolvingTrack) return
                val failedSong = current
                if (failedSong != null && System.currentTimeMillis() - lastInterruptResumeAt < 6500L) {
                    lastInterruptResumeAt = 0L
                    internalPlay(failedSong, positionMs.coerceAtLeast(0L), autoPlay = true)
                    return
                }
                val fallback = fallbackUrlResolver
                if (failedSong != null && localPath == null && fallback != null && retriedSongKey != failedSong.key) {
                    retriedSongKey = failedSong.key
                    isResolvingTrack = true
                    val token = playToken
                    resolveJob?.cancel()
                    resolveJob = scope.launch {
                        try {
                            val nextUrl = withContext(Dispatchers.IO) { fallback(failedSong) }
                            if (token != playToken) return@launch
                            prepareUrl(nextUrl, failedSong, token)
                        } catch (_: Throwable) {
                            if (token != playToken) return@launch
                            isResolvingTrack = false
                            seamlessSwitchPending = false
                            playing = false
                            emitState("paused")
                            onSessionStateRefresh?.invoke()
                        }
                    }
                    return
                }
                seamlessSwitchPending = false
                playing = false
                emitState("paused")
                onSessionStateRefresh?.invoke()
            }
        })
        main.post {
            if (queue.isNotEmpty() && current != null && !isResolvingTrack && currentUrl.isEmpty() && autoPlay) {
                // 进程被系统回收后恢复的单曲仍需重新解析地址（不打断已在解析中的播放请求）。
                if (player?.mediaItemCount == 0) internalPlay(current!!, startPosition, autoPlay)
            }
        }
    }

    fun onPlayerReleased() {
        interruptedByCall = false
        transientFocusSuppressed = false
        lastInterruptResumeAt = 0L
        focusResumeCheckJob?.cancel()
        focusResumeCheckJob = null
        callResumeJob?.cancel()
        callResumeJob = null
        cancelAutoMix()
        cancelFade()
        cancelPlayPauseFade(false)
        seekGuardTarget = -1L
        seekGuardUntil = 0L
        nextShuffleSongKey = ""
        previewRetryKey = ""
        previewRetryCount = 0
        previewBadUrls.clear()
        previewBadSourceIds.clear()
        previewRecovering = false
        pendingDurationGatePlay = false
        primaryFx.release()
        secondaryFx.release()
        secondaryPlayerFactory = null
        spectrum.setEnabled(false)
        playToken++
        resolveJob?.cancel()
        startPosition = (player?.currentPosition ?: positionMs).coerceAtLeast(0)
        positionMs = startPosition
        playing = false
        player = null
        stopTicker()
    }

    fun peekNextSong(): Song? {
        val cur = current ?: return null
        if (queue.size <= 1 || mode == "单曲循环") return null
        val upIdx = resolveUpNextIndex()
        if (upIdx in queue.indices) {
            val cand = queue[upIdx]
            if (cand.key != cur.key) {
                nextShuffleSongKey = cand.key
                return cand
            }
        }
        val idx = queue.indexOfFirst { it.key == cur.key }
        if (idx < 0) return null
        if (mode == "顺序播放" && idx >= queue.lastIndex) return null
        if (mode == "随机播放") {
            val picked = peekShuffleNextSong(cur.key)
            nextShuffleSongKey = picked?.key.orEmpty()
            return picked
        }
        nextShuffleSongKey = ""
        val nextIdx = (idx + 1) % queue.size
        return queue.getOrNull(nextIdx)?.takeIf { it.key != cur.key }
    }

    fun isPreloadedFor(song: Song): Boolean = preloadedReady && preloadedSong?.key == song.key

    fun preloadNext(song: Song, urlOrPath: String, isLocal: Boolean, startMs: Long) {
        main.post {
            disposeSecondary()
            val factory = secondaryPlayerFactory ?: return@post
            val deck = runCatching { factory() }.getOrNull() ?: return@post
            secondaryPlayer = deck
            preloadedSong = song
            val cleanLocal = if (isLocal) urlOrPath.removePrefix("file://") else urlOrPath
            preloadedUrl = if (isLocal) "file://$cleanLocal" else urlOrPath
            preloadedReady = false
            deck.volume = 0.001f
            deck.audioSessionId.takeIf { it > 0 }?.let { secondaryFx.attach(it, audioFxConfig) }
            deck.addListener(object : Player.Listener {
                override fun onAudioSessionIdChanged(audioSessionId: Int) {
                    if (audioSessionId > 0 && secondaryPlayer === deck) secondaryFx.attach(audioSessionId, audioFxConfig)
                }
                override fun onPlaybackStateChanged(playbackState: Int) {
                    if (secondaryPlayer !== deck) return
                    if (playbackState == Player.STATE_READY) {
                        val deckDur = deck.duration
                        val metaDur = song.durationMs
                        if (!isLocal && metaDur >= 45_000L && deckDur > 3_000L) {
                            val isWrong = kotlin.math.abs(deckDur - metaDur) > 8_000L
                            val isShort = deckDur <= 72_000L && deckDur < (metaDur * 0.58).toLong()
                            if (isWrong || isShort) {
                                disposeSecondary()
                                return
                            }
                        }
                        preloadedReady = true
                    }
                }
                override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
                    if (secondaryPlayer !== deck) return
                    disposeSecondary()
                }
            })
            val uri = if (isLocal) Uri.fromFile(java.io.File(cleanLocal)) else Uri.parse(urlOrPath)
            val safeStart = if (startMs > 200L) {
                val cap = if (song.durationMs > 3000L) song.durationMs - 2000L else startMs
                startMs.coerceIn(0L, cap.coerceAtLeast(0L))
            } else 0L
            val item = MediaItem.Builder().setUri(uri).setMediaId(song.key).build()
            if (safeStart > 200L) deck.setMediaItem(item, safeStart) else deck.setMediaItem(item)
            deck.playWhenReady = false
            deck.prepare()
        }
    }

    fun startAutoMix(
        crossfadeMs: Long,
        strategy: String,
        tempoMatch: Boolean = false,
        rateA: Float = 1f,
        rateB: Float = 1f,
    ) {
        val mainPlayer = player ?: return
        val deck = secondaryPlayer ?: return
        val nextSong = preloadedSong ?: return
        val nextUrl = preloadedUrl
        if (!preloadedReady || autoMixActive) return
        autoMixActive = true
        val dur = crossfadeMs.coerceIn(1800L, 11000L)
        val useTempo = tempoMatch && (rateA != 1f || rateB != 1f)
        val targetRateA = rateA.coerceIn(0.965f, 1.035f)
        val targetRateB = rateB.coerceIn(0.965f, 1.035f)
        mixJob?.cancel()
        mixJob = scope.launch {
            try {
                val basePos = deck.currentPosition.coerceAtLeast(0L)
                // 零突兀弹入：副轨以极低音量起步，完全由包络曲线自然浮现
                deck.volume = 0.004f
                if (useTempo) {
                    runCatching { deck.setPlaybackParameters(androidx.media3.common.PlaybackParameters(targetRateB, 1f)) }
                }
                deck.playWhenReady = true
                deck.play()
                // 等待副轨真正进入播放并推进时间轴（最多 3500ms），避免在线流首包缓冲稍慢时误判取消混音。
                val waitStart = System.currentTimeMillis()
                val waitDeadline = waitStart + 3500L
                var deckAudible = false
                while (autoMixActive && secondaryPlayer === deck && System.currentTimeMillis() < waitDeadline) {
                    val state = deck.playbackState
                    if (state == Player.STATE_ENDED || state == Player.STATE_IDLE) break
                    val waited = System.currentTimeMillis() - waitStart
                    if (deck.isPlaying && (deck.currentPosition >= basePos + 20L || waited >= 350L)) {
                        deckAudible = true
                        break
                    }
                    delay(35)
                }
                if (!autoMixActive || secondaryPlayer !== deck || !deckAudible) {
                    mainPlayer.volume = 1f
                    runCatching { mainPlayer.setPlaybackParameters(androidx.media3.common.PlaybackParameters(1f, 1f)) }
                    disposeSecondary()
                    autoMixActive = false
                    return@launch
                }
                val startedAt = System.currentTimeMillis()
                while (autoMixActive && secondaryPlayer === deck) {
                    val mainEnded = mainPlayer.playbackState == Player.STATE_ENDED || mainPlayer.playbackState == Player.STATE_IDLE
                    val t = if (mainEnded) 1f else ((System.currentTimeMillis() - startedAt).toFloat() / dur.toFloat()).coerceIn(0f, 1f)
                    val gains = AutoMixPlanner.equalPowerGains(t, strategy)
                    mainPlayer.volume = gains.outGain.coerceIn(0f, 1f)
                    deck.volume = gains.inGain.coerceIn(0f, 1f)
                    if (useTempo) {
                        val rA = 1f + (targetRateA - 1f) * (t / 0.65f).coerceIn(0f, 1f)
                        val rB = if (t <= 0.45f) targetRateB else (targetRateB + (1f - targetRateB) * ((t - 0.45f) / 0.55f).coerceIn(0f, 1f))
                        runCatching {
                            mainPlayer.setPlaybackParameters(androidx.media3.common.PlaybackParameters(rA, 1f))
                            deck.setPlaybackParameters(androidx.media3.common.PlaybackParameters(rB, 1f))
                        }
                    }
                    if (t >= 1f) break
                    delay(35)
                }
                if (!autoMixActive || secondaryPlayer !== deck) return@launch
                runCatching { mainPlayer.setPlaybackParameters(androidx.media3.common.PlaybackParameters(1f, 1f)) }
                val resumePos = deck.currentPosition.coerceAtLeast(0L)
                val nextDur = deck.duration.takeIf { it > 0L } ?: nextSong.durationMs
                val idx = queue.indexOfFirst { it.key == nextSong.key }
                if (idx >= 0) currentIndex = idx
                upNextKeys.removeAll { it == nextSong.key }
                markShufflePlayed(nextSong.key)
                current = nextSong
                currentUrl = nextUrl
                nextShuffleSongKey = ""
                previewRetryKey = ""
                previewRetryCount = 0
                previewBadUrls.clear()
                previewBadSourceIds.clear()
                previewRecovering = false
                pendingDurationGatePlay = false
                localPath = if (nextUrl.startsWith("file://")) nextUrl.removePrefix("file://") else null
                prefetchArtworkFor(nextSong)
                val metadata = buildMediaMetadata(nextSong)
                val uri = if (nextUrl.startsWith("file://")) Uri.fromFile(java.io.File(nextUrl.removePrefix("file://"))) else Uri.parse(nextUrl)
                val targetItem = MediaItem.Builder().setUri(uri).setMediaId(nextSong.key).setMediaMetadata(metadata).build()
                mainPlayer.setMediaItem(targetItem, resumePos)
                mainPlayer.volume = 0f
                mainPlayer.playWhenReady = true
                mainPlayer.prepare()
                var waited = 0L
                while (waited < 1800L && mainPlayer.playbackState != Player.STATE_READY) {
                    delay(35)
                    waited += 35L
                }
                val livePos = deck.currentPosition.coerceAtLeast(resumePos)
                if (kotlin.math.abs(livePos - mainPlayer.currentPosition) > 180L) {
                    runCatching { mainPlayer.seekTo(livePos) }
                }
                mainPlayer.volume = 1f
                val committedPos = mainPlayer.currentPosition.takeIf { it > 0L } ?: livePos
                durationMs = maxOf(mainPlayer.duration.takeIf { it > 0L } ?: 0L, nextDur)
                disposeSecondary()
                autoMixActive = false
                emitTime(committedPos)
                onAutoMixCommit?.invoke(nextSong, nextUrl)
                onSessionStateRefresh?.invoke()
            } catch (_: Throwable) {
                if (player === mainPlayer) {
                    runCatching { mainPlayer.volume = 1f }
                    runCatching { mainPlayer.setPlaybackParameters(androidx.media3.common.PlaybackParameters(1f, 1f)) }
                }
                disposeSecondary()
                autoMixActive = false
            }
        }
    }

    /** 仅中止正在进行的过渡混音，保留已预加载的下一首轨道，避免暂停/拖动进度后过渡永久失效。 */
    fun cancelActiveCrossfade() {
        if (!autoMixActive && mixJob == null) return
        mixJob?.cancel()
        mixJob = null
        if (autoMixActive) {
            autoMixActive = false
            main.post {
                player?.volume = 1f
                runCatching { player?.setPlaybackParameters(androidx.media3.common.PlaybackParameters(1f, 1f)) }
                disposeSecondary()
            }
        }
    }

    fun cancelAutoMix() {
        mixJob?.cancel()
        mixJob = null
        if (autoMixActive) {
            autoMixActive = false
            main.post {
                player?.volume = 1f
                runCatching { player?.setPlaybackParameters(androidx.media3.common.PlaybackParameters(1f, 1f)) }
            }
        }
        main.post { disposeSecondary() }
    }

    private fun disposeSecondary() {
        preloadedReady = false
        preloadedSong = null
        preloadedUrl = ""
        secondaryFx.release()
        runCatching { secondaryPlayer?.stop(); secondaryPlayer?.release() }
        secondaryPlayer = null
    }

    private fun cancelFade() {
        fadeJob?.cancel()
        fadeJob = null
    }

    fun fadeOutAndPause(durationMs: Long = 1400L) {
        cancelAutoMix()
        cancelFade()
        val active = player
        if (active == null || !active.isPlaying) { pause(); return }
        fadeJob = scope.launch {
            val dur = durationMs.coerceAtLeast(300L)
            val startAt = System.currentTimeMillis()
            while (true) {
                if (player !== active) return@launch
                val t = ((System.currentTimeMillis() - startAt).toFloat() / dur.toFloat()).coerceIn(0f, 1f)
                runCatching { active.volume = (1f - t).coerceIn(0f, 1f) }
                if (t >= 1f) break
                delay(55)
            }
            if (player === active) {
                pause()
                runCatching { active.volume = 1f }
            }
        }
    }

    fun setMode(value: String) {
        if (value == mode) return
        mode = value
        nextShuffleSongKey = ""
        if (mode == "随机播放") resetShuffleState(current?.key)
    }

    /** 用户从某个列表点歌：整表成为队列，当前项起播。 */
    fun playFromList(songs: List<Song>, index: Int, startMs: Long = 0, autoPlay: Boolean = true, fromAutoAdvance: Boolean = false, preferredBucket: String = "") {
        if (songs.isEmpty()) return
        val safeIndex = index.coerceIn(0, songs.lastIndex)
        val sameQueue = songs.size == queue.size && songs.indices.all { songs[it].key == queue[it].key }
        if (!fromAutoAdvance && !sameQueue) upNextKeys.clear()
        queue = songs.toList()
        currentIndex = safeIndex
        val chosenKey = queue[safeIndex].key
        upNextKeys.removeAll { it == chosenKey }
        syncShuffleForQueue(queue, chosenKey)
        internalPlay(queue[safeIndex], startMs, autoPlay, fromAutoAdvance, preferredBucket)
    }

    fun playSingle(song: Song, startMs: Long = 0, autoPlay: Boolean = true) {
        upNextKeys.clear()
        queue = listOf(song)
        currentIndex = 0
        internalPlay(song, startMs, autoPlay, false)
    }

    private fun internalPlay(song: Song, startMs: Long, autoPlay: Boolean, fromAutoAdvance: Boolean = false, preferredBucket: String = "") {
        ensureServiceStarted()
        if (!fromAutoAdvance) {
            consecutiveAutoSkipCount = 0
            consecutiveMismatchSkips = 0
        }
        interruptedByCall = false
        transientFocusSuppressed = false
        lastInterruptResumeAt = 0L
        focusResumeCheckJob?.cancel()
        focusResumeCheckJob = null
        callResumeJob?.cancel()
        callResumeJob = null
        cancelAutoMix()
        cancelFade()
        cancelPlayPauseFade(false)
        seekGuardTarget = -1L
        seekGuardUntil = 0L
        nextShuffleSongKey = ""
        upNextKeys.removeAll { it == song.key }
        previewRetryKey = ""
        previewRetryCount = 0
        previewBadUrls.clear()
        previewBadSourceIds.clear()
        previewRecovering = false
        pendingDurationGatePlay = false
        carLyricActiveOverride = false
        currentCarLyricText = ""
        lastCarLyricKey = ""
        lastCarLyricText = ""
        player?.volume = 1f
        val token = ++playToken
        resolveJob?.cancel()
        stopTicker()
        isResolvingTrack = true
        seamlessSwitchPending = false
        if (retriedSongKey != song.key) retriedSongKey = ""
        this.autoPlay = autoPlay
        startPosition = startMs.coerceAtLeast(0)
        if (startPosition > 200L) {
            seekGuardTarget = startPosition
            seekGuardUntil = System.currentTimeMillis() + 9500L
        }
        current = song
        // 切歌先暂停旧音频但保留 MediaItem，避免清空媒体队列导致系统控制中心与厂商灵动岛闪退断连。
        currentUrl = ""
        playing = false
        positionMs = startPosition
        durationMs = song.durationMs
        runCatching {
            player?.playWhenReady = false
            player?.pause()
        }
        prefetchArtworkFor(song)
        onSongChanged?.invoke(song)
        emitTime(positionMs)
        onSessionStateRefresh?.invoke()
        val local = if (preferredBucket.isNotEmpty() && song.source != "local") null else localResolver?.invoke(song)
        if (!local.isNullOrEmpty()) {
            localPath = local
            prepareLocal(local, song, token)
            return
        }
        localPath = null
        val pinned = pinnedUrlResolver
        val resolver = urlResolver
        if (pinned == null && resolver == null) {
            isResolvingTrack = false
            onError?.invoke("当前音源服务未就绪")
            onSessionStateRefresh?.invoke()
            return
        }
        resolveJob = scope.launch {
            try {
                val url = try {
                    withContext(Dispatchers.IO) {
                        if (preferredBucket.isNotEmpty() && pinned != null) pinned(song, preferredBucket)
                        else resolver?.invoke(song) ?: pinned!!.invoke(song, preferredBucket)
                    }
                } catch (firstError: Throwable) {
                    if (token != playToken) return@launch
                    if (!fromAutoAdvance) {
                        delay(450L)
                        if (token != playToken) return@launch
                        withContext(Dispatchers.IO) {
                            if (preferredBucket.isNotEmpty() && pinned != null) pinned(song, preferredBucket)
                            else fallbackUrlResolver?.invoke(song) ?: resolver?.invoke(song) ?: pinned!!.invoke(song, preferredBucket)
                        }
                    } else {
                        throw firstError
                    }
                }
                if (token != playToken) return@launch
                prepareUrl(url, song, token)
            } catch (error: Throwable) {
                if (token != playToken) return@launch
                val willAutoSkip = fromAutoAdvance && autoPlay && queue.size > 1 && consecutiveAutoSkipCount < 2
                if (willAutoSkip) {
                    seamlessSwitchPending = true
                }
                isResolvingTrack = false
                currentUrl = ""
                runCatching {
                    player?.playWhenReady = false
                    player?.pause()
                }
                playing = false
                emitState("paused")
                onError?.invoke(friendlyError(error.message))
                if (!willAutoSkip) {
                    seamlessSwitchPending = false
                    onSessionStateRefresh?.invoke()
                } else {
                    consecutiveAutoSkipCount++
                    main.postDelayed({ if (token == playToken) advance(1, completed = false, fromAutoAdvance = true) }, 220L)
                }
            }
        }
    }

    private fun prepareUrl(url: String, song: Song, token: Int, attempt: Int = 0) {
        if (token != playToken) return
        val exoPlayer = player
        if (exoPlayer == null) {
            // 服务刚被拉起时播放器可能还没创建，短等而不是直接失败。
            if (attempt < 30) {
                main.postDelayed({ prepareUrl(url, song, token, attempt + 1) }, 100)
            } else {
                isResolvingTrack = false
                seamlessSwitchPending = false
                onError?.invoke("播放器服务未就绪，请重试")
                onSessionStateRefresh?.invoke()
            }
            return
        }
        val activeSong = current ?: song
        currentUrl = url
        prefetchArtworkFor(activeSong)
        val metadata = buildMediaMetadata(activeSong)
        val item = MediaItem.Builder()
            .setUri(url)
            .setMediaId(activeSong.key)
            .setMediaMetadata(metadata)
            .build()
        // 必须先置 pendingDurationGatePlay 再清 isResolvingTrack，防止 setMediaItem/prepare 间隙漏出 PAUSED 导致灵动岛闪退；
        // 且必须在回调 onSourceReady 之前清 isResolvingTrack，避免 UI 同步读到旧的解析态而卡在「正在准备…」。
        pendingDurationGatePlay = autoPlay
        exoPlayer.playWhenReady = false
        isResolvingTrack = false
        onSourceReady?.invoke(activeSong, currentUrl)
        if (startPosition > 200L) exoPlayer.setMediaItem(item, startPosition) else exoPlayer.setMediaItem(item)
        exoPlayer.prepare()
        onSessionStateRefresh?.invoke()
    }

    private fun prepareLocal(path: String, song: Song, token: Int, attempt: Int = 0) {
        if (token != playToken) return
        val exoPlayer = player
        if (exoPlayer == null) {
            if (attempt < 30) {
                main.postDelayed({ prepareLocal(path, song, token, attempt + 1) }, 100)
            } else {
                isResolvingTrack = false
                seamlessSwitchPending = false
                onError?.invoke("播放器服务未就绪，请重试")
                onSessionStateRefresh?.invoke()
            }
            return
        }
        val activeSong = current ?: song
        currentUrl = "file://$path"
        prefetchArtworkFor(activeSong)
        val metadata = buildMediaMetadata(activeSong)
        val item = MediaItem.Builder()
            .setUri(Uri.fromFile(java.io.File(path)))
            .setMediaId(activeSong.key)
            .setMediaMetadata(metadata)
            .build()
        pendingDurationGatePlay = autoPlay
        exoPlayer.playWhenReady = false
        isResolvingTrack = false
        onSourceReady?.invoke(activeSong, currentUrl)
        if (startPosition > 200L) exoPlayer.setMediaItem(item, startPosition) else exoPlayer.setMediaItem(item)
        exoPlayer.prepare()
        onSessionStateRefresh?.invoke()
    }

    fun pause(fromSession: Boolean = false) {
        seamlessSwitchPending = false
        pendingDurationGatePlay = false
        previewRecovering = false
        isResolvingTrack = false
        transientFocusSuppressed = false
        focusResumeCheckJob?.cancel()
        focusResumeCheckJob = null
        cancelActiveCrossfade()
        cancelFade()
        // 仅在系统明确处于来电/通话音频模式时将车机/系统暂停识别为通话中断，避免车机导航/HFP 提示音误触发自动续播。
        val callPauseFromHeadunit = fromSession && isTelephonyAudioMode() && (playing || autoPlay)
        if (callPauseFromHeadunit) {
            callSceneCurrentlyActive = true
            interruptedByCall = true
        } else {
            interruptedByCall = false
            callResumeJob?.cancel()
            callResumeJob = null
            autoPlay = false
        }
        val active = player
        if (fromSession) {
            // 车机/蓝牙/系统播控/灵动岛暂停必须立即生效并中止加载中状态，
            // 让 MediaSession/AVRCP 零延迟切入 STATE_PAUSED，按钮立刻切换回「播放」。
            lastRemotePauseAt = android.os.SystemClock.elapsedRealtime()
            if (isResolvingTrack) {
                playToken++
                resolveJob?.cancel()
                resolveJob = null
                isResolvingTrack = false
            }
            stopTicker()
            cancelPlayPauseFade(false)
            runCatching {
                active?.volume = 1f
                active?.playWhenReady = false
                active?.pause()
            }
            playing = false
            emitState("paused")
            syncBluetoothCarLyric(force = true)
            onSessionStateRefresh?.invoke()
            return
        }
        if (playPauseFadeEnabled && active != null && active.isPlaying) {
            val startVol = if (ppFadeDirection.isNotEmpty()) ppFadeVolume.coerceIn(0.02f, 1f) else 1f
            stopTicker()
            cancelPlayPauseFade(false)
            ppFadeDirection = "out"
            ppFadeVolume = startVol
            playing = false
            emitState("paused")
            onFadeOutChanged?.invoke(true)
            onSessionStateRefresh?.invoke()
            ppFadeJob = scope.launch {
                val dur = 620L
                val startAt = System.currentTimeMillis()
                while (true) {
                    if (player !== active || ppFadeDirection != "out") return@launch
                    val t = ((System.currentTimeMillis() - startAt).toFloat() / dur.toFloat()).coerceIn(0f, 1f)
                    val nextVol = (startVol * Math.pow(kotlin.math.cos(t * Math.PI * 0.5), 1.8).toFloat()).coerceIn(0f, 1f)
                    ppFadeVolume = nextVol
                    runCatching { active.volume = nextVol }
                    if (t >= 1f) break
                    delay(16)
                }
                if (player === active && ppFadeDirection == "out") {
                    ppFadeDirection = ""
                    runCatching {
                        active.playWhenReady = false
                        active.pause()
                        active.volume = 1f
                    }
                    ppFadeVolume = 1f
                    emitTime(runCatching { active.currentPosition }.getOrDefault(positionMs).coerceAtLeast(0L))
                    syncBluetoothCarLyric(force = true)
                    onFadeOutChanged?.invoke(false)
                    onSessionStateRefresh?.invoke()
                }
            }
            return
        }
        stopTicker()
        cancelPlayPauseFade(true)
        runCatching {
            active?.volume = 1f
            active?.playWhenReady = false
            active?.pause()
        }
        playing = false
        emitState("paused")
        syncBluetoothCarLyric(force = true)
        onSessionStateRefresh?.invoke()
    }

    fun resume(fromSession: Boolean = false): Boolean {
        if (fromSession && bluetoothAudioConnected) {
            val sincePause = android.os.SystemClock.elapsedRealtime() - lastRemotePauseAt
            if (sincePause in 0L..320L) return false
        }
        cancelFade()
        val exoPlayer = player
        if (current == null && queue.isNotEmpty()) {
            current = queue[currentIndex.coerceIn(0, queue.lastIndex)]
        }
        val activeSong = current
        if (activeSong == null) {
            if (fromSession) onRemotePlayRequest?.invoke()
            return false
        }
        if (isResolvingTrack) {
            autoPlay = true
            pendingDurationGatePlay = true
            onSessionStateRefresh?.invoke()
            return true
        }
        if (exoPlayer == null) {
            ensureServiceStarted()
            internalPlay(activeSong, positionMs.coerceAtLeast(0L), autoPlay = true)
            return true
        }
        val needsPrepare = currentUrl.isEmpty() ||
            exoPlayer.mediaItemCount == 0 ||
            exoPlayer.playbackState == Player.STATE_IDLE ||
            exoPlayer.playerError != null
        if (needsPrepare) {
            val dur = maxOf(durationMs, activeSong.durationMs)
            val resumePos = if (dur > 5000L && positionMs >= dur - 2500L) 0L else positionMs.coerceAtLeast(0L)
            internalPlay(activeSong, resumePos, autoPlay = true)
            return true
        }
        autoPlay = true
        if (ppFadeDirection == "out" && exoPlayer.isPlaying) {
            val from = ppFadeVolume.coerceIn(0.02f, 1f)
            playing = true
            emitState("playing")
            startTicker()
            if (playPauseFadeEnabled && !fromSession) startFadeIn(exoPlayer, 540L, from) else cancelPlayPauseFade(true)
            onSessionStateRefresh?.invoke()
            return true
        }
        if (exoPlayer.playbackState == Player.STATE_ENDED) {
            runCatching { exoPlayer.seekTo(0L) }
        }
        if (playPauseFadeEnabled && !fromSession) {
            startFadeIn(exoPlayer, 680L, 0.01f)
        } else {
            cancelPlayPauseFade(false)
            runCatching { exoPlayer.volume = 1f }
        }
        runCatching {
            exoPlayer.playWhenReady = true
            exoPlayer.play()
        }
        onSessionStateRefresh?.invoke()
        return true
    }

    fun seek(timeMs: Long) {
        cancelActiveCrossfade()
        val exoPlayer = player ?: return
        val target = timeMs.coerceIn(0, durationMs.coerceAtLeast(0))
        seekGuardTarget = target
        seekGuardUntil = System.currentTimeMillis() + 1000L
        spectrum.reset()
        exoPlayer.seekTo(target)
        emitTime(target)
        onSessionStateRefresh?.invoke()
    }

    /** 与鸿蒙 advance 同规则：顺序播放到末尾停止，单曲循环原地重播，随机复用已预选的下一首以与过渡对齐。 */
    fun advance(step: Int, completed: Boolean = false, fromAutoAdvance: Boolean = false) {
        if (!completed && !fromAutoAdvance) {
            val now = android.os.SystemClock.elapsedRealtime()
            if (now - lastManualAdvanceAt < 180L) return
            lastManualAdvanceAt = now
        }
        val roamHook = onRoamAdvance
        if (roamHook != null) {
            val wasEngaged = playing || autoPlay || completed
            if (wasEngaged) seamlessSwitchPending = true
            if (roamHook.invoke(step, completed)) return
            seamlessSwitchPending = false
        }
        if (queue.isEmpty() || current == null) {
            clearSeamlessSwitch()
            return
        }
        val index = queue.indexOfFirst { it.key == current?.key }.coerceAtLeast(0)
        if (completed && mode == "顺序播放" && index >= queue.lastIndex) {
            seamlessSwitchPending = false
            playing = false
            emitState("paused")
            onSessionStateRefresh?.invoke()
            return
        }
        if (completed && mode == "单曲循环") {
            autoPlay = true
            seamlessSwitchPending = true
            player?.seekTo(0)
            player?.play()
            return
        }
        var next = ((index + step) % queue.size + queue.size) % queue.size
        val upIdx = if (step > 0) resolveUpNextIndex() else -1
        if (upIdx in queue.indices) {
            next = upIdx
            val chosenKey = queue[next].key
            upNextKeys.removeAll { it == chosenKey }
        } else if (mode == "随机播放" && queue.size > 1) {
            next = popShuffleIndex(current?.key.orEmpty(), step)
        }
        nextShuffleSongKey = ""
        currentIndex = next
        internalPlay(queue[next], 0, true, completed || fromAutoAdvance)
    }

    private fun expectedTrackDurationMs(song: Song?): Long {
        val metaDur = song?.durationMs ?: 0L
        if (metaDur >= 45_000L) return metaDur
        val lastLyricMs = lyricLines.lastOrNull()?.timeMs ?: 0L
        val lyricFloor = if (lastLyricMs > 0L) lastLyricMs + 8_000L else 0L
        return maxOf(metaDur, lyricFloor)
    }

    private fun classifyStreamDurationMismatch(song: Song?, realDur: Long): String {
        if (song == null || song.source == "local" || !localPath.isNullOrEmpty()) return "ok"
        if (realDur <= 3_000L) return "ok"
        val expectedDur = expectedTrackDurationMs(song)
        if (expectedDur >= 45_000L && realDur <= 72_000L && realDur < (expectedDur * 0.58).toLong()) {
            return "preview"
        }
        val metaDur = song.durationMs
        if (metaDur >= 45_000L && kotlin.math.abs(realDur - metaDur) > 15_000L) {
            return "wrong"
        }
        return "ok"
    }

    private fun triggerVipPreviewRecovery(
        song: Song,
        resumeAtMs: Long,
        reason: String = "preview",
        onExhausted: (() -> Unit)?,
    ): Boolean {
        val fallback = previewFallbackResolver ?: return false
        if (previewRecovering || previewRetryCount >= 3 || song.source == "local" || !localPath.isNullOrEmpty()) return false
        previewRecovering = true
        previewRetryKey = song.key
        if (currentUrl.isNotEmpty() && currentUrl !in previewBadUrls) previewBadUrls.add(currentUrl)
        val badSrc = currentResolvedSourceIdProvider?.invoke().orEmpty()
        if (badSrc.isNotEmpty() && badSrc !in previewBadSourceIds) previewBadSourceIds.add(badSrc)
        val token = playToken
        val safeResume = if (reason == "wrong") 0L else resumeAtMs.coerceAtLeast(0L)
        if (previewRetryCount == 0) {
            onPreviewRecovered?.invoke(
                if (reason == "wrong") "检测到曲目不符，正在自动切换匹配音源…"
                else "检测到试听片段，正在自动切换完整音源…"
            )
        }
        scope.launch {
            while (previewRetryCount < 3) {
                if (token != playToken) return@launch
                val attempt = previewRetryCount++
                val badSourcesSnapshot = previewBadSourceIds.toList()
                if (attempt == 0 && hasOtherSourceChecker?.invoke(badSourcesSnapshot) == false) continue
                val excluded = previewBadUrls.toList()
                val altUrl = runCatching {
                    withContext(Dispatchers.IO) { fallback(song, attempt, badSourcesSnapshot, excluded) }
                }.getOrNull()
                if (token != playToken) return@launch
                val exoPlayer = player
                if (exoPlayer != null && !altUrl.isNullOrEmpty() && altUrl !in previewBadUrls) {
                    currentUrl = altUrl
                    pendingDurationGatePlay = true
                    exoPlayer.playWhenReady = false
                    previewRecovering = false
                    onSourceReady?.invoke(song, altUrl)
                    val item = MediaItem.Builder()
                        .setMediaId(song.key)
                        .setUri(altUrl)
                        .setMediaMetadata(buildMediaMetadata(song))
                        .build()
                    if (safeResume > 1000L) {
                        exoPlayer.setMediaItem(item, safeResume)
                    } else {
                        exoPlayer.setMediaItem(item)
                    }
                    exoPlayer.prepare()
                    return@launch
                }
            }
            if (token != playToken) return@launch
            previewRecovering = false
            onExhausted?.invoke()
        }
        return true
    }

    private fun handleCompleted() {
        if (autoMixActive || previewRecovering) return
        val activeSong = current
        val expectedDur = expectedTrackDurationMs(activeSong)
        val endedPos = maxOf(positionMs, player?.currentPosition ?: 0L)
        if (
            activeSong != null &&
            activeSong.source != "local" &&
            localPath.isNullOrEmpty() &&
            expectedDur >= 75_000L &&
            endedPos >= 2_500L &&
            endedPos < (expectedDur * 0.72).toLong() &&
            (expectedDur - endedPos) >= 22_000L &&
            previewRetryCount < 3
        ) {
            val started = triggerVipPreviewRecovery(activeSong, (endedPos - 1200L).coerceAtLeast(0L), "preview") {
                emitState("completed")
                if (onBeforeCompleted?.invoke() == true) {
                    pause()
                } else {
                    advance(1, true)
                }
            }
            if (started) return
        }
        emitState("completed")
        if (onBeforeCompleted?.invoke() == true) {
            pause()
            return
        }
        advance(1, true)
    }

    /** 顺序键：与鸿蒙 mode 字段一致，供设置页与播控按钮共用。 */
    val modeValues = listOf("列表循环", "单曲循环", "随机播放", "顺序播放")

    fun cycleMode() {
        mode = modeValues[(modeValues.indexOf(mode) + 1) % modeValues.size]
        if (mode == "随机播放") resetShuffleState(current?.key)
    }

    /** 播放器报告的时长偶尔小于歌曲元数据（分片流 / 试听片段），取较大值保证进度条可读可拖。 */
    private fun resolvedDuration(): Long {
        val prev = durationMs
        val playerDuration = player?.duration ?: 0L
        val known = current?.durationMs ?: 0L
        val resolved = when {
            playerDuration > 0 && known > 0 -> maxOf(playerDuration, known)
            playerDuration > 0 -> playerDuration
            else -> known.coerceAtLeast(0)
        }
        durationMs = resolved
        if (resolved > 0L && (prev <= 0L || kotlin.math.abs(resolved - prev) > 500L)) {
            onSessionStateRefresh?.invoke()
        }
        return resolved
    }

    @Volatile
    var foregroundActive: Boolean = true

    private fun startTicker() {
        if (ticker?.isActive == true) return
        ticker = scope.launch {
            while (true) {
                delay(if (foregroundActive) 200L else 850L)
                if (isResolvingTrack) continue
                val exoPlayer = player ?: break
                if (!exoPlayer.isPlaying || !playing || ppFadeDirection == "out") continue
                val pos = exoPlayer.currentPosition
                val now = System.currentTimeMillis()
                if (seekGuardUntil > 0L) {
                    if (now < seekGuardUntil && kotlin.math.abs(pos - seekGuardTarget) > 2500L) {
                        resolvedDuration()
                        continue
                    }
                    seekGuardUntil = 0L
                    seekGuardTarget = -1L
                }
                emitTime(pos)
                resolvedDuration()
            }
        }
    }

    private fun stopTicker() {
        ticker?.cancel()
        ticker = null
    }

    private fun emitTime(value: Long) {
        positionMs = value
        onTime?.invoke(value)
        DesktopLyricsOverlay.updatePlayback(current, playing, value)
        syncBluetoothCarLyric(force = false)
    }

    private fun emitState(state: String) {
        onState?.invoke(state)
        DesktopLyricsOverlay.updatePlayback(current, state == "playing", livePositionMs())
    }

    internal fun buildSessionConnectionResult(
        session: MediaSession,
        base: MediaSession.ConnectionResult,
    ): MediaSession.ConnectionResult {
        // 单曲 MediaItem 没有“下一首”，但应用自己维护队列：显式放开上一首/下一首/播放暂停/准备/拖动与时间线命令，同时保留 MediaLibrarySession 的浏览命令。
        val commands = base.availablePlayerCommands.buildUpon()
            .add(Player.COMMAND_PLAY_PAUSE)
            .add(Player.COMMAND_PREPARE)
            .add(Player.COMMAND_STOP)
            .add(Player.COMMAND_SEEK_TO_NEXT)
            .add(Player.COMMAND_SEEK_TO_PREVIOUS)
            .add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
            .add(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
            .add(Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM)
            .add(Player.COMMAND_GET_CURRENT_MEDIA_ITEM)
            .add(Player.COMMAND_GET_TIMELINE)
            .add(Player.COMMAND_GET_METADATA)
            .add(Player.COMMAND_GET_MEDIA_ITEMS_METADATA)
            .build()
        return MediaSession.ConnectionResult.AcceptedResultBuilder(session)
            .setAvailableSessionCommands(base.availableSessionCommands)
            .setAvailablePlayerCommands(commands)
            .build()
    }

    val sessionCallback = object : MediaSession.Callback {
        override fun onConnect(
            session: MediaSession,
            controller: MediaSession.ControllerInfo,
        ): MediaSession.ConnectionResult = buildSessionConnectionResult(session, super.onConnect(session, controller))

        override fun onMediaButtonEvent(
            session: MediaSession,
            controllerInfo: MediaSession.ControllerInfo,
            intent: android.content.Intent,
        ): Boolean {
            val event = if (android.os.Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(android.content.Intent.EXTRA_KEY_EVENT, android.view.KeyEvent::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(android.content.Intent.EXTRA_KEY_EVENT)
            }
            if (event != null) {
                fun runNowOrMain(block: () -> Unit) {
                    if (Looper.myLooper() == Looper.getMainLooper()) block() else main.post(block)
                }
                when (event.keyCode) {
                    android.view.KeyEvent.KEYCODE_MEDIA_NEXT -> {
                        if (event.action == android.view.KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                            runNowOrMain { advance(1) }
                        }
                        return true
                    }
                    android.view.KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                        if (event.action == android.view.KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                            runNowOrMain { advance(-1) }
                        }
                        return true
                    }
                    android.view.KeyEvent.KEYCODE_MEDIA_PLAY -> {
                        if (event.action == android.view.KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                            runNowOrMain { resume(fromSession = true) }
                        }
                        return true
                    }
                    android.view.KeyEvent.KEYCODE_MEDIA_PAUSE -> {
                        if (event.action == android.view.KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                            runNowOrMain { pause(fromSession = true) }
                        }
                        return true
                    }
                    android.view.KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
                    android.view.KeyEvent.KEYCODE_HEADSETHOOK -> {
                        if (event.action == android.view.KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                            runNowOrMain {
                                val now = android.os.SystemClock.elapsedRealtime()
                                if (now - lastRemotePlayPauseToggleAt < 380L) return@runNowOrMain
                                lastRemotePlayPauseToggleAt = now
                                val isActive = playing || ppFadeDirection == "out" || (player?.isPlaying == true)
                                if (isActive) pause(fromSession = true) else resume(fromSession = true)
                            }
                        }
                        return true
                    }
                }
            }
            return super.onMediaButtonEvent(session, controllerInfo, intent)
        }
    }

    /** 系统播控的进度条拖动。 */
    fun onSessionSeek(timeMs: Long) = seek(timeMs)

    /** 歌词同步：供舞台/详情页、手机桌面歌词及 Android 蓝牙车载歌词（AVRCP MediaMetadata）实时推送使用。 */
    fun setLyrics(lines: List<LyricLine>, offset: Long) {
        lyricLines = lines
        lyricOffset = offset
        lastCarLyricText = ""
        DesktopLyricsOverlay.updateLyrics(lines, rawTranslationLines, rawRomajiLines, offset)
        main.post { syncBluetoothCarLyric(force = true) }
    }

    fun setTranslationLines(lines: List<LyricLine>) {
        translationLines = lines
    }

    fun setAuxLyrics(translations: List<LyricLine>, romajis: List<LyricLine>) {
        rawTranslationLines = translations
        rawRomajiLines = romajis
        DesktopLyricsOverlay.updateAuxLyrics(translations, romajis)
    }

    var lyricLines: List<LyricLine> = emptyList()
        private set
    var translationLines: List<LyricLine> = emptyList()
        private set
    var rawTranslationLines: List<LyricLine> = emptyList()
        private set
    var rawRomajiLines: List<LyricLine> = emptyList()
        private set
    var lyricOffset: Long = 0
        private set

    fun setLyricOffset(offset: Long) {
        lyricOffset = offset
        DesktopLyricsOverlay.updateOffset(offset)
        main.post { syncBluetoothCarLyric(force = true) }
    }

    private fun applySessionMetadata(song: Song, title: String, artist: String, album: String) {
        val active = player
        val item = active?.currentMediaItem
        val updatedMeta = buildMediaMetadata(song, title, artist, album)
        if (active != null && item != null && item.mediaId == song.key) {
            val curMeta = item.mediaMetadata
            if (curMeta.title?.toString() != title ||
                curMeta.artist?.toString() != artist ||
                curMeta.albumTitle?.toString() != album
            ) {
                runCatching {
                    active.replaceMediaItem(
                        active.currentMediaItemIndex,
                        item.buildUpon().setMediaMetadata(updatedMeta).build(),
                    )
                }
            }
        }
        onSessionStateRefresh?.invoke()
    }

    private fun syncBluetoothCarLyric(force: Boolean) {
        if (ppFadeDirection == "out") return
        val song = current ?: return
        val shouldPush = bluetoothCarLyricsEnabled && bluetoothAudioConnected && playing && lyricLines.isNotEmpty()
        if (!shouldPush) {
            if (carLyricActiveOverride) {
                carLyricActiveOverride = false
                currentCarLyricText = ""
                lastCarLyricText = ""
                applySessionMetadata(song, song.name.ifBlank { "LxMine" }, song.singer, song.albumName)
            }
            return
        }
        val line = BluetoothCarLyrics.activeLyricLine(lyricLines, positionMs, lyricOffset)
        if (line.isEmpty()) {
            if (carLyricActiveOverride) {
                carLyricActiveOverride = false
                currentCarLyricText = ""
                lastCarLyricText = ""
                applySessionMetadata(song, song.name.ifBlank { "LxMine" }, song.singer, song.albumName)
            }
            return
        }
        val now = System.currentTimeMillis()
        val sameSongAndLine = lastCarLyricKey == song.key && lastCarLyricText == line
        if (!force && (sameSongAndLine || now - lastCarLyricSentAt < 320L)) return
        lastCarLyricKey = song.key
        lastCarLyricText = line
        lastCarLyricSentAt = now
        currentCarLyricText = line
        carLyricActiveOverride = true
        val fields = BluetoothCarLyrics.formatMetadata(song, line, bluetoothCarLyricsMode)
        applySessionMetadata(song, fields.title, fields.artist, fields.album)
    }

    val hasPrevious: Boolean get() = queue.size > 1 || positionMs > 3000
    val hasNext: Boolean get() = queue.size > 1
}
