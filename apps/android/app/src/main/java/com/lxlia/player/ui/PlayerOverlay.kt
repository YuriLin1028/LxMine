package com.lxlia.player.ui

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.ui.draw.clip
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lxlia.player.model.MINE_RADIO_MODES

/**
 * 播放详情页原生层：舞台与歌词由 Web 渲染，这里只保留顶排操作球与空歌词提示。
 * 顶排与二级页顶栏同一水平线（视觉球顶 statusInset + 6vp）。
 */
@Composable
fun PlayerOverlay(vm: AppViewModel, controlsReveal: androidx.compose.runtime.State<Float>) {
    val show = vm.showPlayer
    var mounted by remember { mutableStateOf(false) }
    val reveal = remember { androidx.compose.animation.core.Animatable(0f) }
    LaunchedEffect(show) {
        if (show) {
            mounted = true
            // 从沉浸态退出后再进详情页，控件应该是可见的。
            vm.positionMs = com.lxlia.player.audio.PlaybackController.positionMs
            reveal.animateTo(
                targetValue = 1f,
                animationSpec = spring(dampingRatio = 0.94f, stiffness = 460f),
            )
        } else if (mounted) {
            reveal.animateTo(
                targetValue = 0f,
                animationSpec = spring(dampingRatio = 0.98f, stiffness = 560f),
            )
            mounted = false
        }
    }
    if (!mounted) return
    val controlsVisible = vm.stageControlsVisible
    val topOffset = (vm.statusInset + 6).dp
    Box(
        Modifier
            .fillMaxSize()
            .playerChromeVisibility(controlsVisible, controlsReveal, (-12).dp, gateInput = false)
            .graphicsLayer {
                alpha = reveal.value
                translationY = (1f - reveal.value) * 160f
            },
    ) {
        // 无歌词时的占位由舞台自己绘制（与鸿蒙一致），原生层只在解析地址时给一句提示。
        if (show && vm.resolving && !vm.playing) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(
                    "正在准备音乐…",
                    fontSize = 18.sp,
                    color = TEXT,
                    modifier = Modifier.graphicsLayer { alpha = 0.7f },
                )
            }
        }
        if (!show && reveal.value < 0.05f) return@Box
        val topWash = if (AppAppearance.light) Color(0x70EEF1F6) else Color(0x6E080A0E)
        Box(
            Modifier
                .fillMaxWidth()
                .height((vm.statusInset + 86).dp)
                .background(Brush.verticalGradient(listOf(topWash, Color.Transparent)))
        )
        val sideStart = maxOf(if (vm.wide) 32f else 14f, vm.leftInset + 10f).dp
        val sideEnd = maxOf(if (vm.wide) 32f else 14f, vm.rightInset + 10f).dp
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .blockHiddenPlayerChrome(controlsVisible)
                .pointerInput(Unit) { detectTapGestures { } }
                .pointerInput(Unit) {
                    var dragY = 0f
                    var dismissed = false
                    val thresholdPx = 48.dp.toPx()
                    detectVerticalDragGestures(
                        onDragStart = { dragY = 0f; dismissed = false },
                        onDragEnd = { dragY = 0f; dismissed = false },
                        onDragCancel = { dragY = 0f; dismissed = false },
                        onVerticalDrag = { _, delta ->
                            dragY += delta
                            if (!dismissed && dragY > thresholdPx) {
                                dismissed = true
                                vm.showPlayer = false
                            }
                        },
                    )
                }
                .padding(start = sideStart, end = sideEnd, top = topOffset),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(if (vm.wide) 8.dp else 5.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                MaterialIconButton("ic_back.svg", "返回", diameter = 38.dp, onClick = { vm.showPlayer = false })
                if (vm.roamMode && vm.wide) {
                    GlassSurface(
                        shape = RoundedCornerShape(18.dp),
                        interactive = false,
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            Box(Modifier.size(7.dp).clip(CircleShape).background(ACCENT))
                            Text("随心听模式", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = TEXT, maxLines = 1)
                        }
                    }
                }
                Spacer(Modifier.weight(1f))
                // 统一对齐鸿蒙顶栏顺序：投播 -> 自组声场 -> 分享 -> 耳返 -> 动效 -> 沉浸
                CastBall(vm)
                val sfActive = vm.soundfieldActive()
                MaterialIconButton(
                    icon = if (sfActive) "ic_soundfield_on.svg" else "ic_soundfield.svg",
                    label = "自组声场 Beta",
                    diameter = 38.dp,
                    selected = sfActive,
                    systemSymbol = false,
                    onClick = { vm.openSheet("自组声场") },
                )
                val shareContext = androidx.compose.ui.platform.LocalContext.current
                MaterialIconButton("ic_share_official.svg", "分享歌曲", diameter = 38.dp, onClick = {
                    android.os.Handler(android.os.Looper.getMainLooper()).post {
                        vm.shareCurrent(shareContext)
                    }
                })
                MaterialIconButton(
                    icon = if (vm.earMonitorState.active) "mic_on.svg" else "mic.svg",
                    label = "耳返",
                    diameter = 38.dp,
                    selected = vm.earMonitorState.active,
                    systemSymbol = false,
                    onClick = { vm.openSheet("耳返监听") },
                )
                StyleBall(vm)
                // 横屏与竖屏统一显示沉浸模式入口；双指上滑或返回键退出沉浸。
                MaterialIconButton("fullscreen.svg", "沉浸模式", diameter = 38.dp, onClick = { vm.toggleStageControls(false) })
            }
            if (vm.roamMode && !vm.wide) {
                GlassSurface(
                    shape = RoundedCornerShape(15.dp),
                    interactive = false,
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 11.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Box(Modifier.size(7.dp).clip(CircleShape).background(ACCENT))
                        Text("随心听模式", fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, color = TEXT, maxLines = 1)
                    }
                }
            }
        }
    }
}

/** 构造与鸿蒙 NativePlayer / AlignedSettings 完全一致的「选择动效」锚点毛玻璃菜单项。 */
internal fun buildStyleMenuItems(
    vm: AppViewModel,
    onShowSmartTip: () -> Unit,
): List<GlassMenuItem> = MINE_RADIO_MODES.map { mode ->
    val selected = vm.styleName == mode.id
    val isSmart = mode.id == com.lxlia.player.audio.SMART_STAGE_MODE_ID
    GlassMenuItem(
        label = mode.label,
        selected = selected,
        subtitle = if (isSmart && selected && vm.resolvedStyleLabel().isNotEmpty()) "当前匹配：${vm.resolvedStyleLabel()}" else "",
        badgeText = if (isSmart) "!" else "",
        showCheck = true,
        onBadgeClick = if (isSmart) onShowSmartTip else null,
        onClick = { vm.setStyleName(mode.id) },
    )
}

@Composable
private fun StyleBall(vm: AppViewModel) {
    var tipOpen by remember { mutableStateOf(false) }
    val styleMenu = rememberGlassMenuTrigger(widthDp = 228f) {
        buildStyleMenuItems(vm) { tipOpen = true }
    }
    MaterialIconButton(
        "ic_style_wand.svg",
        "选择动效",
        modifier = styleMenu.modifier,
        diameter = 38.dp,
        rawNoTint = true,
        systemSymbol = false,
        onClick = { styleMenu.show() },
    )
    if (tipOpen) {
        SmartStageTipDialog(onDismiss = { tipOpen = false })
    }
}

@Composable
internal fun SmartStageTipDialog(onDismiss: () -> Unit) {
    GlassDialog(onDismiss = onDismiss) {
        Text("随声绘色", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = TEXT)
        Text(com.lxlia.player.audio.SMART_STAGE_MODE_TIP, fontSize = 14.sp, color = TEXT, lineHeight = 20.sp)
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
            SheetHeaderTextAction("知道了", color = ACCENT, onClick = onDismiss)
        }
    }
}

/** 投播：安卓用系统音频路由（蓝牙/耳机等），没有可用路由时明确提示。 */
@Composable
private fun CastBall(vm: AppViewModel) {
    var open by remember { mutableStateOf(false) }
    var routes by remember { mutableStateOf<List<String>>(emptyList()) }
    val context = androidx.compose.ui.platform.LocalContext.current
    MaterialIconButton("ic_cast.svg", "投播", diameter = 38.dp, onClick = {
        routes = AudioRoutes.available(context)
        open = true
    })
    if (open) {
        GlassDialog(onDismiss = { open = false }) {
            Text("选择播放设备", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = TEXT)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(ACCENT.copy(alpha = 0.14f))
                    .tapNoRipple {
                        open = false
                        vm.openSheet("自组声场")
                    }
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("组建多设备声场", fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold, color = ACCENT)
                    Text(vm.soundfieldSummary(), fontSize = 12.sp, color = MUTED, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Text("打开", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = ACCENT)
            }
            if (routes.isEmpty()) {
                Text("此设备暂不支持投播，可用蓝牙从系统设置切换输出", color = MUTED, fontSize = 13.sp)
            } else {
                Column {
                    routes.forEach { name ->
                        Text(
                            name,
                            color = TEXT,
                            fontSize = 15.sp,
                            modifier = Modifier.fillMaxWidth().padding(vertical = 10.dp).tapNoRipple {
                                AudioRoutes.select(context, name)
                                open = false
                            },
                        )
                    }
                }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                SheetHeaderTextAction("关闭", color = ACCENT) { open = false }
            }
        }
    }
}
