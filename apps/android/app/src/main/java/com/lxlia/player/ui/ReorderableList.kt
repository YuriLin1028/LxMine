package com.lxlia.player.ui

import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * 原生 Compose LazyColumn 长按拖动排序状态机：
 * - 手势挂在 LazyColumn 容器本身，拖出可视区也不会中断；
 * - 接近顶部模糊头或底边热区时通过 withFrameNanos + scrollBy 连续平滑自动滚屏，
 *   支持数百/上千首长歌单一气拖到底部或顶部；
 * - 支持固定头部项（headerCount，如编辑歌单的标题输入与批量操作栏）不可越界。
 */
class ReorderableLazyListState(
    val listState: LazyListState,
    private val headerCount: Int,
    private val itemCountProvider: () -> Int,
    private val onMove: (fromDataIndex: Int, toDataIndex: Int) -> Unit,
    private val onHaptic: (HapticFeedbackType) -> Unit,
) {
    var draggingKey by mutableStateOf<Any?>(null)
        private set
    var draggingDataIndex by mutableIntStateOf(-1)
        private set
    var dragDeltaY by mutableFloatStateOf(0f)
        private set
    internal var pointerViewportY by mutableFloatStateOf(-1f)
    internal var draggedItemInitialTop by mutableFloatStateOf(0f)
    internal var draggedItemSize by mutableIntStateOf(0)

    val isDragging: Boolean get() = draggingKey != null && draggingDataIndex >= 0

    internal fun startDrag(pointerY: Float, topContentPaddingPx: Float) {
        val layout = listState.layoutInfo
        // LazyListItemInfo.offset 相对于 viewportStartOffset（即 contentPadding.top 之后），需统一换算到容器坐标。
        val contentY = pointerY - topContentPaddingPx
        val hit = layout.visibleItemsInfo.firstOrNull { item ->
            item.index >= headerCount &&
                (item.index - headerCount) < itemCountProvider() &&
                contentY >= item.offset &&
                contentY <= (item.offset + item.size)
        } ?: return
        draggingKey = hit.key
        draggingDataIndex = hit.index - headerCount
        draggedItemInitialTop = hit.offset.toFloat()
        draggedItemSize = hit.size.coerceAtLeast(1)
        dragDeltaY = 0f
        pointerViewportY = pointerY
        onHaptic(HapticFeedbackType.LongPress)
    }

    internal fun onDragBy(dy: Float) {
        if (!isDragging) return
        dragDeltaY += dy
        pointerViewportY += dy
        checkSwap()
    }

    internal fun onAutoScrolled(consumedScroll: Float) {
        if (!isDragging || consumedScroll == 0f) return
        // 列表向上滚（consumedScroll > 0）时，被拖项在视口内相对原偏移向下移动相同距离
        dragDeltaY += consumedScroll
        checkSwap()
    }

    private fun checkSwap() {
        val key = draggingKey ?: return
        val layout = listState.layoutInfo
        val draggedInfo = layout.visibleItemsInfo.firstOrNull { it.key == key } ?: return
        val currentListIndex = draggedInfo.index
        val currentDataIndex = currentListIndex - headerCount
        val count = itemCountProvider()
        if (currentDataIndex !in 0 until count) return
        draggingDataIndex = currentDataIndex

        val draggedTop = draggedInfo.offset + dragDeltaY
        val draggedCenter = draggedTop + draggedInfo.size * 0.5f

        val target = layout.visibleItemsInfo.firstOrNull { other ->
            other.index != currentListIndex &&
                other.index >= headerCount &&
                (other.index - headerCount) in 0 until count &&
                draggedCenter >= other.offset &&
                draggedCenter <= (other.offset + other.size)
        } ?: return

        val targetDataIndex = target.index - headerCount
        if (targetDataIndex == currentDataIndex) return

        // 防止第 0 项被替换时 LazyColumn 锚点意外跳动
        val firstVisibleIndex = listState.firstVisibleItemIndex
        val firstVisibleOffset = listState.firstVisibleItemScrollOffset
        val deltaOffset = (target.offset - draggedInfo.offset).toFloat()

        onMove(currentDataIndex, targetDataIndex)
        draggingDataIndex = targetDataIndex
        dragDeltaY -= deltaOffset
        if (currentListIndex == firstVisibleIndex || target.index == firstVisibleIndex) {
            listState.requestScrollToItem(firstVisibleIndex, firstVisibleOffset)
        }
        onHaptic(HapticFeedbackType.TextHandleMove)
    }

    internal fun endDrag() {
        draggingKey = null
        draggingDataIndex = -1
        dragDeltaY = 0f
        pointerViewportY = -1f
    }
}

@Composable
fun rememberReorderableLazyListState(
    listState: LazyListState,
    itemCount: Int,
    headerCount: Int = 0,
    topBlurPadding: Dp = 84.dp,
    edgeZone: Dp = 64.dp,
    onMove: (fromDataIndex: Int, toDataIndex: Int) -> Unit,
): ReorderableLazyListState {
    val latestCount by rememberUpdatedState(itemCount)
    val latestOnMove by rememberUpdatedState(onMove)
    val haptic = LocalHapticFeedback.current
    val density = LocalDensity.current
    val topPaddingPx = with(density) { topBlurPadding.toPx() }
    val edgeZonePx = with(density) { edgeZone.toPx() }
    val minSpeedPxPerSec = with(density) { 220.dp.toPx() }
    val maxSpeedPxPerSec = with(density) { 1250.dp.toPx() }

    val state = remember(listState, headerCount) {
        ReorderableLazyListState(
            listState = listState,
            headerCount = headerCount,
            itemCountProvider = { latestCount },
            onMove = { from, to -> latestOnMove(from, to) },
            onHaptic = { type -> runCatching { haptic.performHapticFeedback(type) } },
        )
    }

    // 拖动期间逐帧检测是否接近上下边缘并平滑连续自动滚屏
    LaunchedEffect(state.draggingKey) {
        if (state.draggingKey == null) return@LaunchedEffect
        var lastNanos = 0L
        while (state.isDragging) {
            val now = withFrameNanos { it }
            if (lastNanos == 0L) {
                lastNanos = now
                continue
            }
            val dtSec = ((now - lastNanos) / 1_000_000_000f).coerceIn(0f, 0.05f)
            lastNanos = now

            val py = state.pointerViewportY
            val viewportH = listState.layoutInfo.viewportSize.height.toFloat()
            if (py < 0f || viewportH <= 0f) continue

            val topZoneEnd = topPaddingPx + edgeZonePx
            val bottomZoneStart = (viewportH - edgeZonePx).coerceAtLeast(topZoneEnd + 24f)

            val scrollDelta = when {
                py < topZoneEnd -> {
                    val depth = ((topZoneEnd - py) / edgeZonePx).coerceIn(0f, 1.35f)
                    val speed = minSpeedPxPerSec + (maxSpeedPxPerSec - minSpeedPxPerSec) * (depth * depth).coerceAtMost(1.5f)
                    -speed * dtSec
                }
                py > bottomZoneStart -> {
                    val depth = ((py - bottomZoneStart) / edgeZonePx).coerceIn(0f, 1.35f)
                    val speed = minSpeedPxPerSec + (maxSpeedPxPerSec - minSpeedPxPerSec) * (depth * depth).coerceAtMost(1.5f)
                    speed * dtSec
                }
                else -> 0f
            }

            if (scrollDelta != 0f) {
                val consumed = listState.scrollBy(scrollDelta)
                if (consumed != 0f) {
                    state.onAutoScrolled(consumed)
                }
            }
        }
    }

    return state
}

fun Modifier.reorderableLazyList(
    state: ReorderableLazyListState,
    topPaddingPx: Float,
): Modifier = this.pointerInput(state, topPaddingPx) {
    detectDragGesturesAfterLongPress(
        onDragStart = { offset -> state.startDrag(offset.y, topPaddingPx) },
        onDrag = { change, amount ->
            if (state.isDragging) {
                change.consume()
                state.onDragBy(amount.y)
            }
        },
        onDragEnd = { state.endDrag() },
        onDragCancel = { state.endDrag() },
    )
}
