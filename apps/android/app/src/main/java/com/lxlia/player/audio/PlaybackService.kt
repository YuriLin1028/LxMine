@file:androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)

package com.lxlia.player.audio

import android.app.PendingIntent
import android.content.Intent
import android.os.Handler
import android.os.Looper
import androidx.media3.common.C
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.CacheBitmapLoader
import androidx.media3.session.LibraryResult
import androidx.media3.session.MediaLibraryService
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.google.common.collect.ImmutableList
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.lxlia.player.MainActivity

/**
 * 后台播控：ExoPlayer + 标准 Media3 MediaLibraryService。
 * - 升级为 MediaLibraryService 以完整响应 android.media.browse.MediaBrowserService 协议（系统媒体续播、车机与厂商灵动岛/实况窗识别音乐应用的关键依据）；
 * - 使用 LxMineMediaNotificationProvider（静音 IMPORTANCE_DEFAULT、CATEGORY_TRANSPORT、VISIBILITY_PUBLIC、播放中常驻 FLAG_ONGOING_EVENT）；
 * - 刷新状态时严格根据 isPlaybackOngoing() 决定前台状态，杜绝封面/歌词刷新时误传 false 触发 stopForeground 导致系统播控与灵动岛掉线。
 */
class PlaybackService : MediaLibraryService() {
    private var player: ExoPlayer? = null
    private var session: MediaLibrarySession? = null
    private var sessionActivityIntent: PendingIntent? = null

    override fun onCreate() {
        super.onCreate()
        val audioAttributes = PlaybackController.musicAudioAttributes()
        val baseHttpFactory = androidx.media3.datasource.DefaultHttpDataSource.Factory()
            .setUserAgent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36")
            .setAllowCrossProtocolRedirects(true)
        val httpFactory = androidx.media3.datasource.DataSource.Factory {
            val delegate = baseHttpFactory.createDataSource()
            object : androidx.media3.datasource.DataSource {
                override fun addTransferListener(transferListener: androidx.media3.datasource.TransferListener) {
                    delegate.addTransferListener(transferListener)
                }
                override fun open(dataSpec: androidx.media3.datasource.DataSpec): Long {
                    val host = dataSpec.uri.host?.lowercase().orEmpty()
                    val extra = LinkedHashMap<String, String>(dataSpec.httpRequestHeaders)
                    when {
                        "163.com" in host || "126.net" in host -> extra.putIfAbsent("Referer", "https://music.163.com/")
                        "qq.com" in host || "qqmusic" in host -> extra.putIfAbsent("Referer", "https://y.qq.com/")
                        "kugou.com" in host -> extra.putIfAbsent("Referer", "https://www.kugou.com/")
                        "kuwo.cn" in host || "kwcdn" in host -> extra.putIfAbsent("Referer", "https://www.kuwo.cn/")
                        "migu.cn" in host -> extra.putIfAbsent("Referer", "https://music.migu.cn/")
                        "dbankcdn" in host || "tingmall" in host -> {
                            extra["User-Agent"] = "model=HBN-AL00,brand=HUAWEI,rom=0,emui=0,os=12,apilevel=31,manufacturer=HUAWEI,useBrandCust=false,harmonyApiLevel=0,huaweiOsBrand="
                        }
                    }
                    val patched = if (extra.isNotEmpty()) dataSpec.withAdditionalHeaders(extra) else dataSpec
                    return delegate.open(patched)
                }
                override fun read(buffer: ByteArray, offset: Int, length: Int): Int = delegate.read(buffer, offset, length)
                override fun getUri(): android.net.Uri? = delegate.uri
                override fun getResponseHeaders(): Map<String, List<String>> = delegate.responseHeaders
                override fun close() = delegate.close()
            }
        }
        val dataSourceFactory = androidx.media3.datasource.DefaultDataSource.Factory(this, httpFactory)
        val renderers = object : androidx.media3.exoplayer.DefaultRenderersFactory(this) {
            override fun buildAudioSink(
                context: android.content.Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean,
            ): androidx.media3.exoplayer.audio.AudioSink {
                val sink = androidx.media3.exoplayer.audio.DefaultAudioSink.Builder(context)
                    .setAudioProcessors(arrayOf(PlaybackController.fxProcessor))
                    .setEnableFloatOutput(false)
                    .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
                    .build()
                return SpectrumAudioSink(sink, PlaybackController.spectrum)
            }
        }
        val exoPlayer = ExoPlayer.Builder(this, renderers)
            .setAudioAttributes(audioAttributes, /* handleAudioFocus = */ !PlaybackController.mixWithOthers)
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .setMediaSourceFactory(androidx.media3.exoplayer.source.DefaultMediaSourceFactory(dataSourceFactory))
            .build()
        exoPlayer.repeatMode = Player.REPEAT_MODE_OFF
        player = exoPlayer
        PlaybackController.secondaryPlayerFactory = {
            val secondaryRenderers = object : androidx.media3.exoplayer.DefaultRenderersFactory(this) {
                override fun buildAudioSink(
                    context: android.content.Context,
                    enableFloatOutput: Boolean,
                    enableAudioTrackPlaybackParams: Boolean,
                ): androidx.media3.exoplayer.audio.AudioSink =
                    androidx.media3.exoplayer.audio.DefaultAudioSink.Builder(context)
                        .setAudioProcessors(arrayOf(PlaybackController.secondaryFxProcessor))
                        .setEnableFloatOutput(false)
                        .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
                        .build()
            }
            ExoPlayer.Builder(this, secondaryRenderers)
                .setAudioAttributes(PlaybackController.musicAudioAttributes(), /* handleAudioFocus = */ false)
                .setMediaSourceFactory(androidx.media3.exoplayer.source.DefaultMediaSourceFactory(dataSourceFactory))
                .build().apply { repeatMode = Player.REPEAT_MODE_OFF }
        }
        sessionActivityIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            },
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val mainHandler = Handler(Looper.getMainLooper())
        fun runOnMain(block: () -> Unit) {
            if (Looper.myLooper() == Looper.getMainLooper()) block()
            else mainHandler.post(block)
        }
        val sessionPlayer = object : ForwardingPlayer(exoPlayer) {
            private val forwardingSelf: Player = this
            private val listenerWrappers = java.util.concurrent.ConcurrentHashMap<Player.Listener, Player.Listener>()

            private fun augmentCommands(commands: Player.Commands): Player.Commands =
                commands.buildUpon()
                    .add(Player.COMMAND_PLAY_PAUSE)
                    .add(Player.COMMAND_PREPARE)
                    .add(Player.COMMAND_STOP)
                    .add(Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM)
                    .add(Player.COMMAND_SEEK_TO_NEXT)
                    .add(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM)
                    .add(Player.COMMAND_SEEK_TO_PREVIOUS)
                    .add(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
                    .add(Player.COMMAND_GET_CURRENT_MEDIA_ITEM)
                    .add(Player.COMMAND_GET_TIMELINE)
                    .add(Player.COMMAND_GET_METADATA)
                    .add(Player.COMMAND_GET_MEDIA_ITEMS_METADATA)
                    .build()

            private var pendingRefreshRunnable: Runnable? = null

            private fun effectivePlaybackState(): Int =
                if (PlaybackController.isSeamlessTransition) Player.STATE_READY
                else super.getPlaybackState()

            private fun effectivePlayWhenReady(): Boolean =
                if (PlaybackController.isSeamlessTransition) true
                else super.getPlayWhenReady()

            private fun effectiveIsPlaying(): Boolean =
                when {
                    PlaybackController.isFadingOut -> false
                    PlaybackController.isSeamlessTransition -> true
                    else -> super.isPlaying()
                }

            override fun addListener(listener: Player.Listener) {
                // Media3 ForwardingPlayer 会直接透传底层 ExoPlayer 的 PAUSED/ENDED/IDLE 及缩减命令集；
                // 全量拦截状态与事件回调，使切歌、自动连播、试听兜底与 AI 混音全程稳定维持 STATE_READY + PLAYING，
                // 彻底根治国产 ROM 灵动岛/实况窗切歌瞬间退出再弹回。
                val wrapped = object : Player.Listener by listener {
                    override fun onAvailableCommandsChanged(availableCommands: Player.Commands) {
                        listener.onAvailableCommandsChanged(augmentCommands(availableCommands))
                    }
                    override fun onMediaMetadataChanged(mediaMetadata: MediaMetadata) {
                        listener.onMediaMetadataChanged(PlaybackController.currentSessionMetadata() ?: mediaMetadata)
                    }
                    override fun onPlaybackStateChanged(playbackState: Int) {
                        if (playbackState == Player.STATE_ENDED && PlaybackController.willAutoAdvanceOnEnd()) {
                            PlaybackController.markSeamlessSwitchPending()
                        }
                        listener.onPlaybackStateChanged(effectivePlaybackState())
                    }
                    override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                        listener.onPlayWhenReadyChanged(effectivePlayWhenReady(), reason)
                    }
                    override fun onIsPlayingChanged(isPlaying: Boolean) {
                        listener.onIsPlayingChanged(effectiveIsPlaying())
                    }
                    override fun onEvents(player: Player, events: Player.Events) {
                        listener.onEvents(forwardingSelf, events)
                    }
                }
                listenerWrappers[listener] = wrapped
                super.addListener(wrapped)
            }

            override fun removeListener(listener: Player.Listener) {
                val wrapped = listenerWrappers.remove(listener) ?: listener
                super.removeListener(wrapped)
            }

            fun notifySessionStateUpdated() {
                runOnMain {
                    pendingRefreshRunnable?.let { mainHandler.removeCallbacks(it) }
                    val task = Runnable {
                        pendingRefreshRunnable = null
                        val cmds = availableCommands
                        val meta = mediaMetadata
                        val state = playbackState
                        val pwr = playWhenReady
                        val nowPlaying = isPlaying
                        val tl = currentTimeline
                        val events = Player.Events(
                            androidx.media3.common.FlagSet.Builder()
                                .add(Player.EVENT_AVAILABLE_COMMANDS_CHANGED)
                                .add(Player.EVENT_MEDIA_METADATA_CHANGED)
                                .add(Player.EVENT_TIMELINE_CHANGED)
                                .add(Player.EVENT_PLAYBACK_STATE_CHANGED)
                                .add(Player.EVENT_PLAY_WHEN_READY_CHANGED)
                                .add(Player.EVENT_IS_PLAYING_CHANGED)
                                .build()
                        )
                        listenerWrappers.keys.forEach { l ->
                            runCatching {
                                l.onAvailableCommandsChanged(cmds)
                                l.onTimelineChanged(tl, Player.TIMELINE_CHANGE_REASON_PLAYLIST_CHANGED)
                                l.onMediaMetadataChanged(meta)
                                l.onPlaybackStateChanged(state)
                                l.onPlayWhenReadyChanged(pwr, Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST)
                                l.onIsPlayingChanged(nowPlaying)
                                l.onEvents(this, events)
                            }
                        }
                    }
                    pendingRefreshRunnable = task
                    mainHandler.postDelayed(task, 16L)
                }
            }

            override fun getAvailableCommands(): Player.Commands = augmentCommands(super.getAvailableCommands())

            override fun isCommandAvailable(command: Int): Boolean {
                return when (command) {
                    Player.COMMAND_PLAY_PAUSE,
                    Player.COMMAND_PREPARE,
                    Player.COMMAND_STOP,
                    Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM,
                    Player.COMMAND_SEEK_TO_NEXT,
                    Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
                    Player.COMMAND_SEEK_TO_PREVIOUS,
                    Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM,
                    Player.COMMAND_GET_CURRENT_MEDIA_ITEM,
                    Player.COMMAND_GET_TIMELINE,
                    Player.COMMAND_GET_METADATA,
                    Player.COMMAND_GET_MEDIA_ITEMS_METADATA -> true
                    else -> super.isCommandAvailable(command)
                }
            }

            override fun getMediaMetadata(): MediaMetadata =
                PlaybackController.currentSessionMetadata() ?: super.getMediaMetadata()

            override fun getDuration(): Long {
                if (PlaybackController.isSeamlessTransition) {
                    return PlaybackController.current?.durationMs?.takeIf { it > 0L }
                        ?: PlaybackController.durationMs.takeIf { it > 0L }
                        ?: C.TIME_UNSET
                }
                val raw = super.getDuration()
                if (raw > 0L && raw != C.TIME_UNSET) return raw
                return PlaybackController.durationMs.takeIf { it > 0L }
                    ?: PlaybackController.current?.durationMs?.takeIf { it > 0L }
                    ?: C.TIME_UNSET
            }

            override fun getContentDuration(): Long = getDuration()

            override fun getCurrentPosition(): Long {
                if (PlaybackController.isSeamlessTransition || exoPlayer.mediaItemCount == 0) {
                    return PlaybackController.positionMs.coerceAtLeast(0L)
                }
                return super.getCurrentPosition()
            }

            override fun getContentPosition(): Long = getCurrentPosition()

            override fun getPlaybackState(): Int = effectivePlaybackState()

            override fun getPlayWhenReady(): Boolean = effectivePlayWhenReady()

            override fun isPlaying(): Boolean = effectiveIsPlaying()

            override fun hasNextMediaItem(): Boolean = PlaybackController.queue.isNotEmpty() || PlaybackController.current != null
            override fun hasPreviousMediaItem(): Boolean = PlaybackController.queue.isNotEmpty() || PlaybackController.current != null
            override fun getNextMediaItemIndex(): Int = if (PlaybackController.queue.isNotEmpty()) 0 else C.INDEX_UNSET
            override fun getPreviousMediaItemIndex(): Int = if (PlaybackController.queue.isNotEmpty()) 0 else C.INDEX_UNSET

            override fun prepare() {
                runOnMain {
                    if (exoPlayer.mediaItemCount == 0 && PlaybackController.current != null) {
                        PlaybackController.resume(fromSession = true)
                    } else {
                        super.prepare()
                    }
                }
            }

            override fun play() { runOnMain { PlaybackController.resume(fromSession = true) } }
            override fun pause() { runOnMain { PlaybackController.pause(fromSession = true) } }
            override fun stop() { runOnMain { PlaybackController.pause(fromSession = true) } }
            override fun setPlayWhenReady(playWhenReady: Boolean) {
                runOnMain {
                    if (playWhenReady) PlaybackController.resume(fromSession = true) else PlaybackController.pause(fromSession = true)
                }
            }
            override fun seekTo(positionMs: Long) { runOnMain { PlaybackController.seek(positionMs) } }
            override fun seekTo(mediaItemIndex: Int, positionMs: Long) { runOnMain { PlaybackController.seek(positionMs) } }
            override fun seekToNext() { runOnMain { PlaybackController.advance(1) } }
            override fun seekToNextMediaItem() { runOnMain { PlaybackController.advance(1) } }
            override fun seekToPrevious() { runOnMain { PlaybackController.advance(-1) } }
            override fun seekToPreviousMediaItem() { runOnMain { PlaybackController.advance(-1) } }
        }

        setListener(object : MediaSessionService.Listener {
            override fun onForegroundServiceStartNotAllowedException() {
                // Android 12+ 后台限制拉起前台服务时安全吞并，避免崩溃。
            }
        })
        setMediaNotificationProvider(LxMineMediaNotificationProvider(this))

        val libraryCallback = object : MediaLibrarySession.Callback {
            override fun onConnect(
                session: MediaSession,
                controller: MediaSession.ControllerInfo,
            ): MediaSession.ConnectionResult {
                val base = super.onConnect(session, controller)
                return PlaybackController.buildSessionConnectionResult(session, base)
            }

            override fun onMediaButtonEvent(
                session: MediaSession,
                controllerInfo: MediaSession.ControllerInfo,
                intent: Intent,
            ): Boolean = PlaybackController.sessionCallback.onMediaButtonEvent(session, controllerInfo, intent)

            override fun onGetLibraryRoot(
                session: MediaLibrarySession,
                browser: MediaSession.ControllerInfo,
                params: LibraryParams?,
            ): ListenableFuture<LibraryResult<MediaItem>> {
                val root = MediaItem.Builder()
                    .setMediaId(LIBRARY_ROOT_ID)
                    .setMediaMetadata(
                        MediaMetadata.Builder()
                            .setTitle("LxMine")
                            .setMediaType(MediaMetadata.MEDIA_TYPE_FOLDER_MIXED)
                            .setIsBrowsable(true)
                            .setIsPlayable(false)
                            .build()
                    )
                    .build()
                return Futures.immediateFuture(LibraryResult.ofItem(root, params))
            }

            override fun onGetChildren(
                session: MediaLibrarySession,
                browser: MediaSession.ControllerInfo,
                parentId: String,
                page: Int,
                pageSize: Int,
                params: LibraryParams?,
            ): ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> {
                if (parentId != LIBRARY_ROOT_ID) {
                    return Futures.immediateFuture(LibraryResult.ofItemList(ImmutableList.of(), params))
                }
                val songs = PlaybackController.queue.ifEmpty {
                    PlaybackController.current?.let { listOf(it) } ?: emptyList()
                }
                val safeSize = pageSize.coerceIn(1, 50)
                val from = (page.coerceAtLeast(0) * safeSize).coerceAtMost(songs.size)
                val to = (from + safeSize).coerceAtMost(songs.size)
                val items = songs.subList(from, to).map { PlaybackController.buildLibraryMediaItem(it) }
                return Futures.immediateFuture(LibraryResult.ofItemList(ImmutableList.copyOf(items), params))
            }

            override fun onGetItem(
                session: MediaLibrarySession,
                browser: MediaSession.ControllerInfo,
                mediaId: String,
            ): ListenableFuture<LibraryResult<MediaItem>> {
                val found = PlaybackController.current?.takeIf { it.key == mediaId }
                    ?: PlaybackController.queue.firstOrNull { it.key == mediaId }
                return if (found != null) {
                    Futures.immediateFuture(LibraryResult.ofItem(PlaybackController.buildLibraryMediaItem(found), null))
                } else {
                    Futures.immediateFuture(LibraryResult.ofError(LibraryResult.RESULT_ERROR_BAD_VALUE))
                }
            }
        }

        val mediaSession = MediaLibrarySession.Builder(this, sessionPlayer, libraryCallback)
            .setSessionActivity(sessionActivityIntent!!)
            .setBitmapLoader(CacheBitmapLoader(OkHttpArtworkBitmapLoader(this)))
            .setShowPlayButtonIfPlaybackIsSuppressed(true)
            .build()
        session = mediaSession
        addSession(mediaSession)

        PlaybackController.onSessionStateRefresh = {
            sessionPlayer.notifySessionStateUpdated()
        }
        PlaybackController.onPlayerReady(exoPlayer)
        PlaybackController.startCallAudioMonitor(this)
        PlaybackController.startBluetoothMonitor(this)
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaLibrarySession? = session

    override fun isPlaybackOngoing(): Boolean {
        if (PlaybackController.playing || PlaybackController.isSeamlessTransition || SoundfieldEngine.isActive()) {
            return true
        }
        val exo = player
        if (exo != null && exo.playWhenReady &&
            (exo.playbackState == Player.STATE_READY || exo.playbackState == Player.STATE_BUFFERING)
        ) {
            return true
        }
        return super.isPlaybackOngoing()
    }

    override fun onUpdateNotification(session: MediaSession, startInForegroundRequired: Boolean) {
        val keepForeground = startInForegroundRequired || isPlaybackOngoing()
        try {
            super.onUpdateNotification(session, keepForeground)
        } catch (_: IllegalStateException) {
            // Android 12-15 后台拉起前台服务受限时降级刷新，避免 ForegroundServiceStartNotAllowedException 闪退。
            if (keepForeground) {
                runCatching { super.onUpdateNotification(session, false) }
            }
        } catch (_: Throwable) {
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (SoundfieldEngine.isActive()) return
        val exoPlayer = player ?: return
        if (!exoPlayer.playWhenReady || (!PlaybackController.playing && !PlaybackController.isSeamlessTransition)) {
            stopSelf()
        }
    }

    override fun onDestroy() {
        DesktopLyricsOverlay.detach()
        PlaybackController.onSessionStateRefresh = null
        PlaybackController.stopCallAudioMonitor()
        PlaybackController.stopBluetoothMonitor()
        PlaybackController.onPlayerReleased()
        session?.let { active ->
            runCatching { removeSession(active) }
            runCatching { active.release() }
        }
        runCatching { player?.release() }
        session = null
        player = null
        super.onDestroy()
    }

    companion object {
        private const val LIBRARY_ROOT_ID = "lxmine_root"
    }
}
