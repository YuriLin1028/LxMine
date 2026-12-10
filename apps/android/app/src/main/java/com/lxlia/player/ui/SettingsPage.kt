@file:OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package com.lxlia.player.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.background
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lxlia.player.model.MINE_RADIO_MODES
import com.lxlia.player.model.SyncSourcePayload
import kotlin.math.abs
import kotlin.math.roundToInt

/** 设置页：分组顺序（音乐源、播放、歌词、系统与互联、关于）与鸿蒙 AlignedSettings 一致。 */
@Composable
fun SettingsTab(vm: AppViewModel) {
    val route = if (vm.sourcesOpen) "sources" else vm.settingsPanel
    AnimatedContent(
        targetState = route,
        transitionSpec = {
            val enteringSub = targetState != "main" && initialState == "main"
            val returningMain = targetState == "main" && initialState != "main"
            val slideSpec = spring<androidx.compose.ui.unit.IntOffset>(dampingRatio = 0.84f, stiffness = 420f)
            when {
                enteringSub -> (slideInHorizontally(slideSpec) { it / 5 } + fadeIn(tween(220)))
                    .togetherWith(slideOutHorizontally(slideSpec) { -it / 10 } + fadeOut(tween(180)))
                returningMain -> (slideInHorizontally(slideSpec) { -it / 10 } + fadeIn(tween(220)))
                    .togetherWith(slideOutHorizontally(slideSpec) { it / 5 } + fadeOut(tween(180)))
                else -> fadeIn(tween(200)).togetherWith(fadeOut(tween(160)))
            }
        },
        label = "settings-route",
    ) { currentRoute ->
        val sidePad = if (vm.wide) 32.dp else 20.dp
        if (currentRoute == "sources") {
            Box(Modifier.fillMaxSize().padding(horizontal = sidePad)) { SourcesPage(vm) }
        } else {
            val scroll = rememberScrollState(initial = if (currentRoute == "main") vm.settingsScrollOffset else 0)
            val density = LocalDensity.current.density.coerceAtLeast(1f)
            LaunchedEffect(scroll, currentRoute, density) {
                snapshotFlow { scroll.value to scroll.isScrollInProgress }.collect { (offset, moving) ->
                    if (vm.tab == "设置" && !vm.showPlayer && !vm.sourcesOpen && currentRoute == vm.settingsPanel) {
                        if (currentRoute == "main") vm.settingsScrollOffset = offset
                        vm.homeScroll(offset / density, canTrackDock = moving)
                    }
                }
            }
            val isAccountsRoute = currentRoute == "accounts" || currentRoute == "huawei"
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .freeVerticalRubberBand(scroll)
                    .verticalScroll(scroll)
                    .padding(top = (vm.headerHeight() + if (isAccountsRoute) 56 else 12).dp, bottom = 180.dp),
                verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                when (currentRoute) {
                    "accounts" -> AccountsSettingsPanel(vm, sidePad)
                    "huawei" -> {
                        LaunchedEffect(Unit) { vm.selectedAccountTab = "hw" }
                        AccountsSettingsPanel(vm, sidePad)
                    }
                    else -> Column(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = sidePad),
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        when (currentRoute) {
                            "playback" -> PlaybackSettingsPanel(vm)
                            "appearance" -> AppearanceSettingsPanel(vm)
                            "lyrics" -> LyricSettingsPanel(vm)
                            "general" -> GeneralSettingsPanel(vm)
                            "sync" -> SyncPanel(vm)
                            else -> SettingsMainPanel(vm)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SectionLabel(text: String) {
    Text(
        text,
        fontSize = 14.sp,
        fontWeight = FontWeight.Medium,
        color = MUTED,
        modifier = Modifier.fillMaxWidth().padding(start = 4.dp, top = 24.dp, bottom = 10.dp),
    )
}

@Composable
private fun SettingsCard(spacing: Dp = 1.dp, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(if (AppAppearance.light) Color(0x09000000) else Color(0x0BFFFFFF)),
        verticalArrangement = Arrangement.spacedBy(spacing),
        content = content,
    )
}

@Composable
private fun RowCopy(title: String, detail: String, modifier: Modifier = Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(5.dp)) {
        Text(title, fontSize = 16.sp, color = TEXT, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (detail.isNotEmpty()) {
            Text(detail, fontSize = 12.sp, color = MUTED, maxLines = 3, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
private fun LinkRow(title: String, detail: String, label: String = "›", onClick: () -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth().clickable { onClick() }.padding(18.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        RowCopy(title, detail, Modifier.weight(1f))
        if (label == "›") {
            AssetIcon("ic_back.svg", size = 16.dp, tint = MUTED, systemSymbol = false, modifier = Modifier.rotate(180f))
        } else {
            Text(label, fontSize = 14.sp, color = MUTED, maxLines = 1)
        }
    }
}

@Composable
private fun ToggleRow(title: String, detail: String, value: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(18.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        RowCopy(title, detail, Modifier.weight(1f))
        GlassSwitch(checked = value, onCheckedChange = onChange)
    }
}

@Composable
private fun SelectRow(
    title: String,
    detail: String = "",
    labels: List<String>,
    values: List<String>,
    current: String,
    onSelect: (String) -> Unit,
) {
    val index = values.indexOf(current).coerceAtLeast(0)
    val menu = rememberGlassMenuTrigger {
        labels.mapIndexed { itemIndex, label ->
            GlassMenuItem(label, selected = itemIndex == index) {
                onSelect(values.getOrElse(itemIndex) { current })
            }
        }
    }
    Row(
        modifier = Modifier.fillMaxWidth().padding(start = 18.dp, end = 12.dp, top = 12.dp, bottom = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        RowCopy(title, detail, Modifier.weight(1f))
        GlassSurface(
            modifier = Modifier.width(148.dp).height(40.dp).then(menu.modifier).tapNoRipple { menu.show() },
            shape = RoundedCornerShape(20.dp),
            tone = GlassTone.UltraThin,
            interactive = true,
        ) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(
                    labels.getOrElse(index) { labels.firstOrNull().orEmpty() },
                    fontSize = 13.sp,
                    color = TEXT,
                    maxLines = 1,
                    modifier = Modifier.padding(horizontal = 12.dp),
                )
            }
        }
    }
}

@Composable
private fun SettingsMainPanel(vm: AppViewModel) {
    val activeBucket = vm.activeQualityBucket()
    val qualityShort = "${com.lxlia.player.model.QualityCatalog.bucketLabel(activeBucket)} ${com.lxlia.player.model.QualityCatalog.shortLabelFor(activeBucket, vm.effectiveQualityForSong())}"
    val themeShort = when (vm.appearance) { "light" -> "浅色"; "dark" -> "深色"; else -> "跟随系统" }
    val styleLabel = MINE_RADIO_MODES.firstOrNull { it.id == vm.styleName }?.label ?: "默认动效"
    val scalePct = (vm.lyricPrefs.lyricScale * 100f).roundToInt()
    val spacingPct = (vm.lyricPrefs.lyricLineSpacing * 100f).roundToInt()
    val limitLabel = if (vm.lyricPrefs.lyricMaxLines > 0) "${vm.lyricPrefs.lyricMaxLines} 行" else "铺满"

    SectionLabel("账号与音源")
    SettingsCard {
        LinkRow(
            title = "音乐平台账号",
            detail = vm.accountsSummaryDetail(),
            onClick = { vm.openSettingsPanel("accounts") },
        )
        LinkRow(
            title = vm.sources.firstOrNull { it.id == vm.activeId }?.name
                ?: vm.sources.firstOrNull()?.name
                ?: "未添加音源",
            detail = "${vm.sources.size} 个音源 · 当前使用",
            onClick = { vm.openSources() },
        )
    }

    SectionLabel("个性化与播放")
    SettingsCard {
        LinkRow(
            title = "播放与音效",
            detail = "$qualityShort · ${com.lxlia.player.audio.AudioFxPresets.summary(vm.audioFx)}${if (vm.autoMixEnabled) " · 混韵天成" else ""}",
            onClick = { vm.openSettingsPanel("playback") },
        )
        LinkRow(
            title = "外观与背景",
            detail = "$themeShort · $styleLabel",
            onClick = { vm.openSettingsPanel("appearance") },
        )
        LinkRow(
            title = "歌词设置",
            detail = "字号 $scalePct% · 行距 $spacingPct% · $limitLabel",
            onClick = { vm.openSettingsPanel("lyrics") },
        )
    }

    SectionLabel("系统与互联")
    SettingsCard {
        LinkRow(
            title = "下载管理",
            detail = vm.downloadSummaryDetail(),
            label = "查看",
            onClick = { vm.openDownloads() },
        )
        LinkRow(
            title = "局域网同步",
            detail = if (vm.lanAutoSync) "已开启信任圈自动同步 · 手机、平板与电脑双向合并" else "设备信任圈 · 手机、平板与电脑之间双向同步歌单、音源与设置",
            onClick = { vm.openSettingsPanel("sync") },
        )
        LinkRow(
            title = "自组声场 Beta",
            detail = vm.soundfieldSummary(),
            label = "配置",
            onClick = { vm.openSheet("自组声场") },
        )
        LinkRow(
            title = "通用与交互",
            detail = "启动行为、推荐刷新与不感兴趣管理",
            onClick = { vm.openSettingsPanel("general") },
        )
    }

    SectionLabel("关于")
    SettingsCard {
        LinkRow(
            title = "LxMine",
            detail = "LX 音源 · MineRadio 视觉 · 全端统一体验",
            label = vm.currentAppVersion(),
            onClick = { },
        )
        LinkRow(
            title = "检查更新",
            detail = "自动通过国内加速镜像获取 GitHub 最新版并覆盖安装",
            label = if (vm.updateChecking) "检测中…" else "检查",
            onClick = { vm.checkAppUpdate(silent = false) },
        )
    }
}

@Composable
private fun PlaybackSettingsPanel(vm: AppViewModel) {
    val effectiveBands = com.lxlia.player.audio.AudioFxPresets.effectiveBands(vm.audioFx)
    SectionLabel("分源音质设置")
    SettingsCard {
        com.lxlia.player.model.QualityCatalog.BUCKETS.forEach { bucket ->
            val opts = com.lxlia.player.model.QualityCatalog.optionsFor(bucket)
            val currentVal = com.lxlia.player.model.QualityCatalog.qualityFor(vm.qualityPrefs, bucket, vm.quality)
            SelectRow(
                title = com.lxlia.player.model.QualityCatalog.bucketLabel(bucket),
                detail = if (bucket == "lx") {
                    "已导入第三方 LX 音源脚本播放与下载优先档位"
                } else {
                    "官方账号播放与下载优先档位（超限自动向下兼容）"
                },
                labels = opts.map { it.label },
                values = opts.map { it.value },
                current = currentVal,
                onSelect = { vm.setQuality(it, bucketOverride = bucket, showToast = true) },
            )
        }
    }
    SectionLabel("播放选项")
    SettingsCard {
        SelectRow(
            title = "播放顺序",
            detail = "列表循环 / 单曲 / 随机 / 顺序",
            labels = listOf("列表循环", "单曲循环", "随机播放", "顺序播放"),
            values = listOf("列表循环", "单曲循环", "随机播放", "顺序播放"),
            current = vm.mode,
            onSelect = { vm.setPlayMode(it) },
        )
        ToggleRow(
            title = "启动时继续播放上次内容",
            detail = "默认关闭，保留上次歌曲和进度，打开软件保持暂停",
            value = vm.resumeOnStartup,
            onChange = { vm.setResumeOnStartup(it) },
        )
        var autoMixTipOpen by remember { mutableStateOf(false) }
        Row(
            modifier = Modifier.fillMaxWidth().padding(18.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("混韵天成", fontSize = 16.sp, color = TEXT)
                    Box(
                        modifier = Modifier
                            .size(20.dp)
                            .clip(CircleShape)
                            .background(ACCENT.copy(alpha = 0.2f))
                            .tapNoRipple { autoMixTipOpen = true },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("!", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = ACCENT)
                    }
                }
                Text("切歌时提前预载下一首并平滑淡出衔接", fontSize = 12.sp, color = MUTED, maxLines = 2)
            }
            GlassSwitch(checked = vm.autoMixEnabled, onCheckedChange = { vm.setAutoMixEnabled(it) })
        }
        if (autoMixTipOpen) {
            GlassDialog(onDismiss = { autoMixTipOpen = false }) {
                Text("混韵天成", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = TEXT)
                Text(
                    "开启后，系统将自动分析前后两首歌曲的节奏、尾奏与前奏区间，在歌曲结尾提前预载下一首并以平滑过渡曲线无缝衔接，避免切歌生硬中断。",
                    fontSize = 14.sp,
                    color = TEXT,
                    lineHeight = 20.sp,
                )
                Box(Modifier.fillMaxWidth()) {
                    Text(
                        "知道了",
                        color = ACCENT,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        modifier = Modifier.align(Alignment.CenterEnd).tapNoRipple { autoMixTipOpen = false }.padding(8.dp),
                    )
                }
            }
        }
        ToggleRow(
            title = "播放/暂停淡入淡出",
            detail = "开始播放时音量渐强、暂停时音量渐弱，避免声音戛然而止",
            value = vm.playPauseFadeEnabled,
            onChange = { vm.setPlayPauseFadeEnabled(it) },
        )
        ToggleRow(
            title = "切歌自动归位舞台视角",
            detail = "开启后每次切歌将 360° 舞台视角平滑回正；关闭则保持上一首的旋转角度",
            value = vm.stageResetCameraOnSong,
            onChange = { vm.setStageResetCameraOnSong(it) },
        )
        ToggleRow(
            title = "旋转锁定时允许播放页横屏",
            detail = "开启后即使系统开启竖屏锁定，横置手机仍可进入横屏沉浸播放",
            value = vm.allowLandscapeWhenLocked,
            onChange = { vm.setAllowLandscapeWhenLocked(it) },
        )
        ToggleRow(
            title = "允许与其他应用同时播放",
            detail = "开启后与其他视频、游戏或导航等应用混音播放，互不打断",
            value = vm.mixWithOthers,
            onChange = { vm.setMixWithOthers(it) },
        )
    }

    SectionLabel("多设备声场")
    SettingsCard {
        LinkRow(
            title = "自组声场 Beta",
            detail = vm.soundfieldSummary(),
            label = "打开",
            onClick = { vm.openSheet("自组声场") },
        )
    }

    SectionLabel("音效与均衡器")
    SettingsCard {
        Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                RowCopy("当前音效", "可在播控栏「更多」中随时快速切换", Modifier.weight(1f))
                Text(com.lxlia.player.audio.AudioFxPresets.summary(vm.audioFx), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT)
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(7.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
                com.lxlia.player.audio.AudioFxPresets.ALL.forEach { preset ->
                    val selected = vm.audioFx.preset == preset.id
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(15.dp))
                            .background(if (selected) ACCENT else CHIP_BG)
                            .clickable {
                                vm.setAudioFx(
                                    com.lxlia.player.audio.AudioFxConfig(
                                        preset = preset.id,
                                        customBands = if (preset.id == "custom") vm.audioFx.customBands else preset.bands,
                                        spatial = preset.spatial,
                                        reverb = preset.reverb,
                                        spatialMode = vm.audioFx.spatialMode,
                                    )
                                )
                            }
                            .padding(horizontal = 11.dp, vertical = 7.dp),
                    ) {
                        Text(preset.label, fontSize = 12.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal, color = if (selected) ON_ACCENT else TEXT)
                    }
                }
            }
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                RowCopy("空间音频（Spatial Audio）", vm.spatialHardwareStatus.label)
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf("off" to "关闭", "system" to "系统自适应", "binaural" to "双耳模拟").forEach { (id, label) ->
                        val active = vm.audioFx.spatialMode == id
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(14.dp))
                                .background(if (active) ACCENT else CHIP_BG)
                                .clickable { vm.setSpatialMode(id) }
                                .padding(vertical = 8.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(label, fontSize = 12.sp, fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal, color = if (active) ON_ACCENT else TEXT)
                        }
                    }
                }
            }
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                RowCopy("3D 空间环绕", "实时 Mid-Side 立体声展宽 + Haas 交叉延迟，耳机外放皆明显", Modifier.weight(1f))
                GlassSwitch(checked = vm.audioFx.spatial, onCheckedChange = { vm.setAudioFx(vm.audioFx.copy(spatial = it)) })
            }
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("空间混响", fontSize = 14.sp, color = TEXT, modifier = Modifier.weight(1f))
                listOf("none" to "无混响", "small" to "室内混响", "hall" to "音乐厅").forEach { (id, label) ->
                    val active = vm.audioFx.reverb == id
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(12.dp))
                            .background(if (active) ACCENT else CHIP_BG)
                            .clickable { vm.setAudioFx(vm.audioFx.copy(reverb = id)) }
                            .padding(horizontal = 10.dp, vertical = 6.dp),
                    ) {
                        Text(label, fontSize = 12.sp, fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal, color = if (active) ON_ACCENT else TEXT)
                    }
                }
            }
            com.lxlia.player.audio.AudioFxPresets.BAND_LABELS.forEachIndexed { idx, bandLabel ->
                val db = effectiveBands.getOrElse(idx) { 0 }
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(bandLabel, fontSize = 12.sp, color = MUTED, modifier = Modifier.width(46.dp))
                    Box(Modifier.weight(1f)) {
                        GlassSlider(
                            value = db.toFloat(),
                            onValueChange = { v ->
                                val next = effectiveBands.toMutableList()
                                next[idx] = v.roundToInt().coerceIn(-12, 12)
                                vm.setAudioFx(vm.audioFx.copy(preset = "custom", customBands = next))
                            },
                            valueRange = -12f..12f,
                            step = 1f,
                        )
                    }
                    Text("${if (db > 0) "+" else ""}${db}dB", fontSize = 12.sp, color = TEXT, modifier = Modifier.width(40.dp))
                    SliderResetIcon(active = db != 0) {
                        val next = effectiveBands.toMutableList()
                        next[idx] = 0
                        vm.setAudioFx(vm.audioFx.copy(preset = "custom", customBands = next))
                    }
                }
            }
        }
    }
}

private fun bgModeDescription(mode: String): String = when (normalizeBgMode(mode)) {
    "contain" -> "保持原图比例完整展示不裁切，四周以同图柔焦自然补边"
    "stretch" -> "忽略原图比例，按容器宽高直接拉伸铺满整个画面"
    "tile" -> "保持原图比例等比缩放，无缝重复平铺为纹理壁纸"
    "depth" -> "保持原图比例自动裁切居中，外围光学虚化并叠加景深暗角"
    else -> "默认模式：保持原图比例自动居中裁切铺满画面，绝不拉伸变形"
}

@Composable
private fun WallpaperTuningSection(
    mode: String,
    blurDp: Int,
    scale: Float,
    onMode: (String) -> Unit,
    onBlur: (Int) -> Unit,
    onScale: (Float) -> Unit,
) {
    val norm = normalizeBgMode(mode)
    SelectRow(
        title = "壁纸显示模式",
        detail = bgModeDescription(norm),
        labels = listOf("自动裁切", "完整适应", "拉伸铺满", "无缝平铺", "景深虚化"),
        values = listOf("cover", "contain", "stretch", "tile", "depth"),
        current = norm,
        onSelect = onMode,
    )
    Column(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            RowCopy(
                if (norm == "depth") "景深虚化强度" else "背景模糊",
                "柔化背景细节、提升前景歌词与文字可读性（景深模式下控制外围虚化与柔焦）",
                Modifier.weight(1f),
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(if (blurDp <= 0) "关闭" else "$blurDp dp", fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                SliderResetIcon(active = blurDp > 0, onClick = { onBlur(0) })
            }
        }
        GlassSlider(
            value = blurDp.coerceIn(0, 24).toFloat(),
            onValueChange = { onBlur(it.roundToInt().coerceIn(0, 24)) },
            valueRange = 0f..24f,
            step = 1f,
        )
    }
    Column(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            RowCopy(
                "画面缩放",
                if (norm == "tile") "调节平铺纹理的单块尺寸与重复密度" else "微调背景图画面放大比例（100%–160%）",
                Modifier.weight(1f),
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("${(scale * 100f).roundToInt()}%", fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                SliderResetIcon(active = abs(scale - 1.0f) > 0.005f, onClick = { onScale(1.0f) })
            }
        }
        GlassSlider(
            value = (scale * 100f).roundToInt().coerceIn(100, 160).toFloat(),
            onValueChange = { onScale((it / 100f).coerceIn(1.0f, 1.6f)) },
            valueRange = 100f..160f,
            step = 2f,
        )
    }
}

@Composable
private fun AppearanceSettingsPanel(vm: AppViewModel) {
    var tipOpen by remember { mutableStateOf(false) }
    val styleMenu = rememberGlassMenuTrigger(widthDp = 228f) {
        buildStyleMenuItems(vm) { tipOpen = true }
    }
    val pickStageBgLauncher = androidx.activity.compose.rememberLauncherForActivityResult(
        contract = androidx.activity.result.contract.ActivityResultContracts.GetContent(),
    ) { uri -> if (uri != null) vm.importStageBgImage(uri) }
    val pickPageBgLauncher = androidx.activity.compose.rememberLauncherForActivityResult(
        contract = androidx.activity.result.contract.ActivityResultContracts.GetContent(),
    ) { uri -> if (uri != null) vm.importPageBgImage(uri) }

    SectionLabel("主题与动效")
    SettingsCard {
        SelectRow(
            title = "外观",
            detail = "深浅色全局适配，自定义背景蒙层同步自动优化可读性",
            labels = listOf("深色", "浅色", "跟随系统"),
            values = listOf("dark", "light", "system"),
            current = vm.appearance,
            onSelect = { vm.appearance = it; vm.save() },
        )
        val styleIndex = MINE_RADIO_MODES.indexOfFirst { it.id == vm.styleName }.coerceAtLeast(0)
        Row(
            modifier = Modifier.fillMaxWidth().padding(start = 18.dp, end = 12.dp, top = 12.dp, bottom = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("MineRadio 动效", fontSize = 16.sp, color = TEXT)
                Text(
                    if (vm.styleName == com.lxlia.player.audio.SMART_STAGE_MODE_ID && vm.resolvedStyleLabel().isNotEmpty())
                        "随声绘色已开启 · 当前匹配：${vm.resolvedStyleLabel()}"
                    else "选择播放页动效；选「随声绘色」由 AI 按歌曲内容与封面自动匹配",
                    fontSize = 12.sp,
                    color = MUTED,
                    maxLines = 3,
                )
            }
            GlassSurface(
                modifier = Modifier.width(148.dp).height(40.dp).then(styleMenu.modifier).tapNoRipple { styleMenu.show() },
                shape = RoundedCornerShape(20.dp),
                tone = GlassTone.UltraThin,
                interactive = true,
            ) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text(MINE_RADIO_MODES.getOrElse(styleIndex) { MINE_RADIO_MODES.first() }.label, fontSize = 13.sp, color = TEXT, maxLines = 1, modifier = Modifier.padding(horizontal = 12.dp))
                }
            }
        }
    }

    SectionLabel("播放页背景")
    SettingsCard {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 14.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            RowCopy(
                title = "播放页自定义背景图",
                detail = if (vm.stageBgImagePath.isNotEmpty()) "已启用自定义背景图（所有播放页模式生效）" else "默认跟随当前歌曲专辑封面",
                modifier = Modifier.weight(1f),
            )
            Box(
                modifier = Modifier.pressDeform().clip(RoundedCornerShape(16.dp)).background(ACCENT).clickable { pickStageBgLauncher.launch("image/*") }.padding(horizontal = 12.dp, vertical = 7.dp),
            ) { Text("选择图片", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = ON_ACCENT) }
            if (vm.stageBgImagePath.isNotEmpty()) {
                Box(
                    modifier = Modifier.pressDeform().clip(RoundedCornerShape(16.dp)).background(CHIP_BG).clickable { vm.clearStageBgImage() }.padding(horizontal = 12.dp, vertical = 7.dp),
                ) { Text("恢复默认", fontSize = 12.sp, color = TEXT) }
            }
        }
        if (vm.stageBgImagePath.isNotEmpty()) {
            WallpaperTuningSection(
                mode = vm.stageBgMode,
                blurDp = vm.stageBgBlur,
                scale = vm.stageBgScale,
                onMode = { vm.updateStageBgMode(it) },
                onBlur = { vm.updateStageBgBlur(it) },
                onScale = { vm.updateStageBgScale(it) },
            )
        }
        Column(modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                RowCopy("播放页背景透明度", "实时调节封面或自定义背景图的透明程度", Modifier.weight(1f))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("${(vm.stageBgOpacity * 100).roundToInt()}%", fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                    SliderResetIcon(active = abs(vm.stageBgOpacity - 0.78f) > 0.005f, onClick = { vm.updateStageBgOpacity(0.78f) })
                }
            }
            GlassSlider(value = (vm.stageBgOpacity * 100f).roundToInt().coerceIn(0, 100).toFloat(), onValueChange = { vm.updateStageBgOpacity(it / 100f) }, valueRange = 0f..100f, step = 1f)
        }
    }

    SectionLabel("非播放页背景")
    SettingsCard {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 14.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            RowCopy(
                title = "页面自定义背景图",
                detail = if (vm.pageBgImagePath.isNotEmpty()) "已启用自定义背景，自动适配深浅色可读蒙层" else "默认使用纯净深浅主题底色",
                modifier = Modifier.weight(1f),
            )
            Box(
                modifier = Modifier.pressDeform().clip(RoundedCornerShape(16.dp)).background(ACCENT).clickable { pickPageBgLauncher.launch("image/*") }.padding(horizontal = 12.dp, vertical = 7.dp),
            ) { Text("选择图片", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = ON_ACCENT) }
            if (vm.pageBgImagePath.isNotEmpty()) {
                Box(
                    modifier = Modifier.pressDeform().clip(RoundedCornerShape(16.dp)).background(CHIP_BG).clickable { vm.clearPageBgImage() }.padding(horizontal = 12.dp, vertical = 7.dp),
                ) { Text("恢复默认", fontSize = 12.sp, color = TEXT) }
            }
        }
        if (vm.pageBgImagePath.isNotEmpty()) {
            WallpaperTuningSection(
                mode = vm.pageBgMode,
                blurDp = vm.pageBgBlur,
                scale = vm.pageBgScale,
                onMode = { vm.updatePageBgMode(it) },
                onBlur = { vm.updatePageBgBlur(it) },
                onScale = { vm.updatePageBgScale(it) },
            )
            Column(modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    RowCopy("背景显示强度", "深浅模式下自动叠加文字可读保护蒙层", Modifier.weight(1f))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("${(vm.pageBgOpacity * 100).roundToInt()}%", fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                        SliderResetIcon(active = abs(vm.pageBgOpacity - 0.35f) > 0.005f, onClick = { vm.updatePageBgOpacity(0.35f) })
                    }
                }
                GlassSlider(value = (vm.pageBgOpacity * 100f).roundToInt().coerceIn(10, 85).toFloat(), onValueChange = { vm.updatePageBgOpacity(it / 100f) }, valueRange = 10f..85f, step = 1f)
            }
        }
    }

    androidx.compose.runtime.DisposableEffect(Unit) {
        onDispose {
            if (vm.islandPreviewActive) vm.setIslandPreviewActive(false)
        }
    }

    val islandModified = vm.islandAlign != "auto" ||
        vm.islandWidthDelta != 0 ||
        vm.islandHeightDelta != 0 ||
        vm.islandOffsetX != 0 ||
        vm.islandOffsetY != 0
    fun fmtDelta(v: Int, pos: String = "+", neg: String = "-"): String = when {
        v == 0 -> "默认"
        v > 0 -> "$pos$v dp"
        else -> "$neg${-v} dp"
    }

    SectionLabel("灵动岛")
    SettingsCard {
        ToggleRow(
            title = "跨设备接续灵动岛",
            detail = "同局域网在线的 LxMine 设备处于播放或暂停状态时，在顶部前摄/中央弹出灵动岛，支持一键接续播放或关闭",
            value = vm.lanHandoffEnabled,
            onChange = { vm.setLanHandoffEnabled(it) },
        )
        if (vm.lanHandoffEnabled) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 14.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                RowCopy(
                    title = "缩小态实时校准与复原",
                    detail = "开启预览或拖动下方滑块即可实时微调缩小态尺寸与位置",
                    modifier = Modifier.weight(1f),
                )
                Box(
                    modifier = Modifier
                        .height(32.dp)
                        .pressDeform()
                        .clip(RoundedCornerShape(16.dp))
                        .background(if (vm.islandPreviewActive) ACCENT else ACCENT.copy(alpha = 0.14f))
                        .clickable { vm.setIslandPreviewActive(!vm.islandPreviewActive) }
                        .padding(horizontal = 12.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        if (vm.islandPreviewActive) "结束预览" else "预览",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = if (vm.islandPreviewActive) ON_ACCENT else ACCENT,
                        maxLines = 1,
                    )
                }
                Box(
                    modifier = Modifier
                        .height(32.dp)
                        .then(if (islandModified) Modifier.pressDeform() else Modifier)
                        .clip(RoundedCornerShape(16.dp))
                        .background(CHIP_BG)
                        .then(if (islandModified) Modifier.clickable { vm.resetIslandPrefs() } else Modifier)
                        .padding(horizontal = 12.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        "恢复默认",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = if (islandModified) TEXT else MUTED.copy(alpha = 0.55f),
                        maxLines = 1,
                    )
                }
            }

            Column(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                RowCopy(
                    title = "停靠位置（左 / 中 / 右）",
                    detail = "自动模式按硬件前摄位置识别；左/右侧模式下摄像头一端不放内容",
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    listOf("auto" to "自动", "left" to "左侧", "center" to "居中", "right" to "右侧").forEach { (id, label) ->
                        val active = vm.islandAlign == id
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .height(34.dp)
                                .pressDeform()
                                .clip(RoundedCornerShape(17.dp))
                                .background(if (active) ACCENT else CHIP_BG)
                                .clickable { vm.setIslandAlign(id) },
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                label,
                                fontSize = 13.sp,
                                fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
                                color = if (active) ON_ACCENT else TEXT,
                                maxLines = 1,
                            )
                        }
                    }
                }
            }

            Column(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    RowCopy("长度（横向）", "微调缩小态胶囊的横向长度", Modifier.weight(1f))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(fmtDelta(vm.islandWidthDelta), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                        SliderResetIcon(active = vm.islandWidthDelta != 0, onClick = { vm.setIslandWidthDelta(0) })
                    }
                }
                GlassSlider(
                    value = vm.islandWidthDelta.toFloat(),
                    onValueChange = { vm.setIslandWidthDelta(it.roundToInt()) },
                    valueRange = -40f..120f,
                    step = 1f,
                )
            }

            Column(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    RowCopy("宽度（纵向粗细）", "微调缩小态胶囊的纵向高度，封面与音波条尺寸按比例同步缩放", Modifier.weight(1f))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(fmtDelta(vm.islandHeightDelta), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                        SliderResetIcon(active = vm.islandHeightDelta != 0, onClick = { vm.setIslandHeightDelta(0) })
                    }
                }
                GlassSlider(
                    value = vm.islandHeightDelta.toFloat(),
                    onValueChange = { vm.setIslandHeightDelta(it.roundToInt()) },
                    valueRange = -8f..24f,
                    step = 1f,
                )
            }

            Column(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    RowCopy("水平位置偏移", "向左或向右微调以精确对准前摄挖孔", Modifier.weight(1f))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(fmtDelta(vm.islandOffsetX, "右 +", "左 -"), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                        SliderResetIcon(active = vm.islandOffsetX != 0, onClick = { vm.setIslandOffsetX(0) })
                    }
                }
                GlassSlider(
                    value = vm.islandOffsetX.toFloat(),
                    onValueChange = { vm.setIslandOffsetX(it.roundToInt()) },
                    valueRange = -80f..80f,
                    step = 1f,
                )
            }

            Column(
                modifier = Modifier.fillMaxWidth().padding(start = 18.dp, end = 18.dp, top = 10.dp, bottom = 14.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    RowCopy("垂直位置偏移", "向上或向下微调以精确覆盖物理镜头上下边缘", Modifier.weight(1f))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(fmtDelta(vm.islandOffsetY, "下 +", "上 -"), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                        SliderResetIcon(active = vm.islandOffsetY != 0, onClick = { vm.setIslandOffsetY(0) })
                    }
                }
                GlassSlider(
                    value = vm.islandOffsetY.toFloat(),
                    onValueChange = { vm.setIslandOffsetY(it.roundToInt()) },
                    valueRange = -16f..40f,
                    step = 1f,
                )
            }
        }
    }

    if (tipOpen) {
        SmartStageTipDialog(onDismiss = { tipOpen = false })
    }
}

@Composable
private fun GeneralSettingsPanel(vm: AppViewModel) {
    SectionLabel("行为与交互")
    SettingsCard {
        ToggleRow(
            title = "双击刷新同步重算推荐",
            detail = "双击首页左上角标题刷新时，同时重洗猜你喜欢与每日推荐内容",
            value = vm.refreshAlgoOnDoubleTap,
            onChange = { vm.setRefreshAlgoOnDoubleTap(it) },
        )
        val dislikedCount = vm.dislikedSongsCount()
        LinkRow(
            title = "清空「不感兴趣」屏蔽列表",
            detail = if (dislikedCount > 0) "已屏蔽 $dislikedCount 首歌曲，点击恢复推荐" else "暂无屏蔽歌曲",
            label = if (dislikedCount > 0) "清空" else "无",
            onClick = { if (dislikedCount > 0) vm.clearDislikedSongs() },
        )
        LinkRow(
            title = "屏蔽歌手管理",
            detail = if (vm.blockedArtists.isNotEmpty()) "已屏蔽 ${vm.blockedArtists.size} 位歌手，点击管理或恢复" else "暂无屏蔽歌手",
            label = if (vm.blockedArtists.isNotEmpty()) "管理" else "无",
            onClick = { if (vm.blockedArtists.isNotEmpty()) vm.blockedArtistsDialogOpen = true },
        )
    }
    SectionLabel("首页板块显示")
    SettingsCard {
        HOME_CHIP_ITEMS.forEach { chip ->
            val visible = chip.anchor !in vm.hiddenHomeSections
            ToggleRow(
                title = chip.label,
                detail = if (visible) "在首页与快捷置顶栏显示此板块" else "已隐藏，开启后恢复显示",
                value = visible,
                onChange = { vm.setHomeSectionVisible(chip.anchor, it) },
            )
        }
    }
}

@Composable
private fun LyricSettingsPanel(vm: AppViewModel) {
    val previewText = vm.lyrics.lastOrNull { it.timeMs <= vm.positionMs }?.text ?: "音乐在这里，与你相遇"
    val scalePercent = (vm.lyricPrefs.lyricScale * 100f).roundToInt().coerceIn(55, 150)
    val spacingPercent = (vm.lyricPrefs.lyricLineSpacing * 100f).roundToInt().coerceIn(85, 180)
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(20.dp))
            .background(Color(0xFF151619))
            .padding(24.dp),
    ) {
        Column(
            Modifier.fillMaxWidth(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy((10f * vm.lyricPrefs.lyricLineSpacing).dp),
        ) {
            Text("播放详情页歌词预览", fontSize = 11.sp, color = MUTED, modifier = Modifier.fillMaxWidth())
            Text(
                previewText,
                fontSize = (22f * vm.lyricPrefs.lyricScale).sp,
                fontWeight = FontWeight.Bold,
                color = parseColor(vm.previewPrimary()),
                maxLines = 2,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
            )
            Text(
                "Music meets you right here",
                fontSize = (15f * vm.lyricPrefs.lyricScale).sp,
                fontWeight = FontWeight.Medium,
                color = parseColor(vm.previewSecondary()).copy(alpha = 0.82f),
                maxLines = 1,
            )
            Box(
                Modifier
                    .fillMaxWidth(0.7f)
                    .height(4.dp)
                    .clip(RoundedCornerShape(2.dp))
                    .background(Brush.horizontalGradient(listOf(parseColor(vm.previewPrimary()), parseColor(vm.previewSecondary())))),
            )
            Box(
                Modifier
                    .fillMaxWidth()
                    .padding(top = 6.dp, bottom = 2.dp)
                    .height(0.8.dp)
                    .background(Color(0x22FFFFFF)),
            )
            Text("桌面歌词预览（独立配色与字号）", fontSize = 11.sp, color = MUTED, modifier = Modifier.fillMaxWidth())
            Text(
                previewText,
                fontSize = (20f * vm.mobileDesktopLyricScale.coerceIn(0.65f, 1.35f)).sp,
                fontWeight = FontWeight.Bold,
                color = parseColor(vm.desktopPreviewPrimary()),
                maxLines = 2,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
            )
            if (vm.mobileDesktopLyricShowTranslation) {
                Text(
                    "如果这一切都是梦境该有多好",
                    fontSize = (13f * vm.mobileDesktopLyricScale.coerceIn(0.70f, 1.30f)).sp,
                    color = TEXT.copy(alpha = 0.85f),
                    maxLines = 1,
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                )
            }
            if (vm.mobileDesktopLyricShowRomaji) {
                Text(
                    "yu me na ra ba do re ho do yo ka tta de sho u",
                    fontSize = (12f * vm.mobileDesktopLyricScale.coerceIn(0.70f, 1.30f)).sp,
                    color = MUTED,
                    maxLines = 1,
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                )
            }
            Box(
                Modifier
                    .fillMaxWidth(0.54f)
                    .height(3.dp)
                    .clip(RoundedCornerShape(2.dp))
                    .background(Brush.horizontalGradient(listOf(parseColor(vm.desktopPreviewPrimary()), parseColor(vm.desktopPreviewSecondary())))),
            )
        }
    }
    SectionLabel("排版与显示")
    SettingsCard {
        Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                RowCopy("歌词字体大小", "调整播放详情页歌词字号比例（55%–150%）", Modifier.weight(1f))
                Text("$scalePercent%", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                SliderResetIcon(active = abs(vm.lyricPrefs.lyricScale - 1f) >= 0.01f, onClick = { vm.setLyricScale(1f) })
            }
            GlassSlider(value = scalePercent.toFloat(), onValueChange = { vm.setLyricScale(it / 100f) }, valueRange = 55f..150f, step = 1f)
        }
        Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                RowCopy("歌词行间距", "英文与大字号下适当加大行距更舒展（85%–180%）", Modifier.weight(1f))
                Text("$spacingPercent%", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                SliderResetIcon(active = abs(vm.lyricPrefs.lyricLineSpacing - 1.2f) >= 0.01f, onClick = { vm.setLyricLineSpacing(1.2f) })
            }
            GlassSlider(value = spacingPercent.toFloat(), onValueChange = { vm.setLyricLineSpacing(it / 100f) }, valueRange = 85f..180f, step = 1f)
        }
        Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            RowCopy("同时显示行数", "默认铺满屏幕，也可固定为单行或 3 / 5 / 7 / 9 行聚焦显示")
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(0 to "铺满屏幕", 1 to "1 行", 3 to "3 行", 5 to "5 行", 7 to "7 行", 9 to "9 行").forEach { (cnt, label) ->
                    val active = vm.lyricPrefs.lyricMaxLines == cnt
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(15.dp))
                            .background(if (active) ACCENT else CHIP_BG)
                            .clickable { vm.setLyricMaxLines(cnt) }
                            .padding(horizontal = 12.dp, vertical = 7.dp),
                    ) {
                        Text(label, fontSize = 12.sp, fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal, color = if (active) ON_ACCENT else TEXT)
                    }
                }
            }
        }
        ToggleRow(
            title = "显示翻译",
            detail = "自动跨平台补齐外语歌曲中文翻译歌词",
            value = vm.lyricPrefs.showTranslation,
            onChange = { vm.setShowTranslation(it) },
        )
        ToggleRow(
            title = "显示音译 / 罗马音",
            detail = "日韩及粤语等歌曲存在官方音译 / 罗马音时同步显示",
            value = vm.lyricPrefs.showRomaji,
            onChange = { vm.setShowRomaji(it) },
        )
    }
    SectionLabel("颜色与时间")
    SettingsCard {
        SelectRow(
            title = "颜色来源",
            detail = "封面取色或自定义；纯色／渐变",
            labels = listOf("封面取色 · 纯色", "封面取色 · 渐变", "自定义 · 纯色", "自定义 · 渐变"),
            values = listOf("cover-solid", "cover-gradient", "custom-solid", "custom-gradient"),
            current = vm.lyricPrefs.colorMode,
            onSelect = { vm.setLyricColorMode(it) },
        )
        if (vm.lyricPrefs.colorMode.startsWith("custom")) {
            ColorPickerTriggerRow("主色", vm.lyricPrefs.primary) { vm.colorPickerTarget = "primary" }
            if (vm.lyricPrefs.colorMode.endsWith("gradient")) {
                ColorPickerTriggerRow("辅色", vm.lyricPrefs.secondary) { vm.colorPickerTarget = "secondary" }
            }
        }
        var offsetDraft by remember { mutableStateOf(vm.lyricOffset.toString()) }
        LaunchedEffect(vm.lyricOffset) {
            if (parseLyricOffset(offsetDraft) != vm.lyricOffset) {
                offsetDraft = vm.lyricOffset.toString()
            }
        }
        Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                RowCopy("时间偏移", "正值提前显示，负值延后显示", Modifier.weight(1f))
                Box(Modifier.width(74.dp).height(40.dp), contentAlignment = Alignment.Center) {
                    BasicTextField(
                        value = offsetDraft,
                        cursorBrush = SolidColor(CONTROL_BLUE),
                        onValueChange = { value ->
                            offsetDraft = value
                            val parsed = parseLyricOffset(value)
                            if (parsed != null) vm.setLyricOffset(parsed)
                        },
                        singleLine = true,
                        textStyle = TextStyle(color = TEXT, fontSize = 16.sp),
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 10.dp),
                    )
                }
                Text("ms", fontSize = 12.sp, color = MUTED)
                SliderResetIcon(active = vm.lyricOffset != 0L, onClick = { offsetDraft = "0"; vm.setLyricOffset(0) })
            }
            GlassSlider(
                value = vm.lyricOffset.toFloat(),
                onValueChange = { value -> val offset = value.toLong(); offsetDraft = offset.toString(); vm.setLyricOffset(offset) },
                valueRange = -10000f..10000f,
                step = 50f,
            )
        }
    }
    SectionLabel("桌面歌词")
    SettingsCard {
        ToggleRow(
            title = "桌面歌词",
            detail = "在桌面、其他应用及状态栏上方自由悬浮显示纯文本逐字滚动歌词，支持任意拖动、双指缩放及点按拖拽边角调整窗口大小",
            value = vm.mobileDesktopLyricsEnabled,
            onChange = { vm.setMobileDesktopLyricsEnabled(it) },
        )
        if (vm.mobileDesktopLyricsEnabled) {
            ToggleRow(
                title = "锁定桌面歌词（触摸穿透）",
                detail = "开启后桌面歌词不拦截点击，可随时在此处或播放页「更多」中解锁",
                value = vm.mobileDesktopLyricsLocked,
                onChange = { vm.setMobileDesktopLyricsLocked(it) },
            )
        }
        Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                RowCopy("桌面歌词字号", "独立调节悬浮纯文字歌词大小（60%–165%，也可双指捏合或拖拽右下角缩放）", Modifier.weight(1f))
                Text("${(vm.mobileDesktopLyricScale * 100f).roundToInt()}%", fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                SliderResetIcon(active = kotlin.math.abs(vm.mobileDesktopLyricScale - 1.0f) > 0.01f) {
                    vm.setMobileDesktopLyricScale(1.0f)
                }
            }
            GlassSlider(
                value = (vm.mobileDesktopLyricScale * 100f).roundToInt().coerceIn(60, 165).toFloat(),
                onValueChange = { value -> vm.setMobileDesktopLyricScale(value / 100f) },
                valueRange = 60f..165f,
                step = 1f,
            )
        }
        Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                RowCopy("桌面歌词宽度", "独立调节悬浮窗宽度（36%–100%，可调窄贴合状态栏或拉宽展示长句）", Modifier.weight(1f))
                Text("${(vm.mobileDesktopLyricWidth * 100f).roundToInt()}%", fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                SliderResetIcon(active = kotlin.math.abs(vm.mobileDesktopLyricWidth - 0.86f) > 0.01f) {
                    vm.setMobileDesktopLyricWidth(0.86f)
                }
            }
            GlassSlider(
                value = (vm.mobileDesktopLyricWidth * 100f).roundToInt().coerceIn(36, 100).toFloat(),
                onValueChange = { value -> vm.setMobileDesktopLyricWidth(value / 100f) },
                valueRange = 36f..100f,
                step = 1f,
            )
        }
        Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                RowCopy("桌面歌词纵向位置", "支持负值直接上移覆盖状态栏（也可在悬浮歌词上直接自由拖动）", Modifier.weight(1f))
                Text("${(vm.mobileDesktopLyricY * 100f).roundToInt()}%", fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                SliderResetIcon(active = kotlin.math.abs(vm.mobileDesktopLyricY - 0.045f) > 0.008f) {
                    vm.setMobileDesktopLyricY(0.045f)
                }
            }
            GlassSlider(
                value = (vm.mobileDesktopLyricY * 100f).roundToInt().coerceIn(-18, 96).toFloat(),
                onValueChange = { value -> vm.setMobileDesktopLyricY(value / 100f) },
                valueRange = -18f..96f,
                step = 1f,
            )
        }
        SelectRow(
            title = "桌面歌词显示行数",
            detail = "单行极简聚焦，或双行附带下一句；翻译与音译开启后各独立占一行",
            labels = listOf("1 行（推荐）", "2 行（含翻译 / 下句）"),
            values = listOf("1", "2"),
            current = vm.mobileDesktopLyricLines.toString(),
            onSelect = { vm.setMobileDesktopLyricLines(it.toIntOrNull() ?: 1) },
        )
        ToggleRow(
            title = "桌面歌词显示翻译",
            detail = "当前歌曲有翻译歌词时单独占用一行显示",
            value = vm.mobileDesktopLyricShowTranslation,
            onChange = { vm.setMobileDesktopLyricShowTranslation(it) },
        )
        ToggleRow(
            title = "桌面歌词显示音译 / 罗马音",
            detail = "当前歌曲有音译 / 罗马音时单独占用一行显示",
            value = vm.mobileDesktopLyricShowRomaji,
            onChange = { vm.setMobileDesktopLyricShowRomaji(it) },
        )
        SelectRow(
            title = "桌面歌词颜色来源",
            detail = "独立于播放详情页设置桌面歌词配色，默认封面取色渐变",
            labels = listOf("封面取色 · 纯色", "封面取色 · 渐变", "自定义 · 纯色", "自定义 · 渐变"),
            values = listOf("cover-solid", "cover-gradient", "custom-solid", "custom-gradient"),
            current = vm.mobileDesktopLyricColorMode,
            onSelect = { vm.setMobileDesktopLyricColorMode(it) },
        )
        if (vm.mobileDesktopLyricColorMode.startsWith("custom")) {
            ColorPickerTriggerRow("桌面歌词主色", vm.mobileDesktopLyricColor) {
                vm.colorPickerTarget = "desktop-primary"
            }
            if (vm.mobileDesktopLyricColorMode.endsWith("gradient")) {
                ColorPickerTriggerRow("桌面歌词辅色", vm.mobileDesktopLyricColor2) {
                    vm.colorPickerTarget = "desktop-secondary"
                }
            }
        }
        LinkRow(
            title = "重置桌面歌词位置与大小",
            detail = "恢复默认居中靠上位置、86% 宽度与 100% 字号",
            label = "重置",
            onClick = { vm.resetMobileDesktopLyricsGeometry() },
        )
    }
    SectionLabel("车载与蓝牙歌词")
    SettingsCard {
        ToggleRow(
            title = "蓝牙车载歌词",
            detail = "连接蓝牙车载音响时通过 AVRCP 协议同步推送实时歌词（是否显示及刷新频率取决于车型车机支持）",
            value = vm.bluetoothCarLyricsEnabled,
            onChange = { vm.setBluetoothCarLyricsEnabled(it) },
        )
        if (vm.bluetoothCarLyricsEnabled) {
            SelectRow(
                title = "车机显示方式",
                detail = "默认将歌词写入曲目名（兼容绝大多数车机），也可按车型切换",
                labels = listOf("歌词替换歌名（推荐）", "歌词替换歌手", "歌词 + 歌名拼接"),
                values = listOf(
                    com.lxlia.player.audio.BluetoothCarLyrics.MODE_TITLE,
                    com.lxlia.player.audio.BluetoothCarLyrics.MODE_ARTIST,
                    com.lxlia.player.audio.BluetoothCarLyrics.MODE_COMBINED,
                ),
                current = vm.bluetoothCarLyricsMode,
                onSelect = { vm.setBluetoothCarLyricsMode(it) },
            )
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    if (vm.bluetoothAudioConnected) "已检测到蓝牙音频设备，播放歌曲时自动向车机同步歌词"
                    else "未检测到蓝牙音频设备（连接车载蓝牙后将自动生效）",
                    fontSize = 12.sp,
                    color = if (vm.bluetoothAudioConnected) ACCENT else MUTED,
                )
            }
        }
    }
}

@Composable
private fun ColorPickerTriggerRow(label: String, value: String, onClick: () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        RowCopy(label, "点击打开可视化色盘自由选色", Modifier.weight(1f))
        Row(
            modifier = Modifier
                .clip(RoundedCornerShape(18.dp))
                .background(CHIP_BG)
                .border(0.6.dp, BORDER_SUBTLE, RoundedCornerShape(18.dp))
                .padding(start = 6.dp, end = 10.dp, top = 5.dp, bottom = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Box(
                Modifier
                    .size(22.dp)
                    .clip(CircleShape)
                    .background(parseColor(value))
                    .border(1.dp, BORDER_SUBTLE, CircleShape)
            )
            Text(value.uppercase(), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = TEXT)
            Text("调色 ›", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = ACCENT)
        }
    }
}

@Composable
private fun SyncPanel(vm: AppViewModel) {
    var manualInput by rememberSaveable(vm.lanManualTarget) { mutableStateOf(vm.lanManualTarget) }
    val localEndpoint = when {
        vm.localLanIp.isNotEmpty() && vm.lanPort > 0 -> "${vm.localLanIp}:${vm.lanPort}"
        vm.lanPort > 0 -> "0.0.0.0:${vm.lanPort}"
        else -> "正在初始化…"
    }
    SectionLabel("本机信息与自动同步")
    SettingsCard {
        Row(
            modifier = Modifier.fillMaxWidth().padding(18.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            RowCopy(
                title = "本机局域网地址",
                detail = if (vm.lanSsid.isNotEmpty()) "Wi‑Fi：${vm.lanSsid} · 其他设备可直连此地址" else "请确保设备连接同一局域网",
                modifier = Modifier.weight(1f),
            )
            Text(localEndpoint, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = ACCENT, maxLines = 1)
        }
        ToggleRow(
            title = "同局域网自动同步歌单",
            detail = "仅与已加入「设备信任圈」且开启此项的设备自动合并歌单与收藏（不覆盖音源与设置）",
            value = vm.lanAutoSync,
            onChange = { vm.setLanAutoSync(it) },
        )
        ToggleRow(
            title = "信任圈成员互通",
            detail = "开启后，配对新设备时自动同步对方信任圈里的设备并互相引荐；关闭则仅拉入当前配对设备",
            value = vm.trustCircleTransitive,
            onChange = { vm.setTrustCircleTransitive(it) },
        )
        LinkRow(
            title = "自组空间声场",
            detail = vm.soundfieldSummary(),
            label = "工作台",
            onClick = { vm.openSheet("自组声场") },
        )
    }

    val trustedIds = remember(vm.trustedDevices) { vm.trustedDevices.map { it.id }.toSet() }
    val onlineMap = remember(vm.devices) { vm.devices.associateBy { it.id } }

    SectionLabel("设备信任圈（${vm.trustedDevices.size} 台）")
    Text(
        "仅信任圈内的设备可在此发送同步或自动合并歌单，防止同 Wi-Fi 下陌生设备误同步。",
        fontSize = 12.sp,
        color = MUTED,
        modifier = Modifier.fillMaxWidth().padding(start = 4.dp, bottom = 10.dp),
    )
    SettingsCard {
        if (vm.trustedDevices.isEmpty()) {
            Text(
                "尚未信任任何设备：请在下方「附近未信任设备」点击「加入信任圈」，对端核对验证码确认后即可在此发送同步。",
                fontSize = 13.sp,
                color = MUTED,
                modifier = Modifier.fillMaxWidth().padding(18.dp),
            )
        }
        vm.trustedDevices.forEach { item ->
            val online = onlineMap[item.id]
            val platformLabel = when (item.platform) {
                "harmony" -> "HarmonyOS"
                "android" -> "Android"
                "win32", "windows" -> "Windows"
                "darwin", "macos" -> "macOS"
                "linux" -> "Linux"
                else -> item.platform
            }
            val meta = buildList {
                add(platformLabel)
                add(if (online != null) "在线 · ${online.address}:${online.port}" else "离线")
                if (online?.autoSyncPlaylists == true) add("自动同步已开启")
            }.joinToString(" · ")
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                RowCopy(title = item.name, detail = meta, modifier = Modifier.weight(1f))
                PillButton(
                    label = if (online != null) "发送" else "离线",
                    filled = online != null,
                    enabled = online != null && !vm.busy,
                    onClick = { if (online != null) vm.send(online) },
                )
                PillButton(
                    label = "移除",
                    filled = false,
                    onClick = { vm.requestRemoveTrustedDevice(item) },
                )
            }
        }
    }

    SectionLabel("手动直连（广播隔离时使用）")
    SettingsCard {
        Column(
            modifier = Modifier.fillMaxWidth().padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            RowCopy(
                title = "输入目标 IP:端口",
                detail = "广播被路由器隔离时填写对端 IP（默认端口 41300）；未信任目标将先发起验证码信任配对",
            )
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Box(
                    Modifier
                        .weight(1f)
                        .height(42.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .background(if (AppAppearance.light) Color(0x0D000000) else Color(0x14FFFFFF))
                        .padding(horizontal = 14.dp),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    if (manualInput.isEmpty()) {
                        Text("例如 192.168.1.20:41300", fontSize = 14.sp, color = MUTED, maxLines = 1)
                    }
                    BasicTextField(
                        value = manualInput,
                        cursorBrush = SolidColor(CONTROL_BLUE),
                        onValueChange = { manualInput = it },
                        singleLine = true,
                        textStyle = TextStyle(color = TEXT, fontSize = 14.sp),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                PillButton(
                    label = if (vm.busy) "处理中…" else "直连",
                    filled = true,
                    enabled = !vm.busy && manualInput.trim().isNotEmpty(),
                    onClick = { vm.sendDirect(manualInput) },
                )
            }
        }
    }

    val untrustedDevices = remember(vm.devices, trustedIds) {
        vm.devices.filter { it.id !in trustedIds }.sortedBy { it.name }
    }
    SectionLabel("附近未信任设备")
    Text(
        "此处仅用于发现附近未信任设备并发起「加入信任圈」，已信任设备请直接在上方信任圈中操作。",
        fontSize = 12.sp,
        color = MUTED,
        modifier = Modifier.fillMaxWidth().padding(start = 4.dp, bottom = 10.dp),
    )
    SettingsCard {
        if (vm.devices.isEmpty()) {
            Row(Modifier.fillMaxWidth().padding(18.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                androidx.compose.material3.CircularProgressIndicator(
                    modifier = Modifier.size(22.dp),
                    color = MUTED,
                    strokeWidth = 2.dp,
                )
                Text("正在寻找附近的 LxMine…", fontSize = 14.sp, color = MUTED)
            }
        } else if (untrustedDevices.isEmpty()) {
            Text(
                "附近发现的 ${vm.devices.size} 台设备均已在上方信任圈内，请在信任圈中发送或管理。",
                fontSize = 13.sp,
                color = MUTED,
                modifier = Modifier.fillMaxWidth().padding(18.dp),
            )
        }
        untrustedDevices.forEach { device ->
            val platformLabel = when (device.platform) {
                "harmony" -> "HarmonyOS"
                "android" -> "Android"
                "win32", "windows" -> "Windows"
                "darwin", "macos" -> "macOS"
                "linux" -> "Linux"
                else -> device.platform
            }
            val meta = buildList {
                add("未信任")
                add(platformLabel)
                add("${device.address}:${device.port}")
                if (device.ssid.isNotEmpty()) add(device.ssid)
                if (device.autoSyncPlaylists) add("自动同步已开启")
            }.joinToString(" · ")
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                RowCopy(title = device.name, detail = meta, modifier = Modifier.weight(1f))
                PillButton(
                    label = "加入信任圈",
                    filled = true,
                    enabled = !vm.busy,
                    onClick = { vm.pairDevice(device) },
                )
            }
        }
    }
    if (vm.message.isNotEmpty()) {
        Text(vm.message, fontSize = 13.sp, color = ACCENT, modifier = Modifier.fillMaxWidth().padding(top = 12.dp))
    }
}

/** 音源页：选择文件 / 粘贴脚本 / 启用 / 移除（对应 NativeSettings 的 sourcesOnly 模式）。 */
@Composable
private fun SourcesPage(vm: AppViewModel) {
    val scroll = rememberScrollState()
    val density = LocalDensity.current.density.coerceAtLeast(1f)
    LaunchedEffect(scroll, density) {
        snapshotFlow { scroll.value to scroll.isScrollInProgress }.collect { (offset, moving) ->
            vm.homeScroll(offset / density, canTrackDock = moving)
        }
    }
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(scroll)
            .padding(top = vm.headerHeight().dp, bottom = 180.dp),
        verticalArrangement = Arrangement.spacedBy(0.dp),
    ) {
        Row(
            Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 14.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            GlassSurfaceButton("批量导入音源", Modifier.weight(1f)) { vm.showFilePicker(forSource = true) }
            GlassSurfaceButton("粘贴脚本", Modifier.weight(1f)) { vm.openSheet("添加音源") }
        }
        SettingsCard(spacing = 0.dp) {
            vm.sources.forEach { source ->
                SourceRow(vm, source)
            }
        }
        Text(
            "播放使用你启用的音源，公共搜索无需登录。",
            fontSize = 12.sp,
            color = MUTED,
            modifier = Modifier.padding(start = 4.dp, top = 10.dp),
        )
    }
}

@Composable
private fun SourceRow(vm: AppViewModel, source: SyncSourcePayload) {
    val sourceMenu = rememberGlassMenuTrigger {
        listOf(
            GlassMenuItem("启用此音源") { vm.activateSource(source) },
            GlassMenuItem("移除音源") { vm.removeSource(source) },
        )
    }
    Row(
        modifier = Modifier.fillMaxWidth()
            .semantics { selected = vm.activeId == source.id }
            .combinedClickable(
                role = Role.RadioButton,
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = { vm.activateSource(source) },
                onLongClick = { sourceMenu.show() },
            ).padding(16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            Modifier
                .padding(6.dp)
                .size(20.dp)
                .clip(androidx.compose.foundation.shape.CircleShape)
                .background(if (vm.activeId == source.id) ACCENT else Color.Transparent)
                .then(
                    if (vm.activeId == source.id) Modifier
                    else Modifier.border(1.5.dp, MUTED, androidx.compose.foundation.shape.CircleShape)
                ),
            contentAlignment = Alignment.Center,
        ) {
            if (vm.activeId == source.id) {
                Canvas(Modifier.size(16.dp)) {
                    val joint = Offset(size.width * 0.42f, size.height * 0.72f)
                    drawLine(ON_ACCENT, Offset(size.width * 0.2f, size.height * 0.5f), joint, 2.dp.toPx(), StrokeCap.Round)
                    drawLine(ON_ACCENT, joint, Offset(size.width * 0.83f, size.height * 0.28f), 2.dp.toPx(), StrokeCap.Round)
                }
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Text(source.name, fontSize = 16.sp, color = TEXT, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(
                if (vm.activeId == source.id) "当前使用" else source.version.ifEmpty { "自定义音源" },
                fontSize = 12.sp,
                color = MUTED,
            )
        }
        Box(
            Modifier.size(22.dp).then(sourceMenu.modifier)
                .semantics { contentDescription = "音源操作" }
                .tapNoRipple { sourceMenu.show() },
            contentAlignment = Alignment.Center,
        ) {
            AssetIcon("ic_more.svg", size = 22.dp, tint = TEXT)
        }
    }
}

@Composable
fun GlassSurfaceButton(label: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    GlassSurface(
        modifier = modifier.height(44.dp).tapNoRipple(onClick),
        shape = RoundedCornerShape(22.dp),
        tone = GlassTone.UltraThin,
        interactive = true,
    ) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Text(label, fontSize = 16.sp, fontWeight = FontWeight.Medium, color = LocalGlassInk.current)
        }
    }
}

private data class AccountChipTileInfo(
    val id: String,
    val name: String,
    val icon: String,
    val isVip: Boolean,
)

internal val ACCOUNTS_CHIPS_VERTICAL_PAD: Dp = 12.dp

@Composable
internal fun AccountsPlatformChips(
    vm: AppViewModel,
    horizontalPadding: Dp = if (vm.wide) 32.dp else 20.dp,
    initialWidthDp: Float = 0f,
) {
    val activeTab = vm.selectedAccountTab.takeIf { it in ACCOUNT_PLATFORM_ORDER } ?: "hw"
    val hw = vm.huaweiStatus
    val accMap = vm.accountsStatus.accounts
    val tiles = listOf(
        AccountChipTileInfo(
            id = "hw",
            name = "华为音乐",
            icon = "ic_src_hw.png",
            isVip = hw.loggedIn && hw.membership?.isVip == true,
        ),
        AccountChipTileInfo(
            id = "tx",
            name = "QQ 音乐",
            icon = "ic_src_tx.png",
            isVip = accMap["tx"]?.isVip == true,
        ),
        AccountChipTileInfo(
            id = "wy",
            name = "网易云音乐",
            icon = "ic_src_wy.png",
            isVip = accMap["wy"]?.isVip == true,
        ),
        AccountChipTileInfo(
            id = "kg",
            name = "酷狗音乐",
            icon = "ic_src_kg.png",
            isVip = accMap["kg"]?.isVip == true,
        ),
        AccountChipTileInfo(
            id = "kw",
            name = "酷我音乐",
            icon = "ic_src_kw.png",
            isVip = accMap["kw"]?.isVip == true,
        ),
    )
    val density = LocalDensity.current.density.coerceAtLeast(1f)
    var barWidthDp by remember(initialWidthDp) { mutableFloatStateOf(initialWidthDp.coerceAtLeast(0f)) }
    val gapDp = 10f
    val innerWidthDp = (barWidthDp - horizontalPadding.value * 2f).coerceAtLeast(0f)
    val minTotalDp = tiles.sumOf { item ->
        val loggedIn = if (item.id == "hw") hw.loggedIn else (accMap[item.id]?.loggedIn == true)
        val extra = if (item.isVip) 38.0 else if (loggedIn) 14.0 else 0.0
        maxOf(96.0, item.name.length * 14.0 + 48.0 + extra)
    }.toFloat() + (tiles.size - 1).coerceAtLeast(0) * gapDp
    val fitsFullWidth = barWidthDp > 0f && innerWidthDp >= minTotalDp

    @Composable
    fun AccountPill(item: AccountChipTileInfo, modifier: Modifier) {
        val selected = activeTab == item.id
        val loggedIn = if (item.id == "hw") hw.loggedIn else (accMap[item.id]?.loggedIn == true)
        val badge = if (item.isVip) {
            if (item.id != "hw" && accMap[item.id]?.isSvip == true) "SVIP" else "VIP"
        } else ""
        val inner: @Composable () -> Unit = {
            Box(
                Modifier.height(40.dp).padding(horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    AssetIcon(item.icon, size = 18.dp, tint = null, systemSymbol = false)
                    Text(
                        item.name,
                        fontSize = 14.sp,
                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                        color = if (selected) ON_ACCENT else LocalGlassInk.current,
                        maxLines = 1,
                    )
                    if (badge.isNotEmpty()) {
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(if (selected) ON_ACCENT.copy(alpha = 0.16f) else ACCENT.copy(alpha = 0.16f))
                                .padding(horizontal = 5.dp, vertical = 1.dp),
                        ) {
                            Text(
                                badge,
                                fontSize = 10.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = if (selected) ON_ACCENT else ACCENT,
                                maxLines = 1,
                            )
                        }
                    } else if (loggedIn) {
                        Box(
                            modifier = Modifier
                                .size(6.dp)
                                .clip(CircleShape)
                                .background(if (selected) ON_ACCENT else Color(0xFF34D399)),
                        )
                    }
                }
            }
        }
        if (selected) {
            Box(
                modifier = modifier
                    .height(40.dp)
                    .pressDeform()
                    .background(ACCENT, CircleShape)
                    .tapNoRipple { vm.selectedAccountTab = item.id },
                contentAlignment = Alignment.Center,
            ) { inner() }
        } else {
            GlassSurface(
                modifier = modifier.height(40.dp).tapNoRipple { vm.selectedAccountTab = item.id },
                shape = CircleShape,
                tone = GlassTone.UltraThin,
                interactive = true,
            ) {
                Box(Modifier.fillMaxWidth().height(40.dp), contentAlignment = Alignment.Center) {
                    inner()
                }
            }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .onSizeChanged { barWidthDp = it.width / density },
    ) {
        if (fitsFullWidth) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = horizontalPadding, vertical = ACCOUNTS_CHIPS_VERTICAL_PAD),
                horizontalArrangement = Arrangement.spacedBy(gapDp.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                for (item in tiles) {
                    AccountPill(item, Modifier.weight(1f))
                }
            }
        } else {
            CompositionLocalProvider(androidx.compose.foundation.LocalOverscrollFactory provides null) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = horizontalPadding, vertical = ACCOUNTS_CHIPS_VERTICAL_PAD),
                    horizontalArrangement = Arrangement.spacedBy(gapDp.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    for (item in tiles) {
                        AccountPill(item, Modifier.widthIn(min = 96.dp))
                    }
                }
            }
        }
    }
}

@Composable
private fun AccountsSettingsPanel(vm: AppViewModel, horizontalPadding: Dp = if (vm.wide) 32.dp else 20.dp) {
    val activeTab = vm.selectedAccountTab.takeIf { it in ACCOUNT_PLATFORM_ORDER } ?: "hw"
    val accState = vm.accountsStatus
    val hw = vm.huaweiStatus
    val accMap = accState.accounts

    Column(
        modifier = Modifier.fillMaxWidth().padding(horizontal = horizontalPadding),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
    AnimatedContent(
        targetState = activeTab,
        transitionSpec = {
            val fromIdx = ACCOUNT_PLATFORM_ORDER.indexOf(initialState).coerceAtLeast(0)
            val toIdx = ACCOUNT_PLATFORM_ORDER.indexOf(targetState).coerceAtLeast(0)
            val slideSpec = spring<androidx.compose.ui.unit.IntOffset>(dampingRatio = 0.86f, stiffness = 460f)
            when {
                toIdx > fromIdx -> (slideInHorizontally(slideSpec) { it / 7 } + fadeIn(tween(200)))
                    .togetherWith(slideOutHorizontally(slideSpec) { -it / 10 } + fadeOut(tween(140)))
                toIdx < fromIdx -> (slideInHorizontally(slideSpec) { -it / 7 } + fadeIn(tween(200)))
                    .togetherWith(slideOutHorizontally(slideSpec) { it / 10 } + fadeOut(tween(140)))
                else -> fadeIn(tween(180)).togetherWith(fadeOut(tween(140)))
            }
        },
        label = "accounts-platform-tab",
    ) { currentPlat ->
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
    if (currentPlat == "hw") {
        HuaweiSettingsPanel(vm)
    } else {
        val pName = accountPlatformName(currentPlat)
        val rec = accMap[currentPlat] ?: com.lxlia.player.lx.PlatformAccountRecord(currentPlat, pName)
        val syncOpts = rec.syncOptions
        val syncing = vm.accountSyncingPlatform == currentPlat
        val moreMenu = rememberGlassMenuTrigger(widthDp = 220f) {
            listOf(
                GlassMenuItem("刷新会员状态") { vm.refreshPlatformAccount(currentPlat) },
                GlassMenuItem("重新网页登录") { vm.openAccountWebLogin(currentPlat) },
                GlassMenuItem("Cookie 登录 / 更新") { vm.accountCookieLoginPlatform = currentPlat },
                GlassMenuItem("退出登录", destructive = true) { vm.logoutPlatformAccount(currentPlat) },
            )
        }

        SectionLabel("${pName}账号与会员")
        SettingsCard {
            Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    val title = if (rec.loggedIn) {
                        "${rec.nickname.ifBlank { pName }}${if (rec.userId.isNotBlank()) " (ID: ${rec.userId})" else ""}"
                    } else {
                        "未登录${pName}账号"
                    }
                    Text(title, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = TEXT, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(999.dp))
                            .background(if (rec.loggedIn && rec.isVip) ACCENT.copy(alpha = 0.16f) else CHIP_BG)
                            .padding(horizontal = 10.dp, vertical = 4.dp),
                    ) {
                        Text(
                            if (rec.loggedIn) rec.vipLabel else "未登录",
                            fontSize = 11.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = if (rec.loggedIn && rec.isVip) ACCENT else MUTED,
                            maxLines = 1,
                        )
                    }
                }
                val desc = buildString {
                    if (rec.loggedIn) {
                        append("会员权益：${rec.vipLabel}")
                        if (rec.playbackReady) append(" · 支持官方播放竞速") else append(" · 缺少播放凭证，建议重新登录")
                        if (rec.lastSyncAt > 0L) append("\n已同步 ${rec.syncedLists} 个歌单（共 ${rec.syncedTracks} 首）")
                    } else {
                        append("登录本人${pName}账号后自动同步会员状态、收藏喜欢与歌单（支持双向同步），并按真实会员权益优先竞速播放。")
                    }
                }
                Text(desc, fontSize = 12.sp, color = MUTED, lineHeight = 18.sp)
                if (rec.lastError.isNotBlank()) {
                    Text(rec.lastError, fontSize = 12.sp, color = Color(0xFFFF6B6B), lineHeight = 17.sp)
                }
                Row(
                    modifier = Modifier.widthIn(max = 420.dp).fillMaxWidth().padding(top = 4.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (rec.loggedIn) {
                        HuaweiPillAction(
                            label = if (syncing) "同步中…" else "同步歌单与会员",
                            accent = true,
                            enabled = !syncing,
                            modifier = Modifier.weight(1f),
                        ) {
                            vm.syncPlatformAccount(currentPlat)
                        }
                        HuaweiPillAction(
                            label = "更多操作",
                            accent = false,
                            modifier = Modifier.weight(1f).then(moreMenu.modifier),
                        ) {
                            moreMenu.show()
                        }
                    } else {
                        HuaweiPillAction(
                            label = "官方网页登录",
                            accent = true,
                            modifier = Modifier.weight(1f),
                        ) {
                            vm.openAccountWebLogin(currentPlat)
                        }
                        HuaweiPillAction(
                            label = "Cookie 登录",
                            accent = false,
                            modifier = Modifier.weight(1f),
                        ) {
                            vm.accountCookieLoginPlatform = currentPlat
                        }
                    }
                }
                Text(
                    "安全与竞速说明：全部平台均采用官方网页登录，凭证仅保存在本机应用私有目录，绝不上传云端；仅按账号真实会员权益解析音质，非会员或受限曲目自动与已导入音源无缝并发竞速。",
                    fontSize = 11.sp,
                    color = MUTED,
                    lineHeight = 16.sp,
                )
            }
        }

        SectionLabel("曲库同步选项")
        SettingsCard {
            ToggleRow(
                title = "同步收藏歌曲",
                detail = "同步${pName}云端「我喜欢」曲目，并支持双向增删同步",
                value = syncOpts.syncFavorites,
                onChange = { v -> vm.updatePlatformSyncOptions(currentPlat, syncFavorites = v) },
            )
            ToggleRow(
                title = "同步自建与收藏歌单",
                detail = "按原歌单结构同步至曲库「${accountPlatformName(currentPlat)}」页签，自建歌单支持双向同步",
                value = syncOpts.syncPlaylists,
                onChange = { v -> vm.updatePlatformSyncOptions(currentPlat, syncPlaylists = v) },
            )
            ToggleRow(
                title = "同步最近播放",
                detail = "同步${pName}云端最近播放记录",
                value = syncOpts.syncRecent,
                onChange = { v -> vm.updatePlatformSyncOptions(currentPlat, syncRecent = v) },
            )
            ToggleRow(
                title = "登录后自动同步",
                detail = "完成${pName}网页登录后自动拉取会员信息与歌单",
                value = syncOpts.autoSyncOnLogin,
                onChange = { v -> vm.updatePlatformSyncOptions(currentPlat, autoSyncOnLogin = v) },
            )
        }
    }
    }
    }

    SectionLabel("播放竞速与曲库融合")
    SettingsCard {
        ToggleRow(
            title = "会员账号优先播放",
            detail = "按真实会员权限优先使用官方账号播放；无会员或歌曲受限时与已导入音源并发竞速无缝切换",
            value = accState.settings.accountVipPriority,
            onChange = { v -> vm.updateAccountsSettings(accountVipPriority = v) },
        )
        ToggleRow(
            title = "合并各平台「我的收藏」",
            detail = "开启后实时并入「我的收藏」并双向同步云端；关闭后拆分为独立平台收藏歌单，点击爱心可弹窗选择收藏位置",
            value = vm.isMergedPlatformFavorites(),
            onChange = { v -> vm.updateAccountsSettings(mergeFavorites = v) },
        )
        ToggleRow(
            title = "合并各平台「最近播放」",
            detail = "开启后与本机最近播放实时合并；关闭后拆分为独立平台最近播放歌单",
            value = vm.isMergedPlatformRecent(),
            onChange = { v -> vm.updateAccountsSettings(mergeRecent = v) },
        )
    }
    }
}

@Composable
private fun HuaweiSettingsPanel(vm: AppViewModel) {
    val st = vm.huaweiStatus
    val cfg = st.config
    val hwMoreMenu = rememberGlassMenuTrigger(widthDp = 224f) {
        buildList {
            if (st.loggedIn) {
                add(GlassMenuItem("刷新会员状态") { vm.refreshHuaweiMembership() })
                add(GlassMenuItem(if (st.hasSavedCredential) "密码登录器（修改 / 续登）" else "密码登录器") { vm.huaweiPasswordLoginOpen = true })
                if (st.hasSavedCredential) {
                    add(GlassMenuItem("一键自动续登") { vm.reloginHuaweiNow() })
                }
                add(GlassMenuItem("重新网页登录") { vm.startHuaweiBrowserLogin() })
                add(GlassMenuItem("手动回调 / 令牌") { vm.huaweiManualLoginOpen = true })
                if (st.hasSavedCredential) {
                    add(GlassMenuItem("清除已存密码", destructive = true) { vm.clearHuaweiSavedCredential() })
                }
                add(GlassMenuItem("退出登录", destructive = true) { vm.logoutHuaweiAccount() })
            } else {
                if (st.hasSavedCredential) {
                    add(GlassMenuItem("官方网页登录") { vm.startHuaweiBrowserLogin() })
                }
                add(GlassMenuItem("手动回调 / 令牌") { vm.huaweiManualLoginOpen = true })
                if (st.hasSavedCredential) {
                    add(GlassMenuItem("清除已存密码", destructive = true) { vm.clearHuaweiSavedCredential() })
                }
            }
        }
    }

    SectionLabel("华为音乐账号与会员")
    SettingsCard {
        Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                val accountTitle = when {
                    st.loggedIn && st.displayName.isNotBlank() -> st.displayName
                    st.loggedIn && st.snsUserId.isNotBlank() -> "华为账号 (${st.snsUserId})"
                    st.loggedIn -> "已登录华为账号"
                    st.authPending -> "等待完成华为账号授权…"
                    else -> "未登录华为账号"
                }
                Text(accountTitle, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = TEXT, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                val badgeText = when {
                    st.loggedIn && st.membership?.isVip == true -> st.membership.planName
                    st.loggedIn -> "已登录"
                    else -> "未登录"
                }
                val isVip = st.loggedIn && st.membership?.isVip == true
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(999.dp))
                        .background(if (isVip) ACCENT.copy(alpha = 0.16f) else CHIP_BG)
                        .padding(horizontal = 10.dp, vertical = 4.dp),
                ) {
                    Text(badgeText, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = if (isVip) ACCENT else MUTED, maxLines = 1)
                }
            }
            val subLine = buildString {
                if (st.loggedIn) {
                    append("会员状态：${st.membership?.summaryText ?: "点击「刷新会员」获取最新状态"}")
                    append("\n会话保活：已开启 20 分钟自动保活与 25 分钟会话预刷新，显著减少断连")
                } else {
                    append("支持「密码登录器」（Android Keystore 加密记住密码，掉线自动续登）或「官方网页登录」，自动同步会员、歌单与双向收藏。")
                }
                if (st.hasSavedCredential) {
                    append("\n密码登录器：已本机加密记住 ${st.savedAccountMasked.ifBlank { "华为账号" }}（${if (st.autoReloginEnabled) "掉线自动续登已开启" else "仅手动一键续登"}）")
                }
                st.syncStats?.takeIf { it.lastSyncAt > 0L }?.let { s ->
                    append("\n上次同步：收藏 ${s.favoriteCount} 首 · 自建 ${s.ownedPlaylistCount} 个 · 收藏歌单 ${s.savedPlaylistCount} 个 · 最近播放 ${s.recentCount} 首")
                }
            }
            Text(subLine, fontSize = 12.sp, color = MUTED, lineHeight = 18.sp)
            if (st.lastError.isNotBlank()) {
                Text(st.lastError, fontSize = 12.sp, color = Color(0xFFFF6B6B), lineHeight = 17.sp)
            }
            Row(
                modifier = Modifier.widthIn(max = 420.dp).fillMaxWidth().padding(top = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (st.loggedIn) {
                    HuaweiPillAction(
                        label = if (st.syncing) "同步中…" else "同步歌单与会员",
                        accent = true,
                        enabled = !st.syncing,
                        modifier = Modifier.weight(1f),
                    ) {
                        vm.syncHuaweiLibrary(silent = false)
                    }
                    HuaweiPillAction(
                        label = "更多操作",
                        accent = false,
                        modifier = Modifier.weight(1f).then(hwMoreMenu.modifier),
                    ) {
                        hwMoreMenu.show()
                    }
                } else {
                    HuaweiPillAction(
                        label = if (st.hasSavedCredential) "一键自动续登" else "官方网页登录",
                        accent = true,
                        modifier = Modifier.weight(1f),
                    ) {
                        if (st.hasSavedCredential) vm.reloginHuaweiNow() else vm.startHuaweiBrowserLogin()
                    }
                    HuaweiPillAction(
                        label = "密码登录器",
                        accent = false,
                        modifier = Modifier.weight(1f),
                    ) {
                        vm.huaweiPasswordLoginOpen = true
                    }
                    HuaweiPillAction(
                        label = "···",
                        accent = false,
                        modifier = Modifier.width(44.dp).then(hwMoreMenu.modifier),
                    ) {
                        hwMoreMenu.show()
                    }
                }
            }
            Text(
                "说明：采用华为账号标准 HMS OAuth 2.0 授权，密码登录器使用 Android Keystore（AES-256-GCM）仅在本机加密保存，不上传任何第三方服务器；触发图形/短信安全验证时将交由你在官方页面完成。",
                fontSize = 11.sp,
                color = MUTED,
                lineHeight = 16.sp,
            )
        }
    }

    SectionLabel("曲库同步选项")
    SettingsCard {
        if (st.hasSavedCredential) {
            ToggleRow(
                title = "掉线自动无感续登",
                detail = "检测到华为音乐会话超时后自动利用本机加密凭据与持久会话静默续登",
                value = st.autoReloginEnabled,
                onChange = { v -> vm.toggleHuaweiAutoRelogin(v) },
            )
        }
        ToggleRow(
            title = "同步收藏歌曲",
            detail = "同步华为音乐云端收藏曲目，并支持双向增删同步",
            value = cfg.syncFavorites,
            onChange = { v -> vm.saveHuaweiConfig(cfg.copy(syncFavorites = v), "") },
        )
        ToggleRow(
            title = "同步自建与收藏歌单",
            detail = "按原歌单结构同步至曲库「华为音乐」页签，自建歌单支持双向同步",
            value = cfg.syncPlaylists,
            onChange = { v -> vm.saveHuaweiConfig(cfg.copy(syncPlaylists = v), "") },
        )
        ToggleRow(
            title = "同步最近播放",
            detail = "同步华为音乐云端最近播放记录",
            value = cfg.syncRecent,
            onChange = { v -> vm.saveHuaweiConfig(cfg.copy(syncRecent = v), "") },
        )
        ToggleRow(
            title = "登录后自动同步",
            detail = "完成网页授权后自动拉取会员信息与歌单",
            value = cfg.autoSyncOnLogin,
            onChange = { v -> vm.saveHuaweiConfig(cfg.copy(autoSyncOnLogin = v), "") },
        )
    }
}

@Composable
private fun HuaweiPillAction(
    label: String,
    accent: Boolean,
    enabled: Boolean = true,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    Box(
        modifier = modifier
            .height(40.dp)
            .clip(RoundedCornerShape(20.dp))
            .background(if (accent) ACCENT else CHIP_BG)
            .border(1.dp, if (accent) Color.Transparent else BORDER_SUBTLE, RoundedCornerShape(20.dp))
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            label,
            fontSize = 14.sp,
            fontWeight = if (accent) FontWeight.SemiBold else FontWeight.Medium,
            color = (if (accent) ON_ACCENT else TEXT).copy(alpha = if (enabled) 1f else 0.45f),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/** 文件选择：音源脚本 / 歌单文件（对应鸿蒙 DocumentViewPicker）。 */
fun AppViewModel.showFilePicker(forSource: Boolean) {
    pendingFilePickForSource = forSource
    // 由 AppScreen 观察这个标记去拉起系统文件选择器。
    filePickRequest = System.currentTimeMillis()
}
