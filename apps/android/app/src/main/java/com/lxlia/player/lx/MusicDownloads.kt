package com.lxlia.player.lx

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import com.lxlia.player.model.Song
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

data class DownloadRemoveResult(
    val removedPaths: List<String> = emptyList(),
    val removedSongKeys: List<String> = emptyList(),
    val deletedFileCount: Int = 0,
    val failedFileCount: Int = 0,
)

data class DownloadEnqueueSpec(
    val song: Song,
    val quality: String,
    val url: String = "",
    val targetTreeUri: Uri? = null,
)

data class MusicDownload(
    val id: String,
    val song: Song,
    val quality: String,
    val state: String = "queued",
    val received: Long = 0,
    val total: Long = 0,
    val speedBytesPerSec: Long = 0,
    val path: String = "",
    val error: String = "",
    val sourceUrl: String = "",
    val targetTreeUri: String = "",
    val publicUri: String = "",
    val exportError: String = "",
    val publicLocation: String = "",
    val exportedUris: List<String> = emptyList(),
    val lyricPath: String = "",
) {
    fun toJson(): JSONObject = JSONObject()
        .put("id", id)
        .put("song", song.toJson())
        .put("quality", quality)
        .put("state", state)
        .put("received", received)
        .put("total", total)
        .put("path", path)
        .put("error", error)
        .put("sourceUrl", sourceUrl)
        .put("targetTreeUri", targetTreeUri)
        .put("publicUri", publicUri)
        .put("exportError", exportError)
        .put("publicLocation", publicLocation)
        .put("exportedUris", JSONArray().apply { exportedUris.forEach { put(it) } })
        .put("lyricPath", lyricPath)

    companion object {
        fun fromJson(json: JSONObject): MusicDownload? {
            val song = Song.fromJson(json.optJSONObject("song")) ?: return null
            val uris = mutableListOf<String>()
            val rawArr = json.optJSONArray("exportedUris")
            if (rawArr != null) {
                for (i in 0 until rawArr.length()) {
                    val v = rawArr.optString(i).trim()
                    if (v.isNotEmpty() && v !in uris) uris.add(v)
                }
            }
            return MusicDownload(
                id = json.optString("id"),
                song = song,
                quality = json.optString("quality"),
                state = json.optString("state", "failed"),
                received = json.optLong("received"),
                total = json.optLong("total"),
                speedBytesPerSec = 0L,
                path = json.optString("path"),
                error = json.optString("error"),
                sourceUrl = json.optString("sourceUrl"),
                targetTreeUri = json.optString("targetTreeUri"),
                publicUri = json.optString("publicUri"),
                exportError = json.optString("exportError"),
                publicLocation = json.optString("publicLocation"),
                exportedUris = uris,
                lyricPath = json.optString("lyricPath"),
            )
        }
    }
}

/**
 * 限流队列式断点下载引擎：
 * - 全局严格限制最大并发数（2 路），杜绝批量下载打满 I/O 与线程导致 UI 掉帧；
 * - 复用单一 OkHttpClient 与全局合并节流（>=550ms），避免每路任务频繁刷新 Compose；
 * - 原生支持暂停（保留 .part 分片）、HTTP Range 断点续传、失败自动重解析直链与优先插队。
 */
class MusicDownloads(private val context: Context, http: OkHttpClient) {
    private val downloadHttp: OkHttpClient = http.newBuilder()
        .readTimeout(120, TimeUnit.SECONDS)
        .connectTimeout(15, TimeUnit.SECONDS)
        .build()
    private val dir = File(context.filesDir, "Downloads").apply { if (!exists()) mkdirs() }
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val items: MutableList<MusicDownload> = java.util.Collections.synchronizedList(mutableListOf())
    private val jobs = ConcurrentHashMap<String, Job>()
    private val activeCalls = ConcurrentHashMap<String, Call>()
    private val stopReasons = ConcurrentHashMap<String, String>() // "pause" | "cancel"
    private val persistenceLock = Any()
    private val exportLock = Mutex()
    private val lastProgressEmitAt = AtomicLong(0L)
    @Volatile private var pendingProgressJob: Job? = null
    @Volatile private var pendingPersistJob: Job? = null

    var onChange: (List<MusicDownload>) -> Unit = {}
    var onError: (String) -> Unit = {}
    var urlResolver: (suspend (Song, String) -> Pair<String, String>)? = null
    var lyricResolver: (suspend (Song) -> String)? = null
    @Volatile var syncLyricsEnabled: Boolean = false

    companion object {
        private const val MAX_CONCURRENT = 2
        private const val PROGRESS_EMIT_INTERVAL_MS = 550L
    }

    fun initialize() {
        try {
            val saved = File(dir, "index.json").takeIf { it.isFile }?.readText().orEmpty()
            if (saved.isNotEmpty()) {
                val array = JSONArray(saved)
                for (index in 0 until array.length()) {
                    val item = MusicDownload.fromJson(array.optJSONObject(index) ?: continue) ?: continue
                    val normalized = if (item.state == "downloading" || item.state == "queued") {
                        item.copy(state = "paused", speedBytesPerSec = 0L, error = "上次下载已暂停，可点击继续")
                    } else {
                        item.copy(speedBytesPerSec = 0L)
                    }
                    items.add(normalized)
                }
            }
        } catch (_: Exception) {
            items.clear()
        }
        emitNow()
        if (Build.VERSION.SDK_INT >= 29) scope.launch {
            items().filter { it.state == "complete" && it.publicUri.isEmpty() }.forEach { exportPublic(it.id) }
        }
    }

    private fun notifyError(message: String) {
        scope.launch(Dispatchers.Main) { onError(message) }
    }

    private fun emitNow() {
        pendingProgressJob?.cancel()
        pendingProgressJob = null
        lastProgressEmitAt.set(System.currentTimeMillis())
        val snap = items()
        scope.launch(Dispatchers.Main) { onChange(snap) }
    }

    private fun emitProgressCoalesced() {
        val now = System.currentTimeMillis()
        val elapsed = now - lastProgressEmitAt.get()
        if (elapsed >= PROGRESS_EMIT_INTERVAL_MS) {
            emitNow()
            return
        }
        if (pendingProgressJob?.isActive == true) return
        pendingProgressJob = scope.launch {
            delay((PROGRESS_EMIT_INTERVAL_MS - elapsed).coerceAtLeast(80L))
            emitNow()
        }
    }

    private fun schedulePersist(immediate: Boolean = false) {
        if (immediate) {
            pendingPersistJob?.cancel()
            pendingPersistJob = null
            persistNow()
            return
        }
        if (pendingPersistJob?.isActive == true) return
        pendingPersistJob = scope.launch {
            delay(260L)
            persistNow()
        }
    }

    private fun persistNow() {
        runCatching {
            synchronized(persistenceLock) {
                val temporary = File(dir, "index.json.tmp")
                temporary.writeText(JSONArray().apply { items().forEach { put(it.toJson()) } }.toString())
                check(temporary.renameTo(File(dir, "index.json"))) { "无法更新下载记录" }
            }
        }.onFailure { notifyError("下载记录保存失败：${it.message}") }
    }

    private fun publish(persist: Boolean = false, immediatePersist: Boolean = false) {
        if (persist) schedulePersist(immediatePersist)
        emitNow()
    }

    private fun tempFileFor(id: String): File = File(context.cacheDir, "lxmine-download-$id.part")

    fun offline(song: Song): String {
        val item = items().firstOrNull { it.song.key == song.key && it.state == "complete" } ?: return ""
        if (!item.path.startsWith(dir.absolutePath + File.separator)) return ""
        return if (File(item.path).exists()) item.path else ""
    }

    fun isDownloadedOrActive(song: Song): Boolean {
        if (offline(song).isNotEmpty()) return true
        return items().any { it.song.key == song.key && (it.state == "downloading" || it.state == "queued") }
    }

    fun items(): List<MusicDownload> = synchronized(items) { items.toList() }

    fun start(song: Song, quality: String, url: String, targetTreeUri: Uri? = null) {
        if (url.isNotEmpty() && !url.startsWith("http://", true) && !url.startsWith("https://", true)) {
            throw IllegalStateException("无法开始下载")
        }
        val already = synchronized(items) {
            items.any { it.song.key == song.key && (it.state == "downloading" || it.state == "queued") }
        }
        if (already) throw IllegalStateException("这首歌曲已在下载队列中")
        enqueueBatch(listOf(DownloadEnqueueSpec(song = song, quality = quality, url = url, targetTreeUri = targetTreeUri)))
    }

    fun enqueueBatch(specs: List<DownloadEnqueueSpec>): Int {
        if (specs.isEmpty()) return 0
        var added = 0
        synchronized(items) {
            val newEntries = mutableListOf<MusicDownload>()
            for (spec in specs) {
                val key = spec.song.key
                if (items.any { it.song.key == key && (it.state == "downloading" || it.state == "queued") }) continue
                if (newEntries.any { it.song.key == key }) continue
                val existingIdx = items.indexOfFirst {
                    it.song.key == key && it.state in setOf("paused", "failed", "interrupted", "cancelled")
                }
                if (existingIdx >= 0) {
                    val old = items[existingIdx]
                    items[existingIdx] = old.copy(
                        state = "queued",
                        error = "",
                        speedBytesPerSec = 0L,
                        quality = spec.quality.ifEmpty { old.quality },
                        sourceUrl = spec.url.ifEmpty { old.sourceUrl },
                        targetTreeUri = spec.targetTreeUri?.toString() ?: old.targetTreeUri,
                    )
                    added++
                    continue
                }
                val id = "${System.currentTimeMillis()}-${(0..1_000_000).random().toString(36)}"
                val q = spec.quality.ifEmpty { "128k" }
                val extension = if (com.lxlia.player.model.QualityCatalog.isLossless(q)) "flac" else "mp3"
                newEntries.add(
                    MusicDownload(
                        id = id,
                        song = spec.song,
                        quality = q,
                        state = "queued",
                        path = File(dir, "$id.$extension").absolutePath,
                        sourceUrl = spec.url,
                        targetTreeUri = spec.targetTreeUri?.toString().orEmpty(),
                    )
                )
                added++
            }
            if (newEntries.isNotEmpty()) {
                items.addAll(0, newEntries)
            }
        }
        if (added > 0) {
            publish(persist = true, immediatePersist = false)
            pumpQueue()
        }
        return added
    }

    private fun pumpQueue() {
        while (true) {
            val next = synchronized(items) {
                if (jobs.size >= MAX_CONCURRENT) null
                else items.firstOrNull { it.state == "queued" && !jobs.containsKey(it.id) }
            } ?: break
            launchTask(next.id)
        }
    }

    private fun launchTask(id: String) {
        val started = synchronized(items) {
            if (jobs.containsKey(id)) return
            val idx = items.indexOfFirst { it.id == id }
            if (idx < 0) return
            val cur = items[idx]
            if (cur.state != "queued") return
            val next = cur.copy(state = "downloading", error = "", speedBytesPerSec = 0L)
            items[idx] = next
            next
        }
        stopReasons.remove(id)
        publish(persist = true, immediatePersist = false)
        jobs[id] = scope.launch {
            var current = started
            val temp = tempFileFor(id)
            try {
                var resolvedUrl = current.sourceUrl.trim()
                if (resolvedUrl.isEmpty() || (!resolvedUrl.startsWith("http://", true) && !resolvedUrl.startsWith("https://", true))) {
                    val resolver = urlResolver ?: throw IllegalStateException("暂未获取到有效下载地址")
                    val (freshUrl, freshQuality) = resolver(current.song, current.quality)
                    if (stopReasons.containsKey(id)) return@launch
                    resolvedUrl = freshUrl.trim()
                    if (resolvedUrl.isEmpty()) throw IllegalStateException("暂未获取到有效下载地址")
                    val ext = if (com.lxlia.player.model.QualityCatalog.isLossless(freshQuality)) "flac" else "mp3"
                    val updatedPath = if (current.path.endsWith(".$ext", true)) current.path else File(dir, "${current.id}.$ext").absolutePath
                    current = current.copy(
                        sourceUrl = resolvedUrl,
                        quality = freshQuality.ifEmpty { current.quality },
                        path = updatedPath,
                    )
                    replaceInMemory(current)
                }
                download(current, temp, resolvedUrl) { update ->
                    current = update
                    replaceProgress(update)
                }
                val latest = items().firstOrNull { it.id == id } ?: return@launch
                if (latest.state == "downloading") {
                    val size = temp.length()
                    val head = readAudioHeader(temp)
                    val (realExt, _) = sniffAudioFile(head)
                    val flac = com.lxlia.player.model.QualityCatalog.readFlacInfo(head)
                    if (realExt.isEmpty() || (realExt == "flac" && flac == null)) {
                        temp.delete()
                        throw IllegalStateException("无法验证音频格式，请切换音质或平台重试")
                    }
                    val durMs = latest.song.durationMs
                    val short = if (flac != null && flac.durationMs > 0L) flac.durationMs < durMs * 0.85 else size < durMs * 8L
                    if (size < 16384L || (durMs >= 45_000L && short)) {
                        temp.delete()
                        throw IllegalStateException("下载到的音频疑似试听片段或已损坏，请切换音质或平台重试")
                    }
                    val finalQuality = when {
                        flac != null -> if (flac.bits >= 24 && flac.sampleRate >= 44100) "flac24bit" else "flac"
                        realExt == "wav" -> "flac"
                        com.lxlia.player.model.QualityCatalog.isLossless(latest.quality) ->
                            if (durMs > 0L && (size * 8L + durMs / 2) / durMs >= 230L) "320k" else "128k"
                        else -> latest.quality
                    }
                    val finalPath = File(dir, "${latest.id}.$realExt").absolutePath
                    val targetFile = File(finalPath)
                    if (targetFile.exists()) targetFile.delete()
                    if (!temp.renameTo(targetFile)) throw IllegalStateException("保存文件失败")
                    var savedLyricPath = ""
                    if (syncLyricsEnabled && lyricResolver != null) {
                        val lrcText = runCatching { lyricResolver?.invoke(latest.song).orEmpty().trim() }.getOrDefault("")
                        if (lrcText.isNotEmpty()) {
                            runCatching {
                                val lrcFile = File(dir, "${latest.id}.lrc")
                                lrcFile.writeText(lrcText, Charsets.UTF_8)
                                savedLyricPath = lrcFile.absolutePath
                            }
                        }
                    }
                    val updated = latest.copy(
                        state = "complete",
                        quality = finalQuality,
                        path = finalPath,
                        received = size,
                        total = size,
                        speedBytesPerSec = 0L,
                        error = "",
                        lyricPath = savedLyricPath,
                    )
                    replace(updated, persist = true)
                    val tree = latest.targetTreeUri.takeIf { it.isNotBlank() }?.let { runCatching { Uri.parse(it) }.getOrNull() }
                    if (tree != null) {
                        runCatching { exportToTree(id, tree) }
                            .onFailure { if (Build.VERSION.SDK_INT >= 29) exportPublic(id) }
                    } else if (Build.VERSION.SDK_INT >= 29) {
                        exportPublic(id)
                    }
                }
            } catch (error: Throwable) {
                val reason = stopReasons.remove(id)
                val latest = items().firstOrNull { it.id == id }
                if (latest != null) {
                    when {
                        reason == "pause" || latest.state == "paused" -> {
                            replace(latest.copy(state = "paused", error = "", speedBytesPerSec = 0L), persist = true)
                        }
                        reason == "cancel" || latest.state == "cancelled" -> {
                            temp.delete()
                            replace(latest.copy(state = "cancelled", error = "已取消", speedBytesPerSec = 0L), persist = true)
                        }
                        latest.state == "downloading" -> {
                            replace(
                                latest.copy(
                                    state = "failed",
                                    sourceUrl = "",
                                    speedBytesPerSec = 0L,
                                    error = error.message ?: "下载失败",
                                ),
                                persist = true,
                            )
                            notifyError("下载失败（${latest.song.name}）：${error.message}")
                        }
                    }
                }
            } finally {
                activeCalls.remove(id)
                jobs.remove(id)
                pumpQueue()
            }
        }
    }

    fun pause(id: String) {
        var wasActive = false
        var changed = false
        synchronized(items) {
            val idx = items.indexOfFirst { it.id == id }
            if (idx >= 0) {
                val cur = items[idx]
                if (cur.state == "queued") {
                    items[idx] = cur.copy(state = "paused", error = "", speedBytesPerSec = 0L)
                    changed = true
                } else if (cur.state == "downloading") {
                    items[idx] = cur.copy(state = "paused", error = "", speedBytesPerSec = 0L)
                    wasActive = true
                    changed = true
                }
            }
        }
        if (wasActive) {
            stopReasons[id] = "pause"
            activeCalls.remove(id)?.cancel()
            jobs[id]?.cancel()
        }
        if (changed) {
            publish(persist = true, immediatePersist = false)
            pumpQueue()
        }
    }

    fun resume(id: String) {
        var changed = false
        synchronized(items) {
            val idx = items.indexOfFirst { it.id == id }
            if (idx >= 0) {
                val cur = items[idx]
                if (cur.state in setOf("paused", "failed", "interrupted", "cancelled")) {
                    val resetPartial = cur.state == "failed" || cur.state == "cancelled"
                    if (resetPartial) tempFileFor(id).delete()
                    items[idx] = cur.copy(
                        state = "queued",
                        error = "",
                        speedBytesPerSec = 0L,
                        sourceUrl = if (resetPartial) "" else cur.sourceUrl,
                        received = if (resetPartial) 0L else cur.received,
                        total = if (resetPartial) 0L else cur.total,
                    )
                    changed = true
                }
            }
        }
        if (changed) {
            stopReasons.remove(id)
            publish(persist = true, immediatePersist = false)
            pumpQueue()
        }
    }

    fun prioritize(id: String) {
        var changed = false
        synchronized(items) {
            val idx = items.indexOfFirst { it.id == id }
            if (idx > 0) {
                val cur = items[idx]
                if (cur.state == "queued" || cur.state == "paused") {
                    val moved = cur.copy(state = "queued", error = "", speedBytesPerSec = 0L)
                    items.removeAt(idx)
                    val insertAt = items.indexOfFirst { it.state != "downloading" }.let { if (it < 0) items.size else it }
                    items.add(insertAt, moved)
                    changed = true
                }
            }
        }
        if (changed) {
            publish(persist = true, immediatePersist = false)
            pumpQueue()
        }
    }

    fun pauseAll() {
        val activeToStop = mutableListOf<String>()
        var changed = false
        synchronized(items) {
            for (i in items.indices) {
                val cur = items[i]
                if (cur.state == "queued" || cur.state == "downloading") {
                    if (cur.state == "downloading") activeToStop.add(cur.id)
                    items[i] = cur.copy(state = "paused", error = "", speedBytesPerSec = 0L)
                    changed = true
                }
            }
        }
        for (id in activeToStop) {
            stopReasons[id] = "pause"
            activeCalls.remove(id)?.cancel()
            jobs[id]?.cancel()
        }
        if (changed) publish(persist = true, immediatePersist = false)
    }

    fun resumeAll() {
        var changed = false
        synchronized(items) {
            for (i in items.indices) {
                val cur = items[i]
                if (cur.state == "paused" || cur.state == "interrupted") {
                    items[i] = cur.copy(state = "queued", error = "", speedBytesPerSec = 0L)
                    stopReasons.remove(cur.id)
                    changed = true
                }
            }
        }
        if (changed) {
            publish(persist = true, immediatePersist = false)
            pumpQueue()
        }
    }

    fun retryFailed() {
        var changed = false
        synchronized(items) {
            for (i in items.indices) {
                val cur = items[i]
                if (cur.state in setOf("failed", "interrupted", "cancelled")) {
                    tempFileFor(cur.id).delete()
                    items[i] = cur.copy(
                        state = "queued",
                        sourceUrl = "",
                        received = 0L,
                        total = 0L,
                        speedBytesPerSec = 0L,
                        error = "",
                    )
                    stopReasons.remove(cur.id)
                    changed = true
                }
            }
        }
        if (changed) {
            publish(persist = true, immediatePersist = false)
            pumpQueue()
        }
    }

    suspend fun exportToTree(id: String, treeUri: Uri) = withContext(Dispatchers.IO) {
        exportLock.withLock {
            val item = items().firstOrNull { it.id == id && it.state == "complete" } ?: return@withLock
            val treeDocId = android.provider.DocumentsContract.getTreeDocumentId(treeUri)
            val parentDocUri = android.provider.DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocId)
            val (ext, mime) = audioFormat(item)
            val displayName = exportName(item).let { if (it.endsWith(".$ext", true)) it else "$it.$ext" }
            val createdUri = android.provider.DocumentsContract.createDocument(
                context.contentResolver,
                parentDocUri,
                mime,
                displayName,
            ) ?: throw IllegalStateException("无法在所选目录创建文件")
            context.contentResolver.openOutputStream(createdUri, "w")?.use { output ->
                File(item.path).inputStream().use { it.copyTo(output, 65536) }
            } ?: throw IllegalStateException("无法写入所选目录")
            val nextUris = (item.exportedUris + createdUri.toString()).toMutableList()
            val lrcFile = resolveSandboxLyricFile(item)
            if (lrcFile != null) {
                runCatching {
                    val lrcName = displayName.substringBeforeLast('.') + ".lrc"
                    val lrcUri = android.provider.DocumentsContract.createDocument(
                        context.contentResolver,
                        parentDocUri,
                        "text/plain",
                        lrcName,
                    )
                    if (lrcUri != null) {
                        context.contentResolver.openOutputStream(lrcUri, "w")?.use { out ->
                            lrcFile.inputStream().use { it.copyTo(out, 16384) }
                        }
                        nextUris.add(lrcUri.toString())
                    }
                }
            }
            replace(item.copy(publicUri = createdUri.toString(), publicLocation = "系统所选目录", exportError = "", exportedUris = nextUris.distinct()), true)
        }
    }

    suspend fun exportOfflineToTree(song: Song, treeUri: Uri): Boolean {
        val item = items().firstOrNull { it.song.key == song.key && it.state == "complete" } ?: return false
        if (!File(item.path).exists()) return false
        exportToTree(item.id, treeUri)
        return true
    }

    /** Completed files keep their offline cache while a public copy is indexed by Android. */
    suspend fun exportPublic(id: String) = withContext(Dispatchers.IO) {
        if (Build.VERSION.SDK_INT < 29) return@withContext
        exportLock.withLock {
            val item = items().firstOrNull { it.id == id && it.state == "complete" } ?: return@withLock
            if (item.publicUri.isNotEmpty()) {
                val existing = Uri.parse(item.publicUri)
                val valid = runCatching {
                    context.contentResolver.openAssetFileDescriptor(existing, "r")?.use { it.length == File(item.path).length() } ?: false
                }.getOrDefault(false)
                if (valid) {
                    if (item.publicLocation == "Music/LxMine") {
                        context.contentResolver.update(existing, ContentValues().apply { put(MediaStore.Audio.Media.IS_PENDING, 0) }, null, null)
                    }
                    replace(item.copy(exportError = ""), true)
                    return@withLock
                }
                if (item.publicLocation == "Music/LxMine") runCatching { context.contentResolver.delete(existing, null, null) }
            }
            var uri: Uri? = null
            try {
                val file = File(item.path)
                val values = ContentValues().apply {
                    put(MediaStore.Audio.Media.DISPLAY_NAME, exportName(item))
                    put(MediaStore.Audio.Media.MIME_TYPE, audioFormat(item).second)
                    put(MediaStore.Audio.Media.RELATIVE_PATH, Environment.DIRECTORY_MUSIC + "/LxMine")
                    put(MediaStore.Audio.Media.IS_PENDING, 1)
                    put(MediaStore.Audio.Media.TITLE, item.song.name)
                    put(MediaStore.Audio.Media.ARTIST, item.song.singer)
                    put(MediaStore.Audio.Media.ALBUM, item.song.albumName)
                    put(MediaStore.Audio.Media.DURATION, item.song.durationMs)
                }
                uri = context.contentResolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                    ?: throw IllegalStateException("无法创建系统音乐文件")
                replace(item.copy(publicUri = uri.toString(), publicLocation = "Music/LxMine", exportError = "正在保存到系统"), true)
                context.contentResolver.openOutputStream(uri, "w")?.use { output ->
                    file.inputStream().use { it.copyTo(output, 65536) }
                } ?: throw IllegalStateException("无法写入系统音乐文件")
                context.contentResolver.update(uri, ContentValues().apply { put(MediaStore.Audio.Media.IS_PENDING, 0) }, null, null)
                val nextUris = (item.exportedUris + uri.toString()).toMutableList()
                val lrcFile = resolveSandboxLyricFile(item)
                if (lrcFile != null && Build.VERSION.SDK_INT >= 29) {
                    runCatching {
                        val lrcName = exportName(item).substringBeforeLast('.') + ".lrc"
                        val lrcVals = ContentValues().apply {
                            put(MediaStore.Downloads.DISPLAY_NAME, lrcName)
                            put(MediaStore.Downloads.MIME_TYPE, "text/plain")
                            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/LxMine")
                            put(MediaStore.Downloads.IS_PENDING, 1)
                        }
                        val lrcUri = context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, lrcVals)
                        if (lrcUri != null) {
                            context.contentResolver.openOutputStream(lrcUri, "w")?.use { out ->
                                lrcFile.inputStream().use { it.copyTo(out, 16384) }
                            }
                            context.contentResolver.update(lrcUri, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
                            nextUris.add(lrcUri.toString())
                        }
                    }
                }
                replace(item.copy(publicUri = uri.toString(), publicLocation = "Music/LxMine", exportError = "", exportedUris = nextUris.distinct()), true)
            } catch (error: Exception) {
                uri?.let { runCatching { context.contentResolver.delete(it, null, null) } }
                replace(item.copy(exportError = error.message ?: "保存到系统失败"), true)
                notifyError("音乐已下载，保存到系统失败：${error.message}")
            }
        }
    }

    fun readLyricText(item: MusicDownload): String =
        resolveSandboxLyricFile(item)?.let { runCatching { it.readText(Charsets.UTF_8) }.getOrDefault("") }.orEmpty()

    private fun resolveSandboxLyricFile(item: MusicDownload): File? {
        val explicit = item.lyricPath.takeIf { it.isNotBlank() }?.let { File(it) }
        if (explicit != null && explicit.isFile) return explicit
        val fallback = File(dir, "${item.id}.lrc")
        return if (fallback.isFile) fallback else null
    }

    fun exportName(item: MusicDownload): String {
        val name = listOf(item.song.singer, item.song.name).filter { it.isNotBlank() }.joinToString(" - ")
            .replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), "_").take(160).ifBlank { "LxMine" }
        return "$name.${audioFormat(item).first}"
    }

    private fun readAudioHeader(file: File): ByteArray = file.inputStream().use { input ->
        val buf = ByteArray(64)
        buf.copyOf(input.read(buf).coerceAtLeast(0))
    }

    private fun sniffAudioFile(bytes: ByteArray): Pair<String, String> {
        val prefix = String(bytes, Charsets.ISO_8859_1)
        return when {
            prefix.startsWith("fLaC") -> "flac" to "audio/flac"
            prefix.startsWith("OggS") -> "ogg" to "audio/ogg"
            prefix.startsWith("RIFF") && prefix.length >= 12 && prefix.substring(8, 12) == "WAVE" -> "wav" to "audio/wav"
            prefix.length >= 8 && prefix.substring(4, 8) == "ftyp" -> "m4a" to "audio/mp4"
            prefix.startsWith("ID3") -> "mp3" to "audio/mpeg"
            bytes.size >= 2 && (bytes[0].toInt() and 0xFF) == 0xFF && (bytes[1].toInt() and 0xE0) == 0xE0 -> "mp3" to "audio/mpeg"
            else -> "" to ""
        }
    }

    private fun audioFormat(item: MusicDownload): Pair<String, String> {
        val format = sniffAudioFile(readAudioHeader(File(item.path)))
        return if (format.first.isNotEmpty()) format else "bin" to "application/octet-stream"
    }

    suspend fun exportTo(id: String, uri: Uri) = withContext(Dispatchers.IO) {
        exportLock.withLock {
            val item = items().firstOrNull { it.id == id && it.state == "complete" } ?: return@withLock
            context.contentResolver.openOutputStream(uri, "w")?.use { output ->
                File(item.path).inputStream().use { it.copyTo(output, 65536) }
            } ?: throw IllegalStateException("无法写入所选位置")
            val nextUris = (item.exportedUris + uri.toString()).distinct()
            replace(item.copy(publicUri = uri.toString(), publicLocation = "系统所选位置", exportError = "", exportedUris = nextUris), true)
        }
    }

    private fun replaceInMemory(item: MusicDownload) {
        synchronized(items) {
            val index = items.indexOfFirst { it.id == item.id }
            if (index >= 0) items[index] = item
        }
    }

    private fun replaceProgress(item: MusicDownload) {
        replaceInMemory(item)
        emitProgressCoalesced()
    }

    private fun replace(item: MusicDownload, persist: Boolean = false) {
        replaceInMemory(item)
        publish(persist = persist, immediatePersist = false)
    }

    private suspend fun download(
        item: MusicDownload,
        temp: File,
        url: String,
        update: (MusicDownload) -> Unit,
    ) = withContext(Dispatchers.IO) {
        var resumeOffset = if (temp.isFile && temp.length() > 0L) temp.length() else 0L
        val reqBuilder = Request.Builder()
            .url(url)
            .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36")
            .header("Accept-Encoding", "identity")
        val lowUrl = url.lowercase()
        when {
            "163.com" in lowUrl || "126.net" in lowUrl -> reqBuilder.header("Referer", "https://music.163.com/")
            "qq.com" in lowUrl || "qqmusic" in lowUrl -> reqBuilder.header("Referer", "https://y.qq.com/")
            "kugou.com" in lowUrl -> reqBuilder.header("Referer", "https://www.kugou.com/")
            "kuwo.cn" in lowUrl || "kwcdn" in lowUrl -> reqBuilder.header("Referer", "https://www.kuwo.cn/")
        }
        if (resumeOffset > 0L) {
            reqBuilder.header("Range", "bytes=$resumeOffset-")
        }
        val call = downloadHttp.newCall(reqBuilder.build())
        activeCalls[item.id] = call
        call.execute().use { response ->
            if (response.code == 416 && resumeOffset > 0L) {
                temp.delete()
                throw IllegalStateException("断点位置失效，请重试")
            }
            if (!response.isSuccessful) throw IllegalStateException("音源服务器返回 HTTP ${response.code}")
            val body = response.body ?: throw IllegalStateException("下载响应为空")
            val contentType = response.header("Content-Type").orEmpty()
            if (contentType.contains("text/html", true) || contentType.contains("application/json", true)) {
                throw IllegalStateException("音源返回了错误页面，未保存为歌曲")
            }
            val isPartial = response.code == 206 && resumeOffset > 0L
            if (!isPartial) {
                resumeOffset = 0L
                temp.delete()
            }
            val contentLen = body.contentLength()
            val contentRange = response.header("Content-Range").orEmpty()
            val total = if (isPartial && contentRange.contains('/')) {
                contentRange.substringAfterLast('/').toLongOrNull()
                    ?: if (contentLen > 0L) resumeOffset + contentLen else item.total
            } else if (contentLen > 0L) {
                resumeOffset + contentLen
            } else {
                0L
            }
            var received = resumeOffset
            var lastSpeedAt = System.currentTimeMillis()
            var lastSpeedBytes = received
            var smoothRate = 0.0
            var lastLocalUpdate = 0L
            FileOutputStream(temp, isPartial).use { output ->
                body.byteStream().use { input ->
                    val buffer = ByteArray(128 * 1024)
                    while (true) {
                        if (stopReasons.containsKey(item.id)) {
                            throw IllegalStateException(stopReasons[item.id] ?: "已取消")
                        }
                        val read = input.read(buffer)
                        if (read <= 0) break
                        output.write(buffer, 0, read)
                        received += read
                        val now = System.currentTimeMillis()
                        if (now - lastSpeedAt >= 450L) {
                            val dt = (now - lastSpeedAt) / 1000.0
                            val instant = if (dt > 0) (received - lastSpeedBytes) / dt else 0.0
                            smoothRate = if (smoothRate > 0) smoothRate * 0.45 + instant * 0.55 else instant
                            lastSpeedAt = now
                            lastSpeedBytes = received
                        }
                        if (now - lastLocalUpdate >= 450L) {
                            lastLocalUpdate = now
                            update(
                                item.copy(
                                    received = received,
                                    total = if (total > 0L) total else received,
                                    speedBytesPerSec = smoothRate.toLong().coerceAtLeast(0L),
                                )
                            )
                        }
                    }
                }
                output.flush()
            }
            if (received <= 0L) throw IllegalStateException("下载文件为空")
            if (total > 0L && received != total) throw IllegalStateException("下载文件不完整")
            val prefix = temp.inputStream().use { input ->
                val bytes = ByteArray(minOf(64L, temp.length()).toInt())
                val read = input.read(bytes)
                String(bytes, 0, maxOf(read, 0), Charsets.ISO_8859_1).trim().lowercase()
            }
            if (prefix.startsWith("<!doctype") || prefix.startsWith("<html") || prefix.startsWith("{") || prefix.startsWith("[")) {
                temp.delete()
                throw IllegalStateException("音源返回了错误页面，未保存为歌曲")
            }
            update(item.copy(received = received, total = if (total > 0L) total else received, speedBytesPerSec = 0L))
        }
    }

    fun cancel(id: String) {
        val item = items().firstOrNull { it.id == id } ?: return
        if (item.state !in setOf("downloading", "queued", "paused")) return
        val wasActive = item.state == "downloading"
        stopReasons[id] = "cancel"
        replace(item.copy(state = "cancelled", error = "已取消", speedBytesPerSec = 0L), persist = true)
        if (wasActive) {
            activeCalls.remove(id)?.cancel()
            jobs.remove(id)?.cancel()
        }
        tempFileFor(id).delete()
        pumpQueue()
    }

    fun updateCovers(covers: Map<String, String>) {
        if (covers.isEmpty()) return
        var changed = false
        synchronized(items) {
            for (i in items.indices) {
                val cur = items[i]
                if (cur.song.coverUrl.isNotEmpty()) continue
                val found = covers[cur.song.key].orEmpty().trim()
                if (found.isNotEmpty()) {
                    items[i] = cur.copy(song = cur.song.copy(coverUrl = found))
                    changed = true
                }
            }
        }
        if (changed) publish(persist = true, immediatePersist = false)
    }

    private fun isUriAccessible(uri: Uri): Boolean {
        if (uri.scheme == "file") {
            val path = uri.path ?: return false
            return File(path).exists()
        }
        return runCatching {
            context.contentResolver.openAssetFileDescriptor(uri, "r")?.use { true } ?: false
        }.getOrDefault(false)
    }

    /** 返回 1 表示已删除，0 表示原本已不存在，-1 表示仍存在且删除失败。 */
    private fun deletePublicCopy(publicUriText: String): Int {
        if (publicUriText.isBlank()) return 0
        val uri = runCatching { Uri.parse(publicUriText) }.getOrNull() ?: return 0
        if (uri.scheme == "file") {
            val f = uri.path?.let { File(it) } ?: return 0
            if (!f.exists()) return 0
            runCatching { f.delete() }
            return if (!f.exists()) 1 else -1
        }
        val existedBefore = isUriAccessible(uri)
        val deletedByDoc = runCatching {
            android.provider.DocumentsContract.deleteDocument(context.contentResolver, uri)
        }.getOrDefault(false)
        var deletedRows = 0
        if (!deletedByDoc) {
            deletedRows = runCatching { context.contentResolver.delete(uri, null, null) }.getOrDefault(0)
        }
        val stillExists = isUriAccessible(uri)
        return when {
            !stillExists && (deletedByDoc || deletedRows > 0 || existedBefore) -> 1
            !stillExists -> 0
            else -> -1
        }
    }

    /** 兜底按 DISPLAY_NAME + Music/LxMine 清理本应用写入 MediaStore 的公共音频副本。 */
    private fun deleteMediaStoreFallback(item: MusicDownload): Int {
        if (Build.VERSION.SDK_INT < 29) return 0
        var removed = 0
        val expectedName = exportName(item)
        val baseWithoutExt = expectedName.substringBeforeLast('.')
        runCatching {
            val projection = arrayOf(MediaStore.Audio.Media._ID, MediaStore.Audio.Media.DISPLAY_NAME)
            val selection = "${MediaStore.Audio.Media.RELATIVE_PATH} LIKE ? AND (${MediaStore.Audio.Media.DISPLAY_NAME} = ? OR ${MediaStore.Audio.Media.DISPLAY_NAME} LIKE ?)"
            val args = arrayOf("%Music/LxMine%", expectedName, "$baseWithoutExt%")
            context.contentResolver.query(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, projection, selection, args, null)?.use { cursor ->
                val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                while (cursor.moveToNext()) {
                    val rowId = cursor.getLong(idCol)
                    val rowUri = android.content.ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, rowId)
                    val rows = runCatching { context.contentResolver.delete(rowUri, null, null) }.getOrDefault(0)
                    if (rows > 0) removed += rows
                }
            }
        }
        return removed
    }

    /** 清掉已完成/失败记录；仅当 deleteSourceFile 为 true 时一并删除本地音频与已导出文件。 */
    fun remove(id: String, deleteSourceFile: Boolean = false): DownloadRemoveResult =
        removeBatch(listOf(id), deleteSourceFile)

    fun removeBatch(ids: List<String>, deleteSourceFile: Boolean = false): DownloadRemoveResult {
        if (ids.isEmpty()) return DownloadRemoveResult()
        val targetSet = ids.toSet()
        val snapshot = items().filter { it.id in targetSet }
        if (snapshot.isEmpty()) return DownloadRemoveResult()
        val removedPaths = mutableListOf<String>()
        val removedSongKeys = mutableListOf<String>()
        var deletedFileCount = 0
        var failedFileCount = 0
        for (item in snapshot) {
            if (item.state in setOf("downloading", "queued", "paused")) cancel(item.id)
            tempFileFor(item.id).delete()
            removedSongKeys.add(item.song.key)
            if (deleteSourceFile) {
                if (item.path.startsWith(dir.absolutePath + File.separator)) {
                    val f = File(item.path)
                    val existed = f.exists()
                    if (existed) runCatching { f.delete() }
                    if (!f.exists()) {
                        if (existed) deletedFileCount += 1
                        removedPaths.add(item.path)
                    } else {
                        failedFileCount += 1
                    }
                }
                resolveSandboxLyricFile(item)?.let { lf ->
                    if (lf.absolutePath.startsWith(dir.absolutePath + File.separator)) {
                        runCatching { lf.delete() }
                    }
                }
                val allPublicUris = (item.exportedUris + item.publicUri).filter { it.isNotBlank() }.distinct()
                for (uriText in allPublicUris) {
                    when (deletePublicCopy(uriText)) {
                        1 -> deletedFileCount += 1
                        -1 -> failedFileCount += 1
                    }
                }
                deletedFileCount += deleteMediaStoreFallback(item)
            }
        }
        synchronized(items) { items.removeAll { it.id in targetSet } }
        publish(persist = true, immediatePersist = true)
        pumpQueue()
        return DownloadRemoveResult(
            removedPaths = removedPaths,
            removedSongKeys = removedSongKeys,
            deletedFileCount = deletedFileCount,
            failedFileCount = failedFileCount,
        )
    }
}
