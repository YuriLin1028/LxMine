package com.lxlia.player.model

import java.util.Locale

data class QualityOption(
    val value: String,
    val label: String,
    val shortLabel: String,
    val minTier: Int = 0,
)

object QualityCatalog {
    val BUCKETS: List<String> = listOf("hw", "tx", "wy", "kg", "kw", "lx")

    fun normalizeBucket(raw: String?): String = when (raw?.trim()?.lowercase(Locale.ROOT).orEmpty()) {
        "hw", "huawei", "account:hw" -> "hw"
        "tx", "qq", "qqmusic", "account:tx" -> "tx"
        "wy", "netease", "cloud", "account:wy" -> "wy"
        "kg", "kugou", "account:kg" -> "kg"
        "kw", "kuwo", "account:kw" -> "kw"
        else -> "lx"
    }

    fun bucketLabel(bucket: String): String = when (normalizeBucket(bucket)) {
        "hw" -> "华为音乐"
        "tx" -> "QQ 音乐"
        "wy" -> "网易云音乐"
        "kg" -> "酷狗音乐"
        "kw" -> "酷我音乐"
        else -> "第三方音源"
    }

    fun optionsFor(bucket: String, maxTier: Int = 99): List<QualityOption> {
        val all = when (normalizeBucket(bucket)) {
            "hw" -> listOf(
                QualityOption("128k", "标准 128k", "标准", minTier = 0),
                QualityOption("320k", "高清 HQ", "高清", minTier = 1),
                QualityOption("flac", "无损 SQ", "无损", minTier = 1),
                QualityOption("flac24bit", "Hi-Res 无损", "Hi-Res", minTier = 1),
                QualityOption("spatial", "空间音频", "空间音频", minTier = 3),
                QualityOption("ultrahd", "超高清音频", "超高清", minTier = 3),
            )
            "tx" -> listOf(
                QualityOption("128k", "标准品质", "标准", minTier = 0),
                QualityOption("320k", "HQ 高品质", "HQ", minTier = 1),
                QualityOption("flac", "SQ 无损", "SQ无损", minTier = 1),
                QualityOption("flac24bit", "Hi-Res", "Hi-Res", minTier = 2),
                QualityOption("master", "臻品母带", "母带", minTier = 2),
            )
            "wy" -> listOf(
                QualityOption("128k", "标准", "标准", minTier = 0),
                QualityOption("320k", "极高 (HQ)", "极高", minTier = 0),
                QualityOption("flac", "无损 (SQ)", "无损", minTier = 1),
                QualityOption("flac24bit", "Hi-Res", "Hi-Res", minTier = 1),
                QualityOption("jyeffect", "高清臻音", "臻音", minTier = 2),
                QualityOption("sky", "沉浸环绕声", "环绕声", minTier = 2),
                QualityOption("jymaster", "超清母带", "母带", minTier = 2),
            )
            "kg" -> listOf(
                QualityOption("128k", "标准音质", "标准", minTier = 0),
                QualityOption("320k", "高品 320k", "高品", minTier = 1),
                QualityOption("flac", "无损 FLAC", "无损", minTier = 1),
                QualityOption("flac24bit", "Hi-Res / 蝰蛇母带", "母带", minTier = 2),
            )
            "kw" -> listOf(
                QualityOption("128k", "标准音质", "标准", minTier = 0),
                QualityOption("320k", "超品 320k", "超品", minTier = 1),
                QualityOption("flac", "无损 FLAC", "无损", minTier = 1),
                QualityOption("flac24bit", "至臻母带", "母带", minTier = 2),
            )
            else -> listOf(
                QualityOption("128k", "标准 128k", "标准", minTier = 0),
                QualityOption("320k", "高品质 320k", "高品质", minTier = 0),
                QualityOption("flac", "无损 FLAC", "无损", minTier = 0),
                QualityOption("flac24bit", "Hi-Res 无损", "Hi-Res", minTier = 0),
            )
        }
        if (maxTier >= 99) return all
        val cap = maxTier.coerceAtLeast(0)
        return all.filter { it.minTier <= cap }.ifEmpty { listOf(all.first()) }
    }

    fun normalizeValue(bucket: String, raw: String?, fallback: String = "flac"): String {
        val opts = optionsFor(bucket)
        val v = raw?.trim()?.lowercase(Locale.ROOT).orEmpty()
        val alias = when (v) {
            "lossless" -> "flac"
            "hires" -> "flac24bit"
            "uhd" -> "ultrahd"
            "exhigh", "hq" -> "320k"
            "standard" -> "128k"
            else -> v
        }
        if (opts.any { it.value == alias }) return alias
        val fb = fallback.trim().lowercase(Locale.ROOT)
        if (opts.any { it.value == fb }) return fb
        return opts[minOf(2, opts.lastIndex)].value
    }

    fun clampForTier(bucket: String, raw: String?, maxTier: Int = 99, fallback: String = "128k"): String {
        val allowed = optionsFor(bucket, maxTier)
        val norm = normalizeValue(bucket, raw, fallback)
        if (allowed.any { it.value == norm }) return norm
        return allowed.last().value
    }

    fun normalizePrefs(raw: Map<String, String>?, legacyQuality: String = "flac"): Map<String, String> {
        val base = legacyQuality.trim().lowercase(Locale.ROOT).ifEmpty { "flac" }
        return BUCKETS.associateWith { b -> normalizeValue(b, raw?.get(b) ?: base, base) }
    }

    fun qualityFor(prefs: Map<String, String>?, bucket: String, fallback: String = "flac"): String {
        val b = normalizeBucket(bucket)
        return normalizeValue(b, prefs?.get(b) ?: fallback, fallback)
    }

    fun labelFor(bucket: String, value: String?): String {
        val opts = optionsFor(bucket)
        val norm = normalizeValue(bucket, value)
        return opts.firstOrNull { it.value == norm }?.label ?: opts.first().label
    }

    fun shortLabelFor(bucket: String, value: String?): String {
        val opts = optionsFor(bucket)
        val norm = normalizeValue(bucket, value)
        return opts.firstOrNull { it.value == norm }?.shortLabel ?: opts.first().shortLabel
    }

    fun isLossless(value: String?): Boolean = when (value?.trim()?.lowercase(Locale.ROOT).orEmpty()) {
        "flac", "flac24bit", "hires", "lossless", "spatial", "ultrahd", "master", "jyeffect", "sky", "jymaster" -> true
        else -> false
    }

    data class FlacInfo(val sampleRate: Int, val bits: Int, val durationMs: Long)

    fun readFlacInfo(bytes: ByteArray): FlacInfo? {
        fun b(i: Int) = bytes[i].toInt() and 255
        if (bytes.size < 42 || b(0) != 102 || b(1) != 76 || b(2) != 97 || b(3) != 67 ||
            (b(4) and 127) != 0 || b(5) != 0 || b(6) != 0 || b(7) != 34) return null
        val rate = b(18) * 4096 + b(19) * 16 + (b(20) shr 4)
        val bits = ((b(20) and 1) shl 4) + (b(21) shr 4) + 1
        if (rate == 0 || bits < 4) return null
        var samples = (b(21) and 15).toLong()
        for (i in 22..25) samples = samples * 256 + b(i)
        return FlacInfo(rate, bits, (samples * 1000 + rate / 2) / rate)
    }

    fun inferActualQualityFromStream(
        bucket: String,
        reportedQuality: String?,
        url: String?,
        contentType: String?,
        totalBytes: Long,
        durationMs: Long,
    ): String {
        val b = normalizeBucket(bucket)
        val rep = normalizeValue(b, reportedQuality ?: "128k", "128k")
        val u = url?.trim()?.lowercase(Locale.ROOT).orEmpty()
        val pathPart = u.substringBefore('?').substringBefore('#')
        val ct = contentType?.trim()?.lowercase(Locale.ROOT).orEmpty()
        val kbps = if (totalBytes > 0L && durationMs >= 15_000L) ((totalBytes * 8L) / durationMs).toInt() else 0

        val isLosslessExt = pathPart.endsWith(".flac") || pathPart.endsWith(".wav") ||
            pathPart.endsWith(".alac") || pathPart.endsWith(".ape") || pathPart.endsWith(".aiff") ||
            ct.contains("audio/flac") || ct.contains("audio/x-flac") || ct.contains("audio/wav")
        val isSpatialHw = b == "hw" && rep == "spatial" && (
            u.contains("vivid") || u.contains("spatial") || u.contains("atmos") ||
                pathPart.endsWith(".mp4") || pathPart.endsWith(".m4a") || pathPart.endsWith(".ec3") || pathPart.endsWith(".eac3")
            )
        val isLossyExt = !isSpatialHw && (
            pathPart.endsWith(".mp3") || pathPart.endsWith(".m4a") || pathPart.endsWith(".aac") ||
                pathPart.endsWith(".ogg") || pathPart.endsWith(".opus") || pathPart.endsWith(".wma") ||
                ct.contains("audio/mpeg") || ct.contains("audio/mp3") || ct.contains("audio/aac") ||
                ct.contains("audio/mp4") || ct.contains("audio/ogg")
            )

        if (isLossyExt || (!isLosslessExt && !isSpatialHw && kbps in 20..449)) {
            if (kbps >= 230) return "320k"
            if (kbps in 1..229) return "128k"
            if (u.contains("320k") || u.contains("m800") || u.contains("-320-") || u.contains("_320_") || rep == "320k") return "320k"
            return "128k"
        }
        if (isLosslessExt) {
            if (!isLossless(rep)) {
                return "flac"
            }
            if ((rep == "ultrahd" || rep == "master" || rep == "jymaster" || rep == "flac24bit") && kbps in 1..1049) {
                return "flac"
            }
            return rep
        }
        return rep
    }
}
