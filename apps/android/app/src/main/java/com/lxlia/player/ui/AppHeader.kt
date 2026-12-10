package com.lxlia.player.ui

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lxlia.player.lx.SearchSource

/** 一级页顶栏与二级页顶栏共用一个宿主，返回球与标题采用一镜到底弹性平滑过渡，几何与鸿蒙 Index.header() 严格一致。 */
@Composable
fun AppHeader(vm: AppViewModel) {
    val isSecondary = vm.secondaryHeader()
    val backProgress by animateFloatAsState(
        targetValue = if (isSecondary) 1f else 0f,
        animationSpec = spring(dampingRatio = 0.84f, stiffness = 420f),
        label = "header-back-morph",
    )
    val horizontal = if (vm.wide) 32.dp else 20.dp
    val titleText = if (isSecondary) vm.secondaryTitle() else vm.primaryTitle()
    val subtitleText = if (isSecondary) vm.secondarySubtitle() else vm.headerSubtitle()

    Box(Modifier.fillMaxWidth().height(vm.headerHeight().dp)) {
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(
                        start = horizontal,
                        end = horizontal,
                        top = vm.statusInset.dp + 6.dp,
                        bottom = if (isSecondary) 6.dp else 12.dp,
                    ),
            ) {
                // 单节点一镜到底返回球：固定在 (horizontal, statusInset + 6.dp) 38.dp，二级页互切时不销毁不跳动。
                if (backProgress > 0.01f) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.TopStart)
                            .graphicsLayer {
                                alpha = backProgress.coerceIn(0f, 1f)
                                val s = 0.62f + 0.38f * backProgress.coerceIn(0f, 1f)
                                scaleX = s
                                scaleY = s
                            },
                    ) {
                        MaterialIconButton(
                            icon = "ic_back.svg",
                            label = vm.secondaryBackLabel(),
                            diameter = 38.dp,
                            enabled = isSecondary,
                            onClick = { if (isSecondary) vm.secondaryBack()() },
                        )
                    }
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = (50f * backProgress.coerceIn(0f, 1f)).dp),
                    verticalAlignment = Alignment.Top,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Column(
                        modifier = Modifier.weight(1f).padding(top = 2.dp),
                        verticalArrangement = Arrangement.spacedBy(3.dp),
                    ) {
                        Text(
                            titleText,
                            fontSize = 28.sp,
                            fontWeight = FontWeight.Bold,
                            color = TEXT,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.pointerInput(vm.tab, isSecondary) {
                                // 双击左上角 LxMine 标题 = 刷新首页内容，并根据开关重算算法推荐。
                                detectTapGestures(
                                    onDoubleTap = {
                                        if (!isSecondary && vm.tab == "发现") {
                                            vm.onDoubleTapHomeHeader()
                                        }
                                    },
                                )
                            },
                        )
                        if (subtitleText.isNotEmpty()) {
                            Text(
                                subtitleText,
                                fontSize = 12.sp,
                                color = MUTED,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                    if (!isSecondary && vm.tab == "资料库" && vm.openedPlaylist == null && !vm.downloadsOpen) {
                        val layoutMenu = rememberGlassMenuTrigger(widthDp = 196f) {
                            listOf(
                                GlassMenuItem(if (vm.libraryViewMode == "list") "切换为卡片拼贴视图" else "切换为常规列表视图") {
                                    vm.setLibraryViewMode(if (vm.libraryViewMode == "list") "mosaic" else "list")
                                },
                                GlassMenuItem("DIY 排序与变形…") { vm.libraryDiyOpen = true },
                                GlassMenuItem("随机排列") { vm.refreshLibraryMosaic() },
                                GlassMenuItem("恢复默认列表布局") { vm.resetLibraryLayout() },
                            )
                        }
                        val libSearchActive = vm.librarySearchOpen
                        val libActionsAlpha by animateFloatAsState(
                            if (libSearchActive) 0f else 1f,
                            tween(
                                durationMillis = if (libSearchActive) 120 else 180,
                                delayMillis = if (libSearchActive) 0 else 160,
                            ),
                            label = "lib-header-actions-alpha",
                        )
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.Top,
                            modifier = Modifier.graphicsAlpha(libActionsAlpha),
                        ) {
                            // 搜索球由 FloatingPageSearchEntry 单节点一镜到底承载（与首页 HomeSearchEntry 同源），此处仅预留 38dp 槽位。
                            Spacer(Modifier.size(38.dp))
                            Box(layoutMenu.modifier) {
                                MaterialIconButton("refresh.svg", "曲库布局与 DIY", diameter = 38.dp, enabled = !libSearchActive, onClick = { layoutMenu.show() })
                            }
                            MaterialIconButton("ic_download.svg", "下载管理", diameter = 38.dp, enabled = !libSearchActive, onClick = { vm.openDownloads() })
                            MaterialIconButton("ic_import.svg", "导入歌单", diameter = 38.dp, enabled = !libSearchActive, onClick = { vm.openSheet("导入歌单") })
                            MaterialIconButton("ic_plus.svg", "新建歌单", diameter = 38.dp, enabled = !libSearchActive, onClick = {
                                vm.createPlaylistTargetPlatform = vm.libraryPlatformTab
                                vm.openSheet("新建歌单")
                            })
                        }
                    }
                }
            }
            if (isSecondary && vm.tab == "发现" && vm.searchOpen) {
                // 搜索胶囊由 HomeSearchEntry 单独绘制；这里保留 38dp 占位与下方平台/类型胶囊。
                Spacer(Modifier.height(38.dp))
                SearchFilterRow(vm)
            }
        }
        // 本地音乐页右上角动作：智能识别 / 导入 / 搜索占位（搜索球由 FloatingPageSearchEntry 单节点一镜到底承载）。
        val opened = vm.openedPlaylist
        if (vm.secondaryHeader() && opened != null && opened.kind == "local") {
            val listSearchActive = vm.listSearchOpen
            val listActionsAlpha by animateFloatAsState(
                if (listSearchActive) 0f else 1f,
                tween(
                    durationMillis = if (listSearchActive) 120 else 180,
                    delayMillis = if (listSearchActive) 0 else 160,
                ),
                label = "local-header-actions-alpha",
            )
            Row(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(end = if (vm.wide) 32.dp else 20.dp, top = vm.statusInset.dp + 6.dp)
                    .graphicsAlpha(listActionsAlpha),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                MaterialIconButton(
                    "ic_sparkle.svg",
                    "智能识别手机里的音频",
                    diameter = 38.dp,
                    rawNoTint = true,
                    systemSymbol = false,
                    enabled = !vm.localMusicBusy && !listSearchActive,
                    onClick = { vm.scanLocalMusic() },
                )
                MaterialIconButton("ic_import.svg", "导入本地音频", diameter = 38.dp, enabled = !vm.localMusicBusy && !listSearchActive, onClick = { vm.pickLocalAudio() })
                Spacer(Modifier.size(38.dp))
            }
        }
        // 非本地歌单顶栏右上角搜索球已由 FloatingPageSearchEntry 单节点一镜到底承载（与首页 HomeSearchEntry 同源）。
    }
}

@Composable
private fun SearchFilterRow(vm: AppViewModel) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(36.dp)
            .padding(horizontal = if (vm.wide) 34.dp else 22.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("平台", fontSize = 12.sp, color = MUTED)
            CapsuleSelect(
                label = vm.platform.label,
                items = vm.platforms.map { it.label },
                modifier = Modifier.weight(1f),
                onSelect = { index ->
                    vm.platform = vm.platforms[index]
                    vm.searchToken++
                    vm.loading = false
                    vm.results = emptyList()
                    vm.entities = emptyList()
                    vm.openedEntity = null
                    if (vm.keyword.trim().isNotEmpty()) vm.search()
                },
            )
        }
        Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("类型", fontSize = 12.sp, color = MUTED)
            CapsuleSelect(
                label = vm.searchKinds[vm.searchKindIds.indexOf(vm.searchKind).coerceAtLeast(0)],
                items = vm.searchKinds,
                modifier = Modifier.weight(1f),
                onSelect = { index ->
                    vm.searchKind = vm.searchKindIds[index]
                    vm.searchToken++
                    vm.loading = false
                    vm.results = emptyList()
                    vm.entities = emptyList()
                    if (vm.keyword.trim().isNotEmpty()) vm.search()
                },
            )
        }
    }
}

@Composable
private fun CapsuleSelect(label: String, items: List<String>, modifier: Modifier = Modifier, onSelect: (Int) -> Unit) {
    val menu = rememberGlassMenuTrigger {
        items.mapIndexed { index, item ->
            GlassMenuItem(item, selected = item == label) { onSelect(index) }
        }
    }
    GlassSurface(
        modifier = modifier.height(36.dp).then(menu.modifier).tapNoRipple { menu.show() },
        shape = RoundedCornerShape(18.dp),
        tone = GlassTone.UltraThin,
        interactive = true,
    ) {
        Box(Modifier.fillMaxWidth().height(36.dp), contentAlignment = Alignment.CenterStart) {
            Text(label, fontSize = 13.sp, color = LocalGlassInk.current, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 12.dp))
        }
    }
}

/** 搜索入口：一根胶囊同时承担“展开的搜索条”和“收起后的圆球”，只改变几何不重建。 */
@Composable
fun HomeSearchEntry(vm: AppViewModel) {
    val morph = vm.searchMorph
    val pad = if (vm.wide) 32f else 20f
    val spec = spring<Float>(dampingRatio = 0.83f, stiffness = Spring.StiffnessMediumLow)
    val barWidth = (vm.viewportWidth - pad * 2).coerceAtLeast(160f)
    val barY = vm.statusInset + 64f
    val ballX = vm.viewportWidth - pad - 38f
    val ballY = vm.statusInset + 6f
    val rawMorph by animateFloatAsState(morph, spec, label = "search-morph")
    val animatedMorph = rawMorph.coerceIn(0f, 1f)
    val x = pad + (ballX - pad) * animatedMorph
    val y = barY + (ballY - barY) * animatedMorph
    val width = barWidth + (38f - barWidth) * animatedMorph
    val height = 38f
    val radius = 19f
    val fade = (1f - animatedMorph * 2.2f).coerceAtLeast(0f)
    var pressed by remember { mutableStateOf(false) }
    val focusRequester = remember { androidx.compose.ui.focus.FocusRequester() }
    val focusManager = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    LaunchedEffect(vm.searchOpen) {
        if (vm.searchOpen) {
            val token = vm.searchToken
            kotlinx.coroutines.delay(120)
            if (vm.searchToken == token) runCatching { focusRequester.requestFocus() }
        }
    }
    LaunchedEffect(vm.searchToken) {
        if (vm.searchOpen && vm.loading) {
            focusManager.clearFocus()
            keyboard?.hide()
        }
    }
    val scale by animateFloatAsState(if (pressed) GLASS_PRESS_SCALE else 1f, spring(0.9f, Spring.StiffnessMedium), label = "search-press")
    val pressScale = scale

    Box(
        Modifier
            .offset(x = x.dp, y = y.dp)
            .width(width.dp)
            .height(height.dp)
            .graphicsScale(pressScale),
    ) {
        GlassSurface(
            modifier = Modifier
                .fillMaxWidth()
                .height(height.dp)
                .semantics { contentDescription = "搜索歌曲、歌手" }
                .clickable(
                    interactionSource = remember { androidx.compose.foundation.interaction.MutableInteractionSource() },
                    indication = null,
                    onClick = { vm.openSearch() },
                ),
            shape = RoundedCornerShape(radius.dp),
            tone = GlassTone.UltraThin,
            liquid = true,
            interactive = true,
        ) {
            val innerPadH = (14f - 4f * animatedMorph).dp
            val innerGap = (8f * (1f - animatedMorph)).dp
            Row(
                modifier = Modifier.fillMaxWidth().height(height.dp).padding(horizontal = innerPadH),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(innerGap),
            ) {
                AssetIcon("ic_search.svg", size = 18.dp, alpha = 0.72f, tint = LocalGlassInk.current)
                val ink = LocalGlassInk.current
                if (vm.searchOpen) {
                    BasicTextField(
                        value = vm.keyword,
                        cursorBrush = SolidColor(CONTROL_BLUE),
                        onValueChange = { vm.keyword = it },
                        singleLine = true,
                        textStyle = TextStyle(color = ink, fontSize = 15.sp),
                        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(
                            imeAction = androidx.compose.ui.text.input.ImeAction.Search,
                        ),
                        keyboardActions = androidx.compose.foundation.text.KeyboardActions(
                            onSearch = { vm.search() },
                        ),
                        modifier = Modifier
                            .weight(1f)
                            .height(height.dp)
                            .focusRequester(focusRequester),
                        // 输入文字和占位文字都放进同一个居中的 decorationBox，
                        // 不再让 BasicTextField 顶部对齐后和胶囊错位。
                        decorationBox = { innerTextField ->
                            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.CenterStart) {
                                if (vm.keyword.isEmpty()) {
                                    Text("歌曲、歌手、歌词", fontSize = 15.sp, color = ink.copy(alpha = 0.55f))
                                }
                                innerTextField()
                            }
                        },
                    )
                    Text(
                        "搜索",
                        fontSize = 13.sp,
                        color = ink,
                        modifier = Modifier.clickable { vm.search() }.padding(4.dp),
                    )
                } else if (animatedMorph < 0.5f) {
                    Text("歌曲、歌手、歌词", fontSize = 15.sp, color = ink.copy(alpha = 0.55f), modifier = Modifier.weight(1f).graphicsAlpha(fade))
                    Text("搜索", fontSize = 13.sp, color = ink.copy(alpha = 0.55f), modifier = Modifier.graphicsAlpha(fade))
                }
            }
        }
    }
}

/**
 * 曲库 / 歌单 / 本地音乐顶部悬浮搜索球 ↔ 搜索胶囊（与首页 HomeSearchEntry 100% 同源单节点一镜到底）：
 * 收起态自身即为顶栏 38dp 液态玻璃搜索球；点击后同一节点从精确球心坐标直接弹性展开为全宽 44dp 液态玻璃胶囊。
 */
@Composable
fun FloatingPageSearchEntry(vm: AppViewModel) {
    val inLibrary = vm.tab == "资料库" && vm.openedPlaylist == null && !vm.downloadsOpen && !vm.sourcesOpen
    val inPlaylist = vm.openedPlaylist != null
    if (!inLibrary && !inPlaylist) return

    val active = (inLibrary && vm.librarySearchOpen) || (inPlaylist && vm.listSearchOpen)
    val spec = spring<Float>(dampingRatio = 0.83f, stiffness = Spring.StiffnessMediumLow)
    val rawExpand by animateFloatAsState(if (active) 1f else 0f, spec, label = "page-float-search")
    val expand = rawExpand.coerceIn(0f, 1f)

    val pad = if (vm.wide) 32f else 20f
    val fullW = (vm.viewportWidth - pad * 2).coerceAtLeast(200f)
    // 精确对应搜索球在顶栏中的真实横坐标：曲库左侧 5 球首位（偏移 4*(38+8) = 184dp），歌单/本地在最右侧。
    val rightOffset = if (inLibrary) (5 * 38f + 4 * 8f) else 38f
    val ballX = (vm.viewportWidth - pad - rightOffset).coerceAtLeast(pad)
    val ballY = vm.statusInset + 6f
    val barY = vm.statusInset + 6f
    val x = ballX + (pad - ballX) * expand
    val y = ballY + (barY - ballY) * expand
    val width = 38f + (fullW - 38f) * expand
    val height = 38f
    val radius = 19f
    val contentAlpha = ((expand - 0.35f) / 0.65f).coerceIn(0f, 1f)
    val query = if (inLibrary) vm.libraryQuery else vm.listQuery
    val placeholder = if (inLibrary) "搜索当前曲库歌单或歌曲" else "搜索本列表歌曲、歌手或专辑"
    val focusRequester = remember { androidx.compose.ui.focus.FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current
    LaunchedEffect(active) {
        if (active) {
            kotlinx.coroutines.delay(90)
            runCatching { focusRequester.requestFocus() }
        } else {
            keyboard?.hide()
        }
    }

    Box(
        Modifier
            .offset(x = x.dp, y = y.dp)
            .width(width.dp)
            .height(height.dp),
    ) {
        GlassSurface(
            modifier = Modifier
                .fillMaxSize()
                .semantics { contentDescription = if (inLibrary) "搜索曲库歌单与歌曲" else "搜索本列表" }
                .clickable(
                    interactionSource = remember { androidx.compose.foundation.interaction.MutableInteractionSource() },
                    indication = null,
                    enabled = !active,
                    onClick = {
                        if (inLibrary) vm.librarySearchOpen = true else vm.listSearchOpen = true
                    },
                ),
            shape = RoundedCornerShape(radius.dp),
            tone = GlassTone.UltraThin,
            liquid = true,
            interactive = true,
        ) {
            val innerPadH = (10f + 4f * expand).dp
            val innerGap = (8f * expand).dp
            Row(
                modifier = Modifier.fillMaxSize().padding(horizontal = innerPadH),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(innerGap),
            ) {
                AssetIcon("ic_search.svg", size = 18.dp, alpha = 0.78f, tint = LocalGlassInk.current)
                if (expand > 0.35f) {
                    val ink = LocalGlassInk.current
                    BasicTextField(
                        value = query,
                        cursorBrush = SolidColor(CONTROL_BLUE),
                        onValueChange = {
                            if (inLibrary) vm.libraryQuery = it else vm.listQuery = it
                        },
                        singleLine = true,
                        textStyle = TextStyle(color = ink, fontSize = 14.sp),
                        modifier = Modifier
                            .weight(1f)
                            .height(height.dp)
                            .graphicsAlpha(contentAlpha)
                            .focusRequester(focusRequester),
                        decorationBox = { innerTextField ->
                            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.CenterStart) {
                                if (query.isEmpty()) {
                                    Text(placeholder, fontSize = 14.sp, color = ink.copy(alpha = 0.52f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                                }
                                innerTextField()
                            }
                        },
                    )
                    if (query.isNotEmpty()) {
                        Text(
                            "清空",
                            fontSize = 12.sp,
                            color = MUTED,
                            modifier = Modifier
                                .graphicsAlpha(contentAlpha)
                                .clickable {
                                    if (inLibrary) vm.libraryQuery = "" else vm.listQuery = ""
                                }
                                .padding(horizontal = 4.dp, vertical = 6.dp),
                        )
                    }
                    Text(
                        "取消",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        color = ACCENT,
                        modifier = Modifier
                            .graphicsAlpha(contentAlpha)
                            .clickable {
                                if (inLibrary) {
                                    vm.librarySearchOpen = false
                                    vm.libraryQuery = ""
                                } else {
                                    vm.listSearchOpen = false
                                    vm.listQuery = ""
                                }
                            }
                            .padding(horizontal = 4.dp, vertical = 6.dp),
                    )
                }
            }
        }
    }
}

private fun Modifier.graphicsScale(value: Float): Modifier = this.graphicsLayer {
    scaleX = value
    scaleY = value
}

private fun Modifier.graphicsAlpha(value: Float): Modifier = this.graphicsLayer { alpha = value }
