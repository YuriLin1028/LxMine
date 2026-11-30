package com.lxlia.player.ui

import android.graphics.Bitmap
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import coil.size.Size
import coil.transform.Transformation

/**
 * 在 Coil 后台解码线程对 96x96 极小缩略图一次性完成双趟盒式模糊并缓存，
 * 避免在 1080x2800 全屏画面上每帧执行 36dp（~108px）GPU RenderEffect 高斯模糊导致播放页严重掉帧。
 */
private class TinyCoverBlurTransformation(private val radius: Int = 8) : Transformation {
    override val cacheKey: String = "lxmine_tiny_cover_blur_r$radius"

    override suspend fun transform(input: Bitmap, size: Size): Bitmap {
        val src = if (input.config == Bitmap.Config.ARGB_8888) {
            input.copy(Bitmap.Config.ARGB_8888, true)
        } else {
            input.copy(Bitmap.Config.ARGB_8888, true)
        } ?: return input
        val w = src.width
        val h = src.height
        if (w <= 2 || h <= 2 || radius <= 0) return src
        val r = radius.coerceAtMost(minOf(w, h) / 2 - 1).coerceAtLeast(1)
        val pix = IntArray(w * h)
        val tmp = IntArray(w * h)
        src.getPixels(pix, 0, w, 0, 0, w, h)
        val div = r * 2 + 1
        // 2 趟分离式水平+垂直盒式模糊（近似高斯模糊），96x96 图耗时 <0.5ms 且缓存复用。
        repeat(2) {
            for (y in 0 until h) {
                val row = y * w
                var rSum = 0
                var gSum = 0
                var bSum = 0
                for (i in -r..r) {
                    val px = pix[row + i.coerceIn(0, w - 1)]
                    rSum += (px ushr 16) and 0xFF
                    gSum += (px ushr 8) and 0xFF
                    bSum += px and 0xFF
                }
                for (x in 0 until w) {
                    tmp[row + x] = (0xFF shl 24) or ((rSum / div) shl 16) or ((gSum / div) shl 8) or (bSum / div)
                    val outPx = pix[row + (x - r).coerceIn(0, w - 1)]
                    val inPx = pix[row + (x + r + 1).coerceIn(0, w - 1)]
                    rSum += ((inPx ushr 16) and 0xFF) - ((outPx ushr 16) and 0xFF)
                    gSum += ((inPx ushr 8) and 0xFF) - ((outPx ushr 8) and 0xFF)
                    bSum += (inPx and 0xFF) - (outPx and 0xFF)
                }
            }
            for (x in 0 until w) {
                var rSum = 0
                var gSum = 0
                var bSum = 0
                for (i in -r..r) {
                    val px = tmp[i.coerceIn(0, h - 1) * w + x]
                    rSum += (px ushr 16) and 0xFF
                    gSum += (px ushr 8) and 0xFF
                    bSum += px and 0xFF
                }
                for (y in 0 until h) {
                    pix[y * w + x] = (0xFF shl 24) or ((rSum / div) shl 16) or ((gSum / div) shl 8) or (bSum / div)
                    val outPx = tmp[(y - r).coerceIn(0, h - 1) * w + x]
                    val inPx = tmp[(y + r + 1).coerceIn(0, h - 1) * w + x]
                    rSum += ((inPx ushr 16) and 0xFF) - ((outPx ushr 16) and 0xFF)
                    gSum += ((inPx ushr 8) and 0xFF) - ((outPx ushr 8) and 0xFF)
                    bSum += (inPx and 0xFF) - (outPx and 0xFF)
                }
            }
        }
        src.setPixels(pix, 0, w, 0, 0, w, h)
        return src
    }
}

private val SHARED_COVER_BLUR = TinyCoverBlurTransformation(radius = 8)

/**
 * 封面取色与背景动效：鸿蒙端由共享 MineRadio 引擎驱动，
 * 这里保留同一层结构（预模糊封面 + 压暗），让舞台 Spring 落位前不留空白且零全屏实时模糊开销。
 */
@Composable
fun AmbientBackdrop(
    playing: Boolean,
    styleName: String,
    coverUrl: String,
    colorFirst: Color,
    colorLast: Color,
    bgImage: String = "",
    bgOpacity: Float = 0.78f,
) {
    val effOpacity = bgOpacity.coerceIn(0f, 1f)
    Box(Modifier.fillMaxSize().background(if (AppAppearance.light) Color(0xFFD0D4DB) else INK)) {
        if (bgImage.isNotEmpty()) {
            val context = androidx.compose.ui.platform.LocalContext.current
            coil.compose.AsyncImage(
                model = remember(context, bgImage) {
                    coil.request.ImageRequest.Builder(context)
                        .data(java.io.File(bgImage))
                        .size(1080, 1920)
                        .crossfade(false)
                        .build()
                },
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize().alpha(effOpacity),
            )
            Box(Modifier.fillMaxSize().background(if (AppAppearance.light) Color(0x38EBF0F6) else Color(0x420C0E12)))
        } else {
            if (coverUrl.isNotEmpty()) {
                val context = androidx.compose.ui.platform.LocalContext.current
                coil.compose.AsyncImage(
                    model = remember(context, coverUrl) {
                        coil.request.ImageRequest.Builder(context)
                            .data(coverUrl)
                            .size(96, 96)
                            .transformations(SHARED_COVER_BLUR)
                            .memoryCacheKey("ambient_blur:$coverUrl")
                            .crossfade(false)
                            .build()
                    },
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize().alpha(effOpacity),
                )
            }
            Box(Modifier.fillMaxSize().background(if (AppAppearance.light) Color(0x59C8CDD4) else Color(0x9E151619)))
        }
    }
}
