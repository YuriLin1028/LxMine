package com.lxlia.player

import com.lxlia.player.lx.SongDedupe
import com.lxlia.player.model.Song
import com.lxlia.player.model.QualityCatalog
import org.junit.Assert.*
import org.junit.Test

class QualityRegressionTest {
    @Test fun membershipCapsPersistedPreferences() {
        for (bucket in QualityCatalog.BUCKETS) {
            for (tier in 0..3) {
                val allowed = QualityCatalog.optionsFor(bucket, tier)
                assertTrue(allowed.all { it.minTier <= tier })
                QualityCatalog.optionsFor(bucket).forEach { q ->
                    val value = QualityCatalog.clampForTier(bucket, q.value, tier)
                    assertTrue(allowed.any { it.value == value })
                }
            }
        }
        assertEquals("flac24bit", QualityCatalog.optionsFor("hw", 1).last().value)
        assertFalse(QualityCatalog.optionsFor("hw", 2).any { it.value == "spatial" })
        assertTrue(QualityCatalog.optionsFor("hw", 3).any { it.value == "spatial" })
        assertFalse(QualityCatalog.optionsFor("hw", 2).any { it.value == "ultrahd" })
        assertTrue(QualityCatalog.optionsFor("hw", 3).any { it.value == "ultrahd" })
    }

    @Test fun flacStreamInfoUsesSamplesRatherThanCompressedSize() {
        val data = ByteArray(42)
        "fLaC".toByteArray().copyInto(data)
        data[7] = 34
        val samples = 96000L * 180L
        val packed = (96000L shl 44) or (1L shl 41) or (23L shl 36) or samples
        for (i in 0..7) data[18+i] = (packed ushr (56-i*8)).toByte()
        assertEquals(QualityCatalog.FlacInfo(96000, 24, 180000), QualityCatalog.readFlacInfo(data))
        assertNull(QualityCatalog.readFlacInfo(data.copyOf(41)))
        data[7] = 0
        assertNull(QualityCatalog.readFlacInfo(data))
    }

    @Test fun largeFavoritesKeepOneAlternateAndNoRecursiveCopies() {
        val tracks = List(20_000) { i ->
            Song(
                id = i.toString(), source = if (i % 2 == 0) "tx" else "wy",
                name = "回归曲目${i / 2}", singer = "歌手${(i / 2) % 20}", durationMs = 180_000L,
            )
        }
        val merged = SongDedupe.dedupeMergedSongs(tracks, "tx", listOf("tx", "wy"))
        assertEquals(10_000, merged.size)
        for (song in merged) {
            assertEquals("tx", song.source)
            val alternate = song.altSongs.single()
            assertEquals("wy", alternate.source)
            assertTrue(alternate.altSongs.isEmpty())
        }
    }

    @Test fun bitrateAloneCannotPromoteLossyAudio() {
        assertEquals("128k", QualityCatalog.inferActualQualityFromStream("hw", "ultrahd", "a.flac", "audio/mpeg", 3840000, 240000))
        assertEquals("320k", QualityCatalog.inferActualQualityFromStream("tx", "320k", "a", "", 63000000, 240000))
    }
}
