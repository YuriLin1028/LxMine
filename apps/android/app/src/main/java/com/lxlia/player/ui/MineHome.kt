package com.lxlia.player.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lxlia.player.model.FeedPlaylist
import com.lxlia.player.model.FeedSection
import com.lxlia.player.model.HomeFeed
import com.lxlia.player.model.MusicPlaylist
import com.lxlia.player.model.Song
import java.util.Calendar

private val GRADS = listOf(
    listOf(Color(0xFF0B2B5B), Color(0xFF38BDF8)),
    listOf(Color(0xFF162456), Color(0xFF64D2FF)),
    listOf(Color(0xFF1E295E), Color(0xFF818CF8)),
    listOf(Color(0xFF0D4A56), Color(0xFF2DD4BF)),
    listOf(Color(0xFF1B3A73), Color(0xFF7DD3FC)),
    listOf(Color(0xFF2B2467), Color(0xFFA5B4FC)),
)

private fun gradFor(name: String): List<Color> {
    var hash = 0
    for (char in name) hash = (hash * 31 + char.code) and 0x7FFFFFFF
    return GRADS[hash % GRADS.size]
}

private fun cardBorderBrush(): Brush = if (AppAppearance.light) {
    Brush.verticalGradient(listOf(Color(0x22000000), Color(0x08000000)))
} else {
    Brush.verticalGradient(listOf(Color(0x2EFFFFFF), Color(0x0AFFFFFF)))
}

/** 封面卡：有封面用封面，缺封面用名称哈希渐变 + 首字兜底，配细腻高光描边。 */
@Composable
fun CoverCard(
    cover: String,
    name: String,
    source: String?,
    radius: Int = 16,
    badgeSize: Int = 20,
    countText: String = "",
    fallbackText: Float = 40f,
    modifier: Modifier = Modifier,
) {
    val cardShape = RoundedCornerShape(radius.dp)
    Box(modifier.aspectRatio(1f)) {
        Box(
            Modifier
                .fillMaxSize()
                .clip(cardShape)
                .background(if (AppAppearance.light) Color(0xFFD5DAE2) else Color(0xFF17191C))
                .border(0.75.dp, cardBorderBrush(), cardShape),
        ) {
            if (cover.isNotEmpty()) {
                RemoteImage(cover, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop, sizePx = 360)
            } else {
                val colors = gradFor(name)
                Box(
                    Modifier
                        .fillMaxSize()
                        .background(Brush.linearGradient(colors)),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        name.take(2),
                        fontSize = (fallbackText * 0.7f).sp,
                        fontWeight = FontWeight.Bold,
                        color = Color(0xFFF2F1F7),
                    )
                }
            }
            if (countText.isNotEmpty()) {
                Row(
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .padding(6.dp)
                        .clip(RoundedCornerShape(11.dp))
                        .background(Color(0x66000000))
                        .padding(horizontal = 7.dp, vertical = 3.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(3.dp),
                ) {
                    AssetIcon("ic_play.svg", size = 10.dp, tint = Color.White)
                    Text(countText, fontSize = 10.sp, color = Color.White, maxLines = 1)
                }
            }
        }
        val badge = sourceBadgeAsset(source)
        if (badge != null) {
            Box(Modifier.align(Alignment.TopEnd).padding(if (badgeSize >= 20) 5.dp else 4.dp)) {
                Box(Modifier.size(badgeSize.dp).clip(CircleShape)) {
                    AssetIcon(badge, size = badgeSize.dp)
                }
            }
        }
    }
}

private fun bannerNote(item: FeedPlaylist): String {
    if (item.id == "daily-30") {
        if (item.period == "personalized") {
            return "为你定制 · 融合常听歌手"
        }
        val now = Calendar.getInstance()
        return "${now.get(Calendar.MONTH) + 1}月${now.get(Calendar.DAY_OF_MONTH)}日 · 融合推荐 ${item.count} 首"
    }
    val plays = formatPlayCount(item.playCount)
    val parts = mutableListOf<String>()
    if (plays.isNotEmpty()) parts.add("${plays}次播放")
    if (item.count > 0) parts.add("${item.count} 首")
    return parts.joinToString(" · ").ifEmpty { "打开播放" }
}

private fun bannerItems(feed: HomeFeed?): List<FeedPlaylist> {
    val items = mutableListOf<FeedPlaylist>()
    feed?.daily?.let { items.add(it) }
    val chartPool = feed?.bannerCharts?.takeIf { it.isNotEmpty() } ?: feed?.charts.orEmpty()
    for (chart in chartPool) {
        if (items.size >= 6) break
        items.add(chart)
    }
    return items
}

private val ORDERED_HOME_ANCHORS = arrayOf("banner", "forYou", "newSongs", "playlists", "charts", "hot", "category")

/**
 * 首页：华为音乐样式的融合首屏（头图、猜你喜欢、新歌速递、推荐/排行/热门/分类、相似推荐）。
 * 全量使用虚拟化 LazyColumn，仅挂载可视区域内板块与歌曲行，滚动零全局测量与重组卡顿。
 */
@Composable
fun HomePage(
    vm: AppViewModel,
    contentTop: Float,
    wide: Boolean,
    listState: LazyListState = rememberLazyListState(),
    rubberTarget: androidx.compose.runtime.MutableFloatState? = null,
    rubberOffset: androidx.compose.runtime.State<Float>? = null,
    onScrollOffset: (Float, Boolean) -> Unit,
    onEdgeBottom: (Boolean) -> Unit,
) {
    val feed = vm.homeFeed
    val likedKeys = vm.likedKeys
    val hiddenSections = vm.hiddenHomeSections
    val density = LocalDensity.current.density.coerceAtLeast(1f)
    var newSongsSort by rememberSaveable { mutableStateOf("added") }
    var newSongsManual by rememberSaveable { mutableStateOf<List<String>>(emptyList()) }
    var orderOpen by remember { mutableStateOf(false) }
    var orderSongs by remember { mutableStateOf<List<Song>>(emptyList()) }
    androidx.activity.compose.BackHandler(enabled = orderOpen) { orderOpen = false }

    val banners = remember(feed) { bannerItems(feed) }
    val hasVisibleChips = remember(hiddenSections) { HOME_CHIP_ITEMS.any { it.anchor !in hiddenSections } }
    val forYouSongs = remember(feed) { feed?.forYou?.takeIf { it.isNotEmpty() } ?: feed?.similar.orEmpty() }
    val sortedNewSongs = remember(feed?.newSongs, newSongsSort, newSongsManual) {
        orderSongList(feed?.newSongs.orEmpty(), newSongsSort, newSongsManual)
    }
    val topNewSongs = remember(sortedNewSongs) { sortedNewSongs.take(10) }
    val visibleSections = remember(feed?.sections, hiddenSections) {
        feed?.sections?.filter { it.id !in hiddenSections }.orEmpty()
    }
    val showSimilar = feed != null && feed.forYou.isNotEmpty() && feed.similar.isNotEmpty()

    val itemKeys = remember(feed, banners, hasVisibleChips, hiddenSections, forYouSongs, topNewSongs, visibleSections, showSimilar) {
        buildList {
            if (feed == null) add("loading")
            if (banners.isNotEmpty()) add("banner")
            if (feed != null && hasVisibleChips) add("chipsSlot")
            if (feed != null && "forYou" !in hiddenSections && forYouSongs.isNotEmpty()) add("forYou")
            if (feed != null && "newSongs" !in hiddenSections && topNewSongs.isNotEmpty()) {
                add("newSongs")
                topNewSongs.forEach { add("newSong:${it.key}") }
            }
            visibleSections.forEach { add(it.id) }
            if (showSimilar) add("similar")
        }
    }

    LaunchedEffect(listState, density, itemKeys, hiddenSections) {
        snapshotFlow {
            if (vm.tab == "发现" && !vm.showPlayer && !vm.searchOpen && vm.feedSection.isEmpty()) {
                val layoutInfo = listState.layoutInfo
                val firstIdx = listState.firstVisibleItemIndex
                val firstOffset = listState.firstVisibleItemScrollOffset
                val moving = listState.isScrollInProgress
                val atBottom = !listState.canScrollForward && layoutInfo.totalItemsCount > 0
                val offsetDp = if (firstIdx == 0) {
                    firstOffset / density
                } else {
                    maxOf(60f, firstIdx * 220f + firstOffset / density)
                }
                val barLinePx = (vm.statusInset + 180f) * density
                val beforePad = layoutInfo.beforeContentPadding
                var active = "banner"
                var lastVisible = ""
                for (anchor in ORDERED_HOME_ANCHORS) {
                    if (anchor != "banner" && anchor in hiddenSections) continue
                    if (anchor != "banner") lastVisible = anchor
                    val idx = itemKeys.indexOf(anchor)
                    if (idx < 0) continue
                    if (idx < firstIdx) {
                        active = anchor
                        continue
                    }
                    val info = layoutInfo.visibleItemsInfo.firstOrNull { it.key == anchor } ?: break
                    if (beforePad + info.offset <= barLinePx) active = anchor else break
                }
                if (atBottom && lastVisible.isNotEmpty()) active = lastVisible
                QuadrupleHomeScroll(offsetDp, moving, atBottom, active)
            } else {
                null
            }
        }.collect { state ->
            if (state == null) return@collect
            onScrollOffset(state.offsetDp, state.moving)
            onEdgeBottom(state.atBottom)
            vm.updateChipAnchorDirectly(state.activeAnchor)
        }
    }

    val topPad = contentTop + 12f
    // 快捷胶囊点击 → 滚到对应板块（支持未挂载底部板块一步直达）。
    LaunchedEffect(vm.scrollRequest, density, itemKeys) {
        val anchor = vm.scrollRequest ?: return@LaunchedEffect
        if (anchor == "banner") {
            listState.animateScrollToItem(0, 0)
        } else {
            val idx = itemKeys.indexOf(anchor)
            if (idx >= 0) {
                val scrollOffsetPx = ((topPad + 24f - (vm.statusInset + 128f)) * density).toInt()
                listState.animateScrollToItem(idx, scrollOffsetPx)
            }
        }
        vm.scrollRequest = null
    }

    Box(Modifier.fillMaxSize()) {
        LazyColumn(
            state = listState,
            modifier = Modifier
                .fillMaxSize()
                .freeVerticalRubberBand(listState, externalTarget = rubberTarget, externalOffset = rubberOffset),
            contentPadding = PaddingValues(top = topPad.dp, bottom = 180.dp),
            verticalArrangement = Arrangement.spacedBy(0.dp),
        ) {
            if (feed == null) {
                item(key = "loading", contentType = "loading") {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(top = 140.dp),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                                CircularProgressIndicator(modifier = Modifier.size(26.dp), color = ACCENT, strokeWidth = 2.5.dp)
                                Text("正在载入首页内容…", fontSize = 14.sp, color = MUTED)
                            }
                        }
                    }
                }
            }
            if (banners.isNotEmpty()) {
                item(key = "banner", contentType = "banner_row") {
                    Box(Modifier.fillMaxWidth().padding(bottom = 24.dp)) {
                        LazyRow(
                            modifier = Modifier.fillMaxWidth().height(238.dp),
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            contentPadding = PaddingValues(horizontal = 20.dp),
                        ) {
                            itemsIndexed(
                                banners,
                                key = { idx, it -> "banner:${it.source}:${it.id}:$idx" },
                                contentType = { _, _ -> "home_banner" },
                            ) { _, item ->
                                HomeBannerCard(
                                    item = item,
                                    playing = vm.playing,
                                    isActive = vm.openedFeedSourceId == item.id || vm.openedPlaylist?.id == "feed-${item.id}",
                                    modifier = Modifier.width((vm.viewportWidth * 0.46f).dp),
                                    onOpen = { vm.openFeedPlaylist(item) },
                                    onPlay = { vm.playFeedFromHome(item) },
                                )
                            }
                        }
                    }
                }
            }
            if (feed != null && hasVisibleChips) {
                item(key = "chipsSlot", contentType = "chips_slot") {
                    Spacer(Modifier.fillMaxWidth().height(40.dp))
                }
            }
            if (feed != null && "forYou" !in hiddenSections && forYouSongs.isNotEmpty()) {
                item(key = "forYou", contentType = "song_card_row") {
                    val forYouNote = if (feed.topArtists.isNotEmpty()) {
                        "基于常听：${feed.topArtists.take(3).joinToString(" · ")}"
                    } else {
                        "根据你的听歌口味推荐"
                    }
                    Column(
                        modifier = Modifier.fillMaxWidth().padding(top = 24.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        SectionTitle(
                            title = "猜你喜欢",
                            note = forYouNote,
                            section = "forYou",
                            onMore = { vm.openFeedSection("forYou") },
                        )
                        FeedSongCardRow(
                            items = forYouSongs,
                            likedKeys = likedKeys,
                            onPlay = { vm.playSong(it, forYouSongs, preserveQueue = true) },
                            onPlayNext = { vm.playNext(it) },
                            onLike = { vm.like(it) },
                            onAddToPlaylist = { vm.addToPlaylist(it) },
                            onDownload = { vm.downloadSong(it) },
                            onDislike = { vm.dislikeSong(it) },
                            onBlockArtist = { vm.requestBlockArtistForSong(it) },
                        )
                    }
                }
            }
            if (feed != null && "newSongs" !in hiddenSections && topNewSongs.isNotEmpty()) {
                item(key = "newSongs", contentType = "new_songs_header") {
                    Column(
                        modifier = Modifier.fillMaxWidth().padding(top = 24.dp, bottom = 8.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        SectionTitle(
                            title = "新歌速递",
                            note = "四平台新声同步汇聚",
                            section = "newSongs",
                            onMore = { vm.openFeedSection("newSongs") },
                        )
                        SongListTools(
                            countText = "${feed.newSongs.size} 首歌曲",
                            modifier = Modifier.padding(horizontal = 20.dp),
                            onPlayAll = {
                                if (sortedNewSongs.isNotEmpty()) vm.playSong(sortedNewSongs.first(), sortedNewSongs)
                            },
                            onBatchCollect = { vm.openBatchCollectPicker(sortedNewSongs, "批量收藏 · 新歌速递") },
                            wide = wide,
                            onSort = { newSongsSort = it },
                            onManual = {
                                orderSongs = sortedNewSongs
                                orderOpen = true
                            },
                        )
                    }
                }
                items(
                    items = topNewSongs,
                    key = { "newSong:${it.key}" },
                    contentType = { "new_song_row" },
                ) { song ->
                    Box(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 1.dp)) {
                        SongRow(
                            song = song,
                            active = vm.playing && vm.selected?.key == song.key,
                            liked = song.key in likedKeys,
                            wide = wide,
                            onClick = { vm.playSong(song, sortedNewSongs, preserveQueue = true) },
                            onLike = { vm.like(song) },
                            onMore = { vm.addToPlaylist(song) },
                            onDownload = { vm.downloadSong(song) },
                            onPlayNext = { vm.playNext(song) },
                            onDislike = { vm.dislikeSong(song) },
                            onBlockArtist = { vm.requestBlockArtistForSong(song) },
                        )
                    }
                }
            }
            if (visibleSections.isNotEmpty()) {
                items(
                    items = visibleSections,
                    key = { it.id },
                    contentType = { "playlist_section" },
                ) { section ->
                    Column(
                        modifier = Modifier.fillMaxWidth().padding(top = 24.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        if (section.kind == "playlist") {
                            SectionTitle(
                                section.title,
                                section = section.id,
                                onMore = { vm.openFeedSection(section.id) },
                            )
                            if (section.items.isNotEmpty()) {
                                FeedPlaylistRow(section.items) { vm.openFeedPlaylist(it) }
                            } else {
                                Text(
                                    section.error ?: "平台暂无内容",
                                    color = MUTED,
                                    fontSize = 13.sp,
                                    modifier = Modifier.padding(horizontal = 20.dp),
                                )
                            }
                        }
                    }
                }
            }
            if (showSimilar && feed != null) {
                item(key = "similar", contentType = "song_card_row") {
                    Column(
                        modifier = Modifier.fillMaxWidth().padding(top = 24.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        SectionTitle(
                            title = "相似推荐",
                            note = vm.selected?.singer?.takeIf { it.isNotEmpty() } ?: "继续发现",
                            section = "similar",
                            onMore = { vm.openFeedSection("similar") },
                        )
                        FeedSongCardRow(
                            items = feed.similar,
                            likedKeys = likedKeys,
                            onPlay = { vm.playSong(it, feed.similar, preserveQueue = true) },
                            onPlayNext = { vm.playNext(it) },
                            onLike = { vm.like(it) },
                            onAddToPlaylist = { vm.addToPlaylist(it) },
                            onDownload = { vm.downloadSong(it) },
                            onDislike = { vm.dislikeSong(it) },
                            onBlockArtist = { vm.requestBlockArtistForSong(it) },
                        )
                    }
                }
            }
        }
        if (orderOpen) {
            SongOrderDialog(
                songs = orderSongs,
                wide = wide,
                statusInset = vm.statusInset,
                bottomInset = vm.bottomInset,
                onCancel = { orderOpen = false },
                onDone = { keys ->
                    newSongsManual = keys
                    newSongsSort = "manual"
                    orderOpen = false
                },
            )
        }
    }
}

private data class QuadrupleHomeScroll(
    val offsetDp: Float,
    val moving: Boolean,
    val atBottom: Boolean,
    val activeAnchor: String,
)

@Composable
private fun SectionTitle(
    title: String,
    note: String = "",
    section: String = "",
    onMore: () -> Unit = {},
) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, fontSize = 21.sp, fontWeight = FontWeight.SemiBold, letterSpacing = (-0.2).sp, color = TEXT)
            if (note.isNotEmpty()) {
                Text(note, fontSize = 11.sp, color = MUTED, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        if (section.isNotEmpty()) {
            MaterialIconButton("ic_more.svg", "$title，更多", diameter = 36.dp, systemSymbol = false, onClick = onMore)
        }
    }
}

/** 华为音乐样式的头图：竖向长卡片并排（大融合榜单），角标只在单一来源时出现。 */
@Composable
private fun HomeBannerCard(
    item: FeedPlaylist,
    playing: Boolean,
    isActive: Boolean,
    modifier: Modifier = Modifier,
    onOpen: () -> Unit,
    onPlay: () -> Unit,
) {
    val bannerShape = RoundedCornerShape(20.dp)
    val borderBrush = if (isActive) {
        Brush.verticalGradient(listOf(ACCENT.copy(alpha = 0.65f), ACCENT.copy(alpha = 0.2f)))
    } else {
        cardBorderBrush()
    }
    Box(modifier.height(238.dp)) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .clip(bannerShape)
                .background(Color(0xFF17191C))
                .border(if (isActive) 1.dp else 0.75.dp, borderBrush, bannerShape)
                .tapNoRipple(onOpen),
        ) {
            if (item.cover.isNotEmpty()) {
                RemoteImage(item.cover, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop, sizePx = 540)
            } else {
                Box(Modifier.fillMaxSize().background(Brush.linearGradient(gradFor(item.name))))
            }
            Box(
                Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            listOf(Color(0x14000000), Color(0x8805070A), Color(0xDD05070A)),
                            startY = 80f,
                        )
                    ),
            )
            Row(
                modifier = Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(14.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        item.name,
                        fontSize = 18.sp,
                        fontWeight = FontWeight.Bold,
                        letterSpacing = (-0.2).sp,
                        color = Color(0xFFF4F4F4),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    Text(
                        bannerNote(item),
                        fontSize = 11.sp,
                        color = Color(0xB3FFFFFF),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                Box(
                    Modifier
                        .size(28.dp)
                        .tapNoRipple(onPlay),
                    contentAlignment = Alignment.Center,
                ) {
                    AssetIcon(if (playing && isActive) "ic_pause.svg" else "ic_play.svg", size = 24.dp, tint = ACCENT)
                }
            }
        }
        val badge = sourceBadgeAsset(item.source)
        if (badge != null) {
            Box(Modifier.align(Alignment.TopEnd).padding(12.dp).size(22.dp).clip(CircleShape)) {
                AssetIcon(badge, size = 22.dp)
            }
        }
    }
}

@Composable
private fun FeedPlaylistRow(items: List<FeedPlaylist>, onOpen: (FeedPlaylist) -> Unit) {
    LazyRow(
        modifier = Modifier.fillMaxWidth().height(216.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        contentPadding = PaddingValues(horizontal = 20.dp),
    ) {
        itemsIndexed(
            items,
            key = { idx, it -> "fpl:${it.source.orEmpty()}:${it.id}:$idx" },
            contentType = { _, _ -> "feed_playlist_card" },
        ) { _, item ->
            Column(
                modifier = Modifier.width(148.dp).height(202.dp).tapNoRipple { onOpen(item) },
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                CoverCard(
                    cover = item.cover,
                    name = item.name,
                    source = item.source,
                    radius = 16,
                    badgeSize = 20,
                    countText = formatPlayCount(item.playCount),
                    fallbackText = 40f,
                    modifier = Modifier.width(148.dp),
                )
                Text(
                    item.name,
                    fontSize = 13.sp,
                    color = TEXT,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.fillMaxWidth().height(36.dp),
                )
            }
        }
    }
}

@Composable
private fun FeedSongCardRow(
    items: List<Song>,
    likedKeys: Set<String>,
    onPlay: (Song) -> Unit,
    onPlayNext: (Song) -> Unit,
    onLike: (Song) -> Unit,
    onAddToPlaylist: (Song) -> Unit,
    onDownload: (Song) -> Unit,
    onDislike: ((Song) -> Unit)? = null,
    onBlockArtist: ((Song) -> Unit)? = null,
) {
    LazyRow(
        modifier = Modifier.fillMaxWidth().height(194.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        contentPadding = PaddingValues(horizontal = 20.dp),
    ) {
        itemsIndexed(
            items,
            key = { idx, it -> "fsong:${it.source}:${it.id}:$idx" },
            contentType = { _, _ -> "feed_song_card" },
        ) { _, song ->
            val liked = song.key in likedKeys
            val cardMenu = rememberGlassMenuTrigger {
                buildList {
                    add(GlassMenuItem("立即播放") { onPlay(song) })
                    add(GlassMenuItem("下一首播放") { onPlayNext(song) })
                    add(GlassMenuItem(if (liked) "取消收藏" else "收藏") { onLike(song) })
                    add(GlassMenuItem("添加到歌单") { onAddToPlaylist(song) })
                    if (song.source != "local") {
                        add(GlassMenuItem("下载歌曲") { onDownload(song) })
                    }
                    if (onDislike != null) {
                        add(GlassMenuItem("不感兴趣") { onDislike(song) })
                    }
                    if (onBlockArtist != null && song.singer.isNotBlank() && song.singer != "未知歌手") {
                        add(GlassMenuItem("屏蔽歌手") { onBlockArtist(song) })
                    }
                }
            }
            Column(
                modifier = Modifier
                    .width(140.dp)
                    .height(190.dp)
                    .then(cardMenu.modifier)
                    .clip(RoundedCornerShape(16.dp))
                    .combinedClickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        onClick = { onPlay(song) },
                        onLongClick = { cardMenu.show() },
                    ),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                CoverCard(
                    cover = song.coverUrl,
                    name = song.name,
                    source = song.source,
                    radius = 16,
                    badgeSize = 20,
                    fallbackText = 36f,
                    modifier = Modifier.width(140.dp),
                )
                Text(
                    song.name,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    color = TEXT,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.fillMaxWidth().height(18.dp),
                )
                Text(
                    song.singer,
                    fontSize = 11.sp,
                    color = MUTED,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.fillMaxWidth().height(15.dp),
                )
            }
        }
    }
}

/** 曲库里的本地歌单卡（横向行用）。 */
@Composable
fun LocalPlaylistCard(playlist: MusicPlaylist, onOpen: () -> Unit) {
    val shape = RoundedCornerShape(14.dp)
    Column(
        modifier = Modifier.width(108.dp).height(132.dp).tapNoRipple(onOpen),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .aspectRatio(1f)
                .clip(shape)
                .background(Brush.linearGradient(gradFor(playlist.name)))
                .border(0.75.dp, cardBorderBrush(), shape),
        ) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                AssetIcon(
                    if (playlist.isFavorite) "ic_heart_fill.svg" else "ic_queue.svg",
                    size = 34.dp,
                    tint = if (playlist.isFavorite) null else Color(0xFFF2F8FF),
                    systemSymbol = false,
                )
            }
            val cover = playlist.customCover.ifEmpty {
                playlist.songs.firstOrNull { it.coverUrl.isNotEmpty() }?.coverUrl.orEmpty()
            }
            if (cover.isNotEmpty()) {
                RemoteImage(cover, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            }
        }
        Text(
            playlist.name,
            fontSize = 12.sp,
            color = TEXT,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth().height(16.dp),
        )
    }
}
