@file:OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package com.lxlia.player.ui

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandHorizontally
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.shrinkHorizontally
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** 独立页顶栏统一的纯文字操作按钮（对齐鸿蒙 ButtonStyleMode.TEXTUAL）。 */
@Composable
internal fun SheetHeaderTextAction(
    label: String,
    color: Color = ACCENT,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    Text(
        text = label,
        fontSize = 15.sp,
        fontWeight = FontWeight.Medium,
        color = color.copy(alpha = if (enabled) 1f else 0.4f),
        maxLines = 1,
        modifier = Modifier
            .clip(RoundedCornerShape(10.dp))
            .pressDeform()
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 8.dp, vertical = 6.dp),
    )
}

/**
 * 音乐平台官方网页登录独立页（固定式大型毛玻璃独立页，遵循铁律四）：
 * - 独立 Composable + key(platform, sessionId)，不受宿主后台同步刷新干扰，零抖动；
 * - 重新登录时记录初始 Cookie 签名，杜绝旧 Cookie 瞬时误捕获自闭；
 * - WebView 渲染进程回收时展示页内重试，不再把用户强行踢出登录页。
 */
@Composable
private fun AccountWebLoginSheet(
    vm: AppViewModel,
    platform: String,
    sessionId: Int,
    relogin: Boolean,
    hwAutofill: Pair<String, String>?,
) {
    val title = "${accountPlatformName(platform)}官方网页登录"
    val entryUrl = remember(platform, sessionId) {
        when (platform) {
            "hw" -> runCatching { com.lxlia.player.lx.HuaweiMusicService.prepareBrowserAuthUrl() }.getOrDefault("")
            "tx" -> "https://y.qq.com/n/ryqq/profile"
            "wy" -> "https://music.163.com/#/login"
            "kg" -> "https://www.kugou.com/"
            "kw" -> "https://www.kuwo.cn/"
            else -> "https://www.kuwo.cn/"
        }
    }
    val cookieUrls = remember(platform) {
        when (platform) {
            "wy" -> listOf("https://music.163.com", "https://interface3.music.163.com")
            "tx" -> listOf("https://y.qq.com", "https://u.y.qq.com", "https://c.y.qq.com")
            "kg" -> listOf("https://www.kugou.com", "https://m.kugou.com", "https://vip.kugou.com")
            "kw" -> listOf("https://www.kuwo.cn", "https://m.kuwo.cn", "https://nplserver.kuwo.cn")
            else -> emptyList()
        }
    }

    fun readAndCheckCookies(): String? {
        if (platform == "hw") return null
        val cm = CookieManager.getInstance()
        val merged = LinkedHashMap<String, String>()
        for (u in cookieUrls) {
            val raw = cm.getCookie(u).orEmpty()
            merged.putAll(com.lxlia.player.lx.PlatformAccountsService.parseCookies(raw))
        }
        val ready = when (platform) {
            "wy" -> !merged["MUSIC_U"].isNullOrBlank()
            "tx" -> com.lxlia.player.lx.PlatformAccountsService.qqUinFromCookies(merged).isNotEmpty() &&
                com.lxlia.player.lx.PlatformAccountsService.qqPlaybackKeyFromCookies(merged).isNotEmpty()
            "kg" -> com.lxlia.player.lx.PlatformAccountsService.kugouUserIdFromCookies(merged).isNotEmpty() &&
                com.lxlia.player.lx.PlatformAccountsService.kugouTokenFromCookies(merged).isNotEmpty()
            "kw" -> com.lxlia.player.lx.PlatformAccountsService.kuwoUserIdFromCookies(merged).isNotEmpty() ||
                com.lxlia.player.lx.PlatformAccountsService.kuwoTokenFromCookies(merged).isNotEmpty()
            else -> false
        }
        if (!ready) return null
        return merged.entries.sortedBy { it.key }.joinToString("; ") { "${it.key}=${it.value}" }
    }

    val initialCookieSig = remember(platform, sessionId) { readAndCheckCookies().orEmpty() }
    var captured by remember(platform, sessionId) { mutableStateOf(false) }
    var renderCrashed by remember(platform, sessionId) { mutableStateOf(false) }
    var reloadSeq by remember(platform, sessionId) { mutableStateOf(0) }
    var hwHint by remember(platform, sessionId, hwAutofill) {
        mutableStateOf(
            when {
                platform == "hw" && hwAutofill != null -> "密码登录器已就绪，正在华为官方页面自动填充登录；如遇图形/短信安全验证请直接在下方完成。"
                platform == "hw" -> "完成华为账号登录后将自动捕获授权并同步歌单与会员。"
                else -> "完成登录后将自动捕获本机登录凭证、同步会员与歌单并关闭窗口。"
            },
        )
    }
    var webViewRef by remember(platform, sessionId) { mutableStateOf<WebView?>(null) }

    fun maybeCapture(manual: Boolean): Boolean {
        if (captured || platform == "hw") return false
        val ck = readAndCheckCookies() ?: return false
        if (!manual && relogin && initialCookieSig.isNotEmpty() && ck == initialCookieSig) {
            return false
        }
        captured = true
        vm.accountWebLoginPlatform = ""
        vm.huaweiWebLoginAutofill = null
        vm.loginPlatformAccountWithCookie(platform, ck)
        return true
    }

    if (platform != "hw") {
        LaunchedEffect(platform, sessionId) {
            while (!captured && vm.accountWebLoginPlatform == platform && vm.accountWebLoginSessionId == sessionId) {
                delay(1400)
                if (maybeCapture(false)) break
            }
        }
    } else if (hwAutofill != null) {
        LaunchedEffect(platform, sessionId, hwAutofill) {
            var attempts = 0
            while (!captured && vm.accountWebLoginPlatform == "hw" && vm.accountWebLoginSessionId == sessionId && attempts < 20) {
                delay(800)
                attempts++
                val wv = webViewRef ?: continue
                val u = wv.url.orEmpty()
                if (u.contains("huawei.", true) || u.contains("hicloud.", true)) {
                    wv.evaluateJavascript(
                        com.lxlia.player.lx.HuaweiMusicService.buildAutofillJs(hwAutofill.first, hwAutofill.second),
                    ) { res ->
                        val clean = res?.trim('"').orEmpty()
                        if (clean == "challenge") {
                            hwHint = "华为账号触发安全验证，请直接在下方官方页面完成验证后自动续登。"
                        } else if (clean == "invalid") {
                            hwHint = "华为账号或密码不正确，请核对后在页面输入或更新密码登录器。"
                        }
                    }
                }
            }
        }
    }

    val navBottom = if (vm.wide) 0.dp else WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    key("weblogin:$platform:$sessionId") {
        GlassSheet(
            onDismiss = {
                vm.accountWebLoginPlatform = ""
                vm.huaweiWebLoginAutofill = null
            },
            wide = vm.wide,
            large = true,
        ) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(start = 18.dp, end = 18.dp, top = 18.dp, bottom = navBottom + 16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(title, fontSize = 20.sp, fontWeight = FontWeight.Bold, color = TEXT, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(hwHint, fontSize = 12.sp, color = MUTED, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    }
                    if (platform == "hw") {
                        SheetHeaderTextAction("手动回调", color = MUTED) {
                            vm.accountWebLoginPlatform = ""
                            vm.huaweiWebLoginAutofill = null
                            vm.huaweiManualLoginOpen = true
                        }
                    } else {
                        SheetHeaderTextAction("Cookie", color = MUTED) {
                            vm.accountWebLoginPlatform = ""
                            vm.accountCookieLoginPlatform = platform
                        }
                        SheetHeaderTextAction("读取凭证", color = ACCENT) {
                            if (!maybeCapture(true)) {
                                vm.notify("尚未检测到完整登录凭证，请先在网页内完成登录", 2200)
                            }
                        }
                    }
                    SheetHeaderTextAction("关闭", color = MUTED) {
                        vm.accountWebLoginPlatform = ""
                        vm.huaweiWebLoginAutofill = null
                    }
                }

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f)
                        .clip(RoundedCornerShape(18.dp))
                        .background(if (renderCrashed) CARD_SURFACE else Color.White),
                    contentAlignment = Alignment.Center,
                ) {
                    if (renderCrashed) {
                        Column(
                            modifier = Modifier.padding(24.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            Text("登录页面渲染进程已回收", fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = TEXT)
                            Text("后台同步并发较高时系统可能回收网页进程，点击下方按钮即可直接重新加载。", fontSize = 12.sp, color = MUTED, textAlign = TextAlign.Center)
                            PillButton("重新加载登录页", filled = true) {
                                renderCrashed = false
                                reloadSeq++
                            }
                        }
                    } else {
                        key(platform, sessionId, reloadSeq) {
                            AndroidView(
                                modifier = Modifier.fillMaxSize(),
                                factory = { ctx ->
                                    WebView(ctx).apply {
                                        webViewRef = this
                                        settings.javaScriptEnabled = true
                                        settings.domStorageEnabled = true
                                        settings.useWideViewPort = true
                                        settings.loadWithOverviewMode = true
                                        if (platform != "hw") {
                                            settings.userAgentString = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
                                        }
                                        CookieManager.getInstance().setAcceptCookie(true)
                                        CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
                                        webViewClient = object : WebViewClient() {
                                            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                                                val u = request?.url?.toString().orEmpty()
                                                if (platform == "hw" && (u.startsWith("hms://", true) || u.contains("code="))) {
                                                    if (!captured) {
                                                        captured = true
                                                        vm.accountWebLoginPlatform = ""
                                                        vm.huaweiWebLoginAutofill = null
                                                        vm.completeHuaweiAuthInput(u)
                                                    }
                                                    return true
                                                }
                                                if (u.startsWith("http://") || u.startsWith("https://")) return false
                                                return true
                                            }
                                            override fun onPageFinished(view: WebView?, url: String?) {
                                                if (platform == "hw") {
                                                    val fill = hwAutofill
                                                    val curUrl = url.orEmpty()
                                                    if (fill != null && (curUrl.contains("huawei.", true) || curUrl.contains("hicloud.", true))) {
                                                        view?.evaluateJavascript(
                                                            com.lxlia.player.lx.HuaweiMusicService.buildAutofillJs(fill.first, fill.second),
                                                        ) { res ->
                                                            val clean = res?.trim('"').orEmpty()
                                                            if (clean == "challenge") {
                                                                hwHint = "华为账号触发安全验证，请直接在下方官方页面完成验证后自动续登。"
                                                            } else if (clean == "invalid") {
                                                                hwHint = "华为账号或密码不正确，请核对后在页面输入或更新密码登录器。"
                                                            }
                                                        }
                                                    }
                                                    return
                                                }
                                                maybeCapture(false)
                                            }
                                            override fun onRenderProcessGone(view: WebView?, detail: android.webkit.RenderProcessGoneDetail?): Boolean {
                                                if (!captured) renderCrashed = true
                                                return true
                                            }
                                        }
                                        if (entryUrl.isNotBlank()) loadUrl(entryUrl)
                                    }
                                },
                                onRelease = { view ->
                                    if (webViewRef === view) webViewRef = null
                                    runCatching {
                                        (view.parent as? android.view.ViewGroup)?.removeView(view)
                                        view.stopLoading()
                                        view.destroy()
                                    }
                                },
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun AppSheets(vm: AppViewModel) {
    if (vm.accountWebLoginPlatform.isNotEmpty()) {
        val platform = vm.accountWebLoginPlatform
        val sessionId = vm.accountWebLoginSessionId
        val relogin = vm.accountWebLoginRelogin
        val hwAutofill = if (platform == "hw") vm.huaweiWebLoginAutofill else null
        AccountWebLoginSheet(
            vm = vm,
            platform = platform,
            sessionId = sessionId,
            relogin = relogin,
            hwAutofill = hwAutofill,
        )
        return
    }
    if (vm.huaweiPasswordLoginOpen) {
        val st = vm.huaweiStatus
        var accountDraft by remember { mutableStateOf("") }
        var passwordDraft by remember { mutableStateOf("") }
        var showPassword by remember { mutableStateOf(false) }
        var rememberCred by remember { mutableStateOf(if (st.hasSavedCredential) st.autoReloginEnabled else true) }
        GlassDialog(onDismiss = { vm.huaweiPasswordLoginOpen = false }) {
            Text("华为音乐密码登录器", fontSize = 20.sp, fontWeight = FontWeight.SemiBold, color = TEXT)
            Text(
                if (st.hasSavedCredential) {
                    "已通过 Android Keystore 加密记住华为账号（${st.savedAccountMasked}）。留空可直接一键续登，重新输入将覆盖原凭据。"
                } else {
                    "输入华为账号（手机号 / 邮箱）与密码，通过华为官方授权页自动登录；开启记住后采用 Android Keystore AES-256 仅在本机加密保存，会话超时时自动尝试无感续登。"
                },
                fontSize = 12.sp,
                color = MUTED,
                lineHeight = 17.sp,
            )
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(INPUT_BG)
                    .padding(horizontal = 12.dp, vertical = 11.dp),
            ) {
                if (accountDraft.isEmpty()) {
                    Text(
                        if (st.hasSavedCredential) "已保存：${st.savedAccountMasked}（留空沿用）" else "华为账号（手机号 / 邮箱）",
                        fontSize = 13.sp,
                        color = MUTED,
                    )
                }
                BasicTextField(
                    value = accountDraft,
                    onValueChange = { accountDraft = it },
                    textStyle = TextStyle(color = TEXT, fontSize = 14.sp),
                    cursorBrush = SolidColor(ACCENT),
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(INPUT_BG)
                    .padding(horizontal = 12.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Box(Modifier.weight(1f)) {
                    if (passwordDraft.isEmpty()) {
                        Text(
                            if (st.hasSavedCredential) "留空沿用已加密密码，或输入新密码" else "华为账号密码",
                            fontSize = 13.sp,
                            color = MUTED,
                        )
                    }
                    BasicTextField(
                        value = passwordDraft,
                        onValueChange = { passwordDraft = it },
                        textStyle = TextStyle(color = TEXT, fontSize = 14.sp),
                        cursorBrush = SolidColor(ACCENT),
                        singleLine = true,
                        visualTransformation = if (showPassword) VisualTransformation.None else PasswordVisualTransformation(),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                Text(
                    if (showPassword) "隐藏" else "显示",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = ACCENT,
                    modifier = Modifier.clickable { showPassword = !showPassword }.padding(horizontal = 4.dp, vertical = 2.dp),
                )
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .clickable { rememberCred = !rememberCred }
                    .padding(vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                GlassSwitch(checked = rememberCred, onCheckedChange = { rememberCred = it })
                Text(
                    "本机加密记住账号密码，掉线自动无感续登（触发安全验证时交由你确认）",
                    fontSize = 12.sp,
                    color = TEXT,
                    lineHeight = 16.sp,
                    modifier = Modifier.weight(1f),
                )
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
                SheetHeaderTextAction("取消", color = MUTED) { vm.huaweiPasswordLoginOpen = false }
                SheetHeaderTextAction(
                    if (st.hasSavedCredential) "登录 / 一键续登" else "登录并记住",
                    color = ACCENT,
                    enabled = st.hasSavedCredential || (accountDraft.isNotBlank() && passwordDraft.isNotEmpty()),
                ) {
                    if ((accountDraft.isNotBlank() && passwordDraft.isEmpty()) || (accountDraft.isEmpty() && passwordDraft.isNotEmpty())) {
                        vm.notify("更新凭据时请同时填写账号和密码，或全部留空沿用已存凭据", 2400)
                    } else {
                        vm.startHuaweiPasswordLogin(accountDraft, passwordDraft, rememberCred, rememberCred)
                    }
                }
            }
        }
        return
    }
    if (vm.accountCookieLoginPlatform.isNotEmpty()) {
        val platform = vm.accountCookieLoginPlatform
        val title = "${accountPlatformName(platform)} · Cookie 登录"
        val hint = when (platform) {
            "wy" -> "MUSIC_U=..."
            "tx" -> "uin=...; qm_keyst=..."
            "kg" -> "userid=...; token=..."
            "kw" -> "userid=...; websid=...; kw_token=..."
            else -> "Cookie..."
        }
        var draft by remember(platform) { mutableStateOf("") }
        GlassDialog(onDismiss = { vm.accountCookieLoginPlatform = "" }) {
            Text(title, fontSize = 20.sp, fontWeight = FontWeight.SemiBold, color = TEXT)
            Text("粘贴网页版登录 Cookie，仅保存于本机私有目录。", fontSize = 13.sp, color = MUTED)
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(INPUT_BG)
                    .padding(12.dp),
            ) {
                if (draft.isEmpty()) Text(hint, fontSize = 13.sp, color = MUTED)
                BasicTextField(
                    value = draft,
                    onValueChange = { draft = it },
                    textStyle = TextStyle(color = TEXT, fontSize = 13.sp),
                    cursorBrush = SolidColor(ACCENT),
                    modifier = Modifier.fillMaxWidth(),
                    minLines = 3,
                    maxLines = 5,
                )
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
                SheetHeaderTextAction("取消", color = MUTED) { vm.accountCookieLoginPlatform = "" }
                SheetHeaderTextAction("保存并登录", color = ACCENT, enabled = draft.isNotBlank()) {
                    val value = draft.trim()
                    vm.accountCookieLoginPlatform = ""
                    vm.loginPlatformAccountWithCookie(platform, value)
                }
            }
        }
        return
    }
    vm.huaweiFavoritePickerSong?.let { song ->
        val localLiked = vm.isLocalLiked(song)
        val loggedIn = vm.loggedInAccountPlatforms()
        GlassDialog(onDismiss = { vm.huaweiFavoritePickerSong = null }) {
            Text("选择收藏位置", fontSize = 21.sp, fontWeight = FontWeight.SemiBold, color = TEXT)
            Text(
                "${song.name} · ${song.singer}\n当前未开启「合并各平台收藏」，可分别添加到任意已登录平台（变更将双向同步云端）。",
                fontSize = 13.sp,
                color = MUTED,
                lineHeight = 18.sp,
            )
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(16.dp))
                    .background(CARD_SURFACE),
                verticalArrangement = Arrangement.spacedBy(1.dp),
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable {
                            vm.likeLocalDirect(song, silent = false)
                        }
                        .padding(horizontal = 16.dp, vertical = 13.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    AssetIcon("ic_src_lm.png", size = 24.dp, tint = null, systemSymbol = false)
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text("LxMine · 我的收藏", fontSize = 15.sp, fontWeight = FontWeight.Medium, color = TEXT)
                        Text(if (localLiked) "当前已收藏在本机" else "点击添加到本地「我的收藏」", fontSize = 12.sp, color = MUTED)
                    }
                    Text(if (localLiked) "移出" else "收藏", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = if (localLiked) MUTED else ACCENT)
                }
                for (p in loggedIn) {
                    val pLiked = vm.isSongLikedOnPlatform(song, p)
                    val pName = accountPlatformName(p)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                vm.togglePlatformFavoriteBidirectional(p, song, forceWant = !pLiked, silent = false)
                            }
                            .padding(horizontal = 16.dp, vertical = 13.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        AssetIcon(accountPlatformIcon(p), size = 24.dp, tint = null, systemSymbol = false)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(accountPlatformFavName(p), fontSize = 15.sp, fontWeight = FontWeight.Medium, color = TEXT)
                            Text(
                                if (pLiked) "已在${pName}收藏中 · 点击移出并同步云端" else "添加到${pName}并双向同步云端",
                                fontSize = 12.sp,
                                color = MUTED,
                            )
                        }
                        Text(if (pLiked) "移出" else "收藏", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = if (pLiked) MUTED else ACCENT)
                    }
                }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
                val allDone = localLiked && loggedIn.all { vm.isSongLikedOnPlatform(song, it) }
                if (!allDone) {
                    SheetHeaderTextAction("全部收藏", color = ACCENT) {
                        if (!localLiked) vm.likeLocalDirect(song, silent = true)
                        for (p in loggedIn) {
                            if (!vm.isSongLikedOnPlatform(song, p)) {
                                vm.togglePlatformFavoriteBidirectional(p, song, forceWant = true, silent = true)
                            }
                        }
                        vm.notify("已全部收藏并触发平台云端双向同步", 2000)
                        vm.huaweiFavoritePickerSong = null
                    }
                }
                SheetHeaderTextAction("完成", color = MUTED) { vm.huaweiFavoritePickerSong = null }
            }
        }
        return
    }
    if (vm.huaweiManualLoginOpen) {
        var tokenDraft by remember { mutableStateOf("") }
        GlassDialog(onDismiss = { vm.huaweiManualLoginOpen = false }) {
            Text("手动回调 / 令牌登录", fontSize = 21.sp, fontWeight = FontWeight.SemiBold, color = TEXT)
            Text(
                "可粘贴浏览器授权跳转后的完整回调链接（包含 code=...），或粘贴合法获得的 HMS OAuth Access Token。",
                fontSize = 13.sp,
                color = MUTED,
                lineHeight = 18.sp,
            )
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(INPUT_BG)
                    .padding(12.dp),
            ) {
                if (tokenDraft.isEmpty()) {
                    Text("lxmine://huawei-auth?code=...&state=... 或 Access Token", fontSize = 13.sp, color = MUTED)
                }
                BasicTextField(
                    value = tokenDraft,
                    onValueChange = { tokenDraft = it },
                    textStyle = TextStyle(color = TEXT, fontSize = 13.sp),
                    cursorBrush = SolidColor(ACCENT),
                    modifier = Modifier.fillMaxWidth(),
                    minLines = 3,
                    maxLines = 5,
                )
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
                SheetHeaderTextAction("取消", color = MUTED) { vm.huaweiManualLoginOpen = false }
                SheetHeaderTextAction("完成登录", color = ACCENT, enabled = tokenDraft.isNotBlank()) {
                    val value = tokenDraft.trim()
                    vm.huaweiManualLoginOpen = false
                    vm.completeHuaweiAuthInput(value)
                }
            }
        }
        return
    }
    if (vm.sourceImportReport.isNotEmpty()) {
        GlassDialog(onDismiss = { vm.sourceImportReport = "" }) {
            Text("音源导入结果", fontSize = 22.sp, fontWeight = FontWeight.SemiBold, color = TEXT)
            Text(
                vm.sourceImportReport,
                fontSize = 14.sp,
                color = TEXT,
                modifier = Modifier.fillMaxWidth().weight(1f, fill = false).verticalScroll(rememberScrollState()),
            )
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                SheetHeaderTextAction("完成", color = ACCENT) { vm.sourceImportReport = "" }
            }
        }
        return
    }
    vm.pendingDeletePlaylist?.let { playlist ->
        ConfirmRemovalDialog(
            title = "删除歌单",
            message = "删除「${playlist.name}」？",
            confirmLabel = "删除",
            onDismiss = { vm.pendingDeletePlaylist = null },
            onConfirm = { vm.confirmDeletePlaylist() },
        )
        return
    }
    vm.pendingRemoveSource?.let { source ->
        ConfirmRemovalDialog(
            title = "移除音源",
            message = "移除「${source.name}」？",
            confirmLabel = "移除",
            onDismiss = { vm.pendingRemoveSource = null },
            onConfirm = { vm.confirmRemoveSource() },
        )
        return
    }
    vm.pendingRemoveTrusted?.let { item ->
        ConfirmRemovalDialog(
            title = "移出信任圈",
            message = "确定将「${item.name}」移出设备信任圈吗？移出后双方将无法手动发送或自动同步数据。",
            confirmLabel = "确认移出",
            onDismiss = { vm.pendingRemoveTrusted = null },
            onConfirm = { vm.confirmRemoveTrustedDevice() },
        )
        return
    }
    if (vm.pendingClearRecent) {
        ConfirmRemovalDialog(
            title = "清空最近播放",
            message = "确定清空全部 ${vm.recentSongs.size} 条最近播放记录？",
            confirmLabel = "清空",
            onDismiss = { vm.pendingClearRecent = false },
            onConfirm = { vm.confirmClearRecentSongs() },
        )
        return
    }
    val navBottom = if (vm.wide) 0.dp else WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    if (vm.moreSubSheet.isNotEmpty()) {
        val sub = vm.moreSubSheet
        val subLarge = sub == "音效"
        key("sub:$sub") {
            GlassSheet(onDismiss = { vm.moreSubSheet = "" }, wide = vm.wide, large = subLarge) {
                if (subLarge) {
                    FixedSheetScrollScaffold(
                        headerBlurHeight = 86f,
                        header = {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(start = 24.dp, end = 20.dp, top = 20.dp, bottom = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text("音效", fontSize = 24.sp, fontWeight = FontWeight.Bold, color = TEXT, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    Text(com.lxlia.player.audio.AudioFxPresets.summary(vm.audioFx), fontSize = 12.sp, color = ACCENT, maxLines = 1)
                                }
                                SheetHeaderTextAction("完成", color = ACCENT) { vm.moreSubSheet = "" }
                            }
                        },
                    ) {
                        PlayerAudioFxSheetContent(
                            vm = vm,
                            topPadding = 86.dp,
                            bottomPadding = navBottom + 28.dp,
                        )
                    }
                } else {
                    val sleepStatus = when (vm.sleepMode) {
                        "off" -> "当前未开启定时关闭"
                        "song" -> "将在本首歌曲播放完成后自动暂停"
                        else -> "倒计时剩余：${vm.sleepRemainingText.ifEmpty { "已开启" }}"
                    }
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(start = 24.dp, end = 24.dp, top = 20.dp, bottom = 24.dp),
                        verticalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                Text("定时关闭", fontSize = 24.sp, fontWeight = FontWeight.Bold, color = TEXT, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text(sleepStatus, fontSize = 12.sp, color = if (vm.sleepMode != "off") ACCENT else MUTED, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                            SheetHeaderTextAction("完成", color = ACCENT) { vm.moreSubSheet = "" }
                        }
                        PlayerSleepTimerSheetContent(vm, Modifier.weight(1f, fill = false))
                    }
                }
            }
        }
        return
    }
    if (!vm.showSheet) {
        return
    }
    val largeSheet = vm.sheet == "播放队列" || vm.sheet == "更多" || vm.sheet == "耳返监听" || vm.sheet == "自组声场" || vm.sheet == "添加到歌单"
    key("main:${vm.sheet}") {
        GlassSheet(
            onDismiss = {
                val ret = if (vm.sheet == "添加到歌单" || vm.sheet == "自组声场") vm.returnSheetAfterSub else ""
                vm.closeSheet()
                if (ret.isNotEmpty()) vm.openSheet(ret)
            },
            wide = vm.wide,
            large = largeSheet,
        ) {
            if (largeSheet) {
                FixedSheetScrollScaffold(
                    headerBlurHeight = if (vm.sheet == "自组声场" || vm.sheet == "添加到歌单") 90f else 76f,
                    header = {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(start = 20.dp, end = 16.dp, top = 20.dp, bottom = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            if (vm.sheet == "添加到歌单") {
                                val chosenPlat = vm.addToPlaylistPlatform
                                val targetSong = vm.addToPlaylistSong
                                AnimatedVisibility(
                                    visible = chosenPlat.isNotEmpty(),
                                    enter = fadeIn(tween(180)) + scaleIn(spring(dampingRatio = 0.84f, stiffness = 440f), initialScale = 0.72f) + expandHorizontally(spring(dampingRatio = 0.86f, stiffness = 440f)),
                                    exit = fadeOut(tween(140)) + scaleOut(tween(140), targetScale = 0.72f) + shrinkHorizontally(tween(160)),
                                ) {
                                    // 严格复用 PageHeader 同款 38dp 沉浸光感返回球
                                    MaterialIconButton(
                                        icon = "ic_back.svg",
                                        label = "返回选择平台",
                                        diameter = 38.dp,
                                        onClick = { vm.addToPlaylistPlatform = "" },
                                    )
                                }
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text(
                                        if (chosenPlat.isNotEmpty()) addToPlaylistPlatformName(chosenPlat) else "添加到歌单",
                                        fontSize = 21.sp,
                                        fontWeight = FontWeight.Bold,
                                        color = TEXT,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    val sub = if (chosenPlat.isNotEmpty()) {
                                        "选择要加入的歌单 · ${targetSong?.name.orEmpty()}"
                                    } else {
                                        val singer = targetSong?.singer?.takeIf { it.isNotBlank() }?.let { " - $it" }.orEmpty()
                                        "先选择平台 · ${targetSong?.name.orEmpty()}$singer"
                                    }
                                    Text(sub, fontSize = 12.sp, color = MUTED, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                }
                                SheetHeaderTextAction("关闭", color = MUTED) {
                                    val ret = vm.returnSheetAfterSub
                                    vm.closeSheet()
                                    if (ret.isNotEmpty()) vm.openSheet(ret)
                                }
                            } else if (vm.sheet == "自组声场") {
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    ) {
                                        Text("自组声场", fontSize = 24.sp, fontWeight = FontWeight.Bold, color = TEXT, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                        Box(
                                            modifier = Modifier
                                                .clip(RoundedCornerShape(10.dp))
                                                .background(ACCENT.copy(alpha = 0.2f))
                                                .padding(horizontal = 8.dp, vertical = 3.dp),
                                        ) {
                                            Text("Beta", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = ACCENT)
                                        }
                                    }
                                    Text(vm.soundfieldSummary(), fontSize = 12.sp, color = ACCENT, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                }
                                val sfActive = vm.soundfieldActive()
                                val canCal = sfActive && !vm.soundfieldCalibrating
                                if (sfActive) {
                                    SheetHeaderTextAction(
                                        label = "自检对齐",
                                        color = TEXT,
                                        enabled = !vm.soundfieldCalibrating,
                                    ) { vm.recheckSoundfieldSync() }
                                }
                                SheetHeaderTextAction(
                                    label = if (vm.soundfieldCalibrating) "校准中…" else "一键校准",
                                    color = TEXT,
                                    enabled = canCal,
                                ) { vm.requestSoundfieldCalibration() }
                            } else {
                                Row(
                                    modifier = Modifier.weight(1f),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    Text(
                                        vm.sheet,
                                        fontSize = 24.sp,
                                        fontWeight = FontWeight.Bold,
                                        color = TEXT,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    if (vm.sheet == "耳返监听") {
                                        Box(
                                            modifier = Modifier
                                                .clip(RoundedCornerShape(10.dp))
                                                .background(ACCENT.copy(alpha = 0.2f))
                                                .padding(horizontal = 8.dp, vertical = 3.dp),
                                        ) {
                                            Text("Beta", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = ACCENT)
                                        }
                                    }
                                }
                                if (vm.sheet == "播放队列" && !vm.roamMode && vm.queue.size > 1) {
                                    SheetHeaderTextAction("排序", color = TEXT) {
                                        vm.openSubSheetFromSheet("播放队列") {
                                            vm.queueOrderOpen = true
                                        }
                                    }
                                }
                            }
                            if (vm.sheet != "添加到歌单") {
                                SheetHeaderTextAction("完成", color = ACCENT, enabled = !vm.busy) {
                                    val wasSf = vm.sheet == "自组声场"
                                    val ret = if (wasSf) vm.returnSheetAfterSub else ""
                                    vm.closeSheet()
                                    if (ret.isNotEmpty()) vm.openSheet(ret)
                                }
                            }
                        }
                    },
                ) {
                    when (vm.sheet) {
                        "播放队列" -> SongListInputQueue(vm, topPadding = 74.dp, bottomPadding = navBottom + 28.dp)
                        "更多" -> PlayerMoreSheet(vm, topPadding = 74.dp, bottomPadding = navBottom + 28.dp)
                        "耳返监听" -> EarMonitorSheetContent(vm, topPadding = 74.dp, bottomPadding = navBottom + 28.dp)
                        "自组声场" -> SoundfieldSheetContent(vm, topPadding = 86.dp, bottomPadding = navBottom + 28.dp)
                        "添加到歌单" -> AddToPlaylistSheetContent(vm, topPadding = 90.dp, bottomPadding = navBottom + 28.dp)
                    }
                }
            } else {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 24.dp, end = 24.dp, top = 22.dp, bottom = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(
                            vm.sheet,
                            fontSize = 24.sp,
                            fontWeight = FontWeight.Bold,
                            color = TEXT,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                        SheetHeaderTextAction("取消", color = MUTED, enabled = !vm.busy) { vm.closeSheet() }
                        SheetHeaderTextAction(
                            label = if (vm.busy) "处理中…" else when (vm.sheet) {
                                "新建歌单" -> "创建"
                                "重命名歌单" -> "保存"
                                "导入歌单" -> "导入"
                                else -> "添加"
                            },
                            color = ACCENT,
                            enabled = !vm.busy && vm.draft.trim().isNotEmpty(),
                        ) { vm.submitSheet() }
                    }
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .weight(1f, fill = false)
                            .verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        if (vm.error.isNotEmpty()) {
                            Text(vm.error, fontSize = 13.sp, color = Color(0xFFFFB4B4))
                        }
                        Text(
                            when (vm.sheet) {
                                "导入歌单" -> "粘贴网易云、QQ、酷我、酷狗、汽水的分享内容，或选择 .lxmc / JSON 文件。汽水歌曲播放时匹配同名同歌手版本。"
                                "添加音源" -> "粘贴 LX 音源脚本，或一次选择多个 .js / .txt 文件。"
                                "重命名歌单" -> "输入新的歌单名称"
                                else -> "输入歌单名称"
                            },
                            fontSize = 14.sp,
                            color = MUTED,
                        )
                        if (vm.sheet == "新建歌单") {
                            val loggedIn = vm.loggedInAccountPlatforms()
                            if (loggedIn.isNotEmpty()) {
                                FlowRow(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    val choices = listOf("lm" to "LxMine 本地") + loggedIn.map { it to accountPlatformShortName(it) }
                                    for ((pid, label) in choices) {
                                        val active = vm.createPlaylistTargetPlatform == pid
                                        Box(
                                            modifier = Modifier
                                                .clip(CircleShape)
                                                .background(if (active) ACCENT else CHIP_BG)
                                                .clickable { vm.createPlaylistTargetPlatform = pid }
                                                .padding(horizontal = 12.dp, vertical = 6.dp),
                                        ) {
                                            Text(
                                                label,
                                                fontSize = 12.sp,
                                                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                                                color = if (active) ON_ACCENT else TEXT,
                                            )
                                        }
                                    }
                                }
                            }
                        }
                        if (vm.sheet == "新建歌单" || vm.sheet == "重命名歌单") {
                            EditBox(
                                value = vm.draft,
                                onValueChange = { vm.draft = it },
                                placeholder = "歌单名称",
                                height = 48.dp,
                                singleLine = true,
                                onSubmit = { vm.submitSheet() },
                            )
                        } else {
                            EditBox(
                                value = vm.draft,
                                onValueChange = { vm.draft = it },
                                placeholder = "在这里粘贴…",
                                height = 180.dp,
                            )
                        }
                        if (vm.sheet == "导入歌单" || vm.sheet == "添加音源") {
                            GlassSurfaceButton(
                                if (vm.sheet == "导入歌单") "选择歌单文件" else "批量导入音源",
                                Modifier.fillMaxWidth(),
                            ) {
                                vm.showFilePicker(forSource = vm.sheet == "添加音源")
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ConfirmRemovalDialog(
    title: String,
    message: String,
    confirmLabel: String,
    onDismiss: () -> Unit,
    onConfirm: () -> Unit,
) {
    GlassDialog(onDismiss = onDismiss) {
        Text(title, fontSize = 22.sp, fontWeight = FontWeight.SemiBold, color = TEXT, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
        Text(message, fontSize = 15.sp, color = MUTED, maxLines = 4, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.End)) {
            SheetHeaderTextAction("取消", color = MUTED, onClick = onDismiss)
            SheetHeaderTextAction(confirmLabel, color = HEART_RED, onClick = onConfirm)
        }
    }
}

@Composable
private fun EditBox(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    height: Dp,
    singleLine: Boolean = false,
    onSubmit: () -> Unit = {},
) {
    val focusRequester = remember { androidx.compose.ui.focus.FocusRequester() }
    Box(
        Modifier
            .fillMaxWidth()
            .height(height)
            .clip(RoundedCornerShape(14.dp))
            .background(INPUT_BG)
            .tapNoRipple {
                runCatching { focusRequester.requestFocus() }
            }
            .padding(horizontal = 14.dp, vertical = 12.dp),
    ) {
        if (value.isEmpty()) {
            Text(placeholder, fontSize = 15.sp, color = MUTED)
        }
        BasicTextField(
            value = value,
            cursorBrush = SolidColor(CONTROL_BLUE),
            onValueChange = onValueChange,
            keyboardOptions = KeyboardOptions(imeAction = if (singleLine) ImeAction.Done else ImeAction.Default),
            keyboardActions = KeyboardActions(onDone = { onSubmit() }),
            singleLine = singleLine,
            textStyle = TextStyle(color = TEXT, fontSize = 15.sp),
            modifier = Modifier
                .fillMaxSize()
                .focusRequester(focusRequester),
        )
    }
}

@Composable
private fun SongListInputQueue(
    vm: AppViewModel,
    topPadding: Dp = 74.dp,
    bottomPadding: Dp = 28.dp,
) {
    val roamSingle = vm.roamMode && vm.selected != null
    val songs = if (roamSingle) listOfNotNull(vm.selected) else vm.queue
    val likedKeys = vm.likedKeys
    val listState = rememberLazyListState()
    var initialPositioned by remember { mutableStateOf(false) }
    LaunchedEffect(songs.size, vm.selected?.key, roamSingle) {
        if (roamSingle) return@LaunchedEffect
        val activeKey = vm.selected?.key ?: return@LaunchedEffect
        val index = songs.indexOfFirst { it.key == activeKey }
        if (index >= 0) {
            kotlinx.coroutines.yield()
            val viewport = (listState.layoutInfo.viewportEndOffset - listState.layoutInfo.viewportStartOffset).coerceAtLeast(0)
            val centerOffset = if (viewport > 180) -(viewport / 3) else -96
            if (!initialPositioned) {
                initialPositioned = true
                runCatching { listState.scrollToItem(index, centerOffset) }
            } else {
                runCatching { listState.animateScrollToItem(index, centerOffset) }
            }
        }
    }
    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        state = listState,
        contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = topPadding, bottom = bottomPadding),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        if (roamSingle) {
            item(key = "roam-queue-banner") {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(bottom = 10.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .background(ACCENT.copy(alpha = if (AppAppearance.light) 0.14f else 0.12f))
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Box(Modifier.size(7.dp).clip(RoundedCornerShape(4.dp)).background(ACCENT))
                    Text(
                        "随心听模式 · 无限推荐，点击下一首即可持续发现",
                        fontSize = 12.sp,
                        color = ACCENT,
                    )
                }
            }
        }
        itemsIndexed(songs, key = { index, song -> "${song.key}:$index" }) { index, song ->
            SongRow(
                song = song,
                active = vm.selected?.key == song.key,
                liked = song.key in likedKeys,
                wide = vm.wide,
                onClick = {
                    if (roamSingle) {
                        vm.closeSheet()
                        vm.showPlayer = true
                    } else {
                        vm.playSong(song, songs)
                    }
                },
                onLike = { vm.like(song) },
                onMore = { vm.openSubSheetFromSheet("播放队列") { vm.addToPlaylist(song, preserveReturnParent = true) } },
                onDownload = { vm.downloadSong(song) },
                onPlayNext = if (!roamSingle && vm.selected?.key != song.key) ({ vm.playNext(song) }) else null,
                onSwitchPlatform = if (!roamSingle && song.source != "local") ({ vm.openSwitchPlatformFromQueue(index, song) }) else null,
                onRemove = if (roamSingle) null else ({ vm.removeFromQueue(song) }),
                removeLabel = "从队列移除",
                onDislike = if (roamSingle) ({ vm.dislikeSong(song) }) else null,
                onBlockArtist = if (roamSingle) ({ vm.requestBlockArtistForSong(song) }) else null,
            )
        }
    }
}

private fun addToPlaylistPlatformName(platformId: String): String = when (platformId) {
    "hw" -> "华为音乐"
    "tx" -> "QQ 音乐"
    "wy" -> "网易云音乐"
    "kg" -> "酷狗音乐"
    "kw" -> "酷我音乐"
    else -> "LxMine 本地歌单"
}

private fun addToPlaylistPlatformIcon(platformId: String): String = when (platformId) {
    "hw" -> "ic_src_hw.png"
    "tx" -> "ic_src_tx.png"
    "wy" -> "ic_src_wy.png"
    "kg" -> "ic_src_kg.png"
    "kw" -> "ic_src_kw.png"
    else -> "ic_src_lm.png"
}

@Composable
private fun AddToPlaylistSheetContent(
    vm: AppViewModel,
    topPadding: Dp,
    bottomPadding: Dp,
) {
    val allTargets = remember(vm.playlists) { vm.playlists.filter { isAddTargetPlaylist(it) } }
    val loggedIn = vm.loggedInAccountPlatforms()
    val chosenPlat = vm.addToPlaylistPlatform
    val targetSongKey = vm.addToPlaylistSong?.key.orEmpty()

    androidx.activity.compose.BackHandler(enabled = chosenPlat.isNotEmpty()) {
        vm.addToPlaylistPlatform = ""
    }

    AnimatedContent(
        targetState = chosenPlat,
        transitionSpec = {
            val forward = targetState.isNotEmpty() && initialState.isEmpty()
            val backward = targetState.isEmpty() && initialState.isNotEmpty()
            val slideSpec = spring<androidx.compose.ui.unit.IntOffset>(dampingRatio = 0.86f, stiffness = 460f)
            when {
                forward -> (slideInHorizontally(slideSpec) { it / 5 } + fadeIn(tween(200)))
                    .togetherWith(slideOutHorizontally(slideSpec) { -it / 10 } + fadeOut(tween(150)))
                backward -> (slideInHorizontally(slideSpec) { -it / 10 } + fadeIn(tween(200)))
                    .togetherWith(slideOutHorizontally(slideSpec) { it / 5 } + fadeOut(tween(150)))
                else -> fadeIn(tween(180)).togetherWith(fadeOut(tween(140)))
            }
        },
        label = "add-to-playlist-step",
    ) { stepPlatform ->
    if (stepPlatform.isEmpty()) {
        val platformOrder = listOf("lm", "hw", "tx", "wy", "kg", "kw")
        val options = platformOrder.mapNotNull { pid ->
            val count = allTargets.count { playlistPlatformOf(it) == pid }
            val logged = pid == "lm" || pid in loggedIn
            if (pid == "lm" || logged || count > 0) Triple(pid, count, logged) else null
        }
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = topPadding, bottom = bottomPadding),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            items(options, key = { it.first }) { (pid, count, _) ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .pressDeform()
                        .clip(RoundedCornerShape(16.dp))
                        .background(CARD_SURFACE)
                        .clickable { vm.addToPlaylistPlatform = pid }
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        modifier = Modifier
                            .size(42.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .background(CARD_SURFACE),
                        contentAlignment = Alignment.Center,
                    ) {
                        AssetIcon(addToPlaylistPlatformIcon(pid), size = 24.dp, tint = null, systemSymbol = false)
                    }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Text(
                            addToPlaylistPlatformName(pid),
                            fontSize = 15.5.sp,
                            fontWeight = FontWeight.Medium,
                            color = TEXT,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        val desc = when {
                            count > 0 && pid == "lm" -> "$count 个自建歌单"
                            count > 0 -> "$count 个歌单 · 支持云端双向同步"
                            pid == "lm" -> "暂无自建歌单，可先在曲库新建"
                            else -> "暂无可添加歌单，可先在曲库新建或同步"
                        }
                        Text(desc, fontSize = 12.sp, color = MUTED, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Text("›", fontSize = 20.sp, color = MUTED)
                }
            }
        }
    } else {
        val platLists = remember(allTargets, stepPlatform) {
            allTargets.filter { playlistPlatformOf(it) == stepPlatform }
        }
        if (platLists.isEmpty()) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(start = 28.dp, end = 28.dp, top = topPadding + 16.dp, bottom = bottomPadding),
                verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterVertically),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                AssetIcon(addToPlaylistPlatformIcon(stepPlatform), size = 44.dp, tint = null, systemSymbol = false)
                Text(
                    "「${addToPlaylistPlatformName(stepPlatform)}」下暂无可添加的歌单",
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Medium,
                    color = TEXT,
                    textAlign = TextAlign.Center,
                )
                Text(
                    "（已自动过滤收藏与最近播放，可在曲库对应平台中新建或同步歌单）",
                    fontSize = 12.sp,
                    color = MUTED,
                    textAlign = TextAlign.Center,
                )
                Box(
                    modifier = Modifier
                        .height(38.dp)
                        .pressDeform()
                        .clip(RoundedCornerShape(19.dp))
                        .background(ACCENT)
                        .clickable { vm.addToPlaylistPlatform = "" }
                        .padding(horizontal = 18.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("返回选择其他平台", fontSize = 13.5.sp, fontWeight = FontWeight.Medium, color = ON_ACCENT)
                }
            }
        } else {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = topPadding, bottom = bottomPadding),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                items(platLists, key = { it.id }) { playlist ->
                    val coverUrl = playlist.customCover.trim().ifEmpty {
                        playlist.songs.firstOrNull { it.coverUrl.isNotBlank() }?.coverUrl.orEmpty()
                    }
                    val exists = targetSongKey.isNotEmpty() && (
                        playlist.songIds.contains(targetSongKey) || playlist.songs.any { it.key == targetSongKey }
                    )
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .pressDeform()
                            .clip(RoundedCornerShape(15.dp))
                            .background(CARD_SURFACE)
                            .clickable { vm.commitAddToPlaylist(playlist.id) }
                            .padding(start = 12.dp, end = 14.dp, top = 10.dp, bottom = 10.dp),
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(
                            modifier = Modifier
                                .size(46.dp)
                                .clip(RoundedCornerShape(11.dp))
                                .background(CARD_SURFACE),
                            contentAlignment = Alignment.Center,
                        ) {
                            AssetIcon("ic_music.svg", size = 20.dp, tint = ACCENT, systemSymbol = false)
                            if (coverUrl.isNotEmpty()) {
                                coil.compose.AsyncImage(
                                    model = coverUrl,
                                    contentDescription = null,
                                    contentScale = androidx.compose.ui.layout.ContentScale.Crop,
                                    modifier = Modifier.fillMaxSize(),
                                )
                            }
                        }
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(
                                playlist.name.ifBlank { "未命名歌单" },
                                fontSize = 15.sp,
                                fontWeight = FontWeight.Medium,
                                color = TEXT,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                "${playlist.songs.size.coerceAtLeast(playlist.songIds.size)} 首歌曲",
                                fontSize = 12.sp,
                                color = MUTED,
                                maxLines = 1,
                            )
                        }
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(if (exists) 9.dp else 12.dp))
                                .background(ACCENT.copy(alpha = 0.14f))
                                .padding(horizontal = if (exists) 8.dp else 10.dp, vertical = if (exists) 3.dp else 5.dp),
                        ) {
                            Text(
                                if (exists) "已在歌单" else "添加",
                                fontSize = if (exists) 11.sp else 12.sp,
                                fontWeight = if (exists) FontWeight.Normal else FontWeight.Medium,
                                color = ACCENT,
                            )
                        }
                    }
                }
            }
        }
    }
    }
}

/** 接收同步或信任圈配对确认：通过主窗口 GlassDialog 呈现，严格对齐鸿蒙与桌面端文案语义。 */
@Composable
internal fun IncomingSyncDialog(vm: AppViewModel) {
    val request = vm.incoming ?: return
    val isPair = request.kind == "pair"
    val platformLabel = when (request.platform) {
        "harmony" -> "HarmonyOS"
        "android" -> "Android"
        "win32", "windows" -> "Windows"
        "darwin", "macos" -> "macOS"
        "linux" -> "Linux"
        else -> request.platform.ifEmpty { "设备" }
    }
    GlassDialog(onDismiss = { }, dismissible = false) {
        Text(
            if (isPair) "信任圈加入请求" else "接收同步",
            fontSize = 22.sp,
            fontWeight = FontWeight.SemiBold,
            color = TEXT,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth(),
        )
        if (isPair) {
            Text(
                "「${request.peerName}」（$platformLabel）请求加入您的设备信任圈。请核对对方屏幕上的验证码，确认后可与本机互相发送及自动同步歌单：",
                color = MUTED,
                fontSize = 14.sp,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
            )
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(if (AppAppearance.light) Color(0x140A66C2) else Color(0x1F64D2FF))
                    .padding(vertical = 12.dp, horizontal = 16.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = com.lxlia.player.lx.formatPairCode(request.pairCode),
                    fontSize = 26.sp,
                    fontWeight = FontWeight.Bold,
                    letterSpacing = 4.sp,
                    color = ACCENT,
                    fontFamily = androidx.compose.ui.text.font.FontFamily.Monospace,
                )
            }
            if (request.transitive) {
                Text(
                    "对方已开启「信任圈成员互通」：若本机也开启此开关，确认后双方信任圈内已有设备将自动互相加入。",
                    color = MUTED,
                    fontSize = 12.sp,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        } else {
            Text(
                "已信任设备「${request.peerName}」将发送 ${request.summary.playlists} 个歌单、${request.summary.sources} 个音源及 ${request.summary.settings} 项设置。接收后覆盖本机对应数据。",
                color = MUTED,
                fontSize = 15.sp,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
            )
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.End)) {
            SheetHeaderTextAction("拒绝", color = MUTED, enabled = !vm.applying) { vm.respondSync(false) }
            SheetHeaderTextAction(
                if (isPair) "信任此设备" else "接收并覆盖",
                color = ACCENT,
                enabled = !vm.applying,
            ) { vm.respondSync(true) }
        }
    }
}

@Composable
fun HuaweiSilentReloginHost(vm: AppViewModel) {
    val task = vm.huaweiSilentReloginTask ?: return
    val entryUrl = remember(task) {
        runCatching { com.lxlia.player.lx.HuaweiMusicService.prepareBrowserAuthUrl() }.getOrDefault("")
    }
    if (entryUrl.isBlank()) {
        LaunchedEffect(task) { task.deferred.complete(false) }
        return
    }
    var captured by remember(task) { mutableStateOf(false) }
    var wvRef by remember(task) { mutableStateOf<WebView?>(null) }

    fun triggerAutofill(wv: WebView) {
        if (captured || task.deferred.isCompleted) return
        val cur = wv.url.orEmpty()
        if (task.account.isNotBlank() && task.password.isNotEmpty() &&
            (cur.contains("huawei.", true) || cur.contains("hicloud.", true))
        ) {
            wv.evaluateJavascript(
                com.lxlia.player.lx.HuaweiMusicService.buildAutofillJs(task.account, task.password),
            ) { res ->
                val clean = res?.trim('"').orEmpty()
                if (clean == "challenge") {
                    com.lxlia.player.lx.HuaweiMusicService.markLastError("华为账号需要安全验证，请点击「密码登录器登录」或「官方网页登录」完成验证")
                    vm.refreshHuaweiStateFromService()
                    task.deferred.complete(false)
                } else if (clean == "invalid") {
                    com.lxlia.player.lx.HuaweiMusicService.markLastError("已保存的华为账号或密码已变更，请更新密码登录器")
                    vm.refreshHuaweiStateFromService()
                    task.deferred.complete(false)
                }
            }
        }
    }

    LaunchedEffect(task) {
        var ticks = 0
        while (!captured && !task.deferred.isCompleted && ticks < 16) {
            delay(700)
            ticks++
            val wv = wvRef ?: continue
            triggerAutofill(wv)
        }
        if (!task.deferred.isCompleted) {
            task.deferred.complete(false)
        }
    }

    Box(Modifier.requiredSize(420.dp, 760.dp).alpha(0f)) {
        key(task) {
            AndroidView(
                modifier = Modifier.fillMaxSize(),
                factory = { ctx ->
                    object : WebView(ctx) {
                        override fun dispatchTouchEvent(ev: android.view.MotionEvent?): Boolean = false
                        override fun onTouchEvent(event: android.view.MotionEvent?): Boolean = false
                    }.apply {
                        wvRef = this
                        isFocusable = false
                        isFocusableInTouchMode = false
                        isClickable = false
                        settings.javaScriptEnabled = true
                        settings.domStorageEnabled = true
                        CookieManager.getInstance().setAcceptCookie(true)
                        CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
                        webViewClient = object : WebViewClient() {
                            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                                val u = request?.url?.toString().orEmpty()
                                if (u.startsWith("hms://", true) || u.contains("code=")) {
                                    if (!captured) {
                                        captured = true
                                        vm.completeHuaweiSilentCallback(u) { ok ->
                                            task.deferred.complete(ok)
                                        }
                                    }
                                    return true
                                }
                                return !(u.startsWith("http://") || u.startsWith("https://"))
                            }

                            override fun onPageFinished(view: WebView?, url: String?) {
                                super.onPageFinished(view, url)
                                if (view != null) triggerAutofill(view)
                            }

                            override fun onRenderProcessGone(view: WebView?, detail: android.webkit.RenderProcessGoneDetail?): Boolean {
                                task.deferred.complete(false)
                                return true
                            }
                        }
                        loadUrl(entryUrl)
                    }
                },
                onRelease = { view ->
                    if (wvRef === view) wvRef = null
                    runCatching {
                        (view.parent as? android.view.ViewGroup)?.removeView(view)
                        view.stopLoading()
                        view.destroy()
                    }
                },
            )
        }
    }
}
