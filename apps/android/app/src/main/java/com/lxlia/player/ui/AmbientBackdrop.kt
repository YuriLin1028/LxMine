package com.lxlia.player.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Shader
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.size.Size
import coil.transform.Transformation
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.roundToInt

fun normalizeBgMode(mode: String?): String {
    return when ((mode ?: "cover").lowercase()) {
        "contain", "stretch", "tile", "depth" -> mode!!.lowercase()
        else -> "cover"
    }
}

internal fun applyFastBoxBlur(input: Bitmap, radius: Int): Bitmap {
    val src = input.copy(Bitmap.Config.ARGB_8888, true) ?: return input
    val w = src.width
    val h = src.height
    if (w <= 2 || h <= 2 || radius <= 0) return src
    val r = radius.coerceAtMost(minOf(w, h) / 2 - 1).coerceAtLeast(1)
    val pix = IntArray(w * h)
    val tmp = IntArray(w * h)
    src.getPixels(pix, 0, w, 0, 0, w, h)
    val div = r * 2 + 1
    // 2 趟分离式水平+垂直盒式模糊（近似高斯模糊），后台线程一次性完成并缓存复用，全 Android 版本零掉帧。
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

/**
 * 在 Coil 后台解码线程对缩略图一次性完成双趟盒式模糊并缓存，
 * 避免每帧执行全屏 GPU RenderEffect 高斯模糊导致掉帧，同时兼容 Android 8–16 全版本。
 */
private class FastBoxBlurTransformation(private val radius: Int = 8) : Transformation {
    override val cacheKey: String = "lxmine_fast_box_blur_r$radius"
    override suspend fun transform(input: Bitmap, size: Size): Bitmap = applyFastBoxBlur(input, radius)
}

private val SHARED_COVER_BLUR = FastBoxBlurTransformation(radius = 8)

private fun buildWallpaperRequest(
    context: android.content.Context,
    cleanPath: String,
    cacheKeyPrefix: String,
    blurDp: Int,
): ImageRequest {
    val safeBlur = blurDp.coerceIn(0, 24)
    val builder = ImageRequest.Builder(context)
        .data(File(cleanPath))
        .scale(coil.size.Scale.FIT)
        .precision(coil.size.Precision.INEXACT)
        .crossfade(false)
    if (safeBlur <= 0) {
        builder.size(1920, 1920)
            .memoryCacheKey("$cacheKeyPrefix|sharp")
    } else {
        val (dim, r) = when {
            safeBlur <= 6 -> 480 to maxOf(2, (safeBlur * 1.2f).roundToInt())
            safeBlur <= 14 -> 320 to maxOf(4, (safeBlur * 0.9f).roundToInt())
            else -> 220 to maxOf(8, (safeBlur * 0.72f).roundToInt())
        }
        builder.size(dim, dim)
            .transformations(FastBoxBlurTransformation(r))
            .memoryCacheKey("$cacheKeyPrefix|b$safeBlur|r$r")
    }
    return builder.build()
}

private fun decodeTileBitmap(cleanPath: String, maxDim: Int, blurDp: Int): Bitmap? {
    val file = File(cleanPath)
    if (!file.isFile) return null
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(cleanPath, bounds)
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
    val longest = maxOf(bounds.outWidth, bounds.outHeight)
    var sample = 1
    while (longest / (sample * 2) >= maxDim) sample *= 2
    val opts = BitmapFactory.Options().apply { inSampleSize = sample }
    val decoded = BitmapFactory.decodeFile(cleanPath, opts) ?: return null
    val ratio = maxDim.toFloat() / maxOf(decoded.width, decoded.height).toFloat()
    val tw = maxOf(32, (decoded.width * ratio).roundToInt())
    val th = maxOf(32, (decoded.height * ratio).roundToInt())
    val scaled = if (decoded.width != tw || decoded.height != th) {
        Bitmap.createScaledBitmap(decoded, tw, th, true).also {
            if (it !== decoded) decoded.recycle()
        }
    } else decoded
    if (blurDp <= 0) return scaled
    val r = maxOf(1, (blurDp * 0.45f).roundToInt())
    val blurred = applyFastBoxBlur(scaled, r)
    if (blurred !== scaled) scaled.recycle()
    return blurred
}

/**
 * 统一自定义壁纸渲染层（播放页与非播放页共用）：
 * 支持 填充(cover) / 适应(contain) / 拉伸(stretch) / 平铺(tile) / 景深(depth) 五种显示模式，
 * 以及实时背景模糊（0..24dp）与画面缩放（100%..160%）。
 */
@Composable
fun CustomWallpaperLayer(
    bgImage: String,
    bgMode: String = "cover",
    bgBlur: Int = 0,
    bgScale: Float = 1.0f,
    bgOpacity: Float = 0.78f,
    modifier: Modifier = Modifier,
) {
    if (bgImage.isEmpty()) return
    val context = LocalContext.current
    val cleanPath = remember(bgImage) { bgImage.substringBefore('?') }
    val mode = normalizeBgMode(bgMode)
    val safeBlur = bgBlur.coerceIn(0, 24)
    val safeScale = bgScale.coerceIn(1.0f, 1.6f)
    val bleed = if (safeBlur > 0) 1f + safeBlur * 0.0045f else 1f
    val effOpacity = bgOpacity.coerceIn(0f, 1f)

    Box(
        modifier = modifier
            .fillMaxSize()
            .clipToBounds()
            .graphicsLayer { alpha = effOpacity },
    ) {
        key(mode) {
        when (mode) {
            "contain" -> {
                val ambientBlur = maxOf(18, safeBlur + 14)
                AsyncImage(
                    model = remember(context, bgImage, ambientBlur) {
                        ImageRequest.Builder(context)
                            .data(File(cleanPath))
                            .size(160, 160)
                            .scale(coil.size.Scale.FIT)
                            .precision(coil.size.Precision.INEXACT)
                            .transformations(FastBoxBlurTransformation(maxOf(10, ambientBlur / 2)))
                            .memoryCacheKey("$bgImage|contain_back|$ambientBlur")
                            .crossfade(false)
                            .build()
                    },
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize().graphicsLayer {
                        scaleX = 1.14f
                        scaleY = 1.14f
                        alpha = 0.92f
                    },
                )
                Box(Modifier.fillMaxSize().background(Color(0x4D000000)))
                AsyncImage(
                    model = remember(context, bgImage, safeBlur) {
                        buildWallpaperRequest(context, cleanPath, bgImage, safeBlur)
                    },
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier.fillMaxSize().graphicsLayer {
                        scaleX = safeScale
                        scaleY = safeScale
                    },
                )
            }

            "stretch" -> {
                AsyncImage(
                    model = remember(context, bgImage, safeBlur) {
                        buildWallpaperRequest(context, cleanPath, bgImage, safeBlur)
                    },
                    contentDescription = null,
                    contentScale = ContentScale.FillBounds,
                    modifier = Modifier.fillMaxSize().graphicsLayer {
                        scaleX = safeScale * bleed
                        scaleY = safeScale * bleed
                    },
                )
            }

            "tile" -> {
                val density = androidx.compose.ui.platform.LocalDensity.current.density
                val targetTilePx = (160f * safeScale * density).roundToInt().coerceIn(180, 720)
                val tileBmp by produceState<Bitmap?>(initialValue = null, cleanPath, bgImage, targetTilePx, safeBlur) {
                    value = withContext(Dispatchers.IO) {
                        runCatching { decodeTileBitmap(cleanPath, targetTilePx, safeBlur) }.getOrNull()
                    }
                }
                val bmp = tileBmp
                if (bmp != null && !bmp.isRecycled) {
                    val paint = remember(bmp) {
                        Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
                            shader = BitmapShader(bmp, Shader.TileMode.REPEAT, Shader.TileMode.REPEAT)
                        }
                    }
                    Canvas(Modifier.fillMaxSize()) {
                        val shader = paint.shader as? BitmapShader
                        if (shader != null) {
                            val mx = Matrix().apply {
                                setTranslate(
                                    (size.width - bmp.width) * 0.5f,
                                    (size.height - bmp.height) * 0.5f,
                                )
                            }
                            shader.setLocalMatrix(mx)
                        }
                        drawIntoCanvas { canvas ->
                            canvas.nativeCanvas.drawRect(0f, 0f, size.width, size.height, paint)
                        }
                    }
                }
            }

            "depth" -> {
                val bokehRadius = maxOf(10, ((safeBlur + 18) * 0.55f).roundToInt())
                val frontBlur = (safeBlur * 0.25f).roundToInt()
                AsyncImage(
                    model = remember(context, bgImage, bokehRadius) {
                        ImageRequest.Builder(context)
                            .data(File(cleanPath))
                            .size(220, 220)
                            .scale(coil.size.Scale.FIT)
                            .precision(coil.size.Precision.INEXACT)
                            .transformations(FastBoxBlurTransformation(bokehRadius))
                            .memoryCacheKey("$bgImage|depth_back|$bokehRadius")
                            .crossfade(false)
                            .build()
                    },
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize().graphicsLayer {
                        scaleX = safeScale * 1.12f
                        scaleY = safeScale * 1.12f
                    },
                )
                Box(Modifier.fillMaxSize().background(Color(0x2E000000)))
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                        .drawWithContent {
                            drawContent()
                            drawRect(
                                brush = Brush.radialGradient(
                                    colorStops = arrayOf(
                                        0.0f to Color.Black,
                                        0.32f to Color.Black,
                                        0.56f to Color.Black.copy(alpha = 0.80f),
                                        1.0f to Color.Transparent,
                                    ),
                                    center = Offset(size.width * 0.5f, size.height * 0.46f),
                                    radius = maxOf(size.width, size.height) * 0.62f,
                                ),
                                blendMode = BlendMode.DstIn,
                            )
                        },
                ) {
                    AsyncImage(
                        model = remember(context, bgImage, frontBlur) {
                            buildWallpaperRequest(context, cleanPath, "$bgImage|depth_front", frontBlur)
                        },
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize().graphicsLayer {
                            scaleX = safeScale * 1.02f
                            scaleY = safeScale * 1.02f
                        },
                    )
                }
                Box(
                    Modifier
                        .fillMaxSize()
                        .drawBehind {
                            drawRect(
                                Brush.radialGradient(
                                    colorStops = arrayOf(
                                        0.0f to Color.Transparent,
                                        0.45f to Color.Transparent,
                                        1.0f to Color(0x56000000),
                                    ),
                                    center = Offset(size.width * 0.5f, size.height * 0.46f),
                                    radius = maxOf(size.width, size.height) * 0.78f,
                                ),
                            )
                        },
                )
            }

            else -> {
                AsyncImage(
                    model = remember(context, bgImage, safeBlur) {
                        buildWallpaperRequest(context, cleanPath, bgImage, safeBlur)
                    },
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize().graphicsLayer {
                        scaleX = safeScale * bleed
                        scaleY = safeScale * bleed
                    },
                )
            }
        }
        }
    }
}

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
    bgMode: String = "cover",
    bgBlur: Int = 0,
    bgScale: Float = 1.0f,
) {
    val effOpacity = bgOpacity.coerceIn(0f, 1f)
    Box(Modifier.fillMaxSize().background(if (AppAppearance.light) Color(0xFFD0D4DB) else INK)) {
        if (bgImage.isNotEmpty()) {
            CustomWallpaperLayer(
                bgImage = bgImage,
                bgMode = bgMode,
                bgBlur = bgBlur,
                bgScale = bgScale,
                bgOpacity = effOpacity,
            )
            Box(Modifier.fillMaxSize().background(if (AppAppearance.light) Color(0x38EBF0F6) else Color(0x420C0E12)))
        } else {
            if (coverUrl.isNotEmpty()) {
                val context = LocalContext.current
                val coverData: Any = remember(coverUrl) {
                    when {
                        coverUrl.startsWith("file://") -> File(android.net.Uri.parse(coverUrl).path.orEmpty())
                        coverUrl.startsWith("/") -> File(coverUrl)
                        else -> coverUrl
                    }
                }
                AsyncImage(
                    model = remember(context, coverUrl) {
                        ImageRequest.Builder(context)
                            .data(coverData)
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
            Box(Modifier.fillMaxSize().background(if (AppAppearance.light) Color(0x4CC8CDD4) else Color(0x5C101216)))
        }
    }
}
