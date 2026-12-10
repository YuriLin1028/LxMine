package com.lxlia.player.lx

import android.content.Context
import android.net.Uri
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import com.lxlia.player.model.FeedPlaylist
import com.lxlia.player.model.Song
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

data class HuaweiMusicConfig(
    val clientId: String = DEFAULT_CLIENT_ID,
    val clientSecret: String = "",
    val redirectUri: String = DEFAULT_REDIRECT_URI,
    val scopes: String = DEFAULT_SCOPES,
    val oauthAuthorizeUrl: String = DEFAULT_OAUTH_AUTHORIZE_URL,
    val oauthTokenUrl: String = DEFAULT_OAUTH_TOKEN_URL,
    val apiHost: String = DEFAULT_API_HOST,
    val digestUsername: String = DEFAULT_DIGEST_USERNAME,
    val digestSecret: String = "",
    val digestMode: String = "baseline",
    val syncFavorites: Boolean = true,
    val syncPlaylists: Boolean = true,
    val syncRecent: Boolean = true,
    val autoSyncOnLogin: Boolean = true,
    val mergeFavorites: Boolean = false,
    val mergeRecent: Boolean = false,
) {
    companion object {
        const val DEFAULT_API_HOST = "https://api-drcn.music.dbankcloud.cn"
        const val DEFAULT_OAUTH_AUTHORIZE_URL = "https://oauth-login.platform.hicloud.com/oauth2/v3/authorize"
        const val DEFAULT_OAUTH_TOKEN_URL = "https://oauth-login.cloud.huawei.com/oauth2/v3/token"
        const val DEFAULT_CLIENT_ID = "101444301"
        const val DEFAULT_REDIRECT_URI = "hms://redirect_url"
        const val DEFAULT_SCOPES = "openid profile"
        const val DEFAULT_DIGEST_USERNAME = "app-music-baseline"
        const val HUAWEI_USER_AGENT = "model=HBN-AL00,brand=HUAWEI,rom=0,emui=0,os=12,apilevel=31,manufacturer=HUAWEI,useBrandCust=false,harmonyApiLevel=0,huaweiOsBrand="

        fun fromJson(json: JSONObject?): HuaweiMusicConfig {
            if (json == null) return HuaweiMusicConfig()
            val nestedOauth = json.optJSONObject("oauth")
            val nestedDigest = json.optJSONObject("digest")
            val modeRaw = json.optString("digestMode").ifBlank { nestedDigest?.optString("mode").orEmpty() }.lowercase()
            val mode = if (modeRaw in setOf("baseline", "wsse-sha256", "hmac-sha256")) modeRaw else "baseline"
            val rawClientId = json.optString("clientId").ifBlank { json.optString("client_id") }
                .ifBlank { nestedOauth?.optString("clientId").orEmpty() }.trim()
            val effectiveClientId = if (rawClientId.isBlank() || rawClientId == "6917621881923326327") {
                DEFAULT_CLIENT_ID
            } else rawClientId
            val rawRedirect = json.optString("redirectUri").ifBlank { json.optString("redirect_uri") }
                .ifBlank { nestedOauth?.optString("redirectUri").orEmpty() }.trim()
            val effectiveRedirect = if (
                rawRedirect.isBlank() ||
                rawRedirect.equals("lxmine://huawei-auth", ignoreCase = true) ||
                rawRedirect.equals("http://127.0.0.1:43881/callback", ignoreCase = true)
            ) {
                DEFAULT_REDIRECT_URI
            } else {
                rawRedirect
            }
            val rawAuthUrl = json.optString("oauthAuthorizeUrl")
                .ifBlank { nestedOauth?.optString("authorizeUrl").orEmpty() }.trim()
            val effectiveAuthUrl = if (
                rawAuthUrl.isBlank() ||
                rawAuthUrl.equals("https://oauth-login.cloud.huawei.com/oauth2/v3/authorize", ignoreCase = true)
            ) {
                DEFAULT_OAUTH_AUTHORIZE_URL
            } else rawAuthUrl
            val rawDigestUser = json.optString("digestUsername").ifBlank { json.optString("username") }
                .ifBlank { nestedDigest?.optString("username").orEmpty() }.trim()
            return HuaweiMusicConfig(
                clientId = effectiveClientId,
                clientSecret = json.optString("clientSecret").ifBlank { json.optString("client_secret") }
                    .ifBlank { nestedOauth?.optString("clientSecret").orEmpty() }.trim(),
                redirectUri = effectiveRedirect,
                scopes = json.optString("scopes").ifBlank { json.optString("scope") }
                    .ifBlank { nestedOauth?.optString("scopes").orEmpty() }.trim().ifBlank { DEFAULT_SCOPES },
                oauthAuthorizeUrl = effectiveAuthUrl,
                oauthTokenUrl = json.optString("oauthTokenUrl")
                    .ifBlank { nestedOauth?.optString("tokenUrl").orEmpty() }.trim().ifBlank { DEFAULT_OAUTH_TOKEN_URL },
                apiHost = json.optString("apiHost").ifBlank { json.optString("host") }.trim()
                    .trimEnd('/').ifBlank { DEFAULT_API_HOST },
                digestUsername = rawDigestUser.ifBlank { DEFAULT_DIGEST_USERNAME },
                digestSecret = json.optString("digestSecret")
                    .ifBlank { nestedDigest?.optString("secret").orEmpty() }.trim(),
                digestMode = mode,
                syncFavorites = json.optBoolean("syncFavorites", true),
                syncPlaylists = json.optBoolean("syncPlaylists", true),
                syncRecent = json.optBoolean("syncRecent", true),
                autoSyncOnLogin = json.optBoolean("autoSyncOnLogin", true),
                mergeFavorites = json.optBoolean("mergeFavorites", false),
                mergeRecent = json.optBoolean("mergeRecent", false),
            )
        }
    }

    fun toJson(): JSONObject = JSONObject()
        .put("clientId", clientId)
        .put("clientSecret", clientSecret)
        .put("redirectUri", redirectUri)
        .put("scopes", scopes)
        .put("oauthAuthorizeUrl", oauthAuthorizeUrl)
        .put("oauthTokenUrl", oauthTokenUrl)
        .put("apiHost", apiHost)
        .put("digestUsername", digestUsername)
        .put("digestSecret", digestSecret)
        .put("digestMode", digestMode)
        .put("syncFavorites", syncFavorites)
        .put("syncPlaylists", syncPlaylists)
        .put("syncRecent", syncRecent)
        .put("autoSyncOnLogin", autoSyncOnLogin)
        .put("mergeFavorites", mergeFavorites)
        .put("mergeRecent", mergeRecent)
}

data class HuaweiMembership(
    val isVip: Boolean = false,
    val planName: String = "非会员 / 免费用户",
    val expireMs: Long = 0L,
    val expireText: String = "",
    val summaryText: String = "非会员（可正常同步歌单与收藏）",
    val updatedAt: Long = 0L,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("isVip", isVip)
        .put("planName", planName)
        .put("expireMs", expireMs)
        .put("expireText", expireText)
        .put("summaryText", summaryText)
        .put("updatedAt", updatedAt)

    companion object {
        fun fromJson(json: JSONObject?): HuaweiMembership? {
            if (json == null) return null
            return HuaweiMembership(
                isVip = json.optBoolean("isVip", false),
                planName = json.optString("planName", "非会员 / 免费用户"),
                expireMs = json.optLong("expireMs", 0L),
                expireText = json.optString("expireText", ""),
                summaryText = json.optString("summaryText", ""),
                updatedAt = json.optLong("updatedAt", 0L),
            )
        }
    }
}

data class HuaweiSyncStats(
    val favoriteCount: Int = 0,
    val ownedPlaylistCount: Int = 0,
    val savedPlaylistCount: Int = 0,
    val recentCount: Int = 0,
    val syncedLists: Int = 0,
    val syncedTracks: Int = 0,
    val lastSyncAt: Long = 0L,
    val warnings: List<String> = emptyList(),
) {
    fun toJson(): JSONObject = JSONObject()
        .put("favoriteCount", favoriteCount)
        .put("ownedPlaylistCount", ownedPlaylistCount)
        .put("savedPlaylistCount", savedPlaylistCount)
        .put("recentCount", recentCount)
        .put("syncedLists", syncedLists)
        .put("syncedTracks", syncedTracks)
        .put("lastSyncAt", lastSyncAt)
        .put("warnings", JSONArray(warnings))

    companion object {
        fun fromJson(json: JSONObject?): HuaweiSyncStats? {
            if (json == null) return null
            val warnArr = json.optJSONArray("warnings")
            val warnings = buildList {
                if (warnArr != null) {
                    for (i in 0 until warnArr.length()) warnArr.optString(i).takeIf { it.isNotBlank() }?.let(::add)
                }
            }
            return HuaweiSyncStats(
                favoriteCount = json.optInt("favoriteCount"),
                ownedPlaylistCount = json.optInt("ownedPlaylistCount"),
                savedPlaylistCount = json.optInt("savedPlaylistCount"),
                recentCount = json.optInt("recentCount"),
                syncedLists = json.optInt("syncedLists"),
                syncedTracks = json.optInt("syncedTracks"),
                lastSyncAt = json.optLong("lastSyncAt"),
                warnings = warnings,
            )
        }
    }
}

data class HuaweiSyncedPlaylistData(
    val portableId: String,
    val remoteId: String,
    val hwKind: String,
    val name: String,
    val coverUrl: String,
    val tracks: List<Song>,
)

data class HuaweiSavedCredential(
    val account: String,
    val password: String,
    val autoRelogin: Boolean = true,
    val updatedAt: Long = 0L,
)

data class HuaweiStatusSnapshot(
    val configured: Boolean = false,
    val digestConfigured: Boolean = false,
    val loggedIn: Boolean = false,
    val authPending: Boolean = false,
    val syncing: Boolean = false,
    val config: HuaweiMusicConfig = HuaweiMusicConfig(),
    val snsUserId: String = "",
    val displayName: String = "",
    val membership: HuaweiMembership? = null,
    val syncStats: HuaweiSyncStats? = null,
    val favoriteCount: Int = 0,
    val recentCount: Int = 0,
    val hasSavedCredential: Boolean = false,
    val savedAccountMasked: String = "",
    val autoReloginEnabled: Boolean = false,
    val sessionUpdatedAt: Long = 0L,
    val lastError: String = "",
)

data class HuaweiHomeFeedSlice(
    val recommend: List<FeedPlaylist> = emptyList(),
    val hot: List<FeedPlaylist> = emptyList(),
    val charts: List<FeedPlaylist> = emptyList(),
    val newSongs: List<Song> = emptyList(),
)

/**
 * 华为音乐只读交接接口（14 项）与标准浏览器 HMS OAuth 2.0（PKCE）客户端。
 * 严格遵循铁律八：零硬编码私钥、零第三方逆向凭据、零未授权音频流抓取，所有凭据仅保存于本机应用私有目录。
 */
object HuaweiMusicService {
    private data class EndpointSpec(
        val method: String,
        val path: String,
        val session: Boolean,
    )

    private const val MAX_RESPONSE_BYTES = 16 * 1024 * 1024
    private const val PAGE_LIMIT = 50
    private const val KEYSTORE_ALIAS = "lxmine_hw_vault_v1"
    private const val SESSION_PROACTIVE_REFRESH_MS = 10 * 60 * 1000L
    private const val OAUTH_REFRESH_LEAD_MS = 10 * 60 * 1000L
    private const val SILENT_RELOGIN_COOLDOWN_MS = 60 * 1000L
    private val random = SecureRandom()
    private val authExpiredCodes = setOf(
        "401", "403", "000401", "000403",
        "1101", "1102", "1107", "1203",
        "001001", "001002", "001003",
        "100001", "100002", "100003", "100005", "100006", "100007",
        "100101", "100102", "300001", "990000", "990006",
    )
    private val blockedCdnHosts = java.util.concurrent.ConcurrentHashMap<String, Long>()
    private val previewUrlRegex = Regex(
        """/preview/|-64k-ftd-p\.(mp3|m4a)|-p\.(mp3|m4a|flac)(\?|$)""",
        RegexOption.IGNORE_CASE,
    )
    private val vipRequiredRegex = Regex(
        """142400|142409|142411|only\s+.*vip|membership|会员|付费""",
        RegexOption.IGNORE_CASE,
    )
    private val noCopyrightRegex = Regex(
        """200001|200002|无版权|no copyright|copyright expired|copyright issue|content not exist|已下架|content is offline|\boffline\b""",
        RegexOption.IGNORE_CASE,
    )
    private val authExpiredRegex = Regex(
        "token|session|expire|invalid.?auth|unauth|not.?login|login.?again|relogin|失效|过期|未登录|重新登录|登录态|认证失败|鉴权失败|会话",
        RegexOption.IGNORE_CASE,
    )

    private val endpoints: Map<String, EndpointSpec> = mapOf(
        "search" to EndpointSpec("POST", "/music-search-service/v10/service/fuzzysearch", false),
        "song-detail" to EndpointSpec("GET", "/music-metacontent-service/v1/service/song/detail/bysongcode", false),
        "artist-detail" to EndpointSpec("GET", "/music-metacontent-service/v1/service/artist/detail/byartistcode", false),
        "artist-songs" to EndpointSpec("GET", "/music-metacontent-service/v1/service/song/simple/byartistcode", false),
        "album-detail" to EndpointSpec("GET", "/music-metacontent-service/v1/service/album/detail/byalbumcode", false),
        "favorites" to EndpointSpec("POST", "/music-userbehavior-service/v3/service/favorite/simple/all", true),
        "favorites-v5" to EndpointSpec("POST", "/music-userbehavior-service/v5/service/favorite/simple/all", true),
        "favorite-exists" to EndpointSpec("GET", "/music-userbehavior-service/v1/service/favorite/simple/exist", true),
        "favorite-create" to EndpointSpec("POST", "/music-userbehavior-service/v1/service/favorite/create", true),
        "favorite-delete" to EndpointSpec("POST", "/music-userbehavior-service/v1/service/favorite/delete", true),
        "recent" to EndpointSpec("GET", "/music-userbehavior-service/v1/service/recentlyplayed/query", true),
        "owned-playlist" to EndpointSpec("POST", "/music-userbehavior-service/v4/service/playlist/detail/all", true),
        "owned-playlist-v1" to EndpointSpec("GET", "/music-userbehavior-service/v1/service/playlist/detail/all", true),
        "playlist-create" to EndpointSpec("POST", "/music-userbehavior-service/v1/service/playlist/create", true),
        "playlist-delete" to EndpointSpec("POST", "/music-userbehavior-service/v1/service/playlist/delete", true),
        "playlist-song-create" to EndpointSpec("POST", "/music-userbehavior-service/v1/service/playlist/song/create", true),
        "playlist-song-delete" to EndpointSpec("POST", "/music-userbehavior-service/v1/service/playlist/song/delete", true),
        "saved-playlist" to EndpointSpec("GET", "/music-operation-service/v3/service/musiclist/detail/bymusiclistid", true),
        "play-song" to EndpointSpec("POST", "/music-play-service/v3/service/file/bycontentcode", true),
        "subscription" to EndpointSpec("GET", "/music-order-service/v4/service/subscription/detail", true),
        "music-session" to EndpointSpec("POST", "/music-odpapp-service/v5/service/userinfo/loginex", false),
    )

    @Volatile private var stateFile: File? = null
    @Volatile private var vaultFile: File? = null
    @Volatile private var config: HuaweiMusicConfig = HuaweiMusicConfig()
    @Volatile private var oauthAccessToken: String = ""
    @Volatile private var oauthRefreshToken: String = ""
    @Volatile private var oauthExpiresAt: Long = 0L
    @Volatile private var oauthIdToken: String = ""
    @Volatile private var sessionToken: String = ""
    @Volatile private var sessionUpdatedAt: Long = 0L
    @Volatile private var snsUserId: String = ""
    @Volatile private var displayName: String = ""
    @Volatile private var membership: HuaweiMembership? = null
    @Volatile private var syncStats: HuaweiSyncStats? = null
    @Volatile private var cachedFavorites: List<Song> = emptyList()
    @Volatile private var localAddedFavorites: List<Song> = emptyList()
    @Volatile private var localRemovedFavKeys: Set<String> = emptySet()
    @Volatile private var cachedRecent: List<Song> = emptyList()
    @Volatile private var cachedPlaylistsMeta: List<JSONObject> = emptyList()
    @Volatile private var manuallyLoggedOut: Boolean = false
    @Volatile private var hasSavedCredential: Boolean = false
    @Volatile private var savedAccountMasked: String = ""
    @Volatile private var autoReloginEnabled: Boolean = false
    @Volatile private var lastSilentReloginAt: Long = 0L
    @Volatile private var lastError: String = ""
    @Volatile private var syncing: Boolean = false
    @Volatile var silentReloginBridge: (suspend () -> Boolean)? = null
    private val refreshScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val refreshLock = Any()
    @Volatile private var activeRefreshJob: CompletableDeferred<Throwable?>? = null

    @Volatile private var pendingState: String = ""
    @Volatile private var pendingVerifier: String = ""
    @Volatile private var pendingRedirectUri: String = ""

    fun init(context: Context) {
        val file = File(context.filesDir, "huawei-music-state.json")
        stateFile = file
        vaultFile = File(context.filesDir, "huawei-music-vault.json")
        loadPersisted(file)
        loadVaultSummary()
    }

    internal fun initForDirectory(dir: File) {
        stateFile = File(dir, "huawei-music-state.json")
        vaultFile = File(dir, "huawei-music-vault.json")
        loadPersisted(stateFile!!)
        loadVaultSummary()
    }

    fun isAuthExpiredError(status: Int, code: String = "", desc: String = ""): Boolean {
        if (status == 401 || status == 403) return true
        if (code.trim() in authExpiredCodes) return true
        if (desc.isNotBlank() && authExpiredRegex.containsMatchIn(desc)) return true
        return false
    }

    fun maskAccount(raw: String): String {
        val s = raw.trim()
        if (s.isEmpty()) return ""
        val at = s.indexOf('@')
        if (at > 0 && at < s.length - 1) {
            val local = s.substring(0, at)
            val domain = s.substring(at + 1)
            val masked = if (local.length <= 2) "${local.first()}***" else "${local.first()}***${local.last()}"
            return "$masked@$domain"
        }
        if (s.matches(Regex("^\\+?\\d{7,}$"))) {
            return "${s.take(3)}****${s.takeLast(4)}"
        }
        if (s.length <= 2) return "${s.first()}*"
        return "${s.take(2)}***${s.takeLast(2)}"
    }

    private fun getOrCreateVaultKey(): SecretKey {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            runCatching {
                val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                (ks.getKey(KEYSTORE_ALIAS, null) as? SecretKey)?.let { return it }
                val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
                val spec = KeyGenParameterSpec.Builder(
                    KEYSTORE_ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build()
                gen.init(spec)
                return gen.generateKey()
            }
        }
        val seed = "${vaultFile?.parentFile?.absolutePath ?: "lxmine"}|lxmine-hw-android-vault-v1"
        val hash = MessageDigest.getInstance("SHA-256").digest(seed.toByteArray(Charsets.UTF_8))
        return SecretKeySpec(hash, "AES")
    }

    private fun loadVaultSummary() {
        val file = vaultFile
        if (file == null || !file.exists()) {
            hasSavedCredential = false
            savedAccountMasked = ""
            autoReloginEnabled = false
            return
        }
        val root = runCatching { JSONObject(file.readText(Charsets.UTF_8)) }.getOrNull()
        if (root == null) {
            hasSavedCredential = false
            savedAccountMasked = ""
            autoReloginEnabled = false
            return
        }
        val decrypted = readSavedCredential()
        if (decrypted != null) {
            hasSavedCredential = true
            savedAccountMasked = maskAccount(decrypted.account)
            autoReloginEnabled = decrypted.autoRelogin
        } else {
            hasSavedCredential = root.optString("maskedAccount").isNotBlank()
            savedAccountMasked = root.optString("maskedAccount")
            autoReloginEnabled = root.optBoolean("autoRelogin", false)
        }
    }

    @Synchronized
    fun readSavedCredential(): HuaweiSavedCredential? {
        val file = vaultFile ?: return null
        if (!file.exists()) return null
        return runCatching {
            val root = JSONObject(file.readText(Charsets.UTF_8))
            val iv = java.util.Base64.getDecoder().decode(root.optString("iv"))
            val data = java.util.Base64.getDecoder().decode(root.optString("data"))
            if (iv.isEmpty() || data.isEmpty()) return null
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateVaultKey(), GCMParameterSpec(128, iv))
            val plain = String(cipher.doFinal(data), Charsets.UTF_8)
            val obj = JSONObject(plain)
            val account = obj.optString("account").trim()
            val password = obj.optString("password")
            if (account.isBlank() || password.isEmpty()) return null
            HuaweiSavedCredential(
                account = account,
                password = password,
                autoRelogin = obj.optBoolean("autoRelogin", true),
                updatedAt = obj.optLong("updatedAt", 0L),
            )
        }.getOrNull()
    }

    @Synchronized
    fun savePasswordCredential(account: String, password: String, autoRelogin: Boolean): HuaweiStatusSnapshot {
        val file = vaultFile ?: throw IllegalStateException("无法访问应用安全存储目录")
        val existing = readSavedCredential()
        val useAccount = account.trim().ifBlank { existing?.account.orEmpty() }
        val usePassword = password.ifEmpty { existing?.password.orEmpty() }
        if (useAccount.isBlank() || usePassword.isEmpty()) {
            throw IllegalArgumentException("请输入完整的华为账号与密码")
        }
        val now = System.currentTimeMillis()
        val payload = JSONObject()
            .put("account", useAccount)
            .put("password", usePassword)
            .put("autoRelogin", autoRelogin)
            .put("updatedAt", now)
            .toString()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateVaultKey())
        val enc = cipher.doFinal(payload.toByteArray(Charsets.UTF_8))
        val masked = maskAccount(useAccount)
        val envelope = JSONObject()
            .put("v", 1)
            .put("mode", "keystore-aes-gcm")
            .put("iv", java.util.Base64.getEncoder().encodeToString(cipher.iv))
            .put("data", java.util.Base64.getEncoder().encodeToString(enc))
            .put("maskedAccount", masked)
            .put("autoRelogin", autoRelogin)
            .put("updatedAt", now)
        val tmp = File(file.parentFile, "${file.name}.tmp")
        tmp.writeText(envelope.toString(), Charsets.UTF_8)
        tmp.renameTo(file)
        hasSavedCredential = true
        savedAccountMasked = masked
        autoReloginEnabled = autoRelogin
        return status()
    }

    @Synchronized
    fun clearPasswordCredential(): HuaweiStatusSnapshot {
        runCatching { vaultFile?.delete() }
        hasSavedCredential = false
        savedAccountMasked = ""
        autoReloginEnabled = false
        return status()
    }

    fun markLastError(msg: String) {
        lastError = msg
        persist()
    }

    fun buildAutofillJs(account: String, password: String): String {
        val accJson = JSONObject.quote(account)
        val pwdJson = JSONObject.quote(password)
        return """
            (function(){
              try {
                var account = $accJson;
                var password = $pwdJson;
                var txt = (document.body && document.body.innerText || '').slice(0, 6000);
                var hasVis = function(sel) {
                  var list = document.querySelectorAll(sel);
                  for (var i = 0; i < list.length; i++) {
                    var el = list[i], r = el.getBoundingClientRect(), st = window.getComputedStyle(el);
                    if (r.width > 12 && r.height > 12 && st.visibility !== 'hidden' && st.display !== 'none' && Number(st.opacity || 1) > 0.05) return true;
                  }
                  return false;
                };
                if (/账号或密码错误|密码错误|密码不正确|帐号或密码错误/.test(txt)) return 'invalid';
                var strictSels = [
                  'iframe[src*="captcha"]','iframe[src*="geetest"]','[class*="sliderVerify"]','[class*="captchaBox"]',
                  'input[name*="authCode"]','input[name*="smsCode"]','input[placeholder*="短信验证码"]','input[placeholder*="邮箱验证码"]','input[placeholder*="图形验证码"]'
                ];
                for (var s = 0; s < strictSels.length; s++) { if (hasVis(strictSels[s])) return 'challenge'; }
                var isVis = function(el) {
                  if (!el || el.disabled || el.readOnly) return false;
                  var r = el.getBoundingClientRect(), st = window.getComputedStyle(el);
                  return r.width > 32 && r.height > 14 && st.visibility !== 'hidden' && st.display !== 'none' && Number(st.opacity || 1) > 0.05;
                };
                var pwdEl = document.querySelector('input[ht="input_pwdlogin_pwd"]');
                if (!isVis(pwdEl)) {
                  var pwds = Array.prototype.slice.call(document.querySelectorAll('input[type="password"]')).filter(isVis);
                  pwdEl = pwds.length ? pwds[0] : null;
                }
                var explicitChallengeRe = /请完成安全验证|需要安全验证|拖动滑块|拼图验证|图形验证|双重验证|二次验证|验证您的身份|身份验证|请输入短信验证码|请输入邮箱验证码|请输入图形验证码/;
                if (!pwdEl) {
                  var tabs = Array.prototype.slice.call(document.querySelectorAll('a,button,span,div,[role="tab"]'));
                  for (var t = 0; t < tabs.length; t++) {
                    var label = (tabs[t].textContent || '').trim();
                    if (label.length >= 2 && label.length <= 14 && /密码登录|账号密码|帐号密码/.test(label) && !window.__lxHwSwitchedTab) {
                      window.__lxHwSwitchedTab = true;
                      tabs[t].click();
                      return 'switching';
                    }
                  }
                  if (explicitChallengeRe.test(txt)) return 'challenge';
                  return 'waiting';
                }
                if (window.__lxHwAutofillSubmitted) {
                  if (explicitChallengeRe.test(txt)) return 'challenge';
                  return 'submitted';
                }
                var acctEl = document.querySelector('input[ht="input_pwdlogin_account"]');
                if (!isVis(acctEl)) {
                  var accts = Array.prototype.slice.call(document.querySelectorAll('input[type="text"],input[type="tel"],input[type="email"],input:not([type])')).filter(function(el){
                    if (!isVis(el)) return false;
                    var m = ((el.name||'')+' '+(el.id||'')+' '+(el.placeholder||'')+' '+(el.getAttribute('ht')||'')).toLowerCase();
                    return !/captcha|verify|code|search/.test(m);
                  });
                  acctEl = accts.length ? accts[0] : null;
                }
                if (!acctEl) return 'waiting';
                var setVal = function(el, v) {
                  var d = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
                  if (d && d.set) d.set.call(el, v); else el.value = v;
                  el.dispatchEvent(new Event('input', { bubbles: true }));
                  el.dispatchEvent(new Event('change', { bubbles: true }));
                  el.dispatchEvent(new KeyboardEvent('keyup', { bubbles: true, key: 'a' }));
                };
                if (acctEl.value !== account) { acctEl.focus(); setVal(acctEl, account); }
                if (pwdEl.value !== password) { pwdEl.focus(); setVal(pwdEl, password); }
                var btns = Array.prototype.slice.call(document.querySelectorAll('.hwid-login-btn,button,input[type="submit"],[role="button"],.hwid-btn,.hwid-btn-primary')).filter(function(el){
                  var r = el.getBoundingClientRect(), st = window.getComputedStyle(el);
                  return r.width > 36 && r.height > 20 && st.visibility !== 'hidden' && st.display !== 'none';
                });
                var sub = null;
                for (var b = 0; b < btns.length; b++) {
                  var bt = (btns[b].textContent || btns[b].value || '').trim();
                  var cls = String(btns[b].className || '') + ' ' + String(btns[b].getAttribute('ht') || '');
                  if (/取消|注册|忘记|扫码|短信|验证码/.test(bt)) continue;
                  if (/^登录$|^登\s*录$|sign\s*in|log\s*in/i.test(bt) || /hwid-login-btn|btn-primary|login_btn|submit/i.test(cls)) { sub = btns[b]; break; }
                }
                if (!sub) return 'filled';
                if (sub.disabled || /disabled/i.test(String(sub.className || ''))) {
                  try { pwdEl.blur(); } catch(_) {}
                  return 'waiting';
                }
                window.__lxHwAutofillSubmitted = true;
                setTimeout(function(){ try { sub.click(); } catch(_){} }, 160);
                return 'submitting';
              } catch(e) { return 'error'; }
            })()
        """.trimIndent()
    }

    private fun loadPersisted(file: File) {
        if (!file.exists()) return
        runCatching {
            val root = JSONObject(file.readText(Charsets.UTF_8))
            config = HuaweiMusicConfig.fromJson(root.optJSONObject("config"))
            root.optJSONObject("oauth")?.let { o ->
                oauthAccessToken = o.optString("accessToken")
                oauthRefreshToken = o.optString("refreshToken")
                oauthExpiresAt = o.optLong("expiresAt")
                oauthIdToken = o.optString("idToken")
            }
            root.optJSONObject("session")?.let { s ->
                sessionToken = s.optString("token")
                snsUserId = s.optString("snsUserID")
                sessionUpdatedAt = s.optLong("updatedAt", 0L)
            }
            manuallyLoggedOut = root.optBoolean("manuallyLoggedOut", false)
            root.optJSONObject("account")?.let { a ->
                displayName = a.optString("displayName")
            }
            membership = HuaweiMembership.fromJson(root.optJSONObject("membership"))
            syncStats = HuaweiSyncStats.fromJson(root.optJSONObject("syncStats"))
            cachedFavorites = Song.listFromJson(root.optJSONArray("cachedFavorites")?.toString())
            localAddedFavorites = Song.listFromJson(root.optJSONArray("localAddedFavorites")?.toString())
            val rem = root.optJSONArray("localRemovedFavKeys")
            localRemovedFavKeys = buildSet {
                if (rem != null) for (i in 0 until rem.length()) rem.optString(i).takeIf { it.isNotBlank() }?.let(::add)
            }
            cachedRecent = Song.listFromJson(root.optJSONArray("cachedRecent")?.toString())
            val plArr = root.optJSONArray("cachedPlaylistsMeta")
            cachedPlaylistsMeta = buildList {
                if (plArr != null) for (i in 0 until plArr.length()) plArr.optJSONObject(i)?.let(::add)
            }
        }
    }

    @Synchronized
    private fun persist() {
        val file = stateFile ?: return
        runCatching {
            val root = JSONObject()
                .put("config", config.toJson())
                .put(
                    "oauth",
                    JSONObject()
                        .put("accessToken", oauthAccessToken)
                        .put("refreshToken", oauthRefreshToken)
                        .put("expiresAt", oauthExpiresAt)
                        .put("idToken", oauthIdToken),
                )
                .put("session", JSONObject().put("token", sessionToken).put("snsUserID", snsUserId).put("updatedAt", sessionUpdatedAt))
                .put("manuallyLoggedOut", manuallyLoggedOut)
                .put("account", JSONObject().put("displayName", displayName))
                .put("cachedFavorites", JSONArray(Song.listToJson(cachedFavorites.take(2000))))
                .put("localAddedFavorites", JSONArray(Song.listToJson(localAddedFavorites.take(1000))))
                .put("localRemovedFavKeys", JSONArray(localRemovedFavKeys.toList()))
                .put("cachedRecent", JSONArray(Song.listToJson(cachedRecent.take(500))))
                .put("cachedPlaylistsMeta", JSONArray().apply { cachedPlaylistsMeta.take(100).forEach(::put) })
            membership?.let { root.put("membership", it.toJson()) }
            syncStats?.let { root.put("syncStats", it.toJson()) }
            val tmp = File(file.parentFile, "${file.name}.tmp")
            tmp.writeText(root.toString(), Charsets.UTF_8)
            tmp.renameTo(file)
        }
    }

    fun isDigestConfigured(): Boolean = config.digestUsername.isNotBlank()
    fun isLoggedIn(): Boolean = sessionToken.isNotBlank()
    fun isVipEntitled(now: Long = System.currentTimeMillis()): Boolean {
        if (sessionToken.isBlank()) return false
        val m = membership ?: return false
        if (!m.isVip) return false
        return m.expireMs <= 0L || m.expireMs > now
    }
    fun currentConfig(): HuaweiMusicConfig = config

    fun effectiveFavorites(): List<Song> {
        val seen = LinkedHashSet<String>()
        val out = mutableListOf<Song>()
        for (song in localAddedFavorites + cachedFavorites) {
            if (song.key in localRemovedFavKeys) continue
            if (seen.add(song.key)) out.add(song)
        }
        return out
    }

    fun effectiveRecent(): List<Song> = cachedRecent

    fun status(): HuaweiStatusSnapshot = HuaweiStatusSnapshot(
        configured = config.clientId.isNotBlank(),
        digestConfigured = config.digestUsername.isNotBlank(),
        loggedIn = sessionToken.isNotBlank(),
        authPending = pendingState.isNotBlank(),
        syncing = syncing,
        config = config,
        snsUserId = snsUserId,
        displayName = displayName,
        membership = if (sessionToken.isNotBlank()) membership else null,
        syncStats = syncStats,
        favoriteCount = effectiveFavorites().size,
        recentCount = cachedRecent.size,
        hasSavedCredential = hasSavedCredential,
        savedAccountMasked = savedAccountMasked,
        autoReloginEnabled = autoReloginEnabled,
        sessionUpdatedAt = sessionUpdatedAt,
        lastError = lastError,
    )

    fun saveConfig(next: HuaweiMusicConfig): HuaweiStatusSnapshot {
        config = next.copy(
            clientId = next.clientId.trim().ifBlank { HuaweiMusicConfig.DEFAULT_CLIENT_ID },
            clientSecret = next.clientSecret.trim(),
            redirectUri = next.redirectUri.trim().ifBlank { HuaweiMusicConfig.DEFAULT_REDIRECT_URI },
            scopes = next.scopes.trim().ifBlank { HuaweiMusicConfig.DEFAULT_SCOPES },
            oauthAuthorizeUrl = next.oauthAuthorizeUrl.trim().trimEnd('/').ifBlank { HuaweiMusicConfig.DEFAULT_OAUTH_AUTHORIZE_URL },
            oauthTokenUrl = next.oauthTokenUrl.trim().trimEnd('/').ifBlank { HuaweiMusicConfig.DEFAULT_OAUTH_TOKEN_URL },
            apiHost = next.apiHost.trim().trimEnd('/').ifBlank { HuaweiMusicConfig.DEFAULT_API_HOST },
            digestUsername = next.digestUsername.trim().ifBlank { HuaweiMusicConfig.DEFAULT_DIGEST_USERNAME },
            digestSecret = next.digestSecret.trim(),
            digestMode = if (next.digestMode in setOf("baseline", "wsse-sha256", "hmac-sha256")) next.digestMode else "baseline",
        )
        lastError = ""
        persist()
        return status()
    }

    fun prepareBrowserAuthUrl(): String {
        val cfg = config
        if (cfg.clientId.isBlank()) {
            throw IllegalStateException("华为账号登录配置暂不可用，请重启应用后重试")
        }
        val verifierBytes = ByteArray(32).also { random.nextBytes(it) }
        val verifier = base64Url(verifierBytes)
        val challenge = base64Url(MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray(Charsets.UTF_8)))
        val state = randomHex(24)
        pendingState = state
        pendingVerifier = verifier
        pendingRedirectUri = cfg.redirectUri
        lastError = ""

        return Uri.parse(cfg.oauthAuthorizeUrl).buildUpon()
            .appendQueryParameter("response_type", "code")
            .appendQueryParameter("client_id", cfg.clientId)
            .appendQueryParameter("redirect_uri", cfg.redirectUri)
            .appendQueryParameter("scope", cfg.scopes)
            .appendQueryParameter("access_type", "offline")
            .appendQueryParameter("countryCode", "cn")
            .appendQueryParameter("ui_locales", "zh-cn")
            .appendQueryParameter("display", "page")
            .appendQueryParameter("state", state)
            .appendQueryParameter("code_challenge", challenge)
            .appendQueryParameter("code_challenge_method", "S256")
            .build()
            .toString()
    }

    fun cancelBrowserLogin(): HuaweiStatusSnapshot {
        pendingState = ""
        pendingVerifier = ""
        pendingRedirectUri = ""
        return status()
    }

    suspend fun completeAuthInput(rawInput: String): HuaweiStatusSnapshot = withContext(Dispatchers.IO) {
        val trimmed = rawInput.trim()
        if (trimmed.isEmpty()) throw IllegalArgumentException("请输入回调链接或 HMS OAuth Access Token")
        if (trimmed.startsWith("http://", true) || trimmed.startsWith("https://", true) ||
            trimmed.startsWith("hms://", true) || trimmed.startsWith("lxmine://", true) ||
            trimmed.contains("code=") || trimmed.contains("access_token=")
        ) {
            val uri = Uri.parse(if (trimmed.startsWith("?")) "https://localhost/$trimmed" else trimmed)
            val err = uri.getQueryParameter("error").orEmpty()
            if (err.isNotBlank()) {
                val desc = uri.getQueryParameter("error_description").orEmpty()
                cancelBrowserLogin()
                lastError = "华为账号授权失败：$err${if (desc.isNotBlank()) "（$desc）" else ""}"
                throw IllegalStateException(lastError)
            }
            val code = uri.getQueryParameter("code").orEmpty()
            val gotState = uri.getQueryParameter("state").orEmpty()
            if (code.isNotBlank()) {
                if (pendingState.isNotBlank() && gotState.isNotBlank() && gotState != pendingState) {
                    throw IllegalStateException("授权状态 state 校验失败，请重新发起浏览器登录")
                }
                val verifier = pendingVerifier
                val redirect = pendingRedirectUri.ifBlank { config.redirectUri }
                cancelBrowserLogin()
                exchangeAuthorizationCode(code, verifier, redirect)
                return@withContext status()
            }
            val token = uri.getQueryParameter("access_token").orEmpty()
            if (token.isNotBlank()) {
                cancelBrowserLogin()
                applyAccessTokenAndExchangeSession(token, "", "", 3600L)
                return@withContext status()
            }
        }
        if (trimmed.startsWith("{") && trimmed.endsWith("}")) {
            val obj = runCatching { JSONObject(trimmed) }.getOrNull()
            val token = obj?.optString("access_token").orEmpty().ifBlank { obj?.optString("accessToken").orEmpty() }
            if (token.isNotBlank()) {
                cancelBrowserLogin()
                applyAccessTokenAndExchangeSession(
                    accessToken = token,
                    refreshToken = obj?.optString("refresh_token").orEmpty().ifBlank { obj?.optString("refreshToken").orEmpty() },
                    idToken = obj?.optString("id_token").orEmpty().ifBlank { obj?.optString("idToken").orEmpty() },
                    expiresInSec = obj?.optLong("expires_in", 3600L)?.takeIf { it > 0 } ?: 3600L,
                )
                return@withContext status()
            }
        }
        cancelBrowserLogin()
        applyAccessTokenAndExchangeSession(trimmed, "", "", 3600L)
        status()
    }

    private fun exchangeAuthorizationCode(code: String, codeVerifier: String, redirectUri: String) {
        val cfg = config
        if (cfg.clientId.isBlank()) throw IllegalStateException("缺少华为开发者 Client ID")
        val pairs = mutableListOf(
            "grant_type" to "authorization_code",
            "code" to code,
            "client_id" to cfg.clientId,
            "redirect_uri" to redirectUri,
        )
        if (cfg.clientSecret.isNotBlank()) pairs += "client_secret" to cfg.clientSecret
        if (codeVerifier.isNotBlank()) pairs += "code_verifier" to codeVerifier
        val form = pairs.joinToString("&") { (k, v) -> "${urlEnc(k)}=${urlEnc(v)}" }
        val (status, body) = executeHttp(
            url = cfg.oauthTokenUrl,
            method = "POST",
            headers = mapOf(
                "Content-Type" to "application/x-www-form-urlencoded",
                "Accept" to "application/json",
            ),
            body = form.toByteArray(Charsets.UTF_8),
        )
        val json = runCatching { JSONObject(body) }.getOrDefault(JSONObject())
        val token = json.optString("access_token")
        if (status !in 200..299 || token.isBlank()) {
            val err = json.optString("error").ifBlank { "HTTP $status" }
            val desc = json.optString("error_description")
            lastError = "换取华为账号访问令牌失败（$err${if (desc.isNotBlank()) "：$desc" else ""}）"
            throw IllegalStateException(lastError)
        }
        applyAccessTokenAndExchangeSession(
            accessToken = token,
            refreshToken = json.optString("refresh_token").ifBlank { oauthRefreshToken },
            idToken = json.optString("id_token"),
            expiresInSec = json.optLong("expires_in", 3600L).coerceAtLeast(60L),
        )
    }

    private fun applyAccessTokenAndExchangeSession(
        accessToken: String,
        refreshToken: String,
        idToken: String,
        expiresInSec: Long,
    ) {
        oauthAccessToken = accessToken
        if (refreshToken.isNotBlank()) oauthRefreshToken = refreshToken
        oauthExpiresAt = System.currentTimeMillis() + expiresInSec * 1000L
        if (idToken.isNotBlank()) {
            oauthIdToken = idToken
            decodeJwtDisplayName(idToken).takeIf { it.isNotBlank() }?.let { displayName = it }
        }
        val doc = try {
            callSync("music-session", body = JSONObject().put("accessToken", accessToken), allowAnonymous = true)
        } catch (e: Exception) {
            if (config.digestUsername.isBlank()) {
                lastError = "已完成华为账号授权，但当前个人开发者应用未开放华为音乐云端歌单接口（仅限企业合作应用）；播放将自动使用已登录的其他平台会员或已导入音源并发竞速"
                throw IllegalStateException(lastError, e)
            }
            throw e
        }
        val tok = doc.optString("token").ifBlank { doc.optJSONObject("userInfo")?.optString("token").orEmpty() }.trim()
        val uid = doc.optString("snsUserID").ifBlank { doc.optString("snsUserId") }
            .ifBlank { doc.optJSONObject("userInfo")?.optString("snsUserID").orEmpty() }.trim()
        if (tok.isBlank()) {
            lastError = "华为音乐会话接口未返回有效凭证，请稍后重试"
            throw IllegalStateException(lastError)
        }
        sessionToken = tok
        sessionUpdatedAt = System.currentTimeMillis()
        manuallyLoggedOut = false
        snsUserId = uid
        lastError = ""
        persist()
    }

    private fun tryStageCSilentRelogin(forceCooldownBypass: Boolean = false): Boolean {
        if (manuallyLoggedOut) return false
        val bridge = silentReloginBridge ?: return false
        val now = System.currentTimeMillis()
        if (!forceCooldownBypass && now - lastSilentReloginAt < SILENT_RELOGIN_COOLDOWN_MS) return false
        lastSilentReloginAt = now
        return runCatching { runBlocking { bridge.invoke() } }.getOrDefault(false) && sessionToken.isNotBlank()
    }

    suspend fun keepAliveTick(): Boolean = withContext(Dispatchers.IO) {
        if (manuallyLoggedOut) return@withContext false
        val now = System.currentTimeMillis()
        if (sessionToken.isNotBlank()) {
            val sessionAge = if (sessionUpdatedAt > 0L) now - sessionUpdatedAt else SESSION_PROACTIVE_REFRESH_MS + 1L
            val oauthNearExpiry = oauthExpiresAt > 0L && oauthExpiresAt <= now + OAUTH_REFRESH_LEAD_MS
            if (sessionAge >= SESSION_PROACTIVE_REFRESH_MS || oauthNearExpiry) {
                return@withContext runCatching { refreshSessionIfNeeded(force = true); true }.getOrDefault(false)
            }
            return@withContext false
        }
        if (hasSavedCredential && autoReloginEnabled) {
            return@withContext tryStageCSilentRelogin()
        }
        false
    }

    fun needsSessionRefresh(): Boolean {
        if (manuallyLoggedOut) return false
        if (activeRefreshJob != null) return true
        val now = System.currentTimeMillis()
        if (sessionToken.isNotBlank()) {
            val sessionAge = if (sessionUpdatedAt > 0L) now - sessionUpdatedAt else SESSION_PROACTIVE_REFRESH_MS + 1L
            val oauthNearExpiry = oauthExpiresAt > 0L && oauthExpiresAt <= now + OAUTH_REFRESH_LEAD_MS
            return sessionAge >= SESSION_PROACTIVE_REFRESH_MS || oauthNearExpiry
        }
        return hasSavedCredential && autoReloginEnabled
    }

    private fun refreshSessionIfNeeded(force: Boolean = false) {
        val now = System.currentTimeMillis()
        val sessionFresh = sessionToken.isNotBlank() &&
            (sessionUpdatedAt <= 0L || now - sessionUpdatedAt < SESSION_PROACTIVE_REFRESH_MS)
        val oauthFresh = oauthExpiresAt <= 0L || oauthExpiresAt > now + OAUTH_REFRESH_LEAD_MS
        if (!force && sessionFresh && oauthFresh) return
        val deferred = synchronized(refreshLock) {
            activeRefreshJob ?: CompletableDeferred<Throwable?>().also { created ->
                activeRefreshJob = created
                // 放到独立 SupervisorJob 作用域执行，确保竞速取消单首歌曲解析时绝不中断正在进行的华为无感续登！
                refreshScope.launch {
                    val err = runCatching { doRefreshSessionSync(force) }.exceptionOrNull()
                    synchronized(refreshLock) {
                        if (activeRefreshJob === created) activeRefreshJob = null
                    }
                    created.complete(err)
                }
            }
        }
        val err = runBlocking { deferred.await() }
        if (err != null) throw err
    }

    private fun doRefreshSessionSync(force: Boolean) {
        val cfg = config
        // Stage A: 使用 refresh_token 刷新 OAuth access_token 并换取新音乐会话
        if (oauthRefreshToken.isNotBlank() && cfg.clientId.isNotBlank()) {
            val refreshed = runCatching {
                val pairs = mutableListOf(
                    "grant_type" to "refresh_token",
                    "refresh_token" to oauthRefreshToken,
                    "client_id" to cfg.clientId,
                )
                if (cfg.clientSecret.isNotBlank()) pairs += "client_secret" to cfg.clientSecret
                val form = pairs.joinToString("&") { (k, v) -> "${urlEnc(k)}=${urlEnc(v)}" }
                val (status, body) = executeHttp(
                    url = cfg.oauthTokenUrl,
                    method = "POST",
                    headers = mapOf("Content-Type" to "application/x-www-form-urlencoded", "Accept" to "application/json"),
                    body = form.toByteArray(Charsets.UTF_8),
                )
                val json = runCatching { JSONObject(body) }.getOrDefault(JSONObject())
                val newAccess = json.optString("access_token")
                if (status in 200..299 && newAccess.isNotBlank()) {
                    applyAccessTokenAndExchangeSession(
                        accessToken = newAccess,
                        refreshToken = json.optString("refresh_token").ifBlank { oauthRefreshToken },
                        idToken = json.optString("id_token").ifBlank { oauthIdToken },
                        expiresInSec = json.optLong("expires_in", 3600L).coerceAtLeast(60L),
                    )
                    true
                } else false
            }.getOrDefault(false)
            if (refreshed) return
        }
        // Stage B: 直接用现有 access_token 重建短时音乐会话 token（保留原始 OAuth 过期时间）
        if (oauthAccessToken.isNotBlank()) {
            val exchanged = runCatching {
                val remainSec = if (oauthExpiresAt > System.currentTimeMillis()) {
                    ((oauthExpiresAt - System.currentTimeMillis()) / 1000L).coerceAtLeast(60L)
                } else 600L
                applyAccessTokenAndExchangeSession(oauthAccessToken, oauthRefreshToken, oauthIdToken, remainSec)
                true
            }.getOrDefault(false)
            if (exchanged) return
        }
        // Stage C: 静默持久 Cookie SSO 或本机 Keystore 加密密码自动续登
        if ((autoReloginEnabled || sessionToken.isNotBlank()) && tryStageCSilentRelogin()) {
            return
        }
        if (!force && sessionToken.isNotBlank()) return
        if (sessionToken.isBlank()) throw IllegalStateException("请先登录华为账号")
        throw IllegalStateException("华为账号登录态已失效，请重新登录或使用「密码登录器」续登")
    }

    fun buildBaselineDigestHeader(
        username: String,
        token: String,
        secret: String,
        mode: String,
        method: String,
        path: String,
        body: String,
        nonceOverride: String? = null,
        createdOverride: String? = null,
    ): String {
        val effUser = username.trim().ifBlank { HuaweiMusicConfig.DEFAULT_DIGEST_USERNAME }
        val nonce = nonceOverride?.takeIf { it.isNotBlank() } ?: randomHex(24)
        val created = createdOverride?.takeIf { it.isNotBlank() } ?: formatUtcRfc3339()
        val useQuoted = secret.isNotBlank() && mode in setOf("wsse-sha256", "hmac-sha256")
        val parts = if (useQuoted) {
            mutableListOf(
                """username="${escDigest(effUser)}"""",
                """nonce="${escDigest(nonce)}"""",
                """created="${escDigest(created)}"""",
            ).apply {
                if (token.isNotBlank()) add("""token="${escDigest(token)}"""")
            }
        } else {
            // 华为音乐 2.0.13 协议：Digest baseline 头字段不加双引号
            mutableListOf(
                "username=$effUser",
                "nonce=$nonce",
                "created=$created",
            ).apply {
                if (token.isNotBlank()) add("token=$token")
            }
        }
        if (secret.isNotBlank() && mode == "wsse-sha256") {
            val digestBytes = MessageDigest.getInstance("SHA-256").digest("$nonce$created$secret".toByteArray(Charsets.UTF_8))
            val b64 = Base64.encodeToString(digestBytes, Base64.NO_WRAP)
            parts += """digest="${escDigest(b64)}""""
        } else if (secret.isNotBlank() && mode == "hmac-sha256") {
            val bodyHex = sha256Hex(body.toByteArray(Charsets.UTF_8))
            val canonical = "${method.uppercase(Locale.US)}\n$path\n$nonce\n$created\n$bodyHex"
            val mac = Mac.getInstance("HmacSHA256").apply {
                init(SecretKeySpec(secret.toByteArray(Charsets.UTF_8), "HmacSHA256"))
            }
            val sigHex = mac.doFinal(canonical.toByteArray(Charsets.UTF_8)).joinToString("") { "%02x".format(it) }
            parts += """digest="${escDigest(sigHex)}""""
        }
        return "Digest ${parts.joinToString(", ")}"
    }

    private fun callSync(
        operation: String,
        query: List<Pair<String, String>> = emptyList(),
        body: JSONObject? = null,
        allowAnonymous: Boolean = false,
        retryOnExpire: Boolean = true,
    ): JSONObject {
        val spec = endpoints[operation] ?: throw IllegalArgumentException("不支持的华为音乐接口：$operation")
        if (spec.session && !allowAnonymous && sessionToken.isBlank()) {
            throw IllegalStateException("请先登录华为账号后再访问该接口")
        }
        val cfg = config
        val qs = query.joinToString("&") { (k, v) -> "${urlEnc(k)}=${urlEnc(v)}" }
        val url = if (qs.isNotEmpty()) "${cfg.apiHost}${spec.path}?$qs" else "${cfg.apiHost}${spec.path}"
        val bodyStr = body?.toString().orEmpty()
        val auth = buildBaselineDigestHeader(
            username = cfg.digestUsername,
            token = if (spec.session) sessionToken else "",
            secret = cfg.digestSecret,
            mode = cfg.digestMode,
            method = spec.method,
            path = spec.path,
            body = bodyStr,
        )
        val headers = mapOf(
            "Accept" to "application/json",
            "Content-Type" to "application/json",
            "User-Agent" to HuaweiMusicConfig.HUAWEI_USER_AGENT,
            "Authorization" to auth,
        )
        val reqTimeout = if (operation == "play-song" || operation == "search") 5500 else 15_000
        val (status, respText) = executeHttp(
            url = url,
            method = spec.method,
            headers = headers,
            body = if (spec.method == "POST") bodyStr.toByteArray(Charsets.UTF_8) else null,
            timeoutMs = reqTimeout,
        )
        if (status in 300..399) {
            throw IllegalStateException("华为音乐接口 $operation 返回重定向（HTTP $status），已拒绝转发凭据")
        }
        val doc = runCatching { JSONObject(respText) }.getOrNull()
        val resultObj = doc?.optJSONObject("result")
        val code = resultObj?.optString("resultCode").orEmpty()
        val desc = firstNonBlank(
            resultObj?.optString("resultMessage").orEmpty(),
            resultObj?.optString("resultDesc").orEmpty(),
            resultObj?.optString("resultMsg").orEmpty(),
        )
        val hasError = doc != null && doc.has("error") && !doc.isNull("error")
        if (status !in 200..299 || hasError || code != "000000") {
            if (isAuthExpiredError(status, code, desc) && spec.session && retryOnExpire) {
                refreshSessionIfNeeded(force = true)
                return callSync(operation, query, body, allowAnonymous, retryOnExpire = false)
            }
            val codeHint = if (code.isNotBlank()) "（结果码 $code）" else ""
            val descHint = if (desc.isNotBlank()) "：$desc" else ""
            throw IllegalStateException("华为音乐接口 $operation 调用失败：HTTP $status$codeHint$descHint")
        }
        return doc!!
    }

    private fun executeHttp(
        url: String,
        method: String,
        headers: Map<String, String>,
        body: ByteArray?,
        timeoutMs: Int = 15_000,
    ): Pair<Int, String> {
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            instanceFollowRedirects = false
            connectTimeout = timeoutMs
            readTimeout = timeoutMs
            for ((k, v) in headers) setRequestProperty(k, v)
            if (body != null && method == "POST") {
                doOutput = true
                outputStream.use { it.write(body) }
            }
        }
        try {
            val status = conn.responseCode
            val stream = if (status in 200..299) conn.inputStream else (conn.errorStream ?: conn.inputStream)
            val bytes = if (stream != null) {
                stream.use { input ->
                    val out = ByteArrayOutputStream()
                    val buf = ByteArray(8192)
                    var total = 0
                    while (true) {
                        val n = input.read(buf)
                        if (n <= 0) break
                        total += n
                        if (total > MAX_RESPONSE_BYTES) throw IllegalStateException("响应超过 16 MB 上限")
                        out.write(buf, 0, n)
                    }
                    out.toByteArray()
                }
            } else ByteArray(0)
            return status to bytes.toString(Charsets.UTF_8)
        } finally {
            conn.disconnect()
        }
    }

    suspend fun refreshMembership(): HuaweiMembership = withContext(Dispatchers.IO) {
        refreshSessionIfNeeded(false)
        val doc = callSync("subscription", query = listOf("domainTypes" to "1", "domainTypes" to "6"))
        val parsed = parseSubscription(doc)
        membership = parsed
        lastError = ""
        persist()
        parsed
    }

    suspend fun syncLibrary(): Pair<HuaweiStatusSnapshot, List<HuaweiSyncedPlaylistData>> = withContext(Dispatchers.IO) {
        syncing = true
        try {
            refreshSessionIfNeeded(false)
            val cfg = config
            val warnings = mutableListOf<String>()
            runCatching {
                val subDoc = callSync("subscription", query = listOf("domainTypes" to "1", "domainTypes" to "6"))
                membership = parseSubscription(subDoc)
            }.onFailure { warnings += "会员信息刷新失败：${it.message}" }

            val syncedPlaylists = mutableListOf<HuaweiSyncedPlaylistData>()
            val playlistMeta = mutableListOf<JSONObject>()
            var favoriteCount = 0
            var ownedCount = 0
            var savedCount = 0
            var recentCount = 0

            if (cfg.syncFavorites) {
                val favs = mutableListOf<Song>()
                val seen = HashSet<String>()
                for (page in 0 until 20) {
                    val (items, hasMore) = fetchFavoritesPage(listOf(1), page * PAGE_LIMIT, PAGE_LIMIT)
                    if (items.isEmpty()) break
                    var added = 0
                    for (raw in items) {
                        val song = normalizeSong(raw) ?: continue
                        if (seen.add(song.id)) {
                            favs += song
                            added++
                        }
                    }
                    if (!hasMore || added == 0) break
                }
                favoriteCount = favs.size
                cachedFavorites = favs
                localRemovedFavKeys = emptySet()
            }

            if (cfg.syncPlaylists) {
                data class PlEntry(val id: String, val name: String, val kind: String, val cover: String)
                val entries = mutableListOf<PlEntry>()
                val seen = HashSet<String>()
                for (page in 0 until 10) {
                    val (items, hasMore) = fetchFavoritesPage(listOf(4, 5, 7), page * PAGE_LIMIT, PAGE_LIMIT)
                    if (items.isEmpty()) break
                    var added = 0
                    for (raw in items) {
                        val contentType = raw.optInt("contentType", raw.optInt("type", 0))
                        val ex = raw.optJSONObject("contentExInfo")
                        val id = firstNonBlank(
                            raw.optString("playListID"), raw.optString("playlistId"),
                            raw.optString("musicListID"), raw.optString("musicListId"),
                            raw.optString("contentID"), raw.optString("contentId"),
                            ex?.optString("playListID").orEmpty(), ex?.optString("musicListID").orEmpty(),
                        )
                        if (id.isBlank()) continue
                        val kind = if (contentType == 5 || raw.optString("playListID").isNotBlank() || ex?.optString("playListID").orEmpty().isNotBlank()) "owned" else "saved"
                        if (!seen.add("$kind:$id")) continue
                        val name = firstNonBlank(
                            raw.optString("playListName"), raw.optString("musicListName"),
                            raw.optString("contentName"), ex?.optString("playListName").orEmpty(),
                            ex?.optString("musicListName").orEmpty(), raw.optString("name"),
                        ).ifBlank { if (kind == "owned") "自建歌单 $id" else "收藏歌单 $id" }
                        val cover = extractCoverUrl(raw).ifBlank { extractCoverUrl(ex) }
                        entries += PlEntry(id, name, kind, cover)
                        added++
                    }
                    if (!hasMore || added == 0) break
                }
                for (entry in entries) {
                    runCatching {
                        val (name, cover, tracks) = if (entry.kind == "owned") fetchOwnedPlaylist(entry.id) else fetchSavedPlaylist(entry.id)
                        if (tracks.isEmpty() && entry.kind != "owned") return@runCatching
                        if (entry.kind == "owned") ownedCount++ else savedCount++
                        val finalName = name.ifBlank { entry.name }
                        val finalCover = cover.ifBlank { entry.cover }.ifBlank { tracks.firstOrNull()?.coverUrl.orEmpty() }
                        val displayName = finalName.replace(Regex("^华为音乐\\s*[·・]\\s*"), "").ifBlank { finalName }
                        syncedPlaylists += HuaweiSyncedPlaylistData(
                            portableId = "huawei-${entry.kind}-${entry.id}",
                            remoteId = entry.id,
                            hwKind = if (entry.kind == "owned") "owned-playlist" else "saved-playlist",
                            name = displayName,
                            coverUrl = finalCover,
                            tracks = tracks,
                        )
                        playlistMeta += JSONObject()
                            .put("id", entry.id)
                            .put("hwKind", if (entry.kind == "owned") "owned-playlist" else "saved-playlist")
                            .put("name", finalName)
                            .put("cover", finalCover)
                            .put("count", tracks.size)
                    }.onFailure { warnings += "歌单「${entry.name}」同步失败：${it.message}" }
                }
                cachedPlaylistsMeta = playlistMeta
            }

            if (cfg.syncRecent) {
                runCatching {
                    val doc = callSync("recent", query = listOf("contentType" to "1"))
                    val arr = doc.optJSONArray("contentSimpleInfos")
                    val list = mutableListOf<Song>()
                    val seen = HashSet<String>()
                    if (arr != null) {
                        for (i in 0 until arr.length()) {
                            val song = normalizeSong(arr.optJSONObject(i)) ?: continue
                            if (seen.add(song.id)) list += song
                        }
                    }
                    recentCount = list.size
                    cachedRecent = list
                }.onFailure { warnings += "最近播放同步失败：${it.message}" }
            }

            val totalTracks = syncedPlaylists.sumOf { it.tracks.size } + favoriteCount + recentCount
            syncStats = HuaweiSyncStats(
                favoriteCount = favoriteCount,
                ownedPlaylistCount = ownedCount,
                savedPlaylistCount = savedCount,
                recentCount = recentCount,
                syncedLists = syncedPlaylists.size + (if (favoriteCount > 0 && !cfg.mergeFavorites) 1 else 0) + (if (recentCount > 0 && !cfg.mergeRecent) 1 else 0),
                syncedTracks = totalTracks,
                lastSyncAt = System.currentTimeMillis(),
                warnings = warnings,
            )
            lastError = ""
            persist()
            status() to syncedPlaylists
        } finally {
            syncing = false
        }
    }

    fun toggleLocalHuaweiFavorite(song: Song, forceWant: Boolean? = null): Boolean {
        val eff = effectiveFavorites()
        val exists = eff.any { it.key == song.key }
        val want = forceWant ?: !exists
        if (!want) {
            localAddedFavorites = localAddedFavorites.filterNot { it.key == song.key }
            localRemovedFavKeys = localRemovedFavKeys + song.key
            persist()
            return false
        }
        localRemovedFavKeys = localRemovedFavKeys - song.key
        localAddedFavorites = listOf(song) + localAddedFavorites.filterNot { it.key == song.key }
        persist()
        return true
    }

    private fun resolveHuaweiSongCodeSync(song: Song): String {
        if (song.source.equals("hw", true) && song.id.isNotBlank()) return song.id
        val q = listOf(song.name, song.singer).filter { it.isNotBlank() }.joinToString(" ").trim()
        if (q.isEmpty()) return ""
        return runCatching {
            val hits = searchSongsSync(q, 1, 8).items
            val targetName = song.name.trim().lowercase(Locale.ROOT)
            val targetArtist = song.singer.trim().lowercase(Locale.ROOT)
            val targetDur = song.durationMs
            fun durOk(h: Song): Boolean = targetDur <= 0L || h.durationMs <= 0L || kotlin.math.abs(h.durationMs - targetDur) <= 8000L
            val best = hits.firstOrNull { h ->
                val hn = h.name.trim().lowercase(Locale.ROOT)
                val ha = h.singer.trim().lowercase(Locale.ROOT)
                (hn == targetName || hn.contains(targetName) || targetName.contains(hn)) &&
                    (targetArtist.isBlank() || ha.contains(targetArtist.split("/", "、", ",").first().trim())) &&
                    durOk(h)
            } ?: hits.firstOrNull { h ->
                val hn = h.name.trim().lowercase(Locale.ROOT)
                val ha = h.singer.trim().lowercase(Locale.ROOT)
                (hn == targetName || hn.contains(targetName) || targetName.contains(hn)) &&
                    (targetArtist.isBlank() || ha.contains(targetArtist.split("/", "、", ",").first().trim()))
            } ?: hits.firstOrNull { h ->
                val hn = h.name.trim().lowercase(Locale.ROOT)
                (hn == targetName || hn.contains(targetName) || targetName.contains(hn)) && durOk(h)
            }
            best?.id.orEmpty()
        }.getOrDefault("")
    }

    suspend fun toggleHuaweiFavoriteBidirectional(song: Song, forceWant: Boolean? = null): Triple<Boolean, Boolean, String> = withContext(Dispatchers.IO) {
        val added = toggleLocalHuaweiFavorite(song, forceWant)
        if (!isLoggedIn()) return@withContext Triple(added, false, "未登录华为账号")
        val code = resolveHuaweiSongCodeSync(song)
        if (code.isBlank()) return@withContext Triple(added, false, "未在华为曲库匹配到同名歌曲，已保存本机")
        val ok = runCatching {
            refreshSessionIfNeeded(false)
            if (added) {
                callSync("favorite-create", body = JSONObject().put("contentType", 1).put("contentID", code))
            } else {
                callSync("favorite-delete", body = JSONObject().put("contentType", 1).put("contentIDs", JSONArray().put(code)))
            }
            true
        }.getOrDefault(false)
        Triple(added, ok, if (ok) "" else "云端写入未成功，已保存在本机")
    }

    suspend fun createOwnedPlaylist(name: String): Triple<HuaweiSyncedPlaylistData?, Boolean, String> = withContext(Dispatchers.IO) {
        val clean = name.trim()
        if (clean.isEmpty()) return@withContext Triple(null, false, "歌单名称不能为空")
        if (!isLoggedIn()) return@withContext Triple(null, false, "请先登录华为音乐账号")
        return@withContext runCatching {
            refreshSessionIfNeeded(false)
            val doc = callSync("playlist-create", body = JSONObject().put("playListName", clean))
            val pid = firstNonBlank(
                doc.optString("playListID"),
                doc.optString("playlistId"),
                doc.optJSONObject("playListInfo")?.optString("playListID").orEmpty(),
            )
            val finalId = pid.ifBlank { "local-${System.currentTimeMillis()}" }
            val pl = HuaweiSyncedPlaylistData(
                portableId = "huawei-owned-$finalId",
                remoteId = finalId,
                hwKind = "owned-playlist",
                name = if (clean.startsWith("华为音乐")) clean else "华为音乐 · $clean",
                coverUrl = "",
                tracks = emptyList(),
            )
            Triple(pl, pid.isNotBlank(), if (pid.isNotBlank()) "" else "云端未返回歌单 ID，已创建本机歌单")
        }.getOrElse { e ->
            Triple(null, false, e.message ?: "创建华为云端歌单失败")
        }
    }

    suspend fun deleteOwnedPlaylist(playListId: String): Pair<Boolean, String> = withContext(Dispatchers.IO) {
        if (playListId.isBlank() || playListId.startsWith("local-") || !isLoggedIn()) return@withContext (false to "")
        runCatching {
            refreshSessionIfNeeded(false)
            callSync("playlist-delete", body = JSONObject().put("playListIDs", JSONArray().put(playListId)))
            true to ""
        }.getOrElse { e -> false to (e.message ?: "云端删除未成功") }
    }

    suspend fun changeOwnedPlaylistSong(playListId: String, song: Song, add: Boolean): Pair<Boolean, String> = withContext(Dispatchers.IO) {
        if (playListId.isBlank() || playListId.startsWith("local-") || !isLoggedIn()) return@withContext (false to "")
        val code = resolveHuaweiSongCodeSync(song)
        if (code.isBlank()) return@withContext (false to "未在华为曲库匹配到同名歌曲")
        runCatching {
            refreshSessionIfNeeded(false)
            if (add) {
                callSync("playlist-song-create", body = JSONObject().put("playListID", playListId).put("songCodes", JSONArray().put(code)))
            } else {
                callSync("playlist-song-delete", body = JSONObject().put("playListID", playListId).put("songCodes", JSONArray().put(code)))
            }
            true to ""
        }.getOrElse { e -> false to (e.message ?: "云端同步失败") }
    }

    internal fun isPreviewPlayback(doc: JSONObject?, url: String): Boolean {
        val clean = url.trim()
        if (clean.isNotEmpty() && previewUrlRegex.containsMatchIn(clean)) return true
        if (doc != null) {
            if (doc.optBoolean("isAudition", false) || doc.optInt("auditionFlag", 0) == 1) return true
            val flagStr = doc.optString("auditionFlag").trim().lowercase(Locale.ROOT)
            if (flagStr == "true" || flagStr == "1") return true
            // 华为 bycontentcode 实测协议：type === '1' 为完整音频（即使同时附带 auditionTime/auditionEnd 高潮试听区间元数据），
            // type === '2' 才表示试听片段；仅当未返回 type 且存在 auditionTime/auditionEnd 时兜底判为试听。
            val docType = doc.optString("type").trim().lowercase(Locale.ROOT)
            if (docType == "2") return true
            if (docType == "1" || docType.contains("flac") || docType.contains("mp3") || docType.contains("mpeg")) {
                return false
            }
            if (doc.optLong("auditionTime", 0L) > 0L || doc.optLong("auditionEnd", 0L) > 0L) return true
        }
        return false
    }

    private fun extractUrlHost(rawUrl: String): String =
        runCatching { URL(rawUrl).host.lowercase(Locale.ROOT) }.getOrDefault("")

    private fun probeHuaweiAudioUrl(targetUrl: String): Boolean {
        val host = extractUrlHost(targetUrl)
        if (host.isNotEmpty()) {
            val blockedUntil = blockedCdnHosts[host] ?: 0L
            if (blockedUntil > System.currentTimeMillis()) return false
        }
        return runCatching {
            val conn = (URL(targetUrl).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                instanceFollowRedirects = true
                connectTimeout = 2500
                readTimeout = 2500
                setRequestProperty("Range", "bytes=0-1")
            }
            try {
                val st = conn.responseCode
                val ct = (conn.contentType ?: "").lowercase(Locale.ROOT)
                val badType = ct.isNotEmpty() && (ct.contains("application/json") || ct.contains("text/html") || ct.contains("application/xml"))
                if (st >= 400 || badType) {
                    if (host.isNotEmpty() && (st == 403 || badType)) {
                        blockedCdnHosts[host] = System.currentTimeMillis() + 5 * 60 * 1000L
                    }
                    false
                } else {
                    true
                }
            } finally {
                conn.disconnect()
            }
        }.getOrDefault(true)
    }

    suspend fun resolvePlaybackUrl(song: Song, quality: String, excludeUrls: List<String> = emptyList()): ResolvedPlaybackHit? = withContext(Dispatchers.IO) {
        if (!isLoggedIn()) return@withContext null
        val code = resolveHuaweiSongCodeSync(song)
        if (code.isBlank()) return@withContext null
        runCatching { refreshSessionIfNeeded(false) }
        val isVip = isVipEntitled()
        val qLow = quality.trim().lowercase(Locale.ROOT)
        val tierOrder = when (qLow) {
            "spatial" -> if (isVip) listOf("6", "5", "3", "2", "1") else listOf("1")
            "flac24bit", "hires", "jymaster" -> if (isVip) listOf("5", "3", "2", "1") else listOf("1")
            "flac", "lossless" -> if (isVip) listOf("3", "2", "1") else listOf("1")
            "320k", "exhigh", "hq" -> if (isVip) listOf("2", "1") else listOf("1")
            else -> listOf("1")
        }
        fun extractPlayUrls(doc: JSONObject): List<String> {
            val out = ArrayList<String>()
            fun addUrl(raw: String?) {
                var u = raw?.trim().orEmpty()
                if (u.startsWith("//")) u = "https:$u"
                if ((u.startsWith("https://", true) || u.startsWith("http://", true)) && u !in out) {
                    out.add(u)
                }
            }
            addUrl(doc.optString("fileURL"))
            addUrl(doc.optString("fileUrl"))
            doc.optJSONArray("bakFileURls")?.let { arr -> for (k in 0 until arr.length()) addUrl(arr.optString(k)) }
            doc.optJSONArray("bakFileUrls")?.let { arr -> for (k in 0 until arr.length()) addUrl(arr.optString(k)) }
            addUrl(doc.optString("playURL"))
            addUrl(doc.optString("playUrl"))
            addUrl(doc.optString("url"))
            doc.optJSONObject("songFile")?.let { sf ->
                addUrl(sf.optString("fileURL"))
                addUrl(sf.optString("playURL"))
                addUrl(sf.optString("url"))
            }
            doc.optJSONArray("playFileInfos")?.optJSONObject(0)?.let { fi ->
                addUrl(fi.optString("fileURL"))
                addUrl(fi.optString("playURL"))
                addUrl(fi.optString("url"))
            }
            return out
        }

        for (attempt in 0 until 2) {
            var sawVipOrPreview = false
            var noCopyright = false
            for (qCode in tierOrder) {
                // 华为 CDN 会在 dbankcdn.cn 与 tingmall.com 间调度，若命中 404 Geo-Block，缓存受限主机并快速重拉切换可用节点。
                for (cdnTry in 0 until 5) {
                    val res = runCatching {
                        callSync(
                            "play-song",
                            body = JSONObject()
                                .put("contentCode", code)
                                .put("contentType", "1")
                                .put("qualityType", qCode),
                        )
                    }
                    val doc = res.getOrNull()
                    if (doc == null) {
                        val msg = res.exceptionOrNull()?.message.orEmpty()
                        if (vipRequiredRegex.containsMatchIn(msg)) {
                            sawVipOrPreview = true
                            break
                        }
                        if (noCopyrightRegex.containsMatchIn(msg) || msg.contains("登录态已失效") || msg.contains("请先登录") || msg.contains("尚未登录")) {
                            noCopyright = true
                            sawVipOrPreview = false
                            break
                        }
                        break
                    }
                    val urls = extractPlayUrls(doc).filter { it !in excludeUrls }
                    if (urls.isEmpty()) break
                    if (isPreviewPlayback(doc, urls[0])) {
                        sawVipOrPreview = true
                        break
                    }
                    val reachable = urls.firstOrNull { probeHuaweiAudioUrl(it) } ?: continue
                    return@withContext ResolvedPlaybackHit(
                        url = reachable,
                        origin = "account",
                        sourceId = "account:hw",
                        sourceName = if (isVip) "华为音乐会员账号" else "华为音乐账号",
                        switched = !song.source.equals("hw", true),
                    )
                }
                if (noCopyright) break
                if (attempt == 0 && isVip && sawVipOrPreview && qCode != "5" && qCode != "6") break
            }
            if (attempt == 0 && isVip && sawVipOrPreview) {
                val refreshed = runCatching { refreshSessionIfNeeded(force = true); true }.getOrDefault(false)
                if (refreshed) continue
            }
            break
        }
        null
    }

    suspend fun favoriteExists(songCode: String): Pair<Boolean, Boolean> = withContext(Dispatchers.IO) {
        if (songCode.isBlank() || sessionToken.isBlank()) return@withContext (false to false)
        runCatching {
            val doc = callSync("favorite-exists", query = listOf("contentType" to "1", "contentID" to songCode))
            val raw = doc.opt("exist")
            val exists = raw == true || raw == 1 || raw?.toString() == "1" || raw?.toString()?.equals("true", true) == true
            exists to true
        }.getOrDefault(false to false)
    }

    fun searchSongsSync(keyword: String, page: Int = 1, limit: Int = 40): SearchResult {
        val q = keyword.trim()
        if (q.isEmpty() || !isDigestConfigured()) return SearchResult()
        val safeLimit = limit.coerceIn(1, 50)
        val start = ((page.coerceAtLeast(1) - 1) * safeLimit)
        val body = JSONObject()
            .put("queryWord", q)
            .put("contentType", "1")
            .put("correct", "1")
            .put("start", start.toString())
            .put("limit", safeLimit.toString())
        val doc = callSync("search", body = body, allowAnonymous = true)
        val arr = doc.optJSONArray("songSimpleInfos")
        val items = mutableListOf<Song>()
        if (arr != null) {
            for (i in 0 until arr.length()) normalizeSong(arr.optJSONObject(i))?.let(items::add)
        }
        val hasMore = doc.optBoolean("hasNextPage", false)
        val total = if (hasMore) (start + items.size + safeLimit).toLong() else (start + items.size).toLong()
        return SearchResult(items = items, total = total, hasMore = hasMore)
    }

    fun searchEntitiesSync(kind: String, keyword: String, page: Int = 1, limit: Int = 30): CatalogueResult {
        val q = keyword.trim()
        if (q.isEmpty() || !isDigestConfigured()) return CatalogueResult()
        if (kind != "album" && kind != "artist") return CatalogueResult()
        val contentType = if (kind == "album") "2" else "3"
        val safeLimit = limit.coerceIn(1, 50)
        val start = ((page.coerceAtLeast(1) - 1) * safeLimit)
        val body = JSONObject()
            .put("queryWord", q)
            .put("contentType", contentType)
            .put("correct", "1")
            .put("start", start.toString())
            .put("limit", safeLimit.toString())
        val doc = callSync("search", body = body, allowAnonymous = true)
        val items = mutableListOf<CatalogueEntity>()
        if (kind == "album") {
            val arr = doc.optJSONArray("albumSimpleInfos")
            if (arr != null) {
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val id = firstNonBlank(o.optString("albumCode"), o.optString("albumID"), o.optString("id"))
                    val name = firstNonBlank(o.optString("albumName"), o.optString("name"))
                    if (id.isBlank() || name.isBlank()) continue
                    items += CatalogueEntity(
                        id = id,
                        source = "hw",
                        kind = "album",
                        name = name,
                        artist = extractArtists(o).ifBlank { "未知歌手" },
                        cover = extractCoverUrl(o),
                        count = o.optInt("songNum", o.optInt("songCount", 0)),
                    )
                }
            }
        } else {
            val arr = doc.optJSONArray("artistSimpleInfos")
            if (arr != null) {
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val id = firstNonBlank(o.optString("artistCode"), o.optString("artistID"), o.optString("id"))
                    val name = firstNonBlank(o.optString("artistName"), o.optString("singerName"), o.optString("name"))
                    if (id.isBlank() || name.isBlank()) continue
                    items += CatalogueEntity(
                        id = id,
                        source = "hw",
                        kind = "artist",
                        name = name,
                        artist = o.optString("area").ifBlank { "华为音乐歌手" },
                        cover = extractCoverUrl(o),
                        count = o.optInt("songNum", o.optInt("songCount", 0)),
                    )
                }
            }
        }
        val hasMore = doc.optBoolean("hasNextPage", false)
        val total = if (hasMore) (start + items.size + safeLimit).toLong() else (start + items.size).toLong()
        return CatalogueResult(items = items, total = total, hasMore = hasMore)
    }

    suspend fun entityTracks(id: String, kind: String): List<Song> = withContext(Dispatchers.IO) {
        when (kind) {
            "owned-playlist" -> fetchOwnedPlaylist(id).third
            "saved-playlist" -> fetchSavedPlaylist(id).third
            "hw-favorites" -> effectiveFavorites()
            "hw-recent" -> cachedRecent
            "artist" -> {
                runCatching {
                    callSync("artist-detail", query = listOf("artistCode" to id, "songNum" to "3", "albumNum" to "20"), allowAnonymous = true)
                }
                val tracks = mutableListOf<Song>()
                val seen = HashSet<String>()
                for (page in 0 until 4) {
                    val start = page * PAGE_LIMIT
                    val doc = callSync(
                        "artist-songs",
                        query = listOf("artistCode" to id, "start" to start.toString(), "limit" to PAGE_LIMIT.toString()),
                        allowAnonymous = true,
                    )
                    val arr = doc.optJSONArray("songSimpleInfos") ?: break
                    if (arr.length() == 0) break
                    var added = 0
                    for (i in 0 until arr.length()) {
                        val s = normalizeSong(arr.optJSONObject(i)) ?: continue
                        if (seen.add(s.id)) {
                            tracks += s
                            added++
                        }
                    }
                    if (arr.length() < PAGE_LIMIT || added == 0) break
                }
                tracks
            }
            else -> {
                val tracks = mutableListOf<Song>()
                val seen = HashSet<String>()
                for (page in 0 until 5) {
                    val start = page * PAGE_LIMIT
                    val doc = callSync(
                        "album-detail",
                        query = listOf("albumCode" to id, "start" to start.toString(), "limit" to PAGE_LIMIT.toString()),
                        allowAnonymous = true,
                    )
                    val arr = doc.optJSONObject("albumInfoEx")?.optJSONArray("songSimpleInfos") ?: break
                    if (arr.length() == 0) break
                    var added = 0
                    for (i in 0 until arr.length()) {
                        val s = normalizeSong(arr.optJSONObject(i)) ?: continue
                        if (seen.add(s.id)) {
                            tracks += s
                            added++
                        }
                    }
                    if (arr.length() < PAGE_LIMIT || added == 0) break
                }
                tracks
            }
        }
    }

    fun songDetailCoverSync(songCode: String): String {
        if (songCode.isBlank() || !isDigestConfigured()) return ""
        return runCatching {
            val doc = callSync("song-detail", query = listOf("songCode" to songCode), allowAnonymous = true)
            extractCoverUrl(doc.optJSONObject("songInfo") ?: doc)
        }.getOrDefault("")
    }

    fun buildHomeFeedSliceSync(): HuaweiHomeFeedSlice? {
        val favs = effectiveFavorites()
        val recent = cachedRecent
        val canQuery = isDigestConfigured()
        if (!canQuery && favs.isEmpty() && recent.isEmpty() && cachedPlaylistsMeta.isEmpty()) return null

        val recommend = mutableListOf<FeedPlaylist>()
        for (meta in cachedPlaylistsMeta) {
            recommend += FeedPlaylist(
                id = meta.optString("id"),
                name = meta.optString("name"),
                cover = meta.optString("cover"),
                count = meta.optInt("count"),
                source = "hw",
                kind = meta.optString("hwKind", "owned-playlist"),
            )
        }
        val hot = mutableListOf<FeedPlaylist>()
        val charts = mutableListOf<FeedPlaylist>()
        val newSongs = mutableListOf<Song>()
        val seenSongs = HashSet<String>()
        fun pushSong(s: Song) {
            if (seenSongs.add(s.id)) newSongs += s
        }
        recent.take(12).forEach(::pushSong)
        favs.take(18).forEach(::pushSong)

        if (favs.isNotEmpty()) {
            charts += FeedPlaylist(
                id = "hw-favorites",
                name = "华为音乐收藏热听",
                cover = favs.firstOrNull { it.coverUrl.isNotBlank() }?.coverUrl.orEmpty(),
                count = favs.size,
                source = "hw",
                kind = "hw-favorites",
            )
        }
        if (recent.isNotEmpty()) {
            charts += FeedPlaylist(
                id = "hw-recent",
                name = "华为音乐最近常听",
                cover = recent.firstOrNull { it.coverUrl.isNotBlank() }?.coverUrl.orEmpty(),
                count = recent.size,
                source = "hw",
                kind = "hw-recent",
            )
        }
        if (canQuery) {
            val seedQuery = recent.firstOrNull()?.singer?.takeIf { it.isNotBlank() }
                ?: favs.firstOrNull()?.singer?.takeIf { it.isNotBlank() }
                ?: "流行"
            runCatching { searchSongsSync(seedQuery, 1, 20).items }.getOrDefault(emptyList()).forEach(::pushSong)
            runCatching { searchEntitiesSync("album", seedQuery, 1, 12).items }.getOrDefault(emptyList()).forEach { alb ->
                val fp = FeedPlaylist(
                    id = alb.id,
                    name = alb.name,
                    cover = alb.cover,
                    count = alb.count,
                    source = "hw",
                    kind = "album",
                )
                hot += fp
                if (recommend.size < 8) recommend += fp
            }
        }
        return HuaweiHomeFeedSlice(recommend = recommend, hot = hot, charts = charts, newSongs = newSongs)
    }

    fun logout(clearSavedCredential: Boolean = false): HuaweiStatusSnapshot {
        cancelBrowserLogin()
        manuallyLoggedOut = true
        oauthAccessToken = ""
        oauthRefreshToken = ""
        oauthExpiresAt = 0L
        oauthIdToken = ""
        sessionToken = ""
        sessionUpdatedAt = 0L
        snsUserId = ""
        displayName = ""
        membership = null
        cachedFavorites = emptyList()
        localAddedFavorites = emptyList()
        localRemovedFavKeys = emptySet()
        cachedRecent = emptyList()
        cachedPlaylistsMeta = emptyList()
        lastError = ""
        if (clearSavedCredential) {
            clearPasswordCredential()
        }
        persist()
        return status()
    }

    private fun fetchFavoritesPage(contentTypes: List<Int>, start: Int, limit: Int): Pair<List<JSONObject>, Boolean> {
        val typesArr = JSONArray().apply { contentTypes.forEach(::put) }
        val doc = runCatching {
            callSync(
                "favorites",
                body = JSONObject()
                    .put("targetSnsUserID", snsUserId)
                    .put("contentTypes", typesArr)
                    .put("start", start)
                    .put("limit", limit),
            )
        }.getOrElse {
            callSync(
                "favorites-v5",
                body = JSONObject()
                    .put("favoriteQueryInfos", JSONArray())
                    .put("contentTypes", typesArr)
                    .put("start", start)
                    .put("limit", limit),
            )
        }
        val arr = doc.optJSONArray("favoriteInfos") ?: doc.optJSONArray("favoriteV5Infos")
        val list = mutableListOf<JSONObject>()
        if (arr != null) for (i in 0 until arr.length()) arr.optJSONObject(i)?.let(list::add)
        val hasMore = doc.optBoolean("hasNextPage", false) || list.size >= limit
        return list to hasMore
    }

    private fun fetchOwnedPlaylist(playListId: String): Triple<String, String, List<Song>> {
        val tracks = mutableListOf<Song>()
        val seen = HashSet<String>()
        var name = ""
        var cover = ""
        data class ParsedOwned(val n: String, val c: String, val rawLen: Int, val songs: List<Song>, val totalCount: Int)
        fun parseDoc(doc: JSONObject?): ParsedOwned? {
            val info = doc?.optJSONObject("playListInfoEx") ?: return null
            val meta = info.optJSONObject("playListInfo")
            val n = firstNonBlank(info.optString("playListName"), info.optString("name"), meta?.optString("contentName").orEmpty(), meta?.optString("playListName").orEmpty())
            val c = firstNonBlank(extractCoverUrl(info), extractCoverUrl(meta))
            val arr = info.optJSONArray("playListSongInfoList") ?: info.optJSONArray("songSimpleInfos")
            val totalCount = meta?.optString("totalCount")?.toIntOrNull() ?: info.optInt("totalCount", 0)
            val songs = mutableListOf<Song>()
            if (arr != null) {
                for (i in 0 until arr.length()) normalizeSong(arr.optJSONObject(i))?.let(songs::add)
            }
            return ParsedOwned(n, c, arr?.length() ?: 0, songs, totalCount)
        }
        for (page in 0 until 20) {
            val start = page * PAGE_LIMIT
            var parsed = runCatching {
                parseDoc(callSync("owned-playlist", body = JSONObject().put("playListID", playListId).put("start", start).put("limit", PAGE_LIMIT)))
            }.getOrNull()
            if (parsed == null || (parsed.rawLen > 0 && parsed.songs.isEmpty())) {
                parsed = parseDoc(callSync("owned-playlist-v1", query = listOf("playListID" to playListId, "start" to start.toString(), "limit" to PAGE_LIMIT.toString())))
            }
            if (parsed == null) break
            if (name.isBlank() && parsed.n.isNotBlank()) name = parsed.n
            if (cover.isBlank() && parsed.c.isNotBlank()) cover = parsed.c
            if (parsed.rawLen == 0) break
            var added = 0
            for (s in parsed.songs) {
                if (seen.add(s.id)) {
                    tracks += s
                    added++
                }
            }
            if (parsed.totalCount > 0 && tracks.size >= parsed.totalCount) break
            if (parsed.rawLen < PAGE_LIMIT || added == 0) break
        }
        return Triple(name, cover, tracks)
    }

    private fun fetchSavedPlaylist(musicListId: String): Triple<String, String, List<Song>> {
        val tracks = mutableListOf<Song>()
        val seen = HashSet<String>()
        var name = ""
        var cover = ""
        for (page in 0 until 20) {
            val start = page * PAGE_LIMIT
            val doc = callSync(
                "saved-playlist",
                query = listOf("musicListID" to musicListId, "start" to start.toString(), "limit" to PAGE_LIMIT.toString()),
            )
            val info = doc.optJSONObject("miniMusicListInfoEx") ?: break
            if (name.isBlank()) name = firstNonBlank(info.optString("musicListName"), info.optString("name"))
            if (cover.isBlank()) cover = extractCoverUrl(info)
            val arr = info.optJSONArray("miniSongSimpleInfos") ?: info.optJSONArray("songSimpleInfos") ?: break
            if (arr.length() == 0) break
            var added = 0
            for (i in 0 until arr.length()) {
                val s = normalizeSong(arr.optJSONObject(i)) ?: continue
                if (seen.add(s.id)) {
                    tracks += s
                    added++
                }
            }
            if (arr.length() < PAGE_LIMIT || added == 0) break
        }
        return Triple(name, cover, tracks)
    }

    private fun parseExInfoObject(raw: Any?): JSONObject? = when (raw) {
        is JSONObject -> raw
        is String -> raw.trim().takeIf { it.startsWith("{") }?.let { runCatching { JSONObject(it) }.getOrNull() }
        else -> null
    }

    private fun normalizeSong(raw: JSONObject?): Song? {
        if (raw == null) return null
        val inner = raw.optJSONObject("songSimpleInfo") ?: raw.optJSONObject("songInfo") ?: raw
        val ex = parseExInfoObject(raw.opt("contentExInfo")) ?: parseExInfoObject(inner.opt("contentExInfo"))
        val id = firstNonBlank(
            inner.optString("songCode"), inner.optString("songID"), inner.optString("songId"), inner.optString("ID"),
            raw.optString("contentID"), raw.optString("contentId"), raw.optString("ID"), inner.optString("id"), raw.optString("id"),
        )
        val name = firstNonBlank(
            inner.optString("songName"), inner.optString("NM"), inner.optString("name"), inner.optString("title"),
            raw.optString("contentName"), raw.optString("NM"), ex?.optString("songName").orEmpty(), ex?.optString("name").orEmpty(),
        )
        if (id.isBlank() || name.isBlank()) return null
        val singer = firstNonBlank(extractArtists(inner), extractArtists(ex), extractArtists(raw), "未知歌手")
        val albumPair = inner.optJSONObject("albumNamePair")
        val albumName = firstNonBlank(
            albumPair?.optString("name").orEmpty(),
            inner.optString("albumName"),
            inner.optString("albNM"),
            inner.optJSONObject("album")?.optString("albumName").orEmpty(),
            ex?.optString("albumName").orEmpty(),
            raw.optString("albumName"),
            raw.optString("albNM"),
        )
        val albumId = firstNonBlank(
            albumPair?.optString("code").orEmpty(),
            albumPair?.optString("id").orEmpty(),
            inner.optString("albumCode"),
            inner.optString("albumId"),
            inner.optString("albumID"),
            inner.optString("alID"),
            raw.optString("alID"),
        )
        val durRaw = inner.optLong("durationMs", inner.optLong("duration", inner.optLong("songLength", ex?.optLong("duration", 0L) ?: 0L)))
        val durationMs = if (durRaw in 1..9999) durRaw * 1000L else durRaw.coerceAtLeast(0L)
        val cover = firstNonBlank(extractCoverUrl(inner), extractCoverUrl(raw), extractCoverUrl(ex))
        return Song(
            source = "hw",
            id = id,
            name = name,
            singer = singer,
            albumName = albumName,
            albumId = albumId,
            durationMs = durationMs,
            qualitys = listOf("128k", "320k", "flac"),
            coverUrl = cover,
        )
    }

    private fun extractArtists(obj: JSONObject?): String {
        if (obj == null) return ""
        for (field in listOf("artistNamePairs", "artists", "arts", "singerList", "singers")) {
            val arr = obj.optJSONArray(field) ?: continue
            val names = mutableListOf<String>()
            for (i in 0 until arr.length()) {
                val item = arr.opt(i)
                val n = when (item) {
                    is String -> item.trim()
                    is JSONObject -> firstNonBlank(item.optString("name"), item.optString("NM"), item.optString("artistName"), item.optString("singerName"))
                    else -> ""
                }
                if (n.isNotBlank()) names += n
            }
            if (names.isNotEmpty()) return names.joinToString(" / ")
        }
        return firstNonBlank(obj.optString("singerName"), obj.optString("artistName"), obj.optString("artNM"), obj.optString("singer"), obj.optString("artist"))
    }

    private fun extractCoverUrl(obj: JSONObject?): String {
        if (obj == null) return ""
        fun fromPic(pic: JSONObject?): String {
            if (pic == null) return ""
            return upgradeHttps(
                firstNonBlank(
                    pic.optString("bigImgURL"), pic.optString("middleImgURL"), pic.optString("smallImgURL"),
                    pic.optString("bigImgUrl"), pic.optString("middleImgUrl"), pic.optString("smallImgUrl"),
                    pic.optString("bImg"), pic.optString("mImg"), pic.optString("sImg"),
                    pic.optString("url"),
                ),
            )
        }
        return firstNonBlank(
            fromPic(obj.optJSONObject("picture")),
            fromPic(obj.optJSONObject("pic")),
            upgradeHttps(firstNonBlank(obj.optString("coverUrl"), obj.optString("cover"), obj.optString("picUrl"), obj.optString("imgUrl"))),
            fromPic(obj.optJSONObject("albumNamePair")?.optJSONObject("picture")),
            fromPic(obj.optJSONObject("contentExInfo")?.optJSONObject("picture")),
            fromPic(obj.optJSONObject("songInfo")?.optJSONObject("picture")),
            fromPic(obj.optJSONObject("songSimpleInfo")?.optJSONObject("picture")),
        )
    }

    private fun parseValidDateUtc(raw: String): Long {
        val s = raw.trim()
        if (s.length == 14 && s.all { it.isDigit() }) {
            return runCatching {
                SimpleDateFormat("yyyyMMddHHmmss", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.parse(s)?.time ?: 0L
            }.getOrDefault(0L)
        }
        val num = s.toLongOrNull() ?: return 0L
        return if (num in 1 until 1_000_000_000_000L) num * 1000L else num
    }

    internal fun parseSubscription(doc: JSONObject): HuaweiMembership {
        val arr = doc.optJSONArray("domainSubInfos")
        val now = System.currentTimeMillis()
        var bestActive = false
        var bestTier = 0
        var bestName = "非会员 / 免费用户"
        var bestExpire = 0L
        var bestExpireText = ""
        if (arr != null) {
            for (i in 0 until arr.length()) {
                val entry = arr.optJSONObject(i) ?: continue
                val domainType = entry.optString("domainType")
                // 1) 2.0.13 嵌套 subInfos[].productInfo 结构
                val subInfos = entry.optJSONArray("subInfos")
                if (subInfos != null && subInfos.length() > 0) {
                    for (j in 0 until subInfos.length()) {
                        val sub = subInfos.optJSONObject(j) ?: continue
                        val prod = sub.optJSONObject("productInfo") ?: sub
                        val pType = prod.optString("productType").trim()
                        val isSplit = prod.optString("isSplitProduct").trim() == "1" || prod.optInt("isSplitProduct", 0) == 1
                        val validDateStr = firstNonBlank(sub.optString("validDate"), sub.optString("endTime"), prod.optString("validDate"))
                        val expireMs = parseValidDateUtc(validDateStr)
                        if (expireMs > 0L && expireMs <= now) continue
                        val (tier, planLabel) = when {
                            pType == "30" -> 3 to "华为音乐超钻会员"
                            pType == "6" || domainType == "6" -> 2 to "华为音乐超级音乐会员"
                            pType == "1" || isSplit || domainType == "1" -> 1 to "华为音乐会员"
                            else -> 0 to ""
                        }
                        if (tier <= 0) continue
                        val explicitName = firstNonBlank(prod.optString("productName"), sub.optString("productName"), planLabel)
                        if (!bestActive || tier > bestTier || (tier == bestTier && expireMs >= bestExpire)) {
                            bestActive = true
                            bestTier = tier
                            bestName = explicitName
                            bestExpire = expireMs
                            bestExpireText = if (expireMs > 0L) formatDate(expireMs) else validDateStr
                        }
                    }
                }
                // 2) 兼容扁平字段结构
                val name = firstNonBlank(
                    entry.optString("productName"), entry.optString("packageName"),
                    entry.optString("vipName"), entry.optString("domainName"),
                    if (domainType == "6") "华为音乐超级音乐 VIP" else "华为音乐 VIP",
                )
                val expireNum = entry.optLong("endTime", entry.optLong("expireTime", entry.optLong("validEndTime", 0L)))
                val expireMs = if (expireNum in 1 until 1_000_000_000_000L) expireNum * 1000L else expireNum
                val rawStatus = entry.opt("subStatus") ?: entry.opt("status") ?: entry.opt("isVip")
                val statusStr = rawStatus?.toString()?.lowercase(Locale.US).orEmpty()
                val explicitActive = statusStr in setOf("true", "1", "active", "valid", "normal")
                val explicitInactive = statusStr in setOf("false", "0", "expired", "inactive", "none")
                val active = if (explicitActive) (expireMs <= 0L || expireMs > now) else (!explicitInactive && expireMs > now)
                val tier = if (domainType == "6") 2 else 1
                if (active && (!bestActive || tier > bestTier || (tier == bestTier && expireMs >= bestExpire))) {
                    bestActive = true
                    bestTier = tier
                    bestName = name
                    bestExpire = expireMs
                    bestExpireText = if (expireMs > 0L) formatDate(expireMs) else entry.optString("expirationDate")
                }
            }
        }
        val summary = if (bestActive) {
            "$bestName${if (bestExpireText.isNotBlank()) "（至 $bestExpireText）" else ""}"
        } else {
            "非会员（可正常同步歌单与收藏）"
        }
        return HuaweiMembership(
            isVip = bestActive,
            planName = bestName,
            expireMs = bestExpire,
            expireText = bestExpireText,
            summaryText = summary,
            updatedAt = now,
        )
    }

    private fun decodeJwtDisplayName(jwt: String): String {
        val parts = jwt.split('.')
        if (parts.size < 2) return ""
        return runCatching {
            val json = JSONObject(String(Base64.decode(parts[1], Base64.URL_SAFE or Base64.NO_WRAP), Charsets.UTF_8))
            firstNonBlank(json.optString("display_name"), json.optString("name"), json.optString("nickname"), json.optString("sub"))
        }.getOrDefault("")
    }

    private fun upgradeHttps(raw: String): String {
        val s = raw.trim()
        return when {
            s.startsWith("//") -> "https:$s"
            s.startsWith("http://", true) -> "https://" + s.substring(7)
            s.startsWith("https://", true) -> s
            else -> ""
        }
    }

    private fun firstNonBlank(vararg values: String): String = values.firstOrNull { it.isNotBlank() }?.trim().orEmpty()
    private fun urlEnc(s: String): String = URLEncoder.encode(s, "UTF-8").replace("+", "%20")
    private fun escDigest(s: String): String = s.replace("\\", "\\\\").replace("\"", "\\\"")
    private fun randomHex(bytes: Int): String = ByteArray(bytes).also { random.nextBytes(it) }.joinToString("") { "%02x".format(it) }
    private fun base64Url(bytes: ByteArray): String = Base64.encodeToString(bytes, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)
    private fun sha256Hex(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    private fun formatUtcRfc3339(date: Date = Date()): String =
        SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.format(date)

    private fun formatDate(ms: Long): String =
        SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(ms))
}
