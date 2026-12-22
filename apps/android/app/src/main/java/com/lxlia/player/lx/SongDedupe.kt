package com.lxlia.player.lx

import com.lxlia.player.model.Song
import java.text.Normalizer
import kotlin.math.abs

/**
 * 跨平台同名歌曲智能合并与主源择优（与 Desktop shared/song-dedupe.cjs 和 HarmonyOS SongDedupe.ets 对齐）。
 */
object SongDedupe {
    val DEFAULT_PLATFORM_ORDER = listOf("hw", "tx", "wy", "kg", "kw")

    private val VERSION_BUCKETS = listOf(
        "live" to Regex("\\b(?:live|unplugged)\\b|现场|演唱会|音乐节|巡演", RegexOption.IGNORE_CASE),
        "inst" to Regex("\\b(?:inst|instrumental|karaoke|off\\s*vocal)\\b|伴奏|纯音乐|消音|演奏版", RegexOption.IGNORE_CASE),
        "remix" to Regex("\\b(?:dj|remix|mashup|mix)\\b|电音|串烧|混音", RegexOption.IGNORE_CASE),
        "cover" to Regex("\\bcover\\b|翻唱", RegexOption.IGNORE_CASE),
        "acoustic" to Regex("\\bacoustic\\b|吉他版|钢琴版|木吉他", RegexOption.IGNORE_CASE),
        "speed" to Regex("\\b(?:slowed|sped\\s*up|nightcore)\\b|变速|加速版|降调", RegexOption.IGNORE_CASE),
        "demo" to Regex("\\bdemo\\b|小样", RegexOption.IGNORE_CASE),
    )

    private val BRACKET_RE = Regex("[\\(（\\[【《「][^\\)）\\]】》」]*[\\)）\\]】》」]")
    private val TRAILING_TAG_RE = Regex("\\s*[-–—]\\s*(?:feat\\.?|ft\\.?|live|remix|dj|伴奏|纯音乐).*$", RegexOption.IGNORE_CASE)
    private val PUNCT_SPACE_RE = Regex("[\\s\\u3000·•.,!?'\"`~@#\$%^&*()_+\\-=\\[\\]{}|\\\\:;<>/?，。！？、；：“”‘’（）【】《》「」『』—…～]+")
    private val ARTIST_SPLIT_RE = Regex("[/、,&;，；]|(?:\\bfeat\\.?\\b|\\bft\\.?\\b|\\s+x\\s+|\\s*×\\s*)", RegexOption.IGNORE_CASE)

    fun normalizePlatform(raw: String?): String = PlaybackRacer.normalizeAccountPlatform(raw)

    fun buildPlatformOrder(preferredPlatform: String): List<String> {
        val pref = normalizePlatform(preferredPlatform)
        if (pref.isEmpty()) return DEFAULT_PLATFORM_ORDER
        return listOf(pref) + DEFAULT_PLATFORM_ORDER.filter { it != pref }
    }

    fun extractVersionBucket(rawName: String): String {
        if (rawName.isBlank()) return ""
        val tags = ArrayList<String>(2)
        for ((tag, re) in VERSION_BUCKETS) {
            if (re.containsMatchIn(rawName)) tags.add(tag)
        }
        return tags.joinToString("+")
    }

    private fun stripPunctAndSpace(str: String): String =
        PUNCT_SPACE_RE.replace(str.lowercase(), "")

    fun normalizeTitle(rawName: String): String {
        val trimmed = rawName.trim()
        if (trimmed.isEmpty()) return ""
        val norm = runCatching { Normalizer.normalize(trimmed, Normalizer.Form.NFKC) }.getOrDefault(trimmed)
        val stripped = TRAILING_TAG_RE.replace(BRACKET_RE.replace(norm, " "), "").trim()
        val base = stripPunctAndSpace(stripped)
        return base.ifEmpty { stripPunctAndSpace(norm) }
    }

    fun normalizeArtistTokens(rawSinger: String): List<String> {
        val trimmed = rawSinger.trim()
        if (trimmed.isEmpty() || trimmed == "未知歌手" || trimmed.equals("unknown", ignoreCase = true)) return emptyList()
        val norm = runCatching { Normalizer.normalize(trimmed, Normalizer.Form.NFKC) }.getOrDefault(trimmed)
        return ARTIST_SPLIT_RE.split(norm)
            .map { stripPunctAndSpace(it) }
            .filter { it.isNotEmpty() && it != "未知歌手" && it != "unknown" }
            .distinct()
            .sorted()
    }

    private fun artistsCompatible(a: List<String>, b: List<String>): Boolean {
        if (a.isEmpty() || b.isEmpty()) return true
        if (a[0] == b[0]) return true
        val setB = b.toHashSet()
        return a.any { it in setB }
    }

    private fun durationCompatible(durA: Long, durB: Long): Boolean {
        if (durA <= 0L || durB <= 0L) return true
        return abs(durA - durB) <= 12_000L
    }

    private fun scoreSong(
        song: Song,
        preferredPlatform: String,
        order: List<String>,
        loggedInSet: Set<String>,
        vipSet: Set<String>,
    ): Int {
        val plat = normalizePlatform(song.source)
        var score = 0
        if (preferredPlatform.isNotEmpty() && plat == preferredPlatform) score += 10_000
        if (plat.isNotEmpty() && plat in vipSet) score += 3_000
        else if (plat.isNotEmpty() && plat in loggedInSet) score += 1_500
        val idx = if (plat.isNotEmpty()) order.indexOf(plat) else -1
        if (idx >= 0) score += (order.size - idx) * 100
        if (song.coverUrl.isNotBlank()) score += 20
        if (song.durationMs > 0L) score += 10
        return score
    }

    private class Group(
        val items: MutableList<Song>,
        var artistTokens: List<String>,
        var durationMs: Long,
        val seenKeys: HashSet<String>,
    )

    fun dedupeMergedSongs(
        songs: List<Song>,
        preferredPlatform: String = "",
        loggedInPlatforms: Collection<String> = emptyList(),
        vipPlatforms: Collection<String> = emptyList(),
    ): List<Song> {
        if (songs.size <= 1) return songs
        val pref = normalizePlatform(preferredPlatform)
        val order = buildPlatformOrder(pref)
        val loggedInSet = loggedInPlatforms.mapNotNull { normalizePlatform(it).takeIf { p -> p.isNotEmpty() } }.toHashSet()
        val vipSet = vipPlatforms.mapNotNull { normalizePlatform(it).takeIf { p -> p.isNotEmpty() } }.toHashSet()

        val buckets = HashMap<String, MutableList<Group>>(songs.size)
        val groups = ArrayList<Group>(songs.size)

        for (raw in songs) {
            val item = if (raw.altSongs.isNotEmpty()) raw.copy(altSongs = emptyList()) else raw
            val titleKey = normalizeTitle(item.name)
            val versionTag = extractVersionBucket(item.name)
            val artistTokens = normalizeArtistTokens(item.singer)
            val durMs = item.durationMs

            if (titleKey.isEmpty()) {
                groups.add(Group(mutableListOf(item), artistTokens, durMs, hashSetOf(item.key)))
                continue
            }
            val bucketKey = "$titleKey|$versionTag"
            val cands = buckets.getOrPut(bucketKey) { ArrayList(2) }
            val matched = cands.firstOrNull { grp ->
                artistsCompatible(grp.artistTokens, artistTokens) && durationCompatible(grp.durationMs, durMs)
            }
            if (matched != null) {
                if (matched.seenKeys.add(item.key)) {
                    matched.items.add(item)
                    if (matched.artistTokens.isEmpty() && artistTokens.isNotEmpty()) matched.artistTokens = artistTokens
                    if (matched.durationMs <= 0L && durMs > 0L) matched.durationMs = durMs
                }
            } else {
                val grp = Group(mutableListOf(item), artistTokens, durMs, hashSetOf(item.key))
                cands.add(grp)
                groups.add(grp)
            }
        }

        val out = ArrayList<Song>(groups.size)
        for (grp in groups) {
            if (grp.items.size == 1) {
                out.add(grp.items[0])
                continue
            }
            var bestIdx = 0
            var bestScore = scoreSong(grp.items[0], pref, order, loggedInSet, vipSet)
            for (i in 1 until grp.items.size) {
                val sc = scoreSong(grp.items[i], pref, order, loggedInSet, vipSet)
                if (sc > bestScore) {
                    bestScore = sc
                    bestIdx = i
                }
            }
            var winner = grp.items[bestIdx]
            val alts = ArrayList<Song>(grp.items.size - 1)
            for (i in grp.items.indices) {
                if (i == bestIdx) continue
                val alt = grp.items[i]
                if (winner.coverUrl.isBlank() && alt.coverUrl.isNotBlank()) winner = winner.copy(coverUrl = alt.coverUrl)
                if (winner.durationMs <= 0L && alt.durationMs > 0L) winner = winner.copy(durationMs = alt.durationMs)
                if (winner.albumName.isBlank() && alt.albumName.isNotBlank()) winner = winner.copy(albumName = alt.albumName)
                if (alt.key != winner.key) alts.add(if (alt.altSongs.isNotEmpty()) alt.copy(altSongs = emptyList()) else alt)
            }
            out.add(if (alts.isNotEmpty()) winner.copy(altSongs = alts) else winner)
        }
        return out
    }
}
