package com.lxlia.player.audio

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.AudioTimestamp
import android.media.AudioTrack
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import com.lxlia.player.lx.LanDevice
import com.lxlia.player.model.Song
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.util.UUID
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.PriorityBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.roundToInt
import kotlin.math.sqrt

data class SoundfieldNodeState(
    val id: String,
    val name: String,
    val platform: String,
    val isSelf: Boolean,
    val address: String = "",
    val x: Float = 0f,
    val y: Float = 0f,
    val role: String = "auto",
    val badge: String = "全频",
    val roleLabel: String = "自动空间",
    val gain: Float = 1f,
    val delayMs: Float = 0f,
    val autoHaasDelayMs: Float = 0f,
    val effectiveDelayMs: Float = 0f,
    val rttMs: Float = 0f,
    val clockOffsetMs: Float = 0f,
    val level: Float = 0f,
    val status: String = "connected",
)

data class SoundfieldSlaveInfo(
    val sid: String,
    val masterId: String,
    val masterName: String,
    val masterPlatform: String,
    val role: String,
    val badge: String,
    val roleLabel: String,
    val gain: Float,
    val delayMs: Float,
    val clockOffsetMs: Float,
    val rttMs: Float,
    val playing: Boolean,
    val song: Song? = null,
    val songName: String = "",
    val songArtist: String = "",
    val songCover: String = "",
    val posMs: Long = 0L,
    val posAtMasterMs: Long = 0L,
    val lyricLine: String = "",
    val lyricNext: String = "",
    val lyricTrans: String = "",
    val modeKind: String = "pcm",
)

data class SoundfieldPendingInvite(
    val sid: String,
    val masterId: String,
    val masterName: String,
    val masterPlatform: String,
    val role: String,
    val roleLabel: String,
    val songName: String,
    val songArtist: String,
)

data class SoundfieldPresetNode(
    val id: String,
    val name: String,
    val platform: String,
    val isSelf: Boolean,
    val x: Float,
    val y: Float,
    val role: String,
    val gain: Float,
    val delayMs: Float,
)

data class SoundfieldRoomPreset(
    val id: String,
    val name: String,
    val preset: String,
    val savedAt: Long,
    val nodes: List<SoundfieldPresetNode>,
)

data class SoundfieldSnapshot(
    val mode: String = "idle", // "idle" | "master" | "slave"
    val active: Boolean = false,
    val sessionId: String = "",
    val leaderId: String = "",
    val preset: String = "auto",
    val selfId: String = "",
    val selfName: String = "Android",
    val leadMs: Int = SoundfieldMath.TARGET_LEAD_MS,
    val avgRttMs: Float = 0f,
    val syncState: String = "idle", // "idle" | "checking" | "synced"
    val syncText: String = "",
    val barrierId: Int = 0,
    val nodes: List<SoundfieldNodeState> = emptyList(),
    val slave: SoundfieldSlaveInfo? = null,
    val pendingInvite: SoundfieldPendingInvite? = null,
    val presets: List<SoundfieldRoomPreset> = emptyList(),
)

/**
 * Android 跨端多设备自组声场引擎 (`lxmine-soundfield/1`, UDP 41236)。
 * - 全设备统一拓扑视图（仅蓝色高亮本机），不分主次 UI；
 * - 任意设备双向控制摆位/预设/声道/音量/延时/切歌/播放暂停/进度；
 * - 变动自动触发全设备智能同步自检门禁 (barrier-prepare -> min-RTT 突发时钟锁定 -> 预缓冲预定位 -> barrier-ready -> barrier-commit)。
 */
object SoundfieldEngine {

    private const val PRESETS_FILE = "soundfield_presets.json"
    private const val ANDROID_PCM_LATENCY_MS = 38.0
    private const val DEFAULT_HARMONY_PCM_LATENCY_MS = 105.0
    private const val ANDROID_URL_LATENCY_MS = 82.0
    private const val BARRIER_MIN_HOLD_MS = 720L
    private const val BARRIER_ROUND2_CHECK_MS = 840L
    private const val BARRIER_MAX_CAP_MS = 1950L
    private const val BARRIER_SPREAD_LIMIT_MS = 14.0
    private const val LAST_SESSION_TTL_MS = 30L * 60L * 1000L

    private class ClockSample(val rtt: Double, val offset: Double)

    private class SlaveRecord(
        val id: String,
        var name: String,
        var platform: String,
        var address: String,
        var x: Float,
        var y: Float,
        var role: String,
        var gain: Float,
        var delayMs: Float,
        var rttMs: Double = 0.0,
        var clockOffsetMs: Double = 0.0,
        val samples: ArrayDeque<ClockSample> = ArrayDeque(),
        val barrierSamples: ArrayDeque<ClockSample> = ArrayDeque(),
        @Volatile var barrierLatencyOk: Boolean = false,
        @Volatile var barrierSpreadMs: Double = 999.0,
        var subState: SoundfieldMath.SubFilterState = SoundfieldMath.SubFilterState(SoundfieldMath.DEFAULT_SAMPLE_RATE, 130.0),
        var level: Float = 0f,
        var status: String = "inviting",
        var wasConnected: Boolean = false,
        var lastReinviteAt: Long = 0L,
        var lastSeen: Long = System.currentTimeMillis(),
        var outputLatencyMs: Double = 42.0,
    )

    private class PeerMirrorNode(
        val id: String,
        var name: String,
        var platform: String,
        var x: Float,
        var y: Float,
        var role: String,
        var gain: Float,
        var delayMs: Float,
        var rttMs: Float,
        var level: Float,
        var status: String,
    )

    private class SlaveSessionState(
        val sid: String,
        val sessionHash: Int,
        val masterId: String,
        var masterName: String,
        val masterPlatform: String,
        val masterAddr: String,
        var masterHttpPort: Int = 0,
        var role: String,
        var x: Float,
        var y: Float,
        var gain: Float,
        var delayMs: Float,
        var preset: String = "auto",
        var clockOffsetMs: Double = 0.0,
        var rttMs: Double = 0.0,
        var playing: Boolean = false,
        var song: Song? = null,
        var audioUrl: String = "",
        var posMs: Long = 0L,
        var posAtMasterMs: Long = 0L,
        var lyricLine: String = "",
        var lyricNext: String = "",
        var lyricTrans: String = "",
        var modeKind: String = "pcm",
        var syncState: String = "checking",
        var syncText: String = "正在加入声场并智能自检…",
        var nodes: MutableList<PeerMirrorNode> = mutableListOf(),
        var lastMasterAt: Long = System.currentTimeMillis(),
    )

    private class PendingInviteRecord(
        val sid: String,
        val masterId: String,
        val masterName: String,
        val masterPlatform: String,
        val masterAddr: String,
        val httpPort: Int = 0,
        val role: String,
        val x: Float,
        val y: Float,
        val gain: Float,
        val delayMs: Float,
        val preset: String,
        val sampleRate: Int,
        val channels: Int,
        val playing: Boolean,
        val posMs: Long,
        val posAtMasterMs: Long,
        val audioUrl: String,
        val song: Song?,
        val modeKind: String,
        val nodes: List<PeerMirrorNode>,
        val createdAt: Long = System.currentTimeMillis(),
    )

    private class LastJoinedSession(
        val sid: String,
        val masterId: String,
        val masterName: String,
        val masterPlatform: String,
        var masterAddr: String,
        val at: Long,
    )

    private class SlavePendingPcmBarrier(
        val id: Int,
        @Volatile var probePassed: Int = 0,
        @Volatile var minSnrDb: Double = 99.0,
        @Volatile var sent: Boolean = false,
        val fallbackRunnable: Runnable,
    )

    private class ActiveBarrier(
        val id: Int,
        val reason: String,
        val wantPlaying: Boolean,
        val targetPosMs: Long,
        var round: Int,
        val expectedIds: Set<String>,
        val readyIds: MutableSet<String>,
        val audioOkIds: MutableSet<String>,
        val latencies: MutableMap<String, Double>,
        val startedAt: Long,
        val timeoutRunnable: Runnable,
        val round2Runnable: Runnable,
        var commitRunnable: Runnable? = null,
    )

    private class MasterPcmChunk(val samples: ShortArray, val frames: Int, val sampleRate: Int, val capturedAtMs: Long)

    private class SlavePcmItem(
        val seq: Int,
        val targetLocalMs: Double,
        val sampleRate: Int,
        val channels: Int,
        val pcm: ByteArray,
    ) : Comparable<SlavePcmItem> {
        override fun compareTo(other: SlavePcmItem): Int = (seq - other.seq)
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile private var appContext: Context? = null
    private var deviceIdProvider: () -> String = { "android-local" }
    private var deviceNameProvider: () -> String = { Build.MODEL ?: "Android" }
    private var devicesProvider: () -> List<LanDevice> = { emptyList() }
    private var trustTokenProvider: (String) -> String = { "" }
    private var verifyTrustProvider: (String, String) -> Boolean = { _, _ -> false }
    private var onStateChanged: ((SoundfieldSnapshot) -> Unit)? = null
    private var onPauseLocalForSlave: (() -> Unit)? = null
    private var onLeaderBarrierHold: ((wantPlaying: Boolean, targetPosMs: Long) -> Unit)? = null
    private var onLeaderBarrierCommit: ((wantPlaying: Boolean, targetPosMs: Long, startAtMasterMs: Long) -> Unit)? = null
    private var onRemotePlaybackCmd: ((action: String, op: String, posMs: Long, song: Song?) -> Unit)? = null

    @Volatile private var running = false
    @Volatile private var socket: DatagramSocket? = null
    private var rxThread: Thread? = null
    private var timerThread: Thread? = null
    private var pcmTxThread: Thread? = null
    private var slaveAudioThread: Thread? = null

    private val lock = Any()
    @Volatile private var mode: String = "idle"
    private var sessionId: String = ""
    private var sessionHash: Int = 0
    private var activePreset: String = "auto"
    private var pcmSeq: Int = 0
    private var pingSeq: Int = 0

    @Volatile private var syncState: String = "idle"
    @Volatile private var syncText: String = ""
    @Volatile private var barrierId: Int = 0
    @Volatile private var pcmBarrierHeld: Boolean = false
    @Volatile private var masterMaxOutLatMs: Double = ANDROID_PCM_LATENCY_MS
    @Volatile private var masterLatencyCompMs: Float = 0f
    @Volatile private var measuredAndroidPcmLatencyMs: Double = ANDROID_PCM_LATENCY_MS
    @Volatile private var urlIsHeartbeat: Boolean = false
    private var activeBarrier: ActiveBarrier? = null
    private var dragDebounceRunnable: Runnable? = null
    private var lightAlignRunnable: Runnable? = null
    @Volatile private var barrierGraceUntil: Long = 0L
    @Volatile private var urlCommitGraceUntil: Long = 0L
    @Volatile private var urlLastSeekAt: Long = 0L
    @Volatile private var urlSmoothedSpeed: Float = 1.0f
    private var httpPortProvider: () -> Int = { 0 }
    @Volatile private var leaderLyricsCache: JSONObject? = null
    @Volatile private var lastBgGuardActive: Boolean = false
    private var wakeLock: android.os.PowerManager.WakeLock? = null
    private var wifiLock: android.net.wifi.WifiManager.WifiLock? = null

    // Leader local state (read lock-free by SoftwareAudioFxProcessor)
    private var masterX: Float = -0.56f
    private var masterY: Float = -0.48f
    private var masterRole: String = "auto"
    @Volatile private var masterGainVal: Float = 1.0f
    private var masterDelayMsVal: Float = 0f
    @Volatile private var masterLevel: Float = 0f
    @Volatile private var cachedMasterWeights: SoundfieldMath.SpatialWeights =
        SoundfieldMath.resolveSpatialWeights("auto", -0.56f, -0.48f, 1f)
    @Volatile private var cachedMasterDelayMs: Float = SoundfieldMath.TARGET_LEAD_MS.toFloat()
    @Volatile private var hasConnectedSlaves: Boolean = false

    private val slaves = ConcurrentHashMap<String, SlaveRecord>()
    @Volatile private var slaveSession: SlaveSessionState? = null
    @Volatile private var lastJoinedSession: LastJoinedSession? = null
    @Volatile private var slavePendingPcmBarrier: SlavePendingPcmBarrier? = null
    @Volatile private var slaveBarrierHold: Boolean = false
    @Volatile private var slaveStreamResetGen: Int = 0
    @Volatile private var pendingInvite: PendingInviteRecord? = null
    private var roomPresets: MutableList<SoundfieldRoomPreset> = mutableListOf()

    // Leader playback metadata
    @Volatile private var metaPlaying: Boolean = false
    @Volatile private var metaSong: Song? = null
    @Volatile private var metaPosMs: Long = 0L
    @Volatile private var metaPosAtMasterMs: Long = 0L
    @Volatile private var metaLyricLine: String = ""
    @Volatile private var metaLyricNext: String = ""
    @Volatile private var metaLyricTrans: String = ""
    @Volatile private var metaAudioUrl: String = ""

    private val masterPcmQueue = ArrayBlockingQueue<MasterPcmChunk>(32)
    private val slavePcmQueue = PriorityBlockingQueue<SlavePcmItem>(64)
    @Volatile private var slaveBarrierAcceptAfterMs: Double = 0.0

    @Volatile private var lastEmitAt: Long = 0L
    @Volatile private var lastRmsEmitAt: Long = 0L

    // Fallback URL player when HarmonyOS is audio leader
    private var urlPlayer: MediaPlayer? = null
    private var urlPlayerSrc: String = ""
    @Volatile private var urlPrepared: Boolean = false
    @Volatile private var urlLastSyncPlaying: Boolean = false
    @Volatile private var urlLastPosMs: Long = 0L
    @Volatile private var urlLastPlayAtMaster: Double = 0.0
    @Volatile private var urlLastClockOffset: Double = 0.0
    @Volatile private var urlLastDelayMs: Double = 0.0
    @Volatile private var urlMaxOutputLatencyMs: Double = ANDROID_URL_LATENCY_MS
    private var urlCommitRunnable: Runnable? = null

    // --- Fast lock-free getters for SoftwareAudioFxProcessor ---
    fun isMasterActive(): Boolean = mode == "master" && hasConnectedSlaves
    fun isActive(): Boolean = (mode == "master" && hasConnectedSlaves) || (mode == "slave" && slaveSession != null)
    fun masterWeights(): SoundfieldMath.SpatialWeights = cachedMasterWeights
    fun masterGain(): Float = masterGainVal
    fun masterTargetDelayMs(): Float = cachedMasterDelayMs

    fun getLeaderLyricsPayload(): JSONObject {
        val cached = leaderLyricsCache
        if (mode != "master" || cached == null) {
            return JSONObject().put("ok", false).put("sid", sessionId).put("songKey", "").put("lines", JSONArray()).put("translation", JSONArray()).put("romaji", JSONArray())
        }
        return JSONObject(cached.toString()).put("ok", true).put("sid", sessionId)
    }

    fun fetchLeaderLyrics(): JSONObject? {
        val sl = slaveSession ?: return null
        if (mode != "slave" || sl.masterAddr.isEmpty()) return null
        val online = devicesProvider().firstOrNull { it.id == sl.masterId }
        val port = if (sl.masterHttpPort > 0) sl.masterHttpPort else (online?.port ?: 0)
        if (port <= 0) return null
        return runCatching {
            val url = "http://${sl.masterAddr}:$port/soundfield/lyrics?sid=${java.net.URLEncoder.encode(sl.sid, "UTF-8")}"
            val req = okhttp3.Request.Builder().url(url).get().build()
            val client = com.lxlia.player.lx.Http.client.newBuilder()
                .connectTimeout(1800, java.util.concurrent.TimeUnit.MILLISECONDS)
                .readTimeout(2200, java.util.concurrent.TimeUnit.MILLISECONDS)
                .build()
            client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@use null
                val body = resp.body?.string().orEmpty()
                if (body.isBlank()) null else JSONObject(body)
            }
        }.getOrNull()
    }

    private fun updateBackgroundPowerLocks(active: Boolean) {
        if (active == lastBgGuardActive) return
        lastBgGuardActive = active
        val ctx = appContext ?: return
        if (active) {
            runCatching {
                val pm = ctx.getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
                if (wakeLock == null && pm != null) {
                    wakeLock = pm.newWakeLock(android.os.PowerManager.PARTIAL_WAKE_LOCK, "LxMine:Soundfield").apply {
                        setReferenceCounted(false)
                    }
                }
                if (wakeLock?.isHeld == false) wakeLock?.acquire(6L * 60L * 60L * 1000L)
            }
            runCatching {
                val wm = ctx.applicationContext.getSystemService(Context.WIFI_SERVICE) as? android.net.wifi.WifiManager
                if (wifiLock == null && wm != null) {
                    val modeFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        android.net.wifi.WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                    } else {
                        @Suppress("DEPRECATION")
                        android.net.wifi.WifiManager.WIFI_MODE_FULL_HIGH_PERF
                    }
                    wifiLock = wm.createWifiLock(modeFlag, "LxMine:SoundfieldWifi").apply {
                        setReferenceCounted(false)
                    }
                }
                if (wifiLock?.isHeld == false) wifiLock?.acquire()
            }
            runCatching {
                ctx.startService(android.content.Intent(ctx, PlaybackService::class.java))
            }
            mainHandler.post { runCatching { PlaybackController.onSessionStateRefresh?.invoke() } }
        } else {
            runCatching { if (wakeLock?.isHeld == true) wakeLock?.release() }
            runCatching { if (wifiLock?.isHeld == true) wifiLock?.release() }
            mainHandler.post { runCatching { PlaybackController.onSessionStateRefresh?.invoke() } }
        }
    }

    fun init(
        context: Context,
        deviceId: () -> String,
        deviceName: () -> String,
        devices: () -> List<LanDevice>,
        httpPort: () -> Int = { 0 },
        trustTokenFor: (String) -> String,
        verifyTrust: (String, String) -> Boolean,
        onState: (SoundfieldSnapshot) -> Unit,
        onPauseLocal: () -> Unit,
        onBarrierHold: (wantPlaying: Boolean, targetPosMs: Long) -> Unit = { _, _ -> },
        onBarrierCommit: (wantPlaying: Boolean, targetPosMs: Long, startAtMasterMs: Long) -> Unit = { _, _, _ -> },
        onRemoteCmd: (action: String, op: String, posMs: Long, song: Song?) -> Unit = { _, _, _, _ -> },
    ) {
        appContext = context.applicationContext
        deviceIdProvider = deviceId
        deviceNameProvider = deviceName
        devicesProvider = devices
        httpPortProvider = httpPort
        trustTokenProvider = trustTokenFor
        verifyTrustProvider = verifyTrust
        onStateChanged = onState
        onPauseLocalForSlave = onPauseLocal
        onLeaderBarrierHold = onBarrierHold
        onLeaderBarrierCommit = onBarrierCommit
        onRemotePlaybackCmd = onRemoteCmd
        synchronized(lock) {
            roomPresets = loadRoomPresets().toMutableList()
            refreshMasterDspCacheLocked()
        }
        start()
        emitState(force = true)
    }

    fun start() {
        if (running) return
        running = true
        runCatching {
            val sock = DatagramSocket(null)
            sock.reuseAddress = true
            sock.soTimeout = 1000
            sock.bind(InetSocketAddress(SoundfieldMath.PORT))
            socket = sock
        }.onFailure {
            running = false
            return
        }
        rxThread = thread(name = "SoundfieldRx", isDaemon = true) { rxLoop() }
        timerThread = thread(name = "SoundfieldTimer", isDaemon = true) { timerLoop() }
        pcmTxThread = thread(name = "SoundfieldPcmTx", isDaemon = true) { pcmTxLoop() }
    }

    fun stop() {
        dissolve()
        running = false
        runCatching { socket?.close() }
        socket = null
        stopSlaveAudio()
        stopUrlPlayer()
    }

    private fun canonicalSourceCode(raw: String?): String {
        return when (raw?.trim()?.lowercase()) {
            "hw", "huawei" -> "hw"
            "wy", "netease" -> "wy"
            "tx", "qq" -> "tx"
            "kw", "kuwo" -> "kw"
            "kg", "kugou" -> "kg"
            "mg", "migu" -> "mg"
            "qishui" -> "qishui"
            "local" -> "local"
            else -> "wy"
        }
    }

    private fun songToCtrlJson(song: Song?): Any {
        if (song == null) return JSONObject.NULL
        val obj = JSONObject()
            .put("source", canonicalSourceCode(song.source))
            .put("id", song.id)
            .put("name", song.name)
            .put("singer", song.singer)
            .put("artist", song.singer)
            .put("albumName", song.albumName)
            .put("albumId", song.albumId)
            .put("durationMs", song.durationMs)
            .put("coverUrl", song.coverUrl)
            .put("cover", song.coverUrl)
            .put("hash", song.hash ?: "")
            .put("strMediaMid", song.strMediaMid)
            .put("songId", song.songId)
        if (song.hashes.isNotEmpty()) {
            val hObj = JSONObject()
            song.hashes.forEach { (k, v) -> if (v.isNotEmpty()) hObj.put(k, v) }
            obj.put("hashes", hObj)
        }
        if (song.qualitys.isNotEmpty()) {
            obj.put("qualitys", JSONArray(song.qualitys))
        }
        return obj
    }

    private fun songFromCtrlJson(obj: JSONObject?): Song? {
        if (obj == null) return null
        val name = obj.optString("name").trim()
        val id = obj.optString("id").trim()
            .ifEmpty { obj.optString("songmid").trim() }
            .ifEmpty { obj.optString("mid").trim() }
            .ifEmpty { obj.optString("copyrightId").trim() }
            .ifEmpty { obj.optString("songId").trim() }
        if (name.isEmpty() && id.isEmpty()) return null
        val singer = obj.optString("singer").ifEmpty { obj.optString("artist") }.trim()
        val cover = obj.optString("coverUrl").ifEmpty { obj.optString("cover") }.trim()
        val hashes = mutableMapOf<String, String>()
        obj.optJSONObject("hashes")?.let { hObj ->
            hObj.keys().forEach { k ->
                val v = hObj.optString(k).trim()
                if (v.isNotEmpty()) hashes[k] = v
            }
        }
        val qualitys = mutableListOf<String>()
        obj.optJSONArray("qualitys")?.let { arr ->
            for (i in 0 until arr.length()) {
                arr.optString(i).trim().takeIf { it.isNotEmpty() }?.let(qualitys::add)
            }
        }
        val srcRaw = obj.optString("source").ifEmpty { obj.optString("provider") }
        return Song(
            source = canonicalSourceCode(srcRaw),
            hash = obj.optString("hash").ifEmpty { null },
            hashes = hashes,
            id = id.ifEmpty { "sf-$name" },
            name = name,
            singer = singer,
            albumName = obj.optString("albumName"),
            albumId = obj.optString("albumId"),
            durationMs = obj.optLong("durationMs", 0L).coerceAtLeast(0L),
            qualitys = qualitys,
            coverUrl = cover,
            strMediaMid = obj.optString("strMediaMid"),
            songId = obj.optString("songId"),
        )
    }

    private fun parseNodesArray(arr: JSONArray?): MutableList<PeerMirrorNode> {
        val out = mutableListOf<PeerMirrorNode>()
        if (arr == null) return out
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val id = o.optString("id")
            if (id.isEmpty()) continue
            out.add(
                PeerMirrorNode(
                    id = id,
                    name = o.optString("name", "LxMine 设备"),
                    platform = o.optString("platform", "unknown"),
                    x = o.optDouble("x", 0.0).toFloat(),
                    y = o.optDouble("y", 0.0).toFloat(),
                    role = o.optString("role", "auto").takeIf { it in SoundfieldMath.ROLES } ?: "auto",
                    gain = o.optDouble("gain", 1.0).toFloat().coerceIn(0f, 1.5f),
                    delayMs = o.optDouble("delayMs", 0.0).toFloat().coerceIn(-180f, 180f),
                    rttMs = o.optDouble("rttMs", 0.0).toFloat(),
                    level = o.optDouble("level", 0.0).toFloat(),
                    status = o.optString("status", "connected"),
                )
            )
        }
        return out
    }

    private fun maxNodeRadiusLocked(): Float {
        var maxR = hypot(masterX.toDouble(), masterY.toDouble()).toFloat()
        for (s in slaves.values) {
            val r = hypot(s.x.toDouble(), s.y.toDouble()).toFloat()
            if (r > maxR) maxR = r
        }
        return maxR.coerceAtLeast(0.35f)
    }

    private fun recomputeMasterLatencyBudgetLocked() {
        var mLat = ANDROID_PCM_LATENCY_MS
        for (s in slaves.values) {
            if (s.status == "connected" && s.outputLatencyMs > mLat) {
                mLat = s.outputLatencyMs
            }
        }
        val clampedMax = mLat.coerceIn(20.0, 260.0)
        masterMaxOutLatMs = clampedMax
        masterLatencyCompMs = (clampedMax - ANDROID_PCM_LATENCY_MS).toFloat().coerceIn(0f, 220f)
        refreshMasterDspCacheLocked()
    }

    private fun refreshMasterDspCacheLocked() {
        val maxR = maxNodeRadiusLocked()
        val w = SoundfieldMath.resolveSpatialWeights(masterRole, masterX, masterY, maxR)
        cachedMasterWeights = w
        cachedMasterDelayMs = (SoundfieldMath.TARGET_LEAD_MS + masterLatencyCompMs + masterDelayMsVal + w.autoHaasDelayMs).coerceIn(0f, 560f)
        hasConnectedSlaves = slaves.values.any { it.status == "connected" }
    }

    private fun serializeLeaderNodesLocked(): JSONArray {
        val selfId = deviceIdProvider().ifEmpty { "android-local" }
        val selfName = deviceNameProvider().ifEmpty { "Android" }
        val maxR = maxNodeRadiusLocked()
        val arr = JSONArray()
        val mw = SoundfieldMath.resolveSpatialWeights(masterRole, masterX, masterY, maxR)
        arr.put(
            JSONObject()
                .put("id", selfId)
                .put("name", selfName)
                .put("platform", "android")
                .put("x", masterX.toDouble())
                .put("y", masterY.toDouble())
                .put("role", masterRole)
                .put("badge", mw.badge)
                .put("roleLabel", SoundfieldMath.roleLabel(masterRole))
                .put("gain", masterGainVal.toDouble())
                .put("delayMs", masterDelayMsVal.toDouble())
                .put("autoHaasDelayMs", mw.autoHaasDelayMs.toDouble())
                .put("effectiveDelayMs", ((masterDelayMsVal + mw.autoHaasDelayMs) * 10f).roundToInt() / 10.0)
                .put("rttMs", 0.0)
                .put("level", masterLevel.toDouble())
                .put("status", "connected")
        )
        for (s in slaves.values) {
            val sw = SoundfieldMath.resolveSpatialWeights(s.role, s.x, s.y, maxR)
            arr.put(
                JSONObject()
                    .put("id", s.id)
                    .put("name", s.name)
                    .put("platform", s.platform)
                    .put("x", s.x.toDouble())
                    .put("y", s.y.toDouble())
                    .put("role", s.role)
                    .put("badge", sw.badge)
                    .put("roleLabel", SoundfieldMath.roleLabel(s.role))
                    .put("gain", s.gain.toDouble())
                    .put("delayMs", s.delayMs.toDouble())
                    .put("autoHaasDelayMs", sw.autoHaasDelayMs.toDouble())
                    .put("effectiveDelayMs", ((s.delayMs + sw.autoHaasDelayMs) * 10f).roundToInt() / 10.0)
                    .put("rttMs", (s.rttMs * 10.0).roundToInt() / 10.0)
                    .put("level", s.level.toDouble())
                    .put("status", s.status)
            )
        }
        return arr
    }

    fun snapshot(): SoundfieldSnapshot = synchronized(lock) {
        val selfId = deviceIdProvider().ifEmpty { "android-local" }
        val selfName = deviceNameProvider().ifEmpty { "Android" }

        val nodeList = mutableListOf<SoundfieldNodeState>()
        val effPreset: String
        val effSyncState: String
        val effSyncText: String
        val avgRtt: Float
        val leaderId: String

        val curSlave = slaveSession
        if (mode == "slave" && curSlave != null) {
            effPreset = curSlave.preset
            effSyncState = curSlave.syncState
            effSyncText = curSlave.syncText
            leaderId = curSlave.masterId
            val rawNodes = if (curSlave.nodes.isNotEmpty()) curSlave.nodes else listOf(
                PeerMirrorNode(curSlave.masterId, curSlave.masterName, curSlave.masterPlatform, -0.56f, -0.48f, "auto", 1f, 0f, 0f, 0f, "connected"),
                PeerMirrorNode(selfId, selfName, "android", curSlave.x, curSlave.y, curSlave.role, curSlave.gain, curSlave.delayMs, curSlave.rttMs.toFloat(), 0f, "connected"),
            )
            var maxR = 0.35f
            for (rn in rawNodes) {
                val r = hypot(rn.x.toDouble(), rn.y.toDouble()).toFloat()
                if (r > maxR) maxR = r
            }
            for (rn in rawNodes) {
                val w = SoundfieldMath.resolveSpatialWeights(rn.role, rn.x, rn.y, maxR)
                nodeList.add(
                    SoundfieldNodeState(
                        id = rn.id,
                        name = rn.name,
                        platform = rn.platform,
                        isSelf = rn.id == selfId,
                        x = rn.x,
                        y = rn.y,
                        role = rn.role,
                        badge = w.badge,
                        roleLabel = SoundfieldMath.roleLabel(rn.role),
                        gain = rn.gain,
                        delayMs = rn.delayMs,
                        autoHaasDelayMs = w.autoHaasDelayMs,
                        effectiveDelayMs = ((rn.delayMs + w.autoHaasDelayMs) * 10f).roundToInt() / 10f,
                        rttMs = ((rn.rttMs * 10f).roundToInt() / 10f),
                        clockOffsetMs = if (rn.id == selfId) ((curSlave.clockOffsetMs * 10.0).roundToInt() / 10.0).toFloat() else 0f,
                        level = rn.level,
                        status = rn.status,
                    )
                )
            }
            avgRtt = ((curSlave.rttMs * 10.0).roundToInt() / 10.0).toFloat()
        } else {
            effPreset = activePreset
            effSyncState = syncState
            effSyncText = syncText
            leaderId = selfId
            val maxR = maxNodeRadiusLocked()
            val mw = SoundfieldMath.resolveSpatialWeights(masterRole, masterX, masterY, maxR)
            nodeList.add(
                SoundfieldNodeState(
                    id = selfId,
                    name = selfName,
                    platform = "android",
                    isSelf = true,
                    x = masterX,
                    y = masterY,
                    role = masterRole,
                    badge = mw.badge,
                    roleLabel = SoundfieldMath.roleLabel(masterRole),
                    gain = masterGainVal,
                    delayMs = masterDelayMsVal,
                    autoHaasDelayMs = mw.autoHaasDelayMs,
                    effectiveDelayMs = ((masterDelayMsVal + mw.autoHaasDelayMs) * 10f).roundToInt() / 10f,
                    rttMs = 0f,
                    clockOffsetMs = 0f,
                    level = masterLevel,
                    status = "connected",
                )
            )
            for (s in slaves.values) {
                val sw = SoundfieldMath.resolveSpatialWeights(s.role, s.x, s.y, maxR)
                nodeList.add(
                    SoundfieldNodeState(
                        id = s.id,
                        name = s.name,
                        platform = s.platform,
                        isSelf = false,
                        address = s.address,
                        x = s.x,
                        y = s.y,
                        role = s.role,
                        badge = sw.badge,
                        roleLabel = SoundfieldMath.roleLabel(s.role),
                        gain = s.gain,
                        delayMs = s.delayMs,
                        autoHaasDelayMs = sw.autoHaasDelayMs,
                        effectiveDelayMs = ((s.delayMs + sw.autoHaasDelayMs) * 10f).roundToInt() / 10f,
                        rttMs = ((s.rttMs * 10.0).roundToInt() / 10.0).toFloat(),
                        clockOffsetMs = ((s.clockOffsetMs * 10.0).roundToInt() / 10.0).toFloat(),
                        level = s.level,
                        status = s.status,
                    )
                )
            }
            avgRtt = if (slaves.isNotEmpty()) {
                ((slaves.values.sumOf { it.rttMs } / slaves.size) * 10.0).roundToInt().toFloat() / 10f
            } else 0f
        }

        val sl = curSlave?.let {
            val sw = SoundfieldMath.resolveSpatialWeights(it.role, it.x, it.y, 1f)
            SoundfieldSlaveInfo(
                sid = it.sid,
                masterId = it.masterId,
                masterName = it.masterName,
                masterPlatform = it.masterPlatform,
                role = it.role,
                badge = sw.badge,
                roleLabel = SoundfieldMath.roleLabel(it.role),
                gain = it.gain,
                delayMs = it.delayMs,
                clockOffsetMs = ((it.clockOffsetMs * 10.0).roundToInt() / 10.0).toFloat(),
                rttMs = ((it.rttMs * 10.0).roundToInt() / 10.0).toFloat(),
                playing = it.playing,
                song = it.song,
                songName = it.song?.name ?: "",
                songArtist = it.song?.singer ?: "",
                songCover = it.song?.coverUrl ?: "",
                posMs = it.posMs,
                posAtMasterMs = it.posAtMasterMs,
                lyricLine = it.lyricLine,
                lyricNext = it.lyricNext,
                lyricTrans = it.lyricTrans,
                modeKind = it.modeKind,
            )
        }

        val inv = pendingInvite?.let {
            SoundfieldPendingInvite(
                sid = it.sid,
                masterId = it.masterId,
                masterName = it.masterName,
                masterPlatform = it.masterPlatform,
                role = it.role,
                roleLabel = SoundfieldMath.roleLabel(it.role),
                songName = it.song?.name ?: "",
                songArtist = it.song?.singer ?: "",
            )
        }

        val isActive = (mode == "master" && nodeList.size > 1) || (mode == "slave" && curSlave != null)

        SoundfieldSnapshot(
            mode = mode,
            active = isActive,
            sessionId = sessionId,
            leaderId = leaderId,
            preset = effPreset,
            selfId = selfId,
            selfName = selfName,
            leadMs = SoundfieldMath.TARGET_LEAD_MS,
            avgRttMs = avgRtt,
            syncState = effSyncState,
            syncText = effSyncText,
            barrierId = barrierId,
            nodes = nodeList,
            slave = sl,
            pendingInvite = inv,
            presets = roomPresets.toList(),
        )
    }

    private fun emitState(force: Boolean = false) {
        updateBackgroundPowerLocks(isActive())
        val now = System.currentTimeMillis()
        if (!force && now - lastEmitAt < 110L) return
        lastEmitAt = now
        val snap = snapshot()
        onStateChanged?.invoke(snap)
    }

    private fun sendUdp(address: String, bytes: ByteArray) {
        val sock = socket ?: return
        if (address.isEmpty()) return
        runCatching {
            val addr = InetAddress.getByName(address)
            sock.send(DatagramPacket(bytes, bytes.size, addr, SoundfieldMath.PORT))
        }
    }

    private fun sendCtrl(address: String, obj: JSONObject) {
        obj.put("protocol", SoundfieldMath.PROTOCOL_ID)
        val pkt = SoundfieldMath.encodeCtrl(obj)
        thread(name = "SoundfieldCtrlTx", isDaemon = true) { sendUdp(address, pkt) }
    }

    private fun sendCtrlSync(address: String, obj: JSONObject) {
        obj.put("protocol", SoundfieldMath.PROTOCOL_ID)
        sendUdp(address, SoundfieldMath.encodeCtrl(obj))
    }

    private fun sendPeerCmd(obj: JSONObject): Boolean {
        val sl = slaveSession ?: return false
        if (mode != "slave" || sl.masterAddr.isEmpty()) return false
        obj.put("t", "cmd")
        obj.put("sid", sl.sid)
        obj.put("senderId", deviceIdProvider())
        sendCtrl(sl.masterAddr, obj)
        return true
    }

    /** Called from SoftwareAudioFxProcessor audio thread (non-blocking). */
    fun onMasterPcm(samples: ShortArray, frameCount: Int, sampleRate: Int) {
        if (!isMasterActive() || pcmBarrierHeld || frameCount <= 0) return
        val copy = samples.copyOf(frameCount * 2)
        if (!masterPcmQueue.offer(MasterPcmChunk(copy, frameCount, sampleRate, System.currentTimeMillis()))) {
            masterPcmQueue.poll()
            masterPcmQueue.offer(MasterPcmChunk(copy, frameCount, sampleRate, System.currentTimeMillis()))
        }
    }

    private fun clearActiveBarrierLocked() {
        activeBarrier?.let {
            mainHandler.removeCallbacks(it.timeoutRunnable)
            mainHandler.removeCallbacks(it.round2Runnable)
            it.commitRunnable?.let { cr -> mainHandler.removeCallbacks(cr) }
        }
        activeBarrier = null
        pcmBarrierHeld = false
    }

    private fun buildInvitePayloadLocked(rec: SlaveRecord, isReconnect: Boolean): JSONObject {
        return JSONObject()
            .put("t", "invite")
            .put("sid", sessionId)
            .put("leaderId", deviceIdProvider())
            .put("masterId", deviceIdProvider())
            .put("masterName", deviceNameProvider())
            .put("masterPlatform", "android")
            .put("httpPort", httpPortProvider())
            .put("trustToken", trustTokenProvider(rec.id))
            .put("reconnect", isReconnect || rec.wasConnected)
            .put("role", rec.role)
            .put("x", rec.x.toDouble())
            .put("y", rec.y.toDouble())
            .put("gain", rec.gain.toDouble())
            .put("delayMs", rec.delayMs.toDouble())
            .put("preset", activePreset)
            .put("sampleRate", SoundfieldMath.DEFAULT_SAMPLE_RATE)
            .put("channels", 2)
            .put("playing", metaPlaying)
            .put("posMs", metaPosMs)
            .put("posAtMasterMs", if (metaPosAtMasterMs > 0L) metaPosAtMasterMs else System.currentTimeMillis())
            .put("audioUrl", metaAudioUrl)
            .put("modeKind", "pcm")
            .put("song", songToCtrlJson(metaSong))
            .put("nodes", serializeLeaderNodesLocked())
    }

    private fun sendInviteToSlaveAsync(rec: SlaveRecord, isReconnect: Boolean = false) {
        val online = devicesProvider().firstOrNull { it.id == rec.id }
        if (online != null && online.address.isNotEmpty()) {
            rec.address = online.address
            if (online.name.isNotEmpty()) rec.name = online.name
        }
        if (rec.address.isEmpty()) return
        rec.lastReinviteAt = System.currentTimeMillis()
        val payload = synchronized(lock) {
            if (mode != "master") return
            buildInvitePayloadLocked(rec, isReconnect)
        }
        sendCtrl(rec.address, payload)
    }

    private fun sendRejoinProbe(force: Boolean = false) {
        val last = lastJoinedSession ?: return
        if (mode != "idle") return
        val now = System.currentTimeMillis()
        if (now - last.at > LAST_SESSION_TTL_MS) {
            lastJoinedSession = null
            return
        }
        val online = devicesProvider().firstOrNull { it.id == last.masterId }
        if (online != null && online.address.isNotEmpty()) last.masterAddr = online.address
        if (last.masterAddr.isEmpty()) return
        if (!force && online == null && now - last.at > 5L * 60L * 1000L) return
        sendCtrl(
            last.masterAddr,
            JSONObject()
                .put("t", "rejoin")
                .put("sid", last.sid)
                .put("slaveId", deviceIdProvider())
                .put("slaveName", deviceNameProvider())
                .put("slavePlatform", "android")
                .put("trustToken", trustTokenProvider(last.masterId))
                .put("baseLatencyMs", measuredAndroidPcmLatencyMs.roundToInt().toDouble()),
        )
    }

    private fun sendProbeBurst(s: SlaveRecord, count: Int = 6, intervalMs: Long = 26L, seqBase: Int = 1, expectedBid: Int = 0) {
        thread(name = "SoundfieldProbeBurst", isDaemon = true) {
            val pktBuf = ByteArray(SoundfieldMath.PCM_HEADER_BYTES + SoundfieldMath.PCM_PACKET_FRAMES * 4)
            runCatching { Thread.sleep(24L) }
            for (i in 0 until count) {
                if (mode != "master" || !slaves.containsKey(s.id)) break
                if (expectedBid != 0 && activeBarrier?.id != expectedBid) break
                val seq = seqBase + i
                val probeBytes = SoundfieldMath.generateProbePcmInt16(SoundfieldMath.PCM_PACKET_FRAMES, SoundfieldMath.DEFAULT_SAMPLE_RATE, seq)
                SoundfieldMath.writePcmHeader(
                    pktBuf, sessionHash, seq, System.currentTimeMillis().toDouble(),
                    SoundfieldMath.DEFAULT_SAMPLE_RATE, 2, SoundfieldMath.PCM_FLAG_PROBE,
                )
                System.arraycopy(probeBytes, 0, pktBuf, SoundfieldMath.PCM_HEADER_BYTES, probeBytes.size)
                sendUdp(s.address, pktBuf)
                runCatching { Thread.sleep(intervalMs) }
            }
        }
    }

    private fun evaluateBarrierProgress(id: Int) {
        var commitDelay = -1L
        synchronized(lock) {
            val b = activeBarrier
            if (b == null || b.id != id || mode != "master") return
            val total = b.expectedIds.size + 1
            var readyCnt = 1
            var audioOkCnt = 1
            var latencyOkCnt = 1
            var worstSpread = 0.0
            for (devId in b.expectedIds) {
                val s = slaves[devId]
                if (devId in b.readyIds) readyCnt++
                if (devId in b.audioOkIds) audioOkCnt++
                if (s != null && s.barrierLatencyOk) latencyOkCnt++
                if (s != null && s.barrierSpreadMs < 900.0 && s.barrierSpreadMs > worstSpread) worstSpread = s.barrierSpreadMs
            }
            syncText = when {
                audioOkCnt < total -> "深度自检中：检测音质完整性 ($audioOkCnt/$total)…"
                latencyOkCnt < total -> {
                    val spTxt = if (worstSpread > 0.0) " · 抖动 ${String.format("%.1f", worstSpread)}ms" else ""
                    if (b.round >= 2) "二次深度自检中：稳定网络延迟${spTxt}…" else "音质正常 · 校准延迟中 ($latencyOkCnt/$total${spTxt})…"
                }
                else -> "音质与延迟达标 · 即将同步开播…"
            }
            if (readyCnt >= total && audioOkCnt >= total && latencyOkCnt >= total) {
                val minWait = (BARRIER_MIN_HOLD_MS - (System.currentTimeMillis() - b.startedAt)).coerceAtLeast(0L)
                if (b.commitRunnable == null) {
                    val cr = Runnable { commitSyncBarrier(id) }
                    b.commitRunnable = cr
                    commitDelay = minWait
                }
            }
        }
        emitState(force = false)
        if (commitDelay == 0L) {
            commitSyncBarrier(id)
        } else if (commitDelay > 0L) {
            val cr = synchronized(lock) { activeBarrier?.takeIf { it.id == id }?.commitRunnable }
            if (cr != null) mainHandler.postDelayed(cr, commitDelay)
        }
    }

    fun triggerSyncBarrier(reason: String = "change", wantPlayingOpt: Boolean? = null, targetPosMsOpt: Long? = null) {
        if (mode == "slave") {
            sendPeerCmd(JSONObject().put("action", "recheck").put("reason", reason))
            return
        }
        if (mode == "idle" && lastJoinedSession != null) {
            sendRejoinProbe(force = true)
            return
        }
        // First heal any temporarily offline/reconnecting or still-inviting peers using fresh LAN IP!
        val toHeal = mutableListOf<SlaveRecord>()
        for (s in slaves.values) {
            val online = devicesProvider().firstOrNull { it.id == s.id }
            if (online != null && online.address.isNotEmpty()) s.address = online.address
            if (s.status == "reconnecting" || s.status == "inviting") toHeal.add(s)
        }
        for (s in toHeal) sendInviteToSlaveAsync(s, s.wasConnected)

        val targets: List<SlaveRecord>
        val nodesJson: JSONArray
        val bid: Int
        val wantPlay: Boolean
        val targetPos: Long
        val audioUrl: String
        val songObj: Any
        val presetCopy: String
        val sidCopy: String
        synchronized(lock) {
            if (mode != "master") return
            targets = slaves.values.filter { it.status == "connected" && it.address.isNotEmpty() }
            if (targets.isEmpty()) {
                clearActiveBarrierLocked()
                if (slaves.isNotEmpty()) {
                    syncState = "checking"
                    syncText = "正在自动重连设备并重新同步…"
                } else {
                    syncState = "idle"
                    syncText = ""
                }
                emitState(force = true)
                return
            }
            clearActiveBarrierLocked()
            bid = ++barrierId
            wantPlay = wantPlayingOpt ?: metaPlaying
            targetPos = (targetPosMsOpt ?: metaPosMs).coerceAtLeast(0L)
            syncState = "checking"
            syncText = "深度自检中：检测音质与延迟 (1/${targets.size + 1})…"
            pcmBarrierHeld = wantPlay
            masterPcmQueue.clear()

            val myId = deviceIdProvider()
            val timeoutRun = Runnable { commitSyncBarrier(bid) }
            val round2Run = Runnable {
                val needRound2 = mutableListOf<SlaveRecord>()
                synchronized(lock) {
                    val b = activeBarrier
                    if (b == null || b.id != bid || mode != "master") return@Runnable
                    for (devId in b.expectedIds) {
                        val s = slaves[devId]
                        if (s != null && (!s.barrierLatencyOk || devId !in b.audioOkIds)) needRound2.add(s)
                    }
                    if (needRound2.isEmpty()) return@Runnable
                    b.round = 2
                    syncText = "二次深度自检中：稳定网络延迟与音质…"
                }
                emitState(force = true)
                for (s in needRound2) {
                    sendPingBurst(s, 8, 30L, 0, bid)
                    val needProbe = synchronized(lock) { activeBarrier?.let { s.id !in it.audioOkIds } ?: false }
                    if (needProbe) sendProbeBurst(s, 6, 24L, 10, bid)
                }
            }
            activeBarrier = ActiveBarrier(
                id = bid,
                reason = reason,
                wantPlaying = wantPlay,
                targetPosMs = targetPos,
                round = 1,
                expectedIds = targets.map { it.id }.toSet(),
                readyIds = mutableSetOf(myId),
                audioOkIds = mutableSetOf(myId),
                latencies = mutableMapOf(myId to ANDROID_PCM_LATENCY_MS),
                startedAt = System.currentTimeMillis(),
                timeoutRunnable = timeoutRun,
                round2Runnable = round2Run,
            )
            mainHandler.postDelayed(round2Run, BARRIER_ROUND2_CHECK_MS)
            mainHandler.postDelayed(timeoutRun, BARRIER_MAX_CAP_MS)
            nodesJson = serializeLeaderNodesLocked()
            audioUrl = metaAudioUrl
            songObj = songToCtrlJson(metaSong)
            presetCopy = activePreset
            sidCopy = sessionId
        }

        mainHandler.post { onLeaderBarrierHold?.invoke(wantPlay, targetPos) }

        thread(name = "SoundfieldBarrierPrep", isDaemon = true) {
            for (s in targets) {
                synchronized(s.samples) { s.barrierSamples.clear() }
                s.barrierLatencyOk = false
                s.barrierSpreadMs = 999.0
                sendCtrlSync(
                    s.address,
                    JSONObject()
                        .put("t", "barrier-prepare")
                        .put("sid", sidCopy)
                        .put("barrierId", bid)
                        .put("reason", reason)
                        .put("modeKind", "pcm")
                        .put("wantPlaying", wantPlay)
                        .put("targetPosMs", targetPos)
                        .put("probeExpected", 6)
                        .put("url", audioUrl)
                        .put("song", songObj)
                        .put("preset", presetCopy)
                        .put("nodes", nodesJson),
                )
                sendPingBurst(s, 12, 32L, 2, bid)
                sendProbeBurst(s, 6, 26L, 1, bid)
            }
        }
        emitState(force = true)
    }

    fun triggerLightAlign(reason: String = "manual") {
        if (mode == "slave") {
            sendPeerCmd(JSONObject().put("action", "recheck").put("reason", reason))
            return
        }
        if (mode == "idle" && lastJoinedSession != null) {
            sendRejoinProbe(force = true)
            return
        }
        val targets: List<SlaveRecord>
        synchronized(lock) {
            if (mode != "master" || activeBarrier != null) return
            for (s in slaves.values) {
                val online = devicesProvider().firstOrNull { it.id == s.id }
                if (online != null && online.address.isNotEmpty()) s.address = online.address
            }
            targets = slaves.values.filter { it.status == "connected" && it.address.isNotEmpty() }
            if (targets.isEmpty()) {
                syncState = if (slaves.isNotEmpty()) "checking" else "idle"
                syncText = if (slaves.isNotEmpty()) "正在自动重连设备…" else ""
                emitState(force = true)
                return
            }
            lightAlignRunnable?.let { mainHandler.removeCallbacks(it) }
            syncState = "checking"
            syncText = "无感校准延迟中 (${targets.size + 1} 台设备)…"
        }
        thread(name = "SoundfieldLightAlign", isDaemon = true) {
            broadcastStateToAllSlavesSync()
            for (s in targets) {
                sendPingBurst(s, 8, 36L, 1, 0)
            }
        }
        emitState(force = true)
        val finish = Runnable {
            synchronized(lock) {
                lightAlignRunnable = null
                if (mode != "master" || activeBarrier != null) return@Runnable
                val alive = slaves.values.filter { it.status == "connected" }
                val avgRtt = if (alive.isNotEmpty()) ((alive.sumOf { it.rttMs } / alive.size) * 10.0).roundToInt() / 10.0 else 0.0
                recomputeMasterLatencyBudgetLocked()
                syncState = "synced"
                syncText = "平滑对齐完成 · ${alive.size + 1} 台在线${if (avgRtt > 0.0) " (RTT ${avgRtt}ms)" else ""}"
            }
            thread(name = "SoundfieldLightAlignDone", isDaemon = true) { broadcastStateToAllSlavesSync() }
            emitState(force = true)
        }
        lightAlignRunnable = finish
        mainHandler.postDelayed(finish, 460L)
    }

    private fun scheduleDebouncedBarrier(reason: String, delayMs: Long = 280L) {
        dragDebounceRunnable?.let { mainHandler.removeCallbacks(it) }
        val r = Runnable {
            dragDebounceRunnable = null
            if (mode == "master" && slaves.isNotEmpty() && activeBarrier == null) {
                triggerLightAlign(reason)
            }
        }
        dragDebounceRunnable = r
        mainHandler.postDelayed(r, delayMs)
    }

    private fun commitSyncBarrier(id: Int) {
        val b: ActiveBarrier
        val targets: List<SlaveRecord>
        val maxLat: Double
        val startAt: Long
        val sidCopy: String
        val maxR: Float
        synchronized(lock) {
            val cur = activeBarrier
            if (cur == null || cur.id != id || mode != "master") return
            b = cur
            mainHandler.removeCallbacks(b.timeoutRunnable)
            mainHandler.removeCallbacks(b.round2Runnable)
            b.commitRunnable?.let { mainHandler.removeCallbacks(it) }
            activeBarrier = null
            targets = slaves.values.filter { it.status == "connected" && it.address.isNotEmpty() }

            var mLat = ANDROID_PCM_LATENCY_MS
            for (v in b.latencies.values) if (v > mLat) mLat = v
            var maxRtt = 0.0
            var allAudioOk = true
            for (s in targets) {
                if (s.rttMs > maxRtt) maxRtt = s.rttMs
                if (s.outputLatencyMs > mLat) mLat = s.outputLatencyMs
                if (s.id !in b.audioOkIds) allAudioOk = false
            }
            maxLat = mLat.coerceIn(20.0, 260.0)
            startAt = System.currentTimeMillis() + maxOf(240L, (maxRtt * 3.0 + 180.0).roundToInt().toLong())
            val avgRtt = if (targets.isNotEmpty()) ((targets.sumOf { it.rttMs } / targets.size) * 10.0).roundToInt() / 10.0 else 0.0

            masterMaxOutLatMs = maxLat
            masterLatencyCompMs = (maxLat - ANDROID_PCM_LATENCY_MS).toFloat().coerceIn(0f, 220f)
            refreshMasterDspCacheLocked()
            syncState = "synced"
            syncText = "${if (allAudioOk) "音质与延迟自检通过" else "延迟自检完成"} · ${targets.size + 1} 台已对齐${if (avgRtt > 0.0) " (RTT ${avgRtt}ms)" else ""}"
            barrierGraceUntil = System.currentTimeMillis() + 2800L
            pcmBarrierHeld = false
            metaPosMs = b.targetPosMs
            metaPosAtMasterMs = startAt
            sidCopy = sessionId
            maxR = maxNodeRadiusLocked()
        }

        thread(name = "SoundfieldBarrierCommit", isDaemon = true) {
            for (s in targets) {
                val w = SoundfieldMath.resolveSpatialWeights(s.role, s.x, s.y, maxR)
                sendCtrlSync(
                    s.address,
                    JSONObject()
                        .put("t", "barrier-commit")
                        .put("sid", sidCopy)
                        .put("barrierId", id)
                        .put("modeKind", "pcm")
                        .put("wantPlaying", b.wantPlaying)
                        .put("targetPosMs", b.targetPosMs)
                        .put("startAtMasterMs", startAt.toDouble())
                        .put("maxOutputLatencyMs", maxLat)
                        .put("clockOffsetMs", (s.clockOffsetMs * 100.0).roundToInt() / 100.0)
                        .put("delayMs", ((s.delayMs + w.autoHaasDelayMs) * 10f).roundToInt() / 10.0),
                )
            }
            broadcastStateToAllSlavesSync()
        }

        mainHandler.post { onLeaderBarrierCommit?.invoke(b.wantPlaying, b.targetPosMs, startAt) }
        emitState(force = true)
    }

    fun updatePlaybackMeta(
        playing: Boolean,
        song: Song?,
        posMs: Long,
        lyricLine: String,
        lyricNext: String,
        lyricTrans: String,
        audioUrl: String,
        forcePush: Boolean = false,
        fromBarrier: Boolean = false,
        lyricsBundle: JSONObject? = null,
    ) {
        val now = System.currentTimeMillis()
        val prevPlaying = metaPlaying
        val prevSongKey = metaSong?.let { "${it.source}:${it.id}:${it.name}" } ?: ""
        val prevPos = metaPosMs
        val prevAt = if (metaPosAtMasterMs > 0L) metaPosAtMasterMs else now

        val nextSongKey = song?.let { "${it.source}:${it.id}:${it.name}" } ?: ""
        val changed = (playing != prevPlaying || nextSongKey != prevSongKey || lyricLine != metaLyricLine)
        metaPlaying = playing
        metaSong = song
        metaPosMs = posMs.coerceAtLeast(0L)
        metaPosAtMasterMs = now
        metaLyricLine = lyricLine
        metaLyricNext = lyricNext
        metaLyricTrans = lyricTrans
        metaAudioUrl = audioUrl
        if (lyricsBundle != null) {
            leaderLyricsCache = lyricsBundle
        } else if (nextSongKey.isNotEmpty() && nextSongKey != leaderLyricsCache?.optString("songKey")) {
            leaderLyricsCache = null
        }

        if (mode != "master") return
        if (changed || forcePush) {
            thread(name = "SoundfieldMetaPush", isDaemon = true) { broadcastStateToAllSlavesSync() }
        }
        if (slaves.isNotEmpty() && !fromBarrier && activeBarrier == null) {
            val inGrace = now < barrierGraceUntil
            val elapsed = if (prevPlaying) (now - prevAt).coerceAtLeast(0L) else 0L
            val seekJumped = !inGrace && prevPlaying && playing && abs(posMs - (prevPos + elapsed)) > 1800L
            val startedPlaying = !inGrace && !prevPlaying && playing
            val trackChanged = nextSongKey.isNotEmpty() && nextSongKey != prevSongKey
            when {
                trackChanged && playing -> triggerSyncBarrier("track", true, posMs)
                startedPlaying -> triggerSyncBarrier("play", true, posMs)
                seekJumped -> triggerSyncBarrier("seek", true, posMs)
            }
        }
    }

    fun sendRemotePlayback(op: String, posMs: Long = 0L): Boolean {
        if (mode != "slave") return false
        return sendPeerCmd(JSONObject().put("action", "playback").put("op", op).put("posMs", posMs))
    }

    fun sendRemotePlaySong(song: Song): Boolean {
        if (mode != "slave") return false
        return sendPeerCmd(JSONObject().put("action", "play-song").put("song", songToCtrlJson(song)))
    }

    fun inviteDevice(
        deviceId: String,
        xOpt: Float? = null,
        yOpt: Float? = null,
        roleOpt: String? = null,
        gainOpt: Float? = null,
        delayOpt: Float? = null,
        addressOverride: String? = null,
        nameOverride: String? = null,
        platformOverride: String? = null,
    ): Result<Unit> {
        if (mode == "slave" && slaveSession != null) {
            val dev = devicesProvider().firstOrNull { it.id == deviceId }
                ?: return Result.failure(IllegalStateException("设备当前不在线，请确认处于同一局域网"))
            if (dev.address.isEmpty()) return Result.failure(IllegalStateException("设备局域网地址不可用"))
            sendPeerCmd(
                JSONObject()
                    .put("action", "invite")
                    .put("deviceId", dev.id)
                    .put("name", dev.name.ifEmpty { "LxMine 设备" })
                    .put("platform", dev.platform.ifEmpty { "unknown" })
                    .put("address", dev.address)
            )
            return Result.success(Unit)
        }

        val dev = devicesProvider().firstOrNull { it.id == deviceId }
        val resolvedAddr = dev?.address?.ifEmpty { null } ?: addressOverride?.ifEmpty { null }
            ?: return Result.failure(IllegalStateException("设备当前不在线，请确认处于同一局域网"))
        val resolvedName = dev?.name?.ifEmpty { null } ?: nameOverride?.ifEmpty { null } ?: "LxMine 设备"
        val resolvedPlat = dev?.platform?.ifEmpty { null } ?: platformOverride?.ifEmpty { null } ?: "unknown"

        val invitePayload: JSONObject
        synchronized(lock) {
            if (mode == "slave") leaveSlaveLocked(notifyMaster = true)
            if (mode != "master") {
                mode = "master"
                sessionId = "sf-${UUID.randomUUID().toString().replace("-", "").take(12)}"
                sessionHash = SoundfieldMath.hashSessionId(sessionId)
                pcmSeq = 0
            }
            val existing = slaves[deviceId]
            val autoSlots = SoundfieldMath.layoutForPreset(activePreset, slaves.size + 2)
            val defSlot = autoSlots.getOrElse(slaves.size + 1) { SoundfieldMath.LayoutSlot(0.56f, -0.48f, "auto") }
            val nx = (xOpt ?: existing?.x ?: defSlot.x).coerceIn(-1f, 1f)
            val ny = (yOpt ?: existing?.y ?: defSlot.y).coerceIn(-1f, 1f)
            val nRole = roleOpt?.takeIf { it in SoundfieldMath.ROLES } ?: existing?.role ?: defSlot.role
            val nGain = (gainOpt ?: existing?.gain ?: 1f).coerceIn(0f, 1.5f)
            val nDelay = (delayOpt ?: existing?.delayMs ?: 0f).coerceIn(-180f, 180f)
            val rec = existing ?: SlaveRecord(
                id = deviceId,
                name = resolvedName,
                platform = resolvedPlat,
                address = resolvedAddr,
                x = nx, y = ny, role = nRole, gain = nGain, delayMs = nDelay,
                outputLatencyMs = if (resolvedPlat == "harmony") DEFAULT_HARMONY_PCM_LATENCY_MS else ANDROID_PCM_LATENCY_MS,
            )
            rec.address = resolvedAddr
            rec.name = resolvedName
            rec.x = nx; rec.y = ny; rec.role = nRole; rec.gain = nGain; rec.delayMs = nDelay
            if (existing == null) rec.status = "inviting"
            rec.lastReinviteAt = System.currentTimeMillis()
            slaves[deviceId] = rec
            refreshMasterDspCacheLocked()
            invitePayload = buildInvitePayloadLocked(rec, existing?.wasConnected == true)
        }
        sendCtrl(resolvedAddr, invitePayload)
        slaves[deviceId]?.let { sendPingBurst(it, 8, 25L, 2, 0) }
        emitState(force = true)
        return Result.success(Unit)
    }

    fun removeDevice(deviceId: String) {
        if (mode == "slave" && slaveSession != null) {
            if (deviceId == deviceIdProvider()) {
                leaveSlave()
            } else {
                sendPeerCmd(JSONObject().put("action", "remove").put("targetId", deviceId))
            }
            return
        }
        if (deviceId == deviceIdProvider()) {
            dissolve()
            return
        }
        val sidCopy: String
        val removed: SlaveRecord?
        val stillHasPeers: Boolean
        synchronized(lock) {
            sidCopy = sessionId
            removed = slaves.remove(deviceId)
            stillHasPeers = slaves.isNotEmpty()
            if (!stillHasPeers && mode == "master") {
                clearActiveBarrierLocked()
                mode = "idle"
                sessionId = ""
                sessionHash = 0
                syncState = "idle"
                syncText = ""
            }
            refreshMasterDspCacheLocked()
        }
        if (removed != null) {
            sendCtrl(
                removed.address,
                JSONObject()
                    .put("t", "leave")
                    .put("sid", sidCopy)
                    .put("senderId", deviceIdProvider()),
            )
        }
        if (stillHasPeers) {
            thread(name = "SoundfieldTopoPush", isDaemon = true) { broadcastStateToAllSlavesSync() }
            triggerSyncBarrier("topology")
        } else {
            emitState(force = true)
        }
    }

    fun dissolve() {
        if (mode == "slave" && slaveSession != null) {
            sendPeerCmd(JSONObject().put("action", "dissolve"))
            synchronized(lock) { leaveSlaveLocked(notifyMaster = false) }
            emitState(force = true)
            return
        }
        val toNotify: List<Pair<String, String>>
        synchronized(lock) {
            clearActiveBarrierLocked()
            toNotify = slaves.values.map { it.address to sessionId }
            slaves.clear()
            mode = "idle"
            sessionId = ""
            sessionHash = 0
            syncState = "idle"
            syncText = ""
            masterMaxOutLatMs = ANDROID_PCM_LATENCY_MS
            masterLatencyCompMs = 0f
            refreshMasterDspCacheLocked()
        }
        toNotify.forEach { (addr, sid) ->
            sendCtrl(addr, JSONObject().put("t", "leave").put("sid", sid).put("senderId", deviceIdProvider()))
        }
        emitState(force = true)
    }

    fun updateNode(
        deviceId: String,
        x: Float? = null,
        y: Float? = null,
        role: String? = null,
        gain: Float? = null,
        delayMs: Float? = null,
        dragging: Boolean = false,
    ) {
        if (mode == "slave" && slaveSession != null) {
            val sl = slaveSession
            if (sl != null) {
                synchronized(lock) {
                    val hit = sl.nodes.firstOrNull { it.id == deviceId }
                    if (hit != null) {
                        if (x != null) hit.x = x.coerceIn(-1f, 1f)
                        if (y != null) hit.y = y.coerceIn(-1f, 1f)
                        if (role != null && role in SoundfieldMath.ROLES) hit.role = role
                        if (gain != null) hit.gain = gain.coerceIn(0f, 1.5f)
                        if (delayMs != null) hit.delayMs = delayMs.coerceIn(-180f, 180f)
                    }
                    if (deviceId == deviceIdProvider() && gain != null) {
                        sl.gain = gain.coerceIn(0f, 1.5f)
                        runCatching { urlPlayer?.setVolume(sl.gain.coerceAtMost(1f), sl.gain.coerceAtMost(1f)) }
                    }
                }
            }
            val patchObj = JSONObject()
            if (x != null) patchObj.put("x", x.toDouble())
            if (y != null) patchObj.put("y", y.toDouble())
            if (role != null) patchObj.put("role", role)
            if (gain != null) patchObj.put("gain", gain.toDouble())
            if (delayMs != null) patchObj.put("delayMs", delayMs.toDouble())
            sendPeerCmd(
                JSONObject()
                    .put("action", "update-node")
                    .put("targetId", deviceId)
                    .put("patch", patchObj)
                    .put("dragging", dragging)
            )
            emitState(force = !dragging)
            return
        }

        var timingChanged = false
        synchronized(lock) {
            val selfId = deviceIdProvider()
            if (deviceId == selfId || deviceId == "self") {
                if (x != null) { masterX = x.coerceIn(-1f, 1f); timingChanged = true }
                if (y != null) { masterY = y.coerceIn(-1f, 1f); timingChanged = true }
                if (role != null && role in SoundfieldMath.ROLES) { masterRole = role; timingChanged = true }
                if (gain != null) masterGainVal = gain.coerceIn(0f, 1.5f)
                if (delayMs != null) { masterDelayMsVal = delayMs.coerceIn(-180f, 180f); timingChanged = true }
            } else {
                val s = slaves[deviceId]
                if (s != null) {
                    if (x != null) { s.x = x.coerceIn(-1f, 1f); timingChanged = true }
                    if (y != null) { s.y = y.coerceIn(-1f, 1f); timingChanged = true }
                    if (role != null && role in SoundfieldMath.ROLES) { s.role = role; timingChanged = true }
                    if (gain != null) s.gain = gain.coerceIn(0f, 1.5f)
                    if (delayMs != null) { s.delayMs = delayMs.coerceIn(-180f, 180f); timingChanged = true }
                }
            }
            refreshMasterDspCacheLocked()
        }
        thread(name = "SoundfieldUpdatePush", isDaemon = true) { broadcastStateToAllSlavesSync() }
        emitState(force = true)
        if (timingChanged && mode == "master" && slaves.isNotEmpty() && !dragging) {
            scheduleDebouncedBarrier(if (role != null) "mode" else "position", if (role != null) 120L else 280L)
        }
    }

    fun applyPreset(presetId: String) {
        if (mode == "slave" && slaveSession != null) {
            slaveSession?.preset = presetId
            sendPeerCmd(JSONObject().put("action", "apply-preset").put("presetId", presetId))
            emitState(force = true)
            return
        }
        synchronized(lock) {
            activePreset = if (SoundfieldMath.PRESETS.any { it.id == presetId }) presetId else "auto"
            val list = slaves.values.toList()
            val slots = SoundfieldMath.layoutForPreset(activePreset, list.size + 1)
            masterX = slots[0].x
            masterY = slots[0].y
            masterRole = slots[0].role
            list.forEachIndexed { idx, s ->
                val slot = slots.getOrElse(idx + 1) { slots.last() }
                s.x = slot.x
                s.y = slot.y
                s.role = slot.role
            }
            refreshMasterDspCacheLocked()
        }
        thread(name = "SoundfieldPresetPush", isDaemon = true) { broadcastStateToAllSlavesSync() }
        if (mode == "master" && slaves.isNotEmpty()) {
            triggerLightAlign("mode")
        } else {
            emitState(force = true)
        }
    }

    fun triggerChime(deviceId: String, kind: String = "locate", leadMs: Int = 160) {
        val selfId = deviceIdProvider()
        if (deviceId == selfId || deviceId == "self") {
            playLocalChime(kind, leadMs.coerceIn(0, 1000))
            return
        }
        if (mode == "slave" && slaveSession != null) {
            sendPeerCmd(
                JSONObject()
                    .put("action", "chime")
                    .put("targetId", deviceId)
                    .put("kind", kind)
                    .put("leadMs", leadMs.coerceIn(40, 800))
            )
            return
        }
        val s = slaves[deviceId] ?: return
        val playAt = System.currentTimeMillis() + leadMs.coerceIn(40, 800)
        sendCtrl(
            s.address,
            JSONObject()
                .put("t", "chime")
                .put("sid", sessionId)
                .put("kind", kind)
                .put("playAtMasterMs", playAt.toDouble())
                .put("clockOffsetMs", s.clockOffsetMs),
        )
    }

    fun respondInvite(accept: Boolean) {
        val inv = synchronized(lock) {
            val p = pendingInvite
            pendingInvite = null
            p
        } ?: return
        if (!accept) {
            sendCtrl(
                inv.masterAddr,
                JSONObject()
                    .put("t", "reject")
                    .put("sid", inv.sid)
                    .put("slaveId", deviceIdProvider())
                    .put("reason", "用户拒绝加入声场"),
            )
            emitState(force = true)
            return
        }
        acceptAsSlave(inv)
    }

    fun leaveSlave() {
        if (mode == "master") {
            dissolve()
            return
        }
        synchronized(lock) { leaveSlaveLocked(notifyMaster = true) }
        emitState(force = true)
    }

    fun setSlaveGain(gain: Float) {
        val clamped = gain.coerceIn(0f, 1.5f)
        slaveSession?.gain = clamped
        runCatching { urlPlayer?.setVolume(clamped.coerceAtMost(1f), clamped.coerceAtMost(1f)) }
        if (mode == "slave") {
            sendPeerCmd(
                JSONObject()
                    .put("action", "update-node")
                    .put("targetId", deviceIdProvider())
                    .put("patch", JSONObject().put("gain", clamped.toDouble()))
            )
        }
        emitState(force = true)
    }

    fun saveRoomPreset(name: String) {
        val snap = snapshot()
        val label = name.trim().ifEmpty { "声场方案 ${roomPresets.size + 1}" }
        val item = SoundfieldRoomPreset(
            id = "sfp-${System.currentTimeMillis().toString(36)}",
            name = label,
            preset = snap.preset,
            savedAt = System.currentTimeMillis(),
            nodes = snap.nodes.map {
                SoundfieldPresetNode(it.id, it.name, it.platform, it.isSelf, it.x, it.y, it.role, it.gain, it.delayMs)
            },
        )
        synchronized(lock) {
            roomPresets = (listOf(item) + roomPresets.filter { it.name != label }).take(16).toMutableList()
            saveRoomPresetsLocked()
        }
        emitState(force = true)
    }

    fun deleteRoomPreset(id: String) {
        synchronized(lock) {
            roomPresets.removeAll { it.id == id }
            saveRoomPresetsLocked()
        }
        emitState(force = true)
    }

    fun applyRoomPreset(id: String): Int {
        val saved = synchronized(lock) { roomPresets.firstOrNull { it.id == id } } ?: return 0
        if (mode == "slave") {
            applyPreset(saved.preset)
            return 0
        }
        var invited = 0
        synchronized(lock) { activePreset = saved.preset }
        val selfId = deviceIdProvider()
        for (n in saved.nodes) {
            if (n.isSelf || n.id == selfId) {
                updateNode(selfId, n.x, n.y, n.role, n.gain, n.delayMs)
            } else {
                if (inviteDevice(n.id, n.x, n.y, n.role, n.gain, n.delayMs).isSuccess) invited++
            }
        }
        emitState(force = true)
        return invited
    }

    private fun clearSlavePendingPcmBarrier() {
        slavePendingPcmBarrier?.let { mainHandler.removeCallbacks(it.fallbackRunnable) }
        slavePendingPcmBarrier = null
    }

    private fun trySendSlavePcmBarrierReady() {
        val sb = slavePendingPcmBarrier ?: return
        val sl = slaveSession ?: return
        if (sb.sent || mode != "slave" || sb.probePassed < 4) return
        sb.sent = true
        mainHandler.removeCallbacks(sb.fallbackRunnable)
        sendCtrl(
            sl.masterAddr,
            JSONObject()
                .put("t", "barrier-ready")
                .put("sid", sl.sid)
                .put("barrierId", sb.id)
                .put("deviceId", deviceIdProvider())
                .put("ready", true)
                .put("audioOk", true)
                .put("probePassed", sb.probePassed)
                .put("minSnrDb", if (sb.minSnrDb < 90.0) (sb.minSnrDb * 10.0).roundToInt() / 10.0 else 0.0)
                .put("modeKind", "pcm")
                .put("outputLatencyMs", measuredAndroidPcmLatencyMs.roundToInt().toDouble()),
        )
    }

    private fun acceptAsSlave(inv: PendingInviteRecord) {
        onPauseLocalForSlave?.invoke()
        synchronized(lock) {
            if (mode == "master") {
                clearActiveBarrierLocked()
                slaves.clear()
            }
            leaveSlaveLocked(notifyMaster = true, preserveReconnect = false)
            mode = "slave"
            sessionId = inv.sid
            sessionHash = SoundfieldMath.hashSessionId(inv.sid)
            lastJoinedSession = LastJoinedSession(
                sid = inv.sid,
                masterId = inv.masterId,
                masterName = inv.masterName,
                masterPlatform = inv.masterPlatform,
                masterAddr = inv.masterAddr,
                at = System.currentTimeMillis(),
            )
            slaveSession = SlaveSessionState(
                sid = inv.sid,
                sessionHash = sessionHash,
                masterId = inv.masterId,
                masterName = inv.masterName,
                masterPlatform = inv.masterPlatform,
                masterAddr = inv.masterAddr,
                masterHttpPort = inv.httpPort,
                role = inv.role,
                x = inv.x,
                y = inv.y,
                gain = inv.gain,
                delayMs = inv.delayMs,
                preset = inv.preset,
                playing = inv.playing,
                song = inv.song,
                audioUrl = inv.audioUrl,
                posMs = inv.posMs,
                posAtMasterMs = inv.posAtMasterMs,
                modeKind = inv.modeKind,
                syncText = "正在加入声场并深度自检…",
                nodes = inv.nodes.toMutableList(),
            )
            refreshMasterDspCacheLocked()
        }
        startSlaveAudio()
        sendCtrl(
            inv.masterAddr,
            JSONObject()
                .put("t", "accept")
                .put("sid", inv.sid)
                .put("slaveId", deviceIdProvider())
                .put("slaveName", deviceNameProvider())
                .put("slavePlatform", "android")
                .put("baseLatencyMs", measuredAndroidPcmLatencyMs.roundToInt().toDouble()),
        )
        emitState(force = true)
    }

    private fun leaveSlaveLocked(notifyMaster: Boolean, preserveReconnect: Boolean = false) {
        clearSlavePendingPcmBarrier()
        slaveBarrierHold = false
        if (!preserveReconnect) lastJoinedSession = null
        val sl = slaveSession ?: return
        slaveSession = null
        if (mode == "slave") {
            mode = "idle"
            sessionId = ""
            sessionHash = 0
            syncState = "idle"
            syncText = ""
        }
        if (preserveReconnect) {
            lastJoinedSession = LastJoinedSession(
                sid = sl.sid,
                masterId = sl.masterId,
                masterName = sl.masterName,
                masterPlatform = sl.masterPlatform,
                masterAddr = sl.masterAddr,
                at = System.currentTimeMillis(),
            )
        }
        stopSlaveAudio()
        stopUrlPlayer()
        if (notifyMaster) {
            sendCtrl(
                sl.masterAddr,
                JSONObject()
                    .put("t", "leave")
                    .put("sid", sl.sid)
                    .put("senderId", deviceIdProvider()),
            )
        }
    }

    private fun broadcastStateToAllSlavesSync() {
        val targets: List<SlaveRecord>
        val nodesJson: JSONArray
        val maxR: Float
        val sidCopy: String
        val presetCopy: String
        val syncSt: String
        val syncTxt: String
        val bid: Int
        synchronized(lock) {
            if (mode != "master") return
            targets = slaves.values.filter { it.status == "connected" && it.address.isNotEmpty() }
            if (targets.isEmpty()) return
            nodesJson = serializeLeaderNodesLocked()
            maxR = maxNodeRadiusLocked()
            sidCopy = sessionId
            presetCopy = activePreset
            syncSt = syncState
            syncTxt = syncText
            bid = barrierId
        }
        val selfId = deviceIdProvider()
        val selfName = deviceNameProvider()
        val songObj = songToCtrlJson(metaSong)
        val posAt = if (metaPosAtMasterMs > 0L) metaPosAtMasterMs else System.currentTimeMillis()
        for (s in targets) {
            val w = SoundfieldMath.resolveSpatialWeights(s.role, s.x, s.y, maxR)
            sendCtrlSync(
                s.address,
                JSONObject()
                    .put("t", "state")
                    .put("sid", sidCopy)
                    .put("leaderId", selfId)
                    .put("masterId", selfId)
                    .put("masterName", selfName)
                    .put("masterPlatform", "android")
                    .put("httpPort", httpPortProvider())
                    .put("modeKind", "pcm")
                    .put("syncState", syncSt)
                    .put("syncText", syncTxt)
                    .put("barrierId", bid)
                    .put("playing", metaPlaying)
                    .put("role", s.role)
                    .put("x", s.x.toDouble())
                    .put("y", s.y.toDouble())
                    .put("gain", s.gain.toDouble())
                    .put("delayMs", ((s.delayMs + w.autoHaasDelayMs) * 10f).roundToInt() / 10.0)
                    .put("clockOffsetMs", (s.clockOffsetMs * 100.0).roundToInt() / 100.0)
                    .put("rttMs", (s.rttMs * 10.0).roundToInt() / 10.0)
                    .put("preset", presetCopy)
                    .put("song", songObj)
                    .put("audioUrl", metaAudioUrl)
                    .put("posMs", metaPosMs)
                    .put("posAtMasterMs", posAt)
                    .put("lyricLine", metaLyricLine)
                    .put("lyricNext", metaLyricNext)
                    .put("lyricTrans", metaLyricTrans)
                    .put("nodes", nodesJson),
            )
        }
    }

    private fun sendPingBurst(s: SlaveRecord, count: Int = 12, intervalMs: Long = 32L, warmupCount: Int = 2, barrierIdVal: Int = 0) {
        thread(name = "SoundfieldPingBurst", isDaemon = true) {
            for (i in 0 until count) {
                if (mode != "master" || !slaves.containsKey(s.id)) break
                sendCtrlSync(
                    s.address,
                    JSONObject()
                        .put("t", "ping")
                        .put("sid", sessionId)
                        .put("seq", ++pingSeq)
                        .put("t1", System.currentTimeMillis().toDouble())
                        .put("warmup", i < warmupCount)
                        .put("barrierId", barrierIdVal),
                )
                runCatching { Thread.sleep(intervalMs) }
            }
        }
    }

    private fun rxLoop() {
        val buf = ByteArray(4096)
        while (running) {
            val sock = socket ?: break
            try {
                val dp = DatagramPacket(buf, buf.size)
                sock.receive(dp)
                val len = dp.length
                if (len < 6) continue
                val remoteAddr = dp.address?.hostAddress?.removePrefix("::ffff:") ?: continue
                if (buf[0] == 0x4C.toByte() && buf[1] == 0x58.toByte() && buf[2] == 0x53.toByte() && buf[3] == 0x46.toByte()) {
                    val obj = SoundfieldMath.decodeCtrl(buf, len) ?: continue
                    handleCtrl(obj, remoteAddr)
                } else if (buf[0] == 0x4C.toByte() && buf[1] == 0x58.toByte() && buf[2] == 0x50.toByte() && buf[3] == 0x41.toByte()) {
                    val sl = slaveSession ?: continue
                    if (mode != "slave") continue
                    val pkt = SoundfieldMath.decodePcm(buf, len) ?: continue
                    if (pkt.sessionHash != sl.sessionHash) continue
                    sl.lastMasterAt = System.currentTimeMillis()
                    sl.modeKind = "pcm"
                    // Intercept silent 48kHz quadrature audio-quality probe packets (NEVER played to speakers!)
                    if ((pkt.flags and SoundfieldMath.PCM_FLAG_PROBE) != 0) {
                        val sb = slavePendingPcmBarrier
                        if (sb != null && !sb.sent) {
                            val check = SoundfieldMath.verifyProbePcmInt16(pkt.pcm, pkt.sampleRate, pkt.channels, pkt.seq)
                            if (check.ok) {
                                sb.probePassed += 1
                                if (check.snrDb < sb.minSnrDb) sb.minSnrDb = check.snrDb
                                trySendSlavePcmBarrierReady()
                            }
                        }
                        continue
                    }
                    if (slaveBarrierHold) continue
                    stopUrlPlayer()
                    val targetLocalMs = pkt.playAtMasterMs + sl.clockOffsetMs
                    if (slaveBarrierAcceptAfterMs > 0.0 && targetLocalMs < slaveBarrierAcceptAfterMs - 25.0) continue
                    if (slavePcmQueue.size > 96) slavePcmQueue.poll()
                    slavePcmQueue.offer(SlavePcmItem(pkt.seq, targetLocalMs, pkt.sampleRate, pkt.channels, pkt.pcm))
                }
            } catch (_: java.net.SocketTimeoutException) {
            } catch (_: Exception) {
                if (!running) break
            }
        }
    }

    private fun handleRemoteCmd(msg: JSONObject) {
        if (mode != "master" || msg.optString("sid") != sessionId) return
        when (msg.optString("action")) {
            "update-node" -> {
                val targetId = msg.optString("targetId")
                val p = msg.optJSONObject("patch") ?: return
                updateNode(
                    deviceId = targetId,
                    x = if (p.has("x")) p.optDouble("x").toFloat() else null,
                    y = if (p.has("y")) p.optDouble("y").toFloat() else null,
                    role = if (p.has("role")) p.optString("role") else null,
                    gain = if (p.has("gain")) p.optDouble("gain").toFloat() else null,
                    delayMs = if (p.has("delayMs")) p.optDouble("delayMs").toFloat() else null,
                    dragging = msg.optBoolean("dragging", false),
                )
            }
            "apply-preset" -> applyPreset(msg.optString("presetId", "auto"))
            "invite" -> {
                inviteDevice(
                    deviceId = msg.optString("deviceId"),
                    addressOverride = msg.optString("address"),
                    nameOverride = msg.optString("name"),
                    platformOverride = msg.optString("platform"),
                )
            }
            "remove" -> removeDevice(msg.optString("targetId"))
            "dissolve" -> dissolve()
            "chime" -> triggerChime(msg.optString("targetId"), msg.optString("kind", "locate"), msg.optInt("leadMs", 160))
            "recheck" -> triggerLightAlign(msg.optString("reason", "manual"))
            "playback" -> {
                val op = msg.optString("op", "toggle")
                val pos = msg.optLong("posMs", 0L)
                mainHandler.post { onRemotePlaybackCmd?.invoke("playback", op, pos, null) }
            }
            "play-song" -> {
                val song = songFromCtrlJson(msg.optJSONObject("song")) ?: return
                mainHandler.post { onRemotePlaybackCmd?.invoke("play-song", "", 0L, song) }
            }
        }
    }

    private fun handleCtrl(msg: JSONObject, remoteAddr: String) {
        val t = msg.optString("t")
        if (t.isEmpty()) return
        val now = System.currentTimeMillis()
        when (t) {
            "ping" -> {
                sendCtrlSync(
                    remoteAddr,
                    JSONObject()
                        .put("t", "pong")
                        .put("sid", msg.optString("sid"))
                        .put("seq", msg.optInt("seq"))
                        .put("t1", msg.optDouble("t1", 0.0))
                        .put("t2", now.toDouble())
                        .put("t3", System.currentTimeMillis().toDouble())
                        .put("warmup", msg.optBoolean("warmup", false))
                        .put("barrierId", msg.optInt("barrierId", 0))
                        .put("slaveId", deviceIdProvider()),
                )
                slaveSession?.takeIf { it.sid == msg.optString("sid") }?.let { it.lastMasterAt = now }
            }
            "pong" -> {
                if (mode != "master" || msg.optString("sid") != sessionId) return
                val slaveId = msg.optString("slaveId")
                val s = slaves[slaveId] ?: slaves.values.firstOrNull { it.address == remoteAddr } ?: return
                s.lastSeen = now
                if (remoteAddr.isNotEmpty()) s.address = remoteAddr
                if ((s.status == "reconnecting" || s.status == "inviting") && now - s.lastReinviteAt >= 1200L) {
                    sendInviteToSlaveAsync(s, s.wasConnected)
                }
                if (msg.optBoolean("warmup", false)) return

                val t4 = now.toDouble()
                val t1 = msg.optDouble("t1", 0.0)
                val t2 = msg.optDouble("t2", 0.0)
                val t3 = msg.optDouble("t3", 0.0)
                val rtt = ((t4 - t1) - (t3 - t2)).coerceAtLeast(0.0)
                val offset = ((t2 - t1) + (t3 - t4)) / 2.0

                val ab = activeBarrier
                val msgBid = msg.optInt("barrierId", 0)
                if (ab != null && (msgBid == ab.id || msgBid == 0)) {
                    synchronized(s.samples) {
                        s.barrierSamples.addLast(ClockSample(rtt, offset))
                        while (s.barrierSamples.size > 20) s.barrierSamples.removeFirst()
                        val minRtt = s.barrierSamples.minOf { it.rtt }
                        val valid = s.barrierSamples.filter { it.rtt <= minRtt * 1.45 + 6.0 }
                        val byRtt = valid.sortedBy { it.rtt }.take(minOf(5, valid.size))
                        if (byRtt.isNotEmpty()) {
                            val byOff = byRtt.sortedBy { it.offset }
                            val trimmed = if (byOff.size >= 3) byOff.subList(1, byOff.size - 1) else byOff
                            val medianOff = trimmed.sumOf { it.offset } / trimmed.size
                            val spreadMs = byOff.last().offset - byOff.first().offset
                            s.rttMs = byRtt.first().rtt
                            s.clockOffsetMs = medianOff
                            s.barrierSpreadMs = spreadMs
                            s.barrierLatencyOk = valid.size >= 4 && spreadMs <= BARRIER_SPREAD_LIMIT_MS
                            s.samples.clear()
                            s.samples.addAll(byRtt)
                        }
                    }
                    evaluateBarrierProgress(ab.id)
                    return
                }

                synchronized(s.samples) {
                    s.samples.addLast(ClockSample(rtt, offset))
                    while (s.samples.size > 10) s.samples.removeFirst()
                    val best = s.samples.sortedBy { it.rtt }.take(minOf(4, s.samples.size))
                    val byOff = best.sortedBy { it.offset }
                    val trimmed = if (byOff.size >= 3) byOff.subList(1, byOff.size - 1) else byOff
                    val bestOff = trimmed.sumOf { it.offset } / trimmed.size
                    val bestRtt = best.first().rtt
                    s.rttMs = if (s.rttMs > 0.0) s.rttMs * 0.65 + bestRtt * 0.35 else bestRtt
                    s.clockOffsetMs = if (s.samples.size <= 3) bestOff else s.clockOffsetMs * 0.78 + bestOff * 0.22
                }
            }
            "rejoin" -> {
                if (mode != "master") return
                val devId = msg.optString("slaveId")
                if (devId.isEmpty()) return
                val existing = slaves[devId]
                val trusted = verifyTrustProvider(devId, msg.optString("trustToken"))
                if (existing == null && !trusted) return
                if (existing != null) {
                    if (remoteAddr.isNotEmpty()) existing.address = remoteAddr
                    msg.optString("slaveName").takeIf { it.isNotEmpty() }?.let { existing.name = it }
                    msg.optString("slavePlatform").takeIf { it.isNotEmpty() }?.let { existing.platform = it }
                    val baseLat = msg.optDouble("baseLatencyMs", 0.0)
                    if (baseLat > 0.0) existing.outputLatencyMs = baseLat.coerceIn(15.0, 240.0)
                    existing.lastSeen = now
                    existing.wasConnected = true
                    sendInviteToSlaveAsync(existing, true)
                    emitState(force = true)
                } else if (msg.optString("sid") == sessionId && remoteAddr.isNotEmpty()) {
                    inviteDevice(
                        deviceId = devId,
                        addressOverride = remoteAddr,
                        nameOverride = msg.optString("slaveName").ifEmpty { "LxMine 设备" },
                        platformOverride = msg.optString("slavePlatform").ifEmpty { "unknown" },
                    )
                }
            }
            "cmd" -> handleRemoteCmd(msg)
            "invite" -> {
                val masterId = msg.optString("masterId").trim()
                if (masterId.isEmpty() || masterId == deviceIdProvider()) return
                val sid = msg.optString("sid")
                val curSl = slaveSession
                if (mode == "slave" && curSl != null && curSl.sid == sid) {
                    curSl.lastMasterAt = now
                    val parsedNodes = parseNodesArray(msg.optJSONArray("nodes"))
                    if (parsedNodes.isNotEmpty()) synchronized(lock) { curSl.nodes = parsedNodes }
                    sendCtrlSync(
                        remoteAddr,
                        JSONObject()
                            .put("t", "accept")
                            .put("sid", sid)
                            .put("slaveId", deviceIdProvider())
                            .put("slaveName", deviceNameProvider())
                            .put("slavePlatform", "android")
                            .put("baseLatencyMs", measuredAndroidPcmLatencyMs.roundToInt().toDouble()),
                    )
                    emitState(force = true)
                    return
                }
                val inv = PendingInviteRecord(
                    sid = sid,
                    masterId = masterId,
                    masterName = msg.optString("masterName").ifEmpty { "LxMine 设备" },
                    masterPlatform = msg.optString("masterPlatform").ifEmpty { "unknown" },
                    masterAddr = remoteAddr,
                    httpPort = msg.optInt("httpPort", 0),
                    role = msg.optString("role").takeIf { it in SoundfieldMath.ROLES } ?: "auto",
                    x = msg.optDouble("x", 0.0).toFloat(),
                    y = msg.optDouble("y", 0.0).toFloat(),
                    gain = msg.optDouble("gain", 1.0).toFloat().coerceIn(0f, 1.5f),
                    delayMs = msg.optDouble("delayMs", 0.0).toFloat().coerceIn(-180f, 180f),
                    preset = msg.optString("preset").ifEmpty { "auto" },
                    sampleRate = msg.optInt("sampleRate", SoundfieldMath.DEFAULT_SAMPLE_RATE),
                    channels = msg.optInt("channels", 2),
                    playing = msg.optBoolean("playing", false),
                    posMs = msg.optLong("posMs", 0L),
                    posAtMasterMs = msg.optLong("posAtMasterMs", now),
                    audioUrl = msg.optString("audioUrl"),
                    song = songFromCtrlJson(msg.optJSONObject("song")),
                    modeKind = msg.optString("modeKind").ifEmpty { "pcm" },
                    nodes = parseNodesArray(msg.optJSONArray("nodes")),
                )
                val trusted = verifyTrustProvider(masterId, msg.optString("trustToken"))
                val last = lastJoinedSession
                val sameRecent = last != null &&
                    (last.sid == sid || (msg.optBoolean("reconnect", false) && last.masterId == masterId && (now - last.at) < LAST_SESSION_TTL_MS))
                if (trusted || sameRecent) {
                    acceptAsSlave(inv)
                } else {
                    synchronized(lock) { pendingInvite = inv }
                    emitState(force = true)
                }
            }
            "accept" -> {
                if (mode != "master" || msg.optString("sid") != sessionId) return
                val s = slaves[msg.optString("slaveId")] ?: return
                val wasAlreadyConnected = s.status == "connected"
                s.status = "connected"
                s.wasConnected = true
                s.lastSeen = now
                if (remoteAddr.isNotEmpty()) s.address = remoteAddr
                msg.optString("slaveName").takeIf { it.isNotEmpty() }?.let { s.name = it }
                msg.optString("slavePlatform").takeIf { it.isNotEmpty() }?.let { s.platform = it }
                val baseLat = msg.optDouble("baseLatencyMs", 0.0)
                if (baseLat > 0.0) s.outputLatencyMs = baseLat.coerceIn(15.0, 260.0)
                synchronized(lock) { recomputeMasterLatencyBudgetLocked() }
                broadcastStateToAllSlavesSync()
                if (!wasAlreadyConnected) {
                    triggerSyncBarrier("topology")
                }
            }
            "reject" -> {
                if (mode != "master" || msg.optString("sid") != sessionId) return
                synchronized(lock) {
                    slaves.remove(msg.optString("slaveId"))
                    if (slaves.isEmpty()) {
                        clearActiveBarrierLocked()
                        mode = "idle"; sessionId = ""; sessionHash = 0; syncState = "idle"; syncText = ""
                    }
                    refreshMasterDspCacheLocked()
                }
                broadcastStateToAllSlavesSync()
                emitState(force = true)
            }
            "leave" -> {
                val sid = msg.optString("sid")
                if (mode == "master" && sid == sessionId) {
                    val stillHas: Boolean
                    synchronized(lock) {
                        slaves.remove(msg.optString("senderId"))
                        stillHas = slaves.isNotEmpty()
                        if (!stillHas) {
                            clearActiveBarrierLocked()
                            mode = "idle"; sessionId = ""; sessionHash = 0; syncState = "idle"; syncText = ""
                        }
                        refreshMasterDspCacheLocked()
                    }
                    if (stillHas) {
                        broadcastStateToAllSlavesSync()
                        triggerSyncBarrier("topology")
                    } else {
                        emitState(force = true)
                    }
                } else if (mode == "slave" && slaveSession?.sid == sid) {
                    synchronized(lock) { leaveSlaveLocked(notifyMaster = false) }
                    emitState(force = true)
                }
            }
            "barrier-prepare" -> {
                val sl = slaveSession ?: return
                if (mode != "slave" || msg.optString("sid") != sl.sid) return
                sl.lastMasterAt = now
                val bid = msg.optInt("barrierId", 0)
                val modeKind = msg.optString("modeKind", sl.modeKind).ifEmpty { "pcm" }
                val targetPos = msg.optLong("targetPosMs", 0L).coerceAtLeast(0L)
                val url = msg.optString("url", sl.audioUrl)
                synchronized(lock) {
                    sl.modeKind = modeKind
                    sl.syncState = "checking"
                    sl.syncText = "智能自检对齐中…"
                    msg.optString("preset").takeIf { it.isNotEmpty() }?.let { sl.preset = it }
                    val parsedNodes = parseNodesArray(msg.optJSONArray("nodes"))
                    if (parsedNodes.isNotEmpty()) {
                        sl.nodes = parsedNodes
                        parsedNodes.firstOrNull { it.id == deviceIdProvider() }?.let { me ->
                            sl.x = me.x; sl.y = me.y; sl.role = me.role; sl.gain = me.gain; sl.delayMs = me.delayMs
                        }
                    }
                    songFromCtrlJson(msg.optJSONObject("song"))?.let { sl.song = it }
                    if (url.isNotEmpty()) sl.audioUrl = url
                    sl.posMs = targetPos
                    sl.playing = false
                }
                emitState(force = true)

                if (modeKind == "url" && url.isNotEmpty()) {
                    prepareSlaveUrlForBarrier(sl, bid, url, targetPos)
                } else {
                    clearSlavePendingPcmBarrier()
                    slaveBarrierHold = true
                    slaveStreamResetGen += 1
                    slavePcmQueue.clear()
                    slaveBarrierAcceptAfterMs = (System.currentTimeMillis() + 200L).toDouble()
                    val fallback = Runnable {
                        val sb = slavePendingPcmBarrier
                        val cur = slaveSession
                        if (sb == null || sb.id != bid || sb.sent || mode != "slave" || cur == null) return@Runnable
                        sb.sent = true
                        sendCtrl(
                            cur.masterAddr,
                            JSONObject()
                                .put("t", "barrier-ready")
                                .put("sid", cur.sid)
                                .put("barrierId", bid)
                                .put("deviceId", deviceIdProvider())
                                .put("ready", true)
                                .put("audioOk", sb.probePassed >= 2)
                                .put("probePassed", sb.probePassed)
                                .put("minSnrDb", if (sb.minSnrDb < 90.0) (sb.minSnrDb * 10.0).roundToInt() / 10.0 else 0.0)
                                .put("modeKind", "pcm")
                                .put("outputLatencyMs", measuredAndroidPcmLatencyMs.roundToInt().toDouble()),
                        )
                    }
                    slavePendingPcmBarrier = SlavePendingPcmBarrier(id = bid, fallbackRunnable = fallback)
                    mainHandler.postDelayed(fallback, 980L)
                }
            }
            "barrier-ready" -> {
                if (mode != "master" || msg.optString("sid") != sessionId) return
                val bid = msg.optInt("barrierId", 0)
                val devId = msg.optString("deviceId")
                val lat = msg.optDouble("outputLatencyMs", 0.0)
                val audioOk = msg.optBoolean("audioOk", true)
                synchronized(lock) {
                    val b = activeBarrier
                    if (b == null || b.id != bid) return
                    if (devId.isNotEmpty()) {
                        b.readyIds.add(devId)
                        if (audioOk) b.audioOkIds.add(devId)
                        if (lat > 0.0) {
                            b.latencies[devId] = lat.coerceIn(15.0, 260.0)
                            slaves[devId]?.outputLatencyMs = lat.coerceIn(15.0, 260.0)
                        }
                    }
                }
                evaluateBarrierProgress(bid)
            }
            "barrier-commit" -> {
                clearSlavePendingPcmBarrier()
                val sl = slaveSession ?: return
                if (mode != "slave" || msg.optString("sid") != sl.sid) return
                sl.lastMasterAt = now
                if (msg.has("clockOffsetMs")) sl.clockOffsetMs = msg.optDouble("clockOffsetMs", sl.clockOffsetMs)
                if (msg.has("delayMs")) sl.delayMs = msg.optDouble("delayMs", sl.delayMs.toDouble()).toFloat()
                val wantPlay = msg.optBoolean("wantPlaying", false)
                val targetPos = msg.optLong("targetPosMs", 0L).coerceAtLeast(0L)
                val startAtMaster = msg.optDouble("startAtMasterMs", now.toDouble())
                val maxLat = msg.optDouble("maxOutputLatencyMs", ANDROID_URL_LATENCY_MS)
                val modeKind = msg.optString("modeKind", sl.modeKind).ifEmpty { "pcm" }

                sl.syncState = "synced"
                sl.syncText = "音质与延迟自检通过 · 已同步"
                sl.playing = wantPlay
                sl.posMs = targetPos
                sl.posAtMasterMs = startAtMaster.toLong()
                emitState(force = true)

                if (modeKind == "url") {
                    slaveBarrierHold = false
                    commitSlaveUrlBarrier(wantPlay, targetPos, startAtMaster, sl.clockOffsetMs, sl.delayMs.toDouble(), maxLat)
                } else {
                    slavePcmQueue.clear()
                    slaveStreamResetGen += 1
                    slaveBarrierHold = false
                    slaveBarrierAcceptAfterMs = startAtMaster + sl.clockOffsetMs - 60.0
                }
            }
            "state" -> {
                val sl = slaveSession ?: return
                if (mode != "slave" || msg.optString("sid") != sl.sid) return
                sl.lastMasterAt = now
                synchronized(lock) {
                    if (msg.has("playing")) sl.playing = msg.optBoolean("playing", sl.playing)
                    val hp = msg.optInt("httpPort", 0)
                    if (hp > 0) sl.masterHttpPort = hp
                    msg.optString("role").takeIf { it in SoundfieldMath.ROLES }?.let { sl.role = it }
                    if (msg.has("x")) sl.x = msg.optDouble("x", sl.x.toDouble()).toFloat()
                    if (msg.has("y")) sl.y = msg.optDouble("y", sl.y.toDouble()).toFloat()
                    if (msg.has("gain")) sl.gain = msg.optDouble("gain", sl.gain.toDouble()).toFloat().coerceIn(0f, 1.5f)
                    if (msg.has("delayMs")) sl.delayMs = msg.optDouble("delayMs", sl.delayMs.toDouble()).toFloat()
                    if (msg.has("clockOffsetMs")) sl.clockOffsetMs = msg.optDouble("clockOffsetMs", sl.clockOffsetMs)
                    if (msg.has("rttMs")) sl.rttMs = msg.optDouble("rttMs", sl.rttMs)
                    msg.optString("preset").takeIf { it.isNotEmpty() }?.let { sl.preset = it }
                    msg.optString("modeKind").takeIf { it.isNotEmpty() }?.let { sl.modeKind = it }
                    msg.optString("syncState").takeIf { it.isNotEmpty() }?.let { sl.syncState = it }
                    if (msg.has("syncText")) sl.syncText = msg.optString("syncText", sl.syncText)
                    val parsedNodes = parseNodesArray(msg.optJSONArray("nodes"))
                    if (parsedNodes.isNotEmpty()) sl.nodes = parsedNodes
                    songFromCtrlJson(msg.optJSONObject("song"))?.let { sl.song = it }
                    msg.optString("audioUrl").takeIf { it.isNotEmpty() }?.let { sl.audioUrl = it }
                    if (msg.has("posMs")) sl.posMs = msg.optLong("posMs", sl.posMs)
                    if (msg.has("posAtMasterMs")) sl.posAtMasterMs = msg.optLong("posAtMasterMs", sl.posAtMasterMs)
                    if (msg.has("lyricLine")) sl.lyricLine = msg.optString("lyricLine", "")
                    if (msg.has("lyricNext")) sl.lyricNext = msg.optString("lyricNext", "")
                    if (msg.has("lyricTrans")) sl.lyricTrans = msg.optString("lyricTrans", "")
                }
                emitState(force = false)
            }
            "sync-url" -> {
                val sl = slaveSession ?: return
                if (mode != "slave" || msg.optString("sid") != sl.sid) return
                sl.lastMasterAt = now
                sl.modeKind = "url"
                if (msg.has("clockOffsetMs")) sl.clockOffsetMs = msg.optDouble("clockOffsetMs", sl.clockOffsetMs)
                val url = msg.optString("url")
                val playing = msg.optBoolean("playing", false)
                val posMs = msg.optLong("posMs", 0L)
                val playAtMaster = msg.optDouble("playAtMasterMs", now.toDouble())
                val isHeartbeat = msg.optBoolean("isHeartbeat", false)
                songFromCtrlJson(msg.optJSONObject("song"))?.let { sl.song = it }
                sl.playing = playing
                sl.posMs = posMs
                sl.posAtMasterMs = playAtMaster.toLong()
                handleSlaveSyncUrl(url, playing, posMs, playAtMaster, sl.clockOffsetMs, sl.delayMs.toDouble(), sl.gain, isHeartbeat)
                emitState(force = false)
            }
            "chime" -> {
                val sl = slaveSession ?: return
                if (mode != "slave" || msg.optString("sid") != sl.sid) return
                sl.lastMasterAt = now
                val offset = if (msg.has("clockOffsetMs")) msg.optDouble("clockOffsetMs", sl.clockOffsetMs) else sl.clockOffsetMs
                val targetLocal = msg.optDouble("playAtMasterMs", now.toDouble()) + offset
                val waitMs = (targetLocal - System.currentTimeMillis()).roundToInt().coerceIn(0, 1200)
                playLocalChime(msg.optString("kind").ifEmpty { "locate" }, waitMs)
            }
            "report" -> {
                if (mode == "master" && msg.optString("sid") == sessionId) {
                    val s = slaves[msg.optString("slaveId")]
                    if (s != null) {
                        s.lastSeen = now
                        val lat = msg.optDouble("outputLatencyMs", 0.0)
                        if (lat > 0.0) {
                            val clampedLat = lat.coerceIn(15.0, 260.0)
                            if (abs(clampedLat - s.outputLatencyMs) >= 2.0) {
                                s.outputLatencyMs = clampedLat
                                synchronized(lock) { recomputeMasterLatencyBudgetLocked() }
                            } else {
                                s.outputLatencyMs = clampedLat
                            }
                        }
                    }
                }
            }
        }
    }

    private fun prepareSlaveUrlForBarrier(sl: SlaveSessionState, bid: Int, url: String, targetPosMs: Long) {
        urlCommitRunnable?.let { mainHandler.removeCallbacks(it); urlCommitRunnable = null }
        urlLastSyncPlaying = false
        val sendReady = {
            sendCtrl(
                sl.masterAddr,
                JSONObject()
                    .put("t", "barrier-ready")
                    .put("sid", sl.sid)
                    .put("barrierId", bid)
                    .put("deviceId", deviceIdProvider())
                    .put("ready", true)
                    .put("modeKind", "url")
                    .put("outputLatencyMs", ANDROID_URL_LATENCY_MS),
            )
        }
        runCatching {
            val existing = urlPlayer
            if (existing != null && urlPlayerSrc == url && urlPrepared) {
                if (existing.isPlaying) existing.pause()
                val v = sl.gain.coerceIn(0f, 1f)
                existing.setVolume(v, v)
                existing.setOnSeekCompleteListener {
                    it.setOnSeekCompleteListener(null)
                    sendReady()
                }
                existing.seekTo(targetPosMs.toInt())
                return
            }
            stopUrlPlayer()
            val mp = MediaPlayer()
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
            )
            mp.setDataSource(url)
            mp.setOnPreparedListener { ready ->
                urlPrepared = true
                val v = sl.gain.coerceIn(0f, 1f)
                ready.setVolume(v, v)
                if (targetPosMs > 30L) {
                    ready.setOnSeekCompleteListener {
                        it.setOnSeekCompleteListener(null)
                        sendReady()
                    }
                    ready.seekTo(targetPosMs.toInt())
                } else {
                    sendReady()
                }
            }
            mp.setOnErrorListener { _, _, _ -> sendReady(); true }
            mp.prepareAsync()
            urlPlayer = mp
            urlPlayerSrc = url
        }.onFailure { sendReady() }
    }

    private fun commitSlaveUrlBarrier(
        wantPlay: Boolean,
        targetPosMs: Long,
        startAtMasterMs: Double,
        clockOffsetMs: Double,
        delayMs: Double,
        maxOutputLatencyMs: Double,
    ) {
        urlCommitRunnable?.let { mainHandler.removeCallbacks(it); urlCommitRunnable = null }
        urlLastSyncPlaying = wantPlay
        urlLastPosMs = targetPosMs
        urlLastPlayAtMaster = startAtMasterMs
        urlLastClockOffset = clockOffsetMs
        urlLastDelayMs = delayMs
        urlMaxOutputLatencyMs = maxOutputLatencyMs
        urlIsHeartbeat = false
        if (!wantPlay) {
            runCatching { urlPlayer?.takeIf { it.isPlaying }?.pause() }
            return
        }
        val compMs = maxOutputLatencyMs - ANDROID_URL_LATENCY_MS
        val localStartMs = startAtMasterMs + clockOffsetMs + compMs + delayMs
        val waitMs = (localStartMs - System.currentTimeMillis()).roundToInt().coerceAtLeast(0)
        val r = Runnable {
            urlCommitRunnable = null
            if (!urlLastSyncPlaying) return@Runnable
            runCatching {
                val mp = urlPlayer ?: return@Runnable
                if (!urlPrepared) return@Runnable
                urlCommitGraceUntil = System.currentTimeMillis() + 1500L
                urlSmoothedSpeed = 1.0f
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    mp.playbackParams = mp.playbackParams.setSpeed(1.0f)
                }
                if (!mp.isPlaying) mp.start()
            }
        }
        urlCommitRunnable = r
        if (waitMs == 0) mainHandler.post(r) else mainHandler.postDelayed(r, waitMs.toLong())
    }

    private fun timerLoop() {
        var tick = 0
        while (running) {
            runCatching { Thread.sleep(350L) }
            if (!running) break
            tick++
            val now = System.currentTimeMillis()
            pendingInvite?.let { inv ->
                if (now - inv.createdAt > 45_000L) {
                    synchronized(lock) { if (pendingInvite?.sid == inv.sid) pendingInvite = null }
                    emitState(force = true)
                }
            }
            if (mode == "master") {
                if (tick % 4 == 0) {
                    var changed = false
                    for (s in slaves.values) {
                        val online = devicesProvider().firstOrNull { it.id == s.id }
                        if (online != null && online.address.isNotEmpty()) {
                            s.address = online.address
                            if (online.name.isNotEmpty()) s.name = online.name
                        }
                        if (s.status == "connected" && now - s.lastSeen > 12_000L) {
                            s.status = "reconnecting"
                            changed = true
                        }
                        if (s.address.isNotEmpty()) {
                            sendCtrlSync(
                                s.address,
                                JSONObject()
                                    .put("t", "ping")
                                    .put("sid", sessionId)
                                    .put("seq", ++pingSeq)
                                    .put("t1", now.toDouble()),
                            )
                        }
                        if ((s.status == "reconnecting" || s.status == "inviting") && s.address.isNotEmpty() && now - s.lastReinviteAt >= 2400L) {
                            sendInviteToSlaveAsync(s, s.wasConnected)
                        }
                    }
                    if (changed) {
                        synchronized(lock) { refreshMasterDspCacheLocked() }
                        emitState(force = true)
                    }
                }
                if (tick % 3 == 0) {
                    broadcastStateToAllSlavesSync()
                }
            } else if (mode == "slave") {
                val sl = slaveSession
                if (sl != null) {
                    if (now - sl.lastMasterAt > 15_000L) {
                        // Remember session so returning device seamlessly auto-rejoins!
                        synchronized(lock) { leaveSlaveLocked(notifyMaster = false, preserveReconnect = true) }
                        emitState(force = true)
                    } else if (tick % 6 == 0) {
                        sendCtrlSync(
                            sl.masterAddr,
                            JSONObject()
                                .put("t", "report")
                                .put("sid", sl.sid)
                                .put("slaveId", deviceIdProvider())
                                .put("localGain", sl.gain.toDouble())
                                .put("outputLatencyMs", if (sl.modeKind == "url") ANDROID_URL_LATENCY_MS else measuredAndroidPcmLatencyMs.roundToInt().toDouble()),
                        )
                    }
                    if (sl.modeKind == "url" && urlCommitRunnable == null) syncUrlDriftTick()
                }
            } else if (mode == "idle" && lastJoinedSession != null && tick % 8 == 0) {
                sendRejoinProbe(force = false)
            }
        }
    }

    private fun pcmTxLoop() {
        runCatching { Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO) }
        val pktBuf = ByteArray(SoundfieldMath.PCM_HEADER_BYTES + SoundfieldMath.PCM_PACKET_FRAMES * 4)
        val accum = ShortArray(SoundfieldMath.PCM_PACKET_FRAMES * 2)
        val outSr = SoundfieldMath.DEFAULT_SAMPLE_RATE // Always transmit exact 48000 Hz stereo Int16LE
        val pktDurMs = (SoundfieldMath.PCM_PACKET_FRAMES.toDouble() / outSr) * 1000.0
        var accumFrames = 0
        var streamClockMs = 0.0
        var lastFeedAt = 0L
        var rsPhase = 0.0
        var rsPrevL = 0
        var rsPrevR = 0
        var lastInRate = outSr

        fun flushPacket() {
            val seq = ++pcmSeq
            val pktClock = streamClockMs
            streamClockMs += pktDurMs
            val maxR = synchronized(lock) { maxNodeRadiusLocked() }
            val sock = socket
            if (sock != null) {
                for (s in slaves.values) {
                    if (s.status != "connected" || s.address.isEmpty()) continue
                    val w = SoundfieldMath.resolveSpatialWeights(s.role, s.x, s.y, maxR)
                    if (s.subState.sampleRate != outSr) s.subState.configure(outSr, 130.0)
                    // Encode spatial weights at unity gain (1.0f); peers apply sl.gain smoothly locally (no gain^2!)
                    val rms = SoundfieldMath.processNodePcm(
                        src = accum,
                        frameCount = SoundfieldMath.PCM_PACKET_FRAMES,
                        weights = w,
                        gain = 1.0f,
                        subState = s.subState,
                        outBytes = pktBuf,
                        outOffset = SoundfieldMath.PCM_HEADER_BYTES,
                    )
                    s.level = s.level * 0.55f + (rms * s.gain).coerceIn(0f, 1f) * 0.45f
                    val playAtMasterMs = pktClock + SoundfieldMath.TARGET_LEAD_MS + masterMaxOutLatMs + s.delayMs + w.autoHaasDelayMs
                    SoundfieldMath.writePcmHeader(pktBuf, sessionHash, seq, playAtMasterMs, outSr, 2, 0)
                    val totalBytes = SoundfieldMath.PCM_HEADER_BYTES + SoundfieldMath.PCM_PACKET_FRAMES * 4
                    runCatching {
                        val addr = InetAddress.getByName(s.address)
                        sock.send(DatagramPacket(pktBuf, totalBytes, addr, SoundfieldMath.PORT))
                    }
                }
            }
            accumFrames = 0
        }

        fun push48kFrame(l: Int, r: Int) {
            accum[accumFrames * 2] = l.coerceIn(-32768, 32767).toShort()
            accum[accumFrames * 2 + 1] = r.coerceIn(-32768, 32767).toShort()
            accumFrames++
            if (accumFrames >= SoundfieldMath.PCM_PACKET_FRAMES) flushPacket()
        }

        while (running) {
            val chunk = runCatching { masterPcmQueue.poll(120, TimeUnit.MILLISECONDS) }.getOrNull() ?: continue
            if (mode != "master" || pcmBarrierHeld) {
                accumFrames = 0; streamClockMs = 0.0; rsPhase = 0.0
                continue
            }
            val inRate = chunk.sampleRate.coerceAtLeast(8000)
            if (inRate != lastInRate) {
                lastInRate = inRate
                rsPhase = 0.0
                rsPrevL = 0
                rsPrevR = 0
                accumFrames = 0
            }
            val baseNow = chunk.capturedAtMs
            if (streamClockMs <= 0.0 || (baseNow - lastFeedAt) > 120L || abs(baseNow - streamClockMs) > 90.0) {
                streamClockMs = baseNow.toDouble()
            } else {
                streamClockMs += (baseNow - streamClockMs) * 0.025
            }
            lastFeedAt = baseNow

            var mSum = 0.0
            var mCnt = 0
            val step = (chunk.frames / 24).coerceAtLeast(1)
            var idx = 0
            while (idx < chunk.frames) {
                val l = chunk.samples[idx * 2] / 32768.0
                val r = chunk.samples[idx * 2 + 1] / 32768.0
                mSum += (l * l + r * r) * 0.5
                mCnt++
                idx += step
            }
            masterLevel = masterLevel * 0.55f + sqrt(mSum / mCnt.coerceAtLeast(1)).toFloat() * 0.45f

            if (inRate == outSr) {
                for (i in 0 until chunk.frames) {
                    push48kFrame(chunk.samples[i * 2].toInt(), chunk.samples[i * 2 + 1].toInt())
                }
            } else {
                val ratio = inRate.toDouble() / outSr.toDouble()
                val len = chunk.frames
                if (ratio > 1.05) {
                    // Anti-aliased decimation for 88.2k / 96k / 192k Hi-Res tracks -> 48kHz
                    while (rsPhase + ratio <= len) {
                        val s0 = kotlin.math.floor(rsPhase).toInt().coerceIn(0, len - 1)
                        val s1 = kotlin.math.ceil(rsPhase + ratio).toInt().coerceIn(s0 + 1, len)
                        var sumL = 0L; var sumR = 0L; var cnt = 0
                        for (k in s0 until s1) {
                            sumL += chunk.samples[k * 2].toInt()
                            sumR += chunk.samples[k * 2 + 1].toInt()
                            cnt++
                        }
                        val c = cnt.coerceAtLeast(1)
                        push48kFrame((sumL / c).toInt(), (sumR / c).toInt())
                        rsPhase += ratio
                    }
                    rsPhase = (rsPhase - len).coerceAtLeast(0.0)
                } else {
                    // Smooth linear interpolation (e.g. 44.1kHz -> 48kHz)
                    while (rsPhase < len) {
                        val i0 = kotlin.math.floor(rsPhase).toInt()
                        val frac = rsPhase - i0
                        val l0: Int; val r0: Int; val l1: Int; val r1: Int
                        if (i0 < 0) {
                            l0 = rsPrevL; r0 = rsPrevR
                            l1 = chunk.samples[0].toInt(); r1 = chunk.samples[1].toInt()
                        } else {
                            l0 = chunk.samples[i0 * 2].toInt(); r0 = chunk.samples[i0 * 2 + 1].toInt()
                            val i1 = if (i0 + 1 < len) i0 + 1 else i0
                            l1 = chunk.samples[i1 * 2].toInt(); r1 = chunk.samples[i1 * 2 + 1].toInt()
                        }
                        push48kFrame(
                            (l0 + (l1 - l0) * frac).roundToInt(),
                            (r0 + (r1 - r0) * frac).roundToInt(),
                        )
                        rsPhase += ratio
                    }
                    rsPrevL = chunk.samples[(len - 1) * 2].toInt()
                    rsPrevR = chunk.samples[(len - 1) * 2 + 1].toInt()
                    rsPhase -= len
                }
            }
            val now = System.currentTimeMillis()
            if (now - lastRmsEmitAt >= 200L) {
                lastRmsEmitAt = now
                emitState(force = false)
            }
        }
    }

    private fun startSlaveAudio() {
        stopSlaveAudio()
        slavePcmQueue.clear()
        slaveAudioThread = thread(name = "SoundfieldSlaveAudio", isDaemon = true) {
            runCatching { Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO) }
            var track: AudioTrack? = null
            var trackRate = 0
            var totalFramesWritten = 0L
            val audioTs = AudioTimestamp()
            var tsCounter = 0
            var lastReportedLat = measuredAndroidPcmLatencyMs
            var lastLatReportAt = 0L
            var lastPlayedSeq = -1
            var localResetGen = slaveStreamResetGen
            var streamAnchored = false
            var smoothedGain = (slaveSession?.gain ?: 1f).coerceIn(0f, 1.5f)
            var pllRate = 1.0
            var rsPhase = 0.0
            var prevL = 0f
            var prevR = 0f
            val inL = FloatArray(SoundfieldMath.PCM_PACKET_FRAMES + 64)
            val inR = FloatArray(SoundfieldMath.PCM_PACKET_FRAMES + 64)
            val outShorts = ShortArray((SoundfieldMath.PCM_PACKET_FRAMES + 64) * 2)
            try {
                while (running && mode == "slave") {
                    if (slaveBarrierHold) {
                        streamAnchored = false
                        lastPlayedSeq = -1
                        rsPhase = 0.0
                        pllRate = 1.0
                        runCatching { Thread.sleep(16L) }
                        continue
                    }
                    val curGen = slaveStreamResetGen
                    if (curGen != localResetGen) {
                        localResetGen = curGen
                        streamAnchored = false
                        lastPlayedSeq = -1
                        totalFramesWritten = 0L
                        rsPhase = 0.0
                        pllRate = 1.0
                        prevL = 0f; prevR = 0f
                        runCatching { track?.pause(); track?.flush(); track?.play() }
                    }
                    val pkt = runCatching { slavePcmQueue.poll(80, TimeUnit.MILLISECONDS) }.getOrNull() ?: continue
                    if (lastPlayedSeq >= 0 && (pkt.seq - lastPlayedSeq) <= 0) continue
                    lastPlayedSeq = pkt.seq
                    val safeRate = if (pkt.sampleRate == 44100) 44100 else SoundfieldMath.DEFAULT_SAMPLE_RATE
                    if (track == null || trackRate != safeRate) {
                        runCatching { track?.stop(); track?.release() }
                        trackRate = safeRate
                        totalFramesWritten = 0L
                        streamAnchored = false
                        val minBuf = AudioTrack.getMinBufferSize(
                            trackRate,
                            AudioFormat.CHANNEL_OUT_STEREO,
                            AudioFormat.ENCODING_PCM_16BIT,
                        ).coerceAtLeast(4096)
                        val builder = AudioTrack.Builder()
                            .setAudioAttributes(
                                AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_MEDIA)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                                    .build()
                            )
                            .setAudioFormat(
                                AudioFormat.Builder()
                                    .setSampleRate(trackRate)
                                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                                    .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                                    .build()
                            )
                            .setBufferSizeInBytes(minBuf * 2)
                            .setTransferMode(AudioTrack.MODE_STREAM)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            builder.setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                        }
                        track = runCatching { builder.build() }.getOrNull()
                        runCatching { track?.play() }
                    }
                    val activeTrack = track ?: continue
                    val nowMs = System.currentTimeMillis().toDouble()
                    val deltaMs = (pkt.targetLocalMs - measuredAndroidPcmLatencyMs) - nowMs
                    if (deltaMs < -140.0) {
                        streamAnchored = false
                        continue
                    }
                    // Anchor ONCE on initial stream start (never sleep mid-stream on every 6.67ms packet!)
                    if (!streamAnchored) {
                        if (deltaMs > 10.0 && deltaMs < 600.0) {
                            runCatching { Thread.sleep((deltaMs - 6.0).toLong().coerceAtLeast(1L)) }
                        }
                        streamAnchored = true
                        pllRate = 1.0
                        rsPhase = 0.0
                    } else if (deltaMs > 90.0 && deltaMs < 600.0) {
                        // Major jump after pause/seek -> cleanly re-anchor
                        runCatching { Thread.sleep((deltaMs - 18.0).toLong().coerceAtLeast(1L)) }
                        pllRate = 1.0
                        rsPhase = 0.0
                    }

                    val frameBytes = pkt.channels * 2
                    val frames = (pkt.pcm.size / frameBytes).coerceAtMost(inL.size)
                    if (frames <= 0) continue
                    val targetG = (slaveSession?.gain ?: 1f).coerceIn(0f, 1.5f)
                    if (pkt.channels == 2) {
                        for (i in 0 until frames) {
                            smoothedGain += (targetG - smoothedGain) * 0.0025f
                            val lLo = pkt.pcm[i * 4].toInt() and 0xFF
                            val lHi = pkt.pcm[i * 4 + 1].toInt() shl 8
                            val rLo = pkt.pcm[i * 4 + 2].toInt() and 0xFF
                            val rHi = pkt.pcm[i * 4 + 3].toInt() shl 8
                            inL[i] = (lHi or lLo).toShort() * smoothedGain
                            inR[i] = (rHi or rLo).toShort() * smoothedGain
                        }
                    } else {
                        for (i in 0 until frames) {
                            smoothedGain += (targetG - smoothedGain) * 0.0025f
                            val lo = pkt.pcm[i * 2].toInt() and 0xFF
                            val hi = pkt.pcm[i * 2 + 1].toInt() shl 8
                            val s = (hi or lo).toShort() * smoothedGain
                            inL[i] = s
                            inR[i] = s
                        }
                    }

                    // Gentle inaudible fractional linear-interpolation PLL (±0.8% max pitch shift — ZERO frame chopping!)
                    val desiredRate = (1.0 - deltaMs * 0.00024).coerceIn(0.992, 1.008)
                    pllRate += (desiredRate - pllRate) * 0.15
                    var outCount = 0
                    val maxOut = outShorts.size / 2
                    while (rsPhase < frames && outCount < maxOut) {
                        val i0 = kotlin.math.floor(rsPhase).toInt()
                        val frac = (rsPhase - i0).toFloat()
                        val l0: Float; val r0: Float; val l1: Float; val r1: Float
                        if (i0 < 0) {
                            l0 = prevL; r0 = prevR
                            l1 = inL[0]; r1 = inR[0]
                        } else {
                            l0 = inL[i0]; r0 = inR[i0]
                            val i1 = if (i0 + 1 < frames) i0 + 1 else i0
                            l1 = inL[i1]; r1 = inR[i1]
                        }
                        outShorts[outCount * 2] = (l0 + (l1 - l0) * frac).roundToInt().coerceIn(-32768, 32767).toShort()
                        outShorts[outCount * 2 + 1] = (r0 + (r1 - r0) * frac).roundToInt().coerceIn(-32768, 32767).toShort()
                        outCount++
                        rsPhase += pllRate
                    }
                    prevL = inL[frames - 1]
                    prevR = inR[frames - 1]
                    rsPhase -= frames
                    if (outCount > 0) {
                        val written = runCatching { activeTrack.write(outShorts, 0, outCount * 2) }.getOrDefault(0)
                        if (written > 0) totalFramesWritten += (written / 2)
                        if (streamAnchored && ++tsCounter >= 15) {
                            tsCounter = 0
                            val hasTs = runCatching { activeTrack.getTimestamp(audioTs) }.getOrDefault(false)
                            if (hasTs && audioTs.framePosition > 0L && totalFramesWritten > audioTs.framePosition) {
                                val latMs = ((totalFramesWritten - audioTs.framePosition) * 1000.0) / trackRate
                                if (latMs in 15.0..260.0) {
                                    measuredAndroidPcmLatencyMs = measuredAndroidPcmLatencyMs * 0.78 + latMs * 0.22
                                    val nowTs = System.currentTimeMillis()
                                    if (abs(measuredAndroidPcmLatencyMs - lastReportedLat) >= 4.0 && nowTs - lastLatReportAt >= 600L) {
                                        lastReportedLat = measuredAndroidPcmLatencyMs
                                        lastLatReportAt = nowTs
                                        val curSl = slaveSession
                                        if (curSl != null && curSl.masterAddr.isNotEmpty()) {
                                            sendCtrl(
                                                curSl.masterAddr,
                                                JSONObject()
                                                    .put("t", "report")
                                                    .put("sid", curSl.sid)
                                                    .put("slaveId", deviceIdProvider())
                                                    .put("localGain", curSl.gain.toDouble())
                                                    .put("outputLatencyMs", measuredAndroidPcmLatencyMs.roundToInt().toDouble()),
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            } finally {
                runCatching { track?.stop(); track?.release() }
            }
        }
    }

    private fun stopSlaveAudio() {
        val t = slaveAudioThread
        slaveAudioThread = null
        slavePcmQueue.clear()
        runCatching { t?.interrupt() }
    }

    private fun handleSlaveSyncUrl(
        url: String,
        playing: Boolean,
        posMs: Long,
        playAtMasterMs: Double,
        clockOffsetMs: Double,
        delayMs: Double,
        gain: Float,
        isHeartbeat: Boolean = false,
    ) {
        if (url.isEmpty()) return
        urlLastSyncPlaying = playing
        urlLastPosMs = posMs
        urlLastPlayAtMaster = playAtMasterMs
        urlLastClockOffset = clockOffsetMs
        urlLastDelayMs = delayMs
        urlIsHeartbeat = isHeartbeat
        runCatching {
            if (urlPlayer == null || urlPlayerSrc != url) {
                stopUrlPlayer()
                val mp = MediaPlayer()
                mp.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                mp.setDataSource(url)
                mp.setOnPreparedListener { ready ->
                    urlPrepared = true
                    val v = gain.coerceIn(0f, 1f)
                    ready.setVolume(v, v)
                    syncUrlDriftTick()
                }
                mp.prepareAsync()
                urlPlayer = mp
                urlPlayerSrc = url
            } else if (urlPrepared) {
                val v = gain.coerceIn(0f, 1f)
                urlPlayer?.setVolume(v, v)
                syncUrlDriftTick()
            }
        }
    }

    private fun syncUrlDriftTick() {
        val mp = urlPlayer ?: return
        if (!urlPrepared) return
        runCatching {
            if (!urlLastSyncPlaying) {
                if (mp.isPlaying) mp.pause()
                return
            }
            val now = System.currentTimeMillis()
            val compMs = if (urlIsHeartbeat) 0.0 else (urlMaxOutputLatencyMs - ANDROID_URL_LATENCY_MS)
            val targetWall = urlLastPlayAtMaster + urlLastClockOffset + compMs + urlLastDelayMs
            val elapsed = now - targetWall
            if (elapsed < 0.0) {
                if (mp.isPlaying) mp.pause()
                return
            }
            val expectedMs = (urlLastPosMs + elapsed).toLong().coerceAtLeast(0L)
            if (now >= urlCommitGraceUntil) {
                val diff = expectedMs - mp.currentPosition
                if (abs(diff) > 250L && now - urlLastSeekAt >= 2500L) {
                    urlLastSeekAt = now
                    mp.seekTo(expectedMs.toInt())
                    urlSmoothedSpeed = 1.0f
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        mp.playbackParams = mp.playbackParams.setSpeed(1.0f)
                    }
                } else if (abs(diff) > 35L && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    val desired = (1.0f + diff * 0.00014f).coerceIn(0.985f, 1.015f)
                    urlSmoothedSpeed += (desired - urlSmoothedSpeed) * 0.25f
                    mp.playbackParams = mp.playbackParams.setSpeed(urlSmoothedSpeed)
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    urlSmoothedSpeed += (1.0f - urlSmoothedSpeed) * 0.35f
                    val finalSpd = if (abs(urlSmoothedSpeed - 1.0f) < 0.001f) 1.0f else urlSmoothedSpeed
                    mp.playbackParams = mp.playbackParams.setSpeed(finalSpd)
                }
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                urlSmoothedSpeed = 1.0f
                mp.playbackParams = mp.playbackParams.setSpeed(1.0f)
            }
            if (!mp.isPlaying) mp.start()
        }
    }

    private fun stopUrlPlayer() {
        urlCommitRunnable?.let { mainHandler.removeCallbacks(it); urlCommitRunnable = null }
        urlPrepared = false
        runCatching {
            urlPlayer?.stop()
            urlPlayer?.release()
        }
        urlPlayer = null
        urlPlayerSrc = ""
    }

    fun playLocalChime(kind: String = "locate", delayMs: Int = 40) {
        thread(name = "SoundfieldChime", isDaemon = true) {
            if (delayMs > 0) runCatching { Thread.sleep(delayMs.toLong()) }
            val sr = SoundfieldMath.DEFAULT_SAMPLE_RATE
            val flt = SoundfieldMath.generateChirpFloat(sr, kind)
            val pcm = ShortArray(flt.size) { (flt[it] * 32767f).roundToInt().coerceIn(-32768, 32767).toShort() }
            val minBuf = AudioTrack.getMinBufferSize(sr, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
                .coerceAtLeast(pcm.size * 2)
            val track = runCatching {
                AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setSampleRate(sr)
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(minBuf)
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .build()
            }.getOrNull() ?: return@thread
            runCatching {
                track.write(pcm, 0, pcm.size)
                track.play()
                Thread.sleep((flt.size * 1000L / sr) + 120L)
            }
            runCatching { track.stop(); track.release() }
        }
    }

    // Works from ANY device in the Soundfield (Leader or Peer)!
    @SuppressLint("MissingPermission")
    fun runAcousticCalibration(onProgress: (String) -> Unit): Result<String> {
        val snap = snapshot()
        val others = snap.nodes.filter { !it.isSelf && it.status == "connected" }
        if (others.isEmpty()) {
            return Result.failure(IllegalStateException("请先在声场舞台中添加至少 1 台已就绪设备"))
        }
        val sr = SoundfieldMath.DEFAULT_SAMPLE_RATE
        val minRec = AudioRecord.getMinBufferSize(sr, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        if (minRec <= 0) return Result.failure(IllegalStateException("设备麦克风初始化失败"))
        val sources = intArrayOf(MediaRecorder.AudioSource.VOICE_RECOGNITION, MediaRecorder.AudioSource.MIC, MediaRecorder.AudioSource.DEFAULT)
        var rec: AudioRecord? = null
        for (src in sources) {
            val cand = runCatching {
                AudioRecord(src, sr, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, (minRec * 4).coerceAtLeast(16384))
            }.getOrNull()
            if (cand != null && cand.state == AudioRecord.STATE_INITIALIZED) {
                rec = cand
                break
            } else {
                runCatching { cand?.release() }
            }
        }
        val recorder = rec ?: return Result.failure(IllegalStateException("无法打开麦克风，请先授予录音权限"))

        fun recordWindow(durationMs: Int, trigger: () -> Unit): FloatArray {
            val totalSamples = (sr * durationMs) / 1000
            val out = FloatArray(totalSamples)
            val tmp = ShortArray(1024)
            var written = 0
            recorder.startRecording()
            trigger()
            while (written < totalSamples) {
                val n = recorder.read(tmp, 0, minOf(tmp.size, totalSamples - written))
                if (n <= 0) break
                for (i in 0 until n) out[written + i] = tmp[i] / 32768f
                written += n
            }
            runCatching { recorder.stop() }
            return if (written == totalSamples) out else out.copyOf(written)
        }

        return try {
            onProgress("正在测量本机声学基准…")
            val leadSelf = 120
            val baseRec = recordWindow(580) { playLocalChime("calibrate", leadSelf) }
            val baseDet = SoundfieldMath.detectChirpArrival(baseRec, sr, 4)
            if (baseDet.snr < 2.2) {
                return Result.failure(IllegalStateException("未清晰采集到本机校准声，请调大音量后重试"))
            }
            val selfAcousticMs = baseDet.offsetMs - leadSelf
            var okCount = 0
            others.forEachIndexed { idx, s ->
                onProgress("正在校准「${s.name}」(${idx + 1}/${others.size})…")
                Thread.sleep(240L)
                val leadOther = 180
                val cap = recordWindow(740) { triggerChime(s.id, "calibrate", leadOther) }
                val det = SoundfieldMath.detectChirpArrival(cap, sr, 4)
                if (det.snr >= 2.2) {
                    val deltaMs = (det.offsetMs - leadOther) - selfAcousticMs
                    val nextDelay = (s.delayMs - deltaMs.toFloat()).roundToInt().toFloat().coerceIn(-180f, 180f)
                    val ratio = if (baseDet.peakRms > 1e-4 && det.peakRms > 1e-4) {
                        (baseDet.peakRms / det.peakRms).toFloat().coerceIn(0.72f, 1.35f)
                    } else 1f
                    val nextGain = (((s.gain * (0.7f + 0.3f * ratio)) * 100f).roundToInt() / 100f).coerceIn(0.3f, 1.4f)
                    updateNode(s.id, delayMs = nextDelay, gain = nextGain)
                    okCount++
                }
            }
            Result.success(
                if (okCount > 0) "校准完成：已自动对齐 $okCount/${others.size} 台设备延时与响度"
                else "未采集到其他设备校准声，请调高音箱音量后重试"
            )
        } catch (e: Exception) {
            Result.failure(e)
        } finally {
            runCatching { recorder.stop() }
            runCatching { recorder.release() }
        }
    }

    private fun loadRoomPresets(): List<SoundfieldRoomPreset> {
        val dir = appContext?.filesDir ?: return emptyList()
        val file = File(dir, PRESETS_FILE)
        if (!file.exists()) return emptyList()
        return runCatching {
            val arr = JSONArray(file.readText(Charsets.UTF_8))
            buildList {
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val nArr = o.optJSONArray("nodes") ?: JSONArray()
                    val nodes = buildList {
                        for (j in 0 until nArr.length()) {
                            val no = nArr.optJSONObject(j) ?: continue
                            add(
                                SoundfieldPresetNode(
                                    id = no.optString("id"),
                                    name = no.optString("name"),
                                    platform = no.optString("platform", "unknown"),
                                    isSelf = no.optBoolean("isSelf", false),
                                    x = no.optDouble("x", 0.0).toFloat(),
                                    y = no.optDouble("y", 0.0).toFloat(),
                                    role = no.optString("role", "auto"),
                                    gain = no.optDouble("gain", 1.0).toFloat(),
                                    delayMs = no.optDouble("delayMs", 0.0).toFloat(),
                                )
                            )
                        }
                    }
                    add(
                        SoundfieldRoomPreset(
                            id = o.optString("id"),
                            name = o.optString("name"),
                            preset = o.optString("preset", "auto"),
                            savedAt = o.optLong("savedAt", 0L),
                            nodes = nodes,
                        )
                    )
                }
            }
        }.getOrDefault(emptyList())
    }

    private fun saveRoomPresetsLocked() {
        val dir = appContext?.filesDir ?: return
        val arr = JSONArray()
        roomPresets.take(16).forEach { p ->
            val nArr = JSONArray()
            p.nodes.forEach { n ->
                nArr.put(
                    JSONObject()
                        .put("id", n.id)
                        .put("name", n.name)
                        .put("platform", n.platform)
                        .put("isSelf", n.isSelf)
                        .put("x", n.x.toDouble())
                        .put("y", n.y.toDouble())
                        .put("role", n.role)
                        .put("gain", n.gain.toDouble())
                        .put("delayMs", n.delayMs.toDouble())
                )
            }
            arr.put(
                JSONObject()
                    .put("id", p.id)
                    .put("name", p.name)
                    .put("preset", p.preset)
                    .put("savedAt", p.savedAt)
                    .put("nodes", nArr)
            )
        }
        runCatching { File(dir, PRESETS_FILE).writeText(arr.toString(), Charsets.UTF_8) }
    }
}
