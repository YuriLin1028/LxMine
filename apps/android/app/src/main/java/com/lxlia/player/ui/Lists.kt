package com.lxlia.player.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lxlia.player.model.Song

/** 封面 + 平台角标（无封面时展示冰川蓝紫渐变卡片与首字兜底，绝不留死黑空洞）。 */
@Composable
fun SongCover(
    coverUrl: String,
    source: String?,
    modifier: Modifier = Modifier,
    size: androidx.compose.ui.unit.Dp = 48.dp,
    radius: androidx.compose.ui.unit.Dp = 10.dp,
    showBadge: Boolean = true,
    name: String = "",
) {
    val coverShape = RoundedCornerShape(radius)
    val fallbackGrad = remember(name, source) { glacialGradFor(name.ifEmpty { source.orEmpty() }) }
    var loadFailed by remember(coverUrl) { mutableStateOf(false) }
    Box(
        modifier
            .size(size)
            .clip(coverShape)
            .background(Brush.linearGradient(fallbackGrad))
            .border(0.6.dp, BORDER_SUBTLE, coverShape),
        contentAlignment = Alignment.Center,
    ) {
        if (coverUrl.isEmpty() || loadFailed) {
            AssetIcon("ic_music.svg", size = size * 0.46f, tint = Color(0xFFF2F8FF), systemSymbol = false)
        }
        if (coverUrl.isNotEmpty() && !loadFailed) {
            RemoteImage(
                coverUrl,
                modifier = Modifier.fillMaxWidth().height(size),
                sizePx = 160,
                onError = { loadFailed = true },
            )
        }
        val badge = sourceBadgeAsset(source)
        if (showBadge && badge != null) {
            Box(Modifier.align(Alignment.TopEnd).padding(2.dp).size(15.dp).clip(CircleShape)) {
                AssetIcon(badge, size = 15.dp)
            }
        }
    }
}

/**
 * 搜索、歌单、播放队列共用的歌曲行（禁止自造第二种歌曲行样式）。
 * 宽屏与窄屏均在行内直接显示红心，确保点击喜欢当帧立即变红；支持切换平台与移除。
 */
@Composable
fun SongRow(
    song: Song,
    active: Boolean,
    liked: Boolean,
    wide: Boolean,
    showDownload: Boolean = true,
    onClick: () -> Unit,
    onLike: () -> Unit,
    onMore: () -> Unit,
    onDownload: () -> Unit,
    onPlayNext: (() -> Unit)? = null,
    onSwitchPlatform: (() -> Unit)? = null,
    onRemove: (() -> Unit)? = null,
    removeLabel: String = "从歌单移除",
    onDislike: (() -> Unit)? = null,
    onBlockArtist: (() -> Unit)? = null,
) {
    var expanded by remember { mutableStateOf(false) }
    val canSwitch = onSwitchPlatform != null && song.source != "local"
    val rowMenu = rememberGlassMenuTrigger {
        buildList {
            if (onPlayNext != null) {
                add(GlassMenuItem("下一首播放") { onPlayNext() })
            }
            add(GlassMenuItem(if (liked) "取消收藏" else "收藏") { onLike() })
            add(GlassMenuItem("添加到歌单") { onMore() })
            if (canSwitch) {
                add(GlassMenuItem("切换歌曲平台") { onSwitchPlatform?.invoke() })
            }
            if (showDownload && song.source != "local") {
                add(GlassMenuItem("下载歌曲") { onDownload() })
            }
            if (onDislike != null && song.source != "local") {
                add(GlassMenuItem("不感兴趣") { onDislike() })
            }
            if (onBlockArtist != null && song.singer.isNotBlank() && song.singer != "未知歌手" && song.singer != "本地文件") {
                add(GlassMenuItem("屏蔽歌手") { onBlockArtist() })
            }
            if (onRemove != null) {
                add(GlassMenuItem(removeLabel) { onRemove() })
            }
        }
    }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .then(rowMenu.modifier)
            .clip(RoundedCornerShape(12.dp))
            .background(if (active) ROW_ACTIVE_BG else Color.Transparent)
            .combinedClickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = androidx.compose.foundation.LocalIndication.current,
                onClick = onClick,
                onLongClick = { rowMenu.show() },
            ),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 9.dp, bottom = 9.dp, start = 8.dp, end = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(if (wide) 12.dp else 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            SongCover(song.coverUrl, song.source, name = song.name)
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(5.dp),
            ) {
                Text(
                    song.name,
                    fontSize = 15.sp,
                    fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                    color = if (active) ACCENT else TEXT,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.fillMaxWidth(),
                )
                Text(
                    song.singer,
                    fontSize = 11.sp,
                    color = MUTED,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            val hasExtra = canSwitch || onRemove != null
            if (wide) {
                Text(formatTime(song.durationMs), fontSize = 11.sp, color = MUTED)
                if (showDownload && song.source != "local") {
                    MaterialIconButton("ic_download.svg", "下载歌曲", diameter = 42.dp, grouped = true, onClick = onDownload)
                }
                if (canSwitch) {
                    MaterialIconButton("ic_switch_platform.svg", "切换平台", diameter = 42.dp, grouped = true, systemSymbol = false, onClick = { onSwitchPlatform?.invoke() })
                }
                MaterialIconButton(
                    icon = if (liked) "ic_heart_fill.svg" else "ic_heart.svg",
                    label = if (liked) "取消收藏" else "收藏",
                    diameter = 42.dp,
                    rawNoTint = liked,
                    systemSymbol = false,
                    selected = false,
                    grouped = true,
                    onClick = onLike,
                )
                if (onPlayNext != null) {
                    MaterialIconButton("ic_play_next.svg", "下一首播放", diameter = 42.dp, grouped = true, systemSymbol = false, onClick = onPlayNext)
                }
                MaterialIconButton("ic_plus.svg", "加入歌单", diameter = 42.dp, grouped = true, systemSymbol = false, onClick = onMore)
                if (onRemove != null) {
                    MaterialIconButton("ic_trash.svg", removeLabel, diameter = 42.dp, grouped = true, systemSymbol = false, onClick = onRemove)
                }
            } else {
                val btnDia = if (hasExtra) 30.dp else 32.dp
                Row(
                    horizontalArrangement = Arrangement.spacedBy(0.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (showDownload && song.source != "local") {
                        MaterialIconButton("ic_download.svg", "下载歌曲", diameter = btnDia, grouped = true, onClick = onDownload)
                    }
                    MaterialIconButton(
                        icon = if (liked) "ic_heart_fill.svg" else "ic_heart.svg",
                        label = if (liked) "取消收藏" else "收藏",
                        diameter = btnDia,
                        rawNoTint = liked,
                        systemSymbol = false,
                        selected = false,
                        grouped = true,
                        onClick = onLike,
                    )
                    if (onPlayNext != null) {
                        MaterialIconButton("ic_play_next.svg", "下一首播放", diameter = btnDia, grouped = true, systemSymbol = false, onClick = onPlayNext)
                    }
                    MaterialIconButton("ic_plus.svg", "加入歌单", diameter = btnDia, grouped = true, systemSymbol = false, onClick = onMore)
                    if (hasExtra) {
                        val rotation by animateFloatAsState(if (expanded) 180f else 0f, tween(220), label = "row-chevron")
                        Box(
                            Modifier
                                .size(width = 24.dp, height = 36.dp)
                                .semantics { contentDescription = "展开更多歌曲操作" }
                                .pressDeform()
                                .clickable { expanded = !expanded },
                            contentAlignment = Alignment.Center,
                        ) {
                            AssetIcon(
                                "ic_down.svg",
                                size = 15.dp,
                                tint = MUTED,
                                systemSymbol = false,
                                modifier = Modifier.rotate(rotation),
                            )
                        }
                    }
                }
            }
        }
        AnimatedVisibility(visible = expanded && !wide && (canSwitch || onRemove != null)) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(end = 18.dp, bottom = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Spacer(Modifier.weight(1f))
                if (canSwitch) {
                    MaterialIconButton("ic_switch_platform.svg", "切换平台", diameter = 42.dp, grouped = true, systemSymbol = false, onClick = { onSwitchPlatform?.invoke() })
                }
                if (onRemove != null) {
                    MaterialIconButton("ic_trash.svg", removeLabel, diameter = 42.dp, grouped = true, systemSymbol = false, onClick = onRemove)
                }
                Text(formatTime(song.durationMs), fontSize = 12.sp, color = MUTED)
            }
        }
    }
}

/** 所有歌曲列表统一的头部动作：播放全部 + 批量下载 + 排列 + 编辑；严格对齐鸿蒙 SongListTools。 */
@Composable
fun SongListTools(
    countText: String,
    modifier: Modifier = Modifier,
    disabled: Boolean = false,
    showDelete: Boolean = false,
    deleteLabel: String = "删除歌单",
    showEdit: Boolean = false,
    collectLabel: String = "收藏到曲库",
    collected: Boolean = false,
    onCollect: (() -> Unit)? = null,
    onPlayAll: () -> Unit,
    onBatchCollect: (() -> Unit)? = null,
    onBatchDownload: (() -> Unit)? = null,
    wide: Boolean = false,
    onCustomCover: (() -> Unit)? = null,
    onSort: (String) -> Unit,
    onManual: () -> Unit,
    onDelete: () -> Unit = {},
    onRename: () -> Unit = {},
    onBatchDelete: () -> Unit = {},
) {
    val batchMenu = rememberGlassMenuTrigger {
        buildList {
            if (onBatchCollect != null) add(GlassMenuItem("批量收藏") { onBatchCollect() })
            if (onBatchDownload != null) add(GlassMenuItem("批量下载") { onBatchDownload() })
        }
    }
    val sortMenu = rememberGlassMenuTrigger {
        listOf(
            "添加顺序" to "added",
            "歌名首字母" to "name",
            "歌手名" to "artist",
            "专辑名首字" to "album",
        ).map { (label, sortMode) -> GlassMenuItem(label) { onSort(sortMode) } } +
            GlassMenuItem("自定义顺序（拖动）") { onManual() }
    }
    val editMenu = rememberGlassMenuTrigger {
        buildList {
            add(GlassMenuItem("重命名歌单") { onRename() })
            if (onCustomCover != null) {
                add(GlassMenuItem("自定义封面") { onCustomCover() })
            }
            if (!disabled) {
                add(GlassMenuItem("批量移除歌曲") { onBatchDelete() })
                add(GlassMenuItem("自定义歌曲顺序") { onManual() })
            }
            if (showDelete) {
                add(GlassMenuItem("删除整个歌单") { onDelete() })
            }
        }
    }
    Row(
        modifier = modifier.fillMaxWidth().height(52.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            countText,
            fontSize = 13.sp,
            color = MUTED,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        TextAction("播放全部", enabled = !disabled, onClick = onPlayAll)
        if (onCollect != null) {
            TextAction(
                if (collected) "已收藏" else collectLabel,
                enabled = !disabled,
                color = if (collected) MUTED else ACCENT,
                onClick = onCollect,
            )
        }
        if (!wide && onBatchCollect != null && onBatchDownload != null) {
            Box(batchMenu.modifier) {
                TextAction("批量", enabled = !disabled, onClick = { batchMenu.show() })
            }
        } else {
            if (onBatchCollect != null) {
                TextAction("批量收藏", enabled = !disabled, onClick = onBatchCollect)
            }
            if (onBatchDownload != null) {
                TextAction("批量下载", enabled = !disabled, onClick = onBatchDownload)
            }
        }
        Box(sortMenu.modifier) {
            TextAction("排列", onClick = { sortMenu.show() })
        }
        if (!showEdit && onCustomCover != null) {
            TextAction("封面", onClick = onCustomCover)
        }
        if (showEdit) {
            Box(editMenu.modifier) {
                TextAction("编辑", onClick = { editMenu.show() })
            }
        } else if (showDelete) {
            TextAction(deleteLabel, color = MUTED, onClick = onDelete)
        }
    }
}

@Composable
fun TextAction(
    label: String,
    enabled: Boolean = true,
    color: Color = BLUE,
    onClick: () -> Unit,
) {
    Text(
        label,
        fontSize = 13.sp,
        color = if (enabled) color else color.copy(alpha = 0.4f),
        modifier = Modifier
            .clip(RoundedCornerShape(10.dp))
            .pressDeform()
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 8.dp, vertical = 8.dp),
    )
}
