package com.lxlia.player.ui

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.ContextCompat
import com.lxlia.player.MainActivity
import com.lxlia.player.R
import com.lxlia.player.lx.LanDevice
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.util.UUID

internal const val HANDOFF_OPEN = "com.lxlia.player.OPEN_HANDOFF"
private const val IGNORE = "com.lxlia.player.IGNORE_HANDOFF"
private const val CHANNEL = "lan_handoff"
private const val NOTICE = 47032
private const val LIFETIME = 120_000L

// Progress, revision counters and discovery order must never trigger another alert.
internal fun handoffNoticeKey(peers: List<LanDevice>): String = peers.mapNotNull { peer ->
    peer.playback?.let { "${peer.id.length}:${peer.id}${it.songKey.length}:${it.songKey}:${it.playing}" }
}.sorted().joinToString("|")

internal class HandoffNotice(
    private val app: Context,
    private val scope: CoroutineScope,
    private val onIgnore: () -> Unit,
    private val onFailure: () -> Unit,
) {
    private val manager = app.getSystemService(NotificationManager::class.java)
    private var key = ""
    private var ticket = ""
    private var expires = 0L
    private var job: Job? = null
    private var listening = false
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == IGNORE && ticket.isNotEmpty() && intent.getStringExtra("ticket") == ticket) onIgnore()
        }
    }

    fun available(): Boolean = runCatching {
        manager.areNotificationsEnabled() && manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
    }.getOrDefault(false)

    fun clear() {
        if (ticket.isEmpty() && !listening) return
        job?.cancel()
        job = null
        key = ""
        ticket = ""
        if (listening) {
            runCatching { app.unregisterReceiver(receiver) }
            listening = false
        }
        runCatching { manager.cancel(NOTICE) }
    }

    fun matches(value: String?, peers: List<LanDevice>): Boolean =
        ticket.isNotEmpty() && ticket == value && System.currentTimeMillis() < expires && key == handoffNoticeKey(peers)

    fun show(peers: List<LanDevice>) {
        val next = handoffNoticeKey(peers)
        if (key == next) return
        val peer = peers.first()
        val song = peer.playback ?: return
        val token = UUID.randomUUID().toString()
        key = next
        ticket = token
        expires = System.currentTimeMillis() + LIFETIME
        job?.cancel()
        job = scope.launch {
            val focus = withContext(Dispatchers.IO) { canUseXiaomiIsland(app) }
            if (ticket != token) return@launch
            runCatching {
                if (!listening) {
                    ContextCompat.registerReceiver(app, receiver, IntentFilter(IGNORE), ContextCompat.RECEIVER_NOT_EXPORTED)
                    listening = true
                }
                manager.createNotificationChannel(NotificationChannel(CHANNEL, "跨设备接续播放", NotificationManager.IMPORTANCE_DEFAULT).apply {
                    setSound(null, null)
                    enableVibration(false)
                })
                check(available())
                val flags = PendingIntent.FLAG_IMMUTABLE
                val open = PendingIntent.getActivity(app, NOTICE, Intent(app, MainActivity::class.java)
                    .setAction(HANDOFF_OPEN).setData(Uri.parse("lxmine-handoff://open/$token")), flags)
                val dismiss = PendingIntent.getBroadcast(app, token.hashCode(),
                    Intent(IGNORE).setPackage(app.packageName).putExtra("ticket", token), flags)
                val label = if (peers.size > 1) "选择设备" else "接续播放"
                val title = if (peers.size > 1) "${peers.size} 台设备可接续播放" else "来自 ${peer.name.take(48)}"
                val seconds = song.livePositionMs() / 1000
                val time = "${seconds / 60}:${(seconds % 60).toString().padStart(2, '0')}"
                val text = listOf(song.name.take(80), song.singer.take(48), time).filter { it.isNotBlank() }.joinToString(" · ")
                val action = Notification.Action.Builder(Icon.createWithResource(app, R.drawable.ic_notif_play), label, open).build()
                val notification = Notification.Builder(app, CHANNEL)
                    .setSmallIcon(R.drawable.ic_stat_music).setContentTitle(title).setContentText(text)
                    .setVisibility(Notification.VISIBILITY_PRIVATE).setLocalOnly(true).setOnlyAlertOnce(true)
                    .setTimeoutAfter(LIFETIME).setAutoCancel(true).setShowWhen(false)
                    .setContentIntent(open).setDeleteIntent(dismiss).addAction(action)
                    .addAction(Notification.Action.Builder(null as Icon?, "忽略", dismiss).build()).build()
                if (focus) runCatching { addXiaomiIsland(app, notification, action, title, text) }
                manager.notify(NOTICE, notification)
            }.onFailure { if (ticket == token) onFailure() }
        }
    }
}

// HyperOS 3 官方客户端协议，仅在系统确认本包有焦点通知权限后附加。普通通知仍可独立使用。
private fun canUseXiaomiIsland(context: Context): Boolean = runCatching {
    val resolver = context.contentResolver
    Settings.System.getInt(resolver, "notification_focus_protocol", 0) >= 3 &&
        resolver.call(Uri.parse("content://miui.statusbar.notification.public"), "canShowFocus", null,
            Bundle().apply { putString("package", context.packageName) })?.getBoolean("canShowFocus") == true
}.getOrDefault(false)

private fun addXiaomiIsland(context: Context, notice: Notification, action: Notification.Action, title: String, text: String) {
    val picture = "miui.focus.pic_handoff"
    val open = "miui.focus.action_handoff"
    val pic = JSONObject().put("type", 1).put("pic", picture)
    val left = JSONObject().put("type", 1).put("picInfo", pic).put("textInfo",
        JSONObject().put("title", action.title).put("content", title).put("useHighLight", false))
    val island = JSONObject().put("islandProperty", 1)
        .put("bigIslandArea", JSONObject().put("imageTextInfoLeft", left).put("picInfo", pic))
        .put("smallIslandArea", JSONObject().put("picInfo", pic))
    val payload = JSONObject().put("protocol", 1).put("business", "music_handoff")
        .put("filterWhenNoPermission", false).put("timeout", 2).put("updatable", false)
        .put("islandFirstFloat", false).put("enableFloat", false).put("param_island", island)
        .put("baseInfo", JSONObject().put("type", 2).put("title", title).put("content", text))
        .put("hintInfo", JSONObject().put("type", 1).put("title", action.title)
            .put("actionInfo", JSONObject().put("action", open)))
    notice.extras.putBundle("miui.focus.pics", Bundle().apply { putParcelable(picture, Icon.createWithResource(context, R.mipmap.ic_launcher)) })
    notice.extras.putBundle("miui.focus.actions", Bundle().apply { putParcelable(open, action) })
    notice.extras.putString("miui.focus.param", JSONObject().put("param_v2", payload).toString())
}
