package com.lxlia.player.ui

import android.os.Build
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredHeight
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import com.lxlia.player.lx.LanDevice
import com.lxlia.player.lx.LanPlaybackSummary
import kotlinx.coroutines.delay
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.roundToInt
import kotlin.math.sqrt

// 与 Windows PC / HarmonyOS 端 1:1 统一的 Q 弹贝塞尔曲线
private val IslandExpandEasing = CubicBezierEasing(0.34f, 1.38f, 0.64f, 1.0f)
private val IslandFoldEasing = CubicBezierEasing(0.24f, 1.0f, 0.38f, 1.0f)

private data class CutoutRectDp(
    val left: Float = 0f,
    val top: Float = 0f,
    val width: Float = 0f,
    val height: Float = 0f,
)

/**
 * 提取真实物理前摄挖孔矩形（单位 dp，严格对齐窗口局部坐标）：
 * - Android 12+ (API 31+) 优先读取 DisplayCutout.cutoutPath（系统出厂标定的物理镜头路径，
 *   裁剪至顶部区域后求精确外包框并扣除窗口屏幕偏移，避免 boundingRectTop 含黑边/OEM 扩边导致错位）；
 * - 低版本或顶部连边刘海机型降级使用 boundingRectTop 并消除人为上移偏差。
 */
private fun readTopCutoutDp(view: android.view.View, density: Float): CutoutRectDp {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || density <= 0f) return CutoutRectDp()
    val cutout = view.rootWindowInsets?.displayCutout ?: return CutoutRectDp()
    val loc = IntArray(2)
    view.getLocationOnScreen(loc)
    val locXDp = loc[0] / density
    val locYDp = loc[1] / density
    val viewW = (view.width.takeIf { it > 0 } ?: view.resources.displayMetrics.widthPixels).toFloat()

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        val rawPath = cutout.cutoutPath
        if (rawPath != null) {
            val topBand = android.graphics.Path().apply {
                addRect(0f, 0f, viewW + loc[0].coerceAtLeast(0), 110f * density, android.graphics.Path.Direction.CW)
            }
            val clipped = android.graphics.Path(rawPath)
            val rf = android.graphics.RectF()
            if (clipped.op(topBand, android.graphics.Path.Op.INTERSECT)) {
                clipped.computeBounds(rf, true)
            } else {
                rawPath.computeBounds(rf, true)
            }
            val rawL = rf.left / density - locXDp
            val rawT = rf.top / density - locYDp
            val rawW = rf.width() / density
            val rawH = rf.height() / density
            val viewWDp = viewW / density
            if (rawW >= 10f && rawH >= 10f && rawT >= 2.5f && rawT <= 44f &&
                rawL >= -2f && (rawL + rawW) <= (viewWDp + 2f) && rawW < viewWDp * 0.55f
            ) {
                val lensW = rawW.coerceIn(14f, 148f)
                val lensH = rawH.coerceIn(14f, 34f)
                return CutoutRectDp(
                    left = rawL + (rawW - lensW) / 2f,
                    top = rawT + (rawH - lensH) / 2f,
                    width = lensW,
                    height = lensH,
                )
            }
        }
    }

    val rect = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        cutout.boundingRectTop.takeIf { !it.isEmpty }
    } else {
        cutout.boundingRects.firstOrNull { it.top <= (48f * density).toInt() && it.width() > 0 && it.height() > 0 }
    } ?: return CutoutRectDp()
    val rawL = rect.left / density - locXDp
    val rawT = rect.top / density - locYDp
    val rawW = rect.width() / density
    val rawH = rect.height() / density
    if (rawT >= 3f) {
        val lensW = rawW.coerceIn(14f, 148f)
        val lensH = rawH.coerceIn(14f, 34f)
        return CutoutRectDp(
            left = rawL + (rawW - lensW) / 2f,
            top = rawT + (rawH - lensH) / 2f,
            width = lensW,
            height = lensH,
        )
    }
    val bottom = rawT + rawH
    val lensH: Float
    val lensTop: Float
    if (rawW <= 38f && rawH > rawW * 1.12f) {
        lensH = rawW.coerceIn(18f, 28f)
        lensTop = (bottom - lensH).coerceAtLeast(4f)
    } else if (rawW > 38f && rawH > 30f) {
        lensH = (rawH * 0.72f).coerceIn(20f, 28f)
        lensTop = (bottom - lensH).coerceAtLeast(4f)
    } else {
        lensH = rawH.coerceIn(16f, 32f)
        lensTop = rawT.coerceAtLeast(4f)
    }
    val lensW = if (rawW <= 38f) rawW.coerceIn(16f, 34f) else rawW.coerceAtMost(148f)
    val lensLeft = rawL + (rawW - lensW) / 2f
    return CutoutRectDp(left = lensLeft, top = lensTop, width = lensW, height = lensH)
}

private fun formatIslandTime(ms: Long): String {
    val totalSec = (ms / 1000L).coerceAtLeast(0L)
    val min = totalSec / 60L
    val sec = totalSec % 60L
    return "$min:${if (sec < 10L) "0" else ""}$sec"
}

private fun handoffPlatformLabel(platform: String): String = when (platform.trim().lowercase()) {
    "harmony", "harmonyos", "ohos" -> "HarmonyOS"
    "android" -> "Android"
    "win32", "windows" -> "Windows"
    "darwin", "macos" -> "macOS"
    "ios" -> "iOS"
    "ipados" -> "iPadOS"
    "linux" -> "Linux"
    else -> platform.ifBlank { "设备" }
}

/**
 * 跨设备局域网接续灵动岛（Android 手机 / 平板自适应，紧贴前摄 + 支持多设备自由切换）：
 * - 按真实物理前摄直径紧致自适应静息胶囊尺寸（约 lensW+76 × lensH+4，仅留 ~2dp 黑边），不再虚胖；
 * - 同时有多台设备在线播放/暂停时，静息胶囊显示数量角标，展开卡片内提供横向设备选择器自由切换目标设备；
 * - 动效与 PC / HarmonyOS 1:1 统一：500ms cubic-bezier(.34,1.38,.64,1) 涌出展开，380ms cubic-bezier(.24,1,.38,1) 吸回关闭。
 */
@Composable
fun HandoffIslandOverlay(
    vm: AppViewModel,
    viewportWidthDp: Float,
    statusInsetDp: Float,
    landscape: Boolean,
    onActiveChanged: (Boolean) -> Unit = {},
) {
    DisposableEffect(Unit) {
        onDispose { onActiveChanged(false) }
    }
    if (!vm.lanHandoffEnabled) {
        LaunchedEffect(Unit) { onActiveChanged(false) }
        return
    }
    val view = LocalView.current
    val localDensity = LocalDensity.current
    val density = localDensity.density.coerceAtLeast(1f)
    val cutoutInsetTopPx = WindowInsets.displayCutout.getTop(localDensity)
    val lens = remember(view, viewportWidthDp, statusInsetDp, landscape, cutoutInsetTopPx) {
        readTopCutoutDp(view, density)
    }
    val vw = viewportWidthDp.coerceAtLeast(320f)
    val hasCutout = !landscape &&
        lens.width >= 10f &&
        lens.height >= 10f &&
        lens.top in 0f..44f &&
        lens.width < vw * 0.55f

    val hwAlignMode = when {
        !hasCutout -> "top-center"
        abs((lens.left + lens.width / 2f) - vw / 2f) <= 28f -> "center"
        (lens.left + lens.width / 2f) < vw / 2f -> "left"
        else -> "right"
    }
    val alignMode = when (vm.islandAlign) {
        "left", "center", "right" -> vm.islandAlign
        else -> hwAlignMode
    }

    // stage: 0 = 融入前摄隐藏态, 1 = 静息灵动胶囊, 2 = 展开接续大卡, 3 = 已接续成功反馈态
    var stage by remember { mutableIntStateOf(0) }
    var isFolding by remember { mutableStateOf(false) }
    var closing by remember { mutableStateOf(false) }
    var dragging by remember { mutableStateOf(false) }
    var activePeers by remember { mutableStateOf<List<LanDevice>>(emptyList()) }
    var selectedPeerId by remember { mutableStateOf("") }
    var eqTick by remember { mutableIntStateOf(0) }
    var livePosMs by remember { mutableLongStateOf(0L) }
    var dragOffsetY by remember { mutableFloatStateOf(0f) }

    val incomingPeers = vm.lanHandoffPeers

    LaunchedEffect(activePeers.isNotEmpty()) {
        onActiveChanged(activePeers.isNotEmpty())
    }

    LaunchedEffect(incomingPeers) {
        if (stage == 3) return@LaunchedEffect
        val valid = incomingPeers.filter { it.playback != null && it.playback.id.isNotEmpty() && it.playback.name.isNotEmpty() }
        if (valid.isNotEmpty()) {
            closing = false
            val wasHidden = stage == 0 || activePeers.isEmpty()
            activePeers = valid
            if (selectedPeerId.isEmpty() || valid.none { it.id == selectedPeerId }) {
                selectedPeerId = valid.first().id
            }
            val chosen = valid.firstOrNull { it.id == selectedPeerId } ?: valid.first()
            chosen.playback?.let { livePosMs = it.livePositionMs() }
            if (wasHidden) {
                dragOffsetY = 0f
                isFolding = false
                stage = 0
                delay(28)
                if (activePeers.isNotEmpty() && !closing && stage == 0) {
                    isFolding = false
                    stage = if (vm.handoffPicking) 2 else 1
                }
            }
        } else if (!closing && (stage != 0 || activePeers.isNotEmpty())) {
            closing = true
            isFolding = true
            stage = 0
            dragOffsetY = 0f
        }
    }

    LaunchedEffect(closing, stage) {
        if (closing && stage == 0) {
            delay(420)
            if (closing && stage == 0) {
                activePeers = emptyList()
                selectedPeerId = ""
                closing = false
            }
        }
    }

    val peer = activePeers.firstOrNull { it.id == selectedPeerId } ?: activePeers.firstOrNull()
    val pb = peer?.playback

    LaunchedEffect(stage, peer?.id, pb?.playing) {
        while (stage == 1 || stage == 2) {
            val cur = activePeers.firstOrNull { it.id == selectedPeerId } ?: activePeers.firstOrNull()
            val curPb = cur?.playback
            if (curPb != null) {
                if (curPb.playing) eqTick = (eqTick + 1) % 6
                if (stage == 2) livePosMs = curPb.livePositionMs()
            }
            delay(420)
        }
    }

    LaunchedEffect(stage) {
        if (stage == 3) {
            delay(960)
            closing = true
            isFolding = true
            stage = 0
            dragOffsetY = 0f
        }
    }

    if (peer == null || pb == null) return

    val hasMulti = activePeers.size > 1
    val baseCompactH = if (hasCutout) (lens.height + 9f).coerceIn(31f, 37f) else 34f
    val compactH = (baseCompactH + vm.islandHeightDelta.toFloat()).coerceIn(24f, 58f)
    val eqScale = (compactH / 32f).coerceIn(0.72f, 1.85f)
    val multiExtra = if (hasMulti) (18f * sqrt(eqScale)).roundToInt().toFloat() else 0f
    val baseTopAnchorY = if (hasCutout) {
        (lens.top + lens.height / 2f - compactH / 2f).coerceAtLeast(2f)
    } else {
        (statusInsetDp * 0.22f + 4f).coerceAtLeast(8f)
    }
    val topAnchorY = (baseTopAnchorY + vm.islandOffsetY.toFloat()).coerceIn(0f, 120f)

    val minCompactW = when {
        !hasCutout -> maxOf(120f, ceil(compactH + ceil(16f * eqScale) + 74f + multiExtra))
        alignMode == "center" -> maxOf(84f, ceil(compactH * 2f + lens.width + 8f + multiExtra))
        else -> {
            val sideClear = maxOf(compactH, compactH / 2f + lens.width / 2f + 4f)
            maxOf(84f, ceil(sideClear + compactH + ceil(16f * eqScale) + 6f + multiExtra))
        }
    }
    val maxCompactW = maxOf(minCompactW, vw - 20f)
    val baseCompactW = when {
        !hasCutout -> 212f + multiExtra
        alignMode == "center" -> lens.width + 96f + multiExtra
        // 左侧/右侧挖孔：摄像头一端为纯黑端点不放内容，所有内容集中在另一侧
        else -> lens.width + 76f + multiExtra
    }
    val compactW = (baseCompactW + vm.islandWidthDelta.toFloat()).coerceIn(minCompactW, maxCompactW)
    val expandedW = (vw - 24f).coerceAtMost(344f)
    val expandedTopPad = if (hasCutout) {
        ((lens.top + lens.height) - topAnchorY + 9f).coerceAtLeast(14f)
    } else {
        14f
    }
    val expandedH = expandedTopPad + if (hasMulti) 168f else 134f
    val successW = when {
        hasCutout && alignMode == "center" -> (lens.width + 132f).coerceAtMost((vw - 60f).coerceAtLeast(152f))
        hasCutout -> (lens.width + 102f).coerceAtMost((vw - 32f).coerceAtLeast(118f))
        else -> 188f
    }
    val successH = compactH

    val targetW = when (stage) {
        0 -> if (hasCutout) (lens.width + 9f).coerceAtLeast(compactH) else 56f
        2 -> expandedW
        3 -> successW
        else -> compactW
    }
    val targetH = when (stage) {
        0 -> compactH
        2 -> expandedH
        3 -> successH
        else -> compactH
    }
    val lensCx = lens.left + lens.width / 2f
    val baseTargetX = when {
        !hasCutout -> when {
            stage == 2 -> (vw - targetW) / 2f
            alignMode == "left" -> 14f
            alignMode == "right" -> vw - targetW - 14f
            else -> (vw - targetW) / 2f
        }
        alignMode == "center" -> {
            val anchorCx = if (hwAlignMode == "center") lensCx else (vw / 2f)
            (anchorCx - targetW / 2f).coerceIn(10f, (vw - targetW - 10f).coerceAtLeast(10f))
        }
        alignMode == "left" -> {
            val concentricLeft = if (hwAlignMode == "left") (lensCx - compactH / 2f).coerceAtLeast(2f) else 12f
            if (stage == 2) {
                minOf(concentricLeft, (vw - targetW) / 2f).coerceIn(6f, (vw - targetW - 6f).coerceAtLeast(6f))
            } else {
                concentricLeft.coerceIn(2f, (vw - targetW - 6f).coerceAtLeast(2f))
            }
        }
        else -> {
            val concentricRight = if (hwAlignMode == "right") (lensCx + compactH / 2f).coerceAtMost(vw - 2f) else (vw - 12f)
            val rawX = concentricRight - targetW
            if (stage == 2) {
                maxOf(rawX, (vw - targetW) / 2f).coerceIn(6f, (vw - targetW - 6f).coerceAtLeast(6f))
            } else {
                rawX.coerceIn(6f, (vw - targetW - 2f).coerceAtLeast(6f))
            }
        }
    }
    val targetX = if (stage == 2) {
        baseTargetX.coerceIn(6f, (vw - targetW - 6f).coerceAtLeast(6f))
    } else {
        (baseTargetX + vm.islandOffsetX.toFloat()).coerceIn(0f, (vw - targetW).coerceAtLeast(0f))
    }
    val expandLift = if (stage == 2 && !hasCutout) 4f else 0f
    val targetY = topAnchorY + expandLift + dragOffsetY.coerceIn(-24f, 10f)
    val targetRadius = if (stage == 2) 26f else targetH / 2f

    val isLiveTuning = (vm.islandPreviewActive || vm.settingsPanel == "sync") && stage == 1 && !closing
    val geomDpSpec = if (isLiveTuning) {
        tween<androidx.compose.ui.unit.Dp>(durationMillis = 70)
    } else {
        tween<androidx.compose.ui.unit.Dp>(
            durationMillis = if (isFolding) 380 else 500,
            easing = if (isFolding) IslandFoldEasing else IslandExpandEasing,
        )
    }
    val geomFloatSpec = tween<Float>(
        durationMillis = if (isFolding) 380 else 500,
        easing = if (isFolding) IslandFoldEasing else IslandExpandEasing,
    )

    val animW by animateDpAsState(targetW.dp, geomDpSpec, label = "island-w")
    val animH by animateDpAsState(targetH.dp, geomDpSpec, label = "island-h")
    val animX by animateDpAsState(targetX.dp, geomDpSpec, label = "island-x")
    val animY by animateDpAsState(
        targetY.dp,
        if (dragging) tween(0) else geomDpSpec,
        label = "island-y",
    )
    val animRadius by animateDpAsState(targetRadius.dp, geomDpSpec, label = "island-r")
    val animScaleX by animateFloatAsState(if (stage == 0) 0.80f else 1f, geomFloatSpec, label = "island-sx")
    val animScaleY by animateFloatAsState(if (stage == 0) 0.88f else 1f, geomFloatSpec, label = "island-sy")
    val animAlpha by animateFloatAsState(
        targetValue = if (stage == 0) 0f else 1f,
        animationSpec = if (stage == 0) tween(200, delayMillis = 160) else tween(160),
        label = "island-alpha",
    )
    val scrimAlpha by animateFloatAsState(if (stage == 2) 0.14f else 0f, tween(180), label = "island-scrim")

    val compactAlpha by animateFloatAsState(
        if (stage == 1) 1f else 0f,
        if (stage == 1) tween(160, delayMillis = 55) else tween(95),
        label = "island-c-alpha",
    )
    val expandedAlpha by animateFloatAsState(
        if (stage == 2) 1f else 0f,
        if (stage == 2) tween(180, delayMillis = 60) else tween(95),
        label = "island-e-alpha",
    )
    val successAlpha by animateFloatAsState(
        if (stage == 3) 1f else 0f,
        if (stage == 3) tween(160, delayMillis = 50) else tween(95),
        label = "island-s-alpha",
    )

    val primaryInk = if (hasCutout || !AppAppearance.light) Color.White else Color(0xFF10141C)
    val mutedInk = if (hasCutout || !AppAppearance.light) Color(0xA6FFFFFF) else Color(0x8A10141C)
    val subtleBg = if (hasCutout || !AppAppearance.light) Color(0x22FFFFFF) else Color(0x140F172A)
    val borderCol = if (hasCutout || !AppAppearance.light) Color(0x28FFFFFF) else Color(0x220F172A)

    val latestPeer by rememberUpdatedState(peer)
    val latestPb by rememberUpdatedState(pb)
    val latestActivePeers by rememberUpdatedState(activePeers)

    fun foldNow() {
        if (stage != 2) return
        isFolding = true
        dragOffsetY = 0f
        stage = 1
    }

    fun dismissNow() {
        if (closing && stage == 0) return
        val targets = latestActivePeers.toList()
        closing = true
        isFolding = true
        dragOffsetY = 0f
        stage = 0
        vm.dismissLanHandoff(targets)
    }

    fun acceptNow() {
        if (stage == 3) return
        closing = false
        isFolding = false
        dragOffsetY = 0f
        stage = 3
        vm.acceptLanHandoff(latestPeer)
    }

    Box(Modifier.fillMaxSize()) {
        if (stage == 2 || scrimAlpha > 0.01f) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = scrimAlpha))
                    .then(
                        if (stage == 2) {
                            Modifier.pointerInput(Unit) {
                                awaitEachGesture {
                                    val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                                    val px = down.position.x / density
                                    val py = down.position.y / density
                                    // 触点落在展开态灵动岛区域内（含 6dp 容错）时绝不收拢，避免岛内切换设备误折回缩小态
                                    val inIsland = px in (animX.value - 6f)..(animX.value + animW.value + 6f) &&
                                        py in (animY.value - 6f)..(animY.value + animH.value + 6f)
                                    if (!inIsland) foldNow()
                                }
                            }
                        } else {
                            Modifier
                        },
                    ),
            )
        }

        val shape = RoundedCornerShape(animRadius)
        val islandMod = Modifier
            .offset { IntOffset((animX.value * density).roundToInt(), (animY.value * density).roundToInt()) }
            .width(animW)
            .height(animH)
            .graphicsLayer {
                alpha = animAlpha
                scaleX = animScaleX
                scaleY = animScaleY
                transformOrigin = TransformOrigin(0.5f, 0f)
            }
            .shadow(if (stage == 2) 20.dp else 8.dp, shape, clip = false)
            .clip(shape)
            .then(
                if (stage != 0) {
                    Modifier
                        .pointerInput(stage) {
                            detectVerticalDragGestures(
                                onDragEnd = {
                                    dragging = false
                                    when {
                                        dragOffsetY < -20f -> dismissNow()
                                        dragOffsetY > 18f && stage == 1 -> {
                                            livePosMs = latestPb.livePositionMs()
                                            isFolding = false
                                            stage = 2
                                            dragOffsetY = 0f
                                        }
                                        else -> {
                                            isFolding = true
                                            dragOffsetY = 0f
                                        }
                                    }
                                },
                                onDragCancel = {
                                    dragging = false
                                    isFolding = true
                                    dragOffsetY = 0f
                                },
                                onVerticalDrag = { _, dragAmount ->
                                    dragging = true
                                    val deltaDp = dragAmount / density
                                    dragOffsetY = (dragOffsetY + deltaDp * 0.55f).coerceIn(-30f, 22f)
                                },
                            )
                        }
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                            enabled = stage == 1,
                            onClick = {
                                livePosMs = pb.livePositionMs()
                                isFolding = false
                                stage = 2
                            },
                        )
                } else {
                    Modifier
                },
            )

        val islandBody: @Composable () -> Unit = {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
                if (compactAlpha > 0.01f) {
                    Box(
                        modifier = Modifier
                            .requiredWidth(compactW.dp)
                            .requiredHeight(compactH.dp)
                            .graphicsLayer { alpha = compactAlpha },
                        contentAlignment = Alignment.Center,
                    ) {
                        IslandCompactBody(
                            peer = peer,
                            pb = pb,
                            peerCount = activePeers.size,
                            hasCutout = hasCutout,
                            alignMode = alignMode,
                            cutoutWidthDp = lens.width,
                            compactHeightDp = compactH,
                            eqTick = eqTick,
                            primaryInk = primaryInk,
                            mutedInk = mutedInk,
                        )
                    }
                }
                if (expandedAlpha > 0.01f) {
                    Box(
                        modifier = Modifier
                            .requiredWidth(expandedW.dp)
                            .requiredHeight(expandedH.dp)
                            .graphicsLayer { alpha = expandedAlpha },
                        contentAlignment = Alignment.TopStart,
                    ) {
                        IslandExpandedBody(
                            peers = activePeers,
                            selectedPeer = peer,
                            pb = pb,
                            topPadDp = expandedTopPad,
                            livePosMs = livePosMs,
                            primaryInk = primaryInk,
                            mutedInk = mutedInk,
                            subtleBg = subtleBg,
                            enabled = stage == 2,
                            onSelectPeer = { chosen ->
                                selectedPeerId = chosen.id
                                chosen.playback?.let { livePosMs = it.livePositionMs() }
                            },
                            onAccept = { acceptNow() },
                            onDismiss = { dismissNow() },
                        )
                    }
                }
                if (successAlpha > 0.01f) {
                    Box(
                        modifier = Modifier
                            .requiredWidth(successW.dp)
                            .requiredHeight(successH.dp)
                            .graphicsLayer { alpha = successAlpha },
                        contentAlignment = Alignment.Center,
                    ) {
                        if (hasCutout && alignMode == "center") {
                            Row(
                                modifier = Modifier.fillMaxSize().padding(horizontal = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text("✓", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Color(0xFF34D399), modifier = Modifier.weight(1f))
                                Spacer(Modifier.width((lens.width + 10f).coerceAtLeast(26f).dp))
                                Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
                                    Text("已接续", fontSize = 11.sp, fontWeight = FontWeight.Medium, color = Color(0xFF34D399), maxLines = 1)
                                }
                            }
                        } else if (hasCutout && alignMode == "left") {
                            val sideClear = maxOf(compactH, compactH / 2f + lens.width / 2f + 4f)
                            Row(
                                modifier = Modifier.fillMaxSize(),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Spacer(Modifier.width(sideClear.dp))
                                Row(
                                    modifier = Modifier.weight(1f).padding(end = 12.dp),
                                    horizontalArrangement = Arrangement.spacedBy(5.dp, Alignment.End),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text("✓", fontSize = 12.5.sp, fontWeight = FontWeight.Bold, color = Color(0xFF34D399))
                                    Text("已接续", fontSize = 11.sp, fontWeight = FontWeight.Medium, color = Color(0xFF34D399), maxLines = 1)
                                }
                            }
                        } else if (hasCutout && alignMode == "right") {
                            val sideClear = maxOf(compactH, compactH / 2f + lens.width / 2f + 4f)
                            Row(
                                modifier = Modifier.fillMaxSize(),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Row(
                                    modifier = Modifier.weight(1f).padding(start = 12.dp),
                                    horizontalArrangement = Arrangement.spacedBy(5.dp, Alignment.Start),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text("✓", fontSize = 12.5.sp, fontWeight = FontWeight.Bold, color = Color(0xFF34D399))
                                    Text("已接续", fontSize = 11.sp, fontWeight = FontWeight.Medium, color = Color(0xFF34D399), maxLines = 1)
                                }
                                Spacer(Modifier.width(sideClear.dp))
                            }
                        } else {
                            Row(
                                modifier = Modifier.fillMaxSize().padding(horizontal = 10.dp),
                                horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text("✓", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Color(0xFF34D399))
                                Text("已接续至本机播放", fontSize = 11.5.sp, fontWeight = FontWeight.Medium, color = primaryInk, maxLines = 1)
                            }
                        }
                    }
                }
            }
        }

        if (hasCutout) {
            Box(
                modifier = islandMod
                    .background(Color.Black, shape)
                    .border(0.75.dp, borderCol, shape),
            ) {
                islandBody()
            }
        } else {
            GlassSurface(
                modifier = islandMod.border(0.75.dp, borderCol, shape),
                shape = shape,
                tone = GlassTone.Menu,
                nested = true,
                floating = true,
            ) {
                islandBody()
            }
        }
    }
}

@Composable
private fun IslandMiniCover(pb: LanPlaybackSummary, sizeDp: Int, radiusDp: Float) {
    val shape = RoundedCornerShape(radiusDp.dp)
    Box(
        modifier = Modifier
            .size(sizeDp.dp)
            .clip(shape)
            .background(Color(0x2864D2FF))
            .border(0.75.dp, if (pb.playing) Color(0x6664D2FF) else Color(0x28FFFFFF), shape),
        contentAlignment = Alignment.Center,
    ) {
        if (pb.coverUrl.isNotEmpty()) {
            AsyncImage(
                model = pb.coverUrl,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        } else {
            Text("♪", fontSize = (sizeDp * 0.52f).sp, fontWeight = FontWeight.Bold, color = ACCENT)
        }
    }
}

@Composable
private fun IslandEqBars(playing: Boolean, eqTick: Int, compactHeightDp: Float) {
    val heights = remember { floatArrayOf(5f, 11f, 7f, 12f, 6f, 10f) }
    val eqScale = (compactHeightDp / 32f).coerceIn(0.72f, 1.85f)
    val boxH = (13f * eqScale).roundToInt().coerceAtLeast(10)
    val barW = ((2.1f * eqScale * 2f).roundToInt() / 2f).coerceAtLeast(1.5f)
    val barGap = ((2f * eqScale * 2f).roundToInt() / 2f).coerceAtLeast(1.5f)
    val barRadius = (barW / 2f).dp
    val pausedH = (9f * eqScale).roundToInt().coerceAtLeast(6)
    if (playing) {
        Row(
            modifier = Modifier.height(boxH.dp),
            horizontalArrangement = Arrangement.spacedBy(barGap.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            for (i in 0..2) {
                val target = (heights[(eqTick + i * 2) % heights.size] * eqScale).coerceAtLeast(3f)
                val h by animateDpAsState(target.dp, tween(220), label = "eq-$i")
                Box(Modifier.width(barW.dp).height(h).clip(RoundedCornerShape(barRadius)).background(ACCENT))
            }
        }
    } else {
        Row(
            modifier = Modifier.height(boxH.dp),
            horizontalArrangement = Arrangement.spacedBy(barGap.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.width(barW.dp).height(pausedH.dp).clip(RoundedCornerShape(barRadius)).background(Color(0xFFF59E0B)))
            Box(Modifier.width(barW.dp).height(pausedH.dp).clip(RoundedCornerShape(barRadius)).background(Color(0xFFF59E0B)))
        }
    }
}

@Composable
private fun IslandMultiBadge(peerCount: Int, compactHeightDp: Float) {
    if (peerCount <= 1) return
    val eqScale = (compactHeightDp / 32f).coerceIn(0.72f, 1.85f)
    val rootScale = sqrt(eqScale)
    val fontSize = ((9.5f * rootScale * 2f).roundToInt() / 2f).coerceIn(8.5f, 12.5f)
    val padH = ((4.5f * rootScale * 2f).roundToInt() / 2f).coerceAtLeast(4f)
    val radius = (7f * rootScale).roundToInt().coerceAtLeast(6)
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(radius.dp))
            .background(Color(0x2864D2FF))
            .padding(horizontal = padH.dp, vertical = 1.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text("$peerCount", fontSize = fontSize.sp, fontWeight = FontWeight.Bold, color = ACCENT, maxLines = 1)
    }
}

@Composable
private fun IslandCompactBody(
    peer: LanDevice,
    pb: LanPlaybackSummary,
    peerCount: Int,
    hasCutout: Boolean,
    alignMode: String,
    cutoutWidthDp: Float,
    compactHeightDp: Float,
    eqTick: Int,
    primaryInk: Color,
    mutedInk: Color,
) {
    val coverSize = (compactHeightDp * 0.68f).roundToInt().coerceIn(14, 42)
    val coverRadius = coverSize / 2f
    val eqScale = (compactHeightDp / 32f).coerceIn(0.72f, 1.85f)
    val rootScale = sqrt(eqScale)
    when {
        hasCutout && alignMode == "center" -> {
            val multiExtraDp = if (peerCount > 1) (18f * rootScale).roundToInt().toFloat() else 0f
            // 同心对称灵动胶囊：左半圆帽（H×H）居中承载封面，右半圆帽镜像居中承载波形，
            // 封面、前摄镜头、音波条严格位于胶囊同一水平中轴线上。
            Row(
                modifier = Modifier.fillMaxSize(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier.size(compactHeightDp.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    IslandMiniCover(pb, coverSize, coverRadius)
                }
                Spacer(Modifier.weight(1f))
                Row(
                    modifier = Modifier.width((compactHeightDp + multiExtraDp).dp).fillMaxHeight(),
                    horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    IslandEqBars(pb.playing, eqTick, compactHeightDp)
                    IslandMultiBadge(peerCount, compactHeightDp)
                }
            }
        }
        hasCutout && alignMode == "left" -> {
            // 左孔：左端为摄像头纯黑端点不放任何内容，波形与圆形封面统一收敛在右侧，封面同心贴合右半圆帽
            val sideHoleClear = maxOf(compactHeightDp, compactHeightDp / 2f + cutoutWidthDp / 2f + 4f)
            Row(
                modifier = Modifier.fillMaxSize(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Spacer(Modifier.width(sideHoleClear.dp))
                Row(
                    modifier = Modifier.weight(1f).fillMaxHeight().padding(end = 2.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.End),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    IslandMultiBadge(peerCount, compactHeightDp)
                    IslandEqBars(pb.playing, eqTick, compactHeightDp)
                }
                Box(
                    modifier = Modifier.size(compactHeightDp.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    IslandMiniCover(pb, coverSize, coverRadius)
                }
            }
        }
        hasCutout && alignMode == "right" -> {
            // 右孔：右端为摄像头纯黑端点不放任何内容，圆形封面同心贴合左半圆帽、波形紧邻其右侧
            val sideHoleClear = maxOf(compactHeightDp, compactHeightDp / 2f + cutoutWidthDp / 2f + 4f)
            Row(
                modifier = Modifier.fillMaxSize(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier.size(compactHeightDp.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    IslandMiniCover(pb, coverSize, coverRadius)
                }
                Row(
                    modifier = Modifier.weight(1f).fillMaxHeight().padding(start = 2.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.Start),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    IslandEqBars(pb.playing, eqTick, compactHeightDp)
                    IslandMultiBadge(peerCount, compactHeightDp)
                }
                Spacer(Modifier.width(sideHoleClear.dp))
            }
        }
        else -> {
            val padStart = ((compactHeightDp - coverSize) / 2f).coerceAtLeast(4f)
            val padEnd = (11f * rootScale).roundToInt().coerceAtLeast(9)
            val gap = (7f * rootScale).roundToInt().coerceAtLeast(6)
            val titleSize = ((11.5f * rootScale * 2f).roundToInt() / 2f).coerceIn(10.5f, 13.5f)
            val subSize = ((9.5f * rootScale * 2f).roundToInt() / 2f).coerceIn(8.5f, 11f)
            Row(
                modifier = Modifier.fillMaxSize().padding(start = padStart.dp, end = padEnd.dp),
                horizontalArrangement = Arrangement.spacedBy(gap.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IslandMiniCover(pb, coverSize, coverRadius)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(0.5.dp, Alignment.CenterVertically)) {
                    Text(pb.name, fontSize = titleSize.sp, fontWeight = FontWeight.Medium, color = primaryInk, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text("${peer.name} · ${if (pb.playing) "正在播放" else "已暂停"}", fontSize = subSize.sp, color = mutedInk, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                IslandEqBars(pb.playing, eqTick, compactHeightDp)
                IslandMultiBadge(peerCount, compactHeightDp)
            }
        }
    }
}

@Composable
private fun IslandExpandedBody(
    peers: List<LanDevice>,
    selectedPeer: LanDevice,
    pb: LanPlaybackSummary,
    topPadDp: Float,
    livePosMs: Long,
    primaryInk: Color,
    mutedInk: Color,
    subtleBg: Color,
    enabled: Boolean,
    onSelectPeer: (LanDevice) -> Unit,
    onAccept: () -> Unit,
    onDismiss: () -> Unit,
) {
    val hasMulti = peers.size > 1
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(start = 15.dp, end = 15.dp, top = topPadDp.dp, bottom = 12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().height(18.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(7.dp).clip(CircleShape).background(if (pb.playing) Color(0xFF34D399) else Color(0xFFF59E0B)))
            Text(
                if (hasMulti) {
                    "多设备可接续 · ${peers.size} 台在线"
                } else {
                    "来自 ${selectedPeer.name} (${handoffPlatformLabel(selectedPeer.platform)}) · ${if (pb.playing) "正在播放" else "已暂停"}"
                },
                fontSize = 11.sp,
                fontWeight = FontWeight.Medium,
                color = mutedInk,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            Text(
                "✕",
                fontSize = 12.sp,
                color = mutedInk,
                modifier = Modifier
                    .clickable(
                        enabled = enabled,
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        onClick = onDismiss,
                    )
                    .padding(horizontal = 4.dp, vertical = 2.dp),
            )
        }

        if (hasMulti) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(24.dp)
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                for (dev in peers) {
                    val active = dev.id == selectedPeer.id
                    val pillShape = RoundedCornerShape(12.dp)
                    Row(
                        modifier = Modifier
                            .height(24.dp)
                            .clip(pillShape)
                            .background(if (active) Color(0x2864D2FF) else subtleBg)
                            .border(0.75.dp, if (active) Color(0x8864D2FF) else Color.Transparent, pillShape)
                            .clickable(enabled = enabled) { onSelectPeer(dev) }
                            .padding(horizontal = 9.dp),
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(
                            Modifier
                                .size(6.dp)
                                .clip(CircleShape)
                                .background(if (dev.playback?.playing == true) Color(0xFF34D399) else Color(0xFFF59E0B)),
                        )
                        Text(
                            dev.name.ifBlank { handoffPlatformLabel(dev.platform) },
                            fontSize = 11.sp,
                            fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
                            color = if (active) ACCENT else primaryInk,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.widthIn(max = 112.dp),
                        )
                    }
                }
            }
        }

        Row(
            modifier = Modifier.fillMaxWidth().height(48.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IslandMiniCover(pb, 46, 11f)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(pb.name, fontSize = 14.5.sp, fontWeight = FontWeight.Bold, color = primaryInk, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(pb.singer.ifBlank { "未知歌手" }, fontSize = 11.5.sp, color = mutedInk, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                    if (pb.durationMs > 0L) {
                        Text("${formatIslandTime(livePosMs)} / ${formatIslandTime(pb.durationMs)}", fontSize = 10.5.sp, color = mutedInk, maxLines = 1)
                    }
                }
                if (pb.durationMs > 0L) {
                    val ratio = (livePosMs.toFloat() / pb.durationMs.toFloat()).coerceIn(0f, 1f)
                    Box(Modifier.fillMaxWidth().height(3.dp).clip(RoundedCornerShape(1.5.dp)).background(Color(0x28FFFFFF))) {
                        Box(Modifier.fillMaxWidth(ratio).fillMaxHeight().clip(RoundedCornerShape(1.5.dp)).background(ACCENT))
                    }
                }
            }
        }

        Row(Modifier.fillMaxWidth().height(35.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Box(
                modifier = Modifier
                    .weight(1f)
                    .height(35.dp)
                    .pressDeform()
                    .clip(RoundedCornerShape(18.dp))
                    .background(ACCENT)
                    .clickable(enabled = enabled, onClick = onAccept),
                contentAlignment = Alignment.Center,
            ) {
                Text("接续播放", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = ON_ACCENT, maxLines = 1)
            }
            Box(
                modifier = Modifier
                    .width(80.dp)
                    .height(35.dp)
                    .pressDeform()
                    .clip(RoundedCornerShape(18.dp))
                    .background(subtleBg)
                    .clickable(enabled = enabled, onClick = onDismiss),
                contentAlignment = Alignment.Center,
            ) {
                Text("关闭", fontSize = 13.sp, fontWeight = FontWeight.Medium, color = primaryInk, maxLines = 1)
            }
        }
    }
}
