@file:androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)

package com.lxlia.player.audio

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.LruCache
import androidx.core.app.NotificationBuilderWithBuilderAccessor
import androidx.core.app.NotificationCompat
import androidx.core.graphics.drawable.IconCompat
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.util.BitmapLoader
import androidx.media3.session.CommandButton
import androidx.media3.session.MediaNotification
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaStyleNotificationHelper
import com.google.common.collect.ImmutableList
import com.google.common.util.concurrent.FutureCallback
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.MoreExecutors
import com.lxlia.player.R
import com.lxlia.player.lx.Http
import okhttp3.Request
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.Callable
import java.util.concurrent.Executor
import java.util.concurrent.Executors

/**
 * 扩展 Media3 MediaStyle：在 Android 16 (API 36+，如努比亚 Nebula AIOS 2 / HyperOS 3) 写入短状态栏胶囊文本，
 * 配合无分组常驻 MediaStyle 通知提升控制中心、锁屏与实时活动（灵动岛/实况窗）兼容性。
 */
private class LxMediaStyle(
    mediaSession: MediaSession,
    private val shortCriticalText: String?,
) : MediaStyleNotificationHelper.MediaStyle(mediaSession) {
    override fun apply(builder: NotificationBuilderWithBuilderAccessor) {
        super.apply(builder)
        if (Build.VERSION.SDK_INT >= 36 && !shortCriticalText.isNullOrBlank()) {
            runCatching { builder.builder.setShortCriticalText(shortCriticalText) }
        }
    }
}

/**
 * 直建标准 MediaStyle 媒体通知（彻底移除 Media3 DefaultMediaNotificationProvider 强加的
 * `setGroup("media3_group_key")` 与构建期 `setOngoing(false)` 限制）：
 * - 适配努比亚 MyOS / Nebula AIOS 控制栏与灵动岛、小米超级岛、鸿蒙 4.2 实况窗、流体云、原子岛及 Android 16 Promoted Ongoing；
 * - 静音 IMPORTANCE_DEFAULT + VISIBILITY_PUBLIC + CATEGORY_TRANSPORT + 构建期 setOngoing(ongoing)；
 * - 同步命中封面 LRU 缓存，切歌/歌词刷新绝不闪烁空白封面。
 */
class LxMineMediaNotificationProvider(context: Context) : MediaNotification.Provider {
    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val mainExecutor = Executor { runnable ->
        if (Looper.myLooper() == Looper.getMainLooper()) runnable.run()
        else mainHandler.post(runnable)
    }
    private var pendingArtworkCallback: ArtworkCallback? = null

    init {
        ensurePlaybackChannel()
    }

    private fun ensurePlaybackChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = appContext.getSystemService(NotificationManager::class.java) ?: return
        val existing = nm.getNotificationChannel(CHANNEL_ID)
        if (existing != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            appContext.getString(R.string.notification_channel_playback),
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "音乐播放控制、锁屏播控与实况窗显示"
            setSound(null, null)
            enableVibration(false)
            enableLights(false)
            setShowBadge(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        runCatching { nm.createNotificationChannel(channel) }
    }

    private fun isOngoing(mediaSession: MediaSession): Boolean {
        val player = mediaSession.player
        return PlaybackController.playing ||
            PlaybackController.isSeamlessTransition ||
            (player.playWhenReady && player.playbackState != Player.STATE_IDLE && player.playbackState != Player.STATE_ENDED)
    }

    private fun buildNotification(
        mediaSession: MediaSession,
        actionFactory: MediaNotification.ActionFactory,
        metadata: MediaMetadata,
        largeIcon: Bitmap?,
    ): Notification {
        val ongoing = isOngoing(mediaSession)
        val song = PlaybackController.current
        val title = metadata.title?.takeIf { it.isNotBlank() }
            ?: song?.name?.ifBlank { "LxMine" }
            ?: "LxMine"
        val artist = metadata.artist?.takeIf { it.isNotBlank() }
            ?: song?.singer.orEmpty()
        val album = metadata.albumTitle?.takeIf { it.isNotBlank() }
            ?: song?.albumName.orEmpty()

        val prevAction = actionFactory.createMediaAction(
            mediaSession,
            IconCompat.createWithResource(appContext, R.drawable.ic_notif_previous),
            "上一首",
            Player.COMMAND_SEEK_TO_PREVIOUS,
        )
        val playPauseAction = actionFactory.createMediaAction(
            mediaSession,
            IconCompat.createWithResource(
                appContext,
                if (ongoing) R.drawable.ic_notif_pause else R.drawable.ic_notif_play,
            ),
            if (ongoing) "暂停" else "播放",
            Player.COMMAND_PLAY_PAUSE,
        )
        val nextAction = actionFactory.createMediaAction(
            mediaSession,
            IconCompat.createWithResource(appContext, R.drawable.ic_notif_next),
            "下一首",
            Player.COMMAND_SEEK_TO_NEXT,
        )

        val shortPill = if (ongoing) title.toString().trim().take(12).ifEmpty { null } else null
        val style = LxMediaStyle(mediaSession, shortPill).setShowActionsInCompactView(0, 1, 2)
        val extras = Bundle().apply {
            runCatching { putParcelable(Notification.EXTRA_MEDIA_SESSION, mediaSession.platformToken) }
            if (Build.VERSION.SDK_INT >= 36) {
                putBoolean("android.requestPromotedOngoing", ongoing)
            }
        }

        val builder = NotificationCompat.Builder(appContext, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_music)
            .setContentTitle(title)
            .setContentText(artist)
            .setContentIntent(mediaSession.sessionActivity)
            .setDeleteIntent(actionFactory.createMediaActionPendingIntent(mediaSession, Player.COMMAND_STOP.toLong()))
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setSilent(true)
            .setOngoing(ongoing)
            .addAction(prevAction)
            .addAction(playPauseAction)
            .addAction(nextAction)
            .setStyle(style)
            .addExtras(extras)

        if (album.isNotEmpty()) {
            builder.setSubText(album)
        }
        if (largeIcon != null && !largeIcon.isRecycled) {
            builder.setLargeIcon(largeIcon)
        }

        val notification = builder.build()
        notification.category = Notification.CATEGORY_TRANSPORT
        notification.visibility = Notification.VISIBILITY_PUBLIC
        if (ongoing) {
            notification.flags = notification.flags or Notification.FLAG_ONGOING_EVENT or Notification.FLAG_NO_CLEAR
        } else {
            notification.flags = notification.flags and (Notification.FLAG_ONGOING_EVENT or Notification.FLAG_NO_CLEAR).inv()
        }
        return notification
    }

    override fun createNotification(
        mediaSession: MediaSession,
        customLayout: ImmutableList<CommandButton>,
        actionFactory: MediaNotification.ActionFactory,
        onNotificationChangedCallback: MediaNotification.Provider.Callback,
    ): MediaNotification {
        ensurePlaybackChannel()
        val metadata = PlaybackController.currentSessionMetadata() ?: mediaSession.player.mediaMetadata
        var largeIcon = OkHttpArtworkBitmapLoader.getCachedForMetadata(metadata)
        pendingArtworkCallback?.discard()
        pendingArtworkCallback = null

        if (largeIcon == null) {
            val future = mediaSession.bitmapLoader.loadBitmapFromMetadata(metadata)
            if (future != null) {
                if (future.isDone) {
                    largeIcon = runCatching { Futures.getDone(future) }.getOrNull()?.takeIf { !it.isRecycled }
                } else {
                    val cb = ArtworkCallback(mediaSession, actionFactory, metadata, onNotificationChangedCallback)
                    pendingArtworkCallback = cb
                    Futures.addCallback(future, cb, mainExecutor)
                }
            }
        }

        val notification = buildNotification(mediaSession, actionFactory, metadata, largeIcon)
        return MediaNotification(NOTIFICATION_ID, notification)
    }

    override fun handleCustomCommand(
        session: MediaSession,
        action: String,
        extras: Bundle,
    ): Boolean = false

    private inner class ArtworkCallback(
        private val mediaSession: MediaSession,
        private val actionFactory: MediaNotification.ActionFactory,
        private val metadata: MediaMetadata,
        private val callback: MediaNotification.Provider.Callback,
    ) : FutureCallback<Bitmap> {
        @Volatile private var discarded = false
        fun discard() { discarded = true }

        override fun onSuccess(result: Bitmap?) {
            if (discarded || result == null || result.isRecycled) return
            val updated = buildNotification(mediaSession, actionFactory, metadata, result)
            callback.onNotificationChanged(MediaNotification(NOTIFICATION_ID, updated))
        }

        override fun onFailure(t: Throwable) = Unit
    }

    companion object {
        const val CHANNEL_ID = "lxmine_playback_v2"
        const val NOTIFICATION_ID = 1001
    }
}

/**
 * 为 Android 系统播控、通知栏、锁屏与厂商灵动岛/实况窗提供可靠的专辑封面解码与拉取。
 * - 使用内存 LRU 缓存 + 同步 `Futures.immediateFuture` 命中，彻底避免 Media3 多次状态刷新时
 *   `DefaultMediaNotificationProvider.discardIfPending()` 取消异步回调导致通知中心/播控中心无封面；
 * - 统一缩放至 <=400px ARGB_8888，防止 Binder 跨进程传输大图超限被华为鸿蒙 4.2 等系统静默丢弃；
 * - 使用合规浏览器 UA 与国内音乐 CDN Referer（403 时自动无 Referer 回退重试）。
 */
class OkHttpArtworkBitmapLoader(private val context: Context) : BitmapLoader {
    private val executor = MoreExecutors.listeningDecorator(
        Executors.newFixedThreadPool(2) { r -> Thread(r, "lxmine-artwork-loader").apply { isDaemon = true } }
    )

    override fun supportsMimeType(mimeType: String): Boolean {
        val m = mimeType.lowercase()
        return m.startsWith("image/") && !m.contains("svg")
    }

    override fun decodeBitmap(data: ByteArray): ListenableFuture<Bitmap> {
        if (data.isEmpty()) {
            return Futures.immediateFailedFuture(IOException("Empty artwork bytes"))
        }
        val key = bytesCacheKey(data)
        getCached(key)?.let { return Futures.immediateFuture(it) }
        // 封面 JPEG 字节已在内存中（约 20~60KB），同步解码耗时约 1ms；
        // 返回已完成的 Future 让 DefaultMediaNotificationProvider 与 MediaSessionLegacyStub 当帧直接写入封面，绝不被后续刷新取消。
        val bmp = decodeSampledBitmap(data, MAX_ARTWORK_DIM)
        if (bmp != null) {
            putCached(key, bmp)
            return Futures.immediateFuture(bmp)
        }
        return Futures.immediateFailedFuture(IOException("Unable to decode artwork bytes"))
    }

    override fun loadBitmap(uri: Uri): ListenableFuture<Bitmap> {
        val normalized = normalizeCoverUrl(uri.toString())
        val urlKey = "url:$normalized"
        getCached(urlKey)?.let { return Futures.immediateFuture(it) }
        return executor.submit(Callable {
            val resolvedUri = runCatching { Uri.parse(normalized) }.getOrDefault(uri)
            val bytes = loadRawBytes(context, resolvedUri) ?: throw IOException("Unable to load artwork: $resolvedUri")
            val bmp = decodeSampledBitmap(bytes, MAX_ARTWORK_DIM) ?: throw IOException("Unable to decode artwork: $resolvedUri")
            putCached(urlKey, bmp)
            bmp
        })
    }

    companion object {
        private const val MAX_ARTWORK_DIM = 400
        private const val MAX_RAW_BYTES = 6 * 1024 * 1024
        private const val BROWSER_UA =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

        private val bitmapCache = object : LruCache<String, Bitmap>(24) {}

        private fun getCached(key: String): Bitmap? = synchronized(bitmapCache) {
            bitmapCache.get(key)?.takeIf { !it.isRecycled }
        }

        private fun putCached(key: String, bmp: Bitmap) {
            if (bmp.isRecycled) return
            synchronized(bitmapCache) {
                bitmapCache.put(key, bmp)
            }
        }

        fun getCachedForMetadata(metadata: MediaMetadata): Bitmap? {
            val data = metadata.artworkData
            if (data != null && data.isNotEmpty()) {
                val key = bytesCacheKey(data)
                getCached(key)?.let { return it }
                val decoded = decodeSampledBitmap(data, MAX_ARTWORK_DIM)
                if (decoded != null) {
                    putCached(key, decoded)
                    return decoded
                }
            }
            val uri = metadata.artworkUri?.toString()?.takeIf { it.isNotBlank() } ?: return null
            return getCached("url:${normalizeCoverUrl(uri)}")
        }

        private fun bytesCacheKey(data: ByteArray): String {
            val digest = MessageDigest.getInstance("SHA-256").digest(data)
            val sb = StringBuilder("sha:")
            for (i in 0 until 8) {
                sb.append(String.format("%02x", digest[i]))
            }
            sb.append(':').append(data.size)
            return sb.toString()
        }

        fun normalizeCoverUrl(raw: String): String {
            val trimmed = raw.trim()
            return when {
                trimmed.startsWith("//") -> "https:$trimmed"
                else -> trimmed
            }
        }

        fun decodeSampledBitmap(data: ByteArray, maxDim: Int = MAX_ARTWORK_DIM): Bitmap? {
            if (data.isEmpty()) return null
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(data, 0, data.size, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            var sample = 1
            while ((bounds.outWidth / sample) > maxDim * 2 || (bounds.outHeight / sample) > maxDim * 2) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val decoded = BitmapFactory.decodeByteArray(data, 0, data.size, opts) ?: return null
            val longest = maxOf(decoded.width, decoded.height)
            if (longest <= maxDim) return decoded
            val scale = maxDim.toFloat() / longest.toFloat()
            val scaled = Bitmap.createScaledBitmap(
                decoded,
                (decoded.width * scale).toInt().coerceAtLeast(1),
                (decoded.height * scale).toInt().coerceAtLeast(1),
                true,
            )
            if (scaled !== decoded) decoded.recycle()
            return scaled
        }

        private fun inferReferer(url: String): String {
            val lower = url.lowercase()
            return when {
                "126.net" in lower || "163.com" in lower -> "https://music.163.com/"
                "gtimg.cn" in lower || "qq.com" in lower -> "https://y.qq.com/"
                "kuwo.cn" in lower -> "https://www.kuwo.cn/"
                "kugou.com" in lower -> "https://www.kugou.com/"
                else -> ""
            }
        }

        private fun fetchHttpBytes(url: String, referer: String): ByteArray? {
            val reqBuilder = Request.Builder()
                .url(url)
                .header("User-Agent", BROWSER_UA)
                .header("Accept", "image/avif,image/webp,image/apng,image/*,*/*;q=0.8")
            if (referer.isNotEmpty()) reqBuilder.header("Referer", referer)
            return runCatching {
                Http.client.newCall(reqBuilder.build()).execute().use { resp ->
                    if (!resp.isSuccessful) return@use null
                    val body = resp.body ?: return@use null
                    if (body.contentLength() > MAX_RAW_BYTES) return@use null
                    val out = ByteArrayOutputStream()
                    val buf = ByteArray(16 * 1024)
                    body.byteStream().use { input ->
                        while (true) {
                            val n = input.read(buf)
                            if (n <= 0) break
                            if (out.size() + n > MAX_RAW_BYTES) return@use null
                            out.write(buf, 0, n)
                        }
                    }
                    out.toByteArray().takeIf { it.isNotEmpty() }
                }
            }.getOrNull()
        }

        fun loadRawBytes(context: Context, uri: Uri): ByteArray? {
            val scheme = uri.scheme?.lowercase().orEmpty()
            return when (scheme) {
                "http", "https" -> {
                    val url = uri.toString()
                    val referer = inferReferer(url)
                    fetchHttpBytes(url, referer)
                        ?: if (referer.isNotEmpty()) fetchHttpBytes(url, "") else null
                }
                "file" -> {
                    val path = uri.path ?: return null
                    val file = File(path)
                    if (!file.isFile || file.length() <= 0L || file.length() > MAX_RAW_BYTES) return null
                    runCatching { file.readBytes() }.getOrNull()
                }
                "content" -> {
                    runCatching {
                        context.contentResolver.openInputStream(uri)?.use { input ->
                            val out = ByteArrayOutputStream()
                            val buf = ByteArray(16 * 1024)
                            while (true) {
                                val n = input.read(buf)
                                if (n <= 0) break
                                if (out.size() + n > MAX_RAW_BYTES) return@use null
                                out.write(buf, 0, n)
                            }
                            out.toByteArray()
                        }
                    }.getOrNull()
                }
                else -> null
            }
        }

        /** 拉取并归一化为紧凑 JPEG 字节，同时写入内存 Bitmap 缓存供通知栏与播控中心同步直取。 */
        fun fetchArtworkJpegBytes(context: Context, coverUrl: String): ByteArray? {
            val normalized = normalizeCoverUrl(coverUrl)
            if (normalized.isEmpty()) return null
            val uri = if (normalized.startsWith("/")) Uri.fromFile(File(normalized)) else runCatching { Uri.parse(normalized) }.getOrNull() ?: return null
            val raw = loadRawBytes(context, uri) ?: return null
            val bmp = decodeSampledBitmap(raw, MAX_ARTWORK_DIM) ?: return null
            putCached("url:$normalized", bmp)
            val out = ByteArrayOutputStream()
            bmp.compress(Bitmap.CompressFormat.JPEG, 86, out)
            val jpeg = out.toByteArray().takeIf { it.isNotEmpty() } ?: return null
            putCached(bytesCacheKey(jpeg), bmp)
            return jpeg
        }
    }
}
