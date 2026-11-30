package com.lxlia.player.ui

import android.graphics.Paint
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lxlia.player.audio.SoundfieldMath
import com.lxlia.player.audio.SoundfieldNodeState
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.roundToInt

private fun sfPlatformLabel(p: String): String = when (p) {
    "win32", "windows" -> "Windows"
    "android" -> "Android"
    "harmony", "harmonyos" -> "HarmonyOS"
    "darwin", "macos" -> "macOS"
    else -> p.ifEmpty { "设备" }
}

private val SF_ROLE_OPTIONS = listOf(
    "auto" to "自动",
    "full" to "全频",
    "left" to "左 L",
    "right" to "右 R",
    "center" to "中置",
    "sub" to "低音",
    "surround" to "环绕",
)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SoundfieldSheetContent(
    vm: AppViewModel,
    topPadding: Dp,
    bottomPadding: Dp,
) {
    val snap = vm.soundfieldState
    val nodes = snap.nodes
    var selectedId by remember { mutableStateOf(snap.selfId) }
    var ctxNodeId by remember { mutableStateOf<String?>(null) }
    var presetName by remember { mutableStateOf("") }
    var draggingId by remember { mutableStateOf<String?>(null) }
    var dragPos by remember { mutableStateOf<Pair<Float, Float>?>(null) }
    var lastDragSendAt by remember { mutableStateOf(0L) }

    LaunchedEffect(nodes) {
        if (nodes.none { it.id == selectedId }) {
            selectedId = nodes.firstOrNull()?.id ?: snap.selfId
        }
    }

    val latestNodes by rememberUpdatedState(nodes)
    val accentColor = ACCENT
    val textColor = TEXT
    val mutedColor = MUTED
    val onAccentColor = ON_ACCENT
    val chipBg = CHIP_BG

    val joinedIds = remember(nodes) { nodes.map { it.id }.toSet() }
    val nearbyAvail = remember(vm.devices, joinedIds) {
        vm.devices.filter { it.id.isNotEmpty() && it.id !in joinedIds }
    }
    val sfActive = vm.soundfieldActive()
    val selectedNode: SoundfieldNodeState? = nodes.firstOrNull { it.id == selectedId } ?: nodes.firstOrNull { it.isSelf } ?: nodes.firstOrNull()
    val bannerText = when {
        vm.soundfieldCalibrating && vm.soundfieldCalStatus.isNotEmpty() -> vm.soundfieldCalStatus
        snap.syncState == "checking" && snap.syncText.isNotEmpty() -> snap.syncText
        vm.soundfieldCalStatus.isNotEmpty() -> vm.soundfieldCalStatus
        else -> ""
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(start = 20.dp, end = 20.dp, top = topPadding, bottom = bottomPadding),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        if (bannerText.isNotEmpty()) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(accentColor.copy(alpha = 0.14f))
                    .border(1.dp, accentColor.copy(alpha = 0.32f), RoundedCornerShape(14.dp))
                    .padding(horizontal = 14.dp, vertical = 10.dp),
            ) {
                Text(bannerText, fontSize = 12.5.sp, color = accentColor, lineHeight = 18.sp)
            }
        }

        // Preset selector pills
        FlowRow(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            SoundfieldMath.PRESETS.forEach { preset ->
                val active = snap.preset == preset.id
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(999.dp))
                        .background(if (active) accentColor else chipBg)
                        .clickable { vm.applySoundfieldPreset(preset.id) }
                        .padding(horizontal = 13.dp, vertical = 7.dp),
                ) {
                    Text(
                        preset.label,
                        fontSize = 12.5.sp,
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                        color = if (active) onAccentColor else textColor,
                    )
                }
            }
        }

        // Interactive 2D Room Stage Canvas
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(20.dp))
                .background(chipBg)
                .border(1.dp, textColor.copy(alpha = 0.08f), RoundedCornerShape(20.dp))
                .padding(8.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Canvas(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(262.dp)
                    .pointerInput(Unit) {
                        detectTapGestures(
                            onTap = { tapOffset ->
                                val w = size.width.toFloat()
                                val h = size.height.toFloat()
                                val cx = w * 0.5f
                                val cy = h * 0.50f
                                val radius = min(w * 0.35f, h * 0.35f)
                                val hitR = 34.dp.toPx()
                                val hit = latestNodes.minByOrNull { n ->
                                    hypot((tapOffset.x - (cx + n.x * radius)).toDouble(), (tapOffset.y - (cy + n.y * radius)).toDouble())
                                }
                                if (hit != null) {
                                    val dist = hypot((tapOffset.x - (cx + hit.x * radius)).toDouble(), (tapOffset.y - (cy + hit.y * radius)).toDouble())
                                    if (dist <= hitR) {
                                        selectedId = hit.id
                                        ctxNodeId = null
                                        return@detectTapGestures
                                    }
                                }
                                ctxNodeId = null
                            },
                            onLongPress = { pressOffset ->
                                val w = size.width.toFloat()
                                val h = size.height.toFloat()
                                val cx = w * 0.5f
                                val cy = h * 0.50f
                                val radius = min(w * 0.35f, h * 0.35f)
                                val hitR = 38.dp.toPx()
                                val hit = latestNodes.minByOrNull { n ->
                                    hypot((pressOffset.x - (cx + n.x * radius)).toDouble(), (pressOffset.y - (cy + n.y * radius)).toDouble())
                                }
                                if (hit != null) {
                                    val dist = hypot((pressOffset.x - (cx + hit.x * radius)).toDouble(), (pressOffset.y - (cy + hit.y * radius)).toDouble())
                                    if (dist <= hitR) {
                                        selectedId = hit.id
                                        ctxNodeId = hit.id
                                    }
                                }
                            },
                        )
                    }
                    .pointerInput(Unit) {
                        detectDragGestures(
                            onDragStart = { start ->
                                val w = size.width.toFloat()
                                val h = size.height.toFloat()
                                val cx = w * 0.5f
                                val cy = h * 0.50f
                                val radius = min(w * 0.35f, h * 0.35f)
                                val hitR = 38.dp.toPx()
                                val hit = latestNodes.minByOrNull { n ->
                                    hypot((start.x - (cx + n.x * radius)).toDouble(), (start.y - (cy + n.y * radius)).toDouble())
                                }
                                if (hit != null) {
                                    val dist = hypot((start.x - (cx + hit.x * radius)).toDouble(), (start.y - (cy + hit.y * radius)).toDouble())
                                    if (dist <= hitR) {
                                        selectedId = hit.id
                                        ctxNodeId = null
                                        draggingId = hit.id
                                        dragPos = hit.x to hit.y
                                    }
                                }
                            },
                            onDragEnd = {
                                val id = draggingId
                                val pos = dragPos
                                draggingId = null
                                dragPos = null
                                if (id != null && pos != null) {
                                    vm.updateSoundfieldNode(id, x = pos.first, y = pos.second, dragging = false)
                                }
                            },
                            onDragCancel = {
                                draggingId = null
                                dragPos = null
                            },
                            onDrag = { change, _ ->
                                val id = draggingId ?: return@detectDragGestures
                                change.consume()
                                val w = size.width.toFloat()
                                val h = size.height.toFloat()
                                val cx = w * 0.5f
                                val cy = h * 0.50f
                                val radius = min(w * 0.35f, h * 0.35f).coerceAtLeast(1f)
                                var nx = (change.position.x - cx) / radius
                                var ny = (change.position.y - cy) / radius
                                val d = hypot(nx.toDouble(), ny.toDouble()).toFloat()
                                if (d > 1f) { nx /= d; ny /= d }
                                nx = (nx * 100f).roundToInt() / 100f
                                ny = (ny * 100f).roundToInt() / 100f
                                dragPos = nx to ny
                                val now = System.currentTimeMillis()
                                if (now - lastDragSendAt >= 60L) {
                                    lastDragSendAt = now
                                    vm.updateSoundfieldNode(id, x = nx, y = ny, dragging = true)
                                }
                            },
                        )
                    },
            ) {
                val w = size.width
                val h = size.height
                val cx = w * 0.5f
                val cy = h * 0.50f
                val radius = min(w * 0.35f, h * 0.35f)
                val selfBlue = if (AppAppearance.light) Color(0xFF0284C7) else Color(0xFF38BDF8)

                drawCircle(
                    brush = Brush.radialGradient(
                        colors = listOf(selfBlue.copy(alpha = 0.20f), Color.Transparent),
                        center = Offset(cx, cy),
                        radius = radius * 1.15f,
                    ),
                    radius = radius * 1.15f,
                    center = Offset(cx, cy),
                )

                listOf(0.36f, 0.68f, 1.0f).forEach { frac ->
                    drawCircle(
                        color = textColor.copy(alpha = if (frac == 1f) 0.16f else 0.10f),
                        radius = radius * frac,
                        center = Offset(cx, cy),
                        style = Stroke(width = if (frac == 1f) 1.5.dp.toPx() else 1.dp.toPx()),
                    )
                }

                val dash = PathEffect.dashPathEffect(floatArrayOf(10f, 10f), 0f)
                drawLine(textColor.copy(alpha = 0.08f), Offset(cx - radius, cy), Offset(cx + radius, cy), strokeWidth = 1.dp.toPx(), pathEffect = dash)
                drawLine(textColor.copy(alpha = 0.08f), Offset(cx, cy - radius), Offset(cx, cy + radius), strokeWidth = 1.dp.toPx(), pathEffect = dash)

                val labelPaint = Paint().apply {
                    isAntiAlias = true
                    textAlign = Paint.Align.CENTER
                    textSize = 11.sp.toPx()
                    color = mutedColor.toArgb()
                }
                drawContext.canvas.nativeCanvas.apply {
                    drawText("前方声场", cx, maxOf(14.dp.toPx(), cy - radius - 8.dp.toPx()), labelPaint)
                    drawText("后置环绕", cx, minOf(h - 6.dp.toPx(), cy + radius + 16.dp.toPx()), labelPaint)
                    drawText("左", cx - radius - 14.dp.toPx(), cy + 4.dp.toPx(), labelPaint)
                    drawText("右", cx + radius + 14.dp.toPx(), cy + 4.dp.toPx(), labelPaint)
                }

                // Connection rays
                nodes.forEach { n ->
                    val nx = if (draggingId == n.id && dragPos != null) dragPos!!.first else n.x
                    val ny = if (draggingId == n.id && dragPos != null) dragPos!!.second else n.y
                    val px = cx + nx * radius
                    val py = cy + ny * radius
                    val sel = n.id == selectedId
                    drawLine(
                        color = when {
                            n.isSelf -> selfBlue
                            sel -> textColor.copy(alpha = 0.65f)
                            else -> textColor.copy(alpha = 0.22f)
                        },
                        start = Offset(cx, cy),
                        end = Offset(px, py),
                        strokeWidth = if (n.isSelf || sel) 2.2.dp.toPx() else 1.2.dp.toPx(),
                    )
                }

                // Listener center badge
                val centerR = 16.dp.toPx()
                drawCircle(color = chipBg, radius = centerR, center = Offset(cx, cy))
                drawCircle(color = textColor.copy(alpha = 0.25f), radius = centerR, center = Offset(cx, cy), style = Stroke(width = 1.4.dp.toPx()))
                val centerPaint = Paint().apply {
                    isAntiAlias = true
                    textAlign = Paint.Align.CENTER
                    textSize = 10.5.sp.toPx()
                    color = textColor.toArgb()
                    isFakeBoldText = true
                }
                drawContext.canvas.nativeCanvas.drawText("听众", cx, cy + 4.dp.toPx(), centerPaint)

                // Device orbs: Blue = THIS device (isSelf); dashed ring = selected for tuning
                val badgePaint = Paint().apply {
                    isAntiAlias = true
                    textAlign = Paint.Align.CENTER
                    textSize = 11.5.sp.toPx()
                    isFakeBoldText = true
                }
                val namePaint = Paint().apply {
                    isAntiAlias = true
                    textAlign = Paint.Align.CENTER
                    textSize = 11.sp.toPx()
                }
                val selDash = PathEffect.dashPathEffect(floatArrayOf(8f, 6f), 0f)
                nodes.forEach { n ->
                    val nx = if (draggingId == n.id && dragPos != null) dragPos!!.first else n.x
                    val ny = if (draggingId == n.id && dragPos != null) dragPos!!.second else n.y
                    val px = cx + nx * radius
                    val py = cy + ny * radius
                    val sel = n.id == selectedId
                    val isMe = n.isSelf
                    val lvl = n.level.coerceIn(0f, 1f)
                    if (lvl > 0.02f) {
                        drawCircle(
                            color = (if (isMe) selfBlue else textColor).copy(alpha = (0.20f + lvl * 0.42f).coerceAtMost(0.75f)),
                            radius = (23 + lvl * 15).dp.toPx(),
                            center = Offset(px, py),
                            style = Stroke(width = 2.dp.toPx()),
                        )
                    }
                    if (sel) {
                        drawCircle(
                            color = if (isMe) selfBlue else textColor.copy(alpha = 0.9f),
                            radius = 25.dp.toPx(),
                            center = Offset(px, py),
                            style = Stroke(width = 1.8.dp.toPx(), pathEffect = selDash),
                        )
                    }
                    val orbR = (if (sel) 21 else 19).dp.toPx()
                    drawCircle(
                        color = if (isMe) selfBlue else chipBg,
                        radius = orbR,
                        center = Offset(px, py),
                    )
                    drawCircle(
                        color = when {
                            isMe -> if (AppAppearance.light) Color(0xFF0369A1) else Color(0xFFE0F2FE)
                            n.status == "connected" -> textColor.copy(alpha = 0.36f)
                            else -> Color(0xFFFBBF24)
                        },
                        radius = orbR,
                        center = Offset(px, py),
                        style = Stroke(width = (if (isMe) 2.2 else 1.5).dp.toPx()),
                    )
                    badgePaint.color = if (isMe) (if (AppAppearance.light) android.graphics.Color.WHITE else 0xFF06131F.toInt()) else textColor.toArgb()
                    drawContext.canvas.nativeCanvas.drawText(n.badge, px, py + 4.dp.toPx(), badgePaint)
                    namePaint.color = if (isMe) selfBlue.toArgb() else textColor.toArgb()
                    namePaint.isFakeBoldText = isMe
                    val shortName = n.name.take(9) + if (isMe) " (本机)" else ""
                    drawContext.canvas.nativeCanvas.drawText(shortName, px, minOf(h - 4.dp.toPx(), py + 34.dp.toPx()), namePaint)
                }
            }
            val ctxNode = ctxNodeId?.let { cid -> nodes.firstOrNull { it.id == cid } }
            if (ctxNode != null) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 4.dp, vertical = 4.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .background(accentColor.copy(alpha = 0.16f))
                        .border(1.dp, accentColor.copy(alpha = 0.32f), RoundedCornerShape(14.dp))
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        if (ctxNode.isSelf) "${ctxNode.name} (本机)" else ctxNode.name,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = textColor,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(999.dp))
                            .background(chipBg)
                            .clickable {
                                ctxNodeId = null
                                vm.recheckSoundfieldSync()
                            }
                            .padding(horizontal = 10.dp, vertical = 6.dp),
                    ) {
                        Text("刷新同步", fontSize = 11.5.sp, color = textColor)
                    }
                    if (!ctxNode.isSelf) {
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(Color(0x28FF6B6B))
                                .clickable {
                                    val id = ctxNode.id
                                    ctxNodeId = null
                                    vm.removeSoundfieldDevice(id)
                                }
                                .padding(horizontal = 10.dp, vertical = 6.dp),
                        ) {
                            Text("移出", fontSize = 11.5.sp, color = Color(0xFFFF6B6B))
                        }
                    }
                    if (sfActive) {
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(Color(0x28FF6B6B))
                                .clickable {
                                    ctxNodeId = null
                                    vm.leaveSoundfieldSlave()
                                }
                                .padding(horizontal = 10.dp, vertical = 6.dp),
                        ) {
                            Text("退出声场", fontSize = 11.5.sp, color = Color(0xFFFF6B6B))
                        }
                    }
                }
            }
            Text(
                "蓝色圆球为本机 · 拖动摆位，长按设备可刷新同步或退出",
                fontSize = 11.5.sp,
                color = mutedColor,
                modifier = Modifier.padding(bottom = 4.dp),
            )
        }

        // Nearby LAN devices tray
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("附近可用设备", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = mutedColor)
            if (nearbyAvail.isEmpty()) {
                Text(
                    "未发现更多同局域网在线设备，请确认手机/平板/电脑连接同一 Wi‑Fi 且已打开 LxMine。",
                    fontSize = 12.5.sp,
                    color = mutedColor,
                    lineHeight = 18.sp,
                )
            } else {
                nearbyAvail.forEach { dev ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(chipBg)
                            .padding(horizontal = 14.dp, vertical = 11.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(dev.name.ifEmpty { "LxMine 设备" }, fontSize = 14.sp, fontWeight = FontWeight.Medium, color = textColor, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text("${sfPlatformLabel(dev.platform)} · ${dev.address}", fontSize = 12.sp, color = mutedColor, maxLines = 1)
                        }
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(accentColor)
                                .clickable {
                                    vm.inviteSoundfieldDevice(dev.id)
                                    selectedId = dev.id
                                }
                                .padding(horizontal = 13.dp, vertical = 7.dp),
                        ) {
                            Text("+ 加入声场", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = onAccentColor)
                        }
                    }
                }
            }
        }

        // Selected node tuning card
        if (selectedNode != null) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(18.dp))
                    .background(chipBg)
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text("${selectedNode.name} (${selectedNode.badge})", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = textColor, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        val st = when {
                            selectedNode.isSelf -> "本机"
                            selectedNode.status == "connected" -> if (selectedNode.rttMs > 0f) "已同步 · RTT ${selectedNode.rttMs}ms" else "已同步"
                            selectedNode.status == "inviting" -> "连接加入中…"
                            else -> "自动重连中…"
                        }
                        Text("${sfPlatformLabel(selectedNode.platform)} · $st", fontSize = 12.sp, color = mutedColor)
                    }
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(999.dp))
                            .background(accentColor.copy(alpha = 0.16f))
                            .clickable { vm.chimeSoundfieldNode(selectedNode.id) }
                            .padding(horizontal = 12.dp, vertical = 6.dp),
                    ) {
                        Text("试音", fontSize = 12.5.sp, fontWeight = FontWeight.Medium, color = accentColor)
                    }
                    if (nodes.size > 1) {
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(Color(0x28FF6B6B))
                                .clickable {
                                    if (selectedNode.isSelf) {
                                        vm.leaveSoundfieldSlave()
                                    } else {
                                        vm.removeSoundfieldDevice(selectedNode.id)
                                        selectedId = snap.selfId
                                    }
                                }
                                .padding(horizontal = 12.dp, vertical = 6.dp),
                        ) {
                            Text(if (selectedNode.isSelf) "退出" else "移出", fontSize = 12.5.sp, fontWeight = FontWeight.Medium, color = Color(0xFFFF6B6B))
                        }
                    }
                }

                // Role selector pills
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    SF_ROLE_OPTIONS.forEach { (rid, rlabel) ->
                        val active = selectedNode.role == rid
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(if (active) accentColor else textColor.copy(alpha = 0.07f))
                                .clickable { vm.updateSoundfieldNode(selectedNode.id, role = rid) }
                                .padding(horizontal = 10.dp, vertical = 6.dp),
                        ) {
                            Text(rlabel, fontSize = 12.sp, fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal, color = if (active) onAccentColor else textColor)
                        }
                    }
                }

                // Volume slider
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("独立音量", fontSize = 12.5.sp, color = mutedColor)
                        Text("${(selectedNode.gain * 100f).roundToInt()}%", fontSize = 12.5.sp, fontWeight = FontWeight.Medium, color = accentColor)
                    }
                    GlassSlider(
                        value = (selectedNode.gain * 100f).coerceIn(0f, 150f),
                        onValueChange = { v -> vm.updateSoundfieldNode(selectedNode.id, gain = (v / 100f).coerceIn(0f, 1.5f)) },
                        valueRange = 0f..150f,
                        step = 1f,
                    )
                }

                // Delay fine-tune slider + precision nudge
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("延时微调", fontSize = 12.5.sp, color = mutedColor)
                        val dInt = selectedNode.delayMs.roundToInt()
                        Text("${if (dInt >= 0) "+" else ""}${dInt}ms", fontSize = 12.5.sp, fontWeight = FontWeight.Medium, color = accentColor)
                    }
                    GlassSlider(
                        value = selectedNode.delayMs.coerceIn(-180f, 180f),
                        onValueChange = { v -> vm.updateSoundfieldNode(selectedNode.id, delayMs = v.roundToInt().toFloat()) },
                        valueRange = -180f..180f,
                        step = 1f,
                    )
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        listOf(-5 to "-5ms", -1 to "-1ms", 0 to "归零", 1 to "+1ms", 5 to "+5ms").forEach { (delta, lbl) ->
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(textColor.copy(alpha = 0.08f))
                                    .clickable {
                                        val next = if (delta == 0) 0f else (selectedNode.delayMs + delta).coerceIn(-180f, 180f)
                                        vm.updateSoundfieldNode(selectedNode.id, delayMs = next)
                                    }
                                    .padding(horizontal = 9.dp, vertical = 5.dp),
                            ) {
                                Text(lbl, fontSize = 11.5.sp, color = textColor)
                            }
                        }
                    }
                    if (selectedNode.autoHaasDelayMs > 0.1f) {
                        Text("距离自动补偿 +${selectedNode.autoHaasDelayMs}ms", fontSize = 11.5.sp, color = accentColor)
                    }
                }
            }
        }

        // Room presets
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("房间方案预设", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = mutedColor)
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(12.dp))
                        .background(chipBg)
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                ) {
                    if (presetName.isEmpty()) {
                        Text("命名当前摆位（如：书房 2.0）", fontSize = 13.sp, color = mutedColor, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    BasicTextField(
                        value = presetName,
                        onValueChange = { presetName = it.take(24) },
                        singleLine = true,
                        textStyle = TextStyle(color = textColor, fontSize = 13.sp),
                        cursorBrush = SolidColor(accentColor),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(12.dp))
                        .background(accentColor.copy(alpha = 0.18f))
                        .clickable {
                            vm.saveSoundfieldRoomPreset(presetName)
                            presetName = ""
                        }
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                ) {
                    Text("保存方案", fontSize = 13.sp, fontWeight = FontWeight.Medium, color = accentColor)
                }
            }
            if (snap.presets.isEmpty()) {
                Text("调整好设备摆位与延时后，可保存为房间方案，下次一键恢复。", fontSize = 12.sp, color = mutedColor)
            } else {
                snap.presets.forEach { p ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(chipBg)
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(p.name, fontSize = 14.sp, fontWeight = FontWeight.Medium, color = textColor, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text("${p.nodes.size} 台设备", fontSize = 12.sp, color = mutedColor)
                        }
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(accentColor)
                                .clickable { vm.applySoundfieldRoomPreset(p.id, p.name) }
                                .padding(horizontal = 12.dp, vertical = 6.dp),
                        ) {
                            Text("一键恢复", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = onAccentColor)
                        }
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(textColor.copy(alpha = 0.08f))
                                .clickable { vm.deleteSoundfieldRoomPreset(p.id) }
                                .padding(horizontal = 10.dp, vertical = 6.dp),
                        ) {
                            Text("删除", fontSize = 12.sp, color = mutedColor)
                        }
                    }
                }
            }
        }

        if (sfActive) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(16.dp))
                        .background(chipBg)
                        .clickable { vm.leaveSoundfieldSlave() }
                        .padding(vertical = 13.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("退出声场", fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = textColor)
                }
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(16.dp))
                        .background(Color(0x26FF6B6B))
                        .clickable { vm.dissolveSoundfield() }
                        .padding(vertical = 13.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text("解散声场", fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFFFF6B6B))
                }
            }
        }
    }
}

@Composable
fun SoundfieldInviteDialog(vm: AppViewModel) {
    val inv = vm.soundfieldState.pendingInvite ?: return
    GlassDialog(onDismiss = { vm.respondSoundfieldInvite(false) }) {
        Text("收到自组声场 Beta 邀请", fontSize = 19.sp, fontWeight = FontWeight.Bold, color = TEXT)
        Text(
            "「${inv.masterName}」邀请本机加入空间声场，加入后可从播放页右上角随时同步调节。",
            fontSize = 14.sp,
            color = TEXT,
            lineHeight = 20.sp,
        )
        if (inv.songName.isNotEmpty()) {
            Text(
                "正在播放：${inv.songName}${if (inv.songArtist.isNotEmpty()) " - ${inv.songArtist}" else ""}",
                fontSize = 13.sp,
                color = ACCENT,
            )
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.End)) {
            SheetHeaderTextAction("拒绝", color = MUTED) { vm.respondSoundfieldInvite(false) }
            SheetHeaderTextAction("加入声场", color = ACCENT) { vm.respondSoundfieldInvite(true) }
        }
    }
}
