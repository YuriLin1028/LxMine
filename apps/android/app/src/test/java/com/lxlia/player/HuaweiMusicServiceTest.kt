package com.lxlia.player

import com.lxlia.player.lx.HuaweiMusicConfig
import com.lxlia.player.lx.HuaweiMusicService
import com.lxlia.player.model.MusicPlaylist
import com.lxlia.player.model.Song
import com.lxlia.player.ui.mergeSongsDistinct
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HuaweiMusicServiceTest {
    @Test
    fun baselineDigestHeaderIncludesRequiredFields() {
        val header = HuaweiMusicService.buildBaselineDigestHeader(
            username = "demo-user",
            token = "sess-123",
            secret = "",
            mode = "baseline",
            method = "GET",
            path = "/music-order-service/v4/service/subscription/detail",
            body = "",
            nonceOverride = "0123456789abcdef0123456789abcdef0123456789abcdef",
            createdOverride = "2026-12-07T03:00:00Z",
        )
        assertEquals(
            "Digest username=demo-user, nonce=0123456789abcdef0123456789abcdef0123456789abcdef, created=2026-12-07T03:00:00Z, token=sess-123",
            header,
        )
    }

    @Test
    fun hmacDigestModeAppendsHexDigest() {
        val header = HuaweiMusicService.buildBaselineDigestHeader(
            username = "demo-user",
            token = "",
            secret = "top-secret",
            mode = "hmac-sha256",
            method = "POST",
            path = "/music-search-service/v10/service/fuzzysearch",
            body = """{"queryWord":"test"}""",
            nonceOverride = "abcd",
            createdOverride = "2026-12-07T03:00:00Z",
        )
        assertTrue(header.contains("""digest=""""))
    }

    @Test
    fun mergeSongsDistinctPreservesOrderWithoutDuplicates() {
        val s1 = Song(source = "wy", id = "1", name = "A")
        val s2 = Song(source = "hw", id = "2", name = "B")
        val merged = mergeSongsDistinct(listOf(s1, s2), listOf(s2, Song(source = "hw", id = "3", name = "C")))
        assertEquals(listOf("wy:1", "hw:2", "hw:3"), merged.map { it.key })
    }

    @Test
    fun configDefaultsRemainCompliantWithPublicClientId() {
        val cfg = HuaweiMusicConfig()
        assertEquals("101444301", cfg.clientId)
        assertEquals("", cfg.clientSecret)
        assertEquals("app-music-baseline", cfg.digestUsername)
        assertEquals("", cfg.digestSecret)
        assertEquals("https://api-drcn.music.dbankcloud.cn", cfg.apiHost)
        assertEquals("hms://redirect_url", cfg.redirectUri)
        assertEquals(false, cfg.mergeFavorites)
        assertEquals(false, cfg.mergeRecent)
    }

    @Test
    fun normalizeListDeduplicatesLegacyCloudPlaylistKeys() {
        val song1 = Song(source = "tx", id = "m1", name = "夜曲", singer = "周杰伦")
        val song2 = Song(source = "tx", id = "m2", name = "晴天", singer = "周杰伦")
        val normalized = MusicPlaylist.normalizeList(
            listOf(
                MusicPlaylist(id = "tx:pl:9988", name = "QQ 音乐 · 怀旧金曲", songs = listOf(song1), updatedAt = 100L),
                MusicPlaylist(id = "tx:owned:9988:6", name = "怀旧金曲", songs = listOf(song1, song2), updatedAt = 200L),
            ),
        )
        val txLists = normalized.filter { it.id.startsWith("tx:") }
        assertEquals(1, txLists.size)
        assertEquals("tx:owned:9988:6", txLists[0].id)
        assertEquals(2, txLists[0].songs.size)
    }

    @Test
    fun authExpiredDetectionAndAccountMaskingWorkAccurately() {
        assertTrue(HuaweiMusicService.isAuthExpiredError(401))
        assertTrue(HuaweiMusicService.isAuthExpiredError(403))
        assertTrue(HuaweiMusicService.isAuthExpiredError(200, "100003", ""))
        assertTrue(HuaweiMusicService.isAuthExpiredError(200, "990000", "System error!"))
        assertTrue(HuaweiMusicService.isAuthExpiredError(200, "990006", ""))
        assertTrue(HuaweiMusicService.isAuthExpiredError(200, "999999", "会话已过期，请重新登录"))
        assertEquals(false, HuaweiMusicService.isAuthExpiredError(200, "000000", "ok"))
        assertEquals(false, HuaweiMusicService.isAuthExpiredError(200, "500100", "暂无版权"))

        assertEquals("138****5678", HuaweiMusicService.maskAccount("13812345678"))
        assertEquals("a***e@huawei.com", HuaweiMusicService.maskAccount("alice@huawei.com"))
    }

    @Test
    fun encryptedVaultHidesPlaintextOnDiskAndInStatus() {
        val dir = java.nio.file.Files.createTempDirectory("lxmine-hw-android-vault").toFile()
        try {
            HuaweiMusicService.initForDirectory(dir)
            val saved = HuaweiMusicService.savePasswordCredential("13987654321", "SecretPass!2026", true)
            assertTrue(saved.hasSavedCredential)
            assertEquals("139****4321", saved.savedAccountMasked)
            assertTrue(saved.autoReloginEnabled)

            val vaultText = java.io.File(dir, "huawei-music-vault.json").readText(Charsets.UTF_8)
            assertEquals(false, vaultText.contains("SecretPass!2026"))
            assertEquals(false, vaultText.contains("13987654321"))

            val decrypted = HuaweiMusicService.readSavedCredential()
            assertEquals("13987654321", decrypted?.account)
            assertEquals("SecretPass!2026", decrypted?.password)
            assertEquals(true, decrypted?.autoRelogin)

            val toggled = HuaweiMusicService.savePasswordCredential("", "", false)
            assertEquals(false, toggled.autoReloginEnabled)
            assertEquals("SecretPass!2026", HuaweiMusicService.readSavedCredential()?.password)

            val cleared = HuaweiMusicService.clearPasswordCredential()
            assertEquals(false, cleared.hasSavedCredential)
            assertEquals(null, HuaweiMusicService.readSavedCredential())
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun previewDetectionDistinguishesType1FullAudioFromType2Audition() {
        val fullWithHighlight = org.json.JSONObject()
            .put("type", "1")
            .put("auditionTime", "60000")
            .put("auditionEnd", "60000")
        assertEquals(
            false,
            HuaweiMusicService.isPreviewPlayback(fullWithHighlight, "https://music-atsongs-drcn.dbankcdn.cn/track-FLAC-1000K-FTD.flac"),
        )
        val type2Preview = org.json.JSONObject()
            .put("type", "2")
            .put("auditionTime", "60000")
        assertTrue(HuaweiMusicService.isPreviewPlayback(type2Preview, "https://cdn.example/clip.mp3"))
        assertTrue(HuaweiMusicService.isPreviewPlayback(fullWithHighlight, "https://xz.tingmall.com/preview/foo-64K-FTD-P.mp3"))
        val untypedAudition = org.json.JSONObject().put("auditionTime", 60000)
        assertTrue(HuaweiMusicService.isPreviewPlayback(untypedAudition, "https://cdn.example/clip.mp3"))
    }
}
