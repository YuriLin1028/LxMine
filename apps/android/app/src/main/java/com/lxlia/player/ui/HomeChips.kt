package com.lxlia.player.ui

import androidx.compose.foundation.LocalOverscrollFactory
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

data class HomeChipItem(
    val label: String,
    val shortLabel: String,
    val anchor: String,
    val icon: String,
    val iconOn: String,
)

val HOME_CHIP_ITEMS: List<HomeChipItem> = listOf(
    HomeChipItem("猜你喜欢", "喜欢", "forYou", "ic_heart.svg", "ic_heart.svg"),
    HomeChipItem("新歌速递", "新歌", "newSongs", "chip_music.svg", "chip_music_on.svg"),
    HomeChipItem("推荐歌单", "歌单", "playlists", "chip_library.svg", "chip_library_on.svg"),
    HomeChipItem("排行榜", "榜单", "charts", "chip_queue.svg", "chip_queue_on.svg"),
    HomeChipItem("热门歌单", "热门", "hot", "chip_play.svg", "chip_play_on.svg"),
    HomeChipItem("歌单分类", "分类", "category", "chip_more.svg", "chip_more_on.svg"),
)

val HOME_CHIPS_VERTICAL_PAD: Dp = 12.dp
private const val HOME_CHIP_MIN_WIDTH_DP = 104f
private const val HOME_CHIP_GAP_DP = 10f

/**
 * 首页快捷置顶胶囊（严格对齐鸿蒙 HomeChips.ets）：
 * - 严格按首页板块自上而下顺序排列：猜你喜欢 → 新歌速递 → 推荐歌单 → 排行榜 → 热门歌单 → 歌单分类；
 * - 宽屏（平板/横屏/大屏或可见项较少时）等宽均分铺满整个横向窗口；
 * - 瘦屏手机单枚不足 104dp 时保持完整可读名称，自动切换为无左右遮罩、无上下裁切的流畅横向滑动。
 */
@Composable
fun HomeChips(
    active: String,
    hiddenSections: List<String> = emptyList(),
    horizontalPadding: Dp = 20.dp,
    initialWidthDp: Float = 0f,
    onChip: (String) -> Unit,
) {
    val visible = HOME_CHIP_ITEMS.filterNot { it.anchor in hiddenSections }
    if (visible.isEmpty()) return

    val density = LocalDensity.current.density.coerceAtLeast(1f)
    var barWidthDp by remember(initialWidthDp) { mutableFloatStateOf(initialWidthDp.coerceAtLeast(0f)) }
    val count = visible.size
    val innerWidthDp = (barWidthDp - horizontalPadding.value * 2f).coerceAtLeast(0f)
    val minTotalDp = count * HOME_CHIP_MIN_WIDTH_DP + (count - 1).coerceAtLeast(0) * HOME_CHIP_GAP_DP
    val fitsFullWidth = barWidthDp > 0f && innerWidthDp >= minTotalDp

    @Composable
    fun ChipPill(chip: HomeChipItem, modifier: Modifier) {
        val selected = chip.anchor == active
        val content: @Composable () -> Unit = {
            Box(
                Modifier.height(40.dp).padding(horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) {
                Row(
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    AssetIcon(
                        if (selected) chip.iconOn else chip.icon,
                        size = 16.dp,
                        tint = if (selected) ON_ACCENT else LocalGlassInk.current,
                        systemSymbol = false,
                    )
                    Text(
                        chip.label,
                        fontSize = 14.sp,
                        color = if (selected) ON_ACCENT else LocalGlassInk.current,
                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                        maxLines = 1,
                        modifier = Modifier.padding(start = 5.dp),
                    )
                }
            }
        }
        if (selected) {
            Box(
                modifier
                    .height(40.dp)
                    .pressDeform()
                    .background(ACCENT, CircleShape)
                    .tapNoRipple { onChip(chip.anchor) },
                contentAlignment = Alignment.Center,
            ) { content() }
        } else {
            GlassSurface(
                modifier = modifier.height(40.dp).tapNoRipple { onChip(chip.anchor) },
                shape = CircleShape,
                tone = GlassTone.UltraThin,
                interactive = true,
            ) {
                Box(Modifier.fillMaxWidth().height(40.dp), contentAlignment = Alignment.Center) {
                    content()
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
                    .padding(horizontal = horizontalPadding, vertical = HOME_CHIPS_VERTICAL_PAD),
                horizontalArrangement = Arrangement.spacedBy(HOME_CHIP_GAP_DP.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                visible.forEach { chip ->
                    ChipPill(chip, Modifier.weight(1f))
                }
            }
        } else {
            val hScroll = rememberScrollState()
            CompositionLocalProvider(LocalOverscrollFactory provides null) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(hScroll)
                        .padding(horizontal = horizontalPadding, vertical = HOME_CHIPS_VERTICAL_PAD),
                    horizontalArrangement = Arrangement.spacedBy(HOME_CHIP_GAP_DP.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    visible.forEach { chip ->
                        ChipPill(chip, Modifier.widthIn(min = 100.dp))
                    }
                }
            }
        }
    }
}
