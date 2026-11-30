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
import android.util.LruCache
import androidx.media3.common.Player
import androidx.media3.common.util.BitmapLoader
import androidx.media3.session.CommandButton
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaNotification
import androidx.media3.session.MediaSession
import com.google.common.collect.ImmutableList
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
import java.util.concurrent.Executors

/**
 * 适配系统媒体控制中心、锁屏与国产 ROM 灵动岛/实况窗（鸿蒙 4.2、流体云、原子岛、超级岛等）的通知提供器：
 * - 创建静音且 IMPORTANCE_DEFAULT + VISIBILITY_PUBLIC 的独立通知渠道（避开 DefaultMediaNotificationProvider 默认 IMPORTANCE_LOW 被折叠/拒上岛）；
 * - 强制写入 CATEGORY_TRANSPORT、VISIBILITY_PUBLIC、平台 MediaSession.Token，以及播放中的 FLAG_ONGOING_EVENT / FLAG_NO_CLEAR；
 * - 同步与异步封面回调均走同一加固路径，防止封面回填时冲掉常驻与播控元数据。
 */
class LxMineMediaNotificationProvider(context: Context) : MediaNotification.Provider {
    private val appContext = context.applicationContext
    private val delegate: DefaultMediaNotificationProvider

    init {
        ensurePlaybackChannel()
        delegate = DefaultMediaNotificationProvider.Builder(appContext)
            .setChannelId(CHANNEL_ID)
            .setChannelName(R.string.notification_channel_playback)
            .setNotificationId(NOTIFICATION_ID)
            .build()
            .apply {
                setSmallIcon(R.drawable.ic_stat_music)
            }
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

    private fun enhance(
        mediaSession: MediaSession,
        mediaNotification: MediaNotification,
    ): MediaNotification {
        val notification = mediaNotification.notification
        notification.category = Notification.CATEGORY_TRANSPORT
        notification.visibility = Notification.VISIBILITY_PUBLIC
        val player = mediaSession.player
        val ongoing = PlaybackController.playing ||
            PlaybackController.isResolving ||
            PlaybackController.isDurationGatePending ||
            (player.playWhenReady && player.playbackState != Player.STATE_IDLE && player.playbackState != Player.STATE_ENDED)
        if (ongoing) {
            notification.flags = notification.flags or Notification.FLAG_ONGOING_EVENT or Notification.FLAG_NO_CLEAR
        } else {
            notification.flags = notification.flags and (Notification.FLAG_ONGOING_EVENT or Notification.FLAG_NO_CLEAR).inv()
        }
        val extras = notification.extras ?: Bundle().also { notification.extras = it }
        runCatching {
            extras.putParcelable(Notification.EXTRA_MEDIA_SESSION, mediaSession.platformToken)
        }
        val song = PlaybackController.current
        if (song != null) {
            if (extras.getCharSequence(Notification.EXTRA_TITLE).isNullOrBlank()) {
                extras.putCharSequence(Notification.EXTRA_TITLE, song.name.ifBlank { "LxMine" })
            }
            if (extras.getCharSequence(Notification.EXTRA_TEXT).isNullOrBlank() && song.singer.isNotBlank()) {
                extras.putCharSequence(Notification.EXTRA_TEXT, song.singer)
            }
        }
        return mediaNotification
    }

    override fun createNotification(
        mediaSession: MediaSession,
        customLayout: ImmutableList<CommandButton>,
        actionFactory: MediaNotification.ActionFactory,
        onNotificationChangedCallback: MediaNotification.Provider.Callback,
    ): MediaNotification {
        ensurePlaybackChannel()
        val wrappedCallback = MediaNotification.Provider.Callback { updated ->
            onNotificationChangedCallback.onNotificationChanged(enhance(mediaSession, updated))
        }
        val created = delegate.createNotification(mediaSession, customLayout, actionFactory, wrappedCallback)
        return enhance(mediaSession, created)
    }

    override fun handleCustomCommand(
        session: MediaSession,
        action: String,
        extras: Bundle,
    ): Boolean = delegate.handleCustomCommand(session, action, extras)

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
