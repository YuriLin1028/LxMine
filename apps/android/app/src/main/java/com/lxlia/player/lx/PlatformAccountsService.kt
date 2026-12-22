package com.lxlia.player.lx

import android.content.Context
import com.lxlia.player.model.Song
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import okhttp3.FormBody
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.URLEncoder
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import javax.crypto.Cipher
import javax.crypto.spec.SecretKeySpec
import kotlin.math.abs

data class PlatformSyncOptions(
    val syncFavorites: Boolean = true,
    val syncPlaylists: Boolean = true,
    val syncRecent: Boolean = true,
    val autoSyncOnLogin: Boolean = true,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("syncFavorites", syncFavorites)
        .put("syncPlaylists", syncPlaylists)
        .put("syncRecent", syncRecent)
        .put("autoSyncOnLogin", autoSyncOnLogin)

    companion object {
        fun fromJson(json: JSONObject?): PlatformSyncOptions = if (json == null) PlatformSyncOptions() else PlatformSyncOptions(
            syncFavorites = json.optBoolean("syncFavorites", true),
            syncPlaylists = json.optBoolean("syncPlaylists", true),
            syncRecent = json.optBoolean("syncRecent", true),
            autoSyncOnLogin = json.optBoolean("autoSyncOnLogin", true),
        )
    }
}

data class PlatformAccountRecord(
    val provider: String, // "tx" | "wy" | "kg" | "kw"
    val name: String,
    val loggedIn: Boolean = false,
    val hasCookie: Boolean = false,
    val userId: String = "",
    val nickname: String = "",
    val avatar: String = "",
    val vipLevel: String = "none", // "none" | "vip" | "svip"
    val isVip: Boolean = false,
    val isSvip: Boolean = false,
    val vipType: Int = 0,
    val membershipKnown: Boolean = false,
    val membershipVerified: Boolean = false,
    val vipLabel: String = "未登录",
    val expiresAt: Long = 0L,
    val playbackReady: Boolean = false,
    val syncedLists: Int = 0,
    val syncedTracks: Int = 0,
    val lastSyncAt: Long = 0L,
    val lastCheckedAt: Long = 0L,
    val lastError: String = "",
    val syncOptions: PlatformSyncOptions = PlatformSyncOptions(),
)

data class PlatformAccountsSettings(
    val accountVipPriority: Boolean = true,
    val mergeFavorites: Boolean = false,
    val mergeRecent: Boolean = false,
    val scrobbleEnabled: Boolean = true,
    val mergeDuplicateSongs: Boolean = true,
    val preferredPlayPlatform: String = "",
)

data class PlatformAccountsSnapshot(
    val settings: PlatformAccountsSettings = PlatformAccountsSettings(),
    val accounts: Map<String, PlatformAccountRecord> = mapOf(
        "tx" to PlatformAccountRecord("tx", "QQ 音乐"),
        "wy" to PlatformAccountRecord("wy", "网易云音乐"),
        "kg" to PlatformAccountRecord("kg", "酷狗音乐"),
        "kw" to PlatformAccountRecord("kw", "酷我音乐"),
    ),
    val hasAnyLoggedIn: Boolean = false,
    val vipPlatforms: List<String> = emptyList(),
)

data class AccountSyncedPlaylist(
    val portableId: String,
    val name: String,
    val coverUrl: String,
    val tracks: List<Song>,
)

data class NeteaseQrSession(
    val key: String,
    val url: String,
)

data class NeteaseQrCheckResult(
    val code: Int,
    val status: String, // "waiting" | "scanned" | "confirmed" | "expired"
    val nickname: String = "",
    val message: String = "",
)

object PlatformAccountsService {
    val PLATFORMS = listOf("tx", "wy", "kg", "kw")
    private val LABELS = mapOf("tx" to "QQ 音乐", "wy" to "网易云音乐", "kg" to "酷狗音乐", "kw" to "酷我音乐")
    private const val STORE_NAME = "lxmine-platform-accounts.json"
    private const val CHROME_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
    private const val EAPI_KEY = "e82ckenh8dichen8"
    private const val KUGOU_H5_SALT = "NVPh5oo715z5DIWAeQlhMDsWXXQV4hwt"
    private const val KUGOU_ANDROID_SALT = "OIlwieks28dk2k092lksi2UIkp"
    private const val KUGOU_SIGN_KEY_SALT = "57ae12eb6890223e355ccfcb74edf70d"
    private const val KUGOU_GATEWAY_UA = "Android15-1070-11083-46-0-DiscoveryDRADProtocol-wifi"
    private val PREVIEW_URL_RE = Regex("(?:free_?trial|try_?listen|audition|shiting|/yp/p_\\d+_\\d+/|preview_?(?:30|45|60)|(?:30|45|60)s_?trial|trial_?play|/trial/|[?&](?:free|try|trial|preview)=1(?:&|$))", RegexOption.IGNORE_CASE)

    private var storeFile: File? = null
    @Volatile private var settings = PlatformAccountsSettings()
    private val cookies = ConcurrentHashMap<String, String>()
    private val records = ConcurrentHashMap<String, PlatformAccountRecord>().apply {
        PLATFORMS.forEach { put(it, PlatformAccountRecord(it, LABELS[it] ?: it)) }
    }
    private val cachedFavorites = ConcurrentHashMap<String, List<Song>>()
    private val cachedRecent = ConcurrentHashMap<String, List<Song>>()
    private val urlCache = ConcurrentHashMap<String, Pair<ResolvedPlaybackHit, Long>>()
    private val qqMediaMidCache = ConcurrentHashMap<String, String>()
    private val kugouFileIdByHash = ConcurrentHashMap<String, String>()
    @Volatile private var kugouFavListId: String = ""
    @Volatile private var kugouFavListUid: String = ""
    @Volatile private var kugouDfidCache: String = ""
    @Volatile private var kwHmKey: String = ""
    @Volatile private var kwHmVal: String = ""

    private fun computeKuwoSecret(cookieVal: String, keyName: String = "Hm_Iuvt_cdb524f42f23cer9b268564v7y735ewrq2324"): String {
        val value = cookieVal.trim()
        val key = keyName.trim()
        if (value.isEmpty() || key.isEmpty()) return ""
        val tBuf = StringBuilder()
        for (ch in key) tBuf.append(ch.code)
        var t = tBuf.toString()
        val r = t.length / 5
        val oStr = buildString {
            append(t.getOrNull(r) ?: '0')
            append(t.getOrNull(2 * r) ?: '0')
            append(t.getOrNull(3 * r) ?: '0')
            append(t.getOrNull(4 * r) ?: '0')
            append(t.getOrNull(5 * r) ?: '0')
        }
        val o = oStr.toLongOrNull() ?: return ""
        if (o < 2L) return ""
        val l = (key.length + 1) / 2L
        val c = 2147483647L
        val d = ((Math.random() * 1e9).toLong()) % 100000000L
        t += d.toString()
        while (t.length > 10) {
            val a = t.substring(0, 10).toLongOrNull() ?: 0L
            val b = t.substring(10).toLongOrNull() ?: 0L
            t = (a + b).toString()
        }
        var state = (o * (t.toLongOrNull() ?: 0L) + l) % c
        val out = StringBuilder()
        for (ch in value) {
            val h = ch.code xor ((state.toDouble() / c.toDouble()) * 255.0).toInt()
            val hex = h.toString(16)
            if (hex.length < 2) out.append('0')
            out.append(hex)
            state = (o * state + l) % c
        }
        return out.toString() + d.toString(16).padStart(8, '0')
    }

    fun init(context: Context) {
        storeFile = File(context.applicationContext.filesDir, STORE_NAME)
        loadFromDisk()
    }

    fun status(): PlatformAccountsSnapshot {
        val snapMap = LinkedHashMap<String, PlatformAccountRecord>()
        val now = System.currentTimeMillis()
        for (p in PLATFORMS) {
            val rec = records[p] ?: PlatformAccountRecord(p, LABELS[p] ?: p)
            val expired = rec.expiresAt > 0L && rec.expiresAt <= now
            val valid = rec.loggedIn && rec.membershipVerified && rec.isVip && !expired
            val stale = rec.loggedIn && !valid && (rec.isVip || rec.isSvip)
            snapMap[p] = rec.copy(
                hasCookie = cookies[p].orEmpty().isNotBlank(),
                isVip = valid, isSvip = valid && rec.isSvip,
                vipLevel = if (valid) rec.vipLevel else "none",
                vipLabel = if (!stale) rec.vipLabel else if (expired) "会员已过期" else "会员待核实",
            )
        }
        val vipList = PLATFORMS.filter { isEntitledVip(records[it], now) }
        val anyPlayback = PLATFORMS.any { p ->
            val r = records[p]
            r != null && r.loggedIn && r.playbackReady
        }
        return PlatformAccountsSnapshot(
            settings = settings,
            accounts = snapMap,
            hasAnyLoggedIn = anyPlayback,
            vipPlatforms = vipList,
        )
    }

    fun hasAnyPlaybackAccount(): Boolean = HuaweiMusicService.isLoggedIn() || PLATFORMS.any { p ->
        val r = records[p]
        r != null && r.loggedIn && r.playbackReady && cookies[p].orEmpty().isNotBlank()
    }

    fun isEntitledVip(record: PlatformAccountRecord?, now: Long = System.currentTimeMillis()): Boolean {
        if (record == null || !record.loggedIn || !record.playbackReady) return false
        if (!record.membershipVerified || !record.isVip) return false
        if (record.expiresAt > 0L && record.expiresAt <= now) return false
        return true
    }

    fun isEntitledSvip(record: PlatformAccountRecord?, now: Long = System.currentTimeMillis()): Boolean =
        isEntitledVip(record, now) && record?.isSvip == true

    fun cachedFavoritesFor(platform: String): List<Song> = cachedFavorites[platform].orEmpty()
    fun cachedRecentFor(platform: String): List<Song> = cachedRecent[platform].orEmpty()

    fun allLoggedInFavorites(): List<Song> {
        val seen = LinkedHashSet<String>()
        val out = ArrayList<Song>()
        for (p in PLATFORMS) {
            if (records[p]?.loggedIn != true) continue
            for (song in cachedFavorites[p].orEmpty()) {
                if (seen.add(song.key)) out.add(song)
            }
        }
        return out
    }

    fun allLoggedInRecent(): List<Song> {
        val seen = LinkedHashSet<String>()
        val out = ArrayList<Song>()
        for (p in PLATFORMS) {
            if (records[p]?.loggedIn != true) continue
            for (song in cachedRecent[p].orEmpty()) {
                if (seen.add(song.key)) out.add(song)
            }
        }
        return out
    }

    fun updateSettings(
        accountVipPriority: Boolean? = null,
        mergeFavorites: Boolean? = null,
        mergeRecent: Boolean? = null,
        scrobbleEnabled: Boolean? = null,
        mergeDuplicateSongs: Boolean? = null,
        preferredPlayPlatform: String? = null,
    ): PlatformAccountsSnapshot {
        val normPref = preferredPlayPlatform?.let { PlaybackRacer.normalizeAccountPlatform(it) }
        settings = settings.copy(
            accountVipPriority = accountVipPriority ?: settings.accountVipPriority,
            mergeFavorites = mergeFavorites ?: settings.mergeFavorites,
            mergeRecent = mergeRecent ?: settings.mergeRecent,
            scrobbleEnabled = scrobbleEnabled ?: settings.scrobbleEnabled,
            mergeDuplicateSongs = mergeDuplicateSongs ?: settings.mergeDuplicateSongs,
            preferredPlayPlatform = normPref ?: settings.preferredPlayPlatform,
        )
        saveToDisk()
        return status()
    }

    fun updateSyncOptions(
        platform: String,
        syncFavorites: Boolean? = null,
        syncPlaylists: Boolean? = null,
        syncRecent: Boolean? = null,
        autoSyncOnLogin: Boolean? = null,
    ): PlatformAccountsSnapshot {
        val p = platform.lowercase()
        if (p !in PLATFORMS) return status()
        val prev = records[p] ?: PlatformAccountRecord(p, LABELS[p] ?: p)
        val cur = prev.syncOptions
        records[p] = prev.copy(
            syncOptions = cur.copy(
                syncFavorites = syncFavorites ?: cur.syncFavorites,
                syncPlaylists = syncPlaylists ?: cur.syncPlaylists,
                syncRecent = syncRecent ?: cur.syncRecent,
                autoSyncOnLogin = autoSyncOnLogin ?: cur.autoSyncOnLogin,
            ),
        )
        saveToDisk()
        return status()
    }

    fun parseCookies(raw: String): LinkedHashMap<String, String> {
        val out = LinkedHashMap<String, String>()
        raw.split('\n', '\r').forEach { line ->
            line.split(';').forEach { part ->
                val idx = part.indexOf('=')
                if (idx <= 0) return@forEach
                val k = part.substring(0, idx).trim()
                val v = part.substring(idx + 1).trim()
                if (k.isEmpty() || v.isEmpty()) return@forEach
                if (k.lowercase() in setOf("path", "domain", "expires", "max-age", "samesite", "secure", "httponly")) return@forEach
                out[k] = v
            }
        }
        return out
    }

    fun normalizeCookie(raw: String): String =
        parseCookies(raw).entries.joinToString("; ") { "${it.key}=${it.value}" }

    fun qqUinFromCookies(map: Map<String, String>): String {
        val raw = map["uin"] ?: map["p_uin"] ?: map["o_uin"] ?: map["wxuin"] ?: map["euin"] ?: ""
        return raw.replace(Regex("^[oO]0*"), "").replace(Regex("\\D"), "")
    }

    fun qqPlaybackKeyFromCookies(map: Map<String, String>): String =
        (map["qm_keyst"] ?: map["qqmusic_key"] ?: "").trim()

    fun qqMusicKeyFromCookies(map: Map<String, String>): String =
        (map["qm_keyst"] ?: map["qqmusic_key"] ?: map["p_skey"] ?: map["skey"] ?: "").trim()

    fun parseKuGooCompound(raw: String?): Map<String, String> {
        val text = raw?.trim().orEmpty()
        if (text.isEmpty()) return emptyMap()
        val out = LinkedHashMap<String, String>()
        text.split('&').forEach { part ->
            val idx = part.indexOf('=')
            if (idx <= 0) return@forEach
            val k = part.substring(0, idx).trim()
            val v = part.substring(idx + 1).trim()
            if (k.isNotEmpty() && v.isNotEmpty()) out[k] = v
        }
        return out
    }

    fun decodeKugouDisplayText(raw: String?): String {
        var text = raw?.trim().orEmpty()
        if (text.isEmpty()) return ""
        text = Regex("%u([0-9a-fA-F]{4})").replace(text) { m ->
            val code = m.groupValues[1].toIntOrNull(16) ?: return@replace m.value
            code.toChar().toString()
        }
        return runCatching { java.net.URLDecoder.decode(text, "UTF-8") }.getOrDefault(text).trim()
    }

    fun kugouUserIdFromCookies(map: Map<String, String>): String {
        val kugoo = parseKuGooCompound(map["KuGoo"] ?: map["kugou"] ?: map["Kugou"])
        val raw = map["userid"] ?: map["UserId"] ?: map["KugooID"] ?: map["kugouID"] ?: map["kugoo_id"]
            ?: kugoo["KugooID"] ?: kugoo["kugouID"] ?: kugoo["userid"] ?: kugoo["uid"] ?: ""
        val digits = raw.replace(Regex("\\D"), "")
        return if (digits == "0") "" else digits
    }

    fun kugouTokenFromCookies(map: Map<String, String>): String {
        val kugoo = parseKuGooCompound(map["KuGoo"] ?: map["kugou"] ?: map["Kugou"])
        return (map["token"] ?: map["Token"] ?: map["t"] ?: map["T"] ?: kugoo["t"] ?: kugoo["token"] ?: "").trim()
    }

    private fun kugouMidFromCookies(map: Map<String, String>, uid: String): String =
        (map["kg_mid"] ?: map["KG_MID"] ?: map["KUGOU_API_MID"] ?: map["mid"]).orEmpty().trim()
            .ifBlank { md5Hex("lxmine-kugou:${uid.ifBlank { "guest" }}") }

    private fun ensureKugouDfid(map: Map<String, String>, mid: String, cookie: String): String {
        val existing = (map["kg_dfid"] ?: map["KG_DFID"] ?: map["dfid"] ?: map["DFID"]).orEmpty().trim()
        if (existing.isNotEmpty() && existing != "-") return existing
        if (kugouDfidCache.isNotEmpty() && kugouDfidCache != "-") return kugouDfidCache
        val registered = runCatching {
            val nowMs = System.currentTimeMillis()
            val bodyObj = JSONObject().put("mid", mid).put("uuid", mid).put("appid", "1014").put("userid", "0")
            val payloadB64 = android.util.Base64.encodeToString(bodyObj.toString().toByteArray(Charsets.UTF_8), android.util.Base64.NO_WRAP)
            val params = sortedMapOf(
                "appid" to "1014",
                "clienttime" to (nowMs / 1000L).toString(),
                "clientver" to "20000",
                "dfid" to "-",
                "mid" to mid,
                "platid" to "4",
                "srcappid" to "2919",
                "userid" to "0",
                "uuid" to mid,
            )
            val sig = md5Hex(KUGOU_H5_SALT + params.entries.joinToString("") { "${it.key}=${it.value}" } + payloadB64 + KUGOU_H5_SALT)
            val qs = params.entries.joinToString("&") { "${it.key}=${URLEncoder.encode(it.value, "UTF-8")}" } + "&signature=$sig"
            val req = Request.Builder()
                .url("https://userservice.kugou.com/risk/v1/r_register_dev?$qs")
                .header("User-Agent", CHROME_UA)
                .header("Referer", "https://www.kugou.com/")
                .header("Cookie", cookie)
                .post(payloadB64.toRequestBody("text/plain; charset=utf-8".toMediaType()))
                .build()
            Http.client.newCall(req).execute().use { resp ->
                JSONObject(resp.body?.string().orEmpty()).optJSONObject("data")?.optString("dfid", "").orEmpty().trim()
            }
        }.getOrDefault("")
        if (registered.isNotEmpty() && registered != "-") {
            kugouDfidCache = registered
            return registered
        }
        return "-"
    }

    private fun parseKugouListId(raw: String): String {
        val id = raw.trim()
        if (id.isEmpty()) return ""
        if (id.matches(Regex("^\\d+$"))) return id
        val m = Regex("collection_\\d+_\\d+_(\\d+)_\\d+").find(id)
        return m?.groupValues?.get(1) ?: id
    }

    private fun kugouH5GatewayPost(
        path: String,
        cookie: String,
        bodyObj: JSONObject,
        extraParams: Map<String, String> = emptyMap(),
        router: String = "cloudlist.service.kugou.com",
    ): JSONObject {
        val map = parseCookies(cookie)
        val uid = kugouUserIdFromCookies(map)
        val token = kugouTokenFromCookies(map)
        val mid = kugouMidFromCookies(map, uid)
        val dfid = ensureKugouDfid(map, mid, cookie)
        val nowMs = System.currentTimeMillis()
        val params = sortedMapOf(
            "appid" to "1014",
            "clienttime" to nowMs.toString(),
            "clientver" to "20000",
            "dfid" to dfid,
            "mid" to mid,
            "srcappid" to "2919",
            "token" to token,
            "userid" to (uid.ifBlank { "0" }),
            "uuid" to nowMs.toString(),
        )
        extraParams.forEach { (k, v) -> params[k] = v }
        val bodyText = bodyObj.toString()
        val sig = md5Hex(KUGOU_H5_SALT + params.entries.joinToString("") { "${it.key}=${it.value}" } + bodyText + KUGOU_H5_SALT)
        val qs = params.entries.joinToString("&") { "${it.key}=${URLEncoder.encode(it.value, "UTF-8")}" } + "&signature=$sig"
        val rb = Request.Builder()
            .url("https://gateway.kugou.com$path?$qs")
            .header("User-Agent", CHROME_UA)
            .header("Referer", "https://www.kugou.com/")
            .header("Cookie", cookie)
            .post(bodyText.toRequestBody("application/json; charset=utf-8".toMediaType()))
        if (router.isNotBlank()) rb.header("x-router", router)
        Http.client.newCall(rb.build()).execute().use { resp ->
            return runCatching { JSONObject(resp.body?.string().orEmpty()) }.getOrDefault(JSONObject())
        }
    }

    fun clearPlatformWebSession(platform: String) {
        val p = platform.lowercase(Locale.ROOT)
        val domains = when (p) {
            "hw" -> return
            "tx" -> listOf(
                "https://y.qq.com", "https://u.y.qq.com", "https://c.y.qq.com", "https://qq.com",
                "https://ptlogin2.qq.com", "https://ssl.ptlogin2.qq.com", "https://xui.ptlogin2.qq.com",
                "https://graph.qq.com", "https://open.weixin.qq.com", "https://weixin.qq.com",
            )
            "wy" -> listOf(
                "https://music.163.com", "https://interface.music.163.com", "https://interface3.music.163.com",
                "https://163.com", "https://reg.163.com",
            )
            "kg" -> listOf(
                "https://www.kugou.com", "https://m.kugou.com", "https://vip.kugou.com",
                "https://login.kugou.com", "https://user.kugou.com", "https://kugou.com",
                "https://graph.qq.com", "https://ptlogin2.qq.com", "https://open.weixin.qq.com",
            )
            "kw" -> listOf(
                "https://www.kuwo.cn", "https://m.kuwo.cn", "https://nplserver.kuwo.cn", "https://kuwo.cn",
                "https://graph.qq.com", "https://ptlogin2.qq.com", "https://open.weixin.qq.com",
            )
            else -> emptyList()
        }
        runCatching {
            val cm = android.webkit.CookieManager.getInstance()
            for (url in domains) {
                val raw = cm.getCookie(url).orEmpty()
                val host = runCatching { java.net.URL(url).host }.getOrDefault("")
                val rootDom = host.split('.').takeLast(2).joinToString(".")
                for (part in raw.split(';')) {
                    val name = part.substringBefore('=').trim()
                    if (name.isEmpty()) continue
                    cm.setCookie(url, "$name=; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Path=/")
                    if (host.isNotEmpty()) {
                        cm.setCookie(url, "$name=; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Domain=$host; Path=/")
                    }
                    if (rootDom.isNotEmpty() && rootDom != host) {
                        cm.setCookie(url, "$name=; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Domain=.$rootDom; Path=/")
                    }
                }
            }
            cm.removeSessionCookies(null)
            cm.flush()
        }
        runCatching {
            android.webkit.WebStorage.getInstance().deleteAllData()
        }
    }

    fun kuwoUserIdFromCookies(map: Map<String, String>): String =
        (map["userid"] ?: map["uid"] ?: map["userId"] ?: map["KW_UID"] ?: "").replace(Regex("\\D"), "")

    fun kuwoTokenFromCookies(map: Map<String, String>): String =
        (map["websid"] ?: map["sid"] ?: map["token"] ?: map["kw_token"] ?: map["Secret"] ?: map["Hm_token"] ?: "").trim()

    fun qqGtk(key: String): Long {
        var hash = 5381L
        for (ch in key) {
            hash += (hash shl 5) + ch.code.toLong()
        }
        return hash and 0x7fffffffL
    }

    // ---------- NetEase EAPI Crypto ----------
    private fun md5Hex(text: String): String {
        val digest = MessageDigest.getInstance("MD5").digest(text.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }
    }

    private fun eapiEncrypt(apiPath: String, payload: JSONObject): String {
        val json = payload.toString()
        val digest = md5Hex("nobody${apiPath}use${json}md5forencrypt")
        val plain = "$apiPath-36cd479b6b5-$json-36cd479b6b5-$digest"
        val cipher = Cipher.getInstance("AES/ECB/PKCS5Padding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(EAPI_KEY.toByteArray(Charsets.UTF_8), "AES"))
        val encrypted = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
        return encrypted.joinToString("") { "%02X".format(it) }
    }

    private fun neteaseEapiPost(apiPath: String, payload: JSONObject, cookie: String = ""): Pair<JSONObject, List<String>> {
        val url = "https://interface3.music.163.com${apiPath.replaceFirst("/api/", "/eapi/")}"
        val cookieMap = parseCookies(cookie)
        val wrapped = JSONObject(payload.toString())
        if (!wrapped.has("header")) {
            val nowMs = System.currentTimeMillis()
            val headerObj = JSONObject()
                .put("osver", "Microsoft-Windows-10-Professional-build-22631-64bit")
                .put("deviceId", cookieMap["sdeviceid"] ?: cookieMap["NMTID"] ?: "lxmine_android_pc_01")
                .put("os", "pc")
                .put("appver", "8.10.90")
                .put("versioncode", "140")
                .put("mobilename", "")
                .put("buildver", (nowMs / 1000L).toString())
                .put("resolution", "1920x1080")
                .put("__csrf", cookieMap["__csrf"].orEmpty())
                .put("channel", "netease")
                .put("requestId", "${nowMs}_${(1000..9999).random()}")
            cookieMap["MUSIC_U"]?.takeIf { it.isNotBlank() }?.let { headerObj.put("MUSIC_U", it) }
            wrapped.put("header", headerObj.toString())
        }
        val paramsHex = eapiEncrypt(apiPath, wrapped)
        val cookieHeader = buildString {
            append("os=pc; appver=8.10.90")
            if (cookie.isNotBlank()) {
                append("; ")
                append(cookie)
            }
        }
        val body = FormBody.Builder().add("params", paramsHex).build()
        val req = Request.Builder()
            .url(url)
            .header("User-Agent", CHROME_UA)
            .header("Referer", "https://music.163.com/")
            .header("Cookie", cookieHeader)
            .post(body)
            .build()
        Http.client.newCall(req).execute().use { resp ->
            val setCookies = resp.headers("Set-Cookie")
            val text = resp.body?.string().orEmpty()
            val json = runCatching { JSONObject(text) }.getOrDefault(JSONObject())
            return json to setCookies
        }
    }

    suspend fun createNeteaseQr(): NeteaseQrSession = withContext(Dispatchers.IO) {
        val (json, _) = neteaseEapiPost("/api/login/qrcode/unikey", JSONObject().put("type", 1))
        val unikey = json.optString("unikey", "").ifBlank { json.optJSONObject("data")?.optString("unikey", "").orEmpty() }
        if (unikey.isBlank()) throw IllegalStateException("获取网易云登录二维码失败")
        NeteaseQrSession(key = unikey, url = "https://music.163.com/login?codekey=$unikey")
    }

    suspend fun checkNeteaseQr(key: String): NeteaseQrCheckResult = withContext(Dispatchers.IO) {
        val (json, setCookies) = neteaseEapiPost(
            "/api/login/qrcode/client/login",
            JSONObject().put("key", key).put("type", 1),
        )
        val code = json.optInt("code", 0)
        val msg = json.optString("message", "")
        when (code) {
            803 -> {
                val rawCookie = setCookies.joinToString("; ") { it.substringBefore(';') }
                val normalized = normalizeCookie(rawCookie)
                if (parseCookies(normalized)["MUSIC_U"].isNullOrBlank()) {
                    NeteaseQrCheckResult(800, "expired", message = "未获取到网易云凭证，请重新扫码")
                } else {
                    loginWithCookie("wy", normalized)
                    NeteaseQrCheckResult(803, "confirmed", nickname = records["wy"]?.nickname.orEmpty())
                }
            }
            802 -> NeteaseQrCheckResult(802, "scanned", nickname = json.optString("nickname", ""))
            801 -> NeteaseQrCheckResult(801, "waiting")
            else -> NeteaseQrCheckResult(code, "expired", message = msg.ifBlank { "二维码已过期，请刷新" })
        }
    }

    // ---------- Login & Logout ----------
    suspend fun loginWithCookie(platform: String, rawCookie: String): PlatformAccountRecord = withContext(Dispatchers.IO) {
        val p = platform.lowercase()
        if (p !in PLATFORMS) throw IllegalArgumentException("不支持的平台")
        val normalized = normalizeCookie(rawCookie)
        val map = parseCookies(normalized)
        when (p) {
            "wy" -> if (map["MUSIC_U"].isNullOrBlank()) throw IllegalArgumentException("网易云 Cookie 缺少 MUSIC_U")
            "tx" -> if (qqUinFromCookies(map).isEmpty() || qqMusicKeyFromCookies(map).isEmpty()) {
                throw IllegalArgumentException("QQ 音乐 Cookie 缺少 uin 或 qm_keyst / qqmusic_key")
            }
            "kg" -> if (kugouUserIdFromCookies(map).isEmpty() || kugouTokenFromCookies(map).isEmpty()) {
                throw IllegalArgumentException("酷狗 Cookie 缺少 userid 或 token")
            }
            "kw" -> if (kuwoUserIdFromCookies(map).isEmpty() && kuwoTokenFromCookies(map).isEmpty()) {
                throw IllegalArgumentException("酷我 Cookie 缺少 userid / websid / kw_token")
            }
        }
        cookies[p] = normalized
        urlCache.clear()
        refreshAccount(p)
    }

    fun logout(platform: String): PlatformAccountsSnapshot {
        val p = platform.lowercase()
        if (p !in PLATFORMS) return status()
        val prevSync = records[p]?.syncOptions ?: PlatformSyncOptions()
        cookies.remove(p)
        records[p] = PlatformAccountRecord(p, LABELS[p] ?: p, syncOptions = prevSync)
        cachedFavorites.remove(p)
        cachedRecent.remove(p)
        urlCache.clear()
        if (p == "kg") {
            kugouFavListId = ""
            kugouFavListUid = ""
            kugouFileIdByHash.clear()
        }
        clearPlatformWebSession(p)
        saveToDisk()
        return status()
    }

    // ---------- Strict Account-Scoped Membership Verification ----------
    suspend fun refreshAccount(platform: String): PlatformAccountRecord = withContext(Dispatchers.IO) {
        val p = platform.lowercase()
        val rawCookie = cookies[p].orEmpty()
        if (rawCookie.isBlank()) {
            val prevSync = records[p]?.syncOptions ?: PlatformSyncOptions()
            val empty = PlatformAccountRecord(p, LABELS[p] ?: p, syncOptions = prevSync)
            records[p] = empty
            saveToDisk()
            return@withContext empty
        }
        val prev = records[p] ?: PlatformAccountRecord(p, LABELS[p] ?: p)
        val next = try {
            when (p) {
                "wy" -> refreshNetease(rawCookie, prev)
                "tx" -> refreshQQ(rawCookie, prev)
                "kg" -> refreshKugou(rawCookie, prev)
                "kw" -> refreshKuwo(rawCookie, prev)
                else -> prev
            }.copy(lastCheckedAt = System.currentTimeMillis(), lastError = "")
        } catch (e: Throwable) {
            prev.copy(lastError = e.message?.take(140) ?: "刷新失败")
        }
        records[p] = next
        urlCache.clear()
        saveToDisk()
        next
    }

    internal fun evaluateNeteaseMembership(profile: JSONObject?, account: JSONObject?, vipJson: JSONObject?, now: Long = System.currentTimeMillis()): PlatformAccountRecord {
        val vipData = vipJson?.optJSONObject("data") ?: vipJson
        val hasVipData = vipData != null && vipData.length() > 0
        fun activePkg(pkg: JSONObject?): Pair<Boolean, Long> {
            if (pkg == null) return false to 0L
            val exp = pkg.optLong("expireTime", 0L).takeIf { it > 0L } ?: pkg.optLong("expire_time", 0L)
            if (exp in 1L..now) return false to exp
            if (exp > now) return true to exp
            // 网易云普通账号也会返回静态 vipCode (100/220) + expireTime=0，绝不可凭 vipCode 误判为 VIP/SVIP
            val rights = pkg.optBoolean("rights", false) || pkg.optBoolean("isRights", false)
            val lvl = pkg.optInt("vipLevel", 0).takeIf { it > 0 } ?: pkg.optInt("vip_level", 0)
            return (rights && lvl > 0) to 0L
        }
        val redplus = activePkg(vipData?.optJSONObject("redplus") ?: vipData?.optJSONObject("redPlus"))
        val assoc = activePkg(vipData?.optJSONObject("associator"))
        val pkg = activePkg(vipData?.optJSONObject("musicPackage") ?: vipData?.optJSONObject("music_package"))
        val vipType = profile?.optInt("vipType", 0)?.takeIf { it > 0 } ?: account?.optInt("vipType", 0) ?: 0
        val isSvip = redplus.first
        val isVip = isSvip || assoc.first || pkg.first || (!hasVipData && vipType >= 10)
        val exp = maxOf(redplus.second, assoc.second, pkg.second, 0L)
        val lvl = when {
            isSvip -> "svip"
            isVip -> "vip"
            else -> "none"
        }
        val label = when {
            isSvip -> "黑胶 SVIP"
            isVip -> "黑胶 VIP"
            else -> "普通账号"
        }
        return PlatformAccountRecord(
            provider = "wy",
            name = "网易云音乐",
            vipType = vipType,
            vipLevel = lvl,
            isVip = isVip,
            isSvip = isSvip,
            expiresAt = exp,
            membershipKnown = true,
            membershipVerified = hasVipData,
            vipLabel = label,
        )
    }

    private fun refreshNetease(cookie: String, prev: PlatformAccountRecord): PlatformAccountRecord {
        val (accJson, _) = neteaseEapiPost("/api/nuser/account/get", JSONObject(), cookie)
        val profile = accJson.optJSONObject("profile")
        val account = accJson.optJSONObject("account")
        val uid = profile?.optLong("userId", 0L)?.takeIf { it > 0L }
            ?: account?.optLong("id", 0L)?.takeIf { it > 0L }
            ?: 0L
        if (uid <= 0L) {
            return prev.copy(loggedIn = false, playbackReady = false, isVip = false, isSvip = false, vipLevel = "none", membershipVerified = false, vipLabel = "登录已过期")
        }
        val vipJson = runCatching {
            neteaseEapiPost("/api/music-vip-membership/front/vip/info", JSONObject(), cookie).first
        }.getOrNull()
        val mem = evaluateNeteaseMembership(profile, account, vipJson)
        return prev.copy(
            loggedIn = true,
            hasCookie = true,
            playbackReady = !parseCookies(cookie)["MUSIC_U"].isNullOrBlank(),
            userId = uid.toString(),
            nickname = profile?.optString("nickname", "").orEmpty().ifBlank { "网易云用户" },
            avatar = profile?.optString("avatarUrl", "").orEmpty(),
            vipType = mem.vipType,
            vipLevel = mem.vipLevel,
            isVip = mem.isVip,
            isSvip = mem.isSvip,
            expiresAt = mem.expiresAt,
            membershipKnown = mem.membershipKnown,
            membershipVerified = mem.membershipVerified,
            vipLabel = mem.vipLabel,
        )
    }

    private fun qqMusicuPost(payload: JSONObject, cookie: String): JSONObject {
        val req = Request.Builder()
            .url("https://u.y.qq.com/cgi-bin/musicu.fcg")
            .header("User-Agent", CHROME_UA)
            .header("Referer", "https://y.qq.com/")
            .header("Origin", "https://y.qq.com")
            .header("Cookie", cookie)
            .post(payload.toString().toRequestBody("application/json; charset=utf-8".toMediaType()))
            .build()
        Http.client.newCall(req).execute().use { resp ->
            val text = resp.body?.string().orEmpty()
            return runCatching { JSONObject(text) }.getOrDefault(JSONObject())
        }
    }

    internal fun evaluateQQVipResponse(vipNode: JSONObject?, uin: String, playbackReady: Boolean, now: Long = System.currentTimeMillis()): PlatformAccountRecord {
        if (vipNode == null || vipNode.length() == 0) {
            return PlatformAccountRecord("tx", "QQ 音乐", membershipKnown = false, membershipVerified = false, vipLabel = "待同步")
        }
        var target: JSONObject? = vipNode
        val dataObj = vipNode.optJSONObject("data") ?: vipNode
        val mapObj = dataObj.optJSONObject("map_uin_vip") ?: dataObj.optJSONObject("uin_vip_map") ?: dataObj.optJSONObject("vip_info")
        if (mapObj != null) {
            target = mapObj.optJSONObject(uin) ?: mapObj.optJSONObject("o$uin") ?: target
        }
        val obj = target ?: dataObj
        fun parseExp(raw: Any?): Long {
            val n = raw?.toString()?.toLongOrNull() ?: return 0L
            if (n <= 0L) return 0L
            val ms = if (n < 10_000_000_000L) n * 1000L else n
            return if (ms >= 946_684_800_000L) ms else 0L
        }
        val vipExp = maxOf(
            parseExp(obj.opt("vip_end_time")),
            parseExp(obj.opt("greenvip_end_time")),
            parseExp(obj.opt("musicvip_end_time")),
            parseExp(obj.opt("luxury_vip_end_time")),
            parseExp(obj.opt("end_time")),
        )
        val svipExp = maxOf(
            parseExp(obj.opt("svip_end_time")),
            parseExp(obj.opt("super_end_time")),
        )
        val svipFlag = obj.optInt("is_super_vip", 0) > 0 || obj.optInt("iSuperVip", 0) > 0 || obj.optInt("iNewSuperVip", 0) > 0 || obj.optInt("svip", 0) > 0 || obj.optBoolean("isSvip", false)
        val vipFlag = svipFlag || obj.optInt("is_vip", 0) > 0 || obj.optInt("iVipFlag", 0) > 0 || obj.optInt("iNewVip", 0) > 0 || obj.optInt("vip", 0) > 0 || obj.optInt("greenvip", 0) > 0 || obj.optBoolean("isVip", false)
        val hasKnownField = obj.has("is_vip") || obj.has("iVipFlag") || obj.has("iNewVip") || obj.has("vip") || obj.has("is_super_vip") || obj.has("iSuperVip") || obj.has("greenvip")
        val svipValid = svipFlag && playbackReady && (svipExp <= 0L || svipExp > now)
        val maxExp = maxOf(vipExp, svipExp)
        val vipValid = svipValid || (vipFlag && playbackReady && (maxExp <= 0L || maxExp > now))
        val lvl = when {
            svipValid -> "svip"
            vipValid -> "vip"
            else -> "none"
        }
        val label = when {
            svipValid -> "超级会员 SVIP"
            vipValid -> "绿钻会员"
            hasKnownField -> "普通账号"
            else -> "待同步"
        }
        return PlatformAccountRecord(
            provider = "tx",
            name = "QQ 音乐",
            vipLevel = lvl,
            isVip = vipValid,
            isSvip = svipValid,
            expiresAt = maxExp,
            membershipKnown = hasKnownField,
            membershipVerified = hasKnownField,
            vipLabel = label,
        )
    }

    private fun refreshQQ(cookie: String, prev: PlatformAccountRecord): PlatformAccountRecord {
        val map = parseCookies(cookie)
        val uin = qqUinFromCookies(map)
        val playbackKey = qqPlaybackKeyFromCookies(map)
        val musicKey = qqMusicKeyFromCookies(map)
        if (uin.isEmpty() || musicKey.isEmpty()) {
            return prev.copy(loggedIn = false, playbackReady = false, isVip = false, isSvip = false, vipLevel = "none", membershipVerified = false, vipLabel = "未登录")
        }
        val gtk = qqGtk(playbackKey.ifBlank { musicKey })
        val isWx = !map["wxuin"].isNullOrBlank() || map["login_type"] == "2" || map["tmeLoginType"] == "1"
        val loginType = if (isWx) 1 else 2
        var nick = "QQ $uin"
        var avatar = ""
        var bestMem = PlatformAccountRecord("tx", "QQ 音乐", membershipKnown = false, membershipVerified = false, vipLabel = "待同步")
        fun consider(cand: PlatformAccountRecord) {
            if (!cand.membershipKnown && !cand.isVip && !cand.isSvip) return
            val scoreNew = (if (cand.isSvip) 4 else if (cand.isVip) 3 else if (cand.membershipVerified) 1 else 0)
            val scoreCur = (if (bestMem.isSvip) 4 else if (bestMem.isVip) 3 else if (bestMem.membershipVerified) 1 else 0)
            if (scoreNew > scoreCur || (scoreNew == scoreCur && cand.expiresAt > bestMem.expiresAt)) {
                bestMem = cand
            }
        }
        runCatching {
            val req = Request.Builder()
                .url("https://c.y.qq.com/rsc/fcgi-bin/fcg_get_profile_homepage.fcg?cid=205360838&userid=$uin&reqfrom=1&g_tk=$gtk&loginUin=$uin&hostUin=0&format=json&platform=yqq.json")
                .header("User-Agent", CHROME_UA)
                .header("Referer", "https://y.qq.com/")
                .header("Cookie", cookie)
                .build()
            Http.client.newCall(req).execute().use { resp ->
                val json = JSONObject(resp.body?.string().orEmpty())
                val creator = json.optJSONObject("data")?.optJSONObject("creator")
                val n = creator?.optString("nick", "").orEmpty()
                val h = creator?.optString("headpic", "").orEmpty()
                if (n.isNotBlank()) nick = n
                if (h.isNotBlank()) avatar = h
                val lv = creator?.optJSONObject("lvinfo") ?: creator?.optJSONObject("vipinfo") ?: creator
                if (lv != null) consider(evaluateQQVipResponse(lv, uin, playbackKey.isNotEmpty()))
            }
        }
        // Probe 1..4 via musicu.fcg (ct=24 + g_tk + tmeLoginType + authst)
        val comm = JSONObject()
            .put("uin", uin)
            .put("format", "json")
            .put("ct", 24)
            .put("cv", 0)
            .put("g_tk", gtk)
            .put("tmeLoginType", loginType)
            .put("platform", "yqq")
        if (playbackKey.isNotEmpty()) comm.put("authst", playbackKey)
        val probeBody = JSONObject()
            .put("comm", comm)
            .put("req_0", JSONObject().put("module", "userInfo.VipQueryServer").put("method", "SRFVipQuery_V2").put("param", JSONObject().put("uin_list", JSONArray().put(uin))))
            .put("req_1", JSONObject().put("module", "music.UserInfo.UserInfoServer").put("method", "GetUserInfo").put("param", JSONObject().put("vec_uin", JSONArray().put(uin))))
            .put("req_2", JSONObject().put("module", "music.vip.VipInfoServer").put("method", "GetUserVipInfo").put("param", JSONObject().put("uin", uin)))
            .put("req_3", JSONObject().put("module", "vipuserinfo.GetVipInfoServer").put("method", "GetVipInfo").put("param", JSONObject().put("uin", uin)))
        runCatching {
            val resp = qqMusicuPost(probeBody, cookie)
            for (k in listOf("req_0", "req_1", "req_2", "req_3")) {
                resp.optJSONObject(k)?.let { node ->
                    consider(evaluateQQVipResponse(node, uin, playbackKey.isNotEmpty()))
                }
            }
        }
        // Probe 5: legacy c.y.qq.com fcg_get_user_vipinfo.fcg
        if (!bestMem.isVip) {
            runCatching {
                val req = Request.Builder()
                    .url("https://c.y.qq.com/rsc/fcgi-bin/fcg_get_user_vipinfo.fcg?g_tk=$gtk&loginUin=$uin&hostUin=0&format=json&inCharset=utf8&outCharset=utf-8&platform=yqq.json")
                    .header("User-Agent", CHROME_UA)
                    .header("Referer", "https://y.qq.com/")
                    .header("Cookie", cookie)
                    .build()
                Http.client.newCall(req).execute().use { resp ->
                    val json = JSONObject(resp.body?.string().orEmpty())
                    consider(evaluateQQVipResponse(json, uin, playbackKey.isNotEmpty()))
                }
            }
        }
        return prev.copy(
            loggedIn = true,
            hasCookie = true,
            playbackReady = playbackKey.isNotEmpty(),
            userId = uin,
            nickname = nick,
            avatar = avatar,
            vipLevel = bestMem.vipLevel,
            isVip = bestMem.isVip,
            isSvip = bestMem.isSvip,
            expiresAt = bestMem.expiresAt,
            membershipKnown = bestMem.membershipKnown,
            membershipVerified = bestMem.membershipVerified,
            vipLabel = bestMem.vipLabel,
        )
    }

    private fun refreshKuwo(cookie: String, prev: PlatformAccountRecord): PlatformAccountRecord {
        val map = parseCookies(cookie)
        val uid = kuwoUserIdFromCookies(map)
        val token = kuwoTokenFromCookies(map)
        if (uid.isEmpty() && token.isEmpty()) {
            return prev.copy(loggedIn = false, playbackReady = false, isVip = false, isSvip = false, vipLevel = "none", membershipVerified = false, vipLabel = "未登录")
        }
        var nick = if (uid.isNotEmpty()) "酷我用户 $uid" else "酷我用户"
        var avatar = ""
        var isVip = false
        var isSvip = false
        var expiresAt = 0L
        var verified = false
        val csrf = map["kw_token"] ?: map["Secret"] ?: token
        runCatching {
            val req = Request.Builder()
                .url("https://www.kuwo.cn/api/www/user/userInfo?uid=$uid")
                .header("User-Agent", CHROME_UA)
                .header("Referer", "https://www.kuwo.cn/")
                .header("csrf", csrf)
                .header("Cookie", cookie)
                .build()
            Http.client.newCall(req).execute().use { resp ->
                val data = JSONObject(resp.body?.string().orEmpty()).optJSONObject("data")
                if (data != null && data.length() > 0) {
                    val n = data.optString("nickname").ifBlank { data.optString("uname") }.ifBlank { data.optString("name") }
                    if (n.isNotBlank()) nick = n
                    val pic = data.optString("headImg").ifBlank { data.optString("avatar") }
                    if (pic.isNotBlank()) avatar = pic
                    val vipLv = data.optInt("vipLevel", data.optInt("vip_level", data.optInt("isVip", 0)))
                    val svipFlag = data.optInt("isSvip", 0) > 0 || data.optInt("svip", 0) > 0 || data.optInt("isLuxuryVip", 0) > 0 || data.optInt("vipLuxury", 0) > 0
                    val vipFlag = svipFlag || vipLv > 0 || data.optBoolean("isVip", false)
                    val expRaw = data.optLong("vipExpireTime", data.optLong("expireTime", 0L))
                    expiresAt = if (expRaw in 1L until 10_000_000_000L) expRaw * 1000L else expRaw
                    val expOk = expiresAt <= 0L || expiresAt > System.currentTimeMillis()
                    isSvip = svipFlag && expOk
                    isVip = vipFlag && expOk
                    verified = true
                }
            }
        }
        val lvl = when {
            isSvip -> "svip"
            isVip -> "vip"
            else -> "none"
        }
        val label = when {
            isSvip -> "酷我 SVIP"
            isVip -> "酷我 VIP"
            verified -> "普通账号"
            else -> "已登录"
        }
        return prev.copy(
            loggedIn = true,
            hasCookie = true,
            playbackReady = uid.isNotEmpty() || token.isNotEmpty(),
            userId = uid.ifBlank { "kw" },
            nickname = nick,
            avatar = avatar,
            vipLevel = lvl,
            isVip = isVip,
            isSvip = isSvip,
            expiresAt = if (isVip) expiresAt else 0L,
            membershipKnown = verified,
            membershipVerified = verified,
            vipLabel = label,
        )
    }

    internal fun evaluateKugouRolePayload(json: JSONObject?, playbackReady: Boolean, now: Long = System.currentTimeMillis()): PlatformAccountRecord {
        val data = json?.optJSONObject("data") ?: return PlatformAccountRecord("kg", "酷狗音乐", membershipKnown = false, membershipVerified = false, vipLabel = "待同步")
        val hasRole = data.has("role") || data.has("user_type") || data.has("is_vip") || data.has("vip_type")
        if (!hasRole) return PlatformAccountRecord("kg", "酷狗音乐", membershipKnown = false, membershipVerified = false, vipLabel = "待同步")
        val role = data.optInt("role", -1).takeIf { it >= 0 } ?: data.optInt("user_type", -1)
        val vipEndRaw = data.optLong("vip_end_time", 0L).takeIf { it > 0L } ?: data.optLong("end_time", 0L)
        val exp = if (vipEndRaw in 1L until 10_000_000_000L) vipEndRaw * 1000L else vipEndRaw
        val expCurrent = exp <= 0L || exp > now
        val isSvip = playbackReady && expCurrent && (role in setOf(6, 11, 13) || data.optBoolean("is_svip", false))
        val isVip = playbackReady && expCurrent && (isSvip || role in setOf(1, 2) || data.optBoolean("is_vip", false) || data.optInt("vip_type", 0) > 0)
        val lvl = when {
            isSvip -> "svip"
            isVip -> "vip"
            else -> "none"
        }
        val label = when {
            isSvip -> "酷狗 SVIP"
            isVip -> "酷狗 VIP"
            else -> "普通账号"
        }
        return PlatformAccountRecord(
            provider = "kg",
            name = "酷狗音乐",
            vipLevel = lvl,
            isVip = isVip,
            isSvip = isSvip,
            expiresAt = if (isVip) exp else 0L,
            membershipKnown = true,
            membershipVerified = true,
            vipLabel = label,
        )
    }

    private fun refreshKugou(cookie: String, prev: PlatformAccountRecord): PlatformAccountRecord {
        val map = parseCookies(cookie)
        val uid = kugouUserIdFromCookies(map)
        val token = kugouTokenFromCookies(map)
        if (uid.isEmpty()) {
            return prev.copy(loggedIn = false, playbackReady = false, isVip = false, isSvip = false, vipLevel = "none", membershipVerified = false, vipLabel = "未登录")
        }
        val playbackReady = token.isNotEmpty()
        val roleJson = runCatching {
            val req = Request.Builder()
                .url("https://vip.kugou.com/recharge/roleinfo")
                .header("User-Agent", CHROME_UA)
                .header("Referer", "https://vip.kugou.com/")
                .header("Cookie", cookie)
                .build()
            Http.client.newCall(req).execute().use { resp -> JSONObject(resp.body?.string().orEmpty()) }
        }.getOrNull()
        val mem = evaluateKugouRolePayload(roleJson, playbackReady)
        val kugoo = parseKuGooCompound(map["KuGoo"] ?: map["kugou"] ?: map["Kugou"])
        var nick = decodeKugouDisplayText(kugoo["NickName"] ?: kugoo["nickname"] ?: map["NickName"] ?: map["nickname"])
        var avatar = (kugoo["Pic"] ?: kugoo["pic"] ?: map["Pic"] ?: "").trim()
        if ((nick.isBlank() || avatar.isBlank()) && playbackReady) {
            runCatching {
                val plDoc = kugouH5GatewayPost(
                    "/v7/get_all_list",
                    cookie,
                    JSONObject()
                        .put("userid", uid.toLongOrNull() ?: 0L)
                        .put("token", token)
                        .put("total_ver", 979)
                        .put("type", 2)
                        .put("page", 1)
                        .put("pagesize", 10),
                    mapOf("plat" to "1"),
                )
                val arr = plDoc.optJSONObject("data")?.optJSONArray("info") ?: JSONArray()
                for (i in 0 until arr.length()) {
                    val item = arr.optJSONObject(i) ?: continue
                    if (nick.isBlank()) {
                        val n = decodeKugouDisplayText(item.optString("list_create_username").ifBlank { item.optString("nickname") })
                        if (n.isNotBlank()) nick = n
                    }
                    if (avatar.isBlank()) {
                        val pic = item.optString("create_user_pic").ifBlank { item.optString("pic") }.replace("{size}", "120")
                        if (pic.startsWith("http")) avatar = pic
                    }
                    if (nick.isNotBlank() && avatar.isNotBlank()) break
                }
            }
        }
        if (nick.isBlank()) nick = "酷狗用户 $uid"
        return prev.copy(
            loggedIn = true,
            hasCookie = true,
            playbackReady = playbackReady,
            userId = uid,
            nickname = nick,
            avatar = avatar.ifBlank { prev.avatar },
            vipLevel = mem.vipLevel,
            isVip = mem.isVip,
            isSvip = mem.isSvip,
            expiresAt = mem.expiresAt,
            membershipKnown = mem.membershipKnown,
            membershipVerified = mem.membershipVerified,
            vipLabel = mem.vipLabel,
        )
    }

    // ---------- Sync Playlists & Favorites ----------
    suspend fun syncAccount(platform: String): Pair<PlatformAccountRecord, List<AccountSyncedPlaylist>> = withContext(Dispatchers.IO) {
        val p = platform.lowercase()
        val rec = refreshAccount(p)
        if (!rec.loggedIn) throw IllegalStateException("${LABELS[p]}登录态已失效，请重新登录")
        val cookie = cookies[p].orEmpty()
        val outLists = ArrayList<AccountSyncedPlaylist>()
        var favTracks: List<Song> = emptyList()
        var recTracks: List<Song> = emptyList()
        val opts = rec.syncOptions

        when (p) {
            "wy" -> {
                if (opts.syncFavorites || opts.syncPlaylists) {
                    val (plJson, _) = neteaseEapiPost(
                        "/api/user/playlist",
                        JSONObject().put("uid", rec.userId).put("limit", 40).put("offset", 0).put("includeVideo", true),
                        cookie,
                    )
                    val arr = plJson.optJSONArray("playlist") ?: JSONArray()
                    for (i in 0 until minOf(arr.length(), 25)) {
                        val pl = arr.optJSONObject(i) ?: continue
                        val pid = pl.optLong("id", 0L).takeIf { it > 0L }?.toString() ?: continue
                        val special = pl.optInt("specialType", 0)
                        if (special == 5 && !opts.syncFavorites) continue
                        if (special != 5 && !opts.syncPlaylists) continue
                        val songs = fetchNeteasePlaylistTracks(pid, cookie)
                        if (special == 5) {
                            favTracks = songs
                        } else {
                            val creatorId = pl.optJSONObject("creator")?.optLong("userId", 0L)?.toString().orEmpty()
                            val kindTag = if (creatorId == rec.userId || creatorId.isBlank()) "owned" else "saved"
                            if (songs.isNotEmpty() || kindTag == "owned") {
                                outLists.add(
                                    AccountSyncedPlaylist(
                                        portableId = "wy:$kindTag:$pid",
                                        name = pl.optString("name", "网易云歌单"),
                                        coverUrl = pl.optString("coverImgUrl", ""),
                                        tracks = songs,
                                    ),
                                )
                            }
                        }
                    }
                }
                if (opts.syncRecent) {
                    runCatching {
                        val (rJson, _) = neteaseEapiPost("/api/play-record/song/list", JSONObject().put("limit", 100), cookie)
                        val arr = rJson.optJSONObject("data")?.optJSONArray("list") ?: JSONArray()
                        val list = ArrayList<Song>()
                        for (i in 0 until arr.length()) {
                            val s = arr.optJSONObject(i)?.optJSONObject("data") ?: continue
                            val id = s.optLong("id", 0L).takeIf { it > 0L }?.toString() ?: continue
                            val name = s.optString("name", "").trim()
                            if (name.isEmpty()) continue
                            val ar = s.optJSONArray("ar")
                            val singer = buildList {
                                if (ar != null) for (j in 0 until ar.length()) {
                                    ar.optJSONObject(j)?.optString("name", "")?.takeIf { it.isNotBlank() }?.let(::add)
                                }
                            }.joinToString(" / ")
                            val al = s.optJSONObject("al")
                            list.add(Song(id = id, name = name, singer = singer, albumName = al?.optString("name").orEmpty(), coverUrl = al?.optString("picUrl").orEmpty(), durationMs = s.optLong("dt", 0L), source = "wy", songId = id))
                        }
                        if (list.isEmpty()) {
                            val (uJson, _) = neteaseEapiPost("/api/v1/play/record", JSONObject().put("uid", rec.userId).put("type", 0), cookie)
                            val uArr = uJson.optJSONArray("allData") ?: uJson.optJSONArray("weekData") ?: JSONArray()
                            for (i in 0 until minOf(uArr.length(), 100)) {
                                val s = uArr.optJSONObject(i)?.optJSONObject("song") ?: continue
                                val id = s.optLong("id", 0L).takeIf { it > 0L }?.toString() ?: continue
                                val name = s.optString("name", "").trim()
                                if (name.isEmpty()) continue
                                val ar = s.optJSONArray("ar")
                                val singer = buildList {
                                    if (ar != null) for (j in 0 until ar.length()) {
                                        ar.optJSONObject(j)?.optString("name", "")?.takeIf { it.isNotBlank() }?.let(::add)
                                    }
                                }.joinToString(" / ")
                                val al = s.optJSONObject("al")
                                list.add(Song(id = id, name = name, singer = singer, albumName = al?.optString("name").orEmpty(), coverUrl = al?.optString("picUrl").orEmpty(), durationMs = s.optLong("dt", 0L), source = "wy", songId = id))
                            }
                        }
                        recTracks = list
                    }
                }
            }
            "tx" -> {
                val uin = rec.userId
                val map = parseCookies(cookie)
                val gtk = qqGtk(qqMusicKeyFromCookies(map))
                if (opts.syncFavorites) {
                    runCatching {
                        val likedBody = JSONObject()
                            .put("comm", JSONObject().put("uin", uin).put("ct", 24).put("cv", 0).put("g_tk", gtk))
                            .put(
                                "req_0",
                                JSONObject()
                                    .put("module", "music.srfDissInfo.DissInfo")
                                    .put("method", "CgiGetDiss")
                                    .put(
                                        "param",
                                        JSONObject().put("disstid", 0).put("dirid", 201).put("tag", 1).put("song_begin", 0).put("song_num", 1000).put("userinfo", 1).put("orderlist", 1),
                                    ),
                            )
                        val likedJson = qqMusicuPost(likedBody, cookie)
                        val arr = likedJson.optJSONObject("req_0")?.optJSONObject("data")?.optJSONArray("songlist") ?: JSONArray()
                        favTracks = parseQQSongArray(arr)
                    }
                }
                if (opts.syncPlaylists) {
                    val seenTids = HashSet<String>()
                    runCatching {
                        var arr = JSONArray()
                        runCatching {
                            val req = Request.Builder()
                                .url("https://c.y.qq.com/rsc/fcgi-bin/fcg_user_created_diss?hostUin=0&hostuin=$uin&sin=0&size=40&g_tk=$gtk&loginUin=$uin&format=json&platform=yqq.json")
                                .header("User-Agent", CHROME_UA)
                                .header("Referer", "https://y.qq.com/portal/profile.html")
                                .header("Cookie", cookie)
                                .build()
                            Http.client.newCall(req).execute().use { resp ->
                                arr = JSONObject(resp.body?.string().orEmpty()).optJSONObject("data")?.optJSONArray("disslist") ?: JSONArray()
                            }
                        }
                        if (arr.length() == 0) {
                            runCatching {
                                val mBody = JSONObject()
                                    .put("comm", JSONObject().put("uin", uin).put("ct", 24).put("cv", 0).put("g_tk", gtk))
                                    .put("pl", JSONObject().put("module", "music.musicasset.PlaylistBaseRead").put("method", "GetPlaylistByUin").put("param", JSONObject().put("uin", uin)))
                                val vpl = qqMusicuPost(mBody, cookie).optJSONObject("pl")?.optJSONObject("data")?.optJSONArray("v_playlist") ?: JSONArray()
                                val mapped = JSONArray()
                                for (i in 0 until vpl.length()) {
                                    val x = vpl.optJSONObject(i) ?: continue
                                    mapped.put(JSONObject().put("dirid", x.optInt("dirId", 0)).put("tid", x.optString("tid", "")).put("diss_name", x.optString("dirName", "")).put("diss_cover", x.optString("bigpicUrl", "").ifBlank { x.optString("picUrl", "") }))
                                }
                                arr = mapped
                            }
                        }
                        for (i in 0 until minOf(arr.length(), 30)) {
                            val pl = arr.optJSONObject(i) ?: continue
                            val dirid = pl.optInt("dirid", 0)
                            if (dirid == 201) continue
                            val tid = pl.optString("tid", "").ifBlank { pl.optString("dissid", "") }
                            if (tid.isBlank() || tid == "0" || !seenTids.add(tid)) continue
                            val tracks = fetchQQPlaylistTracks(tid, uin, cookie)
                            outLists.add(
                                AccountSyncedPlaylist(
                                    portableId = if (dirid > 0) "tx:owned:$tid:$dirid" else "tx:owned:$tid",
                                    name = pl.optString("diss_name", "QQ 音乐歌单"),
                                    coverUrl = pl.optString("diss_cover", ""),
                                    tracks = tracks,
                                ),
                            )
                        }
                    }
                    // 同时拉取 QQ 收藏歌单（兼容 5 字节前缀 + zlib 响应）
                    runCatching {
                        val req = Request.Builder()
                            .url("https://c.y.qq.com/fav/fcgi-bin/fcg_get_profile_order_asset.fcg?format=json&inCharset=utf8&outCharset=utf-8&cid=205360956&userid=$uin&reqtype=3&sin=0&ein=30&g_tk=$gtk&loginUin=$uin")
                            .header("User-Agent", CHROME_UA)
                            .header("Referer", "https://y.qq.com/portal/profile.html")
                            .header("Cookie", cookie)
                            .build()
                        Http.client.newCall(req).execute().use { resp ->
                            val rawBytes = resp.body?.bytes() ?: ByteArray(0)
                            val jsonStr = if (rawBytes.size > 6 && rawBytes[5] == 0x78.toByte()) {
                                runCatching {
                                    java.util.zip.InflaterInputStream(java.io.ByteArrayInputStream(rawBytes, 5, rawBytes.size - 5))
                                        .bufferedReader(Charsets.UTF_8).use { it.readText() }
                                }.getOrDefault(String(rawBytes, Charsets.UTF_8))
                            } else String(rawBytes, Charsets.UTF_8)
                            val favArr = JSONObject(jsonStr).optJSONObject("data")?.optJSONArray("cdlist") ?: JSONArray()
                            for (i in 0 until minOf(favArr.length(), 20)) {
                                val pl = favArr.optJSONObject(i) ?: continue
                                val tid = pl.optString("dissid", "").ifBlank { pl.optString("tid", "") }
                                if (tid.isBlank() || tid == "0" || !seenTids.add(tid)) continue
                                val tracks = fetchQQPlaylistTracks(tid, uin, cookie)
                                if (tracks.isNotEmpty()) {
                                    outLists.add(
                                        AccountSyncedPlaylist(
                                            portableId = "tx:saved:$tid",
                                            name = pl.optString("dissname", "QQ 音乐收藏歌单"),
                                            coverUrl = pl.optString("logo", ""),
                                            tracks = tracks,
                                        ),
                                    )
                                }
                            }
                        }
                    }
                }
            }
            "kg" -> {
                val map = parseCookies(cookie)
                val uid = kugouUserIdFromCookies(map)
                val token = kugouTokenFromCookies(map)
                if (uid.isNotEmpty() && token.isNotEmpty() && (opts.syncFavorites || opts.syncPlaylists)) {
                    runCatching {
                        val doc = kugouH5GatewayPost(
                            "/v7/get_all_list",
                            cookie,
                            JSONObject()
                                .put("userid", uid.toLongOrNull() ?: 0L)
                                .put("token", token)
                                .put("total_ver", 979)
                                .put("type", 2)
                                .put("page", 1)
                                .put("pagesize", 50),
                            mapOf("plat" to "1"),
                        )
                        val dataObj = doc.optJSONObject("data") ?: JSONObject()
                        val rawItems = ArrayList<JSONObject>()
                        fun collectArr(a: JSONArray?) {
                            if (a != null) for (i in 0 until a.length()) a.optJSONObject(i)?.let(rawItems::add)
                        }
                        collectArr(dataObj.optJSONArray("info"))
                        if (rawItems.isEmpty()) {
                            val infoObj = dataObj.optJSONObject("info") ?: dataObj
                            collectArr(infoObj.optJSONArray("collect"))
                            collectArr(infoObj.optJSONArray("love"))
                            collectArr(infoObj.optJSONArray("self"))
                            collectArr(infoObj.optJSONArray("list"))
                            collectArr(dataObj.optJSONArray("list"))
                        }
                        val seenListIds = HashSet<String>()
                        for (pl in rawItems.take(25)) {
                            val gid = pl.optString("global_collection_id", "")
                            val numListId = pl.optString("list_create_listid", "")
                                .ifBlank { pl.optString("listid", "") }
                                .ifBlank { parseKugouListId(gid) }
                            val listKey = numListId.ifBlank { gid }
                            if (listKey.isBlank() || !seenListIds.add(listKey)) continue
                            val name = decodeKugouDisplayText(pl.optString("name", "").ifBlank { pl.optString("listname", "酷狗歌单") }).ifBlank { "酷狗歌单" }
                            val isFav = numListId == "2" || pl.optInt("is_default", 0) == 1 || name.contains("我喜欢") || name.contains("我的收藏")
                            if (isFav && numListId.isNotBlank()) {
                                kugouFavListId = numListId
                                kugouFavListUid = uid
                            }
                            if (isFav && !opts.syncFavorites) continue
                            if (!isFav && !opts.syncPlaylists) continue
                            val tracks = fetchKugouPlaylistTracks(numListId.ifBlank { gid }, uid, token, cookie)
                            if (isFav) {
                                favTracks = tracks
                            } else {
                                outLists.add(
                                    AccountSyncedPlaylist(
                                        portableId = "kg:owned:$listKey",
                                        name = name,
                                        coverUrl = pl.optString("pic", "").ifBlank { pl.optString("sizable_cover", "") }.replace("{size}", "300"),
                                        tracks = tracks,
                                    ),
                                )
                            }
                        }
                    }
                }
            }
            "kw" -> {
                val map = parseCookies(cookie)
                val uid = kuwoUserIdFromCookies(map)
                val sid = kuwoTokenFromCookies(map)
                if (uid.isNotEmpty() && (opts.syncFavorites || opts.syncPlaylists)) {
                    runCatching {
                        val req = Request.Builder()
                            .url("https://nplserver.kuwo.cn/pl.svc?op=getlists&uid=$uid&sid=${URLEncoder.encode(sid, "UTF-8")}&type=all&pn=0&rn=30&format=json")
                            .header("User-Agent", CHROME_UA)
                            .header("Referer", "https://www.kuwo.cn/")
                            .header("Cookie", cookie)
                            .build()
                        Http.client.newCall(req).execute().use { resp ->
                            val root = JSONObject(resp.body?.string().orEmpty())
                            val arr = root.optJSONArray("lists") ?: root.optJSONArray("data") ?: JSONArray()
                            for (i in 0 until minOf(arr.length(), 20)) {
                                val pl = arr.optJSONObject(i) ?: continue
                                val pid = pl.optString("id", "").ifBlank { pl.optString("pid", "") }
                                if (pid.isBlank()) continue
                                val name = pl.optString("title", "").ifBlank { pl.optString("name", "酷我歌单") }
                                val isFav = name.contains("我喜欢") || pl.optString("type").equals("favorite", true)
                                if (isFav && !opts.syncFavorites) continue
                                if (!isFav && !opts.syncPlaylists) continue
                                val tracks = fetchKuwoPlaylistTracks(pid, cookie)
                                if (isFav) favTracks = tracks
                                else if (tracks.isNotEmpty()) {
                                    outLists.add(AccountSyncedPlaylist("kw:owned:$pid", name, pl.optString("pic", ""), tracks))
                                }
                            }
                        }
                    }
                }
            }
        }

        if (opts.syncFavorites) cachedFavorites[p] = favTracks
        if (opts.syncRecent) cachedRecent[p] = recTracks
        val totalLists = outLists.size + if (favTracks.isNotEmpty()) 1 else 0
        val totalTracks = outLists.sumOf { it.tracks.size } + favTracks.size + recTracks.size
        val updated = rec.copy(
            syncedLists = totalLists,
            syncedTracks = totalTracks,
            lastSyncAt = System.currentTimeMillis(),
        )
        records[p] = updated
        saveToDisk()
        updated to outLists
    }

    private fun fetchKuwoPlaylistTracks(pid: String, cookie: String): List<Song> = runCatching {
        val req = Request.Builder()
            .url("https://nplserver.kuwo.cn/pl.svc?op=getlistinfo&pid=$pid&pn=0&rn=1000&encode=utf8&keyset=pl2012&identity=kuwo&pcmp4=1&vipver=MUSIC_9.1.1.2_BCS2&newver=1")
            .header("User-Agent", CHROME_UA)
            .header("Referer", "https://www.kuwo.cn/")
            .header("Cookie", cookie)
            .build()
        Http.client.newCall(req).execute().use { resp ->
            val arr = JSONObject(resp.body?.string().orEmpty()).optJSONArray("musiclist") ?: JSONArray()
            val out = ArrayList<Song>()
            for (i in 0 until arr.length()) {
                val s = arr.optJSONObject(i) ?: continue
                val id = s.optString("id", "").ifBlank { s.optString("rid", "") }.replace("MUSIC_", "").trim()
                val name = s.optString("name", "").trim()
                if (id.isEmpty() || name.isEmpty()) continue
                out.add(
                    Song(
                        id = id,
                        name = name,
                        singer = s.optString("artist", ""),
                        albumName = s.optString("album", ""),
                        albumId = s.optString("albumid", ""),
                        coverUrl = s.optString("pic", ""),
                        durationMs = s.optLong("duration", 0L) * 1000L,
                        source = "kw",
                        songId = id,
                    ),
                )
            }
            out
        }
    }.getOrDefault(emptyList())

    // ---------- Bidirectional Cloud Writes ----------
    private fun resolveRemoteTrackId(platform: String, song: Song): String {
        val normSrc = PlaybackRacer.normalizeAccountPlatform(song.source)
        if (normSrc == platform) {
            return when (platform) {
                "wy" -> song.songId.ifBlank { song.id }.trim()
                "tx" -> song.songId.ifBlank { song.id }.trim()
                "kg" -> song.hash.orEmpty().ifBlank { song.id }.trim()
                "kw" -> song.songId.ifBlank { song.id }.replace("MUSIC_", "").trim()
                else -> song.id.trim()
            }
        }
        return ""
    }

    suspend fun togglePlatformFavoriteBidirectional(
        platform: String,
        song: Song,
        forceWant: Boolean? = null,
    ): Triple<Boolean, Boolean, String> = withContext(Dispatchers.IO) {
        val p = platform.lowercase()
        if (p == "hw") return@withContext HuaweiMusicService.toggleHuaweiFavoriteBidirectional(song, forceWant)
        val curList = cachedFavorites[p].orEmpty()
        val exists = curList.any { it.key == song.key }
        val want = forceWant ?: !exists
        cachedFavorites[p] = if (want) listOf(song) + curList.filterNot { it.key == song.key } else curList.filterNot { it.key == song.key }
        saveToDisk()

        val cookie = cookies[p].orEmpty()
        val rec = records[p]
        if (cookie.isBlank() || rec?.loggedIn != true) return@withContext Triple(want, false, "未登录${LABELS[p] ?: p}")
        val remoteId = resolveRemoteTrackId(p, song)
        if (remoteId.isBlank()) return@withContext Triple(want, false, "跨平台曲目已保存到本机，请在对应平台内同步")

        val ok = runCatching {
            when (p) {
                "wy" -> {
                    val (res, _) = neteaseEapiPost("/api/radio/like", JSONObject().put("trackId", remoteId).put("like", want), cookie)
                    res.optInt("code", 0) == 200
                }
                "tx" -> {
                    val map = parseCookies(cookie)
                    val uin = qqUinFromCookies(map).ifBlank { rec.userId }
                    val gtk = qqGtk(qqMusicKeyFromCookies(map))
                    val form = FormBody.Builder()
                        .add("loginUin", uin)
                        .add("hostUin", "0")
                        .add("format", "json")
                        .add("g_tk", gtk.toString())
                        .add("dirid", "201")
                        .add("midlist", song.id)
                        .add("typelist", "13")
                        .add("formsender", "4")
                        .add("source", "153")
                        .add("r2", "0")
                        .add("r3", "1")
                        .add("utf8", "1")
                        .build()
                    val ep = if (want) "https://c.y.qq.com/splcloud/fcgi-bin/fcg_music_add2songdir.fcg" else "https://c.y.qq.com/splcloud/fcgi-bin/fcg_music_delbatchsong.fcg"
                    val req = Request.Builder().url(ep).header("User-Agent", CHROME_UA).header("Referer", "https://y.qq.com/").header("Cookie", cookie).post(form).build()
                    Http.client.newCall(req).execute().use { resp -> JSONObject(resp.body?.string().orEmpty()).optInt("code", -1) == 0 }
                }
                "kg" -> {
                    val map = parseCookies(cookie)
                    val uid = kugouUserIdFromCookies(map)
                    val token = kugouTokenFromCookies(map)
                    val listId = resolveKugouFavListId(uid, token, cookie)
                    if (uid.isNotEmpty() && token.isNotEmpty() && listId.isNotEmpty()) {
                        kugouMutateListSong(listId, song, want, uid, token, cookie)
                    } else false
                }
                "kw" -> {
                    val map = parseCookies(cookie)
                    val uid = kuwoUserIdFromCookies(map)
                    val sid = kuwoTokenFromCookies(map)
                    val op = if (want) "add" else "del"
                    val req = Request.Builder()
                        .url("https://nplserver.kuwo.cn/pl.svc?op=$op&uid=$uid&sid=${URLEncoder.encode(sid, "UTF-8")}&type=favorite&mids=$remoteId")
                        .header("User-Agent", CHROME_UA).header("Referer", "https://www.kuwo.cn/").header("Cookie", cookie).build()
                    Http.client.newCall(req).execute().use { resp -> resp.isSuccessful }
                }
                else -> false
            }
        }.getOrDefault(false)
        Triple(want, ok, if (ok) "" else "云端同步暂未响应，变更已保存在本机")
    }

    suspend fun createPlatformPlaylistBidirectional(platform: String, name: String): Triple<AccountSyncedPlaylist?, Boolean, String> = withContext(Dispatchers.IO) {
        val p = platform.lowercase()
        val clean = name.trim()
        if (clean.isEmpty()) return@withContext Triple(null, false, "歌单名称不能为空")
        val cookie = cookies[p].orEmpty()
        val rec = records[p]
        if (cookie.isBlank() || rec?.loggedIn != true) return@withContext Triple(null, false, "请先登录${LABELS[p] ?: p}")
        return@withContext runCatching {
            var remoteId = ""
            when (p) {
                "wy" -> {
                    val (res, _) = neteaseEapiPost("/api/playlist/create", JSONObject().put("name", clean).put("privacy", 0), cookie)
                    remoteId = res.optLong("id", 0L).takeIf { it > 0L }?.toString()
                        ?: res.optJSONObject("playlist")?.optLong("id", 0L)?.takeIf { it > 0L }?.toString().orEmpty()
                }
                "tx" -> {
                    val map = parseCookies(cookie)
                    val uin = qqUinFromCookies(map).ifBlank { rec.userId }
                    val gtk = qqGtk(qqMusicKeyFromCookies(map))
                    val form = FormBody.Builder()
                        .add("loginUin", uin).add("hostUin", "0").add("format", "json").add("g_tk", gtk.toString())
                        .add("dirname", clean).add("formsender", "4").add("utf8", "1").build()
                    val req = Request.Builder()
                        .url("https://c.y.qq.com/splcloud/fcgi-bin/create_playlist.fcg")
                        .header("User-Agent", CHROME_UA).header("Referer", "https://y.qq.com/").header("Cookie", cookie).post(form).build()
                    Http.client.newCall(req).execute().use { resp ->
                        val j = JSONObject(resp.body?.string().orEmpty())
                        val dirid = j.optInt("dirid", 0)
                        val tid = j.optString("tid", "")
                        if (tid.isNotBlank()) remoteId = if (dirid > 0) "$tid:$dirid" else tid
                    }
                }
                "kg" -> {
                    val map = parseCookies(cookie)
                    val uid = kugouUserIdFromCookies(map)
                    val token = kugouTokenFromCookies(map)
                    if (uid.isNotEmpty() && token.isNotEmpty()) {
                        val doc = kugouH5GatewayPost(
                            "/v4/add_list",
                            cookie,
                            JSONObject()
                                .put("userid", uid.toLongOrNull() ?: 0L)
                                .put("token", token)
                                .put("name", clean)
                                .put("is_pri", 0)
                                .put("type", 0),
                            mapOf("plat" to "1"),
                        )
                        val data = doc.optJSONObject("data")
                        remoteId = data?.optString("listid", "").orEmpty()
                            .ifBlank { data?.optString("global_collection_id", "").orEmpty() }
                            .ifBlank { doc.optString("listid", "") }
                    }
                }
                "kw" -> {
                    val map = parseCookies(cookie)
                    val uid = kuwoUserIdFromCookies(map)
                    val sid = kuwoTokenFromCookies(map)
                    val req = Request.Builder()
                        .url("https://nplserver.kuwo.cn/pl.svc?op=new&uid=$uid&sid=${URLEncoder.encode(sid, "UTF-8")}&name=${URLEncoder.encode(clean, "UTF-8")}&format=json")
                        .header("User-Agent", CHROME_UA).header("Referer", "https://www.kuwo.cn/").header("Cookie", cookie).build()
                    Http.client.newCall(req).execute().use { resp ->
                        val j = JSONObject(resp.body?.string().orEmpty())
                        remoteId = j.optString("id", "").ifBlank { j.optString("pid", "") }
                    }
                }
            }
            val finalId = remoteId.ifBlank { "local-${System.currentTimeMillis()}" }
            val pl = AccountSyncedPlaylist(portableId = "$p:owned:$finalId", name = clean, coverUrl = "", tracks = emptyList())
            Triple(pl, remoteId.isNotBlank(), if (remoteId.isNotBlank()) "" else "已在本机创建，平台云端暂未返回 ID")
        }.getOrElse { e ->
            Triple(null, false, e.message ?: "创建歌单失败")
        }
    }

    suspend fun deletePlatformPlaylistBidirectional(platform: String, remoteId: String): Pair<Boolean, String> = withContext(Dispatchers.IO) {
        val p = platform.lowercase()
        if (remoteId.isBlank() || remoteId.startsWith("local-")) return@withContext (false to "")
        val cookie = cookies[p].orEmpty()
        val rec = records[p]
        if (cookie.isBlank() || rec?.loggedIn != true) return@withContext (false to "")
        runCatching {
            when (p) {
                "wy" -> {
                    val (res, _) = neteaseEapiPost("/api/playlist/remove", JSONObject().put("ids", "[$remoteId]"), cookie)
                    (res.optInt("code", 0) == 200) to ""
                }
                "tx" -> {
                    val dirid = remoteId.substringAfter(':', "").ifBlank { return@runCatching false to "" }
                    val map = parseCookies(cookie)
                    val uin = qqUinFromCookies(map).ifBlank { rec.userId }
                    val gtk = qqGtk(qqMusicKeyFromCookies(map))
                    val form = FormBody.Builder()
                        .add("loginUin", uin).add("hostUin", "0").add("format", "json").add("g_tk", gtk.toString())
                        .add("dirid", dirid).add("formsender", "4").build()
                    val req = Request.Builder()
                        .url("https://c.y.qq.com/splcloud/fcgi-bin/fcg_fav_modsongdir.fcg")
                        .header("User-Agent", CHROME_UA).header("Referer", "https://y.qq.com/").header("Cookie", cookie).post(form).build()
                    Http.client.newCall(req).execute().use { resp -> (JSONObject(resp.body?.string().orEmpty()).optInt("code", -1) == 0) to "" }
                }
                "kw" -> {
                    val map = parseCookies(cookie)
                    val uid = kuwoUserIdFromCookies(map)
                    val sid = kuwoTokenFromCookies(map)
                    val req = Request.Builder()
                        .url("https://nplserver.kuwo.cn/pl.svc?op=del&uid=$uid&sid=${URLEncoder.encode(sid, "UTF-8")}&pid=$remoteId&format=json")
                        .header("User-Agent", CHROME_UA).header("Referer", "https://www.kuwo.cn/").header("Cookie", cookie).build()
                    Http.client.newCall(req).execute().use { resp -> resp.isSuccessful to "" }
                }
                else -> false to ""
            }
        }.getOrElse { false to (it.message ?: "云端删除未成功") }
    }

    suspend fun changePlatformPlaylistSongBidirectional(platform: String, remoteId: String, song: Song, add: Boolean): Pair<Boolean, String> = withContext(Dispatchers.IO) {
        val p = platform.lowercase()
        if (remoteId.isBlank() || remoteId.startsWith("local-")) return@withContext (false to "")
        val cookie = cookies[p].orEmpty()
        val rec = records[p]
        if (cookie.isBlank() || rec?.loggedIn != true) return@withContext (false to "")
        val trackId = resolveRemoteTrackId(p, song)
        if (trackId.isBlank()) return@withContext (false to "跨平台曲目仅同步本机")
        runCatching {
            when (p) {
                "wy" -> {
                    val (res, _) = neteaseEapiPost(
                        "/api/playlist/manipulate/tracks",
                        JSONObject().put("op", if (add) "add" else "del").put("pid", remoteId).put("trackIds", "[$trackId]").put("imme", "true"),
                        cookie,
                    )
                    (res.optInt("code", 0) == 200 || res.optInt("status", 0) == 200) to ""
                }
                "tx" -> {
                    val dirid = remoteId.substringAfter(':', "").ifBlank { return@runCatching false to "" }
                    val map = parseCookies(cookie)
                    val uin = qqUinFromCookies(map).ifBlank { rec.userId }
                    val gtk = qqGtk(qqMusicKeyFromCookies(map))
                    val form = FormBody.Builder()
                        .add("loginUin", uin).add("hostUin", "0").add("format", "json").add("g_tk", gtk.toString())
                        .add("dirid", dirid).add("midlist", song.id).add("typelist", "13").add("formsender", "4").add("utf8", "1").build()
                    val ep = if (add) "https://c.y.qq.com/splcloud/fcgi-bin/fcg_music_add2songdir.fcg" else "https://c.y.qq.com/splcloud/fcgi-bin/fcg_music_delbatchsong.fcg"
                    val req = Request.Builder().url(ep).header("User-Agent", CHROME_UA).header("Referer", "https://y.qq.com/").header("Cookie", cookie).post(form).build()
                    Http.client.newCall(req).execute().use { resp -> (JSONObject(resp.body?.string().orEmpty()).optInt("code", -1) == 0) to "" }
                }
                "kg" -> {
                    val map = parseCookies(cookie)
                    val uid = kugouUserIdFromCookies(map)
                    val token = kugouTokenFromCookies(map)
                    val listId = parseKugouListId(remoteId)
                    if (uid.isNotEmpty() && token.isNotEmpty() && listId.isNotEmpty()) {
                        kugouMutateListSong(listId, song, add, uid, token, cookie) to ""
                    } else (false to "")
                }
                "kw" -> {
                    val map = parseCookies(cookie)
                    val uid = kuwoUserIdFromCookies(map)
                    val sid = kuwoTokenFromCookies(map)
                    val op = if (add) "add" else "del"
                    val req = Request.Builder()
                        .url("https://nplserver.kuwo.cn/pl.svc?op=$op&uid=$uid&sid=${URLEncoder.encode(sid, "UTF-8")}&pid=$remoteId&mids=$trackId")
                        .header("User-Agent", CHROME_UA).header("Referer", "https://www.kuwo.cn/").header("Cookie", cookie).build()
                    Http.client.newCall(req).execute().use { resp -> resp.isSuccessful to "" }
                }
                else -> false to ""
            }
        }.getOrElse { false to (it.message ?: "云端同步失败") }
    }

    fun getCookie(platform: String): String {
        val p = platform.lowercase()
        val rec = records[p]
        return if (rec != null && rec.loggedIn) cookies[p].orEmpty() else ""
    }

    private fun fetchNeteasePlaylistTracks(pid: String, cookie: String): List<Song> = runCatching {
        val (detail, _) = neteaseEapiPost("/api/v6/playlist/detail", JSONObject().put("id", pid).put("n", 1000).put("s", 0), cookie)
        val tracks = detail.optJSONObject("playlist")?.optJSONArray("tracks") ?: JSONArray()
        val out = ArrayList<Song>()
        for (i in 0 until tracks.length()) {
            val s = tracks.optJSONObject(i) ?: continue
            val id = s.optLong("id", 0L).takeIf { it > 0L }?.toString() ?: continue
            val name = s.optString("name", "").trim()
            if (name.isEmpty()) continue
            val ar = s.optJSONArray("ar")
            val singer = buildList {
                if (ar != null) for (j in 0 until ar.length()) {
                    ar.optJSONObject(j)?.optString("name", "")?.takeIf { it.isNotBlank() }?.let(::add)
                }
            }.joinToString(" / ")
            val al = s.optJSONObject("al")
            out.add(
                Song(
                    id = id,
                    name = name,
                    singer = singer,
                    albumName = al?.optString("name", "").orEmpty(),
                    albumId = al?.optLong("id", 0L)?.takeIf { it > 0L }?.toString().orEmpty(),
                    coverUrl = al?.optString("picUrl", "").orEmpty(),
                    durationMs = s.optLong("dt", 0L),
                    source = "wy",
                    songId = id,
                ),
            )
        }
        out
    }.getOrDefault(emptyList())

    private fun fetchQQPlaylistTracks(tid: String, uin: String, cookie: String): List<Song> = runCatching {
        val req = Request.Builder()
            .url("https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg?type=1&utf8=1&disstid=$tid&loginUin=$uin&format=json&platform=yqq.json")
            .header("User-Agent", CHROME_UA)
            .header("Referer", "https://y.qq.com/n/yqq/playlist")
            .header("Cookie", cookie)
            .build()
        Http.client.newCall(req).execute().use { resp ->
            val arr = JSONObject(resp.body?.string().orEmpty()).optJSONArray("cdlist")?.optJSONObject(0)?.optJSONArray("songlist") ?: JSONArray()
            parseQQSongArray(arr)
        }
    }.getOrDefault(emptyList())

    private fun parseQQSongArray(arr: JSONArray): List<Song> {
        val out = ArrayList<Song>()
        for (i in 0 until arr.length()) {
            val raw = arr.optJSONObject(i) ?: continue
            val t = if (raw.has("mid") || raw.has("songmid")) raw else (raw.optJSONObject("track_info") ?: raw)
            val mid = t.optString("mid", "").ifBlank { t.optString("songmid", "") }
            val name = t.optString("name", "").ifBlank { t.optString("songname", "") }.trim()
            if (mid.isBlank() || name.isEmpty()) continue
            val singers = t.optJSONArray("singer")?.let { sa ->
                (0 until sa.length()).mapNotNull { sa.optJSONObject(it)?.optString("name")?.takeIf { n -> n.isNotBlank() } }.joinToString(" / ")
            }.orEmpty()
            val album = t.optJSONObject("album")
            val albumMid = album?.optString("mid", "").orEmpty().ifBlank { t.optString("albummid", "") }
            val mediaMid = t.optJSONObject("file")?.optString("media_mid", "").orEmpty().ifBlank { t.optString("strMediaMid", mid) }
            out.add(
                Song(
                    id = mid,
                    name = name,
                    singer = singers,
                    albumName = album?.optString("name", "").orEmpty().ifBlank { t.optString("albumname", "") },
                    albumId = albumMid,
                    coverUrl = if (albumMid.isNotBlank()) "https://y.qq.com/music/photo_new/T002R300x300M000$albumMid.jpg?max_age=2592000" else "",
                    durationMs = t.optLong("interval", 0L) * 1000L,
                    source = "tx",
                    strMediaMid = mediaMid,
                    songId = t.optString("id", mid),
                ),
            )
        }
        return out
    }

    private fun resolveKugouFavListId(uid: String, token: String, cookie: String): String {
        if (kugouFavListId.isNotEmpty() && kugouFavListUid == uid) return kugouFavListId
        return runCatching {
            val doc = kugouH5GatewayPost(
                "/v7/get_all_list",
                cookie,
                JSONObject()
                    .put("userid", uid.toLongOrNull() ?: 0L)
                    .put("token", token)
                    .put("total_ver", 979)
                    .put("type", 2)
                    .put("page", 1)
                    .put("pagesize", 50),
                mapOf("plat" to "1"),
            )
            val arr = doc.optJSONObject("data")?.optJSONArray("info") ?: JSONArray()
            for (i in 0 until arr.length()) {
                val pl = arr.optJSONObject(i) ?: continue
                val numId = pl.optString("list_create_listid", "").ifBlank { pl.optString("listid", "") }
                    .ifBlank { parseKugouListId(pl.optString("global_collection_id", "")) }
                val name = pl.optString("name", "")
                if (numId == "2" || pl.optInt("is_default", 0) == 1 || name.contains("我喜欢")) {
                    if (numId.isNotEmpty()) {
                        kugouFavListId = numId
                        kugouFavListUid = uid
                        return@runCatching numId
                    }
                }
            }
            "2"
        }.getOrDefault("2")
    }

    private fun kugouMutateListSong(listId: String, song: Song, add: Boolean, uid: String, token: String, cookie: String): Boolean {
        val hash = (song.hash.orEmpty().ifBlank { song.id }).trim().lowercase(Locale.ROOT)
        if (hash.isEmpty()) return false
        val numListId = listId.toLongOrNull()
        val numUid = uid.toLongOrNull() ?: 0L
        return if (add) {
            val resObj = JSONObject()
                .put("number", 1)
                .put("name", song.name.trim())
                .put("hash", hash)
                .put("size", 0)
                .put("sort", 0)
                .put("timelen", song.durationMs)
                .put("bitrate", 0)
                .put("album_id", song.albumId.toLongOrNull() ?: 0L)
                .put("mixsongid", song.mixSongId.toLongOrNull() ?: 0L)
            val body = JSONObject()
                .put("userid", numUid)
                .put("token", token)
                .put("listid", numListId ?: listId)
                .put("list_ver", 0)
                .put("type", 0)
                .put("slow_upload", 1)
                .put("scene", "false;null")
                .put("data", JSONArray().put(resObj))
            val doc = kugouH5GatewayPost(
                "/v6/add_song",
                cookie,
                body,
                mapOf(
                    "last_time" to (System.currentTimeMillis() / 1000L).toString(),
                    "last_area" to "gztx",
                    "userid" to uid,
                    "token" to token,
                ),
            )
            doc.optInt("status", 0) == 1
        } else {
            var fileId = kugouFileIdByHash[hash].orEmpty()
            if (fileId.isEmpty()) {
                fetchKugouPlaylistTracks(listId, uid, token, cookie)
                fileId = kugouFileIdByHash[hash].orEmpty()
            }
            if (fileId.isEmpty()) return false
            val body = JSONObject()
                .put("listid", numListId ?: listId)
                .put("userid", numUid)
                .put("token", token)
                .put("type", 0)
                .put("list_ver", 0)
                .put("data", JSONArray().put(JSONObject().put("fileid", fileId.toLongOrNull() ?: fileId)))
            val doc = kugouH5GatewayPost("/v4/delete_songs", cookie, body)
            if (doc.optInt("status", 0) == 1) {
                kugouFileIdByHash.remove(hash)
                true
            } else false
        }
    }

    private fun fetchKugouPlaylistTracks(listIdOrGid: String, uid: String, token: String, cookie: String): List<Song> = runCatching {
        val listId = parseKugouListId(listIdOrGid)
        if (listId.isEmpty()) return@runCatching emptyList()
        val out = ArrayList<Song>()
        val seen = HashSet<String>()
        val pageSize = 50
        for (page in 1..20) {
            val body = JSONObject()
                .put("listid", listId.toLongOrNull() ?: listId)
                .put("userid", uid.toLongOrNull() ?: 0L)
                .put("area_code", 1)
                .put("show_relate_goods", 1)
                .put("pagesize", pageSize)
                .put("allplatform", 1)
                .put("show_cover", 1)
                .put("type", 0)
                .put("token", token)
                .put("page", page)
            val doc = kugouH5GatewayPost("/v4/get_list_all_file", cookie, body, mapOf("plat" to "1"))
            val data = doc.optJSONObject("data") ?: break
            val arr = data.optJSONArray("info")
                ?: data.optJSONArray("songs")
                ?: data.optJSONArray("lists")
                ?: data.optJSONArray("file")
                ?: break
            if (arr.length() == 0) break
            var added = 0
            for (i in 0 until arr.length()) {
                val s = arr.optJSONObject(i) ?: continue
                val hash = s.optString("hash", "").ifBlank { s.optString("FileHash", "") }.trim()
                val full = decodeKugouDisplayText(s.optString("name", "").ifBlank { s.optString("filename", "") })
                if (hash.isBlank() || full.isEmpty()) continue
                if (!seen.add(hash.lowercase(Locale.ROOT))) continue
                val fileId = s.optString("fileid", "").ifBlank { s.optString("file_id", "") }
                if (fileId.isNotBlank()) kugouFileIdByHash[hash.lowercase(Locale.ROOT)] = fileId
                val singersArr = s.optJSONArray("singerinfo")
                val singerFromArr = if (singersArr != null) {
                    (0 until singersArr.length()).mapNotNull {
                        singersArr.optJSONObject(it)?.optString("name")?.takeIf { n -> n.isNotBlank() }
                    }.joinToString(" / ")
                } else ""
                val parts = full.split(" - ", limit = 2)
                val singer = singerFromArr.ifBlank { if (parts.size == 2) parts[0].trim() else "" }
                val name = if (parts.size == 2) parts[1].trim() else full
                val durRaw = s.optLong("timelen", 0L).takeIf { it > 0L } ?: (s.optLong("duration", 0L) * 1000L)
                val mixId = s.optString("mixsongid", "").ifBlank { s.optString("album_audio_id", "") }
                val hashes = LinkedHashMap<String, String>()
                hashes["128k"] = hash
                s.optJSONObject("relate_goods")?.let { rg ->
                    rg.optString("hash_320").takeIf { it.isNotBlank() }?.let { hashes["320k"] = it }
                    rg.optString("hash_flac").takeIf { it.isNotBlank() }?.let { hashes["flac"] = it }
                    rg.optString("hash_high").takeIf { it.isNotBlank() }?.let { hashes["flac24bit"] = it }
                }
                s.optString("hash_320").takeIf { it.isNotBlank() }?.let { hashes["320k"] = it }
                s.optString("hash_flac").takeIf { it.isNotBlank() }?.let { hashes["flac"] = it }
                s.optString("hash_high").takeIf { it.isNotBlank() }?.let { hashes["flac24bit"] = it }
                out.add(
                    Song(
                        id = hash,
                        name = name,
                        singer = singer,
                        albumName = s.optJSONObject("albuminfo")?.optString("name", "").orEmpty().ifBlank { s.optString("album_name", "") },
                        albumId = s.optJSONObject("albuminfo")?.optString("id", "").orEmpty().ifBlank { s.optString("album_id", "") },
                        coverUrl = s.optString("cover", "").ifBlank { s.optJSONObject("trans_param")?.optString("union_cover", "").orEmpty() }.replace("{size}", "300"),
                        durationMs = if (durRaw in 1..9999) durRaw * 1000L else durRaw,
                        source = "kg",
                        hash = hash,
                        hashes = hashes,
                        mixSongId = mixId,
                    ),
                )
                added++
            }
            val total = data.optInt("count", 0)
            if (arr.length() < pageSize || added == 0 || (total > 0 && out.size >= total)) break
        }
        out.reverse()
        out
    }.getOrDefault(emptyList())

    private data class ProbeAudioResult(
        val ok: Boolean,
        val contentType: String = "",
        val totalBytes: Long = 0L,
    )

    // ---------- Official Account Playback URL Resolution + Range Probe ----------
    private fun probeAudioUrl(url: String, expectedDurationMs: Long, excludeUrls: List<String>): ProbeAudioResult {
        if (!url.startsWith("http://", true) && !url.startsWith("https://", true)) return ProbeAudioResult(false)
        if (url in excludeUrls) return ProbeAudioResult(false)
        if (expectedDurationMs >= 45_000L && PREVIEW_URL_RE.containsMatchIn(url)) return ProbeAudioResult(false)
        return runCatching {
            fun buildReq(method: String): Request {
                val rb = Request.Builder().url(url).header("User-Agent", CHROME_UA)
                if (method == "GET") rb.header("Range", "bytes=0-1")
                val low = url.lowercase(Locale.ROOT)
                when {
                    "163.com" in low || "126.net" in low -> rb.header("Referer", "https://music.163.com/")
                    "qq.com" in low || "qqmusic" in low -> rb.header("Referer", "https://y.qq.com/")
                    "kugou.com" in low -> rb.header("Referer", "https://www.kugou.com/")
                    "kuwo.cn" in low || "kwcdn" in low -> rb.header("Referer", "https://www.kuwo.cn/")
                }
                if (method == "HEAD") rb.head()
                return rb.build()
            }
            val low = url.lowercase(Locale.ROOT)
            Http.client.newCall(buildReq("GET")).execute().use { firstResp ->
                val respToCheck = if (firstResp.code in setOf(403, 405, 416)) {
                    Http.client.newCall(buildReq("HEAD")).execute()
                } else firstResp
                try {
                    if (respToCheck.code >= 400) return ProbeAudioResult(false)
                    val ct = respToCheck.header("Content-Type").orEmpty().lowercase(Locale.ROOT)
                    if (ct.contains("text/html") || ct.contains("application/json") || ct.contains("text/plain") || ct.contains("application/xml")) return ProbeAudioResult(false, ct, 0L)
                    val cr = respToCheck.header("Content-Range").orEmpty()
                    val total = Regex("/(\\d+)\\s*$").find(cr)?.groupValues?.get(1)?.toLongOrNull()
                        ?: (if (respToCheck.code == 200) respToCheck.header("Content-Length")?.toLongOrNull() ?: 0L else 0L)
                    if (total in 1L..23_999L) return ProbeAudioResult(false, ct, total)
                    if (expectedDurationMs >= 45_000L && total > 0L) {
                        val isLossless = Regex("\\.(?:flac|ape|wav)(?:$|\\?)").containsMatchIn(low) || ct.contains("flac") || ct.contains("wav")
                        val durSec = expectedDurationMs / 1000L
                        val minExpected = durSec * (if (isLossless) 45_000L else 9_500L)
                        if (total < minExpected) return ProbeAudioResult(false, ct, total)
                    }
                    ProbeAudioResult(true, ct, total)
                } finally {
                    if (respToCheck !== firstResp) respToCheck.close()
                }
            }
        }.getOrDefault(ProbeAudioResult(true))
    }

    suspend fun resolveNative(
        platform: String,
        song: Song,
        quality: String,
        excludeUrls: List<String>,
        forceResolve: Boolean,
    ): ResolvedPlaybackHit? = withContext(Dispatchers.IO) {
        val p = platform.lowercase()
        val rec = records[p] ?: return@withContext null
        val cookie = cookies[p].orEmpty()
        if (!rec.loggedIn || !rec.playbackReady || cookie.isBlank()) return@withContext null
        val cacheKey = "$p:${song.id}:$quality:${rec.userId}"
        if (!forceResolve && excludeUrls.isEmpty()) {
            val cached = urlCache[cacheKey]
            if (cached != null && System.currentTimeMillis() < cached.second) return@withContext cached.first
        }
        val isVip = isEntitledVip(rec)
        val isSvip = isEntitledSvip(rec)
        val resolved = when (p) {
            "wy" -> resolveNeteaseUrl(cookie, song, quality, isVip, isSvip, excludeUrls)
            "tx" -> resolveQQUrl(cookie, rec.userId, song, quality, isVip, isSvip, excludeUrls)
            "kg" -> resolveKugouUrl(cookie, song, quality, isVip, isSvip, excludeUrls)
            "kw" -> resolveKuwoUrl(cookie, song, quality, isVip, isSvip, excludeUrls)
            else -> null
        } ?: return@withContext null
        val (url, actualQ) = resolved
        val label = if (isVip) "${LABELS[p]}会员账号" else "${LABELS[p]}账号"
        val hit = ResolvedPlaybackHit(
            url = url,
            origin = "account",
            sourceId = "account:$p",
            sourceName = label,
            switched = false,
            actualQuality = actualQ,
        )
        urlCache[cacheKey] = hit to (System.currentTimeMillis() + 90_000L)
        hit
    }

    private fun mapNeteaseActualQuality(entry: JSONObject, fallbackQ: String): String {
        val lvl = entry.optString("level", "").trim().lowercase(Locale.ROOT)
        if (lvl.isNotEmpty()) {
            return when (lvl) {
                "jymaster" -> "jymaster"
                "sky" -> "sky"
                "jyeffect" -> "jyeffect"
                "hires" -> "flac24bit"
                "lossless" -> "flac"
                "exhigh" -> "320k"
                "standard", "higher" -> "128k"
                else -> fallbackQ
            }
        }
        val type = entry.optString("type", "").trim().lowercase(Locale.ROOT)
        val br = entry.optInt("br", 0)
        return when {
            type == "flac" || br >= 600_000 -> if (br >= 1_400_000) "flac24bit" else "flac"
            br >= 256_000 -> "320k"
            br > 0 -> "128k"
            else -> fallbackQ
        }
    }

    private fun resolveNeteaseUrl(cookie: String, song: Song, quality: String, isVip: Boolean, isSvip: Boolean, excludeUrls: List<String>): Pair<String, String>? {
        val id = song.songId.ifBlank { song.id }.trim()
        if (!id.matches(Regex("^\\d+$"))) return null
        val allLevels = listOf(
            Triple("jymaster", "jymaster", true to true),
            Triple("sky", "sky", true to true),
            Triple("jyeffect", "jyeffect", true to true),
            Triple("flac24bit", "hires", true to false),
            Triple("flac", "lossless", true to false),
            Triple("320k", "exhigh", false to false),
            Triple("128k", "standard", false to false),
        )
        val reqKey = when (quality.trim().lowercase(Locale.ROOT)) {
            "hires", "master", "ultrahd" -> "flac24bit"
            "lossless", "spatial" -> "flac"
            "exhigh", "hq" -> "320k"
            "standard" -> "128k"
            else -> quality.trim().lowercase(Locale.ROOT)
        }
        val startIdx = allLevels.indexOfFirst { it.first == reqKey || it.second == reqKey }.takeIf { it >= 0 } ?: (allLevels.size - 2)
        val chain = allLevels.drop(startIdx).filter { (_, _, flags) ->
            val (vipOnly, svipOnly) = flags
            (!svipOnly || isSvip) && (!vipOnly || isVip)
        }
        var fallbackCandidate: Pair<String, String>? = null
        for ((qKey, level, _) in chain) {
            val isHighTier = qKey != "128k" && qKey != "320k"
            val payload = JSONObject()
                .put("ids", "[$id]")
                .put("level", level)
                .put("encodeType", if (isHighTier) "flac" else "aac")
            if (level == "sky") payload.put("immerseType", "c51")
            val entry = runCatching {
                neteaseEapiPost("/api/song/enhance/player/url/v1", payload, cookie)
                    .first.optJSONArray("data")?.optJSONObject(0)
            }.getOrNull() ?: continue
            val fee = entry.optInt("fee", 0)
            val code = entry.optInt("code", 0)
            val hasTrial = !entry.isNull("freeTrialInfo") && entry.optJSONObject("freeTrialInfo") != null
            val url = entry.optString("url", "")
            if (hasTrial || (url.isBlank() && !isVip && (fee == 1 || fee == 4))) {
                if (!isVip || qKey == "128k") return fallbackCandidate
                continue
            }
            if (url.isBlank() || code == -110 || code == 404) continue
            val reportedQ = mapNeteaseActualQuality(entry, qKey)
            val entrySize = entry.optLong("size", 0L)
            val durMs = if (song.durationMs > 0L) song.durationMs else entry.optLong("time", 0L)
            if (durMs >= 45_000L && entrySize > 0L) {
                val minSize = (durMs / 1000L) * (if (com.lxlia.player.model.QualityCatalog.isLossless(reportedQ)) 45_000L else 9_500L)
                if (entrySize < minSize) continue
            }
            val pr = probeAudioUrl(url, song.durationMs, excludeUrls)
            if (!pr.ok) continue
            val actualQ = com.lxlia.player.model.QualityCatalog.inferActualQualityFromStream(
                "wy", reportedQ, url, pr.contentType, if (pr.totalBytes > 0L) pr.totalBytes else entrySize, durMs,
            )
            if (com.lxlia.player.model.QualityCatalog.isLossless(qKey) && !com.lxlia.player.model.QualityCatalog.isLossless(actualQ)) {
                if (fallbackCandidate == null) fallbackCandidate = url to actualQ
                continue
            }
            return url to actualQ
        }
        if (fallbackCandidate != null) return fallbackCandidate
        val alt = runCatching {
            val br = if (isVip) 999000 else 320000
            neteaseEapiPost("/api/song/enhance/player/url", JSONObject().put("ids", "[$id]").put("br", br), cookie)
                .first.optJSONArray("data")?.optJSONObject(0)
        }.getOrNull()
        if (alt != null) {
            val u2 = alt.optString("url", "")
            val hasTrial2 = !alt.isNull("freeTrialInfo") && alt.optJSONObject("freeTrialInfo") != null
            if (u2.isNotBlank() && !hasTrial2) {
                val pr2 = probeAudioUrl(u2, song.durationMs, excludeUrls)
                if (pr2.ok) {
                    val rep2 = mapNeteaseActualQuality(alt, if (isVip) "flac" else "320k")
                    val durMs2 = if (song.durationMs > 0L) song.durationMs else alt.optLong("time", 0L)
                    val actualQ2 = com.lxlia.player.model.QualityCatalog.inferActualQualityFromStream(
                        "wy", rep2, u2, pr2.contentType, if (pr2.totalBytes > 0L) pr2.totalBytes else alt.optLong("size", 0L), durMs2,
                    )
                    return u2 to actualQ2
                }
            }
        }
        return null
    }

    private fun fetchQQMediaMid(mid: String, uin: String, cookie: String): String {
        qqMediaMidCache[mid]?.let { return it }
        val found = runCatching {
            val reqBody = JSONObject()
                .put("comm", JSONObject().put("uin", uin).put("format", "json").put("ct", 24).put("cv", 0))
                .put(
                    "req_0",
                    JSONObject()
                        .put("module", "music.pf_song_detail_svr")
                        .put("method", "get_song_detail_yqq")
                        .put("param", JSONObject().put("song_mid", mid).put("song_type", 0)),
                )
            val doc = qqMusicuPost(reqBody, cookie)
            doc.optJSONObject("req_0")?.optJSONObject("data")?.optJSONObject("track_info")
                ?.optJSONObject("file")?.optString("media_mid", "").orEmpty().trim()
        }.getOrDefault("")
        if (found.isNotEmpty()) {
            if (qqMediaMidCache.size > 200) qqMediaMidCache.clear()
            qqMediaMidCache[mid] = found
        }
        return found
    }

    private fun resolveQQUrl(cookie: String, userId: String, song: Song, quality: String, isVip: Boolean, isSvip: Boolean, excludeUrls: List<String>): Pair<String, String>? {
        val mid = song.id.trim()
        if (mid.isEmpty()) return null
        val map = parseCookies(cookie)
        val uin = qqUinFromCookies(map).ifBlank { userId }
        val key = qqPlaybackKeyFromCookies(map)
        if (uin.isEmpty() || key.isEmpty()) return null
        val rawMediaMid = song.strMediaMid.trim()
        val mediaMid = if (rawMediaMid.isNotEmpty() && rawMediaMid != mid) {
            rawMediaMid
        } else {
            fetchQQMediaMid(mid, uin, cookie).ifBlank { rawMediaMid.ifBlank { mid } }
        }
        data class QQTemplate(val key: String, val prefix: String, val ext: String, val vipOnly: Boolean, val svipOnly: Boolean)
        val templates = listOf(
            QQTemplate("master", "AI00", ".flac", true, true),
            QQTemplate("flac24bit", "RS01", ".flac", true, true),
            QQTemplate("flac", "F000", ".flac", true, false),
            QQTemplate("320k", "M800", ".mp3", true, false),
            QQTemplate("128k", "M500", ".mp3", false, false),
            QQTemplate("128k", "C400", ".m4a", false, false),
        )
        val reqKey = when (quality.trim().lowercase(Locale.ROOT)) {
            "hires", "jymaster", "ultrahd" -> "flac24bit"
            "lossless", "spatial" -> "flac"
            "exhigh", "hq" -> "320k"
            "standard" -> "128k"
            else -> quality.trim().lowercase(Locale.ROOT)
        }
        val start = templates.indexOfFirst { it.key == reqKey }.takeIf { it >= 0 } ?: (templates.size - 2)
        val allowed = templates.drop(start).filter { (!it.svipOnly || isSvip) && (!it.vipOnly || isVip) }
        val filenames = JSONArray()
        val mids = JSONArray()
        val types = JSONArray()
        val mediaIds = listOf(mediaMid, mid).distinct()
        for (tpl in allowed) {
            for (mId in mediaIds) {
                filenames.put("${tpl.prefix}$mId${tpl.ext}")
                mids.put(mid)
                types.put(0)
            }
        }
        val guid = (10_000_000..99_999_999).random().toString()
        val reqBody = JSONObject()
            .put("comm", JSONObject().put("uin", uin).put("format", "json").put("ct", 19).put("cv", 0).put("authst", key))
            .put(
                "req_0",
                JSONObject()
                    .put("module", "vkey.GetVkeyServer")
                    .put("method", "CgiGetVkey")
                    .put(
                        "param",
                        JSONObject()
                            .put("guid", guid)
                            .put("songmid", mids)
                            .put("songtype", types)
                            .put("filename", filenames)
                            .put("uin", uin)
                            .put("loginflag", 1)
                            .put("platform", "20"),
                    ),
            )
        val json = runCatching { qqMusicuPost(reqBody, cookie) }.getOrNull() ?: return null
        val data = json.optJSONObject("req_0")?.optJSONObject("data") ?: return null
        val infos = data.optJSONArray("midurlinfo") ?: return null
        val sips = data.optJSONArray("sip")
        val sipList = buildList {
            if (sips != null) for (i in 0 until sips.length()) {
                sips.optString(i, "").takeIf { it.startsWith("http") }?.let(::add)
            }
            if (isEmpty()) add("https://ws.stream.qqmusic.qq.com/")
        }
        for (i in 0 until infos.length()) {
            val info = infos.optJSONObject(i) ?: continue
            val purl = info.optString("purl", "").trim()
            val ekey = info.optString("ekey", "").trim()
            if (purl.isBlank() || ekey.isNotEmpty()) continue
            val lowPurl = purl.lowercase(Locale.ROOT)
            if (lowPurl.contains(".mflac") || lowPurl.contains(".mgg") || lowPurl.contains(".qmc")) continue
            val purlSeg = purl.substringAfterLast('/').substringBefore('?')
            val fname = purlSeg.ifBlank { info.optString("filename", "") }.uppercase(Locale.ROOT)
            val reportedQ = when {
                fname.contains("AI00") -> "master"
                fname.contains("RS01") -> "flac24bit"
                fname.contains("F000") || lowPurl.contains(".flac") -> "flac"
                fname.contains("M800") -> "320k"
                else -> "128k"
            }
            for (sip in sipList.take(2)) {
                val u = "$sip$purl"
                val pr = probeAudioUrl(u, song.durationMs, excludeUrls)
                if (pr.ok) {
                    val actualQ = com.lxlia.player.model.QualityCatalog.inferActualQualityFromStream(
                        "tx", reportedQ, u, pr.contentType, pr.totalBytes, song.durationMs,
                    )
                    return u to actualQ
                }
            }
        }
        return null
    }

    private fun resolveKugouUrl(cookie: String, song: Song, quality: String, isVip: Boolean, isSvip: Boolean, excludeUrls: List<String>): Pair<String, String>? {
        val baseHash = song.hash.orEmpty().ifBlank { song.id }.trim()
        if (baseHash.isEmpty()) return null
        val map = parseCookies(cookie)
        val uid = kugouUserIdFromCookies(map)
        val token = kugouTokenFromCookies(map)
        val mid = kugouMidFromCookies(map, uid)
        val dfid = ensureKugouDfid(map, mid, cookie)
        val albumAudioId = song.mixSongId.trim().takeIf { it.matches(Regex("^\\d+$")) } ?: "0"
        val qLow = when (quality.trim().lowercase(Locale.ROOT)) {
            "hires", "jymaster", "master", "ultrahd" -> "flac24bit"
            "lossless", "spatial" -> "flac"
            "exhigh", "hq" -> "320k"
            "standard" -> "128k"
            else -> quality.trim().lowercase(Locale.ROOT)
        }
        var h320 = song.hashes["320k"].orEmpty().trim()
        var hFlac = song.hashes["flac"].orEmpty().trim()
        var hRes = song.hashes["flac24bit"].orEmpty().trim()
        if (isVip && qLow != "128k" && (h320.isEmpty() || hFlac.isEmpty() || hRes.isEmpty())) {
            runCatching {
                val infoKey = md5Hex("${baseHash}kgcloud")
                val infoReq = Request.Builder()
                    .url("https://m.kugou.com/app/i/getSongInfo.php?cmd=playInfo&hash=$baseHash&key=$infoKey&album_id=${song.albumId.ifBlank { "0" }}")
                    .header("User-Agent", CHROME_UA)
                    .header("Referer", "https://m.kugou.com/")
                    .header("Cookie", cookie)
                    .build()
                Http.client.newCall(infoReq).execute().use { resp ->
                    val extra = JSONObject(resp.body?.string().orEmpty()).optJSONObject("extra")
                    if (extra != null) {
                        if (h320.isEmpty()) h320 = extra.optString("320hash", "").trim()
                        if (hFlac.isEmpty()) hFlac = extra.optString("sqhash", "").trim()
                        if (hRes.isEmpty()) hRes = extra.optString("highhash", "").trim()
                    }
                }
            }
        }
        data class KgTier(val key: String, val qParam: String, val hash: String, val vipOnly: Boolean, val svipOnly: Boolean)
        val allTiers = listOf(
            KgTier("flac24bit", "hires", hRes, true, true),
            KgTier("flac", "flac", hFlac, true, false),
            KgTier("320k", "320", h320, true, false),
            KgTier("128k", "128", song.hashes["128k"].orEmpty().ifBlank { baseHash }, false, false),
        )
        val startIdx = allTiers.indexOfFirst { it.key == qLow }.takeIf { it >= 0 } ?: 3
        val chain = allTiers.drop(startIdx).filter { (!it.svipOnly || isSvip) && (!it.vipOnly || isVip) && it.hash.isNotBlank() }

        if (uid.isNotEmpty() && token.isNotEmpty()) {
            for (tier in chain) {
                val fileHash = tier.hash.lowercase(Locale.ROOT)
                val nowMs = System.currentTimeMillis()
                val h5Key = md5Hex("${fileHash}${KUGOU_SIGN_KEY_SALT}1014$mid$uid")
                val h5Params = sortedMapOf(
                    "album_audio_id" to albumAudioId,
                    "album_id" to (song.albumId.ifBlank { "0" }),
                    "appid" to "1014",
                    "area_code" to "1",
                    "behavior" to "play",
                    "cdnBackup" to "1",
                    "clienttime" to nowMs.toString(),
                    "clientver" to "20000",
                    "cmd" to "26",
                    "dfid" to dfid,
                    "hash" to fileHash,
                    "IsFreePart" to (if (isVip) "0" else "1"),
                    "key" to h5Key,
                    "mid" to mid,
                    "module" to "",
                    "pid" to "2",
                    "pidversion" to "3001",
                    "quality" to tier.qParam,
                    "srcappid" to "2919",
                    "ssa_flag" to "is_fromtrack",
                    "token" to token,
                    "userid" to uid,
                    "uuid" to nowMs.toString(),
                    "version" to "11430",
                )
                val sig = md5Hex(KUGOU_H5_SALT + h5Params.entries.joinToString("") { "${it.key}=${it.value}" } + KUGOU_H5_SALT)
                val qs = h5Params.entries.joinToString("&") { "${it.key}=${URLEncoder.encode(it.value, "UTF-8")}" } + "&signature=$sig"
                var kgRestricted = false
                val h5Res = runCatching {
                    val req = Request.Builder()
                        .url("https://gateway.kugou.com/v5/url?$qs")
                        .header("User-Agent", CHROME_UA)
                        .header("x-router", "trackercdn.kugou.com")
                        .header("Referer", "https://www.kugou.com/")
                        .header("Cookie", cookie)
                        .build()
                    Http.client.newCall(req).execute().use { resp ->
                        val json = JSONObject(resp.body?.string().orEmpty())
                        val dataObj = json.optJSONObject("data")
                        val isTrial = json.optInt("is_free_part", 0) == 1 || (dataObj?.optInt("is_free_part", 0) == 1)
                        val priv = json.optInt("privilege", dataObj?.optInt("privilege", 0) ?: 0)
                        val failProc = json.optInt("fail_process", dataObj?.optInt("fail_process", 0) ?: 0)
                        if (isTrial || (!isVip && (priv >= 8 || failProc == 4))) {
                            kgRestricted = true
                            return@use null
                        }
                        val u = (json.optJSONArray("url") ?: json.optJSONArray("backupUrl"))?.optString(0, "")?.takeIf { it.startsWith("http") }
                            ?: json.optString("url", "").takeIf { it.startsWith("http") }
                        if (u == null) return@use null
                        val ext = json.optString("extName", "").lowercase(Locale.ROOT)
                        val br = json.optInt("bitRate", 0)
                        val kbps = if (br >= 10_000) br / 1000 else br
                        val reportedQ = when {
                            ext == "flac" || u.contains(".flac", true) -> if (tier.key == "flac24bit" || kbps >= 1400) "flac24bit" else "flac"
                            kbps >= 256 -> "320k"
                            else -> "128k"
                        }
                        u to reportedQ
                    }
                }.getOrNull()
                if (kgRestricted) {
                    if (!isVip || tier.key == "128k") return null
                    continue
                }
                if (h5Res != null) {
                    val pr = probeAudioUrl(h5Res.first, song.durationMs, excludeUrls)
                    if (pr.ok) {
                        val actualQ = com.lxlia.player.model.QualityCatalog.inferActualQualityFromStream(
                            "kg", h5Res.second, h5Res.first, pr.contentType, pr.totalBytes, song.durationMs,
                        )
                        return h5Res.first to actualQ
                    }
                }

                val nowSec = System.currentTimeMillis() / 1000L
                val andKey = md5Hex("${fileHash}${KUGOU_SIGN_KEY_SALT}1005$mid$uid")
                val andParams = sortedMapOf(
                    "album_audio_id" to albumAudioId,
                    "album_id" to (song.albumId.ifBlank { "0" }),
                    "appid" to "1005",
                    "area_code" to "1",
                    "behavior" to "play",
                    "cdnBackup" to "1",
                    "clienttime" to nowSec.toString(),
                    "clientver" to "20489",
                    "cmd" to "26",
                    "dfid" to dfid,
                    "hash" to fileHash,
                    "IsFreePart" to (if (isVip) "0" else "1"),
                    "key" to andKey,
                    "mid" to mid,
                    "module" to "",
                    "pid" to "2",
                    "pidversion" to "3001",
                    "quality" to tier.qParam,
                    "ssa_flag" to "is_fromtrack",
                    "token" to token,
                    "userid" to uid,
                    "uuid" to "-",
                    "version" to "11430",
                )
                val andSig = md5Hex(KUGOU_ANDROID_SALT + andParams.entries.joinToString("") { "${it.key}=${it.value}" } + KUGOU_ANDROID_SALT)
                val andQs = andParams.entries.joinToString("&") { "${it.key}=${URLEncoder.encode(it.value, "UTF-8")}" } + "&signature=$andSig"
                val andRes = runCatching {
                    val req = Request.Builder()
                        .url("https://gateway.kugou.com/v5/url?$andQs")
                        .header("User-Agent", KUGOU_GATEWAY_UA)
                        .header("dfid", dfid)
                        .header("mid", mid)
                        .header("clienttime", nowSec.toString())
                        .header("x-router", "trackercdn.kugou.com")
                        .header("Referer", "https://www.kugou.com/")
                        .header("Cookie", cookie)
                        .build()
                    Http.client.newCall(req).execute().use { resp ->
                        val json = JSONObject(resp.body?.string().orEmpty())
                        val dataObj = json.optJSONObject("data")
                        val isTrial = json.optInt("is_free_part", 0) == 1 || (dataObj?.optInt("is_free_part", 0) == 1)
                        val priv = json.optInt("privilege", dataObj?.optInt("privilege", 0) ?: 0)
                        val failProc = json.optInt("fail_process", dataObj?.optInt("fail_process", 0) ?: 0)
                        if (isTrial || (!isVip && (priv >= 8 || failProc == 4))) return@use null
                        val u = (json.optJSONArray("url") ?: json.optJSONArray("backupUrl"))?.optString(0, "")?.takeIf { it.startsWith("http") }
                            ?: json.optString("url", "").takeIf { it.startsWith("http") }
                        if (u == null) return@use null
                        val ext = json.optString("extName", "").lowercase(Locale.ROOT)
                        val br = json.optInt("bitRate", 0)
                        val kbps = if (br >= 10_000) br / 1000 else br
                        val reportedQ = when {
                            ext == "flac" || u.contains(".flac", true) -> if (tier.key == "flac24bit" || kbps >= 1400) "flac24bit" else "flac"
                            kbps >= 256 -> "320k"
                            else -> "128k"
                        }
                        u to reportedQ
                    }
                }.getOrNull()
                if (andRes != null) {
                    val pr = probeAudioUrl(andRes.first, song.durationMs, excludeUrls)
                    if (pr.ok) {
                        val actualQ = com.lxlia.player.model.QualityCatalog.inferActualQualityFromStream(
                            "kg", andRes.second, andRes.first, pr.contentType, pr.totalBytes, song.durationMs,
                        )
                        return andRes.first to actualQ
                    }
                }
            }
            val webParams = sortedMapOf(
                "album_id" to (song.albumId.ifBlank { "0" }),
                "appid" to "1014",
                "clienttime" to System.currentTimeMillis().toString(),
                "clientver" to "20000",
                "dfid" to dfid,
                "hash" to baseHash,
                "mid" to mid,
                "platid" to "4",
                "srcappid" to "2919",
                "token" to token,
                "userid" to uid,
                "uuid" to mid,
            )
            if (albumAudioId != "0") webParams["album_audio_id"] = albumAudioId
            val wSig = md5Hex(KUGOU_H5_SALT + webParams.entries.joinToString("") { "${it.key}=${it.value}" } + KUGOU_H5_SALT)
            val wQs = webParams.entries.joinToString("&") { "${it.key}=${URLEncoder.encode(it.value, "UTF-8")}" } + "&signature=$wSig"
            val wRes = runCatching {
                val req = Request.Builder()
                    .url("https://wwwapi.kugou.com/play/songinfo?$wQs")
                    .header("User-Agent", CHROME_UA)
                    .header("Referer", "https://www.kugou.com/")
                    .header("Cookie", cookie)
                    .build()
                Http.client.newCall(req).execute().use { resp ->
                    val json = JSONObject(resp.body?.string().orEmpty())
                    val data = json.optJSONObject("data")
                    val isTrial = json.optInt("is_free_part", 0) == 1 || (data?.optInt("is_free_part", 0) == 1)
                    if (isTrial) return@use null
                    val u = data?.optString("play_url", "")?.takeIf { it.startsWith("http") }
                        ?: data?.optString("play_backup_url", "")?.takeIf { it.startsWith("http") }
                        ?: return@use null
                    val br = data.optInt("bitrate", 0)
                    val kbps = if (br >= 10_000) br / 1000 else br
                    val rep = when {
                        u.contains(".flac", true) || kbps >= 900 -> "flac"
                        kbps >= 256 -> "320k"
                        else -> "128k"
                    }
                    u to rep
                }
            }.getOrNull()
            if (wRes != null) {
                val pr = probeAudioUrl(wRes.first, song.durationMs, excludeUrls)
                if (pr.ok) {
                    val actualQ = com.lxlia.player.model.QualityCatalog.inferActualQualityFromStream(
                        "kg", wRes.second, wRes.first, pr.contentType, pr.totalBytes, song.durationMs,
                    )
                    return wRes.first to actualQ
                }
            }
        }
        val mobKey = md5Hex("${baseHash}kgcloud")
        val mobUrl = runCatching {
            val req = Request.Builder()
                .url("https://m.kugou.com/app/i/getSongInfo.php?cmd=playInfo&hash=$baseHash&key=$mobKey&album_id=${song.albumId.ifBlank { "0" }}&pid=1&forceDown=0&vip=${if (isVip) "1" else "65530"}&userid=$uid&token=${URLEncoder.encode(token, "UTF-8")}")
                .header("User-Agent", CHROME_UA)
                .header("Referer", "https://m.kugou.com/")
                .header("Cookie", cookie)
                .build()
            Http.client.newCall(req).execute().use { resp ->
                val json = JSONObject(resp.body?.string().orEmpty())
                if (json.optInt("is_free_part", 0) == 1) return@use null
                json.optString("url", "").takeIf { it.startsWith("http") }
            }
        }.getOrNull()
        if (mobUrl != null) {
            val pr = probeAudioUrl(mobUrl, song.durationMs, excludeUrls)
            if (pr.ok) {
                val actualQ = com.lxlia.player.model.QualityCatalog.inferActualQualityFromStream(
                    "kg", "128k", mobUrl, pr.contentType, pr.totalBytes, song.durationMs,
                )
                return mobUrl to actualQ
            }
        }
        return null
    }

    private fun resolveKuwoUrl(cookie: String, song: Song, quality: String, isVip: Boolean, isSvip: Boolean, excludeUrls: List<String>): Pair<String, String>? {
        val rid = song.songId.ifBlank { song.id }.replace("MUSIC_", "").trim()
        if (rid.isEmpty()) return null
        val qLow = quality.trim().lowercase(Locale.ROOT)
        val brs = when {
            qLow == "flac24bit" || qLow == "hires" || qLow == "jymaster" || qLow == "master" -> when {
                isSvip -> listOf("4000kflac" to "flac24bit", "2000kflac" to "flac", "320kmp3" to "320k", "128kmp3" to "128k")
                isVip -> listOf("2000kflac" to "flac", "320kmp3" to "320k", "128kmp3" to "128k")
                else -> listOf("128kmp3" to "128k")
            }
            qLow.contains("flac") || qLow == "lossless" || qLow == "spatial" -> if (isVip) listOf("2000kflac" to "flac", "320kmp3" to "320k", "128kmp3" to "128k") else listOf("128kmp3" to "128k")
            (qLow == "320k" || qLow == "exhigh" || qLow == "hq") && isVip -> listOf("320kmp3" to "320k", "128kmp3" to "128k")
            else -> listOf("128kmp3" to "128k")
        }
        var effectiveCookie = cookie
        val map = parseCookies(effectiveCookie).toMutableMap()
        var hmKey = map.keys.firstOrNull { it.startsWith("Hm_Iuvt_") }.orEmpty()
        if (hmKey.isEmpty()) {
            if (kwHmKey.isNotEmpty() && kwHmVal.isNotEmpty()) {
                hmKey = kwHmKey
                map[hmKey] = kwHmVal
                effectiveCookie = "$effectiveCookie; $hmKey=$kwHmVal"
            } else {
                runCatching {
                    val req = Request.Builder()
                        .url("https://www.kuwo.cn/")
                        .header("User-Agent", CHROME_UA)
                        .header("Referer", "https://www.kuwo.cn/")
                        .build()
                    Http.client.newCall(req).execute().use { resp ->
                        val scList = resp.headers("Set-Cookie")
                        for (line in scList) {
                            val match = Regex("(Hm_Iuvt_[A-Za-z0-9_]+)=([^;]+)").find(line) ?: continue
                            hmKey = match.groupValues[1]
                            val hmVal = match.groupValues[2]
                            kwHmKey = hmKey
                            kwHmVal = hmVal
                            map[hmKey] = hmVal
                            effectiveCookie = "$effectiveCookie; $hmKey=$hmVal"
                            break
                        }
                    }
                }
            }
        }
        val csrf = map["kw_token"].orEmpty()
        var kwRestricted = false
        for ((br, qTag) in brs) {
            val url = runCatching {
                val secret = if (hmKey.isNotEmpty()) computeKuwoSecret(map[hmKey].orEmpty(), hmKey) else ""
                val builder = Request.Builder()
                    .url("https://www.kuwo.cn/api/v1/www/music/playUrl?mid=$rid&type=music&httpsStatus=1&br=$br")
                    .header("User-Agent", CHROME_UA)
                    .header("Referer", "https://www.kuwo.cn/")
                    .header("Origin", "https://www.kuwo.cn")
                    .header("Cookie", effectiveCookie)
                if (secret.isNotEmpty()) builder.header("Secret", secret)
                if (csrf.isNotEmpty()) builder.header("csrf", csrf)
                Http.client.newCall(builder.build()).execute().use { resp ->
                    val obj = JSONObject(resp.body?.string().orEmpty())
                    val u = obj.optJSONObject("data")?.optString("url", "").orEmpty()
                    if (!u.startsWith("http")) {
                        val msg = obj.optString("msg", "").ifBlank { obj.optString("message", "") }
                        if ((!isVip || br == "128kmp3") && Regex("收费|付费|会员|版权|下架|vip", RegexOption.IGNORE_CASE).containsMatchIn(msg)) {
                            kwRestricted = true
                        }
                    }
                    u
                }
            }.getOrDefault("")
            if (kwRestricted) return null
            if (url.startsWith("http")) {
                val pr = probeAudioUrl(url, song.durationMs, excludeUrls)
                if (pr.ok) {
                    val actualQ = com.lxlia.player.model.QualityCatalog.inferActualQualityFromStream(
                        "kw", qTag, url, pr.contentType, pr.totalBytes, song.durationMs,
                    )
                    return url to actualQ
                }
            }
        }
        val mobiUrl = runCatching {
            val req = Request.Builder()
                .url("https://mobi.kuwo.cn/mobi.s?f=web&source=kwplayer_ar_5.1.0.0_B_jiakong_vh.apk&from=pc&type=convert_url_with_sign&br=128kmp3&rid=$rid")
                .header("User-Agent", CHROME_UA)
                .header("Referer", "https://www.kuwo.cn/")
                .header("Cookie", effectiveCookie)
                .build()
            Http.client.newCall(req).execute().use { resp ->
                val data = JSONObject(resp.body?.string().orEmpty()).optJSONObject("data") ?: return@use ""
                val u = data.optString("url", "")
                val retRid = data.optString("rid", "")
                val isErrClip = data.optInt("type", 0) == 1 || data.optInt("bitrate", 0) <= 1 ||
                    (retRid.isNotEmpty() && retRid != rid) || u.contains("kw-er", ignoreCase = true)
                if (isErrClip) "" else u
            }
        }.getOrDefault("")
        if (mobiUrl.startsWith("http")) {
            val pr = probeAudioUrl(mobiUrl, song.durationMs, excludeUrls)
            if (pr.ok) {
                return mobiUrl to com.lxlia.player.model.QualityCatalog.inferActualQualityFromStream(
                    "kw", "128k", mobiUrl, pr.contentType, pr.totalBytes, song.durationMs,
                )
            }
        }
        return null
    }

    fun createResolver(host: LxHost, qualityPrefs: Map<String, String>? = null): AccountPlaybackResolver = object : AccountPlaybackResolver {
        private fun qFor(platform: String, fallback: String): String =
            qualityPrefs?.get(platform)?.takeIf { it.isNotBlank() } ?: fallback
        override fun isLoggedIn(platform: String): Boolean {
            if (platform == "hw") return HuaweiMusicService.isLoggedIn()
            val r = records[platform]
            return r != null && r.loggedIn && r.playbackReady && cookies[platform].orEmpty().isNotBlank()
        }

        override fun isVip(platform: String): Boolean {
            if (platform == "hw") return HuaweiMusicService.isVipEntitled()
            return isEntitledVip(records[platform])
        }

        override fun vipPlatforms(): List<String> {
            val out = ArrayList<String>()
            if (HuaweiMusicService.isVipEntitled()) out.add("hw")
            out.addAll(status().vipPlatforms)
            return out
        }

        override fun needsRefresh(platform: String): Boolean = platform == "hw" && HuaweiMusicService.needsSessionRefresh()

        override suspend fun resolveNative(
            platform: String,
            song: Song,
            quality: String,
            excludeUrls: List<String>,
            forceResolve: Boolean,
        ): ResolvedPlaybackHit? {
            if (platform == "hw") return HuaweiMusicService.resolvePlaybackUrl(song, quality, excludeUrls)
            return PlatformAccountsService.resolveNative(platform, song, quality, excludeUrls, forceResolve)
        }

        override suspend fun resolveCrossPlatform(
            platforms: List<String>,
            song: Song,
            quality: String,
            excludeUrls: List<String>,
            forceResolve: Boolean,
        ): ResolvedPlaybackHit? = coroutineScope {
            if (platforms.isEmpty()) return@coroutineScope null
            val tasks = ArrayList<kotlinx.coroutines.Deferred<ResolvedPlaybackHit?>>()
            if ("hw" in platforms && HuaweiMusicService.isLoggedIn()) {
                tasks.add(async { HuaweiMusicService.resolvePlaybackUrl(song, qFor("hw", quality), excludeUrls) })
            }
            val otherPlatforms = platforms.filter { it != "hw" }
            if (otherPlatforms.isNotEmpty()) {
                val payload = JSONObject()
                    .put("song", song.toJson())
                    .put("sources", JSONArray(otherPlatforms))
                val raw = runCatching { host.catalogue("platform-candidates", payload.toString()) }.getOrNull()
                val arr = raw?.let { runCatching { JSONArray(it) }.getOrNull() }
                val cands = if (arr != null) {
                    (0 until arr.length()).mapNotNull { runCatching { Song.fromJson(arr.getJSONObject(it)) }.getOrNull() }
                        .filter { cand ->
                            song.durationMs <= 0L || (cand.durationMs > 0L && abs(cand.durationMs - song.durationMs) <= 5500L)
                        }
                        .sortedBy { if (song.durationMs > 0L) abs(it.durationMs - song.durationMs) else 0L }
                        .take(4)
                } else emptyList()
                for (cand in cands) {
                    tasks.add(
                        async {
                            val hit = PlatformAccountsService.resolveNative(cand.source, cand, qFor(cand.source, quality), excludeUrls, forceResolve)
                            hit?.copy(switched = true, matchedSong = cand)
                        },
                    )
                }
            }
            for (t in tasks) {
                val hit = runCatching { t.await() }.getOrNull()
                if (PlaybackRacer.isValidHit(hit)) {
                    tasks.forEach { it.cancel() }
                    return@coroutineScope hit
                }
            }
            null
        }
    }

    suspend fun reportPlayback(
        song: Song,
        playedMs: Long,
        totalMs: Long,
        completed: Boolean = false,
    ): Boolean = withContext(Dispatchers.IO) {
        if (!settings.scrobbleEnabled) return@withContext false
        val rawSrc = song.source.trim().lowercase(Locale.ROOT)
        val platform = when (rawSrc) {
            "netease", "wy" -> "wy"
            "qq", "tx" -> "tx"
            else -> rawSrc
        }
        val rec = records[platform]
        val ck = cookies[platform].orEmpty()
        if (rec?.loggedIn != true || ck.isBlank()) return@withContext false
        val playedSec = (if (totalMs > 0L) minOf(playedMs, totalMs) else playedMs) / 1000L
        val totalSec = maxOf(playedSec, totalMs / 1000L)
        if (playedMs < (if (completed) 15_000L else 30_000L)) return@withContext false
        runCatching {
            when (platform) {
                "wy" -> {
                    val songId = song.id.trim()
                    if (!songId.matches(Regex("^\\d+$"))) return@runCatching false
                    val actionObj = JSONObject()
                        .put("action", "play")
                        .put(
                            "json",
                            JSONObject()
                                .put("download", 0)
                                .put("end", if (completed) "playend" else "ui")
                                .put("id", songId.toLong())
                                .put("sourceId", "")
                                .put("time", playedSec)
                                .put("type", "song")
                                .put("wifi", 0)
                                .put("source", "list")
                                .put("mainsite", 1)
                                .put("content", ""),
                        )
                    val logs = JSONArray().put(actionObj)
                    val (res, _) = neteaseEapiPost("/api/feedback/weblog", JSONObject().put("logs", logs.toString()), ck)
                    res.optInt("code", -1) == 200
                }
                "tx" -> {
                    val map = parseCookies(ck)
                    val uin = qqUinFromCookies(map)
                    val numericId = song.id.trim().takeIf { it.matches(Regex("^\\d+$")) }
                        ?: song.songId?.trim()?.takeIf { it.matches(Regex("^\\d+$")) }
                        ?: ""
                    if (uin.isBlank() || numericId.isBlank()) return@runCatching false
                    val nowSec = System.currentTimeMillis() / 1000L
                    val q = listOf(
                        "id" to numericId,
                        "type" to "3",
                        "uin" to uin,
                        "playtime" to playedSec.toString(),
                        "songtime" to totalSec.toString(),
                        "starttime" to maxOf(1L, nowSec - playedSec).toString(),
                        "endtime" to nowSec.toString(),
                        "g_tk" to qqGtk(qqMusicKeyFromCookies(map)).toString(),
                        "format" to "json",
                        "inCharset" to "utf8",
                        "outCharset" to "utf-8",
                    ).joinToString("&") { (k, v) -> "$k=${URLEncoder.encode(v, "UTF-8")}" }
                    val req = Request.Builder()
                        .url("https://stat6.y.qq.com/pc/fcgi-bin/cgi_music_webreport.fcg?$q")
                        .header("User-Agent", CHROME_UA)
                        .header("Referer", "https://y.qq.com/")
                        .header("Cookie", ck)
                        .get()
                        .build()
                    Http.client.newCall(req).execute().use { it.isSuccessful }
                }
                else -> false
            }
        }.getOrDefault(false)
    }

    // ---------- Persistence ----------
    private fun loadFromDisk() {
        val file = storeFile ?: return
        if (!file.isFile) return
        runCatching {
            val root = JSONObject(file.readText(Charsets.UTF_8))
            root.optJSONObject("settings")?.let { s ->
                settings = PlatformAccountsSettings(
                    accountVipPriority = s.optBoolean("accountVipPriority", true),
                    mergeFavorites = s.optBoolean("mergeFavorites", false),
                    mergeRecent = s.optBoolean("mergeRecent", false),
                    scrobbleEnabled = s.optBoolean("scrobbleEnabled", true),
                    mergeDuplicateSongs = s.optBoolean("mergeDuplicateSongs", true),
                    preferredPlayPlatform = PlaybackRacer.normalizeAccountPlatform(s.optString("preferredPlayPlatform", "")),
                )
            }
            root.optJSONObject("accounts")?.let { accs ->
                for (p in PLATFORMS) {
                    val o = accs.optJSONObject(p) ?: continue
                    val ck = o.optString("cookie", "")
                    if (ck.isNotBlank()) cookies[p] = ck
                    records[p] = PlatformAccountRecord(
                        provider = p,
                        name = LABELS[p] ?: p,
                        loggedIn = o.optBoolean("loggedIn", false),
                        hasCookie = ck.isNotBlank(),
                        userId = o.optString("userId", ""),
                        nickname = o.optString("nickname", ""),
                        avatar = o.optString("avatar", ""),
                        vipLevel = o.optString("vipLevel", "none"),
                        isVip = o.optBoolean("isVip", false),
                        isSvip = o.optBoolean("isSvip", false),
                        vipType = o.optInt("vipType", 0),
                        membershipKnown = o.optBoolean("membershipKnown", false),
                        membershipVerified = o.optBoolean("membershipVerified", false),
                        vipLabel = o.optString("vipLabel", "未登录"),
                        expiresAt = o.optLong("expiresAt", 0L),
                        playbackReady = o.optBoolean("playbackReady", false),
                        syncedLists = o.optInt("syncedLists", 0),
                        syncedTracks = o.optInt("syncedTracks", 0),
                        lastSyncAt = o.optLong("lastSyncAt", 0L),
                        lastCheckedAt = o.optLong("lastCheckedAt", 0L),
                        syncOptions = PlatformSyncOptions.fromJson(o.optJSONObject("syncOptions")),
                    )
                }
            }
            root.optJSONObject("cachedFavorites")?.let { favs ->
                for (p in PLATFORMS) {
                    val arr = favs.optJSONArray(p) ?: continue
                    cachedFavorites[p] = (0 until arr.length()).mapNotNull { runCatching { Song.fromJson(arr.getJSONObject(it)) }.getOrNull() }
                }
            }
            root.optJSONObject("cachedRecent")?.let { recs ->
                for (p in PLATFORMS) {
                    val arr = recs.optJSONArray(p) ?: continue
                    cachedRecent[p] = (0 until arr.length()).mapNotNull { runCatching { Song.fromJson(arr.getJSONObject(it)) }.getOrNull() }
                }
            }
        }
    }

    private fun saveToDisk() {
        val file = storeFile ?: return
        runCatching {
            val root = JSONObject().put("version", 2)
            root.put(
                "settings",
                JSONObject()
                    .put("accountVipPriority", settings.accountVipPriority)
                    .put("mergeFavorites", settings.mergeFavorites)
                    .put("mergeRecent", settings.mergeRecent)
                    .put("scrobbleEnabled", settings.scrobbleEnabled)
                    .put("mergeDuplicateSongs", settings.mergeDuplicateSongs)
                    .put("preferredPlayPlatform", settings.preferredPlayPlatform),
            )
            val accs = JSONObject()
            for (p in PLATFORMS) {
                val r = records[p] ?: PlatformAccountRecord(p, LABELS[p] ?: p)
                accs.put(
                    p,
                    JSONObject()
                        .put("cookie", cookies[p].orEmpty())
                        .put("loggedIn", r.loggedIn)
                        .put("userId", r.userId)
                        .put("nickname", r.nickname)
                        .put("avatar", r.avatar)
                        .put("vipLevel", r.vipLevel)
                        .put("isVip", r.isVip)
                        .put("isSvip", r.isSvip)
                        .put("vipType", r.vipType)
                        .put("membershipKnown", r.membershipKnown)
                        .put("membershipVerified", r.membershipVerified)
                        .put("vipLabel", r.vipLabel)
                        .put("expiresAt", r.expiresAt)
                        .put("playbackReady", r.playbackReady)
                        .put("syncedLists", r.syncedLists)
                        .put("syncedTracks", r.syncedTracks)
                        .put("lastSyncAt", r.lastSyncAt)
                        .put("lastCheckedAt", r.lastCheckedAt)
                        .put("syncOptions", r.syncOptions.toJson()),
                )
            }
            root.put("accounts", accs)
            val favs = JSONObject()
            for (p in PLATFORMS) {
                favs.put(p, JSONArray().apply { cachedFavorites[p].orEmpty().forEach { put(it.toJson()) } })
            }
            root.put("cachedFavorites", favs)
            val recs = JSONObject()
            for (p in PLATFORMS) {
                recs.put(p, JSONArray().apply { cachedRecent[p].orEmpty().forEach { put(it.toJson()) } })
            }
            root.put("cachedRecent", recs)
            val tmp = File(file.parentFile, "$STORE_NAME.tmp")
            tmp.writeText(root.toString(), Charsets.UTF_8)
            tmp.renameTo(file)
        }
    }
}
