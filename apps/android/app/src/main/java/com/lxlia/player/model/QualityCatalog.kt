package com.lxlia.player.model

import java.util.Locale

data class QualityOption(
    val value: String,
    val label: String,
    val shortLabel: String,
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

    fun optionsFor(bucket: String): List<QualityOption> = when (normalizeBucket(bucket)) {
        "hw" -> listOf(
            QualityOption("128k", "标准 128k", "标准"),
            QualityOption("320k", "高清 HQ", "高清"),
            QualityOption("flac", "无损 SQ", "无损"),
            QualityOption("flac24bit", "Hi-Res 无损", "Hi-Res"),
            QualityOption("spatial", "空间音频", "空间音频"),
        )
        "tx" -> listOf(
            QualityOption("128k", "标准品质", "标准"),
            QualityOption("320k", "HQ 高品质", "HQ"),
            QualityOption("flac", "SQ 无损", "SQ无损"),
            QualityOption("flac24bit", "Hi-Res", "Hi-Res"),
            QualityOption("master", "臻品母带", "母带"),
        )
        "wy" -> listOf(
            QualityOption("128k", "标准", "标准"),
            QualityOption("320k", "极高 (HQ)", "极高"),
            QualityOption("flac", "无损 (SQ)", "无损"),
            QualityOption("flac24bit", "Hi-Res", "Hi-Res"),
            QualityOption("jyeffect", "高清臻音", "臻音"),
            QualityOption("sky", "沉浸环绕声", "环绕声"),
            QualityOption("jymaster", "超清母带", "母带"),
        )
        "kg" -> listOf(
            QualityOption("128k", "标准音质", "标准"),
            QualityOption("320k", "高品 320k", "高品"),
            QualityOption("flac", "无损 FLAC", "无损"),
            QualityOption("flac24bit", "Hi-Res / 蝰蛇母带", "母带"),
        )
        "kw" -> listOf(
            QualityOption("128k", "标准音质", "标准"),
            QualityOption("320k", "超品 320k", "超品"),
            QualityOption("flac", "无损 FLAC", "无损"),
            QualityOption("flac24bit", "至臻母带", "母带"),
        )
        else -> listOf(
            QualityOption("128k", "标准 128k", "标准"),
            QualityOption("320k", "高品质 320k", "高品质"),
            QualityOption("flac", "无损 FLAC", "无损"),
            QualityOption("flac24bit", "Hi-Res 无损", "Hi-Res"),
        )
    }

    fun normalizeValue(bucket: String, raw: String?, fallback: String = "flac"): String {
        val opts = optionsFor(bucket)
        val v = raw?.trim()?.lowercase(Locale.ROOT).orEmpty()
        val alias = when (v) {
            "lossless" -> "flac"
            "hires" -> "flac24bit"
            "exhigh", "hq" -> "320k"
            "standard" -> "128k"
            else -> v
        }
        if (opts.any { it.value == alias }) return alias
        val fb = fallback.trim().lowercase(Locale.ROOT)
        if (opts.any { it.value == fb }) return fb
        return opts[minOf(2, opts.lastIndex)].value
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
        "flac", "flac24bit", "hires", "lossless", "spatial", "master", "jyeffect", "sky", "jymaster" -> true
        else -> false
    }
}
