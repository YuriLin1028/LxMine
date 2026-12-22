package com.lxlia.player.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.LocalOverscrollFactory
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LinearProgressIndicator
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
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import com.lxlia.player.lx.CatalogueEntity
import com.lxlia.player.model.FeedPlaylist
import com.lxlia.player.model.MusicPlaylist
import com.lxlia.player.model.Song

// ---- 曲库：时刻/相册式拼贴 + 自由 DIY 排序/变形 + 常规列表模式 ----

data class LibraryShapeSpec(val code: String, val label: String, val cs: Int, val rs: Int) {
    val area: Int get() = cs * rs
}

val ALL_LIBRARY_SHAPES: List<LibraryShapeSpec> = listOf(
    LibraryShapeSpec("1x1", "小方格 (1×1)", 1, 1),
    LibraryShapeSpec("2x1", "宽横条 (2×1)", 2, 1),
    LibraryShapeSpec("1x2", "高竖卡 (1×2)", 1, 2),
    LibraryShapeSpec("1x3", "修长竖卡 (1×3)", 1, 3),
    LibraryShapeSpec("3x1", "超宽横幅 (3×1)", 3, 1),
    LibraryShapeSpec("2x2", "大方格 (2×2)", 2, 2),
    LibraryShapeSpec("4x1", "通栏横幅 (4×1)", 4, 1),
    LibraryShapeSpec("2x3", "高大海报 (2×3)", 2, 3),
    LibraryShapeSpec("3x2", "大横幅 (3×2)", 3, 2),
)

fun libraryShapesForColumns(columns: Int): List<LibraryShapeSpec> {
    val c = columns.coerceAtLeast(2)
    return ALL_LIBRARY_SHAPES.filter { it.cs <= c }
}

private fun libraryShapeLabelOf(code: String): String =
    ALL_LIBRARY_SHAPES.firstOrNull { it.code == code }?.label ?: code

private data class LibraryTile(
    val tileKey: String,
    val kind: String,
    val id: String,
    val name: String,
    val count: String,
    val detail: String,
    val cover: String,
    val iconKind: String,
)

private data class MosaicSlot(val tile: LibraryTile, val x: Float, val y: Float, val w: Float, val h: Float, val shapeCode: String)

private fun libraryTiles(vm: AppViewModel, platformTab: String = vm.libraryPlatformTab): List<LibraryTile> {
    val tab = platformTab.takeIf { it == "lm" || it in ACCOUNT_PLATFORM_ORDER } ?: "lm"
    val out = mutableListOf<LibraryTile>()
    if (tab == "lm") {
        val favorite = vm.playlists.firstOrNull { it.isFavorite }
        val displayFavSongs = vm.displayFavoriteSongs()
        if (favorite != null) {
            out.add(
                LibraryTile(
                    tileKey = "__favorite__",
                    kind = "playlist",
                    id = favorite.id,
                    name = favorite.name,
                    count = "${displayFavSongs.size} 首歌曲",
                    detail = if (vm.isMergedPlatformFavorites()) "已融合各平台收藏" else "你收藏的歌曲",
                    cover = favorite.customCover.ifEmpty { displayFavSongs.firstOrNull { it.coverUrl.isNotEmpty() }?.coverUrl.orEmpty() },
                    iconKind = "heart",
                )
            )
        }
        val displayRecSongs = vm.displayRecentSongs()
        out.add(
            LibraryTile(
                tileKey = "__recent__",
                kind = "recent",
                id = "recent-local",
                name = "最近播放",
                count = "${displayRecSongs.size} 首歌曲",
                detail = if (vm.isMergedPlatformRecent()) "已融合各平台最近播放" else "按最近播放时间排列",
                cover = displayRecSongs.firstOrNull { it.coverUrl.isNotEmpty() }?.coverUrl.orEmpty(),
                iconKind = "clock",
            )
        )
        for (playlist in vm.playlists) {
            if (playlist.isFavorite || playlist.id == favorite?.id) continue
            if (playlistPlatformOf(playlist) != "lm") continue
            out.add(
                LibraryTile(
                    tileKey = "pl:${playlist.id}",
                    kind = "playlist",
                    id = playlist.id,
                    name = playlist.name,
                    count = if (playlist.kind == "lx") "${playlist.songs.size} 首歌曲" else "本地文件歌单",
                    detail = "LxMine 本地歌单",
                    cover = playlist.customCover.ifEmpty { playlist.songs.firstOrNull { it.coverUrl.isNotEmpty() }?.coverUrl.orEmpty() },
                    iconKind = "music",
                )
            )
        }
        out.add(
            LibraryTile(
                tileKey = "__local__",
                kind = "local",
                id = "local-android",
                name = "本地音乐",
                count = "${vm.localTracks.size} 首本地歌曲",
                detail = "智能识别手机里的音频",
                cover = vm.localTracks.firstOrNull { it.coverUrl.isNotEmpty() }?.coverUrl.orEmpty(),
                iconKind = "music",
            )
        )
        return out
    }

    val pName = accountPlatformName(tab)
    val platLists = vm.playlists.filter { !it.isFavorite && playlistPlatformOf(it) == tab }
    val hasFavList = platLists.any { it.id == HUAWEI_FAV_PLAYLIST_ID || it.id == "$tab:fav" }
    val cachedFavs = vm.platformFavoritesOf(tab)
    if (!hasFavList && (cachedFavs.isNotEmpty() || vm.isPlatformLoggedIn(tab))) {
        out.add(
            LibraryTile(
                tileKey = "pf:$tab:fav",
                kind = "platform-favorites",
                id = tab,
                name = accountPlatformFavName(tab),
                count = "${cachedFavs.size} 首歌曲",
                detail = "平台云端喜欢 · 双向同步",
                cover = cachedFavs.firstOrNull { it.coverUrl.isNotEmpty() }?.coverUrl.orEmpty(),
                iconKind = "heart",
            ),
        )
    }
    val hasRecList = platLists.any { it.id == HUAWEI_RECENT_PLAYLIST_ID || it.id == "$tab:recent" }
    val cachedRecs = vm.platformRecentOf(tab)
    if (!hasRecList) {
        out.add(
            LibraryTile(
                tileKey = "pf:$tab:recent",
                kind = "platform-recent",
                id = tab,
                name = "$pName · 最近播放",
                count = "${cachedRecs.size} 首歌曲",
                detail = if (cachedRecs.isNotEmpty()) "按最近播放时间排列" else "暂无最近播放记录",
                cover = cachedRecs.firstOrNull { it.coverUrl.isNotEmpty() }?.coverUrl.orEmpty(),
                iconKind = "clock",
            ),
        )
    }
    for (playlist in platLists) {
        val isFavPl = playlist.id == HUAWEI_FAV_PLAYLIST_ID || playlist.id == "$tab:fav"
        val isRecPl = playlist.id == HUAWEI_RECENT_PLAYLIST_ID || playlist.id == "$tab:recent"
        val isSaved = playlist.id.startsWith("huawei-saved-") || playlist.id.startsWith("$tab:saved:")
        out.add(
            LibraryTile(
                tileKey = "pl:${playlist.id}",
                kind = "playlist",
                id = playlist.id,
                name = playlist.name,
                count = "${playlist.songs.size} 首歌曲",
                detail = when {
                    isFavPl -> "平台喜欢 · 双向同步"
                    isRecPl -> "平台最近播放"
                    isSaved -> "${pName}收藏歌单"
                    else -> "${pName}自建歌单 · 双向同步"
                },
                cover = playlist.customCover.ifEmpty { playlist.songs.firstOrNull { it.coverUrl.isNotEmpty() }?.coverUrl.orEmpty() },
                iconKind = when {
                    isFavPl -> "heart"
                    isRecPl -> "clock"
                    else -> "music"
                },
            ),
        )
    }
    return out
}

private fun orderedLibraryTiles(tiles: List<LibraryTile>, manualOrder: List<String>, seed: Int): List<LibraryTile> {
    if (manualOrder.isEmpty()) return shuffledTiles(tiles, seed)
    val byKey = tiles.associateBy { it.tileKey }
    val out = mutableListOf<LibraryTile>()
    val seen = mutableSetOf<String>()
    for (key in manualOrder) {
        val hit = byKey[key]
        if (hit != null && seen.add(key)) out.add(hit)
    }
    for (tile in tiles) {
        if (seen.add(tile.tileKey)) out.add(tile)
    }
    return out
}

private fun effectiveTileSpan(tileKey: String, index: Int, columns: Int, total: Int, seed: Int, customShapes: Map<String, String>): IntArray {
    val customCode = customShapes[tileKey]
    if (!customCode.isNullOrEmpty()) {
        val hit = ALL_LIBRARY_SHAPES.firstOrNull { it.code == customCode }
        if (hit != null) return intArrayOf(minOf(hit.cs, columns), hit.rs)
    }
    return spanFor(index, columns, total, seed)
}

/** 曲库 Bento 多形态模板池：每次点击刷新除卡片顺序外，连方块大小与纵横形状一并随机变化（#14）。 */
private fun spanFor(index: Int, columns: Int, total: Int, seed: Int): IntArray {
    val variant = ((seed ushr 3) and 0x7FFFFFFF) % 5
    val fourVariants = arrayOf(
        arrayOf(intArrayOf(2, 2), intArrayOf(2, 1), intArrayOf(1, 1), intArrayOf(1, 1)),
        arrayOf(intArrayOf(1, 2), intArrayOf(1, 1), intArrayOf(1, 1), intArrayOf(2, 1)),
        arrayOf(intArrayOf(2, 1), intArrayOf(1, 2), intArrayOf(1, 2), intArrayOf(2, 1)),
        arrayOf(intArrayOf(1, 1), intArrayOf(1, 2), intArrayOf(1, 1), intArrayOf(2, 2)),
        arrayOf(intArrayOf(2, 1), intArrayOf(2, 2), intArrayOf(1, 1), intArrayOf(1, 1)),
    )
    val fiveVariants = arrayOf(
        arrayOf(intArrayOf(2, 2), intArrayOf(2, 2), intArrayOf(2, 1), intArrayOf(1, 1), intArrayOf(1, 1)),
        arrayOf(intArrayOf(1, 2), intArrayOf(1, 1), intArrayOf(1, 1), intArrayOf(2, 2), intArrayOf(2, 1)),
        arrayOf(intArrayOf(2, 1), intArrayOf(1, 2), intArrayOf(1, 1), intArrayOf(1, 1), intArrayOf(2, 2)),
        arrayOf(intArrayOf(1, 1), intArrayOf(1, 1), intArrayOf(2, 2), intArrayOf(1, 2), intArrayOf(1, 2)),
        arrayOf(intArrayOf(2, 2), intArrayOf(1, 2), intArrayOf(1, 1), intArrayOf(1, 1), intArrayOf(2, 1)),
    )
    val generalVariants = arrayOf(
        arrayOf(
            intArrayOf(2, 2), intArrayOf(1, 1), intArrayOf(1, 2), intArrayOf(2, 1), intArrayOf(1, 1), intArrayOf(2, 1),
            intArrayOf(1, 2), intArrayOf(1, 1), intArrayOf(2, 2), intArrayOf(1, 2), intArrayOf(2, 1), intArrayOf(1, 1),
        ),
        arrayOf(
            intArrayOf(1, 2), intArrayOf(1, 1), intArrayOf(1, 1), intArrayOf(2, 2), intArrayOf(2, 1), intArrayOf(1, 2),
            intArrayOf(1, 1), intArrayOf(1, 1), intArrayOf(2, 1), intArrayOf(2, 2), intArrayOf(1, 1), intArrayOf(1, 2),
        ),
        arrayOf(
            intArrayOf(2, 1), intArrayOf(2, 2), intArrayOf(1, 1), intArrayOf(1, 2), intArrayOf(1, 1), intArrayOf(1, 1),
            intArrayOf(2, 2), intArrayOf(2, 1), intArrayOf(1, 2), intArrayOf(1, 1), intArrayOf(2, 1), intArrayOf(1, 1),
        ),
        arrayOf(
            intArrayOf(1, 1), intArrayOf(1, 2), intArrayOf(2, 1), intArrayOf(1, 1), intArrayOf(2, 2), intArrayOf(1, 1),
            intArrayOf(2, 1), intArrayOf(1, 2), intArrayOf(1, 1), intArrayOf(2, 1), intArrayOf(1, 2), intArrayOf(2, 2),
        ),
        arrayOf(
            intArrayOf(2, 2), intArrayOf(2, 1), intArrayOf(1, 2), intArrayOf(1, 2), intArrayOf(1, 1), intArrayOf(1, 1),
            intArrayOf(2, 1), intArrayOf(1, 1), intArrayOf(1, 2), intArrayOf(2, 2), intArrayOf(1, 1), intArrayOf(2, 1),
        ),
    )
    val patterns = generalVariants[variant]
    val pattern = when (total) {
        4 -> fourVariants[variant].getOrElse(index) { patterns[index % patterns.size] }
        5 -> fiveVariants[variant].getOrElse(index) { patterns[index % patterns.size] }
        else -> {
            val offset = ((seed ushr 7) and 0x7FFFFFFF) % patterns.size
            patterns[(index + offset) % patterns.size]
        }
    }
    return intArrayOf(minOf(pattern[0], columns), pattern[1])
}

/** 用持久化种子洗牌一次：哪张卡进大/小格固定，之后每次启动复用同一排列。 */
private fun shuffledTiles(tiles: List<LibraryTile>, seed: Int): List<LibraryTile> {
    val out = tiles.toMutableList()
    var state = if (seed != 0) seed.toLong() else 0x9E3779B9L
    fun rand(): Double {
        state = (state xor (state shl 13)) and 0xFFFFFFFFL
        state = (state xor (state ushr 17)) and 0xFFFFFFFFL
        state = (state xor (state shl 5)) and 0xFFFFFFFFL
        return state.toDouble() / 4294967296.0
    }
    for (index in out.size - 1 downTo 1) {
        val target = (rand() * (index + 1)).toInt().coerceIn(0, index)
        val temp = out[index]
        out[index] = out[target]
        out[target] = temp
    }
    return out
}

@Composable
fun LibraryTab(vm: AppViewModel) {
    val states = rememberSaveableStateHolder()
    val opened = vm.openedPlaylist
    val page = if (vm.downloadsOpen) "downloads" else opened?.id ?: "library"
    AnimatedContent(
        targetState = page,
        transitionSpec = {
            val enteringDetail = targetState != "library" && initialState == "library"
            val returningRoot = targetState == "library" && initialState != "library"
            val slideSpec = spring<androidx.compose.ui.unit.IntOffset>(dampingRatio = 0.84f, stiffness = 420f)
            when {
                enteringDetail -> (slideInHorizontally(slideSpec) { it / 6 } + fadeIn(tween(220)))
                    .togetherWith(slideOutHorizontally(slideSpec) { -it / 10 } + fadeOut(tween(180)))
                returningRoot -> (slideInHorizontally(slideSpec) { -it / 10 } + fadeIn(tween(220)))
                    .togetherWith(slideOutHorizontally(slideSpec) { it / 6 } + fadeOut(tween(180)))
                else -> fadeIn(tween(200)).togetherWith(fadeOut(tween(160)))
            }
        },
        label = "library-route",
    ) { route ->
        states.SaveableStateProvider(route) {
            val sidePad = if (vm.wide) 32.dp else 20.dp
            when {
                route == "downloads" -> Box(Modifier.fillMaxSize().padding(horizontal = sidePad)) { DownloadsPage(vm) }
                opened != null && route == opened.id && opened.kind == "local" -> Box(Modifier.fillMaxSize().padding(horizontal = sidePad)) { LocalMusicPage(vm) }
                opened != null && route == opened.id -> Box(Modifier.fillMaxSize().padding(horizontal = sidePad)) { PlaylistDetailPage(vm, opened) }
                else -> LibraryMosaicPage(vm, sidePad)
            }
        }
    }
}

@Composable
private fun LibraryMosaicPage(vm: AppViewModel, horizontalPadding: Dp = if (vm.wide) 32.dp else 20.dp) {
    val scroll = rememberScrollState()
    val density = LocalDensity.current.density.coerceAtLeast(1f)
    LaunchedEffect(scroll, density) {
        snapshotFlow { scroll.value to scroll.isScrollInProgress }.collect { (offset, moving) ->
            if (vm.tab == "资料库" && !vm.showPlayer && vm.openedPlaylist == null && !vm.downloadsOpen) {
                vm.homeScroll(offset / density, canTrackDock = moving)
            }
        }
    }
    val activeTab = vm.libraryPlatformTab.takeIf { it == "lm" || it in ACCOUNT_PLATFORM_ORDER } ?: "lm"
    val tiles = remember(
        activeTab,
        vm.playlists,
        vm.recentSongs,
        vm.localTracks,
        vm.libraryMosaicSeed,
        vm.huaweiStatus,
        vm.huaweiFavoriteTracks,
        vm.huaweiRecentTracks,
        vm.accountsStatus,
        vm.accountFavoriteTracks,
        vm.accountRecentTracks,
    ) { libraryTiles(vm, activeTab) }
    val ordered = remember(activeTab, tiles, vm.libraryOrder, vm.libraryMosaicSeed) {
        if (activeTab == "lm") orderedLibraryTiles(tiles, vm.libraryOrder, vm.libraryMosaicSeed) else tiles
    }
    val orderedKeys = remember(ordered) { ordered.map { it.tileKey } }
    // 容器宽度已经扣掉页面边距：拼贴直接铺满内容区，只固定卡片间距。
    val contentWidth = maxOf(240f, vm.viewportWidth.toFloat() - if (vm.wide) 64f else 40f)
    val columns = if (contentWidth >= 620f) 4 else 2
    val gap = 12f
    val cell = (contentWidth - (columns - 1) * gap) / columns
    val rowHeight = cell * 0.78f
    val slots = remember(ordered, columns, cell, vm.libraryMosaicSeed, vm.libraryShapes) {
        buildMosaic(ordered, columns, cell, rowHeight, gap, vm.libraryMosaicSeed, vm.libraryShapes)
    }
    val mosaicHeight = (slots.maxOfOrNull { it.y + it.h } ?: 0f)
    Column(
        modifier = Modifier
            .fillMaxSize()
            .freeVerticalRubberBand(scroll)
            .verticalScroll(scroll)
            .padding(top = (vm.headerHeight() + 56).dp, bottom = 180.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = horizontalPadding),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
        if (activeTab != "lm") {
            LibraryPlatformBanner(vm = vm, platform = activeTab)
        }
        val libQuery = vm.libraryQuery.trim().lowercase()
        val displayTiles = remember(ordered, libQuery) {
            if (libQuery.isEmpty()) ordered
            else ordered.filter { "${it.name} ${it.detail}".lowercase().contains(libQuery) }
        }
        val matchedSongs = remember(libQuery, activeTab, vm.playlists, vm.recentSongs, vm.localTracks, vm.huaweiFavoriteTracks, vm.huaweiRecentTracks, vm.accountFavoriteTracks, vm.accountRecentTracks) {
            if (libQuery.isEmpty()) emptyList()
            else {
                val seen = LinkedHashSet<String>()
                val pool = ArrayList<Song>()
                fun push(list: List<Song>) {
                    for (s in list) {
                        if (seen.add(s.key)) pool.add(s)
                    }
                }
                if (activeTab == "lm") {
                    push(vm.displayFavoriteSongs())
                    push(vm.displayRecentSongs())
                    push(vm.localTracks)
                    vm.playlists.filter { !it.isFavorite && playlistPlatformOf(it) == "lm" }.forEach { push(it.songs) }
                } else {
                    push(vm.platformFavoritesOf(activeTab))
                    push(vm.platformRecentOf(activeTab))
                    vm.playlists.filter { !it.isFavorite && playlistPlatformOf(it) == activeTab }.forEach { push(it.songs) }
                }
                pool.filter {
                    "${it.name} ${it.singer} ${it.albumName}".lowercase().contains(libQuery)
                }.take(50)
            }
        }
        if (libQuery.isNotEmpty()) {
            if (displayTiles.isNotEmpty()) {
                Text("匹配歌单（${displayTiles.size}）", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = MUTED, modifier = Modifier.padding(start = 4.dp, top = 4.dp))
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    displayTiles.forEach { tile ->
                        LibraryListRowView(
                            tile = tile,
                            onOpen = { openLibraryTile(vm, tile) },
                            onPinTop = { vm.pinLibraryTileTop(tile.tileKey, orderedKeys) },
                            onOpenDiy = { vm.libraryDiyOpen = true },
                            onSwitchMode = { vm.setLibraryViewMode("mosaic") },
                        )
                    }
                }
            }
            if (matchedSongs.isNotEmpty()) {
                val likedKeys = vm.likedKeys
                Text("匹配歌曲（${matchedSongs.size}）", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = MUTED, modifier = Modifier.padding(start = 4.dp, top = 8.dp))
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    matchedSongs.forEach { song ->
                        SongRow(
                            song = song,
                            active = vm.selected?.key == song.key,
                            liked = song.key in likedKeys,
                            wide = vm.wide,
                            onClick = { vm.playSong(song, matchedSongs, preserveQueue = true) },
                            onLike = { vm.like(song) },
                            onMore = { vm.addToPlaylist(song) },
                            onDownload = { vm.downloadSong(song) },
                            onPlayNext = { vm.playNext(song) },
                        )
                    }
                }
            }
            if (displayTiles.isEmpty() && matchedSongs.isEmpty()) {
                Text(
                    "当前曲库中没有匹配「${vm.libraryQuery.trim()}」的歌单或歌曲",
                    fontSize = 13.sp,
                    color = MUTED,
                    modifier = Modifier.padding(top = 18.dp),
                )
            }
        } else if (ordered.isEmpty()) {
            val pName = accountPlatformName(activeTab)
            Text(
                if (vm.isPlatformLoggedIn(activeTab)) "暂无已同步的${pName}歌单，点击上方「立即同步」或「新建歌单」。" else "登录${pName}账号后即可在此查看和双向管理该平台歌单。",
                fontSize = 13.sp,
                color = MUTED,
                modifier = Modifier.padding(top = 12.dp),
            )
        } else if (vm.libraryViewMode == "list") {
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                ordered.forEach { tile ->
                    LibraryListRowView(
                        tile = tile,
                        onOpen = { openLibraryTile(vm, tile) },
                        onPinTop = { vm.pinLibraryTileTop(tile.tileKey, orderedKeys) },
                        onOpenDiy = { vm.libraryDiyOpen = true },
                        onSwitchMode = { vm.setLibraryViewMode("mosaic") },
                    )
                }
            }
        } else {
            Box(Modifier.fillMaxWidth().height(mosaicHeight.dp)) {
                slots.forEach { slot ->
                    LibraryTileView(
                        slot = slot,
                        onOpen = { openLibraryTile(vm, slot.tile) },
                        onPinTop = { vm.pinLibraryTileTop(slot.tile.tileKey, orderedKeys) },
                        onEnlarge = {
                            val label = vm.adjustLibraryTileShape(slot.tile.tileKey, "enlarge", slot.shapeCode, columns)
                            vm.notify("已调整为 $label", 1400)
                        },
                        onShrink = {
                            val label = vm.adjustLibraryTileShape(slot.tile.tileKey, "shrink", slot.shapeCode, columns)
                            vm.notify("已调整为 $label", 1400)
                        },
                        onMorph = {
                            val label = vm.adjustLibraryTileShape(slot.tile.tileKey, "morph", slot.shapeCode, columns)
                            vm.notify("已切换为 $label", 1400)
                        },
                        onOpenDiy = { vm.libraryDiyOpen = true },
                        onSwitchMode = { vm.setLibraryViewMode("list") },
                    )
                }
            }
        }
        }
    }
}

internal val LIBRARY_CHIPS_VERTICAL_PAD: Dp = 12.dp

@Composable
internal fun LibraryPlatformChips(
    active: String,
    horizontalPadding: Dp = 20.dp,
    initialWidthDp: Float = 0f,
    onSelect: (String) -> Unit,
) {
    val tabs = listOf(
        Triple("lm", "LxMine", "ic_src_lm.png"),
        Triple("hw", "华为音乐", "ic_src_hw.png"),
        Triple("tx", "QQ 音乐", "ic_src_tx.png"),
        Triple("wy", "网易云音乐", "ic_src_wy.png"),
        Triple("kg", "酷狗音乐", "ic_src_kg.png"),
        Triple("kw", "酷我音乐", "ic_src_kw.png"),
    )
    val density = LocalDensity.current.density.coerceAtLeast(1f)
    var barWidthDp by remember(initialWidthDp) { mutableFloatStateOf(initialWidthDp.coerceAtLeast(0f)) }
    val gapDp = 10f
    val innerWidthDp = (barWidthDp - horizontalPadding.value * 2f).coerceAtLeast(0f)
    val minTotalDp = tabs.sumOf { (_, label, _) -> maxOf(92.0, label.length * 14.0 + 50.0) }.toFloat() +
        (tabs.size - 1).coerceAtLeast(0) * gapDp
    val fitsFullWidth = barWidthDp > 0f && innerWidthDp >= minTotalDp

    @Composable
    fun ChipPill(id: String, label: String, icon: String, modifier: Modifier) {
        val selected = active == id
        val isSvg = icon.endsWith(".svg")
        val inner: @Composable () -> Unit = {
            Box(
                Modifier.height(40.dp).padding(horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    AssetIcon(
                        icon,
                        size = 16.dp,
                        tint = if (isSvg) (if (selected) ON_ACCENT else LocalGlassInk.current) else null,
                        systemSymbol = false,
                    )
                    Text(
                        label,
                        fontSize = 14.sp,
                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                        color = if (selected) ON_ACCENT else LocalGlassInk.current,
                        maxLines = 1,
                    )
                }
            }
        }
        if (selected) {
            Box(
                modifier = modifier
                    .height(40.dp)
                    .pressDeform()
                    .background(ACCENT, CircleShape)
                    .tapNoRipple { onSelect(id) },
                contentAlignment = Alignment.Center,
            ) { inner() }
        } else {
            GlassSurface(
                modifier = modifier.height(40.dp).tapNoRipple { onSelect(id) },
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
                    .padding(horizontal = horizontalPadding, vertical = LIBRARY_CHIPS_VERTICAL_PAD),
                horizontalArrangement = Arrangement.spacedBy(gapDp.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                for ((id, label, icon) in tabs) {
                    ChipPill(id, label, icon, Modifier.weight(1f))
                }
            }
        } else {
            CompositionLocalProvider(LocalOverscrollFactory provides null) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = horizontalPadding, vertical = LIBRARY_CHIPS_VERTICAL_PAD),
                    horizontalArrangement = Arrangement.spacedBy(gapDp.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    for ((id, label, icon) in tabs) {
                        ChipPill(id, label, icon, Modifier.widthIn(min = 92.dp))
                    }
                }
            }
        }
    }
}

@Composable
private fun LibraryPlatformBanner(vm: AppViewModel, platform: String) {
    val pName = accountPlatformName(platform)
    val loggedIn = vm.isPlatformLoggedIn(platform)
    val statusText = if (loggedIn) {
        if (platform == "hw") {
            val m = vm.huaweiStatus.membership
            "${m?.summaryText ?: "已登录华为账号"} · 收藏与自建歌单双向同步"
        } else {
            val rec = vm.accountsStatus.accounts[platform]
            "${rec?.nickname?.ifBlank { "已登录" } ?: "已登录"} · ${rec?.vipLabel ?: "普通账号"} · 双向同步"
        }
    } else {
        "登录后自动同步${pName}会员、收藏与歌单"
    }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(18.dp))
            .background(CARD_SURFACE)
            .border(1.dp, BORDER_SUBTLE, RoundedCornerShape(18.dp))
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            AssetIcon(accountPlatformIcon(platform), size = 32.dp, tint = null, systemSymbol = false)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(if (loggedIn) pName else "${pName}未登录", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = TEXT, maxLines = 1)
                Text(statusText, fontSize = 12.sp, color = MUTED, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (loggedIn) {
                Box(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(ACCENT)
                        .clickable {
                            if (platform == "hw") vm.syncHuaweiLibrary(silent = false) else vm.syncPlatformAccount(platform)
                        }
                        .padding(horizontal = 14.dp, vertical = 7.dp),
                ) { Text("立即同步", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = ON_ACCENT) }
                Box(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(CHIP_BG)
                        .clickable {
                            vm.createPlaylistTargetPlatform = platform
                            vm.openSheet("新建歌单")
                        }
                        .padding(horizontal = 14.dp, vertical = 7.dp),
                ) { Text("新建歌单", fontSize = 12.sp, color = TEXT) }
                Box(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(CHIP_BG)
                        .clickable {
                            vm.selectedAccountTab = platform
                            vm.tab = "设置"
                            vm.settingsPanel = "accounts"
                        }
                        .padding(horizontal = 14.dp, vertical = 7.dp),
                ) { Text("账号管理", fontSize = 12.sp, color = TEXT) }
            } else {
                Box(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(ACCENT)
                        .clickable { vm.openAccountWebLogin(platform) }
                        .padding(horizontal = 14.dp, vertical = 7.dp),
                ) { Text("网页登录", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = ON_ACCENT) }
                Box(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(CHIP_BG)
                        .clickable {
                            vm.selectedAccountTab = platform
                            vm.tab = "设置"
                            vm.settingsPanel = "accounts"
                        }
                        .padding(horizontal = 14.dp, vertical = 7.dp),
                ) { Text("前往设置", fontSize = 12.sp, color = TEXT) }
            }
        }
    }
}

private fun buildMosaic(
    tiles: List<LibraryTile>,
    columns: Int,
    cell: Float,
    rowHeight: Float,
    gap: Float,
    seed: Int,
    customShapes: Map<String, String>,
): List<MosaicSlot> {
    val occupied = mutableListOf<BooleanArray>()
    fun row(index: Int): BooleanArray {
        while (occupied.size <= index) occupied.add(BooleanArray(columns))
        return occupied[index]
    }
    val slots = mutableListOf<MosaicSlot>()
    var maxRow = 0
    tiles.forEachIndexed { index, tile ->
        val span = effectiveTileSpan(tile.tileKey, index, columns, tiles.size, seed, customShapes)
        val cs = span[0]
        val rs = span[1]
        val shapeCode = "${cs}x${rs}"
        var placed = false
        var r = 0
        while (!placed && r < 200) {
            var c = 0
            while (!placed && c <= columns - cs) {
                var free = true
                for (rr in r until r + rs) {
                    if (!free) break
                    val current = row(rr)
                    for (cc in c until c + cs) if (current[cc]) {
                        free = false
                        break
                    }
                }
                if (free) {
                    for (rr in r until r + rs) {
                        val current = row(rr)
                        for (cc in c until c + cs) current[cc] = true
                    }
                    val w = cs * cell + (cs - 1) * gap
                    val h = rs * rowHeight + (rs - 1) * gap
                    slots.add(MosaicSlot(tile, c * cell + c * gap, r * rowHeight + r * gap, w, h, shapeCode))
                    if (r + rs > maxRow) maxRow = r + rs
                    placed = true
                }
                c++
            }
            r++
        }
    }
    return slots
}

@Composable
private fun LibraryListRowView(
    tile: LibraryTile,
    onOpen: () -> Unit,
    onPinTop: () -> Unit,
    onOpenDiy: () -> Unit,
    onSwitchMode: () -> Unit,
) {
    val rowShape = RoundedCornerShape(16.dp)
    val menu = rememberGlassMenuTrigger(widthDp = 188f) {
        listOf(
            GlassMenuItem("置顶到首位") { onPinTop() },
            GlassMenuItem("DIY 排序与变形…") { onOpenDiy() },
            GlassMenuItem("切换为拼贴模式") { onSwitchMode() },
        )
    }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .then(menu.modifier)
            .clip(rowShape)
            .background(CARD_SURFACE)
            .border(0.75.dp, BORDER_SUBTLE, rowShape)
            .combinedClickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onOpen,
                onLongClick = { menu.show() },
            )
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            modifier = Modifier
                .size(54.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(
                    Brush.linearGradient(
                        if (tile.iconKind == "heart") listOf(Color(0xFF5E1D28), Color(0xFFB8334A))
                        else gradFor(tile.name),
                    ),
                ),
            contentAlignment = Alignment.Center,
        ) {
            if (tile.cover.isNotEmpty()) {
                RemoteImage(tile.cover, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            } else {
                AssetIcon(
                    when (tile.iconKind) {
                        "heart" -> "ic_heart_fill.svg"
                        "clock" -> "symbol_clock.svg"
                        else -> "ic_music.svg"
                    },
                    size = 24.dp,
                    tint = if (tile.iconKind == "heart") null else Color.White,
                    systemSymbol = false,
                )
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(tile.name, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = TEXT, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("${tile.count} · ${tile.detail}", fontSize = 12.sp, color = MUTED, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Text("›", fontSize = 18.sp, color = MUTED)
    }
}

@Composable
private fun LibraryTileView(
    slot: MosaicSlot,
    onOpen: () -> Unit,
    onPinTop: () -> Unit,
    onEnlarge: () -> Unit,
    onShrink: () -> Unit,
    onMorph: () -> Unit,
    onOpenDiy: () -> Unit,
    onSwitchMode: () -> Unit,
) {
    val tileShape = RoundedCornerShape(18.dp)
    val borderBrush = if (AppAppearance.light) {
        Brush.verticalGradient(listOf(Color(0x22000000), Color(0x08000000)))
    } else {
        Brush.verticalGradient(listOf(Color(0x2EFFFFFF), Color(0x0AFFFFFF)))
    }
    val tileMenu = rememberGlassMenuTrigger(widthDp = 196f) {
        listOf(
            GlassMenuItem("置顶到首位") { onPinTop() },
            GlassMenuItem("增大卡片") { onEnlarge() },
            GlassMenuItem("缩小卡片") { onShrink() },
            GlassMenuItem("切换形态（变形）") { onMorph() },
            GlassMenuItem("DIY 排序与变形…") { onOpenDiy() },
            GlassMenuItem("切换为常规列表模式") { onSwitchMode() },
        )
    }
    Box(
        modifier = Modifier
            .offset(x = slot.x.dp, y = slot.y.dp)
            .width(slot.w.dp)
            .height(slot.h.dp)
            .then(tileMenu.modifier)
            .clip(tileShape)
            .border(0.75.dp, borderBrush, tileShape)
            .combinedClickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onOpen,
                onLongClick = { tileMenu.show() },
            ),
    ) {
        if (slot.tile.cover.isNotEmpty()) {
            RemoteImage(slot.tile.cover, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        } else {
            val colors = if (slot.tile.iconKind == "heart") {
                listOf(Color(0xFF5E1D28), Color(0xFFB8334A))
            } else {
                gradFor(slot.tile.name)
            }
            Box(
                Modifier.fillMaxSize().background(Brush.linearGradient(colors)),
                contentAlignment = Alignment.Center,
            ) {
                AssetIcon(
                    when (slot.tile.iconKind) {
                        "heart" -> "ic_heart_fill.svg"
                        "clock" -> "symbol_clock.svg"
                        else -> "ic_music.svg"
                    },
                    size = 50.dp,
                    tint = when (slot.tile.iconKind) {
                        "heart" -> null
                        "clock" -> Color(0xFFF2F8FF)
                        else -> ACCENT
                    },
                    systemSymbol = false,
                )
            }
        }
        Box(
            Modifier
                .fillMaxSize()
                .background(Brush.verticalGradient(listOf(Color(0x0005070A), Color(0xD605070A)), startY = 54f)),
        )
        Column(Modifier.fillMaxSize().padding(12.dp)) {
            Row(Modifier.fillMaxWidth()) {
                Spacer(Modifier.weight(1f))
                Text(
                    slot.tile.count,
                    fontSize = 10.sp,
                    color = Color(0xEEFFFFFF),
                    maxLines = 1,
                    modifier = Modifier
                        .clip(RoundedCornerShape(9.dp))
                        .background(Color(0x6B000000))
                        .border(0.5.dp, Color(0x24FFFFFF), RoundedCornerShape(9.dp))
                        .padding(horizontal = 8.dp, vertical = 3.dp),
                )
            }
            Spacer(Modifier.weight(1f))
            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(
                    slot.tile.name,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    letterSpacing = (-0.15).sp,
                    color = Color(0xFFF6F6F8),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(slot.tile.detail, fontSize = 11.sp, color = Color(0xC9FFFFFF), maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

private val GRADS_LOCAL = listOf(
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
    return GRADS_LOCAL[hash % GRADS_LOCAL.size]
}

private fun openLibraryTile(vm: AppViewModel, tile: LibraryTile) {
    when (tile.kind) {
        "local" -> vm.openLocalPlaylist()
        "recent" -> vm.openLibraryPlaylist(
            MusicPlaylist(
                id = "recent-local",
                name = "最近播放",
                kind = "recent",
                songs = vm.displayRecentSongs(),
                createdAt = 0,
                updatedAt = 0,
            ),
            "资料库",
            "",
        )
        "platform-favorites" -> {
            val p = tile.id
            val songs = vm.platformFavoritesOf(p)
            vm.openLibraryPlaylist(
                MusicPlaylist(
                    id = if (p == "hw") HUAWEI_FAV_PLAYLIST_ID else "$p:fav",
                    name = accountPlatformFavName(p),
                    kind = "lx",
                    songs = songs,
                    songIds = songs.map { it.key },
                    createdAt = 0,
                    updatedAt = 0,
                ),
                "资料库",
                "",
            )
        }
        "platform-recent" -> {
            val p = tile.id
            val songs = vm.platformRecentOf(p)
            vm.openLibraryPlaylist(
                MusicPlaylist(
                    id = if (p == "hw") HUAWEI_RECENT_PLAYLIST_ID else "$p:recent",
                    name = "${accountPlatformName(p)} · 最近播放",
                    kind = "recent",
                    songs = songs,
                    songIds = songs.map { it.key },
                    createdAt = 0,
                    updatedAt = 0,
                ),
                "资料库",
                "",
            )
        }
        else -> vm.playlists.firstOrNull { it.id == tile.id }?.let { pl ->
            vm.openPlaylist(if (pl.isFavorite) pl.copy(songs = vm.displayFavoriteSongs()) else pl)
        }
    }
}

/** 曲库布局 DIY 固定独立页：原生拖拽自动滚动排序 + 增大/缩小/变形 + 列表/拼贴模式切换。 */
@Composable
fun LibraryDiyDialog(
    vm: AppViewModel,
    wide: Boolean,
    statusInset: Float,
    bottomInset: Float,
    onDismiss: () -> Unit,
) {
    val contentWidth = maxOf(240f, vm.viewportWidth.toFloat() - if (wide) 64f else 40f)
    val columns = if (contentWidth >= 620f) 4 else 2
    val initialTiles = remember(vm.playlists, vm.recentSongs, vm.localTracks, vm.libraryMosaicSeed, vm.libraryOrder) {
        orderedLibraryTiles(libraryTiles(vm), vm.libraryOrder, vm.libraryMosaicSeed)
    }
    var list by remember(initialTiles) { mutableStateOf(initialTiles) }
    val lazyState = rememberLazyListState()
    val density = LocalDensity.current
    val topPadPx = with(density) { 114.dp.toPx() }
    val reorderState = rememberReorderableLazyListState(
        listState = lazyState,
        itemCount = list.size,
        topBlurPadding = 114.dp,
        onMove = { from, to ->
            val mutable = list.toMutableList()
            val moved = mutable.removeAt(from)
            mutable.add(to, moved)
            list = mutable
            vm.updateLibraryOrder(mutable.map { it.tileKey })
        },
    )

    GlassSheet(
        onDismiss = onDismiss,
        wide = wide,
        large = true,
    ) {
        Box(Modifier.fillMaxSize()) {
            LazyColumn(
                state = lazyState,
                modifier = Modifier
                    .fillMaxSize()
                    .reorderableLazyList(reorderState, topPadPx)
                    .topProgressiveFade(112f),
                contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 114.dp, bottom = 28.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                itemsIndexed(list, key = { _, item -> item.tileKey }) { idx, tile ->
                    val span = effectiveTileSpan(tile.tileKey, idx, columns, list.size, vm.libraryMosaicSeed, vm.libraryShapes)
                    val code = "${span[0]}x${span[1]}"
                    val isDragging = reorderState.draggingKey == tile.tileKey
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .zIndex(if (isDragging) 10f else 0f)
                            .graphicsLayer {
                                if (isDragging) {
                                    translationY = reorderState.dragDeltaY
                                    scaleX = 1.02f
                                    scaleY = 1.02f
                                    alpha = 0.94f
                                }
                            }
                            .clip(RoundedCornerShape(14.dp))
                            .background(if (isDragging) ACCENT.copy(alpha = 0.16f) else CARD_SURFACE)
                            .border(0.75.dp, if (isDragging) ACCENT.copy(alpha = 0.5f) else BORDER_SUBTLE, RoundedCornerShape(14.dp))
                            .padding(horizontal = 10.dp, vertical = 9.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Box(
                            modifier = Modifier.size(30.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text("≡", fontSize = 18.sp, color = if (isDragging) ACCENT else MUTED)
                        }
                        Box(
                            modifier = Modifier
                                .size(38.dp)
                                .clip(RoundedCornerShape(9.dp))
                                .background(
                                    Brush.linearGradient(
                                        if (tile.iconKind == "heart") listOf(Color(0xFF5E1D28), Color(0xFFB8334A))
                                        else gradFor(tile.name),
                                    ),
                                ),
                            contentAlignment = Alignment.Center,
                        ) {
                            if (tile.cover.isNotEmpty()) {
                                RemoteImage(tile.cover, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                            } else {
                                AssetIcon(
                                    when (tile.iconKind) {
                                        "heart" -> "ic_heart_fill.svg"
                                        "clock" -> "symbol_clock.svg"
                                        else -> "ic_music.svg"
                                    },
                                    size = 18.dp,
                                    tint = if (tile.iconKind == "heart") null else Color.White,
                                    systemSymbol = false,
                                )
                            }
                        }
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(tile.name, fontSize = 14.sp, fontWeight = FontWeight.Medium, color = TEXT, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(
                                if (vm.libraryViewMode == "mosaic") "${tile.count} · ${libraryShapeLabelOf(code)}" else tile.count,
                                fontSize = 11.sp,
                                color = MUTED,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        if (idx > 0) {
                            Box(
                                Modifier
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(CHIP_BG)
                                    .clickable {
                                        val next = list.toMutableList()
                                        val moved = next.removeAt(idx)
                                        next.add(0, moved)
                                        list = next
                                        vm.updateLibraryOrder(next.map { it.tileKey })
                                    }
                                    .padding(horizontal = 8.dp, vertical = 5.dp),
                            ) {
                                Text("置顶", fontSize = 11.sp, color = TEXT)
                            }
                        }
                        if (vm.libraryViewMode == "mosaic") {
                            Box(
                                Modifier
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(CHIP_BG)
                                    .clickable { vm.adjustLibraryTileShape(tile.tileKey, "shrink", code, columns) }
                                    .padding(horizontal = 8.dp, vertical = 5.dp),
                            ) {
                                Text("缩", fontSize = 11.sp, color = TEXT)
                            }
                            Box(
                                Modifier
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(CHIP_BG)
                                    .clickable { vm.adjustLibraryTileShape(tile.tileKey, "enlarge", code, columns) }
                                    .padding(horizontal = 8.dp, vertical = 5.dp),
                            ) {
                                Text("大", fontSize = 11.sp, color = TEXT)
                            }
                            Box(
                                Modifier
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(ACCENT.copy(alpha = 0.16f))
                                    .clickable { vm.adjustLibraryTileShape(tile.tileKey, "morph", code, columns) }
                                    .padding(horizontal = 8.dp, vertical = 5.dp),
                            ) {
                                Text("变形", fontSize = 11.sp, fontWeight = FontWeight.Medium, color = ACCENT)
                            }
                        }
                    }
                }
            }
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = 20.dp, end = 16.dp, top = 16.dp, bottom = 8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text("曲库布局 DIY", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = TEXT)
                        Text("按住左侧 ≡ 拖动排序，可自由增大、缩小或切换形态", fontSize = 11.sp, color = MUTED)
                    }
                    SheetHeaderTextAction("完成", color = ACCENT, onClick = onDismiss)
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box(
                        Modifier
                            .clip(RoundedCornerShape(15.dp))
                            .background(ACCENT.copy(alpha = 0.16f))
                            .clickable {
                                vm.setLibraryViewMode(if (vm.libraryViewMode == "list") "mosaic" else "list")
                            }
                            .padding(horizontal = 12.dp, vertical = 6.dp),
                    ) {
                        Text(
                            if (vm.libraryViewMode == "list") "列表模式 · 点此切拼贴" else "拼贴模式 · 点此切列表",
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            color = ACCENT,
                        )
                    }
                    Box(
                        Modifier
                            .clip(RoundedCornerShape(15.dp))
                            .background(CHIP_BG)
                            .clickable { vm.refreshLibraryMosaic() }
                            .padding(horizontal = 12.dp, vertical = 6.dp),
                    ) {
                        Text("随机洗牌", fontSize = 12.sp, color = TEXT)
                    }
                    Box(
                        Modifier
                            .clip(RoundedCornerShape(15.dp))
                            .background(CHIP_BG)
                            .clickable { vm.resetLibraryLayout() }
                            .padding(horizontal = 12.dp, vertical = 6.dp),
                    ) {
                        Text("恢复默认", fontSize = 12.sp, color = MUTED)
                    }
                }
            }
        }
    }
}

// ---- 歌单详情（通用歌曲列表页） ----


@Composable
private fun LazySongsPage(
    vm: AppViewModel,
    songs: List<Song>,
    playQueue: List<Song>? = null,
    fromSearch: Boolean = false,
    preserveQueue: Boolean = false,
    showDownload: Boolean = true,
    autoScrollKey: String = "",
    onSwitchPlatform: ((Song) -> Unit)? = null,
    onRemoveSong: ((Song) -> Unit)? = null,
    removeLabel: String = "从歌单移除",
    header: @Composable () -> Unit,
    empty: @Composable () -> Unit = {},
) {
    val state = rememberLazyListState()
    val likedKeys = vm.likedKeys
    var autoScrolled by remember(autoScrollKey) { mutableStateOf(false) }
    val rowKeys = remember(songs) {
        val occurrences = mutableMapOf<String, Int>()
        songs.map { song ->
            val occurrence = occurrences.getOrDefault(song.key, 0)
            occurrences[song.key] = occurrence + 1
            "${song.key}:$occurrence"
        }
    }
    LaunchedEffect(autoScrollKey, songs.size) {
        if (autoScrollKey.isEmpty() || autoScrolled || songs.isEmpty()) return@LaunchedEffect
        val activeKey = vm.selected?.key ?: return@LaunchedEffect
        val songIndex = songs.indexOfFirst { it.key == activeKey }
        if (songIndex >= 0) {
            autoScrolled = true
            kotlinx.coroutines.yield()
            val viewport = (state.layoutInfo.viewportEndOffset - state.layoutInfo.viewportStartOffset).coerceAtLeast(0)
            val centerOffset = if (viewport > 220) -(viewport / 3) else -110
            val targetIdx = (songIndex + 1).coerceAtLeast(0)
            if (songIndex <= 20) {
                runCatching { state.animateScrollToItem(targetIdx, centerOffset) }
            } else {
                runCatching { state.scrollToItem(targetIdx, centerOffset) }
            }
        }
    }
    val density = LocalDensity.current.density.coerceAtLeast(1f)
    LaunchedEffect(state, density) {
        snapshotFlow {
            Triple(
                state.firstVisibleItemIndex * 72f + state.firstVisibleItemScrollOffset / density,
                state.isScrollInProgress,
                Unit,
            )
        }.collect { (offsetDp, moving, _) ->
            vm.homeScroll(offsetDp, canTrackDock = moving)
        }
    }
    LazyColumn(
        modifier = Modifier.fillMaxSize(), state = state,
        contentPadding = PaddingValues(top = (vm.headerHeight() + 8).dp, bottom = 180.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        item(key = "header", contentType = "header") { Column { header() } }
        itemsIndexed(songs, key = { index, _ -> rowKeys[index] }, contentType = { _, _ -> "song" }) { _, song ->
            SongRow(
                song = song,
                active = vm.selected?.key == song.key,
                liked = song.key in likedKeys,
                wide = vm.wide,
                showDownload = showDownload,
                onClick = {
                    val queueToUse = if (!playQueue.isNullOrEmpty()) playQueue else songs
                    vm.playSong(song, queueToUse, fromSearch = fromSearch, preserveQueue = preserveQueue)
                },
                onLike = { vm.like(song) },
                onMore = { vm.addToPlaylist(song) },
                onDownload = { vm.downloadSong(song) },
                onPlayNext = { vm.playNext(song) },
                onSwitchPlatform = onSwitchPlatform?.let { handler -> ({ handler(song) }) },
                onRemove = onRemoveSong?.let { handler -> ({ handler(song) }) },
                removeLabel = removeLabel,
            )
        }
        if (songs.isEmpty()) item(key = "empty", contentType = "empty") { empty() }
    }
}

@Composable
fun PlaylistDetailPage(vm: AppViewModel, playlist: MusicPlaylist) {
    val fullSongs = remember(playlist.songs, vm.listSortMode, vm.manualOrder) { vm.arrangedSongs(playlist.songs, applyQuery = false) }
    val songs = remember(playlist.songs, vm.listSortMode, vm.manualOrder, vm.listQuery) { vm.arrangedSongs(playlist.songs) }
    val loading = vm.openedFeedLoading && playlist.songs.isEmpty()
    val isRecent = playlist.kind == "recent"
    val canRemove = vm.canEditPlaylistSongs(playlist) || isRecent
    val canManage = vm.canManageOpenedPlaylist()
    val canCollect = vm.canCollectOpenedPlaylist(playlist)
    val canSwitchPlatform = canRemove
    LazySongsPage(
        vm = vm,
        songs = songs,
        playQueue = fullSongs,
        preserveQueue = playlist.preserveQueue,
        autoScrollKey = playlist.id,
        onSwitchPlatform = if (canSwitchPlatform) ({ song -> vm.openSwitchPlatformFromPlaylist(playlist, song) }) else null,
        onRemoveSong = if (canRemove) ({ song -> vm.removeSongFromPlaylist(playlist.id, song) }) else null,
        removeLabel = when {
            isRecent -> "从最近播放移除"
            playlist.isFavorite -> "取消收藏"
            else -> "从歌单移除"
        },
        header = {
            if (loading) {
                Column(Modifier.fillMaxWidth().padding(top = 120.dp), horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    CircularProgressIndicator(color = ACCENT, strokeWidth = 2.5.dp, modifier = Modifier.size(34.dp))
                    Text("正在载入歌单…", fontSize = 13.sp, color = MUTED)
                }
            } else {
                SongListTools(
                    countText = "${songs.size} 首歌曲",
                    disabled = songs.isEmpty(),
                    showDelete = canManage || (isRecent && songs.isNotEmpty()),
                    deleteLabel = if (isRecent) "清空" else "删除歌单",
                    showEdit = canManage,
                    collectLabel = "收藏到曲库",
                    collected = vm.isCollectionSavedToLibrary(playlist.name, playlist.songs),
                    onCollect = if (canCollect) ({ vm.collectToLibrary(playlist.name, playlist.songs, playlist.customCover) }) else null,
                    onPlayAll = { if (fullSongs.isNotEmpty()) vm.playSong(fullSongs.first(), fullSongs) },
                    onBatchCollect = if (songs.isNotEmpty()) ({ vm.openBatchCollectPicker(songs, "批量收藏 · ${playlist.name}") }) else null,
                    onBatchDownload = if (songs.isNotEmpty() && playlist.kind != "local") ({ vm.openBatchDownloadPicker(songs, "批量下载 · ${playlist.name}") }) else null,
                    wide = vm.wide,
                    onCustomCover = if (vm.canEditPlaylistSongs(playlist)) ({ vm.openPlaylistCoverPicker(playlist) }) else null,
                    onSort = { vm.setListSort(it) },
                    onManual = { vm.openManualOrder() },
                    onDelete = { if (isRecent) vm.pendingClearRecent = true else vm.deleteOpenedPlaylist() },
                    onRename = { vm.openRenamePlaylist(playlist) },
                    onBatchDelete = { vm.openEditPlaylist(playlist) },
                )
            }
        },
        empty = {
            if (!loading) {
                Column(Modifier.fillMaxWidth().padding(top = 64.dp), horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    Text(if (vm.listQuery.isNotBlank()) "没有匹配的歌曲"
                        else if (isRecent) "还没有最近播放记录"
                        else if (playlist.kind == "lx") "从歌曲行内操作添加到此歌单" else "此歌单使用电脑上的本地音频文件。",
                        fontSize = 14.sp, color = MUTED)
                    if (canManage) {
                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            Text("重命名", fontSize = 13.sp, color = BLUE,
                                modifier = Modifier.clip(RoundedCornerShape(12.dp)).clickable { vm.openRenamePlaylist(playlist) }.padding(8.dp))
                            Text("删除歌单", fontSize = 13.sp, color = MUTED,
                                modifier = Modifier.clip(RoundedCornerShape(12.dp)).clickable { vm.deleteOpenedPlaylist() }.padding(8.dp))
                        }
                    }
                }
            }
        },
    )
}

@Composable
private fun SearchInListBar(vm: AppViewModel) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(44.dp)
            .clip(RoundedCornerShape(16.dp))
            .background(INPUT_BG)
            .border(0.6.dp, BORDER_SUBTLE, RoundedCornerShape(16.dp))
            .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        AssetIcon("ic_search.svg", size = 18.dp, alpha = 0.7f)
        BasicTextField(
            value = vm.listQuery,
            cursorBrush = SolidColor(CONTROL_BLUE),
            onValueChange = { vm.listQuery = it },
            singleLine = true,
            textStyle = TextStyle(color = TEXT, fontSize = 14.sp),
            modifier = Modifier.weight(1f).height(40.dp),
            decorationBox = { innerTextField ->
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.CenterStart) {
                    if (vm.listQuery.isEmpty()) {
                        Text("搜索本列表", fontSize = 14.sp, color = MUTED)
                    }
                    innerTextField()
                }
            },
        )
        Text(
            "取消",
            fontSize = 13.sp,
            color = MUTED,
            modifier = Modifier.clickable {
                vm.listSearchOpen = false
                vm.listQuery = ""
            }.padding(8.dp),
        )
    }
}

// ---- 本地音乐页 ----

@Composable
private fun LocalMusicPage(vm: AppViewModel) {
    val fullSongs = remember(vm.localTracks, vm.listSortMode, vm.manualOrder) { vm.arrangedSongs(vm.localTracks, applyQuery = false) }
    val songs = remember(vm.localTracks, vm.listSortMode, vm.manualOrder, vm.listQuery) { vm.arrangedSongs(vm.localTracks) }
    LazySongsPage(
        vm,
        songs,
        playQueue = fullSongs,
        showDownload = false,
        autoScrollKey = "local-android",
        onRemoveSong = { vm.removeLocalSong(it) },
        removeLabel = "从本地音乐移除",
        header = {
            SongListTools(
                countText = "${songs.size} 首本地歌曲",
                disabled = songs.isEmpty(),
                showDelete = vm.localTracks.isNotEmpty(),
                deleteLabel = "清空",
                onDelete = { vm.confirmClearLocalOpen = true },
                onPlayAll = { if (fullSongs.isNotEmpty()) vm.playSong(fullSongs.first(), fullSongs) },
                onBatchCollect = if (songs.isNotEmpty()) ({ vm.openBatchCollectPicker(songs, "批量收藏 · 本地音乐") }) else null,
                wide = vm.wide,
                onSort = { vm.setListSort(it) },
                onManual = { vm.openManualOrder() },
            )
        },
        empty = {
            Column(Modifier.padding(top = 44.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (vm.listQuery.isNotBlank()) {
                    Text("没有匹配的本地歌曲", fontSize = 14.sp, color = MUTED)
                    Text("换个歌名、歌手或专辑试试", fontSize = 12.sp, color = MUTED)
                } else {
                    Text("还没有本地音乐", fontSize = 14.sp, color = MUTED)
                    Text("点击右上角「智能识别」或「导入」添加手机里的音频", fontSize = 12.sp, color = MUTED)
                }
            }
        },
    )
    if (vm.confirmClearLocalOpen) {
        GlassDialog(onDismiss = { vm.confirmClearLocalOpen = false }) {
            Text("清空本地音乐列表？", fontSize = 18.sp, fontWeight = FontWeight.Bold, color = TEXT)
            Text(
                "将移除列表中的全部 ${vm.localTracks.size} 首本地歌曲，不会删除手机相册/系统目录里的原始音频文件。",
                fontSize = 14.sp,
                color = MUTED,
                lineHeight = 20.sp,
            )
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.End),
            ) {
                Text(
                    "取消",
                    fontSize = 14.sp,
                    color = MUTED,
                    modifier = Modifier.tapNoRipple { vm.confirmClearLocalOpen = false }.padding(horizontal = 10.dp, vertical = 8.dp),
                )
                Text(
                    "清空",
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color(0xFFFF6B76),
                    modifier = Modifier.tapNoRipple {
                        vm.confirmClearLocalOpen = false
                        vm.clearLocalMusic()
                    }.padding(horizontal = 10.dp, vertical = 8.dp),
                )
            }
        }
    }
}

// ---- 下载页 ----

@Composable
private fun DownloadsPage(vm: AppViewModel) {
    val listState = rememberLazyListState()
    var filterTab by remember { mutableStateOf("all") } // all | active | complete
    var batchMode by remember { mutableStateOf(false) }
    var selectedIds by remember { mutableStateOf(setOf<String>()) }
    var pendingDeleteIds by remember { mutableStateOf<List<String>>(emptyList()) }
    var pendingDeleteTitle by remember { mutableStateOf("") }
    var deleteSourceFile by remember { mutableStateOf(false) }

    fun formatSpeed(bps: Long): String = when {
        bps >= 1048576L -> "${"%.1f".format(bps / 1048576.0)} MB/s"
        bps > 0L -> "${maxOf(1L, bps / 1024L)} KB/s"
        else -> ""
    }

    fun formatSize(bytes: Long): String = "${"%.1f".format(bytes.coerceAtLeast(0L) / 1048576.0)} MB"

    LaunchedEffect(vm.downloadItems) {
        if (vm.downloadItems.isEmpty()) {
            batchMode = false
            selectedIds = emptySet()
        } else {
            val valid = vm.downloadItems.map { it.id }.toSet()
            val filtered = selectedIds.intersect(valid)
            if (filtered.size != selectedIds.size) selectedIds = filtered
        }
    }

    val density = LocalDensity.current.density.coerceAtLeast(1f)
    LaunchedEffect(listState, density) {
        snapshotFlow {
            (listState.firstVisibleItemIndex * 96f + listState.firstVisibleItemScrollOffset / density) to listState.isScrollInProgress
        }.collect { (offsetDp, moving) ->
            vm.homeScroll(offsetDp, canTrackDock = moving)
        }
    }

    val downloadingCount = remember(vm.downloadItems) { vm.downloadItems.count { it.state == "downloading" } }
    val queuedCount = remember(vm.downloadItems) { vm.downloadItems.count { it.state == "queued" } }
    val pausedCount = remember(vm.downloadItems) { vm.downloadItems.count { it.state == "paused" || it.state == "interrupted" } }
    val failedCount = remember(vm.downloadItems) { vm.downloadItems.count { it.state == "failed" || it.state == "cancelled" } }
    val completedCount = remember(vm.downloadItems) { vm.downloadItems.count { it.state == "complete" } }
    val totalSpeed = remember(vm.downloadItems) {
        vm.downloadItems.filter { it.state == "downloading" }.sumOf { it.speedBytesPerSec }
    }
    val visibleItems = remember(vm.downloadItems, filterTab) {
        when (filterTab) {
            "active" -> vm.downloadItems.filter { it.state != "complete" }
            "complete" -> vm.downloadItems.filter { it.state == "complete" }
            else -> vm.downloadItems
        }
    }
    val selectedCompletedIds = remember(vm.downloadItems, selectedIds) {
        vm.downloadItems.filter { it.id in selectedIds && it.state == "complete" }.map { it.id }
    }
    val pillBg = CHIP_BG

    Box(Modifier.fillMaxSize()) {
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            state = listState,
            contentPadding = PaddingValues(top = (vm.headerHeight() + 12).dp, bottom = 180.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (vm.downloadItems.isEmpty()) {
                item(key = "empty") {
                    Text("下载的音乐会保存在这里", fontSize = 17.sp, color = MUTED, modifier = Modifier.padding(24.dp))
                }
            } else {
                if (downloadingCount > 0 || queuedCount > 0 || pausedCount > 0 || failedCount > 0) {
                    item(key = "dl-summary") {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(18.dp))
                                .background(if (AppAppearance.light) Color(0x0A000000) else Color(0x0DFFFFFF))
                                .padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                Text(
                                    when {
                                        downloadingCount > 0 -> "正在下载 $downloadingCount 首${if (queuedCount > 0) " · 排队 $queuedCount 首" else ""}"
                                        queuedCount > 0 -> "排队等待 $queuedCount 首"
                                        pausedCount > 0 -> "已暂停 $pausedCount 首"
                                        else -> "有 $failedCount 首下载未完成"
                                    },
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = TEXT,
                                    maxLines = 1,
                                )
                                Text(
                                    if (totalSpeed > 0L) "实时总速度 ${formatSpeed(totalSpeed)} · 智能限流 2 线程防卡顿"
                                    else "应用内支持单曲暂停、断点续传、插队优先与失败重试",
                                    fontSize = 12.sp,
                                    color = MUTED,
                                    maxLines = 1,
                                )
                            }
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                if (downloadingCount > 0 || queuedCount > 0) {
                                    Box(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(15.dp))
                                            .background(pillBg)
                                            .clickable { vm.pauseAllDownloads() }
                                            .padding(horizontal = 12.dp, vertical = 6.dp),
                                    ) {
                                        Text("全部暂停", fontSize = 12.sp, color = TEXT, maxLines = 1, softWrap = false)
                                    }
                                }
                                if (pausedCount > 0) {
                                    Box(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(15.dp))
                                            .background(ACCENT.copy(alpha = 0.18f))
                                            .clickable { vm.resumeAllDownloads() }
                                            .padding(horizontal = 12.dp, vertical = 6.dp),
                                    ) {
                                        Text("全部继续", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = ACCENT, maxLines = 1, softWrap = false)
                                    }
                                }
                                if (failedCount > 0) {
                                    Box(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(15.dp))
                                            .background(ACCENT.copy(alpha = 0.18f))
                                            .clickable { vm.retryFailedDownloads() }
                                            .padding(horizontal = 12.dp, vertical = 6.dp),
                                    ) {
                                        Text("重试失败", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = ACCENT, maxLines = 1, softWrap = false)
                                    }
                                }
                            }
                        }
                    }
                }
                item(key = "batch-toolbar") {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        if (batchMode) {
                            val allSelected = visibleItems.isNotEmpty() && selectedIds.size == visibleItems.size
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(pillBg)
                                    .clickable {
                                        selectedIds = if (allSelected) emptySet() else visibleItems.map { it.id }.toSet()
                                    }
                                    .padding(horizontal = 12.dp, vertical = 7.dp),
                            ) {
                                Text(if (allSelected) "取消全选" else "全选", fontSize = 13.sp, color = TEXT, maxLines = 1, softWrap = false)
                            }
                            Text("已选 ${selectedIds.size} 项", fontSize = 13.sp, color = MUTED, maxLines = 1)
                            Spacer(Modifier.weight(1f))
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(ACCENT.copy(alpha = if (selectedCompletedIds.isNotEmpty()) 0.18f else 0.07f))
                                    .clickable(enabled = selectedCompletedIds.isNotEmpty()) {
                                        vm.requestBatchDownloadExport(selectedCompletedIds)
                                    }
                                    .padding(horizontal = 12.dp, vertical = 7.dp),
                            ) {
                                Text(
                                    "另存为",
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = ACCENT.copy(alpha = if (selectedCompletedIds.isNotEmpty()) 1f else 0.42f),
                                    maxLines = 1,
                                    softWrap = false,
                                )
                            }
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(Color(0xFFFF6B76).copy(alpha = if (selectedIds.isNotEmpty()) 0.18f else 0.07f))
                                    .clickable(enabled = selectedIds.isNotEmpty()) {
                                        pendingDeleteIds = selectedIds.toList()
                                        pendingDeleteTitle = "确认删除已选的 ${selectedIds.size} 项下载任务吗？"
                                        deleteSourceFile = false
                                    }
                                    .padding(horizontal = 12.dp, vertical = 7.dp),
                            ) {
                                Text(
                                    "删除",
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Medium,
                                    color = Color(0xFFFF6B76).copy(alpha = if (selectedIds.isNotEmpty()) 1f else 0.42f),
                                    maxLines = 1,
                                    softWrap = false,
                                )
                            }
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(16.dp))
                                    .background(pillBg)
                                    .clickable {
                                        batchMode = false
                                        selectedIds = emptySet()
                                    }
                                    .padding(horizontal = 12.dp, vertical = 7.dp),
                            ) {
                                Text("完成", fontSize = 13.sp, color = TEXT, maxLines = 1, softWrap = false)
                            }
                        } else {
                            listOf(
                                "all" to "全部 ${vm.downloadItems.size}",
                                "active" to "进行中 ${vm.downloadItems.size - completedCount}",
                                "complete" to "已完成 $completedCount",
                            ).forEach { (tabId, tabLabel) ->
                                val activeTab = filterTab == tabId
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(15.dp))
                                        .background(if (activeTab) ACCENT.copy(alpha = 0.2f) else pillBg)
                                        .clickable { filterTab = tabId }
                                        .padding(horizontal = 11.dp, vertical = 6.dp),
                                ) {
                                    Text(
                                        tabLabel,
                                        fontSize = 12.sp,
                                        fontWeight = if (activeTab) FontWeight.Medium else FontWeight.Normal,
                                        color = if (activeTab) ACCENT else MUTED,
                                        maxLines = 1,
                                        softWrap = false,
                                    )
                                }
                            }
                            Spacer(Modifier.weight(1f))
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(15.dp))
                                    .background(if (vm.downloadSyncLyrics) ACCENT.copy(alpha = 0.2f) else pillBg)
                                    .clickable {
                                        val next = !vm.downloadSyncLyrics
                                        vm.setDownloadSyncLyrics(next)
                                        vm.notify(if (next) "已开启：下载音乐同步保存 .lrc 歌词" else "已关闭：下载音乐不同步下歌词", 1800)
                                    }
                                    .padding(horizontal = 10.dp, vertical = 6.dp),
                            ) {
                                Text(
                                    if (vm.downloadSyncLyrics) "同步歌词开" else "同步歌词关",
                                    fontSize = 12.sp,
                                    fontWeight = if (vm.downloadSyncLyrics) FontWeight.Medium else FontWeight.Normal,
                                    color = if (vm.downloadSyncLyrics) ACCENT else MUTED,
                                    maxLines = 1,
                                    softWrap = false,
                                )
                            }
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(15.dp))
                                    .background(pillBg)
                                    .clickable {
                                        batchMode = true
                                        selectedIds = emptySet()
                                    }
                                    .padding(horizontal = 12.dp, vertical = 6.dp),
                            ) {
                                Text("批量管理", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = ACCENT, maxLines = 1, softWrap = false)
                            }
                        }
                    }
                }
            }
            if (vm.downloadItems.isNotEmpty() && visibleItems.isEmpty()) {
                item(key = "filter-empty") {
                    Text(
                        if (filterTab == "active") "当前没有进行中的下载任务" else "还没有已完成的下载歌曲",
                        fontSize = 14.sp,
                        color = MUTED,
                        modifier = Modifier.padding(20.dp),
                    )
                }
            }
            itemsIndexed(visibleItems, key = { idx, item -> "dl:${item.id}:$idx" }) { _, item ->
                val isSelected = item.id in selectedIds
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(18.dp))
                        .background(if (AppAppearance.light) Color(0x09000000) else Color(0x0BFFFFFF))
                        .then(
                            if (batchMode && isSelected) Modifier.border(1.5.dp, ACCENT, RoundedCornerShape(18.dp))
                            else Modifier
                        )
                        .clickable(enabled = batchMode || item.state == "complete") {
                            if (batchMode) {
                                selectedIds = if (isSelected) selectedIds - item.id else selectedIds + item.id
                            } else {
                                vm.playSong(item.song, vm.downloadItems.filter { it.state == "complete" }.map { it.song })
                            }
                        }
                        .padding(15.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                        if (batchMode) {
                            Box(
                                modifier = Modifier
                                    .size(22.dp)
                                    .clip(CircleShape)
                                    .background(if (isSelected) ACCENT else Color.Transparent)
                                    .border(1.5.dp, if (isSelected) ACCENT else MUTED, CircleShape),
                                contentAlignment = Alignment.Center,
                            ) {
                                if (isSelected) {
                                    Text("✓", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Color(0xFF09111E))
                                }
                            }
                        }
                        SongCover(item.song.coverUrl, item.song.source, size = 46.dp, radius = 10.dp, name = item.song.name)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(item.song.name, fontSize = 15.sp, fontWeight = FontWeight.Medium, color = TEXT, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(
                                when (item.state) {
                                    "complete" -> if (item.exportError.isNotEmpty()) "已下载 · ${item.exportError}"
                                        else if (item.publicUri.isNotEmpty()) "已保存到系统 · ${item.publicLocation} · ${item.quality}"
                                        else "已下载 · ${item.quality} · 可另存到系统"
                                    "downloading" -> {
                                        val pct = if (item.total > 0L) ((item.received * 100L) / item.total).coerceIn(0L, 100L) else 0L
                                        val spd = formatSpeed(item.speedBytesPerSec)
                                        val sizePart = if (item.total > 0L) "${formatSize(item.received)} / ${formatSize(item.total)} ($pct%)" else formatSize(item.received)
                                        if (spd.isNotEmpty()) "下载中 · $sizePart · $spd" else "下载中 · $sizePart"
                                    }
                                    "queued" -> "排队等待中 · ${item.quality}"
                                    "paused", "interrupted" -> {
                                        if (item.received > 0L) {
                                            val pct = if (item.total > 0L) " (${((item.received * 100L) / item.total).coerceIn(0L, 100L)}%)" else ""
                                            "已暂停 · ${formatSize(item.received)}${if (item.total > 0L) " / ${formatSize(item.total)}" else ""}$pct"
                                        } else {
                                            item.error.ifEmpty { "已暂停 · 点击继续" }
                                        }
                                    }
                                    else -> item.error.ifEmpty { if (item.state == "cancelled") "已取消" else "下载失败" }
                                },
                                fontSize = 12.sp,
                                color = if (item.state == "failed") Color(0xFFFF7A85) else MUTED,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        if (!batchMode) {
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                when (item.state) {
                                    "downloading" -> {
                                        TextAction("暂停", color = ACCENT) { vm.pauseDownload(item.id) }
                                        TextAction("取消", color = MUTED) { vm.cancelDownload(item.id) }
                                    }
                                    "queued" -> {
                                        TextAction("优先", color = ACCENT) { vm.prioritizeDownload(item.id) }
                                        TextAction("暂停", color = MUTED) { vm.pauseDownload(item.id) }
                                    }
                                    "paused", "interrupted" -> {
                                        TextAction("继续", color = ACCENT) { vm.resumeDownload(item.id) }
                                        TextAction("删除", color = Color(0xFFFF6B76)) {
                                            pendingDeleteIds = listOf(item.id)
                                            pendingDeleteTitle = "确认删除「${item.song.name}」吗？"
                                            deleteSourceFile = false
                                        }
                                    }
                                    "failed", "cancelled" -> {
                                        TextAction("重试", color = ACCENT) { vm.resumeDownload(item.id) }
                                        TextAction("删除", color = Color(0xFFFF6B76)) {
                                            pendingDeleteIds = listOf(item.id)
                                            pendingDeleteTitle = "确认删除「${item.song.name}」吗？"
                                            deleteSourceFile = false
                                        }
                                    }
                                    "complete" -> {
                                        TextAction("另存为", color = ACCENT) { vm.requestDownloadExport(item.id) }
                                        TextAction("删除", color = Color(0xFFFF6B76)) {
                                            pendingDeleteIds = listOf(item.id)
                                            pendingDeleteTitle = "确认删除「${item.song.name}」吗？"
                                            deleteSourceFile = false
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if (item.state == "downloading" || ((item.state == "paused" || item.state == "interrupted") && item.total > 0L && item.received > 0L)) {
                        LinearProgressIndicator(
                            progress = { if (item.total > 0L) (item.received.toFloat() / item.total).coerceIn(0f, 1f) else 0f },
                            modifier = Modifier.fillMaxWidth().height(3.dp),
                            color = if (item.state == "downloading") ACCENT else MUTED,
                            trackColor = TRACK_BG,
                        )
                    }
                }
            }
        }

        if (pendingDeleteIds.isNotEmpty()) {
            GlassDialog(
                onDismiss = {
                    pendingDeleteIds = emptyList()
                    pendingDeleteTitle = ""
                },
            ) {
                Text(
                    if (pendingDeleteIds.size > 1) "批量删除下载" else "删除下载任务",
                    fontSize = 20.sp,
                    fontWeight = FontWeight.Bold,
                    color = TEXT,
                )
                Text(pendingDeleteTitle, fontSize = 14.sp, color = MUTED)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(CARD_SURFACE)
                        .clickable { deleteSourceFile = !deleteSourceFile }
                        .padding(horizontal = 8.dp, vertical = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Checkbox(
                        checked = deleteSourceFile,
                        onCheckedChange = { deleteSourceFile = it },
                        colors = CheckboxDefaults.colors(checkedColor = Color(0xFFFF5C6C), checkmarkColor = Color.White),
                    )
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text("同时删除本地音频源文件", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = TEXT)
                        Text("勾选后一并清理本地音频文件；不勾选仅移除下载记录", fontSize = 11.sp, color = MUTED)
                    }
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.End),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    SheetHeaderTextAction("取消", color = MUTED) {
                        pendingDeleteIds = emptyList()
                        pendingDeleteTitle = ""
                    }
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(18.dp))
                            .background(Color(0xFFFF5C6C))
                            .pressDeform()
                            .clickable {
                                val ids = pendingDeleteIds
                                val delFiles = deleteSourceFile
                                pendingDeleteIds = emptyList()
                                pendingDeleteTitle = ""
                                selectedIds = selectedIds - ids.toSet()
                                if (selectedIds.isEmpty() && ids.size >= vm.downloadItems.size) {
                                    batchMode = false
                                }
                                vm.removeDownloads(ids, delFiles)
                            }
                            .padding(horizontal = 16.dp, vertical = 9.dp),
                    ) {
                        Text(
                            if (deleteSourceFile) "删除记录与源文件" else "仅移除记录",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = Color.White,
                        )
                    }
                }
            }
        }
    }
}

// ---- 板块更多页（FeedSectionPage） ----

@Composable
fun FeedOverlay(vm: AppViewModel) {
    val playlists = vm.feedSectionPlaylists()
    val songs = vm.feedSectionSongs()
    val locals = vm.feedSectionLocal()
    val likedKeys = vm.likedKeys
    var sortMode by remember(vm.feedSection) { mutableStateOf("added") }
    var manual by remember(vm.feedSection) { mutableStateOf<List<String>>(emptyList()) }
    var orderOpen by remember { mutableStateOf(false) }
    var orderSongs by remember { mutableStateOf<List<Song>>(emptyList()) }
    androidx.activity.compose.BackHandler(enabled = orderOpen) { orderOpen = false }
    val ordered = remember(songs, sortMode, manual) { orderSongList(songs, sortMode, manual) }
    val appear = remember { androidx.compose.animation.core.Animatable(0f) }
    LaunchedEffect(vm.feedClosing) {
        appear.animateTo(
            if (vm.feedClosing) 0f else 1f,
            spring(dampingRatio = 0.92f, stiffness = 480f),
        )
    }
    val feedBackdrop = rememberLayerBackdrop {
        drawRect(INK)
        drawContent()
    }
    val topBlurHeight = vm.statusInset + 96f
    val feedListState = rememberLazyListState()
    val cols = if (vm.wide) 4 else 2
    val playlistRows = remember(playlists, cols) { playlists.chunked(cols) }
    val localRows = remember(locals, cols) { locals.chunked(cols) }
    Box(
        Modifier
            .fillMaxSize()
            .graphicsLayer {
                alpha = appear.value
                translationX = (1f - appear.value) * 36.dp.toPx()
            }
    ) {
        Box(
            Modifier
                .fillMaxSize()
                .topProgressiveFade(topBlurHeight)
                .layerBackdrop(feedBackdrop),
        ) {
        LazyColumn(
            state = feedListState,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .widthIn(max = 1000.dp)
                .fillMaxWidth()
                .fillMaxHeight(),
            contentPadding = PaddingValues(
                start = if (vm.wide) 32.dp else 20.dp,
                end = if (vm.wide) 32.dp else 20.dp,
                top = (vm.statusInset + 98).dp,
                bottom = 180.dp,
            ),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            if (ordered.isNotEmpty()) {
                item(key = "tools") {
                    Box(Modifier.padding(bottom = 10.dp)) {
                        SongListTools(
                            countText = "${ordered.size} 首歌曲",
                            onPlayAll = { vm.playSong(ordered.first(), ordered) },
                            onBatchCollect = { vm.openBatchCollectPicker(ordered, "批量收藏 · ${vm.feedSectionTitle()}") },
                            wide = vm.wide,
                            onSort = { sortMode = it },
                            onManual = {
                                orderSongs = ordered
                                orderOpen = true
                            },
                        )
                    }
                }
                itemsIndexed(ordered, key = { idx, s -> "feed-s:${s.key}:$idx" }, contentType = { _, _ -> "song" }) { _, song ->
                    SongRow(
                        song = song,
                        active = vm.selected?.key == song.key,
                        liked = song.key in likedKeys,
                        wide = vm.wide,
                        onClick = { vm.playSong(song, ordered, preserveQueue = true) },
                        onLike = { vm.like(song) },
                        onMore = { vm.addToPlaylist(song) },
                        onDownload = { vm.downloadSong(song) },
                        onPlayNext = { vm.playNext(song) },
                    )
                }
            }
            if (playlistRows.isNotEmpty()) {
                itemsIndexed(playlistRows, key = { idx, row -> "feed-p:$idx:${row.firstOrNull()?.id.orEmpty()}" }, contentType = { _, _ -> "playlist-row" }) { _, row ->
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        row.forEach { item ->
                            Column(
                                modifier = Modifier.weight(1f).tapNoRipple { vm.openFeedPlaylist(item) },
                                verticalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                CoverCard(
                                    cover = item.cover,
                                    name = item.name,
                                    source = item.source,
                                    radius = 16,
                                    badgeSize = 18,
                                    fallbackText = 40f,
                                    modifier = Modifier.fillMaxWidth(),
                                )
                                Text(item.name, fontSize = 13.sp, color = TEXT, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                Text(if (item.count > 0) "${item.count} 首" else "推荐内容", fontSize = 10.sp, color = MUTED)
                            }
                        }
                        repeat(cols - row.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
            }
            if (localRows.isNotEmpty()) {
                itemsIndexed(localRows, key = { idx, row -> "feed-l:$idx:${row.firstOrNull()?.id.orEmpty()}" }, contentType = { _, _ -> "local-row" }) { _, row ->
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        row.forEach { playlist ->
                            Column(
                                modifier = Modifier.weight(1f).tapNoRipple {
                                    vm.openLibraryPlaylist(playlist, vm.tab, vm.feedSection)
                                },
                                verticalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                Box(
                                    Modifier
                                        .fillMaxWidth()
                                        .aspectRatio(1f)
                                        .clip(RoundedCornerShape(14.dp))
                                        .background(Brush.linearGradient(gradFor(playlist.name)))
                                        .border(0.75.dp, Color(0x28FFFFFF), RoundedCornerShape(14.dp)),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    AssetIcon(
                                        if (playlist.isFavorite) "ic_heart_fill.svg" else "ic_queue.svg",
                                        size = 34.dp,
                                        tint = if (playlist.isFavorite) null else Color(0xFFF2F8FF),
                                        systemSymbol = false,
                                    )
                                    val cardCover = playlist.customCover.ifEmpty {
                                        playlist.songs.firstOrNull { it.coverUrl.isNotEmpty() }?.coverUrl.orEmpty()
                                    }
                                    if (cardCover.isNotEmpty()) {
                                        RemoteImage(cardCover, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                                    }
                                }
                                Text(playlist.name, fontSize = 13.sp, color = TEXT, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text("${playlist.songs.size} 首歌曲", fontSize = 10.sp, color = MUTED)
                            }
                        }
                        repeat(cols - row.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
            }
            if (ordered.isEmpty() && playlists.isEmpty() && locals.isEmpty()) {
                item(key = "empty") {
                    if (vm.feedSectionLoading) {
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(top = 120.dp),
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Spacer(Modifier.weight(1f))
                            CircularProgressIndicator(color = ACCENT, strokeWidth = 2.5.dp, modifier = Modifier.size(30.dp))
                            Text("正在载入板块内容…", fontSize = 14.sp, color = MUTED)
                            Spacer(Modifier.weight(1f))
                        }
                    } else {
                        Text(
                            "这里还没有内容",
                            fontSize = 14.sp,
                            color = MUTED,
                            textAlign = TextAlign.Center,
                            modifier = Modifier.fillMaxWidth().padding(top = 120.dp),
                        )
                    }
                }
            }
        }
        }
        TopProgressiveBlur(feedBackdrop, topBlurHeight)
        CompositionLocalProvider(LocalBackdrop provides feedBackdrop) {
            PageHeader(
                title = vm.feedSectionTitle(),
                subtitle = vm.feedSectionSubtitle(),
                wide = vm.wide,
                topInset = vm.statusInset,
                backLabel = "返回首页",
                onBack = { vm.closeFeedSection() },
            )
        }
        if (orderOpen) {
            SongOrderDialog(
                songs = orderSongs,
                wide = vm.wide,
                statusInset = vm.statusInset,
                bottomInset = vm.bottomInset,
                onCancel = { orderOpen = false },
                onDone = { keys ->
                    manual = keys
                    sortMode = "manual"
                    orderOpen = false
                },
            )
        }
    }
}

// ---- 搜索页 ----

@Composable
internal fun SearchLanding(vm: AppViewModel) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(top = (vm.headerHeight() + 16).dp, bottom = (92 + vm.bottomInset).dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        if (vm.searchHistory.isNotEmpty()) {
            var manage by remember { mutableStateOf(false) }
            var selected by remember { mutableStateOf<Set<String>>(emptySet()) }
            val history = vm.searchHistory
            val liveSelected = selected.filter { it in history }.toSet()
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Text("搜索历史", fontSize = 14.sp, color = TEXT, fontWeight = FontWeight.Medium, modifier = Modifier.weight(1f))
                @Composable
                fun Action(label: String, color: Color, enabled: Boolean = true, onClick: () -> Unit) {
                    Text(
                        label,
                        fontSize = 12.sp,
                        color = color.copy(alpha = if (enabled) 1f else 0.4f),
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .pressDeform()
                            .tapNoRipple { if (enabled) onClick() }
                            .padding(horizontal = 8.dp, vertical = 5.dp),
                    )
                }
                if (manage) {
                    val allSel = liveSelected.size == history.size
                    Action(if (allSel) "取消全选" else "全选", MUTED) {
                        selected = if (allSel) emptySet() else history.toSet()
                    }
                    Action(
                        if (liveSelected.isNotEmpty()) "删除所选（${liveSelected.size}）" else "删除所选",
                        Color(0xFFFF6B7A),
                        enabled = liveSelected.isNotEmpty(),
                    ) {
                        val n = liveSelected.size
                        vm.removeSearchHistory(liveSelected.toList())
                        selected = emptySet()
                        if (vm.searchHistory.isEmpty()) manage = false
                        vm.notify("已删除 $n 条搜索记录", 1400)
                    }
                    Action("清空", Color(0xFFFF6B7A)) {
                        vm.removeSearchHistory(history)
                        selected = emptySet()
                        manage = false
                        vm.notify("已清空搜索记录", 1400)
                    }
                    Action("完成", ACCENT) { manage = false; selected = emptySet() }
                } else {
                    Action("管理", MUTED) { manage = true; selected = emptySet() }
                }
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                history.forEach { word ->
                    val isSel = manage && word in liveSelected
                    GlassSurface(
                        modifier = Modifier
                            .pressDeform()
                            .combinedClickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null,
                                onClick = {
                                    if (manage) {
                                        selected = if (word in liveSelected) liveSelected - word else liveSelected + word
                                    } else {
                                        vm.suggestSearch(word)
                                    }
                                },
                                onLongClick = {
                                    if (!manage) {
                                        manage = true
                                        selected = setOf(word)
                                    }
                                },
                            ),
                        shape = RoundedCornerShape(18.dp),
                        tone = GlassTone.UltraThin,
                    ) {
                        Row(
                            modifier = Modifier
                                .background(if (isSel) ACCENT else Color.Transparent)
                                .animateContentSize(spring(dampingRatio = 0.78f, stiffness = Spring.StiffnessMediumLow))
                                .padding(start = 14.dp, end = if (manage) 8.dp else 14.dp, top = 8.dp, bottom = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            Text(
                                word,
                                fontSize = 13.sp,
                                color = if (isSel) ON_ACCENT else LocalGlassInk.current.copy(alpha = 0.65f),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            AnimatedVisibility(
                                visible = manage,
                                enter = fadeIn(spring(stiffness = Spring.StiffnessMedium)) + scaleIn(spring(dampingRatio = 0.6f), initialScale = 0.4f),
                                exit = fadeOut(tween(140)) + scaleOut(tween(140), targetScale = 0.4f),
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(18.dp)
                                        .clip(CircleShape)
                                        .background(LocalGlassInk.current.copy(alpha = 0.12f))
                                        .tapNoRipple {
                                            vm.removeSearchHistory(listOf(word))
                                            selected = selected - word
                                            if (vm.searchHistory.isEmpty()) manage = false
                                        },
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text("×", fontSize = 13.sp, color = if (isSel) ON_ACCENT else LocalGlassInk.current.copy(alpha = 0.75f))
                                }
                            }
                        }
                    }
                }
            }
        }
        Text("推荐搜索", fontSize = 14.sp, color = TEXT, fontWeight = FontWeight.Medium)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            vm.searchSuggestions.forEach { word ->
                GlassSurface(
                    modifier = Modifier.tapNoRipple { vm.suggestSearch(word) },
                    shape = RoundedCornerShape(18.dp),
                    tone = GlassTone.UltraThin,
                ) {
                    Text(
                        word,
                        fontSize = 13.sp,
                        color = LocalGlassInk.current,
                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
                    )
                }
            }
        }
    }
}

@Composable
internal fun SearchSongList(vm: AppViewModel) {
    val songs = remember(vm.results, vm.listSortMode, vm.manualOrder, vm.listQuery) { vm.arrangedSongs(vm.results) }
    LazySongsPage(vm, songs, fromSearch = true, header = {
        Text("${platformName(vm.platform.id)} · ${songs.size} 首", fontSize = 12.sp, color = MUTED, modifier = Modifier.padding(top = 12.dp, bottom = 6.dp))
        SongListTools(countText = "${songs.size} 首歌曲", disabled = songs.isEmpty(),
            onPlayAll = { if (songs.isNotEmpty()) vm.playSong(songs.first(), songs, fromSearch = true, playAllSearch = true) },
            onBatchCollect = if (songs.isNotEmpty()) ({ vm.openBatchCollectPicker(songs, "批量收藏 · 搜索结果") }) else null,
            onBatchDownload = { vm.openBatchDownloadPicker(songs) },
            wide = vm.wide,
            onSort = { vm.setListSort(it) }, onManual = { vm.openManualOrderFor(vm.results) })
    })
}

@Composable
internal fun EntitySongList(vm: AppViewModel) {
    val fullSongs = remember(vm.entitySongs, vm.listSortMode, vm.manualOrder) { vm.arrangedSongs(vm.entitySongs, applyQuery = false) }
    val songs = remember(vm.entitySongs, vm.listSortMode, vm.manualOrder, vm.listQuery) { vm.arrangedSongs(vm.entitySongs) }
    val entity = vm.openedEntity
    LazySongsPage(vm, songs, playQueue = fullSongs, header = {
        Text(
            "${platformName(entity?.source ?: vm.platform.id)} · ${songs.size} 首",
            fontSize = 12.sp,
            color = MUTED,
            modifier = Modifier.padding(top = 12.dp, bottom = 6.dp),
        )
        SongListTools(countText = "${songs.size} 首歌曲", disabled = songs.isEmpty(),
            collectLabel = if (entity?.kind == "album") "收藏专辑" else "收藏到曲库",
            collected = entity != null && vm.isCollectionSavedToLibrary(entity.name, vm.entitySongs),
            onCollect = if (entity != null && vm.entitySongs.isNotEmpty()) ({ vm.collectToLibrary(entity.name, vm.entitySongs, entity.cover) }) else null,
            onPlayAll = { if (fullSongs.isNotEmpty()) vm.playSong(fullSongs.first(), fullSongs) },
            onBatchCollect = if (songs.isNotEmpty()) ({ vm.openBatchCollectPicker(songs, "批量收藏 · ${entity?.name ?: "歌曲列表"}") }) else null,
            onBatchDownload = { vm.openBatchDownloadPicker(songs, "批量下载 · ${entity?.name ?: "歌曲列表"}") },
            wide = vm.wide,
            onSort = { vm.setListSort(it) }, onManual = { vm.openManualOrderFor(vm.entitySongs) })
    })
}

/** 目录检索结果（歌单/歌手/专辑/歌词/播客）：与鸿蒙 CatalogueResults 同结构。 */
@Composable
fun CatalogueResults(vm: AppViewModel) {
    val listState = rememberLazyListState()
    val density = LocalDensity.current.density.coerceAtLeast(1f)
    LaunchedEffect(listState, density) {
        snapshotFlow {
            (listState.firstVisibleItemIndex * 80f + listState.firstVisibleItemScrollOffset / density) to listState.isScrollInProgress
        }.collect { (offsetDp, moving) ->
            vm.homeScroll(offsetDp, canTrackDock = moving)
        }
    }
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(8.dp),
        contentPadding = PaddingValues(top = (vm.headerHeight() + 8).dp, bottom = 180.dp),
    ) {
        itemsIndexed(vm.entities, key = { idx, item -> "ent:${item.source}:${item.kind}:${item.id}:$idx" }) { _, item ->
            CatalogueRow(vm, item)
        }
        if (vm.hasMore) {
            item {
                Text(
                    if (vm.loading) "加载中…" else "加载更多",
                    fontSize = 13.sp,
                    color = ACCENT,
                    modifier = Modifier.fillMaxWidth().clickable(enabled = !vm.loading) { vm.search(true) }.padding(16.dp),
                    textAlign = TextAlign.Center,
                )
            }
        }
    }
}

@Composable
private fun CatalogueRow(vm: AppViewModel, item: CatalogueEntity) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .tapNoRipple { vm.openEntity(item) }
            .padding(vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(58.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(Brush.linearGradient(gradFor(item.name)))
                .border(0.6.dp, Color(0x26FFFFFF), RoundedCornerShape(12.dp)),
            contentAlignment = Alignment.Center,
        ) {
            val initial = item.name.trim().take(1)
            if (initial.isNotEmpty()) {
                Text(initial, fontSize = 20.sp, fontWeight = FontWeight.Bold, color = Color(0xFFF2F8FF))
            } else {
                AssetIcon("ic_queue.svg", size = 24.dp, tint = Color(0xFFF2F8FF), systemSymbol = false)
            }
            if (item.cover.isNotEmpty()) {
                RemoteImage(item.cover, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(item.name, fontSize = 16.sp, color = TEXT, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(
                item.artist.ifEmpty { if (item.kind == "songlist") "${item.count} 首歌曲" else "" },
                fontSize = 12.sp,
                color = MUTED,
                maxLines = 1,
            )
        }
        if (item.song != null) {
            MaterialIconButton("ic_download.svg", "下载歌曲", diameter = 32.dp, grouped = true, onClick = { item.song?.let { vm.downloadSong(it) } })
        }
        Text(
            when {
                item.kind == "songlist" -> "导入"
                item.song != null -> "播放"
                else -> "查看"
            },
            fontSize = 13.sp,
            color = MUTED,
        )
    }
}

@Composable
fun RoamTab(vm: AppViewModel) {
    val song = if (vm.roamMode) vm.selected else null
    val reasonText = song?.let { vm.roamReasons[it.key] ?: "随心听模式 · 无限推荐" }
        ?: if (vm.roamLoading) "正在计算推荐口味…" else "点击立即开启随心听"
    val scroll = rememberScrollState()
    val vw = vm.viewportWidth.coerceAtLeast(320)
    val vh = vm.viewportHeight.coerceAtLeast(480)
    val split = vw >= 720 && vh >= 460
    val availH = (vh - vm.headerHeight() - vm.bottomInset - 190f).coerceAtLeast(300f)
    val artSizeDp = if (split) {
        minOf(400f, vw * 0.30f, availH * 0.66f).coerceAtLeast(220f).dp
    } else {
        minOf(310f, vw * 0.56f, availH * 0.44f).coerceAtLeast(200f).dp
    }
    val cardMaxWidthDp = if (split) {
        minOf(1120f, (vw * 0.84f).coerceAtLeast(660f)).dp
    } else {
        minOf(580f, (vw * 0.92f).coerceAtLeast(320f)).dp
    }
    val titleSp = if (split) (vw * 0.026f).coerceIn(26f, 42f).sp else (vw * 0.055f).coerceIn(21f, 28f).sp
    val singerSp = if (split) (vw * 0.013f).coerceIn(15f, 21f).sp else 14.sp

    val artwork: @Composable () -> Unit = {
        Box(
            modifier = Modifier
                .size(artSizeDp)
                .clip(RoundedCornerShape((artSizeDp.value * 0.115f).dp))
                .background(Brush.linearGradient(gradFor(song?.name ?: "随心听")))
                .border(0.8.dp, Color(0x28FFFFFF), RoundedCornerShape((artSizeDp.value * 0.115f).dp))
                .tapNoRipple {
                    if (song != null) vm.showPlayer = true else vm.startRoamMode(false)
                },
            contentAlignment = Alignment.Center,
        ) {
            AssetIcon("ic_roam.svg", size = (artSizeDp.value * 0.28f).dp, tint = Color(0xE0FFFFFF))
            if (song != null && song.coverUrl.isNotEmpty()) {
                RemoteImage(song.coverUrl, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            }
        }
    }

    val meta: @Composable (Modifier) -> Unit = { mod ->
        Column(
            modifier = mod,
            horizontalAlignment = if (split) Alignment.Start else Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(if (split) 20.dp else 16.dp),
        ) {
            Row(
                modifier = Modifier
                    .clip(RoundedCornerShape(999.dp))
                    .background(ACCENT.copy(alpha = 0.14f))
                    .border(0.6.dp, ACCENT.copy(alpha = 0.34f), RoundedCornerShape(999.dp))
                    .padding(horizontal = if (split) 15.dp else 12.dp, vertical = if (split) 6.dp else 5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(7.dp),
            ) {
                Box(Modifier.size(if (split) 8.dp else 7.dp).clip(CircleShape).background(ACCENT))
                Text(
                    reasonText,
                    fontSize = if (split) 13.5.sp else 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = ACCENT,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = if (split) Alignment.Start else Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(if (split) 8.dp else 5.dp),
            ) {
                Text(
                    song?.name ?: "随心听无线电台",
                    fontSize = titleSp,
                    fontWeight = FontWeight.Bold,
                    color = TEXT,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    song?.singer?.ifEmpty { "未知歌手" } ?: "根据收藏、常听与相似歌单持续发现合拍好歌",
                    fontSize = singerSp,
                    color = MUTED,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            val btnSizeDp = if (split) (vh * 0.058f).coerceIn(48f, 56f).dp else 46.dp
            val iconSizeDp = if (split) 22.dp else 20.dp
            val primaryLabel = if (song != null) "打开播放页" else "立即开始播放"
            val primaryInteraction = remember { MutableInteractionSource() }
            Row(
                modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(
                    if (split) 16.dp else 14.dp,
                    if (split) Alignment.Start else Alignment.CenterHorizontally,
                ),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                GlassSurface(
                    modifier = Modifier.size(btnSizeDp),
                    shape = CircleShape,
                    tone = GlassTone.UltraThin,
                    tintOverride = ACCENT,
                    interactive = true,
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .clickable(
                                interactionSource = primaryInteraction,
                                indication = null,
                                onClickLabel = primaryLabel,
                                onClick = { if (song != null) vm.showPlayer = true else vm.startRoamMode(false) },
                            ),
                        contentAlignment = Alignment.Center,
                    ) {
                        AssetIcon(
                            if (song != null) "fullscreen.svg" else "ic_play.svg",
                            size = iconSizeDp,
                            tint = ON_ACCENT,
                            systemSymbol = false,
                        )
                    }
                }
                MaterialIconButton(
                    icon = "ic_next.svg",
                    label = "下一首",
                    diameter = btnSizeDp,
                    systemSymbol = false,
                ) {
                    vm.startRoamMode(true)
                }
                MaterialIconButton(
                    icon = "ic_ipod.svg",
                    label = "iPod 转盘",
                    diameter = btnSizeDp,
                    systemSymbol = false,
                ) {
                    vm.roamIpodMode = true
                    vm.roamIpodLocked = false
                    if (!vm.roamMode || vm.selected == null) vm.startRoamMode(false)
                }
                if (song != null) {
                    val liked = song.key in vm.likedKeys
                    MaterialIconButton(
                        icon = if (liked) "ic_heart_fill.svg" else "ic_heart.svg",
                        label = if (liked) "取消收藏" else "我喜欢",
                        diameter = btnSizeDp,
                        rawNoTint = liked,
                        systemSymbol = false,
                    ) {
                        vm.like(song)
                    }
                    MaterialIconButton(
                        icon = "ic_dislike.svg",
                        label = "不感兴趣",
                        diameter = btnSizeDp,
                        systemSymbol = false,
                    ) {
                        vm.dislikeSong(song)
                    }
                }
            }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .freeVerticalRubberBand(scroll)
            .verticalScroll(scroll)
            .padding(
                top = (vm.headerHeight() + 18).dp,
                bottom = (vm.bottomInset + 148).dp,
            ),
        contentAlignment = Alignment.Center,
    ) {
        val rubberMod = Modifier
        if (split) {
            val hPad = (vw * 0.038f).coerceIn(32f, 56f).dp
            val vPad = (vh * 0.048f).coerceIn(30f, 52f).dp
            val gap = (vw * 0.04f).coerceIn(32f, 60f).dp
            Row(
                modifier = rubberMod
                    .widthIn(max = cardMaxWidthDp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(34.dp))
                    .background(CARD_SURFACE)
                    .border(0.6.dp, BORDER_SUBTLE, RoundedCornerShape(34.dp))
                    .padding(horizontal = hPad, vertical = vPad),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(gap),
            ) {
                artwork()
                meta(Modifier.weight(1f))
            }
        } else {
            Column(
                modifier = rubberMod
                    .widthIn(max = cardMaxWidthDp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(30.dp))
                    .background(CARD_SURFACE)
                    .border(0.6.dp, BORDER_SUBTLE, RoundedCornerShape(30.dp))
                    .padding(horizontal = 24.dp, vertical = 28.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(18.dp),
            ) {
                artwork()
                meta(Modifier.fillMaxWidth())
            }
        }
    }
}

@Composable
fun RoamIpodOverlay(
    vm: AppViewModel,
    statusInset: Int,
    bottomInset: Int,
) {
    val light = AppAppearance.light
    val song = vm.selected
    val locked = vm.roamIpodLocked
    val liked = song != null && song.key in vm.likedKeys
    val dur = vm.duration.coerceAtLeast(0L)
    val view = androidx.compose.ui.platform.LocalView.current
    val dial = remember { IpodDial(view, vm) }
    var sliderPreview by remember(song?.key, locked, dur) { mutableStateOf<Long?>(null) }
    val pos = (sliderPreview ?: dial.preview ?: vm.positionMs).coerceIn(0L, dur)
    val reasonText = if (locked) "已锁定" else dial.hint
    val landscapeSide = vm.viewportWidth >= 700 && vm.viewportWidth > vm.viewportHeight

    fun guardAction(block: () -> Unit) {
        if (!vm.roamIpodLocked) {
            block()
        }
    }

    val bgBrush = if (light) {
        Brush.verticalGradient(listOf(Color(0xFFF4F6FA), Color(0xFFE4E9F2), Color(0xFFD5DCE8)))
    } else {
        Brush.verticalGradient(listOf(Color(0xFF202634), Color(0xFF0E1118), Color(0xFF07090E)))
    }
    val chassisBg = if (light) {
        Brush.verticalGradient(listOf(Color(0xFFF9FBFE), Color(0xFFE4E9F2)))
    } else {
        Brush.verticalGradient(listOf(Color(0xFF2C3240), Color(0xFF181C26)))
    }
    val chassisBorder = if (light) Color(0x200F172A) else Color(0x24FFFFFF)
    val screenBg = if (light) Color(0xFFFCFDFF) else Color(0xFF0D111A)
    val screenBorder = if (light) Color(0x240F172A) else Color(0x22FFFFFF)
    val wheelBg = if (light) {
        Brush.verticalGradient(listOf(Color(0xFFFFFFFF), Color(0xFFE9EEF6)))
    } else {
        Brush.verticalGradient(listOf(Color(0xFF2E3545), Color(0xFF1B202B)))
    }

    val lcdScreen: @Composable (Modifier) -> Unit = { mod ->
        Column(
            modifier = mod
                .clip(RoundedCornerShape(20.dp))
                .background(screenBg)
                .border(1.5.dp, screenBorder, RoundedCornerShape(20.dp))
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    "转盘 · " + dial.modeName,
                    modifier = Modifier.pressDeform().tapNoRipple { guardAction { dial.cycle() } }.padding(vertical = 5.dp),
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    color = ACCENT,
                    maxLines = 1,
                )
                Text(
                    when {
                        vm.resolving -> "缓冲中…"
                        vm.playing -> "正在播放"
                        else -> "已暂停"
                    },
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = MUTED,
                    maxLines = 1,
                )
            }
            Box(Modifier.fillMaxWidth().height(1.dp).background(BORDER_SUBTLE))
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(14.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(84.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(Brush.linearGradient(gradFor(song?.name ?: "随心听"))),
                    contentAlignment = Alignment.Center,
                ) {
                    AssetIcon("ic_roam.svg", size = 30.dp, tint = Color(0xD8FFFFFF))
                    if (song != null && song.coverUrl.isNotEmpty()) {
                        RemoteImage(song.coverUrl, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                    }
                }
                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(
                        song?.name ?: "随心听无线电台",
                        fontSize = 16.sp,
                        fontWeight = FontWeight.Bold,
                        color = TEXT,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        song?.singer?.ifEmpty { "未知歌手" } ?: "无限随机发现合拍好歌",
                        fontSize = 13.sp,
                        color = MUTED,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        reasonText,
                        fontSize = 11.sp,
                        color = ACCENT,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            Column {
                TimelineSlider(
                    modifier = Modifier.fillMaxWidth().height(28.dp),
                    songKey = song?.key, valueProvider = { pos }, duration = dur,
                    enabled = !locked && dur > 0, colorFirst = ACCENT, colorLast = Color(0xFFA5B4FC),
                    stageDark = !light, scrubbing = sliderPreview != null,
                    onTapSeek = { guardAction { vm.seek(it) } },
                    onScrubStart = { sliderPreview = pos }, onScrub = { sliderPreview = it },
                    onScrubCancel = { sliderPreview = null },
                    onScrubEnd = {
                        sliderPreview?.let { if (!vm.roamIpodLocked && vm.selected?.key == song?.key) vm.seek(it) }
                        sliderPreview = null
                    },
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(formatTime(pos), fontSize = 11.sp, color = MUTED)
                    Text(formatTime(dur), fontSize = 11.sp, color = MUTED)
                }
            }
        }
    }

    val clickWheel: @Composable () -> Unit = {
        val wheelSize = if (landscapeSide) 216.dp else 234.dp
        val centerSize = if (landscapeSide) 78.dp else 84.dp
        Box(
            modifier = Modifier
                .size(wheelSize)
                .ipodRing(dial, locked, song?.key, centerSize / 2)
                .graphicsLayer { alpha = if (locked) 0.56f else 1f }
                .clip(CircleShape)
                .background(wheelBg)
                .border(1.dp, chassisBorder, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = 10.dp)
                    .size(52.dp)
                    .clip(CircleShape)
                    .pressDeform()
                    .tapNoRipple { guardAction { song?.let { vm.like(it) } } },
                contentAlignment = Alignment.Center,
            ) {
                AssetIcon(
                    if (liked) "ic_heart_fill.svg" else "ic_heart.svg",
                    size = 22.dp,
                    tint = if (liked) Color.Unspecified else TEXT,
                    systemSymbol = false,
                )
            }
            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(bottom = 10.dp)
                    .size(52.dp)
                    .clip(CircleShape)
                    .pressDeform()
                    .tapNoRipple {
                        guardAction {
                            if (song != null) vm.dislikeSong(song) else vm.startRoamMode(true)
                        }
                    },
                contentAlignment = Alignment.Center,
            ) {
                AssetIcon("ic_dislike.svg", size = 22.dp, tint = TEXT, systemSymbol = false)
            }
            Box(
                modifier = Modifier
                    .align(Alignment.CenterStart)
                    .padding(start = 10.dp)
                    .size(52.dp)
                    .clip(CircleShape)
                    .pressDeform()
                    .tapNoRipple { guardAction { vm.advanceRoam(-1) } },
                contentAlignment = Alignment.Center,
            ) {
                AssetIcon("ic_previous.svg", size = 22.dp, tint = TEXT, systemSymbol = false)
            }
            Box(
                modifier = Modifier
                    .align(Alignment.CenterEnd)
                    .padding(end = 10.dp)
                    .size(52.dp)
                    .clip(CircleShape)
                    .pressDeform()
                    .tapNoRipple { guardAction { vm.startRoamMode(true) } },
                contentAlignment = Alignment.Center,
            ) {
                AssetIcon("ic_next.svg", size = 22.dp, tint = TEXT, systemSymbol = false)
            }
            Box(
                modifier = Modifier
                    .size(centerSize)
                    .clip(CircleShape)
                    .background(Brush.linearGradient(listOf(ACCENT, Color(0xFF52B8F5))))
                    .border(1.dp, Color(0x40FFFFFF), CircleShape)
                    .pressDeform()
                    .semantics {
                        onClick("播放或暂停") { dial.toggle(); true }
                        onLongClick("切换转盘功能") { dial.cycle(); true }
                    }
                    .pointerInput(dial, locked) {
                        if (!locked) detectTapGestures(onLongPress = { dial.cycle() }, onTap = { dial.toggle() })
                    },
                contentAlignment = Alignment.Center,
            ) {
                AssetIcon(
                    if (vm.playing) "ic_pause.svg" else "ic_play.svg",
                    size = 28.dp,
                    tint = ON_ACCENT,
                    systemSymbol = false,
                )
            }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(bgBrush)
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = {},
            )
            .padding(top = (statusInset + 6).dp, bottom = (bottomInset + 18).dp)
            .padding(
                start = maxOf(if (vm.wide) 32f else 20f, vm.leftInset + 10f).dp,
                end = maxOf(if (vm.wide) 32f else 20f, vm.rightInset + 10f).dp,
            ),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .align(Alignment.TopCenter),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.graphicsLayer { alpha = if (locked) 0.42f else 1f }) {
                MaterialIconButton(
                    icon = "ic_back.svg",
                    label = "退出极简模式",
                    diameter = 38.dp,
                ) {
                    guardAction {
                        vm.roamIpodMode = false
                        vm.roamIpodLocked = false
                    }
                }
            }
            MaterialIconButton(
                icon = if (locked) "ic_lock.svg" else "ic_unlock.svg",
                label = if (locked) "解除锁屏" else "锁屏",
                diameter = 38.dp,
                selected = locked,
                systemSymbol = false,
            ) {
                vm.roamIpodLocked = !vm.roamIpodLocked
            }
        }

        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(top = 52.dp),
            contentAlignment = Alignment.Center,
        ) {
            if (landscapeSide) {
                Row(
                    modifier = Modifier
                        .widthIn(max = 760.dp)
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(34.dp))
                        .background(chassisBg)
                        .border(1.dp, chassisBorder, RoundedCornerShape(34.dp))
                        .padding(horizontal = 26.dp, vertical = 22.dp),
                    horizontalArrangement = Arrangement.spacedBy(28.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    lcdScreen(Modifier.weight(1f))
                    clickWheel()
                }
            } else {
                Column(
                    modifier = Modifier
                        .widthIn(max = 400.dp)
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(34.dp))
                        .background(chassisBg)
                        .border(1.dp, chassisBorder, RoundedCornerShape(34.dp))
                        .padding(horizontal = 22.dp, vertical = 24.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(26.dp),
                ) {
                    lcdScreen(Modifier.fillMaxWidth())
                    clickWheel()
                }
            }
        }
    }
}

/**
 * 与随心听对齐的自由上下拉回弹修饰器：
 * 即使页面内容未超过一屏（如曲库只有几个歌单、设置页在平板上），仍可自由上下拖动并弹簧回弹，
 * 且配合主容器手指方向手势稳定切换底栏一栏/两栏，松手回弹绝不反向翻回两栏。
 */
fun Modifier.freeVerticalRubberBand(
    scroll: ScrollState,
    externalTarget: androidx.compose.runtime.MutableFloatState? = null,
    externalOffset: androidx.compose.runtime.State<Float>? = null,
): Modifier = composed {
    val densityVal = LocalDensity.current.density.coerceAtLeast(1f)
    val internalTarget = remember { mutableFloatStateOf(0f) }
    val targetState = externalTarget ?: internalTarget
    val rubberOffsetDpState = externalOffset ?: animateFloatAsState(
        targetValue = targetState.floatValue,
        animationSpec = spring(dampingRatio = 0.72f, stiffness = 420f),
        label = "page-rubber-band",
    )
    this
        .pointerInput(scroll, densityVal, targetState) {
            var dragYDp = 0f
            awaitEachGesture {
                try {
                    awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                    dragYDp = 0f
                    while (true) {
                        val event = awaitPointerEvent(PointerEventPass.Initial)
                        val change = event.changes.firstOrNull() ?: break
                        if (!change.pressed) break
                        val dyPx = change.position.y - change.previousPosition.y
                        val dxPx = change.position.x - change.previousPosition.x
                        val dyDp = dyPx / densityVal
                        if (kotlin.math.abs(dyPx) > kotlin.math.abs(dxPx) && kotlin.math.abs(dyDp) >= 0.4f) {
                            val canRubber = scroll.maxValue <= 0 ||
                                (scroll.value <= 0 && dyDp > 0f) ||
                                (scroll.value >= scroll.maxValue && dyDp < 0f)
                            if (canRubber) {
                                dragYDp = (dragYDp + dyDp).coerceIn(-130f, 130f)
                                targetState.floatValue = (kotlin.math.tanh((dragYDp / 88f).toDouble()) * 24.0).toFloat()
                            } else if (targetState.floatValue != 0f) {
                                dragYDp = 0f
                                targetState.floatValue = 0f
                            }
                        }
                    }
                } finally {
                    targetState.floatValue = 0f
                }
            }
        }
        .graphicsLayer { translationY = rubberOffsetDpState.value * densityVal }
}

/** LazyColumn 专用的上下边缘阻尼橡皮筋，零额外测量开销。 */
fun Modifier.freeVerticalRubberBand(
    listState: androidx.compose.foundation.lazy.LazyListState,
    externalTarget: androidx.compose.runtime.MutableFloatState? = null,
    externalOffset: androidx.compose.runtime.State<Float>? = null,
): Modifier = composed {
    val densityVal = LocalDensity.current.density.coerceAtLeast(1f)
    val internalTarget = remember { mutableFloatStateOf(0f) }
    val targetState = externalTarget ?: internalTarget
    val rubberOffsetDpState = externalOffset ?: animateFloatAsState(
        targetValue = targetState.floatValue,
        animationSpec = spring(dampingRatio = 0.72f, stiffness = 420f),
        label = "lazy-rubber-band",
    )
    this
        .pointerInput(listState, densityVal, targetState) {
            var dragYDp = 0f
            awaitEachGesture {
                try {
                    awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                    dragYDp = 0f
                    while (true) {
                        val event = awaitPointerEvent(PointerEventPass.Initial)
                        val change = event.changes.firstOrNull() ?: break
                        if (!change.pressed) break
                        val dyPx = change.position.y - change.previousPosition.y
                        val dxPx = change.position.x - change.previousPosition.x
                        val dyDp = dyPx / densityVal
                        if (kotlin.math.abs(dyPx) > kotlin.math.abs(dxPx) && kotlin.math.abs(dyDp) >= 0.4f) {
                            val canRubber = (!listState.canScrollBackward && dyDp > 0f) ||
                                (!listState.canScrollForward && dyDp < 0f)
                            if (canRubber) {
                                dragYDp = (dragYDp + dyDp).coerceIn(-130f, 130f)
                                targetState.floatValue = (kotlin.math.tanh((dragYDp / 88f).toDouble()) * 24.0).toFloat()
                            } else if (targetState.floatValue != 0f) {
                                dragYDp = 0f
                                targetState.floatValue = 0f
                            }
                        }
                    }
                } finally {
                    targetState.floatValue = 0f
                }
            }
        }
        .graphicsLayer { translationY = rubberOffsetDpState.value * densityVal }
}
