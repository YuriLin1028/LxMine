package com.lxlia.player.ui

import android.media.AudioManager
import android.os.SystemClock
import android.view.HapticFeedbackConstants
import android.view.View
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.Dp
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

internal class IpodDial(private val view: View, private val vm: AppViewModel) {
    private val audio = view.context.getSystemService(AudioManager::class.java)
    private var mode by mutableStateOf(0)
    private var feedback by mutableStateOf("")
    var preview by mutableStateOf<Long?>(null)
        private set
    private var ticks = 0
    private var startMs = 0L
    private var lastPulse = 0L
    val modeName get() = when (mode) { 1 -> "进度"; 2 -> "切歌"; else -> "音量" }
    val hint get() = feedback.ifEmpty {
        when (mode) {
            1 -> "转动快进快退 · 松手定位"
            2 -> "逆转上一首 · 顺转下一首"
            else -> "转动调音量 · 长按中键切换"
        }
    }
    private fun tick() {
        val now = SystemClock.uptimeMillis()
        if (now - lastPulse < 45) return
        lastPulse = now
        view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
    }
    fun cycle() {
        if (vm.roamIpodLocked) return
        reset()
        mode = (mode + 1) % 3
        tick()
    }
    fun toggle() {
        if (vm.roamIpodLocked) return
        if (!vm.roamMode || vm.selected == null) vm.startRoamMode(false) else vm.togglePlayback()
    }
    fun reset() {
        feedback = ""
        preview = null
        ticks = 0
        startMs = vm.positionMs
    }
    fun turn(delta: Int) {
        if (vm.roamIpodLocked || delta == 0) return
        ticks += delta
        tick()
        feedback = when (mode) {
            1 -> if (vm.duration > 0) {
                val target = (startMs + ticks * 2000L).coerceIn(0L, vm.duration)
                preview = target
                "定位到 " + formatTime(target)
            } else "等待歌曲加载"
            2 -> when {
                abs(ticks) < 3 -> "再转一点切歌"
                ticks > 0 -> "松手播放下一首"
                else -> "松手播放上一首"
            }
            else -> runCatching {
                val manager = checkNotNull(audio)
                val stream = AudioManager.STREAM_MUSIC
                val max = manager.getStreamMaxVolume(stream).coerceAtLeast(1)
                if (manager.isVolumeFixed) return@runCatching "设备音量不可调"
                // Use native media steps so the mixer and route-specific volume limits stay in control.
                val target = (manager.getStreamVolume(stream) + delta).coerceIn(0, max)
                manager.setStreamVolume(stream, target, 0)
                "音量 " + (manager.getStreamVolume(stream) * 100f / max).roundToInt() + "%"
            }.getOrDefault("设备音量不可调")
        }
    }
    fun commit(key: String?) {
        if (vm.roamIpodLocked || !vm.roamIpodMode || key != vm.selected?.key) return
        if (mode == 1 && ticks != 0) preview?.let { vm.seek(it) }
        if (mode == 2 && abs(ticks) >= 3) {
            if (ticks > 0) vm.startRoamMode(true) else vm.advanceRoam(-1)
        }
    }
}

internal fun Modifier.ipodRing(dial: IpodDial, locked: Boolean, key: String?, inner: Dp): Modifier =
    pointerInput(dial, locked, key, inner) {
        if (locked) return@pointerInput
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            val center = Offset(size.width / 2f, size.height / 2f)
            val start = down.position - center
            if (start.getDistance() !in inner.toPx()..center.x) return@awaitEachGesture
            var angle = atan2(start.y, start.x)
            var carry = 0f
            var dragging = false
            dial.reset()
            try {
                while (true) {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    val change = event.changes.firstOrNull { it.id == down.id } ?: break
                    if (event.changes.size != 1 || change.isConsumed) break
                    if (!change.pressed) {
                        if (dragging) { change.consume(); dial.commit(key) }
                        break
                    }
                    if (!dragging && (change.position - down.position).getDistance() < viewConfiguration.touchSlop) continue
                    dragging = true
                    change.consume()
                    val p = change.position - center
                    if (p.getDistance() < inner.toPx()) break
                    val next = atan2(p.y, p.x)
                    val delta = next - angle
                    angle = next
                    carry += atan2(sin(delta), cos(delta)) * (180f / Math.PI.toFloat())
                    val steps = (carry / 12f).toInt()
                    carry -= steps * 12f
                    dial.turn(steps)
                }
            } finally {
                dial.reset()
            }
        }
    }
